use llparse::ir::{OpId, Trait};
use llparse::mir::generic::{
    ControlFlow, GENERIC_INFO, GENERIC_OP_COUNT, GenericOp, GenericTrait, PredicateSet, PropsKind,
};
use llparse::mir::new_context;

/// (constant, name) of each operation in the Python dump, in definition order.
fn python_operations() -> Vec<(String, String)> {
    let text = include_str!("../fixtures/generic_mir/tables.json");
    let section = text
        .split("\"properties\":")
        .next()
        .unwrap()
        .split("\"operations\":")
        .nth(1)
        .unwrap();
    let mut out = Vec::new();
    let mut constant = None;
    for line in section.lines() {
        let line = line.trim().trim_end_matches(',');
        if let Some(value) = line.strip_prefix("\"constant\": ") {
            constant = Some(value.trim_matches('"').to_string());
        } else if let Some(value) = line.strip_prefix("\"name\": ")
            && let Some(constant) = constant.take()
        {
            out.push((constant, value.trim_matches('"').to_string()));
        }
    }
    out
}

#[test]
fn the_side_table_follows_pythons_definition_order() {
    let python = python_operations();
    assert_eq!(python.len(), GENERIC_OP_COUNT);
    for (index, ((_, name), info)) in python.iter().zip(&GENERIC_INFO).enumerate() {
        assert_eq!(info.spelling, name, "opcode {index}");
        assert_eq!(info.op as usize, index);
        assert_eq!(GenericOp::from_spelling(name), Some(info.op));
    }
}

#[test]
fn a_mir_context_registers_the_generic_ops_first_with_matching_ids() {
    let context = new_context();
    assert!(context.registered_ops() >= GENERIC_OP_COUNT);
    for info in &GENERIC_INFO {
        let id = info.op.id();
        assert_eq!(id, OpId::from_index(info.op as usize));
        assert_eq!(GenericOp::from_id(id), Some(info.op));
        let name = context.op_name(id);
        assert_eq!(name.name, info.spelling);
        assert_eq!(name.namespace.as_deref(), Some("generic"));
        assert_eq!(context.lookup_op(Some("generic"), info.spelling), Some(id));
        assert_eq!(
            context.op_has_trait(id, &Trait::Terminator),
            info.op.is_terminator()
        );
    }
    assert_eq!(GenericOp::from_id(OpId::from_index(GENERIC_OP_COUNT)), None);
    assert_eq!(GenericOp::from_spelling("inline_asm"), None);
}

#[test]
fn opcode_facts_match_the_python_definition() {
    use GenericOp::*;
    let terminators: Vec<_> = GENERIC_INFO
        .iter()
        .filter(|i| i.op.is_terminator())
        .map(|i| i.op)
        .collect();
    assert_eq!(terminators.len(), 15);
    assert!(terminators.contains(&Return) && terminators.contains(&LoopInfinite));
    assert!(terminators.contains(&AbnormalDispatch));
    assert_eq!(Add.info().props, PropsKind::BinOp);
    assert_eq!(Add.info().allowed_flags, 3);
    assert_eq!(Fadd.info().allowed_flags, 8128);
    assert_eq!(Icmp.info().predicates, PredicateSet::Integer);
    assert_eq!(WideCompare.info().props, PropsKind::Compare);
    assert_eq!(WideCompare.info().predicates, PredicateSet::WideCompare);
    assert_eq!(Fcmp.info().predicates, PredicateSet::Floating);
    assert_eq!(Icmp.info().allowed_flags, 32);
    assert_eq!(Gep.info().props, PropsKind::Gep);
    assert_eq!(AtomicRmw.info().props, PropsKind::AtomicRmw);
    assert_eq!(Global.info().props, PropsKind::LlvmSource);
    assert_eq!(Br.info().props, PropsKind::Branch);
    assert_eq!(LoopInfinite.info().control_flow, ControlFlow::Always);
    assert!(JumpTable.has_trait(GenericTrait::JumpTableDispatch));
    assert!(IndirectBr.has_trait(GenericTrait::BlockAddressBranch));
    assert!(StateJoin.has_trait(GenericTrait::NoCode));
    assert_eq!(FrameSetup.info().state_slots, &[(false, 0), (true, 0)]);
}
