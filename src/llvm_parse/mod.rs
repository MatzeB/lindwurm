//! Parse LLVM text into module-owned values with linked operands.
//! [`syntax`] retains the historical reader while its callers migrate.
mod lexical;
mod module;
pub mod syntax;
pub use module::{parse_module, parse_module as parse, parse_module_unverified};
pub use syntax::parse_syntax_module;
// Compatibility aliases used only by the historical pass implementation.
pub(crate) use lexical::{find_next_sigil, sigil_name, split_top_level};
use std::fmt;
pub(crate) use syntax::parse_instruction;

#[derive(Clone, Debug, PartialEq, Eq)]
pub struct ParseError {
    pub line: usize,
    pub message: String,
}
impl fmt::Display for ParseError {
    fn fmt(&self, f: &mut fmt::Formatter<'_>) -> fmt::Result {
        write!(f, "line {}: {}", self.line, self.message)
    }
}
impl std::error::Error for ParseError {}

fn error(line: usize, message: impl Into<String>) -> ParseError {
    ParseError {
        line,
        message: message.into(),
    }
}
