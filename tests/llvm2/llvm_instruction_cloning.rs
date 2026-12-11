use llparse::llvm_ir::TypeRef;
use llparse::llvm_ir::{
    BlockItem, FunctionId, InstructionData, InstructionId, IrError, Module, Opcode, Type,
};
use llparse::{llvm_parse, llvm_print};

fn function(module: &Module, name: &str) -> FunctionId {
    module
        .functions()
        .find(|(_, f)| module.name_str(f.value).unwrap() == Some(name))
        .unwrap()
        .0
}
fn instructions(module: &Module, function: FunctionId) -> Vec<InstructionId> {
    module
        .function(function)
        .unwrap()
        .blocks()
        .iter()
        .flat_map(|&block| module.block(block).unwrap().instructions().iter().copied())
        .collect()
}
fn stable(module: &Module) -> String {
    module.verify().unwrap();
    let printed = llvm_print::print_module(module).unwrap();
    assert_eq!(
        llvm_print::print_module(&llvm_parse::parse_module(&printed).unwrap()).unwrap(),
        printed
    );
    printed
}

#[test]
fn copies_preserve_properties_metadata_and_original_uses_with_fresh_identity() {
    let mut module =
        llvm_parse::parse_module(include_str!("../fixtures/value_graph_rewrite.ll")).unwrap();
    let f = function(&module, "scale");
    let data = module.function(f).unwrap();
    let block = data.blocks()[0];
    let x = data.arguments()[0];
    let y = data.arguments()[1];
    let hint = data.use_list_orders()[0];
    let source = module.block(block).unwrap().instructions()[0];
    let original = module.instruction(source).unwrap();
    let original_result = original.result.unwrap();
    let original_slots = original.operands().to_vec();
    let original_data = original.data().clone();
    let metadata = original.metadata().to_vec();
    let uses = module.value_uses(original_result).unwrap();
    let records: Vec<_> = module
        .block(block)
        .unwrap()
        .items()
        .iter()
        .filter(|item| matches!(item, BlockItem::DebugRecord(_)))
        .copied()
        .collect();
    let copy = module
        .clone_instruction_before(
            source,
            source,
            Some("copy".into()),
            &[(x, y), (x, y), (y, x)],
        )
        .unwrap();
    let cloned = module.instruction(copy).unwrap();
    let result = cloned.result.unwrap();
    assert_ne!(copy, source);
    assert_ne!(result, original_result);
    assert_eq!(cloned.data(), &original_data);
    assert_eq!(cloned.metadata(), metadata);
    for (&old, &new) in original_slots.iter().zip(cloned.operands()) {
        assert_ne!(old, new);
    }
    assert_eq!(module.operand(cloned.operands()[0]).unwrap().value, Some(y));
    assert_eq!(module.value_uses(original_result).unwrap(), uses);
    assert!(module.value_uses(result).unwrap().is_empty());
    assert_eq!(module.name_str(result).unwrap(), Some("copy"));
    assert_eq!(module.name_str(original_result).unwrap(), Some("r"));
    assert!(!module.use_list_order_is_active(hint).unwrap());
    assert_eq!(
        module
            .block(block)
            .unwrap()
            .items()
            .iter()
            .filter(|item| matches!(item, BlockItem::DebugRecord(_)))
            .copied()
            .collect::<Vec<_>>(),
        records
    );
    assert!(stable(&module).contains("%copy = mul nsw i32 %y, 4"));
}

#[test]
fn cross_function_copies_require_operand_remaps_and_preserve_shared_metadata_scope() {
    let source = "define i32 @f(i32 %x, i32 %y) {\nentry:\n %a = add i32 %x, %x, !custom !0\n ret i32 %a\n}\ndefine i32 @g(i32 %z) {\nentry:\n ret i32 0\n}\n!0 = !{i32 1}\n";
    let mut module = llvm_parse::parse_module(source).unwrap();
    let f = function(&module, "f");
    let g = function(&module, "g");
    let id = instructions(&module, f)[0];
    let anchor = instructions(&module, g)[0];
    let x = module.function(f).unwrap().arguments()[0];
    let z = module.function(g).unwrap().arguments()[0];
    let before = stable(&module);
    let old_uses = module.value_uses(x).unwrap();
    assert_eq!(
        module.clone_instruction_before(id, anchor, Some("bad".into()), &[]),
        Err(IrError::CrossFunction)
    );
    assert_eq!(module.value_uses(x).unwrap(), old_uses);
    assert_eq!(stable(&module), before);
    let copy = module
        .clone_instruction_before(id, anchor, None, &[(x, z)])
        .unwrap();
    assert_eq!(
        module.instruction(copy).unwrap().metadata(),
        module.instruction(id).unwrap().metadata()
    );
    assert_eq!(module.value_uses(z).unwrap().len(), 2);
    stable(&module);

    let source = source.replace("!custom !0", "!custom !{i32 %x}");
    let mut module = llvm_parse::parse_module_unverified(&source).unwrap();
    let f = function(&module, "f");
    let g = function(&module, "g");
    let id = instructions(&module, f)[0];
    let anchor = instructions(&module, g)[0];
    let x = module.function(f).unwrap().arguments()[0];
    let z = module.function(g).unwrap().arguments()[0];
    // The local tuple is provisional construction data, not valid LLVM metadata.
    module.verify_links().unwrap();
    assert_eq!(module.verify(), Err(IrError::InvalidMetadata));
    let before = format!("{module:?}");
    assert_eq!(
        module.clone_instruction_before(id, anchor, None, &[(x, z)]),
        Err(IrError::CrossFunction)
    );
    assert_eq!(format!("{module:?}"), before); // metadata is not silently remapped
}

#[test]
fn call_bundles_memory_operations_and_void_instructions_keep_all_typed_properties() {
    for (source, name) in [
        (include_str!("../fixtures/memory_queries.ll"), "calls"),
        (include_str!("../fixtures/value_graph_atomics.ll"), "atomic"),
    ] {
        let mut module = llvm_parse::parse_module(source).unwrap();
        let ids = instructions(&module, function(&module, name));
        for id in ids {
            if module.instruction(id).unwrap().opcode.is_terminator() {
                continue;
            }
            let copy = module.clone_instruction_before(id, id, None, &[]).unwrap();
            let original = module.instruction(id).unwrap();
            let cloned = module.instruction(copy).unwrap();
            assert_eq!(original.opcode, cloned.opcode);
            assert_eq!(original.data(), cloned.data());
            assert_eq!(original.result.is_some(), cloned.result.is_some());
            assert_eq!(
                original
                    .operands()
                    .iter()
                    .map(|&slot| module.operand(slot).unwrap().value)
                    .collect::<Vec<_>>(),
                cloned
                    .operands()
                    .iter()
                    .map(|&slot| module.operand(slot).unwrap().value)
                    .collect::<Vec<_>>()
            );
        }
        stable(&module);
    }
}

#[test]
fn phi_branch_landingpad_resume_and_callbr_copies_support_staged_cfg_work() {
    let source = include_str!("../fixtures/value_graph_loop.ll")
        .replace("[ %next, %loop ]", "[ %i, %loop ]");
    let mut module = llvm_parse::parse_module(&source).unwrap();
    let f = function(&module, "count");
    let ids = instructions(&module, f);
    let source_phi = ids
        .iter()
        .copied()
        .find(|&id| module.instruction(id).unwrap().opcode == Opcode::Phi)
        .unwrap();
    let copied_phi = module
        .clone_instruction_before(source_phi, source_phi, None, &[])
        .unwrap();
    assert_eq!(
        module.instruction(copied_phi).unwrap().data(),
        module.instruction(source_phi).unwrap().data()
    );
    let old_result = module.instruction(source_phi).unwrap().result.unwrap();
    let incoming = module.instruction(copied_phi).unwrap().operands()[2];
    assert_eq!(module.operand(incoming).unwrap().value, Some(old_result));
    let entry = module.function(f).unwrap().blocks()[0];
    let target = module.function(f).unwrap().blocks()[1];
    let branch = module.block(entry).unwrap().instructions()[0];
    let dead = module.append_block(f, Some("dead".into())).unwrap();
    let from = module.block(target).unwrap().value;
    let to = module.block(dead).unwrap().value;
    module
        .clone_instruction_to_end(branch, dead, None, &[(from, to)])
        .unwrap();
    assert_eq!(module.successors(dead).unwrap(), [dead]);
    stable(&module);

    let mut module =
        llvm_parse::parse_module(include_str!("../fixtures/value_graph_landingpad.ll")).unwrap();
    let f = function(&module, "exception");
    let ids = instructions(&module, f);
    let pad = ids
        .iter()
        .copied()
        .find(|&id| module.instruction(id).unwrap().opcode == Opcode::LandingPad)
        .unwrap();
    let resume = *ids.last().unwrap();
    let dead = module.append_block(f, Some("dead".into())).unwrap();
    let copied = module
        .clone_instruction_to_end(pad, dead, Some("pad_copy".into()), &[])
        .unwrap();
    let old = module.instruction(pad).unwrap().result.unwrap();
    let new = module.instruction(copied).unwrap().result.unwrap();
    module
        .clone_instruction_to_end(resume, dead, None, &[(old, new)])
        .unwrap();
    stable(&module);

    let mut module =
        llvm_parse::parse_module(include_str!("../fixtures/callbr_result_edges.ll")).unwrap();
    let f = function(&module, "f");
    let source = instructions(&module, f)[0];
    let original_targets = module
        .successors(module.instruction(source).unwrap().parent)
        .unwrap();
    let dead = module.append_block(f, Some("dead".into())).unwrap();
    let normal = module.append_block(f, Some("new_normal".into())).unwrap();
    let indirect = module.append_block(f, Some("new_indirect".into())).unwrap();
    let zero = module.add_integer_constant(Type::Integer(32), 0).unwrap();
    for block in [normal, indirect] {
        module
            .append_instruction_with_operands(
                block,
                Opcode::Ret,
                None,
                InstructionData::Plain,
                &[zero],
            )
            .unwrap();
    }
    let remap = original_targets
        .iter()
        .zip([normal, indirect])
        .map(|(&old, new)| {
            (
                module.block(old).unwrap().value,
                module.block(new).unwrap().value,
            )
        })
        .collect::<Vec<_>>();
    module
        .clone_instruction_to_end(source, dead, None, &remap)
        .unwrap();
    assert_eq!(module.successors(dead).unwrap(), [normal, indirect]);
    stable(&module);
}

#[cfg(debug_assertions)]
#[test]
fn invalid_maps_names_and_handles_fail_without_modifying_the_original_graph() {
    let mut module =
        llvm_parse::parse_module(include_str!("../fixtures/value_graph_rewrite.ll")).unwrap();
    let f = function(&module, "scale");
    let ids = instructions(&module, f);
    let id = ids[0];
    let x = module.function(f).unwrap().arguments()[0];
    let y = module.function(f).unwrap().arguments()[1];
    let hint = module.function(f).unwrap().use_list_orders()[0];
    let before = stable(&module);
    assert_eq!(
        module.clone_instruction_before(id, id, None, &[(x, x), (x, y)]),
        Err(IrError::ConflictingValueMapping)
    );
    let wrong = module.add_integer_constant(Type::Integer(64), 0).unwrap();
    assert_eq!(
        module.clone_instruction_before(id, id, None, &[(x, wrong)]),
        Err(IrError::TypeMismatch)
    );
    let other =
        llvm_parse::parse_module(include_str!("../fixtures/value_graph_rewrite.ll")).unwrap();
    assert_eq!(
        module.clone_instruction_before(id, id, None, &[(y, wrong)]),
        Err(IrError::TypeMismatch)
    );
    let foreign_value = other
        .function(function(&other, "scale"))
        .unwrap()
        .arguments()[0];
    assert_eq!(
        module.clone_instruction_before(id, id, None, &[(y, foreign_value)]),
        Err(IrError::ForeignHandle)
    );
    let foreign = instructions(&other, function(&other, "scale"))[0];
    assert_eq!(
        module.clone_instruction_before(foreign, id, None, &[]),
        Err(IrError::ForeignHandle)
    );
    assert_eq!(
        module.clone_instruction_before(id, foreign, None, &[]),
        Err(IrError::ForeignHandle)
    );
    assert_eq!(
        module.clone_instruction_before(*ids.last().unwrap(), id, Some("void_name".into()), &[]),
        Err(IrError::InvalidName)
    );
    assert!(module.use_list_order_is_active(hint).unwrap());
    assert_eq!(stable(&module), before);
}

#[test]
fn invalid_remapped_properties_roll_back_after_allocation_and_staged_sources_need_inputs() {
    let mut module = llvm_parse::parse_module("define ptr @f(ptr %base, i32 %index) {\nentry:\n %p = getelementptr { i32, i64 }, ptr %base, i64 0, i32 1\n ret ptr %base\n uselistorder ptr %base, {1, 0}\n}\n").unwrap();
    let f = function(&module, "f");
    let id = instructions(&module, f)[0];
    let index = module.function(f).unwrap().arguments()[1];
    let hint = module.function(f).unwrap().use_list_orders()[0];
    let selector = module
        .operand(module.instruction(id).unwrap().operands()[2])
        .unwrap()
        .value
        .unwrap();
    let uses = module.value_uses(selector).unwrap();
    let before = stable(&module);
    assert_eq!(
        module.clone_instruction_before(id, id, Some("failed".into()), &[(selector, index)]),
        Err(IrError::InvalidGep)
    );
    assert_eq!(module.value_uses(selector).unwrap(), uses);
    assert!(module.value_uses(index).unwrap().is_empty());
    assert!(module.use_list_order_is_active(hint).unwrap());
    assert_eq!(stable(&module), before);
    let copy = module
        .clone_instruction_before(id, id, Some("failed".into()), &[])
        .unwrap();
    assert_eq!(
        module
            .name_str(module.instruction(copy).unwrap().result.unwrap())
            .unwrap(),
        Some("failed")
    );
    stable(&module);
    let block = module.function(f).unwrap().blocks()[0];
    let staged = module
        .append_instruction(block, Opcode::Add, Some((TypeRef::I32, None)), 2)
        .unwrap();
    let order = module.block(block).unwrap().instructions().to_vec();
    assert_eq!(
        module.clone_instruction_before(staged, id, None, &[]),
        Err(IrError::BrokenLink)
    );
    assert_eq!(module.block(block).unwrap().instructions(), order);
}
