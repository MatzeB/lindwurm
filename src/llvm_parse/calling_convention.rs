use crate::llvm_ir::CallingConvention;
use crate::llvm_text::calling_convention::KEYWORDS;

/// Decode one complete LLVM calling-convention spelling.
pub fn parse_calling_convention(text: &str) -> Option<CallingConvention> {
    let text = text.trim();
    if let Some((_, number)) = KEYWORDS.iter().find(|(keyword, _)| *keyword == text) {
        return CallingConvention::from_number(*number);
    }
    if let Some(length) = text
        .strip_prefix("riscv_vls_cc")
        .and_then(|tail| tail.trim_start().strip_prefix('('))
        .and_then(|tail| tail.strip_suffix(')'))
    {
        let length = length.trim();
        if length.is_empty() || !length.bytes().all(|byte| byte.is_ascii_digit()) {
            return None;
        }
        return CallingConvention::from_riscv_vector_length(length.parse().ok()?);
    }
    let number = text.strip_prefix("cc")?.trim_start();
    if number.is_empty() || !number.bytes().all(|byte| byte.is_ascii_digit()) {
        return None;
    }
    CallingConvention::from_number(number.parse().ok()?)
}
