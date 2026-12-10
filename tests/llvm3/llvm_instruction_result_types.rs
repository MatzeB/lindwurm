use llparse::llvm_ir::TypeRef;
use llparse::llvm_ir::{IrError, Module, Opcode, Type};
use llparse::{llvm_parse, llvm_print};

fn stable(module: &Module) -> String {
    module.verify().unwrap();
    let text = llvm_print::print_module(module).unwrap();
    assert_eq!(
        llvm_print::print_module(&llvm_parse::parse(&text).unwrap()).unwrap(),
        text
    );
    text
}

#[test]
fn token_phi_and_select_are_rejected_by_the_frontend() {
    for instruction in [
        "%p = phi token [ none, %entry ]",
        "%p = select i1 true, token none, token none",
    ] {
        let source = format!(
            "define void @f() {{\nentry:\n  br label %join\njoin:\n  {instruction}\n  ret void\n}}\n"
        );
        let error = llvm_parse::parse(&source).unwrap_err();
        assert!(error.message.contains("TypeMismatch"), "{error:?}");
    }
    // Named type aliases must not hide the same invalid result kind.
    let source = "%T = type token\ndefine void @f() {\nentry:\n  br label %join\njoin:\n  %p = phi %T [ none, %entry ]\n  ret void\n}\n";
    assert!(llvm_parse::parse(source).is_err());
}

#[test]
fn invalid_instruction_result_kinds_fail_before_allocating_or_changing_the_block() {
    let mut module = llvm_parse::parse("define void @f() {\nentry:\n  ret void\n}\n").unwrap();
    let block = module.functions().next().unwrap().1.blocks()[0];
    let ret = module.block(block).unwrap().instructions()[0];
    let before = stable(&module);
    let function_type = Type::Function {
        result: TypeRef::VOID,
        parameters: vec![],
        variadic: false,
    };
    for (opcode, count) in [
        (Opcode::Phi, 0),
        (Opcode::Select, 3),
        (Opcode::Freeze, 1),
        (Opcode::Load, 1),
        (Opcode::ExtractValue, 1),
        (Opcode::CallBr, 2),
    ] {
        for ty in [Type::Void, function_type.clone(), Type::Metadata] {
            let ty = module.intern(ty);
            assert_eq!(
                module.insert_instruction_before(
                    ret,
                    opcode,
                    Some((ty, Some("bad".into()))),
                    count
                ),
                Err(IrError::TypeMismatch)
            );
            assert_eq!(module.block(block).unwrap().instructions(), &[ret]);
            assert_eq!(stable(&module), before);
        }
    }
    for (opcode, count) in [(Opcode::Phi, 0), (Opcode::Select, 3)] {
        assert_eq!(
            module.append_instruction(
                block,
                opcode,
                Some((TypeRef::TOKEN, Some("bad".into()))),
                count
            ),
            Err(IrError::TypeMismatch)
        );
        assert_eq!(stable(&module), before);
    }
    // No failed insertion reserved this name or left unreachable instructions.
    let constant = module.add_integer_constant(Type::Integer(32), 3).unwrap();
    let freeze = module
        .insert_instruction_before(
            ret,
            Opcode::Freeze,
            Some((TypeRef::I32, Some("bad".into()))),
            1,
        )
        .unwrap();
    let slot = module.instruction(freeze).unwrap().operands()[0];
    module.set_operand(slot, constant).unwrap();
    assert!(stable(&module).contains("%bad = freeze i32 3"));
}

#[test]
fn result_kind_checks_follow_known_and_later_defined_aliases() {
    let types = [
        Type::Void,
        Type::Metadata,
        Type::Token,
        Type::Function {
            result: TypeRef::VOID,
            parameters: vec![],
            variadic: false,
        },
    ];
    for ty in types {
        let mut module = Module::new();
        let function = module.add_function("f");
        let block = module.append_block(function, Some("entry".into())).unwrap();
        // Forward references remain constructible until the type is defined.
        let later = module.intern(Type::Named("Later".into()));
        let phi = module
            .append_instruction(block, Opcode::Phi, Some((later, Some("p".into()))), 0)
            .unwrap();
        module
            .append_instruction(block, Opcode::Ret, None, 0)
            .unwrap();
        module
            .add_type_definition("Later", Some(ty.clone()))
            .unwrap();
        module.verify_links().unwrap();
        assert_eq!(module.instruction_form(phi), Err(IrError::TypeMismatch));
        assert_eq!(module.verify(), Err(IrError::TypeMismatch));
        assert_eq!(
            module.insert_instruction_before(
                phi,
                Opcode::Phi,
                Some((
                    module.types().lookup(&Type::Named("Later".into())).unwrap(),
                    Some("bad".into())
                )),
                0
            ),
            Err(IrError::TypeMismatch)
        );
    }
}

#[test]
fn aggregate_values_and_freeze_token_remain_supported() {
    let source = r#"
define { i32, ptr } @f(i1 %c, { i32, ptr } %a, { i32, ptr } %b) {
entry:
  %s = select i1 %c, { i32, ptr } %a, { i32, ptr } %b
  %f = freeze { i32, ptr } %s
  br label %exit
exit:
  %p = phi { i32, ptr } [ %f, %entry ]
  ret { i32, ptr } %p
}
define void @tokens() {
entry:
  %f = freeze token none
  ret void
}
"#;
    let module = llvm_parse::parse(source).unwrap();
    let text = stable(&module);
    assert!(text.contains("%f = freeze token none"));
    assert!(text.contains("%p = phi { i32, ptr } [ %f, %entry ]"));
}

#[test]
fn token_results_of_intrinsics_and_exception_pads_remain_legal() {
    let source = r#"
declare token @llvm.coro.id(i32, ptr, ptr, ptr)
define void @f() {
entry:
  %id = call token @llvm.coro.id(i32 0, ptr null, ptr null, ptr null)
  ret void
}
"#;
    stable(&llvm_parse::parse(source).unwrap());
    // Catchswitch/catchpad and cleanuppad token results have their own rules.
    stable(&llvm_parse::parse(include_str!("../fixtures/value_graph_funclets.ll")).unwrap());
}
