//! What a legalized integer's carrier holds above its source bits (Python's `isel/extensions.py`).
//!
//! An integer carrier defines the low source bits of its value; above them its bits are
//! unspecified unless its type declares an [`Extension`]: the bits up to `extent_bits` copy the
//! sign bit, are zero, or both, which a nonnegative value whose top source bit is clear satisfies
//! at once. The ABI states what it requires of arguments and return values by the same record. A
//! value satisfies a requirement it `covers()`.

/// How a carrier's bits above its source bits copy them (Python's `ExtensionKind` of
/// `isel/extensions.py`): the sign bit, zeros, or both at once, as a nonnegative value whose
/// top source bit is clear has. Both is never an ABI requirement, which names one kind; a load
/// extends by sign or with zeros.
pub use crate::mir::generic::ExtensionKind;

impl ExtensionKind {
    pub fn text(self) -> &'static str {
        crate::mir::generic::Symbol::name(self)
    }
}

/// What a legalized integer's carrier holds above its source bits, up to `extent_bits` (Python's
/// `Extension`): the ABI's promise of an argument or result, or a carrier's declaration.
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub struct Extension {
    pub kind: ExtensionKind,
    pub source_bits: u32,
    pub extent_bits: u32,
}

impl Extension {
    /// Whether the value is extended by `kind` to at least `width` bits: the same kind, or both,
    /// which covers either.
    pub fn covers(&self, kind: ExtensionKind, width: u32) -> bool {
        (self.kind == kind || self.kind == ExtensionKind::Both) && self.extent_bits >= width
    }
}

/// The extension of an integer constant `value` of `source_bits` in a carrier, which holds
/// `value` itself (selection materializes it so): the parser's signed value, a sign extension,
/// and a zero extension as well where it is not negative. An `i1` true stays 1, which sets the
/// top source bit: only a zero extension (Python's `constant_extension`).
pub fn constant_extension(
    value: &num_bigint::BigInt,
    source_bits: u32,
    carrier_bits: u32,
) -> Extension {
    let kind = if value.sign() == num_bigint::Sign::Minus {
        ExtensionKind::Sign
    } else if (value >> (source_bits.max(1) - 1)) != num_bigint::BigInt::from(0) {
        ExtensionKind::Zero
    } else {
        ExtensionKind::Both
    };
    Extension {
        kind,
        source_bits,
        extent_bits: carrier_bits,
    }
}
