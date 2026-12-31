use llparse::driver::{self, Options, Selection};
use llparse::ir::OperationId;
use llparse::isel::rewrite::builder::{self, Const};
use llparse::isel::rewrite::split_block::split_after;
use llparse::isel::rewrite::{
    RewriteContext, RewriteRule, apply_rewrites, rewrite_calls, rewrite_operation, rewrites_of,
};
use llparse::mir::generic::Fields;
use llparse::mir::state::input_state;
use llparse::mir::{GenericOp, LlvmType, Module};
use num_bigint::BigInt;

const SOURCE: &str = "declare i32 @foo(i32)\ndeclare i32 @foobar(i32)\ndeclare i32 @other(i32)\n\
define i32 @f(i32 %x) {\n  %a = add i32 %x, 0\n  %c = call i32 @foo(i32 %a)\n  %d = call i32 @foobar(i32 %c)\n  %e = call i32 @other(i32 %d)\n  %g = add i32 %e, %x\n  ret i32 %g\n}\n";

fn module() -> Module {
    module_from(SOURCE)
}

fn module_from(source: &str) -> Module {
    let options = Options {
        selection: Selection {
            stop_after: Some("isel.llvm2mir.llvm2mir".into()),
            ..Selection::default()
        },
        ..Options::default()
    };
    let text = driver::compile_llvm(source, &options)
        .unwrap()
        .into_utf8()
        .unwrap();
    let mut module = llparse::mir_parse::parse_file(&text).unwrap();
    let source: String = module.data_blocks.iter().map(|b| b.text.as_str()).collect();
    module.data = Some(
        llparse::llvm_parse::parse_module_unverified_with_options(
            &source,
            llparse::llvm_parse::ParseOptions {
                python_declarations: true,
                ..Default::default()
            },
        )
        .unwrap(),
    );
    module
}

type Cx<'a> = RewriteContext<'a, ()>;

fn with_context<R>(module: &mut Module, run: impl FnOnce(&mut Cx<'_>) -> R) -> R {
    let Module {
        contexts,
        functions,
        data,
        ..
    } = module;
    let context = &mut contexts[0];
    let mut cx = RewriteContext::new(context, &functions[0], data, ());
    run(&mut cx)
}

fn calls(module: &mut Module) -> Vec<OperationId> {
    with_context(module, |cx| {
        cx.blocks()
            .into_iter()
            .flat_map(|b| cx.context.block(b).operations().to_vec())
            .filter(|&op| cx.context.opcode(op) == GenericOp::Call.id())
            .collect()
    })
}

#[test]
fn callee_chains_run_before_operation_chains_and_the_first_rule_wins() {
    let mut module = module();
    let log = std::rc::Rc::new(std::cell::RefCell::new(Vec::<String>::new()));
    let note = |text: &'static str, result: bool| {
        let log = log.clone();
        move |_: &mut Cx<'_>, _: OperationId| {
            log.borrow_mut().push(text.to_string());
            result
        }
    };
    let rewrites = rewrites_of(vec![
        RewriteRule::new("any", note("any", false)).on_operations(&[GenericOp::Call]),
        RewriteRule::new("foo-declines", note("foo-declines", false)).on_callees(&["foo"]),
        RewriteRule::new("foo", note("foo", true)).on_callees(&["foo"]),
        RewriteRule::new("foo-late", note("foo-late", true)).on_callees(&["foo"]),
        RewriteRule::new("prefix", note("prefix", true)).on_callee_prefixes(&["foob"]),
    ]);
    with_context(&mut module, |cx| {
        apply_rewrites(&rewrites, cx, false).unwrap()
    });
    // @foo: its chain stops at the first rule that handles it; @foobar by prefix; @other by the
    // operation chain only.
    assert_eq!(*log.borrow(), ["foo-declines", "foo", "prefix", "any"]);
}

#[test]
#[should_panic(expected = "overlaps")]
fn callee_keys_may_not_overlap() {
    let _ = rewrites_of(vec![
        RewriteRule::<()>::new("mem", |_, _| true).on_callee_prefixes(&["mem"]),
        RewriteRule::new("memcpy", |_, _| true).on_callees(&["memcpy"]),
    ]);
}

#[test]
fn rules_that_change_opcodes_in_a_cycle_are_an_error_and_erased_operations_are_skipped() {
    let mut module = module();
    let rename = |to: GenericOp| {
        move |cx: &mut Cx<'_>, op: OperationId| {
            cx.context.set_operation_name(op, to.id());
            true
        }
    };
    let cycle = rewrites_of(vec![
        RewriteRule::new("add_to_sub", rename(GenericOp::Sub)).on_operations(&[GenericOp::Add]),
        RewriteRule::new("sub_to_add", rename(GenericOp::Add)).on_operations(&[GenericOp::Sub]),
    ]);
    let error = with_context(&mut module, |cx| apply_rewrites(&cycle, cx, true)).unwrap_err();
    assert!(error.contains("cycle"), "{error}");

    let mut module = self::module();
    let erase = rewrites_of(vec![
        RewriteRule::new("erase", |cx: &mut Cx<'_>, op| {
            let a = cx.result(op);
            let x = cx.input(a, 0);
            builder::replace_pure(cx.context, op, x);
            true
        })
        .on_operations(&[GenericOp::Add]),
    ]);
    let changed = with_context(&mut module, |cx| apply_rewrites(&erase, cx, true)).unwrap();
    assert!(changed);
    assert!(module.verify().is_empty(), "{:?}", module.verify());
}

#[test]
fn calls_are_one_snapshot_and_other_rules_are_refused() {
    let mut module = module();
    let seen = std::rc::Rc::new(std::cell::Cell::new(0));
    let counter = seen.clone();
    let rewrites = rewrites_of(vec![
        RewriteRule::new("count", move |_: &mut Cx<'_>, _| {
            counter.set(counter.get() + 1);
            false
        })
        .on_operations(&[GenericOp::Call]),
    ]);
    with_context(&mut module, |cx| rewrite_calls(&rewrites, cx).unwrap());
    assert_eq!(seen.get(), 3);
    let refused = rewrites_of(vec![
        RewriteRule::<()>::new("refused", |_, _| false).on_operations(&[GenericOp::Add]),
    ]);
    assert!(with_context(&mut module, |cx| rewrite_calls(&refused, cx)).is_err());
}

#[test]
fn build_call_replaces_a_call_and_splitting_keeps_the_module_valid() {
    let mut module = module();
    let call = calls(&mut module)[0];
    with_context(&mut module, |cx| {
        // A new call of another function, on the old call's arguments and state position.
        let callee = llparse::isel::rewrite::matchers::operand_value(
            cx.context,
            cx.context.operation(call).operands()[0],
        );
        let args = cx.call_arguments(call);
        let properties = llparse::isel::calls::build_call_properties(
            GenericOp::Call,
            Fields::new().function_type(&LlvmType::parse("i32 (i32)").unwrap()),
            None,
        )
        .unwrap();
        let block = cx.block_of(call);
        let operands: Vec<_> = std::iter::once(callee).chain(args).collect();
        let new = cx
            .build_call(block, LlvmType::Integer(32), &operands, properties)
            .unwrap();
        builder::replace_call(cx.context, call, new);
        let record = llparse::isel::rewrite::matchers::call_view(cx.context, new).unwrap();
        assert_eq!(record.num_arguments, 1);
    });
    assert!(module.verify().is_empty(), "{:?}", module.verify());
    // Split behind the second call: what depends on it moves to a new block.
    let call = calls(&mut module)[1];
    let before = with_context(&mut module, |cx| cx.blocks().len());
    with_context(&mut module, |cx| {
        let function = cx.function;
        let mut names = llparse::isel::rewrite::BlockNames::new(cx.context, function);
        let (join, _state) = split_after(cx.context, function, &mut names, call, "after");
        // The caller ends the old block: here it just jumps to the join with the call's state.
        let old = cx.context.operation(call).block.unwrap();
        let state = llparse::mir::state::state_result(cx.context, call);
        cx.branch(old, None, &[(join, &[state])], None).unwrap();
    });
    assert_eq!(
        with_context(&mut module, |cx| cx.blocks().len()),
        before + 1
    );
    assert!(module.verify().is_empty(), "{:?}", module.verify());
    let text = llparse::mir_print::print_file(&module).into_utf8().unwrap();
    let tail = text.split("^after(").nth(1).expect("the new block");
    assert!(
        tail.contains("g.return") && tail.contains("g.add"),
        "{text}"
    );
    assert!(
        !text.split("^after(").next().unwrap().contains("g.return"),
        "{text}"
    );
    let _ = (
        BigInt::from(0),
        Const::Null(LlvmType::Void),
        rewrite_operation::<()>,
        input_state,
    );
}

#[test]
fn declaring_a_function_adds_it_to_the_data_once() {
    let mut module = module();
    let function_type = LlvmType::parse("double (double, ptr, ...)").unwrap();
    with_context(&mut module, |cx| {
        cx.declare_function("sqrt", &function_type);
        cx.declare_function("sqrt", &function_type);
        cx.declare_function("foo", &LlvmType::parse("i32 (i32)").unwrap());
    });
    let data = module.data.as_ref().unwrap();
    let text = llparse::llvm_print::print_module_unverified(data).unwrap();
    assert_eq!(
        text.matches("declare double @sqrt(double, ptr, ...)")
            .count(),
        1,
        "{text}"
    );
    assert_eq!(text.matches("@foo(").count(), 1, "{text}");
}

mod watched {
    use super::*;
    use llparse::isel::rewrite::debug::{
        RewriteDebug, active, print_rewrite_limits, print_rewrite_statistics, rewrite_debugging,
    };

    /// An add becomes a sub.
    fn add_to_sub(cx: &mut Cx<'_>, op: OperationId) -> bool {
        cx.context.set_operation_name(op, GenericOp::Sub.id());
        true
    }

    fn add_probe() -> RewriteRule<()> {
        RewriteRule::new("R_ADD_PROBE", add_to_sub).on_operations(&[GenericOp::Add])
    }

    fn decline_sub() -> RewriteRule<()> {
        RewriteRule::new("R_DECLINE_SUB", |_, _| false).on_operations(&[GenericOp::Sub])
    }

    fn watched(
        debug: RewriteDebug,
        rules: Vec<RewriteRule<()>>,
        fixpoint: bool,
    ) -> (Result<bool, String>, RewriteDebug, Module) {
        let mut module = module();
        let rewrites = rewrites_of(rules);
        let (result, debug) = rewrite_debugging(Some(debug), || {
            with_context(&mut module, |cx| apply_rewrites(&rewrites, cx, fixpoint))
        });
        (result, debug.expect("the watch"), module)
    }

    fn opcodes(module: &mut Module, op: GenericOp) -> usize {
        with_context(module, |cx| {
            cx.blocks()
                .into_iter()
                .flat_map(|b| cx.context.block(b).operations().to_vec())
                .filter(|&o| cx.context.opcode(o) == op.id())
                .count()
        })
    }

    #[test]
    #[should_panic(expected = "Rewrite rule keyless has no key")]
    fn rewrites_of_refuses_a_rule_without_a_key() {
        let _ = rewrites_of(vec![RewriteRule::<()>::new("keyless", add_to_sub)]);
    }

    #[test]
    fn rewrites_of_refuses_a_rule_twice_for_a_key() {
        let cases: Vec<fn() -> Vec<RewriteRule<()>>> = vec![
            || vec![add_probe(), add_probe()],
            || {
                vec![
                    add_probe(),
                    RewriteRule::new("R_ADD_PROBE", add_to_sub)
                        .on_operations(&[GenericOp::Sub, GenericOp::Add]),
                ]
            },
            || {
                vec![
                    RewriteRule::new("twice", add_to_sub)
                        .on_operations(&[GenericOp::Add, GenericOp::Add]),
                ]
            },
            || {
                vec![
                    RewriteRule::new("foo", |_, _| false).on_callees(&["foo"]),
                    RewriteRule::new("foo", |_, _| false).on_callees(&["foo"]),
                ]
            },
            || {
                vec![
                    RewriteRule::new("bar", |_, _| false).on_callee_prefixes(&["ba"]),
                    RewriteRule::new("bar", |_, _| false).on_callee_prefixes(&["ba"]),
                ]
            },
        ];
        for case in cases {
            let error = std::panic::catch_unwind(|| rewrites_of(case())).err();
            let message = error
                .as_ref()
                .and_then(|e| e.downcast_ref::<String>())
                .expect("a refusal");
            assert!(message.contains("is given twice for"), "{message}");
        }
    }

    #[test]
    fn statistics_count_calls_and_applications() {
        let (result, debug, _) = watched(
            RewriteDebug::default(),
            vec![add_probe(), decline_sub()],
            true,
        );
        assert!(result.unwrap());
        // The add (`add %x, 0` is gone) becomes a sub, whose chain declines it then and on the
        // next scan.
        assert_eq!(debug.calls.get("R_ADD_PROBE"), Some(&1));
        assert_eq!(debug.calls.get("R_DECLINE_SUB"), Some(&2));
        assert_eq!(debug.applications.get("R_ADD_PROBE"), Some(&1));
        assert_eq!(debug.applications.get("R_DECLINE_SUB"), None);
        let mut out = String::new();
        print_rewrite_statistics(&debug, &mut out);
        assert_eq!(
            out.lines().collect::<Vec<_>>(),
            [
                "rewrite rules: 1 applications",
                "         1 of        1  R_ADD_PROBE",
                "         0 of        2  R_DECLINE_SUB",
            ]
        );
    }

    #[test]
    fn callee_rules_are_counted() {
        let mut module = module();
        let rewrites = rewrites_of(vec![
            RewriteRule::new("R_FOO_PROBE", |_, _| false).on_callees(&["foo"]),
            RewriteRule::new("R_BAR_PROBE", |_, _| false).on_callee_prefixes(&["foob"]),
        ]);
        let (_, debug) = rewrite_debugging(Some(RewriteDebug::new(true, [])), || {
            with_context(&mut module, |cx| rewrite_calls(&rewrites, cx).unwrap())
        });
        let debug = debug.unwrap();
        assert_eq!(debug.calls.get("R_FOO_PROBE"), Some(&1));
        assert_eq!(debug.calls.get("R_BAR_PROBE"), Some(&1));
        assert!(debug.applications.is_empty());
    }

    #[test]
    fn a_limit_skips_the_rule_after_its_applications() {
        let limits = [("R_ADD_PROBE".to_string(), 0), ("missing".to_string(), 3)];
        let (_, debug, mut module) = watched(
            RewriteDebug::new(false, limits),
            vec![add_probe(), decline_sub()],
            true,
        );
        assert!(debug.calls.is_empty());
        assert_eq!(opcodes(&mut module, GenericOp::Add), 1);
        let mut out = String::new();
        print_rewrite_limits(&debug, &mut out);
        assert_eq!(
            out.lines().collect::<Vec<_>>(),
            [
                "rewrite limit: R_ADD_PROBE never applied",
                "rewrite limit: no rule named missing was tried",
            ]
        );
        let limits = [("R_ADD_PROBE".to_string(), 1)];
        let (_, debug, mut module) = watched(
            RewriteDebug::new(false, limits),
            vec![add_probe(), decline_sub()],
            true,
        );
        assert_eq!(opcodes(&mut module, GenericOp::Add), 0);
        let mut out = String::new();
        print_rewrite_limits(&debug, &mut out);
        assert_eq!(
            out,
            "rewrite limit: R_ADD_PROBE applied 1 of at most 1 times, last to add in f\n"
        );
    }

    fn decline_after_emitting(cx: &mut Cx<'_>, _: OperationId) -> bool {
        let function = cx.function;
        llparse::isel::generic_build::build_iconst(
            cx.context,
            function,
            LlvmType::Integer(32),
            12345,
        );
        false
    }

    fn decline_after_changing_properties(cx: &mut Cx<'_>, op: OperationId) -> bool {
        let properties = cx
            .context
            .properties_mut::<llparse::mir::OperationProperties>(op)
            .unwrap();
        let llparse::mir::generic::GenericProps::BinOp(record) = properties.generic_mut() else {
            panic!("a binary operation");
        };
        record.unpredictable = true;
        false
    }

    #[test]
    fn the_check_names_a_rule_that_breaks_the_contract() {
        type Callback = fn(&mut Cx<'_>, OperationId) -> bool;
        let cases: [(&'static str, Callback, &str); 3] = [
            (
                "decline_after_emitting",
                decline_after_emitting,
                "decline_after_emitting declined add in f but changed +1 blocks and operations",
            ),
            (
                "decline_after_changing_properties",
                decline_after_changing_properties,
                "decline_after_changing_properties declined add in f but changed add: properties",
            ),
            (
                "accept_without_change",
                |_, _| true,
                "accept_without_change accepted add in f without changing anything the check \
                 compares",
            ),
        ];
        for (name, callback, message) in cases {
            let rule = || RewriteRule::new(name, callback).on_operations(&[GenericOp::Add]);
            let (result, _, _) = watched(RewriteDebug::new(true, []), vec![rule()], false);
            assert_eq!(result.unwrap_err(), message);
            assert!(!active());
            // Unwatched, nothing looks.
            let mut module = module();
            let rewrites = rewrites_of(vec![rule()]);
            assert!(with_context(&mut module, |cx| apply_rewrites(&rewrites, cx, false)).is_ok());
        }
    }

    #[test]
    fn the_check_accepts_rules_that_keep_the_contract() {
        let (result, debug, _) = watched(
            RewriteDebug::new(true, []),
            vec![add_probe(), decline_sub()],
            true,
        );
        assert!(result.unwrap());
        assert_eq!(debug.applications.get("R_ADD_PROBE"), Some(&1));
    }

    #[test]
    fn watching_ends_with_its_block() {
        assert!(!active());
        let rules = vec![
            add_probe(),
            RewriteRule::new("sub_to_add", |cx: &mut Cx<'_>, op| {
                cx.context.set_operation_name(op, GenericOp::Add.id());
                true
            })
            .on_operations(&[GenericOp::Sub]),
        ];
        let (result, _, _) = watched(RewriteDebug::default(), rules, true);
        assert!(result.unwrap_err().contains("cycle"));
        assert!(!active());
    }

    /// The few compilations that run with the check on: every rule of every registry, call
    /// preparation to scalar legalization.
    #[test]
    fn rules_keep_the_contract_on_whole_compilations() {
        for path in [
            "inputs/queens.ll",
            "inputs/fannkuch.ll",
            "inputs/heapsort.ll",
            "x86/memory/load_narrowing.ll",
            "x86/memory/masked_memory.ll",
            "x86/vector/loop_lanes.ll",
            "x86/arith/free_width_bits.ll",
        ] {
            let source = std::fs::read_to_string(
                std::path::Path::new(env!("CARGO_MANIFEST_DIR"))
                    .join("python/test")
                    .join(path),
            )
            .unwrap();
            let (result, debug) = llparse::deep_stack::run(|| {
                rewrite_debugging(Some(RewriteDebug::new(true, [])), || {
                    driver::compile_llvm(&source, &Options::default()).map(|_| ())
                })
            });
            result.unwrap_or_else(|e| panic!("{path}: {e}"));
            assert!(!debug.unwrap().calls.is_empty(), "{path}");
        }
    }
}

#[test]
fn extension_through_add_reuses_only_a_source_that_fits() {
    use GenericOp::{Add, Sext, Trunc};
    use llparse::isel::generic_rewrite::{GenericExtra, rule_extend_through_add};

    // Run just this rule, before any simplification of the truncation.
    for (inner, expected, width) in [
        (8, [Sext, Add, Trunc, Trunc], 64),
        (32, [Sext, Trunc, Add, Sext], 16),
    ] {
        let mut module = module_from(&format!(
            "define i64 @f(i{inner} %z) {{
                %s = sext i{inner} %z to i64
                %t = trunc i64 %s to i16
                %a = add nsw i16 %t, 1
                %r = sext i16 %a to i64
                ret i64 %r
            }}\n"
        ));
        let mut cx = RewriteContext::new(
            &mut module.contexts[0],
            &module.functions[0],
            &mut module.data,
            GenericExtra::default(),
        );
        let rules = rewrites_of(vec![rule_extend_through_add()]);
        apply_rewrites(&rules, &mut cx, true).unwrap();
        llparse::mir::definition_order::sort_into_definition_order(cx.context, cx.function);
        let mut actual = Vec::new();
        for block in cx.blocks() {
            for &op in cx.context.block(block).operations() {
                if let Some(kind @ (Sext | Trunc | Add)) = GenericOp::from_id(cx.context.opcode(op))
                {
                    if kind == Add {
                        assert_eq!(
                            llparse::isel::rewrite::matchers::int_constant(
                                cx.context,
                                cx.input(cx.result(op), 1)
                            ),
                            Some(&BigInt::from(1))
                        );
                        assert_eq!(cx.value_type(cx.result(op)), LlvmType::Integer(width));
                    }
                    actual.push(kind);
                }
            }
        }
        assert_eq!(actual, expected, "i{inner}");
    }
}

#[test]
fn truncated_sign_extension_in_array_indices() {
    let asm = driver::compile_llvm(
        include_str!("../fixtures/truncated_sign_extension.ll"),
        &Options::default(),
    )
    .unwrap()
    .into_utf8()
    .unwrap();
    for (function, instruction) in [
        ("wide_source", "movswq"),
        ("narrow_source", "movsbq"),
        ("byte_index", "movsbq"),
        ("sum_index", "movswq"),
        ("unsigned_index", "movzwl"),
    ] {
        let (_, body) = asm.split_once(&format!("{function}:")).unwrap();
        let body = body.split_once("retq").unwrap().0;
        if function == "narrow_source" {
            assert!(!body.contains("movswq"), "{body}");
        }
        assert!(body.contains(instruction), "{function}: {body}");
    }
}

#[test]
fn split_fused_operation() {
    use llparse::isel::{contraction::rule_form_fma, rewrite::matchers as g};
    use llparse::mir::generic::GenericProps;

    fn fused(cx: &Cx<'_>) -> Vec<OperationId> {
        cx.blocks()
            .into_iter()
            .flat_map(|b| cx.context.block(b).operations().iter().copied())
            .filter(|&op| cx.context.opcode(op) == GenericOp::Fma.id())
            .collect()
    }

    let mut module = module_from(
        r#"
declare <4 x double> @llvm.fma.v4f64(<4 x double>, <4 x double>, <4 x double>)
define void @f(ptr %p, ptr %q, ptr %r) {
  %x = load <4 x double>, ptr %p
  %y = load <4 x double>, ptr %q
  %z = load <4 x double>, ptr %r
  %v = call contract <4 x double> @llvm.fma.v4f64(<4 x double> %x, <4 x double> %y, <4 x double> %z)
  store <4 x double> %v, ptr %r
  ret void
}
"#,
    );
    // Model a target that contracts before splitting.
    let props = with_context(&mut module, |cx| {
        assert!(apply_rewrites(&rewrites_of(vec![rule_form_fma()]), cx, false).unwrap());
        let ops = fused(cx);
        assert_eq!(ops.len(), 1);
        let props = g::generic(cx.context, ops[0]);
        assert!(matches!(props, GenericProps::FMA(fma) if fma.flags.0 != 0));
        props.clone()
    });
    assert!(llparse::x86::vector_legalize::legalize_x86_vectors(&mut module, 0).unwrap());
    with_context(&mut module, |cx| {
        let pieces = fused(cx);
        assert_eq!(pieces.len(), 2);
        for op in pieces {
            assert_eq!(g::generic(cx.context, op), &props);
            let args = g::data_inputs(cx.context, op);
            assert_eq!(args.len(), 3);
            for arg in args {
                assert_eq!(cx.value_type(arg), LlvmType::from_mir_text("<2 x double>"));
            }
        }
    });
    assert!(module.verify().is_empty(), "{:?}", module.verify());
}
