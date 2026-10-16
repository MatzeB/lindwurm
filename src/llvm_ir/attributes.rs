//! Built-in LLVM attribute kinds. Quoted string attributes have their own
//! open-ended byte-valued namespace. Entries follow LLVM Attributes.td, with
//! newer structured forms already supported by this frontend included below.
use std::{fmt, str::FromStr};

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
    ($($kind:ident => ($name:literal, $form:ident),)+) => {
        #[derive(Clone, Copy, Debug, PartialEq, Eq, Hash)]
        pub enum AttributeKind { $($kind,)+ }
        impl AttributeKind {
            pub const ALL: &'static [Self] = &[$(Self::$kind,)+];
            pub const fn as_str(self) -> &'static str { match self { $(Self::$kind => $name,)+ } }
            pub const fn form(self) -> AttributeForm { match self { $(Self::$kind => AttributeForm::$form,)+ } }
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
    Alignment => ("align", Integer),
    AllocAlign => ("allocalign", Flag),
    AllocKind => ("allockind", AllocationKind),
    AllocatedPointer => ("allocptr", Flag),
    AllocSize => ("allocsize", AllocationSize),
    AlwaysInline => ("alwaysinline", Flag),
    Builtin => ("builtin", Flag),
    ByVal => ("byval", Type),
    ByRef => ("byref", Type),
    NoUndef => ("noundef", Flag),
    Cold => ("cold", Flag),
    Convergent => ("convergent", Flag),
    Hot => ("hot", Flag),
    Dereferenceable => ("dereferenceable", Integer),
    DereferenceableOrNull => ("dereferenceable_or_null", Integer),
    DisableSanitizerInstrumentation => ("disable_sanitizer_instrumentation", Flag),
    ElementType => ("elementtype", Type),
    FnRetThunkExtern => ("fn_ret_thunk_extern", Flag),
    InAlloca => ("inalloca", Type),
    InlineHint => ("inlinehint", Flag),
    InReg => ("inreg", Flag),
    JumpTable => ("jumptable", Flag),
    Memory => ("memory", Memory),
    NoFPClass => ("nofpclass", NoFpClass),
    MinSize => ("minsize", Flag),
    Naked => ("naked", Flag),
    Nest => ("nest", Flag),
    NoAlias => ("noalias", Flag),
    NoBuiltin => ("nobuiltin", Flag),
    NoCallback => ("nocallback", Flag),
    NoCapture => ("nocapture", Flag),
    NoDuplicate => ("noduplicate", Flag),
    NoFree => ("nofree", Flag),
    DeadOnUnwind => ("dead_on_unwind", Flag),
    NoImplicitFloat => ("noimplicitfloat", Flag),
    NoInline => ("noinline", Flag),
    NonLazyBind => ("nonlazybind", Flag),
    NoMerge => ("nomerge", Flag),
    NonNull => ("nonnull", Flag),
    NoRecurse => ("norecurse", Flag),
    NoRedZone => ("noredzone", Flag),
    NoReturn => ("noreturn", Flag),
    NoSync => ("nosync", Flag),
    NoCfCheck => ("nocf_check", Flag),
    NoProfile => ("noprofile", Flag),
    SkipProfile => ("skipprofile", Flag),
    NoUnwind => ("nounwind", Flag),
    NoSanitizeBounds => ("nosanitize_bounds", Flag),
    NoSanitizeCoverage => ("nosanitize_coverage", Flag),
    NullPointerIsValid => ("null_pointer_is_valid", Flag),
    OptimizeForDebugging => ("optdebug", Flag),
    OptForFuzzing => ("optforfuzzing", Flag),
    OptimizeForSize => ("optsize", Flag),
    OptimizeNone => ("optnone", Flag),
    Preallocated => ("preallocated", Type),
    Range => ("range", Range),
    ReadNone => ("readnone", Flag),
    ReadOnly => ("readonly", Flag),
    Returned => ("returned", Flag),
    ImmArg => ("immarg", Flag),
    ReturnsTwice => ("returns_twice", Flag),
    SafeStack => ("safestack", Flag),
    ShadowCallStack => ("shadowcallstack", Flag),
    SExt => ("signext", Flag),
    StackAlignment => ("alignstack", Integer),
    Speculatable => ("speculatable", Flag),
    StackProtect => ("ssp", Flag),
    StackProtectReq => ("sspreq", Flag),
    StackProtectStrong => ("sspstrong", Flag),
    StrictFP => ("strictfp", Flag),
    StructRet => ("sret", Type),
    SanitizeAddress => ("sanitize_address", Flag),
    SanitizeThread => ("sanitize_thread", Flag),
    SanitizeMemory => ("sanitize_memory", Flag),
    SanitizeHWAddress => ("sanitize_hwaddress", Flag),
    SanitizeMemTag => ("sanitize_memtag", Flag),
    SpeculativeLoadHardening => ("speculative_load_hardening", Flag),
    SwiftError => ("swifterror", Flag),
    SwiftSelf => ("swiftself", Flag),
    SwiftAsync => ("swiftasync", Flag),
    UWTable => ("uwtable", UnwindTable),
    VScaleRange => ("vscale_range", VScaleRange),
    WillReturn => ("willreturn", Flag),
    Writable => ("writable", Flag),
    WriteOnly => ("writeonly", Flag),
    ZExt => ("zeroext", Flag),
    MustProgress => ("mustprogress", Flag),
    PresplitCoroutine => ("presplitcoroutine", Flag),
    CoroDestroyOnlyWhenComplete => ("coro_only_destroy_when_complete", Flag),
    // Legacy memory-effect spellings still accepted by LLVM's reader.
    ArgMemOnly => ("argmemonly", Flag),
    InaccessibleMemOnly => ("inaccessiblememonly", Flag),
    InaccessibleMemOrArgMemOnly => ("inaccessiblemem_or_argmemonly", Flag),
    Captures => ("captures", Captures),
    Initializes => ("initializes", Initializes),
}
