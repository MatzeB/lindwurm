//! Interned LLVM types, one table per module as LLVM's LLVMContext owns its types.
//!
//! A [`TypeRef`] is a small `Copy` index into the table of the module that made it, and two
//! refs of one table are equal exactly when their types are: the table stores each type once.
//! The common scalars sit at fixed indices in every table ([`TypeRef::I32`], [`TypeRef::PTR`],
//! ...), so code can name them without a table. In debug builds a ref carries the tag of its
//! table, and reading it from another table, or comparing it with a ref of another table,
//! panics; a ref moves to another table only through [`TypeTable::import`].
use super::Type;
use crate::hash::HashMap;
#[cfg(debug_assertions)]
use std::sync::atomic::{AtomicU32, Ordering};

/// The index of a type in its table. All indices are spelled with this alias, so that a wider
/// index is a change of this line.
pub type TypeIndex = u32;

/// The debug tag of a table; 0 marks the fixed scalars, which every table shares.
#[cfg(debug_assertions)]
type TableTag = u32;

#[cfg(debug_assertions)]
static NEXT_TABLE: AtomicU32 = AtomicU32::new(1);

/// A type of one [`TypeTable`]; read it with `table[r]` or [`TypeTable::get`].
#[derive(Clone, Copy)]
pub struct TypeRef {
    index: TypeIndex,
    #[cfg(debug_assertions)]
    table: TableTag,
}

/// The types every table holds, at the indices of the [`TypeRef`] constants below.
static FIXED: [Type; 17] = [
    Type::Void,
    Type::Label,
    Type::Metadata,
    Type::Token,
    Type::Integer(1),
    Type::Integer(8),
    Type::Integer(16),
    Type::Integer(32),
    Type::Integer(64),
    Type::Integer(128),
    Type::Pointer { address_space: 0 },
    Type::Half,
    Type::BFloat,
    Type::Float,
    Type::Double,
    Type::X86Fp80,
    Type::Fp128,
];

impl TypeRef {
    pub const VOID: Self = Self::fixed(0);
    pub const LABEL: Self = Self::fixed(1);
    pub const METADATA: Self = Self::fixed(2);
    pub const TOKEN: Self = Self::fixed(3);
    pub const I1: Self = Self::fixed(4);
    pub const I8: Self = Self::fixed(5);
    pub const I16: Self = Self::fixed(6);
    pub const I32: Self = Self::fixed(7);
    pub const I64: Self = Self::fixed(8);
    pub const I128: Self = Self::fixed(9);
    /// `ptr`, in address space 0.
    pub const PTR: Self = Self::fixed(10);
    pub const HALF: Self = Self::fixed(11);
    pub const BFLOAT: Self = Self::fixed(12);
    pub const FLOAT: Self = Self::fixed(13);
    pub const DOUBLE: Self = Self::fixed(14);
    pub const X86_FP80: Self = Self::fixed(15);
    pub const FP128: Self = Self::fixed(16);

    const fn fixed(index: TypeIndex) -> Self {
        Self {
            index,
            #[cfg(debug_assertions)]
            table: 0,
        }
    }

    /// The position in the table, as types were first interned (after the fixed scalars).
    pub fn index(self) -> TypeIndex {
        self.index
    }

    /// The ref of `ty` if it is a fixed scalar.
    fn fixed_type(ty: &Type) -> Option<Self> {
        Some(match ty {
            Type::Void => Self::VOID,
            Type::Label => Self::LABEL,
            Type::Metadata => Self::METADATA,
            Type::Token => Self::TOKEN,
            Type::Integer(width) => return Self::fixed_integer(*width),
            Type::Pointer { address_space: 0 } => Self::PTR,
            Type::Half => Self::HALF,
            Type::BFloat => Self::BFLOAT,
            Type::Float => Self::FLOAT,
            Type::Double => Self::DOUBLE,
            Type::X86Fp80 => Self::X86_FP80,
            Type::Fp128 => Self::FP128,
            _ => return None,
        })
    }

    /// Whether this is one of the fixed scalars, valid in every table.
    pub fn is_fixed(self) -> bool {
        usize::try_from(self.index).is_ok_and(|index| index < FIXED.len())
    }

    /// The integer type of `width` bits if it is a fixed scalar.
    pub fn fixed_integer(width: u32) -> Option<Self> {
        Some(match width {
            1 => Self::I1,
            8 => Self::I8,
            16 => Self::I16,
            32 => Self::I32,
            64 => Self::I64,
            128 => Self::I128,
            _ => return None,
        })
    }

    #[cfg(debug_assertions)]
    fn same_table(self, other: Self) -> bool {
        self.table == other.table || self.is_fixed() || other.is_fixed()
    }
}

impl PartialEq for TypeRef {
    fn eq(&self, other: &Self) -> bool {
        #[cfg(debug_assertions)]
        assert!(
            self.same_table(*other),
            "comparing types of different type tables"
        );
        self.index == other.index
    }
}

impl Eq for TypeRef {}

impl std::hash::Hash for TypeRef {
    fn hash<H: std::hash::Hasher>(&self, state: &mut H) {
        self.index.hash(state);
    }
}

impl std::fmt::Debug for TypeRef {
    fn fmt(&self, f: &mut std::fmt::Formatter<'_>) -> std::fmt::Result {
        write!(f, "TypeRef({})", self.index)
    }
}

/// The types of one module, each stored once. The fixed scalars are not stored: they are the
/// same in every table, so a new table, as a query for the size of one type makes it, is empty.
#[derive(Clone)]
pub struct TypeTable {
    /// The types behind the fixed scalars: that of index `FIXED.len() + i` at `i`.
    types: Vec<Type>,
    indices: HashMap<Type, TypeIndex>,
    #[cfg(debug_assertions)]
    tag: TableTag,
}

impl Default for TypeTable {
    fn default() -> Self {
        Self::new()
    }
}

impl std::fmt::Debug for TypeTable {
    fn fmt(&self, f: &mut std::fmt::Formatter<'_>) -> std::fmt::Result {
        f.debug_list()
            .entries(self.iter().map(|(_, ty)| ty))
            .finish()
    }
}

impl TypeTable {
    /// A table holding the fixed scalars only.
    pub fn new() -> Self {
        Self {
            types: Vec::new(),
            indices: HashMap::default(),
            #[cfg(debug_assertions)]
            tag: loop {
                let tag = NEXT_TABLE.fetch_add(1, Ordering::Relaxed);
                if tag != 0 {
                    break tag;
                }
            },
        }
    }

    fn make_ref(&self, index: TypeIndex) -> TypeRef {
        let r = TypeRef::fixed(index);
        #[cfg(debug_assertions)]
        let r = if r.is_fixed() {
            r
        } else {
            TypeRef {
                table: self.tag,
                ..r
            }
        };
        r
    }

    #[cfg(debug_assertions)]
    fn check(&self, r: TypeRef) {
        assert!(
            r.table == self.tag || r.is_fixed(),
            "type {} read from a type table it does not belong to",
            r.index
        );
    }

    /// The ref of `ty`, added to the table if it is not there yet.
    pub fn intern(&mut self, ty: Type) -> TypeRef {
        if let Some(fixed) = TypeRef::fixed_type(&ty) {
            return fixed;
        }
        if let Some(&index) = self.indices.get(&ty) {
            return self.make_ref(index);
        }
        let index = TypeIndex::try_from(self.len()).expect("type table overflow");
        self.types.push(ty.clone());
        self.indices.insert(ty, index);
        self.make_ref(index)
    }

    /// The ref of `ty` if the table holds it.
    pub fn lookup(&self, ty: &Type) -> Option<TypeRef> {
        TypeRef::fixed_type(ty).or_else(|| self.indices.get(ty).map(|&index| self.make_ref(index)))
    }

    pub fn get(&self, r: TypeRef) -> &Type {
        #[cfg(debug_assertions)]
        self.check(r);
        let index = usize::try_from(r.index).expect("type index fits usize");
        match FIXED.get(index) {
            Some(ty) => ty,
            None => &self.types[index - FIXED.len()],
        }
    }

    /// The number of types, the fixed scalars included.
    pub fn len(&self) -> usize {
        FIXED.len() + self.types.len()
    }

    /// Never true: every table holds the fixed scalars.
    pub fn is_empty(&self) -> bool {
        false
    }

    /// Every type with its ref, in index order.
    pub fn iter(&self) -> impl Iterator<Item = (TypeRef, &Type)> {
        FIXED
            .iter()
            .chain(&self.types)
            .enumerate()
            .map(|(index, ty)| {
                let index = TypeIndex::try_from(index).expect("type table overflow");
                (self.make_ref(index), ty)
            })
    }

    /// The ref in this table of type `r` of table `from`.
    pub fn import(&mut self, from: &TypeTable, r: TypeRef) -> TypeRef {
        if r.is_fixed() {
            return r;
        }
        let Ok(ty) = from
            .get(r)
            .map_children::<std::convert::Infallible>(|child| Ok(self.import(from, child)));
        self.intern(ty)
    }

    /// A shared table of the fixed scalars only, for types whose children are all fixed.
    pub fn fixed() -> &'static TypeTable {
        static FIXED_TABLE: std::sync::LazyLock<TypeTable> =
            std::sync::LazyLock::new(TypeTable::new);
        &FIXED_TABLE
    }
}

/// A type with a table of its own: a type outside of any module, as a parser or a test makes
/// it.
#[derive(Clone, Debug)]
pub struct OwnedType {
    pub types: TypeTable,
    pub ty: TypeRef,
}

impl OwnedType {
    /// `ty`, whose children are fixed scalars, in a table of its own.
    pub fn new(ty: Type) -> Self {
        let mut types = TypeTable::new();
        let ty = types.intern(ty);
        Self { types, ty }
    }

    /// The type itself.
    pub fn get(&self) -> &Type {
        &self.types[self.ty]
    }

    /// [`Type::validate`] in its own table.
    pub fn validate(&self) -> Result<(), super::TypeValidationError> {
        self.get().validate(&self.types)
    }
}

/// Equal when the types are, each read in its own table.
impl PartialEq for OwnedType {
    fn eq(&self, other: &Self) -> bool {
        let mut types = self.types.clone();
        types.import(&other.types, other.ty) == self.ty
    }
}

impl Eq for OwnedType {}

/// Equal to a type whose children are fixed scalars when the types are.
impl PartialEq<Type> for OwnedType {
    fn eq(&self, other: &Type) -> bool {
        self.types.lookup(other).is_some_and(|r| r == self.ty)
    }
}

impl std::fmt::Display for OwnedType {
    fn fmt(&self, f: &mut std::fmt::Formatter<'_>) -> std::fmt::Result {
        self.ty.display(&self.types).fmt(f)
    }
}

/// A type together with the table its children are in, as the layout queries take it: a
/// type or a ref of the table given with it, or an [`OwnedType`] with its own.
pub trait LayoutType {
    fn parts<'a>(&'a self, types: &'a TypeTable) -> (&'a TypeTable, &'a Type);
}

impl LayoutType for Type {
    fn parts<'a>(&'a self, types: &'a TypeTable) -> (&'a TypeTable, &'a Type) {
        (types, self)
    }
}

impl LayoutType for TypeRef {
    fn parts<'a>(&'a self, types: &'a TypeTable) -> (&'a TypeTable, &'a Type) {
        (types, &types[*self])
    }
}

impl LayoutType for OwnedType {
    fn parts<'a>(&'a self, _: &'a TypeTable) -> (&'a TypeTable, &'a Type) {
        (&self.types, self.get())
    }
}

/// A type given to a module: a ref of its table, or a type it interns.
pub trait IntoTypeRef {
    fn into_type_ref(self, types: &mut TypeTable) -> TypeRef;
}

impl IntoTypeRef for TypeRef {
    fn into_type_ref(self, _: &mut TypeTable) -> TypeRef {
        self
    }
}

impl IntoTypeRef for Type {
    fn into_type_ref(self, types: &mut TypeTable) -> TypeRef {
        types.intern(self)
    }
}

impl IntoTypeRef for &TypeRef {
    fn into_type_ref(self, _: &mut TypeTable) -> TypeRef {
        *self
    }
}

/// An owned type moves into a table with its children.
impl IntoTypeRef for &OwnedType {
    fn into_type_ref(self, types: &mut TypeTable) -> TypeRef {
        types.import(&self.types, self.ty)
    }
}

impl IntoTypeRef for OwnedType {
    fn into_type_ref(self, types: &mut TypeTable) -> TypeRef {
        types.import(&self.types, self.ty)
    }
}

impl IntoTypeRef for &Type {
    fn into_type_ref(self, types: &mut TypeTable) -> TypeRef {
        match types.lookup(self) {
            Some(r) => r,
            None => types.intern(self.clone()),
        }
    }
}

/// A type, or a reference to one in a table: what the queries that only read a type take.
pub trait TypeLike {
    fn get_in<'a>(&'a self, types: &'a TypeTable) -> &'a Type;
}

impl TypeLike for Type {
    fn get_in<'a>(&'a self, _: &'a TypeTable) -> &'a Type {
        self
    }
}

impl TypeLike for TypeRef {
    fn get_in<'a>(&'a self, types: &'a TypeTable) -> &'a Type {
        &types[*self]
    }
}

impl std::ops::Index<TypeRef> for TypeTable {
    type Output = Type;

    fn index(&self, r: TypeRef) -> &Type {
        self.get(r)
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn the_fixed_scalars_are_in_every_table_without_being_stored() {
        let mut table = TypeTable::new();
        assert!(table.types.is_empty());
        for (index, ty) in FIXED.iter().enumerate() {
            let r = TypeRef::fixed_type(ty).expect("a fixed scalar");
            assert_eq!(usize::try_from(r.index()).unwrap(), index);
            assert_eq!(table.get(r), ty);
            assert_eq!(table.lookup(ty), Some(r));
            assert_eq!(table.intern(ty.clone()), r);
        }
        assert_eq!(table.len(), FIXED.len());
        // Other types follow them, scalars that are not fixed among these.
        for (offset, ty) in [
            Type::Integer(7),
            Type::Pointer { address_space: 1 },
            Type::Array {
                count: 2,
                element: TypeRef::I32,
            },
        ]
        .into_iter()
        .enumerate()
        {
            assert_eq!(table.lookup(&ty), None);
            let r = table.intern(ty.clone());
            assert_eq!(usize::try_from(r.index()).unwrap(), FIXED.len() + offset);
            assert_eq!(table.get(r), &ty);
            assert_eq!(table.intern(ty.clone()), r);
            assert_eq!(table.lookup(&ty), Some(r));
        }
        let listed: Vec<_> = table.iter().map(|(r, ty)| (r.index(), ty)).collect();
        assert_eq!(listed.len(), table.len());
        assert_eq!(listed[7], (7, &Type::Integer(32)));
        assert_eq!(listed[FIXED.len()].1, &Type::Integer(7));
    }
}
