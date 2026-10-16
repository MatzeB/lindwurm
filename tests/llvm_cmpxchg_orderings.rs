use AtomicOrdering::*;
use llparse::llvm_ir::{AtomicOrdering, InstructionData, IrError, Opcode};
use llparse::{llvm_parse, llvm_print};

const ORDERINGS: [AtomicOrdering; 6] = [Unordered, Monotonic, Acquire, Release, AcqRel, SeqCst];
// LLVM permits the same three load orderings for failure with every valid
// success ordering. In particular, failure may be stronger than success.
const VALID: [[bool; 6]; 6] = [
    [false, false, false, false, false, false],
    [false, true, true, false, false, true],
    [false, true, true, false, false, true],
    [false, true, true, false, false, true],
    [false, true, true, false, false, true],
    [false, true, true, false, false, true],
];

fn source(success: AtomicOrdering, failure: AtomicOrdering) -> String {
    format!(
        "define {{ i32, i1 }} @f(ptr %p, i32 %old, i32 %new) {{\nentry:\n %pair = cmpxchg weak volatile ptr %p, i32 %old, i32 %new {} {}, align 4\n ret {{ i32, i1 }} %pair\n}}\n",
        success.as_str(),
        failure.as_str()
    )
}

#[test]
fn every_ordering_pair_is_checked_independently_and_valid_pairs_roundtrip() {
    for (row, success) in ORDERINGS.into_iter().enumerate() {
        for (column, failure) in ORDERINGS.into_iter().enumerate() {
            let valid = VALID[row][column];
            assert_eq!(success.permits_failure(failure), valid);
            let result = llvm_parse::parse_module(&source(success, failure));
            assert_eq!(result.is_ok(), valid, "{success:?} {failure:?}: {result:?}");
            if let Ok(module) = result {
                let output = llvm_print::print_module(&module).unwrap();
                assert_eq!(
                    llvm_print::print_module(&llvm_parse::parse_module(&output).unwrap()).unwrap(),
                    output
                );
            }
        }
    }
}

#[test]
fn merged_orderings_cover_both_outcomes_without_strengthening_the_ir() {
    let expected = [
        [Monotonic, Acquire, SeqCst],
        [Acquire, Acquire, SeqCst],
        [Release, AcqRel, SeqCst],
        [AcqRel, AcqRel, SeqCst],
        [SeqCst, SeqCst, SeqCst],
    ];
    for (row, success) in [Monotonic, Acquire, Release, AcqRel, SeqCst]
        .into_iter()
        .enumerate()
    {
        for (column, failure) in [Monotonic, Acquire, SeqCst].into_iter().enumerate() {
            assert_eq!(
                success.cmpxchg_merged_ordering(failure),
                Some(expected[row][column])
            );
        }
    }
    assert_eq!(Unordered.cmpxchg_merged_ordering(Monotonic), None);
    assert_eq!(SeqCst.cmpxchg_merged_ordering(Release), None);
}

#[test]
fn native_property_edits_and_rewrites_accept_new_pairs_and_reject_invalid_pairs_atomically() {
    let mut module = llvm_parse::parse_module(&source(Acquire, Monotonic)).unwrap();
    let (_, function) = module.functions().next().unwrap();
    let instruction = module.block(function.blocks()[0]).unwrap().instructions()[0];
    let result = module.instruction(instruction).unwrap().result;
    let slots = module.instruction(instruction).unwrap().operands().to_vec();
    let values: Vec<_> = slots
        .iter()
        .map(|&slot| module.operand(slot).unwrap().value.unwrap())
        .collect();
    let mut properties = module
        .instruction(instruction)
        .unwrap()
        .cmpxchg_properties()
        .unwrap();
    properties.success = Monotonic;
    properties.failure = Acquire;
    module
        .set_cmpxchg_properties(instruction, properties)
        .unwrap();
    assert_eq!(properties.merged_ordering(), Some(Acquire));
    properties.success = Release;
    properties.failure = SeqCst;
    module
        .rewrite_instruction(
            instruction,
            Opcode::CmpXchg,
            InstructionData::CmpXchg(Some(properties)),
            &values,
        )
        .unwrap();
    assert_eq!(module.instruction(instruction).unwrap().result, result);
    assert_eq!(module.instruction(instruction).unwrap().operands(), slots);
    let before = llvm_print::print_module(&module).unwrap();
    properties.failure = AcqRel;
    assert_eq!(properties.merged_ordering(), None);
    assert_eq!(
        module.set_cmpxchg_properties(instruction, properties),
        Err(IrError::InvalidAtomic)
    );
    assert_eq!(
        module.rewrite_instruction(
            instruction,
            Opcode::CmpXchg,
            InstructionData::CmpXchg(Some(properties)),
            &values
        ),
        Err(IrError::InvalidAtomic)
    );
    assert_eq!(llvm_print::print_module(&module).unwrap(), before);
    module.verify().unwrap();
}
