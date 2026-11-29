//! Dump the token stream of the LLVM IR on standard input, one token a line, as Python's
//! `python -m llvm_parse.scanner` does; the scanner's messages go to standard error.
use std::io::{Read, Write};

use llparse::llvm_parse::scanner::{Scanner, Token};

fn main() {
    let mut text = String::new();
    std::io::stdin()
        .read_to_string(&mut text)
        .expect("UTF-8 text on standard input");
    let mut scanner = Scanner::new(&text);
    let mut out = Vec::new();
    loop {
        let token = scanner.scan();
        out.extend(token.to_bytes());
        out.push(b'\n');
        if token == Token::Eos {
            break;
        }
    }
    std::io::stdout().write_all(&out).expect("standard output");
    for message in &scanner.diagnostics {
        eprintln!("{message}");
    }
}
