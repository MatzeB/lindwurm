// Some tests here pass handles of another module, which only debug builds detect.
#![cfg_attr(not(debug_assertions), allow(unused_imports))]
use llparse::hash::HashSet;
use llparse::llvm_analysis::{
    iv_users::collect_counter_uses,
    lsr_chains::{ChainUseKind, collect_chain_uses},
    recurrence::{LoopRecurrences, RecurrenceError},
};
use llparse::llvm_ir::{IrError, Module, OperandOwner};
use llparse::{llvm_parse, llvm_transform};
const SOURCE: &str = include_str!("../fixtures/lsr_chain_uses.ll");
fn function(m: &Module, name: &str) -> llparse::llvm_ir::FunctionId {
    m.functions()
        .find(|(_, f)| m.name_str(f.value).unwrap() == Some(name))
        .unwrap()
        .0
}
#[test]
fn inventories_keep_exact_slots_path_order_and_one_level_of_truncation() {
    let m = llvm_parse::parse_module(SOURCE).unwrap();
    m.verify().unwrap();
    let before = format!("{m:?}");
    let mut records = 0;
    for name in [
        "linear",
        "diamond",
        "early_exit",
        "multiple",
        "truncation",
        "masks",
        "pointers",
    ] {
        let f = function(&m, name);
        let mut analysis =
            LoopRecurrences::new(&m, f, llvm_transform::x86_default_data_layout()).unwrap();
        let header = analysis.loop_info().loops()[0].header();
        let counter = collect_counter_uses(&mut analysis, header).unwrap();
        let inventory = collect_chain_uses(&mut analysis, header, &counter.processed).unwrap();
        if name == "multiple" {
            assert!(inventory.is_none());
            continue;
        }
        let inventory = inventory.unwrap();
        let path: Vec<_> = inventory
            .path
            .iter()
            .map(|&b| m.name_str(m.block(b).unwrap().value).unwrap().unwrap())
            .collect();
        assert_eq!(
            path,
            match name {
                "diamond" => vec!["loop", "latch"],
                "early_exit" => vec!["loop", "body", "latch"],
                _ => vec!["loop"],
            }
        );
        assert!(
            inventory
                .uses
                .iter()
                .any(|u| u.kind == ChainUseKind::LatchPhi)
        );
        for use_ in &inventory.uses {
            records += 1;
            for &slot in &use_.slots {
                let operand = m.operand(slot).unwrap();
                assert_eq!(operand.owner, OperandOwner::Instruction(use_.user));
                assert_eq!(operand.value, Some(use_.operand));
            }
            if name == "diamond" {
                assert!(
                    !["left", "right"].contains(
                        &m.name_str(
                            m.block(m.instruction(use_.user).unwrap().parent)
                                .unwrap()
                                .value
                        )
                        .unwrap()
                        .unwrap()
                    )
                );
            }
        }
        if name == "linear" {
            assert!(inventory.uses.iter().any(|u| u.slots.len() == 2));
        }
        if name == "truncation" {
            let use_ = inventory
                .uses
                .iter()
                .find(|u| m.name_str(u.operand).unwrap() == Some("t16"))
                .unwrap();
            assert_eq!(m.name_str(use_.wide_operand).unwrap(), Some("t32"));
        }
    }
    assert!(records > 10);
    assert_eq!(format!("{m:?}"), before);
}
#[test]
fn empty_processed_sets_still_offer_latch_phis_but_not_body_uses() {
    let m = llvm_parse::parse_module(SOURCE).unwrap();
    let f = function(&m, "linear");
    let mut analysis =
        LoopRecurrences::new(&m, f, llvm_transform::x86_default_data_layout()).unwrap();
    let header = analysis.loop_info().loops()[0].header();
    let inventory = collect_chain_uses(&mut analysis, header, &Default::default())
        .unwrap()
        .unwrap();
    assert_eq!(inventory.uses.len(), 1);
    assert_eq!(inventory.uses[0].kind, ChainUseKind::LatchPhi);
}
#[cfg(debug_assertions)]
#[test]
fn invalid_headers_and_foreign_or_cross_function_processed_handles_are_errors() {
    let m = llvm_parse::parse_module(SOURCE).unwrap();
    let other = llvm_parse::parse_module(SOURCE).unwrap();
    let f = function(&m, "linear");
    let foreign = function(&other, "linear");
    let cross = function(&m, "diamond");
    let id = other
        .block(other.function(foreign).unwrap().blocks()[0])
        .unwrap()
        .instructions()[0];
    let cross = m
        .block(m.function(cross).unwrap().blocks()[0])
        .unwrap()
        .instructions()[0];
    let before = format!("{m:?}");
    let mut analysis =
        LoopRecurrences::new(&m, f, llvm_transform::x86_default_data_layout()).unwrap();
    let header = analysis.loop_info().loops()[0].header();
    assert_eq!(
        collect_chain_uses(&mut analysis, header, &HashSet::from_iter([id])),
        Err(RecurrenceError::Ir(IrError::ForeignHandle))
    );
    assert_eq!(
        collect_chain_uses(&mut analysis, header, &HashSet::from_iter([cross])),
        Err(RecurrenceError::Ir(IrError::CrossFunction))
    );
    let entry = m.function(f).unwrap().blocks()[0];
    assert_eq!(
        collect_chain_uses(&mut analysis, entry, &Default::default()),
        Err(RecurrenceError::InvalidLoop(entry))
    );
    assert_eq!(format!("{m:?}"), before);
}

#[test]
fn grouping_tracks_far_users_reuses_symbolic_steps_and_captures_sources() {
    use llparse::llvm_analysis::lsr_chains::{ChainBase, MAX_CHAINS, collect_chains};
    use llparse::llvm_analysis::lsr_registers::Registers;
    let m = llvm_parse::parse_module(SOURCE).unwrap();
    m.verify().unwrap();
    let before = format!("{m:?}");
    let mut profitable = Vec::new();
    for (f, function) in m.functions().filter(|(_, f)| !f.declaration) {
        let name = m.name_str(function.value).unwrap().unwrap();
        let mut analysis =
            LoopRecurrences::new(&m, f, llvm_transform::x86_default_data_layout()).unwrap();
        let header = analysis.loop_info().loops()[0].header();
        let counter = collect_counter_uses(&mut analysis, header).unwrap();
        let Some(collection) = collect_chains(&mut analysis, header, &counter.processed).unwrap()
        else {
            assert_eq!(name, "multiple");
            continue;
        };
        for chain in &collection.chains {
            if chain.profitable {
                profitable.push(name);
                assert!(chain.far_users.is_empty());
                assert!(chain.source.is_some());
            }
            for link in chain.increments.iter().skip(1) {
                assert!(analysis.is_loop_invariant(header, &link.increment).unwrap());
                for &slot in &link.use_.slots {
                    assert_eq!(m.operand(slot).unwrap().value, Some(link.use_.operand));
                }
            }
        }
        if name == "diamond" {
            assert!(!collection.chains[0].far_users.is_empty());
        }
        if name == "symbolic" {
            let chain = collection.chains.iter().find(|c| c.profitable).unwrap();
            assert!(
                chain
                    .increments
                    .iter()
                    .skip(1)
                    .filter(|link| Registers::new(&mut analysis, header)
                        .unwrap()
                        .constant_value(&link.increment)
                        .unwrap()
                        .is_none())
                    .count()
                    >= 4
            );
        }
        if name == "limit" {
            assert_eq!(collection.chains.len(), MAX_CHAINS);
            for (index, chain) in collection.chains.iter().enumerate() {
                assert_eq!(chain.base, ChainBase::Value(function.arguments()[index]));
            }
        }
        let repeated = collect_chains(&mut analysis, header, &counter.processed)
            .unwrap()
            .unwrap();
        assert_eq!(collection, repeated);
    }
    assert_eq!(profitable, ["linear", "pointer_cycle", "symbolic"]);
    assert_eq!(format!("{m:?}"), before);
}

#[test]
fn grouped_increments_reject_a_foreign_recurrence_arena() {
    use llparse::llvm_analysis::{lsr_chains::collect_chains, lsr_registers::Registers};
    let m = llvm_parse::parse_module(SOURCE).unwrap();
    let f = function(&m, "linear");
    let layout = llvm_transform::x86_default_data_layout();
    let mut analysis = LoopRecurrences::new(&m, f, layout).unwrap();
    let header = analysis.loop_info().loops()[0].header();
    let counter = collect_counter_uses(&mut analysis, header).unwrap();
    let collection = collect_chains(&mut analysis, header, &counter.processed)
        .unwrap()
        .unwrap();
    let mut foreign = LoopRecurrences::new(&m, f, layout).unwrap();
    assert_eq!(
        Registers::new(&mut foreign, header)
            .unwrap()
            .check(&collection.chains[0].increments[1].increment),
        Err(RecurrenceError::ForeignExpression)
    );
}
