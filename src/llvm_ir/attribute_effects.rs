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
