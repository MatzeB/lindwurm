//! Python exceptions raised out of Rust code that has no error path.
//!
//! Python raises some errors deep in code whose Rust counterpart returns no `Result`: a malformed
//! keyword string read in a pass (`InvalidKeywordError`), a `ValueError` of a helper such as
//! `element_bits`. [`raise`] unwinds with the error without going through the panic hook, so
//! nothing is printed; [`catch`] at a driver's entry turns it back into an error, which the
//! driver reports as Python's does. Code that catches panics on the way passes a raised error on
//! ([`reraise`]).

use std::any::Any;
use std::fmt;

use crate::llvm_ir::keywords::InvalidKeywordError;

/// An error raised with [`raise`], by the Python exception it stands for.
#[derive(Debug, Clone, PartialEq, Eq)]
pub enum Raised {
    InvalidKeyword(InvalidKeywordError),
    /// Python's InlineAsmRegistersError, reported as rejected input by both drivers.
    InlineAsmRegisters(String),
    AllocationEdge(String),
    /// A `ValueError` and its message.
    Value(String),
    /// A plain `Exception`, such as a `TODO`, and its message.
    Exception(String),
}

impl fmt::Display for Raised {
    fn fmt(&self, f: &mut fmt::Formatter<'_>) -> fmt::Result {
        match self {
            Raised::InvalidKeyword(error) => error.fmt(f),
            Raised::InlineAsmRegisters(message)
            | Raised::AllocationEdge(message)
            | Raised::Value(message)
            | Raised::Exception(message) => f.write_str(message),
        }
    }
}

impl std::error::Error for Raised {}

impl From<InvalidKeywordError> for Raised {
    fn from(error: InvalidKeywordError) -> Self {
        Raised::InvalidKeyword(error)
    }
}

/// Raise `error` as Python does, out of code that has no error path.
pub fn raise(error: impl Into<Raised>) -> ! {
    std::panic::resume_unwind(Box::new(error.into()))
}

/// Raise Python's `ValueError(message)`.
pub fn value_error(message: impl Into<String>) -> ! {
    raise(Raised::Value(message.into()))
}

/// Raise Python's `Exception(message)`.
pub fn raise_exception(message: impl Into<String>) -> ! {
    raise(Raised::Exception(message.into()))
}

/// Run `work`, turning an error it [`raise`]s into `Err`. Other panics go on.
pub fn catch<R>(work: impl FnOnce() -> R) -> Result<R, Raised> {
    std::panic::catch_unwind(std::panic::AssertUnwindSafe(work)).map_err(|payload| {
        match payload.downcast::<Raised>() {
            Ok(error) => *error,
            Err(payload) => std::panic::resume_unwind(payload),
        }
    })
}

/// The panic `payload` of a caught unwinding, unless it is a raised error: that one is raised
/// again, for the catch of the driver.
pub fn reraise(payload: Box<dyn Any + Send>) -> Box<dyn Any + Send> {
    match payload.downcast::<Raised>() {
        Ok(error) => raise(*error),
        Err(payload) => payload,
    }
}
