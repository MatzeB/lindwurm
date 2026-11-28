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
