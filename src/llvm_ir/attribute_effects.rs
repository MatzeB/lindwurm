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
    Other => "other", Target0 => "target_mem0", Target1 => "target_mem1"
});

impl MemoryAccess {
    pub const fn may_read(self) -> bool {
        matches!(self, Self::Read | Self::ReadWrite)
    }

    pub const fn may_write(self) -> bool {
        matches!(self, Self::Write | Self::ReadWrite)
    }

    pub const fn union(self, other: Self) -> Self {
        Self::from_permissions(
            self.may_read() || other.may_read(),
            self.may_write() || other.may_write(),
        )
    }

    pub const fn intersection(self, other: Self) -> Self {
        Self::from_permissions(
            self.may_read() && other.may_read(),
            self.may_write() && other.may_write(),
        )
    }

    const fn from_permissions(read: bool, write: bool) -> Self {
        match (read, write) {
            (false, false) => Self::None,
            (true, false) => Self::Read,
            (false, true) => Self::Write,
            (true, true) => Self::ReadWrite,
        }
    }
}

impl MemoryLocation {
    /// `Other` is everything else; without an explicit entry it has the default access.
    pub const ALL: [Self; 6] = [
        Self::Argument,
        Self::Inaccessible,
        Self::Errno,
        Self::Other,
        Self::Target0,
        Self::Target1,
    ];
}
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

#[derive(Clone, Debug, PartialEq, Eq, Hash)]
pub struct MemoryEffects {
    pub default: MemoryAccess,
    pub locations: Vec<(MemoryLocation, MemoryAccess)>,
}

impl MemoryEffects {
    pub const fn unknown() -> Self {
        Self {
            default: MemoryAccess::ReadWrite,
            locations: Vec::new(),
        }
    }

    pub const fn none() -> Self {
        Self {
            default: MemoryAccess::None,
            locations: Vec::new(),
        }
    }

    pub const fn read_only() -> Self {
        Self {
            default: MemoryAccess::Read,
            locations: Vec::new(),
        }
    }

    pub const fn write_only() -> Self {
        Self {
            default: MemoryAccess::Write,
            locations: Vec::new(),
        }
    }

    pub fn access(&self, location: MemoryLocation) -> MemoryAccess {
        self.locations
            .iter()
            .rev()
            .find(|(kind, _)| *kind == location)
            .map_or(self.default, |(_, access)| *access)
    }

    /// Includes unclassified memory represented by the default access, even
    /// when all currently named locations have explicit overrides.
    pub fn overall_access(&self) -> MemoryAccess {
        MemoryLocation::ALL
            .into_iter()
            .fold(self.default, |access, location| {
                access.union(self.access(location))
            })
    }

    /// Combine possible effects, retaining default behavior for new locations.
    /// Results omit redundant overrides and contain each location at most once.
    pub fn union(&self, other: &Self) -> Self {
        self.combine(other, MemoryAccess::union)
    }

    /// Effects permitted by both independent restrictions, at each location.
    pub fn intersection(&self, other: &Self) -> Self {
        self.combine(other, MemoryAccess::intersection)
    }

    fn combine(&self, other: &Self, op: fn(MemoryAccess, MemoryAccess) -> MemoryAccess) -> Self {
        let default = op(self.default, other.default);
        let locations = MemoryLocation::ALL
            .into_iter()
            .filter_map(|location| {
                let access = op(self.access(location), other.access(location));
                (access != default).then_some((location, access))
            })
            .collect();
        Self { default, locations }
    }
}

#[derive(Clone, Copy, Debug, PartialEq, Eq, Hash)]
pub enum CaptureLocation {
    Other,
    Return,
}

/// A capture component list, scoped to ordinary locations or the return value.
#[derive(Clone, Debug, PartialEq, Eq, Hash)]
pub struct CaptureClause {
    pub location: CaptureLocation,
    pub components: Vec<CaptureComponent>,
}

#[derive(Clone, Copy, Debug, PartialEq, Eq, Hash)]
pub struct InitializationRange {
    pub lower: i64,
    pub upper: i64,
}
