//! Python's canonical print of the `.mi` files with x86 machine instructions (see
//! `scripts/canonical_mi.py`; the fixtures are `tests/fixtures/x86_mir/canonical`) must be a fixed
//! point of parse, verify and print.
//!
//! Not yet supported, and skipped by name: the opcodes outside the generated instruction table
//! (`TRAP_KEEP`, `LIFETIME_START/END`, `INLINEASM`, `X87_LOAD80`, `SETCC32r`, ...) and the
//! function-level exception table (`type_infos`).
use llparse::mir;

const UNSUPPORTED: &[&str] = &[
    "unknown x86 operation 'TRAP_KEEP'",
    "unknown x86 operation 'LIFETIME_START'",
    "unknown x86 operation 'LIFETIME_END'",
    "unknown x86 operation 'INLINEASM'",
    "unknown x86 operation 'X87_LOAD80'",
    "unknown x86 operation 'SETCC32r'",
    "expected '^'", // `type_infos [...]`
    // `TRAP_KEEP [6: stack]`: the folded operands the allocator records are not modeled.
    "expected 'probabilities=(...)' after the properties",
];
const SKIPPED: usize = 7;

#[test]
fn canonical_x86_corpus_round_trips() {
    let dir = std::path::Path::new(env!("CARGO_MANIFEST_DIR"))
        .join("tests/fixtures/x86_mir/canonical");
    let mut files: Vec<_> = std::fs::read_dir(&dir)
        .unwrap()
        .map(|e| e.unwrap().path())
        .filter(|p| p.extension().is_some_and(|e| e == "mi"))
        .collect();
    files.sort();
    assert!(files.len() > 250, "fixtures missing");
    let mut failures = Vec::new();
    let mut skipped = 0;
    for path in &files {
        let name = path.file_name().unwrap().to_string_lossy().into_owned();
        let text = std::fs::read_to_string(path).unwrap();
        match mir::parse_file(&text) {
            Err(error) if UNSUPPORTED.iter().any(|known| error.to_string().contains(known)) => {
                skipped += 1;
            }
            Err(error) => failures.push(format!("{name}: parse: {error}")),
            Ok(module) => {
                if let Some(error) = module.verify().first() {
                    failures.push(format!("{name}: verify: {}", error.message));
                }
                if mir::print_file(&module) != text {
                    failures.push(format!("{name}: printed text differs"));
                }
            }
        }
    }
    assert_eq!(skipped, SKIPPED, "the set of unsupported files changed");
    assert!(failures.is_empty(), "{} failures:\n{}", failures.len(), failures.join("\n"));
}
