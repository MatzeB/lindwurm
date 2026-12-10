use llparse::hash::HashSet;
use llparse::llvm_analysis::{
    lsr_registers::Registers,
    recurrence::{Expression, Linear, LoopRecurrences, RecurrenceError, Term},
};
use llparse::llvm_ir::{BlockId, DataLayout, Module, Type, ValueId};
use llparse::{llvm_parse, llvm_transform};
use num_bigint::BigInt;
use num_traits::{ToPrimitive, Zero};
#[path = "../examples/support/register_operations.rs"]
mod register_operations;

#[test]
fn decomposition_and_division_match_python_in_both_loop_orders_and_reconstruct_inputs() {
    let rows: Vec<_> = include_str!("fixtures/python_lsr_registers.tsv")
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
                    let actual = register_operations::rows(&mut analysis, header, &values).unwrap();
                    let expected: Vec<_> = rows
                        .iter()
                        .filter(|r| r[0] == file && r[1] == fname && r[2] == hname)
                        .map(|r| r[3..].join("\t"))
                        .collect();
                    assert_eq!(actual, expected, "{file} {fname} {hname} reverse={reverse}");
                    checked += actual.len();
                    for &value in &values {
                        if module.name_str(value).unwrap().is_none() {
                            continue;
                        }
                        let Some(expression) = analysis.describe_any(header, value).unwrap() else {
                            continue;
                        };
                        let mut registers = Registers::new(&mut analysis, header).unwrap();
                        let parts = registers.subexpressions(&expression).unwrap();
                        let sum = registers.sum(&parts).unwrap().unwrap_or_else(|| {
                            registers.constant(expression.start.bits(), 0).unwrap()
                        });
                        assert_eq!(
                            (&sum.start, &sum.step, sum.base),
                            (&expression.start, &expression.step, expression.base),
                            "sum {file} {fname} {hname} {:?}",
                            module.name_str(value).unwrap()
                        );
                        for divisor in [-8, -3, -2, -1, 0, 1, 2, 3, 8] {
                            if let Some(quotient) =
                                registers.exact_divide(&expression, divisor).unwrap()
                            {
                                let product = if divisor == 1 {
                                    quotient
                                } else {
                                    registers.multiply(&quotient, divisor).unwrap().unwrap()
                                };
                                assert_eq!(
                                    (&product.start, &product.step, product.base),
                                    (&expression.start, &expression.step, expression.base),
                                    "divide {file} {fname} {hname} {divisor}"
                                );
                            }
                        }
                    }
                }
            }
        }
        assert_eq!(format!("{module:?}"), before);
    }
    assert_eq!(checked, rows.len() * 2);
}

fn function(module: &Module, name: &str) -> llparse::llvm_ir::FunctionId {
    module
        .functions()
        .find(|(_, f)| module.name_str(f.value).unwrap() == Some(name))
        .unwrap()
        .0
}
fn named(module: &Module, f: llparse::llvm_ir::FunctionId, name: &str) -> ValueId {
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

// Independent execution over concrete arguments/loop iteration counts. These
// cases use only values and enclosing recurrences, so no algebra folding is
// involved in the oracle.
fn eval(
    analysis: &LoopRecurrences<'_>,
    form: &Linear,
    values: &[(ValueId, u64)],
    iterations: &[(BlockId, u64)],
) -> BigInt {
    let mut result = form.constant().to_bigint();
    for (term, coefficient) in form.terms() {
        let value = match analysis.expressions().term(*term).unwrap() {
            Term::Value(id) => BigInt::from(values.iter().find(|(v, _)| v == id).unwrap().1),
            Term::Recurrence {
                header,
                start,
                step,
            } => {
                eval(analysis, start, values, iterations)
                    + BigInt::from(iterations.iter().find(|(h, _)| h == header).unwrap().1)
                        * eval(analysis, step, values, iterations)
            }
            other => panic!("unexpected {other:?}"),
        };
        result += coefficient.to_bigint() * value;
    }
    result & ((BigInt::from(1) << form.bits()) - 1)
}
#[test]
fn signed_exact_division_and_pointer_decomposition_hold_under_modular_execution() {
    let module = llvm_parse::parse_module(include_str!("fixtures/lsr_registers.ll")).unwrap();
    let f = function(&module, "divisible");
    let mut analysis =
        LoopRecurrences::new(&module, f, llvm_transform::x86_default_data_layout()).unwrap();
    let header = analysis.loop_info().loops()[0].header();
    let original = analysis
        .describe_any(header, named(&module, f, "negative"))
        .unwrap()
        .unwrap();
    let quotient = Registers::new(&mut analysis, header)
        .unwrap()
        .exact_divide(&original, -8)
        .unwrap()
        .unwrap();
    for start in [0u64, 1, u64::MAX] {
        for step in [0u64, 3, u64::MAX] {
            for iteration in [0u64, 1, 19, u64::MAX] {
                let values = [
                    (named(&module, f, "start"), start),
                    (named(&module, f, "step"), step),
                ];
                let got = (eval(&analysis, &quotient.start, &values, &[])
                    + BigInt::from(iteration) * eval(&analysis, &quotient.step, &values, &[]))
                    * BigInt::from(-8);
                let mask: BigInt = (BigInt::from(1) << 64) - BigInt::from(1);
                let expected = 0u64.wrapping_sub(
                    start
                        .wrapping_mul(24)
                        .wrapping_add(iteration.wrapping_mul(step.wrapping_mul(24)))
                        .wrapping_add(48),
                );
                assert_eq!((got & mask).to_u64().unwrap(), expected);
            }
        }
    }
    let f = function(&module, "pointer_parts");
    let mut analysis =
        LoopRecurrences::new(&module, f, llvm_transform::x86_default_data_layout()).unwrap();
    let header = analysis
        .loop_info()
        .loops()
        .iter()
        .find(|l| {
            module
                .name_str(module.block(l.header()).unwrap().value)
                .unwrap()
                == Some("inner")
        })
        .unwrap()
        .header();
    let expression = analysis
        .describe_any(header, named(&module, f, "address"))
        .unwrap()
        .unwrap();
    let parts = Registers::new(&mut analysis, header)
        .unwrap()
        .subexpressions(&expression)
        .unwrap();
    assert_eq!(parts.iter().filter(|p| p.base.is_some()).count(), 1);
    for base in [0u64, 17, u64::MAX] {
        for offset in [0u64, 3, u64::MAX] {
            for outer in [0u64, 2, 19] {
                for inner in [0u64, 3, 23] {
                    let iterations: Vec<_> = analysis
                        .loop_info()
                        .loops()
                        .iter()
                        .map(|l| (l.header(), outer))
                        .collect();
                    let values = [(named(&module, f, "offset"), offset)];
                    let mut sum = BigInt::zero();
                    for part in &parts {
                        sum += eval(&analysis, &part.start, &values, &iterations)
                            + BigInt::from(inner)
                                * eval(&analysis, &part.step, &values, &iterations);
                        if part.base.is_some() {
                            sum += base;
                        }
                    }
                    let mask: BigInt = (BigInt::from(1) << 64) - BigInt::from(1);
                    assert_eq!(
                        (sum & mask).to_u64().unwrap(),
                        base.wrapping_add(7)
                            .wrapping_add(outer * 16)
                            .wrapping_add(inner * 8)
                            .wrapping_add(offset)
                    );
                }
            }
        }
    }
}
#[test]
fn signed_divisibility_declines_nonmultiples_and_preserves_wide_coefficients() {
    let module = llvm_parse::parse_module(include_str!("fixtures/lsr_registers.ll")).unwrap();
    let f = function(&module, "divisible");
    let mut analysis =
        LoopRecurrences::new(&module, f, llvm_transform::x86_default_data_layout()).unwrap();
    let header = analysis.loop_info().loops()[0].header();
    let bad = analysis
        .describe_any(header, named(&module, f, "not_divisible"))
        .unwrap()
        .unwrap();
    assert!(
        Registers::new(&mut analysis, header)
            .unwrap()
            .exact_divide(&bad, 2)
            .unwrap()
            .is_none()
    );
    let mut registers = Registers::new(&mut analysis, header).unwrap();
    for bits in [1u32, 8, 32, 64, 128, 257] {
        for number in [
            BigInt::from(-128),
            BigInt::from(-1),
            BigInt::from(0),
            BigInt::from(126),
            (BigInt::from(1) << 200) + 24,
        ] {
            let original = registers.constant(bits, number).unwrap();
            for divisor in [-8i64, -3, -1, 0, 1, 2, 8] {
                let expected =
                    divisor != 0 && (original.start.constant().to_bigint() % divisor).is_zero();
                let quotient = registers.exact_divide(&original, divisor).unwrap();
                assert_eq!(quotient.is_some(), expected);
                if let Some(quotient) = quotient {
                    assert_eq!(
                        registers.multiply(&quotient, divisor).unwrap().unwrap(),
                        original
                    );
                }
            }
        }
    }
}
#[test]
fn all_operations_validate_even_identity_shortcuts_and_singleton_sums() {
    let module = llvm_parse::parse_module(include_str!("fixtures/lsr_registers.ll")).unwrap();
    let f = function(&module, "divisible");
    let mut analysis =
        LoopRecurrences::new(&module, f, llvm_transform::x86_default_data_layout()).unwrap();
    let header = analysis.loop_info().loops()[0].header();
    let mut other =
        LoopRecurrences::new(&module, f, llvm_transform::x86_default_data_layout()).unwrap();
    let foreign = Registers::new(&mut other, header)
        .unwrap()
        .constant(64, 0)
        .unwrap();
    let mut registers = Registers::new(&mut analysis, header).unwrap();
    assert_eq!(
        registers.exact_divide(&foreign, 1),
        Err(RecurrenceError::ForeignExpression)
    );
    assert_eq!(
        registers.exact_divide(&foreign, 0),
        Err(RecurrenceError::ForeignExpression)
    );
    assert_eq!(
        registers.subexpressions(&foreign),
        Err(RecurrenceError::ForeignExpression)
    );
    assert_eq!(
        registers.sum([&foreign]),
        Err(RecurrenceError::ForeignExpression)
    );
    assert_eq!(
        registers.constant_value(&foreign),
        Err(RecurrenceError::ForeignExpression)
    );
    assert_eq!(
        registers.sum(std::iter::empty::<&Expression>()).unwrap(),
        None
    );
    assert!(registers.from_base(named(&module, f, "start"), 64).is_err());
    let mut invalid = registers.constant(32, 0).unwrap();
    invalid.ty = Type::Integer(64);
    assert!(registers.exact_divide(&invalid, 1).is_err());
}

#[test]
fn depth_limited_enclosing_splits_keep_the_pointer_base_and_unsplit_recurrence_start() {
    let module = llvm_parse::parse_module(include_str!("fixtures/lsr_registers.ll")).unwrap();
    let f = function(&module, "deep_pointer");
    let mut analysis =
        LoopRecurrences::new(&module, f, llvm_transform::x86_default_data_layout()).unwrap();
    let header = analysis
        .loop_info()
        .loops()
        .iter()
        .find(|l| {
            module
                .name_str(module.block(l.header()).unwrap().value)
                .unwrap()
                == Some("level4")
        })
        .unwrap()
        .header();
    let expression = analysis
        .describe_any(header, named(&module, f, "p4"))
        .unwrap()
        .unwrap();
    let parts = Registers::new(&mut analysis, header)
        .unwrap()
        .subexpressions(&expression)
        .unwrap();
    assert_eq!(parts.iter().filter(|p| p.base.is_some()).count(), 1);
    let iterations: Vec<_> = analysis
        .loop_info()
        .loops()
        .iter()
        .map(|l| {
            let name = module
                .name_str(module.block(l.header()).unwrap().value)
                .unwrap()
                .unwrap();
            (
                l.header(),
                match name {
                    "level0" => 3,
                    "level1" => 5,
                    "level2" => 7,
                    "level3" => 11,
                    "level4" => 13,
                    _ => unreachable!(),
                },
            )
        })
        .collect();
    for base in [0u64, 77, u64::MAX] {
        let mut total = BigInt::zero();
        for part in &parts {
            total += eval(&analysis, &part.start, &[], &iterations)
                + BigInt::from(13) * eval(&analysis, &part.step, &[], &iterations);
            if part.base.is_some() {
                total += base;
            }
        }
        let mask: BigInt = (BigInt::from(1) << 64) - BigInt::from(1);
        assert_eq!(
            (total & mask).to_u64().unwrap(),
            base.wrapping_add(7 + 3 + 5 * 2 + 7 * 4 + 11 * 8 + 13 * 16)
        );
    }
}

#[test]
fn pointer_parts_use_target_width_and_address_space() {
    let source = "target datalayout = \"e-p:64:64-p1:32:32\"\ndefine ptr addrspace(1) @f(ptr addrspace(1) %base, i1 %again) {\nentry:\n %start = getelementptr i8, ptr addrspace(1) %base, i32 7\n br label %loop\nloop:\n %p = phi ptr addrspace(1) [ %start, %entry ], [ %next, %loop ]\n %next = getelementptr i8, ptr addrspace(1) %p, i32 4\n br i1 %again, label %loop, label %exit\nexit:\n ret ptr addrspace(1) %p\n}";
    let module = llvm_parse::parse_module(source).unwrap();
    let f = function(&module, "f");
    let layout =
        DataLayout::for_module_with_default(&module, llvm_transform::x86_default_data_layout());
    let mut analysis = LoopRecurrences::new(&module, f, &layout).unwrap();
    let header = analysis.loop_info().loops()[0].header();
    let expression = analysis
        .describe_any(header, named(&module, f, "p"))
        .unwrap()
        .unwrap();
    let mut registers = Registers::new(&mut analysis, header).unwrap();
    let parts = registers.subexpressions(&expression).unwrap();
    assert!(
        parts
            .iter()
            .all(|p| p.start.bits() == 32 && p.step.bits() == 32)
    );
    assert!(
        parts
            .iter()
            .any(|p| p.ty == Type::Pointer { address_space: 1 })
    );
    let sum = registers.sum(&parts).unwrap().unwrap();
    assert_eq!(sum, expression);
    assert_eq!(
        registers.exact_divide(&expression, 1).unwrap(),
        Some(expression.clone())
    );
    assert!(registers.exact_divide(&expression, 2).unwrap().is_none());
    assert!(registers.from_base(named(&module, f, "base"), 64).is_err());
}
