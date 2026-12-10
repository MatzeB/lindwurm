use llparse::llvm_ir::{
    Attribute, AttributeKind, CallProperties, CallingConvention, InstructionId, IrError, Module,
    Opcode, TailCallKind, Type,
};
use llparse::{llvm_parse, llvm_print};

fn calls(module: &Module) -> Vec<InstructionId> {
    module
        .functions()
        .flat_map(|(_, f)| f.blocks())
        .flat_map(|&b| module.block(b).unwrap().instructions())
        .copied()
        .filter(|&i| module.instruction(i).unwrap().opcode.is_call_like())
        .collect()
}
fn stable(source: &str) -> (Module, String) {
    let module = llvm_parse::parse_module(source).unwrap();
    module.verify().unwrap();
    let text = llvm_print::print_module(&module).unwrap();
    assert_eq!(
        llvm_print::print_module(&llvm_parse::parse_module(&text).unwrap()).unwrap(),
        text
    );
    (module, text)
}
fn alignment(properties: &CallProperties, index: usize) -> Option<u64> {
    properties.argument_attributes[index]
        .iter()
        .find_map(|a| match a {
            Attribute::Integer {
                kind: AttributeKind::Alignment,
                value,
            } => Some(*value),
            _ => None,
        })
}

#[test]
fn old_alignment_moves_to_pointer_attributes_and_old_declarations_are_retired() {
    let source = include_str!("../fixtures/memory_intrinsic_upgrade.ll");
    let (module, text) = stable(source);
    assert_eq!(calls(&module).len(), 6);
    assert!(!text.contains(".old"));
    let decls: Vec<_> = module.functions().filter(|(_, f)| f.declaration).collect();
    assert_eq!(decls.len(), 3);
    for (id, f) in decls {
        assert_eq!(f.arguments().len(), 4);
        assert!(
            module
                .function_attributes(id)
                .unwrap()
                .contains(&&Attribute::Flag(AttributeKind::NoUnwind))
        );
        assert!(
            f.argument_attributes(3)
                .unwrap()
                .contains(&Attribute::Flag(AttributeKind::ImmArg))
        );
    }
    for (index, call) in calls(&module).into_iter().enumerate() {
        let data = module.instruction(call).unwrap();
        let props = data.call_properties().unwrap();
        assert_eq!(props.argument_types.len(), 4);
        assert_eq!(alignment(props, 0), if index < 3 { Some(4) } else { None });
        let callee = module.called_function(call).unwrap().unwrap();
        if module
            .name_str(module.function(callee).unwrap().value)
            .unwrap()
            .unwrap()
            .starts_with("llvm.memset")
        {
            assert_eq!(alignment(props, 1), None);
        } else {
            assert_eq!(alignment(props, 1), if index < 3 { Some(4) } else { None });
        }
    }
}

#[test]
fn a_typed_pointer_name_can_reuse_a_modern_overload_and_keep_metadata_and_bundles() {
    let source = "declare void @llvm.memcpy.p0i8.p1i8.i64(i8*, i8 addrspace(1)*, i64, i32, i1)\ndeclare void @llvm.memcpy.p0.p1.i64(ptr, ptr addrspace(1), i64, i1)\ndefine void @f(ptr %p, ptr addrspace(1) %q) {\nentry:\n call void @llvm.memcpy.p0i8.p1i8.i64(ptr nonnull align 16 %p, ptr addrspace(1) readonly align 8 %q, i64 zeroext 7, i32 signext 4, i1 immarg false) nounwind [\"deopt\"(i64 9)], !annotation !0\n ret void\n}\n!0 = !{ptr @llvm.memcpy.p0i8.p1i8.i64}\n";
    let (module, text) = stable(source);
    assert_eq!(module.functions().filter(|(_, f)| f.declaration).count(), 1);
    assert!(module.named_global(b"llvm.memcpy.p0i8.p1i8.i64").is_none());
    let call = module.instruction(calls(&module)[0]).unwrap();
    let props = call.call_properties().unwrap();
    assert_eq!(
        props.argument_attributes[2],
        [Attribute::Flag(AttributeKind::ZExt)]
    );
    assert_eq!(
        props.argument_attributes[3],
        [Attribute::Flag(AttributeKind::ImmArg)]
    );
    assert_eq!(alignment(props, 0), Some(4));
    assert_eq!(alignment(props, 1), Some(4));
    assert_eq!(call.bundle_inputs(0).unwrap().len(), 1);
    assert_eq!(call.metadata().len(), 1);
    assert!(text.contains("!0 = !{null}"));
    assert!(text.contains("nonnull align 4"));
    assert!(text.contains("readonly align 4"));
}

#[test]
fn zero_removes_prior_pointer_alignments_and_signed_i32_encodes_large_unsigned_alignment() {
    for (align_type, value, expected) in [
        ("i32", "0", None),
        ("i32", "-2147483648", Some(1 << 31)),
        ("i64", "8", Some(8)),
        ("i1", "true", Some(1)),
    ] {
        let source = format!(
            "declare void @llvm.memmove.p0.p0.i32(ptr, ptr, i32, i32, i1)\ndefine void @f(ptr %p) {{\nentry:\n call void @llvm.memmove.p0.p0.i32(ptr align 16 %p, ptr align 8 %p, i32 4, {align_type} {value}, i1 false)\n ret void\n}}\n"
        );
        let (module, _) = stable(&source);
        let props = module
            .instruction(calls(&module)[0])
            .unwrap()
            .call_properties()
            .unwrap();
        assert_eq!(alignment(props, 0), expected);
        assert_eq!(alignment(props, 1), expected);
    }
}

#[test]
fn invalid_alignment_and_non_immediate_volatility_do_not_escape_verified_parsing() {
    for alignment in [
        "i32 3",
        "i32 -1",
        "i64 -2147483648",
        "i128 18446744073709551616",
        "i32 %a",
        "i32 undef",
        "i32 poison",
    ] {
        let source = format!(
            "declare void @llvm.memset.p0.i64(ptr, i8, i64, i32, i1)\ndefine void @f(ptr %p, i32 %a) {{\nentry:\n call void @llvm.memset.p0.i64(ptr %p, i8 0, i64 7, {alignment}, i1 false)\n ret void\n}}\n"
        );
        assert!(llvm_parse::parse_module(&source).is_err(), "{alignment}");
    }
    let source = "declare void @llvm.memset.p0.i64(ptr, i8, i64, i32, i1)\ndefine void @f(ptr %p, i1 %volatile) {\nentry:\n call void @llvm.memset.p0.i64(ptr %p, i8 0, i64 7, i32 1, i1 %volatile)\n ret void\n}\n";
    assert!(llvm_parse::parse_module(source).is_err());
}

#[test]
fn canonical_modern_memory_declarations_receive_schema_attributes_without_being_replaced() {
    let source = "declare void @llvm.memset.p2.i128(ptr addrspace(2), i8, i128, i1)\ndefine void @f(ptr addrspace(2) %p) {\nentry:\n call void @llvm.memset.p2.i128(ptr addrspace(2) %p, i8 0, i128 7, i1 immarg false)\n ret void\n}\n";
    let (module, text) = stable(source);
    let (id, data) = module.functions().find(|(_, f)| f.declaration).unwrap();
    let call = calls(&module)[0];
    assert_eq!(module.called_function(call).unwrap(), Some(id));
    assert!(module.value(data.value).unwrap().uses().len() == 1);
    assert!(text.contains("memory(argmem: write)"));
    let bad = source
        .replace("i1 immarg false", "i1 %v")
        .replace("%p) {", "%p, i1 %v) {");
    assert!(llvm_parse::parse_module(&bad).is_err());
    assert!(llvm_parse::parse_module_unverified(&bad).is_ok());
}

#[test]
fn invoke_edges_and_instruction_identity_survive_native_compatibility_edits() {
    let source = "declare void @llvm.memset.p0.i64(ptr, i8, i64, i32, i1)\ndeclare i32 @personality(...)\ndefine void @f(ptr %p) personality ptr @personality {\nentry:\n invoke void @llvm.memset.p0.i64(ptr %p, i8 0, i64 3, i32 2, i1 false) to label %normal unwind label %unwind\nnormal:\n ret void\nunwind:\n %lp = landingpad {ptr, i32} cleanup\n resume {ptr, i32} %lp\n}\n";
    let module = llvm_parse::parse_module_unverified(source).unwrap();
    // Upgrade retains CFG shape; LLVM still forbids invoking memory intrinsics.
    assert_eq!(module.verify(), Err(IrError::InvalidIntrinsicUse));
    assert!(llvm_parse::parse_module(source).is_err());
    let call = module.instruction(calls(&module)[0]).unwrap();
    assert_eq!(call.opcode, Opcode::Invoke);
    assert_eq!(call.call_destinations().unwrap().len(), 2);
    assert_eq!(module.successors(call.parent).unwrap().len(), 2);
}

#[test]
fn old_prototypes_are_canonicalized_and_new_call_defaults_match_llvm_upgrade() {
    let source = "declare void @llvm.memset.p0.i32(ptr, i8, i32, i32, i1)\ndefine void @f(ptr %p) {\nentry:\n tail call fastcc void (ptr, i8, i32, i32, i1) @llvm.memset.p0.i32(ptr %p, i8 0, i32 4, i32 add (i32 2, i32 2), i1 false)\n ret void\n}\n";
    for parse in [
        llvm_parse::parse_module,
        llvm_parse::parse_module_unverified,
    ] {
        let module = parse(source).unwrap();
        let props = module
            .instruction(calls(&module)[0])
            .unwrap()
            .call_properties()
            .unwrap();
        assert_eq!(props.calling_convention, CallingConvention::C);
        assert_eq!(props.tail_kind, TailCallKind::None);
        assert_eq!(alignment(props, 0), Some(4));
        assert!(
            matches!(props.function_type.map(|t| module.ty(t)), Some(Type::Function { parameters, variadic: false, .. }) if parameters.len() == 4)
        );
        module.verify().unwrap();
    }
}

#[test]
fn program_address_space_follows_the_module_and_old_declaration_metadata_is_cleared() {
    let source = "target datalayout = \"P5\"\ndeclare void @llvm.memset.oldname(ptr, i8, i64, i32, i1) addrspace(3)\ndefine void @f(ptr %p) {\nentry:\n call addrspace(3) void @llvm.memset.oldname(ptr %p, i8 0, i64 3, i32 4, i1 false)\n ret void\n}\n!0 = !{ptr addrspace(3) @llvm.memset.oldname}\n";
    let (module, text) = stable(source);
    let f = module.called_function(calls(&module)[0]).unwrap().unwrap();
    assert_eq!(module.function(f).unwrap().properties().address_space, 5);
    assert!(text.contains("!0 = !{null}"));
    assert_eq!(
        module
            .instruction(calls(&module)[0])
            .unwrap()
            .call_properties()
            .unwrap()
            .address_space,
        5
    );
}

#[test]
fn unrelated_memory_intrinsics_and_symbols_are_not_reclassified() {
    let source = "declare void @llvm.memcpy.inline.p0.p0.i64(ptr, ptr, i64, i1)\ndeclare void @llvm.memcpy.element.unordered.atomic.p0.p0.i64(ptr, ptr, i64, i32)\n@llvm.memset.p0.i64 = global i32 0\n";
    let (module, _) = stable(source);
    for (_, f) in module.functions() {
        assert!(!f.attributes().is_empty());
        // These remain distinct modern intrinsics. Their generated attributes
        // apply independently of the legacy upgrade.
        assert_eq!(f.arguments().len(), 4);
        assert_eq!(
            f.argument_attributes(3).unwrap(),
            &[Attribute::Flag(AttributeKind::ImmArg)]
        );
    }
}

#[test]
fn metadata_value_wrappers_keep_identity_and_use_an_empty_node_after_symbol_deletion() {
    let source = "declare void @llvm.memset.p0.i64(ptr, i8, i64, i32, i1)\ndeclare void @llvm.dbg.value(metadata, metadata, metadata)\ndefine void @f(ptr %p) {\nentry:\n call void @llvm.memset.p0.i64(ptr %p, i8 0, i64 7, i32 4, i1 false)\n call void @llvm.dbg.value(metadata ptr @llvm.memset.p0.i64, metadata !0, metadata !DIExpression())\n ret void\n}\n!0 = !{!\"variable\"}\n";
    let (module, text) = stable(source);
    let debug = module.instruction(calls(&module)[1]).unwrap();
    let slot = debug.call_operands().unwrap().arguments[0];
    let value = module.operand(slot).unwrap().value.unwrap();
    let llparse::llvm_ir::ValueKind::MetadataAsValue(wrapper) = module.value(value).unwrap().kind
    else {
        panic!()
    };
    let llparse::llvm_ir::MetadataAsValueData::Node(node) =
        module.metadata_as_value(wrapper).unwrap().data()
    else {
        panic!()
    };
    assert!(
        matches!(&module.metadata_node(*node).unwrap().data, Some(llparse::llvm_ir::MetadataNodeData::Tuple { operands, .. }) if operands.is_empty())
    );
    assert!(text.contains("@llvm.dbg.value(metadata !{},"));
}
