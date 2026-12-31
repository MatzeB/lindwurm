//! Python's `test/simplify/*.t`: the output of `simplify_test.py` on each test's `.ll` file, as the
//! cram test expects it, against `driver::simplify_test`.
use llparse::driver;
use std::path::Path;

#[test]
fn simplify_tests_print_as_python_expects() {
    let directory = Path::new(env!("CARGO_MANIFEST_DIR")).join("python/test/simplify");
    let mut checked = 0;
    let mut tests: Vec<_> = std::fs::read_dir(&directory)
        .expect("python/test/simplify")
        .map(|entry| entry.unwrap().path())
        .filter(|path| path.extension().is_some_and(|e| e == "t"))
        .collect();
    tests.sort();
    for test in tests {
        let text = std::fs::read_to_string(&test).unwrap();
        let lines: Vec<&str> = text.lines().collect();
        let mut index = 0;
        while index < lines.len() {
            let Some(input) = lines[index]
                .strip_prefix("  $ simplify_test.py ${TESTDIR}/")
                .map(str::trim)
            else {
                index += 1;
                continue;
            };
            index += 1;
            let mut expected = String::new();
            while index < lines.len()
                && lines[index].starts_with("  ")
                && !lines[index].starts_with("  $ ")
            {
                expected.push_str(&lines[index][2..]);
                expected.push('\n');
                index += 1;
            }
            let source = std::fs::read_to_string(directory.join(input)).unwrap();
            let got = driver::simplify_test(&source).unwrap();
            assert_eq!(got, expected, "{}: {input}", test.display());
            checked += 1;
        }
    }
    assert!(checked > 0, "no simplify_test.py runs found");
}

/// Python's test_phi_dominance.py, with and without a dominator tree.
#[test]
fn phi_inputs_are_simultaneous() {
    use llparse::isel::generic_simplify::SimplifyEnv;
    use llparse::isel::llvm2mir;
    use llparse::isel::simplify::context::{
        SimplifyState, Term, as_constant, dominates_phi, incoming,
    };
    use llparse::{llvm_ir::DataLayout, llvm_parse, llvm_print::ValuePrinter, mir};

    let llvm = llvm_parse::parse_module(
        "
        define i64 @f(i64 %n) {
        entry:
          %start = add i64 %n, 1
          br label %loop
        loop:
          %a = phi i64 [ %start, %entry ], [ %next, %loop ]
          %b = phi i64 [ 0, %entry ], [ %a, %loop ]
          %next = add i64 %a, 1
          %done = icmp eq i64 %next, 0
          br i1 %done, label %exit, label %loop
        exit:
          ret i64 %b
        }",
    )
    .unwrap();
    let layout = DataLayout::for_module(&llvm);
    let mut module = mir::Module::new(mir::MIRTarget {
        triple: "x86_64-unknown-linux-gnu".into(),
        data_layout: "e".into(),
    });
    let id = llvm.functions().next().unwrap().0;
    llvm2mir::llvm2mir(
        &llvm,
        &ValuePrinter::new(&llvm).unwrap(),
        id,
        &mut module,
        &Default::default(),
    )
    .unwrap();
    let function = &module.functions[0];
    let c = &mut module.contexts[0];
    let entry = function.entry(c).unwrap();
    let header = function.blocks(c)[1];
    let [_, a, b] = *c.block(header).arguments() else {
        panic!("expected two PHIs")
    };
    let detached = c.add_block(function.body, "detached", Default::default());
    let unreachable = c.add_argument(detached, c.value(a).ty.clone());
    let env = SimplifyEnv::new(function, Some(&llvm), false);
    let state = SimplifyState::default();
    let mut sx = env.construction(c, &layout, Some(&llvm), function, &state);
    let input = |phi, block| {
        Term::Value(
            incoming(&sx, phi)
                .into_iter()
                .find(|(source, _)| *source == block)
                .unwrap()
                .1,
        )
    };
    let start = input(a, entry);
    let update = input(a, header);
    let zero = input(b, entry);
    let literal = Term::Const(as_constant(&sx, &zero).unwrap());
    assert!(dominates_phi(&sx, &c.block(entry).arguments()[1].into(), b));
    assert!(dominates_phi(&sx, &zero, b));
    assert!(dominates_phi(&sx, &literal, b));
    assert!(!dominates_phi(&sx, &start, b));
    sx.function = Some(function);
    assert!(dominates_phi(&sx, &start, b));
    assert!(!dominates_phi(&sx, &update, b));
    assert_eq!(
        [
            dominates_phi(&sx, &a.into(), b),
            dominates_phi(&sx, &b.into(), a),
            dominates_phi(&sx, &b.into(), b),
            dominates_phi(&sx, &unreachable.into(), b)
        ],
        [false; 4]
    );
}

#[cfg(all(target_os = "linux", target_arch = "x86_64"))]
#[test]
fn phi_backedge() {
    super::run_with_checker("simplify/simplify.phi_backedge", &[]);
}

#[test]
fn threading_a_division_over_a_select_ignores_the_inner_divisions_state() {
    for (op, ty, yes, no) in [
        ("udiv", "i64", "1", "%b"),
        ("sdiv", "i32", "%b", "1"),
        ("urem", "i32", "%a", "%b"),
        ("srem", "i32", "%a", "7"),
    ] {
        let input = format!(
            r#"target triple = "x86_64-unknown-linux-gnu"
define {ty} @divide({ty} %x, {ty} %a, {ty} %b, i1 %c) {{
  %q = {op} {ty} %x, %a
  %d = select i1 %c, {ty} {yes}, {ty} {no}
  %r = {op} {ty} %q, %d
  ret {ty} %r
}}
"#
        );
        driver::compile_llvm(input, &Default::default()).unwrap();
    }
}

#[test]
fn strict_numeric_bound_decides_all_fcmp_predicates() {
    // LLVM's predicate numbers are masks for equal, greater, less, unordered.
    let predicates = [
        "false", "oeq", "ogt", "oge", "olt", "ole", "one", "ord", "uno", "ueq", "ugt", "uge",
        "ult", "ule", "une", "true",
    ];
    for (ty, suffix) in [("float", "f32"), ("double", "f64")] {
        for op in ["minnum", "minimumnum", "maxnum", "maximumnum"] {
            let (bound, outcome) = if op.starts_with("min") {
                ("-3.0", 4)
            } else {
                ("3.0", 2)
            };
            for (mask, pred) in predicates.iter().enumerate() {
                let source = format!(
                    "declare {ty} @llvm.{op}.{suffix}({ty}, {ty})\n\
                     define i1 @test({ty} %x) {{\n\
                       %m = call {ty} @llvm.{op}.{suffix}({ty} %x, {ty} {bound})\n\
                       %r = fcmp {pred} {ty} %m, 0.0\n\
                       ret i1 %r\n}}\n"
                );
                let result = driver::simplify_test(&source).unwrap().into_utf8().unwrap();
                let expected = u8::from(mask & outcome != 0);
                assert!(
                    result.contains(&format!("g.iconst [{expected}]")),
                    "{source}{result}"
                );
            }
        }
    }
}
