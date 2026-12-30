//! Call frame directives and their positions in emitted code.
use crate::hash::HashMap;
use crate::ir::{BlockId, OperationId};
use crate::x86::registers::Register;

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum CfiKind {
    /// CFA = register + offset.
    DefCfa,
    /// CFA = the CFA's register + offset.
    DefCfaOffset,
    /// CFA = register + the CFA's offset.
    DefCfaRegister,
    /// The caller's value of register is at CFA + offset.
    Offset,
    /// The caller's value of register is in register `other`.
    Register,
    /// The caller's value of register is in itself, the CIE's rule.
    Restore,
    /// The caller's value of register is lost.
    Undefined,
}

impl CfiKind {
    fn name(self) -> &'static str {
        match self {
            Self::DefCfa => "def_cfa",
            Self::DefCfaOffset => "def_cfa_offset",
            Self::DefCfaRegister => "def_cfa_register",
            Self::Offset => "offset",
            Self::Register => "register",
            Self::Restore => "restore",
            Self::Undefined => "undefined",
        }
    }
    fn has_offset(self) -> bool {
        matches!(self, Self::DefCfa | Self::DefCfaOffset | Self::Offset)
    }
}

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub struct CfiDirective {
    pub kind: CfiKind,
    pub register: Option<Register>,
    pub offset: i64,
    pub other: Option<Register>,
}

impl CfiDirective {
    /// The directive as the assembler reads it, e.g. `.cfi_def_cfa_offset 16`, without
    /// indentation.
    pub fn assembly(&self, register_name: impl Fn(Register) -> String) -> String {
        let mut arguments: Vec<String> = [self.register, self.other]
            .into_iter()
            .flatten()
            .map(register_name)
            .collect();
        if self.kind.has_offset() {
            arguments.push(self.offset.to_string());
        }
        format!(".cfi_{} {}", self.kind.name(), arguments.join(", "))
    }
}

/// The directives at the top of blocks and after operations (only blocks and operations of the
/// laid-out function that are emitted, and only where a row changes).
#[derive(Debug, Default)]
pub struct CfiRows {
    pub at_top: HashMap<BlockId, Vec<CfiDirective>>,
    pub after: HashMap<OperationId, Vec<CfiDirective>>,
}
