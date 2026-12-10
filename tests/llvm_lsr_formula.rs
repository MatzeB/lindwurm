use llparse::llvm_analysis::{
    iv_users::collect_counter_uses,
    lsr_fixups::group_fixups,
    lsr_formula::{Formula, ScaledRegister, initial_formula},
    lsr_policy::X86StrengthReductionPolicy,
    lsr_registers::Registers,
    lsr_uses::classify_counter_uses,
    recurrence::{LoopRecurrences, RecurrenceError},
};
use llparse::llvm_ir::DataLayout;
use llparse::{llvm_parse, llvm_transform};
use num_bigint::BigInt;
use std::{
    collections::{HashMap, HashSet},
    num::NonZeroI64,
};
#[path = "../examples/support/fixups.rs"]
mod fixup_format;
#[path = "../examples/support/initial_formulas.rs"]
mod initial_formulas;
#[test]
fn initial_formulas_match_python_in_both_loop_orders_and_reconstruct_group_expressions() {
    let rows: Vec<_> = include_str!("fixtures/python_lsr_formulas.tsv")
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
                    let mut actual = fixup_format::rows(&analysis, &groups, &labels);
                    actual.extend(initial_formulas::formula_rows(&mut analysis, &groups).unwrap());
                    for group in &groups.groups {
                        let formula =
                            initial_formula(&mut analysis, header, &group.expression).unwrap();
                        assert!(formula.is_canonical());
                        assert!(
                            formula
                                .legal_for(
                                    &mut analysis,
                                    header,
                                    group,
                                    &X86StrengthReductionPolicy::default()
                                )
                                .unwrap()
                        );
                        let reconstructed = formula
                            .reconstruct(&mut analysis, header, group.expression.start.bits())
                            .unwrap()
                            .unwrap();
                        assert_eq!(
                            (
                                &reconstructed.start,
                                &reconstructed.step,
                                reconstructed.base
                            ),
                            (
                                &group.expression.start,
                                &group.expression.step,
                                group.expression.base
                            )
                        );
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

#[test]
fn canonicalization_preserves_reconstruction_and_register_multiplicity() {
    let module = llvm_parse::parse_module(include_str!("fixtures/lsr_registers.ll")).unwrap();
    let f = module
        .functions()
        .find(|(_, f)| module.name_str(f.value).unwrap() == Some("divisible"))
        .unwrap()
        .0;
    let mut analysis =
        LoopRecurrences::new(&module, f, llvm_transform::x86_default_data_layout()).unwrap();
    let header = analysis.loop_info().loops()[0].header();
    let iv = module
        .function(f)
        .unwrap()
        .blocks()
        .iter()
        .flat_map(|&b| module.block(b).unwrap().instructions())
        .find_map(|&i| {
            module
                .instruction(i)
                .unwrap()
                .result
                .filter(|&v| module.name_str(v).unwrap() == Some("iv"))
        })
        .unwrap();
    let recurrence = analysis.describe_any(header, iv).unwrap().unwrap();
    let mut registers = Registers::new(&mut analysis, header).unwrap();
    let c = registers.constant(64, 7).unwrap();
    let d = registers.constant(64, -11).unwrap();
    let samples = [
        Formula::default(),
        Formula {
            base_regs: vec![c.clone(), recurrence.clone(), c.clone(), d.clone()],
            base_offset: 3,
            unfolded_offset: -5,
            ..Default::default()
        },
        Formula {
            scaled: Some(ScaledRegister {
                scale: NonZeroI64::new(1).unwrap(),
                register: recurrence.clone(),
            }),
            ..Default::default()
        },
        Formula {
            base_regs: vec![recurrence.clone()],
            scaled: Some(ScaledRegister {
                scale: NonZeroI64::new(1).unwrap(),
                register: c.clone(),
            }),
            ..Default::default()
        },
        Formula {
            base_regs: vec![recurrence.clone()],
            scaled: Some(ScaledRegister {
                scale: NonZeroI64::new(-1).unwrap(),
                register: c.clone(),
            }),
            ..Default::default()
        },
    ];
    for mut formula in samples {
        let original = formula
            .reconstruct(&mut analysis, header, 64)
            .unwrap()
            .unwrap();
        let counts = formula.register_counts();
        formula.canonicalize();
        assert!(formula.is_canonical());
        assert_eq!(formula.register_counts(), counts);
        assert_eq!(formula.num_regs(), counts.values().sum());
        assert_eq!(
            formula
                .reconstruct(&mut analysis, header, 64)
                .unwrap()
                .unwrap(),
            original
        );
        let canonical = formula.clone();
        formula.canonicalize();
        assert_eq!(formula, canonical);
        if formula.unscale() {
            assert_eq!(formula.register_counts(), counts);
            assert_eq!(
                formula
                    .reconstruct(&mut analysis, header, 64)
                    .unwrap()
                    .unwrap(),
                original
            );
            assert!(!formula.unscale());
            formula.canonicalize();
            assert!(formula.is_canonical());
        }
    }
    let mut formula = Formula {
        base_regs: vec![c.clone(), d.clone(), recurrence.clone(), c.clone()],
        ..Default::default()
    };
    assert_eq!(formula.register_counts()[&c], 2);
    let reordered = Formula {
        base_regs: vec![c.clone(), recurrence.clone(), c.clone()],
        scaled: Some(ScaledRegister {
            scale: NonZeroI64::new(4).unwrap(),
            register: d.clone(),
        }),
        ..Default::default()
    };
    assert!(formula.has_same_registers(&reordered));
    assert!(reordered.has_same_registers(&formula));
    let fewer_c = Formula {
        base_regs: vec![c.clone(), recurrence.clone(), d.clone(), d.clone()],
        ..Default::default()
    };
    assert!(!formula.has_same_registers(&fewer_c));
    assert!(!fewer_c.has_same_registers(&formula));
    assert!(formula.references(&recurrence));
    assert_eq!(formula.delete_base_reg(1), Some(d));
    assert_eq!(formula.base_regs, vec![c.clone(), c, recurrence]);
    assert_eq!(formula.delete_base_reg(3), None);
    assert!(!formula.has_zero_end());
}

#[test]
fn initial_match_splits_opaque_loop_local_terms_and_local_pointer_bases() {
    let source = "declare i64 @unknown()\ndeclare ptr @unknown_ptr()\ndefine i64 @f(i64 %start, i1 %again) {\nentry:\n br label %loop\nloop:\n %iv = phi i64 [ %start, %entry ], [ %next, %loop ]\n %local = call i64 @unknown()\n %base = call ptr @unknown_ptr()\n %sum = add i64 %iv, %local\n %p = getelementptr i8, ptr %base, i64 %iv\n %next = add i64 %iv, 1\n br i1 %again, label %loop, label %exit\nexit:\n ret i64 %sum\n}";
    let module = llvm_parse::parse_module(source).unwrap();
    let f = module.functions().find(|(_, f)| !f.declaration).unwrap().0;
    let mut analysis =
        LoopRecurrences::new(&module, f, llvm_transform::x86_default_data_layout()).unwrap();
    let header = analysis.loop_info().loops()[0].header();
    for name in ["sum", "p"] {
        let value = module
            .function(f)
            .unwrap()
            .blocks()
            .iter()
            .flat_map(|&b| module.block(b).unwrap().instructions())
            .find_map(|&i| {
                module
                    .instruction(i)
                    .unwrap()
                    .result
                    .filter(|&v| module.name_str(v).unwrap() == Some(name))
            })
            .unwrap();
        let expression = analysis.describe_any(header, value).unwrap().unwrap();
        let formula = initial_formula(&mut analysis, header, &expression).unwrap();
        assert_eq!(formula.base_regs.len(), 1);
        let base = &formula.base_regs[0];
        let scaled = &formula.scaled.as_ref().unwrap().register;
        assert!(analysis.has_variant_terms(header, base).unwrap());
        assert!(!analysis.has_variant_terms(header, scaled).unwrap());
        assert!(!scaled.has_zero_step());
        assert!(base.has_zero_step());
        if name == "p" {
            assert_eq!(base.base, expression.base);
            assert_eq!(scaled.base, None);
        }
        assert_eq!(
            formula
                .reconstruct(&mut analysis, header, 64)
                .unwrap()
                .unwrap(),
            expression
        );
    }
}

#[test]
fn reconstruction_checks_context_widths_pointer_scaling_and_global_identity() {
    let source = "@g = internal global i8 0\ndefine void @f(ptr %base, i1 %again) {\nentry:\n br label %loop\nloop:\n br i1 %again, label %loop, label %exit\nexit:\n ret void\n}";
    let module = llvm_parse::parse_module(source).unwrap();
    let f = module.functions().next().unwrap().0;
    let mut analysis =
        LoopRecurrences::new(&module, f, llvm_transform::x86_default_data_layout()).unwrap();
    let header = analysis.loop_info().loops()[0].header();
    let pointer = analysis
        .describe_any(header, module.function(f).unwrap().arguments()[0])
        .unwrap()
        .unwrap();
    let formula = Formula {
        scaled: Some(ScaledRegister {
            scale: NonZeroI64::new(2).unwrap(),
            register: pointer.clone(),
        }),
        ..Default::default()
    };
    assert!(
        formula
            .reconstruct(&mut analysis, header, 64)
            .unwrap()
            .is_none()
    );
    let formula = Formula {
        base_regs: vec![pointer],
        ..Default::default()
    };
    assert!(
        formula
            .reconstruct(&mut analysis, header, 32)
            .unwrap()
            .is_none()
    );
    let mut other =
        LoopRecurrences::new(&module, f, llvm_transform::x86_default_data_layout()).unwrap();
    let foreign = Registers::new(&mut other, header)
        .unwrap()
        .constant(64, 0)
        .unwrap();
    let formula = Formula {
        base_regs: vec![foreign.clone()],
        ..Default::default()
    };
    assert_eq!(
        formula.reconstruct(&mut analysis, header, 64),
        Err(RecurrenceError::ForeignExpression)
    );
    assert_eq!(
        initial_formula(&mut analysis, header, &foreign),
        Err(RecurrenceError::ForeignExpression)
    );
    let global = module.globals().next().unwrap().1.value;
    let formula = Formula {
        base_global: Some(global),
        base_offset: i64::MAX,
        unfolded_offset: i64::MAX,
        ..Default::default()
    };
    let expression = formula
        .reconstruct(&mut analysis, header, 64)
        .unwrap()
        .unwrap();
    assert_eq!(expression.base, Some(global));
    assert_eq!(expression.start.constant().to_bigint(), BigInt::from(-2));
}

#[test]
fn legality_checks_offset_endpoints_and_unit_scale_fallback_without_costs() {
    use llparse::llvm_analysis::{lsr_fixups::FixupGroup, lsr_uses::UseKind};
    let module = llvm_parse::parse_module(include_str!("fixtures/lsr_registers.ll")).unwrap();
    let f = module
        .functions()
        .find(|(_, f)| module.name_str(f.value).unwrap() == Some("divisible"))
        .unwrap()
        .0;
    let mut analysis =
        LoopRecurrences::new(&module, f, llvm_transform::x86_default_data_layout()).unwrap();
    let header = analysis.loop_info().loops()[0].header();
    let c = Registers::new(&mut analysis, header)
        .unwrap()
        .constant(64, 7)
        .unwrap();
    let mut group = FixupGroup {
        expression: c.clone(),
        kind: UseKind::Basic,
        access: None,
        fixups: Vec::new(),
        min_offset: 0,
        max_offset: 0,
        all_fixups_outside_loop: true,
    };
    let mut formula = Formula {
        base_regs: vec![c.clone()],
        scaled: Some(ScaledRegister {
            scale: NonZeroI64::new(1).unwrap(),
            register: c.clone(),
        }),
        ..Default::default()
    };
    let policy = X86StrengthReductionPolicy::default();
    assert!(
        formula
            .legal_for(&mut analysis, header, &group, &policy)
            .unwrap()
    );
    formula.scaled.as_mut().unwrap().scale = NonZeroI64::new(2).unwrap();
    assert!(
        !formula
            .legal_for(&mut analysis, header, &group, &policy)
            .unwrap()
    );
    group.kind = UseKind::Address;
    assert!(
        formula
            .legal_for(&mut analysis, header, &group, &policy)
            .unwrap()
    );
    formula.base_offset = i64::from(i32::MAX);
    group.min_offset = 0;
    group.max_offset = 1;
    assert!(
        !formula
            .legal_for(&mut analysis, header, &group, &policy)
            .unwrap()
    );
    formula.base_offset = i64::MAX;
    assert!(
        !formula
            .legal_for(&mut analysis, header, &group, &policy)
            .unwrap()
    );
    group.min_offset = 0;
    group.max_offset = 0;
    formula.base_offset = 0;
    formula.scaled.as_mut().unwrap().scale = NonZeroI64::new(3).unwrap();
    assert!(
        !formula
            .legal_for(&mut analysis, header, &group, &policy)
            .unwrap()
    );
    formula.base_regs.clear();
    assert!(
        formula
            .legal_for(&mut analysis, header, &group, &policy)
            .unwrap()
    );
    group.kind = UseKind::IcmpZero;
    formula.base_regs.push(c);
    formula.scaled.as_mut().unwrap().scale = NonZeroI64::new(-1).unwrap();
    assert!(
        formula
            .legal_for(&mut analysis, header, &group, &policy)
            .unwrap()
    );
    formula.base_offset = 1;
    assert!(
        !formula
            .legal_for(&mut analysis, header, &group, &policy)
            .unwrap()
    );
    formula.scaled = None;
    formula.base_offset = i64::from(i32::MIN);
    assert!(
        !formula
            .legal_for(&mut analysis, header, &group, &policy)
            .unwrap()
    ); // Negated comparison immediate does not fit.
    formula.base_offset = i64::from(i32::MAX);
    assert!(
        formula
            .legal_for(&mut analysis, header, &group, &policy)
            .unwrap()
    );
}
