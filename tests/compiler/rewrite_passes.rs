//! Python's generic MIR after the rewrite passes (made by `cg_test.py
//! --stop-after=<pass>`, see scripts/llvm2mir_compare.py) must come out of the driver unchanged.
use llparse::driver::{self, Options, Selection};

#[test]
fn libcalls_are_rewritten_as_python_does() {
    check_fixtures("rewrite", "x86.isel.call_rewrites.x86_rewrite_libcalls", 4);
}

#[test]
fn memory_calls_are_expanded_as_python_does() {
    check_fixtures(
        "rewrite_memory",
        "x86.isel.call_rewrites.x86_rewrite_memory_calls",
        3,
    );
}

#[test]
fn returns_are_duplicated_into_tail_calls_as_python_does() {
    check_fixtures(
        "rewrite_tail",
        "isel.tail_returns.duplicate_returns_for_tail_calls",
        3,
    );
}

fn check_fixtures(directory: &str, stop_after: &str, at_least: usize) {
    let dir = std::path::Path::new(env!("CARGO_MANIFEST_DIR"))
        .join("tests/fixtures")
        .join(directory);
    let options = Options {
        selection: Selection {
            stop_after: Some(stop_after.into()),
            ..Selection::default()
        },
        ..Options::default()
    };
    let mut checked = 0;
    for entry in std::fs::read_dir(&dir).unwrap() {
        let path = entry.unwrap().path();
        if path.extension().is_none_or(|e| e != "ll") {
            continue;
        }
        let text = std::fs::read_to_string(&path).unwrap();
        let expected = std::fs::read_to_string(path.with_extension("mi")).unwrap();
        let actual = driver::compile(&path.to_string_lossy(), &text, &options)
            .unwrap()
            .into_utf8()
            .unwrap();
        assert_eq!(actual, expected, "{}", path.display());
        checked += 1;
    }
    assert!(checked >= at_least);
}

#[test]
fn a_mir_file_runs_the_pass_from_its_own_data() {
    // The output of the transfer, run through the pass as a file, gives the output of both.
    let dir = std::path::Path::new(env!("CARGO_MANIFEST_DIR")).join("tests/fixtures/rewrite");
    let path = dir.join("test__x86__calls__sqrt_errno.ll");
    let text = std::fs::read_to_string(&path).unwrap();
    let stop = |name: &str| Options {
        selection: Selection {
            stop_after: Some(name.into()),
            ..Selection::default()
        },
        ..Options::default()
    };
    let transferred = driver::compile("a.ll", &text, &stop("isel.llvm2mir.llvm2mir"))
        .unwrap()
        .into_utf8()
        .unwrap();
    let options = Options {
        selection: Selection {
            run_pass: Some(vec!["x86.isel.call_rewrites.x86_rewrite_libcalls".into()]),
            ..Selection::default()
        },
        ..Options::default()
    };
    let rewritten = driver::compile("a.mi", &transferred, &options)
        .unwrap()
        .into_utf8()
        .unwrap();
    assert!(
        rewritten.contains("g.builtin_call [callee_name=\"llvm.sqrt.f64\""),
        "{rewritten}"
    );
    assert!(rewritten.contains("^call.sqrt"));
}
