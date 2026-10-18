use llparse::llvm_analysis::{
    iv_users::collect_counter_uses,
    lsr_chains::{ChainUseKind, collect_chain_uses},
    recurrence::{LoopRecurrences, RecurrenceError},
};
use llparse::llvm_ir::{IrError, Module, OperandOwner};
use llparse::{llvm_parse, llvm_passes};
const SOURCE: &str = include_str!("fixtures/lsr_chain_uses.ll");
fn function(m: &Module, name: &str) -> llparse::llvm_ir::FunctionId {
    m.functions()
        .find(|(_, f)| m.name(f.value).unwrap() == Some(name))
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
            LoopRecurrences::new(&m, f, llvm_passes::x86_default_data_layout()).unwrap();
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
            .map(|&b| m.name(m.block(b).unwrap().value).unwrap().unwrap())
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
                        &m.name(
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
                .find(|u| m.name(u.operand).unwrap() == Some("t16"))
                .unwrap();
            assert_eq!(m.name(use_.wide_operand).unwrap(), Some("t32"));
        }
    }
    assert!(records > 10);
    assert_eq!(format!("{m:?}"), before);
}
#[test]
fn empty_processed_sets_still_offer_latch_phis_but_not_body_uses() {
    let m = llvm_parse::parse_module(SOURCE).unwrap();
    let f = function(&m, "linear");
    let mut analysis = LoopRecurrences::new(&m, f, llvm_passes::x86_default_data_layout()).unwrap();
    let header = analysis.loop_info().loops()[0].header();
    let inventory = collect_chain_uses(&mut analysis, header, &Default::default())
        .unwrap()
        .unwrap();
    assert_eq!(inventory.uses.len(), 1);
    assert_eq!(inventory.uses[0].kind, ChainUseKind::LatchPhi);
}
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
    let mut analysis = LoopRecurrences::new(&m, f, llvm_passes::x86_default_data_layout()).unwrap();
    let header = analysis.loop_info().loops()[0].header();
    assert_eq!(
        collect_chain_uses(&mut analysis, header, &[id].into()),
        Err(RecurrenceError::Ir(IrError::ForeignHandle))
    );
    assert_eq!(
        collect_chain_uses(&mut analysis, header, &[cross].into()),
        Err(RecurrenceError::Ir(IrError::CrossFunction))
    );
    let entry = m.function(f).unwrap().blocks()[0];
    assert_eq!(
        collect_chain_uses(&mut analysis, entry, &Default::default()),
        Err(RecurrenceError::InvalidLoop(entry))
    );
    assert_eq!(format!("{m:?}"), before);
}
