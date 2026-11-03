//! Python's generic MIR of a set of LLVM test inputs (made by `cg_test.py
//! --stop-after=isel.llvm2mir.llvm2mir`, see scripts/llvm2mir_compare.py) must come out of the
//! driver unchanged. The files cover every generic operation and property the transfer makes.
use llparse::driver::{self, Options, Selection};

#[test]
fn llvm_inputs_transfer_to_the_generic_mir_python_makes() {
    let dir = std::path::Path::new(env!("CARGO_MANIFEST_DIR")).join("tests/fixtures/llvm2mir");
    let mut inputs: Vec<_> = std::fs::read_dir(&dir)
        .unwrap()
        .map(|e| e.unwrap().path())
        .filter(|p| p.extension().is_some_and(|e| e == "ll"))
        .collect();
    inputs.sort();
    assert!(inputs.len() >= 15, "fixtures missing");
    let options = Options {
        selection: Selection {
            stop_after: Some("isel.llvm2mir.llvm2mir".into()),
            ..Selection::default()
        },
        ..Options::default()
    };
    let mut failures = Vec::new();
    for input in inputs {
        let name = input.file_name().unwrap().to_string_lossy().into_owned();
        let text = std::fs::read_to_string(&input).unwrap();
        let expected = std::fs::read_to_string(input.with_extension("mi")).unwrap();
        match driver::compile(&name, &text, &options) {
            Ok(actual) if actual == expected => {}
            Ok(_) => failures.push(format!("{name}: output differs")),
            Err(error) => failures.push(format!("{name}: {error}")),
        }
    }
    assert!(failures.is_empty(), "{}", failures.join("\n"));
}
