//! Built-in LLVM attribute kinds. Quoted string attributes have their own
//! open-ended byte-valued namespace. Entries follow LLVM Attributes.td, with
//! newer structured forms already supported by this frontend included below.
use std::{fmt, str::FromStr};

/// The location of an attribute in a function or call signature.
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum AttributePosition {
    Function,
    Return,
    Parameter,
}

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum AttributeForm {
    Flag,
    Integer,
    Type,
    AllocationSize,
    VScaleRange,
    Memory,
    Captures,
    Initializes,
    AllocationKind,
    NoFpClass,
    UnwindTable,
    Range,
}

macro_rules! attribute_kinds {
    ($($kind:ident => ($name:literal, $form:ident, [$($position:ident),+]),)+) => {
        #[derive(Clone, Copy, Debug, PartialEq, Eq, Hash)]
        pub enum AttributeKind { $($kind,)+ }
        impl AttributeKind {
            pub const ALL: &'static [Self] = &[$(Self::$kind,)+];
            pub const fn as_str(self) -> &'static str { match self { $(Self::$kind => $name,)+ } }
            pub const fn form(self) -> AttributeForm { match self { $(Self::$kind => AttributeForm::$form,)+ } }
            /// LLVM's IntAttr payload classification. Structured syntax such
            /// as memory effects or captures can still use an integer payload;
            /// ranges and initialization lists have separate payload classes.
            pub const fn is_integer_encoded(self) -> bool {
                !matches!(self.form(), AttributeForm::Flag | AttributeForm::Type
                    | AttributeForm::Range | AttributeForm::Initializes)
            }
            /// Allowed signature positions, before type and intrinsic-specific checks.
            pub const fn supports_position(self, position: AttributePosition) -> bool {
                match self { $(Self::$kind => matches!(position, $(AttributePosition::$position)|+),)+ }
            }
        }
        impl fmt::Display for AttributeKind {
            fn fmt(&self, f: &mut fmt::Formatter<'_>) -> fmt::Result { f.write_str(self.as_str()) }
        }
        impl FromStr for AttributeKind {
            type Err = ();
            fn from_str(name: &str) -> Result<Self, ()> {
                match name { $($name => Ok(Self::$kind),)+ _ => Err(()) }
            }
        }
    };
}

attribute_kinds! {
    Alignment => ("align", Integer, [Parameter, Return]),
    AllocAlign => ("allocalign", Flag, [Parameter]),
    AllocKind => ("allockind", AllocationKind, [Function]),
    AllocatedPointer => ("allocptr", Flag, [Parameter]),
    AllocSize => ("allocsize", AllocationSize, [Function]),
    AlwaysInline => ("alwaysinline", Flag, [Function]),
    Builtin => ("builtin", Flag, [Function]),
    ByVal => ("byval", Type, [Parameter]),
    ByRef => ("byref", Type, [Parameter]),
    NoUndef => ("noundef", Flag, [Parameter, Return]),
    Cold => ("cold", Flag, [Function]),
    Convergent => ("convergent", Flag, [Function]),
    Hot => ("hot", Flag, [Function]),
    Dereferenceable => ("dereferenceable", Integer, [Parameter, Return]),
    DereferenceableOrNull => ("dereferenceable_or_null", Integer, [Parameter, Return]),
    DisableSanitizerInstrumentation => ("disable_sanitizer_instrumentation", Flag, [Function]),
    ElementType => ("elementtype", Type, [Parameter]),
    FnRetThunkExtern => ("fn_ret_thunk_extern", Flag, [Function]),
    HybridPatchable => ("hybrid_patchable", Flag, [Function]),
    InAlloca => ("inalloca", Type, [Parameter]),
    InlineHint => ("inlinehint", Flag, [Function]),
    InReg => ("inreg", Flag, [Parameter, Return]),
    JumpTable => ("jumptable", Flag, [Function]),
    Memory => ("memory", Memory, [Function]),
    NoFPClass => ("nofpclass", NoFpClass, [Parameter, Return]),
    MinSize => ("minsize", Flag, [Function]),
    Naked => ("naked", Flag, [Function]),
    Nest => ("nest", Flag, [Parameter]),
    NoAlias => ("noalias", Flag, [Parameter, Return]),
    NoBuiltin => ("nobuiltin", Flag, [Function]),
    NoCallback => ("nocallback", Flag, [Function]),
    NoCreateUndefOrPoison => ("nocreateundeforpoison", Flag, [Function]),
    NoDivergenceSource => ("nodivergencesource", Flag, [Function]),
    NoCapture => ("nocapture", Flag, [Parameter]),
    NoDuplicate => ("noduplicate", Flag, [Function]),
    NoFree => ("nofree", Flag, [Function, Parameter]),
    DeadOnUnwind => ("dead_on_unwind", Flag, [Parameter]),
    DeadOnReturn => ("dead_on_return", Flag, [Parameter]),
    NoExt => ("noext", Flag, [Parameter, Return]),
    NoImplicitFloat => ("noimplicitfloat", Flag, [Function]),
    NoInline => ("noinline", Flag, [Function]),
    NonLazyBind => ("nonlazybind", Flag, [Function]),
    NoMerge => ("nomerge", Flag, [Function]),
    NonNull => ("nonnull", Flag, [Parameter, Return]),
    NoRecurse => ("norecurse", Flag, [Function]),
    NoRedZone => ("noredzone", Flag, [Function]),
    NoReturn => ("noreturn", Flag, [Function]),
    NoSync => ("nosync", Flag, [Function]),
    NoCfCheck => ("nocf_check", Flag, [Function]),
    NoProfile => ("noprofile", Flag, [Function]),
    SkipProfile => ("skipprofile", Flag, [Function]),
    NoUnwind => ("nounwind", Flag, [Function]),
    NoSanitizeBounds => ("nosanitize_bounds", Flag, [Function]),
    NoSanitizeCoverage => ("nosanitize_coverage", Flag, [Function]),
    NullPointerIsValid => ("null_pointer_is_valid", Flag, [Function]),
    OptimizeForDebugging => ("optdebug", Flag, [Function]),
    OptForFuzzing => ("optforfuzzing", Flag, [Function]),
    OptimizeForSize => ("optsize", Flag, [Function]),
    OptimizeNone => ("optnone", Flag, [Function]),
    Preallocated => ("preallocated", Type, [Function, Parameter]),
    Range => ("range", Range, [Parameter, Return]),
    ReadNone => ("readnone", Flag, [Parameter, Function]),
    ReadOnly => ("readonly", Flag, [Parameter, Function]),
    Returned => ("returned", Flag, [Parameter]),
    ImmArg => ("immarg", Flag, [Parameter]),
    ReturnsTwice => ("returns_twice", Flag, [Function]),
    SafeStack => ("safestack", Flag, [Function]),
    ShadowCallStack => ("shadowcallstack", Flag, [Function]),
    SExt => ("signext", Flag, [Parameter, Return]),
    StackAlignment => ("alignstack", Integer, [Function, Parameter, Return]),
    Speculatable => ("speculatable", Flag, [Function]),
    StackProtect => ("ssp", Flag, [Function]),
    StackProtectReq => ("sspreq", Flag, [Function]),
    StackProtectStrong => ("sspstrong", Flag, [Function]),
    StrictFP => ("strictfp", Flag, [Function]),
    StructRet => ("sret", Type, [Parameter]),
    SanitizeAddress => ("sanitize_address", Flag, [Function]),
    SanitizeThread => ("sanitize_thread", Flag, [Function]),
    SanitizeMemory => ("sanitize_memory", Flag, [Function]),
    SanitizeType => ("sanitize_type", Flag, [Function]),
    SanitizeNumericalStability => ("sanitize_numerical_stability", Flag, [Function]),
    SanitizeRealtime => ("sanitize_realtime", Flag, [Function]),
    SanitizeRealtimeBlocking => ("sanitize_realtime_blocking", Flag, [Function]),
    SanitizeHWAddress => ("sanitize_hwaddress", Flag, [Function]),
    SanitizeMemTag => ("sanitize_memtag", Flag, [Function]),
    SpeculativeLoadHardening => ("speculative_load_hardening", Flag, [Function]),
    SwiftError => ("swifterror", Flag, [Parameter]),
    SwiftSelf => ("swiftself", Flag, [Parameter]),
    SwiftAsync => ("swiftasync", Flag, [Parameter]),
    UWTable => ("uwtable", UnwindTable, [Function]),
    VScaleRange => ("vscale_range", VScaleRange, [Function]),
    WillReturn => ("willreturn", Flag, [Function]),
    Writable => ("writable", Flag, [Parameter]),
    WriteOnly => ("writeonly", Flag, [Parameter, Function]),
    ZExt => ("zeroext", Flag, [Parameter, Return]),
    MustProgress => ("mustprogress", Flag, [Function]),
    PresplitCoroutine => ("presplitcoroutine", Flag, [Function]),
    CoroDestroyOnlyWhenComplete => ("coro_only_destroy_when_complete", Flag, [Function]),
    CoroElideSafe => ("coro_elide_safe", Flag, [Function]),
    // Legacy memory-effect spellings still accepted by LLVM's reader.
    ArgMemOnly => ("argmemonly", Flag, [Function]),
    InaccessibleMemOnly => ("inaccessiblememonly", Flag, [Function]),
    InaccessibleMemOrArgMemOnly => ("inaccessiblemem_or_argmemonly", Flag, [Function]),
    Captures => ("captures", Captures, [Parameter]),
    Initializes => ("initializes", Initializes, [Parameter]),
}

/// A set of attribute kinds.
#[derive(Clone, Copy, Debug, Default, PartialEq, Eq)]
pub(crate) struct AttributeKindSet(u128);

const _: () = assert!(AttributeKind::ALL.len() <= u128::BITS as usize);

impl AttributeKindSet {
    /// Add `kind`; whether it was not in the set yet.
    pub(crate) fn insert(&mut self, kind: AttributeKind) -> bool {
        let new = !self.contains(kind);
        self.0 |= 1 << kind as u32;
        new
    }
    pub(crate) fn contains(&self, kind: AttributeKind) -> bool {
        self.0 & 1 << kind as u32 != 0
    }
}

impl FromIterator<AttributeKind> for AttributeKindSet {
    fn from_iter<I: IntoIterator<Item = AttributeKind>>(kinds: I) -> Self {
        let mut set = Self::default();
        for kind in kinds {
            set.insert(kind);
        }
        set
    }
}
