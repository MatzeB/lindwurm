//! AVX-512 compress and expand: `vpcompress*`/`vcompressp*` and `vpexpand*`/`vexpandp*` under a
//! mask register as write mask (Python's `x86/isel/compress_expand.py`).
//!
//! Four calls take this form, each with a mask of the data's lanes:
//!
//! - `llvm.x86.avx512.mask.compress.*(data, passthru, mask)` packs the active lanes of `data`
//!   towards lane 0 and fills the rest from `passthru`;
//! - `llvm.x86.avx512.mask.expand.*(data, passthru, mask)` spreads the lanes of `data` from lane 0
//!   on over the active lanes, `passthru` elsewhere;
//! - `llvm.masked.compressstore.*(data, pointer, mask)` stores the active lanes of `data` one after
//!   another from `pointer`;
//! - `llvm.masked.expandload.*(pointer, mask, passthru)` loads as many consecutive elements as the
//!   mask has active lanes into those lanes.
//!
//! For example `llvm.x86.avx512.mask.compress.v64i8(%a, zeroinitializer, %m)` is
//! `vpcompressb %zmm0, %zmm0 {%k1} {z}`. Bytes and words need VBMI2, the others AVX-512F, and
//! those of 128 or 256 bits VL (`compress_expand_legal()`). Mask lowering gives them an integer
//! mask of the data's lane width (`X86MaskTarget::mask_argument()` in `x86/vector_masks.rs`),
//! which selection moves into a mask register (`mask_register()` in `select/zmm.rs`); vector
//! legalization keeps them on pieces of their width. A zero or undefined `passthru` selects the
//! zeroing form.
use super::features::{
    FEATURE_NAMES, Feature, FeatureAVX512, FeatureBWI, FeatureDQI, FeatureVBMI2, FeatureVLX,
    Features,
};
use super::policy::X86Policy;
use crate::ir::{OperationId, ValueId};
use crate::isel::rewrite::{RewriteContext, matchers};
use crate::mir::Context;
use crate::mir::{GenericOp, LlvmType};

const REGISTER_FORMS: [(&str, bool); 2] = [
    ("llvm.x86.avx512.mask.compress.", false),
    ("llvm.x86.avx512.mask.expand.", true),
];

/// The parts of a compress or expand call: whether it expands, the vector it compresses or
/// expands from a register (none for a load), its memory (none for one between registers), the
/// pass-through (none for a store), the mask and its argument index, and the data's type.
#[derive(Clone, Debug)]
pub struct CompressExpand {
    pub expand: bool,
    pub data: Option<ValueId>,
    pub pointer: Option<ValueId>,
    pub passthru: Option<ValueId>,
    pub mask: ValueId,
    pub mask_index: usize,
    pub ty: LlvmType,
}

/// The parts of `call` if it compresses or expands, else none.
pub fn compress_expand(context: &Context, call: OperationId) -> Option<CompressExpand> {
    if context.opcode(call) != GenericOp::BuiltinCall.id() {
        return None;
    }
    let name = matchers::callee_name(context, call)?;
    let arguments = matchers::call_arguments(context, call);
    if arguments.len() != 3 {
        return None;
    }
    let vector = |value: ValueId| {
        let ty = matchers::value_type(context, value);
        matches!(ty, LlvmType::Vector { .. }).then_some(ty)
    };
    for (prefix, expand) in REGISTER_FORMS {
        if name.starts_with(prefix) {
            let (data, passthru, mask) = (arguments[0], arguments[1], arguments[2]);
            return Some(CompressExpand {
                expand,
                data: Some(data),
                pointer: None,
                passthru: Some(passthru),
                mask,
                mask_index: 2,
                ty: vector(data)?,
            });
        }
    }
    if name.starts_with("llvm.masked.expandload.") {
        let (pointer, mask, passthru) = (arguments[0], arguments[1], arguments[2]);
        return Some(CompressExpand {
            expand: true,
            data: None,
            pointer: Some(pointer),
            passthru: Some(passthru),
            mask,
            mask_index: 1,
            ty: vector(passthru)?,
        });
    }
    if name.starts_with("llvm.masked.compressstore.") {
        let (data, pointer, mask) = (arguments[0], arguments[1], arguments[2]);
        return Some(CompressExpand {
            expand: false,
            data: Some(data),
            pointer: Some(pointer),
            passthru: None,
            mask,
            mask_index: 2,
            ty: vector(data)?,
        });
    }
    None
}

/// The bits of a vector of `ty`, as Python's `vector_bits()`, which raises for any other width.
pub fn vector_bits(ty: &LlvmType) -> u32 {
    let LlvmType::Vector { count, .. } = ty else {
        panic!("a vector type");
    };
    let bits = super::vector_policy::element_bits(ty) * *count as u32;
    assert!(
        matches!(bits, 32 | 64 | 128 | 256 | 512),
        "X86 vector requires legalization: {bits} bits"
    );
    bits
}

/// The features of the instruction for `parts` and of the mask register moves its mask needs:
/// `kmovq` and `vpmov*2m` of BW, those of dword and qword lanes also DQ (`zmm_mask_lanes()` in
/// `x86/vector_zmm.rs`). None where no CPU has it.
fn needed_features(parts: &CompressExpand) -> Option<Vec<Feature>> {
    let LlvmType::Vector {
        element,
        scalable,
        count,
    } = &parts.ty
    else {
        return None;
    };
    if *scalable {
        return None;
    }
    let width = match **element {
        LlvmType::Float => 32,
        LlvmType::Double => 64,
        LlvmType::Integer(bits) if [8, 16, 32, 64].contains(&bits) => u64::from(bits),
        _ => return None,
    };
    let bits = width * count;
    if !matches!(bits, 128 | 256 | 512) {
        return None;
    }
    let mut needed = vec![
        FeatureAVX512,
        FeatureBWI,
        if width < 32 { FeatureVBMI2 } else { FeatureDQI },
    ];
    if bits < 512 {
        needed.push(FeatureVLX);
    }
    Some(needed)
}

/// Whether the target has the instruction for `parts`, and the mask register moves its mask
/// needs.
pub fn compress_expand_legal(parts: &CompressExpand, features: &Features) -> bool {
    needed_features(parts)
        .is_some_and(|needed| needed.into_iter().all(|feature| features.contains(feature)))
}

/// Refuse the compress and expand calls that selection has no instruction for: nothing takes them
/// apart. Those of 512 bits also need ZMM registers, which a function that prefers 256 bits has
/// only where its `min-legal-vector-width` asks for them; LLVM stops there too.
pub fn require_compress_expand(
    cx: &RewriteContext<'_, ()>,
    policy: &X86Policy,
) -> Result<(), String> {
    for block in cx.blocks() {
        for &operation in cx.context.block(block).operations() {
            let Some(parts) = compress_expand(cx.context, operation) else {
                continue;
            };
            let name = cx.callee_name(operation).unwrap_or_default();
            let Some(needed) = needed_features(&parts) else {
                return Err(format!("X86 has no instruction for {name}"));
            };
            let missing: Vec<Feature> = needed
                .into_iter()
                .filter(|&feature| !policy.features.contains(feature))
                .collect();
            if !missing.is_empty() {
                // The table is in the order of the names.
                let names: Vec<&str> = FEATURE_NAMES
                    .iter()
                    .filter(|(_, member)| missing.contains(member))
                    .map(|&(name, _)| name)
                    .collect();
                return Err(format!(
                    "{name} needs the {} target features",
                    names.join(", ")
                ));
            }
            if vector_bits(&parts.ty) == 512 && !super::vector_policy::zmm_registers(policy) {
                return Err(format!(
                    "{name} needs ZMM registers in a function of a min-legal-vector-width above 256"
                ));
            }
        }
    }
    Ok(())
}
