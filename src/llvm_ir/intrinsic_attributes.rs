//! LLVM intrinsic declaration attributes decoded from pinned TableGen records.
use super::{
    Attribute, AttributeKind, CaptureClause, CaptureComponent, CaptureLocation, IntegerValue,
    IrError, MemoryAccess, MemoryEffects, MemoryLocation, Type, TypeTable,
};
mod generated;

#[derive(Debug, PartialEq, Eq)]
struct Schema {
    flags: &'static [AttributeKind],
    memory: Option<u8>,
    // LLVM attribute indices: zero is the return, one starts parameters.
    values: &'static [ValueSchema],
}

#[derive(Debug, PartialEq, Eq)]
struct ValueSchema {
    index: usize,
    attributes: &'static [Attribute],
    capture_none: bool,
    range: Option<(i64, i64)>,
}

/// Generated declaration attributes for a known intrinsic family. Lookup checks
/// family/overload boundaries, not complete type mangling or intrinsic types.
/// These are construction defaults, not immutable promises: analyses should
/// query the installed attributes of a function or call after edits.
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub struct IntrinsicAttributes {
    name: &'static str,
    overloaded: bool,
    schema: &'static Schema,
}

impl IntrinsicAttributes {
    pub fn lookup(name: &str) -> Option<Self> {
        if !name.starts_with("llvm.") {
            return None;
        }
        let mut stem = name;
        loop {
            if let Ok(index) = generated::FAMILIES.binary_search_by(|entry| entry.0.cmp(stem)) {
                let (family, overloaded, schema) = generated::FAMILIES[index];
                return (stem == name || overloaded).then_some(Self {
                    name: family,
                    overloaded,
                    schema: &generated::SCHEMAS[usize::from(schema)],
                });
            }
            stem = stem.rsplit_once('.')?.0;
        }
    }
    pub fn name(self) -> &'static str {
        self.name
    }
    pub fn is_overloaded(self) -> bool {
        self.overloaded
    }
    pub fn function_attributes(self) -> Vec<Attribute> {
        let mut attributes: Vec<_> = self
            .schema
            .flags
            .iter()
            .copied()
            .map(Attribute::Flag)
            .collect();
        if let Some(bits) = self.schema.memory {
            let access = |shift: u32| match (bits >> shift) & 3_u8 {
                0 => MemoryAccess::None,
                1 => MemoryAccess::Read,
                2 => MemoryAccess::Write,
                3 => MemoryAccess::ReadWrite,
                _ => unreachable!(),
            };
            let default = access(6);
            let locations = [
                (MemoryLocation::Argument, access(0)),
                (MemoryLocation::Inaccessible, access(2)),
                (MemoryLocation::Errno, access(4)),
            ]
            .into_iter()
            .filter(|(_, value)| *value != default)
            .collect();
            attributes.push(Attribute::Memory(MemoryEffects { default, locations }));
        }
        attributes
    }
    /// Instantiate return attributes at the scalar integer width of `ty` when
    /// the schema includes a range. Named types must first be resolved.
    pub fn return_attributes(
        self,
        types: &TypeTable,
        ty: &Type,
    ) -> Result<Vec<Attribute>, IrError> {
        self.value_attributes(types, 0, ty)
    }
    pub fn parameter_attributes(
        self,
        types: &TypeTable,
        index: usize,
        ty: &Type,
    ) -> Result<Vec<Attribute>, IrError> {
        index.checked_add(1).map_or_else(
            || Ok(Vec::new()),
            |index| self.value_attributes(types, index, ty),
        )
    }
    /// Nonempty parameter positions in parameter-index order; return attributes are
    /// separate. These are schema positions, not proof of a valid prototype.
    pub fn parameter_attribute_indices(self) -> impl Iterator<Item = usize> {
        self.schema
            .values
            .iter()
            .filter_map(|schema| schema.index.checked_sub(1))
    }
    fn value_attributes(
        self,
        types: &TypeTable,
        index: usize,
        ty: &Type,
    ) -> Result<Vec<Attribute>, IrError> {
        let Some(schema) = self
            .schema
            .values
            .iter()
            .find(|schema| schema.index == index)
        else {
            return Ok(Vec::new());
        };
        let mut attributes = schema.attributes.to_vec();
        if schema.capture_none {
            attributes.push(Attribute::Captures(vec![CaptureClause {
                location: CaptureLocation::Other,
                components: vec![CaptureComponent::None],
            }]));
        }
        if let Some((lower, upper)) = schema.range {
            let scalar = match ty {
                Type::Vector { element, .. } => &types[*element],
                ty => ty,
            };
            let (Type::Integer(bits) | Type::Byte(bits)) = scalar else {
                return Err(IrError::InvalidType);
            };
            if !(1..=Type::MAX_INTEGER_BITS).contains(bits) {
                return Err(IrError::InvalidType);
            }
            attributes.push(Attribute::Range {
                bit_width: *bits,
                lower: IntegerValue::from(lower)
                    .normalized_to_bits(*bits)
                    .ok_or(IrError::InvalidType)?,
                upper: IntegerValue::from(upper)
                    .normalized_to_bits(*bits)
                    .ok_or(IrError::InvalidType)?,
            });
        }
        Ok(attributes)
    }
    pub fn all() -> impl ExactSizeIterator<Item = Self> {
        generated::FAMILIES
            .iter()
            .map(|&(name, overloaded, schema)| Self {
                name,
                overloaded,
                schema: &generated::SCHEMAS[usize::from(schema)],
            })
    }
}
