use llparse::hash::{HashMap, HashSet};
use llparse::llvm_analysis::{
    lsr_registers::Registers,
    recurrence::{LoopRecurrences, RecurrenceError, Term},
};
use llparse::llvm_ir::{DataLayout, FunctionId, Module, Type, ValueId};
use llparse::{llvm_parse, llvm_transform};
use num_bigint::BigInt;
#[path = "../examples/support/extension_operations.rs"]
mod extension_operations;
#[path = "support/recurrence_eval.rs"]
mod recurrence_eval;
use recurrence_eval::{Evaluator, unsigned};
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
#[test]
fn any_extensions_match_python_and_constant_folds_in_both_loop_orders_and_preserve_low_bits() {
    let alternatives: HashMap<_, _> =
        include_str!("fixtures/python_lsr_extensions.refinements.tsv")
            .lines()
            .map(|r| {
                let fields: Vec<_> = r.split('\t').collect();
                (fields[..6].join("\t"), r.to_string())
            })
            .collect();
    let rows: Vec<_> = include_str!("fixtures/python_lsr_extensions.tsv")
        .lines()
        .map(|r| {
            let key = r.split('\t').take(6).collect::<Vec<_>>().join("\t");
            alternatives
                .get(&key)
                .map_or_else(|| r.to_string(), Clone::clone)
        })
        .collect();
    let files: HashSet<_> = rows.iter().map(|r| r.split('\t').next().unwrap()).collect();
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
        let original: HashSet<_> = module
            .functions()
            .flat_map(|(_, f)| {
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
            })
            .collect();
        let layout =
            DataLayout::for_module_with_default(&module, llvm_transform::x86_default_data_layout());
        llvm_transform::lower_scalar_geps_in_module(&mut module, &layout).unwrap();
        let before = format!("{module:?}");
        for (f, data) in module.functions().filter(|(_, f)| !f.declaration) {
            let fname = module.name_str(data.value).unwrap().unwrap();
            let values: Vec<_> = data
                .arguments()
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
                .filter(|v| original.contains(v))
                .collect();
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
                    let expected: Vec<_> = rows
                        .iter()
                        .filter_map(|r| {
                            let fields: Vec<_> = r.split('\t').collect();
                            (fields[0] == file && fields[1] == fname && fields[2] == hname)
                                .then(|| fields[3..].join("\t"))
                        })
                        .collect();
                    assert_eq!(
                        extension_operations::rows(&mut analysis, header, &values).unwrap(),
                        expected,
                        "{file} {fname} {hname} reverse={reverse}"
                    );
                    checked += expected.len();
                    for &value in &values {
                        let Some(expression) = analysis.describe_any(header, value).unwrap() else {
                            continue;
                        };
                        let narrow = expression.start.bits();
                        for bits in [narrow + 1, 2 * narrow, 2 * narrow + 1] {
                            let Some(extended) = Registers::new(&mut analysis, header)
                                .unwrap()
                                .any_extend(&expression, bits)
                                .unwrap()
                            else {
                                continue;
                            };
                            for seed in [0, 1, 17, 389] {
                                for iteration in [0, 1, 23, u64::MAX] {
                                    let mut eval = Evaluator::new(&analysis, seed, iteration);
                                    assert_eq!(
                                        unsigned(eval.expression(&extended), narrow),
                                        eval.expression(&expression),
                                        "{file} {fname} {hname} {bits}"
                                    );
                                }
                            }
                        }
                    }
                }
            }
        }
        assert_eq!(format!("{module:?}"), before);
    }
    assert_eq!(checked, rows.len() * 2);
    assert_eq!(alternatives.len(), 3);
}
#[test]
fn widening_choices_recover_truncated_values_and_keep_extension_signedness() {
    let module = llvm_parse::parse_module(include_str!("fixtures/lsr_extensions.ll")).unwrap();
    let f = function(&module, "extensions");
    let mut analysis =
        LoopRecurrences::new(&module, f, llvm_transform::x86_default_data_layout()).unwrap();
    let header = analysis.loop_info().loops()[0].header();
    let narrow = analysis
        .describe_any(header, named(&module, f, "truncated"))
        .unwrap()
        .unwrap();
    let recovered = Registers::new(&mut analysis, header)
        .unwrap()
        .any_extend(&narrow, 16)
        .unwrap()
        .unwrap();
    assert_eq!(recovered.start.terms().len(), 1);
    assert!(
        matches!(analysis.expressions().term(recovered.start.terms()[0].0).unwrap(),Term::Value(v) if *v==named(&module,f,"wide"))
    );
    for name in ["s", "z"] {
        let expression = analysis
            .describe_any(header, named(&module, f, name))
            .unwrap()
            .unwrap();
        let extended = Registers::new(&mut analysis, header)
            .unwrap()
            .any_extend(&expression, 32)
            .unwrap()
            .unwrap();
        assert!(
            matches!(analysis.expressions().term(extended.start.terms()[0].0).unwrap(),Term::Extended{signed,..} if *signed==(name=="s"))
        );
    }
    for name in ["product", "sum", "difference", "unknown_sum"] {
        let expression = analysis
            .describe_any(header, named(&module, f, name))
            .unwrap()
            .unwrap();
        let extended = Registers::new(&mut analysis, header)
            .unwrap()
            .any_extend(&expression, 16)
            .unwrap()
            .unwrap();
        for input in 0..256u32 {
            for wide in [0u32, 15, 128, 255, 65535] {
                let mut eval = Evaluator::new(&analysis, 0, 0);
                eval.values
                    .insert(named(&module, f, "input"), BigInt::from(input));
                eval.values
                    .insert(named(&module, f, "wide"), BigInt::from(wide));
                assert_eq!(
                    unsigned(eval.expression(&extended), 8),
                    eval.expression(&expression)
                );
            }
        }
    }
}
#[test]
fn extensions_validate_width_ownership_and_equal_start_step_roots() {
    let module = llvm_parse::parse_module(include_str!("fixtures/lsr_extensions.ll")).unwrap();
    let f = function(&module, "extensions");
    let mut analysis =
        LoopRecurrences::new(&module, f, llvm_transform::x86_default_data_layout()).unwrap();
    let header = analysis.loop_info().loops()[0].header();
    let mut other =
        LoopRecurrences::new(&module, f, llvm_transform::x86_default_data_layout()).unwrap();
    let foreign = Registers::new(&mut other, header)
        .unwrap()
        .constant(8, 0)
        .unwrap();
    let mut registers = Registers::new(&mut analysis, header).unwrap();
    assert_eq!(
        registers.any_extend(&foreign, 8),
        Err(RecurrenceError::ForeignExpression)
    );
    assert_eq!(
        registers.any_extend(&foreign, 0),
        Err(RecurrenceError::ForeignExpression)
    );
    for bits in [1u32, 8, 64, 128, 257] {
        let mut value = registers.constant(bits, -1).unwrap();
        value.step = value.start.clone();
        assert_eq!(
            registers.any_extend(&value, bits).unwrap(),
            Some(value.clone())
        );
        let extended = registers.any_extend(&value, bits * 2).unwrap().unwrap();
        assert_eq!(extended.start, extended.step);
        assert_eq!(extended.start.constant().to_bigint(), BigInt::from(-1));
        let truncated = registers.truncate(&extended, bits).unwrap().unwrap();
        assert_eq!(truncated, value);
    }
    let value = registers.constant(8, 0).unwrap();
    assert!(matches!(
        registers.any_extend(&value, 7),
        Err(RecurrenceError::InvalidExtension { .. })
    ));
    assert!(matches!(
        registers.any_extend(&value, 0),
        Err(RecurrenceError::InvalidWidth(0))
    ));
    assert!(matches!(
        registers.truncate(&value, 9),
        Err(RecurrenceError::InvalidExtension { .. })
    ));
    let mut bad = value;
    bad.ty = Type::Integer(16);
    assert!(registers.any_extend(&bad, 32).is_err());
}

#[test]
fn reusable_extensions_do_not_depend_on_the_use_entry_guard() {
    let source = "define i8 @guarded(i8 %arg, i1 %again) {\nentry:\n %sum = add i8 %arg, 70\n %inrange = icmp ult i8 %arg, 16\n br i1 %inrange, label %preheader, label %exit\npreheader:\n br label %loop\nloop:\n br i1 %again, label %loop, label %exit\nexit:\n ret i8 %sum\n}";
    let module = llvm_parse::parse_module(source).unwrap();
    let f = function(&module, "guarded");
    let mut analysis =
        LoopRecurrences::new(&module, f, llvm_transform::x86_default_data_layout()).unwrap();
    let header = analysis.loop_info().loops()[0].header();
    let value = analysis
        .describe_any(header, named(&module, f, "sum"))
        .unwrap()
        .unwrap();
    let guarded = analysis
        .value_range(header, &value.start, false)
        .unwrap()
        .unwrap();
    assert_eq!(
        (guarded.low, guarded.high),
        (BigInt::from(70), BigInt::from(85))
    );
    assert_eq!(
        analysis
            .value_range_without_guards(header, &value.start, false)
            .unwrap(),
        None
    );
    let extended = Registers::new(&mut analysis, header)
        .unwrap()
        .any_extend(&value, 16)
        .unwrap()
        .unwrap();
    assert_eq!(extended.start.constant().to_bigint(), BigInt::from(0));
    assert!(
        matches!(analysis.expressions().term(extended.start.terms()[0].0).unwrap(),Term::Extended{value,..} if value.constant().to_bigint()==BigInt::from(70))
    );
}

#[test]
fn deep_extension_dags_are_not_recursively_expanded_by_any_extend() {
    check_deep_extensions(8192, false);
}

#[test]
fn loop_invariance_walks_deep_extensions_without_recursion() {
    check_deep_extensions(131_073, true);
}

fn check_deep_extensions(depth: u32, check_invariance: bool) {
    let module = llvm_parse::parse_module(include_str!("fixtures/lsr_extensions.ll")).unwrap();
    let f = function(&module, "extensions");
    let mut analysis =
        LoopRecurrences::new(&module, f, llvm_transform::x86_default_data_layout()).unwrap();
    let header = analysis.loop_info().loops()[0].header();
    let mut value = analysis
        .describe_any(header, named(&module, f, "input"))
        .unwrap()
        .unwrap();
    for extra in 1..=depth {
        value.start = analysis
            .expressions_mut()
            .extend(&value.start, extra % 2 == 0, 8 + extra)
            .unwrap();
    }
    let bits = value.start.bits();
    value.ty = Type::Integer(bits);
    value.step = analysis.expressions_mut().constant(bits, 0).unwrap();
    if check_invariance {
        assert!(!analysis.has_variant_terms(header, &value).unwrap());
        return;
    }
    let before = analysis.expressions().term_count();
    let extended = Registers::new(&mut analysis, header)
        .unwrap()
        .any_extend(&value, bits + 1)
        .unwrap()
        .unwrap();
    assert_eq!(extended.start.bits(), bits + 1);
    assert!(analysis.expressions().term_count() <= before + 2);
}
