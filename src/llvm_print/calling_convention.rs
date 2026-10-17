use crate::llvm_ir::CallingConvention;
use crate::llvm_text::calling_convention::KEYWORDS;

pub fn format_calling_convention(value: CallingConvention) -> String {
    if let Some(length) = value.riscv_vector_length() {
        return format!("riscv_vls_cc({length})");
    }
    if let Some((keyword, _)) = KEYWORDS
        .iter()
        .find(|(_, number)| *number == value.number())
    {
        return (*keyword).into();
    }
    format!("cc {}", value.number())
}
