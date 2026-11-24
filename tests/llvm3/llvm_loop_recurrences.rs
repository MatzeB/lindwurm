use llparse::llvm_analysis::recurrence::{
    Expression, Linear, LoopRecurrences, RecurrenceError as E, RecurrenceExpressions, Term,
};
use llparse::llvm_ir::{BlockId, FunctionId, IrError, Module, Type, ValueId, ValueKind};
use llparse::{llvm_parse, llvm_transform::x86_default_data_layout};
use num_bigint::BigInt;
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
    module
        .function(function)
        .unwrap()
        .arguments()
        .iter()
        .copied()
        .chain(
            module
                .function(function)
                .unwrap()
                .blocks()
                .iter()
                .flat_map(|&b| {
                    module
                        .block(b)
                        .unwrap()
                        .instructions()
                        .iter()
                        .filter_map(|&i| module.instruction(i).unwrap().result)
                }),
        )
        .find(|&v| module.name(v).unwrap() == Some(name))
        .unwrap()
}
fn render_term(
    context: &RecurrenceExpressions<'_>,
    module: &Module,
    id: llparse::llvm_analysis::recurrence::TermId,
) -> String {
    use llparse::llvm_analysis::recurrence::Factor;
    match context.term(id).unwrap() {
        Term::Value(value) => module.name(*value).unwrap().unwrap_or("?").to_string(),
        Term::Extended {
            value,
            signed,
            bits,
            ..
        } => format!(
            "{}{bits}({})",
            if *signed { "s" } else { "u" },
            linear(context, module, value)
        ),
        Term::Recurrence {
            header,
            start,
            step,
        } => format!(
            "r{}({};{})",
            module
                .name(module.block(*header).unwrap().value)
                .unwrap()
                .unwrap(),
            linear(context, module, start),
            linear(context, module, step)
        ),
        Term::MinMax {
            kind,
            bits,
            operands,
        } => {
            let mut operands: Vec<_> = operands
                .iter()
                .map(|operand| linear(context, module, operand))
                .collect();
            operands.sort();
            format!("{}{}({})", kind.as_str(), bits, operands.join(","))
        }
        Term::Quotient { numerator, divisor } => {
            format!("q{}({})", divisor, linear(context, module, numerator))
        }
        Term::Product { bits, factors } => {
            let mut factors: Vec<_> = factors
                .iter()
                .map(|factor| match factor {
                    Factor::Term(term) => render_term(context, module, *term),
                    Factor::Sum(value) => format!("l({})", linear(context, module, value)),
                })
                .collect();
            factors.sort();
            format!("p{bits}({})", factors.join(","))
        }
    }
}
fn linear(context: &RecurrenceExpressions<'_>, module: &Module, form: &Linear) -> String {
    let mut terms: Vec<_> = form
        .terms()
        .iter()
        .map(|(term, coefficient)| format!("{}={coefficient}", render_term(context, module, *term)))
        .collect();
    terms.sort();
    format!("{}:{}:{}", form.bits(), form.constant(), terms.join(";"))
}

fn describe(
    context: &LoopRecurrences<'_>,
    module: &Module,
    header: BlockId,
    expression: &Expression,
) -> String {
    format!(
        "{}\t{}\t{}\t{}",
        context.has_variant_terms(header, expression).unwrap(),
        expression
            .base
            .and_then(|v| module.name(v).unwrap())
            .unwrap_or("-"),
        linear(context.expressions(), module, &expression.start),
        linear(context.expressions(), module, &expression.step)
    )
}

#[test]
fn symbolic_pointer_and_merged_recurrences_match_python_in_forward_and_reverse_query_order() {
    let cases = [
        (
            "recurrence_shifted.ll",
            include_str!("../fixtures/recurrence_shifted.ll"),
        ),
        (
            "recurrence_extensions.ll",
            include_str!("../fixtures/recurrence_extensions.ll"),
        ),
        (
            "recurrence_enclosing.ll",
            include_str!("../fixtures/recurrence_enclosing.ll"),
        ),
        (
            "recurrence_minmax.ll",
            include_str!("../fixtures/recurrence_minmax.ll"),
        ),
        (
            "recurrence_quotients.ll",
            include_str!("../fixtures/recurrence_quotients.ll"),
        ),
        (
            "recurrence_products.ll",
            include_str!("../fixtures/recurrence_products.ll"),
        ),
        (
            "recurrence_entries.ll",
            include_str!("../fixtures/recurrence_entries.ll"),
        ),
        (
            "recurrence_expressions.ll",
            include_str!("../fixtures/recurrence_expressions.ll"),
        ),
        (
            "recurrence_merges.ll",
            include_str!("../fixtures/recurrence_merges.ll"),
        ),
        (
            "recurrence_invariants.ll",
            include_str!("../fixtures/recurrence_invariants.ll"),
        ),
    ];
    let rows: Vec<Vec<&str>> = include_str!("../fixtures/python_loop_recurrences.tsv")
        .lines()
        .map(|line| line.split('\t').collect())
        .collect();
    let mut checked = 0;
    for (file, source) in cases {
        let module = llvm_parse::parse_module(source).unwrap();
        let before = format!("{module:?}");
        for (function, data) in module.functions().filter(|(_, f)| !f.declaration) {
            let name = module.name(data.value).unwrap().unwrap();
            for reverse in [false, true] {
                let mut analysis =
                    LoopRecurrences::new(&module, function, x86_default_data_layout()).unwrap();
                let mut inputs: Vec<_> = rows
                    .iter()
                    .filter(|row| row[0] == file && row[1] == name)
                    .collect();
                if reverse {
                    inputs.reverse();
                }
                for row in inputs {
                    let header = block(&module, function, row[2]);
                    let id = value(&module, function, row[3]);
                    let strict = analysis.describe(header, id).unwrap();
                    let expression = analysis.describe_any(header, id).unwrap().unwrap();
                    assert_eq!(
                        describe(&analysis, &module, header, &expression),
                        row[4..].join("\t"),
                        "{file} {name} {} reverse={reverse}",
                        row[3]
                    );
                    assert_eq!(strict.is_none(), row[4] == "true");
                    assert_eq!(
                        analysis.is_loop_invariant(header, &expression).unwrap(),
                        row[4] == "false" && expression.has_zero_step()
                    );

                    if let Some(strict) = strict {
                        assert_eq!(strict, expression);
                    }
                    checked += 1;
                }
            }
        }
        assert_eq!(format!("{module:?}"), before);
    }
    assert_eq!(checked, rows.len() * 2);
}

#[test]
fn conflicting_backedges_and_mutually_dependent_phis_remain_opaque() {
    let different = include_str!("../fixtures/recurrence_merges.ll")
        .replace("add i32 %stride, %iv", "add i32 %stride, 1");
    let mutual = "define void @f() { entry: br label %loop\nloop:\n %a = phi i64 [0, %entry], [%b, %loop]\n %b = phi i64 [1, %entry], [%a, %loop]\n br label %loop\n}\n";
    for (source, function_name, names) in [
        (different.as_str(), "merge", vec!["iv"]),
        (mutual, "f", vec!["a", "b"]),
    ] {
        let module = llvm_parse::parse_module(source).unwrap();
        let f = function(&module, function_name);
        let header = block(&module, f, "loop");
        let mut analysis = LoopRecurrences::new(&module, f, x86_default_data_layout()).unwrap();
        for name in names {
            let id = value(&module, f, name);
            assert_eq!(analysis.describe(header, id).unwrap(), None);
            let opaque = analysis.describe_any(header, id).unwrap().unwrap();
            assert!(analysis.has_variant_terms(header, &opaque).unwrap());
            assert!(opaque.has_zero_step());
        }
    }
}

#[test]
fn long_multi_instruction_updates_are_stack_safe_even_when_the_update_is_queried_first() {
    let length = 8192;
    let mut source = format!(
        "define void @f() {{\nentry:\n br label %loop\nloop:\n %iv = phi i64 [0, %entry], [%v{}, %loop]\n",
        length - 1
    );
    for index in 0..length {
        let operand = if index == 0 {
            "iv".to_string()
        } else {
            format!("v{}", index - 1)
        };
        source.push_str(&format!(" %v{index} = add i64 %{operand}, 1\n"));
    }
    source.push_str(" br label %loop\n}\n");
    let module = llvm_parse::parse_module(&source).unwrap();
    let f = function(&module, "f");
    let header = block(&module, f, "loop");
    let mut analysis = LoopRecurrences::new(&module, f, x86_default_data_layout()).unwrap();
    let update = analysis
        .describe(header, value(&module, f, &format!("v{}", length - 1)))
        .unwrap()
        .unwrap();
    assert_eq!(update.start.constant().to_bigint(), BigInt::from(length));
    assert_eq!(update.step.constant().to_bigint(), BigInt::from(length));
    let phi = analysis
        .describe(header, value(&module, f, "iv"))
        .unwrap()
        .unwrap();
    assert!(phi.start.is_zero());
    assert_eq!(phi.step.constant().to_bigint(), BigInt::from(length));
}

#[test]
fn handle_scope_missing_links_and_owned_handoff_have_explicit_contracts() {
    let mut module =
        llvm_parse::parse_module(include_str!("../fixtures/recurrence_expressions.ll")).unwrap();
    let f = function(&module, "f");
    let header = block(&module, f, "loop");
    let iv = value(&module, f, "iv");
    let entry = block(&module, f, "entry");
    let other = module
        .add_function_signature("other", Type::Void, false, true)
        .unwrap();
    let foreign_scope = module.add_argument(other, Type::Integer(64), None).unwrap();
    let mut analysis = LoopRecurrences::new(&module, f, x86_default_data_layout()).unwrap();
    assert_eq!(analysis.describe(entry, iv), Err(E::InvalidLoop(entry)));
    assert_eq!(
        analysis.describe(header, foreign_scope),
        Err(E::Ir(IrError::CrossFunction))
    );
    let root = analysis.describe(header, iv).unwrap().unwrap();
    let wrong_term = analysis
        .expressions_mut()
        .unknown(foreign_scope)
        .unwrap()
        .unwrap();
    let wrong_start = Expression {
        base: Some(iv),
        start: wrong_term,
        ..root.clone()
    };
    assert_eq!(
        analysis.has_variant_terms(header, &wrong_start),
        Err(E::Ir(IrError::CrossFunction))
    );

    let wrong_base = Expression {
        base: Some(foreign_scope),
        ..root.clone()
    };
    assert_eq!(
        analysis.has_variant_terms(header, &wrong_base),
        Err(E::Ir(IrError::CrossFunction))
    );

    let mut foreign_context = RecurrenceExpressions::new(&module, x86_default_data_layout());
    let foreign_form = foreign_context.unknown(iv).unwrap().unwrap();
    let bad = Expression {
        start: foreign_form,
        ..root.clone()
    };
    assert_eq!(
        analysis.has_variant_terms(header, &bad),
        Err(E::ForeignExpression)
    );
    let data = analysis.into_data();
    module.set_name(iv, Some("renamed".to_string())).unwrap();
    assert!(data.owns(&root.start));
    let ValueKind::Instruction(update) = module.value(value(&module, f, "first")).unwrap().kind
    else {
        panic!()
    };
    let slot = module.instruction(update).unwrap().operands()[0];
    module.clear_operand(slot).unwrap();
    let mut analysis = LoopRecurrences::new(&module, f, x86_default_data_layout()).unwrap();
    assert_eq!(
        analysis.describe(header, iv),
        Err(E::Ir(IrError::BrokenLink))
    );
}

#[test]
fn non_integral_pointer_casts_do_not_become_a_shared_invariant_integer() {
    let source = "target datalayout = \"e-p:64:64-p1:64:64-ni:1\"\ndefine i64 @f(ptr addrspace(1) %base, i1 %choose) {\nentry:\n br label %loop\nloop:\n %a = ptrtoint ptr addrspace(1) %base to i64\n %b = ptrtoint ptr addrspace(1) %base to i64\n %difference = sub i64 %a, %b\n %self = sub i64 %a, %a\n br i1 %choose, label %loop, label %exit\nexit:\n ret i64 %difference\n}\n";
    let module = llvm_parse::parse_module(source).unwrap();
    let f = function(&module, "f");
    let header = block(&module, f, "loop");
    let layout =
        llparse::llvm_ir::DataLayout::for_module_with_default(&module, x86_default_data_layout());
    let mut analysis = LoopRecurrences::new(&module, f, &layout).unwrap();
    let difference = value(&module, f, "difference");
    assert_eq!(analysis.describe(header, difference).unwrap(), None);
    let raw = analysis.describe_any(header, difference).unwrap().unwrap();
    assert_eq!(raw.start.terms().len(), 2);
    assert!(analysis.has_variant_terms(header, &raw).unwrap());
    assert!(!analysis.is_loop_invariant(header, &raw).unwrap());
    let same_integer = analysis
        .describe(header, value(&module, f, "self"))
        .unwrap()
        .unwrap();
    assert!(same_integer.is_constant());
    assert!(same_integer.start.is_zero());
}

#[test]
fn minmax_calls_require_actual_scalar_prototypes_and_expected_overloads() {
    for (declaration, call) in [
        (
            "declare i32 @llvm.smax.i32(i64,i64)",
            "call i32 @llvm.smax.i32(i64 %a,i64 %b)",
        ),
        (
            "declare i32 @llvm.smax.i32(i32,i32)",
            "call i32 @llvm.smax.i32(i64 %a,i64 %b)",
        ),
        (
            "declare i32 @llvm.smax.i32(i32,i32)",
            "call i32 (i32, ...) @llvm.smax.i32(i32 1,i32 2)",
        ),
        (
            "declare i64 @llvm.smax.unrecognized(i64,i64)",
            "call i64 @llvm.smax.unrecognized(i64 %a,i64 %b)",
        ),
    ] {
        let source = format!(
            "{declaration}\ndefine void @f(i64 %a,i64 %b,i1 %choose) {{ entry: br label %loop\nloop:\n %result = {call}\n br i1 %choose,label %loop,label %exit\nexit: ret void\n}}\n"
        );
        let module = llvm_parse::parse_module_unverified(&source).unwrap();
        let f = function(&module, "f");
        let header = block(&module, f, "loop");
        let mut analysis = LoopRecurrences::new(&module, f, x86_default_data_layout()).unwrap();
        assert_eq!(
            analysis
                .describe(header, value(&module, f, "result"))
                .unwrap(),
            None
        );
    }
}

#[test]
fn unrelated_calls_stay_opaque_without_requiring_unused_argument_links() {
    let source = "declare i32 @ordinary(i32,i32)\ndefine void @f(i1 %choose) {entry: br label %loop\nloop:\n %result = call i32 @ordinary(i32 1,i32 2)\n br i1 %choose,label %loop,label %exit\nexit: ret void\n}\n";
    let mut module = llvm_parse::parse_module(source).unwrap();
    let f = function(&module, "f");
    let header = block(&module, f, "loop");
    let result = value(&module, f, "result");
    let ValueKind::Instruction(id) = module.value(result).unwrap().kind else {
        panic!()
    };
    let slot = module
        .instruction(id)
        .unwrap()
        .call_operands()
        .unwrap()
        .arguments[0];
    module.clear_operand(slot).unwrap();
    let mut analysis = LoopRecurrences::new(&module, f, x86_default_data_layout()).unwrap();
    assert_eq!(analysis.describe(header, result).unwrap(), None);
    assert!(analysis.describe_any(header, result).unwrap().is_some());
}

#[test]
fn minmax_ir_description_keeps_the_narrow_value_as_one_operand() {
    let module =
        llvm_parse::parse_module(include_str!("../fixtures/recurrence_minmax_truncation.ll"))
            .unwrap();
    let f = function(&module, "f");
    let header = block(&module, f, "loop");
    let mut analysis = LoopRecurrences::new(&module, f, x86_default_data_layout()).unwrap();
    let outer = analysis
        .describe(header, value(&module, f, "outer"))
        .unwrap()
        .unwrap();
    assert_eq!(outer.ty, Type::Integer(8));
    let Term::MinMax { bits, operands, .. } = analysis
        .expressions()
        .term(outer.start.terms()[0].0)
        .unwrap()
    else {
        panic!()
    };
    assert_eq!(*bits, 8);
    assert!(operands.iter().all(|operand| operand.bits() == 8));
    let narrow = operands
        .iter()
        .find(|operand| !operand.is_constant())
        .unwrap();
    assert!(matches!(
        analysis.expressions().term(narrow.terms()[0].0).unwrap(),
        Term::MinMax { bits: 16, .. }
    ));
}

#[test]
fn direct_extended_queries_match_reference_and_proven_invariant_refinements_in_both_orders() {
    use std::collections::{HashMap, HashSet};
    let rows: Vec<_> = include_str!("../fixtures/python_extended_recurrences.tsv")
        .lines()
        .map(|line| line.split('\t').collect::<Vec<_>>())
        .collect();
    let refinements: HashMap<_, _> =
        include_str!("../fixtures/python_extended_recurrence_refinements.tsv")
            .lines()
            .map(|line| {
                let row: Vec<_> = line.split('\t').collect();
                (row[..6].to_vec(), row)
            })
            .collect();
    let files: HashSet<_> = rows.iter().map(|row| row[0]).collect();
    let mut checked = 0;
    let mut refined = 0;
    for file in files {
        let source = std::fs::read_to_string(format!(
            "{}/tests/fixtures/{file}",
            env!("CARGO_MANIFEST_DIR")
        ))
        .unwrap();
        let module = llvm_parse::parse_module(&source).unwrap();
        for (function, data) in module.functions().filter(|(_, data)| !data.declaration) {
            let name = module.name(data.value).unwrap().unwrap();
            for reverse in [false, true] {
                let mut analysis =
                    LoopRecurrences::new(&module, function, x86_default_data_layout()).unwrap();
                let mut queries: Vec<_> = rows
                    .iter()
                    .filter(|row| row[0] == file && row[1] == name)
                    .collect();
                if reverse {
                    queries.reverse();
                }
                for reference in queries {
                    let row = refinements.get(&reference[..6]).unwrap_or(reference);
                    let header = block(&module, function, row[2]);
                    let id = value(&module, function, row[3]);
                    let signed = row[4].parse().unwrap();
                    let bits = row[5].parse().unwrap();
                    let expression = analysis
                        .describe_extended_any(header, id, signed, bits)
                        .unwrap()
                        .unwrap();
                    assert_eq!(
                        describe(&analysis, &module, header, &expression),
                        row[6..].join("\t"),
                        "{file} {name} {} signed={signed} bits={bits} reverse={reverse}",
                        row[3]
                    );
                    let strict = analysis
                        .describe_extended(header, id, signed, bits)
                        .unwrap();
                    assert_eq!(strict.is_none(), row[6] == "true");
                    if let Some(strict) = strict {
                        assert_eq!(strict, expression);
                    }
                    if row != reference {
                        let normal = analysis.describe(header, id).unwrap().unwrap();
                        assert!(analysis.is_loop_invariant(header, &normal).unwrap());
                        assert!(normal.base.is_none());
                        refined += 1;
                    }
                    checked += 1;
                }
            }
        }
    }
    assert_eq!(checked, rows.len() * 2);
    assert_eq!(refined, refinements.len() * 2);
}

fn evaluate_extended_linear(
    context: &RecurrenceExpressions<'_>,
    form: &Linear,
    values: &[(ValueId, BigInt)],
) -> BigInt {
    use llparse::llvm_analysis::recurrence::{Factor, TermId};
    fn term(
        context: &RecurrenceExpressions<'_>,
        id: TermId,
        values: &[(ValueId, BigInt)],
    ) -> BigInt {
        match context.term(id).unwrap() {
            Term::Value(value) => values.iter().find(|(id, _)| id == value).unwrap().1.clone(),
            Term::Extended { value, signed, .. } => {
                let value_read = evaluate_extended_linear(context, value, values);
                if *signed {
                    value_read
                } else {
                    value_read & ((BigInt::from(1) << value.bits()) - 1)
                }
            }
            Term::Product { factors, .. } => {
                factors.iter().fold(BigInt::from(1), |result, factor| {
                    result
                        * match factor {
                            Factor::Term(id) => term(context, *id, values),
                            Factor::Sum(value) => evaluate_extended_linear(context, value, values),
                        }
                })
            }
            other => panic!("arithmetic extension test encountered an unsupported term {other:?}"),
        }
    }
    let result = form
        .terms()
        .iter()
        .fold(form.constant().to_bigint(), |result, (id, coefficient)| {
            result + coefficient.to_bigint() * term(context, *id, values)
        });
    let modulus = BigInt::from(1) << form.bits();
    let unsigned = result & (&modulus - 1);
    if unsigned >= (&modulus >> 1) {
        unsigned - modulus
    } else {
        unsigned
    }
}

#[test]
fn widened_flagged_arithmetic_agrees_with_defined_narrow_bitvector_execution() {
    let module =
        llvm_parse::parse_module(include_str!("../fixtures/recurrence_extensions.ll")).unwrap();
    let f = function(&module, "flagged");
    let header = block(&module, f, "loop");
    let mut analysis = LoopRecurrences::new(&module, f, x86_default_data_layout()).unwrap();
    let names = [
        "signed",
        "unsigned",
        "sum_wide",
        "sub_wide",
        "product_wide",
        "symbolic_wide",
        "shift_wide",
        "constant_wide",
    ];
    let expressions: Vec<_> = names
        .iter()
        .map(|name| {
            analysis
                .describe(header, value(&module, f, name))
                .unwrap()
                .unwrap()
        })
        .collect();
    let start_id = value(&module, f, "start");
    let stride_id = value(&module, f, "stride");
    let scale_id = value(&module, f, "scale");
    for start in [0_i64, 1, 7, 30] {
        for stride in [1_i64, 2, 3] {
            for scale in [0_i64, 2, 3] {
                let values = [
                    (start_id, start.into()),
                    (stride_id, stride.into()),
                    (scale_id, scale.into()),
                ];
                for iteration in 0..=31 {
                    let iv = start + iteration * stride;
                    if iv > 31 {
                        break;
                    } // Every checked nsw/nuw operation is defined.
                    for (index, expression) in expressions.iter().enumerate() {
                        if index == 7 && iv != 0 {
                            continue;
                        } // add nuw iv, 255.
                        let expected = match index {
                            0 | 1 => iv,
                            2 => iv + 3,
                            3 => iv - 2,
                            4 | 6 => iv * 4,
                            5 => iv * scale,
                            7 => 255,
                            _ => unreachable!(),
                        };
                        let result = evaluate_extended_linear(
                            analysis.expressions(),
                            &expression.start,
                            &values,
                        ) + BigInt::from(iteration)
                            * evaluate_extended_linear(
                                analysis.expressions(),
                                &expression.step,
                                &values,
                            );
                        assert_eq!(
                            result,
                            BigInt::from(expected),
                            "{} iv={iv} stride={stride} scale={scale}",
                            names[index]
                        );
                    }
                }
            }
        }
    }
    assert!(
        analysis
            .describe(header, value(&module, f, "wrong_wide"))
            .unwrap()
            .is_none()
    );
}

#[test]
fn bounded_extensions_preserve_signed_boundaries_and_unproved_decrements() {
    let module =
        llvm_parse::parse_module(include_str!("../fixtures/recurrence_extensions.ll")).unwrap();
    let f = function(&module, "bounded");
    let header = block(&module, f, "loop");
    let mut analysis = LoopRecurrences::new(&module, f, x86_default_data_layout()).unwrap();
    let names = ["signed", "unsigned", "product_wide", "complement_wide"];
    let expressions: Vec<_> = names
        .iter()
        .map(|name| {
            analysis
                .describe(header, value(&module, f, name))
                .unwrap()
                .unwrap()
        })
        .collect();
    for n in 0..=255_i64 {
        let mut iv = 3_i64;
        let mut iteration = 0;
        loop {
            for (index, expression) in expressions.iter().enumerate() {
                assert!(expression.start.is_constant() && expression.step.is_constant());
                let result = expression.start.constant().to_bigint()
                    + BigInt::from(iteration) * expression.step.constant().to_bigint();
                let expected = match index {
                    0 | 1 => iv,
                    2 => iv * 3,
                    3 => i64::from((iv as i8) ^ -1),
                    _ => unreachable!(),
                };
                assert_eq!(
                    result,
                    BigInt::from(expected),
                    "{} n={n} iteration={iteration}",
                    names[index]
                );
            }
            iv += 2;
            if iv >= (n & 15) {
                break;
            }
            iteration += 1;
        }
    }
    let f = function(&module, "sign_boundary");
    let header = block(&module, f, "loop");
    let mut analysis = LoopRecurrences::new(&module, f, x86_default_data_layout()).unwrap();
    let signed = analysis
        .describe_any(header, value(&module, f, "signed"))
        .unwrap()
        .unwrap();
    assert!(analysis.has_variant_terms(header, &signed).unwrap());
    let unsigned = analysis
        .describe(header, value(&module, f, "unsigned"))
        .unwrap()
        .unwrap();
    for iteration in 0..20_i64 {
        let iv = 120 + iteration;
        let values = [(value(&module, f, "iv"), BigInt::from(iv))];
        assert_eq!(
            evaluate_extended_linear(analysis.expressions(), &signed.start, &values),
            BigInt::from(iv as i8)
        );
        assert_eq!(
            unsigned.start.constant().to_bigint()
                + BigInt::from(iteration) * unsigned.step.constant().to_bigint(),
            BigInt::from(iv)
        );
    }
    let f = function(&module, "falling_bounded");
    let header = block(&module, f, "loop");
    let mut analysis = LoopRecurrences::new(&module, f, x86_default_data_layout()).unwrap();
    assert!(
        analysis
            .describe(header, value(&module, f, "signed"))
            .unwrap()
            .is_some()
    );
    assert!(
        analysis
            .describe(header, value(&module, f, "unsigned"))
            .unwrap()
            .is_none()
    );
    let f = function(&module, "flagged_falling");
    let header = block(&module, f, "loop");
    let mut analysis = LoopRecurrences::new(&module, f, x86_default_data_layout()).unwrap();
    let result = analysis
        .describe(header, value(&module, f, "unsigned"))
        .unwrap()
        .unwrap();
    assert_eq!(result.start.constant().to_bigint(), BigInt::from(100));
    assert_eq!(result.step.constant().to_bigint(), BigInt::from(-2));
}

#[test]
fn extended_reads_validate_width_scope_and_noop_contracts_and_reject_mutual_phis() {
    let module = llvm_parse::parse_module("define void @f(ptr %p) {\nentry: br label %loop\nloop:\n%a = phi i8 [ 0, %entry ], [ %an, %loop ]\n%b = phi i8 [ 0, %entry ], [ %bn, %loop ]\n%an = add nuw nsw i8 %b, 1\n%bn = add nuw nsw i8 %a, 2\nbr label %loop\n}\n").unwrap();
    let f = function(&module, "f");
    let header = block(&module, f, "loop");
    let a = value(&module, f, "a");
    let mut analysis = LoopRecurrences::new(&module, f, x86_default_data_layout()).unwrap();
    assert_eq!(
        analysis.describe_extended_any(header, a, true, 7),
        Err(E::InvalidExtension { from: 8, to: 7 })
    );
    assert_eq!(
        analysis.describe_extended_any(header, a, true, 0),
        Err(E::InvalidWidth(0))
    );
    assert!(
        analysis
            .describe_extended_any(header, value(&module, f, "p"), true, 64)
            .unwrap()
            .is_none()
    );
    for name in ["a", "b", "an", "bn"] {
        for signed in [true, false] {
            assert!(
                analysis
                    .describe_extended(header, value(&module, f, name), signed, 64)
                    .unwrap()
                    .is_none()
            );
        }
    }
    let ordinary = analysis.describe_any(header, a).unwrap();
    assert_eq!(
        analysis.describe_extended_any(header, a, true, 8).unwrap(),
        ordinary
    );
    assert_eq!(
        analysis.describe_extended_any(header, a, false, 8).unwrap(),
        ordinary
    );
    assert_eq!(
        analysis.describe_extended_any(block(&module, f, "entry"), a, true, 64),
        Err(E::InvalidLoop(block(&module, f, "entry")))
    );
}

#[test]
fn extended_long_flagged_updates_remain_iterative_and_query_order_independent() {
    let length = 8192;
    let mut source = format!(
        "define void @f() {{\nentry: br label %loop\nloop:\n%iv = phi i64 [ 0, %entry ], [ %v{}, %loop ]\n",
        length - 1
    );
    for index in 0..length {
        let operand = if index == 0 {
            "iv".into()
        } else {
            format!("v{}", index - 1)
        };
        source.push_str(&format!("%v{index} = add nsw i64 %{operand}, 1\n"));
    }
    source.push_str("br label %loop\n}\n");
    let module = llvm_parse::parse_module(&source).unwrap();
    let f = function(&module, "f");
    let header = block(&module, f, "loop");
    let mut analysis = LoopRecurrences::new(&module, f, x86_default_data_layout()).unwrap();
    let update_id = value(&module, f, &format!("v{}", length - 1));
    let update = analysis
        .describe_extended(header, update_id, true, 129)
        .unwrap()
        .unwrap();
    assert_eq!(update.start.constant().to_bigint(), BigInt::from(length));
    assert_eq!(update.step.constant().to_bigint(), BigInt::from(length));
    let phi = analysis
        .describe_extended(header, value(&module, f, "iv"), true, 129)
        .unwrap()
        .unwrap();
    assert!(phi.start.is_zero());
    assert_eq!(phi.step, update.step);
    assert!(
        analysis
            .describe_extended(header, update_id, false, 129)
            .unwrap()
            .is_none()
    );
    let normal = analysis.describe(header, update_id).unwrap().unwrap();
    assert_eq!(normal.start.constant().to_bigint(), BigInt::from(length));
    assert_eq!(normal.step.constant().to_bigint(), BigInt::from(length));
}

#[test]
fn shifted_integer_pointer_and_widened_chains_match_simultaneous_phi_execution() {
    let module =
        llvm_parse::parse_module(include_str!("../fixtures/recurrence_shifted.ll")).unwrap();
    let f = function(&module, "scalar");
    let header = block(&module, f, "loop");
    let mut analysis = LoopRecurrences::new(&module, f, x86_default_data_layout()).unwrap();
    let late = analysis
        .describe(header, value(&module, f, "late"))
        .unwrap()
        .unwrap();
    let current = analysis
        .describe(header, value(&module, f, "current"))
        .unwrap()
        .unwrap();
    for start in [0_i32, 1, -7, i32::MIN, i32::MAX] {
        for stride in [0_i32, 1, -1, 7, i32::MIN] {
            let values = [
                (value(&module, f, "start"), BigInt::from(start)),
                (value(&module, f, "stride"), BigInt::from(stride)),
            ];
            let (mut a, mut b) = (start, start.wrapping_add(stride));
            for iteration in 0..32 {
                for (expression, expected) in [(&late, a), (&current, b)] {
                    let computed = evaluate_extended_linear(
                        analysis.expressions(),
                        &expression.start,
                        &values,
                    ) + BigInt::from(iteration)
                        * evaluate_extended_linear(
                            analysis.expressions(),
                            &expression.step,
                            &values,
                        );
                    assert_eq!(
                        computed & ((BigInt::from(1) << 32) - 1),
                        BigInt::from(expected as u32)
                    );
                }
                (a, b) = (b, b.wrapping_add(stride));
            }
        }
    }
    let f = function(&module, "pointer");
    let header = block(&module, f, "loop");
    let mut analysis = LoopRecurrences::new(&module, f, x86_default_data_layout()).unwrap();
    let expressions: Vec<_> = ["late", "current", "address"]
        .iter()
        .map(|name| {
            analysis
                .describe(header, value(&module, f, name))
                .unwrap()
                .unwrap()
        })
        .collect();
    for expression in &expressions {
        assert_eq!(expression.base, Some(value(&module, f, "base")));
    }
    for stride in [0_i64, 1, -1, 8, i64::MAX] {
        let values = [(value(&module, f, "stride"), BigInt::from(stride))];
        let (mut a, mut b) = (0_u64, stride as u64);
        for iteration in 0..32 {
            for (expression, expected) in expressions.iter().zip([a, b, a.wrapping_add(3)]) {
                let computed =
                    evaluate_extended_linear(analysis.expressions(), &expression.start, &values)
                        + BigInt::from(iteration)
                            * evaluate_extended_linear(
                                analysis.expressions(),
                                &expression.step,
                                &values,
                            );
                assert_eq!(
                    computed & ((BigInt::from(1) << 64) - 1),
                    BigInt::from(expected)
                );
            }
            (a, b) = (b, b.wrapping_add(stride as u64));
        }
    }
    let f = function(&module, "chain");
    let header = block(&module, f, "loop");
    let mut analysis = LoopRecurrences::new(&module, f, x86_default_data_layout()).unwrap();
    let expressions: Vec<_> = ["late2", "late1", "current", "wide", "signed"]
        .iter()
        .map(|name| {
            analysis
                .describe(header, value(&module, f, name))
                .unwrap()
                .unwrap()
        })
        .collect();
    for start in [0_i64, 3, 7] {
        for stride in [0_i64, 1, 2, 5] {
            let values = [
                (value(&module, f, "start"), BigInt::from(start)),
                (value(&module, f, "stride"), BigInt::from(stride)),
            ];
            let (mut a, mut b, mut c) = (start, start + stride, start + 2 * stride);
            for iteration in 0..32 {
                if c + stride > 127 {
                    break;
                } // All NSW/NUW updates remain defined.
                for (expression, expected) in expressions.iter().zip([a, b, c, a, a]) {
                    let computed = evaluate_extended_linear(
                        analysis.expressions(),
                        &expression.start,
                        &values,
                    ) + BigInt::from(iteration)
                        * evaluate_extended_linear(
                            analysis.expressions(),
                            &expression.step,
                            &values,
                        );
                    assert_eq!(computed, BigInt::from(expected));
                }
                (a, b, c) = (b, c, c + stride);
            }
        }
    }
}

#[test]
fn shifted_phi_declines_bad_starts_multiple_edges_cycles_and_different_pointer_bases() {
    let module =
        llvm_parse::parse_module(include_str!("../fixtures/recurrence_shifted.ll")).unwrap();
    for (name, values) in [
        ("mismatch", vec!["late"]),
        ("multiple_backedges", vec!["late"]),
        ("zero_stride", vec!["late"]),
        ("mutual", vec!["a", "b"]),
    ] {
        let f = function(&module, name);
        let header = block(&module, f, "loop");
        let mut analysis = LoopRecurrences::new(&module, f, x86_default_data_layout()).unwrap();
        for name in values {
            assert!(
                analysis
                    .describe(header, value(&module, f, name))
                    .unwrap()
                    .is_none()
            );
        }
    }
    let module = llvm_parse::parse_module("define ptr @f(ptr %a, ptr %b, i1 %again) {\nentry:\n%future = getelementptr i8, ptr %b, i64 1\nbr label %loop\nloop:\n%late = phi ptr [ %a, %entry ], [ %current, %loop ]\n%current = phi ptr [ %future, %entry ], [ %next, %loop ]\n%next = getelementptr i8, ptr %current, i64 1\nbr i1 %again, label %loop, label %exit\nexit: ret ptr %late\n}\n").unwrap();
    let f = function(&module, "f");
    let header = block(&module, f, "loop");
    let late = value(&module, f, "late");
    let mut analysis = LoopRecurrences::new(&module, f, x86_default_data_layout()).unwrap();
    assert!(analysis.describe(header, late).unwrap().is_none());
    assert_eq!(
        analysis.describe_any(header, late).unwrap().unwrap().base,
        Some(late)
    );
}

#[test]
fn bounded_shifted_counters_widen_but_escaping_phis_keep_the_exit_value() {
    let module =
        llvm_parse::parse_module(include_str!("../fixtures/recurrence_shifted.ll")).unwrap();
    let f = function(&module, "bounded");
    let header = block(&module, f, "loop");
    let mut analysis = LoopRecurrences::new(&module, f, x86_default_data_layout()).unwrap();
    assert_eq!(analysis.max_backedge_count(header).unwrap(), Some(9.into()));
    for name in ["wide", "signed"] {
        let expression = analysis
            .describe(header, value(&module, f, name))
            .unwrap()
            .unwrap();
        for iteration in 0..10 {
            assert_eq!(
                expression.start.constant().to_bigint()
                    + BigInt::from(iteration) * expression.step.constant().to_bigint(),
                BigInt::from(iteration)
            );
        }
    }
    let escaped = value(&module, f, "escaped");
    let result = analysis
        .describe(header, value(&module, f, "result"))
        .unwrap()
        .unwrap();
    assert!(result.has_zero_step());
    assert_eq!(
        evaluate_extended_linear(
            analysis.expressions(),
            &result.start,
            &[(escaped, 9.into())]
        ),
        BigInt::from(9)
    );
    for signed in [true, false] {
        let read = analysis
            .describe_extended(header, escaped, signed, 17)
            .unwrap()
            .unwrap();
        assert!(read.has_zero_step());
        assert_eq!(
            evaluate_extended_linear(analysis.expressions(), &read.start, &[(escaped, 9.into())]),
            BigInt::from(9)
        );
    }
}

#[test]
fn long_shifted_phi_chains_remain_iterative_when_the_last_lag_is_queried_first() {
    let length = 2048;
    let mut source = "define void @f() {\nentry: br label %loop\nloop:\n".to_string();
    for index in 0..length {
        let update = if index + 1 == length {
            "current".to_string()
        } else {
            format!("late{}", index + 1)
        };
        source.push_str(&format!(
            "%late{index} = phi i32 [ {index}, %entry ], [ %{update}, %loop ]\n"
        ));
    }
    source.push_str(&format!("%current = phi i32 [ {length}, %entry ], [ %next, %loop ]\n%next = add nsw i32 %current, 1\nbr label %loop\n}}\n"));
    let module = llvm_parse::parse_module(&source).unwrap();
    let f = function(&module, "f");
    let header = block(&module, f, "loop");
    let mut analysis = LoopRecurrences::new(&module, f, x86_default_data_layout()).unwrap();
    let late = value(&module, f, "late0");
    let wide = analysis
        .describe_extended(header, late, true, 65)
        .unwrap()
        .unwrap();
    assert!(wide.start.is_zero());
    assert_eq!(wide.step.constant().to_bigint(), BigInt::from(1));
    let narrow = analysis.describe(header, late).unwrap().unwrap();
    assert!(narrow.start.is_zero());
    assert_eq!(narrow.step.constant().to_bigint(), BigInt::from(1));
}

#[test]
fn shared_backedge_dags_stay_linear_and_discard_provisional_descriptions() {
    // Expanding both operands repeatedly without a scoped cache visits 2^48
    // paths. The final cancellation still describes a simple +1 recurrence.
    let mut source = String::from(
        "define i64 @f() {\nentry:\n br label %loop\nloop:\n %iv = phi i64 [0, %entry], [%next, %loop]\n %v0 = add i64 %iv, 1\n",
    );
    for level in 1..=48 {
        source.push_str(&format!(
            " %v{level} = add i64 %v{}, %v{}\n",
            level - 1,
            level - 1
        ));
    }
    source.push_str(" %zero = sub i64 %v48, %v48\n %one = add i64 %iv, 1\n %next = add i64 %one, %zero\n %again = icmp ult i64 %next, 4\n br i1 %again, label %loop, label %exit\nexit:\n ret i64 %v48\n}\n");
    let m = llvm_parse::parse_module(&source).unwrap();
    m.verify().unwrap();
    let f = function(&m, "f");
    let h = block(&m, f, "loop");
    for reverse in [false, true] {
        let mut analysis = LoopRecurrences::new(&m, f, x86_default_data_layout()).unwrap();
        let mut queries = vec![
            ("iv", 0i64, 1i64),
            ("v0", 1, 1),
            ("v48", 1 << 48, 1 << 48),
            ("next", 1, 1),
        ];
        if reverse {
            queries.reverse();
        }
        for (name, start, step) in queries {
            let expression = analysis.describe(h, value(&m, f, name)).unwrap().unwrap();
            assert_eq!(
                expression.start.constant().to_bigint(),
                BigInt::from(start),
                "{name} reverse={reverse}"
            );
            assert_eq!(
                expression.step.constant().to_bigint(),
                BigInt::from(step),
                "{name} reverse={reverse}"
            );
            assert!(
                expression.start.is_constant() && expression.step.is_constant(),
                "{name} reverse={reverse}"
            );
        }
    }
}
