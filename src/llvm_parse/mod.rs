//! Parse LLVM text into module-owned values with linked operands.
mod keywords;
mod lexical;
mod module;
mod parser;
pub(crate) use module::parse_module_with_resolver;
pub mod scanner;
mod summary;
mod text_order;
pub use module::{
    ParseOptions, parse_module, parse_module as parse, parse_module_unverified,
    parse_module_unverified_with_options, parse_module_with_options,
};
use std::fmt;

#[derive(Clone, Debug, PartialEq, Eq)]
pub struct ParseError {
    /// The line of the token the parser was at; 0 for the module as a whole, which Python
    /// reports without a line (`_error(..., at_token=False)`).
    pub line: usize,
    pub message: String,
    pub(crate) target_header: bool,
}
impl fmt::Display for ParseError {
    fn fmt(&self, f: &mut fmt::Formatter<'_>) -> fmt::Result {
        if self.line == 0 {
            return f.write_str(&self.message);
        }
        write!(f, "line {}: {}", self.line, self.message)
    }
}
impl std::error::Error for ParseError {}

fn error(line: usize, message: impl Into<String>) -> ParseError {
    ParseError {
        line,
        message: message.into(),
        target_header: false,
    }
}

mod literals;
mod names;
mod types;
pub use literals::{
    add_literal_constant, parse_decimal_integer, parse_floating_bits, parse_integer_literal,
    parse_literal_constant,
};
pub use names::{
    decode_llvm_bytes, decode_name, parse_comdat_name, parse_metadata_name, parse_type_name,
    parse_value_name, quoted_name_end,
};
pub use types::{
    AddressSpaces, TypeError, parse_type, parse_type_in, parse_type_with_address_spaces,
};

mod data_layout;
pub use data_layout::parse_data_layout;

mod fp_class;
pub use fp_class::parse_fp_class_mask;
mod calling_convention;
pub use calling_convention::parse_calling_convention;
