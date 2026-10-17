use crate::llvm_ir::FpClassMask;
use crate::llvm_text::fp_class::FP_CLASS_NAMES;

/// Canonical LLVM class names, or numeric zero for an empty native mask.
pub fn format_fp_class_mask(value: FpClassMask) -> String {
    let mut bits = value.bits();
    if bits == 0 {
        return "0".into();
    }
    let mut names = Vec::new();
    for &(mask, name) in FP_CLASS_NAMES {
        if bits & mask == mask {
            names.push(name);
            bits &= !mask;
        }
    }
    names.join(" ")
}
