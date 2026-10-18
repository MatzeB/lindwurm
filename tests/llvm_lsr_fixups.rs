use llparse::llvm_analysis::{
    iv_users::collect_counter_uses,
    lsr_fixups::group_fixups,
    lsr_policy::{
        AddressMode, StrengthReductionPolicy, X86StrengthReductionPolicy, am_completely_folded,
        am_completely_folded_range,
    },
    lsr_registers::Registers,
    lsr_uses::{UseKind, classify_counter_uses},
    recurrence::{LoopRecurrences, RecurrenceError},
};
use llparse::llvm_ir::{DataLayout, Module, Type};
use llparse::{llvm_parse, llvm_passes};
use num_bigint::BigInt;
use std::collections::{HashMap, HashSet};
#[path = "../examples/support/fixups.rs"]
mod fixup_format;

#[test]
fn native_groups_match_python_helpers_in_both_loop_orders_without_changing_ir() {
    let rows: Vec<_> = include_str!("fixtures/python_lsr_fixups.tsv")
        .lines()
        .map(|l| l.split('\t').collect::<Vec<_>>())
        .collect();
    let files: HashSet<_> = rows.iter().map(|r| r[0]).collect();
    let mut checked = 0;
    for file in files {
        let mut module = llvm_parse::parse_module(
            &std::fs::read_to_string(format!(
                "{}/tests/fixtures/{file}",
                env!("CARGO_MANIFEST_DIR")
            ))
            .unwrap(),
        )
        .unwrap();
        let layout =
            DataLayout::for_module_with_default(&module, llvm_passes::x86_default_data_layout());
        llvm_passes::lower_scalar_geps_in_module(&mut module, &layout).unwrap();
        let before = format!("{module:?}");
        for (f, data) in module.functions().filter(|(_, f)| !f.declaration) {
            let fname = module.name(data.value).unwrap().unwrap();
            let mut labels = HashMap::new();
            for &block in data.blocks() {
                let name = module
                    .name(module.block(block).unwrap().value)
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
                        .name(module.block(header).unwrap().value)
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
                        .flat_map(|g| g.fixups.iter().map(|f| f.slot))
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

fn simple_module() -> Module {
    llvm_parse::parse_module("@local = internal global i8 0\n@external = external global i8\ndefine void @f(ptr %base, i1 %again) {\nentry:\n br label %loop\nloop:\n %p = phi ptr [ %base, %entry ], [ %next, %loop ]\n %next = getelementptr i8, ptr %p, i64 1\n br i1 %again, label %loop, label %exit\nexit:\n ret void\n}\n").unwrap()
}
#[test]
fn extracted_immediates_reconstruct_all_integer_widths_including_wide_high_bits() {
    let module = simple_module();
    let f = module.functions().next().unwrap().0;
    let mut analysis =
        LoopRecurrences::new(&module, f, llvm_passes::x86_default_data_layout()).unwrap();
    let header = analysis.loop_info().loops()[0].header();
    let mut registers = Registers::new(&mut analysis, header).unwrap();
    for bits in [1, 8, 32, 64, 128, 257] {
        let modulus = BigInt::from(1) << bits;
        for value in [
            BigInt::from(0),
            BigInt::from(7),
            BigInt::from(-1),
            BigInt::from(i64::MIN),
            (BigInt::from(1) << 80) + 7,
            BigInt::from(1) << 80,
            (&modulus >> 1) + 3,
        ] {
            let original = registers.constant(bits, value).unwrap();
            let (offset, rest) = registers.extract_immediate(&original).unwrap();
            let rebuilt = registers.add_constant(&rest, offset).unwrap();
            assert_eq!(rebuilt, original, "bits={bits} offset={offset}");
            if bits > 80 && original.start.constant().to_bigint() == (BigInt::from(1) << 80) + 7 {
                assert_eq!(offset, 7);
                assert_eq!(rest.start.constant().to_bigint(), BigInt::from(1) << 80);
            }
        }
    }
}
#[test]
fn pointer_register_operations_preserve_bases_and_reject_foreign_arenas() {
    let module = simple_module();
    let f = module.functions().next().unwrap().0;
    let mut analysis =
        LoopRecurrences::new(&module, f, llvm_passes::x86_default_data_layout()).unwrap();
    let header = analysis.loop_info().loops()[0].header();
    let base = module.function(f).unwrap().arguments()[0];
    let p = analysis.describe_any(header, base).unwrap().unwrap();
    let mut other =
        LoopRecurrences::new(&module, f, llvm_passes::x86_default_data_layout()).unwrap();
    let foreign = other.describe_any(header, base).unwrap().unwrap();
    let mut registers = Registers::new(&mut analysis, header).unwrap();
    assert_eq!(registers.unknown_value(&p).unwrap(), Some(base));
    assert_eq!(
        registers.check(&foreign),
        Err(RecurrenceError::ForeignExpression)
    );
    assert!(registers.multiply(&p, 2).unwrap().is_none());
    assert!(registers.add(&p, &p, 1).unwrap().is_none());
    let shifted = registers.add_constant(&p, 9).unwrap();
    assert_eq!(shifted.base, Some(base));
    let difference = registers.add(&shifted, &p, -1).unwrap().unwrap();
    assert_eq!(difference.ty, Type::Integer(64));
    assert_eq!(difference.base, None);
    assert_eq!(difference.start.constant().to_bigint(), BigInt::from(9));
    let narrow = registers.constant(32, 0).unwrap();
    assert!(registers.add(&p, &narrow, 1).unwrap().is_none());
}
#[test]
fn target_legality_checks_scales_symbols_signed_offsets_and_range_overflow() {
    let module = simple_module();
    let policy = X86StrengthReductionPolicy::default();
    let local = module
        .globals()
        .find(|(_, g)| module.name(g.value).unwrap() == Some("local"))
        .unwrap()
        .1
        .value;
    let external = module
        .globals()
        .find(|(_, g)| module.name(g.value).unwrap() == Some("external"))
        .unwrap()
        .1
        .value;
    for scale in [-2, -1, 0, 1, 2, 3, 4, 5, 8, 9, 16] {
        for base in [false, true] {
            for offset in [
                i64::MIN,
                i64::from(i32::MIN) - 1,
                i64::from(i32::MIN),
                0,
                i64::from(i32::MAX),
                i64::from(i32::MAX) + 1,
                i64::MAX,
            ] {
                let mode = AddressMode {
                    offset,
                    scale,
                    has_base_reg: base,
                    base_global: None,
                };
                let expected = i32::try_from(offset).is_ok()
                    && (matches!(scale, 0 | 1 | 2 | 4 | 8) || !base && matches!(scale, 3 | 5 | 9));
                assert_eq!(
                    policy.legal_addressing_mode(&module, None, mode).unwrap(),
                    expected
                );
                assert_eq!(
                    policy.scaling_factor_cost(&module, None, mode).unwrap(),
                    expected.then_some(u32::from(scale != 0))
                );
            }
        }
    }
    let mode = AddressMode {
        scale: 1,
        base_global: Some(local),
        ..Default::default()
    };
    assert!(policy.legal_addressing_mode(&module, None, mode).unwrap());
    for bad in [
        AddressMode {
            base_global: Some(external),
            ..mode
        },
        AddressMode { offset: 1, ..mode },
        AddressMode { scale: 2, ..mode },
    ] {
        assert!(!policy.legal_addressing_mode(&module, None, bad).unwrap());
    }
    let mode = AddressMode {
        has_base_reg: true,
        scale: -1,
        offset: 1,
        ..Default::default()
    };
    assert!(!am_completely_folded(&policy, &module, UseKind::IcmpZero, None, mode).unwrap());
    assert!(
        am_completely_folded(
            &policy,
            &module,
            UseKind::IcmpZero,
            None,
            AddressMode { offset: 0, ..mode }
        )
        .unwrap()
    );
    assert!(
        !am_completely_folded_range(
            &policy,
            &module,
            1..=2,
            UseKind::Address,
            None,
            AddressMode {
                offset: i64::MAX,
                ..Default::default()
            }
        )
        .unwrap()
    );
}

#[test]
fn grouped_address_offsets_reconstruct_original_pointer_reads_and_keep_exact_roles() {
    let mut module = llvm_parse::parse_module(include_str!("fixtures/lsr_fixups.ll")).unwrap();
    let layout =
        DataLayout::for_module_with_default(&module, llvm_passes::x86_default_data_layout());
    llvm_passes::lower_scalar_geps_in_module(&mut module, &layout).unwrap();
    let f = module.functions().next().unwrap().0;
    let mut analysis = LoopRecurrences::new(&module, f, &layout).unwrap();
    let header = analysis.loop_info().loops()[0].header();
    let raw = collect_counter_uses(&mut analysis, header).unwrap();
    let classified = classify_counter_uses(&mut analysis, header, &raw.uses).unwrap();
    let groups = group_fixups(
        &mut analysis,
        header,
        &classified,
        &X86StrengthReductionPolicy::default(),
    )
    .unwrap();
    let addresses: Vec<_> = groups
        .groups
        .iter()
        .filter(|g| g.kind == UseKind::Address)
        .collect();
    assert!(addresses.len() > 1); // A signed32 displacement span cannot cover all reads.
    assert!(
        addresses
            .iter()
            .any(|g| g.access.is_none() && g.fixups.len() > 1)
    );
    assert!(groups.groups.iter().any(|g| g.kind == UseKind::Basic)); // Stored pointer value.
    for group in &groups.groups {
        for fixup in &group.fixups {
            let original = &classified
                .iter()
                .find(|u| u.operands.iter().any(|o| o.slot == fixup.slot))
                .unwrap()
                .expression;
            assert_eq!(group.expression.base, original.base);
            assert!(original.start.terms().is_empty() && original.step.terms().is_empty());
            assert!(
                group.expression.start.terms().is_empty()
                    && group.expression.step.terms().is_empty()
            );
            for base in [0u64, 7, u64::MAX] {
                for iteration in [0u64, 1, 23, u64::MAX] {
                    let mask = (BigInt::from(1) << 64) - 1;
                    let expected = (BigInt::from(base)
                        + original.start.constant().to_bigint()
                        + BigInt::from(iteration) * original.step.constant().to_bigint())
                        & &mask;
                    let actual = (BigInt::from(base)
                        + group.expression.start.constant().to_bigint()
                        + BigInt::from(iteration) * group.expression.step.constant().to_bigint()
                        + fixup.offset)
                        & &mask;
                    assert_eq!(actual, expected);
                }
            }
        }
    }
    let mut invalid = classified.clone();
    let entry = module.function(f).unwrap().blocks()[0];
    invalid[0].header = entry;
    assert_eq!(
        group_fixups(
            &mut analysis,
            header,
            &invalid,
            &X86StrengthReductionPolicy::default()
        ),
        Err(RecurrenceError::InvalidLoop(entry))
    );
    let mut other = LoopRecurrences::new(&module, f, &layout).unwrap();
    invalid = classified.clone();
    invalid[0].expression = other
        .describe_any(header, invalid[0].counter_use.operand)
        .unwrap()
        .unwrap();
    assert_eq!(
        group_fixups(
            &mut analysis,
            header,
            &invalid,
            &X86StrengthReductionPolicy::default()
        ),
        Err(RecurrenceError::ForeignExpression)
    );
}
