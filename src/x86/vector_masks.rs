//! x86's side of vector mask lowering (Python's `X86MaskTarget` and `compare_width()` in
//! `x86/isel/vector_legalize.py`).
use super::features::{FeatureSSE41, FeatureSSE42, Features};
use crate::ir::OperationId;
use crate::isel::rewrite::{RewriteContext, matchers};
use crate::isel::vector_masks::MaskTarget;
use crate::mir::generic::{GenericProps, Predicate};
use crate::mir::{GenericOp, LlvmType};

/// The lane width of the mask a packed compare makes from its operands, none for one selection
/// cannot make: integer lanes need SSE4.1 to compare qwords for equality and SSE4.2 to order them.
pub fn compare_width<X>(
    cx: &RewriteContext<'_, X>,
    features: &Features,
    compare: OperationId,
) -> Option<u32> {
    let operand = cx.value_type(matchers::data_inputs(cx.context, compare)[0]);
    let LlvmType::Vector { count, element, .. } = &operand else {
        return None;
    };
    let bits = match **element {
        LlvmType::Pointer { address_space: 0 } => 64,
        LlvmType::Pointer { .. } => return None,
        LlvmType::Float => 32,
        LlvmType::Double => 64,
        LlvmType::Integer(bits) if [8, 16, 32, 64].contains(&bits) => bits,
        _ => return None,
    };
    if u64::from(bits) * count < 32 {
        return None;
    }
    if cx.context.opcode(compare) == GenericOp::Icmp.id() && bits == 64 {
        let GenericProps::Compare(record) = matchers::generic(cx.context, compare) else {
            return None;
        };
        let equality = matches!(record.pred, Predicate::Eq | Predicate::Ne);
        let needed = if equality { FeatureSSE41 } else { FeatureSSE42 };
        if !features.contains(needed) {
            return None;
        }
    }
    Some(bits)
}

pub struct X86MaskTarget {
    pub features: Features,
}

impl MaskTarget for X86MaskTarget {
    fn compare_width<X>(&self, cx: &RewriteContext<'_, X>, compare: OperationId) -> Option<u32> {
        compare_width(cx, &self.features, compare)
    }

    fn movmsk(&self, width: u32) -> Option<(&'static str, LlvmType)> {
        let vector = |count, element| LlvmType::Vector {
            count,
            scalable: false,
            element: Box::new(element),
        };
        match width {
            8 => Some((
                "llvm.x86.sse2.pmovmskb.128",
                vector(16, LlvmType::Integer(8)),
            )),
            32 => Some(("llvm.x86.sse.movmsk.ps", vector(4, LlvmType::Float))),
            64 => Some(("llvm.x86.sse2.movmsk.pd", vector(2, LlvmType::Double))),
            _ => None,
        }
    }
}
