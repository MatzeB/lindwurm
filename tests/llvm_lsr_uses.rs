use llparse::hash::{HashMap, HashSet};
use llparse::llvm_analysis::{
    iv_users::{CounterUses, collect_counter_uses},
    lsr_uses::{
        ClassifiedCounterUse, PostIncrementDecision as Post, UseKind, classify_counter_uses,
    },
    recurrence::{Linear, LoopRecurrences, RecurrenceError, Term},
};
use llparse::llvm_ir::{
    BlockId, FunctionId, InstructionId, IrError, Module, Type, ValueId, ValueKind,
};
use llparse::{llvm_parse, llvm_transform};
use num_bigint::BigInt;
use num_traits::ToPrimitive;
#[path = "../examples/support/recurrence.rs"]
mod recurrence_format;
fn function(module: &Module, name: &str) -> FunctionId {
    module
        .functions()
        .find(|(_, f)| module.name_str(f.value).unwrap() == Some(name))
        .unwrap()
        .0
}
fn block(module: &Module, f: FunctionId, name: &str) -> BlockId {
    *module
        .function(f)
        .unwrap()
        .blocks()
        .iter()
        .find(|&&b| module.name_str(module.block(b).unwrap().value).unwrap() == Some(name))
        .unwrap()
}
fn value(module: &Module, f: FunctionId, name: &str) -> ValueId {
    let data = module.function(f).unwrap();
    data.arguments()
        .iter()
        .copied()
        .chain(data.blocks().iter().flat_map(|&b| {
            module
                .block(b)
                .unwrap()
                .instructions()
                .iter()
                .filter_map(|&i| module.instruction(i).unwrap().result)
        }))
        .find(|&v| module.name_str(v).unwrap() == Some(name))
        .unwrap()
}
fn instruction(module: &Module, value: ValueId) -> InstructionId {
    let ValueKind::Instruction(id) = module.value(value).unwrap().kind else {
        panic!("instruction")
    };
    id
}
fn user_named(module: &Module, use_: &ClassifiedCounterUse, name: &str) -> bool {
    module
        .instruction(use_.counter_use.user)
        .unwrap()
        .result
        .is_some_and(|v| module.name_str(v).unwrap() == Some(name))
}
fn labels(module: &Module, f: FunctionId) -> HashMap<InstructionId, (usize, String)> {
    let mut map = HashMap::default();
    for &b in module.function(f).unwrap().blocks() {
        let name = module
            .name_str(module.block(b).unwrap().value)
            .unwrap()
            .unwrap();
        for (index, &id) in module.block(b).unwrap().instructions().iter().enumerate() {
            map.insert(id, (map.len(), format!("{name}:{index}")));
        }
    }
    map
}
fn encode(
    analysis: &LoopRecurrences<'_>,
    header: BlockId,
    raw: &CounterUses,
    classified: &[ClassifiedCounterUse],
) -> Vec<String> {
    let module = analysis.module();
    let labels = labels(module, analysis.function());
    let name = module
        .name_str(module.function(analysis.function()).unwrap().value)
        .unwrap()
        .unwrap();
    let header = module
        .name_str(module.block(header).unwrap().value)
        .unwrap()
        .unwrap();
    let mut rows = Vec::new();
    for (index, use_) in classified.iter().enumerate() {
        let source = instruction(module, use_.counter_use.operand);
        let base = use_
            .expression
            .base
            .and_then(|v| module.name_str(v).unwrap())
            .unwrap_or("-");
        let roles = use_
            .operands
            .iter()
            .map(|operand| {
                let access = operand
                    .access
                    .as_ref()
                    .map(|ty| {
                        llparse::llvm_print::display_type(module, ty)
                            .unwrap()
                            .to_string()
                    })
                    .unwrap_or_else(|| "-".into());
                format!(
                    "{}:{}:{}:{}",
                    module.operand(operand.slot).unwrap().index,
                    operand.kind.as_str(),
                    access,
                    operand.fully_outside_loop
                )
            })
            .collect::<Vec<_>>()
            .join("|");
        rows.push(format!(
            "{name}\t{header}\tclassified\t{index}\t{}\t{}\t{}\t{base}\t{}\t{}\t{roles}",
            labels[&source].1,
            labels[&use_.counter_use.user].1,
            use_.counter_use.post_increment,
            recurrence_format::linear(analysis.expressions(), module, &use_.expression.start),
            recurrence_format::linear(analysis.expressions(), module, &use_.expression.step)
        ));
    }
    let mut visited: Vec<_> = raw.processed.iter().map(|i| &labels[i]).collect();
    visited.sort_by_key(|(position, _)| position);
    let text = visited
        .iter()
        .map(|(_, label)| label.as_str())
        .collect::<Vec<_>>()
        .join(",");
    rows.push(format!(
        "{name}\t{header}\tprocessed\t{}",
        if text.is_empty() { "-" } else { &text }
    ));
    rows
}
#[test]
fn initial_classification_matches_python_and_documented_slot_roles_in_both_orders() {
    let rows: Vec<_> = include_str!("fixtures/python_lsr_uses.tsv")
        .lines()
        .map(|line| line.split('\t').collect::<Vec<_>>())
        .collect();
    let files: HashSet<_> = rows.iter().map(|row| row[0]).collect();
    let mut checked = 0;
    for file in files {
        let mut module = llvm_parse::parse_module(
            std::fs::read_to_string(format!(
                "{}/tests/fixtures/{file}",
                env!("CARGO_MANIFEST_DIR")
            ))
            .unwrap(),
        )
        .unwrap();
        let layout = llparse::llvm_ir::DataLayout::for_module_with_default(
            &module,
            llvm_transform::x86_default_data_layout(),
        );
        llvm_transform::lower_scalar_geps_in_module(&mut module, &layout).unwrap();
        let before = format!("{module:?}");
        for (f, data) in module.functions().filter(|(_, f)| !f.declaration) {
            for reverse in [false, true] {
                let mut analysis = LoopRecurrences::new(&module, f, &layout).unwrap();
                let mut headers: Vec<_> = analysis
                    .loop_info()
                    .loops()
                    .iter()
                    .map(|natural| natural.header())
                    .collect();
                if reverse {
                    headers.reverse();
                }
                for header in headers {
                    let raw = collect_counter_uses(&mut analysis, header).unwrap();
                    let old = raw.clone();
                    let classified =
                        classify_counter_uses(&mut analysis, header, &raw.uses).unwrap();
                    assert_eq!(raw, old);
                    let fname = module.name_str(data.value).unwrap().unwrap();
                    let hname = module
                        .name_str(module.block(header).unwrap().value)
                        .unwrap()
                        .unwrap();
                    let expected: Vec<_> = rows
                        .iter()
                        .filter(|row| row[0] == file && row[1] == fname && row[2] == hname)
                        .map(|row| row[1..].join("\t"))
                        .collect();
                    assert_eq!(
                        encode(&analysis, header, &raw, &classified),
                        expected,
                        "{file} {fname} {hname} reverse={reverse}"
                    );
                    checked += expected.len();
                }
            }
        }
        assert_eq!(format!("{module:?}"), before);
    }
    assert_eq!(checked, rows.len() * 2);
}
#[test]
fn phi_uses_check_matching_incoming_edges_and_keep_edge_placement() {
    let module = llvm_parse::parse_module(include_str!("fixtures/lsr_uses.ll")).unwrap();
    let f = function(&module, "edge_exit");
    let header = block(&module, f, "loop");
    let mut analysis =
        LoopRecurrences::new(&module, f, llvm_transform::x86_default_data_layout()).unwrap();
    let raw = collect_counter_uses(&mut analysis, header).unwrap();
    let classified = classify_counter_uses(&mut analysis, header, &raw.uses).unwrap();
    let exits: Vec<_> = classified
        .iter()
        .filter(|use_| user_named(&module, use_, "result"))
        .collect();
    assert_eq!(exits.len(), 2);
    let from_header = exits
        .iter()
        .find(|use_| use_.counter_use.operand == value(&module, f, "iv"))
        .unwrap();
    let from_latch = exits
        .iter()
        .find(|use_| use_.counter_use.operand == value(&module, f, "next"))
        .unwrap();
    assert_eq!(from_header.decision, Post::NotDominated);
    assert_eq!(from_latch.decision, Post::LatchDominatesIncomingEdges);
    assert!(!from_header.operands[0].fully_outside_loop);
    assert!(!from_latch.operands[0].fully_outside_loop);
    let f = function(&module, "mixed_phi");
    let header = block(&module, f, "loop");
    let mut analysis =
        LoopRecurrences::new(&module, f, llvm_transform::x86_default_data_layout()).unwrap();
    let raw = collect_counter_uses(&mut analysis, header).unwrap();
    let classified = classify_counter_uses(&mut analysis, header, &raw.uses).unwrap();
    let phi = classified
        .iter()
        .find(|use_| user_named(&module, use_, "result"))
        .unwrap();
    assert_eq!(phi.decision, Post::NotDominated);
    assert_eq!(
        phi.operands
            .iter()
            .map(|operand| operand.fully_outside_loop)
            .collect::<Vec<_>>(),
        vec![false, true]
    );
    let f = function(&module, "after_latch");
    let header = block(&module, f, "loop");
    let mut analysis =
        LoopRecurrences::new(&module, f, llvm_transform::x86_default_data_layout()).unwrap();
    let raw = collect_counter_uses(&mut analysis, header).unwrap();
    let classified = classify_counter_uses(&mut analysis, header, &raw.uses).unwrap();
    assert_eq!(classified.len(), 1);
    assert_eq!(classified[0].decision, Post::LatchDominatesUser);
    let module = llvm_parse::parse_module(include_str!("fixtures/recurrence_merges.ll")).unwrap();
    let f = function(&module, "merge");
    let header = block(&module, f, "loop");
    let mut analysis =
        LoopRecurrences::new(&module, f, llvm_transform::x86_default_data_layout()).unwrap();
    let raw = collect_counter_uses(&mut analysis, header).unwrap();
    let classified = classify_counter_uses(&mut analysis, header, &raw.uses).unwrap();
    assert!(
        classified
            .iter()
            .any(|use_| use_.decision == Post::NoUniqueLatch)
    );
}
fn eval(analysis: &LoopRecurrences<'_>, form: &Linear, values: &[(ValueId, u64)]) -> u64 {
    let mut sum = form.constant().to_bigint();
    for (id, coefficient) in form.terms() {
        let Term::Value(id) = analysis.expressions().term(*id).unwrap() else {
            panic!("expected scalar argument")
        };
        sum +=
            coefficient.to_bigint() * BigInt::from(values.iter().find(|(v, _)| v == id).unwrap().1);
    }
    let mask: BigInt = (BigInt::from(1) << form.bits()) - BigInt::from(1);
    (sum & mask).to_u64().unwrap()
}
#[test]
fn normalized_and_zero_compare_expressions_agree_with_modular_execution() {
    let module = llvm_parse::parse_module(include_str!("fixtures/lsr_uses.ll")).unwrap();
    let f = function(&module, "edge_exit");
    let header = block(&module, f, "loop");
    let mut analysis =
        LoopRecurrences::new(&module, f, llvm_transform::x86_default_data_layout()).unwrap();
    let raw = collect_counter_uses(&mut analysis, header).unwrap();
    let classified = classify_counter_uses(&mut analysis, header, &raw.uses).unwrap();
    for name in ["early", "go"] {
        let use_ = classified
            .iter()
            .find(|use_| user_named(&module, use_, name))
            .unwrap();
        assert_eq!(use_.operands[0].kind, UseKind::IcmpZero);
        for start in [0_u64, 1, u64::MAX] {
            for step in [1_u64, 3, u64::MAX] {
                for bound in [0_u64, 7, u64::MAX] {
                    let values = [
                        (value(&module, f, "start"), start),
                        (value(&module, f, "step"), step),
                        (value(&module, f, "limit"), bound),
                    ];
                    for iteration in 0..16_u64 {
                        let actual_counter = start.wrapping_add(
                            iteration
                                .wrapping_add(u64::from(name == "go"))
                                .wrapping_mul(step),
                        );
                        let computed = eval(&analysis, &use_.expression.start, &values)
                            .wrapping_add(iteration.wrapping_mul(eval(
                                &analysis,
                                &use_.expression.step,
                                &values,
                            )));
                        assert_eq!(computed, bound.wrapping_sub(actual_counter));
                        assert_eq!(computed == 0, actual_counter == bound);
                    }
                }
            }
        }
    }
    let self_compare = classified
        .iter()
        .find(|use_| user_named(&module, use_, "self"))
        .unwrap();
    assert!(
        self_compare
            .operands
            .iter()
            .all(|operand| operand.kind == UseKind::Basic)
    );
    let f = function(&module, "after_latch");
    let header = block(&module, f, "loop");
    let mut analysis =
        LoopRecurrences::new(&module, f, llvm_transform::x86_default_data_layout()).unwrap();
    let raw = collect_counter_uses(&mut analysis, header).unwrap();
    let result = classify_counter_uses(&mut analysis, header, &raw.uses).unwrap();
    let expression = &result[0].expression;
    for iteration in 0..64_u64 {
        let candidate_next = eval(&analysis, &expression.start, &[])
            .wrapping_add((iteration + 1).wrapping_mul(eval(&analysis, &expression.step, &[])));
        assert_eq!(candidate_next, iteration + 1 + 5); // Actual next counter plus outside add.
    }
}
#[test]
fn address_roles_follow_exact_slots_and_pointer_comparisons_cancel_only_the_same_base() {
    let module = llvm_parse::parse_module(include_str!("fixtures/lsr_uses.ll")).unwrap();
    let f = function(&module, "memory");
    let header = block(&module, f, "loop");
    let mut analysis =
        LoopRecurrences::new(&module, f, llvm_transform::x86_default_data_layout()).unwrap();
    let raw = collect_counter_uses(&mut analysis, header).unwrap();
    let classified = classify_counter_uses(&mut analysis, header, &raw.uses).unwrap();
    for name in ["load", "rmw", "cmp"] {
        let use_ = classified
            .iter()
            .find(|use_| user_named(&module, use_, name))
            .unwrap();
        assert_eq!(use_.decision, Post::InLoop);
        assert_eq!(use_.operands[0].kind, UseKind::Address);
        assert_eq!(use_.operands[0].access, Some(Type::Integer(32)));
    }
    let mixed = classified
        .iter()
        .find(|use_| use_.operands.len() == 2)
        .unwrap();
    assert_eq!(mixed.operands[0].kind, UseKind::Basic);
    assert_eq!(mixed.operands[0].access, None);
    assert_eq!(mixed.operands[1].kind, UseKind::Address);
    assert_eq!(
        mixed.operands[1].access,
        Some(Type::Pointer { address_space: 0 })
    );
    let f = function(&module, "pointer_compare");
    let header = block(&module, f, "loop");
    let mut analysis =
        LoopRecurrences::new(&module, f, llvm_transform::x86_default_data_layout()).unwrap();
    let raw = collect_counter_uses(&mut analysis, header).unwrap();
    let classified = classify_counter_uses(&mut analysis, header, &raw.uses).unwrap();
    let same = classified
        .iter()
        .find(|use_| user_named(&module, use_, "samebase"))
        .unwrap();
    assert_eq!(same.expression.ty, Type::Integer(64));
    assert_eq!(same.expression.base, None);
    assert_eq!(
        same.expression.start.constant().to_bigint(),
        BigInt::from(64)
    );
    assert_eq!(same.operands[0].kind, UseKind::IcmpZero);
    for name in ["null", "self"] {
        assert!(
            classified
                .iter()
                .find(|use_| user_named(&module, use_, name))
                .unwrap()
                .operands
                .iter()
                .all(|operand| operand.kind == UseKind::Basic)
        );
    }
}
#[test]
fn pointer_comparison_width_and_memory_access_type_follow_the_native_layout() {
    let source = r#"target datalayout = "e-p:64:64-p1:32:32"
define void @f(ptr addrspace(1) %base, i32 %step, i1 %again) {
entry:
  %bound = getelementptr i8, ptr addrspace(1) %base, i32 5
  br label %loop
loop:
  %p = phi ptr addrspace(1) [ %base, %entry ], [ %next, %loop ]
  %load = load i64, ptr addrspace(1) %p
  %equal = icmp eq ptr addrspace(1) %p, %bound
  %next = getelementptr i8, ptr addrspace(1) %p, i32 %step
  br i1 %again, label %loop, label %exit
exit:
  ret void
}
"#;
    let module = llvm_parse::parse_module(source).unwrap();
    let f = function(&module, "f");
    let header = block(&module, f, "loop");
    let layout = llparse::llvm_ir::DataLayout::for_module_with_default(
        &module,
        llvm_transform::x86_default_data_layout(),
    );
    let mut analysis = LoopRecurrences::new(&module, f, &layout).unwrap();
    let raw = collect_counter_uses(&mut analysis, header).unwrap();
    let classified = classify_counter_uses(&mut analysis, header, &raw.uses).unwrap();
    let equal = classified
        .iter()
        .find(|use_| user_named(&module, use_, "equal"))
        .unwrap();
    assert_eq!(equal.expression.ty, Type::Integer(32));
    assert_eq!(
        equal.expression.start.constant().to_bigint(),
        BigInt::from(5)
    );
    let load = classified
        .iter()
        .find(|use_| user_named(&module, use_, "load"))
        .unwrap();
    assert_eq!(load.operands[0].access, Some(Type::Integer(64)));
}

#[test]
fn classification_preserves_existing_marks_and_rejects_stale_or_foreign_snapshots() {
    let module = llvm_parse::parse_module(include_str!("fixtures/lsr_uses.ll")).unwrap();
    let f = function(&module, "edge_exit");
    let header = block(&module, f, "loop");
    let mut analysis =
        LoopRecurrences::new(&module, f, llvm_transform::x86_default_data_layout()).unwrap();
    let raw = collect_counter_uses(&mut analysis, header).unwrap();
    let mut marked = raw.uses.clone();
    for use_ in &mut marked {
        use_.post_increment = true;
    }
    let classified = classify_counter_uses(&mut analysis, header, &marked).unwrap();
    assert!(
        classified
            .iter()
            .all(|use_| use_.decision == Post::Existing && use_.counter_use.post_increment)
    );
    let again = classify_counter_uses(
        &mut analysis,
        header,
        &classified
            .iter()
            .map(|use_| use_.counter_use.clone())
            .collect::<Vec<_>>(),
    )
    .unwrap();
    assert_eq!(classified, again);
    let mut bad = raw
        .uses
        .iter()
        .find(|use_| use_.slots.len() == 2)
        .unwrap()
        .clone();
    bad.slots.pop();
    assert_eq!(
        classify_counter_uses(&mut analysis, header, &[bad]),
        Err(RecurrenceError::Ir(IrError::BrokenLink))
    );
    let mut foreign =
        LoopRecurrences::new(&module, f, llvm_transform::x86_default_data_layout()).unwrap();
    let mut bad = raw.uses[0].clone();
    bad.expression = foreign.describe_any(header, bad.operand).unwrap().unwrap();
    assert_eq!(
        classify_counter_uses(&mut analysis, header, &[bad]),
        Err(RecurrenceError::ForeignExpression)
    );
    let mut bad = raw.uses[0].clone();
    bad.user = instruction(
        &module,
        value(&module, function(&module, "after_latch"), "done"),
    );
    assert_eq!(
        classify_counter_uses(&mut analysis, header, &[bad]),
        Err(RecurrenceError::Ir(IrError::CrossFunction))
    );
}
#[test]
fn unreachable_users_decline_post_increment_without_panicking() {
    let module = llvm_parse::parse_module(include_str!("fixtures/lsr_use_unreachable.ll")).unwrap();
    let f = function(&module, "f");
    let header = block(&module, f, "loop");
    let mut analysis =
        LoopRecurrences::new(&module, f, llvm_transform::x86_default_data_layout()).unwrap();
    let raw = collect_counter_uses(&mut analysis, header).unwrap();
    let classified = classify_counter_uses(&mut analysis, header, &raw.uses).unwrap();
    assert_eq!(classified.len(), 2);
    let dead = classified
        .iter()
        .find(|use_| {
            module.instruction(use_.counter_use.user).unwrap().parent == block(&module, f, "dead")
        })
        .unwrap();
    assert_eq!(dead.decision, Post::Unreachable);
    assert!(!dead.counter_use.post_increment);
    assert!(
        classified
            .iter()
            .any(|use_| use_.decision == Post::LatchDominatesUser)
    );
}
