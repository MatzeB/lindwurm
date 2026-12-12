use llparse::llvm_ir::TypeRef;
use llparse::llvm_ir::TypeTable;
use llparse::llvm_ir::{
    Attribute, AttributeKind, Constant, DataLayout, FunctionId, InstructionId, MetadataNodeData,
    MetadataValue, Module, ModuleItem, Opcode, StructLayout, Type, ValueId, ValueKind,
};
use llparse::{llvm_parse, llvm_print};
use llvm_parse::parse_type;

fn function(module: &Module, name: &str) -> FunctionId {
    let ValueKind::Function(id) = module
        .value(module.named_global(name.as_bytes()).unwrap())
        .unwrap()
        .kind
    else {
        panic!("expected function")
    };
    id
}
fn instructions(module: &Module, f: FunctionId) -> Vec<InstructionId> {
    module
        .function(f)
        .unwrap()
        .blocks()
        .iter()
        .flat_map(|&b| module.block(b).unwrap().instructions())
        .copied()
        .collect()
}
fn initializer(module: &Module, name: &str) -> ValueId {
    let ValueKind::Global(id) = module
        .value(module.named_global(name.as_bytes()).unwrap())
        .unwrap()
        .kind
    else {
        panic!("expected global")
    };
    module
        .operand(module.global(id).unwrap().initializer.unwrap())
        .unwrap()
        .value
        .unwrap()
}
fn stable(module: &Module) -> String {
    module.verify().unwrap();
    let text = llvm_print::print_module(module).unwrap();
    assert_eq!(
        llvm_print::print_module(&llvm_parse::parse(&text).unwrap()).unwrap(),
        text
    );
    text
}
fn metadata_field(module: &Module, key: llparse::llvm_ir::DebugField) -> Vec<u8> {
    module
        .items()
        .iter()
        .find_map(|item| {
            let ModuleItem::Metadata(id) = item else {
                return None;
            };
            let Some(MetadataNodeData::Specialized { fields, .. }) =
                &module.metadata_node(*id).unwrap().data
            else {
                return None;
            };
            fields.iter().find_map(|(name, value)| match value {
                MetadataValue::String(bytes) | MetadataValue::FieldString(bytes)
                    if *name == Some(key) =>
                {
                    Some(bytes.clone())
                }
                _ => None,
            })
        })
        .unwrap()
        .into()
}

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
        let (again, _) = parse_type(ty.to_string()).unwrap();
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
    let module = llvm_parse::parse(source).unwrap();
    assert_eq!(module.source_filename(), Some(b"sample.c".as_slice()));
    let globals: Vec<_> = module.globals().map(|(_, g)| g).collect();
    assert_eq!(globals.len(), 2);
    assert!(!globals[0].constant);
    assert!(globals[1].constant);
    let functions: Vec<_> = module.functions().collect();
    assert_eq!(functions.len(), 2);
    assert!(functions[0].1.declaration);
    let (f, data) = functions[1];
    assert_eq!(data.arguments().len(), 3);
    assert_eq!(data.blocks().len(), 4);
    assert_eq!(instructions(&module, f).len(), 6);
    let blocks = data.blocks();
    assert_eq!(
        module.successors(blocks[0]).unwrap(),
        [blocks[1], blocks[2]]
    );
    assert_eq!(module.predecessors(blocks[3]).unwrap().len(), 2);
    let phi = module.block(blocks[3]).unwrap().instructions()[0];
    let result = module.instruction(phi).unwrap().result.unwrap();
    assert_eq!(module.value_uses(result).unwrap().len(), 1);
    stable(&module);
}

#[test]
fn named_type_in_parameter_attribute_is_not_a_parameter_name() {
    let source = "%struct.Entry = type { i64 }\ndefine void @f(ptr byval(%struct.Entry) align 8 %0, ptr byval(%struct.Entry) align 8 %1) {\nentry:\n  ret void\n}\n";
    let module = llvm_parse::parse(source).unwrap();
    let f = module.function(function(&module, "f")).unwrap();
    let args = f.arguments();
    assert_ne!(args[0], args[1]);
    let structure = Type::Identified(module.named_type_id("struct.Entry").unwrap());
    for (index, &argument) in args.iter().enumerate() {
        // Numeric assembly slots are derived by the printer, not stored names.
        assert_eq!(module.name(argument).unwrap(), None);
        assert_eq!(module.value(argument).unwrap().ty, TypeRef::PTR);
        assert!(
            f.argument_attributes(index)
                .unwrap()
                .iter()
                .any(|attribute| matches!(attribute,
            Attribute::Type {kind: AttributeKind::ByVal, ty} if *module.ty(*ty) == structure))
        );
    }
    stable(&module);
}

#[test]
fn malformed_constructs_report_lines() {
    // Only a '}' ends a function body, as in LLVM's parseFunctionBody.
    assert_eq!(
        llvm_parse::parse("define void @oops() {\n  ret void\n")
            .unwrap_err()
            .line,
        3
    );
    let err = llvm_parse::parse("%x = type [2 x unknown]\n").unwrap_err();
    assert_eq!(err.line, 1);
    let err = llvm_parse::parse("@x global i32 1\n").unwrap_err();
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
                element: TypeRef::I32,
            },
            12,
            16,
            16,
        ),
    ];
    for (ty, store, alloc, align) in cases {
        assert_eq!(
            default.store_size(TypeTable::fixed(), &ty).unwrap(),
            store,
            "{ty:?}"
        );
        assert_eq!(
            default.alloc_size(TypeTable::fixed(), &ty).unwrap(),
            alloc,
            "{ty:?}"
        );
        assert_eq!(
            default.abi_alignment(TypeTable::fixed(), &ty).unwrap(),
            align,
            "{ty:?}"
        );
    }
    let layout =
        llvm_parse::parse_data_layout("p:32:32-p3:128:64:128:32-i64:64-ve-v128:128").unwrap();
    assert_eq!(layout.pointer_size_bits(3).unwrap(), 128);
    assert_eq!(layout.index_size_bits(3).unwrap(), 32);
    assert_eq!(layout.pointer_size_bits(7).unwrap(), 32);
    let structure = Type::Struct {
        packed: false,
        fields: vec![TypeRef::I8, TypeRef::I64, TypeRef::I8],
    };
    assert_eq!(
        layout
            .struct_layout(TypeTable::fixed(), &structure)
            .unwrap(),
        StructLayout {
            size_bytes: 24,
            alignment: 8,
            field_offsets: vec![0, 8, 16]
        }
    );
    let module = llvm_parse::parse("%s = type { i8, i64 }\n").unwrap();
    let named = DataLayout::for_module(&module);
    assert_eq!(
        named
            .alloc_size(TypeTable::fixed(), &Type::Named("s".into()))
            .unwrap(),
        12
    );
    assert!(llvm_parse::parse_data_layout("i8:16").is_err());
    assert!(
        default
            .alloc_size(
                TypeTable::fixed(),
                &Type::Vector {
                    count: 4,
                    scalable: true,
                    element: TypeRef::I32
                }
            )
            .is_err()
    );
}

#[test]
fn typed_constants_and_aggregate_checks() {
    let module = llvm_parse::parse("@wide = global i128 170141183460469231731687303715884105727\n@array = global [2 x i8] [i8 1, i8 2]\n@x = global i32 42\n@y = global ptr null\n").unwrap();
    assert!(
        matches!(module.value(initializer(&module,"wide")).unwrap().constant(), Some(Constant::Integer(value)) if value.to_string().len()==39)
    );
    assert!(
        matches!(module.value(initializer(&module,"array")).unwrap().constant(), Some(Constant::Aggregate(elements)) if elements.len()==2)
    );
    assert!(matches!(
        module.value(initializer(&module, "x")).unwrap().constant(),
        Some(Constant::Integer(_))
    ));
    assert!(matches!(
        module.value(initializer(&module, "y")).unwrap().constant(),
        Some(Constant::Null)
    ));
    for source in [
        "@bad = global [2 x i8] [i8 1]",
        "@bad = global [2 x i8] [i32 1, i8 2]",
        "@bad = global i8 null",
    ] {
        assert!(llvm_parse::parse(source).is_err(), "{source}");
    }
    stable(&module);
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
    let module = llvm_parse::parse(source).unwrap();
    let ids = instructions(&module, function(&module, "work"));
    let types: Vec<_> = ids
        .iter()
        .take(7)
        .map(|&id| {
            module
                .value(module.instruction(id).unwrap().result.unwrap())
                .unwrap()
                .ty
        })
        .map(|ty| module.ty(ty).clone())
        .collect();
    assert_eq!(
        types,
        [
            Type::Pointer { address_space: 3 },
            Type::Integer(32),
            Type::Integer(64),
            Type::Pointer { address_space: 0 },
            Type::Integer(32),
            Type::Vector {
                count: 2,
                scalable: false,
                element: TypeRef::I1
            },
            Type::Pointer { address_space: 0 }
        ]
    );
    stable(&module);
}

#[test]
fn structural_verification_reports_bad_cfg() {
    let missing = "define void @bad() {\nentry:\n br label %missing\n}\n";
    assert!(llvm_parse::parse(missing).is_err());
    // LLVM assembly starts an implicit block after a terminator. Two textual
    // returns are valid in separate blocks; they are invalid in one native block.
    let implicit =
        llvm_parse::parse("define void @two() {\nentry:\n ret void\n ret void\n}\n").unwrap();
    assert_eq!(
        implicit
            .function(function(&implicit, "two"))
            .unwrap()
            .blocks()
            .len(),
        2
    );
    stable(&implicit);
    // Native construction also exposes an invalid CFG to the verifier.
    let mut module = Module::new();
    let f = module
        .add_function_signature("bad", Type::Void, false, false)
        .unwrap();
    let entry = module.append_block(f, Some("entry".into())).unwrap();
    module
        .append_instruction(entry, Opcode::Ret, None, 0)
        .unwrap();
    module
        .append_instruction(entry, Opcode::Ret, None, 0)
        .unwrap();
    assert!(module.verify().is_err());
}

#[test]
fn multiline_llvm_constructs_keep_their_structure() {
    let source = r#"%v = type <2 x i32>
@arr = global [2 x i32]
  [i32 1, i32 2]
declare<2 x i32> @vector_call()
declare void @may_throw()
declare i32 @personality(...)
define void @f(ptr %p) personality ptr @personality {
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
    let module = llvm_parse::parse(source).unwrap();
    assert!(matches!(
        module
            .value(initializer(&module, "arr"))
            .unwrap()
            .constant(),
        Some(Constant::Aggregate(_))
    ));
    assert_eq!(
        module
            .function(function(&module, "vector_call"))
            .unwrap()
            .return_type,
        module
            .types()
            .lookup(&Type::Vector {
                count: 2,
                scalable: false,
                element: TypeRef::I32
            })
            .unwrap()
    );
    let f = function(&module, "f");
    let blocks = module.function(f).unwrap().blocks();
    assert_eq!(
        module.successors(blocks[0]).unwrap(),
        [blocks[1], blocks[2]]
    );
    for &id in &module.block(blocks[0]).unwrap().instructions()[1..=2] {
        assert_eq!(
            module
                .value(module.instruction(id).unwrap().result.unwrap())
                .unwrap()
                .ty,
            TypeRef::I32
        );
    }
    stable(&module);
}

#[test]
fn multiline_inline_asm_keeps_spaces_inside_string() {
    let source = "define i32 @f(i1 %cond) {\nentry:\n  %x = call i32 asm sideeffect alignstack\n    \"push $$0\n         popf\n         mov $$13, $0\", \"=r,r,~{flags}\" (i1 %cond)\n  ret i32 %x\n}\n";
    let module = llvm_parse::parse(source).unwrap();
    let ids = instructions(&module, function(&module, "f"));
    assert_eq!(ids.len(), 2);
    let slot = module
        .instruction(ids[0])
        .unwrap()
        .call_operands()
        .unwrap()
        .callee;
    let value = module.operand(slot).unwrap().value.unwrap();
    let ValueKind::InlineAsm(id) = module.value(value).unwrap().kind else {
        panic!("expected assembly")
    };
    assert_eq!(
        module.inline_asm(id).unwrap().properties.assembly,
        b"push $$0\n         popf\n         mov $$13, $0"
    );
    stable(&module);
}

#[test]
fn inline_bodies_and_split_declarations() {
    let source = "declare { i32, ptr }\n  @pair(i32, ptr)\ndefine i32 @one() { ret i32 1 }\ndefine void @empty() { unreachable }\n";
    let module = llvm_parse::parse(source).unwrap();
    assert_eq!(module.functions().count(), 3);
    assert_eq!(
        module
            .function(function(&module, "pair"))
            .unwrap()
            .arguments()
            .len(),
        2
    );
    for (name, opcode) in [("one", Opcode::Ret), ("empty", Opcode::Unreachable)] {
        assert_eq!(
            module
                .instruction(instructions(&module, function(&module, name))[0])
                .unwrap()
                .opcode,
            opcode
        );
    }
    stable(&module);
}

#[test]
fn instruction_opcodes_are_typed_and_unknown_spellings_are_rejected() {
    use llparse::llvm_ir::Opcode;

    let source = "define void @f() {\nentry:\n  %p = getelementptr i8, ptr null, i64 1\n  %x = futureop i64 1\n  br label %exit\nexit:\n  ret void\n}\n";
    assert!(llvm_parse::parse(source).is_err());
    let source = source.replace("futureop i64 1", "add i64 1, 2");
    let module = llvm_parse::parse(&source).unwrap();
    let opcodes: Vec<_> = instructions(&module, function(&module, "f"))
        .iter()
        .map(|&id| module.instruction(id).unwrap().opcode)
        .collect();
    assert_eq!(
        opcodes,
        [Opcode::GetElementPtr, Opcode::Add, Opcode::Br, Opcode::Ret]
    );
    assert!(Opcode::Br.is_terminator());
    assert!(!Opcode::GetElementPtr.is_terminator());
    stable(&module);
}

#[test]
fn backslash_before_closing_quote_in_metadata() {
    let source = r#"!1 = !DIFile(filename: "test.cpp", directory: "C:\")
"#;
    let module = llvm_parse::parse(source).unwrap();
    assert_eq!(
        metadata_field(&module, llparse::llvm_ir::DebugField::Directory),
        b"C:\\"
    );
    stable(&module);
}

#[test]
fn multiline_metadata_string_preserves_indentation() {
    let source = "!0 = !DIFile(filename: \"x.c\", directory: \"\", source: \"void f() {\n  // keep spaces\n}\n\")\n";
    let module = llvm_parse::parse(source).unwrap();
    assert_eq!(
        metadata_field(&module, llparse::llvm_ir::DebugField::Source),
        b"void f() {\n  // keep spaces\n}\n"
    );
    stable(&module);
}

#[test]
fn template_value_aggregate_and_bare_generic_operands() {
    let text = "!example = !{!0, !1}\n\n!0 = !DITemplateValueParameter(name: \"member\", value: { i64, i64 } poison)\n!1 = !GenericDINode(tag: 3, operands: {!0, null})\n";
    let printed = stable(&llvm_parse::parse(text).unwrap());
    assert!(
        printed.contains(
            "!0 = !DITemplateValueParameter(name: \"member\", value: { i64, i64 } poison)"
        )
    );
    assert!(
        printed.contains("!1 = !GenericDINode(tag: 3, operands: {!0, null})"),
        "{printed}"
    );
}

#[test]
fn legacy_bmi_deposit_extract_names() {
    let text = include_str!("../../python/test/x86/arith/x86_bmi_legacy.ll");
    let printed = stable(&llvm_parse::parse(text).unwrap());
    let declarations: Vec<_> = printed
        .lines()
        .filter(|line| line.starts_with("declare") && line.contains("@llvm."))
        .collect();
    assert_eq!(
        declarations,
        [
            "declare i32 @llvm.pdep.i32(i32, i32)",
            "declare i32 @llvm.pext.i32(i32, i32)",
            "declare i64 @llvm.pext.i64(i64, i64)",
            "declare i64 @llvm.pdep.i64(i64, i64)",
        ]
    );
}
