//! Fixed and scalable LLVM type layout, using the module's data layout string.
use super::syntax::{Item, Module as SyntaxModule};
use super::{Module, NamedTypeId, Type, TypeName};
use std::collections::{BTreeMap, BTreeSet, HashMap};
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
pub struct StructLayout<S = u64> {
    pub size_bytes: S,
    pub alignment: u64,
    pub field_offsets: Vec<S>,
}

/// A fixed quantity or a coefficient multiplied by runtime `vscale`.
#[derive(Clone, Copy, Debug, PartialEq, Eq, Hash)]
pub enum TypeSize {
    Fixed(u64),
    Scalable(u64),
}

impl TypeSize {
    pub fn minimum(self) -> u64 {
        match self {
            Self::Fixed(value) | Self::Scalable(value) => value,
        }
    }

    pub fn is_scalable(self) -> bool {
        matches!(self, Self::Scalable(_))
    }

    pub fn fixed(self) -> Option<u64> {
        match self {
            Self::Fixed(value) => Some(value),
            Self::Scalable(_) => None,
        }
    }

    pub fn checked_mul(self, count: u64) -> Option<Self> {
        self.minimum()
            .checked_mul(count)
            .map(|value| self.with_minimum(value))
    }

    /// Mixed nonzero fixed/scalable sums need an affine representation and
    /// cannot be represented by TypeSize. Zero may be added across categories.
    pub fn checked_add(self, other: Self) -> Option<Self> {
        let value = self.minimum().checked_add(other.minimum())?;
        match (self, other) {
            (Self::Fixed(_), Self::Fixed(_)) => Some(Self::Fixed(value)),
            (Self::Scalable(_), Self::Scalable(_))
            | (Self::Fixed(0), Self::Scalable(_))
            | (Self::Scalable(_), Self::Fixed(0)) => Some(Self::Scalable(value)),
            (Self::Scalable(0), Self::Fixed(_)) | (Self::Fixed(_), Self::Scalable(0)) => {
                Some(Self::Fixed(value))
            }
            _ => None,
        }
    }

    fn with_minimum(self, value: u64) -> Self {
        if self.is_scalable() {
            Self::Scalable(value)
        } else {
            Self::Fixed(value)
        }
    }

    fn bytes(self) -> Self {
        self.with_minimum(self.minimum().div_ceil(8))
    }

    fn aligned(self, alignment: u64) -> Result<Self, LayoutError> {
        Ok(self.with_minimum(align_up(self.minimum(), alignment)?))
    }

    fn require_fixed(self) -> Result<u64, LayoutError> {
        self.fixed()
            .ok_or_else(|| invalid("scalable type has no fixed layout"))
    }
}

#[derive(Clone, Copy, Debug)]
struct Alignment {
    abi: u64,
    preferred: u64,
}

impl Alignment {
    const fn new(abi: u64, preferred: u64) -> Self {
        Self { abi, preferred }
    }
}

#[derive(Clone, Copy, Debug)]
struct PointerLayout {
    bits: u64,
    alignment: Alignment,
    index_bits: u64,
}

/// How the alignment of a function pointer relates to the function alignment.
#[derive(Clone, Copy, Debug, Default, PartialEq, Eq, Hash)]
pub enum FunctionPointerAlignmentKind {
    /// Function pointer alignment is independent of function alignment (`Fi`).
    #[default]
    Independent,
    /// It is also a multiple of the function's explicit alignment (`Fn`).
    MultipleOfFunctionAlignment,
}

/// Function-pointer alignment in bytes, separate from pointer ABI alignment.
/// `None` means the target does not specify a minimum alignment.
#[derive(Clone, Copy, Debug, Default, PartialEq, Eq, Hash)]
pub struct FunctionPointerAlignment {
    pub alignment: Option<u64>,
    pub kind: FunctionPointerAlignmentKind,
}

/// Target symbol mangling mode from a data-layout `m:` directive.
#[derive(Clone, Copy, Debug, PartialEq, Eq, Hash)]
pub enum ManglingMode {
    Elf,
    MachO,
    WindowsCoff,
    WindowsCoffX86,
    Goff,
    Mips,
    XCoff,
}

impl ManglingMode {
    /// The one-character data-layout spelling (without the `m:` prefix).
    pub fn as_str(self) -> &'static str {
        match self {
            Self::Elf => "e",
            Self::MachO => "o",
            Self::WindowsCoff => "w",
            Self::WindowsCoffX86 => "x",
            Self::Goff => "l",
            Self::Mips => "m",
            Self::XCoff => "a",
        }
    }
}

#[derive(Clone, Debug)]
pub struct DataLayout {
    pub little_endian: bool,
    /// Natural stack alignment in bytes; absent or S0 means unspecified.
    pub stack_alignment: Option<u64>,
    pub program_address_space: u32,
    pub globals_address_space: u32,
    pub alloca_address_space: u32,
    integers: BTreeMap<u64, Alignment>,
    floats: BTreeMap<u64, Alignment>,
    vectors: BTreeMap<u64, Alignment>,
    pointers: BTreeMap<u32, PointerLayout>,
    aggregate_alignment: Alignment,
    native_integer_widths: Vec<u32>,
    non_integral_address_spaces: Vec<u32>,
    function_pointer_alignment: FunctionPointerAlignment,
    mangling_mode: Option<ManglingMode>,
    vectors_element_aligned: bool,
    named_structs: BTreeMap<TypeName, Option<Type>>,
    identified_names: HashMap<NamedTypeId, TypeName>,
}

impl Default for DataLayout {
    fn default() -> Self {
        Self {
            little_endian: true,
            stack_alignment: None,
            program_address_space: 0,
            globals_address_space: 0,
            alloca_address_space: 0,
            integers: [(1, 1, 1), (8, 1, 1), (16, 2, 2), (32, 4, 4), (64, 4, 8)]
                .into_iter()
                .map(|(bits, abi, preferred)| (bits, Alignment::new(abi, preferred)))
                .collect(),
            floats: [(16, 2), (32, 4), (64, 8), (128, 16)]
                .into_iter()
                .map(|(bits, bytes)| (bits, Alignment::new(bytes, bytes)))
                .collect(),
            vectors: BTreeMap::new(),
            pointers: [(
                0,
                PointerLayout {
                    bits: 64,
                    alignment: Alignment::new(8, 8),
                    index_bits: 64,
                },
            )]
            .into(),
            aggregate_alignment: Alignment::new(1, 8),
            native_integer_widths: Vec::new(),
            non_integral_address_spaces: Vec::new(),
            function_pointer_alignment: FunctionPointerAlignment::default(),
            mangling_mode: None,
            vectors_element_aligned: false,
            named_structs: BTreeMap::new(),
            identified_names: HashMap::new(),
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
            layout.identified_names.insert(
                module.named_type_id(&definition.name).unwrap(),
                definition.name.clone(),
            );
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
        let rest = component
            .get(1..)
            .ok_or_else(|| invalid("unknown specification"))?;
        match kind {
            b'i' | b'f' | b'v' => {
                let parts: Vec<_> = rest.split(':').collect();
                let width = number(parts[0], false)?;
                let alignment = type_alignments(&parts[1..], false)?;
                if kind == b'i' && width == 8 && alignment.abi != 1 {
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
                self.aggregate_alignment = type_alignments(&parts[1..], true)?;
            }
            b'p' => {
                let parts: Vec<_> = rest.split(':').collect();
                if parts.len() < 3 {
                    return Err(invalid("expected p[AS]:size:abi[:preferred[:index]]"));
                }
                let parts = consumed_layout_fields(&parts, 5)?;
                let address_space = if parts[0].is_empty() {
                    0
                } else {
                    u32::try_from(number(parts[0], true)?)
                        .map_err(|_| invalid("address space out of range"))?
                };
                let bits = number(parts[1], false)?;
                let alignment = alignments(&parts[2..parts.len().min(4)], false, false)?;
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
            b'S' => self.stack_alignment = optional_alignment(rest)?,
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
                    let address_space = nonzero_unsigned(part)?;
                    self.non_integral_address_spaces.push(address_space);
                }
            }
            b'n' => {
                for part in rest.split(':') {
                    let width = nonzero_unsigned(part)?;
                    self.native_integer_widths.push(width);
                }
            }
            b'F' if rest.starts_with('i') || rest.starts_with('n') => {
                self.function_pointer_alignment = FunctionPointerAlignment {
                    alignment: optional_alignment(&rest[1..])?,
                    kind: if rest.starts_with('i') {
                        FunctionPointerAlignmentKind::Independent
                    } else {
                        FunctionPointerAlignmentKind::MultipleOfFunctionAlignment
                    },
                };
            }
            b'm' => {
                self.mangling_mode = Some(match rest {
                    ":e" => ManglingMode::Elf,
                    ":o" => ManglingMode::MachO,
                    ":w" => ManglingMode::WindowsCoff,
                    ":x" => ManglingMode::WindowsCoffX86,
                    ":l" => ManglingMode::Goff,
                    ":m" => ManglingMode::Mips,
                    ":a" => ManglingMode::XCoff,
                    _ => return Err(invalid("unknown mangling mode")),
                });
            }
            b's' => {}
            _ => return Err(invalid("unknown specification")),
        }
        Ok(())
    }

    /// Target function-pointer alignment, independent of pointer ABI layout.
    pub fn function_pointer_alignment(&self) -> FunctionPointerAlignment {
        self.function_pointer_alignment
    }

    /// Target symbol mangling mode, or None when no mode is specified.
    pub fn mangling_mode(&self) -> Option<ManglingMode> {
        self.mangling_mode
    }

    /// Target-native integer widths in specification order. Repeated `n`
    /// directives accumulate; duplicates are retained, as in LLVM.
    /// An empty list does not imply that any integer width is native.
    pub fn native_integer_widths(&self) -> &[u32] {
        &self.native_integer_widths
    }

    /// Whether the target lists exactly this integer width as native.
    /// Other widths remain valid LLVM IR integer types.
    pub fn is_native_integer(&self, width: u64) -> bool {
        u32::try_from(width).is_ok_and(|width| self.native_integer_widths.contains(&width))
    }

    /// Whether some native integer width is at least `width` bits wide.
    pub fn fits_native_integer(&self, width: u64) -> bool {
        self.native_integer_widths
            .iter()
            .any(|&native| width <= u64::from(native))
    }

    /// Explicit non-integral address spaces, in specification order.
    pub fn non_integral_address_spaces(&self) -> &[u32] {
        &self.non_integral_address_spaces
    }

    /// Non-integrality is an address-space property; it does not inherit the
    /// address-space-zero pointer size/alignment fallback.
    pub fn is_non_integral_address_space(&self, address_space: u32) -> bool {
        self.non_integral_address_spaces.contains(&address_space)
    }

    /// Whether `ty` is a scalar pointer in a non-integral address space.
    /// Vectors and aggregates containing such pointers are not scalar pointers.
    /// This property alone does not make existing ptrtoint/inttoptr illegal.
    pub fn is_non_integral_pointer_type(&self, ty: &Type) -> bool {
        match ty {
            Type::Pointer { address_space } | Type::TypedPointer { address_space, .. } => {
                self.is_non_integral_address_space(*address_space)
            }
            _ => false,
        }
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
    /// Pointer ABI alignment in bytes, falling back to address space zero.
    pub fn pointer_abi_alignment(&self, address_space: u32) -> Result<u64, LayoutError> {
        Ok(self.pointer(address_space)?.alignment.abi)
    }
    /// Pointer preferred alignment in bytes, with the same address-space fallback.
    pub fn pointer_preferred_alignment(&self, address_space: u32) -> Result<u64, LayoutError> {
        Ok(self.pointer(address_space)?.alignment.preferred)
    }
    pub fn size_in_bits(&self, ty: &Type) -> Result<u64, LayoutError> {
        self.type_size_in_bits(ty)?.require_fixed()
    }
    pub fn store_size(&self, ty: &Type) -> Result<u64, LayoutError> {
        self.type_store_size(ty)?.require_fixed()
    }
    pub fn alloc_size(&self, ty: &Type) -> Result<u64, LayoutError> {
        self.type_alloc_size(ty)?.require_fixed()
    }
    pub fn type_size_in_bits(&self, ty: &Type) -> Result<TypeSize, LayoutError> {
        ty.validate().map_err(|err| invalid(err.to_string()))?;
        Ok(self.type_layout(ty, &mut BTreeSet::new())?.0)
    }
    pub fn type_store_size(&self, ty: &Type) -> Result<TypeSize, LayoutError> {
        Ok(self.type_size_in_bits(ty)?.bytes())
    }
    pub fn type_alloc_size(&self, ty: &Type) -> Result<TypeSize, LayoutError> {
        ty.validate().map_err(|err| invalid(err.to_string()))?;
        let (bits, alignment) = self.type_layout(ty, &mut BTreeSet::new())?;
        bits.bytes().aligned(alignment)
    }
    pub fn abi_alignment(&self, ty: &Type) -> Result<u64, LayoutError> {
        ty.validate().map_err(|err| invalid(err.to_string()))?;
        Ok(self.type_layout(ty, &mut BTreeSet::new())?.1)
    }

    /// Preferred alignment in bytes, distinct from ABI alignment and padding.
    /// Arrays inherit element preference. Structs use aggregate preference and
    /// their natural ABI layout, including packed structs. Scalable vectors use
    /// their known minimum size. Unsized or unresolved storage types are errors.
    pub fn preferred_alignment(&self, ty: &Type) -> Result<u64, LayoutError> {
        ty.validate().map_err(|err| invalid(err.to_string()))?;
        // Validate sizedness and by-value cycles before following preference.
        self.type_layout(ty, &mut BTreeSet::new())?;
        let mut ty = ty;
        loop {
            ty = self.resolve_named_ref(ty)?;
            return Ok(match ty {
                Type::Array { element, .. } => {
                    ty = element;
                    continue;
                }
                Type::Integer(bits) | Type::Byte(bits) => {
                    self.integers
                        .range(u64::from(*bits)..)
                        .next()
                        .or_else(|| self.integers.iter().next_back())
                        .unwrap()
                        .1
                        .preferred
                }
                Type::Pointer { address_space } | Type::TypedPointer { address_space, .. } => {
                    self.pointer_preferred_alignment(*address_space)?
                }
                Type::Half
                | Type::BFloat
                | Type::Float
                | Type::Double
                | Type::X86Fp80
                | Type::Fp128
                | Type::PpcFp128 => {
                    let bits = self.size_in_bits(ty)?;
                    self.floats
                        .get(&bits)
                        .map_or(bits.div_ceil(8).next_power_of_two(), |a| a.preferred)
                }
                Type::Vector { .. } => {
                    let (bits, fallback) = self.type_layout(ty, &mut BTreeSet::new())?;
                    self.vectors
                        .get(&bits.minimum())
                        .map_or(fallback, |a| a.preferred)
                }
                Type::Struct { .. } => self
                    .struct_layout_inner(ty, &mut BTreeSet::new())?
                    .alignment
                    .max(self.aggregate_alignment.preferred),
                Type::X86Mmx => self.vectors.get(&64).map_or(8, |a| a.preferred),
                Type::X86Amx => 64,
                Type::TargetExt { .. } => {
                    return self.preferred_alignment(&ty.target_extension_layout().unwrap());
                }
                _ => return Err(invalid("type has no supported layout")),
            });
        }
    }
    pub fn struct_layout(&self, ty: &Type) -> Result<StructLayout, LayoutError> {
        let layout = self.type_struct_layout(ty)?;
        Ok(StructLayout {
            size_bytes: layout.size_bytes.require_fixed()?,
            alignment: layout.alignment,
            field_offsets: layout
                .field_offsets
                .into_iter()
                .map(TypeSize::require_fixed)
                .collect::<Result<_, _>>()?,
        })
    }
    pub fn type_struct_layout(&self, ty: &Type) -> Result<StructLayout<TypeSize>, LayoutError> {
        ty.validate().map_err(|err| invalid(err.to_string()))?;
        self.struct_layout_inner(ty, &mut BTreeSet::new())
    }

    /// Resolve a chain of named types to its first concrete definition.
    pub fn resolve_named(&self, ty: &Type) -> Result<Type, LayoutError> {
        Ok(self.resolve_named_ref(ty)?.clone())
    }

    fn named_key<'a>(&'a self, ty: &'a Type) -> Result<Option<&'a TypeName>, LayoutError> {
        match ty {
            Type::Named(name) => Ok(Some(name)),
            Type::Identified(id) => self
                .identified_names
                .get(id)
                .map(Some)
                .ok_or_else(|| invalid("unknown or foreign identified type")),
            _ => Ok(None),
        }
    }

    fn resolve_named_ref<'a>(&'a self, ty: &'a Type) -> Result<&'a Type, LayoutError> {
        let mut current = ty;
        let mut visited = BTreeSet::new();
        while let Some(name) = self.named_key(current)? {
            if !visited.insert(name) {
                return Err(invalid("recursive named type"));
            }
            current = self
                .named_structs
                .get(name)
                .ok_or_else(|| invalid(format!("unknown named type %{name}")))?
                .as_ref()
                .ok_or_else(|| invalid("opaque struct has no layout"))?;
        }
        Ok(current)
    }

    fn type_layout(
        &self,
        ty: &Type,
        visiting: &mut BTreeSet<TypeName>,
    ) -> Result<(TypeSize, u64), LayoutError> {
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
                Ok((TypeSize::Fixed(u64::from(*bits)), self.integers[&width].abi))
            }
            Type::Pointer { address_space } | Type::TypedPointer { address_space, .. } => {
                let pointer = self.pointer(*address_space)?;
                Ok((TypeSize::Fixed(pointer.bits), pointer.alignment.abi))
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
                Ok((
                    TypeSize::Fixed(bits),
                    self.floats.get(&bits).map_or(natural, |a| a.abi),
                ))
            }
            Type::X86Mmx => Ok((
                TypeSize::Fixed(64),
                self.vectors.get(&64).map_or(8, |a| a.abi),
            )),
            Type::X86Amx => Ok((TypeSize::Fixed(8192), 64)),
            Type::TargetExt { .. } => {
                self.type_layout(&ty.target_extension_layout().unwrap(), visiting)
            }
            Type::Array { count, element } => {
                let (bits, alignment) = self.type_layout(element, visiting)?;
                let stride = bits.bytes().aligned(alignment)?;
                let size = stride
                    .checked_mul(*count)
                    .and_then(|n| n.checked_mul(8))
                    .ok_or_else(|| invalid("array size overflow"))?;
                Ok((size, alignment))
            }
            Type::Vector {
                count,
                scalable,
                element,
            } => {
                if *count == 0 {
                    return Err(invalid("vector element count must be positive"));
                }
                let element = self.resolve_named_ref(element)?;
                if !matches!(
                    element,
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
                    .require_fixed()?
                    .checked_mul(*count)
                    .ok_or_else(|| invalid("vector size overflow"))?;
                let natural = bits.div_ceil(8).next_power_of_two();
                let fallback = if self.vectors_element_aligned {
                    element_alignment
                } else {
                    natural
                };
                let size = if *scalable {
                    TypeSize::Scalable(bits)
                } else {
                    TypeSize::Fixed(bits)
                };
                Ok((size, self.vectors.get(&bits).map_or(fallback, |a| a.abi)))
            }
            Type::Struct { packed, .. } => {
                let layout = self.struct_layout_inner(ty, visiting)?;
                let alignment = if *packed {
                    1
                } else {
                    layout.alignment.max(self.aggregate_alignment.abi)
                };
                Ok((
                    layout
                        .size_bytes
                        .checked_mul(8)
                        .ok_or_else(|| invalid("struct size overflow"))?,
                    alignment,
                ))
            }
            Type::Named(_) | Type::Identified(_) => {
                let name = self.named_key(ty)?.unwrap();
                if !visiting.insert(name.clone()) {
                    return Err(invalid("recursive by-value struct"));
                }
                let body = self
                    .named_structs
                    .get(name)
                    .ok_or_else(|| invalid(format!("unknown named type %{name}")))?
                    .as_ref()
                    .ok_or_else(|| invalid("opaque struct has no layout"))?;
                body.validate().map_err(|err| invalid(err.to_string()))?;
                let result = self.type_layout(body, visiting);
                visiting.remove(name);
                result
            }
            _ => Err(invalid("type has no supported layout")),
        }
    }

    fn struct_layout_inner(
        &self,
        ty: &Type,
        visiting: &mut BTreeSet<TypeName>,
    ) -> Result<StructLayout<TypeSize>, LayoutError> {
        if let Some(name) = self.named_key(ty)? {
            if !visiting.insert(name.clone()) {
                return Err(invalid("recursive by-value struct"));
            }
            let body = self
                .named_structs
                .get(name)
                .ok_or_else(|| invalid(format!("unknown named type %{name}")))?
                .as_ref()
                .ok_or_else(|| invalid("opaque struct has no layout"))?;
            body.validate().map_err(|err| invalid(err.to_string()))?;
            let result = self.struct_layout_inner(body, visiting);
            visiting.remove(name);
            return result;
        }
        let Type::Struct { fields, packed } = ty else {
            return Err(invalid("expected struct type"));
        };
        let mut offsets = Vec::new();
        let homogeneous = self.homogeneous_scalable_vectors(fields)?;
        let mut size = if homogeneous {
            TypeSize::Scalable(0)
        } else {
            TypeSize::Fixed(0)
        };
        let mut alignment = 1u64;
        for field in fields {
            let (bits, field_abi) = self.type_layout(field, visiting)?;
            if bits.is_scalable() && !homogeneous {
                return Err(invalid("mixed or nested scalable struct is unsized"));
            }
            let field_alignment = if *packed { 1 } else { field_abi };
            alignment = alignment.max(field_alignment);
            size = size.aligned(field_alignment)?;
            offsets.push(size);
            let field_size = bits.bytes().aligned(field_abi)?;
            size = size
                .checked_add(field_size)
                .ok_or_else(|| invalid("struct size overflow"))?;
        }
        Ok(StructLayout {
            size_bytes: size.aligned(alignment)?,
            alignment,
            field_offsets: offsets,
        })
    }

    fn homogeneous_scalable_vectors(&self, fields: &[Type]) -> Result<bool, LayoutError> {
        let Some(first) = fields.first() else {
            return Ok(false);
        };
        let Type::Vector {
            count,
            scalable: true,
            element,
        } = self.resolve_named_ref(first)?
        else {
            return Ok(false);
        };
        let element = self.resolve_named_ref(element)?;
        for field in &fields[1..] {
            let Type::Vector {
                count: other_count,
                scalable: true,
                element: other_element,
            } = self.resolve_named_ref(field)?
            else {
                return Ok(false);
            };
            if count != other_count || element != self.resolve_named_ref(other_element)? {
                return Ok(false);
            }
        }
        Ok(true)
    }
}

// Native widths and non-integral space entries use LLVM's unsigned range,
// independently of the narrower bounds on actual pointer address spaces.
fn nonzero_unsigned(text: &str) -> Result<u32, LayoutError> {
    if text.is_empty() || !text.bytes().all(|b| b.is_ascii_digit()) {
        return Err(invalid(format!("expected unsigned integer, got {text:?}")));
    }
    text.parse::<u32>()
        .ok()
        .filter(|&value| value != 0)
        .ok_or_else(|| invalid("nonzero unsigned integer out of range"))
}

// Stack/function-pointer alignment directives use LLVM's uint64 bit counts.
// Zero represents an absent alignment rather than a one-byte alignment.
fn optional_alignment(text: &str) -> Result<Option<u64>, LayoutError> {
    if text.is_empty() || !text.bytes().all(|b| b.is_ascii_digit()) {
        return Err(invalid(format!("expected unsigned integer, got {text:?}")));
    }
    let bits: u64 = text
        .parse()
        .map_err(|_| invalid("alignment out of range"))?;
    if bits == 0 {
        return Ok(None);
    }
    if bits < 8 || !bits.is_power_of_two() {
        return Err(invalid("alignment must be a power of two in bytes"));
    }
    Ok(Some(bits / 8))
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
// LLVM's legacy layout reader consumes known fields and leaves any remaining
// colon-separated suffix uninterpreted. Its final consumed split still rejects
// a trailing separator with no suffix at all.
fn consumed_layout_fields<'a>(
    parts: &'a [&'a str],
    maximum: usize,
) -> Result<&'a [&'a str], LayoutError> {
    if parts.len() == maximum + 1 && parts[maximum].is_empty() {
        return Err(invalid("trailing separator after layout field"));
    }
    Ok(&parts[..parts.len().min(maximum)])
}
fn type_alignments(parts: &[&str], aggregate: bool) -> Result<Alignment, LayoutError> {
    alignments(consumed_layout_fields(parts, 2)?, aggregate, true)
}
fn alignments(
    parts: &[&str],
    aggregate: bool,
    zero_preferred: bool,
) -> Result<Alignment, LayoutError> {
    if !(1..=2).contains(&parts.len()) {
        return Err(invalid(
            "expected ABI alignment and optional preferred alignment",
        ));
    }
    let abi = alignment(parts[0], aggregate)?;
    let preferred = if parts.len() == 2 {
        alignment(parts[1], zero_preferred)?
    } else {
        abi
    };
    if preferred < abi {
        return Err(invalid("preferred alignment is less than ABI alignment"));
    }
    Ok(Alignment::new(abi, preferred))
}
fn align_up(value: u64, alignment: u64) -> Result<u64, LayoutError> {
    value
        .checked_add(alignment - 1)
        .map(|n| n & !(alignment - 1))
        .ok_or_else(|| invalid("layout size overflow"))
}
