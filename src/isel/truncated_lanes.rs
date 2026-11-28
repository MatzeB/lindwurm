//! A lane of a truncated vector, read as a narrow lane of the source (Python's
//! `isel/truncated_lanes.py`).
//!
//! [`rule_extract_truncated_lane`] rewrites `extractelement (trunc V), k` at a constant k, where
//! the truncation takes lanes of W bits to N bits and W is a multiple of N, to
//! `extractelement (bitcast V to <M x iN>), k * W / N`, the lane's low N bits. A truncated
//! `lshr V, C` whose lane k shifts by a multiple of N below W reads `k * W / N + C_k / N` of V
//! instead. The truncation and the shift stay for their other readers.
//!
//! The rule runs on unscheduled generic MIR before vector legalization, on a little-endian
//! target. The last AES round (OpenSSL's `AES_encrypt`) truncates the top bytes of four dwords and
//! reads them one by one; x86 then reads each byte with `pextrb`, as llc does, instead of building
//! the truncated vector. Poison stays where it was: a lane of V that is poison makes its bytes
//! poison, as it made the shifted and truncated lane, and a `nuw` or `exact` the rewrite drops
//! only made more of them poison.
use super::rewrite::builder::{Arg, Const, replace_pure};
use super::rewrite::{RewriteContext, RewriteRule, matchers};
use crate::ir::{OperationId, ValueId};
use crate::isel::vector_legalize::constant_lane;
use crate::mir::{GenericOp, LlvmType};

/// By how many bits `shifted`, a shift right, moves lane `lane`: a constant below `bits`, or none.
fn shift(cx: &RewriteContext<'_, ()>, shifted: ValueId, lane: u64, bits: u32) -> Option<u32> {
    let owner = matchers::defining_op(cx.context, shifted)?;
    let amount = matchers::data_inputs(cx.context, owner)[1];
    if !matchers::matches(cx.context, amount, &[GenericOp::Constant])
        || !matches!(cx.value_type(amount), LlvmType::Vector { .. })
    {
        return None;
    }
    let Const::Int(_, value) = constant_lane(cx, amount, lane) else {
        return None;
    };
    let value = u32::try_from(&value).ok()?;
    (value < bits).then_some(value)
}

fn extract_truncated_lane(cx: &mut RewriteContext<'_, ()>, extract: OperationId) -> bool {
    let inputs = matchers::data_inputs(cx.context, extract);
    let (truncated, index) = (inputs[0], inputs[1]);
    if !matchers::matches(cx.context, truncated, &[GenericOp::Trunc]) {
        return false;
    }
    let Some(lane) = matchers::int_constant(cx.context, index).cloned() else {
        return false;
    };
    let index_type = cx.value_type(index);
    let truncation = matchers::defining_op(cx.context, truncated).expect("a truncation");
    let mut source = matchers::data_inputs(cx.context, truncation)[0];
    let (narrow, wide) = (cx.value_type(truncated), cx.value_type(source));
    let (
        LlvmType::Integer(_),
        LlvmType::Vector {
            element: narrow_element,
            ..
        },
        LlvmType::Vector {
            count,
            scalable: false,
            element: wide_element,
        },
    ) = (&index_type, &narrow, &wide)
    else {
        return false;
    };
    let (&LlvmType::Integer(bits), &LlvmType::Integer(wide_bits)) =
        (&**narrow_element, &**wide_element)
    else {
        return false;
    };
    let Some(lane) = u64::try_from(&lane).ok().filter(|&lane| lane < *count) else {
        return false;
    };
    if !cx.layout.little_endian() || wide_bits % bits != 0 {
        return false;
    }
    let ratio = u64::from(wide_bits / bits);
    let mut position = lane * ratio;
    if matchers::matches(cx.context, source, &[GenericOp::Lshr])
        && let Some(shift) = shift(cx, source, lane, wide_bits)
        && shift % bits == 0
    {
        position += u64::from(shift / bits);
        let shifted = matchers::defining_op(cx.context, source).expect("a shift");
        source = matchers::data_inputs(cx.context, shifted)[0];
    }
    let pieces = LlvmType::Vector {
        count: count * ratio,
        scalable: false,
        element: narrow_element.clone(),
    };
    let element = (**narrow_element).clone();
    let block = cx
        .context
        .operation(extract)
        .block
        .expect("a placed extract");
    let bytes = cx
        .build(GenericOp::Bitcast)
        .ty(&pieces)
        .operand(source)
        .at_end(block)
        .value()
        .expect("a bitcast");
    let at = Arg::Value(crate::isel::generic_build::build_iconst(
        cx.context,
        cx.function,
        &index_type,
        position,
    ));
    let narrow_lane = cx
        .build(GenericOp::ExtractElement)
        .ty(&element)
        .operands([Arg::Value(bytes), at])
        .at_end(block)
        .value()
        .expect("an extract");
    replace_pure(cx.context, extract, &Arg::Value(narrow_lane));
    true
}

/// The rule of this module (see its documentation).
pub fn rule_extract_truncated_lane() -> RewriteRule<()> {
    RewriteRule::new(extract_truncated_lane).on_operations(&[GenericOp::ExtractElement])
}
