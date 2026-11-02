//! MIR passes run on Python's own output of the stage before them (`NAME.in.mi`) must give
//! Python's output of the pass run on that file (`NAME.out.mi`, made by
//! `cg_test.py --run-pass=PASS NAME.in.mi`; see scripts/llvm2mir_compare.py `--from-stage`).
use llparse::driver::{self, Options, Selection};

fn check(directory: &str, pass: &str) {
    let dir = std::path::Path::new(env!("CARGO_MANIFEST_DIR"))
        .join("tests/fixtures/mir_passes")
        .join(directory);
    let options = Options {
        selection: Selection {
            run_pass: Some(vec![pass.into()]),
            ..Selection::default()
        },
        ..Options::default()
    };
    let mut checked = 0;
    for entry in std::fs::read_dir(&dir).unwrap() {
        let path = entry.unwrap().path();
        let name = path.file_name().unwrap().to_string_lossy().to_string();
        let Some(stem) = name.strip_suffix(".in.mi") else {
            continue;
        };
        let text = std::fs::read_to_string(&path).unwrap();
        let expected = std::fs::read_to_string(dir.join(format!("{stem}.out.mi"))).unwrap();
        let actual = driver::compile(&format!("{stem}.mi"), &text, &options).unwrap();
        assert_eq!(actual, expected, "{}", path.display());
        checked += 1;
    }
    assert!(checked >= 3);
}

#[test]
fn unread_loads_are_removed_as_python_does() {
    check("unread_loads", "isel.unread_loads.remove_unread_loads");
}

#[test]
fn constants_are_shared_as_python_does() {
    check("cse_constants", "isel.cse.cse_constants");
}
