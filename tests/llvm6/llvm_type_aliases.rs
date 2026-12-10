use llparse::llvm_ir::TypeRef;
use llparse::llvm_ir::{Module, Type};
use llparse::{llvm_parse, llvm_print};

const SOURCE: &str = include_str!("../fixtures/type_aliases.ll");

#[test]
fn aliases_are_transparent_through_instructions_constants_and_metadata() {
    let module = llvm_parse::parse_module(SOURCE).unwrap();
    module.verify().unwrap();
    let printed = llvm_print::print_module(&module).unwrap();
    assert!(printed.contains("@g = global [2 x i32] [i32 1, i32 2]"));
    assert!(printed.contains("%x = fadd <2 x float>"));
    assert!(printed.contains("call <2 x float> @callee(<2 x float> %x)"));
    assert!(printed.contains("@s = global %S { i32 3, <2 x float>"));
    assert_eq!(
        llvm_print::print_module(&llvm_parse::parse_module(&printed).unwrap()).unwrap(),
        printed
    );
    for (_, global) in module.globals() {
        assert!(!matches!(module.ty(global.value_type), Type::Named(_)));
    }
}

#[test]
fn native_alias_references_share_semantic_types_and_constant_interning() {
    let mut module = Module::new();
    let integer = module
        .add_type_definition("I", Some(Type::Integer(32)))
        .unwrap();
    let alias = module.named_type_ref(integer).unwrap();
    assert_eq!(alias, TypeRef::I32);
    let value = module
        .add_integer_constant(Type::Named("I".into()), 7)
        .unwrap();
    assert_eq!(module.value(value).unwrap().ty, TypeRef::I32);
    assert_eq!(
        module.add_integer_constant(Type::Integer(32), 7).unwrap(),
        value
    );
    let structure = module.declare_struct("S").unwrap();
    let alias = module
        .add_type_definition("Alias", Some(Type::Named("S".into())))
        .unwrap();
    assert_eq!(
        module.named_type_ref(alias).unwrap(),
        module.types().lookup(&Type::Identified(structure)).unwrap()
    );
    let other = module.declare_struct("Other").unwrap();
    assert_ne!(
        module.named_type_ref(structure).unwrap(),
        module.named_type_ref(other).unwrap()
    );
    module.rename_named_type(integer, "Renamed").unwrap();
    assert_eq!(module.value(value).unwrap().ty, TypeRef::I32);
    module.verify().unwrap();
}

#[test]
fn forward_aliases_are_normalized_before_pending_values_are_linked() {
    let module = llvm_parse::parse_module(
        "@g = global %I 7\ndefine %I @f(%I %x) {\nentry:\n ret %I %x\n}\n%I = type i32\n",
    )
    .unwrap();
    let output = llvm_print::print_module(&module).unwrap();
    assert!(output.contains("@g = global i32 7"));
    assert!(output.contains("define i32 @f(i32 %x)"));
}

#[test]
fn defining_a_forward_alias_normalizes_existing_values_and_interning_keys() {
    let mut module = Module::new();
    let staged = module
        .add_constant_value(
            Type::Named("Later".into()),
            llparse::llvm_ir::Constant::Undef,
        )
        .unwrap();
    let id = module
        .add_type_definition("Later", Some(Type::Integer(32)))
        .unwrap();
    assert_eq!(module.named_type_ref(id).unwrap(), TypeRef::I32);
    assert_eq!(module.value(staged).unwrap().ty, TypeRef::I32);
    assert_eq!(
        module
            .add_constant_value(Type::Integer(32), llparse::llvm_ir::Constant::Undef)
            .unwrap(),
        staged
    );
    module.verify().unwrap();
}

#[test]
fn cyclic_alias_binding_fails_without_rewriting_staged_declarations() {
    use llparse::llvm_ir::IrError;
    let mut module = Module::new();
    let a = module
        .add_type_definition("A", Some(Type::Named("B".into())))
        .unwrap();
    let b = module
        .add_type_definition("B", Some(Type::Named("A".into())))
        .unwrap();
    let before = [
        module.named_type(a).unwrap().body,
        module.named_type(b).unwrap().body,
    ];
    assert_eq!(module.bind_type_names(), Err(IrError::InvalidType));
    assert_eq!(module.named_type_ref(a), Err(IrError::InvalidType));
    assert_eq!(
        [
            module.named_type(a).unwrap().body,
            module.named_type(b).unwrap().body
        ],
        before
    );
    assert!(module.verify().is_err());
}
