use llparse::driver::{self, Options, Selection};

const ABS: &str = "define i32 @abs(i32 %x) {\n  %neg = sub i32 0, %x\n  %lt = icmp slt i32 %x, 0\n  %result = select i1 %lt, i32 %neg, i32 %x\n  ret i32 %result\n}\n";

#[test]
fn passes_resolve_by_qualified_name_or_unique_leaf() {
    assert_eq!(
        driver::resolve_stage("llvm2mir").unwrap(),
        "isel.llvm2mir.llvm2mir"
    );
    assert_eq!(
        driver::resolve_stage("x86.strength_reduction.x86_strength_reduce").unwrap(),
        "x86.strength_reduction.x86_strength_reduce"
    );
    let error = driver::resolve_stage("no_such_pass").unwrap_err();
    assert!(error.to_string().contains("use --list-passes"), "{error}");
}

#[test]
fn header_options_apply_before_explicit_ones() {
    let header =
        driver::header_options("// RUN: --stop-after=llvm2mir\n// RUN: --function f\nfunc @f {}\n")
            .unwrap();
    assert_eq!(header, ["--stop-after=llvm2mir", "--function", "f"]);
    let mut selection = Selection::default();
    let rest = driver::parse_selection(&header[..1], &mut selection).unwrap();
    assert!(rest.is_empty());
    assert_eq!(
        selection.stop_after.as_deref(),
        Some("isel.llvm2mir.llvm2mir")
    );
}

#[test]
fn llvm_stops_before_and_after_the_transfer() {
    let stop = |name: &str, before: bool| {
        let mut selection = Selection::default();
        let name = Some(driver::resolve_stage(name).unwrap().to_string());
        if before {
            selection.stop_before = name;
        } else {
            selection.stop_after = name;
        }
        driver::compile_llvm(
            ABS,
            &Options {
                selection,
                ..Options::default()
            },
        )
        .unwrap()
        .into_utf8()
        .unwrap()
    };
    assert!(stop("llvm2mir", true).starts_with("define i32 @abs"));
    assert!(stop("x86_strength_reduce", false).starts_with("define i32 @abs"));
    let mir = stop("llvm2mir", false);
    assert!(
        mir.contains("func @abs {") && mir.contains("g.select"),
        "{mir}"
    );
}

#[test]
fn mir_input_is_reprinted_and_selected_by_function() {
    let to_mir = Options {
        selection: Selection {
            stop_after: Some("isel.llvm2mir.llvm2mir".into()),
            ..Selection::default()
        },
        ..Options::default()
    };
    let mir = driver::compile_llvm(ABS, &to_mir)
        .unwrap()
        .into_utf8()
        .unwrap();
    let again = driver::compile("abs.mi", &mir, &Options::default())
        .unwrap()
        .into_utf8()
        .unwrap();
    assert_eq!(again, mir);
    let missing = Options {
        functions: vec!["other".into()],
        ..Options::default()
    };
    assert!(driver::compile("abs.mi", &mir, &missing).is_err());
    let passes = Options {
        selection: Selection {
            run_pass: Some(vec!["isel.llvm2mir.llvm2mir".into()]),
            ..Selection::default()
        },
        ..Options::default()
    };
    assert!(
        driver::compile("abs.mi", &mir, &passes)
            .unwrap_err()
            .to_string()
            .contains("take LLVM input")
    );
}

fn assembly_of(llvm: &str, function: &str) -> String {
    let asm = driver::compile_llvm(llvm, &Options::default())
        .unwrap()
        .into_utf8()
        .unwrap();
    let start = asm.find(&format!("\n{function}:\n")).expect("the function");
    let body = &asm[start..];
    body[..body.find("retq").expect("a return") + 4].to_string()
}

#[test]
fn constant_select_folds_arms_two_to_the_63_apart() {
    // The arms are the bits of +inf and -inf; the difference 2^63 is a shift (Python's
    // `fold_constant_select` works with unbounded integers).
    let llvm = "define i64 @infinities(i8 %x) {\n  %c = icmp sgt i8 %x, -1\n  %r = select i1 %c, i64 9218868437227405312, i64 -4503599627370496\n  ret i64 %r\n}\n";
    let asm = assembly_of(llvm, "infinities");
    assert!(asm.contains("setle") && asm.contains("shlq\t$63"), "{asm}");
    assert!(!asm.contains("cmov"), "{asm}");
}

#[test]
fn cmov_arms_of_pooled_hex_doubles_are_immediates() {
    // Legalization pools the constants as `double 0x7FF0000000000000`; the CMOV's arms read
    // their bits as immediates, not from the pool.
    let llvm = "define double @g(i8 %x) {\n  %c = icmp sgt i8 %x, -1\n  %r = select i1 %c, double 0x7FF0000000000000, double 0xFFF0000000000000\n  ret double %r\n}\n";
    let asm = assembly_of(llvm, "g");
    assert!(
        asm.contains("movabsq\t$18442240474082181120")
            && asm.contains("movabsq\t$9218868437227405312"),
        "{asm}"
    );
    assert!(!asm.contains(".Lconst"), "{asm}");
}

#[test]
fn loop_value_merged_behind_two_exits_is_not_strength_reduced() {
    // `%c` is read behind the join of both exits, which neither exit dominates: Python's
    // `form_lcssa` declines there and strength reduction leaves the loop alone (the exit
    // test stays `icmp eq %next, %n`).
    let llvm = "declare i32 @getc(ptr)\n\
define i32 @f(ptr %p, ptr %base, i64 %off, i64 %n) {\n\
entry:\n  br label %loop\n\
loop:\n  %i = phi i64 [ 0, %entry ], [ %next, %body ]\n  %c = call i32 @getc(ptr %p)\n  %stop = icmp eq i32 %c, 10\n  br i1 %stop, label %early, label %body\n\
body:\n  %b = trunc i32 %c to i8\n  %q = load ptr, ptr %base, align 8\n  %a = getelementptr i8, ptr %q, i64 %off\n  %e = getelementptr i8, ptr %a, i64 %i\n  store i8 %b, ptr %e, align 1\n  %next = add nuw nsw i64 %i, 1\n  %done = icmp eq i64 %next, %n\n  br i1 %done, label %full, label %loop\n\
early:\n  %t = trunc i64 %i to i32\n  br label %join\n\
full:\n  br label %join\n\
join:\n  %r = phi i32 [ %t, %early ], [ 0, %full ]\n  %s = add i32 %r, %c\n  ret i32 %s\n}\n";
    let asm = assembly_of(llvm, "f");
    assert!(asm.contains("cmpq\t%rbp, %r12\n\tjne"), "{asm}");
}

#[test]
fn phi_lagging_an_outer_recurrence_by_a_constant_is_a_recurrence() {
    // `%d` reads `%p` one iteration late and starts at `%cur`, the outer loop's `%prev`
    // plus 8: both are recurrences of the outer loop with the same stride, so `%d` is
    // `{%cur,+,-8}` and the inner loop's addresses share one pointer (as in Python).
    let llvm = "define void @sort(ptr %base, i64 %n) {\n\
entry:\n  br label %outer\n\
outer:\n  %j = phi i64 [ 8, %entry ], [ %jn, %latch ]\n  %prev = phi ptr [ %base, %entry ], [ %cur, %latch ]\n  %cur = getelementptr i8, ptr %base, i64 %j\n  %v = load double, ptr %cur, align 8\n  %pv = load double, ptr %prev, align 8\n  %lt = fcmp olt double %v, %pv\n  br i1 %lt, label %inner, label %latch\n\
inner:\n  %val = phi double [ %l, %inner ], [ %pv, %outer ]\n  %p = phi ptr [ %pn, %inner ], [ %prev, %outer ]\n  %d = phi ptr [ %p, %inner ], [ %cur, %outer ]\n  store double %val, ptr %d, align 8\n  %pn = getelementptr i8, ptr %p, i64 -8\n  %l = load double, ptr %pn, align 8\n  %c = fcmp olt double %v, %l\n  br i1 %c, label %inner, label %exit\n\
exit:\n  br label %latch\n\
latch:\n  %dst = phi ptr [ %cur, %outer ], [ %p, %exit ]\n  store double %v, ptr %dst, align 8\n  %jn = add nuw nsw i64 %j, 8\n  %done = icmp eq i64 %jn, %n\n  br i1 %done, label %ret, label %outer\n\
ret:\n  ret void\n}\n";
    let asm = assembly_of(llvm, "sort");
    assert!(
        asm.contains("movsd\t%xmm0, (%r8)\n\tmovsd\t-16(%r8), %xmm0"),
        "{asm}"
    );
}

fn strength_reduced(llvm: &str) -> String {
    let options = Options {
        selection: Selection {
            stop_after: Some("x86.strength_reduction.x86_strength_reduce".into()),
            ..Selection::default()
        },
        ..Options::default()
    };
    driver::compile_llvm(llvm, &options)
        .unwrap()
        .into_utf8()
        .unwrap()
}

#[test]
fn split_exit_edges_are_named_after_the_unique_exit_names() {
    // Both loops get a `.loopexit` block for the shared exit; the second one is `.loopexit2`
    // by the time its edges are split, so their blocks are `..loopexit2_crit_edge` (Python
    // names blocks uniquely as it makes them).
    let llvm = "define i64 @two(ptr %p, ptr %q, i64 %n, i1 %w) {\n\
  br i1 %w, label %1, label %4\n\
1:\n\
  %i = phi i64 [ 0, %0 ], [ %in, %3 ]\n\
  %a = getelementptr i32, ptr %p, i64 %i\n\
  %x = load i32, ptr %a, align 4\n\
  %c = icmp eq i32 %x, 0\n\
  br i1 %c, label %7, label %2\n\
2:\n\
  %c2 = icmp eq i32 %x, 7\n\
  br i1 %c2, label %7, label %3\n\
3:\n\
  %in = add nuw nsw i64 %i, 1\n\
  %d = icmp eq i64 %in, %n\n\
  br i1 %d, label %8, label %1\n\
4:\n\
  %j = phi i64 [ 0, %0 ], [ %jn, %6 ]\n\
  %b = getelementptr i32, ptr %q, i64 %j\n\
  %y = load i32, ptr %b, align 4\n\
  %e = icmp eq i32 %y, 0\n\
  br i1 %e, label %7, label %5\n\
5:\n\
  %e2 = icmp eq i32 %y, 7\n\
  br i1 %e2, label %7, label %6\n\
6:\n\
  %jn = add nuw nsw i64 %j, 1\n\
  %f = icmp eq i64 %jn, %n\n\
  br i1 %f, label %8, label %4\n\
7:\n\
  %r = phi i64 [ %i, %1 ], [ %i, %2 ], [ %j, %4 ], [ %j, %5 ]\n\
  ret i64 %r\n\
8:\n\
  ret i64 -1\n\
}\n";
    let ir = strength_reduced(llvm);
    for name in [
        "..loopexit_crit_edge:",
        "..loopexit_crit_edge1:",
        "..loopexit2_crit_edge:",
        "..loopexit2_crit_edge1:",
    ] {
        assert!(ir.contains(name), "{name}\n{ir}");
    }
}

/// A loop left early from two blocks to one block with a phi, whose edges are split.
fn two_early_exits(name: &str, entry: &str, result: &str) -> String {
    format!(
        "define i64 @{name}(ptr %p, i64 %n) {{\n\
{entry}:\n  br label %loop\n\
loop:\n\
  %i = phi i64 [ 0, %{entry} ], [ %in, %next ]\n\
  %a = getelementptr i32, ptr %p, i64 %i\n\
  %x = load i32, ptr %a, align 4\n\
  %c = icmp eq i32 %x, 0\n\
  br i1 %c, label %out, label %more\n\
more:\n\
  %c2 = icmp eq i32 %x, 7\n\
  br i1 %c2, label %out, label %next\n\
next:\n\
  %in = add nuw nsw i64 %i, 1\n\
  %d = icmp eq i64 %in, %n\n\
  br i1 %d, label %done, label %loop\n\
out:\n\
  %r = phi i64 [ %i, %loop ], [ %i, %more ]\n\
  %{result} = add i64 %r, 1\n\
  ret i64 %{result}\n\
done:\n\
  ret i64 -1\n\
}}\n"
    )
}

fn split_edge_labels(ir: &str) -> Vec<&str> {
    ir.lines()
        .filter(|line| line.contains("_crit_edge") && line.ends_with(':'))
        .collect()
}

#[test]
fn the_names_of_split_edges_avoid_the_blocks_of_their_own_function_only() {
    // The entry block of the second function has the name that an edge of each would get.
    let llvm = two_early_exits("first", "entry", "s")
        + &two_early_exits("second", "loop.out_crit_edge", "s")
        + &two_early_exits("third", "entry", "s");
    let ir = strength_reduced(&llvm);
    assert_eq!(
        split_edge_labels(&ir),
        [
            "loop.out_crit_edge:",
            "more.out_crit_edge:",
            "loop.out_crit_edge:",
            "loop.out_crit_edge1:",
            "more.out_crit_edge:",
            "loop.out_crit_edge:",
            "more.out_crit_edge:",
        ],
        "{ir}"
    );
}

#[test]
fn the_names_of_split_edges_avoid_instructions_and_arguments() {
    // Python's `Namer` knows all names of the function, not only those of the blocks.
    let llvm = two_early_exits("f", "entry", "loop.out_crit_edge")
        .replace("%n)", "%more.out_crit_edge)")
        .replace("%n\n", "%more.out_crit_edge\n");
    let ir = strength_reduced(&llvm);
    assert_eq!(
        split_edge_labels(&ir),
        ["loop.out_crit_edge1:", "more.out_crit_edge1:"],
        "{ir}"
    );
}

#[test]
fn a_constant_register_is_the_second_operand_of_an_expanded_add() {
    // The formula's base register is the constant -(2^63 - 1), which does not fit an
    // immediate; expanded as a value it still goes second in the add, as in Python.
    let llvm = "declare ptr @alloc(i64)\n\
define ptr @grow() {\n\
entry:\n\
  br label %loop\n\
loop:\n\
  %p = phi ptr [ %q, %next ], [ null, %entry ]\n\
  %i = phi i64 [ %in, %next ], [ 0, %entry ]\n\
  %z = icmp eq ptr %p, null\n\
  br i1 %z, label %check, label %out\n\
check:\n\
  %e = icmp eq i64 %i, 9223372036854775807\n\
  br i1 %e, label %out, label %next\n\
next:\n\
  %in = add nuw nsw i64 %i, 1\n\
  %q = call ptr @alloc(i64 %in)\n\
  %qz = icmp eq ptr %q, null\n\
  br i1 %qz, label %out, label %loop\n\
out:\n\
  %r = phi ptr [ %p, %loop ], [ null, %check ], [ null, %next ]\n\
  ret ptr %r\n\
}\n";
    let ir = strength_reduced(llvm);
    assert!(
        ir.contains("%lsr.add = add i64 %lsr.iv, -9223372036854775807"),
        "{ir}"
    );
}

#[test]
fn a_dead_counter_does_not_pull_the_new_increment_to_its_place() {
    // After the rewrite `%q` and `%qn` only feed each other. Python deletes that cycle
    // before it merges congruent phis, so the increment of `%lsr.iv` stays in the latch
    // instead of moving up to where `%qn` was.
    let llvm = "define ptr @walk(ptr %p, i64 %s, i32 %n) {\n\
entry:\n\
  br label %loop\n\
loop:\n\
  %q = phi ptr [ %p, %entry ], [ %qn, %latch ]\n\
  %i = phi i32 [ %n, %entry ], [ %in, %latch ]\n\
  %qn = getelementptr inbounds [2 x i8], ptr %q, i64 %s\n\
  %v = load i16, ptr %qn, align 2\n\
  %qn2 = getelementptr i8, ptr %qn, i64 2\n\
  %v2 = load i16, ptr %qn2, align 2\n\
  %vs = add i16 %v, %v2\n\
  %z = icmp eq i16 %vs, 0\n\
  br i1 %z, label %latch, label %side\n\
side:\n\
  %w = getelementptr inbounds i8, ptr %q, i64 4\n\
  store i16 0, ptr %w, align 2\n\
  br label %latch\n\
latch:\n\
  %in = add i32 %i, -1\n\
  %c = icmp eq i32 %in, 0\n\
  br i1 %c, label %exit, label %loop\n\
exit:\n\
  %e2 = getelementptr i8, ptr %qn, i64 2\n\
  store i16 1, ptr %e2, align 2\n\
  ret ptr %qn\n\
}\n";
    let ir = strength_reduced(llvm);
    let latch = &ir[ir.find("\nlatch:").expect("the latch")..];
    assert!(
        latch.contains("%scevgep = getelementptr i8, ptr %lsr.iv, i64 %lsr.shl"),
        "{ir}"
    );
}

#[test]
fn a_new_outer_phi_lists_its_edges_in_the_order_of_pythons_use_list() {
    // `%latch` stands in front of `%outer`, so both branches to `%outer` are forward
    // references, which Python's parser attaches in the order of the text: the new phi of
    // the outer loop reads `%entry` first. (A latch behind its header comes first.)
    let llvm = "define void @sort(ptr %base, i64 %n) {\n\
entry:\n\
  br label %outer\n\
latch:\n\
  %dst = phi ptr [ %cur, %outer ], [ %p, %exit ]\n\
  store double %v, ptr %dst, align 8\n\
  %jn = add nuw nsw i64 %j, 8\n\
  %done = icmp eq i64 %jn, %n\n\
  br i1 %done, label %ret, label %outer\n\
outer:\n\
  %j = phi i64 [ 8, %entry ], [ %jn, %latch ]\n\
  %prev = phi ptr [ %base, %entry ], [ %cur, %latch ]\n\
  %cur = getelementptr i8, ptr %base, i64 %j\n\
  %v = load double, ptr %cur, align 8\n\
  %pv = load double, ptr %prev, align 8\n\
  %lt = fcmp olt double %v, %pv\n\
  br i1 %lt, label %inner, label %latch\n\
inner:\n\
  %val = phi double [ %l, %inner ], [ %pv, %outer ]\n\
  %p = phi ptr [ %pn, %inner ], [ %prev, %outer ]\n\
  %d = phi ptr [ %p, %inner ], [ %cur, %outer ]\n\
  store double %val, ptr %d, align 8\n\
  %pn = getelementptr i8, ptr %p, i64 -8\n\
  %l = load double, ptr %pn, align 8\n\
  %c = fcmp olt double %v, %l\n\
  br i1 %c, label %inner, label %exit\n\
exit:\n\
  br label %latch\n\
ret:\n\
  ret void\n\
}\n";
    let ir = strength_reduced(llvm);
    assert!(
        ir.contains("%lsr.iv = phi ptr [ %scevgep, %entry ], [ %scevgep1, %latch ]"),
        "{ir}"
    );
}

#[test]
fn the_uses_of_an_unrolled_body_collapse_into_one() {
    // Eight loads at `row + 1024 * (j + k)`: the search space is too large, so
    // `NarrowSearchSpaceByCollapsingUnrolledCode` makes them fixups of one use at the
    // offsets 0..7168, and one pointer of the outer loop serves all of them.
    let ir = strength_reduced(include_str!("../fixtures/lsr_unrolled_uses.ll"));
    assert_eq!(
        ir.matches("getelementptr i8, ptr @global_data, i64")
            .count(),
        1,
        "{ir}"
    );
    assert!(ir.contains("i64 7168\n"), "{ir}");
}

#[test]
fn names_count_the_values_deleted_since() {
    // Python's namer hands out `lsr.add3`, `lsr.add4`, ... as the expander makes the
    // instructions; those removed again as dead keep their numbers.
    let ir = strength_reduced(include_str!("../fixtures/lsr_unrolled_uses.ll"));
    assert!(ir.contains("%lsr.add5 = add i32 %lsr.shl3, 1"), "{ir}");
    assert!(ir.contains("%lsr.add8 = add i32 %lsr.mul1, 21"), "{ir}");
}

#[test]
fn phis_of_an_enclosing_loop_are_not_merged() {
    // `%k` is `%i` plus one in the outer loop. Python reduces the inner loop and leaves the
    // outer header alone: both phis and both increments stay.
    let llvm = "define void @outer(ptr %p, ptr %q, i64 %n, i64 %m) {\n\
entry:\n\
  br label %head\n\
head:\n\
  %i = phi i64 [ 0, %entry ], [ %i.next, %latch ]\n\
  %k = phi i64 [ 1, %entry ], [ %k.next, %latch ]\n\
  %a = getelementptr i32, ptr %q, i64 %k\n\
  %x = load i32, ptr %a, align 4\n\
  br label %inner\n\
inner:\n\
  %j = phi i64 [ 0, %head ], [ %j.next, %inner ]\n\
  %b = getelementptr i32, ptr %p, i64 %j\n\
  store i32 %x, ptr %b, align 4\n\
  %j.next = add nuw nsw i64 %j, 1\n\
  %c = icmp eq i64 %j.next, %m\n\
  br i1 %c, label %latch, label %inner\n\
latch:\n\
  %s = getelementptr i32, ptr %q, i64 %i\n\
  store i32 %x, ptr %s, align 4\n\
  %k.next = add i64 %k, 1\n\
  %d = icmp eq i64 %k.next, %n\n\
  %i.next = add i64 %i, 1\n\
  br i1 %d, label %exit, label %head\n\
exit:\n\
  ret void\n\
}\n";
    let ir = strength_reduced(llvm);
    assert!(
        ir.contains("%k = phi i64 [ 1, %entry ], [ %k.next, %latch ]"),
        "{ir}"
    );
    assert!(ir.contains("%i.next = add i64 %i, 1\n  br i1 %d"), "{ir}");
}

#[test]
fn steps_of_a_sum_are_looked_up_where_the_sum_goes() {
    // Python's expander puts an invariant in front of the loops it does not vary in, also into
    // a block that branches around the loop, and emits the steps of a sum at the sum's place:
    // it looks for an identical instruction there before it hoists by the operands. One
    // `shl %3, 1` serves the preheader, and the second `add %3, %26` is made again.
    let ir = strength_reduced(include_str!("../fixtures/lsr_step_placement.ll"));
    assert_eq!(ir.matches("shl i32 %3, 1").count(), 1, "{ir}");
    assert!(ir.contains("%lsr.add17 = add i32 %3, %26"), "{ir}");
}

#[test]
fn a_loop_with_too_many_counter_uses_is_left_alone() {
    // Python's MAX_IV_USERS: 200 uses are reduced, 201 are not.
    let many = |stores: usize| {
        let mut body = String::new();
        for k in 1..=stores {
            body.push_str(&format!(
                "  %o{k} = add i64 %i, {k}\n  %a{k} = getelementptr i8, ptr %p, i64 %o{k}\n  store i8 0, ptr %a{k}, align 1\n"
            ));
        }
        format!(
            "define void @many(ptr %p, i64 %n) {{\nentry:\n  br label %loop\nloop:\n  %i = phi i64 [ 0, %entry ], [ %i.next, %loop ]\n{body}  %i.next = add nuw nsw i64 %i, 4\n  %c = icmp eq i64 %i.next, %n\n  br i1 %c, label %exit, label %loop\nexit:\n  ret void\n}}\n"
        )
    };
    // The exit test is a use too.
    assert!(strength_reduced(&many(199)).contains("scevgep"));
    assert!(!strength_reduced(&many(200)).contains("scevgep"));
}

#[test]
fn an_irreducible_cycle_is_no_loop_to_strength_reduction() {
    // `head` and `middle` form a cycle entered at both: no natural loop, and so none of
    // Python's `function_loops` either (since 01dcd4fb). Strength reduction leaves the
    // function alone: no preheader, and its GEPs are not lowered.
    let llvm = "define i32 @resume(ptr %p, i32 %state, i64 %n) {\n\
entry:\n\
  %c = icmp eq i32 %state, 0\n\
  br i1 %c, label %head, label %middle\n\
head:\n\
  %i = phi i64 [ 0, %entry ], [ %i.next, %middle ]\n\
  %a = getelementptr inbounds i32, ptr %p, i64 %i\n\
  store i32 0, ptr %a, align 4\n\
  br label %middle\n\
middle:\n\
  %j = phi i64 [ %i, %head ], [ 7, %entry ]\n\
  %q = getelementptr inbounds i32, ptr %p, i64 %j\n\
  %v = load i32, ptr %q, align 4\n\
  %i.next = add nuw nsw i64 %j, 1\n\
  %d = icmp slt i64 %i.next, %n\n\
  br i1 %d, label %head, label %exit\n\
exit:\n\
  ret i32 %v\n\
}\n";
    let ir = strength_reduced(llvm);
    assert!(!ir.contains("preheader"), "{ir}");
    assert!(!ir.contains("gep.prep"), "{ir}");
    assert!(
        ir.contains("%i = phi i64 [ 0, %entry ], [ %i.next, %middle ]"),
        "{ir}"
    );
}

#[test]
fn a_new_counter_is_not_merged_back_into_the_old_one() {
    // The latch compare gets a counter of its own, one ahead of `%iv`, which stays for the
    // truncated `%k`. Python's cleanup merges header phis of the same recurrence and their
    // increments only: the new increment, which equals `%iv`, is not replaced by it.
    let ir = strength_reduced(include_str!("../fixtures/lsr_new_counter_kept.ll"));
    assert!(
        ir.contains("%lsr.iv = phi i64 [ %lsr.add, %ph ], [ %lsr.iv.next, %latch ]"),
        "{ir}"
    );
    assert!(ir.contains("%more = icmp sgt i64 %lsr.iv.next, 2"), "{ir}");
    assert!(
        ir.contains("%iv = phi i64 [ %w, %ph ], [ %next, %latch ]"),
        "{ir}"
    );
}

#[test]
fn a_vector_extension_goes_up_to_the_load_it_reads_from_memory() {
    // `pmovzxwd` reads its lanes from memory although a store lies between the load and the
    // extension: the extension is pure and moves up to the load (Python's `_extend_load`
    // matches the load with `hoist_consumer`).
    let llvm = "define <4 x i32> @widen(ptr %p, ptr %q) #0 {\n\
  %v = load <4 x i16>, ptr %p, align 2\n\
  store i32 7, ptr %q, align 4\n\
  %z = zext <4 x i16> %v to <4 x i32>\n\
  ret <4 x i32> %z\n\
}\n\
attributes #0 = { \"target-features\"=\"+sse4.1\" }\n";
    let asm = assembly_of(llvm, "widen");
    assert!(asm.contains("pmovzxwd\t(%rdi), %xmm0"), "{asm}");
    assert!(!asm.contains("movsd"), "{asm}");
}

#[test]
fn a_load_folds_into_a_pure_reader_whatever_stands_behind_it() {
    // The addition computes a value and has no place among the effects: the load folds into
    // it where the load stands, in front of the store (Python's `standing_states` and
    // `stands_with_readers`; the list of the block is not read).
    let llvm = "define i32 @f(ptr %p, ptr %q, i32 %x) {\n  %v = load i32, ptr %p\n  store i32 0, ptr %q\n  %r = add i32 %x, %v\n  ret i32 %r\n}\n";
    let asm = assembly_of(llvm, "f");
    assert!(asm.contains("addl\t(%rdi), %eax"), "{asm}");
    let add = asm.find("addl\t(%rdi)").unwrap();
    let store = asm.find("movl\t$0, (%rsi)").expect("the store");
    assert!(add < store, "{asm}");
}

#[test]
fn unscheduled_mir_prints_in_definition_order() {
    // The list holds the addition in front of the constant it reads and the dead constant in
    // front of both: a dump shows definitions in front of their uses, what nothing reads
    // behind them, and numbers the values in that order.
    let text = "target triple = \"x86_64-unknown-linux-gnu\"\n\
target datalayout = \"e-m:e-p270:32:32-p271:32:32-p272:64:64-i64:64-i128:128-f80:128-n8:16:32:64-S128\"\n\
g = import generic\n\
func @f {\n\
\x20 ^entry(%0:state, %x:llvm<i32>):\n\
\x20   %dead:llvm<i32> = g.iconst [7]\n\
\x20   %r:llvm<i32> = g.add %x, %1\n\
\x20   %1:llvm<i32> = g.iconst [3]\n\
\x20   g.return\n\
\x20   > ^exit %0, %r\n\
\x20 ^exit(%2:state, %3:llvm<i32>):\n\
}\n";
    let module = llparse::mir_parse::parse_file(text).unwrap();
    let printed = llparse::mir_print::print_file(&module).into_utf8().unwrap();
    let at = |needle: &str| printed.find(needle).unwrap_or_else(|| panic!("{printed}"));
    assert!(at("g.iconst [3]") < at("g.add %x, %1"), "{printed}");
    assert!(at("g.add %x, %1") < at("g.iconst [7]"), "{printed}");
    assert!(at("g.iconst [7]") < at("g.return"), "{printed}");
}

#[test]
fn a_hot_loop_does_not_saturate_the_costs_of_vector_legalization() {
    // Weighted by the loop's frequency (a million rounds by its profile), the cost of keeping the
    // udiv's operand a vector is far above 2^20: what can only go lane by lane costs Python's
    // INFINITE, 2^60, and the load loads its lanes as the udiv reads them. With a bound of 2^20,
    // the costs met it, and the load stayed one of the vector (corpus file dfcac718).
    let llvm = r#"target triple = "x86_64-unknown-linux-gnu"
target datalayout = "e-m:e-p270:32:32-p271:32:32-p272:64:64-i64:64-i128:128-f80:128-n8:16:32:64-S128"
@data = global [8000 x i64] zeroinitializer, align 16
define <4 x i64> @f() #0 !prof !0 {
entry:
  br label %loop
loop:
  %index = phi i64 [ 0, %entry ], [ %next, %loop ]
  %a = phi <4 x i64> [ zeroinitializer, %entry ], [ %s, %loop ]
  %p = getelementptr inbounds nuw [8 x i8], ptr @data, i64 %index
  %v = load <4 x i64>, ptr %p, align 16
  %d = udiv <4 x i64> %v, splat (i64 5)
  %s = add <4 x i64> %d, %a
  %next = add nuw nsw i64 %index, 4
  %c = icmp eq i64 %next, 8000
  br i1 %c, label %exit, label %loop, !prof !1
exit:
  ret <4 x i64> %s
}
attributes #0 = { "target-cpu"="raptorlake" "target-features"="+avx,+avx2,+bmi2,+sse4.2" }
!0 = !{!"function_entry_count", i64 1}
!1 = !{!"branch_weights", i32 1, i32 1000000}
"#;
    let mir = driver::compile_llvm(
        llvm,
        &Options {
            selection: Selection {
                stop_after: Some("x86.isel.vector_legalize.legalize_x86_vectors".into()),
                ..Default::default()
            },
            ..Default::default()
        },
    )
    .unwrap()
    .into_utf8()
    .unwrap();
    assert!(
        !mir.lines()
            .any(|line| line.contains("g.load") && line.contains("<4 x i64>")),
        "{mir}"
    );
    assert!(
        mir.contains("%27:llvm<i64>, %28:state = g.load [align=16] %scevgep"),
        "{mir}"
    );
}

#[test]
fn cg_test_accepts_both_forms_of_boolean_options() {
    let input = std::env::temp_dir().join(format!("cg_test_options_{}.ll", std::process::id()));
    std::fs::write(&input, ABS).unwrap();
    let run = |option: &str| {
        std::process::Command::new(env!("CARGO_BIN_EXE_cg_test"))
            .arg(option)
            .arg(&input)
            .output()
            .unwrap()
    };
    for name in [
        "reassociate",
        "carried-readers-unreached",
        "x86-isel-am-latency-folds",
        "x86-isel-am-protect",
        "carry-loop-invariants",
        "fp80-stack-regions",
    ] {
        for option in [format!("--{name}"), format!("--no-{name}")] {
            let output = run(&option);
            assert!(
                output.status.success(),
                "{option}: {}",
                String::from_utf8_lossy(&output.stderr)
            );
        }
    }
    for option in [
        "--no-select-diamonds",
        "--verify-each",
        "--no-place-fold=vector",
        "--no-place-fold=compare",
        "--early-tail-duplication-frame-frequency=0.5",
    ] {
        let output = run(option);
        assert!(
            output.status.success(),
            "{option}: {}",
            String::from_utf8_lossy(&output.stderr)
        );
    }
    let output = run("--no-place-fold=everything");
    assert!(!output.status.success());
    let output = run("--no-such-option");
    assert!(!output.status.success());
    assert!(String::from_utf8_lossy(&output.stderr).contains("unknown option --no-such-option"));
    std::fs::remove_file(&input).unwrap();
}

#[test]
fn shrink_wrapping_after_many_unframed_joins() {
    // A frame set up only in a cold block after 600 diamonds: the register values of the
    // shrink-wrapped frame were found by recursion over the predecessors, one level per join,
    // which exhausted Python's stack on 445.gobmk's board.ll (Python test_prologue_epilogue).
    let mut llvm = String::from(
        "target triple = \"x86_64-unknown-linux-gnu\"\n\
         declare void @g()\n\
         define i32 @f(ptr %p, i1 %which) {\n\
         entry: br label %test0\n",
    );
    for i in 0..600 {
        llvm += &format!(
            "test{i}: br i1 %which, label %left{i}, label %right{i}\n\
             left{i}: store volatile i32 1, ptr %p\n\
             br label %test{next}\n\
             right{i}: store volatile i32 2, ptr %p\n\
             br label %test{next}\n",
            next = i + 1
        );
    }
    llvm += "test600: br i1 %which, label %cold, label %exit\n\
             cold: call void @g()\n\
             call void @g()\n\
             br label %exit\n\
             exit: ret i32 42\n\
             }\n";
    let asm = driver::compile_llvm(&llvm, &Options::default())
        .unwrap()
        .into_utf8()
        .unwrap();
    let body = &asm[asm.find("f:\n").unwrap_or_else(|| panic!("{asm}"))..];
    // The frame is set up in the cold block, after the last diamond's test.
    let setup = body.find("pushq").unwrap_or_else(|| panic!("{body}"));
    assert!(body.rfind("testb").unwrap() < setup, "{body}");
}

/// Compiles `llvm` and checks that its switch became a jump table, which the block holding the
/// dispatch must still own after a pass splits it.
fn assert_dispatch_keeps_its_table(llvm: &str) {
    let asm = driver::compile_llvm(llvm, &Options::default())
        .unwrap()
        .into_utf8()
        .unwrap();
    assert!(asm.contains(".LJTI0_0"), "{asm}");
}

#[test]
fn lowered_select_moves_the_jump_table_to_the_merge() {
    // The select feeding the address of a call is lowered to a branch; the switch behind the
    // call goes to the merge block with its table (Python's `lower_selects`).
    assert_dispatch_keeps_its_table(
        "define void @f(i8 %0, i1 %1) {\n  %3 = load i64, ptr null, align 8\n  %4 = select i1 %1, i64 0, i64 %3\n  %5 = getelementptr i8, ptr null, i64 %4\n  %6 = tail call ptr null(ptr null, ptr %5, ptr null, ptr null)\n  switch i8 %0, label %7 [\n    i8 2, label %11\n    i8 0, label %8\n    i8 3, label %9\n    i8 1, label %10\n  ]\n\n7:\n  unreachable\n\n8:\n  br label %11\n\n9:\n  ret void\n\n10:\n  store ptr null, ptr null, align 8\n  unreachable\n\n11:\n  ret void\n}\n",
    );
}

#[test]
fn split_after_moves_the_jump_table_to_the_final_block() {
    // The atomicrmw nand loop splits its block (`split_after`); the switch goes along.
    assert_dispatch_keeps_its_table(
        "declare void @h(i32)\n\ndefine void @g(i8 %0, ptr %p) {\n  %old = atomicrmw nand ptr %p, i32 5 seq_cst\n  switch i8 %0, label %d [\n    i8 2, label %a\n    i8 0, label %b\n    i8 3, label %c\n    i8 1, label %e\n  ]\nd:\n  unreachable\na:\n  call void @h(i32 %old)\n  ret void\nb:\n  call void @h(i32 7)\n  ret void\nc:\n  ret void\ne:\n  store ptr null, ptr null, align 8\n  unreachable\n}\n",
    );
}

#[test]
fn repeated_phi_entries_may_hold_copies_of_one_constant_expression() {
    // Two switch cases to one block need two phi entries for the same predecessor. Read as
    // Python does, each written `getelementptr` over a global is a value of its own, equal to
    // the other.
    let llvm = "@g = global [2 x i64] zeroinitializer\n\ndefine ptr @f(i8 %k) {\nentry:\n  switch i8 %k, label %other [\n    i8 1, label %join\n    i8 2, label %join\n  ]\nother:\n  br label %join\njoin:\n  %p = phi ptr [ getelementptr inbounds (i8, ptr @g, i64 8), %entry ], [ getelementptr inbounds (i8, ptr @g, i64 8), %entry ], [ null, %other ]\n  ret ptr %p\n}\n";
    let asm = driver::compile_llvm(llvm, &Options::default())
        .unwrap()
        .into_utf8()
        .unwrap();
    assert!(asm.contains("addq\t$8, %rax"), "{asm}");
}

#[test]
fn a_phi_of_struct_zeros_is_the_zero() {
    // Each `zeroinitializer` is a `g.constant` of its own, but Python's constant pool makes
    // them one object, so the phi folds (`simplify_phi`) and no `insert_value` rebuilds it.
    let llvm = "define { i64, i64 } @f(i8 %0) {\n  switch i8 %0, label %3 [\n    i8 1, label %3\n    i8 0, label %3\n    i8 88, label %2\n    i8 70, label %2\n    i8 74, label %2\n    i8 43, label %2\n    i8 45, label %2\n    i8 51, label %2\n    i8 76, label %2\n  ]\n2:\n  br label %3\n3:\n  %4 = phi { i64, i64 } [ zeroinitializer, %2 ], [ zeroinitializer, %1 ], [ zeroinitializer, %1 ], [ zeroinitializer, %1 ]\n  ret { i64, i64 } %4\n}\n";
    let asm = assembly_of(llvm, "f");
    assert!(asm.contains("xorl\t%edx, %edx"), "{asm}");
}

#[test]
fn strength_reduction_takes_an_outer_recurrence_start_with_its_base() {
    // The register of the innermost loop's address starts with recurrences of the outer loops
    // over %p. Python's `_register_operands` gives the start of such a recurrence an integer
    // type and keeps the pointer base; the register check rejected that with TypeMismatch.
    let llvm = concat!(
        "define void @f(ptr %p) {\n",
        "entry:\n",
        "  br label %l1\n",
        "\n",
        "l1:\n",
        "  %a = phi i64 [ 0, %entry ], [ %a.next, %l1.end ]\n",
        "  br label %l2\n",
        "\n",
        "l2:\n",
        "  %b = phi i64 [ 0, %l1 ], [ %b.next, %l2.end ]\n",
        "  br label %l3\n",
        "\n",
        "l3:\n",
        "  %c = phi i64 [ %c.next, %l3.end ], [ %a, %l2 ]\n",
        "  br label %l4\n",
        "\n",
        "l4:\n",
        "  %d = phi i64 [ %d.next, %l4.end ], [ 0, %l3 ]\n",
        "  br label %l5\n",
        "\n",
        "l5:\n",
        "  %e = phi i64 [ 0, %l4 ], [ %e.next, %l5 ]\n",
        "  %p1 = getelementptr [32 x i8], ptr %p, i64 %b\n",
        "  %p2 = getelementptr [8 x i8], ptr %p1, i64 %c\n",
        "  %p3 = getelementptr [32 x i8], ptr %p2, i64 %d\n",
        "  %p4 = getelementptr [8 x i8], ptr %p3, i64 %e\n",
        "  store i32 0, ptr %p4, align 4\n",
        "  %e.next = add i64 %e, 1\n",
        "  br i1 false, label %l4.end, label %l5\n",
        "\n",
        "l4.end:\n",
        "  %d.next = add i64 %d, 1\n",
        "  br i1 false, label %l3.end, label %l4\n",
        "\n",
        "l3.end:\n",
        "  %c.next = add i64 %c, 1\n",
        "  br i1 false, label %l3, label %l2.end\n",
        "\n",
        "l2.end:\n",
        "  %b.next = add i64 %b, 1\n",
        "  br i1 false, label %l2, label %l1.end\n",
        "\n",
        "l1.end:\n",
        "  %a.next = add i64 %a, 1\n",
        "  br label %l1\n",
        "}\n",
    );
    let asm = driver::compile_llvm(llvm, &Options::default())
        .unwrap()
        .into_utf8()
        .unwrap();
    assert!(asm.contains("movl\t$0, ("), "{asm}");
}

#[test]
fn a_compare_against_zero_takes_the_operand_of_a_basic_use() {
    // The exit test `%i - (%a % %b) == %n` is a compare against zero whose other side, `%n`, is
    // a basic use of its own: the compare replaces it first, and the basic use finds no operand
    // left to replace (Python's `_rewrite` replaces by value).
    let llvm = concat!(
        "define i32 @f(i32 %n, i32 %a, i32 %b) {\n",
        "entry:\n",
        "  br label %loop\n",
        "loop:\n",
        "  %i = phi i32 [ 0, %entry ], [ %next, %loop ]\n",
        "  %r = urem i32 %a, %b\n",
        "  %d = sub i32 %i, %r\n",
        "  %done = icmp eq i32 %d, %n\n",
        "  %next = add i32 %i, 1\n",
        "  br i1 %done, label %exit, label %loop\n",
        "exit:\n",
        "  ret i32 %i\n",
        "}\n",
    );
    // Python's output.
    assert_eq!(
        assembly_of(llvm, "f"),
        "\nf:\n\t.cfi_startproc\n\tmovl\t$4294967295, %ecx\n\tmovl\t%edx, %r8d\n\t.p2align\t5\n.LBB0_1:\n\tincl\t%ecx\n\tmovl\t%esi, %eax\n\txorl\t%edx, %edx\n\tdivl\t%r8d\n\taddl\t%edi, %edx\n\tcmpl\t%ecx, %edx\n\tjne\t.LBB0_1\n\tmovl\t%ecx, %eax\n\tretq"
    );
}

#[test]
fn an_invoke_returning_a_vector_is_selected_by_the_invoke_rule() {
    // The return asks for the invoke's value before its block is selected; Python selects it by
    // `_value_invoke`, never by the vector rules.
    let llvm = concat!(
        "declare <2 x i64> @permute(<2 x i64>)\n",
        "declare i32 @__gxx_personality_v0(...)\n",
        "define <2 x i64> @f(ptr %p) personality ptr @__gxx_personality_v0 {\n",
        "  %v = load <2 x i64>, ptr %p, align 16\n",
        "  %r = invoke <2 x i64> @permute(<2 x i64> %v)\n",
        "          to label %ok unwind label %lp\n",
        "ok:\n",
        "  ret <2 x i64> %r\n",
        "lp:\n",
        "  %l = landingpad { ptr, i32 } cleanup\n",
        "  resume { ptr, i32 } %l\n",
        "}\n",
    );
    // Python's output.
    assert_eq!(
        assembly_of(llvm, "f"),
        "\nf:\n.Lfunc_begin0:\n\t.cfi_startproc\n\t.cfi_personality 155, DW.ref.__gxx_personality_v0\n\t.cfi_lsda 27, .Lexception0\n\tpushq\t%rax\n\t.cfi_def_cfa_offset 16\n\tmovups\t(%rdi), %xmm0\n.Leh0_1:\n\tcallq\tpermute@PLT\n.Leh0_2:\n\tpopq\t%rax\n\t.cfi_def_cfa_offset 8\n\tretq"
    );
}

/// Bytes that are no UTF-8 in the names of a function, block and slot and in an inline assembly
/// template stay in the MIR text, which reads back to the same text.
#[test]
fn mir_keeps_bytes_that_are_no_utf8() {
    let llvm = concat!(
        "define void @\"f\\FD\"() {\n",
        "  %\"slot\\FF\" = alloca i32, align 4\n",
        "  store volatile i32 0, ptr %\"slot\\FF\", align 4\n",
        "  call void asm sideeffect \"# \\FF\\80\\0Dend\", \"\"()\n",
        "  br label %\"next\\FE\"\n",
        "\"next\\FE\":\n",
        "  ret void\n",
        "}\n",
    );
    for stage in ["isel.llvm2mir.llvm2mir", "x86.isel.x86_select_instructions"] {
        let mir = driver::compile_llvm(
            llvm,
            &Options {
                selection: Selection {
                    stop_after: Some(stage.into()),
                    ..Selection::default()
                },
                ..Options::default()
            },
        )
        .unwrap();
        let again = driver::compile("f.mi", &mir, &Options::default()).unwrap();
        assert_eq!(again, mir, "{stage}");
    }
    let selected = driver::compile_llvm(
        llvm,
        &Options {
            selection: Selection {
                stop_after: Some("x86.isel.x86_select_instructions".into()),
                ..Selection::default()
            },
            ..Options::default()
        },
    )
    .unwrap();
    let contains = |needle: &[u8]| selected.windows(needle.len()).any(|w| w == needle);
    assert!(contains(b"\"# \xff\x80\\rend\""));
    assert!(contains(b"\"next\xfe\""));
}

#[test]
fn block_address_labels_are_independent_of_local_names() {
    let named = include_str!("../../python/test/x86/conditions/indirectbr_names.ll");
    let stripped = include_str!("../../python/test/x86/conditions/indirectbr_names_stripped.ll");
    let assembly = |llvm: &str| {
        driver::compile_llvm(llvm, &Options::default())
            .unwrap()
            .into_utf8()
            .unwrap()
    };
    let asm = assembly(named);
    assert_eq!(asm, assembly(stripped));
    let labels: std::collections::BTreeSet<_> = asm
        .match_indices(".LBA")
        .map(|(at, _)| {
            asm[at..]
                .split(|c: char| !c.is_ascii_alphanumeric() && c != '_' && c != '.')
                .next()
                .unwrap()
        })
        .collect();
    assert_eq!(labels, [".LBA8_dispatch_1", ".LBA8_dispatch_2"].into());
    let mir = driver::compile_llvm(
        named,
        &Options {
            selection: Selection {
                stop_after: Some("isel.llvm2mir.llvm2mir".into()),
                ..Selection::default()
            },
            ..Options::default()
        },
    )
    .unwrap()
    .into_utf8()
    .unwrap();
    assert!(mir.contains("blockaddress(@dispatch, %1)"), "{mir}");
    assert!(mir.contains("blockaddress(@dispatch, %2)"), "{mir}");
    assert_eq!(
        driver::compile("dispatch.mi", &mir, &Options::default())
            .unwrap()
            .into_utf8()
            .unwrap(),
        mir
    );
}

#[test]
fn data_names_the_blocks_of_stripped_definitions() {
    // The data is written after every function: by then each definition has been stripped,
    // and a `blockaddress` names a label that keeps the original block position.
    let llvm = include_str!("../fixtures/llvm2mir/stripped_block_labels.ll");
    let asm = driver::compile_llvm(llvm, &Options::default())
        .unwrap()
        .into_utf8()
        .unwrap();
    let table = &asm[asm.find("\ntable:\n").expect("the table")..];
    assert!(
        table.starts_with(
            "\ntable:\n\t.quad\t.LBA8_dispatch_1\n\t.quad\t.LBA8_dispatch_2\n\
             \t.quad\t.LBA8_dispatch_3\n"
        ),
        "{asm}"
    );
    assert!(asm.contains("\nlater:\n\t.quad\t.LBA5_after_1\n"), "{asm}");
    for label in [
        "\n.LBA8_dispatch_1:\n",
        "\n.LBA8_dispatch_2:\n",
        "\n.LBA5_after_1:\n",
    ] {
        assert!(asm.contains(label), "{asm}");
    }
}

#[test]
fn a_vector_of_one_float_takes_the_stack_slot_of_its_scalar() {
    let llvm = r#"
target triple = "x86_64-unknown-linux-gnu"
define double @f(double %a, double %b, double %c, double %d, double %e, double %f, double %g,
                 double %h, <1 x float> %v, <1 x double> %w, double %z) {
  ret double %z
}
"#;
    let asm = driver::compile_llvm(llvm, &Options::default())
        .unwrap()
        .into_utf8()
        .unwrap();
    assert!(asm.contains("24(%rsp), %xmm0"), "{asm}");
}

#[test]
fn avx_without_avx2_adds_integers_in_xmm_registers() {
    let llvm = r#"
target triple = "x86_64-unknown-linux-gnu"
define <8 x i32> @f(<8 x i32> %a, <8 x i32> %b) "target-features"="+avx" {
  %s = add <8 x i32> %a, %b
  ret <8 x i32> %s
}
"#;
    let asm = driver::compile_llvm(llvm, &Options::default())
        .unwrap()
        .into_utf8()
        .unwrap();
    assert_eq!(asm.matches("vpaddd").count(), 2, "{asm}");
    for line in asm.lines().filter(|line| line.contains("vpaddd")) {
        assert!(!line.contains("%ymm"), "{asm}");
    }
}

#[test]
fn no_call_of_a_target_intrinsic_is_split() {
    // A byte shift has no 512-bit form and VPERMB no narrower one for 64 lanes: the call stays
    // whole and the shift works on halves.
    let llvm = r#"
target triple = "x86_64-unknown-linux-gnu"
declare <64 x i8> @llvm.x86.avx512.permvar.qi.512(<64 x i8>, <64 x i8>)
define void @f(ptr %p, ptr %q) "target-features"="+avx512vbmi,+avx512vl" {
  %a = load <64 x i8>, ptr %p
  %n = and <64 x i8> %a, splat (i8 7)
  %s = shl <64 x i8> %a, %n
  %r = call <64 x i8> @llvm.x86.avx512.permvar.qi.512(<64 x i8> %s, <64 x i8> %a)
  store <64 x i8> %r, ptr %q
  ret void
}
"#;
    let asm = driver::compile_llvm(llvm, &Options::default())
        .unwrap()
        .into_utf8()
        .unwrap();
    let calls: Vec<_> = asm.lines().filter(|l| l.contains("vpermb")).collect();
    assert!(
        matches!(calls[..], [call] if call.contains("%zmm")),
        "{asm}"
    );
}

#[test]
fn a_packed_struct_constant_is_returned_by_its_members() {
    let llvm = r#"
target triple = "x86_64-unknown-linux-gnu"
define <{ i32, double }> @f() {
  ret <{ i32, double }> <{ i32 7, double 1.0 }>
}
define <{ i32, double }> @z() {
  ret <{ i32, double }> zeroinitializer
}
"#;
    let asm = driver::compile_llvm(llvm, &Options::default())
        .unwrap()
        .into_utf8()
        .unwrap();
    assert!(asm.contains("movl\t$7, %eax"), "{asm}");
}

#[test]
fn vector_gep_named_fields() {
    let input = include_str!("../fixtures/vector_gep_named_fields.ll");
    // Every path must compute the same offsets as for a literal aggregate.
    let literal = input.replace("%Grid,", "{ i32, { i64, [7 x { i16, i32 }] } },");
    let compile = |ir| {
        driver::compile_llvm(ir, &Options::default())
            .unwrap()
            .into_utf8()
            .unwrap()
    };
    assert_eq!(compile(input), compile(&literal));
}

#[test]
fn indirect_dispatch_keeps_invoke_results_off_unwind_paths() {
    let output = std::process::Command::new(env!("CARGO_BIN_EXE_cg_test"))
        .args([
            "--verify-each",
            "python/test/x86/conditions/indirectbr_invoke.ll",
        ])
        .output()
        .unwrap();
    assert!(
        output.status.success(),
        "{}",
        String::from_utf8_lossy(&output.stderr)
    );
}

#[test]
fn parse_errors_precede_target_pipeline_errors() {
    let mut options = Options::default();
    options.selection.stop_after = Some("bad_pass".into());
    options.selection.analyses.push("bad_analysis".into());
    let error = |input: &str| {
        driver::compile_llvm(input, &options)
            .unwrap_err()
            .to_string()
    };
    assert!(!error("define bad").contains("argument --"));
    assert!(error(ABS).starts_with("argument --print-analysis: unknown analysis"));
    options.selection.analyses.clear();
    assert_eq!(
        driver::compile_llvm(ABS, &options).unwrap_err().to_string(),
        "argument --stop-after: unknown pass 'bad_pass' (use --list-passes)"
    );
}

#[test]
fn naked_functions_observe_only_transfer_and_emission_stops() {
    let naked =
        "define void @n() naked {\n call void asm sideeffect \"nop\", \"\"()\n unreachable\n}\n";
    let options = |stage: &str| Options {
        selection: Selection {
            stop_after: Some(driver::resolve_stage(stage).unwrap().into()),
            ..Default::default()
        },
        ..Default::default()
    };
    let assembly = driver::compile_llvm(naked, &Options::default()).unwrap();
    let transfer = driver::compile_llvm(naked, &options("llvm2mir")).unwrap();
    assert!(
        transfer
            .clone()
            .into_utf8()
            .unwrap()
            .contains("g.inline_asm_call")
    );
    for stage in ["x86_strength_reduce", "x86_allocate_registers"] {
        let opt = options(stage);
        assert_eq!(driver::compile_llvm(naked, &opt).unwrap(), assembly);
        let mixed =
            format!("define void @a() {{ ret void }}\n{naked}define void @b() {{ ret void }}\n");
        let text = driver::compile_llvm(mixed, &opt)
            .unwrap()
            .into_utf8()
            .unwrap();
        let start = text.find("n:\n").unwrap();
        assert!(
            text.find("@a(").unwrap() < start && start < text.rfind("@b").unwrap(),
            "{text}"
        );
        assert!(text.contains(".Lfunc_end1:"));
        let bad = naked.replace("\"nop\", \"\"()", "\"nop\", \"r\"(i32 1)");
        assert_eq!(
            driver::compile_llvm(&bad, &opt).unwrap_err().to_string(),
            driver::compile_llvm(bad, &Options::default())
                .unwrap_err()
                .to_string()
        );
    }
    let mut resume = options("x86_allocate_registers");
    resume.selection.start_after = Some(driver::resolve_stage("llvm2mir").unwrap().into());
    let body = driver::run_mir(transfer, &resume)
        .unwrap()
        .into_utf8()
        .unwrap();
    assert!(body.starts_with("n:\n\t#APP\n\tnop\n"), "{body}");
}

#[test]
fn setjmp_keeps_the_second_return_spill_but_drops_the_bypass_store() {
    let mut options = Options::default();
    options.selection.start_after = Some(driver::resolve_stage("llvm2mir").unwrap().into());
    options.selection.policy.check_regalloc = true;
    let asm = driver::run_mir(include_str!("../fixtures/setjmp_stores.mi"), &options)
        .unwrap()
        .into_utf8()
        .unwrap();
    let (second, bypass) = asm.split_once("bypass:\n").unwrap();
    let (save, arrival) = second.split_once("callq\t_setjmp").unwrap();
    assert!(save.contains("pushq\t%rsi\n"), "{save}");
    assert!(arrival.contains("movq\t(%rsp), %rax\n"), "{arrival}");
    // Both edges used to store the loaded value. Only the loop reads the slot.
    let spill = "movq\t%r12, 16(%rsp)\n";
    assert_eq!(bypass.matches(spill).count(), 1, "{bypass}");
    assert!(bypass.find(spill).unwrap() < bypass.find("callq\t_setjmp").unwrap());
}
