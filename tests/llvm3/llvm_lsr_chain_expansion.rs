use llparse::llvm_analysis::{
    iv_users::collect_counter_uses, lsr_chains::collect_chains,
    lsr_policy::X86StrengthReductionPolicy, recurrence::LoopRecurrences,
};
use llparse::llvm_ir::{FunctionId, Module};
use llparse::llvm_passes::{
    self,
    lsr_expand::{ChainExpansionError, ChainExpansionPlan, ExpansionInputs, ExpressionExpander},
};
use llparse::{llvm_parse, llvm_print};
const SOURCE: &str = include_str!("../fixtures/lsr_chain_uses.ll");
fn function(m: &Module, name: &str) -> FunctionId {
    m.functions()
        .find(|(_, f)| m.name(f.value).unwrap() == Some(name))
        .unwrap()
        .0
}
fn expand(m: &mut Module, f: FunctionId) -> usize {
    let layout = llvm_passes::x86_default_data_layout();
    let mut analysis = LoopRecurrences::new(m, f, layout).unwrap();
    let header = analysis.loop_info().loops()[0].header();
    let counter = collect_counter_uses(&mut analysis, header).unwrap();
    let Some(chains) = collect_chains(&mut analysis, header, &counter.processed).unwrap() else {
        return 0;
    };
    let plan = ChainExpansionPlan::prepare(
        &mut analysis,
        &chains,
        &X86StrengthReductionPolicy::default(),
    )
    .unwrap();
    let inputs = ExpansionInputs::capture(analysis).unwrap();
    let report = ExpressionExpander::new(m, f, layout, &inputs)
        .unwrap()
        .apply_chains(&plan)
        .unwrap();
    report.chains
}
fn stable(m: &Module) -> String {
    m.verify().unwrap();
    let text = llvm_print::print_module(m).unwrap();
    assert_eq!(
        llvm_print::print_module(&llvm_parse::parse_module(&text).unwrap()).unwrap(),
        text
    );
    text
}
fn llvm_check(text: &str, execute: bool) {
    let Some(opt) = std::env::var_os("LLVM_OPT") else {
        return;
    };
    static NEXT: std::sync::atomic::AtomicUsize = std::sync::atomic::AtomicUsize::new(0);
    let path = std::env::temp_dir().join(format!(
        "llparse-chain-expand-{}-{}.ll",
        std::process::id(),
        NEXT.fetch_add(1, std::sync::atomic::Ordering::Relaxed)
    ));
    std::fs::write(&path, text).unwrap();
    let out = std::process::Command::new(&opt)
        .args(["-passes=verify", "-disable-output"])
        .arg(&path)
        .output()
        .unwrap();
    assert!(
        out.status.success(),
        "{}",
        String::from_utf8_lossy(&out.stderr)
    );
    if execute {
        let out = std::process::Command::new(std::path::Path::new(&opt).with_file_name("lli"))
            .arg(&path)
            .output()
            .unwrap();
        assert!(
            out.status.success(),
            "exit {:?}: {}",
            out.status.code(),
            String::from_utf8_lossy(&out.stderr)
        );
    }
    std::fs::remove_file(path).unwrap();
}
#[test]
fn profitable_chains_expand_with_original_instruction_and_head_slot_identities() {
    let mut m = llvm_parse::parse_module(SOURCE).unwrap();
    let mut total = 0;
    let functions: Vec<_> = m
        .functions()
        .filter(|(_, f)| !f.declaration)
        .map(|(id, _)| id)
        .collect();
    for f in functions {
        let layout = llvm_passes::x86_default_data_layout();
        let mut analysis = LoopRecurrences::new(&m, f, layout).unwrap();
        let header = analysis.loop_info().loops()[0].header();
        let counter = collect_counter_uses(&mut analysis, header).unwrap();
        let Some(chains) = collect_chains(&mut analysis, header, &counter.processed).unwrap()
        else {
            continue;
        };
        let heads: Vec<_> = chains
            .chains
            .iter()
            .filter(|c| c.profitable)
            .flat_map(|c| {
                c.increments[0]
                    .use_
                    .slots
                    .iter()
                    .map(|&s| (s, m.operand(s).unwrap().value))
            })
            .collect();
        let original: Vec<_> = m
            .function(f)
            .unwrap()
            .blocks()
            .iter()
            .flat_map(|&b| m.block(b).unwrap().instructions().iter().copied())
            .map(|id| {
                (
                    id,
                    m.instruction(id).unwrap().result,
                    m.instruction(id).unwrap().operands().to_vec(),
                )
            })
            .collect();
        drop(analysis);
        total += expand(&mut m, f);
        for (id, result, slots) in original {
            assert_eq!(m.instruction(id).unwrap().result, result);
            assert_eq!(m.instruction(id).unwrap().operands(), slots);
        }
        for (slot, value) in heads {
            assert_eq!(m.operand(slot).unwrap().value, value);
        }
        stable(&m);
    }
    assert_eq!(total, 3);
    llvm_check(&stable(&m), false);
}
#[test]
fn stale_slots_and_foreign_expression_snapshots_are_rejected_before_rewriting() {
    let mut m = llvm_parse::parse_module(SOURCE).unwrap();
    let f = function(&m, "linear");
    let layout = llvm_passes::x86_default_data_layout();
    let mut analysis = LoopRecurrences::new(&m, f, layout).unwrap();
    let header = analysis.loop_info().loops()[0].header();
    let counter = collect_counter_uses(&mut analysis, header).unwrap();
    let chains = collect_chains(&mut analysis, header, &counter.processed)
        .unwrap()
        .unwrap();
    let slot = chains.chains[0].increments[1].use_.slots[0];
    let replacement = m.function(f).unwrap().arguments()[0];
    let plan = ChainExpansionPlan::prepare(
        &mut analysis,
        &chains,
        &X86StrengthReductionPolicy::default(),
    )
    .unwrap();
    let inputs = ExpansionInputs::capture(analysis).unwrap();
    let mut foreign = LoopRecurrences::new(&m, f, layout).unwrap();
    assert!(matches!(
        ChainExpansionPlan::prepare(
            &mut foreign,
            &chains,
            &X86StrengthReductionPolicy::default()
        ),
        Err(ChainExpansionError::Expansion(
            llparse::llvm_passes::lsr_expand::ExpansionError::Recurrence(
                llparse::llvm_analysis::recurrence::RecurrenceError::ForeignExpression
            )
        ))
    ));
    drop(foreign);
    m.set_operand(slot, replacement).unwrap();
    let before = stable(&m);
    let error = ExpressionExpander::new(&mut m, f, layout, &inputs)
        .unwrap()
        .apply_chains(&plan)
        .unwrap_err();
    assert_eq!(error, ChainExpansionError::InvalidChain);
    assert_eq!(stable(&m), before);
}
const RUNTIME: &str = include_str!("../fixtures/lsr_chain_runtime.ll");
#[test]
fn integer_pointer_and_symbolic_chains_execute_like_the_originals() {
    execution_comparison(|m, f| assert_eq!(expand(m, f), 1));
}
fn execution_comparison(mut transform: impl FnMut(&mut Module, FunctionId)) {
    execution_comparison_source(SOURCE, &mut transform);
}
fn execution_comparison_source(source: &str, mut transform: impl FnMut(&mut Module, FunctionId)) {
    let mut m = llvm_parse::parse_module(source).unwrap();
    for name in ["linear", "pointer_cycle", "symbolic"] {
        let f = function(&m, name);
        transform(&mut m, f);
    }
    let mut text = stable(&m)
        .lines()
        .filter(|l| !l.starts_with("declare "))
        .collect::<Vec<_>>()
        .join("\n");
    let original = llvm_print::print_module(&llvm_parse::parse_module(source).unwrap()).unwrap();
    let mut original = original
        .lines()
        .filter(|l| !l.starts_with("declare "))
        .collect::<Vec<_>>()
        .join("\n");
    for (_, f) in m.functions().filter(|(_, f)| !f.declaration) {
        let name = m.name(f.value).unwrap().unwrap();
        original = original.replace(&format!("@{name}("), &format!("@original_{name}("));
    }
    text.push_str(&original);
    text.push_str(RUNTIME);
    text.push_str("\ndefine i32 @main(){\nentry:\n");
    let mut cases = Vec::new();
    for n in [1, 2, 7, 16] {
        cases.push(("linear", format!("i32 {n}")));
        cases.push(("pointer_cycle", format!("ptr @buffer,i64 {n}")));
        for stride in [i64::MIN, -7, 0, 1, 7, i64::MAX] {
            cases.push(("symbolic", format!("ptr @buffer,i64 {stride},i64 {n}")));
        }
    }
    for (i, (name, args)) in cases.iter().enumerate() {
        text.push_str(&format!(" store i64 0,ptr @checksum\n call void @{name}({args})\n %a{i}=load i64,ptr @checksum\n store i64 0,ptr @checksum\n call void @original_{name}({args})\n %b{i}=load i64,ptr @checksum\n %ok{i}=icmp eq i64 %a{i},%b{i}\n %all{i}=and i1 {},%ok{i}\n",if i==0 {"true".into()}else{format!("%all{}",i-1)}));
    }
    text.push_str(&format!(
        " %status=select i1 %all{},i32 0,i32 1\n ret i32 %status\n}}\n",
        cases.len() - 1
    ));
    assert_eq!(cases.len(), 32);
    llvm_check(&text, true);
}

#[test]
fn wide_sources_convert_back_to_narrow_operands_across_wraps() {
    let template = r#"
declare void @consume(i32,i32)
define void @trunc_chain(i32 %n) {
entry:
 br label %loop
loop:
 %i=phi i64 [INITIAL,%entry],[%next,%loop]
 %j=phi i32 [0,%entry],[%next_j,%loop]
 %a=add i64 %i,4
 %b=add i64 %i,8
 %t0=trunc i64 %i to i32
 %t4=trunc i64 %a to i32
 %t8=trunc i64 %b to i32
 call void @consume(i32 %t0,i32 %t0)
 call void @consume(i32 %t4,i32 %t8)
 %next=add i64 %i,16
 %next_j=add i32 %j,1
 %again=icmp ult i32 %next_j,%n
 br i1 %again,label %loop,label %exit
exit:
 ret void
}
"#;
    let mut text = RUNTIME.to_string();
    for (index, start) in ["4294967290", "9223372036854775802", "18446744073709551610"]
        .into_iter()
        .enumerate()
    {
        let source = template.replace("INITIAL", start);
        let mut m = llvm_parse::parse_module(&source).unwrap();
        let f = function(&m, "trunc_chain");
        assert_eq!(expand(&mut m, f), 1);
        let truncs = m
            .function(f)
            .unwrap()
            .blocks()
            .iter()
            .flat_map(|&b| m.block(b).unwrap().instructions())
            .filter(|&&id| m.instruction(id).unwrap().opcode == llparse::llvm_ir::Opcode::Trunc)
            .count();
        assert!(truncs > 3);
        let transformed = stable(&m)
            .lines()
            .filter(|l| !l.starts_with("declare "))
            .collect::<Vec<_>>()
            .join("\n");
        text.push_str(&transformed.replace("@trunc_chain(", &format!("@native{index}(")));
        text.push_str(
            &source
                .lines()
                .filter(|l| !l.starts_with("declare "))
                .collect::<Vec<_>>()
                .join("\n")
                .replace("@trunc_chain(", &format!("@original{index}(")),
        );
    }
    text.push_str("\ndefine i32 @main(){\nentry:\n");
    let mut count = 0;
    for index in 0..3 {
        for n in [1, 2, 7, 16] {
            text.push_str(&format!(" store i64 0,ptr @checksum\n call void @native{index}(i32 {n})\n %a{count}=load i64,ptr @checksum\n store i64 0,ptr @checksum\n call void @original{index}(i32 {n})\n %b{count}=load i64,ptr @checksum\n %ok{count}=icmp eq i64 %a{count},%b{count}\n %all{count}=and i1 {},%ok{count}\n",if count==0 {"true".into()} else {format!("%all{}",count-1)}));
            count += 1;
        }
    }
    text.push_str(&format!(
        " %status=select i1 %all{},i32 0,i32 1\n ret i32 %status\n}}\n",
        count - 1
    ));
    assert_eq!(count, 12);
    llvm_check(&text, true);
}

struct SmallOffsets(X86StrengthReductionPolicy);
impl llparse::llvm_analysis::lsr_policy::StrengthReductionPolicy for SmallOffsets {
    fn legal_addressing_mode(
        &self,
        m: &Module,
        a: Option<&llparse::llvm_ir::Type>,
        mode: llparse::llvm_analysis::lsr_policy::AddressMode,
    ) -> Result<bool, llparse::llvm_ir::IrError> {
        Ok((-4..=4).contains(&mode.offset) && self.0.legal_addressing_mode(m, a, mode)?)
    }
    fn scaling_factor_cost(
        &self,
        m: &Module,
        a: Option<&llparse::llvm_ir::Type>,
        mode: llparse::llvm_analysis::lsr_policy::AddressMode,
    ) -> Result<Option<u32>, llparse::llvm_ir::IrError> {
        self.0.scaling_factor_cost(m, a, mode)
    }
    fn legal_add_immediate(&self, v: i64) -> bool {
        self.0.legal_add_immediate(v)
    }
    fn legal_icmp_immediate(&self, v: i64) -> bool {
        self.0.legal_icmp_immediate(v)
    }
    fn truncate_free(&self, a: u32, b: u32) -> bool {
        self.0.truncate_free(a, b)
    }
    fn number_of_registers(&self) -> u32 {
        self.0.number_of_registers()
    }
    fn can_macro_fuse_compare(&self) -> bool {
        self.0.can_macro_fuse_compare()
    }
    fn immediate_setup_cost(&self, v: i64, b: u32) -> u32 {
        self.0.immediate_setup_cost(v, b)
    }
    fn cost_less(
        &self,
        a: llparse::llvm_analysis::lsr_policy::Cost,
        b: llparse::llvm_analysis::lsr_policy::Cost,
    ) -> bool {
        self.0.cost_less(a, b)
    }
}
#[test]
fn folded_memory_offsets_reuse_prior_bases_without_losing_pending_increments() {
    let source = r#"
define i64 @memory(ptr %base,i32 %n) {
entry:
 br label %loop
loop:
 %p=phi ptr [%base,%entry],[%next,%loop]
 %i=phi i32 [0,%entry],[%next_i,%loop]
 %sum=phi i64 [0,%entry],[%total,%loop]
 %p16=getelementptr i8,ptr %p,i64 16
 %p20=getelementptr i8,ptr %p,i64 20
 %p4=getelementptr i8,ptr %p,i64 4
 %a=load i8,ptr %p
 %b=load i8,ptr %p16
 %c=load i8,ptr %p20
 %d=load i8,ptr %p4
 %a64=zext i8 %a to i64
 %b64=zext i8 %b to i64
 %c64=zext i8 %c to i64
 %d64=zext i8 %d to i64
 %ab=add i64 %a64,%b64
 %cd=add i64 %c64,%d64
 %abcd=add i64 %ab,%cd
 %total=add i64 %sum,%abcd
 %next=getelementptr i8,ptr %p,i64 32
 %next_i=add i32 %i,1
 %again=icmp ult i32 %next_i,%n
 br i1 %again,label %loop,label %exit
exit:
 ret i64 %total
}
"#;
    let mut m = llvm_parse::parse_module(source).unwrap();
    let f = function(&m, "memory");
    let layout = llvm_passes::x86_default_data_layout();
    let mut analysis = LoopRecurrences::new(&m, f, layout).unwrap();
    let header = analysis.loop_info().loops()[0].header();
    let counter = collect_counter_uses(&mut analysis, header).unwrap();
    let chains = collect_chains(&mut analysis, header, &counter.processed)
        .unwrap()
        .unwrap();
    let plan = ChainExpansionPlan::prepare(
        &mut analysis,
        &chains,
        &SmallOffsets(X86StrengthReductionPolicy::default()),
    )
    .unwrap();
    let inputs = ExpansionInputs::capture(analysis).unwrap();
    let report = ExpressionExpander::new(&mut m, f, layout, &inputs)
        .unwrap()
        .apply_chains(&plan)
        .unwrap();
    assert!(report.rewritten_slots >= 2);
    let mut text = stable(&m);
    text.push_str(&source.replace("@memory(", "@original_memory("));
    let data = (0..2048)
        .map(|i| format!("i8 {}", (i * 13 + 7) % 251))
        .collect::<Vec<_>>()
        .join(",");
    text.push_str(&format!(
        "\n@data=global [2048 x i8] [{data}]\ndefine i32 @main(){{\nentry:\n"
    ));
    for (index, n) in [1usize, 2, 4, 8, 16, 32].into_iter().enumerate() {
        let expected: usize = (0..n)
            .flat_map(|i| [0, 16, 20, 4].map(move |offset| ((i * 32 + offset) * 13 + 7) % 251))
            .sum();
        text.push_str(&format!(" %a{index}=call i64 @memory(ptr @data,i32 {n})\n %b{index}=call i64 @original_memory(ptr @data,i32 {n})\n %eq{index}=icmp eq i64 %a{index},%b{index}\n %value{index}=icmp eq i64 %a{index},{expected}\n %ok{index}=and i1 %eq{index},%value{index}\n %all{index}=and i1 {},%ok{index}\n",if index==0 {"true".into()}else{format!("%all{}",index-1)}));
    }
    text.push_str(" %status=select i1 %all5,i32 0,i32 1\n ret i32 %status\n}\n");
    llvm_check(&text, true);
}

#[test]
fn poison_promises_on_a_reused_head_cannot_taint_defined_other_operands() {
    let mut m = llvm_parse::parse_module(include_str!("../fixtures/lsr_chain_poison.ll")).unwrap();
    let f = function(&m, "f");
    let layout = llvm_passes::x86_default_data_layout();
    let mut analysis = LoopRecurrences::new(&m, f, layout).unwrap();
    let header = analysis.loop_info().loops()[0].header();
    let counter = collect_counter_uses(&mut analysis, header).unwrap();
    let chains = collect_chains(&mut analysis, header, &counter.processed)
        .unwrap()
        .unwrap();
    assert!(chains.chains.iter().any(|c| c.profitable));
    let plan = ChainExpansionPlan::prepare(
        &mut analysis,
        &chains,
        &X86StrengthReductionPolicy::default(),
    )
    .unwrap();
    let inputs = ExpansionInputs::capture(analysis).unwrap();
    let before = stable(&m);
    let error = ExpressionExpander::new(&mut m, f, layout, &inputs)
        .unwrap()
        .apply_chains(&plan)
        .unwrap_err();
    assert!(matches!(error, ChainExpansionError::UnprovenDefinedness(_)));
    assert_eq!(stable(&m), before);
    llvm_check(&before, false);
}

#[test]
fn unfrozen_symbolic_increments_need_a_definedness_contract() {
    let source = SOURCE.replace("i64 noundef %stride", "i64 %stride");
    let mut m = llvm_parse::parse_module(&source).unwrap();
    let f = function(&m, "symbolic");
    let layout = llvm_passes::x86_default_data_layout();
    let mut analysis = LoopRecurrences::new(&m, f, layout).unwrap();
    let header = analysis.loop_info().loops()[0].header();
    let counter = collect_counter_uses(&mut analysis, header).unwrap();
    let chains = collect_chains(&mut analysis, header, &counter.processed)
        .unwrap()
        .unwrap();
    let plan = ChainExpansionPlan::prepare(
        &mut analysis,
        &chains,
        &X86StrengthReductionPolicy::default(),
    )
    .unwrap();
    let inputs = ExpansionInputs::capture(analysis).unwrap();
    let before = stable(&m);
    let error = ExpressionExpander::new(&mut m, f, layout, &inputs)
        .unwrap()
        .apply_chains(&plan)
        .unwrap_err();
    assert!(matches!(error, ChainExpansionError::UnprovenDefinedness(_)));
    assert_eq!(stable(&m), before);
}

#[test]
fn a_defined_power_of_two_stride_keeps_automatic_chains_and_executes_like_original() {
    use llparse::llvm_analysis::lsr_selection::SelectionOptions;
    let header = "define void @symbolic(ptr %base, i64 noundef %stride, i64 %n) {\nentry:";
    let source = SOURCE.replace(header, "define void @symbolic(ptr %base, i64 noundef %step, i64 %n) {\nentry:\n %stride = shl i64 %step, 2");
    assert_ne!(source, SOURCE);
    for max_states in [0, 100_000] {
        execution_comparison_source(&source, |m, f| {
            let report = llvm_passes::run_lsr_pipeline(
                m,
                f,
                llvm_passes::x86_default_data_layout(),
                &X86StrengthReductionPolicy::default(),
                SelectionOptions { max_states },
            )
            .unwrap();
            let solutions: Vec<_> = report
                .loops
                .iter()
                .filter_map(|l| l.formula_solution.as_ref())
                .collect();
            assert_eq!(
                solutions.iter().map(|s| s.chains).sum::<usize>(),
                1,
                "{report:?}"
            );
            assert_eq!(
                solutions.iter().map(|s| s.declined_chains).sum::<usize>(),
                0,
                "{report:?}"
            );
        });
    }
}

#[test]
fn automatic_and_default_pipeline_chains_execute_with_full_and_zero_search_budgets() {
    use llparse::llvm_analysis::lsr_selection::SelectionOptions;
    let layout = llvm_passes::x86_default_data_layout();
    for max_states in [0, 100_000] {
        for pipeline in [false, true] {
            execution_comparison(|m, f| {
                let options = SelectionOptions { max_states };
                let policy = X86StrengthReductionPolicy::default();
                if pipeline {
                    let report =
                        llvm_passes::run_lsr_pipeline(m, f, layout, &policy, options).unwrap();
                    let chains: usize = report
                        .loops
                        .iter()
                        .filter_map(|l| l.formula_solution.as_ref())
                        .map(|s| s.chains)
                        .sum();
                    assert_eq!(
                        chains,
                        1,
                        "{}: {report:?}",
                        m.name(m.function(f).unwrap().value).unwrap().unwrap()
                    );
                } else {
                    let header = LoopRecurrences::new(m, f, layout)
                        .unwrap()
                        .loop_info()
                        .loops()[0]
                        .header();
                    let report = llvm_passes::apply_lsr_solution_in_loop(
                        m, header, layout, &policy, options,
                    )
                    .unwrap();
                    assert_eq!(report.chains, 1, "{report:?}");
                    assert_eq!(report.declined_chains, 0);
                }
            });
        }
    }
}

/// Python's `_generate_chain` asks for no proof that a link's step is defined, and starts the
/// links from the head's operand as the solution rewrote it: the chain below a head that carried
/// a promise (`mul nsw`) is expanded from the rewritten, unflagged head. A chain whose links
/// would not preserve the original values is still declined, and the ordinary solution rebuilt.
#[test]
fn chains_start_from_the_rewritten_head_and_declines_rebuild_the_ordinary_solution() {
    use llparse::llvm_analysis::lsr_selection::SelectionOptions;
    let poison = include_str!("../fixtures/lsr_chain_poison.ll");
    // Make successful execution return zero after checking the defined stores.
    let poison = poison.replace(
        "ret i32 %sum",
        "%ok=icmp eq i32 %sum,8\n %status=select i1 %ok,i32 0,i32 1\n ret i32 %status",
    );
    for max_states in [0, 100_000] {
        let mut m = llvm_parse::parse_module(&poison).unwrap();
        let f = function(&m, "f");
        let layout = llvm_passes::x86_default_data_layout();
        let header = LoopRecurrences::new(&m, f, layout)
            .unwrap()
            .loop_info()
            .loops()[0]
            .header();
        let report = llvm_passes::apply_lsr_solution_in_loop(
            &mut m,
            header,
            layout,
            &X86StrengthReductionPolicy::default(),
            SelectionOptions { max_states },
        )
        .unwrap();
        assert_eq!(report.chains, 1);
        assert_eq!(report.declined_chains, 0);
        assert_eq!(report.outcome, llvm_passes::SolutionOutcome::Applied);
        llvm_check(&stable(&m), true);
    }
    let source = SOURCE.replace("i64 noundef %stride", "i64 %stride");
    let mut m = llvm_parse::parse_module(&source).unwrap();
    let f = function(&m, "symbolic");
    let layout = llvm_passes::x86_default_data_layout();
    let header = LoopRecurrences::new(&m, f, layout)
        .unwrap()
        .loop_info()
        .loops()[0]
        .header();
    let report = llvm_passes::apply_lsr_solution_in_loop(
        &mut m,
        header,
        layout,
        &X86StrengthReductionPolicy::default(),
        SelectionOptions::default(),
    )
    .unwrap();
    assert_eq!(report.chains, 0);
    assert_eq!(report.declined_chains, 1);
    llvm_check(&stable(&m), false);
}

#[test]
fn combined_application_rejects_overlapping_chain_and_ordinary_slots() {
    use llparse::llvm_analysis::{
        lsr_fixups::group_fixups, lsr_formula::initial_formula, lsr_uses::classify_counter_uses,
    };
    use llparse::llvm_passes::lsr_expand::{ApplicationError, ApplicationPlan};
    let mut m = llvm_parse::parse_module(SOURCE).unwrap();
    let f = function(&m, "linear");
    let layout = llvm_passes::x86_default_data_layout();
    let policy = X86StrengthReductionPolicy::default();
    let mut analysis = LoopRecurrences::new(&m, f, layout).unwrap();
    let header = analysis.loop_info().loops()[0].header();
    let counter = collect_counter_uses(&mut analysis, header).unwrap();
    let collection = collect_chains(&mut analysis, header, &counter.processed)
        .unwrap()
        .unwrap();
    let chains = ChainExpansionPlan::prepare(&mut analysis, &collection, &policy).unwrap();
    let uses = classify_counter_uses(&mut analysis, header, &counter.uses).unwrap();
    let groups = group_fixups(&mut analysis, header, &uses, &policy).unwrap();
    let selected: Vec<_> = groups
        .groups
        .into_iter()
        .map(|g| {
            let formula = initial_formula(&mut analysis, header, &g.expression).unwrap();
            (g, formula)
        })
        .collect();
    let ordinary = ApplicationPlan::prepare(&mut analysis, header, &selected, &policy).unwrap();
    let inputs = ExpansionInputs::capture(analysis).unwrap();
    let before = stable(&m);
    let error = ExpressionExpander::new(&mut m, f, layout, &inputs)
        .unwrap()
        .apply_with_chains(&ordinary, &chains)
        .unwrap_err();
    assert_eq!(error, ApplicationError::ConflictingFixups);
    assert_eq!(stable(&m), before);
}

#[test]
fn retained_chain_registers_have_zero_marginal_cost_and_reject_foreign_arenas() {
    use llparse::llvm_analysis::{
        lsr_candidates::{CandidateInputs, CandidatePlan},
        lsr_fixups::group_fixups,
        lsr_selection::{SelectionOptions, select_formulas},
        lsr_uses::classify_counter_uses,
    };
    let m = llvm_parse::parse_module(SOURCE).unwrap();
    let f = function(&m, "linear");
    let layout = llvm_passes::x86_default_data_layout();
    let policy = X86StrengthReductionPolicy::default();
    let mut analysis = LoopRecurrences::new(&m, f, layout).unwrap();
    let header = analysis.loop_info().loops()[0].header();
    let counter = collect_counter_uses(&mut analysis, header).unwrap();
    let chains = collect_chains(&mut analysis, header, &counter.processed)
        .unwrap()
        .unwrap();
    let uses = classify_counter_uses(&mut analysis, header, &counter.uses).unwrap();
    let inputs = CandidateInputs::collect(&mut analysis, header, &uses).unwrap();
    let groups = group_fixups(&mut analysis, header, &uses, &policy).unwrap();
    let mut candidates = CandidatePlan::new(&mut analysis, &groups, inputs, &policy).unwrap();
    let options = SelectionOptions { max_states: 0 };
    let before = select_formulas(&mut analysis, &candidates, &policy, options)
        .unwrap()
        .unwrap();
    let register = chains
        .chains
        .iter()
        .find(|c| c.profitable)
        .unwrap()
        .increments[0]
        .increment
        .clone();
    candidates
        .set_chain_registers(&mut analysis, std::slice::from_ref(&register))
        .unwrap();
    let after = select_formulas(&mut analysis, &candidates, &policy, options)
        .unwrap()
        .unwrap();
    assert_eq!(after.indices(), before.indices());
    assert_eq!(after.cost().num_regs + 1, before.cost().num_regs);
    assert_eq!(after.cost().addrec_cost + 1, before.cost().addrec_cost);
    let mut foreign = LoopRecurrences::new(&m, f, layout).unwrap();
    assert!(
        candidates
            .set_chain_registers(&mut foreign, &[register])
            .is_err()
    );
    assert_eq!(candidates.chain_registers().len(), 1);
    while candidates
        .generate_next(&mut analysis, &policy)
        .unwrap()
        .is_some()
    {}
    assert!(candidates.set_chain_registers(&mut analysis, &[]).is_err());
}

#[test]
fn a_previously_dereferenced_flagged_head_keeps_chains_and_executes_like_original() {
    use llparse::llvm_analysis::lsr_selection::SelectionOptions;
    let source = include_str!("../fixtures/lsr_chain_consumed_head.ll");
    for max_states in [0, 100_000] {
        let mut m = llvm_parse::parse_module(source).unwrap();
        let f = function(&m, "memory");
        let report = llvm_passes::run_lsr_pipeline(
            &mut m,
            f,
            llvm_passes::x86_default_data_layout(),
            &X86StrengthReductionPolicy::default(),
            SelectionOptions { max_states },
        )
        .unwrap();
        let solution = report
            .loops
            .iter()
            .find_map(|l| l.formula_solution.as_ref())
            .unwrap();
        assert_eq!(solution.chains, 1, "{report:?}");
        assert_eq!(solution.declined_chains, 0, "{report:?}");
        let mut text = stable(&m);
        text.push_str(&source.replace("@memory(", "@original_memory("));
        let data = (0..4096)
            .map(|i| format!("i8 {}", (i * 13 + 7) % 251))
            .collect::<Vec<_>>()
            .join(",");
        text.push_str(&format!(
            "\n@data=global [4096 x i8] [{data}]\ndefine i32 @main(){{\nentry:\n"
        ));
        let mut index = 0;
        for stride in [0usize, 1, 3, 8] {
            for n in [1usize, 8, 9, 24] {
                let expected: usize = (0..n.next_multiple_of(8))
                    .map(|i| ((i * stride * 4 * 13 + 7) % 251) + ((i * 4 * 13 + 7) % 251))
                    .sum();
                text.push_str(&format!(" %a{index}=call i64 @memory(ptr @data,ptr @data,i64 {stride},i64 {n})\n %b{index}=call i64 @original_memory(ptr @data,ptr @data,i64 {stride},i64 {n})\n %eq{index}=icmp eq i64 %a{index},%b{index}\n %value{index}=icmp eq i64 %a{index},{expected}\n %ok{index}=and i1 %eq{index},%value{index}\n %all{index}=and i1 {},%ok{index}\n",if index==0 {"true".into()}else{format!("%all{}",index-1)}));
                index += 1;
            }
        }
        text.push_str(&format!(
            " %status=select i1 %all{},i32 0,i32 1\n ret i32 %status\n}}\n",
            index - 1
        ));
        llvm_check(&text, true);
    }
}
