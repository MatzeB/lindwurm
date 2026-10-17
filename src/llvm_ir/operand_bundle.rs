//! LLVM's built-in operand bundle identities; extension tags remain open bytes.

/// Built-in bundle identities from LLVMContext. This is a classification, not a
/// closed namespace: an OperandBundle can carry any byte-valued extension tag.
#[derive(Clone, Copy, Debug, PartialEq, Eq, Hash)]
pub enum OperandBundleKind {
    Deopt,
    Funclet,
    GcTransition,
    CfGuardTarget,
    Preallocated,
    GcLive,
    ClangArcAttachedCall,
    PtrAuth,
    Kcfi,
    ConvergenceControl,
}

impl OperandBundleKind {
    pub const ALL: &'static [Self] = &[
        Self::Deopt,
        Self::Funclet,
        Self::GcTransition,
        Self::CfGuardTarget,
        Self::Preallocated,
        Self::GcLive,
        Self::ClangArcAttachedCall,
        Self::PtrAuth,
        Self::Kcfi,
        Self::ConvergenceControl,
    ];

    pub const fn tag(self) -> &'static [u8] {
        match self {
            Self::Deopt => b"deopt",
            Self::Funclet => b"funclet",
            Self::GcTransition => b"gc-transition",
            Self::CfGuardTarget => b"cfguardtarget",
            Self::Preallocated => b"preallocated",
            Self::GcLive => b"gc-live",
            Self::ClangArcAttachedCall => b"clang.arc.attachedcall",
            Self::PtrAuth => b"ptrauth",
            Self::Kcfi => b"kcfi",
            Self::ConvergenceControl => b"convergencectrl",
        }
    }

    pub fn from_tag(tag: &[u8]) -> Option<Self> {
        Self::ALL.iter().copied().find(|kind| kind.tag() == tag)
    }
}
