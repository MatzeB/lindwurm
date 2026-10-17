use crate::llvm_ir::FpClassMask;
use crate::llvm_text::fp_class::FP_CLASS_NAMES;
use num_traits::ToPrimitive;

/// Decode a standalone FP-class mask. Empty numeric masks are useful native
/// values; nofpclass attribute validation separately requires a nonempty mask.
pub fn parse_fp_class_mask(text: &str) -> Option<FpClassMask> {
    let text = text.trim();
    if text.starts_with("u0x") || !text.is_empty() && text.bytes().all(|byte| byte.is_ascii_digit())
    {
        let bits = super::parse_integer_literal(text)?.as_bigint().to_u16()?;
        return FpClassMask::from_bits(bits);
    }
    let mut bits = 0;
    let mut seen = false;
    for word in text.split_ascii_whitespace() {
        bits |= FP_CLASS_NAMES.iter().find(|(_, name)| *name == word)?.0;
        seen = true;
    }
    seen.then(|| FpClassMask::from_bits(bits)).flatten()
}
