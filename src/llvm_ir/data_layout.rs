//! Structured target layout and fixed/scalable module type-layout snapshots.
use super::{LayoutType, Module, NamedTypeId, Type, TypeName, TypeRef, TypeTable};
use crate::hash::HashMap;
use std::collections::{BTreeMap, BTreeSet};
use std::fmt;
use std::sync::Arc;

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

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub struct Alignment {
    /// ABI alignment in bytes.
    pub abi: u64,
    /// Preferred alignment in bytes, at least the ABI alignment.
    pub preferred: u64,
}

impl Alignment {
    pub const fn new(abi: u64, preferred: u64) -> Self {
        Self { abi, preferred }
    }
}

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub struct PointerLayout {
    /// Pointer storage size in bits.
    pub bits: u64,
    pub alignment: Alignment,
    /// GEP index width in bits, no larger than pointer storage.
    pub index_bits: u64,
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

#[derive(Clone, Debug, PartialEq, Eq)]
pub struct DataLayout {
    little_endian: bool,
    /// Natural stack alignment in bytes; absent or S0 means unspecified.
    stack_alignment: Option<u64>,
    program_address_space: u32,
    globals_address_space: u32,
    alloca_address_space: u32,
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
    named_structs: Arc<NamedBodies>,
    identified_names: Arc<HashMap<NamedTypeId, TypeName>>,
    known_structs: KnownStructs,
}

/// The layouts of the named structs asked for so far: a struct of large nested structs, such as
/// CPython's `_PyRuntimeState`, takes thousands of steps to lay out and is asked about for every
/// address computed into it. Layouts of one module share them.
#[derive(Clone, Debug, Default)]
struct KnownStructs(Arc<std::sync::Mutex<HashMap<TypeName, Arc<KnownStruct>>>>);

#[derive(Debug)]
struct KnownStruct {
    layout: StructLayout<TypeSize>,
    /// The size in bits and the alignment of a value of the type.
    value: (TypeSize, u64),
}

/// What a layout has worked out says nothing about the layout itself.
impl PartialEq for KnownStructs {
    fn eq(&self, _: &Self) -> bool {
        true
    }
}

impl Eq for KnownStructs {}

/// The bodies of a module's named types by name, in a table of the layout's own: a layout
/// answers for types of any table, and follows a name into this one.
#[derive(Debug, Default)]
struct NamedBodies {
    types: TypeTable,
    bodies: BTreeMap<TypeName, Option<TypeRef>>,
}

/// Two snapshots are equal when they are one, or both know no named types.
impl PartialEq for NamedBodies {
    fn eq(&self, other: &Self) -> bool {
        std::ptr::eq(self, other) || self.bodies.is_empty() && other.bodies.is_empty()
    }
}

impl Eq for NamedBodies {}

/// The type maps of a module, built once per state of its named types
/// (`Module::named_types_stamp`): layouts are made per function and stage, and each copied them.
type ModuleTypeMaps = (Arc<NamedBodies>, Arc<HashMap<NamedTypeId, TypeName>>);

/// The known structs of a module, by `Module::named_types_stamp`, and a target layout.
type ModuleStructs = ((u64, u64), DataLayout, KnownStructs);

std::thread_local! {
    /// Those of the last module and target layout.
    static MODULE_STRUCTS: std::cell::RefCell<Option<ModuleStructs>> =
        const { std::cell::RefCell::new(None) };
    static MODULE_TYPE_MAPS: std::cell::RefCell<Option<((u64, u64), ModuleTypeMaps)>> =
        const { std::cell::RefCell::new(None) };
}

fn module_type_maps(module: &Module) -> ModuleTypeMaps {
    let types = module.named_types();
    let key = module.named_types_stamp();
    if let Some(maps) = MODULE_TYPE_MAPS.with(|cache| {
        cache
            .borrow()
            .as_ref()
            .filter(|(cached, _)| *cached == key)
            .map(|(_, maps)| maps.clone())
    }) {
        return maps;
    }
    let mut named_structs = NamedBodies::default();
    let mut identified_names = HashMap::default();
    for definition in types {
        identified_names.insert(
            module.named_type_id(&definition.name).unwrap(),
            definition.name.clone(),
        );
        let body = definition
            .body
            .map(|body| named_structs.types.import(module.types(), body));
        named_structs.bodies.insert(definition.name.clone(), body);
    }
    let maps = (Arc::new(named_structs), Arc::new(identified_names));
    MODULE_TYPE_MAPS.with(|cache| *cache.borrow_mut() = Some((key, maps.clone())));
    maps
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
            named_structs: Arc::default(),
            identified_names: Arc::default(),
            known_structs: KnownStructs::default(),
        }
    }
}

mod editing;

impl DataLayout {
    /// Snapshot the module's effective target layout and current type bodies.
    /// Rebuild after changing named/opaque type definitions.
    pub fn for_module(module: &Module) -> Self {
        Self::for_module_with_default(module, Self::default_ref())
    }

    /// Use the fallback only when the module has no target layout directive.
    /// An explicitly installed LLVM-default layout overrides the fallback.
    pub fn for_module_with_default(module: &Module, fallback: &Self) -> Self {
        let mut layout = module
            .target_data_layout()
            .unwrap_or(fallback)
            .clone()
            .into_target_layout();
        let stamp = module.named_types_stamp();
        layout.known_structs = MODULE_STRUCTS.with(|cache| {
            let mut cache = cache.borrow_mut();
            if let Some((cached, target, known)) = &*cache
                && *cached == stamp
                && *target == layout
            {
                return known.clone();
            }
            let known = KnownStructs::default();
            *cache = Some((stamp, layout.clone(), known.clone()));
            known
        });
        (layout.named_structs, layout.identified_names) = module_type_maps(module);
        layout
    }

    pub(crate) fn into_target_layout(mut self) -> Self {
        self.named_structs = Arc::default();
        self.identified_names = Arc::default();
        self.known_structs = KnownStructs::default();
        self
    }

    pub(crate) fn default_ref() -> &'static Self {
        static DEFAULT: std::sync::OnceLock<DataLayout> = std::sync::OnceLock::new();
        DEFAULT.get_or_init(Self::default)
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
    pub fn size_in_bits(
        &self,
        types: &TypeTable,
        ty: &(impl LayoutType + ?Sized),
    ) -> Result<u64, LayoutError> {
        let (types, ty) = ty.parts(types);
        self.type_size_in_bits(types, ty)?.require_fixed()
    }
    pub fn store_size(
        &self,
        types: &TypeTable,
        ty: &(impl LayoutType + ?Sized),
    ) -> Result<u64, LayoutError> {
        let (types, ty) = ty.parts(types);
        self.type_store_size(types, ty)?.require_fixed()
    }
    pub fn alloc_size(
        &self,
        types: &TypeTable,
        ty: &(impl LayoutType + ?Sized),
    ) -> Result<u64, LayoutError> {
        let (types, ty) = ty.parts(types);
        self.type_alloc_size(types, ty)?.require_fixed()
    }
    pub fn type_size_in_bits(
        &self,
        types: &TypeTable,
        ty: &(impl LayoutType + ?Sized),
    ) -> Result<TypeSize, LayoutError> {
        let (types, ty) = ty.parts(types);
        ty.validate(types).map_err(|err| invalid(err.to_string()))?;
        Ok(self.type_layout(types, ty, &mut BTreeSet::new())?.0)
    }
    pub fn type_store_size(
        &self,
        types: &TypeTable,
        ty: &(impl LayoutType + ?Sized),
    ) -> Result<TypeSize, LayoutError> {
        let (types, ty) = ty.parts(types);
        Ok(self.type_size_in_bits(types, ty)?.bytes())
    }
    pub fn type_alloc_size(
        &self,
        types: &TypeTable,
        ty: &(impl LayoutType + ?Sized),
    ) -> Result<TypeSize, LayoutError> {
        let (types, ty) = ty.parts(types);
        ty.validate(types).map_err(|err| invalid(err.to_string()))?;
        let (bits, alignment) = self.type_layout(types, ty, &mut BTreeSet::new())?;
        bits.bytes().aligned(alignment)
    }
    pub fn abi_alignment(
        &self,
        types: &TypeTable,
        ty: &(impl LayoutType + ?Sized),
    ) -> Result<u64, LayoutError> {
        let (types, ty) = ty.parts(types);
        ty.validate(types).map_err(|err| invalid(err.to_string()))?;
        Ok(self.type_layout(types, ty, &mut BTreeSet::new())?.1)
    }

    /// Preferred alignment in bytes, distinct from ABI alignment and padding.
    /// Arrays inherit element preference. Structs use aggregate preference and
    /// their natural ABI layout, including packed structs. Scalable vectors use
    /// their known minimum size. Unsized or unresolved storage types are errors.
    pub fn preferred_alignment(
        &self,
        types: &TypeTable,
        ty: &(impl LayoutType + ?Sized),
    ) -> Result<u64, LayoutError> {
        let (types, ty) = ty.parts(types);
        ty.validate(types).map_err(|err| invalid(err.to_string()))?;
        // Validate sizedness and by-value cycles before following preference.
        self.type_layout(types, ty, &mut BTreeSet::new())?;
        let (mut types, mut ty) = (types, ty);
        loop {
            (types, ty) = self.resolve_named(types, ty)?;
            return Ok(match ty {
                Type::Array { element, .. } => {
                    ty = &types[*element];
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
                    let bits = self.size_in_bits(types, ty)?;
                    self.floats
                        .get(&bits)
                        .map_or(bits.div_ceil(8).next_power_of_two(), |a| a.preferred)
                }
                Type::Vector { .. } => {
                    let (bits, fallback) = self.type_layout(types, ty, &mut BTreeSet::new())?;
                    self.vectors
                        .get(&bits.minimum())
                        .map_or(fallback, |a| a.preferred)
                }
                Type::Struct { .. } => self
                    .struct_layout_inner(types, ty, &mut BTreeSet::new())?
                    .alignment
                    .max(self.aggregate_alignment.preferred),
                Type::X86Mmx => self.vectors.get(&64).map_or(8, |a| a.preferred),
                Type::X86Amx => 64,
                Type::TargetExt { .. } => {
                    return self.preferred_alignment(types, &ty.target_extension_layout().unwrap());
                }
                _ => return Err(invalid("type has no supported layout")),
            });
        }
    }
    pub fn struct_layout(
        &self,
        types: &TypeTable,
        ty: &(impl LayoutType + ?Sized),
    ) -> Result<StructLayout, LayoutError> {
        let (types, ty) = ty.parts(types);
        let layout = self.type_struct_layout(types, ty)?;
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
    pub fn type_struct_layout(
        &self,
        types: &TypeTable,
        ty: &(impl LayoutType + ?Sized),
    ) -> Result<StructLayout<TypeSize>, LayoutError> {
        let (types, ty) = ty.parts(types);
        ty.validate(types).map_err(|err| invalid(err.to_string()))?;
        self.struct_layout_inner(types, ty, &mut BTreeSet::new())
    }

    /// The name the layout knows the identified type `id` by.
    pub fn identified_name(&self, id: NamedTypeId) -> Option<&TypeName> {
        self.identified_names.get(&id)
    }

    /// Resolve a chain of named types to its first concrete definition, with the table it is
    /// in: `types`, or the layout's own for a named type's body.
    pub fn resolve_named<'a>(
        &'a self,
        types: &'a TypeTable,
        ty: &'a Type,
    ) -> Result<(&'a TypeTable, &'a Type), LayoutError> {
        let (mut types, mut current) = (types, ty);
        let mut visited = BTreeSet::new();
        while let Some(name) = self.named_key(current)? {
            if !visited.insert(name) {
                return Err(invalid("recursive named type"));
            }
            (types, current) = self.named_body(name)?;
        }
        Ok((types, current))
    }

    /// The body of the named type `name`, in the layout's table.
    fn named_body(&self, name: &TypeName) -> Result<(&TypeTable, &Type), LayoutError> {
        let body = self
            .named_structs
            .bodies
            .get(name)
            .ok_or_else(|| invalid(format!("unknown named type %{name}")))?
            .ok_or_else(|| invalid("opaque struct has no layout"))?;
        let types = &self.named_structs.types;
        Ok((types, &types[body]))
    }

    /// The layout of the named struct `name`. Nothing is remembered of a type without one: an
    /// opaque or a recursive one.
    fn named_struct_layout(
        &self,
        name: &TypeName,
        visiting: &mut BTreeSet<TypeName>,
    ) -> Result<Arc<KnownStruct>, LayoutError> {
        let known = || self.known_structs.0.lock().expect("no panic holds it");
        if let Some(known) = known().get(name) {
            return Ok(known.clone());
        }
        if !visiting.insert(name.clone()) {
            return Err(invalid("recursive by-value struct"));
        }
        let (types, body) = self.named_body(name)?;
        body.validate(types)
            .map_err(|err| invalid(err.to_string()))?;
        let layout = self.struct_layout_inner(types, body, visiting)?;
        let value = self.struct_value(types, body, &layout)?;
        visiting.remove(name);
        let result = Arc::new(KnownStruct { layout, value });
        known().insert(name.clone(), result.clone());
        Ok(result)
    }

    /// The size in bits and the alignment of a value of the struct type `ty`.
    fn struct_value(
        &self,
        types: &TypeTable,
        ty: &Type,
        layout: &StructLayout<TypeSize>,
    ) -> Result<(TypeSize, u64), LayoutError> {
        let (_, ty) = self.resolve_named(types, ty)?;
        let alignment = match ty {
            Type::Struct { packed: true, .. } => 1,
            _ => layout.alignment.max(self.aggregate_alignment.abi),
        };
        let bits = layout
            .size_bytes
            .checked_mul(8)
            .ok_or_else(|| invalid("struct size overflow"))?;
        Ok((bits, alignment))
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

    fn type_layout(
        &self,
        types: &TypeTable,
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
                self.type_layout(types, &ty.target_extension_layout().unwrap(), visiting)
            }
            Type::Array { count, element } => {
                let (bits, alignment) = self.type_layout(types, &types[*element], visiting)?;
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
                let (types, element) = self.resolve_named(types, &types[*element])?;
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
                let (element_bits, element_alignment) =
                    self.type_layout(types, element, visiting)?;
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
            Type::Struct { .. } => {
                let layout = self.struct_layout_inner(types, ty, visiting)?;
                self.struct_value(types, ty, &layout)
            }
            Type::Named(_) | Type::Identified(_) => {
                let name = self.named_key(ty)?.unwrap();
                let (types, body) = self.named_body(name)?;
                if matches!(body, Type::Struct { .. }) {
                    return Ok(self.named_struct_layout(name, visiting)?.value);
                }
                if !visiting.insert(name.clone()) {
                    return Err(invalid("recursive by-value struct"));
                }
                body.validate(types)
                    .map_err(|err| invalid(err.to_string()))?;
                let result = self.type_layout(types, body, visiting);
                visiting.remove(name);
                result
            }
            _ => Err(invalid("type has no supported layout")),
        }
    }

    fn struct_layout_inner(
        &self,
        types: &TypeTable,
        ty: &Type,
        visiting: &mut BTreeSet<TypeName>,
    ) -> Result<StructLayout<TypeSize>, LayoutError> {
        if let Some(name) = self.named_key(ty)? {
            return Ok(self.named_struct_layout(name, visiting)?.layout.clone());
        }
        let Type::Struct { fields, packed } = ty else {
            return Err(invalid("expected struct type"));
        };
        let mut offsets = Vec::new();
        let homogeneous = self.homogeneous_scalable_vectors(types, fields)?;
        let mut size = if homogeneous {
            TypeSize::Scalable(0)
        } else {
            TypeSize::Fixed(0)
        };
        let mut alignment = 1u64;
        for field in fields {
            let (bits, field_abi) = self.type_layout(types, &types[*field], visiting)?;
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

    fn homogeneous_scalable_vectors(
        &self,
        types: &TypeTable,
        fields: &[TypeRef],
    ) -> Result<bool, LayoutError> {
        let Some(first) = fields.first() else {
            return Ok(false);
        };
        let (first_types, first) = self.resolve_named(types, &types[*first])?;
        let Type::Vector {
            count,
            scalable: true,
            element,
        } = first
        else {
            return Ok(false);
        };
        let element = self.resolve_named(first_types, &first_types[*element])?.1;
        for field in &fields[1..] {
            let (other_types, other) = self.resolve_named(types, &types[*field])?;
            let Type::Vector {
                count: other_count,
                scalable: true,
                element: other_element,
            } = other
            else {
                return Ok(false);
            };
            // Vector elements are scalars, equal across tables.
            if count != other_count
                || element
                    != self
                        .resolve_named(other_types, &other_types[*other_element])?
                        .1
            {
                return Ok(false);
            }
        }
        Ok(true)
    }
}

fn align_up(value: u64, alignment: u64) -> Result<u64, LayoutError> {
    value
        .checked_add(alignment - 1)
        .map(|n| n & !(alignment - 1))
        .ok_or_else(|| invalid("layout size overflow"))
}
