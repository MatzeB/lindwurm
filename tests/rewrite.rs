use llparse::driver::{self, Options, Selection};
use llparse::ir::OperationId;
use llparse::isel::rewrite::builder::{self, Arg, Const};
use llparse::isel::rewrite::split_block::split_after;
use llparse::isel::rewrite::{
    RewriteContext, RewriteRule, apply_rewrites, rewrite_calls, rewrite_operation, rewrites_of,
};
use llparse::mir::generic::Fields;
use llparse::mir::state::input_state;
use llparse::mir::{self, GenericOp, LlvmType, Module};
use num_bigint::BigInt;

const SOURCE: &str = "declare i32 @foo(i32)\ndeclare i32 @foobar(i32)\ndeclare i32 @other(i32)\n\
define i32 @f(i32 %x) {\n  %a = add i32 %x, 0\n  %c = call i32 @foo(i32 %a)\n  %d = call i32 @foobar(i32 %c)\n  %e = call i32 @other(i32 %d)\n  %g = add i32 %e, %x\n  ret i32 %g\n}\n";

fn module() -> Module {
    let options = Options {
        selection: Selection {
            stop_after: Some("isel.llvm2mir.llvm2mir".into()),
            ..Selection::default()
        },
        ..Options::default()
    };
    let text = driver::compile_llvm(SOURCE, &options).unwrap();
    let mut module = mir::parse_file(&text).unwrap();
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

fn with_context<R>(module: &mut Module, run: impl FnOnce(&mut RewriteContext<'_, ()>) -> R) -> R {
    let Module {
        context,
        functions,
        data,
        ..
    } = module;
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
        move |_: &mut RewriteContext<'_, ()>, _: OperationId| {
            log.borrow_mut().push(text.to_string());
            result
        }
    };
    let rewrites = rewrites_of(vec![
        RewriteRule::new(note("any", false)).on_operations(&[GenericOp::Call]),
        RewriteRule::new(note("foo-declines", false)).on_callees(&["foo"]),
        RewriteRule::new(note("foo", true)).on_callees(&["foo"]),
        RewriteRule::new(note("foo-late", true)).on_callees(&["foo"]),
        RewriteRule::new(note("prefix", true)).on_callee_prefixes(&["foob"]),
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
        RewriteRule::<()>::new(|_, _| true).on_callee_prefixes(&["mem"]),
        RewriteRule::new(|_, _| true).on_callees(&["memcpy"]),
    ]);
}

#[test]
fn rules_that_change_opcodes_in_a_cycle_are_an_error_and_erased_operations_are_skipped() {
    let mut module = module();
    let rename = |to: GenericOp| {
        move |cx: &mut RewriteContext<'_, ()>, op: OperationId| {
            cx.context.set_operation_name(op, to.id());
            true
        }
    };
    let cycle = rewrites_of(vec![
        RewriteRule::new(rename(GenericOp::Sub)).on_operations(&[GenericOp::Add]),
        RewriteRule::new(rename(GenericOp::Add)).on_operations(&[GenericOp::Sub]),
    ]);
    let error = with_context(&mut module, |cx| apply_rewrites(&cycle, cx, true)).unwrap_err();
    assert!(error.contains("cycle"), "{error}");

    let mut module = self::module();
    let erase = rewrites_of(vec![
        RewriteRule::new(|cx: &mut RewriteContext<'_, ()>, op| {
            let a = llparse::isel::rewrite::matchers::result_value(cx.context, op);
            let x = llparse::isel::rewrite::matchers::input_value(cx.context, a, 0);
            builder::replace_pure(cx.context, op, &Arg::Value(x));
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
        RewriteRule::new(move |_: &mut RewriteContext<'_, ()>, _| {
            counter.set(counter.get() + 1);
            false
        })
        .on_operations(&[GenericOp::Call]),
    ]);
    with_context(&mut module, |cx| rewrite_calls(&rewrites, cx).unwrap());
    assert_eq!(seen.get(), 3);
    let refused = rewrites_of(vec![
        RewriteRule::<()>::new(|_, _| false).on_operations(&[GenericOp::Add]),
    ]);
    assert!(with_context(&mut module, |cx| rewrite_calls(&refused, cx)).is_err());
}

#[test]
fn emit_replaces_a_call_and_splitting_keeps_the_module_valid() {
    let mut module = module();
    let call = calls(&mut module)[0];
    with_context(&mut module, |cx| {
        // A new call of another function, on the old call's arguments and state position.
        let args = llparse::isel::rewrite::matchers::call_arguments(cx.context, call);
        let mut operands = vec![Arg::Value(llparse::isel::rewrite::matchers::operand_value(
            cx.context,
            cx.context.operation(call).operands()[0],
        ))];
        operands.extend(args.iter().map(|&a| Arg::Value(a)));
        let mut fields = Fields::default();
        fields.set("function_type", mir::Type::Llvm("\"i32 (i32)\"".into()));
        let new = builder::emit_before(
            cx.context,
            None,
            call,
            GenericOp::Call,
            Some(&LlvmType::Integer(32)),
            &operands,
            fields,
        )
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
        builder::emit(
            cx.context,
            None,
            old,
            GenericOp::Br,
            None,
            &[],
            builder::Options::default(),
            Fields::default(),
        )
        .unwrap();
        cx.context.add_successor(old, join, &[state]);
    });
    assert_eq!(
        with_context(&mut module, |cx| cx.blocks().len()),
        before + 1
    );
    assert!(module.verify().is_empty(), "{:?}", module.verify());
    let text = mir::print_file(&module);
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
