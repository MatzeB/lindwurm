//! The MIR scanner and parser (Python's `mir_parse/`): `.mi` text to MIR.
mod parse;
pub(crate) mod scan;

pub(crate) use parse::parse_with_target;
pub use parse::{ParseError, parse_file};
pub use scan::quote_string;
