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
//! through its legality hook. A load or store of an odd number of lanes is first asked for
//! widened to the next power of two (`widen`), the added lanes masked off, as LLVM's type
//! legalization widens one. A load or store with a mask of all ones becomes the plain vector
//! access without asking; under a mask of all zeros a call goes without asking as well.
//!
//! (Constant vector lanes are read from integer, pointer and zero constants; others are
//! extracted. `lower_masked_memory_masks` waits for vector legalization.)
use super::gather::{form_gather, form_scatter};
use super::rewrite::builder::Const;
use super::rewrite::{RewriteContext, RewriteRule, matchers};
use crate::ir::{BlockId, OperandId, OperandOwner, OperationId, ValueId};
use crate::isel::generic_build::{ResultType, build, build_constant, build_poison, build_values};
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
    /// Asked for a load or store of an odd number of lanes, widened to the next power of two with
    /// the added lanes masked off (`widen`).
    pub widened: bool,
    /// The lanes of a widened access's constant mask, the added ones off; `None` for a variable
    /// mask or an access not widened.
    pub mask: Option<Vec<bool>>,
    /// For a widened load with a constant mask, the bytes of the largest complete tiling its active
    /// lanes take part in, as the combine of `loaded_bytes` reads one once they are expanded; 0 for
    /// none.
    pub byte_tiling: usize,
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
        let size = cx
            .layout
            .store_size(&llvm.types, llvm.get())
            .map_err(|e| format!("{e:?}"))?;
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

    /// Lane `number` of `value`: a constant's lane is a constant (Queens' stored ones,
    /// pass-through values), else an extraction.
    fn lane<X>(
        &self,
        cx: &mut RewriteContext<'_, X>,
        block: BlockId,
        value: ValueId,
        number: usize,
    ) -> ValueId {
        let vector_type = cx.value_type(value);
        let (element, _) = vector_element(&vector_type);
        let element = element.clone();
        if matchers::matches(cx.context, value, &[GenericOp::Poison, GenericOp::Undef]) {
            return crate::isel::generic_build::build_constant(
                cx.context,
                cx.function,
                &Const::Poison(element),
            );
        }
        if matchers::matches(cx.context, value, &[GenericOp::Constant]) {
            if matchers::is_zeroinitializer(cx.context, value) {
                return crate::isel::generic_build::build_constant(
                    cx.context,
                    cx.function,
                    &zero_of(&element),
                );
            }
            // Any lane of a written-out vector is a constant, floating ones too.
            if let Some(constant) = matchers::vector_constant_lane(cx.context, value, number)
                .and_then(|(_, text)| crate::isel::constant_expr::operand_const(&element, &text))
            {
                return crate::isel::generic_build::build_constant(
                    cx.context,
                    cx.function,
                    &constant,
                );
            }
        }
        let index = crate::isel::generic_build::build_constant(
            cx.context,
            cx.function,
            &Const::Int(LlvmType::Integer(32), BigInt::from(number)),
        );
        cx.build_value(
            block,
            GenericOp::ExtractElement,
            &element,
            &[value, index],
            crate::mir::generic::Plain,
        )
    }

    /// Lane `number`'s access in `block`: the state after it and, for a load, the value.
    fn access<X>(
        &self,
        cx: &mut RewriteContext<'_, X>,
        block: BlockId,
        number: usize,
        state: ValueId,
    ) -> (ValueId, Option<ValueId>) {
        let mut offset = number as u64 * self.size;
        let mut address = self.pointer;
        if self.scattered {
            // Every lane's address has the call's alignment.
            address = self.lane(cx, block, self.pointer, number);
            offset = 0;
        } else if offset != 0 {
            let ty = cx.value_type(address);
            let LlvmType::Pointer { address_space } = ty else {
                panic!("a pointer");
            };
            let bits = cx.layout.index_size_bits(address_space).unwrap_or(64) as u32;
            let index = crate::isel::generic_build::build_constant(
                cx.context,
                cx.function,
                &Const::Int(LlvmType::Integer(bits), BigInt::from(offset)),
            );
            address = cx.build_value(
                block,
                GenericOp::PtrAdd,
                &ty,
                &[address, index],
                crate::mir::generic::Plain,
            );
        }
        let align = if offset != 0 {
            gcd(self.align as u64, offset) as i64
        } else {
            self.align
        };
        let (element, _) = vector_element(&self.ty);
        let element = element.clone();
        if let Some(stored) = self.stored {
            let value = self.lane(cx, block, stored, number);
            let outgoing = build_values(
                cx.context,
                block,
                GenericOp::Store,
                [Type::State],
                &[value, address, state],
                crate::mir::generic::Store {
                    align,
                    ..crate::mir::generic::Store::new()
                },
            )[0];
            return (outgoing, None);
        }
        let [value, outgoing] = build_values(
            cx.context,
            block,
            GenericOp::Load,
            [(&element).result_type(), Type::State],
            &[address, state],
            crate::mir::generic::Load {
                align,
                ..crate::mir::generic::Load::new()
            },
        )[..] else {
            unreachable!("a load's value and state")
        };
        (outgoing, Some(value))
    }

    /// A load's value of a lane the mask turns off.
    fn skipped<X>(&self, cx: &mut RewriteContext<'_, X>, block: BlockId, number: usize) -> ValueId {
        let passthru = self.passthru.expect("a pass-through");
        self.lane(cx, block, passthru, number)
    }

    fn vector<X>(
        &self,
        cx: &mut RewriteContext<'_, X>,
        block: BlockId,
        lanes: &[ValueId],
        ty: Option<&LlvmType>,
    ) -> ValueId {
        let ty = ty.unwrap_or(&self.ty).clone();
        let mut result = crate::isel::generic_build::build_constant(
            cx.context,
            cx.function,
            &Const::Poison(ty.clone()),
        );
        for (number, &lane) in lanes.iter().enumerate() {
            if matchers::matches(cx.context, lane, &[GenericOp::Poison]) {
                continue;
            }
            let index = crate::isel::generic_build::build_constant(
                cx.context,
                cx.function,
                &Const::Int(LlvmType::Integer(32), BigInt::from(number)),
            );
            result = cx.build_value(
                block,
                GenericOp::InsertElement,
                &ty,
                &[result, lane, index],
                crate::mir::generic::Plain,
            );
        }
        result
    }
}

pub fn gcd(a: u64, b: u64) -> u64 {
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
pub fn constant_mask<X>(cx: &RewriteContext<'_, X>, mask: ValueId) -> Option<Vec<bool>> {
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

/// The pointer and active lanes of a masked load with a constant mask, None for any other operation.
pub fn constant_masked_load<X>(
    cx: &RewriteContext<'_, X>,
    operation: OperationId,
) -> Option<(ValueId, Vec<bool>)> {
    if masked_kind(cx, operation) != Some(MaskedKind::Load) {
        return None;
    }
    let parts = masked_parts(cx, operation).expect("a masked access");
    Some((parts.pointer, constant_mask(cx, parts.mask)?))
}

/// Expand masked load or store `call`, whose mask is constant (`<N x i1>` or integer lanes),
/// into accesses of its active lanes, as for a target that does not keep it.
pub fn expand_constant_masked<X>(
    cx: &mut RewriteContext<'_, X>,
    call: OperationId,
) -> Result<(), String> {
    let parts = masked_parts(cx, call)?;
    let active = constant_mask(cx, parts.mask).expect("a constant mask");
    let lanes = Lanes::new(cx, call)?;
    expand_constant(cx, call, &lanes, &active);
    Ok(())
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
    if cx.context.operand(use_).number() != 0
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
    let vector = lanes.vector(cx, block, &selected, Some(&ty));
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
            let (after, value) = lanes.access(cx, block, number, state);
            afters.push(after);
            values.push(value.expect("a loaded value"));
        }
        let joined = join_states(cx.context, block, &afters, Some(state));
        let vector = lanes.vector(cx, block, &values, None);
        finish(cx, call, joined, Some(vector));
        return;
    }
    if mask.iter().all(|&m| m) && !lanes.scattered {
        // The whole vector: legalization splits it as any other.
        let (outgoing, value) = if let Some(stored) = lanes.stored {
            let outgoing = build_values(
                cx.context,
                block,
                GenericOp::Store,
                [Type::State],
                &[stored, lanes.pointer, state],
                crate::mir::generic::Store {
                    align: lanes.align,
                    ..crate::mir::generic::Store::new()
                },
            )[0];
            (outgoing, None)
        } else {
            let [value, outgoing] = build_values(
                cx.context,
                block,
                GenericOp::Load,
                [(&lanes.ty).result_type(), Type::State],
                &[lanes.pointer, state],
                crate::mir::generic::Load {
                    align: lanes.align,
                    ..crate::mir::generic::Load::new()
                },
            )[..] else {
                unreachable!("a load's value and state")
            };
            (outgoing, Some(value))
        };
        finish(cx, call, outgoing, value);
        return;
    }
    let mut values: Vec<ValueId> = Vec::new();
    for (number, &active) in mask.iter().enumerate() {
        let value;
        if active {
            let (after, loaded) = lanes.access(cx, block, number, state);
            state = after;
            value = loaded;
        } else {
            value = if lanes.stored.is_some() {
                None
            } else {
                Some(lanes.skipped(cx, block, number))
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
        Some(lanes.vector(cx, block, &values, None))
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
            cx.new_block(format!("masked.next{number}"))
        };
        let lane_value = lanes.stored.is_none().then(|| {
            cx.context
                .add_argument(join, Type::Llvm(element.mir_text()))
        });
        let access = cx.new_block(format!("masked.lane{number}"));
        let bit = lanes.lane(cx, current, lanes.mask, number);
        let bit = cx.build_value(
            current,
            GenericOp::Freeze,
            &i1,
            &[bit],
            crate::mir::generic::Plain,
        );
        build(
            cx.context,
            current,
            GenericOp::Br,
            &[bit],
            crate::mir::generic::Branch::new(),
        );
        let skipped: Vec<ValueId> = if lanes.stored.is_none() {
            vec![lanes.skipped(cx, current, number)]
        } else {
            Vec::new()
        };
        cx.context.add_successor(current, access, &[state]);
        let mut onward = vec![state];
        onward.extend(skipped);
        cx.context.add_successor(current, join, &onward);
        let access_state = cx.context.block(access).arguments()[0];
        let (lane_state, loaded) = lanes.access(cx, access, number, access_state);
        build(
            cx.context,
            access,
            GenericOp::Br,
            &[],
            crate::mir::generic::Branch::new(),
        );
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
        Some(lanes.vector(cx, final_block, &values, None))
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

/// The lanes of `value`, or those of `other` after them, as `indices` choose them; `None` is an
/// undefined lane.
fn lanes_of<X>(
    cx: &mut RewriteContext<'_, X>,
    block: BlockId,
    value: ValueId,
    other: ValueId,
    indices: &[Option<usize>],
    ty: &LlvmType,
) -> ValueId {
    let text: Vec<String> = indices
        .iter()
        .map(|index| match index {
            Some(index) => format!("i32 {index}"),
            None => "i32 poison".into(),
        })
        .collect();
    let shuffle = build_constant(
        cx.context,
        cx.function,
        &Const::Text(
            vector_of(indices.len(), LlvmType::Integer(32)),
            format!("<{}>", text.join(", ")),
        ),
    );
    cx.build_value(
        block,
        GenericOp::ShuffleVector,
        ty,
        &[value, other, shuffle],
        crate::mir::generic::Plain,
    )
}

/// The integer a mask is a bitcast of, if any.
fn integer_mask<X>(cx: &RewriteContext<'_, X>, mask: ValueId) -> Option<ValueId> {
    if !matchers::matches(cx.context, mask, &[GenericOp::Bitcast]) {
        return None;
    }
    let source = matchers::input_value(cx.context, mask, 0);
    matches!(cx.value_type(source), LlvmType::Integer(_)).then_some(source)
}

fn vector_of(count: usize, element: LlvmType) -> LlvmType {
    LlvmType::Vector {
        count: count as u64,
        scalable: false,
        element: Box::new(element),
    }
}

/// Make a load or store of an odd number of lanes one of the next power of two, the added lanes
/// masked off, where the target takes that, as LLVM's type legalization widens a masked load or
/// store (`WidenVecRes_MLOAD`): the access stays that of the mask, and a load's lanes come out
/// through a shuffle that later ones may fold.
fn widen<X>(
    cx: &mut RewriteContext<'_, X>,
    call: OperationId,
    lanes: &Lanes,
    legal: &MaskedMemoryLegality,
    kind: MaskedKind,
    known: Option<&[bool]>,
) -> bool {
    let LlvmType::Vector {
        count,
        scalable: false,
        element,
    } = &lanes.ty
    else {
        return false;
    };
    let count = *count as usize;
    if !matches!(kind, MaskedKind::Load | MaskedKind::Store) || count.is_power_of_two() {
        return false;
    }
    let total = count.next_power_of_two();
    let wide = vector_of(total, (**element).clone());
    let bits = known.map(|known| {
        let mut bits = known.to_vec();
        bits.resize(total, false);
        bits
    });
    let byte_tiling = if bits.is_some() && kind == MaskedKind::Load {
        // Asked under the default proofs, whichever the target chooses.
        let chosen = std::mem::take(&mut cx.disambiguation);
        let tiling = super::loaded_bytes::masked_load_tiling(cx, call, 64);
        cx.disambiguation = chosen;
        tiling
    } else {
        0
    };
    if !legal(&MaskedAccess {
        kind,
        ty: wide.clone(),
        align: lanes.align as u64,
        widened: true,
        mask: bits.clone(),
        byte_tiling,
    }) {
        return false;
    }
    let block = cx.block_of(call);
    // Lane `count` is the first of the second operand: false for the mask.
    let indices: Vec<_> = (0..total).map(|lane| Some(lane.min(count))).collect();
    let i1 = LlvmType::Integer(1);
    let wide_mask = vector_of(total, i1.clone());
    let mask = if let Some(bits) = bits {
        // A constant of its own, no vector of the odd width (`read_wide`).
        let text: Vec<String> = bits.iter().map(|bit| format!("i1 {bit}")).collect();
        build_constant(
            cx.context,
            cx.function,
            &Const::Text(wide_mask.clone(), format!("<{}>", text.join(", "))),
        )
    } else if let Some(source) = integer_mask(cx, lanes.mask) {
        // The bits of an integer, zero-extended: the added lanes are off by themselves, without a
        // shuffle that would go lane by lane.
        let extended = cx.build_value(
            block,
            GenericOp::Zext,
            LlvmType::Integer(total as u32),
            &[source],
            crate::mir::generic::Cast::new(),
        );
        cx.build_value(
            block,
            GenericOp::Bitcast,
            &wide_mask,
            &[extended],
            crate::mir::generic::Cast::new(),
        )
    } else {
        let zero = build_constant(
            cx.context,
            cx.function,
            &Const::Text(vector_of(count, i1), "zeroinitializer".into()),
        );
        lanes_of(cx, block, lanes.mask, zero, &indices, &wide_mask)
    };
    let stored = kind == MaskedKind::Store;
    let data = if stored { lanes.stored } else { lanes.passthru }.expect("a store or load");
    let data = if matchers::matches(cx.context, data, &[GenericOp::Poison, GenericOp::Undef]) {
        // No vector of the odd width in between (`read_wide`).
        build_poison(cx.context, cx.function, &wide)
    } else {
        let poison = build_poison(cx.context, cx.function, &lanes.ty);
        lanes_of(cx, block, data, poison, &indices, &wide)
    };
    let (name, function_type) = masked_signature(cx, call, &wide, &wide_mask, None);
    let mut arguments = cx.call_arguments(call);
    let position = mask_index(cx, call);
    arguments[position] = mask;
    let position = if stored { 0 } else { arguments.len() - 1 };
    arguments[position] = data;
    arguments.push(matchers::operand_value(
        cx.context,
        state_operand(cx.context, call),
    ));
    cx.declare_function(&name, &function_type);
    let mut properties = matchers::generic(cx.context, call).clone();
    let crate::mir::generic::GenericProps::BuiltinCall(record) = &mut properties else {
        panic!("a builtin call")
    };
    record.callee_name = name.into();
    record.function_type = Type::Llvm(function_type.mir_text());
    record.callee_return_attributes = Vec::new();
    record.callee_argument_attributes = Vec::new();
    if stored {
        let outgoing = build_values(
            cx.context,
            block,
            GenericOp::BuiltinCall,
            [Type::State],
            &arguments,
            properties,
        )[0];
        finish(cx, call, outgoing, None);
        return true;
    }
    let [value, outgoing] = build_values(
        cx.context,
        block,
        GenericOp::BuiltinCall,
        [(&wide).result_type(), Type::State],
        &arguments,
        properties,
    )[..] else {
        unreachable!("a load's value and state")
    };
    let poison = build_poison(cx.context, cx.function, &wide);
    let result = cx.result(call);
    for use_ in cx.context.value(result).uses().to_vec() {
        read_wide(cx, use_, value, count);
    }
    let narrow = (!cx.context.value(result).uses().is_empty()).then(|| {
        let indices: Vec<_> = (0..count).map(Some).collect();
        lanes_of(cx, block, value, poison, &indices, &lanes.ty)
    });
    finish(cx, call, outgoing, narrow);
    true
}

/// Make a shuffle that reads the `count` lanes of a widened load from its first operand, the
/// second undefined, read them from `wide`: no vector of the odd width remains between them, which
/// would keep the graph from wider pieces.
fn read_wide<X>(cx: &mut RewriteContext<'_, X>, use_: OperandId, wide: ValueId, count: usize) {
    let OperandOwner::Operation(shuffle) = cx.context.operand(use_).owner else {
        return;
    };
    if cx.context.operand(use_).number() != 0
        || cx.context.opcode(shuffle) != GenericOp::ShuffleVector.id()
        || !matchers::matches(
            cx.context,
            matchers::operand_value(cx.context, cx.context.operation(shuffle).operands()[1]),
            &[GenericOp::Poison, GenericOp::Undef],
        )
    {
        return;
    }
    let shuffled = cx.result(shuffle);
    let Some(mask) = matchers::vector_mask(cx.context, shuffled) else {
        return;
    };
    let indices: Vec<_> = mask
        .into_iter()
        .map(|lane| lane.filter(|&lane| lane < count))
        .collect();
    let block = cx.block_of(shuffle);
    let poison = build_poison(cx.context, cx.function, &cx.value_type(wide));
    let ty = cx.value_type(shuffled);
    let value = lanes_of(cx, block, wide, poison, &indices, &ty);
    cx.context.replace_uses_with(shuffled, Some(value));
    cx.context.invalidate_operation(shuffle);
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
    let access = MaskedAccess {
        kind,
        ty: lanes.ty.clone(),
        align: lanes.align as u64,
        widened: false,
        mask: None,
        byte_tiling: 0,
    };
    if !plain
        && kind == MaskedKind::Scatter
        && let Some(active) = &mask
        && active.iter().filter(|&&b| b).count() > 1
        && cx.value_type(lanes.pointer)
            == (LlvmType::Vector {
                count: active.len() as u64,
                scalable: false,
                element: Box::new(LlvmType::Pointer { address_space: 0 }),
            })
        && cx.layout.index_size_bits(0).ok() == Some(64)
        && legal(&access)
    {
        let stored = lanes.stored.expect("a stored value");
        form_scatter(cx, call, lanes.pointer, lanes.align, active, stored).expect("a scatter");
        return true;
    }
    if !plain && widen(cx, call, &lanes, legal, kind, mask.as_deref()) {
        return true;
    }
    if kind != MaskedKind::Scatter && !plain && legal(&access) {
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
            RewriteRule::new("rewrite_masked_memory", move |cx, call| {
                rewrite_masked_memory(cx, call, legal.as_ref(), kind)
            })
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
        && let crate::mir::generic::GenericProps::BuiltinCall(record) = props.generic_mut()
    {
        record.callee_name = name.into();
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
        let element_llvm = element.to_llvm().ok_or("a data type")?;
        let data_bits = cx
            .layout
            .store_size(&element_llvm.types, element_llvm.get())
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
