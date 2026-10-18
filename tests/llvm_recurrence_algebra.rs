use llparse::llvm_analysis::recurrence::{
    Linear, RecurrenceError as E, RecurrenceExpressions, Term,
};
use llparse::llvm_ir::{Alignment, DataLayout, IrError, Module, PointerLayout, Type, ValueId};
use num_bigint::BigInt;
use num_traits::Zero;

fn arguments(module: &mut Module) -> Vec<ValueId> {
    let function = module
        .add_function_signature("f", Type::Void, false, true)
        .unwrap();
    ["a", "b", "c"]
        .into_iter()
        .map(|name| {
            module
                .add_argument(function, Type::Integer(257), Some(name.into()))
                .unwrap()
        })
        .collect()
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
            encode(context, module, value)
        ),
        Term::MinMax {
            kind,
            bits,
            operands,
        } => {
            let mut operands: Vec<_> = operands
                .iter()
                .map(|operand| encode(context, module, operand))
                .collect();
            operands.sort();
            format!("{}{}({})", kind.as_str(), bits, operands.join(","))
        }
        Term::Quotient { numerator, divisor } => {
            format!("q{}({})", divisor, encode(context, module, numerator))
        }
        Term::Product { bits, factors } => {
            let mut factors: Vec<_> = factors
                .iter()
                .map(|factor| match factor {
                    Factor::Term(term) => render_term(context, module, *term),
                    Factor::Sum(value) => format!("l({})", encode(context, module, value)),
                })
                .collect();
            factors.sort();
            format!("p{bits}({})", factors.join(","))
        }
    }
}
fn encode(context: &RecurrenceExpressions<'_>, module: &Module, form: &Linear) -> String {
    let terms: Vec<_> = form
        .terms()
        .iter()
        .map(|(term, coefficient)| format!("{}={coefficient}", render_term(context, module, *term)))
        .collect();

    format!("{}:{}:{}", form.bits(), form.constant(), terms.join(";"))
}

fn wrap(value: BigInt, bits: u32) -> BigInt {
    let modulus = BigInt::from(1) << bits;
    let unsigned = value & (&modulus - 1);
    if unsigned >= (&modulus >> 1) {
        unsigned - modulus
    } else {
        unsigned
    }
}
fn evaluate_term(
    context: &RecurrenceExpressions<'_>,
    id: llparse::llvm_analysis::recurrence::TermId,
    values: &[(ValueId, BigInt)],
) -> BigInt {
    use llparse::llvm_analysis::recurrence::Factor;
    match context.term(id).unwrap() {
        Term::Value(value) => values.iter().find(|(id, _)| id == value).unwrap().1.clone(),
        Term::Extended { value, signed, .. } => {
            let mut result = evaluate(context, value, values);
            if !signed && result < BigInt::zero() {
                result += BigInt::from(1) << value.bits();
            }
            result
        }
        Term::MinMax {
            kind,
            bits,
            operands,
        } => {
            let values = operands.iter().map(|operand| {
                let value = evaluate(context, operand, values);
                if kind.is_signed() {
                    value
                } else {
                    value & ((BigInt::from(1) << bits) - 1)
                }
            });
            if kind.is_maximum() {
                values.max().unwrap()
            } else {
                values.min().unwrap()
            }
        }
        Term::Quotient { numerator, divisor } => {
            let signed = evaluate(context, numerator, values);
            let unsigned = signed & ((BigInt::from(1) << numerator.bits()) - 1);
            unsigned / divisor
        }
        Term::Product { bits, factors } => wrap(
            factors.iter().fold(BigInt::from(1), |product, factor| {
                product
                    * match factor {
                        Factor::Term(term) => evaluate_term(context, *term, values),
                        Factor::Sum(value) => evaluate(context, value, values),
                    }
            }),
            *bits,
        ),
    }
}
fn evaluate(
    context: &RecurrenceExpressions<'_>,
    form: &Linear,
    values: &[(ValueId, BigInt)],
) -> BigInt {
    let sum = form
        .terms()
        .iter()
        .fold(form.constant().to_bigint(), |sum, (term, coefficient)| {
            sum + coefficient.to_bigint() * evaluate_term(context, *term, values)
        });
    wrap(sum, form.bits())
}

#[test]
fn canonical_algebra_matches_924_pinned_python_results() {
    let mut module = Module::new();
    let args = arguments(&mut module);
    let before = format!("{module:?}");
    let layout = DataLayout::default();
    let mut context = RecurrenceExpressions::new(&module, &layout);
    let terms: Vec<_> = args
        .iter()
        .map(|&arg| context.unknown(arg).unwrap().unwrap().terms()[0].0)
        .collect();
    let mut count = 0;
    for line in include_str!("fixtures/python_recurrence_algebra.tsv")
        .lines()
        .filter(|line| !line.starts_with('#'))
    {
        let row: Vec<_> = line.split('\t').collect();
        let bits = row[1].parse().unwrap();
        let destination = row[2].parse().unwrap();
        let integer = |index: usize| row[index].parse::<BigInt>().unwrap();
        let a = context
            .linear(
                bits,
                integer(4),
                terms
                    .iter()
                    .enumerate()
                    .map(|(index, &term)| (term, integer(5 + index))),
            )
            .unwrap();
        let b = context
            .linear(
                bits,
                integer(8),
                terms
                    .iter()
                    .enumerate()
                    .map(|(index, &term)| (term, integer(9 + index))),
            )
            .unwrap();
        let actual = if row[0] == "quotient" {
            context
                .exact_signed_quotient(&a, &b)
                .unwrap()
                .map_or_else(|| "none".to_string(), |value| value.to_string())
        } else {
            let result = match row[0] {
                "linear" => a,
                "add" => context.add(&a, &b, integer(3)).unwrap(),
                "scale" => context.scale(&a, integer(3)).unwrap(),
                "truncate" => context.truncate(&a, destination).unwrap(),
                "product" => context.multiply(&a, &b).unwrap(),
                "common" => {
                    let product = context.multiply(&a, &b).unwrap();
                    context.add(&a, &product, 1).unwrap()
                }
                "shared" => {
                    let one = context.constant(bits, 1).unwrap();
                    let next = context.add(&b, &one, 1).unwrap();
                    let p = context.multiply(&a, &b).unwrap();
                    let q = context.multiply(&a, &next).unwrap();
                    context.add(&p, &q, 1).unwrap()
                }
                "product_truncate" => {
                    let product = context.multiply(&a, &b).unwrap();
                    context.truncate(&product, destination).unwrap()
                }
                "sext" | "zext" => context.extend(&a, row[0] == "sext", destination).unwrap(),
                _ => panic!("unknown fixture operation"),
            };
            encode(&context, &module, &result)
        };
        assert_eq!(actual, row[12], "fixture case {count}: {line}");
        count += 1;
    }
    assert_eq!(count, 924);
    assert_eq!(format!("{module:?}"), before);
}

#[test]
fn modular_arithmetic_and_extensions_agree_with_independent_bitvector_evaluation() {
    let mut module = Module::new();
    let args = arguments(&mut module);
    let layout = DataLayout::default();
    let mut context = RecurrenceExpressions::new(&module, &layout);
    let a = context.unknown(args[0]).unwrap().unwrap();
    let b = context.unknown(args[1]).unwrap().unwrap();
    for bits in 1..=8 {
        let a = context.truncate(&a, bits).unwrap();
        let b = context.truncate(&b, bits).unwrap();
        let sum = context.add(&a, &b, -3).unwrap();
        let scaled = context.scale(&sum, 7).unwrap();
        let signed = context.extend(&sum, true, bits + 3).unwrap();
        let unsigned = context.extend(&sum, false, bits + 3).unwrap();
        for input in 0..(1_u32 << bits) {
            let other = input.wrapping_mul(19) ^ 137;
            let values = [(args[0], input.into()), (args[1], other.into())];
            let expected = wrap(BigInt::from(input) - BigInt::from(other) * 3, bits);
            assert_eq!(evaluate(&context, &sum, &values), expected);
            assert_eq!(
                evaluate(&context, &scaled, &values),
                wrap(&expected * 7, bits)
            );
            assert_eq!(evaluate(&context, &signed, &values), expected);
            let positive = if expected < BigInt::zero() {
                expected + (BigInt::from(1) << bits)
            } else {
                expected
            };
            assert_eq!(evaluate(&context, &unsigned, &values), positive);
        }
    }
    let truncated = context.truncate(&a, 32).unwrap();
    let restored = context.extend(&truncated, false, 257).unwrap();
    assert_ne!(restored, a);
    assert_eq!(
        evaluate(
            &context,
            &restored,
            &[(args[0], (BigInt::from(1) << 80) + 3)]
        ),
        BigInt::from(3)
    );
}

#[test]
fn normalization_interning_and_ownership_checks_preserve_context_state() {
    let mut module = Module::new();
    let args = arguments(&mut module);
    let layout = DataLayout::default();
    let mut context = RecurrenceExpressions::new(&module, &layout);
    let a = context.unknown(args[0]).unwrap().unwrap();
    assert_eq!(context.unknown(args[0]).unwrap(), Some(a.clone()));
    assert_eq!(context.term_count(), 1);
    let term = a.terms()[0].0;
    let zero = context
        .linear(
            8,
            BigInt::from(256),
            [(term, BigInt::from(1)), (term, BigInt::from(255))],
        )
        .unwrap();
    assert!(zero.is_zero());
    let one = context.constant(257, 1).unwrap();
    let sum = context.add(&a, &one, 1).unwrap();
    let extension = context.extend(&sum, true, 258).unwrap();
    let count = context.term_count();
    assert_eq!(context.extend(&sum, true, 258).unwrap(), extension);
    assert_eq!(context.term_count(), count);
    let mut other = RecurrenceExpressions::new(&module, &layout);
    let foreign = other.unknown(args[0]).unwrap().unwrap();
    assert_eq!(context.add(&a, &foreign, 0), Err(E::ForeignExpression));
    assert_eq!(
        context.linear(8, BigInt::zero(), [(foreign.terms()[0].0, BigInt::zero())]),
        Err(E::ForeignExpression)
    );
    assert_eq!(
        context.extend(&foreign, false, 258),
        Err(E::ForeignExpression)
    );
    assert_eq!(context.constant(0, 1), Err(E::InvalidWidth(0)));
    assert_eq!(
        context.constant(Type::MAX_INTEGER_BITS + 1, 1),
        Err(E::InvalidWidth(Type::MAX_INTEGER_BITS + 1))
    );
    assert_eq!(
        context.truncate(&a, 258),
        Err(E::InvalidExtension { from: 257, to: 258 })
    );
    assert_eq!(
        context.extend(&a, true, 256),
        Err(E::InvalidExtension { from: 257, to: 256 })
    );
    let small = context.constant(8, 1).unwrap();
    assert_eq!(
        context.add(&a, &small, 1),
        Err(E::WidthMismatch {
            left: 257,
            right: 8
        })
    );
    assert_eq!(context.term_count(), count);
    let mut foreign_module = Module::new();
    let foreign = arguments(&mut foreign_module)[0];
    assert_eq!(context.unknown(foreign), Err(E::Ir(IrError::ForeignHandle)));
}

#[test]
fn pointer_widths_follow_target_layout_and_non_scalar_types_do_not_allocate_terms() {
    let mut module = Module::new();
    let f = module
        .add_function_signature("f", Type::Void, false, true)
        .unwrap();
    let pointer = module
        .add_argument(f, Type::Pointer { address_space: 3 }, None)
        .unwrap();
    let float = module.add_argument(f, Type::Float, None).unwrap();
    let mut layout = DataLayout::default();
    layout
        .set_pointer_layout(
            3,
            PointerLayout {
                bits: 32,
                alignment: Alignment::new(4, 4),
                index_bits: 16,
            },
        )
        .unwrap();
    let mut context = RecurrenceExpressions::new(&module, &layout);
    assert_eq!(context.unknown(pointer).unwrap().unwrap().bits(), 32);
    assert_eq!(context.unknown(float).unwrap(), None);
    assert_eq!(context.term_count(), 1);
}

#[test]
fn deep_extension_dags_build_and_drop_without_recursive_tree_ownership() {
    let mut module = Module::new();
    let args = arguments(&mut module);
    let layout = DataLayout::default();
    let mut context = RecurrenceExpressions::new(&module, &layout);
    let original = context.unknown(args[0]).unwrap().unwrap();
    let mut form = context.truncate(&original, 1).unwrap();
    for bits in 2..=8192 {
        form = context.extend(&form, false, bits).unwrap();
    }
    assert_eq!(form.bits(), 8192);
    assert_eq!(context.term_count(), 8192);
}

#[test]
fn owned_expression_data_releases_module_borrows_for_native_expansion() {
    let mut module = Module::new();
    let args = arguments(&mut module);
    let layout = DataLayout::default();
    let mut context = RecurrenceExpressions::new(&module, &layout);
    let original = context.unknown(args[0]).unwrap().unwrap();
    let root = context.extend(&original, false, 258).unwrap();
    let data = context.into_data();
    module
        .set_name(args[0], Some("renamed".to_string()))
        .unwrap();
    assert!(data.owns(&root));
    assert_eq!(data.term_count(), 2);
    let extension = root.terms()[0].0;
    assert_eq!(data.term_bits(extension), Ok(258));
    let Term::Extended { value, .. } = data.term(extension).unwrap() else {
        panic!()
    };
    assert_eq!(
        data.term(value.terms()[0].0).unwrap(),
        &Term::Value(args[0])
    );
    let mut other = RecurrenceExpressions::new(&module, &layout);
    let other_root = other.constant(258, 1).unwrap();
    assert!(!data.owns(&other_root));
    let other_term = other.into_data();
    assert_eq!(other_term.term(extension), Err(E::ForeignExpression));
    assert_eq!(other_term.term_bits(extension), Err(E::ForeignExpression));
}

#[test]
fn products_share_canonical_factors_without_distributing_sums_and_evaluate_modularly() {
    use llparse::llvm_analysis::recurrence::Factor;
    let mut module = Module::new();
    let f = module
        .add_function_signature("products", Type::Void, false, true)
        .unwrap();
    let values: Vec<_> = ["x", "y", "z"]
        .into_iter()
        .map(|name| {
            module
                .add_argument(f, Type::Integer(8), Some(name.into()))
                .unwrap()
        })
        .collect();
    let layout = DataLayout::default();
    let mut context = RecurrenceExpressions::new(&module, &layout);
    let x = context.unknown(values[0]).unwrap().unwrap();
    let y = context.unknown(values[1]).unwrap().unwrap();
    let z = context.unknown(values[2]).unwrap().unwrap();
    let xy = context.multiply(&x, &y).unwrap();
    assert_eq!(context.multiply(&y, &x).unwrap(), xy);
    let yz = context.multiply(&y, &z).unwrap();
    let xyz = context.multiply(&xy, &z).unwrap();
    assert_eq!(context.multiply(&x, &yz).unwrap(), xyz);
    let xz = context.multiply(&x, &z).unwrap();
    let shared = context.add(&xy, &xz, 1).unwrap();
    let sum = context.add(&y, &z, 1).unwrap();
    assert_eq!(shared, context.multiply(&x, &sum).unwrap());
    assert_eq!(
        shared,
        context
            .linear(
                8,
                BigInt::zero(),
                [
                    (xy.terms()[0].0, BigInt::from(1)),
                    (xz.terms()[0].0, BigInt::from(1))
                ]
            )
            .unwrap()
    );
    let one = context.constant(8, 1).unwrap();
    let y_plus_one = context.add(&y, &one, 1).unwrap();
    let common = context.add(&x, &xy, 1).unwrap();
    assert_eq!(common, context.multiply(&x, &y_plus_one).unwrap());
    let x_plus_one = context.add(&x, &one, 1).unwrap();
    let grouped = context.multiply(&x_plus_one, &sum).unwrap();
    let Term::Product { factors, .. } = context.term(grouped.terms()[0].0).unwrap() else {
        panic!()
    };
    assert_eq!(factors.len(), 2);
    assert!(
        factors
            .iter()
            .all(|factor| matches!(factor, Factor::Sum(_)))
    );
    let count = context.term_count();
    assert_eq!(context.scale(&grouped, 1).unwrap(), grouped);
    assert_eq!(context.term_count(), count);
    for input in 0..256 {
        let b = input * 17 + 13;
        let c = input ^ 93;
        let environment = [
            (values[0], input.into()),
            (values[1], b.into()),
            (values[2], c.into()),
        ];
        for (form, expected) in [
            (&xy, input * b),
            (&xyz, input * b * c),
            (&shared, input * (b + c)),
            (&common, input * (b + 1)),
            (&grouped, (input + 1) * (b + c)),
        ] {
            assert_eq!(
                evaluate(&context, form, &environment),
                wrap(BigInt::from(expected), 8)
            );
        }
    }
    let other = RecurrenceExpressions::new(&module, &layout);
    let foreign = other.into_data();
    assert_eq!(foreign.term(xy.terms()[0].0), Err(E::ForeignExpression));
}

#[test]
fn a_long_product_stays_flat_and_does_not_enumerate_unused_subproducts() {
    let mut module = Module::new();
    let f = module
        .add_function_signature("many", Type::Void, false, true)
        .unwrap();
    let values: Vec<_> = (0..16)
        .map(|_| module.add_argument(f, Type::Integer(257), None).unwrap())
        .collect();
    let layout = DataLayout::default();
    let mut context = RecurrenceExpressions::new(&module, &layout);
    let mut product = context.unknown(values[0]).unwrap().unwrap();
    for &value in &values[1..] {
        let next = context.unknown(value).unwrap().unwrap();
        product = context.multiply(&product, &next).unwrap();
    }
    let Term::Product { factors, .. } = context.term(product.terms()[0].0).unwrap() else {
        panic!()
    };
    assert_eq!(factors.len(), 16);
    assert!(context.term_count() < 100);
    let environment: Vec<_> = values
        .into_iter()
        .map(|value| (value, BigInt::from(2)))
        .collect();
    assert_eq!(
        evaluate(&context, &product, &environment),
        BigInt::from(65536)
    );
}

#[test]
fn unsigned_quotients_shifts_and_masks_match_exhaustive_bitvector_arithmetic() {
    let mut module = Module::new();
    let f = module
        .add_function_signature("unsigned", Type::Void, false, true)
        .unwrap();
    let x = module.add_argument(f, Type::Integer(8), None).unwrap();
    let layout = DataLayout::default();
    let mut context = RecurrenceExpressions::new(&module, &layout);
    let form = context.unknown(x).unwrap().unwrap();
    for divisor in 0..256 {
        let quotient = context.unsigned_divide(&form, divisor).unwrap();
        assert_eq!(quotient.is_none(), divisor == 0);
        if let Some(quotient) = quotient {
            for value in 0..256 {
                assert_eq!(
                    evaluate(&context, &quotient, &[(x, value.into())]),
                    wrap(BigInt::from(value / divisor), 8)
                );
            }
        }
    }
    for shift in 0..=8 {
        let result = context.logical_shift_right(&form, shift).unwrap();
        assert_eq!(result.is_none(), shift == 8);
        if let Some(result) = result {
            for value in 0..256 {
                assert_eq!(
                    evaluate(&context, &result, &[(x, value.into())]),
                    wrap(BigInt::from(value >> shift), 8)
                );
            }
        }
    }
    for mask in [0, 1, 3, 6, 15, 60, 128, 240, 255, 256, -1] {
        let result = context.mask_contiguous(&form, mask).unwrap().unwrap();
        for value in 0..256 {
            assert_eq!(
                evaluate(&context, &result, &[(x, value.into())]),
                wrap(BigInt::from(value & (mask & 255)), 8)
            );
        }
    }
    assert_eq!(context.mask_contiguous(&form, 5).unwrap(), None);
    assert_eq!(context.logical_shift_right(&form, -1).unwrap(), None);
    let zero = context.constant(8, 0).unwrap();
    assert_eq!(context.unsigned_divide(&zero, 0).unwrap(), None);
    let negative = context.constant(8, -1).unwrap();
    assert_eq!(
        context
            .unsigned_divide(&negative, 3)
            .unwrap()
            .unwrap()
            .constant()
            .to_bigint(),
        BigInt::from(85)
    );
}

#[test]
fn quotient_nodes_preserve_widths_intern_identity_and_check_ownership_before_shortcuts() {
    use llparse::llvm_analysis::recurrence::Factor;
    let mut module = Module::new();
    let values = arguments(&mut module);
    let layout = DataLayout::default();
    let mut context = RecurrenceExpressions::new(&module, &layout);
    let numerator = context.unknown(values[0]).unwrap().unwrap();
    let divisor: BigInt = (BigInt::from(1) << 129) + 3;
    let quotient = context
        .unsigned_divide(&numerator, divisor.clone())
        .unwrap()
        .unwrap();
    let count = context.term_count();
    assert_eq!(
        context
            .unsigned_divide(&numerator, divisor.clone())
            .unwrap(),
        Some(quotient.clone())
    );
    assert_eq!(context.term_count(), count);
    let unsigned_max: BigInt = (BigInt::from(1) << 257) - 1;
    assert_eq!(
        evaluate(&context, &quotient, &[(values[0], BigInt::from(-1))]),
        &unsigned_max / &divisor
    );
    let narrow = context.truncate(&quotient, 16).unwrap();
    let Term::Quotient {
        numerator: original,
        ..
    } = context.term(narrow.terms()[0].0).unwrap()
    else {
        panic!()
    };
    assert_eq!(original.bits(), 257);
    let mask: BigInt = ((BigInt::from(1) << 129) - 1) << 100;
    let masked = context
        .mask_contiguous(&numerator, mask.clone())
        .unwrap()
        .unwrap();
    assert_eq!(
        evaluate(&context, &masked, &[(values[0], BigInt::from(-1))]),
        unsigned_max & mask
    );
    let product = context.multiply(&numerator, &quotient).unwrap();
    let Term::Product { factors, .. } = context.term(product.terms()[0].0).unwrap() else {
        panic!()
    };
    assert!(
        matches!(factors.first(), Some(Factor::Term(term)) if matches!(context.term(*term).unwrap(), Term::Quotient { .. }))
    );
    let mut other = RecurrenceExpressions::new(&module, &layout);
    let foreign = other.constant(257, 0).unwrap();
    let before = context.term_count();
    assert_eq!(
        context.unsigned_divide(&foreign, 0),
        Err(E::ForeignExpression)
    );
    assert_eq!(
        context.logical_shift_right(&foreign, 0),
        Err(E::ForeignExpression)
    );
    assert_eq!(
        context.mask_contiguous(&foreign, 0),
        Err(E::ForeignExpression)
    );
    assert_eq!(context.term_count(), before);
}

#[test]
fn minmax_comparisons_match_all_eight_bit_signed_and_unsigned_inputs() {
    use llparse::llvm_analysis::recurrence::MinMaxKind as K;
    let mut module = Module::new();
    let f = module
        .add_function_signature("compare", Type::Void, false, true)
        .unwrap();
    let x = module.add_argument(f, Type::Integer(8), None).unwrap();
    let y = module.add_argument(f, Type::Integer(8), None).unwrap();
    let layout = DataLayout::default();
    let mut context = RecurrenceExpressions::new(&module, &layout);
    let a = context.unknown(x).unwrap().unwrap();
    let b = context.unknown(y).unwrap().unwrap();
    for &kind in K::ALL {
        let form = context.min_max(kind, &[a.clone(), b.clone()]).unwrap();
        assert_eq!(
            context.min_max(kind, &[b.clone(), a.clone()]).unwrap(),
            form
        );
        for left in 0..256 {
            for right in 0..256 {
                let signed = |value: i32| if value >= 128 { value - 256 } else { value };
                let (aa, bb) = if kind.is_signed() {
                    (signed(left), signed(right))
                } else {
                    (left, right)
                };
                let expected = if kind.is_maximum() {
                    aa.max(bb)
                } else {
                    aa.min(bb)
                };
                assert_eq!(
                    evaluate(&context, &form, &[(x, left.into()), (y, right.into())]),
                    wrap(BigInt::from(expected), 8)
                );
            }
        }
    }
}

#[test]
fn minmax_normalization_folds_constants_deduplicates_and_preserves_truncation_barriers() {
    use llparse::llvm_analysis::recurrence::MinMaxKind as K;
    let mut module = Module::new();
    let f = module
        .add_function_signature("widths", Type::Void, false, true)
        .unwrap();
    let x = module.add_argument(f, Type::Integer(16), None).unwrap();
    let y = module.add_argument(f, Type::Integer(16), None).unwrap();
    let layout = DataLayout::default();
    let mut context = RecurrenceExpressions::new(&module, &layout);
    let a = context.unknown(x).unwrap().unwrap();
    let b = context.unknown(y).unwrap().unwrap();
    let negative = context.constant(16, -1).unwrap();
    let positive = context.constant(16, 7).unwrap();
    for (kind, expected) in [(K::SMax, 7), (K::UMax, -1), (K::SMin, -1), (K::UMin, 7)] {
        let folded = context
            .min_max(kind, &[negative.clone(), positive.clone()])
            .unwrap();
        assert_eq!(folded.constant().to_bigint(), BigInt::from(expected));
        let count = context.term_count();
        assert_eq!(context.min_max(kind, &[a.clone(), a.clone()]).unwrap(), a);
        assert_eq!(context.term_count(), count);
    }
    let wide = context.min_max(K::UMax, &[a.clone(), b.clone()]).unwrap();
    let flattened = context
        .min_max(K::UMax, &[wide.clone(), a.clone(), positive])
        .unwrap();
    let Term::MinMax { operands, .. } = context.term(flattened.terms()[0].0).unwrap() else {
        panic!()
    };
    assert_eq!(operands.len(), 3);
    assert!(operands[0].is_constant());
    let narrow = context.truncate(&wide, 8).unwrap();
    let seven = context.constant(8, 7).unwrap();
    let outer = context.min_max(K::UMax, &[narrow.clone(), seven]).unwrap();
    assert_eq!(
        evaluate(&context, &outer, &[(x, 256.into()), (y, 255.into())]),
        BigInt::from(7)
    );
    let Term::MinMax { bits, operands, .. } = context.term(outer.terms()[0].0).unwrap() else {
        panic!()
    };
    assert_eq!(*bits, 8);
    assert!(operands.iter().all(|operand| operand.bits() == 8));
    assert!(operands.iter().any(|operand| operand == &narrow));
    let mut other = RecurrenceExpressions::new(&module, &layout);
    let foreign = other.constant(16, 0).unwrap();
    let small = context.constant(8, 1).unwrap();
    let count = context.term_count();
    assert_eq!(context.min_max(K::SMax, &[]), Err(E::EmptyOperands));
    assert_eq!(
        context.min_max(K::SMax, &[a.clone(), foreign]),
        Err(E::ForeignExpression)
    );
    assert_eq!(
        context.min_max(K::SMax, &[a, small]),
        Err(E::WidthMismatch { left: 16, right: 8 })
    );
    assert_eq!(context.term_count(), count);
}
