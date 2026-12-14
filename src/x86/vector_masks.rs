//! x86's side of vector mask lowering (Python's `X86MaskTarget` and `compare_width()` in
//! `x86/isel/vector_legalize.py`).
use super::features::{FeatureAVX512, FeatureSSE41, FeatureSSE42, FeatureVLX, Features};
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
    pub policy: super::policy::X86Policy,
}

impl X86MaskTarget {
    /// The `movmsk` intrinsic of 128-bit masks of `width`-bit lanes and the vector type it takes
    /// (Python's `_MOVMSKS`).
    pub fn movmsk_of(width: u32) -> Option<(&'static str, LlvmType)> {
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

impl MaskTarget for X86MaskTarget {
    fn compare_width<X>(&self, cx: &RewriteContext<'_, X>, compare: OperationId) -> Option<u32> {
        compare_width(cx, &self.policy.features, compare)
    }

    fn movmsk(&self, width: u32) -> Option<(&'static str, LlvmType)> {
        Self::movmsk_of(width)
    }

    /// `vpmovq2m`, `vpmovd2m` or `vpmovb2m` and a `kmov` for a mask of 512 bits where ZMM
    /// registers may be used: its graph decides that only later, and
    /// `narrow_target_intrinsics()` takes it apart into the `movmsk` of the pieces where it does
    /// not take them.
    fn whole_movmsk(&self, ty: &LlvmType) -> Option<(&'static str, u32)> {
        let LlvmType::Vector { count, element, .. } = ty else {
            return None;
        };
        let LlvmType::Integer(width) = **element else {
            return None;
        };
        if !super::vector_policy::zmm_registers(&self.policy) || u64::from(width) * count != 512 {
            return None;
        }
        MASK_BITS
            .iter()
            .find(|&&(_, lane, _)| {
                lane == width && super::vector_zmm::zmm_mask_lanes(lane, &self.policy.features)
            })
            .map(|&(name, _, bits)| (name, bits))
    }

    /// `kmov` and `vpmovm2*` (`MASK_LANES`), of 512 bits where ZMM registers may be used, of 128
    /// and 256 with VL: the widest whose lanes a reader takes, as a mask register of it serves the
    /// readers of narrower lanes too, else the widest. Its graph decides only later which
    /// registers it has, and `narrow_target_intrinsics()` expands it where they are too narrow
    /// (`narrow_mask_lanes()`).
    fn from_bits(&self, ty: &LlvmType, read: &[u32]) -> Option<(&'static str, u32)> {
        let LlvmType::Vector { count, .. } = ty else {
            return None;
        };
        let features = &self.policy.features;
        let widest = if super::vector_policy::zmm_registers(&self.policy) {
            512
        } else {
            256
        };
        let vl = features.contains(FeatureAVX512) && features.contains(FeatureVLX);
        let made: Vec<(&'static str, u32)> = MASK_LANES
            .iter()
            .filter(|&&(_, width, lanes)| {
                u64::from(lanes) == *count
                    && width * lanes <= widest
                    && (width * lanes == 512 || vl)
                    && super::vector_zmm::zmm_mask_lanes(width, features)
            })
            .map(|&(name, width, _)| (name, width))
            .collect();
        made.iter()
            .find(|(_, width)| read.contains(width))
            .or(made.first())
            .copied()
    }

    /// Compress and expand (`x86/compress_expand.rs`) and the scatter intrinsics
    /// (`x86/scatter_intrinsics.rs`) read their mask in a mask register, from integer lanes of the
    /// data's width, or of the index's where that is wider.
    fn mask_argument<X>(
        &self,
        cx: &RewriteContext<'_, X>,
        call: OperationId,
    ) -> Option<(usize, u32)> {
        if let Some(scatter) = super::scatter_intrinsics::scatter_intrinsic(cx.context, call) {
            return Some((super::scatter_intrinsics::MASK_INDEX, scatter.wide));
        }
        let parts = super::compress_expand::compress_expand(cx.context, call)?;
        if !super::compress_expand::compress_expand_legal(&parts, &self.policy.features) {
            return None;
        }
        Some((
            parts.mask_index,
            super::vector_policy::element_bits(&parts.ty),
        ))
    }
}

/// The intrinsics that take the sign bits of a 512-bit vector of integer lanes, `vpmov*2m` into a
/// mask register and `kmov` from it: the name, the lane width and the bits of the integer they
/// return (Python's `MASK_BITS`). Mask lowering takes them for the whole mask where ZMM registers
/// may be used (`X86MaskTarget::whole_movmsk()`).
pub const MASK_BITS: [(&str, u32, u32); 3] = [
    ("llvm.x86.avx512.cvtq2mask.512", 64, 8),
    ("llvm.x86.avx512.cvtd2mask.512", 32, 16),
    ("llvm.x86.avx512.cvtb2mask.512", 8, 64),
];

/// The lane width and result bits of the `MASK_BITS` intrinsic `name`.
pub fn mask_bits(name: &str) -> Option<(u32, u32)> {
    MASK_BITS
        .iter()
        .find(|(n, _, _)| *n == name)
        .map(|&(_, width, bits)| (width, bits))
}

/// Their inverses, `kmov` into a mask register and `vpmovm2*`: a vector of integer lanes from the
/// bits of an integer, lane 0 from bit 0, by name: the lane width and the lanes, which are the
/// bits of the integer they take (Python's `MASK_LANES`). For example
/// `llvm.x86.avx512.cvtmask2d.256(i8)` makes an `<8 x i32>`. Those of 128 and 256 bits need VL.
/// Mask lowering takes them for a mask that is a `bitcast` of an integer
/// (`X86MaskTarget::from_bits()`); a mask register that selection needs of one is the `kmov` alone
/// (`mask_register()` in `select/zmm.rs`).
pub const MASK_LANES: [(&str, u32, u32); 12] = [
    ("llvm.x86.avx512.cvtmask2b.512", 8, 64),
    ("llvm.x86.avx512.cvtmask2w.512", 16, 32),
    ("llvm.x86.avx512.cvtmask2d.512", 32, 16),
    ("llvm.x86.avx512.cvtmask2q.512", 64, 8),
    ("llvm.x86.avx512.cvtmask2b.256", 8, 32),
    ("llvm.x86.avx512.cvtmask2w.256", 16, 16),
    ("llvm.x86.avx512.cvtmask2d.256", 32, 8),
    ("llvm.x86.avx512.cvtmask2q.256", 64, 4),
    ("llvm.x86.avx512.cvtmask2b.128", 8, 16),
    ("llvm.x86.avx512.cvtmask2w.128", 16, 8),
    ("llvm.x86.avx512.cvtmask2d.128", 32, 4),
    ("llvm.x86.avx512.cvtmask2q.128", 64, 2),
];

/// The lane width and lanes of the `MASK_LANES` intrinsic `name`.
pub fn mask_lanes(name: &str) -> Option<(u32, u32)> {
    MASK_LANES
        .iter()
        .find(|(n, _, _)| *n == name)
        .map(|&(_, width, bits)| (width, bits))
}
