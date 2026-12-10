//! Python's `simplify_test.py`: print the simplified generic MIR of every function defined in
//! the LLVM IR files given (or standard input).
use std::io::Read;

fn main() {
    let files: Vec<String> = std::env::args().skip(1).collect();
    let mut texts = Vec::new();
    if files.is_empty() {
        let mut text = String::new();
        std::io::stdin()
            .read_to_string(&mut text)
            .expect("standard input");
        texts.push(("<stdin>".to_string(), text));
    }
    for file in files {
        let text = std::fs::read_to_string(&file).unwrap_or_else(|e| panic!("{file}: {e}"));
        texts.push((file, text));
    }
    let mut status = 0;
    for (label, text) in texts {
        match llparse::driver::simplify_test(&text) {
            Ok(out) => {
                use std::io::Write;
                std::io::stdout()
                    .write_all(&out)
                    .expect("writable standard output");
            }
            Err(error) => {
                println!("ERROR {label}: {error}");
                status = 1;
            }
        }
    }
    std::process::exit(status);
}
