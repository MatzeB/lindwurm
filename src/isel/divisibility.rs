//! Remainders by a constant compared for equality, as divisibility tests (Python
//! `isel/divisibility.py`).
//!
//! `x % c == k` needs neither the quotient nor the remainder: a multiplication by the modular
//! inverse of `c` and an unsigned range comparison answer it ([`divisibility_test`] has the
//! arithmetic). This is LLVM's `TargetLowering::buildUREMEqFold` and `buildSREMEqFold`. As LLVM
//! does, an unsigned remainder may be compared with any constant below `c`, a signed one only
//! with zero. An even divisor adds a rotate right (an `llvm.fshr` of the value with itself) by its
//! trailing zero bits.
//!
//! [`rule_divisibility_test`] is a rewrite rule on `icmp`, which a target opts in to (x86, in
//! `x86_rewrites()`).

use super::generic_build::{build_constant, build_iconst};
use super::generic_rewrite::GenericExtra;
use super::magic_division::{divisibility_test, is_power_of_two};
use super::rewrite::builder::{Const, replace_pure};
use super::rewrite::{RewriteContext, RewriteRule, matchers};
use crate::ir::{OperationId, ValueId};
use crate::mir::generic::{BinOp, Compare, Fields, GenericProps, Predicate};
use crate::mir::{GenericOp, LlvmType, Type};
use num_bigint::BigInt;
use num_traits::{One, Signed, Zero};

const WIDTHS: [u32; 4] = [8, 16, 32, 64];

fn signed(value: &BigInt, bits: u32) -> BigInt {
    let modulus = BigInt::one() << bits;
    let value: BigInt = value & (&modulus - 1);
    if (&value >> (bits - 1)).is_zero() {
        value
    } else {
        value - modulus
    }
}

/// `value` as a constant of `carrier`'s MIR type, which has `bits`.
fn constant<X>(
    cx: &mut RewriteContext<'_, X>,
    carrier: &Type,
    bits: u32,
    value: &BigInt,
) -> ValueId {
    build_iconst(
        cx.context,
        cx.function,
        carrier.clone(),
        signed(value, bits),
    )
}

/// `llvm.fshr(value, value, amount)`, a rotate right, at the end of `operation`'s block.
fn rotate_right<X>(
    cx: &mut RewriteContext<'_, X>,
    operation: OperationId,
    value: ValueId,
    ty: &LlvmType,
    amount: u32,
) -> Result<ValueId, String> {
    let LlvmType::Integer(bits) = *ty else {
        unreachable!("an integer")
    };
    let function_type = LlvmType::Function {
        result: Box::new(ty.clone()),
        parameters: vec![ty.clone(); 3],
        variadic: false,
    };
    let callee_name = format!("llvm.fshr.i{bits}");
    cx.declare_function(&callee_name, &function_type);
    let carrier = cx.context.value(value).ty.clone();
    let callee = build_constant(
        cx.context,
        cx.function,
        &Const::Global(LlvmType::Pointer { address_space: 0 }, callee_name),
    );
    let shift = constant(cx, &carrier, bits, &BigInt::from(amount));
    let properties = crate::isel::calls::build_call_properties(
        GenericOp::Call,
        Fields::new()
            .function_type(&function_type)
            .num_arguments(3)
            .argument_attributes(vec![vec![]; 3]),
        None,
    )?;
    let block = cx.block_of(operation);
    let call = cx.build_call(block, carrier, &[callee, value, value, shift], properties)?;
    Ok(cx.result(call))
}

/// `icmp eq/ne (urem x, c), k` with `k < c`, or `icmp eq/ne (srem x, c), 0`:
/// `icmp ule/ugt (ror(x * inverse + bias, t)), limit`.
fn divisibility(
    cx: &mut RewriteContext<'_, GenericExtra>,
    operation: OperationId,
) -> Result<bool, String> {
    let GenericProps::Compare(compare) = matchers::generic(cx.context, operation) else {
        return Ok(false);
    };
    let predicate = compare.pred;
    if predicate != Predicate::Eq && predicate != Predicate::Ne {
        return Ok(false);
    }
    let inputs = matchers::data_inputs(cx.context, operation);
    let (mut first, mut second) = (inputs[0], inputs[1]);
    if matchers::int_constant(cx.context, first).is_some() {
        (first, second) = (second, first);
    }
    let Some(compared) = matchers::int_constant(cx.context, second).cloned() else {
        return Ok(false);
    };
    let ty = cx.value_type(first);
    let LlvmType::Integer(bits) = ty else {
        return Ok(false);
    };
    if !WIDTHS.contains(&bits)
        || !matchers::matches(cx.context, first, &[GenericOp::Urem, GenericOp::Srem])
        || cx.context.value(first).uses().len() != 1
    {
        return Ok(false);
    }
    let remainder = matchers::defining_op(cx.context, first).expect("a remainder");
    let remainder_inputs = matchers::data_inputs(cx.context, remainder);
    let (dividend, divisor_value) = (remainder_inputs[0], remainder_inputs[1]);
    let Some(divisor) = matchers::int_constant(cx.context, divisor_value).cloned() else {
        return Ok(false);
    };
    let mask = (BigInt::one() << bits) - 1;
    let is_signed = cx.context.opcode(remainder) == GenericOp::Srem.id();
    let divisor = if is_signed {
        signed(&divisor, bits)
    } else {
        divisor & &mask
    };
    if divisor.abs() < BigInt::from(2) || is_power_of_two(&divisor.abs()) {
        return Ok(false);
    }
    let compared = compared & &mask;
    if (is_signed && !compared.is_zero()) || (!is_signed && compared >= divisor) {
        return Ok(false);
    }
    let plan = divisibility_test(&divisor, bits, is_signed, &compared);
    let carrier = cx.context.value(first).ty.clone();
    let block = cx.block_of(operation);
    let inverse = constant(cx, &carrier, bits, &plan.inverse);
    let mut value = cx.build_value(
        block,
        GenericOp::Mul,
        carrier.clone(),
        &[dividend, inverse],
        BinOp::new(),
    );
    if !plan.bias.is_zero() {
        let bias = constant(cx, &carrier, bits, &plan.bias);
        value = cx.build_value(
            block,
            GenericOp::Add,
            carrier.clone(),
            &[value, bias],
            BinOp::new(),
        );
    }
    if plan.rotate != 0 {
        value = rotate_right(cx, operation, value, &ty, plan.rotate)?;
    }
    let result_type = cx.context.value(cx.result(operation)).ty.clone();
    let limit = constant(cx, &carrier, bits, &plan.limit);
    let test = cx.build_value(
        block,
        GenericOp::Icmp,
        result_type,
        &[value, limit],
        Compare::new(if predicate == Predicate::Eq {
            Predicate::Ule
        } else {
            Predicate::Ugt
        }),
    );
    replace_pure(cx.context, operation, test);
    // Nothing reads the remainder now; a state it passes on goes around it.
    replace_pure(cx.context, remainder, test);
    Ok(true)
}

/// LLVM's buildUREMEqFold and buildSREMEqFold (backend, target-dependent). A target opts in by
/// registering it, as x86 does.
pub fn rule_divisibility_test() -> RewriteRule<GenericExtra> {
    RewriteRule::new("R_DIVISIBILITY_TEST", |cx, operation| {
        divisibility(cx, operation).unwrap_or_else(|e| panic!("{e}"))
    })
    .on_operations(&[GenericOp::Icmp])
}
