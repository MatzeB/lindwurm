//! Expand `memcmp` and `bcmp` calls of small constant sizes into loads and comparisons, as LLVM's
//! ExpandMemCmp does (Python's `isel/memcmp.py`).
//!
//! The target's [`MemCmpPolicy`] gives the number of load pairs a call may take and the load
//! widths. A call is expanded when it calls the C library's function ([`library_function`]) with a
//! constant size that so many loads cover:
//!
//! - When only equality matters (`bcmp`, or a `memcmp` whose result is only compared with zero),
//!   all pairs are compared in one block: each pair's `xor`, the `or` of them, compared with
//!   zero. Widths above eight bytes are vectors of bytes, whose zero test is a bitcast to one
//!   integer compared with zero. The comparisons of the result with zero become that test; any
//!   other use of a `bcmp` reads it extended to `i32`.
//! - A three-way `memcmp` compares the bytes big-endian: with one load per side, a subtraction
//!   (one or two bytes), the comparison that the result's only user makes, or `llvm.ucmp`; with
//!   more, a block per load, which leaves for a block selecting -1 or 1 from the first pair that
//!   differs.
//!
//! Loads from a constant global are its bytes.
use super::calls::library_function;
use super::constant_bytes::constant_global_bytes;
use super::rewrite::builder::Const;
use super::rewrite::{RewriteContext, RewriteRule, matchers};
use crate::ir::{BlockId, OperandOwner, OperationId, ValueId};
use crate::isel::generic_build::{ResultType, anchored_properties, build, build_threaded};
use crate::llvm_ir::GlobalId;
use crate::mir::generic::{Fields, GenericProps, Predicate};
use crate::mir::state::{arbitrary_state, join_states};
use crate::mir::{GenericOp, LlvmType};
use num_bigint::BigInt;
use std::rc::Rc;

/// Load pairs per call (0 expands nothing) and the widths in bytes, descending powers of two
/// ending in 1: for equality, where widths above 8 are byte vectors, and for three-way results,
/// at most 8. With `allow_overlap`, the last load may repeat bytes of the one before.
#[derive(Clone, Debug)]
pub struct MemCmpPolicy {
    pub max_loads: usize,
    pub equality_sizes: Vec<u64>,
    pub three_way_sizes: Vec<u64>,
    pub allow_overlap: bool,
}

impl Default for MemCmpPolicy {
    fn default() -> Self {
        Self {
            max_loads: 2,
            equality_sizes: vec![8, 4, 2, 1],
            three_way_sizes: vec![8, 4, 2, 1],
            allow_overlap: true,
        }
    }
}

/// A load of each side: its size and offset in bytes.
type Load = (u64, u64);

fn greedy(mut size: u64, sizes: &[u64], max_loads: usize) -> Vec<Load> {
    let mut loads = Vec::new();
    let mut offset = 0;
    for &width in sizes {
        let count = size / width;
        if loads.len() + count as usize > max_loads {
            return Vec::new();
        }
        for _ in 0..count {
            loads.push((width, offset));
            offset += width;
        }
        size %= width;
    }
    loads
}

fn overlapping(size: u64, width: u64, max_loads: usize) -> Vec<Load> {
    let (count, rest) = (size / width, size % width);
    if width < 2 || rest == 0 || count as usize + 1 > max_loads {
        return Vec::new();
    }
    (0..count)
        .map(|i| (width, i * width))
        .chain([(width, size - width)])
        .collect()
}

/// The loads that compare `size` bytes, empty if it takes more than the policy allows: LLVM's
/// greedy split, or overlapping loads of the widest size where those are fewer or the split takes
/// more than two. For equality overlapping loads also win a tie, as loads of one width compare
/// without extensions.
pub fn load_sequence(size: u64, sizes: &[u64], policy: &MemCmpPolicy, equality: bool) -> Vec<Load> {
    let usable: Vec<u64> = sizes.iter().copied().filter(|&s| s <= size).collect();
    let split = greedy(size, &usable, policy.max_loads);
    if policy.allow_overlap
        && !usable.is_empty()
        && (split.is_empty() || split.len() > 2 || equality)
    {
        let overlap = overlapping(size, usable[0], policy.max_loads);
        if !overlap.is_empty()
            && (split.is_empty()
                || overlap.len() < split.len()
                || (equality && overlap.len() == split.len()))
        {
            return overlap;
        }
    }
    split
}

/// One of the compared ranges: its pointer, alignment and, if it is one, the constant global and
/// offset it starts at.
struct Side {
    pointer: ValueId,
    alignment: i64,
    constant: Option<(GlobalId, i128)>,
}

fn load_type(size: u64) -> LlvmType {
    if size <= 8 {
        LlvmType::Integer(size as u32 * 8)
    } else {
        LlvmType::Vector {
            count: size,
            scalable: false,
            element: Box::new(LlvmType::Integer(8)),
        }
    }
}

const I1: LlvmType = LlvmType::Integer(1);
const I32: LlvmType = LlvmType::Integer(32);

fn gcd(a: i64, b: i64) -> i64 {
    if b == 0 { a } else { gcd(b, a % b) }
}

/// Emits in front of `anchor`, or at the end of `block` without one. Loads read `state` and
/// collect their states in `reads`.
struct Builder {
    block: BlockId,
    anchor: Option<OperationId>,
    state: ValueId,
    reads: Vec<ValueId>,
}

impl Builder {
    fn new(block: BlockId, anchor: Option<OperationId>, state: ValueId) -> Self {
        Self {
            block,
            anchor,
            state,
            reads: Vec::new(),
        }
    }

    fn value<X>(&self, cx: &mut RewriteContext<'_, X>, constant: Const) -> ValueId {
        match self.anchor {
            Some(_anchor) => {
                crate::isel::generic_build::build_constant(cx.context, cx.function, &constant)
            }
            None => crate::isel::generic_build::build_constant(cx.context, cx.function, &constant),
        }
    }

    fn int<X>(&self, cx: &mut RewriteContext<'_, X>, ty: &LlvmType, value: i64) -> ValueId {
        self.value(cx, Const::Int(ty.clone(), BigInt::from(value)))
    }

    fn emit<X>(
        &self,
        cx: &mut RewriteContext<'_, X>,
        op: GenericOp,
        ty: &LlvmType,
        operands: &[ValueId],
        fields: Fields,
        state: Option<ValueId>,
    ) -> OperationId {
        let (block, properties) = self.place(cx, op, fields);
        let operation = build_threaded(
            cx.context,
            block,
            op,
            Some(ty.result_type()),
            operands,
            state,
            properties,
        );
        crate::isel::calls::specialize_call(cx.context, cx.data.as_ref(), operation)
            .expect("a call");
        operation
    }

    fn op<X>(
        &self,
        cx: &mut RewriteContext<'_, X>,
        op: GenericOp,
        ty: &LlvmType,
        operands: &[ValueId],
        fields: Fields,
    ) -> ValueId {
        let (block, properties) = self.place(cx, op, fields);
        if crate::isel::rewrite::builder::call_record(op) {
            let operation = build(cx.context, block, op, operands, properties);
            let result = cx.context.add_result(operation, ty.result_type());
            crate::isel::calls::specialize_call(cx.context, cx.data.as_ref(), operation)
                .expect("a call");
            return result;
        }
        cx.build_value(block, op, ty, operands, properties)
    }

    /// The block an operation goes in, and its record: a piece of the anchor's, if there is
    /// one.
    fn place<X>(
        &self,
        cx: &RewriteContext<'_, X>,
        op: GenericOp,
        fields: Fields,
    ) -> (BlockId, GenericProps) {
        match self.anchor {
            Some(anchor) => (
                cx.block_of(anchor),
                anchored_properties(cx.context, op, anchor, fields).expect("a well-formed record"),
            ),
            None => (
                self.block,
                crate::mir::generic::generic_properties(op, fields).expect("a well-formed record"),
            ),
        }
    }

    fn icmp<X>(
        &self,
        cx: &mut RewriteContext<'_, X>,
        predicate: Predicate,
        a: ValueId,
        b: ValueId,
    ) -> ValueId {
        self.op(
            cx,
            GenericOp::Icmp,
            &I1,
            &[a, b],
            Fields::new().pred(predicate),
        )
    }

    /// A call of a pure intrinsic, ordered after nothing.
    fn intrinsic<X>(
        &self,
        cx: &mut RewriteContext<'_, X>,
        name: &str,
        ty: &LlvmType,
        arguments: &[ValueId],
    ) -> ValueId {
        let signature = LlvmType::Function {
            result: Box::new(ty.clone()),
            parameters: arguments.iter().map(|&a| cx.value_type(a)).collect(),
            variadic: false,
        };
        cx.declare_function(name, &signature);
        let pointer = LlvmType::Pointer { address_space: 0 };
        // As Python, which defines the callee's address at the end of the block even when the
        // call goes in front of an anchor.
        let target = crate::isel::generic_build::build_constant(
            cx.context,
            cx.function,
            &Const::Global(pointer, name.to_string()),
        );
        let entry = cx.function.entry(cx.context).expect("an entry block");
        let state = arbitrary_state(cx.context, entry);
        let operands: Vec<ValueId> = std::iter::once(target)
            .chain(arguments.iter().copied())
            .collect();
        let fields = Fields::new()
            .function_type(&signature)
            .num_arguments(arguments.len());
        let call = self.emit(cx, GenericOp::Call, ty, &operands, fields, Some(state));
        cx.result(call)
    }

    fn load<X>(&mut self, cx: &mut RewriteContext<'_, X>, side: &Side, load: Load) -> ValueId {
        let (size, offset) = load;
        let ty = load_type(size);
        if let Some((global, base)) = side.constant
            && let Some(data) = cx.data.as_ref()
            && let Some(bytes) =
                constant_global_bytes(data, &cx.layout, global, base + i128::from(offset), size)
        {
            return self.value(cx, constant_of(&ty, &bytes));
        }
        let mut address = side.pointer;
        if offset != 0 {
            let index = LlvmType::Integer(cx.layout.index_size_bits(0).unwrap_or(64) as u32);
            let amount = self.int(cx, &index, offset as i64);
            let pointer_type = cx.value_type(address);
            address = self.op(
                cx,
                GenericOp::PtrAdd,
                &pointer_type,
                &[address, amount],
                Fields::new(),
            );
        }
        let align = if offset != 0 {
            gcd(side.alignment, offset as i64)
        } else {
            side.alignment
        };
        let operation = self.emit(
            cx,
            GenericOp::Load,
            &ty,
            &[address],
            Fields::new().align(align),
            Some(self.state),
        );
        let state = cx.context.operation(operation).results()[1];
        self.reads.push(state);
        cx.result(operation)
    }

    fn joined_reads<X>(&self, cx: &mut RewriteContext<'_, X>) -> ValueId {
        join_states(cx.context, self.block, &self.reads, Some(self.state))
    }
}

fn constant_of(ty: &LlvmType, bytes: &[u8]) -> Const {
    match ty {
        LlvmType::Integer(_) => Const::Int(ty.clone(), BigInt::from_signed_bytes_le(bytes)),
        _ => {
            let lanes: Vec<String> = bytes.iter().map(|&b| format!("i8 {}", b as i8)).collect();
            Const::Text(ty.clone(), format!("<{}>", lanes.join(", ")))
        }
    }
}

/// Pairwise, as LLVM's getCompareLoadPairs.
fn or_tree<X>(
    cx: &mut RewriteContext<'_, X>,
    b: &Builder,
    mut values: Vec<ValueId>,
    ty: &LlvmType,
) -> ValueId {
    while values.len() > 1 {
        let mut paired: Vec<ValueId> = (0..values.len() - 1)
            .step_by(2)
            .map(|i| {
                b.op(
                    cx,
                    GenericOp::Or,
                    ty,
                    &[values[i], values[i + 1]],
                    Fields::new(),
                )
            })
            .collect();
        if values.len() % 2 == 1 {
            paired.push(*values.last().unwrap());
        }
        values = paired;
    }
    values[0]
}

/// Two values that are unequal exactly where the ranges differ.
fn difference<X>(
    cx: &mut RewriteContext<'_, X>,
    b: &mut Builder,
    sides: &[Side; 2],
    loads: &[Load],
) -> (ValueId, ValueId) {
    let mut pairs = Vec::new();
    for &load in loads {
        let a = b.load(cx, &sides[0], load);
        let c = b.load(cx, &sides[1], load);
        pairs.push((load, a, c));
    }
    if pairs.len() == 1 && loads[0].0 <= 8 {
        return (pairs[0].1, pairs[0].2);
    }
    let mut tests: Vec<(ValueId, ValueId)> = Vec::new();
    for vector in [false, true] {
        let group: Vec<_> = pairs.iter().filter(|p| (p.0.0 > 8) == vector).collect();
        if group.is_empty() {
            continue;
        }
        let width = group.iter().map(|p| p.0.0).max().unwrap();
        let mut ty = load_type(width);
        let mut differences = Vec::new();
        for &&((size, _), x, y) in &group {
            let mut d = b.op(cx, GenericOp::Xor, &load_type(size), &[x, y], Fields::new());
            if size != width {
                d = b.op(cx, GenericOp::Zext, &ty, &[d], Fields::new());
            }
            differences.push(d);
        }
        let mut total = or_tree(cx, b, differences, &ty);
        if vector {
            ty = LlvmType::Integer(width as u32 * 8);
            total = b.op(cx, GenericOp::Bitcast, &ty, &[total], Fields::new());
        }
        let zero = b.int(cx, &ty, 0);
        tests.push((total, zero));
    }
    if tests.len() == 1 {
        return tests[0];
    }
    // Only without overlapping loads do vectors and integers mix.
    let differs: Vec<ValueId> = tests
        .iter()
        .map(|&(x, y)| b.icmp(cx, Predicate::Ne, x, y))
        .collect();
    let total = or_tree(cx, b, differs, &I1);
    (total, b.int(cx, &I1, 0))
}

/// The predicate of an equality comparison of the value with zero that the operand is in.
fn zero_comparison<X>(
    cx: &RewriteContext<'_, X>,
    operand: crate::ir::OperandId,
) -> Option<(OperationId, Predicate)> {
    let OperandOwner::Operation(user) = cx.context.operand(operand).owner else {
        return None;
    };
    let number = cx.context.operand(operand).number;
    if cx.context.opcode(user) != GenericOp::Icmp.id()
        || cx.context.operation(user).operands().len() != 2
    {
        return None;
    }
    let GenericProps::Compare(compare) = matchers::generic(cx.context, user) else {
        return None;
    };
    let other = matchers::operand_value(
        cx.context,
        cx.context.operation(user).operands()[1 - number],
    );
    (matches!(compare.pred, Predicate::Eq | Predicate::Ne)
        && matchers::int_constant(cx.context, other).is_some_and(|c| *c == BigInt::from(0)))
    .then_some((user, compare.pred))
}

fn only_compared_with_zero<X>(cx: &RewriteContext<'_, X>, result: ValueId) -> bool {
    matchers::data_uses(cx.context, result)
        .iter()
        .all(|&u| zero_comparison(cx, u).is_some())
}

fn replace<X>(cx: &mut RewriteContext<'_, X>, operation: OperationId, value: ValueId) {
    let result = cx.result(operation);
    cx.context.replace_uses_with(result, Some(value));
    cx.context.invalidate_operation(operation);
}

fn finish<X>(cx: &mut RewriteContext<'_, X>, b: &Builder, call: OperationId) {
    let joined = b.joined_reads(cx);
    let state = crate::mir::state::state_result(cx.context, call);
    cx.context.replace_uses_with(state, Some(joined));
    cx.context.invalidate_operation(call);
}

fn expand_equality<X>(
    cx: &mut RewriteContext<'_, X>,
    call: OperationId,
    sides: &[Side; 2],
    loads: &[Load],
) {
    let state = crate::mir::state::input_state(cx.context, call);
    let block = cx.block_of(call);
    let mut b = Builder::new(block, Some(call), state);
    let (lhs, rhs) = difference(cx, &mut b, sides, loads);
    let result = cx.result(call);
    let mut differs: Option<ValueId> = None;
    for operand in matchers::data_uses(cx.context, result).to_vec() {
        if let Some((user, predicate)) = zero_comparison(cx, operand) {
            let test = b.icmp(cx, predicate, lhs, rhs);
            replace(cx, user, test);
            continue;
        }
        let value = match differs {
            Some(value) => value,
            None => {
                let test = b.icmp(cx, Predicate::Ne, lhs, rhs);
                let value = b.op(cx, GenericOp::Zext, &I32, &[test], Fields::new());
                differs = Some(value);
                value
            }
        };
        cx.context.set_operand(operand, Some(value));
    }
    finish(cx, &b, call);
}

/// The loaded bytes as a big-endian number of type `ty`.
fn swapped<X>(
    cx: &mut RewriteContext<'_, X>,
    b: &mut Builder,
    side: &Side,
    load: Load,
    ty: &LlvmType,
) -> ValueId {
    let size = load.0;
    let mut value = b.load(cx, side, load);
    if size > 1 {
        let name = format!("llvm.bswap.i{}", size * 8);
        value = b.intrinsic(cx, &name, &LlvmType::Integer(size as u32 * 8), &[value]);
    }
    if LlvmType::Integer(size as u32 * 8) != *ty {
        value = b.op(cx, GenericOp::Zext, ty, &[value], Fields::new());
    }
    value
}

/// What the only user of a three-way result asks, as an unsigned comparison of the loaded
/// numbers: by the user's predicate and constant.
fn user_predicate_of(predicate: Predicate, constant: i64) -> Option<Predicate> {
    Some(match (predicate, constant) {
        (Predicate::Slt, 0) => Predicate::Ult,
        (Predicate::Sle, 0) => Predicate::Ule,
        (Predicate::Sgt, 0) => Predicate::Ugt,
        (Predicate::Sge, 0) => Predicate::Uge,
        (Predicate::Sgt, -1) => Predicate::Uge,
        (Predicate::Slt, 1) => Predicate::Ule,
        _ => return None,
    })
}

/// The only user of a three-way result and the comparison of the numbers it stands for: a signed
/// comparison with 0 (or -1 and 1, as instcombine writes some), or the sign bit shifted down.
fn user_predicate<X>(
    cx: &RewriteContext<'_, X>,
    result: ValueId,
) -> Option<(OperationId, Predicate)> {
    let uses = matchers::data_uses(cx.context, result);
    let [operand] = uses else { return None };
    let OperandOwner::Operation(user) = cx.context.operand(*operand).owner else {
        return None;
    };
    if cx.context.operand(*operand).number != 0 {
        return None;
    }
    let operands = cx.context.operation(user).operands();
    let constant = (operands.len() > 1)
        .then(|| {
            matchers::int_constant(cx.context, matchers::operand_value(cx.context, operands[1]))
        })
        .flatten()
        .and_then(|c| i64::try_from(c).ok());
    let opcode = cx.context.opcode(user);
    if opcode == GenericOp::Lshr.id() && constant == Some(31) {
        return Some((user, Predicate::Ult));
    }
    if opcode == GenericOp::Icmp.id()
        && let Some(constant) = constant
        && let GenericProps::Compare(compare) = matchers::generic(cx.context, user)
    {
        return user_predicate_of(compare.pred, constant).map(|p| (user, p));
    }
    None
}

/// LLVM's getMemCmpOneBlock.
fn expand_one_load<X>(
    cx: &mut RewriteContext<'_, X>,
    call: OperationId,
    sides: &[Side; 2],
    load: Load,
) {
    let state = crate::mir::state::input_state(cx.context, call);
    let block = cx.block_of(call);
    let mut b = Builder::new(block, Some(call), state);
    let size = load.0;
    let result = cx.result(call);
    if size <= 2 {
        let x = swapped(cx, &mut b, &sides[0], load, &I32);
        let y = swapped(cx, &mut b, &sides[1], load, &I32);
        let difference = b.op(cx, GenericOp::Sub, &I32, &[x, y], Fields::new());
        cx.context.replace_uses_with(result, Some(difference));
    } else {
        let ty = LlvmType::Integer(size as u32 * 8);
        let x = swapped(cx, &mut b, &sides[0], load, &ty);
        let y = swapped(cx, &mut b, &sides[1], load, &ty);
        if let Some((user, predicate)) = user_predicate(cx, result) {
            let mut test = b.icmp(cx, predicate, x, y);
            if cx.context.opcode(user) == GenericOp::Lshr.id() {
                test = b.op(cx, GenericOp::Zext, &I32, &[test], Fields::new());
            }
            replace(cx, user, test);
        } else {
            let name = format!("llvm.ucmp.i32.i{}", size * 8);
            let value = b.intrinsic(cx, &name, &I32, &[x, y]);
            cx.context.replace_uses_with(result, Some(value));
        }
    }
    finish(cx, &b, call);
}

/// LLVM's multi-block expansion: a block per load, from the call's on, each going to the next if
/// its pair is equal and else to `res_block`, which selects the result from the pair; the end
/// block takes 0 from the last.
fn expand_blocks<X>(
    cx: &mut RewriteContext<'_, X>,
    call: OperationId,
    sides: &[Side; 2],
    loads: &[Load],
) -> Result<(), String> {
    let block = cx.block_of(call);
    let (end, state) = cx.split_after(call, "endblock");
    let result = cx
        .context
        .add_argument(end, crate::mir::Type::Llvm(I32.mir_text()));
    let call_result = cx.result(call);
    cx.context.replace_uses_with(call_result, Some(result));
    let call_state = crate::mir::state::state_result(cx.context, call);
    let end_state = cx.context.block(end).arguments()[0];
    cx.context.replace_uses_with(call_state, Some(end_state));
    let width = loads.iter().map(|l| l.0).max().unwrap();
    let ty = LlvmType::Integer(width as u32 * 8);
    let mut blocks = vec![block];
    for _ in &loads[1..] {
        blocks.push(cx.new_block("loadbb"));
    }
    let selection = cx.new_block("res_block");
    for &new in blocks[1..].iter().chain([&selection]) {
        cx.move_block_before(new, end);
    }
    for (index, &load) in loads.iter().enumerate() {
        let current = blocks[index];
        let input = if index == 0 {
            state
        } else {
            cx.context.block(current).arguments()[0]
        };
        let mut b = Builder::new(current, None, input);
        let last = index == loads.len() - 1;
        let following = if last { end } else { blocks[index + 1] };
        if load.0 == 1 {
            let x = swapped(cx, &mut b, &sides[0], load, &I32);
            let y = swapped(cx, &mut b, &sides[1], load, &I32);
            let difference = b.op(cx, GenericOp::Sub, &I32, &[x, y], Fields::new());
            let joined = b.joined_reads(cx);
            if last {
                cx.branch(current, None, &[(end, &[joined, difference])], None)?;
            } else {
                let zero = b.int(cx, &I32, 0);
                let differs = b.icmp(cx, Predicate::Ne, difference, zero);
                cx.branch(
                    current,
                    Some(differs),
                    &[(end, &[joined, difference]), (following, &[joined])],
                    None,
                )?;
            }
            continue;
        }
        let x = swapped(cx, &mut b, &sides[0], load, &ty);
        let y = swapped(cx, &mut b, &sides[1], load, &ty);
        let equal = b.icmp(cx, Predicate::Eq, x, y);
        let joined = b.joined_reads(cx);
        let onward: Vec<ValueId> = if last {
            vec![joined, b.int(cx, &I32, 0)]
        } else {
            vec![joined]
        };
        cx.branch(
            current,
            Some(equal),
            &[(following, &onward), (selection, &[joined, x, y])],
            None,
        )?;
    }
    let first = cx
        .context
        .add_argument(selection, crate::mir::Type::Llvm(ty.mir_text()));
    let second = cx
        .context
        .add_argument(selection, crate::mir::Type::Llvm(ty.mir_text()));
    let selection_state = cx.context.block(selection).arguments()[0];
    let b = Builder::new(selection, None, selection_state);
    let less = b.icmp(cx, Predicate::Ult, first, second);
    let minus_one = b.int(cx, &I32, -1);
    let one = b.int(cx, &I32, 1);
    let chosen = b.op(
        cx,
        GenericOp::Select,
        &I32,
        &[less, minus_one, one],
        Fields::new(),
    );
    cx.branch(selection, None, &[(end, &[selection_state, chosen])], None)?;
    cx.context.invalidate_operation(call);
    Ok(())
}

/// Expand one eligible library comparison after planning its complete loads.
fn rewrite_memcmp<X>(
    cx: &mut RewriteContext<'_, X>,
    call: OperationId,
    policy: &MemCmpPolicy,
) -> bool {
    let index = LlvmType::Integer(cx.layout.index_size_bits(0).unwrap_or(64) as u32);
    let pointer = LlvmType::Pointer { address_space: 0 };
    let prototype = LlvmType::Function {
        result: Box::new(I32),
        parameters: vec![pointer.clone(), pointer, index],
        variadic: false,
    };
    let Some(name) = library_function(cx.context, cx.data.as_ref(), cx.function, call, &prototype)
    else {
        return false;
    };
    let arguments = cx.call_arguments(call);
    let [first, second, length] = arguments[..] else {
        return false;
    };
    let Some(size) = matchers::int_constant(cx.context, length).and_then(|s| u64::try_from(s).ok())
    else {
        return false;
    };
    if size == 0 {
        return false;
    }
    let result = cx.result(call);
    let equality = name == "bcmp" || only_compared_with_zero(cx, result);
    let sizes = if equality {
        &policy.equality_sizes
    } else {
        &policy.three_way_sizes
    };
    let loads = load_sequence(size, sizes, policy, equality);
    if loads.is_empty() {
        return false;
    }
    let side = |cx: &RewriteContext<'_, X>, pointer: ValueId, argument: usize| Side {
        pointer,
        alignment: matchers::argument_alignment(cx.context, call, argument),
        constant: matchers::constant_source(cx.context, cx.data.as_ref(), &cx.layout, pointer, 0),
    };
    let sides = [side(cx, first, 0), side(cx, second, 1)];
    if equality {
        expand_equality(cx, call, &sides, &loads);
    } else if loads.len() == 1 {
        expand_one_load(cx, call, &sides, loads[0]);
    } else {
        expand_blocks(cx, call, &sides, &loads).expect("the block expansion");
    }
    true
}

/// The rule for `memcmp` and `bcmp` under `policy`, none where the policy allows no loads.
pub fn memcmp_rules<X: 'static>(policy: MemCmpPolicy) -> Vec<RewriteRule<X>> {
    if policy.max_loads == 0 {
        return Vec::new();
    }
    let policy = Rc::new(policy);
    vec![
        RewriteRule::new(move |cx, call| rewrite_memcmp(cx, call, &policy))
            .on_callees(&["memcmp", "bcmp"]),
    ]
}
