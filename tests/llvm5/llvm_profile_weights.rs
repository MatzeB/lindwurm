use llparse::llvm_ir::TypeRef;
use llparse::{llvm_ir::*, llvm_parse, llvm_print};

fn stable(module: &Module) {
    module.verify().unwrap();
    let text = llvm_print::print_module(module).unwrap();
    assert_eq!(
        llvm_print::print_module(&llvm_parse::parse_module(&text).unwrap()).unwrap(),
        text
    );
}
fn weight(module: &mut Module, bits: u32, value: i64) -> ValueId {
    module
        .add_integer_constant(Type::Integer(bits), value)
        .unwrap()
}
fn first(module: &Module, opcode: Opcode) -> InstructionId {
    module
        .functions()
        .flat_map(|(_, function)| function.blocks().iter())
        .flat_map(|&block| module.block(block).unwrap().instructions().iter().copied())
        .find(|&id| module.instruction(id).unwrap().opcode == opcode)
        .unwrap()
}

#[test]
fn native_construction_preserves_weight_widths_bit_patterns_and_uses() {
    let mut module = Module::new();
    let function = module.add_function("native");
    let condition = module
        .add_argument(function, Type::Integer(1), None)
        .unwrap();
    let entry = module.append_block(function, None).unwrap();
    let a = module.append_block(function, None).unwrap();
    let b = module.append_block(function, None).unwrap();
    let av = module.block(a).unwrap().value;
    let bv = module.block(b).unwrap().value;
    let branch = module
        .append_instruction_with_operands(
            entry,
            Opcode::Br,
            None,
            InstructionData::Plain,
            &[condition, av, bv],
        )
        .unwrap();
    for block in [a, b] {
        module
            .append_instruction_with_operands(block, Opcode::Ret, None, InstructionData::Plain, &[])
            .unwrap();
    }
    let weights = [weight(&mut module, 64, -1), weight(&mut module, 129, 0)];
    module
        .set_instruction_branch_weights(branch, Some(&weights))
        .unwrap();
    let old_node = module.instruction(branch).unwrap().metadata()[0].node;
    assert_eq!(
        module.branch_weights(old_node).unwrap(),
        Some(weights.to_vec())
    );
    assert_eq!(
        module.instruction_branch_weights(branch).unwrap(),
        Some(weights.to_vec())
    );
    let before = format!("{module:?}");
    module
        .set_instruction_branch_weights(branch, Some(&weights))
        .unwrap();
    assert_eq!(format!("{module:?}"), before);
    let slots = module.instruction(branch).unwrap().operands().to_vec();
    module.swap_branch_successors(branch).unwrap();
    assert_eq!(module.successors(entry).unwrap(), vec![b, a]);
    assert_eq!(module.instruction(branch).unwrap().operands(), slots);
    assert_eq!(module.operand(slots[0]).unwrap().value, Some(condition));
    assert_eq!(
        module.instruction_branch_weights(branch).unwrap(),
        Some(vec![weights[1], weights[0]])
    );
    assert_eq!(
        module.branch_weights(old_node).unwrap(),
        Some(weights.to_vec())
    );
    stable(&module);
}

#[test]
fn opcode_counts_follow_the_pinned_verifier_including_unconditional_and_call_forms() {
    for (body, opcode, count) in [
        (
            "br i1 %c, label %a, label %b\na: ret void\nb: ret void",
            Opcode::Br,
            2,
        ),
        ("br label %a\na: ret void", Opcode::Br, 1),
        (
            "switch i8 %tag, label %a [i8 0, label %a i8 1, label %a]\na: ret void",
            Opcode::Switch,
            3,
        ),
        (
            "indirectbr ptr %p, [label %a, label %b]\na: ret void\nb: ret void",
            Opcode::IndirectBr,
            2,
        ),
        ("call void @callee()\nret void", Opcode::Call, 1),
        ("%x = select i1 %c, i8 1, i8 2\nret void", Opcode::Select, 2),
    ] {
        let mut module = llvm_parse::parse_module(format!("declare void @callee()\ndefine void @f(i1 %c, i8 %tag, ptr %p) {{\nentry:\n{body}\n}}\n")).unwrap();
        let id = first(&module, opcode);
        let w = weight(&mut module, 32, 7);
        let weights = vec![w; count];
        module
            .set_instruction_branch_weights(id, Some(&weights))
            .unwrap();
        assert_eq!(
            module.instruction_branch_weights(id).unwrap(),
            Some(weights.clone())
        );
        let profile = BranchWeightProfile {
            weights: weights.clone(),
            expected: true,
        };
        module
            .set_instruction_branch_weight_profile(id, Some(&profile))
            .unwrap();
        assert_eq!(
            module.instruction_branch_weight_profile(id).unwrap(),
            Some(profile)
        );
        stable(&module);
        let before = format!("{module:?}");
        assert_eq!(
            module.set_instruction_branch_weights(id, Some(&vec![w; count + 1])),
            Err(IrError::InvalidBranchWeights)
        );
        assert_eq!(format!("{module:?}"), before);
        module.set_instruction_branch_weights(id, None).unwrap();
        assert_eq!(module.instruction_branch_weights(id).unwrap(), None);
        stable(&module);
    }
    let mut module =
        llvm_parse::parse_module(include_str!("../fixtures/value_graph_landingpad.ll")).unwrap();
    let invoke = first(&module, Opcode::Invoke);
    let w = weight(&mut module, 32, 0);
    for count in [1, 2] {
        module
            .set_instruction_branch_weights(invoke, Some(&vec![w; count]))
            .unwrap();
        assert_eq!(
            module.instruction_branch_weights(invoke).unwrap(),
            Some(vec![w; count])
        );
        let profile = BranchWeightProfile {
            weights: vec![w; count],
            expected: true,
        };
        module
            .set_instruction_branch_weight_profile(invoke, Some(&profile))
            .unwrap();
        assert_eq!(
            module.instruction_branch_weight_profile(invoke).unwrap(),
            Some(profile)
        );
        stable(&module);
    }
    let before = format!("{module:?}");
    assert_eq!(
        module.set_instruction_branch_weights(invoke, Some(&[w, w, w])),
        Err(IrError::InvalidBranchWeights)
    );
    assert_eq!(format!("{module:?}"), before);
    let mut module =
        llvm_parse::parse_module(include_str!("../fixtures/callbr_result_edges.ll")).unwrap();
    let callbr = first(&module, Opcode::CallBr);
    let count = module
        .instruction(callbr)
        .unwrap()
        .call_operands()
        .unwrap()
        .destinations
        .len();
    let w = weight(&mut module, 32, 1);
    module
        .set_instruction_branch_weights(callbr, Some(&vec![w; count]))
        .unwrap();
    assert_eq!(
        module.instruction_branch_weights(callbr).unwrap(),
        Some(vec![w; count])
    );
    let profile = BranchWeightProfile {
        weights: vec![w; count],
        expected: true,
    };
    module
        .set_instruction_branch_weight_profile(callbr, Some(&profile))
        .unwrap();
    assert_eq!(
        module.instruction_branch_weight_profile(callbr).unwrap(),
        Some(profile)
    );
    stable(&module);
}

#[test]
fn swapping_shared_weights_leaves_other_consumers_and_phi_inputs_unchanged() {
    let mut module = llvm_parse::parse_module("define i32 @f(i1 %c) {\nentry:\n br i1 %c, label %join, label %other, !prof !0, !annotation !1\nother:\n br i1 %c, label %join, label %join, !prof !0\njoin:\n %x = phi i32 [1, %entry], [2, %other], [2, %other]\n ret i32 %x\n}\n!0 = !{!\"branch_weights\", i32 10, i32 90}\n!1 = !{!\"kept\"}\n").unwrap();
    let f = module.functions().next().unwrap().1;
    let blocks = f.blocks().to_vec();
    let branch = module.block(blocks[0]).unwrap().instructions()[0];
    let other = module.block(blocks[1]).unwrap().instructions()[0];
    let phi = module.block(blocks[2]).unwrap().instructions()[0];
    // InstructionRef's Debug includes other instructions' payloads, including
    // the branch metadata that this edit changes. Snapshot the PHI itself.
    let snapshot = |module: &Module| {
        let inst = module.instruction(phi).unwrap();
        let inputs = inst
            .operands()
            .iter()
            .map(|&id| (id, module.operand(id).unwrap()))
            .collect::<Vec<_>>();
        (
            inst.opcode,
            inst.parent,
            inst.result,
            inst.data(),
            inst.metadata().to_vec(),
            inputs,
        )
    };
    let phi_before = snapshot(&module);
    let shared = module.instruction(branch).unwrap().metadata()[0].node;
    let annotation = module.instruction(branch).unwrap().metadata()[1].clone();
    let old = module.instruction_branch_weights(branch).unwrap().unwrap();
    module.swap_branch_successors(branch).unwrap();
    assert_eq!(
        module.instruction_branch_weights(branch).unwrap(),
        Some(vec![old[1], old[0]])
    );
    assert_eq!(
        module.instruction_branch_weights(other).unwrap(),
        Some(old.clone())
    );
    assert_eq!(
        module.instruction(other).unwrap().metadata()[0].node,
        shared
    );
    assert_eq!(
        module.instruction(branch).unwrap().metadata()[1],
        annotation
    );
    assert_eq!(snapshot(&module), phi_before);
    // Even identical destinations need a weight swap; PHIs remain unchanged.
    module.swap_branch_successors(other).unwrap();
    assert_eq!(
        module.instruction_branch_weights(other).unwrap(),
        Some(vec![old[1], old[0]])
    );
    assert_eq!(snapshot(&module), phi_before);
    stable(&module);
}

#[test]
fn no_profile_unknown_profile_and_symmetric_parallel_swaps_have_precise_noops() {
    for profile in ["", ", !prof !0"] {
        let mut module = llvm_parse::parse_module(format!("define void @f(i1 %c) {{\n br i1 %c, label %a, label %a{profile}\na: ret void\n}}\n!0 = !{{!\"VP\", i32 0, i64 100}}\n")).unwrap();
        let branch = first(&module, Opcode::Br);
        let before = format!("{module:?}");
        assert_eq!(module.instruction_branch_weights(branch).unwrap(), None);
        module.set_instruction_branch_weights(branch, None).unwrap();
        module.swap_branch_successors(branch).unwrap();
        assert_eq!(format!("{module:?}"), before);
        // Setting explicitly replaces another profile family.
        let w = weight(&mut module, 32, 0);
        module
            .set_instruction_branch_weights(branch, Some(&[w, w]))
            .unwrap();
        let before = format!("{module:?}");
        module.swap_branch_successors(branch).unwrap();
        assert_eq!(format!("{module:?}"), before);
        stable(&module);
    }
}

#[cfg(debug_assertions)]
#[test]
fn malformed_schemas_pending_inputs_and_foreign_handles_are_readonly_errors() {
    for tuple in [
        "!{}",
        "!{i32 1}",
        "!{!\"branch_weights\"}",
        "!{!\"branch_weights\", i32 1}",
        "!{!\"branch_weights\", i32 1, i32 poison}",
        "!{!\"branch_weights\", float 1.0, i32 2}",
        "!{!\"branch_weights\", !\"unknown-origin\", i32 1, i32 2}",
    ] {
        let mut module = llvm_parse::parse_module_unverified(format!("define void @f(i1 %c) {{\n br i1 %c, label %a, label %b, !prof !0\na: ret void\nb: ret void\n}}\n!0 = {tuple}\n")).unwrap();
        let branch = first(&module, Opcode::Br);
        let before = format!("{module:?}");
        assert_eq!(
            module.instruction_branch_weights(branch),
            Err(IrError::InvalidBranchWeights)
        );
        assert_eq!(
            module.swap_branch_successors(branch),
            Err(IrError::InvalidBranchWeights)
        );
        assert_eq!(format!("{module:?}"), before);
        // Explicit known-good weights repair malformed old profiles.
        let w = weight(&mut module, 32, 1);
        module
            .set_instruction_branch_weights(branch, Some(&[w, w]))
            .unwrap();
        stable(&module);
    }
    let mut module = Module::new();
    let pending = module.reserve_inline_metadata(false);
    let good = weight(&mut module, 32, 1);
    let bad = module
        .add_constant_value(Type::Integer(32), Constant::Poison)
        .unwrap();
    let mut foreign = Module::new();
    let foreign_value = weight(&mut foreign, 32, 2);
    let before = format!("{module:?}");
    assert_eq!(module.branch_weights(pending), Err(IrError::BrokenLink));
    assert_eq!(
        module.add_branch_weights_metadata(&[]),
        Err(IrError::InvalidBranchWeights)
    );
    assert_eq!(
        module.add_branch_weights_metadata(&[good, bad]),
        Err(IrError::InvalidBranchWeights)
    );
    assert_eq!(
        module.add_branch_weights_metadata(&[good, foreign_value]),
        Err(IrError::ForeignHandle)
    );
    assert_eq!(format!("{module:?}"), before);
}

#[test]
fn forward_weight_links_and_removal_allow_native_completion_and_repair() {
    let mut module = llvm_parse::parse_module("define void @f() { ret void }\n").unwrap();
    let ret = first(&module, Opcode::Ret);
    let value = weight(&mut module, 32, 42);
    let node = module.reserve_inline_metadata(false);
    let operand = module.add_metadata_value_operand(node, 1).unwrap();
    module
        .set_metadata_data(
            node,
            false,
            MetadataNodeData::Tuple {
                operands: vec![
                    MetadataValue::String(b"branch_weights".to_vec().into()),
                    MetadataValue::TypedValue {
                        ty: TypeRef::I32,
                        operand,
                    },
                ],
            },
        )
        .unwrap();
    let before = format!("{module:?}");
    assert_eq!(module.branch_weights(node), Err(IrError::BrokenLink));
    assert_eq!(format!("{module:?}"), before);
    module.set_operand(operand, value).unwrap();
    assert_eq!(module.branch_weights(node).unwrap(), Some(vec![value]));
    let before = format!("{module:?}");
    assert_eq!(
        module.set_instruction_metadata_attachment(
            ret,
            llparse::llvm_ir::metadata_kinds::MD_PROF,
            Some(node)
        ),
        Err(IrError::InvalidBranchWeights)
    );
    assert_eq!(format!("{module:?}"), before);
    stable(&module);
    // The reader's explicit unverified mode retains malformed graphs for repair.
    let mut module = llvm_parse::parse_module_unverified(
        "define void @f() { ret void, !prof !0 }\n!0 = !{!\"branch_weights\", i32 42}\n",
    )
    .unwrap();
    let ret = first(&module, Opcode::Ret);
    let value = weight(&mut module, 32, 42);
    let before = format!("{module:?}");
    assert_eq!(
        module.instruction_branch_weights(ret),
        Err(IrError::InvalidBranchWeights)
    );
    assert_eq!(
        module.set_instruction_branch_weights(ret, Some(&[value])),
        Err(IrError::InvalidBranchWeights)
    );
    assert_eq!(
        module.swap_branch_successors(ret),
        Err(IrError::InvalidEdgeSelection)
    );
    assert_eq!(format!("{module:?}"), before);
    module.set_instruction_branch_weights(ret, None).unwrap();
    assert_eq!(module.instruction_branch_weights(ret).unwrap(), None);
    stable(&module);
}
