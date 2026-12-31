//! LLVM IR text output generated from module-owned values and operand links.
mod module;
pub(crate) use module::stopped_functions;
pub use module::{
    DataPrinter, PrintState, ValuePrinter, print_data, print_module, print_module_unverified,
};

mod literals;
mod names;
mod types;
pub use literals::{format_floating_bits, format_value_literal, literal_spelling};
pub use names::{format_llvm_bytes, format_llvm_string, format_name};
pub use types::{TypeDisplay, display_named_type, display_type, display_type_ref};

mod data_layout;
pub use data_layout::format_data_layout;

mod fp_class;
pub use fp_class::format_fp_class_mask;
mod calling_convention;
pub use calling_convention::format_calling_convention;
