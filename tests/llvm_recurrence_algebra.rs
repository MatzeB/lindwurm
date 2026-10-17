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
fn encode(context: &RecurrenceExpressions<'_>, module: &Module, form: &Linear) -> String {
    let terms: Vec<_> = form
        .terms()
        .iter()
        .map(|(term, coefficient)| {
            let term = match context.term(*term).unwrap() {
                Term::Value(value) => module.name(*value).unwrap().unwrap().to_string(),
                Term::Extended {
                    value,
                    signed,
                    bits,
                } => format!(
                    "{}{bits}({})",
                    if *signed { "s" } else { "u" },
                    encode(context, module, value)
                ),
            };
            format!("{term}={coefficient}")
        })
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
fn evaluate(
    context: &RecurrenceExpressions<'_>,
    form: &Linear,
    values: &[(ValueId, BigInt)],
) -> BigInt {
    let mut sum = form.constant().to_bigint();
    for (id, coefficient) in form.terms() {
        let value = match context.term(*id).unwrap() {
            Term::Value(value) => values.iter().find(|(id, _)| id == value).unwrap().1.clone(),
            Term::Extended { value, signed, .. } => {
                let mut result = evaluate(context, value, values);
                if !signed && result < BigInt::zero() {
                    result += BigInt::from(1) << value.bits();
                }
                result
            }
        };
        sum += coefficient.to_bigint() * value;
    }
    wrap(sum, form.bits())
}

#[test]
fn canonical_algebra_matches_588_pinned_python_results() {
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
                "sext" | "zext" => context.extend(&a, row[0] == "sext", destination).unwrap(),
                _ => panic!("unknown fixture operation"),
            };
            encode(&context, &module, &result)
        };
        assert_eq!(actual, row[12], "fixture case {count}: {line}");
        count += 1;
    }
    assert_eq!(count, 588);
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
    let sum = context
        .add(&a, &context.constant(257, 1).unwrap(), 1)
        .unwrap();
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
    let other = RecurrenceExpressions::new(&module, &layout);
    let other_root = other.constant(258, 1).unwrap();
    assert!(!data.owns(&other_root));
    let other_term = other.into_data();
    assert_eq!(other_term.term(extension), Err(E::ForeignExpression));
    assert_eq!(other_term.term_bits(extension), Err(E::ForeignExpression));
}
