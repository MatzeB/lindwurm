//! Packed integer minimum/maximum and absolute value forms shared by legality and selection
//! (Python's `x86/isel/integer_minmax.py`), without the folded-saturation clamp analysis.
use super::features::{FeatureAVX512, FeatureSSE41, FeatureSSE42, FeatureSSSE3, FeatureVLX, Features};

pub const MINMAX_KINDS: [&str; 4] = ["smin", "smax", "umin", "umax"];

/// Whether an instruction computes the lane-wise min/max of `width`-bit lanes: qwords have no
/// packed min/max before AVX-512 and stay unrolled.
pub fn has_minmax_opcode(kind: &str, width: u32, features: &Features) -> bool {
    if !MINMAX_KINDS.contains(&kind) || ![8, 16, 32].contains(&width) {
        return false;
    }
    let signed = kind.starts_with('s');
    if !matches!((signed, width), (true, 16) | (false, 8)) && !features.contains(FeatureSSE41) {
        return false;
    }
    true
}

pub fn has_abs_opcode(width: u32, features: &Features) -> bool {
    if width == 64 && features.contains(FeatureAVX512) && features.contains(FeatureVLX) {
        return true;
    }
    [8, 16, 32].contains(&width) && features.contains(FeatureSSSE3)
}

/// Whether `llvm.abs` on `width`-bit lanes without its own instruction becomes `(x ^ s) - s`.
pub fn expands_abs(width: u32, features: &Features) -> bool {
    !has_abs_opcode(width, features) && [32, 64].contains(&width)
}

/// Whether a lane-wise min/max without its own instruction becomes a compare and a select.
pub fn expands_minmax(kind: &str, width: u32, features: &Features) -> bool {
    MINMAX_KINDS.contains(&kind)
        && !has_minmax_opcode(kind, width, features)
        && ([8, 16, 32].contains(&width) || (width == 64 && features.contains(FeatureSSE42)))
}

/// Whether a lane-wise min/max of `width`-bit lanes stays packed.
pub fn packed_minmax(kind: &str, width: u32, features: &Features) -> bool {
    MINMAX_KINDS.contains(&kind) && (has_minmax_opcode(kind, width, features) || expands_minmax(kind, width, features))
}
