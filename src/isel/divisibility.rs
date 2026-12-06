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
//! `x86_rewrites()`). [`vector_divisibility_rule`] does the same for splatted odd divisors of
//! vectors, before a target splits or unrolls them.

use super::generic_build::{build_constant, build_iconst, build_splat};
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

/// The integer every lane of a vector constant holds, zero for a `zeroinitializer` (Python's
/// `_vector_constant`).
fn vector_constant<X>(cx: &RewriteContext<'_, X>, value: ValueId) -> Option<BigInt> {
    if matchers::is_zeroinitializer(cx.context, value) {
        return Some(BigInt::zero());
    }
    crate::isel::gather::splat_constant(cx, value).map(BigInt::from)
}

/// `icmp eq/ne (urem x, c), k` with `k < c`, or `icmp eq/ne (srem x, c), 0`:
/// `icmp ule/ugt (ror(x * inverse + bias, t)), limit`. With `vector_widths`, only for vectors
/// of those lane widths.
fn divisibility<X>(
    cx: &mut RewriteContext<'_, X>,
    operation: OperationId,
    vector_widths: &[u32],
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
    let ty = cx.value_type(first);
    let (bits, vector) = match &ty {
        LlvmType::Vector {
            element,
            scalable: false,
            ..
        } => match **element {
            LlvmType::Integer(bits) if vector_widths.contains(&bits) => (bits, true),
            _ => return Ok(false),
        },
        LlvmType::Integer(bits) if vector_widths.is_empty() && WIDTHS.contains(bits) => {
            (*bits, false)
        }
        _ => return Ok(false),
    };
    let constant_value = |cx: &RewriteContext<'_, X>, value: ValueId| {
        if vector {
            vector_constant(cx, value)
        } else {
            matchers::int_constant(cx.context, value).cloned()
        }
    };
    if constant_value(cx, first).is_some() {
        (first, second) = (second, first);
    }
    let Some(compared) = constant_value(cx, second) else {
        return Ok(false);
    };
    if !matchers::matches(cx.context, first, &[GenericOp::Urem, GenericOp::Srem])
        || cx.context.value(first).uses().len() != 1
    {
        return Ok(false);
    }
    let remainder = matchers::defining_op(cx.context, first).expect("a remainder");
    let remainder_inputs = matchers::data_inputs(cx.context, remainder);
    let (dividend, divisor_value) = (remainder_inputs[0], remainder_inputs[1]);
    let Some(divisor) = constant_value(cx, divisor_value) else {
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
    if vector && plan.rotate != 0 {
        return Ok(false);
    }
    let carrier = cx.context.value(first).ty.clone();
    let block = cx.block_of(operation);
    let constant = |cx: &mut RewriteContext<'_, X>, value: &BigInt| {
        if vector {
            build_splat(cx.context, cx.function, &ty, signed(value, bits))
        } else {
            constant(cx, &carrier, bits, value)
        }
    };
    let inverse = constant(cx, &plan.inverse);
    let mut value = cx.build_value(
        block,
        GenericOp::Mul,
        carrier.clone(),
        &[dividend, inverse],
        BinOp::new(),
    );
    if !plan.bias.is_zero() {
        let bias = constant(cx, &plan.bias);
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
    let limit = constant(cx, &plan.limit);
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
        divisibility(cx, operation, &[]).unwrap_or_else(|e| panic!("{e}"))
    })
    .on_operations(&[GenericOp::Icmp])
}

/// Fold splatted odd divisors before a target splits or unrolls vectors.
pub fn vector_divisibility_rule<X: 'static>(widths: Vec<u32>) -> RewriteRule<X> {
    RewriteRule::new("vector_divisibility", move |cx, operation| {
        divisibility(cx, operation, &widths).unwrap_or_else(|e| panic!("{e}"))
    })
    .on_operations(&[GenericOp::Icmp])
}
