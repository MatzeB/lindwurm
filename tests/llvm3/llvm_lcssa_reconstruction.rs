use llparse::llvm_ir::{BlockId, Module, Opcode, OperandOwner, Type, ValueKind};
use llparse::llvm_transform::{form_lcssa, remove_trivial_phis};
use llparse::{llvm_parse, llvm_print};

const MERGE: &str = include_str!("../fixtures/lcssa_downstream_merge.ll");

fn block(module: &Module, name: &str) -> BlockId {
    module
        .functions()
        .flat_map(|(_, f)| f.blocks())
        .copied()
        .find(|&b| module.name(module.block(b).unwrap().value).unwrap() == Some(name))
        .unwrap()
}

fn stable(module: &Module) -> String {
    module.verify().unwrap();
    let text = llvm_print::print_module(module).unwrap();
    assert_eq!(
        llvm_print::print_module(&llvm_parse::parse_module(&text).unwrap()).unwrap(),
        text
    );
    text
}

// Check the actual LCSSA property for all current loop results, including any
// instructions created by reconstruction. Verifying SSA alone is insufficient.
fn closed(module: &Module, header: BlockId) {
    let function = module.block(header).unwrap().parent;
    let info = module.loop_info(function).unwrap();
    assert_eq!(info.is_lcssa_form(header).unwrap(), Some(true));
    let natural = info.loop_for_header(header).unwrap().unwrap();
    let tree = info.dominance_info().dominator_tree().unwrap();
    for &b in natural.blocks() {
        for &id in module.block(b).unwrap().instructions() {
            let Some(value) = module.instruction(id).unwrap().result else {
                continue;
            };
            if module.value(value).unwrap().ty == Type::Token {
                continue;
            }
            for use_ in module.value_uses(value).unwrap() {
                let OperandOwner::Instruction(user) = use_.owner else {
                    continue;
                };
                let user = module.instruction(user).unwrap();
                let location = if user.opcode == Opcode::Phi {
                    let slot = user.operands()[use_.index | 1];
                    let pred = module.operand(slot).unwrap().value.unwrap();
                    let ValueKind::Block(pred) = module.value(pred).unwrap().kind else {
                        panic!()
                    };
                    pred
                } else {
                    user.parent
                };
                assert!(
                    !tree.is_reachable(location) || natural.contains(location),
                    "escaping value {value:?} at {location:?}"
                );
            }
        }
    }
}

#[test]
fn several_exits_merge_downstream_and_preserve_early_uses_and_parallel_edges() {
    let mut module = llvm_parse::parse_module(MERGE).unwrap();
    let header = block(&module, "loop");
    let function = module.block(header).unwrap().parent;
    assert_eq!(
        module
            .loop_info(function)
            .unwrap()
            .is_lcssa_form(header)
            .unwrap(),
        Some(false)
    );
    let a = block(&module, "a");
    let join = block(&module, "join");
    let ret = module.block(join).unwrap().instructions()[0];
    let slot = module.instruction(ret).unwrap().operands()[0];
    let before = stable(&module);
    let added = form_lcssa(&mut module, header).unwrap().unwrap();
    assert_eq!(added.len(), 3);
    let exit_phi = module
        .instruction(module.block(a).unwrap().instructions()[0])
        .unwrap();
    assert_eq!(exit_phi.phi_incomings().unwrap().len(), 2);
    let merged = module
        .instruction(module.block(join).unwrap().instructions()[0])
        .unwrap();
    assert_eq!(merged.phi_incomings().unwrap().len(), 2);
    assert_eq!(module.operand(slot).unwrap().value, merged.result);
    closed(&module, header);
    assert_eq!(form_lcssa(&mut module, header).unwrap(), Some(vec![]));
    stable(&module);
    assert_eq!(remove_trivial_phis(&mut module, &added).unwrap(), 3);
    assert_eq!(stable(&module), before);
}

#[test]
fn dead_predecessors_keep_the_original_value_without_requiring_closure() {
    let source = MERGE.replace("}\n", "dead:\n  br label %a\n}\n");
    let mut module = llvm_parse::parse_module(&source).unwrap();
    let header = block(&module, "loop");
    let dead = block(&module, "dead");
    let a = block(&module, "a");
    let original = module
        .instruction(module.block(header).unwrap().instructions()[1])
        .unwrap()
        .result
        .unwrap();
    assert_eq!(form_lcssa(&mut module, header).unwrap().unwrap().len(), 3);
    let phi = module
        .instruction(module.block(a).unwrap().instructions()[0])
        .unwrap();
    let incoming = phi
        .phi_incomings()
        .unwrap()
        .find(|pair| {
            module.operand(pair.predecessor).unwrap().value
                == Some(module.block(dead).unwrap().value)
        })
        .unwrap();
    assert_eq!(
        module.operand(incoming.value).unwrap().value,
        Some(original)
    );
    closed(&module, header);
    stable(&module);
}

#[test]
fn closure_query_checks_scope_and_distinguishes_non_loop_headers() {
    let mut module = llvm_parse::parse_module(MERGE).unwrap();
    let header = block(&module, "loop");
    let entry = block(&module, "entry");
    let function = module.block(header).unwrap().parent;
    let other = module.add_function("other");
    let other_block = module.append_block(other, None).unwrap();
    let foreign = llvm_parse::parse_module(MERGE).unwrap();
    let info = module.loop_info(function).unwrap();
    assert_eq!(info.is_lcssa_form(entry), Ok(None));
    assert_eq!(
        info.is_lcssa_form(other_block),
        Err(llparse::llvm_ir::IrError::CrossFunction)
    );
    assert_eq!(
        info.is_lcssa_form(block(&foreign, "loop")),
        Err(llparse::llvm_ir::IrError::ForeignHandle)
    );
}

#[test]
fn non_dedicated_exit_inputs_read_another_exit_boundary() {
    let source = MERGE.replace("b:\n  br label %join", "b:\n  br label %a");
    let mut module = llvm_parse::parse_module(&source).unwrap();
    let header = block(&module, "loop");
    let a = block(&module, "a");
    let b = block(&module, "b");
    let added = form_lcssa(&mut module, header).unwrap().unwrap();
    assert_eq!(added.len(), 2);
    let a_phi = module
        .instruction(module.block(a).unwrap().instructions()[0])
        .unwrap();
    let b_phi = module
        .instruction(module.block(b).unwrap().instructions()[0])
        .unwrap();
    let outside = a_phi
        .phi_incomings()
        .unwrap()
        .find(|pair| {
            module.operand(pair.predecessor).unwrap().value == Some(module.block(b).unwrap().value)
        })
        .unwrap();
    assert_eq!(module.operand(outside.value).unwrap().value, b_phi.result);
    closed(&module, header);
    stable(&module);
    assert_eq!(form_lcssa(&mut module, header).unwrap(), Some(vec![]));
}

#[test]
fn downstream_cycles_and_unavailable_unrelated_exits_do_not_break_closed_ssa() {
    let cycle = MERGE.replace("join:\n  ret i32 %next", "join:\n  br i1 true, label %repeat, label %exit\nrepeat:\n  br label %join\nexit:\n  ret i32 %next");
    let partial = "define i32 @f(i1 %c, i32 %which, i32 %input) {\nentry:\nbr label %loop\nloop:\nbr i1 %c, label %define, label %latch\ndefine:\n%value = add i32 %input, 1\nswitch i32 %which, label %latch [i32 0, label %a i32 1, label %b]\nlatch:\nbr i1 %c, label %loop, label %unused\nunused:\nret i32 0\na:\nbr label %join\nb:\nbr label %join\njoin:\nret i32 %value\n}\n";
    for source in [cycle.as_str(), partial] {
        let mut module = llvm_parse::parse_module(source).unwrap();
        let header = block(&module, "loop");
        let added = form_lcssa(&mut module, header).unwrap().unwrap();
        assert_eq!(added.len(), 3);
        closed(&module, header);
        stable(&module);
        assert_eq!(form_lcssa(&mut module, header).unwrap(), Some(vec![]));
    }
}

#[test]
fn invoke_results_merge_after_normal_exits_without_using_unwind_edges() {
    let source = "declare i32 @g()\ndeclare i32 @personality(...)\ndefine i32 @f(i32 %which) personality ptr @personality {\nentry:\nbr label %loop\nloop:\n%value = invoke i32 @g() to label %body unwind label %retry\nbody:\nswitch i32 %which, label %loop [i32 0, label %a i32 1, label %b]\nretry:\n%lp = landingpad {ptr, i32} cleanup\nbr label %loop\na:\nbr label %join\nb:\nbr label %join\njoin:\nret i32 %value\n}\n";
    let mut module = llvm_parse::parse_module(source).unwrap();
    let header = block(&module, "loop");
    let retry = block(&module, "retry");
    let retry_instructions = module.block(retry).unwrap().instructions().to_vec();
    let added = form_lcssa(&mut module, header).unwrap().unwrap();
    assert_eq!(added.len(), 3);
    assert_eq!(
        module.block(retry).unwrap().instructions(),
        retry_instructions
    );
    closed(&module, header);
    stable(&module);
}

#[test]
fn tokens_keep_original_uses_while_ordinary_values_are_closed() {
    let source = format!(
        "declare token @llvm.test.token()\ndeclare void @llvm.test.use(token)\n{}",
        MERGE
            .replace(
                "  switch i32",
                "  %t = call token @llvm.test.token()\n  switch i32"
            )
            .replace(
                "  ret i32 %next",
                "  call void @llvm.test.use(token %t)\n  ret i32 %next"
            )
    );
    let mut module = llvm_parse::parse_module(&source).unwrap();
    let header = block(&module, "loop");
    let join = block(&module, "join");
    let call = module.block(join).unwrap().instructions()[0];
    let slot = module
        .instruction(call)
        .unwrap()
        .call_operands()
        .unwrap()
        .arguments[0];
    let token = module.operand(slot).unwrap().value;
    assert_eq!(form_lcssa(&mut module, header).unwrap().unwrap().len(), 3);
    assert_eq!(module.operand(slot).unwrap().value, token);
    closed(&module, header);
    stable(&module);
}
