// Some tests here pass handles of another module, which only debug builds detect.
#![cfg_attr(not(debug_assertions), allow(unused_imports))]
use llparse::llvm_ir::{ConvergenceControlKind as Kind, InstructionId, IrError, Module, Opcode};
use llparse::{llvm_parse, llvm_print};

const DECLARATIONS: &str = "declare token @llvm.experimental.convergence.entry()\ndeclare token @llvm.experimental.convergence.anchor()\ndeclare token @llvm.experimental.convergence.loop()\ndeclare void @conv() convergent\ndeclare void @plain()\n";
fn source(body: &str, attribute: &str) -> String {
    format!("{DECLARATIONS}define void @work(i1 %condition) {attribute} {{\n{body}\n}}\n")
}
fn stable(source: &str) -> Module {
    let module = llvm_parse::parse_module(source).unwrap();
    let text = llvm_print::print_module(&module).unwrap();
    assert_eq!(
        llvm_print::print_module(&llvm_parse::parse_module(&text).unwrap()).unwrap(),
        text
    );
    module
}
fn invalid(source: &str) {
    let module = llvm_parse::parse_module_unverified(source).unwrap();
    assert_eq!(
        module.verify(),
        Err(IrError::InvalidConvergence),
        "{source}"
    );
    assert!(llvm_parse::parse_module(source).is_err());
    assert!(llvm_print::print_module(&module).is_err());
    llvm_print::print_module_unverified(&module).unwrap();
}
fn instructions(module: &Module) -> Vec<InstructionId> {
    module
        .functions()
        .flat_map(|(_, f)| f.blocks())
        .flat_map(|&b| module.block(b).unwrap().instructions())
        .copied()
        .collect()
}

#[cfg(debug_assertions)]
#[test]
fn queries_expose_linked_control_identity_and_implicit_intrinsic_convergence() {
    let mut module = stable(&source(
        "entry:\n%a = call token @llvm.experimental.convergence.entry()\n%b = call token @llvm.experimental.convergence.anchor()\nbr label %next\nnext:\n%c = call token @llvm.experimental.convergence.loop() [\"convergencectrl\"(token %b)]\ncall void @conv() [\"convergencectrl\"(token %c)]\nret void",
        "convergent",
    ));
    let ids = instructions(&module);
    assert_eq!(
        module.convergence_control(ids[0]).unwrap(),
        Some(Kind::Entry)
    );
    assert_eq!(
        module.convergence_control(ids[1]).unwrap(),
        Some(Kind::Anchor)
    );
    assert_eq!(
        module.convergence_control(ids[3]).unwrap(),
        Some(Kind::Loop)
    );
    assert_eq!(module.call_convergence_token(ids[3]).unwrap(), Some(ids[1]));
    assert_eq!(module.call_convergence_token(ids[4]).unwrap(), Some(ids[3]));
    assert_eq!(module.convergence_control(ids[4]).unwrap(), None);
    assert!(!module.instruction_is_convergent(ids[2]).unwrap());
    assert_eq!(
        module.call_convergence_token(ids[2]),
        Err(IrError::InvalidCall)
    );
    assert!(
        ids.iter()
            .filter(|&&i| module.instruction(i).unwrap().opcode == Opcode::Call)
            .all(|&i| module.instruction_is_convergent(i).unwrap())
    );
    let c = module.instruction(ids[3]).unwrap().result.unwrap();
    module.set_name(c, Some("renamed".into())).unwrap();
    assert_eq!(module.call_convergence_token(ids[4]).unwrap(), Some(ids[3]));
    module.verify().unwrap();
    let foreign = stable(&source("entry:\nret void", ""));
    assert_eq!(
        module.convergence_control(instructions(&foreign)[0]),
        Err(IrError::ForeignHandle)
    );
}

#[test]
fn entry_anchor_and_loop_placement_and_signature_rules_are_verified() {
    for (body, attr) in [
        (
            "entry:\n%a = call token @llvm.experimental.convergence.entry()\nret void",
            "",
        ),
        (
            "entry:\nbr label %other\nother:\n%a = call token @llvm.experimental.convergence.entry()\nret void",
            "convergent",
        ),
        (
            "entry:\n%a = call token @llvm.experimental.convergence.anchor()\n%b = call token @llvm.experimental.convergence.entry()\nret void",
            "convergent",
        ),
        (
            "entry:\n%a = call token @llvm.experimental.convergence.anchor()\n%b = call token @llvm.experimental.convergence.anchor() [\"convergencectrl\"(token %a)]\nret void",
            "",
        ),
        (
            "entry:\n%a = call token @llvm.experimental.convergence.loop()\nret void",
            "",
        ),
        (
            "entry:\n%a = call token @llvm.experimental.convergence.anchor()\n%b = call token @llvm.experimental.convergence.loop() [\"convergencectrl\"(token %a)]\nret void",
            "",
        ),
    ] {
        invalid(&source(body, attr));
    }
    let source = source(
        "entry:\n%a = call token @llvm.experimental.convergence.anchor()\nret void",
        "",
    );
    invalid(&source.replace("token", "i32"));
    invalid(
        &source
            .replace(
                "declare token @llvm.experimental.convergence.anchor()",
                "declare token @llvm.experimental.convergence.anchor(...)",
            )
            .replace(
                "call token @llvm.experimental.convergence.anchor()",
                "call token (...) @llvm.experimental.convergence.anchor()",
            ),
    );
    stable(&source);
}

#[test]
fn controlled_and_uncontrolled_convergence_cannot_mix_in_either_order() {
    for body in [
        "entry:\ncall void @conv()\n%a = call token @llvm.experimental.convergence.anchor()\nret void",
        "entry:\n%a = call token @llvm.experimental.convergence.anchor()\ncall void @conv()\nret void",
        "entry:\n%a = call token @llvm.experimental.convergence.anchor()\ncall void @plain() [\"convergencectrl\"(token %a)]\nret void",
    ] {
        invalid(&source(body, ""));
    }
    stable(&source(
        "entry:\ncall void @conv()\ncall void @plain()\nret void",
        "",
    ));
    let explicit = source(
        "entry:\n%a = call token @llvm.experimental.convergence.anchor()\ncall void @plain() convergent [\"convergencectrl\"(token %a)]\nret void",
        "",
    );
    stable(&explicit);
    stable(&(explicit.replace("convergent [", "#0 [") + "attributes #0 = { convergent }\n"));
}

#[test]
fn convergence_regions_are_nested_on_every_path_through_a_join() {
    let body = "entry:\n%a = call token @llvm.experimental.convergence.anchor()\n%b = call token @llvm.experimental.convergence.anchor()\nbr i1 %condition, label %left, label %right\nleft:\ncall void @conv() [\"convergencectrl\"(token %a)]\nbr label %join\nright:\nbr label %join\njoin:\ncall void @conv() [\"convergencectrl\"(token %b)]\nret void";
    invalid(&source(body, ""));
    stable(&source(
        &body.replace(
            "join:\ncall void @conv() [\"convergencectrl\"(token %b)]",
            "join:\ncall void @conv() [\"convergencectrl\"(token %a)]",
        ),
        "",
    ));
    // Each branch may close a different inner region when neither flows into
    // the other; liveness must be propagated independently to both branches.
    let separate = body.replace("br label %join", "ret void");
    // The now-dead join still has a valid local bundle; region checks ignore it.
    stable(&source(&separate, ""));
}

#[test]
fn exhaustive_straight_line_uses_follow_a_stack_lifetime_oracle() {
    for sequence in 0..81 {
        let mut serial = sequence;
        let mut body = String::from(
            "entry:\n%a = call token @llvm.experimental.convergence.anchor()\n%b = call token @llvm.experimental.convergence.anchor()\n%c = call token @llvm.experimental.convergence.anchor()\n",
        );
        let mut active = vec![0, 1, 2];
        let mut valid = true;
        for _ in 0..4 {
            let token = serial % 3;
            serial /= 3;
            if let Some(position) = active.iter().position(|&t| t == token) {
                active.truncate(position + 1);
            } else {
                valid = false;
            }
            body.push_str(&format!(
                "call void @conv() [\"convergencectrl\"(token %{})]\n",
                ["a", "b", "c"][token]
            ));
        }
        body.push_str("ret void");
        let input = source(&body, "");
        if valid {
            stable(&input);
        } else {
            invalid(&input);
        }
    }
}

#[test]
fn loop_hearts_close_outer_tokens_before_use_inside_cycles() {
    let body = "entry:\n%a = call token @llvm.experimental.convergence.anchor()\nbr label %loop\nloop:\n%h = call token @llvm.experimental.convergence.loop() [\"convergencectrl\"(token %a)]\ncall void @conv() [\"convergencectrl\"(token %h)]\nbr i1 %condition, label %loop, label %exit\nexit:\nret void";
    stable(&source(body, ""));
    invalid(&source(&body.replace("token %h", "token %a"), ""));
    let nested = body.replace("call void @conv() [\"convergencectrl\"(token %h)]", "br label %inner\ninner:\n%i = call token @llvm.experimental.convergence.loop() [\"convergencectrl\"(token %h)]\ncall void @conv() [\"convergencectrl\"(token %i)]\nbr i1 %condition, label %inner, label %latch\nlatch:");
    stable(&source(&nested, ""));
    // A second heart and a heart below the cycle header are both invalid.
    invalid(&source(&nested.replace("token %h", "token %a"), ""));
    let duplicate = body.replace(
        "call void @conv() [\"convergencectrl\"(token %h)]",
        "%h2 = call token @llvm.experimental.convergence.loop() [\"convergencectrl\"(token %a)]",
    );
    invalid(&source(&duplicate, ""));
}

#[test]
fn irreducible_cycle_entries_cannot_act_as_hearts_for_an_outer_token() {
    let body = "entry:\n%a = call token @llvm.experimental.convergence.anchor()\nbr i1 %condition, label %left, label %right\nleft:\n%h = call token @llvm.experimental.convergence.loop() [\"convergencectrl\"(token %a)]\nbr label %right\nright:\nbr i1 %condition, label %left, label %exit\nexit:\nret void";
    invalid(&source(body, ""));
    let local = body.replace("%h = call token @llvm.experimental.convergence.loop() [\"convergencectrl\"(token %a)]", "%h = call token @llvm.experimental.convergence.anchor()\ncall void @conv() [\"convergencectrl\"(token %h)]");
    stable(&source(&local, ""));
}

#[test]
fn unreachable_uses_skip_region_checks_but_keep_local_call_constraints() {
    let body = "entry:\n%a = call token @llvm.experimental.convergence.anchor()\nret void\ndead:\ncall void @conv() [\"convergencectrl\"(token %a)]\nbr label %dead";
    stable(&source(body, ""));
    invalid(&source(
        &body.replace(
            "call void @conv() [\"convergencectrl\"(token %a)]",
            "call void @conv()",
        ),
        "",
    ));
}

#[test]
fn function_promises_use_direct_identity_and_one_bitcast_without_prototype_equality() {
    let input = r#"@alias = alias void (), ptr @target
define void @target() #0 {
entry:
 ret void
}
define void @queries(ptr %fp) {
entry:
 call void @target()
 call void %fp()
 call void %fp() convergent
 %different = call i32 @target()
 call void @alias()
 call void @alias() convergent
 call void bitcast (ptr @target to ptr)()
 ret void
}
attributes #0 = { convergent }
"#;
    let module = stable(input);
    let calls: Vec<_> = instructions(&module)
        .into_iter()
        .filter(|&id| module.instruction(id).unwrap().opcode == Opcode::Call)
        .collect();
    for (&id, expected) in calls
        .iter()
        .zip([true, false, true, true, false, true, true])
    {
        assert_eq!(module.instruction_is_convergent(id).unwrap(), expected);
        assert_eq!(module.convergence_control(id).unwrap(), None);
        assert_eq!(module.call_convergence_token(id).unwrap(), None);
    }
    assert_eq!(calls.len(), 7);
}

#[test]
fn native_token_and_attribute_edits_update_queries_and_final_verification() {
    let input = source(
        "entry:\n%a = call token @llvm.experimental.convergence.anchor()\n%b = call token @llvm.experimental.convergence.anchor()\ncall void @conv() [\"convergencectrl\"(token %a)]\ncall void @conv() [\"convergencectrl\"(token %a)]\nret void",
        "",
    );
    let mut module = stable(&input);
    let before = llvm_print::print_module(&module).unwrap();
    let ids = instructions(&module);
    let slot = module
        .instruction(ids[3])
        .unwrap()
        .bundle_inputs(0)
        .unwrap()[0];
    let a = module.instruction(ids[0]).unwrap().result.unwrap();
    let b = module.instruction(ids[1]).unwrap().result.unwrap();
    module.set_operand(slot, b).unwrap();
    assert_eq!(module.call_convergence_token(ids[3]).unwrap(), Some(ids[1]));
    assert_eq!(module.verify(), Err(IrError::InvalidConvergence));
    assert!(llvm_print::print_module(&module).is_err());
    module.set_operand(slot, a).unwrap();
    assert_eq!(llvm_print::print_module(&module).unwrap(), before);
    let target = module
        .functions()
        .find(|(_, f)| module.name_str(f.value).unwrap() == Some("conv"))
        .unwrap()
        .0;
    module.set_function_attributes(target, vec![]).unwrap();
    assert!(!module.instruction_is_convergent(ids[3]).unwrap());
    assert_eq!(module.verify(), Err(IrError::InvalidConvergence));
    module
        .set_function_attributes(
            target,
            vec![llparse::llvm_ir::Attribute::Flag(
                llparse::llvm_ir::AttributeKind::Convergent,
            )],
        )
        .unwrap();
    assert_eq!(llvm_print::print_module(&module).unwrap(), before);
}
