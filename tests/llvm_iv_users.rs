use llparse::hash::{HashMap, HashSet};
use llparse::llvm_analysis::iv_users::{
    CounterUses, collect_counter_uses, collect_counter_uses_with_processed,
};
use llparse::llvm_analysis::recurrence::{LoopRecurrences, RecurrenceError};
use llparse::llvm_ir::{
    BlockId, FunctionId, InstructionId, IrError, Module, OperandOwner, ValueId, ValueKind,
};
use llparse::{llvm_parse, llvm_transform};
#[path = "../examples/support/recurrence.rs"]
mod recurrence_format;
fn function(module: &Module, name: &str) -> FunctionId {
    module
        .functions()
        .find(|(_, data)| module.name_str(data.value).unwrap() == Some(name))
        .unwrap()
        .0
}
fn block(module: &Module, function: FunctionId, name: &str) -> BlockId {
    *module
        .function(function)
        .unwrap()
        .blocks()
        .iter()
        .find(|&&b| module.name_str(module.block(b).unwrap().value).unwrap() == Some(name))
        .unwrap()
}
fn value(module: &Module, function: FunctionId, name: &str) -> ValueId {
    let data = module.function(function).unwrap();
    data.arguments()
        .iter()
        .copied()
        .chain(data.blocks().iter().flat_map(|&b| {
            module
                .block(b)
                .unwrap()
                .instructions()
                .iter()
                .filter_map(|&id| module.instruction(id).unwrap().result)
        }))
        .find(|&id| module.name_str(id).unwrap() == Some(name))
        .unwrap()
}
fn instruction(module: &Module, value: ValueId) -> InstructionId {
    let ValueKind::Instruction(id) = module.value(value).unwrap().kind else {
        panic!("instruction result")
    };
    id
}
fn labels(module: &Module, function: FunctionId) -> HashMap<InstructionId, (usize, String)> {
    let mut labels = HashMap::default();
    for &block in module.function(function).unwrap().blocks() {
        let name = module
            .name_str(module.block(block).unwrap().value)
            .unwrap()
            .unwrap();
        for (index, &id) in module
            .block(block)
            .unwrap()
            .instructions()
            .iter()
            .enumerate()
        {
            labels.insert(id, (labels.len(), format!("{name}:{index}")));
        }
    }
    labels
}
fn encode(analysis: &LoopRecurrences<'_>, header: BlockId, report: &CounterUses) -> Vec<String> {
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
    for (index, use_) in report.uses.iter().enumerate() {
        let source = instruction(module, use_.operand);
        let slots = use_
            .slots
            .iter()
            .map(|&slot| module.operand(slot).unwrap().index.to_string())
            .collect::<Vec<_>>()
            .join(",");
        let base = use_
            .expression
            .base
            .and_then(|value| module.name_str(value).unwrap())
            .unwrap_or("-");
        rows.push(format!(
            "{name}\t{header}\tuse\t{index}\t{}\t{}\t{slots}\t{}\t{base}\t{}\t{}",
            labels[&source].1,
            labels[&use_.user].1,
            use_.post_increment,
            recurrence_format::linear(analysis.expressions(), module, &use_.expression.start),
            recurrence_format::linear(analysis.expressions(), module, &use_.expression.step)
        ));
    }
    let mut processed: Vec<_> = report.processed.iter().map(|id| &labels[id]).collect();
    processed.sort_by_key(|(position, _)| position);
    rows.push(format!(
        "{name}\t{header}\tprocessed\t{}",
        if processed.is_empty() {
            "-".to_string()
        } else {
            processed
                .iter()
                .map(|(_, label)| label.as_str())
                .collect::<Vec<_>>()
                .join(",")
        }
    ));
    rows
}

#[test]
fn counter_users_and_processed_sets_match_python_in_both_loop_orders() {
    let rows: Vec<_> = include_str!("fixtures/python_iv_users.tsv")
        .lines()
        .map(|line| line.split('\t').collect::<Vec<_>>())
        .collect();
    let files: HashSet<_> = rows.iter().map(|row| row[0]).collect();
    let mut checked = 0;
    for file in files {
        let source = std::fs::read_to_string(format!(
            "{}/tests/fixtures/{file}",
            env!("CARGO_MANIFEST_DIR")
        ))
        .unwrap();
        let mut module = llvm_parse::parse_module(&source).unwrap();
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
                    let report = collect_counter_uses(&mut analysis, header).unwrap();
                    let header_name = module
                        .name_str(module.block(header).unwrap().value)
                        .unwrap()
                        .unwrap();
                    let function_name = module.name_str(data.value).unwrap().unwrap();
                    let expected: Vec<_> = rows
                        .iter()
                        .filter(|row| {
                            row[0] == file && row[1] == function_name && row[2] == header_name
                        })
                        .map(|row| row[1..].join("\t"))
                        .collect();
                    assert_eq!(
                        encode(&analysis, header, &report),
                        expected,
                        "{file} {function_name} reverse={reverse}"
                    );
                    for use_ in &report.uses {
                        assert!(!use_.slots.is_empty());
                        assert!(!use_.post_increment);
                        for &slot in &use_.slots {
                            let operand = module.operand(slot).unwrap();
                            assert_eq!(operand.owner, OperandOwner::Instruction(use_.user));
                            assert_eq!(operand.value, Some(use_.operand));
                        }
                    }
                    checked += expected.len();
                }
            }
        }
        assert_eq!(format!("{module:?}"), before);
    }
    assert_eq!(checked, rows.len() * 2);
}

#[test]
fn repeated_operands_keep_distinct_slots_and_debug_uses_are_not_counter_users() {
    let module = llvm_parse::parse_module(include_str!("fixtures/iv_users.ll")).unwrap();
    let f = function(&module, "pointers");
    let mut analysis =
        LoopRecurrences::new(&module, f, llvm_transform::x86_default_data_layout()).unwrap();
    let report = collect_counter_uses(&mut analysis, block(&module, f, "loop")).unwrap();
    let store = report
        .uses
        .iter()
        .find(|use_| {
            module.instruction(use_.user).unwrap().opcode == llparse::llvm_ir::Opcode::Store
        })
        .unwrap();
    assert_eq!(
        store
            .slots
            .iter()
            .map(|&id| module.operand(id).unwrap().index)
            .collect::<Vec<_>>(),
        vec![0, 1]
    );
    assert_ne!(store.slots[0], store.slots[1]);
    let f = function(&module, "debug");
    let iv = value(&module, f, "iv");
    assert!(
        module
            .value_uses(iv)
            .unwrap()
            .iter()
            .any(|use_| matches!(use_.owner, OperandOwner::MetadataAsValue(_)))
    );
    let mut analysis =
        LoopRecurrences::new(&module, f, llvm_transform::x86_default_data_layout()).unwrap();
    let report = collect_counter_uses(&mut analysis, block(&module, f, "loop")).unwrap();
    assert_eq!(report.uses.len(), 1);
    assert_eq!(
        report.uses[0]
            .slots
            .iter()
            .map(|&id| module.operand(id).unwrap().index)
            .collect::<Vec<_>>(),
        vec![1, 2]
    );
    assert_eq!(report.processed.len(), 3); // PHI, increment, terminal call.
    let f = function(&module, "users");
    let mut analysis =
        LoopRecurrences::new(&module, f, llvm_transform::x86_default_data_layout()).unwrap();
    let header = block(&module, f, "loop");
    let report = collect_counter_uses(&mut analysis, header).unwrap();
    assert!(report.uses.iter().any(|use_| {
        analysis
            .has_variant_terms(header, &use_.expression)
            .unwrap()
    }));
    let closed = instruction(&module, value(&module, f, "closed"));
    assert!(report.uses.iter().any(|use_| use_.user == closed));
    assert!(!report.processed.contains(&closed));
}

#[test]
fn seeded_walks_respect_phi_skips_and_leave_the_seed_unchanged_on_errors() {
    let mut module = llvm_parse::parse_module(include_str!("fixtures/iv_users.ll")).unwrap();
    let f = function(&module, "debug");
    let header = block(&module, f, "loop");
    let phi = instruction(&module, value(&module, f, "iv"));
    let next = instruction(&module, value(&module, f, "next"));
    let mut analysis =
        LoopRecurrences::new(&module, f, llvm_transform::x86_default_data_layout()).unwrap();
    let mut seed = HashSet::from_iter([phi]);
    assert!(
        collect_counter_uses_with_processed(&mut analysis, header, &mut seed)
            .unwrap()
            .is_empty()
    );
    assert_eq!(seed, HashSet::from_iter([phi]));
    let mut seed = HashSet::from_iter([next]);
    let uses = collect_counter_uses_with_processed(&mut analysis, header, &mut seed).unwrap();
    assert!(uses.iter().any(|use_| use_.user == next));
    let foreign = instruction(&module, value(&module, function(&module, "users"), "iv"));
    let mut seed = HashSet::from_iter([foreign]);
    assert_eq!(
        collect_counter_uses_with_processed(&mut analysis, header, &mut seed),
        Err(RecurrenceError::Ir(IrError::CrossFunction))
    );
    assert_eq!(seed, HashSet::from_iter([foreign]));
    assert_eq!(
        collect_counter_uses(&mut analysis, block(&module, f, "entry")),
        Err(RecurrenceError::InvalidLoop(block(&module, f, "entry")))
    );
    drop(analysis);
    let slot = module.instruction(next).unwrap().operands()[1];
    module.clear_operand(slot).unwrap();
    let mut analysis =
        LoopRecurrences::new(&module, f, llvm_transform::x86_default_data_layout()).unwrap();
    let mut seed = HashSet::default();
    assert_eq!(
        collect_counter_uses_with_processed(&mut analysis, header, &mut seed),
        Err(RecurrenceError::Ir(IrError::BrokenLink))
    );
    assert!(seed.is_empty());
}

#[test]
fn long_user_walks_use_an_explicit_stack() {
    let length = 8192;
    let mut source = "declare void @sink(i64)\ndefine void @f(i1 %again) {\nentry: br label %loop\nloop:\n%iv = phi i64 [ 0, %entry ], [ %next, %loop ]\n".to_string();
    for index in 0..length {
        let operand = if index == 0 {
            "iv".to_string()
        } else {
            format!("v{}", index - 1)
        };
        source.push_str(&format!("%v{index} = add i64 %{operand}, 1\n"));
    }
    source.push_str(&format!("%next = add i64 %iv, 1\ncall void @sink(i64 %v{})\nbr i1 %again, label %loop, label %exit\nexit: ret void\n}}\n", length - 1));
    let module = llvm_parse::parse_module(&source).unwrap();
    let f = function(&module, "f");
    let mut analysis =
        LoopRecurrences::new(&module, f, llvm_transform::x86_default_data_layout()).unwrap();
    let report = collect_counter_uses(&mut analysis, block(&module, f, "loop")).unwrap();
    assert_eq!(report.uses.len(), 1);
    assert_eq!(report.processed.len(), length + 3);
    assert_eq!(
        report.uses[0].operand,
        value(&module, f, &format!("v{}", length - 1))
    );
    assert_eq!(
        report.uses[0].expression.start.constant().to_bigint(),
        length.into()
    );
    assert_eq!(
        report.uses[0].expression.step.constant().to_bigint(),
        1.into()
    );
}

#[test]
fn layout_order_wins_over_explicit_reverse_use_list_permutations() {
    let mut module = llvm_parse::parse_module(include_str!("fixtures/iv_users.ll")).unwrap();
    let f = function(&module, "users");
    let header = block(&module, f, "loop");
    let iv = value(&module, f, "iv");
    let before = {
        let mut analysis =
            LoopRecurrences::new(&module, f, llvm_transform::x86_default_data_layout()).unwrap();
        let report = collect_counter_uses(&mut analysis, header).unwrap();
        encode(&analysis, header, &report)
    };
    let original = module.ordinary_uses(iv).unwrap();
    let indices = (0..original.len() as u32).rev().collect();
    let order = module.reserve_use_list_order(Some(f), indices).unwrap();
    module
        .set_use_list_target(order, llparse::llvm_ir::UseListTarget::Value(iv))
        .unwrap();
    assert!(module.use_list_order_is_active(order).unwrap());
    assert_ne!(module.ordinary_uses(iv).unwrap(), original);
    module.verify().unwrap();
    let mut analysis =
        LoopRecurrences::new(&module, f, llvm_transform::x86_default_data_layout()).unwrap();
    let report = collect_counter_uses(&mut analysis, header).unwrap();
    assert_eq!(encode(&analysis, header, &report), before);
}
