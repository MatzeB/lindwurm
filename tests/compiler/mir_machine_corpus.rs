//! Python's canonical print of the `.mi` files with x86 machine instructions (see
//! `scripts/canonical_mi.py`; the fixtures are `tests/fixtures/x86_mir/canonical`) must be a fixed
//! point of parse, verify and print.
//!
//! Nothing is skipped any more: every file parses, verifies and prints as it came.

const SKIPPED: usize = 0;

#[test]
fn canonical_x86_corpus_round_trips() {
    let dir =
        std::path::Path::new(env!("CARGO_MANIFEST_DIR")).join("tests/fixtures/x86_mir/canonical");
    let mut files: Vec<_> = std::fs::read_dir(&dir)
        .unwrap()
        .map(|e| e.unwrap().path())
        .filter(|p| p.extension().is_some_and(|e| e == "mi"))
        .collect();
    files.sort();
    assert!(files.len() > 250, "fixtures missing");
    let mut failures = Vec::new();
    let skipped = 0;
    for path in &files {
        let name = path.file_name().unwrap().to_string_lossy().into_owned();
        let text = std::fs::read_to_string(path).unwrap();
        match llparse::mir_parse::parse_file(&text) {
            Err(error) => failures.push(format!("{name}: parse: {error}")),
            Ok(module) => {
                if let Some(error) = module.verify().first() {
                    failures.push(format!("{name}: verify: {}", error.message));
                }
                if llparse::mir_print::print_file(&module).into_utf8().unwrap() != text {
                    failures.push(format!("{name}: printed text differs"));
                }
            }
        }
    }
    assert_eq!(skipped, SKIPPED, "the set of unsupported files changed");
    assert!(
        failures.is_empty(),
        "{} failures:\n{}",
        failures.len(),
        failures.join("\n")
    );
}
