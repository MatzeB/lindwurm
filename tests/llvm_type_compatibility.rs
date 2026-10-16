use llparse::llvm_ir::{FunctionDataKind, IrError, Type};
use llparse::{llvm_parse, llvm_print};

#[test]
fn personality_data_accepts_typed_nonpointer_constants_and_tracks_uses() {
    let source = "declare void @callee()\ndefine void @f() personality i8 1 {\nentry:\n  invoke void @callee() to label %normal unwind label %exception\nnormal:\n  ret void\nexception:\n  %pad = landingpad i32 cleanup\n  resume i32 %pad\n}\n";
    let mut module = llvm_parse::parse(source).unwrap();
    assert!(
        llvm_print::print_module(&module)
            .unwrap()
            .contains("personality i8 1")
    );
    let (_, function) = module.functions().nth(1).unwrap();
    let data = &function.data()[0];
    assert_eq!(data.kind, FunctionDataKind::Personality);
    let slot = data.operand;
    let original = module.operand(slot).unwrap().value.unwrap();
    assert_eq!(module.value(original).unwrap().ty, Type::Integer(8));
    let replacement = module.add_literal_constant(Type::Integer(8), "0").unwrap();
    module.set_operand(slot, replacement).unwrap();
    let wrong = module.add_literal_constant(Type::Integer(32), "0").unwrap();
    assert_eq!(module.set_operand(slot, wrong), Err(IrError::TypeMismatch));
    assert!(module.value(original).unwrap().uses().is_empty());
    let output = llvm_print::print_module(&module).unwrap();
    assert!(output.contains("personality i8 0"));
    assert_eq!(
        llvm_print::print_module(&llvm_parse::parse(&output).unwrap()).unwrap(),
        output
    );
}

#[test]
fn personality_inputs_require_constants_even_when_the_value_has_pointer_type() {
    let source = "define void @f() personality ptr null {\nentry:\n  ret void\n}\n";
    let mut module = llvm_parse::parse(source).unwrap();
    let slot = module.functions().next().unwrap().1.data()[0].operand;
    let original = module.operand(slot).unwrap().value;
    let assembly = module
        .add_inline_asm(
            Type::Function {
                result: Box::new(Type::Void),
                parameters: vec![],
                variadic: false,
            },
            0,
            Default::default(),
        )
        .unwrap();
    let value = module.inline_asm(assembly).unwrap().value;
    assert_eq!(
        module.set_operand(slot, value),
        Err(IrError::InvalidConstant)
    );
    assert_eq!(module.operand(slot).unwrap().value, original);
    assert_eq!(llvm_print::print_module(&module).unwrap(), source);
}

#[test]
fn mmx_and_amx_bitcasts_use_primitive_widths_without_pointer_conversions() {
    for (register, vector) in [("x86_mmx", "<2 x i32>"), ("x86_amx", "<256 x i32>")] {
        let source = format!(
            "define {vector} @f({vector} %x) {{\nentry:\n  %reg = bitcast {vector} %x to {register}\n  %back = bitcast {register} %reg to {vector}\n  ret {vector} %back\n}}\n"
        );
        let module = llvm_parse::parse(&source).unwrap();
        assert_eq!(llvm_print::print_module(&module).unwrap(), source);
        let invalid = source.replace(&format!("bitcast {vector} %x"), "bitcast i32 0");
        assert!(llvm_parse::parse(&invalid).is_err());
        let invalid = source.replace(&format!("bitcast {vector} %x"), "bitcast ptr null");
        assert!(llvm_parse::parse(&invalid).is_err());
    }
}
