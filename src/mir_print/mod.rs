//! The MIR printer (Python's `mir_print/`): MIR to `.mi` text.
mod print;

pub(crate) use print::format_stack_object_name;
pub use print::{
    FilePrinter, format_name, format_string, function_references, function_roots, print_file,
    print_function, print_function_with_notes, type_info_text, value_names,
};
