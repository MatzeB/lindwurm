//! Fixed LLVM type layout, using the module's data layout string.
use super::syntax::{Item, Module as SyntaxModule};
use super::{Module, Type};
use std::collections::{BTreeMap, BTreeSet};
use std::fmt;

#[derive(Clone, Debug, PartialEq, Eq)]
pub struct LayoutError(pub String);
impl fmt::Display for LayoutError {
    fn fmt(&self, f: &mut fmt::Formatter<'_>) -> fmt::Result {
        f.write_str(&self.0)
    }
}
impl std::error::Error for LayoutError {}
fn invalid(message: impl Into<String>) -> LayoutError {
    LayoutError(message.into())
}

#[derive(Clone, Debug, PartialEq, Eq)]
pub struct StructLayout {
    pub size_bytes: u64,
    pub alignment: u64,
    pub field_offsets: Vec<u64>,
}

#[derive(Clone, Copy, Debug)]
struct PointerLayout {
    bits: u64,
    alignment: u64,
    index_bits: u64,
}

#[derive(Clone, Debug)]
pub struct DataLayout {
    pub little_endian: bool,
    pub stack_alignment: Option<u64>,
    pub program_address_space: u32,
    pub globals_address_space: u32,
    pub alloca_address_space: u32,
    integers: BTreeMap<u64, u64>,
    floats: BTreeMap<u64, u64>,
    vectors: BTreeMap<u64, u64>,
    pointers: BTreeMap<u32, PointerLayout>,
    aggregate_alignment: u64,
    vectors_element_aligned: bool,
    named_structs: BTreeMap<String, Option<Type>>,
}

impl Default for DataLayout {
    fn default() -> Self {
        Self {
            little_endian: true,
            stack_alignment: None,
            program_address_space: 0,
            globals_address_space: 0,
            alloca_address_space: 0,
            integers: [(8, 1), (16, 2), (32, 4), (64, 4)].into(),
            floats: [(16, 2), (32, 4), (64, 8), (128, 16)].into(),
            vectors: BTreeMap::new(),
            pointers: [(
                0,
                PointerLayout {
                    bits: 64,
                    alignment: 8,
                    index_bits: 64,
                },
            )]
            .into(),
            aggregate_alignment: 1,
            vectors_element_aligned: false,
            named_structs: BTreeMap::new(),
        }
    }
}

impl DataLayout {
    pub fn new(specification: &str) -> Result<Self, LayoutError> {
        let mut layout = Self::default();
        if specification.is_empty() {
            return Ok(layout);
        }
        for component in specification.split('-') {
            layout
                .parse_component(component)
                .map_err(|error| invalid(format!("invalid data layout {component:?}: {error}")))?;
        }
        Ok(layout)
    }

    pub fn for_syntax_module(module: &SyntaxModule) -> Result<Self, LayoutError> {
        Self::for_syntax_module_with_default(module, "")
    }

    /// Snapshot the module's layout specification and named type bodies.
    /// Rebuild after defining an opaque struct's body.
    pub fn for_module(module: &Module) -> Result<Self, LayoutError> {
        Self::for_module_with_default(module, "")
    }

    pub fn for_module_with_default(
        module: &Module,
        default_specification: &str,
    ) -> Result<Self, LayoutError> {
        let mut layout = Self::new(
            module
                .target_data_layout()
                .filter(|specification| !specification.is_empty())
                .unwrap_or(default_specification),
        )?;
        for definition in module.named_types() {
            layout
                .named_structs
                .insert(definition.name.clone(), definition.body.clone());
        }
        Ok(layout)
    }

    pub fn for_syntax_module_with_default(
        module: &SyntaxModule,
        default_specification: &str,
    ) -> Result<Self, LayoutError> {
        let mut layout = Self::new(
            module
                .data_layout
                .as_deref()
                .filter(|specification| !specification.is_empty())
                .unwrap_or(default_specification),
        )?;
        for item in &module.items {
            if let Item::TypeDefinition(def) = item {
                layout
                    .named_structs
                    .insert(def.name.clone(), def.body.clone());
            }
        }
        Ok(layout)
    }

    fn parse_component(&mut self, component: &str) -> Result<(), LayoutError> {
        if component.is_empty() {
            return Err(invalid("empty specification"));
        }
        if component == "e" || component == "E" {
            self.little_endian = component == "e";
            return Ok(());
        }
        if component == "ve" {
            self.vectors_element_aligned = true;
            return Ok(());
        }
        let kind = component.as_bytes()[0];
        let rest = &component[1..];
        match kind {
            b'i' | b'f' | b'v' => {
                let parts: Vec<_> = rest.split(':').collect();
                let width = number(parts[0], false)?;
                let alignment = alignments(&parts[1..], false)?;
                if kind == b'i' && width == 8 && alignment != 1 {
                    return Err(invalid("i8 must have byte alignment"));
                }
                match kind {
                    b'i' => &mut self.integers,
                    b'f' => &mut self.floats,
                    _ => &mut self.vectors,
                }
                .insert(width, alignment);
            }
            b'a' => {
                let parts: Vec<_> = rest.split(':').collect();
                if !parts[0].is_empty() && number(parts[0], true)? != 0 {
                    return Err(invalid("aggregate size must be zero"));
                }
                self.aggregate_alignment = alignments(&parts[1..], true)?;
            }
            b'p' => {
                let parts: Vec<_> = rest.split(':').collect();
                if !(3..=5).contains(&parts.len()) {
                    return Err(invalid("expected p[AS]:size:abi[:preferred[:index]]"));
                }
                let address_space = if parts[0].is_empty() {
                    0
                } else {
                    u32::try_from(number(parts[0], true)?)
                        .map_err(|_| invalid("address space out of range"))?
                };
                let bits = number(parts[1], false)?;
                let alignment = alignments(&parts[2..parts.len().min(4)], false)?;
                let index_bits = if parts.len() == 5 {
                    number(parts[4], false)?
                } else {
                    bits
                };
                if index_bits > bits {
                    return Err(invalid("pointer index width exceeds size"));
                }
                self.pointers.insert(
                    address_space,
                    PointerLayout {
                        bits,
                        alignment,
                        index_bits,
                    },
                );
            }
            b'S' => self.stack_alignment = Some(alignment(rest, false)?),
            b'P' | b'G' | b'A' => {
                let address_space = u32::try_from(number(rest, true)?)
                    .map_err(|_| invalid("address space out of range"))?;
                match kind {
                    b'P' => self.program_address_space = address_space,
                    b'G' => self.globals_address_space = address_space,
                    _ => self.alloca_address_space = address_space,
                }
            }
            b'n' if component.starts_with("ni:") => {
                for part in component[3..].split(':') {
                    number(part, false)?;
                }
            }
            b'n' => {
                for part in rest.split(':') {
                    number(part, false)?;
                }
            }
            b'F' if rest.starts_with('i') || rest.starts_with('n') => {
                alignment(&rest[1..], false)?;
            }
            b'm' if matches!(rest, ":e" | ":l" | ":m" | ":o" | ":x" | ":w" | ":a") => {}
            b's' => {}
            _ => return Err(invalid("unknown specification")),
        }
        Ok(())
    }

    fn pointer(&self, address_space: u32) -> Result<PointerLayout, LayoutError> {
        if address_space >= 1 << 24 {
            return Err(invalid("pointer address space must fit 24 bits"));
        }
        Ok(*self
            .pointers
            .get(&address_space)
            .unwrap_or(&self.pointers[&0]))
    }
    pub fn pointer_size_bits(&self, address_space: u32) -> Result<u64, LayoutError> {
        Ok(self.pointer(address_space)?.bits)
    }
    pub fn index_size_bits(&self, address_space: u32) -> Result<u64, LayoutError> {
        Ok(self.pointer(address_space)?.index_bits)
    }
    pub fn size_in_bits(&self, ty: &Type) -> Result<u64, LayoutError> {
        Ok(self.type_layout(ty, &mut BTreeSet::new())?.0)
    }
    pub fn store_size(&self, ty: &Type) -> Result<u64, LayoutError> {
        Ok(self.size_in_bits(ty)?.div_ceil(8))
    }
    pub fn alloc_size(&self, ty: &Type) -> Result<u64, LayoutError> {
        let (bits, alignment) = self.type_layout(ty, &mut BTreeSet::new())?;
        align_up(bits.div_ceil(8), alignment)
    }
    pub fn abi_alignment(&self, ty: &Type) -> Result<u64, LayoutError> {
        Ok(self.type_layout(ty, &mut BTreeSet::new())?.1)
    }
    pub fn struct_layout(&self, ty: &Type) -> Result<StructLayout, LayoutError> {
        self.struct_layout_inner(ty, &mut BTreeSet::new())
    }

    /// Resolve a chain of named types to its first concrete definition.
    pub fn resolve_named(&self, ty: &Type) -> Result<Type, LayoutError> {
        let mut current = ty;
        let mut visited = BTreeSet::new();
        while let Type::Named(name) = current {
            if !visited.insert(name.as_str()) {
                return Err(invalid("recursive named type"));
            }
            current = self
                .named_structs
                .get(name)
                .ok_or_else(|| invalid(format!("unknown named type %{name}")))?
                .as_ref()
                .ok_or_else(|| invalid("opaque struct has no layout"))?;
        }
        Ok(current.clone())
    }

    fn type_layout(
        &self,
        ty: &Type,
        visiting: &mut BTreeSet<String>,
    ) -> Result<(u64, u64), LayoutError> {
        match ty {
            Type::Integer(bits) | Type::Byte(bits) => {
                if *bits == 0 {
                    return Err(invalid("type bit width must be positive"));
                }
                let width = self
                    .integers
                    .range(u64::from(*bits)..)
                    .next()
                    .map(|(width, _)| *width)
                    .unwrap_or(*self.integers.keys().next_back().unwrap());
                Ok((u64::from(*bits), self.integers[&width]))
            }
            Type::Pointer { address_space } | Type::TypedPointer { address_space, .. } => {
                let pointer = self.pointer(*address_space)?;
                Ok((pointer.bits, pointer.alignment))
            }
            Type::Half
            | Type::BFloat
            | Type::Float
            | Type::Double
            | Type::X86Fp80
            | Type::Fp128
            | Type::PpcFp128 => {
                let bits: u64 = match ty {
                    Type::Half | Type::BFloat => 16,
                    Type::Float => 32,
                    Type::Double => 64,
                    Type::X86Fp80 => 80,
                    _ => 128,
                };
                let natural = bits.div_ceil(8).next_power_of_two();
                Ok((bits, *self.floats.get(&bits).unwrap_or(&natural)))
            }
            Type::Array { count, element } => {
                let (bits, alignment) = self.type_layout(element, visiting)?;
                let stride = align_up(bits.div_ceil(8), alignment)?;
                let size = count
                    .checked_mul(stride)
                    .and_then(|n| n.checked_mul(8))
                    .ok_or_else(|| invalid("array size overflow"))?;
                Ok((size, alignment))
            }
            Type::Vector {
                count,
                scalable,
                element,
            } => {
                if *scalable {
                    return Err(invalid("scalable vector has no fixed layout"));
                }
                if *count == 0 {
                    return Err(invalid("vector element count must be positive"));
                }
                if !matches!(
                    element.as_ref(),
                    Type::Integer(_)
                        | Type::Byte(_)
                        | Type::Pointer { .. }
                        | Type::TypedPointer { .. }
                        | Type::Half
                        | Type::BFloat
                        | Type::Float
                        | Type::Double
                        | Type::X86Fp80
                        | Type::Fp128
                        | Type::PpcFp128
                ) {
                    return Err(invalid("unsupported vector element type"));
                }
                let (element_bits, element_alignment) = self.type_layout(element, visiting)?;
                let bits = element_bits
                    .checked_mul(*count)
                    .ok_or_else(|| invalid("vector size overflow"))?;
                let natural = bits.div_ceil(8).next_power_of_two();
                let fallback = if self.vectors_element_aligned {
                    element_alignment
                } else {
                    natural
                };
                Ok((bits, *self.vectors.get(&bits).unwrap_or(&fallback)))
            }
            Type::Struct { packed, .. } => {
                let layout = self.struct_layout_inner(ty, visiting)?;
                let alignment = if *packed {
                    1
                } else {
                    layout.alignment.max(self.aggregate_alignment)
                };
                Ok((
                    layout
                        .size_bytes
                        .checked_mul(8)
                        .ok_or_else(|| invalid("struct size overflow"))?,
                    alignment,
                ))
            }
            Type::Named(name) => {
                if !visiting.insert(name.clone()) {
                    return Err(invalid("recursive by-value struct"));
                }
                let body = self
                    .named_structs
                    .get(name)
                    .ok_or_else(|| invalid(format!("unknown named type %{name}")))?
                    .as_ref()
                    .ok_or_else(|| invalid("opaque struct has no layout"))?;
                let result = self.type_layout(body, visiting);
                visiting.remove(name);
                result
            }
            _ => Err(invalid("type has no supported fixed layout")),
        }
    }

    fn struct_layout_inner(
        &self,
        ty: &Type,
        visiting: &mut BTreeSet<String>,
    ) -> Result<StructLayout, LayoutError> {
        if let Type::Named(name) = ty {
            if !visiting.insert(name.clone()) {
                return Err(invalid("recursive by-value struct"));
            }
            let body = self
                .named_structs
                .get(name)
                .ok_or_else(|| invalid(format!("unknown named type %{name}")))?
                .as_ref()
                .ok_or_else(|| invalid("opaque struct has no layout"))?;
            let result = self.struct_layout_inner(body, visiting);
            visiting.remove(name);
            return result;
        }
        let Type::Struct { fields, packed } = ty else {
            return Err(invalid("expected struct type"));
        };
        let mut offsets = Vec::new();
        let mut size = 0u64;
        let mut alignment = 1u64;
        for field in fields {
            let (bits, field_abi) = self.type_layout(field, visiting)?;
            let field_alignment = if *packed { 1 } else { field_abi };
            alignment = alignment.max(field_alignment);
            size = align_up(size, field_alignment)?;
            offsets.push(size);
            let field_size = align_up(bits.div_ceil(8), field_abi)?;
            size = size
                .checked_add(field_size)
                .ok_or_else(|| invalid("struct size overflow"))?;
        }
        Ok(StructLayout {
            size_bytes: align_up(size, alignment)?,
            alignment,
            field_offsets: offsets,
        })
    }
}

fn number(text: &str, allow_zero: bool) -> Result<u64, LayoutError> {
    if text.is_empty() || !text.bytes().all(|b| b.is_ascii_digit()) {
        return Err(invalid(format!("expected unsigned integer, got {text:?}")));
    }
    let value: u64 = text.parse().map_err(|_| invalid("number out of range"))?;
    if value >= 1 << 24 || (!allow_zero && value == 0) {
        return Err(invalid("number out of range"));
    }
    Ok(value)
}
fn alignment(text: &str, allow_zero: bool) -> Result<u64, LayoutError> {
    let bits = number(text, allow_zero)?;
    if bits == 0 {
        return Ok(1);
    }
    if bits < 8 || !bits.is_power_of_two() {
        return Err(invalid("alignment must be a power of two in bytes"));
    }
    Ok(bits / 8)
}
fn alignments(parts: &[&str], aggregate: bool) -> Result<u64, LayoutError> {
    if !(1..=2).contains(&parts.len()) {
        return Err(invalid(
            "expected ABI alignment and optional preferred alignment",
        ));
    }
    let abi = alignment(parts[0], aggregate)?;
    if parts.len() == 2 && alignment(parts[1], false)? < abi {
        return Err(invalid("preferred alignment is less than ABI alignment"));
    }
    Ok(abi)
}
fn align_up(value: u64, alignment: u64) -> Result<u64, LayoutError> {
    value
        .checked_add(alignment - 1)
        .map(|n| n & !(alignment - 1))
        .ok_or_else(|| invalid("layout size overflow"))
}
