use llparse::llvm_ir::TypeRef;
use llparse::llvm_ir::{DataLayout, IrError, Module, Type, TypeSizeKind};
use llparse::{llvm_parse, llvm_print};

#[test]
fn filling_bodies_updates_queries_layout_and_existing_memory_uses() {
    let source = "target datalayout = \"e-p:64:64-i64:64\"\n%A = type opaque\n%B = type opaque\n@g = external global %A\ndefine void @f() {\nentry:\n  %p = alloca %A\n  ret void\n}\n";
    let mut module = llvm_parse::parse_module_unverified(source).unwrap();
    let a = module.named_type_id("A").unwrap();
    let b = module.named_type_id("B").unwrap();
    let a_ref = module.named_type_ref(a).unwrap();
    let b_ref = module.named_type_ref(b).unwrap();
    let items = module.items().to_vec();
    let global = module.globals().next().unwrap().1.value;
    let (_, function) = module.functions().next().unwrap();
    let instruction = module.block(function.blocks()[0]).unwrap().instructions()[0];
    let result = module.instruction(instruction).unwrap().result.unwrap();
    let old_layout = DataLayout::for_module(&module);
    assert_eq!(module.verify(), Err(IrError::UnsizedType));
    module
        .define_struct_body(a, vec![b_ref, TypeRef::PTR], false)
        .unwrap();
    assert_eq!(module.type_size_kind(&a_ref), Ok(TypeSizeKind::Unsized));
    let intermediate_layout = DataLayout::for_module(&module);
    module
        .define_struct_body(b, vec![Type::Integer(64)], false)
        .unwrap();
    assert_eq!(module.type_size_kind(&a_ref), Ok(TypeSizeKind::Fixed));
    assert_eq!(
        module.aggregate_member_type(&a_ref, &[0, 0]).unwrap(),
        TypeRef::I64
    );
    assert_eq!(
        DataLayout::for_module(&module)
            .alloc_size(module.types(), &a_ref)
            .unwrap(),
        16
    );
    assert!(old_layout.alloc_size(module.types(), &a_ref).is_err());
    assert!(
        intermediate_layout
            .alloc_size(module.types(), &a_ref)
            .is_err()
    );
    assert_eq!(module.items(), items);
    assert_eq!(module.named_type_ref(a).unwrap(), a_ref);
    assert_eq!(module.globals().next().unwrap().1.value, global);
    assert_eq!(
        module.instruction(instruction).unwrap().result,
        Some(result)
    );
    module.verify().unwrap();
    let output = llvm_print::print_module(&module).unwrap();
    assert!(output.contains("%A = type { %B, ptr }\n%B = type { i64 }"));
    assert_eq!(
        llvm_print::print_module(&llvm_parse::parse(&output).unwrap()).unwrap(),
        output
    );
}

#[test]
fn struct_declarations_support_mutual_recursion_and_stable_handles() {
    let mut module = Module::new();
    let left = module.declare_struct("Left").unwrap();
    let right = module.declare_struct("Right").unwrap();
    let left_ref = module.named_type_ref(left).unwrap();
    let right_ref = module.named_type_ref(right).unwrap();
    module
        .define_struct_body(left, vec![right_ref], false)
        .unwrap();
    module
        .define_struct_body(right, vec![left_ref], true)
        .unwrap();
    assert_eq!(module.type_size_kind(&left_ref), Ok(TypeSizeKind::Unsized));
    assert_eq!(module.validate_type(&left_ref), Ok(()));
    module.verify().unwrap();
    let output = llvm_print::print_module(&module).unwrap();
    assert_eq!(
        output,
        "%Left = type { %Right }\n%Right = type <{ %Left }>\n"
    );
    assert_eq!(
        llvm_print::print_module(&llvm_parse::parse(&output).unwrap()).unwrap(),
        output
    );
    for index in 0..128 {
        module.declare_struct(format!("Extra{index}")).unwrap();
    }
    assert_eq!(module.named_type(left).unwrap().name, "Left");
    assert_eq!(module.named_type_id("Right"), Some(right));
}

#[cfg(debug_assertions)]
#[test]
fn foreign_handles_redefinitions_and_invalid_bodies_leave_declarations_unchanged() {
    let mut module = Module::new();
    let node = module.declare_struct("Node").unwrap();
    let alias = module
        .add_type_definition("Alias", Some(Type::Integer(32)))
        .unwrap();
    let mut other = Module::new();
    let foreign = other.declare_struct("Node").unwrap();
    assert_eq!(module.named_type(foreign), Err(IrError::ForeignHandle));
    assert_eq!(module.named_type_ref(foreign), Err(IrError::ForeignHandle));
    assert!(matches!(
        llvm_print::display_named_type(&module, foreign),
        Err(IrError::ForeignHandle)
    ));
    assert_eq!(
        llvm_print::display_named_type(&module, node)
            .unwrap()
            .to_string(),
        "%Node"
    );
    let before = llvm_print::print_module(&module).unwrap();
    assert_eq!(
        module.define_struct_body(foreign, Vec::<TypeRef>::new(), false),
        Err(IrError::ForeignHandle)
    );
    assert_eq!(
        module.define_struct_body(alias, Vec::<TypeRef>::new(), false),
        Err(IrError::InvalidTypeDefinition)
    );
    assert_eq!(
        module.define_struct_body(node, vec![Type::Void], false),
        Err(IrError::InvalidType)
    );
    assert_eq!(
        module.define_struct_body(node, vec![Type::Named("Missing".into())], false),
        Err(IrError::InvalidType)
    );
    assert_eq!(llvm_print::print_module(&module).unwrap(), before);
    module
        .define_struct_body(node, Vec::<TypeRef>::new(), false)
        .unwrap();
    let defined = llvm_print::print_module(&module).unwrap();
    assert_eq!(
        module.define_struct_body(node, vec![Type::Integer(64)], true),
        Err(IrError::InvalidTypeDefinition)
    );
    assert_eq!(module.declare_struct("Node"), Err(IrError::DuplicateName));
    assert_eq!(llvm_print::print_module(&module).unwrap(), defined);
    assert!(module.named_type(node).unwrap().body.is_some());
    assert!(other.named_type(foreign).unwrap().body.is_none());
}
