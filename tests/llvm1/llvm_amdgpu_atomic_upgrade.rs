use llparse::llvm_ir::{
    AtomicOrdering as Order, AtomicRmwOperation as Rmw, AtomicRmwProperties, Constant, Module,
    Opcode, Type,
};
use llparse::{llvm_parse, llvm_print};

fn atoms(module: &Module) -> Vec<AtomicRmwProperties> {
    module
        .functions()
        .flat_map(|(_, f)| f.blocks())
        .flat_map(|&b| module.block(b).unwrap().instructions())
        .filter_map(|&id| module.instruction(id).unwrap().atomic_rmw_properties())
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

#[test]
fn old_calls_become_linked_wrapping_rmw_operations_across_widths_and_spaces() {
    let source = include_str!("../fixtures/amdgpu_atomic_upgrade.ll");
    let (mut module, text) = stable(source);
    let properties = atoms(&module);
    assert_eq!(properties.len(), 4);
    assert_eq!(
        properties.iter().map(|p| p.operation).collect::<Vec<_>>(),
        [Rmw::UIncWrap, Rmw::UIncWrap, Rmw::UDecWrap, Rmw::UDecWrap]
    );
    assert_eq!(
        properties.iter().map(|p| p.alignment).collect::<Vec<_>>(),
        [Some(4), Some(4), Some(8), Some(8)]
    );
    for p in properties {
        assert_eq!(
            module.sync_scope(p.atomic.sync_scope.unwrap()).unwrap(),
            b"agent"
        );
    }
    assert_eq!(module.functions().count(), 2);
    assert!(!text.contains("llvm.amdgcn.atomic"));
    assert!(text.contains("%first = atomicrmw uinc_wrap ptr %p"));
    assert!(text.contains("%second = atomicrmw volatile udec_wrap ptr addrspace(3) %q"));
    assert_eq!(
        llparse::llvm_transform::eliminate_dead_code_in_module(&mut module),
        Ok(0)
    );
    assert_eq!(atoms(&module).len(), 4);
}

#[test]
fn ordering_codes_follow_llvm_and_reserved_dynamic_and_poison_inputs_use_seq_cst() {
    for (ty, code, expected) in [
        ("i32", "0", Order::SeqCst),
        ("i32", "1", Order::SeqCst),
        ("i32", "2", Order::Monotonic),
        ("i32", "3", Order::SeqCst),
        ("i32", "4", Order::Acquire),
        ("i32", "5", Order::Release),
        ("i32", "6", Order::AcqRel),
        ("i32", "7", Order::SeqCst),
        ("i32", "8", Order::SeqCst),
        ("i32", "-1", Order::SeqCst),
        ("i32", "%order", Order::SeqCst),
        ("i32", "undef", Order::SeqCst),
        ("i32", "poison", Order::SeqCst),
        ("i3", "-2", Order::AcqRel),
        ("i128", "18446744073709551616", Order::SeqCst),
        ("i128", "2", Order::Monotonic),
        ("i32", "add (i32 2, i32 2)", Order::Acquire),
    ] {
        let source = format!(
            "declare i32 @llvm.amdgcn.atomic.inc.i32.p0(ptr, i32, i32 immarg, i32 immarg, i1 immarg)\ndefine i32 @f(ptr %p, i32 %order) {{\nentry:\n %r = call i32 @llvm.amdgcn.atomic.inc.i32.p0(ptr %p, i32 10, {ty} {code}, i32 %order, i1 false)\n ret i32 %r\n}}\n"
        );
        let (module, _) = stable(&source);
        let property = atoms(&module)[0];
        assert_eq!(property.atomic.ordering, expected, "{ty} {code}");
        assert!(!property.volatile);
        assert_eq!(
            module
                .sync_scope(property.atomic.sync_scope.unwrap())
                .unwrap(),
            b"agent"
        );
    }
}

#[test]
fn volatility_is_false_only_for_an_integer_zero_literal() {
    for (ty, value, expected) in [
        ("i1", "false", false),
        ("i1", "true", true),
        ("i1", "%v", true),
        ("i1", "undef", true),
        ("i1", "poison", true),
        ("i32", "0", false),
        ("i32", "-1", true),
        ("double", "0.0", true),
    ] {
        let source = format!(
            "declare i32 @llvm.amdgcn.atomic.dec.i32.p0(ptr, i32, i32 immarg, i32 immarg, i1 immarg)\ndefine i32 @f(ptr %p, i1 %v) {{\nentry:\n %r = call i32 @llvm.amdgcn.atomic.dec.i32.p0(ptr %p, i32 10, i32 2, i32 123, {ty} {value})\n ret i32 %r\n}}\n"
        );
        let (module, _) = stable(&source);
        assert_eq!(atoms(&module)[0].volatile, expected, "{ty} {value}");
    }
}

#[test]
fn default_alignment_is_store_size_rather_than_the_abi_override() {
    let source = "target datalayout = \"e-i32:128-i64:128\"\ndeclare i32 @llvm.amdgcn.atomic.inc.i32.p0(ptr, i32, i32, i32, i1)\ndeclare i64 @llvm.amdgcn.atomic.dec.i64.p0(ptr, i64, i32, i32, i1)\ndefine void @f(ptr %p) {\nentry:\n %a = call i32 @llvm.amdgcn.atomic.inc.i32.p0(ptr %p, i32 10, i32 2, i32 0, i1 false)\n %b = call i64 @llvm.amdgcn.atomic.dec.i64.p0(ptr %p, i64 10, i32 2, i32 0, i1 false)\n ret void\n}\n";
    let (module, _) = stable(source);
    assert_eq!(
        atoms(&module)
            .iter()
            .map(|a| a.alignment)
            .collect::<Vec<_>>(),
        [Some(4), Some(8)]
    );
}

#[test]
fn metadata_symbol_references_are_repaired_and_result_users_keep_the_rmw_definition() {
    let source = "declare i32 @llvm.amdgcn.atomic.inc.i32.p0(ptr, i32, i32, i32, i1)\ndefine i32 @f(ptr %p) {\nentry:\n %r = call i32 @llvm.amdgcn.atomic.inc.i32.p0(ptr %p, i32 10, i32 2, i32 0, i1 false), !annotation !0, !range !1\n %sum = add i32 %r, %r\n ret i32 %sum\n}\n!0 = !{!\"keep\"}\n!1 = !{i32 0, i32 32}\n!2 = !{ptr @llvm.amdgcn.atomic.inc.i32.p0}\n";
    let (module, text) = stable(source);
    let f = module.functions().next().unwrap().1;
    let block = module.block(f.blocks()[0]).unwrap();
    let rmw = module.instruction(block.instructions()[0]).unwrap();
    let result = rmw.result.unwrap();
    assert_eq!(module.uses(result).unwrap().len(), 2);
    let sum = module.instruction(block.instructions()[1]).unwrap();
    assert!(
        sum.operands()
            .iter()
            .all(|&slot| module.operand(slot).unwrap().value == Some(result))
    );
    assert_eq!(rmw.metadata().len(), 1);
    assert_eq!(
        module.metadata_kinds.name(rmw.metadata()[0].kind),
        b"annotation"
    );
    assert!(text.contains("!2 = !{null}"));
}

#[test]
fn no_op_constant_pointer_casts_are_constructor_identities_for_direct_callee_discovery() {
    let source = "declare i32 @llvm.amdgcn.atomic.inc.i32.p0(ptr, i32, i32, i32, i1)\ndefine i32 @f(ptr %p) {\nentry:\n %r = call i32 bitcast (ptr @llvm.amdgcn.atomic.inc.i32.p0 to ptr)(ptr %p, i32 10, i32 2, i32 0, i1 false)\n ret i32 %r\n}\n";
    let (module, _) = stable(source);
    assert_eq!(atoms(&module).len(), 1);
    let mut module = Module::new();
    let f = module
        .add_function_signature("decl", Type::Void, false, true)
        .unwrap();
    let value = module.function(f).unwrap().value;
    let cast = module
        .add_cast_constant(Type::Pointer { address_space: 0 }, Opcode::BitCast, value)
        .unwrap();
    let uses = module.uses(value).unwrap().to_vec();
    assert_eq!(module.materialize_scalar_constant(cast), Ok(value));
    assert_eq!(module.uses(value).unwrap(), uses);
    assert!(matches!(
        module.value(cast).unwrap().constant(),
        Some(Constant::Cast { .. })
    ));
}

#[test]
fn malformed_legacy_call_shapes_are_rejected_instead_of_erasing_control_flow_or_values() {
    for body in [
        "%r = call i32 @llvm.amdgcn.atomic.inc.i32.p0(ptr %p, i32 10, i32 2, i32 0)",
        "%r = call i32 @llvm.amdgcn.atomic.inc.i32.p0(ptr %p, i32 10, i32 2, i32 0, i1 false) [\"deopt\"(i32 0)]",
        "%r = call i64 @llvm.amdgcn.atomic.inc.i32.p0(ptr %p, i32 10, i32 2, i32 0, i1 false)",
    ] {
        let source = format!(
            "declare i32 @llvm.amdgcn.atomic.inc.i32.p0(ptr, i32, i32, i32, i1)\ndefine void @f(ptr %p) {{\nentry:\n {body}\n ret void\n}}\n"
        );
        assert!(llvm_parse::parse_module(&source).is_err(), "{body}");
    }
    let source = "declare i32 @llvm.amdgcn.atomic.inc.i32.p0(ptr, i32, i32, i32, i1)\ndeclare i32 @pers(...)\ndefine i32 @f(ptr %p) personality ptr @pers {\nentry:\n %r = invoke i32 @llvm.amdgcn.atomic.inc.i32.p0(ptr %p, i32 10, i32 2, i32 0, i1 false) to label %ok unwind label %eh\nok:\n ret i32 %r\neh:\n %e = landingpad {ptr, i32} cleanup\n resume {ptr, i32} %e\n}\n";
    assert!(llvm_parse::parse_module(source).is_err());
}

#[test]
fn unused_old_declarations_and_both_reader_modes_complete_the_upgrade() {
    for parse in [
        llvm_parse::parse_module,
        llvm_parse::parse_module_unverified,
    ] {
        let module = parse(include_str!("../fixtures/amdgpu_atomic_upgrade.ll")).unwrap();
        module.verify().unwrap();
        assert_eq!(atoms(&module).len(), 4);
        let empty =
            parse("declare i32 @llvm.amdgcn.atomic.inc.i32.p0(ptr, i32, i32, i32, i1)\n").unwrap();
        assert_eq!(empty.functions().count(), 0);
        empty.verify().unwrap();
    }
}

#[test]
fn constructor_identity_keeps_operandful_results_alive_until_their_users_are_linked() {
    let source = "@symbol = external global i8\n@scalar = global i64 bitcast (i64 ptrtoint (ptr @symbol to i64) to i64)\n@vector = global <2 x i32> bitcast (<2 x i32> <i32 1, i32 2> to <2 x i32>)\n";
    let (module, text) = stable(source);
    let globals: Vec<_> = module.globals().collect();
    let scalar = module
        .operand(globals[1].1.initializer.unwrap())
        .unwrap()
        .value
        .unwrap();
    let vector = module
        .operand(globals[2].1.initializer.unwrap())
        .unwrap()
        .value
        .unwrap();
    assert!(matches!(
        module.value(scalar).unwrap().constant(),
        Some(Constant::Cast {
            opcode: Opcode::PtrToInt,
            ..
        })
    ));
    assert!(matches!(
        module.value(vector).unwrap().constant(),
        Some(Constant::Aggregate(_))
    ));
    assert!(!text.contains("bitcast"));
}
