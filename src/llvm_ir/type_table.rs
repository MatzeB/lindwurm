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
const FIXED: [Type; 17] = [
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

/// The types of one module, each stored once.
#[derive(Clone)]
pub struct TypeTable {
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
        f.debug_list().entries(&self.types).finish()
    }
}

impl TypeTable {
    /// A table holding the fixed scalars.
    pub fn new() -> Self {
        let mut table = Self {
            types: Vec::new(),
            indices: HashMap::default(),
            #[cfg(debug_assertions)]
            tag: loop {
                let tag = NEXT_TABLE.fetch_add(1, Ordering::Relaxed);
                if tag != 0 {
                    break tag;
                }
            },
        };
        for ty in FIXED {
            table.intern(ty);
        }
        table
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
        if let Some(&index) = self.indices.get(&ty) {
            return self.make_ref(index);
        }
        let index = TypeIndex::try_from(self.types.len()).expect("type table overflow");
        self.types.push(ty.clone());
        self.indices.insert(ty, index);
        self.make_ref(index)
    }

    /// The ref of `ty` if the table holds it.
    pub fn lookup(&self, ty: &Type) -> Option<TypeRef> {
        self.indices.get(ty).map(|&index| self.make_ref(index))
    }

    pub fn get(&self, r: TypeRef) -> &Type {
        #[cfg(debug_assertions)]
        self.check(r);
        &self.types[usize::try_from(r.index).expect("type index fits usize")]
    }

    /// The number of types, the fixed scalars included.
    pub fn len(&self) -> usize {
        self.types.len()
    }

    /// Never true: every table holds the fixed scalars.
    pub fn is_empty(&self) -> bool {
        self.types.is_empty()
    }

    /// Every type with its ref, in index order.
    pub fn iter(&self) -> impl Iterator<Item = (TypeRef, &Type)> {
        self.types.iter().enumerate().map(|(index, ty)| {
            let index = TypeIndex::try_from(index).expect("type table overflow");
            (self.make_ref(index), ty)
        })
    }

    /// The ref in this table of type `r` of table `from`.
    pub fn import(&mut self, from: &TypeTable, r: TypeRef) -> TypeRef {
        if r.is_fixed() {
            return r;
        }
        self.intern(from.get(r).clone())
    }
}

impl std::ops::Index<TypeRef> for TypeTable {
    type Output = Type;

    fn index(&self, r: TypeRef) -> &Type {
        self.get(r)
    }
}
