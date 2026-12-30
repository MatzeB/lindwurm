//! Arithmetic with overflow on widths without native instructions.
use crate::ir::{OperationId, ValueId};
use crate::isel::calls::build_call_properties;
use crate::isel::generic_build::{ResultType, build, build_poison};
use crate::isel::rewrite::{RewriteContext, builder::replace_pure, matchers};
use crate::mir::{
    GenericOp, LlvmType,
    generic::{BinOp, Cast, Fields, GenericProps, Indices},
};
fn overflow_pair<X>(
    cx: &mut RewriteContext<'_, X>,
    operation: OperationId,
    narrow: ValueId,
    overflow: ValueId,
) -> ValueId {
    let block = cx.block_of(operation);
    let pair_type = cx.value_type(cx.result(operation));
    let poison = build_poison(cx.context, cx.function, &pair_type);
    let pair = cx.build_value(
        block,
        GenericOp::InsertValue,
        &pair_type,
        &[poison, narrow],
        Indices::new(vec![0]),
    );
    cx.build_value(
        block,
        GenericOp::InsertValue,
        &pair_type,
        &[pair, overflow],
        Indices::new(vec![1]),
    )
}

pub(crate) fn expand_wide_overflow<X>(
    cx: &mut RewriteContext<'_, X>,
    operation: OperationId,
    kind: &str,
    bits: u32,
) -> bool {
    if !matchers::call_view(cx.context, operation)
        .expect("a call")
        .bundles
        .is_empty()
    {
        return false;
    }
    let result = cx.result(operation);
    let mut extracts = Vec::new();
    for &using in cx.context.value(result).uses() {
        if let crate::ir::OperandOwner::Operation(reader) = cx.context.operand(using).owner
            && cx.context.opcode(reader) == GenericOp::ExtractValue.id()
        {
            extracts.push(reader);
        }
    }
    let arguments = cx.call_arguments(operation);
    let [mut first, mut second] = arguments[..] else {
        panic!("Invalid arithmetic-with-overflow intrinsic");
    };
    let (product, overflow) = if bits < 128 {
        let block = cx.block_of(operation);
        let carrier = LlvmType::Integer(128);
        let extend = if kind.starts_with('s') {
            GenericOp::Sext
        } else {
            GenericOp::Zext
        };
        first = cx.build_value(block, extend, &carrier, &[first], Cast::new());
        second = cx.build_value(block, extend, &carrier, &[second], Cast::new());
        let (result, overflow) =
            crate::isel::wide_integers::i128_overflow_parts(cx, operation, kind, first, second)
                .expect("a valid intrinsic");
        narrow_overflow_result(
            cx,
            block,
            &LlvmType::Integer(bits),
            result,
            Some(overflow),
            extend,
        )
    } else {
        crate::isel::wide_integers::i128_overflow_parts(cx, operation, kind, first, second)
            .expect("a valid intrinsic")
    };
    for extract in extracts {
        let GenericProps::Indices(indices) = matchers::generic(cx.context, extract) else {
            panic!("an extractvalue's indices");
        };
        let [index] = indices.indices[..] else {
            panic!("an extractvalue of one index");
        };
        replace_pure(
            cx.context,
            extract,
            if index == 0 { product } else { overflow },
        );
    }
    // A return, call or other reader of the whole struct needs both parts.
    if !cx.context.value(result).uses().is_empty() {
        let pair = overflow_pair(cx, operation, product, overflow);
        cx.context.replace_uses_with(result, Some(pair));
    }
    replace_pure(cx.context, operation, product);
    true
}

/// The value narrowed to the original width and whether it overflowed: the carrier overflowed
/// or extending the narrowed result does not give the wide one (Python's
/// `_narrow_overflow_result`).
fn narrow_overflow_result<X>(
    cx: &mut RewriteContext<'_, X>,
    block: crate::ir::BlockId,
    ty: &LlvmType,
    result: ValueId,
    overflow: Option<ValueId>,
    extend: GenericOp,
) -> (ValueId, ValueId) {
    let narrow = cx.build_value(block, GenericOp::Trunc, ty, &[result], Cast::new());
    let wide = cx.value_type(result);
    let extended = cx.build_value(block, extend, &wide, &[narrow], Cast::new());
    let flag = LlvmType::Integer(1);
    let mut lost = cx.build_value(
        block,
        GenericOp::Icmp,
        &flag,
        &[extended, result],
        crate::mir::generic::Compare::new(crate::mir::generic::Predicate::Ne),
    );
    if let Some(overflow) = overflow {
        lost = cx.build_value(block, GenericOp::Or, &flag, &[overflow, lost], BinOp::new());
    }
    (narrow, lost)
}

/// `llvm.{kind}.with.overflow` of a native width: the result and the overflow bit (Python's
/// `_native_multiply_with_overflow`).
fn native_multiply_with_overflow<X>(
    cx: &mut RewriteContext<'_, X>,
    block: crate::ir::BlockId,
    kind: &str,
    ty: &LlvmType,
    first: ValueId,
    second: ValueId,
) -> (ValueId, ValueId) {
    let LlvmType::Integer(bits) = ty else {
        panic!("an integer type");
    };
    let flag = LlvmType::Integer(1);
    let pair_type = LlvmType::Struct {
        fields: vec![ty.clone(), flag.clone()],
        packed: false,
    };
    let signature = LlvmType::Function {
        result: Box::new(pair_type.clone()),
        parameters: vec![ty.clone(), ty.clone()],
        variadic: false,
    };
    let mut fields = Fields::new().function_type(&signature).num_arguments(2);
    fields.set("callee_name", format!("llvm.{kind}.with.overflow.i{bits}"));
    fields.set(
        "attributes",
        crate::isel::call_state::unordered_attributes(),
    );
    let properties =
        build_call_properties(GenericOp::BuiltinCall, fields, None).expect("a builtin call");
    let call = build(
        cx.context,
        block,
        GenericOp::BuiltinCall,
        &[first, second],
        properties,
    );
    let pair = cx.context.add_result(call, (&pair_type).result_type());
    let result = cx.build_value(
        block,
        GenericOp::ExtractValue,
        ty,
        &[pair],
        Indices::new(vec![0]),
    );
    let overflow = cx.build_value(
        block,
        GenericOp::ExtractValue,
        &flag,
        &[pair],
        Indices::new(vec![1]),
    );
    (result, overflow)
}

/// `llvm.{s,u}{add,sub,mul}.with.overflow` of a width without an instruction that reports the
/// overflow in its flags, such as i4, which clang makes of a switch on a narrow field, or an i8
/// multiplication: the arithmetic in a wider type. It overflowed if the carrier overflows or
/// extending the narrowed result does not give the wide one (Python's
/// `_widen_overflow_arithmetic`).
pub(crate) fn widen_overflow_arithmetic<X>(
    cx: &mut RewriteContext<'_, X>,
    operation: OperationId,
    overflow_widths: impl Fn(&str) -> &'static [u32],
) -> bool {
    let Some(name) = cx.callee_name(operation) else {
        return false;
    };
    let kind = name
        .strip_prefix("llvm.")
        .and_then(|rest| rest.split('.').next())
        .unwrap_or("")
        .to_string();
    let (signed, arithmetic) = (kind.starts_with('s'), kind.get(1..).unwrap_or(""));
    let op = match arithmetic {
        "add" => GenericOp::Add,
        "sub" => GenericOp::Sub,
        "mul" => GenericOp::Mul,
        _ => return false,
    };
    let pair_type = cx.value_type(cx.result(operation));
    let LlvmType::Struct { fields, .. } = &pair_type else {
        return false;
    };
    let [LlvmType::Integer(bits), _] = fields.as_slice() else {
        return false;
    };
    let (ty, bits) = (LlvmType::Integer(*bits), *bits);
    let supported = overflow_widths(if arithmetic == "mul" {
        &kind
    } else {
        arithmetic
    });
    if supported.contains(&bits) {
        return false;
    }
    // A sum or difference needs one more bit, a product twice as many.
    let needed = if arithmetic == "mul" {
        2 * bits
    } else {
        bits + 1
    };
    let wide_bits = [8, 16, 32, 64].into_iter().find(|&n| n >= needed);
    if wide_bits.is_none() && !(arithmetic == "mul" && bits < 64) {
        return false;
    }
    let wide = LlvmType::Integer(wide_bits.unwrap_or(64));
    let extend = if signed {
        GenericOp::Sext
    } else {
        GenericOp::Zext
    };
    let block = cx.block_of(operation);
    let arguments = cx.call_arguments(operation);
    let first = cx.build_value(block, extend, &wide, &[arguments[0]], Cast::new());
    let second = cx.build_value(block, extend, &wide, &[arguments[1]], Cast::new());
    let (result, carrier_overflow) = if wide_bits.is_none() {
        let (result, overflow) =
            native_multiply_with_overflow(cx, block, &kind, &wide, first, second);
        (result, Some(overflow))
    } else {
        let result = cx.build_value(block, op, &wide, &[first, second], BinOp::new());
        (result, None)
    };
    let (narrow, overflow) =
        narrow_overflow_result(cx, block, &ty, result, carrier_overflow, extend);
    let pair = overflow_pair(cx, operation, narrow, overflow);
    let input = crate::mir::state::input_state(cx.context, operation);
    let results = cx.context.operation(operation).results().to_vec();
    for result in results {
        let replacement = if cx.context.value(result).ty == crate::mir::Type::State {
            input
        } else {
            pair
        };
        cx.context.replace_uses_with(result, Some(replacement));
    }
    cx.context.invalidate_operation(operation);
    true
}
