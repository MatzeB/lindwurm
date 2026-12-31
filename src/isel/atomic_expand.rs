//! Expand the `atomicrmw` operations a target has no instruction for into a loop of
//! compare-exchanges, as LLVM's AtomicExpandPass does (Python's `isel/atomic_expand.py`).
//!
//! [`atomic_rmw_rule`] makes the rule for unscheduled generic MIR, keyed on `atomicrmw`, with the
//! target's [`NativeAtomicRmw`], whether it selects an operation by its spelling, type and whether
//! its old value is read, the integer widths it has a compare-exchange of, and the widest one a
//! single load reads atomically. Each other one becomes a load of the old value and a loop that
//! computes the new value and tries to exchange it:
//!
//! ```text
//!     %init = load atomic monotonic %p
//!     br ^atomicrmw.start(%init)
//!   ^atomicrmw.start(%loaded):
//!     %new = <operation> %loaded, %value
//!     %pair = cmpxchg %p, %loaded, %new <ordering> <failure ordering>
//!     %old = extractvalue %pair, 0
//!     br (extractvalue %pair, 1), ^atomicrmw.end, ^atomicrmw.start(%old)
//! ```
//!
//! What reads the old value or the state after the operation moves into `^atomicrmw.end`
//! (`split_after()`), and reads `%old`, which the loop leaves equal to `%loaded` on success. A
//! width beyond the target's atomic loads is loaded plainly, as LLVM always does: the exchange
//! checks what was read, torn or not. The failure ordering is the strongest one the success ordering allows, as LLVM's
//! `AtomicCmpXchgInst::getStrongestFailureOrdering()`. The exchange is predicted to succeed, with
//! the weights of `__builtin_expect`, so that the retry is the cold path.
//!
//! A floating-point operation is computed on the bits: the loop carries and exchanges the integer
//! of its width and casts to compute (`fadd`/`fsub`; `fmax`/`fmin`, `fmaximum`/`fminimum` and
//! `fmaximumnum`/`fminimumnum` through [`float_minmax`]). `half` and `bfloat`, which a target may
//! have no arithmetic of, are computed in `float`: the loop converts the loaded bits and rounds
//! the result back (`isel/half_bits.rs`), and the operand is converted once, in front of the loop.
//! A floating-point `xchg` needs no loop: it is the `xchg` of the bits, as LLVM's
//! `shouldCastAtomicRMWIInIR()` has it. Vector operations, and types the target has no
//! compare-exchange of, are left to raise in selection.
//!
//! [`integer_atomic_float_rule`] makes the rule that turns an atomic load or store of a
//! floating-point type among those it is given into one of the integer of its width and a bitcast
//! (for unordered and monotonic ones only where the target asks), as LLVM's
//! `shouldCastAtomicLoadInIR()` and `shouldCastAtomicStoreInIR()` have it.

use super::expand::{FLOAT_MINMAX_OPERATIONS, float_minmax};
use super::generic_build::{ResultType, build_iconst, build_values};
use super::half_bits::{from_float, is_half_type, to_float};
use super::rewrite::{CfgAnalyses, RewriteContext, RewriteRule, matchers};
use crate::ir::{BlockId, OperationId, ValueId};
use crate::mir::generic::{
    AtomicCmpXchg, AtomicOrdering, BinOp, Cast, Compare, GenericProps, Indices, Load, Plain,
    Predicate, Select,
};
use crate::mir::state::{input_state, state_result};
use crate::mir::{GenericOp, LlvmType, Type};

/// Whether the target selects `atomicrmw <operation>` of a type, the old value read or not.
pub type NativeAtomicRmw = fn(&str, &LlvmType, bool) -> bool;

/// The success and retry weights: clang's `__builtin_expect`, LLVM's `-likely-branch-weight` and
/// `-unlikely-branch-weight`.
const LIKELY_WEIGHT: u64 = 2000;
const UNLIKELY_WEIGHT: u64 = 1;

const BINARY: [(&str, GenericOp); 5] = [
    ("and", GenericOp::And),
    ("or", GenericOp::Or),
    ("xor", GenericOp::Xor),
    ("add", GenericOp::Add),
    ("sub", GenericOp::Sub),
];
const FLOAT_ARITHMETIC: [(&str, GenericOp); 2] =
    [("fadd", GenericOp::Fadd), ("fsub", GenericOp::Fsub)];
/// The comparison of the old value with the operand that chooses the old one.
const MINMAX: [(&str, Predicate); 4] = [
    ("max", Predicate::Sgt),
    ("min", Predicate::Slt),
    ("umax", Predicate::Ugt),
    ("umin", Predicate::Ult),
];
const OTHER_INTEGER_LOOPS: [&str; 6] = [
    "xchg",
    "nand",
    "uinc_wrap",
    "udec_wrap",
    "usub_cond",
    "usub_sat",
];

fn lookup<T: Copy>(table: &[(&str, T)], kind: &str) -> Option<T> {
    table
        .iter()
        .find(|(name, _)| *name == kind)
        .map(|&(_, value)| value)
}

fn is_integer_loop(kind: &str) -> bool {
    lookup(&BINARY, kind).is_some()
        || lookup(&MINMAX, kind).is_some()
        || OTHER_INTEGER_LOOPS.contains(&kind)
}

fn is_float_loop(kind: &str) -> bool {
    lookup(&FLOAT_ARITHMETIC, kind).is_some() || lookup(&FLOAT_MINMAX_OPERATIONS, kind).is_some()
}

/// The integer the bits of a floating-point type are exchanged as.
fn float_bits(ty: &LlvmType) -> Option<LlvmType> {
    match ty {
        LlvmType::Half | LlvmType::BFloat => Some(LlvmType::Integer(16)),
        LlvmType::Float => Some(LlvmType::Integer(32)),
        LlvmType::Double => Some(LlvmType::Integer(64)),
        _ => None,
    }
}

/// The strongest failure ordering of a success ordering.
fn failure_ordering(ordering: AtomicOrdering) -> AtomicOrdering {
    match ordering {
        AtomicOrdering::Monotonic | AtomicOrdering::Release => AtomicOrdering::Monotonic,
        AtomicOrdering::Acquire | AtomicOrdering::AcquireRelease => AtomicOrdering::Acquire,
        AtomicOrdering::SequentiallyConsistent => AtomicOrdering::SequentiallyConsistent,
        AtomicOrdering::Unordered => panic!("an unordered atomicrmw"),
    }
}

fn i1() -> LlvmType {
    LlvmType::Integer(1)
}

fn binary<X>(
    cx: &mut RewriteContext<'_, X>,
    block: BlockId,
    op: GenericOp,
    ty: &LlvmType,
    a: ValueId,
    b: ValueId,
) -> ValueId {
    cx.build_value(block, op, ty, &[a, b], BinOp::new())
}

fn compare<X>(
    cx: &mut RewriteContext<'_, X>,
    block: BlockId,
    predicate: Predicate,
    a: ValueId,
    b: ValueId,
) -> ValueId {
    cx.build_value(
        block,
        GenericOp::Icmp,
        i1(),
        &[a, b],
        Compare::new(predicate),
    )
}

fn select<X>(
    cx: &mut RewriteContext<'_, X>,
    block: BlockId,
    ty: &LlvmType,
    condition: ValueId,
    a: ValueId,
    b: ValueId,
) -> ValueId {
    cx.build_value(
        block,
        GenericOp::Select,
        ty,
        &[condition, a, b],
        Select::new(),
    )
}

fn cast<X>(
    cx: &mut RewriteContext<'_, X>,
    block: BlockId,
    ty: &LlvmType,
    value: ValueId,
) -> ValueId {
    cx.build_value(block, GenericOp::Bitcast, ty, &[value], Cast::new())
}

/// `value` as one choice for all its readers, where it may be undef.
fn frozen<X>(
    cx: &mut RewriteContext<'_, X>,
    block: BlockId,
    value: ValueId,
    ty: &LlvmType,
) -> ValueId {
    if matchers::int_constant(cx.context, value).is_some()
        || matchers::float_constant(cx.context, value).is_some()
    {
        return value;
    }
    cx.build_value(block, GenericOp::Freeze, ty, &[value], Plain)
}

/// What `atomicrmw <kind>` stores where memory holds `old`.
fn integer_operation<X>(
    cx: &mut RewriteContext<'_, X>,
    block: BlockId,
    kind: &str,
    ty: &LlvmType,
    old: ValueId,
    value: ValueId,
) -> ValueId {
    if kind == "xchg" {
        return value;
    }
    if let Some(op) = lookup(&BINARY, kind) {
        return binary(cx, block, op, ty, old, value);
    }
    if kind == "nand" {
        let conjunction = binary(cx, block, GenericOp::And, ty, old, value);
        let ones = build_iconst(cx.context, cx.function, ty, -1);
        return binary(cx, block, GenericOp::Xor, ty, conjunction, ones);
    }
    let value = frozen(cx, block, value, ty);
    if let Some(predicate) = lookup(&MINMAX, kind) {
        let keep = compare(cx, block, predicate, old, value);
        return select(cx, block, ty, keep, old, value);
    }
    let zero = build_iconst(cx.context, cx.function, ty, 0);
    let one = build_iconst(cx.context, cx.function, ty, 1);
    if kind == "uinc_wrap" {
        let wraps = compare(cx, block, Predicate::Uge, old, value);
        let incremented = binary(cx, block, GenericOp::Add, ty, old, one);
        return select(cx, block, ty, wraps, zero, incremented);
    }
    if kind == "udec_wrap" {
        let is_zero = compare(cx, block, Predicate::Eq, old, zero);
        let above = compare(cx, block, Predicate::Ugt, old, value);
        let wraps = binary(cx, block, GenericOp::Or, &i1(), is_zero, above);
        let decremented = binary(cx, block, GenericOp::Sub, ty, old, one);
        return select(cx, block, ty, wraps, value, decremented);
    }
    let fits = compare(cx, block, Predicate::Uge, old, value);
    let difference = binary(cx, block, GenericOp::Sub, ty, old, value);
    if kind == "usub_cond" {
        return select(cx, block, ty, fits, difference, old);
    }
    assert_eq!(kind, "usub_sat");
    select(cx, block, ty, fits, difference, zero)
}

fn float_operation<X>(
    cx: &mut RewriteContext<'_, X>,
    block: BlockId,
    kind: &str,
    ty: &LlvmType,
    old: ValueId,
    value: ValueId,
) -> ValueId {
    if let Some(op) = lookup(&FLOAT_ARITHMETIC, kind) {
        return binary(cx, block, op, ty, old, value);
    }
    let stem = lookup(&FLOAT_MINMAX_OPERATIONS, kind).expect("a floating-point loop");
    float_minmax(cx, block, stem, ty, old, value, 0)
}

/// The bits of the floating-point `value`: those of a constant, the integer a bitcast made it of,
/// or its bitcast.
fn bits_of<X>(
    cx: &mut RewriteContext<'_, X>,
    block: BlockId,
    value: ValueId,
    bits: &LlvmType,
) -> ValueId {
    if let Some(text) = matchers::float_constant(cx.context, value) {
        let text = text.to_string();
        let constant = cx
            .value_type(value)
            .to_llvm()
            .and_then(|llvm| crate::llvm_text::floating::parse_value_literal(llvm.get(), &text))
            .expect("the bits of a floating-point constant");
        return build_iconst(cx.context, cx.function, bits, constant);
    }
    if matchers::matches(cx.context, value, &[GenericOp::Bitcast]) {
        let source = matchers::input_value(cx.context, value, 0);
        if cx.value_type(source) == *bits {
            return source;
        }
    }
    cast(cx, block, bits, value)
}

/// A floating-point `xchg` as the `xchg` of the bits of its type.
fn exchange_bits<X>(cx: &mut RewriteContext<'_, X>, rmw: OperationId, bits: &LlvmType) {
    let block = cx.block_of(rmw);
    let old_value = matchers::result_value(cx.context, rmw);
    let ty = cx.value_type(old_value);
    let inputs = matchers::data_inputs(cx.context, rmw);
    let (pointer, value) = (inputs[0], inputs[1]);
    let properties = matchers::generic(cx.context, rmw).clone();
    let state = input_state(cx.context, rmw);
    let pattern = bits_of(cx, block, value, bits);
    let results = build_values(
        cx.context,
        block,
        GenericOp::AtomicRmw,
        [bits.result_type(), Type::State],
        &[pointer, pattern, state],
        properties,
    );
    let (old, state) = (results[0], results[1]);
    let result = cast(cx, block, &ty, old);
    cx.context.replace_uses_with(old_value, Some(result));
    let rmw_state = state_result(cx.context, rmw);
    cx.context.replace_uses_with(rmw_state, Some(state));
    cx.context.invalidate_operation(rmw);
}

fn expand<X>(cx: &mut RewriteContext<'_, X>, rmw: OperationId, bits: &LlvmType, load_bits: u32) {
    let GenericProps::AtomicRmw(properties) = matchers::generic(cx.context, rmw).clone() else {
        unreachable!("an atomicrmw record")
    };
    let kind = properties.operation.as_str();
    let old_value = matchers::result_value(cx.context, rmw);
    let ty = cx.value_type(old_value);
    let inputs = matchers::data_inputs(cx.context, rmw);
    let (pointer, value) = (inputs[0], inputs[1]);
    let block = cx.block_of(rmw);
    let (end, state) = cx.split_after(rmw, "atomicrmw.end");
    let lp = cx.new_block("atomicrmw.start");
    let promoted = is_half_type(&ty);
    let value = if promoted {
        // Computed in `float`, the operand converted once.
        let pattern = bits_of(cx, block, value, bits);
        to_float(cx, block, &ty, pattern)
    } else {
        value
    };

    let mut load = Load::new();
    load.align = properties.align;
    load.volatile = properties.volatile;
    let LlvmType::Integer(width) = *bits else {
        unreachable!("an integer")
    };
    load.ordering = (width <= load_bits).then_some(AtomicOrdering::Monotonic);
    load.sync_scope = properties.sync_scope.clone();
    let initial = build_values(
        cx.context,
        block,
        GenericOp::Load,
        [bits.result_type(), Type::State],
        &[pointer, state],
        load,
    );
    let (initial, initial_state) = (initial[0], initial[1]);
    cx.branch(block, None, &[(lp, &[initial_state, initial])], None)
        .expect("a branch");

    let loaded = cx.context.add_argument(lp, bits.result_type());
    let floating = ty != *bits;
    let new = if !floating {
        integer_operation(cx, lp, kind, bits, loaded, value)
    } else if promoted {
        let current = to_float(cx, lp, &ty, loaded);
        let computed = float_operation(cx, lp, kind, &LlvmType::Float, current, value);
        from_float(cx, lp, &ty, computed)
    } else {
        let current = cast(cx, lp, &ty, loaded);
        let computed = float_operation(cx, lp, kind, &ty, current, value);
        cast(cx, lp, bits, computed)
    };
    let mut exchange =
        AtomicCmpXchg::new(properties.ordering, failure_ordering(properties.ordering));
    exchange.align = properties.align;
    exchange.volatile = properties.volatile;
    exchange.sync_scope = properties.sync_scope.clone();
    let loop_state = cx.context.block(lp).arguments()[0];
    let pair_type = LlvmType::Struct {
        fields: vec![bits.clone(), i1()],
        packed: false,
    };
    let exchanged = build_values(
        cx.context,
        lp,
        GenericOp::AtomicCmpXchg,
        [pair_type.result_type(), Type::State],
        &[pointer, loaded, new, loop_state],
        exchange,
    );
    let (pair, exchanged_state) = (exchanged[0], exchanged[1]);
    let old = cx.build_value(
        lp,
        GenericOp::ExtractValue,
        bits,
        &[pair],
        Indices::new(vec![0]),
    );
    let success = cx.build_value(
        lp,
        GenericOp::ExtractValue,
        i1(),
        &[pair],
        Indices::new(vec![1]),
    );
    let probabilities: Vec<u32> =
        crate::graph::branch_probability::taken_probabilities(LIKELY_WEIGHT, UNLIKELY_WEIGHT)
            .iter()
            .map(|&p| p as u32)
            .collect();
    cx.branch(
        lp,
        Some(success),
        &[(end, &[exchanged_state]), (lp, &[exchanged_state, old])],
        Some(&probabilities),
    )
    .expect("a branch");
    cx.move_block_before(lp, end);

    let result = if floating {
        cast(cx, lp, &ty, old)
    } else {
        old
    };
    cx.context.replace_uses_with(old_value, Some(result));
    let rmw_state = state_result(cx.context, rmw);
    let end_state = cx.context.block(end).arguments()[0];
    cx.context.replace_uses_with(rmw_state, Some(end_state));
    cx.context.invalidate_operation(rmw);
}

/// Expand `rmw` unless the target selects it or it is of a type or operation this module has no
/// loop for.
pub fn expand_atomic_rmw<X: CfgAnalyses>(
    cx: &mut RewriteContext<'_, X>,
    rmw: OperationId,
    native: NativeAtomicRmw,
    exchange_widths: &[u32],
    load_bits: u32,
) -> bool {
    let GenericProps::AtomicRmw(properties) = matchers::generic(cx.context, rmw) else {
        return false;
    };
    let kind = properties.operation.clone();
    let elementwise = properties.elementwise;
    let old_value = matchers::result_value(cx.context, rmw);
    let ty = cx.value_type(old_value);
    let read = !cx.context.value(old_value).uses().is_empty();
    if elementwise || native(&kind, &ty, read) {
        return false;
    }
    let bits = if matches!(ty, LlvmType::Integer(_)) && is_integer_loop(&kind) {
        ty.clone()
    } else if let Some(bits) = float_bits(&ty).filter(|_| kind == "xchg") {
        if !native(&kind, &bits, true) {
            return false;
        }
        exchange_bits(cx, rmw, &bits);
        return true;
    } else if let Some(bits) = float_bits(&ty).filter(|_| is_float_loop(&kind)) {
        bits
    } else {
        return false;
    };
    let LlvmType::Integer(width) = bits else {
        unreachable!("an integer")
    };
    if !exchange_widths.contains(&width) {
        return false;
    }
    expand(cx, rmw, &bits, load_bits);
    cx.invalidate_cfg();
    true
}

/// The rule expanding the read-modify-writes `native` rejects, with compare-exchanges of
/// `exchange_widths` bits, loading the first value atomically up to `load_bits`.
pub fn atomic_rmw_rule<X: CfgAnalyses + 'static>(
    native: NativeAtomicRmw,
    exchange_widths: Vec<u32>,
    load_bits: u32,
) -> RewriteRule<X> {
    RewriteRule::new("expand_atomic_rmw", move |cx, rmw| {
        expand_atomic_rmw(cx, rmw, native, &exchange_widths, load_bits)
    })
    .on_operations(&[GenericOp::AtomicRmw])
}

/// An atomic load or store of a type `takes` accepts as one of the integer of its width and a
/// bitcast; unordered and monotonic ones only if `relaxed`.
fn integer_atomic_float<X>(
    cx: &mut RewriteContext<'_, X>,
    operation: OperationId,
    takes: fn(&LlvmType) -> bool,
    relaxed: bool,
) -> bool {
    let properties = matchers::generic(cx.context, operation);
    let ordering = match properties {
        GenericProps::Load(r) => r.ordering,
        GenericProps::Store(r) => r.ordering,
        _ => None,
    };
    let Some(ordering) = ordering else {
        return false;
    };
    if !relaxed
        && matches!(
            ordering,
            AtomicOrdering::Unordered | AtomicOrdering::Monotonic
        )
    {
        return false;
    }
    let properties = properties.clone();
    let load = cx.context.opcode(operation) == GenericOp::Load.id();
    let inputs = matchers::data_inputs(cx.context, operation);
    let ty = cx.value_type(if load {
        cx.result(operation)
    } else {
        inputs[0]
    });
    if !takes(&ty) {
        return false;
    }
    let carrier = float_bits(&ty).expect("a floating-point type");
    let block = cx.block_of(operation);
    let state = input_state(cx.context, operation);
    let outgoing = if load {
        let mut operands = inputs.clone();
        operands.push(state);
        let [bits, outgoing] = build_values(
            cx.context,
            block,
            GenericOp::Load,
            [(&carrier).result_type(), Type::State],
            &operands,
            properties,
        )[..] else {
            unreachable!("a load's value and state")
        };
        let value = cx.build_value(block, GenericOp::Bitcast, &ty, &[bits], Cast::new());
        let result = cx.result(operation);
        cx.context.replace_uses_with(result, Some(value));
        outgoing
    } else {
        let (source, address) = (inputs[0], inputs[1]);
        let bits = cx.build_value(block, GenericOp::Bitcast, &carrier, &[source], Cast::new());
        build_values(
            cx.context,
            block,
            GenericOp::Store,
            [Type::State],
            &[bits, address, state],
            properties,
        )[0]
    };
    let last = state_result(cx.context, operation);
    cx.context.replace_uses_with(last, Some(outgoing));
    cx.context.invalidate_operation(operation);
    true
}

/// The rule for atomic loads and stores of the floating-point types `takes` accepts; for unordered
/// and monotonic ones too if `relaxed`, where the target's plain floating-point accesses are not
/// atomic.
pub fn integer_atomic_float_rule<X: 'static>(
    takes: fn(&LlvmType) -> bool,
    relaxed: bool,
) -> RewriteRule<X> {
    RewriteRule::new("integer_atomic_float", move |cx, operation| {
        integer_atomic_float(cx, operation, takes, relaxed)
    })
    .on_operations(&[GenericOp::Load, GenericOp::Store])
}
