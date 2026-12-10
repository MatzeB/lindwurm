use llparse::llvm_ir::{OwnedType, Type, TypeRef, TypeTable};

fn array(count: u64, element: TypeRef) -> Type {
    Type::Array { count, element }
}

#[test]
fn fixed_scalars_have_fixed_refs_in_every_table() {
    let first = TypeTable::new();
    let mut second = TypeTable::new();
    for (r, ty) in [
        (TypeRef::VOID, Type::Void),
        (TypeRef::LABEL, Type::Label),
        (TypeRef::METADATA, Type::Metadata),
        (TypeRef::TOKEN, Type::Token),
        (TypeRef::I1, Type::Integer(1)),
        (TypeRef::I8, Type::Integer(8)),
        (TypeRef::I16, Type::Integer(16)),
        (TypeRef::I32, Type::Integer(32)),
        (TypeRef::I64, Type::Integer(64)),
        (TypeRef::I128, Type::Integer(128)),
        (TypeRef::PTR, Type::Pointer { address_space: 0 }),
        (TypeRef::HALF, Type::Half),
        (TypeRef::BFLOAT, Type::BFloat),
        (TypeRef::FLOAT, Type::Float),
        (TypeRef::DOUBLE, Type::Double),
        (TypeRef::X86_FP80, Type::X86Fp80),
        (TypeRef::FP128, Type::Fp128),
    ] {
        assert!(r.is_fixed());
        assert_eq!(first[r], ty);
        assert_eq!(second.intern(ty.clone()), r);
        assert_eq!(first.lookup(&ty), Some(r));
    }
    assert_eq!(second.len(), first.len());
    assert_eq!(TypeRef::fixed_integer(64), Some(TypeRef::I64));
    assert_eq!(TypeRef::fixed_integer(7), None);
}

#[test]
fn interning_stores_each_type_once_in_order() {
    let mut table = TypeTable::new();
    let base = table.len();
    let i7 = table.intern(Type::Integer(7));
    let a = table.intern(array(4, i7));
    assert_eq!(table.intern(Type::Integer(7)), i7);
    assert_eq!(table.intern(array(4, i7)), a);
    assert_ne!(a, i7);
    assert!(!a.is_fixed());
    assert_eq!(usize::try_from(i7.index()).unwrap(), base);
    assert_eq!(usize::try_from(a.index()).unwrap(), base + 1);
    assert_eq!(table.len(), base + 2);
    assert_eq!(table[a], array(4, i7));
    assert_eq!(table.lookup(&Type::Integer(9)), None);
    let listed: Vec<_> = table.iter().skip(base).map(|(r, _)| r).collect();
    assert_eq!(listed, [i7, a]);
}

#[test]
fn import_reinterns_into_the_other_table() {
    let mut from = TypeTable::new();
    let mut to = TypeTable::new();
    to.intern(Type::Integer(3));
    let a = from.intern(array(2, TypeRef::DOUBLE));
    let b = to.import(&from, a);
    assert_eq!(to[b], array(2, TypeRef::DOUBLE));
    assert_eq!(to.import(&from, TypeRef::I32), TypeRef::I32);
    assert_eq!(to.import(&from, a), b);
}

#[test]
fn import_reinterns_children_that_are_not_fixed() {
    let mut from = TypeTable::new();
    from.intern(Type::Integer(5));
    let i3 = from.intern(Type::Integer(3));
    let inner = from.intern(array(2, i3));
    let outer = from.intern(array(4, inner));
    let mut to = TypeTable::new();
    let imported = to.import(&from, outer);
    let Type::Array { count: 4, element } = to[imported] else {
        panic!("an array");
    };
    let Type::Array { count: 2, element } = to[element] else {
        panic!("an array");
    };
    assert_eq!(to[element], Type::Integer(3));
}

#[test]
fn owned_types_compare_display_and_move_into_tables() {
    let mut types = TypeTable::new();
    let i3 = types.intern(Type::Integer(3));
    let a = types.intern(array(2, i3));
    let owned = OwnedType { types, ty: a };
    assert_eq!(owned.to_string(), "[2 x i3]");
    let mut other = TypeTable::new();
    other.intern(Type::Double);
    let i3 = other.intern(Type::Integer(3));
    let b = other.intern(array(2, i3));
    assert_eq!(
        owned,
        OwnedType {
            types: other,
            ty: b
        }
    );
    assert_eq!(OwnedType::new(array(3, TypeRef::I8)), array(3, TypeRef::I8));
    let mut module_types = TypeTable::new();
    let r = llparse::llvm_ir::IntoTypeRef::into_type_ref(&owned, &mut module_types);
    assert_eq!(
        module_types[r].clone(),
        array(2, module_types.lookup(&Type::Integer(3)).unwrap())
    );
}

#[cfg(debug_assertions)]
#[test]
#[should_panic(expected = "does not belong")]
fn reading_a_foreign_ref_panics_in_debug_builds() {
    let mut from = TypeTable::new();
    let to = TypeTable::new();
    let a = from.intern(Type::Integer(3));
    let _ = &to[a];
}

#[cfg(debug_assertions)]
#[test]
#[should_panic(expected = "different type tables")]
fn comparing_refs_of_two_tables_panics_in_debug_builds() {
    let mut first = TypeTable::new();
    let mut second = TypeTable::new();
    let a = first.intern(Type::Integer(3));
    let b = second.intern(Type::Integer(3));
    let _ = a == b;
}
