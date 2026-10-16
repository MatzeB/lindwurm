use llparse::llvm_ir::syntax::{Constant, GlobalKind, verify_module};
use llparse::llvm_ir::{DataLayout, StructLayout, Type, parse_type};
use llparse::{llvm_parse, llvm_print};

#[test]
fn recursive_types_and_spelling() {
    let cases = [
        "i128",
        "b8",
        "ptr addrspace(3)",
        "[2 x <vscale x 4 x i16>]",
        "<{ i8, i32 }>",
        "%node",
        "i32 (ptr, i64, ...)",
        "target(\"spirv.Image\", i32, 1, 2)",
        "i8 addrspace(1)*",
        "x86_mmx",
    ];
    for case in cases {
        let (ty, consumed) = parse_type(case).unwrap();
        assert_eq!(consumed, case.len(), "{case}");
        let (again, _) = parse_type(&ty.to_string()).unwrap();
        assert_eq!(again, ty, "{case}");
    }
    assert!(parse_type("i0").is_err());
    assert!(parse_type("bogus").is_err());
}

#[test]
fn module_model_and_roundtrip() {
    let source = r#"; ModuleID = 'sample'
source_filename = "sample.c"
target datalayout = "e-p:32:32"
%pair = type { i32, ptr }
@count = internal global i32 7, align 4
@message = private constant [3 x i8] c"hi\00"
declare i32 @puts(ptr)
define i32 @choose(i1 %cond, i32 %a, i32 %b) {
entry:
  br i1 %cond, label %yes, label %no
yes:
  br label %done
no:
  br label %done
done:
  %x = phi i32 [ %a, %yes ], [ %b, %no ]
  %y = add nsw i32 %x, 1
  ret i32 %y
}

!llvm.module.flags = !{!0}
!0 = !{i32 1, !"PIC Level", i32 2}
"#;
    let module = llvm_parse::syntax::parse(source).unwrap();
    verify_module(&module).unwrap();
    assert_eq!(module.module_id.as_deref(), Some("'sample'"));
    assert_eq!(module.source_filename.as_deref(), Some("sample.c"));
    assert_eq!(module.globals().count(), 2);
    assert_eq!(module.globals().next().unwrap().kind, GlobalKind::Variable);
    let functions: Vec<_> = module.functions().collect();
    assert_eq!(functions.len(), 2);
    assert!(functions[0].declaration);
    assert_eq!(functions[1].parameters.len(), 3);
    assert_eq!(functions[1].blocks.len(), 4);
    assert_eq!(functions[1].instructions().count(), 6);
    assert_eq!(
        functions[1].block("entry").unwrap().successors(),
        &["yes", "no"]
    );
    assert_eq!(functions[1].predecessors("done").len(), 2);
    assert_eq!(functions[1].uses_of("x").len(), 1);
    let printed = llvm_print::syntax::print_module(&module);
    assert_eq!(llvm_parse::syntax::parse(&printed).unwrap(), module);
}

#[test]
fn named_type_in_parameter_attribute_is_not_a_parameter_name() {
    let source = "%struct.Entry = type { i64 }\ndefine void @f(ptr byval(%struct.Entry) align 8 %0, ptr byval(%struct.Entry) align 8 %1) {\nentry:\n  ret void\n}\n";
    let module = llvm_parse::syntax::parse(source).unwrap();
    verify_module(&module).unwrap();
    let function = module.function("f").unwrap();
    assert_eq!(function.parameters[0].name.as_deref(), Some("0"));
    assert_eq!(function.parameters[1].name.as_deref(), Some("1"));
}

#[test]
fn malformed_constructs_report_lines() {
    let err = llvm_parse::syntax::parse("define void @oops() {\n  ret void\n").unwrap_err();
    assert_eq!(err.line, 1);
    assert!(err.message.contains("unterminated"));
    let err = llvm_parse::syntax::parse("%x = type [2 x unknown]\n").unwrap_err();
    assert_eq!(err.line, 1);
    let err = llvm_parse::syntax::parse("@x global i32 1\n").unwrap_err();
    assert_eq!(err.line, 1);
}

#[test]
fn data_layout_matches_python_reference_cases() {
    let default = DataLayout::default();
    let cases = [
        (Type::Integer(1), 1, 1, 1),
        (Type::Integer(24), 3, 4, 4),
        (Type::Integer(65), 9, 12, 4),
        (Type::Pointer { address_space: 0 }, 8, 8, 8),
        (Type::X86Fp80, 10, 16, 16),
        (
            Type::Vector {
                count: 3,
                scalable: false,
                element: Box::new(Type::Integer(32)),
            },
            12,
            16,
            16,
        ),
    ];
    for (ty, store, alloc, align) in cases {
        assert_eq!(default.store_size(&ty).unwrap(), store, "{ty}");
        assert_eq!(default.alloc_size(&ty).unwrap(), alloc, "{ty}");
        assert_eq!(default.abi_alignment(&ty).unwrap(), align, "{ty}");
    }
    let layout = DataLayout::new("p:32:32-p3:128:64:128:32-i64:64-ve-v128:128").unwrap();
    assert_eq!(layout.pointer_size_bits(3).unwrap(), 128);
    assert_eq!(layout.index_size_bits(3).unwrap(), 32);
    assert_eq!(layout.pointer_size_bits(7).unwrap(), 32);
    let structure = Type::Struct {
        packed: false,
        fields: vec![Type::Integer(8), Type::Integer(64), Type::Integer(8)],
    };
    assert_eq!(
        layout.struct_layout(&structure).unwrap(),
        StructLayout {
            size_bytes: 24,
            alignment: 8,
            field_offsets: vec![0, 8, 16]
        }
    );
    let module = llvm_parse::syntax::parse("%s = type { i8, i64 }\n").unwrap();
    let named = DataLayout::for_syntax_module(&module).unwrap();
    assert_eq!(named.alloc_size(&Type::Named("s".into())).unwrap(), 12);
    assert!(DataLayout::new("i8:16").is_err());
    assert!(
        default
            .alloc_size(&Type::Vector {
                count: 4,
                scalable: true,
                element: Box::new(Type::Integer(32))
            })
            .is_err()
    );
}

#[test]
fn typed_constants_and_aggregate_checks() {
    let wide = llvm_parse::syntax::parse_constant(
        &Type::Integer(128),
        "170141183460469231731687303715884105727",
    )
    .unwrap();
    assert!(matches!(wide, Constant::Integer { value, .. } if value.len() == 39));
    let ty = Type::Array {
        count: 2,
        element: Box::new(Type::Integer(8)),
    };
    let array = llvm_parse::syntax::parse_constant(&ty, "[i8 1, i8 2]").unwrap();
    assert!(matches!(array, Constant::Aggregate { elements, .. } if elements.len() == 2));
    assert!(llvm_parse::syntax::parse_constant(&ty, "[i8 1]").is_err());
    assert!(llvm_parse::syntax::parse_constant(&ty, "[i32 1, i8 2]").is_err());
    assert!(llvm_parse::syntax::parse_constant(&Type::Integer(8), "null").is_err());
    let module = llvm_parse::syntax::parse("@x = global i32 42\n@y = global ptr null\n").unwrap();
    assert!(matches!(
        module.globals().next().unwrap().initializer,
        Some(Constant::Integer { .. })
    ));
}

#[test]
fn instruction_result_types() {
    let source = r#"define ptr @work(ptr %p, i32 %n, <2 x i32> %v) {
entry:
  %slot = alloca i32, addrspace(3)
  %x = load i32, ptr %p
  %wide = zext i32 %x to i64
  %next = getelementptr i32, ptr %p, i32 %n
  %first = extractelement <2 x i32> %v, i32 0
  %cmp = icmp eq <2 x i32> %v, %v
  %pick = select i1 true, ptr %next, ptr %p
  ret ptr %pick
}"#;
    let module = llvm_parse::syntax::parse(source).unwrap();
    let instructions: Vec<_> = module.functions().next().unwrap().instructions().collect();
    assert_eq!(
        instructions[0].result_type,
        Some(Type::Pointer { address_space: 3 })
    );
    assert_eq!(instructions[1].result_type, Some(Type::Integer(32)));
    assert_eq!(instructions[2].result_type, Some(Type::Integer(64)));
    assert_eq!(
        instructions[3].result_type,
        Some(Type::Pointer { address_space: 0 })
    );
    assert_eq!(instructions[4].result_type, Some(Type::Integer(32)));
    assert_eq!(
        instructions[5].result_type,
        Some(Type::Vector {
            count: 2,
            scalable: false,
            element: Box::new(Type::Integer(1))
        })
    );
    assert_eq!(
        instructions[6].result_type,
        Some(Type::Pointer { address_space: 0 })
    );
}

#[test]
fn structural_verification_reports_bad_cfg() {
    let source = "define void @bad() {\nentry:\n  br label %missing\n}\n";
    let module = llvm_parse::syntax::parse(source).unwrap();
    let error = verify_module(&module).unwrap_err();
    assert!(error.to_string().contains("unknown successor %missing"));
    let source = "define void @bad() {\nentry:\n  ret void\n  ret void\n}\n";
    let module = llvm_parse::syntax::parse(source).unwrap();
    assert!(
        verify_module(&module)
            .unwrap_err()
            .to_string()
            .contains("terminator is not last")
    );
}

#[test]
fn multiline_llvm_constructs_keep_their_structure() {
    let source = r#"%v = type <2 x i32>
@arr = global [2 x i32]
  [i32 1, i32 2]
declare<2 x i32> @vector_call()
declare void @may_throw()
define void @f(ptr %p) {
entry:
  %v0 = load %v, ptr %p
  %e = extractelement %v %v0, i32 0
  %s = select i1 true,
    i32 %e, i32 0
  invoke void @may_throw()
    to label %done unwind label %cleanup
done:
  ret void
cleanup:
  %lp = landingpad { ptr, i32 }
    cleanup
  resume { ptr, i32 } %lp
}"#;
    let module = llvm_parse::syntax::parse(source).unwrap();
    verify_module(&module).unwrap();
    assert!(
        module
            .global("arr")
            .unwrap()
            .initializer
            .as_ref()
            .is_some_and(|value| matches!(value, Constant::Aggregate { .. }))
    );
    assert_eq!(
        module.function("vector_call").unwrap().return_type,
        Type::Vector {
            count: 2,
            scalable: false,
            element: Box::new(Type::Integer(32))
        }
    );
    let function = module.function("f").unwrap();
    assert_eq!(
        function.block("entry").unwrap().successors(),
        &["done", "cleanup"]
    );
    assert_eq!(
        function.block("entry").unwrap().instructions[1].result_type,
        Some(Type::Integer(32))
    );
    assert_eq!(
        function.block("entry").unwrap().instructions[2].result_type,
        Some(Type::Integer(32))
    );
    assert_eq!(
        llvm_parse::syntax::parse(&llvm_print::syntax::print_module(&module)).unwrap(),
        module
    );
}

#[test]
fn multiline_inline_asm_keeps_spaces_inside_string() {
    let source = "define i32 @f(i1 %cond) {\nentry:\n  %x = call i32 asm sideeffect alignstack\n    \"push $$0\n         popf\n         mov $$13, $0\", \"=r,r,~{flags}\" (i1 %cond)\n  ret i32 %x\n}\n";
    let module = llvm_parse::syntax::parse(source).unwrap();
    let function = module.function("f").unwrap();
    assert_eq!(function.instructions().count(), 2);
    let printed = llvm_print::syntax::print_module(&module);
    assert!(printed.contains("push $$0\n         popf\n         mov $$13, $0"));
    assert_eq!(llvm_parse::syntax::parse(&printed).unwrap(), module);
}

#[test]
fn inline_bodies_and_split_declarations() {
    let source = "declare { i32, ptr }\n  @pair(i32, ptr)\ndefine i32 @one() { ret i32 1 }\ndefine void @empty() { unreachable }\n";
    let module = llvm_parse::syntax::parse(source).unwrap();
    assert_eq!(module.functions().count(), 3);
    assert_eq!(module.function("pair").unwrap().parameters.len(), 2);
    assert_eq!(
        module
            .function("one")
            .unwrap()
            .instructions()
            .next()
            .unwrap()
            .opcode,
        llparse::llvm_ir::Opcode::Ret
    );
    assert_eq!(
        module
            .function("empty")
            .unwrap()
            .instructions()
            .next()
            .unwrap()
            .opcode,
        llparse::llvm_ir::Opcode::Unreachable
    );
    assert_eq!(
        llvm_parse::syntax::parse(&llvm_print::syntax::print_module(&module)).unwrap(),
        module
    );
}

#[test]
fn instruction_opcodes_are_typed_and_unknown_spellings_roundtrip() {
    use llparse::llvm_ir::Opcode;

    let source = "define void @f() {\nentry:\n  %p = getelementptr i8, ptr null, i64 1\n  %x = futureop i64 1\n  br label %exit\nexit:\n  ret void\n}\n";
    let module = llvm_parse::syntax::parse(source).unwrap();
    let opcodes: Vec<_> = module
        .function("f")
        .unwrap()
        .instructions()
        .map(|instruction| instruction.opcode.clone())
        .collect();
    assert_eq!(
        opcodes,
        [
            Opcode::GetElementPtr,
            Opcode::Unknown("futureop".into()),
            Opcode::Br,
            Opcode::Ret,
        ]
    );
    assert!(Opcode::Br.is_terminator());
    assert!(!Opcode::GetElementPtr.is_terminator());
    assert_eq!(
        llvm_parse::syntax::parse(&llvm_print::syntax::print_module(&module)).unwrap(),
        module
    );
}

#[test]
fn backslash_before_closing_quote_in_metadata() {
    let source = r#"!1 = !DIFile(filename: "test.cpp", directory: "C:\")
"#;
    let module = llvm_parse::syntax::parse(source).unwrap();
    assert_eq!(
        llvm_parse::syntax::parse(&llvm_print::syntax::print_module(&module)).unwrap(),
        module
    );
}

#[test]
fn multiline_metadata_string_preserves_indentation() {
    let source = "!0 = !DIFile(filename: \"x.c\", source: \"void f() {\n  // keep spaces\n}\n\")\n";
    let module = llvm_parse::syntax::parse(source).unwrap();
    let printed = llvm_print::syntax::print_module(&module);
    assert!(printed.contains("\n  // keep spaces\n"));
    assert_eq!(llvm_parse::syntax::parse(&printed).unwrap(), module);
}
