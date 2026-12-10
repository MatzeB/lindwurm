//! The memory a function or call may touch, from its LLVM attributes (Python's
//! `llvm_ir/memory_effects.py`).
//!
//! `memory(...)` gives a mod/ref kind per location: `argmem`, memory reached through pointer
//! arguments; `inaccessiblemem`, memory no pointer visible to the IR reaches; `errnomem`, errno;
//! `target_mem0` and `target_mem1`, target-defined; and `other`, everything else. A leading kind
//! without a location is the default of the locations not named. The attributes it replaced,
//! `readnone`, `readonly`, `writeonly`, `argmemonly`, `inaccessiblememonly` and
//! `inaccessiblemem_or_argmemonly`, mean the same restrictions; several restrict together. A
//! pointer parameter's `readnone`, `readonly` and `writeonly` restrict what the function does
//! through that argument (`argument_mod_ref`). A spelling not known here restricts nothing.
//!
//! The attributes come as generic MIR records (`Attribute(name=..., argument=...)`) for a call
//! site, or as LLVM IR attributes for a declaration or an intrinsic.
use crate::llvm_ir::{Attribute, MemoryAccess, MemoryLocation};
use crate::mir::DataValue;

/// Bit 1: may read; bit 2: may write.
pub type ModRef = u8;
pub const REF: ModRef = 1;
pub const MOD: ModRef = 2;
pub const MODREF: ModRef = 3;

/// The locations, in Python's `LOCATIONS` order.
pub const LOCATIONS: [&str; 6] = [
    "argmem",
    "inaccessiblemem",
    "errnomem",
    "other",
    "target_mem0",
    "target_mem1",
];

/// A mod/ref kind for each of [`LOCATIONS`].
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub struct MemoryEffects(pub [ModRef; 6]);

impl Default for MemoryEffects {
    fn default() -> Self {
        Self([MODREF; 6])
    }
}

impl MemoryEffects {
    pub fn intersect(self, other: Self) -> Self {
        let mut kinds = self.0;
        for (kind, other) in kinds.iter_mut().zip(other.0) {
            *kind &= other;
        }
        Self(kinds)
    }

    /// These effects restricted to `locations`.
    pub fn only(self, locations: &[&str]) -> Self {
        let mut kinds = self.0;
        for (kind, location) in kinds.iter_mut().zip(LOCATIONS) {
            if !locations.contains(&location) {
                *kind = 0;
            }
        }
        Self(kinds)
    }

    pub fn writes(&self) -> bool {
        self.0.iter().any(|kind| kind & MOD != 0)
    }
}

fn kind_of(name: &str) -> Option<ModRef> {
    Some(match name {
        "none" => 0,
        "read" => REF,
        "write" => MOD,
        "readwrite" => MODREF,
        _ => return None,
    })
}

/// The effects `memory(text)` describes, or none for a spelling not known here.
pub fn parse_memory(text: &str) -> Option<MemoryEffects> {
    let mut default = None;
    let mut named: Vec<(&str, ModRef)> = Vec::new();
    for part in text.split(',') {
        let part = part.trim();
        match part.split_once(':') {
            None => {
                let kind = kind_of(part)?;
                if default.is_some() {
                    return None;
                }
                default = Some(kind);
            }
            Some((location, kind)) => {
                let (location, kind) = (location.trim(), kind_of(kind.trim())?);
                if !LOCATIONS.contains(&location) {
                    return None;
                }
                named.push((location, kind));
            }
        }
    }
    let base = default.unwrap_or(0);
    let mut kinds = [base; 6];
    for (kind, location) in kinds.iter_mut().zip(LOCATIONS) {
        if let Some(&(_, named)) = named.iter().rev().find(|(l, _)| *l == location) {
            *kind = named;
        }
    }
    Some(MemoryEffects(kinds))
}

/// What one attribute that is no string attribute says.
enum Named {
    Flag(String),
    Memory(MemoryEffects),
    Other,
}

fn restrict(effects: MemoryEffects, attribute: Named) -> MemoryEffects {
    match attribute {
        Named::Memory(parsed) => effects.intersect(parsed),
        Named::Flag(name) => match name.as_str() {
            "readnone" => effects.intersect(MemoryEffects([0; 6])),
            "readonly" => effects.intersect(MemoryEffects([REF; 6])),
            "writeonly" => effects.intersect(MemoryEffects([MOD; 6])),
            "argmemonly" => effects.only(&["argmem"]),
            "inaccessiblememonly" => effects.only(&["inaccessiblemem"]),
            "inaccessiblemem_or_argmemonly" => effects.only(&["argmem", "inaccessiblemem"]),
            _ => effects,
        },
        Named::Other => effects,
    }
}

fn record_name(attribute: &DataValue) -> Option<Named> {
    let DataValue::Constructor(_, fields) = attribute else {
        return None;
    };
    let field = |name: &str| fields.iter().find(|(k, _)| k == name).map(|(_, v)| v);
    if field("is_string") == Some(&DataValue::Bool(true)) {
        return None;
    }
    let Some(DataValue::String(name)) = field("name") else {
        return None;
    };
    if name == "memory" {
        return match field("argument") {
            Some(DataValue::String(text)) => Some(match text.to_str().and_then(parse_memory) {
                Some(parsed) => Named::Memory(parsed),
                None => Named::Other,
            }),
            _ => Some(Named::Other),
        };
    }
    // A non-string attribute is named by its keyword.
    Some(Named::Flag(name.to_str()?.to_string()))
}

fn ir_effects(effects: &crate::llvm_ir::MemoryEffects) -> MemoryEffects {
    let kind = |access: MemoryAccess| -> ModRef {
        (if access.may_read() { REF } else { 0 }) | (if access.may_write() { MOD } else { 0 })
    };
    MemoryEffects([
        kind(effects.access(MemoryLocation::Argument)),
        kind(effects.access(MemoryLocation::Inaccessible)),
        kind(effects.access(MemoryLocation::Errno)),
        kind(effects.access(MemoryLocation::Other)),
        kind(effects.access(MemoryLocation::Target0)),
        kind(effects.access(MemoryLocation::Target1)),
    ])
}

fn ir_name(attribute: &Attribute) -> Option<Named> {
    match attribute {
        Attribute::String { .. } => None,
        Attribute::Memory(effects) => Some(Named::Memory(ir_effects(effects))),
        other => other.kind().map(|kind| Named::Flag(kind.to_string())),
    }
}

/// The effects a call site's attribute records allow.
pub fn record_effects(attributes: &[DataValue]) -> MemoryEffects {
    attributes
        .iter()
        .filter_map(record_name)
        .fold(MemoryEffects::default(), restrict)
}

/// The effects a function's LLVM attributes allow.
pub fn ir_function_effects<'a>(
    attributes: impl IntoIterator<Item = &'a Attribute>,
) -> MemoryEffects {
    attributes
        .into_iter()
        .filter_map(ir_name)
        .fold(MemoryEffects::default(), restrict)
}

fn argument_restrict(kind: ModRef, name: Option<String>) -> ModRef {
    match name.as_deref() {
        Some("readnone") => 0,
        Some("readonly") => kind & REF,
        Some("writeonly") => kind & MOD,
        _ => kind,
    }
}

/// What a function may do to memory through one pointer argument with these parameter attribute
/// records.
pub fn record_argument_mod_ref(attributes: &[DataValue]) -> ModRef {
    attributes.iter().fold(MODREF, |kind, attribute| {
        argument_restrict(
            kind,
            match record_name(attribute) {
                Some(Named::Flag(name)) => Some(name),
                _ => None,
            },
        )
    })
}

/// The same for LLVM parameter attributes.
pub fn ir_argument_mod_ref(attributes: &[Attribute]) -> ModRef {
    attributes.iter().fold(MODREF, |kind, attribute| {
        argument_restrict(
            kind,
            match ir_name(attribute) {
                Some(Named::Flag(name)) => Some(name),
                _ => None,
            },
        )
    })
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn memory_spellings() {
        assert_eq!(
            parse_memory("read, argmem: readwrite"),
            Some(MemoryEffects([MODREF, REF, REF, REF, REF, REF]))
        );
        assert_eq!(
            parse_memory("argmem: write"),
            Some(MemoryEffects([MOD, 0, 0, 0, 0, 0]))
        );
        assert_eq!(parse_memory("none"), Some(MemoryEffects([0; 6])));
        assert_eq!(parse_memory("read, write"), None);
        assert_eq!(parse_memory("heap: read"), None);
    }
}
