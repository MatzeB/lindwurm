//! Expand masked vector loads and stores in unscheduled generic MIR (Python's
//! `isel/masked_memory.py`).
//!
//! Runs before vector legalization, for targets without masked memory instructions, as LLVM's
//! ScalarizeMaskedMemIntrin does. Each `llvm.masked.load`/`store`/`gather`/`scatter` becomes
//! ordinary memory operations; a gather's or scatter's lanes take their own addresses:
//!
//! - with a mask of all ones, the vector load or store, or for a gather one load per lane, all
//!   from the call's state; for a scatter one store per lane;
//! - with a mask of all zeros (`zeroinitializer`, a vector of `false`) or an undefined one, no
//!   access: a load's or gather's result is its pass-through, as LLVM's InstSimplify and
//!   InstCombine fold them;
//! - with another constant mask, one scalar access per active lane;
//! - with a variable mask, a branch per lane around its scalar access. The block splits at the
//!   call; what depends on the call moves to the last join, and each join takes the state and, for
//!   a load, the lane's value as arguments.
//!
//! Lanes a mask turns off are not accessed: they may lie outside the object. A load's result
//! takes the pass-through operand there. A target keeps the calls it has instructions for
//! through its legality hook; a load or store with a mask of all ones becomes the plain vector
//! access without asking; under a mask of all zeros a call goes without asking as well.
//!
//! (Constant vector lanes are read from integer, pointer and zero constants; others are
//! extracted. `lower_masked_memory_masks` waits for vector legalization.)
use super::gather::form_gather;
use super::rewrite::builder::Const;
use super::rewrite::{RewriteContext, RewriteRule, matchers};
use crate::ir::{BlockId, OperandOwner, OperationId, ValueId};
use crate::isel::generic_build::{ResultType, anchored_properties, build_threaded};
use crate::mir::generic::Fields;
use crate::mir::state::{join_states, state_operand, state_result};
use crate::mir::{GenericOp, LlvmType, Type};
use num_bigint::BigInt;
use std::rc::Rc;

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum MaskedKind {
    Load,
    Store,
    Gather,
    Scatter,
}

/// What a legality hook decides on: the kind of call, the vector it loads or stores, and the
/// alignment it promises, 1 where it gives none; for a gather or scatter, that of each lane.
#[derive(Clone, Debug)]
pub struct MaskedAccess {
    pub kind: MaskedKind,
    pub ty: LlvmType,
    pub align: u64,
}

/// True where the target takes the call as it is.
pub type MaskedMemoryLegality = dyn Fn(&MaskedAccess) -> bool;

const KINDS: [(&str, MaskedKind); 4] = [
    ("llvm.masked.load.", MaskedKind::Load),
    ("llvm.masked.store.", MaskedKind::Store),
    ("llvm.masked.gather.", MaskedKind::Gather),
    ("llvm.masked.scatter.", MaskedKind::Scatter),
];

/// The kind of masked memory intrinsic the call calls, if any.
pub fn masked_kind<X>(cx: &RewriteContext<'_, X>, call: OperationId) -> Option<MaskedKind> {
    masked_kind_in(cx.context, call)
}

/// [`masked_kind`] for a context alone.
pub fn masked_kind_in(context: &crate::mir::Context, call: OperationId) -> Option<MaskedKind> {
    if context.opcode(call) != GenericOp::BuiltinCall.id() {
        return None;
    }
    let target = matchers::builtin_record(context, call)?.callee_name.clone();
    KINDS
        .iter()
        .find(|(prefix, _)| target.starts_with(prefix))
        .map(|&(_, kind)| kind)
}

pub struct MaskedParts {
    pub stored: Option<ValueId>,
    pub pointer: ValueId,
    pub align: Option<i64>,
    pub mask: ValueId,
    pub passthru: Option<ValueId>,
    pub ty: LlvmType,
}

/// The stored value, pointer, alignment (none where the call gives none), mask, pass-through and
/// vector type of a masked load or store. LLVM 21 passes the alignment as an argument; later
/// versions as an attribute. A gather's or scatter's pointer is a vector, one per lane.
pub fn masked_parts<X>(
    cx: &RewriteContext<'_, X>,
    call: OperationId,
) -> Result<MaskedParts, String> {
    let arguments = cx.call_arguments(call);
    let name = cx.callee_name(call).unwrap_or_default();
    let (stored, pointer, mut rest, passthru, ty);
    if name.starts_with("llvm.masked.store.") || name.starts_with("llvm.masked.scatter.") {
        stored = Some(arguments[0]);
        pointer = arguments[1];
        rest = arguments[2..].to_vec();
        passthru = None;
        ty = cx.value_type(arguments[0]);
    } else {
        stored = None;
        pointer = arguments[0];
        rest = arguments[1..].to_vec();
        passthru = rest.pop();
        ty = cx.value_type(cx.result(call));
    }
    let (align, mask) = if rest.len() == 2 {
        let align = matchers::int_constant(cx.context, rest[0])
            .and_then(|a| i64::try_from(a).ok())
            .ok_or("Masked memory alignment must be constant")?;
        (Some(align), rest[1])
    } else {
        (None, rest[0])
    };
    if !matches!(ty, LlvmType::Vector { .. }) {
        return Err("a vector type".into());
    }
    Ok(MaskedParts {
        stored,
        pointer,
        align,
        mask,
        passthru,
        ty,
    })
}

fn zero_of(ty: &LlvmType) -> Const {
    match ty {
        LlvmType::Integer(_) => Const::Int(ty.clone(), BigInt::from(0)),
        LlvmType::Pointer { .. } => Const::Null(ty.clone()),
        _ => Const::Float(ty.clone(), "0x0p+0".into()),
    }
}

fn vector_element(ty: &LlvmType) -> (&LlvmType, usize) {
    match ty {
        LlvmType::Vector { count, element, .. } => (element, *count as usize),
        _ => panic!("a vector type"),
    }
}

/// Emits the accesses of one masked call's lanes, each where it is put.
struct Lanes {
    stored: Option<ValueId>,
    pointer: ValueId,
    /// A gather or scatter: each lane has its own address.
    scattered: bool,
    mask: ValueId,
    passthru: Option<ValueId>,
    ty: LlvmType,
    size: u64,
    align: i64,
}

impl Lanes {
    fn new<X>(cx: &RewriteContext<'_, X>, call: OperationId) -> Result<Self, String> {
        let parts = masked_parts(cx, call)?;
        let (element, _) = vector_element(&parts.ty);
        if matches!(element, LlvmType::Integer(bits) if bits % 8 != 0) {
            return Err("Masked memory lanes must be whole bytes".into());
        }
        let llvm = element.to_llvm().ok_or("an element type")?;
        let size = cx.layout.store_size(&llvm).map_err(|e| format!("{e:?}"))?;
        Ok(Self {
            stored: parts.stored,
            pointer: parts.pointer,
            scattered: matches!(cx.value_type(parts.pointer), LlvmType::Vector { .. }),
            mask: parts.mask,
            passthru: parts.passthru,
            ty: parts.ty,
            size,
            // Without an alignment argument, nothing is promised.
            align: parts.align.filter(|&a| a != 0).unwrap_or(1),
        })
    }

    /// The value of a pure operation of the call's neighborhood, or what it simplifies to
    /// (Python's `build_value()`): in front of `before`, else at the end of `block`.
    fn value<X>(
        &self,
        cx: &mut RewriteContext<'_, X>,
        block: BlockId,
        op: GenericOp,
        ty: &LlvmType,
        inputs: &[ValueId],
        before: Option<OperationId>,
    ) -> ValueId {
        let (block, properties) = placed(cx, block, op, Fields::new(), before);
        cx.build_value(block, op, ty, inputs, properties)
    }

    /// Make an operation of the call's neighborhood: in front of `before`, else at the end of
    /// `block`.
    // Python's parameters.
    #[allow(clippy::too_many_arguments)]
    fn emit<X>(
        &self,
        cx: &mut RewriteContext<'_, X>,
        block: BlockId,
        op: GenericOp,
        ty: Option<&LlvmType>,
        inputs: &[ValueId],
        state: Option<ValueId>,
        align: Option<i64>,
        before: Option<OperationId>,
    ) -> OperationId {
        let fields = match align {
            Some(align) => Fields::new().align(align),
            None => Fields::new(),
        };
        let (block, properties) = placed(cx, block, op, fields, before);
        let operation = build_threaded(
            cx.context,
            block,
            op,
            ty.map(|ty| ty.result_type()),
            inputs,
            state,
            properties,
        );
        crate::isel::calls::specialize_call(cx.context, cx.data.as_ref(), operation)
            .expect("a call");
        operation
    }

    fn constant<X>(
        &self,
        cx: &mut RewriteContext<'_, X>,
        _block: BlockId,
        constant: Const,
        before: Option<OperationId>,
    ) -> ValueId {
        match before {
            Some(_anchor) => {
                crate::isel::generic_build::build_constant(cx.context, cx.function, &constant)
            }
            None => crate::isel::generic_build::build_constant(cx.context, cx.function, &constant),
        }
    }

    /// Lane `number` of `value`: a constant's lane is a constant (Queens' stored ones,
    /// pass-through values), else an extraction.
    fn lane<X>(
        &self,
        cx: &mut RewriteContext<'_, X>,
        block: BlockId,
        value: ValueId,
        number: usize,
        before: Option<OperationId>,
    ) -> ValueId {
        let vector_type = cx.value_type(value);
        let (element, _) = vector_element(&vector_type);
        let element = element.clone();
        if matchers::matches(cx.context, value, &[GenericOp::Poison, GenericOp::Undef]) {
            return self.constant(cx, block, Const::Poison(element), before);
        }
        if matchers::matches(cx.context, value, &[GenericOp::Constant]) {
            if matchers::is_zeroinitializer(cx.context, value) {
                return self.constant(cx, block, zero_of(&element), before);
            }
            if let Some((_, text)) = matchers::vector_constant_lane(cx.context, value, number) {
                let constant = match (&element, text.as_str()) {
                    (_, "poison") => Some(Const::Poison(element.clone())),
                    (_, "undef") => Some(Const::Undef(element.clone())),
                    (LlvmType::Pointer { .. }, "null") => Some(Const::Null(element.clone())),
                    (LlvmType::Integer(1), "true") => {
                        Some(Const::Int(element.clone(), BigInt::from(1)))
                    }
                    (LlvmType::Integer(1), "false") => {
                        Some(Const::Int(element.clone(), BigInt::from(0)))
                    }
                    (LlvmType::Integer(_), number) => number
                        .parse::<BigInt>()
                        .ok()
                        .map(|v| Const::Int(element.clone(), v)),
                    _ => None,
                };
                if let Some(constant) = constant {
                    return self.constant(cx, block, constant, before);
                }
            }
        }
        let index = self.constant(
            cx,
            block,
            Const::Int(LlvmType::Integer(32), BigInt::from(number)),
            before,
        );
        self.value(
            cx,
            block,
            GenericOp::ExtractElement,
            &element,
            &[value, index],
            before,
        )
    }

    /// Lane `number`'s access in `block`: the state after it and, for a load, the value.
    fn access<X>(
        &self,
        cx: &mut RewriteContext<'_, X>,
        block: BlockId,
        number: usize,
        state: ValueId,
        before: Option<OperationId>,
    ) -> (ValueId, Option<ValueId>) {
        let mut offset = number as u64 * self.size;
        let mut address = self.pointer;
        if self.scattered {
            // Every lane's address has the call's alignment.
            address = self.lane(cx, block, self.pointer, number, before);
            offset = 0;
        } else if offset != 0 {
            let ty = cx.value_type(address);
            let LlvmType::Pointer { address_space } = ty else {
                panic!("a pointer");
            };
            let bits = cx.layout.index_size_bits(address_space).unwrap_or(64) as u32;
            let index = self.constant(
                cx,
                block,
                Const::Int(LlvmType::Integer(bits), BigInt::from(offset)),
                before,
            );
            address = self.value(cx, block, GenericOp::PtrAdd, &ty, &[address, index], before);
        }
        let align = if offset != 0 {
            gcd(self.align as u64, offset) as i64
        } else {
            self.align
        };
        let (element, _) = vector_element(&self.ty);
        let element = element.clone();
        if let Some(stored) = self.stored {
            let value = self.lane(cx, block, stored, number, before);
            let store = self.emit(
                cx,
                block,
                GenericOp::Store,
                None,
                &[value, address],
                Some(state),
                Some(align),
                before,
            );
            return (cx.context.operation(store).results()[0], None);
        }
        let load = self.emit(
            cx,
            block,
            GenericOp::Load,
            Some(&element),
            &[address],
            Some(state),
            Some(align),
            before,
        );
        let results = cx.context.operation(load).results().to_vec();
        (results[1], Some(results[0]))
    }

    /// A load's value of a lane the mask turns off.
    fn skipped<X>(
        &self,
        cx: &mut RewriteContext<'_, X>,
        block: BlockId,
        number: usize,
        before: Option<OperationId>,
    ) -> ValueId {
        let passthru = self.passthru.expect("a pass-through");
        self.lane(cx, block, passthru, number, before)
    }

    fn vector<X>(
        &self,
        cx: &mut RewriteContext<'_, X>,
        block: BlockId,
        lanes: &[ValueId],
        before: Option<OperationId>,
        ty: Option<&LlvmType>,
    ) -> ValueId {
        let ty = ty.unwrap_or(&self.ty).clone();
        let mut result = self.constant(cx, block, Const::Poison(ty.clone()), before);
        for (number, &lane) in lanes.iter().enumerate() {
            if matchers::matches(cx.context, lane, &[GenericOp::Poison]) {
                continue;
            }
            let index = self.constant(
                cx,
                block,
                Const::Int(LlvmType::Integer(32), BigInt::from(number)),
                before,
            );
            result = self.value(
                cx,
                block,
                GenericOp::InsertElement,
                &ty,
                &[result, lane, index],
                before,
            );
        }
        result
    }
}

fn gcd(a: u64, b: u64) -> u64 {
    if b == 0 { a } else { gcd(b, a % b) }
}

fn finish<X>(
    cx: &mut RewriteContext<'_, X>,
    call: OperationId,
    state: ValueId,
    value: Option<ValueId>,
) {
    let old_state = state_result(cx.context, call);
    cx.context.replace_uses_with(old_state, Some(state));
    if let Some(value) = value {
        let result = cx.result(call);
        cx.context.replace_uses_with(result, Some(value));
    }
    cx.context.invalidate_operation(call);
}

/// The lanes of a constant mask, None for a variable one. A `zeroinitializer` or undefined mask
/// turns every lane off, as LLVM's `maskIsAllZeroOrUndef()` takes it.
fn constant_mask<X>(cx: &RewriteContext<'_, X>, mask: ValueId) -> Option<Vec<bool>> {
    if (matchers::matches(cx.context, mask, &[GenericOp::Constant])
        && matchers::is_zeroinitializer(cx.context, mask))
        || matchers::matches(cx.context, mask, &[GenericOp::Poison, GenericOp::Undef])
    {
        let LlvmType::Vector { count, .. } = cx.value_type(mask) else {
            panic!("a vector mask");
        };
        return Some(vec![false; count as usize]);
    }
    if !matchers::matches(cx.context, mask, &[GenericOp::Constant]) {
        return None;
    }
    matchers::int_lanes(cx.context, mask)?
        .into_iter()
        .map(|lane| match lane {
            matchers::IntLane::Value(v) => Some(v != 0),
            _ => None,
        })
        .collect()
}

/// Build a sole consumer's lane permutation directly, rather than a sparse vector followed by a
/// shuffle. Scalar loads keep their order.
fn compact_load<X>(
    cx: &mut RewriteContext<'_, X>,
    call: OperationId,
    lanes: &Lanes,
    values: &[ValueId],
) -> bool {
    let result = cx.result(call);
    let uses = matchers::data_uses(cx.context, result).to_vec();
    let [use_] = uses[..] else {
        return false;
    };
    let OperandOwner::Operation(shuffle) = cx.context.operand(use_).owner else {
        return false;
    };
    if cx.context.operand(use_).number != 0
        || cx.context.opcode(shuffle) != GenericOp::ShuffleVector.id()
    {
        return false;
    }
    let shuffled = cx.result(shuffle);
    let Some(mask) = matchers::vector_mask(cx.context, shuffled) else {
        return false;
    };
    if mask
        .iter()
        .any(|lane| lane.is_none_or(|i| i >= values.len()))
    {
        return false;
    }
    let ty = cx.value_type(shuffled);
    let selected: Vec<ValueId> = mask.iter().map(|lane| values[lane.unwrap()]).collect();
    let block = cx.block_of(call);
    let vector = lanes.vector(cx, block, &selected, Some(call), Some(&ty));
    cx.context.replace_uses_with(shuffled, Some(vector));
    cx.context.invalidate_operation(shuffle);
    true
}

fn expand_constant<X>(
    cx: &mut RewriteContext<'_, X>,
    call: OperationId,
    lanes: &Lanes,
    mask: &[bool],
) {
    let block = cx.block_of(call);
    let mut state = matchers::operand_value(cx.context, state_operand(cx.context, call));
    if !mask.iter().any(|&m| m) {
        // No lane is accessed: a load is its pass-through, a store nothing.
        let value = if lanes.stored.is_some() {
            None
        } else {
            lanes.passthru
        };
        finish(cx, call, state, value);
        return;
    }
    if mask.iter().all(|&m| m) && lanes.scattered && lanes.stored.is_none() {
        // A gather of every lane: the lanes are independent of each other.
        let mut afters = Vec::new();
        let mut values = Vec::new();
        for number in 0..mask.len() {
            let (after, value) = lanes.access(cx, block, number, state, Some(call));
            afters.push(after);
            values.push(value.expect("a loaded value"));
        }
        let joined = join_states(cx.context, block, &afters, Some(state));
        let vector = lanes.vector(cx, block, &values, Some(call), None);
        finish(cx, call, joined, Some(vector));
        return;
    }
    if mask.iter().all(|&m| m) && !lanes.scattered {
        // The whole vector: legalization splits it as any other.
        let access = if let Some(stored) = lanes.stored {
            lanes.emit(
                cx,
                block,
                GenericOp::Store,
                None,
                &[stored, lanes.pointer],
                Some(state),
                Some(lanes.align),
                Some(call),
            )
        } else {
            lanes.emit(
                cx,
                block,
                GenericOp::Load,
                Some(&lanes.ty),
                &[lanes.pointer],
                Some(state),
                Some(lanes.align),
                Some(call),
            )
        };
        let results = cx.context.operation(access).results().to_vec();
        let value = if lanes.stored.is_some() {
            None
        } else {
            Some(results[0])
        };
        finish(cx, call, *results.last().unwrap(), value);
        return;
    }
    let mut values: Vec<ValueId> = Vec::new();
    for (number, &active) in mask.iter().enumerate() {
        let value;
        if active {
            let (after, loaded) = lanes.access(cx, block, number, state, Some(call));
            state = after;
            value = loaded;
        } else {
            value = if lanes.stored.is_some() {
                None
            } else {
                Some(lanes.skipped(cx, block, number, Some(call)))
            };
        }
        if let Some(value) = value {
            values.push(value);
        }
    }
    let compact = lanes.stored.is_none() && compact_load(cx, call, lanes, &values);
    let result = if lanes.stored.is_some() || compact {
        None
    } else {
        Some(lanes.vector(cx, block, &values, Some(call), None))
    };
    finish(cx, call, state, result);
}

fn expand_variable<X>(
    cx: &mut RewriteContext<'_, X>,
    call: OperationId,
    lanes: &Lanes,
) -> Result<(), String> {
    let block = cx.block_of(call);
    let (final_block, mut state) = cx.split_after(call, "masked.end");
    let mut current = block;
    let mut values: Vec<ValueId> = Vec::new();
    let mut new_blocks: Vec<BlockId> = Vec::new();
    let (element, count) = vector_element(&lanes.ty);
    let element = element.clone();
    let i1 = LlvmType::Integer(1);
    for number in 0..count {
        let last = number == count - 1;
        let join = if last {
            final_block
        } else {
            cx.new_block(&format!("masked.next{number}"))
        };
        let lane_value = lanes.stored.is_none().then(|| {
            cx.context
                .add_argument(join, Type::Llvm(element.mir_text()))
        });
        let access = cx.new_block(&format!("masked.lane{number}"));
        let bit = lanes.lane(cx, current, lanes.mask, number, None);
        let frozen = lanes.emit(
            cx,
            current,
            GenericOp::Freeze,
            Some(&i1),
            &[bit],
            None,
            None,
            None,
        );
        let bit = cx.result(frozen);
        let branch = lanes.emit(cx, current, GenericOp::Br, None, &[bit], None, None, None);
        let skipped: Vec<ValueId> = if lanes.stored.is_none() {
            vec![lanes.skipped(cx, current, number, Some(branch))]
        } else {
            Vec::new()
        };
        cx.context.add_successor(current, access, &[state]);
        let mut onward = vec![state];
        onward.extend(skipped);
        cx.context.add_successor(current, join, &onward);
        let access_state = cx.context.block(access).arguments()[0];
        let (lane_state, loaded) = lanes.access(cx, access, number, access_state, None);
        lanes.emit(cx, access, GenericOp::Br, None, &[], None, None, None);
        let mut back = vec![lane_state];
        back.extend(loaded);
        cx.context.add_successor(access, join, &back);
        new_blocks.push(access);
        if !last {
            new_blocks.push(join);
        }
        values.extend(lane_value);
        state = cx.context.block(join).arguments()[0];
        current = join;
    }
    let result = if lanes.stored.is_none() {
        let first = cx.context.block(final_block).operations().first().copied();
        Some(lanes.vector(cx, final_block, &values, first, None))
    } else {
        None
    };
    let final_state = cx.context.block(final_block).arguments()[0];
    finish(cx, call, final_state, result);
    let mut previous = block;
    for new in new_blocks {
        cx.context.move_block_after(new, previous);
        previous = new;
    }
    Ok(())
}

/// Keep target-legal accesses; expand the rest without touching masked lanes.
fn rewrite_masked_memory<X>(
    cx: &mut RewriteContext<'_, X>,
    call: OperationId,
    legal: &MaskedMemoryLegality,
    kind: MaskedKind,
) -> bool {
    let lanes = Lanes::new(cx, call).expect("a masked access");
    if !matchers::call_view(cx.context, call)
        .expect("a call")
        .bundles
        .is_empty()
    {
        panic!("Masked memory with operand bundles is not supported");
    }
    let mask = constant_mask(cx, lanes.mask);
    // The plain vector access, or none at all: neither needs the target.
    let plain = mask
        .as_ref()
        .is_some_and(|m| !m.iter().any(|&b| b) || (m.iter().all(|&b| b) && !lanes.scattered));
    if !plain
        && legal(&MaskedAccess {
            kind,
            ty: lanes.ty.clone(),
            align: lanes.align as u64,
        })
    {
        let Some(mask) = &mask else {
            return false;
        };
        if kind != MaskedKind::Gather {
            return false;
        }
        if mask.iter().any(|&m| m) {
            let passthru = lanes.passthru.expect("a pass-through");
            form_gather(
                cx,
                call,
                lanes.pointer,
                lanes.align,
                lanes.mask,
                passthru,
                &lanes.ty,
            )
            .expect("a gather");
            return true;
        }
    }
    match mask {
        Some(mask) => expand_constant(cx, call, &lanes, &mask),
        None => expand_variable(cx, call, &lanes).expect("the lane branches"),
    }
    true
}

/// A rule per kind of masked memory intrinsic, keeping the accesses `legal` accepts.
pub fn masked_memory_rules<X: 'static>(legal: Rc<MaskedMemoryLegality>) -> Vec<RewriteRule<X>> {
    KINDS
        .iter()
        .map(|&(prefix, kind)| {
            let legal = legal.clone();
            RewriteRule::new(move |cx, call| rewrite_masked_memory(cx, call, legal.as_ref(), kind))
                .on_callee_prefixes(&[prefix])
        })
        .collect()
}

/// The position of the mask among the call's arguments: last of a store, in front of the
/// pass-through of a load.
fn mask_index<X>(cx: &RewriteContext<'_, X>, call: OperationId) -> usize {
    let stored = matches!(
        masked_kind(cx, call),
        Some(MaskedKind::Store | MaskedKind::Scatter)
    );
    cx.call_arguments(call).len() - if stored { 1 } else { 2 }
}

/// LLVM's intrinsic name mangling of a type: `v8f32`, `v4i64`, `v4p0`.
fn type_name(ty: &LlvmType) -> String {
    match ty {
        LlvmType::Vector { count, element, .. } => format!("v{count}{}", type_name(element)),
        LlvmType::Integer(bits) => format!("i{bits}"),
        LlvmType::Pointer { address_space } => format!("p{address_space}"),
        LlvmType::Float => "f32".into(),
        LlvmType::Double => "f64".into(),
        other => panic!("No intrinsic name for {other}"),
    }
}

/// The name and function type of masked call `call` with data of `ty`, a mask of type `mask`
/// and, for a gather or scatter, pointers of type `pointer`; the other parameters keep theirs.
pub fn masked_signature<X>(
    cx: &RewriteContext<'_, X>,
    call: OperationId,
    ty: &LlvmType,
    mask: &LlvmType,
    pointer: Option<&LlvmType>,
) -> (String, LlvmType) {
    let kind = masked_kind(cx, call).expect("a masked call");
    let Some(crate::mir::Type::Llvm(text)) =
        matchers::call_view(cx.context, call).map(|v| v.function_type.clone())
    else {
        panic!("a function type");
    };
    let LlvmType::Function {
        mut parameters,
        variadic,
        ..
    } = LlvmType::from_mir_text(&text)
    else {
        panic!("a function type");
    };
    let stored = matches!(kind, MaskedKind::Store | MaskedKind::Scatter);
    let address = if stored {
        parameters[0] = ty.clone();
        1
    } else {
        *parameters.last_mut().unwrap() = ty.clone();
        0
    };
    if let Some(pointer) = pointer {
        parameters[address] = pointer.clone();
    }
    parameters[mask_index(cx, call)] = mask.clone();
    let name = format!(
        "llvm.masked.{}.{}.{}",
        match kind {
            MaskedKind::Load => "load",
            MaskedKind::Store => "store",
            MaskedKind::Gather => "gather",
            MaskedKind::Scatter => "scatter",
        },
        type_name(ty),
        type_name(&parameters[address])
    );
    let result = if stored { LlvmType::Void } else { ty.clone() };
    (
        name,
        LlvmType::Function {
            result: Box::new(result),
            parameters,
            variadic,
        },
    )
}

/// Make masked call `call` read `mask`, an integer mask after mask lowering, and name the
/// intrinsic of that type.
pub fn set_masked_mask<X>(cx: &mut RewriteContext<'_, X>, call: OperationId, mask: ValueId) {
    let parts = masked_parts(cx, call).expect("a masked call");
    let (name, function_type) = masked_signature(cx, call, &parts.ty, &cx.value_type(mask), None);
    let slot = cx.context.operation(call).operands()[mask_index(cx, call)];
    cx.context.set_operand(slot, Some(mask));
    cx.declare_function(&name, &function_type);
    if let Some(props) = cx
        .context
        .properties_mut::<crate::mir::OperationProperties>(call)
        && let crate::mir::generic::GenericProps::BuiltinCall(record) = &mut props.generic
    {
        record.callee_name = name;
        record.function_type = Type::Llvm(function_type.mir_text());
    }
}

/// After `lower_vector_masks()`: give the masked calls left with a constant `<N x i1>` mask its
/// lanes as integers of the data's width, and expand those whose variable mask stayed `<N x i1>`,
/// as the mask pass leaves a group whose other readers go lane by lane. A gather left with an
/// integer mask becomes `g.gather`.
pub fn lower_masked_memory_masks<X>(cx: &mut RewriteContext<'_, X>) -> Result<bool, String> {
    let mut changed = false;
    let calls: Vec<OperationId> = cx
        .blocks()
        .into_iter()
        .flat_map(|b| cx.context.block(b).operations().to_vec())
        .filter(|&op| masked_kind(cx, op).is_some())
        .collect();
    for call in calls {
        let parts = masked_parts(cx, call)?;
        let mask_type = cx.value_type(parts.mask);
        let (element, _) = vector_element(&parts.ty);
        if !matches!(&mask_type, LlvmType::Vector { element, .. } if **element == LlvmType::Integer(1))
        {
            continue;
        }
        changed = true;
        let Some(lanes) = constant_mask(cx, parts.mask) else {
            let lanes = Lanes::new(cx, call)?;
            expand_variable(cx, call, &lanes)?;
            continue;
        };
        if !lanes.iter().any(|&l| l) {
            let parts = Lanes::new(cx, call)?;
            expand_constant(cx, call, &parts, &lanes);
            continue;
        }
        let data_bits = cx
            .layout
            .store_size(&element.to_llvm().ok_or("a data type")?)
            .map_err(|e| format!("{e:?}"))? as u32
            * 8;
        let total = lanes.len();
        let text: Vec<String> = lanes
            .iter()
            .map(|&active| format!("i{data_bits} {}", if active { "-1" } else { "0" }))
            .collect();
        let integer_type = LlvmType::Vector {
            count: total as u64,
            scalable: false,
            element: Box::new(LlvmType::Integer(data_bits)),
        };
        let integer = crate::isel::generic_build::build_constant(
            cx.context,
            cx.function,
            &Const::Text(integer_type, format!("<{}>", text.join(", "))),
        );
        set_masked_mask(cx, call, integer);
    }
    let gathers: Vec<OperationId> = cx
        .blocks()
        .into_iter()
        .flat_map(|b| cx.context.block(b).operations().to_vec())
        .filter(|&op| masked_kind(cx, op) == Some(MaskedKind::Gather))
        .collect();
    for call in gathers {
        let parts = masked_parts(cx, call)?;
        let passthru = parts.passthru.ok_or("a gather has a pass-through")?;
        form_gather(
            cx,
            call,
            parts.pointer,
            parts.align.unwrap_or(1),
            parts.mask,
            passthru,
            &parts.ty,
        )?;
        changed = true;
    }
    Ok(changed)
}

/// The block an operation of the call's neighborhood goes in, and its record: in front of
/// `before` a piece of that operation's, else at the end of `block`.
fn placed<X>(
    cx: &RewriteContext<'_, X>,
    block: BlockId,
    op: GenericOp,
    fields: Fields,
    before: Option<OperationId>,
) -> (BlockId, crate::mir::generic::GenericProps) {
    match before {
        Some(anchor) => (
            cx.block_of(anchor),
            anchored_properties(cx.context, op, anchor, fields).expect("a well-formed record"),
        ),
        None => (
            block,
            crate::mir::generic::generic_properties(op, fields).expect("a well-formed record"),
        ),
    }
}
