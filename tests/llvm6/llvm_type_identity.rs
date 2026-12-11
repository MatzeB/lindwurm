// Some tests here pass handles of another module, which only debug builds detect.
#![cfg_attr(not(debug_assertions), allow(unused_imports))]
use llparse::llvm_ir::{
    Attribute, AttributeKind, Constant, DataLayout, IrError, Module, Opcode, Type, TypeQueryError,
};
use llparse::{llvm_parse, llvm_print};

const SOURCE: &str = r#"
target datalayout = "e-p:64:64-i32:32"
%Box = type { %S, ptr }
%S = type { i32 }
@g = global %S { i32 7 }
@u = global %S undef
@alias = alias %S, ptr @g
@offset = global ptr getelementptr (%S, ptr @g, i64 1, i32 0)
declare void @callee(ptr byval(%S))
define %S @f(%S %x, ptr byval(%S) %p) {
entry:
  %slot = alloca %S
  store %S %x, ptr %slot
  %r = load %S, ptr %p
  call void @callee(ptr byval(%S) %slot)
  #dbg_value(%S %r, !0, !DIExpression(), !0)
  ret %S %r
}
!0 = !{!"S"}
!1 = !{%S { i32 9 }}
"#;

fn stable(module: &Module) -> String {
    module.verify().unwrap();
    let output = llvm_print::print_module(module).unwrap();
    assert_eq!(
        llvm_print::print_module(&llvm_parse::parse(&output).unwrap()).unwrap(),
        output
    );
    output
}

#[test]
fn parser_binds_types_and_rename_preserves_identity_layout_and_interning() {
    let mut module = llvm_parse::parse(SOURCE).unwrap();
    let s = module.named_type_id("S").unwrap();
    let ty = module.named_type_ref(s).unwrap();
    assert_eq!(ty, module.types().lookup(&Type::Identified(s)).unwrap());
    let box_type = module.named_type_id("Box").unwrap();
    let Type::Struct { fields, .. } = module.ty(module.named_type(box_type).unwrap().body.unwrap())
    else {
        panic!()
    };
    assert_eq!(fields[0], ty);
    let globals: Vec<_> = module.globals().map(|(id, g)| (id, g.value)).collect();
    assert_eq!(module.global(globals[0].0).unwrap().value_type, ty);
    let undef = module
        .operand(module.global(globals[1].0).unwrap().initializer.unwrap())
        .unwrap()
        .value
        .unwrap();
    assert_eq!(module.value(undef).unwrap().ty, ty);
    let offset = module
        .operand(module.global(globals[2].0).unwrap().initializer.unwrap())
        .unwrap()
        .value
        .unwrap();
    let Some(Constant::GetElementPtr { properties, .. }) = &module.value(offset).unwrap().constant
    else {
        panic!()
    };
    assert_eq!(properties.source_element_type, ty);
    let (_, function) = module.functions().nth(1).unwrap();
    assert_eq!(function.return_type, ty);
    assert_eq!(module.value(function.arguments()[0]).unwrap().ty, ty);
    let block = function.blocks()[0];
    let instructions = module.block(block).unwrap().instructions().to_vec();
    let result = module.instruction(instructions[2]).unwrap().result.unwrap();
    assert_eq!(module.value(result).unwrap().ty, ty);
    let uses = module.value(result).unwrap().uses().to_vec();
    let slots: Vec<_> = instructions
        .iter()
        .flat_map(|&id| module.instruction(id).unwrap().operands().to_vec())
        .collect();
    let layout = DataLayout::for_module(&module);
    assert_eq!(layout.alloc_size(module.types(), &ty).unwrap(), 4);
    module.rename_named_type(s, "New Name").unwrap();
    assert_eq!(module.named_type_id("S"), None);
    assert_eq!(module.named_type_id("New Name"), Some(s));
    assert_eq!(module.named_type_ref(s).unwrap(), ty);
    assert_eq!(module.value(result).unwrap().uses(), uses);
    assert_eq!(module.block(block).unwrap().instructions(), instructions);
    assert_eq!(
        instructions
            .iter()
            .flat_map(|&id| module.instruction(id).unwrap().operands().to_vec())
            .collect::<Vec<_>>(),
        slots
    );
    assert_eq!(
        module.add_constant_value(ty, Constant::Undef).unwrap(),
        undef
    );
    assert_eq!(
        module.bind_type(Type::Named("New Name".into())).unwrap(),
        ty
    );
    assert_eq!(
        module
            .add_constant_value(Type::Named("New Name".into()), Constant::Undef)
            .unwrap(),
        undef
    );
    assert_eq!(
        llvm_print::display_type(&module, &ty).unwrap().to_string(),
        "%\"New Name\""
    );
    assert_eq!(layout.alloc_size(module.types(), &ty).unwrap(), 4);
    assert_eq!(
        DataLayout::for_module(&module)
            .alloc_size(module.types(), &ty)
            .unwrap(),
        4
    );
    let output = stable(&module);
    assert!(!output.contains("%S"), "{output}");
    assert!(output.contains("%\"New Name\" = type { i32 }"));
    assert!(output.contains("byval(%\"New Name\")"));
    assert!(output.contains("#dbg_value(%\"New Name\" %r,"));
    assert!(output.contains("!{!\"S\"}")); // Ordinary string data is untouched.
}

#[test]
fn binding_forward_references_is_atomic_and_rebuilds_literal_keys() {
    let mut module = Module::new();
    let named_b = module.intern(Type::Named("B".into()));
    let named_missing = module.intern(Type::Named("Missing".into()));
    let a = module
        .add_type_definition(
            "A",
            Some(Type::Struct {
                fields: vec![named_b, named_missing],
                packed: false,
            }),
        )
        .unwrap();
    let literal = module
        .add_constant_value(Type::Named("B".into()), Constant::Undef)
        .unwrap();
    let b = module.declare_struct("B").unwrap();
    let before = module.named_type(a).unwrap().body;
    let before_type = module.value(literal).unwrap().ty;
    assert_eq!(module.bind_type_names(), Err(IrError::InvalidType));
    assert_eq!(module.named_type(a).unwrap().body, before);
    assert_eq!(module.value(literal).unwrap().ty, before_type);
    assert_eq!(
        module.rename_named_type(b, "Changed"),
        Err(IrError::InvalidType)
    );
    assert_eq!(module.named_type(b).unwrap().name, "B");
    let missing = module.declare_struct("Missing").unwrap();
    module.bind_type_names().unwrap();
    let Type::Struct { fields, .. } = module.ty(module.named_type(a).unwrap().body.unwrap()) else {
        panic!()
    };
    assert_eq!(
        fields,
        &[
            module.types().lookup(&Type::Identified(b)).unwrap(),
            module.types().lookup(&Type::Identified(missing)).unwrap(),
        ]
    );
    assert_eq!(
        module.value(literal).unwrap().ty,
        module.types().lookup(&Type::Identified(b)).unwrap()
    );
    assert_eq!(
        module
            .add_constant_value(Type::Named("B".into()), Constant::Undef)
            .unwrap(),
        literal
    );
    let before = stable(&module);
    module.bind_type_names().unwrap();
    assert_eq!(stable(&module), before);
}

#[cfg(debug_assertions)]
#[test]
fn foreign_type_handles_fail_before_mutation_in_builders_and_properties() {
    let mut module = llvm_parse::parse(SOURCE).unwrap();
    let mut other = Module::new();
    let foreign = other.declare_struct("S").unwrap();
    // The handle of another module, interned into this module's table.
    let ty = module.intern(Type::Identified(foreign));
    assert_ne!(
        ty,
        module
            .named_type_ref(module.named_type_id("S").unwrap())
            .unwrap()
    );
    assert_eq!(module.bind_type(ty), Err(IrError::ForeignHandle));
    assert!(matches!(
        module.resolve_type(&ty),
        Err(TypeQueryError::Handle(IrError::ForeignHandle))
    ));
    assert!(llvm_print::display_type(&module, &ty).is_err());
    assert!(
        DataLayout::for_module(&module)
            .alloc_size(module.types(), &ty)
            .is_err()
    );
    let before = stable(&module);
    assert_eq!(
        module.add_global_declaration("bad", ty, false),
        Err(IrError::ForeignHandle)
    );
    assert_eq!(
        module.add_function_signature("bad", ty, false, true),
        Err(IrError::ForeignHandle)
    );
    assert_eq!(
        module.add_type_definition(
            "Bad",
            Some(Type::Struct {
                fields: vec![ty],
                packed: false
            })
        ),
        Err(IrError::ForeignHandle)
    );
    let (function, f) = module.functions().nth(1).unwrap();
    let block = f.blocks()[0];
    let ret = *module.block(block).unwrap().instructions().last().unwrap();
    assert_eq!(
        module.insert_instruction_before(ret, Opcode::Freeze, Some((ty, None)), 1),
        Err(IrError::ForeignHandle)
    );
    assert_eq!(
        module.set_function_attributes(
            function,
            vec![Attribute::Type {
                kind: AttributeKind::ByVal,
                ty
            }]
        ),
        Err(IrError::ForeignHandle)
    );
    let alloca = module.block(block).unwrap().instructions()[0];
    let mut properties = module
        .instruction(alloca)
        .unwrap()
        .alloca_properties()
        .unwrap()
        .clone();
    properties.allocated_type = ty;
    assert_eq!(
        module.set_alloca_properties(alloca, properties),
        Err(IrError::ForeignHandle)
    );
    assert_eq!(stable(&module), before);
}

#[test]
fn rename_rejects_collisions_and_recursion_keeps_nominal_identity() {
    let mut module = Module::new();
    let a = module.declare_struct("A").unwrap();
    let b = module.declare_struct("B").unwrap();
    module
        .define_struct_body(a, vec![Type::Identified(b)], false)
        .unwrap();
    module
        .define_struct_body(b, vec![Type::Identified(a)], true)
        .unwrap();
    let before = stable(&module);
    assert_eq!(
        module.rename_named_type(a, "B"),
        Err(IrError::DuplicateName)
    );
    assert_eq!(stable(&module), before);
    module.rename_named_type(a, "Renamed").unwrap();
    assert_eq!(
        module.named_type_ref(a).unwrap(),
        module.types().lookup(&Type::Identified(a)).unwrap()
    );
    let output = stable(&module);
    assert!(output.contains("%Renamed = type { %B }"));
    assert!(output.contains("%B = type <{ %Renamed }>"));
    assert_eq!(
        module.bind_type(Type::Named("A".into())),
        Err(IrError::InvalidType)
    );
}

#[test]
fn identical_bodies_do_not_make_distinct_declarations_interchangeable() {
    let mut module = Module::new();
    let a = module.declare_struct("A").unwrap();
    let b = module.declare_struct("B").unwrap();
    module
        .define_struct_body(a, vec![Type::Integer(32)], false)
        .unwrap();
    module
        .define_struct_body(b, vec![Type::Integer(32)], false)
        .unwrap();
    let a_type = module.named_type_ref(a).unwrap();
    let b_type = module.named_type_ref(b).unwrap();
    assert_ne!(a_type, b_type);
    let a_value = module.add_constant(a_type).unwrap();
    let b_value = module.add_constant(b_type).unwrap();
    let function = module
        .add_function_signature("f", Type::Named("A".into()), false, false)
        .unwrap();
    assert_eq!(module.function(function).unwrap().return_type, a_type);
    module
        .add_argument(function, a_type, Some("A".into()))
        .unwrap();
    let block = module.append_block(function, Some("entry".into())).unwrap();
    let ret = module
        .append_instruction(block, Opcode::Ret, None, 1)
        .unwrap();
    let slot = module.instruction(ret).unwrap().operands()[0];
    assert_eq!(
        module.set_operand(slot, b_value),
        Err(IrError::TypeMismatch)
    );
    assert_eq!(module.operand(slot).unwrap().value, None);
    module.set_operand(slot, a_value).unwrap();
    stable(&module);
    module.rename_named_type(a, "Renamed").unwrap();
    assert!(stable(&module).contains("%Renamed @f(%Renamed %A)"));
}
