//! `x86_emit_function` and the module writer: the assembly text (Python `x86/emit.py`,
//! `x86/emit_data.py`, `x86/unwind.py`, `x86/lsda.py` and the module part of `cg_test.py`).
//!
//! * `format`: the object formats (ELF, Mach-O, COFF), symbol names, directives.
//! * `function`: one function's assembly.
//! * `data`: globals, constants and the exception data of the module.
//! * `unwind`, `lsda`: CFI rows and exception tables.

pub mod data;
pub mod format;
pub mod function;
pub mod lsda;
pub mod unwind;

use crate::mir::Module;
use crate::x86::policy::X86Policy;

/// What the writer keeps between the functions of a module (Python's `CGContext` parts for
/// assembly): the text so far, the function number, symbol names.
#[derive(Default)]
pub struct AsmWriter {
    pub out: String,
    pub function_number: usize,
}

impl AsmWriter {
    pub fn new(_module: &Module) -> Self {
        Self::default()
    }
}

/// The assembly of function `index` of `module`, once its passes have run (Python `_emit_function`).
pub fn emit_function(_module: &mut Module, _index: usize, _policy: &X86Policy, _writer: &mut AsmWriter) -> Result<(), String> {
    Err("x86_emit_function is not ported yet".into())
}

/// What follows the functions: exception data, globals, declarations' directives and the footer
/// (Python `_emit_module`).
pub fn finish_module(_module: &Module, _writer: &mut AsmWriter) -> Result<(), String> {
    Err("the module writer is not ported yet".into())
}
