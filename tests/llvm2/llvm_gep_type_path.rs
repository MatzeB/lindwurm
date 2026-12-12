use llparse::llvm_ir::{
    Constant, GepIndexKind as Kind, GepProperties, InstructionId, IntegerFlags, IrError, Module,
    Opcode, Type, ValueId,
};
use llparse::{llvm_parse, llvm_print};

const SOURCE: &str = include_str!("../fixtures/gep_type_path.ll");
fn ty(source: &str) -> llparse::llvm_ir::OwnedType {
    llvm_parse::parse_type(source).unwrap().0
}
fn gep(module: &Module) -> InstructionId {
    let (_, f) = module.functions().next().unwrap();
    module.block(f.blocks()[0]).unwrap().instructions()[0]
}
fn initializer(module: &Module, name: &str) -> ValueId {
    let global = module
        .globals()
        .find(|(_, g)| module.name_str(g.value).unwrap() == Some(name))
        .unwrap()
        .1;
    module
        .operand(global.initializer.unwrap())
        .unwrap()
        .value
        .unwrap()
}
fn stable(module: &Module) -> String {
    module.verify().unwrap();
    let printed = llvm_print::print_module(module).unwrap();
    assert_eq!(
        llvm_print::print_module(&llvm_parse::parse_module(&printed).unwrap()).unwrap(),
        printed
    );
    printed
}

#[test]
fn linked_paths_distinguish_every_step_and_preserve_nominal_type_identity() {
    let mut module = llvm_parse::parse_module(SOURCE).unwrap();
    let id = gep(&module);
    let before = stable(&module);
    let path = module.instruction_gep_type_path(id).unwrap();
    assert_eq!(
        path.iter().map(|step| step.kind).collect::<Vec<_>>(),
        [
            Kind::Pointer,
            Kind::Array,
            Kind::StructField(1),
            Kind::StructField(1),
            Kind::Array,
            Kind::Vector
        ]
    );
    let outer = module.bind_type(ty("%Outer")).unwrap();
    let leaf = module.bind_type(ty("%Leaf")).unwrap();
    let array = module.bind_type(ty("[4 x <3 x i16>]")).unwrap();
    let vector = module.bind_type(ty("<3 x i16>")).unwrap();
    assert!(matches!(module.ty(outer), Type::Identified(_)));
    assert_eq!(path[0].container_type, path[0].result_type);
    assert_eq!(path[1].result_type, *module.ty(outer));
    assert_eq!(path[2].container_type, *module.ty(outer));
    assert_eq!(path[2].result_type, *module.ty(leaf));
    assert_eq!(path[3].result_type, *module.ty(array));
    assert_eq!(path[4].result_type, *module.ty(vector));
    assert_eq!(path[5].result_type, Type::Integer(16));
    let constant = module
        .constant_gep_type_path(initializer(&module, "field"))
        .unwrap();
    assert_eq!(
        constant
            .iter()
            .map(|step| (&step.kind, &step.container_type, &step.result_type))
            .collect::<Vec<_>>(),
        path.iter()
            .map(|step| (&step.kind, &step.container_type, &step.result_type))
            .collect::<Vec<_>>()
    );
    let null = initializer(&module, "empty");
    assert_eq!(
        module.value(null).unwrap().constant(),
        Some(&Constant::Null)
    );
    let empty = module
        .add_gep_constant(
            Type::Pointer { address_space: 0 },
            GepProperties {
                source_element_type: outer,
                inbounds: false,
                nusw: false,
                nuw: false,
                inrange: None,
                ptr_add: false,
            },
            vec![null],
        )
        .unwrap();
    assert!(module.constant_gep_type_path(empty).unwrap().is_empty());
    assert_eq!(stable(&module), before); // queries do not rewrite or fold the graph
    let outer_id = module.named_type_id("Outer").unwrap();
    module.rename_named_type(outer_id, "Renamed").unwrap();
    assert_eq!(module.instruction_gep_type_path(id).unwrap(), path);
    assert_eq!(
        llvm_print::display_type(&module, &path[1].result_type)
            .unwrap()
            .to_string(),
        "%Renamed"
    );
    stable(&module);
}

#[test]
fn paths_follow_native_edits_and_keep_old_owned_index_snapshots() {
    let mut module = llvm_parse::parse_module(SOURCE).unwrap();
    let id = gep(&module);
    let old = module.instruction_gep_type_path(id).unwrap();
    let index = module.functions().next().unwrap().1.arguments()[1];
    let slots = module
        .instruction(id)
        .unwrap()
        .gep_operands()
        .unwrap()
        .indices
        .to_vec();
    module.set_operand(slots[4], index).unwrap();
    let new = module.instruction_gep_type_path(id).unwrap();
    assert_ne!(old[4].index, new[4].index);
    assert_eq!(new[4].index, index);
    assert_eq!(old[4].result_type, new[4].result_type);
    let before = stable(&module);
    let zero = module.add_integer_constant(Type::Integer(32), 0).unwrap();
    assert_eq!(module.set_operand(slots[2], zero), Err(IrError::InvalidGep));
    assert_eq!(module.instruction_gep_type_path(id).unwrap(), new);
    assert_eq!(stable(&module), before);
}

#[test]
fn folded_fixed_vector_selectors_produce_element_paths_without_scalar_decomposition() {
    let module = llvm_parse::parse_module(include_str!(
        "../fixtures/gep_vector_expression_selectors.ll"
    ))
    .unwrap();
    for (_, global) in module.globals().skip(1) {
        let value = module
            .operand(global.initializer.unwrap())
            .unwrap()
            .value
            .unwrap();
        let path = module.constant_gep_type_path(value).unwrap();
        assert_eq!(path.len(), 2);
        assert_eq!(path[1].kind, Kind::StructField(1));
        assert_eq!(path[1].result_type, Type::Integer(64));
    }
    let path = module.instruction_gep_type_path(gep(&module)).unwrap();
    assert_eq!(path[1].result_type, Type::Integer(64));
    assert_eq!(path[1].kind, Kind::StructField(1));
    stable(&module);
}

#[test]
fn raw_type_paths_validate_index_types_shapes_and_fold_struct_fields() {
    let mut module = Module::new();
    let zero = module.add_integer_constant(Type::Integer(64), 0).unwrap();
    let one = module.add_integer_constant(Type::Integer(32), 1).unwrap();
    let izero = module.add_integer_constant(Type::Integer(32), 0).unwrap();
    let folded = module
        .add_binary_constant(
            Type::Integer(32),
            Opcode::Add,
            IntegerFlags::default(),
            [one, izero],
        )
        .unwrap();
    let source = ty("{ i8, i64 }").get().clone();
    let path = module.gep_type_path(&source, &[zero, folded]).unwrap();
    assert_eq!(path[0].kind, Kind::Pointer);
    assert_eq!(path[1].kind, Kind::StructField(1));
    assert_eq!(path[1].result_type, Type::Integer(64));
    let two = module.add_integer_constant(Type::Integer(32), 2).unwrap();
    assert_eq!(
        module.gep_type_path(&source, &[zero, two]),
        Err(IrError::InvalidGep)
    );
    assert_eq!(
        module.gep_type_path(&source, &[zero, zero]),
        Err(IrError::InvalidGep)
    );
    let poison = module
        .add_constant_value(Type::Integer(32), Constant::Poison)
        .unwrap();
    assert_eq!(
        module.gep_type_path(&source, &[zero, poison]),
        Err(IrError::InvalidGep)
    );
    let float = llvm_parse::add_literal_constant(&mut module, Type::Float, "0.0").unwrap();
    assert_eq!(
        module.gep_type_path(&source, &[float]),
        Err(IrError::TypeMismatch)
    );
    assert_eq!(
        module.gep_type_path(&Type::Integer(8), &[zero, zero]),
        Err(IrError::InvalidGep)
    );
    assert_eq!(
        module.gep_type_path(ty("{ ptr }").get(), &[zero, izero, zero]),
        Err(IrError::InvalidGep)
    );
    let fixed = module
        .add_constant_value(ty("<2 x i64>"), Constant::ZeroInitializer)
        .unwrap();
    let different = module
        .add_constant_value(ty("<3 x i32>"), Constant::ZeroInitializer)
        .unwrap();
    assert_eq!(
        module.gep_type_path(&source, &[fixed, different]),
        Err(IrError::TypeMismatch)
    );
    let scalable = module
        .add_constant_value(ty("<vscale x 2 x i32>"), Constant::ZeroInitializer)
        .unwrap();
    assert_eq!(
        module.gep_type_path(&source, &[fixed, scalable]),
        Err(IrError::TypeMismatch)
    );
    let path = module
        .gep_type_path(ty("<vscale x 4 x i32>").get(), &[zero, zero])
        .unwrap();
    assert_eq!(path[1].kind, Kind::Vector);
    assert_eq!(path[1].result_type, Type::Integer(32));
    let negative = module
        .add_integer_constant(Type::Integer(64), -100)
        .unwrap();
    assert_eq!(
        module
            .gep_type_path(ty("[0 x i8]").get(), &[negative, negative])
            .unwrap()[1]
            .result_type,
        Type::Integer(8)
    );
}

#[cfg(debug_assertions)]
#[test]
fn staged_base_queries_and_missing_indices_wrong_kinds_or_handles_are_explicit() {
    let mut module = llvm_parse::parse_module(SOURCE).unwrap();
    let id = gep(&module);
    let expected = module.instruction_gep_type_path(id).unwrap();
    let operands = module.instruction(id).unwrap().gep_operands().unwrap();
    let base = operands.base;
    let first = operands.indices[0];
    let base_value = module.clear_operand(base).unwrap().unwrap();
    assert_eq!(module.instruction_gep_type_path(id).unwrap(), expected);
    let index = module.clear_operand(first).unwrap().unwrap();
    assert_eq!(
        module.instruction_gep_type_path(id),
        Err(IrError::BrokenLink)
    );
    module.set_operand(first, index).unwrap();
    module.set_operand(base, base_value).unwrap();
    let f = module.functions().next().unwrap().1;
    let ret = *module
        .block(f.blocks()[0])
        .unwrap()
        .instructions()
        .last()
        .unwrap();
    assert_eq!(
        module.instruction_gep_type_path(ret),
        Err(IrError::InvalidGep)
    );
    let non_gep = initializer(&module, "storage");
    assert!(matches!(
        module.value(non_gep).unwrap().constant(),
        Some(Constant::ZeroInitializer)
    ));
    assert_eq!(
        module.constant_gep_type_path(non_gep),
        Err(IrError::InvalidGep)
    );
    assert_eq!(
        module.gep_type_path(ty("%Opaque").get(), &[]),
        Err(IrError::InvalidGep)
    );
    let other = llvm_parse::parse_module(SOURCE).unwrap();
    let foreign_type = Type::Identified(other.named_type_id("Outer").unwrap());
    assert_eq!(
        module.gep_type_path(&foreign_type, &[]),
        Err(IrError::ForeignHandle)
    );
    assert_eq!(
        module.instruction_gep_type_path(gep(&other)),
        Err(IrError::ForeignHandle)
    );
    let foreign = other.functions().next().unwrap().1.arguments()[1];
    assert_eq!(
        module.gep_type_path(ty("i8").get(), &[foreign]),
        Err(IrError::ForeignHandle)
    );
    stable(&module);
}
