use llparse::hash::{HashMap, HashSet};
use llparse::llvm_analysis::{
    iv_users::collect_counter_uses,
    lsr_candidates::{
        CandidateInputs, CandidatePlan, GenerationError, GenerationOptions, GenerationStage,
    },
    lsr_fixups::{FixupGroup, FixupGroups, group_fixups},
    lsr_formula::Formula,
    lsr_policy::X86StrengthReductionPolicy,
    lsr_uses::{UseKind, classify_counter_uses},
    recurrence::{LoopRecurrences, RecurrenceError},
};
use llparse::llvm_ir::{BlockId, DataLayout, FunctionId, Module, Type, ValueId};
use llparse::{llvm_parse, llvm_transform};
use num_bigint::BigInt;
use num_traits::{ToPrimitive, Zero};
#[path = "../examples/support/local_candidates.rs"]
mod local_candidates;
#[path = "support/recurrence_eval.rs"]
mod recurrence_eval;
#[path = "../examples/support/recurrence.rs"]
mod recurrence_format;
// Frozen Python fixtures predate compare rescaling; replay that exact inventory.
fn inventory_plan(
    analysis: &mut LoopRecurrences<'_>,
    groups: &FixupGroups,
    inputs: CandidateInputs,
    policy: &X86StrengthReductionPolicy,
) -> Result<CandidatePlan, GenerationError> {
    CandidatePlan::new_with_options(
        analysis,
        groups,
        inputs,
        policy,
        GenerationOptions {
            compare_scales: false,
        },
    )
}
fn check_candidates(analysis: &mut LoopRecurrences<'_>, plan: &CandidatePlan) {
    let mut expected: HashMap<_, std::collections::BTreeSet<usize>> = HashMap::default();
    for (index, use_) in plan.uses().iter().enumerate() {
        for register in use_.formulas().iter().flat_map(Formula::registers) {
            expected.entry(register).or_default().insert(index);
        }
    }
    assert_eq!(expected.len(), plan.register_uses().registers().len());
    for register in plan.register_uses().registers() {
        assert_eq!(
            plan.register_uses().indices(register).unwrap(),
            &expected[register]
        );
    }
    for use_ in plan.uses() {
        let mut seen = Vec::new();
        for formula in use_.formulas() {
            assert!(formula.is_canonical());
            assert!(
                formula
                    .legal_for(
                        analysis,
                        plan.header(),
                        &use_.group,
                        &X86StrengthReductionPolicy::default()
                    )
                    .unwrap()
            );
            let reconstructed = formula
                .reconstruct(analysis, plan.header(), use_.group.expression.start.bits())
                .unwrap()
                .unwrap();
            let original = &use_.group.expression;
            if formula
                .registers()
                .any(|r| r.start.bits() > original.start.bits())
            {
                assert_eq!(reconstructed.base, original.base);
                for seed in [0, 1, 17, 389] {
                    for iteration in [0, 1, 23, u64::MAX] {
                        let mut eval = recurrence_eval::Evaluator::new(analysis, seed, iteration);
                        assert_eq!(
                            eval.expression(&reconstructed),
                            eval.expression(original),
                            "{formula:?}"
                        );
                    }
                }
            } else {
                assert_eq!(
                    (
                        &reconstructed.start,
                        &reconstructed.step,
                        reconstructed.base
                    ),
                    (&original.start, &original.step, original.base),
                    "{formula:?}"
                );
            }
            let key = formula.register_counts();
            assert!(!seen.contains(&key));
            seen.push(key);
        }
    }
}
#[test]
fn seven_stage_candidates_match_pinned_python_inventory_and_reconstruct() {
    let rows: Vec<_> = include_str!("fixtures/python_lsr_candidates.tsv")
        .lines()
        .map(|l| l.split('\t').collect::<Vec<_>>())
        .collect();
    let files: HashSet<_> = rows.iter().map(|r| r[0]).collect();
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
        let layout =
            DataLayout::for_module_with_default(&module, llvm_transform::x86_default_data_layout());
        llvm_transform::lower_scalar_geps_in_module(&mut module, &layout).unwrap();
        let before = format!("{module:?}");
        for (f, data) in module.functions().filter(|(_, f)| !f.declaration) {
            let fname = module.name_str(data.value).unwrap().unwrap();
            let mut labels = HashMap::default();
            for &block in data.blocks() {
                let name = module
                    .name_str(module.block(block).unwrap().value)
                    .unwrap()
                    .unwrap();
                for (i, &instruction) in module
                    .block(block)
                    .unwrap()
                    .instructions()
                    .iter()
                    .enumerate()
                {
                    labels.insert(instruction, (labels.len(), format!("{name}:{i}")));
                }
            }
            for reverse in [false, true] {
                let mut analysis = LoopRecurrences::new(&module, f, &layout).unwrap();
                let mut headers: Vec<_> = analysis
                    .loop_info()
                    .loops()
                    .iter()
                    .map(|l| l.header())
                    .collect();
                if reverse {
                    headers.reverse();
                }
                for header in headers {
                    let hname = module
                        .name_str(module.block(header).unwrap().value)
                        .unwrap()
                        .unwrap();
                    let raw = collect_counter_uses(&mut analysis, header).unwrap();
                    let classified =
                        classify_counter_uses(&mut analysis, header, &raw.uses).unwrap();
                    let before_classified = classified.clone();
                    let groups = group_fixups(
                        &mut analysis,
                        header,
                        &classified,
                        &X86StrengthReductionPolicy::default(),
                    )
                    .unwrap();
                    assert_eq!(classified, before_classified);
                    let inputs =
                        CandidateInputs::collect(&mut analysis, header, &classified).unwrap();
                    let mut actual = local_candidates::rows(
                        &mut analysis,
                        &groups,
                        inputs.clone(),
                        GenerationOptions {
                            compare_scales: false,
                        },
                    )
                    .unwrap();
                    let policy = X86StrengthReductionPolicy::default();
                    let mut plan = CandidatePlan::new_with_options(
                        &mut analysis,
                        &groups,
                        inputs,
                        &policy,
                        GenerationOptions {
                            compare_scales: false,
                        },
                    )
                    .unwrap();
                    loop {
                        check_candidates(&mut analysis, &plan);
                        if plan
                            .generate_next(&mut analysis, &policy)
                            .unwrap()
                            .is_none()
                        {
                            break;
                        }
                    }
                    let mut visited: Vec<_> = raw.processed.iter().map(|i| &labels[i]).collect();
                    visited.sort_by_key(|(position, _)| position);
                    let visited = visited
                        .iter()
                        .map(|(_, label)| label.as_str())
                        .collect::<Vec<_>>()
                        .join(",");
                    actual.push(format!(
                        "processed\t{}",
                        if visited.is_empty() { "-" } else { &visited }
                    ));
                    let expected: Vec<_> = rows
                        .iter()
                        .filter(|r| r[0] == file && r[1] == fname && r[2] == hname)
                        .map(|r| r[3..].join("\t"))
                        .collect();
                    assert_eq!(actual, expected, "{file} {fname} {hname} reverse={reverse}");
                    checked += expected.len();
                    let slots: Vec<_> = groups
                        .groups
                        .iter()
                        .flat_map(|g| g.fixups.iter().flat_map(|f| f.slots.iter().copied()))
                        .collect();
                    let original: Vec<_> = classified
                        .iter()
                        .flat_map(|u| u.operands.iter().map(|o| o.slot))
                        .collect();
                    assert_eq!(slots.len(), original.len());
                    assert_eq!(
                        slots.into_iter().collect::<HashSet<_>>(),
                        original.into_iter().collect::<HashSet<_>>()
                    );
                }
            }
        }
        assert_eq!(format!("{module:?}"), before);
    }
    assert_eq!(checked, rows.len() * 2);
}

fn function(module: &Module, name: &str) -> FunctionId {
    module
        .functions()
        .find(|(_, f)| module.name_str(f.value).unwrap() == Some(name))
        .unwrap()
        .0
}
fn named(module: &Module, f: FunctionId, name: &str) -> ValueId {
    let f = module.function(f).unwrap();
    f.arguments()
        .iter()
        .copied()
        .chain(f.blocks().iter().flat_map(|&b| {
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
fn prepared() -> Module {
    let mut module = llvm_parse::parse_module(include_str!("fixtures/lsr_candidates.ll")).unwrap();
    let layout =
        DataLayout::for_module_with_default(&module, llvm_transform::x86_default_data_layout());
    llvm_transform::lower_scalar_geps_in_module(&mut module, &layout).unwrap();
    module
}
fn collect(analysis: &mut LoopRecurrences<'_>, header: BlockId) -> (FixupGroups, CandidateInputs) {
    let raw = collect_counter_uses(analysis, header).unwrap();
    let uses = classify_counter_uses(analysis, header, &raw.uses).unwrap();
    let inputs = CandidateInputs::collect(analysis, header, &uses).unwrap();
    let groups = group_fixups(
        analysis,
        header,
        &uses,
        &X86StrengthReductionPolicy::default(),
    )
    .unwrap();
    (groups, inputs)
}
#[test]
fn candidate_reuse_discovers_scales_outside_negations_and_only_legal_symbols() {
    let module = prepared();
    let policy = X86StrengthReductionPolicy::default();
    let f = function(&module, "reuse");
    let mut analysis =
        LoopRecurrences::new(&module, f, llvm_transform::x86_default_data_layout()).unwrap();
    let header = analysis.loop_info().loops()[0].header();
    let (groups, inputs) = collect(&mut analysis, header);
    assert!(inputs.factors.contains(&8));
    assert!(inputs.factors.contains(&3));
    assert!(inputs.factors.contains(&-1));
    let original = groups.clone();
    let mut plan = inventory_plan(&mut analysis, &groups, inputs, &policy).unwrap();
    for expected in GenerationStage::ORDER
        .into_iter()
        .filter(|s| *s != GenerationStage::CompareScale)
    {
        assert_eq!(
            plan.generate_next(&mut analysis, &policy).unwrap(),
            Some(expected)
        );
        check_candidates(&mut analysis, &plan);
    }
    assert_eq!(groups, original);
    assert!(
        plan.uses()
            .iter()
            .any(|u| u.formulas().iter().any(|f| f.scale() == 8))
    );
    assert!(plan.uses().iter().any(|u| u.group.kind == UseKind::Special
        && u.group.all_fixups_outside_loop
        && u.formulas().iter().any(|f| f.scale() == -1)));
    for use_ in plan.uses() {
        let union: HashSet<_> = use_
            .formulas()
            .iter()
            .flat_map(Formula::registers)
            .collect();
        assert_eq!(union, use_.registers().iter().collect());
        assert_eq!(union.len(), use_.registers().len());
    }
    let sizes: Vec<_> = plan.uses().iter().map(|u| u.formulas().len()).collect();
    assert_eq!(plan.generate_next(&mut analysis, &policy).unwrap(), None);
    assert_eq!(
        sizes,
        plan.uses()
            .iter()
            .map(|u| u.formulas().len())
            .collect::<Vec<_>>()
    );

    let f = function(&module, "symbols");
    let mut analysis =
        LoopRecurrences::new(&module, f, llvm_transform::x86_default_data_layout()).unwrap();
    let header = analysis.loop_info().loops()[0].header();
    let (groups, inputs) = collect(&mut analysis, header);
    let mut plan = inventory_plan(&mut analysis, &groups, inputs, &policy).unwrap();
    while plan
        .generate_next(&mut analysis, &policy)
        .unwrap()
        .is_some()
    {
        check_candidates(&mut analysis, &plan);
    }
    let globals: Vec<_> = plan
        .uses()
        .iter()
        .flat_map(|u| u.formulas())
        .filter_map(|f| f.base_global)
        .collect();
    assert!(!globals.is_empty());
    assert!(
        globals
            .iter()
            .all(|&g| module.name_str(g).unwrap() == Some("g"))
    );
}

fn linear_value(
    analysis: &LoopRecurrences<'_>,
    form: &llparse::llvm_analysis::recurrence::Linear,
    values: &[(ValueId, u64)],
) -> BigInt {
    let mut sum = form.constant().to_bigint();
    for (term, c) in form.terms() {
        let llparse::llvm_analysis::recurrence::Term::Value(value) =
            analysis.expressions().term(*term).unwrap()
        else {
            panic!("scalar-only concrete fixture");
        };
        sum += c.to_bigint() * BigInt::from(values.iter().find(|(id, _)| id == value).unwrap().1);
    }
    sum & ((BigInt::from(1) << form.bits()) - BigInt::from(1))
}
fn execute_formula(
    analysis: &LoopRecurrences<'_>,
    formula: &Formula,
    iteration: u64,
    values: &[(ValueId, u64)],
    global_base: u64,
) -> u64 {
    let mut sum = BigInt::from(formula.base_offset) + formula.unfolded_offset;
    if formula.base_global.is_some() {
        sum += global_base;
    }
    for register in &formula.base_regs {
        sum += linear_value(analysis, &register.start, values)
            + BigInt::from(iteration) * linear_value(analysis, &register.step, values);
        if register.base.is_some() {
            sum += global_base;
        }
    }
    if let Some(scaled) = &formula.scaled {
        let r = &scaled.register;
        let base = if r.base.is_some() { global_base } else { 0 };
        sum += BigInt::from(scaled.scale.get())
            * (linear_value(analysis, &r.start, values)
                + BigInt::from(iteration) * linear_value(analysis, &r.step, values)
                + base);
    }
    (sum & ((BigInt::from(1) << 64u32) - BigInt::from(1)))
        .to_u64()
        .unwrap()
}
#[test]
fn every_address_candidate_matches_concrete_wrapping_llvm_arithmetic() {
    let module = prepared();
    let f = function(&module, "reuse");
    let mut analysis =
        LoopRecurrences::new(&module, f, llvm_transform::x86_default_data_layout()).unwrap();
    let header = analysis.loop_info().loops()[0].header();
    let (groups, inputs) = collect(&mut analysis, header);
    let mut plan = inventory_plan(
        &mut analysis,
        &groups,
        inputs,
        &X86StrengthReductionPolicy::default(),
    )
    .unwrap();
    while plan
        .generate_next(&mut analysis, &X86StrengthReductionPolicy::default())
        .unwrap()
        .is_some()
    {}
    let source = named(&module, f, "address");
    let use_ = plan
        .uses()
        .iter()
        .find(|u| u.group.fixups.iter().any(|f| f.operand == source))
        .unwrap();
    assert!(use_.formulas().len() > 50);
    for start in [0u64, 13, u64::MAX] {
        for invariant in [0u64, 11, u64::MAX] {
            for base in [0u64, 19, u64::MAX] {
                for iteration in [0u64, 1, 17, u64::MAX] {
                    let values = [
                        (named(&module, f, "start"), start),
                        (named(&module, f, "invariant"), invariant),
                    ];
                    let expected = base
                        .wrapping_add(
                            start
                                .wrapping_add(iteration.wrapping_mul(4))
                                .wrapping_mul(8),
                        )
                        .wrapping_add(invariant)
                        .wrapping_add(12);
                    for formula in use_.formulas() {
                        for fixup in &use_.group.fixups {
                            assert!(!fixup.post_increment);
                            assert_eq!(
                                execute_formula(&analysis, formula, iteration, &values, base)
                                    .wrapping_add(fixup.offset as u64),
                                expected
                            );
                        }
                    }
                }
            }
        }
    }
}

#[test]
fn wide_candidates_retain_high_constants_when_moving_immediates_would_lose_bits() {
    let module=llvm_parse::parse_module("define void @wide(i128 %start, i1 %again) {\nentry:\n br label %loop\nloop:\n br i1 %again, label %loop, label %exit\nexit:\n ret void\n}").unwrap();
    let f = function(&module, "wide");
    let mut analysis =
        LoopRecurrences::new(&module, f, llvm_transform::x86_default_data_layout()).unwrap();
    let header = analysis.loop_info().loops()[0].header();
    let mut expression = analysis
        .describe_any(header, named(&module, f, "start"))
        .unwrap()
        .unwrap();
    let high = (BigInt::from(1) << 100) + 7;
    let constant = analysis.expressions_mut().constant(128, high).unwrap();
    expression.start = analysis
        .expressions_mut()
        .add(&expression.start, &constant, 1)
        .unwrap();
    expression.step = analysis.expressions_mut().constant(128, 8).unwrap();
    let groups = FixupGroups {
        header,
        groups: vec![FixupGroup {
            expression,
            kind: UseKind::Address,
            access: Some(Type::Integer(8)),
            fixups: Vec::new(),
            min_offset: 1,
            max_offset: 2,
            all_fixups_outside_loop: false,
        }],
    };
    let mut plan = inventory_plan(
        &mut analysis,
        &groups,
        CandidateInputs {
            factors: vec![0, 1, -1, 2, 8],
            types: Vec::new(),
        },
        &X86StrengthReductionPolicy::default(),
    )
    .unwrap();
    while plan
        .generate_next(&mut analysis, &X86StrengthReductionPolicy::default())
        .unwrap()
        .is_some()
    {
        check_candidates(&mut analysis, &plan);
    }
    assert!(plan.uses()[0].formulas().len() > 1);
    assert!(
        plan.uses()[0]
            .formulas()
            .iter()
            .flat_map(Formula::registers)
            .any(|r| !r.start.constant().to_bigint().is_zero()
                && r.start.constant().to_bigint().bits() > 64)
    );
}

#[test]
fn candidate_plans_reject_foreign_expressions_stale_slots_and_invalid_offsets() {
    let module = prepared();
    let f = function(&module, "reuse");
    let mut analysis =
        LoopRecurrences::new(&module, f, llvm_transform::x86_default_data_layout()).unwrap();
    let header = analysis.loop_info().loops()[0].header();
    let (groups, inputs) = collect(&mut analysis, header);
    let policy = X86StrengthReductionPolicy::default();
    let mut bad = groups.clone();
    bad.groups[0].min_offset = 2;
    bad.groups[0].max_offset = 1;
    assert!(matches!(
        inventory_plan(&mut analysis, &bad, inputs.clone(), &policy),
        Err(GenerationError::InvalidOffsets)
    ));
    let mut bad = groups.clone();
    bad.groups[0].fixups[0].operand = named(&module, f, "start");
    assert!(matches!(
        inventory_plan(&mut analysis, &bad, inputs.clone(), &policy),
        Err(GenerationError::Recurrence(RecurrenceError::Ir(
            llparse::llvm_ir::IrError::BrokenLink
        )))
    ));
    let mut other =
        LoopRecurrences::new(&module, f, llvm_transform::x86_default_data_layout()).unwrap();
    let mut plan = inventory_plan(&mut analysis, &groups, inputs, &policy).unwrap();
    assert!(matches!(
        plan.generate_next(&mut other, &policy),
        Err(GenerationError::Recurrence(
            RecurrenceError::ForeignExpression
        ))
    ));
    while plan
        .generate_next(&mut analysis, &policy)
        .unwrap()
        .is_some()
    {}
    assert!(matches!(
        plan.generate_next(&mut other, &policy),
        Err(GenerationError::Recurrence(
            RecurrenceError::ForeignExpression
        ))
    ));
}

#[derive(Default)]
struct NoFreeTruncation(X86StrengthReductionPolicy);
impl llparse::llvm_analysis::lsr_policy::StrengthReductionPolicy for NoFreeTruncation {
    fn legal_addressing_mode(
        &self,
        m: &Module,
        a: Option<&Type>,
        mode: llparse::llvm_analysis::lsr_policy::AddressMode,
    ) -> Result<bool, llparse::llvm_ir::IrError> {
        self.0.legal_addressing_mode(m, a, mode)
    }
    fn scaling_factor_cost(
        &self,
        m: &Module,
        a: Option<&Type>,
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
    fn truncate_free(&self, _from: u32, _to: u32) -> bool {
        false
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
fn widening_requires_other_use_reuse_and_free_target_truncation() {
    let module = llvm_parse::parse_module(include_str!("fixtures/lsr_widening.ll")).unwrap();
    for name in ["shared", "unshared"] {
        let f = function(&module, name);
        let mut analysis =
            LoopRecurrences::new(&module, f, llvm_transform::x86_default_data_layout()).unwrap();
        let header = analysis.loop_info().loops()[0].header();
        let (groups, inputs) = collect(&mut analysis, header);
        assert!(inputs.types.contains(&8) && inputs.types.contains(&64));
        let policy = X86StrengthReductionPolicy::default();
        let mut plan = inventory_plan(&mut analysis, &groups, inputs, &policy).unwrap();
        for stage in GenerationStage::ORDER
            .into_iter()
            .filter(|s| *s != GenerationStage::CompareScale)
            .take_while(|stage| *stage != GenerationStage::Widen)
        {
            assert_eq!(
                plan.generate_next(&mut analysis, &policy).unwrap(),
                Some(stage)
            );
        }
        let sizes: Vec<_> = plan.uses().iter().map(|u| u.formulas().len()).collect();
        let mut denied = plan.clone();
        assert_eq!(
            denied
                .generate_next(&mut analysis, &NoFreeTruncation::default())
                .unwrap(),
            Some(GenerationStage::Widen)
        );
        assert_eq!(
            denied
                .uses()
                .iter()
                .map(|u| u.formulas().len())
                .collect::<Vec<_>>(),
            sizes
        );
        assert_eq!(
            plan.generate_next(&mut analysis, &policy).unwrap(),
            Some(GenerationStage::Widen)
        );
        check_candidates(&mut analysis, &plan);
        let mut added = 0;
        for (index, use_) in plan.uses().iter().enumerate() {
            for formula in &use_.formulas()[sizes[index]..] {
                added += 1;
                assert!(
                    formula
                        .registers()
                        .any(|r| r.start.bits() > use_.group.expression.start.bits())
                );
                assert!(formula.registers().any(|r| {
                    plan.uses()
                        .iter()
                        .enumerate()
                        .any(|(other, u)| other != index && u.registers().contains(r))
                }));
            }
        }
        if name == "shared" {
            assert!(added > 0);
        } else {
            assert_eq!(added, 0);
        }
    }
}

#[test]
fn cross_use_offsets_share_counters_through_folded_and_unfolded_offsets() {
    let mut module = llvm_parse::parse_module(include_str!("fixtures/lsr_cross_use.ll")).unwrap();
    let layout =
        DataLayout::for_module_with_default(&module, llvm_transform::x86_default_data_layout());
    llvm_transform::lower_scalar_geps_in_module(&mut module, &layout).unwrap();
    for name in ["offsets", "extremes"] {
        let f = function(&module, name);
        let mut analysis = LoopRecurrences::new(&module, f, &layout).unwrap();
        let header = analysis.loop_info().loops()[0].header();
        let (groups, inputs) = collect(&mut analysis, header);
        let policy = X86StrengthReductionPolicy::default();
        let mut plan = inventory_plan(&mut analysis, &groups, inputs, &policy).unwrap();
        assert_eq!(plan.header(), header);
        assert_eq!(plan.inputs().types, Vec::<u32>::new());
        for stage in GenerationStage::ORDER
            .into_iter()
            .filter(|s| *s != GenerationStage::CompareScale)
            .take_while(|stage| *stage != GenerationStage::CrossUseOffset)
        {
            assert_eq!(
                plan.generate_next(&mut analysis, &policy).unwrap(),
                Some(stage)
            );
        }
        let sizes: Vec<_> = plan.uses().iter().map(|u| u.formulas().len()).collect();
        let before_registers = plan.register_uses().registers().to_vec();
        assert_eq!(
            plan.generate_next(&mut analysis, &policy).unwrap(),
            Some(GenerationStage::CrossUseOffset)
        );
        check_candidates(&mut analysis, &plan);
        assert!(
            plan.register_uses()
                .registers()
                .starts_with(&before_registers)
        );
        assert!(
            plan.uses()
                .iter()
                .enumerate()
                .any(|(i, u)| u.formulas().len() > sizes[i])
        );
        if name == "offsets" {
            assert!(plan.uses().iter().enumerate().any(|(i, u)| {
                u.group.kind == UseKind::Address
                    && u.formulas()[sizes[i]..]
                        .iter()
                        .any(|f| f.scale() == 4 && f.base_offset != 0)
            }));
            assert!(plan.uses().iter().enumerate().any(|(i, u)| {
                u.group.kind == UseKind::Basic
                    && u.formulas()[sizes[i]..]
                        .iter()
                        .any(|f| f.unfolded_offset != 0)
            }));
        } else {
            let a = named(&module, f, "a");
            let b = named(&module, f, "b");
            let use_a = plan
                .uses()
                .iter()
                .find(|u| u.group.fixups.iter().any(|f| f.operand == a))
                .unwrap();
            let use_b = plan
                .uses()
                .iter()
                .find(|u| u.group.fixups.iter().any(|f| f.operand == b))
                .unwrap();
            assert!(
                use_a
                    .formulas()
                    .iter()
                    .any(|f| f.base_regs == vec![use_b.group.expression.clone()]
                        && f.unfolded_offset == 1)
            );
            for start in [0u64, 1, 1 << 63, u64::MAX] {
                for iteration in [0u64, 1, 23, u64::MAX] {
                    let values = [(named(&module, f, "start"), start)];
                    let expected = start.wrapping_add(iteration).wrapping_add(1 << 63);
                    for formula in use_a.formulas() {
                        assert_eq!(
                            execute_formula(&analysis, formula, iteration, &values, 0),
                            expected
                        );
                    }
                }
            }
        }
    }
}
