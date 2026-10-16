//! Typed memory effects, pointer captures, and initialization ranges.
use std::{fmt, str::FromStr};

macro_rules! keywords {
    ($name:ident { $($variant:ident => $text:literal),+ $(,)? }) => {
        #[derive(Clone, Copy, Debug, PartialEq, Eq, Hash)]
        pub enum $name { $($variant),+ }
        impl fmt::Display for $name {
            fn fmt(&self, f: &mut fmt::Formatter<'_>) -> fmt::Result {
                f.write_str(match self { $(Self::$variant => $text),+ })
            }
        }
        impl FromStr for $name {
            type Err = ();
            fn from_str(text: &str) -> Result<Self, ()> {
                match text { $($text => Ok(Self::$variant)),+, _ => Err(()) }
            }
        }
    };
}

keywords!(MemoryAccess { None => "none", Read => "read", Write => "write", ReadWrite => "readwrite" });
keywords!(MemoryLocation {
    Argument => "argmem", Inaccessible => "inaccessiblemem", Errno => "errnomem",
    Target0 => "target_mem0", Target1 => "target_mem1"
});
keywords!(CaptureComponent {
    None => "none", Address => "address", AddressIsNull => "address_is_null",
    Provenance => "provenance", ReadProvenance => "read_provenance"
});
keywords!(AllocationKind {
    Allocate => "alloc", Reallocate => "realloc", Free => "free",
    Uninitialized => "uninitialized", Zeroed => "zeroed", Aligned => "aligned"
});
keywords!(UnwindTableKind { Synchronous => "sync", Asynchronous => "async" });

#[derive(Clone, Copy, Debug, PartialEq, Eq, Hash)]
#[repr(u16)]
pub enum FpClass {
    SignalingNan = 1,
    QuietNan = 2,
    NegativeInfinity = 4,
    NegativeNormal = 8,
    NegativeSubnormal = 16,
    NegativeZero = 32,
    PositiveZero = 64,
    PositiveSubnormal = 128,
    PositiveNormal = 256,
    PositiveInfinity = 512,
}

/// LLVM's ten floating point classes. Empty masks are useful for analysis;
/// the nofpclass attribute requires a nonempty mask.
#[derive(Clone, Copy, Debug, Default, PartialEq, Eq, Hash)]
pub struct FpClassMask(u16);

impl FpClassMask {
    pub const ALL: Self = Self(1023);
    pub const NAN: Self = Self(3);
    pub const INFINITY: Self = Self(516);
    pub const ZERO: Self = Self(96);
    pub const SUBNORMAL: Self = Self(144);
    pub const NORMAL: Self = Self(264);

    pub fn from_bits(bits: u16) -> Option<Self> {
        (bits & !Self::ALL.0 == 0).then_some(Self(bits))
    }
    pub fn bits(self) -> u16 {
        self.0
    }
    pub fn is_empty(self) -> bool {
        self.0 == 0
    }
    pub fn contains(self, class: FpClass) -> bool {
        self.0 & class as u16 != 0
    }
}

impl From<FpClass> for FpClassMask {
    fn from(class: FpClass) -> Self {
        Self(class as u16)
    }
}

impl std::ops::BitOr for FpClassMask {
    type Output = Self;
    fn bitor(self, other: Self) -> Self {
        Self(self.0 | other.0)
    }
}

const FP_CLASS_NAMES: &[(u16, &str)] = &[
    (1023, "all"),
    (3, "nan"),
    (1, "snan"),
    (2, "qnan"),
    (516, "inf"),
    (4, "ninf"),
    (512, "pinf"),
    (96, "zero"),
    (32, "nzero"),
    (64, "pzero"),
    (144, "sub"),
    (16, "nsub"),
    (128, "psub"),
    (264, "norm"),
    (8, "nnorm"),
    (256, "pnorm"),
];

impl FromStr for FpClassMask {
    type Err = ();
    fn from_str(text: &str) -> Result<Self, ()> {
        if let Ok(bits) = text.trim().parse::<u16>() {
            return Self::from_bits(bits).ok_or(());
        }
        let mut bits = 0;
        let mut seen = false;
        for word in text.split_whitespace() {
            bits |= FP_CLASS_NAMES
                .iter()
                .find(|(_, name)| *name == word)
                .ok_or(())?
                .0;
            seen = true;
        }
        if seen { Ok(Self(bits)) } else { Err(()) }
    }
}

impl fmt::Display for FpClassMask {
    fn fmt(&self, f: &mut fmt::Formatter<'_>) -> fmt::Result {
        let mut bits = self.0;
        let mut first = true;
        if bits == 0 {
            return f.write_str("none");
        }
        for &(mask, name) in FP_CLASS_NAMES {
            if bits & mask == mask {
                if !first {
                    f.write_str(" ")?;
                }
                f.write_str(name)?;
                bits &= !mask;
                first = false;
            }
        }
        Ok(())
    }
}

#[derive(Clone, Debug, PartialEq, Eq)]
pub struct MemoryEffects {
    pub default: MemoryAccess,
    pub locations: Vec<(MemoryLocation, MemoryAccess)>,
}

impl MemoryEffects {
    pub fn access(&self, location: MemoryLocation) -> MemoryAccess {
        self.locations
            .iter()
            .rev()
            .find(|(kind, _)| *kind == location)
            .map_or(self.default, |(_, access)| *access)
    }
}

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum CaptureLocation {
    Other,
    Return,
}

/// A capture component list, scoped to ordinary locations or the return value.
#[derive(Clone, Debug, PartialEq, Eq)]
pub struct CaptureClause {
    pub location: CaptureLocation,
    pub components: Vec<CaptureComponent>,
}

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub struct InitializationRange {
    pub lower: i64,
    pub upper: i64,
}
