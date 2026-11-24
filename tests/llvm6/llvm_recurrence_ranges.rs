use llparse::llvm_analysis::recurrence::{
    LoopRecurrences, RecurrenceError, RecurrenceExpressions, ValueRange,
};
use llparse::llvm_ir::{BlockId, FunctionId, Module, ValueId};
use llparse::{llvm_parse, llvm_transform::x86_default_data_layout};
use num_bigint::BigInt;
use std::collections::HashSet;
fn function(module: &Module, name: &str) -> FunctionId {
    module
        .functions()
        .find(|(_, f)| module.name(f.value).unwrap() == Some(name))
        .unwrap()
        .0
}
fn block(module: &Module, function: FunctionId, name: &str) -> BlockId {
    *module
        .function(function)
        .unwrap()
        .blocks()
        .iter()
        .find(|&&b| module.name(module.block(b).unwrap().value).unwrap() == Some(name))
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
        .find(|&v| module.name(v).unwrap() == Some(name))
        .unwrap()
}
fn encode(range: Option<ValueRange>) -> String {
    range
        .map(|r| format!("{}:{}", r.low, r.high))
        .unwrap_or_else(|| "?".into())
}
fn contains(range: &ValueRange, value: i64) -> bool {
    range.low <= BigInt::from(value) && range.high >= BigInt::from(value)
}

#[test]
fn guarded_ranges_and_counts_match_reference_in_both_query_orders() {
    let rows: Vec<_> = include_str!("../fixtures/python_recurrence_ranges.tsv")
        .lines()
        .map(|line| line.split('\t').collect::<Vec<_>>())
        .collect();
    let files: HashSet<_> = rows.iter().map(|row| row[0]).collect();
    let mut checked = 0;
    let mut refinements = 0;
    for file in files {
        let source = std::fs::read_to_string(format!(
            "{}/tests/fixtures/{file}",
            env!("CARGO_MANIFEST_DIR")
        ))
        .unwrap();
        let module = llvm_parse::parse_module(&source).unwrap();
        for (f, data) in module.functions().filter(|(_, data)| !data.declaration) {
            let name = module.name(data.value).unwrap().unwrap();
            for reverse in [false, true] {
                let mut analysis =
                    LoopRecurrences::new(&module, f, x86_default_data_layout()).unwrap();
                let mut cases: Vec<_> = rows
                    .iter()
                    .filter(|row| row[0] == file && row[1] == name)
                    .collect();
                if reverse {
                    cases.reverse();
                }
                for row in cases {
                    let header = block(&module, f, row[2]);
                    let actual = match row[3] {
                        "count" => analysis
                            .max_backedge_count(header)
                            .unwrap()
                            .map(|n| n.to_string())
                            .unwrap_or_else(|| "?".into()),
                        "guard" => encode(
                            analysis
                                .entry_guards(header)
                                .unwrap()
                                .get(&value(&module, f, row[4]))
                                .cloned(),
                        ),
                        "value" | "counter" => {
                            let expression = analysis
                                .describe_any(header, value(&module, f, row[4]))
                                .unwrap()
                                .unwrap();
                            let form = if row[3] == "counter" {
                                analysis
                                    .expressions_mut()
                                    .recurrence(header, &expression.start, &expression.step)
                                    .unwrap()
                            } else {
                                expression.start
                            };
                            let signed = analysis.value_range(header, &form, true).unwrap();
                            let unsigned = analysis.value_range(header, &form, false).unwrap();
                            format!("{}\t{}", encode(signed), encode(unsigned))
                        }
                        _ => unreachable!(),
                    };
                    let expected = row[if row[3] == "count" { 4 } else { 5 }..].join("\t");
                    if row[..5] == ["recurrence_ranges.ll", "guarded", "loop", "value", "sext"] {
                        assert_eq!(expected, "-128:120\t?");
                        assert_eq!(actual, "0:96\t0:96");
                        refinements += 1;
                    } else {
                        assert_eq!(actual, expected, "{row:?} reverse={reverse}");
                    }
                    checked += 1;
                }
            }
        }
    }
    assert_eq!(checked, rows.len() * 2);
    assert_eq!(refinements, 2);
}

fn predicate(name: &str, lhs: u8, rhs: u8) -> bool {
    match name {
        "eq" => lhs == rhs,
        "ne" => lhs != rhs,
        "ult" => lhs < rhs,
        "ule" => lhs <= rhs,
        "ugt" => lhs > rhs,
        "uge" => lhs >= rhs,
        "slt" => (lhs as i8) < rhs as i8,
        "sle" => (lhs as i8) <= rhs as i8,
        "sgt" => (lhs as i8) > rhs as i8,
        "sge" => (lhs as i8) >= rhs as i8,
        _ => unreachable!(),
    }
}

#[test]
fn entry_guards_are_sound_for_all_eight_bit_inputs_predicates_and_branch_directions() {
    let mut narrowed = 0;
    for pred in [
        "eq", "ne", "ult", "ule", "ugt", "uge", "slt", "sle", "sgt", "sge",
    ] {
        for holds in [true, false] {
            for offset in [-128, -1, 0, 1, 127] {
                for bound in [-128, -1, 0, 1, 127] {
                    let (yes, no) = if holds {
                        ("preheader", "exit")
                    } else {
                        ("exit", "preheader")
                    };
                    let source = format!(
                        "define void @f(i8 %n) {{\nentry:\n%adjusted = add i8 %n, {offset}\n%guard = icmp {pred} i8 %adjusted, {bound}\nbr i1 %guard, label %{yes}, label %{no}\npreheader: br label %loop\nloop: br label %loop\nexit: ret void\n}}\n"
                    );
                    let module = llvm_parse::parse_module(&source).unwrap();
                    let f = function(&module, "f");
                    let header = block(&module, f, "loop");
                    let n = value(&module, f, "n");
                    let mut analysis =
                        LoopRecurrences::new(&module, f, x86_default_data_layout()).unwrap();
                    if let Some(range) = analysis.entry_guards(header).unwrap().get(&n) {
                        narrowed += 1;
                        for n in 0..=255_u8 {
                            if predicate(pred, n.wrapping_add(offset as u8), bound as u8) == holds {
                                assert!(
                                    contains(range, i64::from(n)),
                                    "{pred} holds={holds} offset={offset} bound={bound} n={n} range={range:?}"
                                );
                            }
                        }
                    }
                }
            }
        }
    }
    assert!(narrowed > 100);
}

#[test]
fn proven_backedge_counts_bound_independent_modular_execution() {
    let mut proven = 0;
    for pred in ["ne", "ult", "ule", "ugt", "uge", "slt", "sle", "sgt", "sge"] {
        for start in [0_u8, 1, 120, 250] {
            for step in [-7_i8, -1, 1, 7, 100] {
                for bound in [0_u8, 3, 127, 250] {
                    let source = format!(
                        "define void @f() {{\nentry: br label %loop\nloop:\n%iv = phi i8 [ {start}, %entry ], [ %next, %latch ]\n%go = icmp {pred} i8 %iv, {bound}\nbr i1 %go, label %latch, label %exit\nlatch:\n%next = add i8 %iv, {step}\nbr label %loop\nexit: ret void\n}}\n"
                    );
                    let module = llvm_parse::parse_module(&source).unwrap();
                    let f = function(&module, "f");
                    let mut analysis =
                        LoopRecurrences::new(&module, f, x86_default_data_layout()).unwrap();
                    let count = analysis
                        .max_backedge_count(block(&module, f, "loop"))
                        .unwrap();
                    if let Some(count) = count {
                        proven += 1;
                        let mut iv = start;
                        let mut seen = HashSet::new();
                        let mut iterations = 0;
                        while predicate(pred, iv, bound) {
                            assert!(
                                seen.insert(iv),
                                "proved a finite bound for a nonterminating counter: {source} count={count}"
                            );
                            iterations += 1;
                            iv = iv.wrapping_add(step as u8);
                        }
                        assert!(
                            count >= BigInt::from(iterations),
                            "{source} count={count} actual={iterations}"
                        );
                    }
                }
            }
        }
    }
    assert!(proven > 100);
}

#[test]
fn modular_quotient_mask_and_extension_bounds_contain_every_eight_bit_result() {
    let module = llvm_parse::parse_module("declare void @f(i8 %n)\n").unwrap();
    let f = function(&module, "f");
    let mut context = RecurrenceExpressions::new(&module, x86_default_data_layout());
    let n = context.unknown(value(&module, f, "n")).unwrap().unwrap();
    for divisor in 1..=255_u16 {
        let quotient = context.unsigned_divide(&n, divisor).unwrap().unwrap();
        for signed in [false, true] {
            if let Some(range) = context.value_range(&quotient, signed).unwrap() {
                for n in 0..=255_u16 {
                    let result = (n / divisor) as u8;
                    assert!(contains(
                        &range,
                        if signed {
                            i64::from(result as i8)
                        } else {
                            i64::from(result)
                        }
                    ));
                }
            }
        }
    }
    for mask in 0..=255_u16 {
        if let Some(form) = context.mask_contiguous(&n, mask).unwrap() {
            for signed in [false, true] {
                if let Some(range) = context.value_range(&form, signed).unwrap() {
                    for n in 0..=255_u16 {
                        let result = (n & mask) as u8;
                        assert!(contains(
                            &range,
                            if signed {
                                i64::from(result as i8)
                            } else {
                                i64::from(result)
                            }
                        ));
                    }
                }
            }
        }
    }
    let mut extended = n;
    for width in 9..8201 {
        extended = context.extend(&extended, true, width).unwrap();
    }
    assert_eq!(
        encode(context.value_range(&extended, true).unwrap()),
        "-128:127"
    );
    assert!(context.value_range(&extended, false).unwrap().is_none());
    let wide = context
        .constant(257, (BigInt::from(1) << 256) + 123)
        .unwrap();
    let unsigned = context.value_range(&wide, false).unwrap().unwrap();
    assert_eq!(unsigned.low, (BigInt::from(1) << 256) + 123);
    assert_eq!(unsigned.low, unsigned.high);
}

#[test]
fn guard_refinement_of_a_masked_extension_is_independently_sound() {
    let module =
        llvm_parse::parse_module(include_str!("../fixtures/recurrence_ranges.ll")).unwrap();
    let f = function(&module, "guarded");
    let header = block(&module, f, "loop");
    let mut analysis = LoopRecurrences::new(&module, f, x86_default_data_layout()).unwrap();
    let expression = analysis
        .describe(header, value(&module, f, "sext"))
        .unwrap()
        .unwrap();
    for signed in [false, true] {
        let range = analysis
            .value_range(header, &expression.start, signed)
            .unwrap()
            .unwrap();
        assert_eq!(encode(Some(range.clone())), "0:96");
        for n in 1..=100_i64 {
            assert!(contains(&range, n & 248));
        }
    }
    let mut foreign = RecurrenceExpressions::new(&module, x86_default_data_layout());
    let foreign = foreign.constant(8, 0).unwrap();
    assert_eq!(
        analysis.value_range(header, &foreign, false),
        Err(RecurrenceError::ForeignExpression)
    );
}

#[test]
fn overshooting_counters_and_bypassable_exit_tests_do_not_prove_finite_bounds() {
    let source = include_str!("../fixtures/recurrence_range_bugs.ll");
    let module = llvm_parse::parse_module(source).unwrap();
    for name in ["overshoot", "bypass"] {
        let f = function(&module, name);
        let header = block(&module, f, "loop");
        let mut analysis = LoopRecurrences::new(&module, f, x86_default_data_layout()).unwrap();
        assert_eq!(analysis.max_backedge_count(header).unwrap(), None);
        let expression = analysis
            .describe(header, value(&module, f, "iv"))
            .unwrap()
            .unwrap();
        let recurrence = analysis
            .expressions_mut()
            .recurrence(header, &expression.start, &expression.step)
            .unwrap();
        assert_eq!(
            analysis.value_range(header, &recurrence, false).unwrap(),
            None
        );
    }
    let control = llvm_parse::parse_module(&source.replace("250", "200")).unwrap();
    let f = function(&control, "overshoot");
    let header = block(&control, f, "loop");
    let mut analysis = LoopRecurrences::new(&control, f, x86_default_data_layout()).unwrap();
    assert_eq!(analysis.max_backedge_count(header).unwrap(), Some(2.into()));
}

#[test]
fn vectors_and_pointer_ranges_decline_without_inventing_integer_bounds() {
    let module = llvm_parse::parse_module("define <2 x i64> @f(<2 x i8> %vector, ptr %pointer) {\nentry:\n %bad = sext <2 x i8> %vector to <2 x i64>\n ret <2 x i64> %bad\n}\n").unwrap();
    let f = function(&module, "f");
    let mut context = RecurrenceExpressions::new(&module, x86_default_data_layout());
    assert!(context.unknown(value(&module, f, "bad")).unwrap().is_none());
    let pointer = context
        .unknown(value(&module, f, "pointer"))
        .unwrap()
        .unwrap();
    assert_eq!(context.value_range(&pointer, false).unwrap(), None);
}

#[test]
fn opaque_instruction_bounds_cover_masks_extensions_shifts_quotients_or_and_phis() {
    let source = "define i64 @f(i8 %n, i1 %choose) {\nentry:\n%mask = and i8 %n, 15\n%negative = and i8 %n, -8\n%shift = lshr i8 %n, 3\n%divide = udiv i8 %n, 7\n%or = or i8 %mask, %shift\n%zext = zext i8 %n to i64\n%sext = sext i8 %n to i64\nbr i1 %choose, label %left, label %right\nleft: br label %merge\nright: br label %merge\nmerge:\n%phi = phi i8 [ %mask, %left ], [ %shift, %right ]\nret i64 %sext\n}\n";
    let module = llvm_parse::parse_module(source).unwrap();
    let f = function(&module, "f");
    let mut context = RecurrenceExpressions::new(&module, x86_default_data_layout());
    for name in [
        "mask", "negative", "shift", "divide", "or", "zext", "sext", "phi",
    ] {
        let opaque = context.unknown(value(&module, f, name)).unwrap().unwrap();
        let bits = if name.ends_with("ext") { 64 } else { 8 };
        for signed in [false, true] {
            let range = context.value_range(&opaque, signed).unwrap().unwrap();
            for n in 0..=255_i64 {
                let result = match name {
                    "mask" | "phi" => n & 15,
                    "negative" => n & 248,
                    "shift" => n >> 3,
                    "divide" => n / 7,
                    "or" => (n & 15) | (n >> 3),
                    "zext" => n,
                    "sext" => i64::from(n as i8),
                    _ => unreachable!(),
                };
                let mut results = vec![BigInt::from(result)];
                if name == "phi" {
                    results.push(BigInt::from(n >> 3));
                }
                for mut result in results {
                    if !signed && result < BigInt::from(0) {
                        result += BigInt::from(1) << bits;
                    }
                    if signed && result >= BigInt::from(1) << (bits - 1) {
                        result -= BigInt::from(1) << bits;
                    }
                    assert!(
                        range.low <= result && result <= range.high,
                        "{name} n={n} signed={signed} range={range:?} result={result}"
                    );
                }
            }
        }
    }
}
