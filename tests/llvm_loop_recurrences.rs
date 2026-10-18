use llparse::llvm_analysis::recurrence::{
    Expression, Linear, LoopRecurrences, RecurrenceError as E, RecurrenceExpressions, Term,
};
use llparse::llvm_ir::{BlockId, FunctionId, IrError, Module, Type, ValueId, ValueKind};
use llparse::{llvm_parse, llvm_passes::x86_default_data_layout};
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
            "recurrence_enclosing.ll",
            include_str!("fixtures/recurrence_enclosing.ll"),
        ),
        (
            "recurrence_minmax.ll",
            include_str!("fixtures/recurrence_minmax.ll"),
        ),
        (
            "recurrence_quotients.ll",
            include_str!("fixtures/recurrence_quotients.ll"),
        ),
        (
            "recurrence_products.ll",
            include_str!("fixtures/recurrence_products.ll"),
        ),
        (
            "recurrence_entries.ll",
            include_str!("fixtures/recurrence_entries.ll"),
        ),
        (
            "recurrence_expressions.ll",
            include_str!("fixtures/recurrence_expressions.ll"),
        ),
        (
            "recurrence_merges.ll",
            include_str!("fixtures/recurrence_merges.ll"),
        ),
        (
            "recurrence_invariants.ll",
            include_str!("fixtures/recurrence_invariants.ll"),
        ),
    ];
    let rows: Vec<Vec<&str>> = include_str!("fixtures/python_loop_recurrences.tsv")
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
    let different = include_str!("fixtures/recurrence_merges.ll")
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
        llvm_parse::parse_module(include_str!("fixtures/recurrence_expressions.ll")).unwrap();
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
        llvm_parse::parse_module(include_str!("fixtures/recurrence_minmax_truncation.ll")).unwrap();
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
