//! Rewrite atomic read-modify-writes whose old value is only tested into x86's locked
//! instructions that test it, as LLVM's X86 lowering does
//! (`X86TargetLowering::shouldExpandLogicAtomicRMWInIR()`), before the compare-exchange expansion
//! of `isel/atomic_expand.rs` sees them (Python `x86/isel/atomic_rewrites.py`).
//!
//! `R_ATOMIC_BIT_TEST` takes an `or`, `and` or `xor` of 16 to 64 bits that sets, clears or flips
//! one bit and whose old value is read only for that bit:
//!
//! ```text
//!     %old = atomicrmw or ptr %p, i32 16 seq_cst
//!     %bit = and i32 %old, 16
//!     %set = icmp ne i32 %bit, 0
//! ```
//!
//! becomes `llvm.x86.atomic.bts.rm.i32(ptr %p, i32 4)`, `lock bts $4, (p)`, whose CF is the old
//! bit: `%set` compares the i8 it returns with zero, and another reader of `%bit` reads
//! `zext(bit) << 4`. The bit is a constant (a power of two for `or`/`xor`, one clear bit for
//! `and`) or `shl 1, %n` (`xor` of that with -1 for `and`); the position is then `%n` masked to
//! the width, as `shl` is poison beyond it and the register form of BT would address other
//! words. An `and` of the old value with the same bit is the only reader allowed: anything else
//! needs the whole old value, and the expansion's loop.
//!
//! `R_ATOMIC_SIGN_XOR`, tried first, makes an `xor` of the sign bit whose old value is read an
//! `add` of it, which is the same operation and LOCK XADD, as LLVM's
//! `shouldExpandLogicAtomicRMWInIR()` prefers it to BTC and to the loop.
//!
//! `R_LOWER_ATOMIC_BIT_TEST_VALUES` makes the intrinsics that return the bit in place,
//! `llvm.x86.atomic.bts.iN(ptr, i8 k)` and its btr and btc, the `.rm` form shifted back:
//! `x86/select/atomics.rs` selects only those.

use crate::ir::{OperandOwner, OperationId, ValueId};
use crate::isel::calls::build_call_properties;
use crate::isel::generic_build::{build_constant, build_iconst};
use crate::isel::generic_rewrite::GenericExtra;
use crate::isel::rewrite::builder::Const;
use crate::isel::rewrite::{RewriteContext, RewriteRule, matchers};
use crate::mir::generic::{BinOp, Cast, Fields, GenericProps, Predicate};
use crate::mir::state::{input_state, state_result};
use crate::mir::{GenericOp, LlvmType, OperationProperties, Type, add_mi_operand};
use num_bigint::BigInt;

/// The bit test of each read-modify-write.
const BIT_TESTS: [(&str, &str); 3] = [("or", "bts"), ("and", "btr"), ("xor", "btc")];
const BIT_TEST_WIDTHS: [u32; 3] = [16, 32, 64];

fn bit_test(kind: &str) -> Option<&'static str> {
    BIT_TESTS
        .iter()
        .find(|(rmw, _)| *rmw == kind)
        .map(|&(_, test)| test)
}

fn i8_type() -> LlvmType {
    LlvmType::Integer(8)
}

/// The result and state of a call of the intrinsic `name` in the block of `place`, in its place
/// in the state chain.
fn atomic_call(
    cx: &mut RewriteContext<'_, GenericExtra>,
    place: OperationId,
    name: &str,
    return_type: &LlvmType,
    arguments: &[ValueId],
    types: &[LlvmType],
) -> (ValueId, ValueId) {
    let block = cx.block_of(place);
    let function_type = LlvmType::Function {
        result: Box::new(return_type.clone()),
        parameters: types.to_vec(),
        variadic: false,
    };
    cx.declare_function(name, &function_type);
    let target = build_constant(
        cx.context,
        cx.function,
        &Const::Global(LlvmType::Pointer { address_space: 0 }, name.to_string()),
    );
    let properties = build_call_properties(
        GenericOp::Call,
        Fields::new()
            .function_type(&function_type)
            .num_arguments(arguments.len()),
        None,
    )
    .expect("a call");
    let operands: Vec<ValueId> = std::iter::once(target)
        .chain(arguments.iter().copied())
        .collect();
    let call = cx
        .build_call(block, return_type, &operands, properties)
        .expect("a call");
    let state = input_state(cx.context, place);
    add_mi_operand(cx.context, call, Some(state), None);
    let new_state = cx.context.add_result(call, Type::State);
    (cx.context.operation(call).results()[0], new_state)
}

/// An operand of the operation defining `value`.
fn input_value(cx: &RewriteContext<'_, GenericExtra>, value: ValueId, index: usize) -> ValueId {
    let op = matchers::defining_op(cx.context, value).expect("an operation");
    matchers::operand_value(cx.context, cx.context.operation(op).operands()[index])
}

fn is_int(cx: &RewriteContext<'_, GenericExtra>, value: ValueId, expected: i64) -> bool {
    matchers::int_constant(cx.context, value) == Some(&BigInt::from(expected))
}

/// A bit and its mask: a constant or a value.
#[derive(Clone)]
enum Part {
    Constant(BigInt),
    Value(ValueId),
}

/// The position of the one bit `value` sets or flips (`or`, `xor`) or clears (`and`), and the
/// mask of that bit, each a constant or a value.
fn single_bit(
    cx: &RewriteContext<'_, GenericExtra>,
    kind: &str,
    value: ValueId,
    bits: u32,
) -> Option<(Part, Part)> {
    let mask = (BigInt::from(1) << bits) - 1;
    if let Some(constant) = matchers::int_constant(cx.context, value) {
        let changed = if kind != "and" {
            constant & &mask
        } else {
            !constant & &mask
        };
        if changed.magnitude().count_ones() != 1 || changed.sign() == num_bigint::Sign::Minus {
            return None;
        }
        let position = BigInt::from(changed.bits() - 1);
        return Some((Part::Constant(position), Part::Constant(changed)));
    }
    let mut value = value;
    if kind == "and" {
        if !matchers::matches(cx.context, value, &[GenericOp::Xor]) {
            return None;
        }
        let (mut first, mut second) = (input_value(cx, value, 0), input_value(cx, value, 1));
        if is_int(cx, first, -1) {
            std::mem::swap(&mut first, &mut second);
        }
        if !is_int(cx, second, -1) {
            return None;
        }
        value = first;
    }
    if matchers::matches(cx.context, value, &[GenericOp::Shl])
        && is_int(cx, input_value(cx, value, 0), 1)
    {
        return Some((Part::Value(input_value(cx, value, 1)), Part::Value(value)));
    }
    None
}

fn is_mask(cx: &RewriteContext<'_, GenericExtra>, value: ValueId, mask: &Part, bits: u32) -> bool {
    match mask {
        Part::Constant(mask) => matchers::int_constant(cx.context, value)
            .is_some_and(|c| &(c & ((BigInt::from(1) << bits) - 1)) == mask),
        Part::Value(mask) => value == *mask,
    }
}

/// The `and`s of `old` with `mask`, if they are all that reads it.
fn bit_readers(
    cx: &RewriteContext<'_, GenericExtra>,
    old: ValueId,
    mask: &Part,
    bits: u32,
) -> Option<Vec<OperationId>> {
    let mut readers = Vec::new();
    for &use_ in cx.context.value(old).uses() {
        let OperandOwner::Operation(reader) = cx.context.operand(use_).owner else {
            return None;
        };
        if cx.context.opcode(reader) != GenericOp::And.id() {
            return None;
        }
        let operands = cx.context.operation(reader).operands();
        let first = matchers::operand_value(cx.context, operands[0]);
        let second = matchers::operand_value(cx.context, operands[1]);
        let other = if first == old { second } else { first };
        if other == old || !is_mask(cx, other, mask, bits) {
            return None;
        }
        readers.push(reader);
    }
    (!readers.is_empty()).then_some(readers)
}

/// The `icmp eq/ne value, 0` among the readers of `value`.
fn zero_tests(cx: &RewriteContext<'_, GenericExtra>, value: ValueId) -> Vec<OperationId> {
    let mut tests = Vec::new();
    for &use_ in cx.context.value(value).uses() {
        let OperandOwner::Operation(test) = cx.context.operand(use_).owner else {
            continue;
        };
        if cx.context.opcode(test) != GenericOp::Icmp.id() {
            continue;
        }
        let GenericProps::Compare(compare) = matchers::generic(cx.context, test) else {
            continue;
        };
        let operands = cx.context.operation(test).operands();
        if matchers::operand_value(cx.context, operands[0]) == value
            && matches!(compare.pred, Predicate::Eq | Predicate::Ne)
            && is_int(cx, matchers::operand_value(cx.context, operands[1]), 0)
        {
            tests.push(test);
        }
    }
    tests
}

/// Make a single-bit `or`/`and`/`xor` whose old value is read only for that bit a locked bit
/// test.
fn rewrite_atomic_bit_test(cx: &mut RewriteContext<'_, GenericExtra>, rmw: OperationId) -> bool {
    let GenericProps::AtomicRmw(properties) = matchers::generic(cx.context, rmw) else {
        return false;
    };
    let kind = properties.operation.clone();
    let elementwise = properties.elementwise;
    let old = cx.result(rmw);
    let ty = cx.value_type(old);
    let Some(test) = bit_test(&kind) else {
        return false;
    };
    let LlvmType::Integer(bits) = ty else {
        return false;
    };
    if elementwise || !BIT_TEST_WIDTHS.contains(&bits) {
        return false;
    }
    let inputs = matchers::data_inputs(cx.context, rmw);
    let (pointer, value) = (inputs[0], inputs[1]);
    let Some((position, mask)) = single_bit(cx, &kind, value, bits) else {
        return false;
    };
    let Some(readers) = bit_readers(cx, old, &mask, bits) else {
        return false;
    };
    let block = cx.block_of(rmw);
    let index = match position {
        Part::Constant(position) => build_iconst(cx.context, cx.function, &ty, position),
        Part::Value(position) => {
            let limit = build_iconst(cx.context, cx.function, &ty, bits - 1);
            cx.build_value(block, GenericOp::And, &ty, &[position, limit], BinOp::new())
        }
    };
    let pointer_type = cx.value_type(pointer);
    let (bit, state) = atomic_call(
        cx,
        rmw,
        &format!("llvm.x86.atomic.{test}.rm.i{bits}"),
        &i8_type(),
        &[pointer, index],
        &[pointer_type, ty.clone()],
    );
    let zero = build_iconst(cx.context, cx.function, i8_type(), 0);
    for reader in readers {
        let result = cx.result(reader);
        for test in zero_tests(cx, result) {
            crate::isel::rewrite::builder::set_operand(cx.context, test, 0, bit);
            crate::isel::rewrite::builder::set_operand(cx.context, test, 1, zero);
        }
        if !cx.context.value(result).uses().is_empty() {
            let replacement = bit_value(cx, reader, bit, index, &ty);
            cx.context.replace_uses_with(result, Some(replacement));
        }
        cx.context.invalidate_operation(reader);
    }
    let rmw_state = state_result(cx.context, rmw);
    cx.context.replace_uses_with(rmw_state, Some(state));
    cx.context.invalidate_operation(rmw);
    true
}

/// `zext(bit) << index`: the old bit in its place.
fn bit_value(
    cx: &mut RewriteContext<'_, GenericExtra>,
    place: OperationId,
    bit: ValueId,
    index: ValueId,
    ty: &LlvmType,
) -> ValueId {
    let block = cx.block_of(place);
    let extended = cx.build_value(block, GenericOp::Zext, ty, &[bit], Cast::new());
    cx.build_value(block, GenericOp::Shl, ty, &[extended, index], BinOp::new())
}

/// `atomicrmw xor` of the sign bit, the old value read, as `add`.
fn rewrite_atomic_sign_xor(cx: &mut RewriteContext<'_, GenericExtra>, rmw: OperationId) -> bool {
    let GenericProps::AtomicRmw(properties) = matchers::generic(cx.context, rmw) else {
        return false;
    };
    let old = cx.result(rmw);
    let ty = cx.value_type(old);
    let value = matchers::data_inputs(cx.context, rmw)[1];
    let constant = matchers::int_constant(cx.context, value);
    let LlvmType::Integer(bits) = ty else {
        return false;
    };
    let sign = BigInt::from(1) << (bits - 1);
    if properties.operation != "xor"
        || properties.elementwise
        || constant.is_none_or(|c| c & ((BigInt::from(1) << bits) - 1) != sign)
        || cx.context.value(old).uses().is_empty()
    {
        return false;
    }
    if let Some(props) = cx.context.properties_mut::<OperationProperties>(rmw)
        && let GenericProps::AtomicRmw(rmw) = &mut props.generic
    {
        rmw.operation = "add".into();
    }
    true
}

pub fn rule_atomic_sign_xor() -> RewriteRule<GenericExtra> {
    RewriteRule::new("R_ATOMIC_SIGN_XOR", rewrite_atomic_sign_xor)
        .on_operations(&[GenericOp::AtomicRmw])
}

pub fn rule_atomic_bit_test() -> RewriteRule<GenericExtra> {
    RewriteRule::new("R_ATOMIC_BIT_TEST", rewrite_atomic_bit_test)
        .on_operations(&[GenericOp::AtomicRmw])
}

const BIT_TEST_VALUES: [&str; 9] = [
    "llvm.x86.atomic.bts.i16",
    "llvm.x86.atomic.bts.i32",
    "llvm.x86.atomic.bts.i64",
    "llvm.x86.atomic.btr.i16",
    "llvm.x86.atomic.btr.i32",
    "llvm.x86.atomic.btr.i64",
    "llvm.x86.atomic.btc.i16",
    "llvm.x86.atomic.btc.i32",
    "llvm.x86.atomic.btc.i64",
];

/// `llvm.x86.atomic.bts.iN(ptr, i8 k)` as `zext(bts.rm(ptr, k)) << k`.
fn lower_atomic_bit_test_value(
    cx: &mut RewriteContext<'_, GenericExtra>,
    call: OperationId,
) -> bool {
    let view = matchers::call_view(cx.context, call).expect("a call");
    let name = matchers::builtin_record(cx.context, call)
        .expect("a builtin call")
        .callee_name
        .clone();
    let ty = match view.function_type {
        Type::Llvm(text) => match LlvmType::from_mir_text(text) {
            LlvmType::Function { result, .. } => *result,
            _ => LlvmType::Void,
        },
        _ => LlvmType::Void,
    };
    let bundles = !view.bundles.is_empty();
    let arguments = cx.call_arguments(call);
    let position = if arguments.len() == 2 {
        matchers::int_constant(cx.context, arguments[1]).cloned()
    } else {
        None
    };
    let LlvmType::Integer(bits) = ty else {
        panic!("Invalid {name}");
    };
    let Some(position) = position.filter(|p| *p >= BigInt::from(0) && *p < BigInt::from(bits))
    else {
        panic!("Invalid {name}");
    };
    if cx.value_type(arguments[1]) != i8_type() || bundles {
        panic!("Invalid {name}");
    }
    let index = build_iconst(cx.context, cx.function, &ty, position);
    let pointer_type = cx.value_type(arguments[0]);
    let (bit, state) = atomic_call(
        cx,
        call,
        &name.replace(&format!(".i{bits}"), &format!(".rm.i{bits}")),
        &i8_type(),
        &[arguments[0], index],
        &[pointer_type, ty.clone()],
    );
    let result = cx.result(call);
    let replacement = bit_value(cx, call, bit, index, &ty);
    cx.context.replace_uses_with(result, Some(replacement));
    let call_state = state_result(cx.context, call);
    cx.context.replace_uses_with(call_state, Some(state));
    cx.context.invalidate_operation(call);
    true
}

pub fn rule_lower_atomic_bit_test_values() -> RewriteRule<GenericExtra> {
    RewriteRule::new(
        "R_LOWER_ATOMIC_BIT_TEST_VALUES",
        lower_atomic_bit_test_value,
    )
    .on_callees(&BIT_TEST_VALUES)
}
