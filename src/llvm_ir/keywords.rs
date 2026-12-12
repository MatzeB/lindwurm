//! Decoding LLVM strings that hold language keywords (Python's `llvm_ir/keywords.py`).
//!
//! Python raises `InvalidKeywordError` wherever such a string is read, deep in a pass as well,
//! and the drivers report it. Where the Rust code has no error path, [`raise`] unwinds with the
//! error ([`crate::raise`]) and the driver's catch turns it back into an error.

use std::fmt;

/// A keyword string that cannot be read as text.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct InvalidKeywordError(pub String);

impl fmt::Display for InvalidKeywordError {
    fn fmt(&self, f: &mut fmt::Formatter<'_>) -> fmt::Result {
        f.write_str(&self.0)
    }
}

impl std::error::Error for InvalidKeywordError {}

/// `value` as text; `what` names it in the error.
pub fn decode_keyword<'a>(value: &'a [u8], what: &str) -> Result<&'a str, InvalidKeywordError> {
    std::str::from_utf8(value)
        .map_err(|_| InvalidKeywordError(format!("invalid {what}: expected UTF-8")))
}

/// Raise `error` as Python does, out of code that has no error path ([`crate::raise::raise`]).
pub fn raise(error: InvalidKeywordError) -> ! {
    crate::raise::raise(error)
}

/// Run `work`, turning an `InvalidKeywordError` it [`raise`]s into `Err`. Other errors and
/// panics go on.
pub fn catch<R>(work: impl FnOnce() -> R) -> Result<R, InvalidKeywordError> {
    match crate::raise::catch(work) {
        Ok(result) => Ok(result),
        Err(crate::raise::Raised::InvalidKeyword(error)) => Err(error),
        Err(other) => crate::raise::raise(other),
    }
}
