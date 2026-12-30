use llparse::llvm_ir::TypeRef;
use llparse::llvm_ir::{FunctionId, InstructionId, Module, Opcode};
use llparse::{llvm_parse, llvm_print};

fn calls(module: &Module) -> Vec<InstructionId> {
    module
        .functions()
        .flat_map(|(_, f)| f.blocks())
        .flat_map(|&b| module.block(b).unwrap().instructions())
        .copied()
        .filter(|&id| module.instruction(id).unwrap().opcode.is_call_like())
        .collect()
}
fn named(module: &Module, name: &str) -> FunctionId {
    module
        .functions()
        .find(|(_, f)| module.name_str(f.value).unwrap() == Some(name))
        .unwrap()
        .0
}
fn stable(source: &str) -> Module {
    let module = llvm_parse::parse_module(source).unwrap();
    let printed = llvm_print::print_module(&module).unwrap();
    assert_eq!(
        llvm_print::print_module(&llvm_parse::parse_module(&printed).unwrap()).unwrap(),
        printed
    );
    module
}

#[test]
fn inferred_stackmap_and_patchpoint_prototypes_preserve_fixed_parameters_and_varargs() {
    let module = stable(include_str!("../fixtures/implicit_intrinsic_prototypes.ll"));
    let stackmap = named(&module, "llvm.experimental.stackmap");
    let patchpoint = named(&module, "llvm.experimental.patchpoint.i64");
    let ids = calls(&module);
    assert_eq!(ids.len(), 3);
    assert_eq!(module.called_function(ids[0]).unwrap(), Some(stackmap));
    assert_eq!(module.called_function(ids[1]).unwrap(), Some(stackmap));
    assert_eq!(module.called_function(ids[2]).unwrap(), Some(patchpoint));
    assert_eq!(module.function(stackmap).unwrap().arguments().len(), 2);
    assert_eq!(module.function(patchpoint).unwrap().arguments().len(), 4);
    assert!(module.function(stackmap).unwrap().variadic);
    assert!(module.function(patchpoint).unwrap().variadic);
    assert_eq!(
        module.function(patchpoint).unwrap().return_type,
        TypeRef::I64
    );
    assert_eq!(module.functions().count(), 4);
    let text = llvm_print::print_module(&module).unwrap();
    assert!(text.contains("declare void @llvm.experimental.stackmap(i64 immarg, i32 immarg, ...)"));
    assert!(!text.contains("@llvm.experimental.stackmap.i64"));
}

#[test]
fn zero_fixed_parameter_varargs_share_one_declaration_across_different_trailing_types() {
    let module = stable(
        "define void @f(ptr %p) {\nentry:\n call void (...) @llvm.test.variadic()\n call void (...) @llvm.test.variadic(i32 1, ptr %p)\n ret void\n}\n",
    );
    let target = named(&module, "llvm.test.variadic");
    assert!(module.function(target).unwrap().arguments().is_empty());
    assert!(module.function(target).unwrap().variadic);
    for call in calls(&module) {
        assert_eq!(module.called_function(call).unwrap(), Some(target));
    }
    assert_eq!(module.functions().count(), 2);
}

#[test]
fn explicit_and_inferred_spellings_of_the_same_fixed_prototype_share_identity() {
    let module = stable(
        "define i32 @f(i32 %x) {\nentry:\n %a = call i32 @llvm.test.fixed(i32 %x)\n %b = call i32 (i32) @llvm.test.fixed(i32 %a)\n ret i32 %b\n}\n",
    );
    let target = named(&module, "llvm.test.fixed");
    assert!(!module.function(target).unwrap().variadic);
    assert_eq!(module.function(target).unwrap().arguments().len(), 1);
    let ids = calls(&module);
    assert_eq!(module.called_function(ids[0]).unwrap(), Some(target));
    assert_eq!(module.called_function(ids[1]).unwrap(), Some(target));
    assert_eq!(module.functions().count(), 2);
}

#[test]
fn implicit_invoke_uses_the_variadic_prototype_without_losing_cfg_destinations() {
    let module = stable(
        "declare i32 @personality(...)\ndefine void @f() personality ptr @personality {\nentry:\n invoke void (i64, i32, ptr, i32, ...) @llvm.experimental.patchpoint.void(i64 1, i32 0, ptr null, i32 0, i64 2) to label %exit unwind label %unwind\nexit:\n ret void\nunwind:\n %lp = landingpad {ptr, i32} cleanup\n resume {ptr, i32} %lp\n}\n",
    );
    let id = calls(&module)[0];
    let instruction = module.instruction(id).unwrap();
    assert_eq!(instruction.opcode, Opcode::Invoke);
    assert_eq!(instruction.call_operands().unwrap().destinations.len(), 2);
    let target = module.called_function(id).unwrap().unwrap();
    assert_eq!(
        module
            .name_str(module.function(target).unwrap().value)
            .unwrap(),
        Some("llvm.experimental.patchpoint.void")
    );
    assert!(module.function(target).unwrap().variadic);
    assert_eq!(module.function(target).unwrap().arguments().len(), 4);
}

const OVERLOADS: &str = "define i64 @f(i32 %a, i64 %b) {\nentry:\n %small = call i32 @llvm.umax(i32 %a, i32 1)\n %large = call i64 @llvm.umax(i64 %b, i64 2)\n %canonical = call i32 @llvm.umax.i32(i32 %a, i32 3)\n ret i64 %large\n}\n";

#[test]
fn overload_shorthand_reuses_only_compatible_canonical_declarations() {
    for declaration in ["", "declare i32 @llvm.umax.i32(i32, i32)\n"] {
        let module = stable(&format!("{declaration}{OVERLOADS}"));
        let ids = calls(&module);
        let small = named(&module, "llvm.umax.i32");
        let large = named(&module, "llvm.umax.i64");
        assert_eq!(module.called_function(ids[0]).unwrap(), Some(small));
        assert_eq!(module.called_function(ids[1]).unwrap(), Some(large));
        assert_eq!(module.called_function(ids[2]).unwrap(), Some(small));
        assert_eq!(module.functions().count(), 3);
    }
}

#[test]
fn ambiguous_overload_names_cannot_silently_discard_distinct_prototypes() {
    let incompatible_fixed = format!("declare i32 @llvm.umax.i32(i64, i64)\n{OVERLOADS}");
    let incompatible_variadic = format!("declare i32 @llvm.umax.i32(i32, i32, ...)\n{OVERLOADS}");
    let conflicting_global = format!("@llvm.umax.i32 = global i32 0\n{OVERLOADS}");
    let fixed_vs_variadic = "define void @f() {\nentry:\n call void @llvm.test.same(i32 1)\n call void (i32, ...) @llvm.test.same(i32 2)\n ret void\n}\n";
    for input in [
        include_str!("../fixtures/implicit_intrinsic_overload_collision.ll"),
        &incompatible_fixed,
        &incompatible_variadic,
        &conflicting_global,
        fixed_vs_variadic,
    ] {
        for parse in [
            llvm_parse::parse_module,
            llvm_parse::parse_module_unverified,
        ] {
            let error = parse(input).unwrap_err();
            assert!(
                error
                    .message
                    .contains("conflicting inferred intrinsic declaration"),
                "{error:?}"
            );
        }
    }
}

#[test]
fn implicit_variadic_declaration_keeps_musttail_forwarding_and_direct_callee_identity() {
    let module = stable(
        "define void @f(i32 %x, ...) {\nentry:\n musttail call void (i32, ...) @llvm.test.forward(i32 %x, ...)\n ret void\n}\n",
    );
    let call = calls(&module)[0];
    let target = module.called_function(call).unwrap().unwrap();
    assert!(module.function(target).unwrap().variadic);
    assert_eq!(module.function(target).unwrap().arguments().len(), 1);
    assert!(
        module
            .instruction(call)
            .unwrap()
            .call_properties()
            .unwrap()
            .forward_varargs
    );
}

#[test]
fn inferred_declaration_uses_default_convention_while_calls_keep_their_own() {
    let module = stable(
        "define void @f() {\nentry:\n call fastcc void @llvm.test.cc()\n call void @llvm.test.cc()\n ret void\n}\n",
    );
    let target = named(&module, "llvm.test.cc");
    assert_eq!(
        module.function(target).unwrap().calling_convention,
        llparse::llvm_ir::CallingConvention::C
    );
    let ids = calls(&module);
    for &id in &ids {
        assert_eq!(module.called_function(id).unwrap(), Some(target));
    }
    assert_eq!(
        module
            .instruction(ids[0])
            .unwrap()
            .call_properties()
            .unwrap()
            .calling_convention
            .number(),
        8
    );
    assert_eq!(
        module
            .instruction(ids[1])
            .unwrap()
            .call_properties()
            .unwrap()
            .calling_convention,
        llparse::llvm_ir::CallingConvention::C
    );
}

#[test]
fn implicit_unary_overloads_follow_the_call_type() {
    let module = stable(
        "define i16 @swap(i16 %x) {
      %a = call i32 @llvm.bswap.i16(i32 1)
      %b = call i16 @llvm.bswap.i32(i16 %x)
      ret i16 %b
    }
    define <2 x float> @abs(<2 x float> %x) {
      %a = call <2 x float> @llvm.fabs.f64(<2 x float> %x)
      ret <2 x float> %a
    }",
    );
    let text = llvm_print::print_module(&module).unwrap();
    for needle in [
        "call i32 @llvm.bswap.i32(",
        "call i16 @llvm.bswap.i16(",
        "call <2 x float> @llvm.fabs.v2f32(",
    ] {
        assert!(text.contains(needle), "{text}");
    }
}

#[test]
fn invalid_implicit_unary_intrinsics_fail_in_the_reader() {
    for call in [
        "i32 @llvm.fabs.f32(i32 1)",
        "float @llvm.fabs.f32(double 1.0)",
        "i8 @llvm.bswap.i32(i8 1)",
    ] {
        let err = llvm_parse::parse_module(format!(
            "define void @f() {{\n  %a = call {call}\n  ret void\n}}\n"
        ))
        .unwrap_err();
        assert!(
            err.to_string().starts_with("Invalid signature for @llvm."),
            "{err}"
        );
    }
}
