//! The LLVM IR scanner (Python `llvm_parse/scanner.py`); `scripts/scanner_compare.py` compares
//! whole token streams with Python's.
use llparse::llvm_parse::scanner::{IntegerText, Scanner, Token, keyword, keywords};
use std::borrow::Cow;
use std::path::Path;

fn tokens(text: &str) -> (Vec<String>, Vec<String>) {
    let mut scanner = Scanner::new(text);
    let mut tokens = Vec::new();
    loop {
        let token = scanner.scan();
        if token == Token::Eos {
            break;
        }
        tokens.push(token.to_string());
    }
    (tokens, scanner.diagnostics)
}

#[test]
fn keywords_are_pythons() {
    let source = std::fs::read_to_string(
        Path::new(env!("CARGO_MANIFEST_DIR")).join("python/llvm_parse/identifiers.py"),
    )
    .unwrap();
    let python: Vec<&str> = source
        .lines()
        .filter_map(|line| line.split_once(" = _identifier(\"")?.1.strip_suffix("\")"))
        .collect();
    assert_eq!(python, keywords());
    assert_eq!(keyword("define"), Some("define"));
    assert_eq!(keyword("i32"), None);
}

#[test]
fn names_numbers_and_words() {
    let (tokens, diagnostics) = tokens(
        "define i32 @f(i64 %0) { 1st: %x.y = add nsw i32 -3, 0x7 ; comment\n ret i32 %x.y }",
    );
    assert!(diagnostics.is_empty());
    assert_eq!(
        tokens,
        [
            "define",
            "i32",
            "@f",
            "(",
            "i64",
            "%0",
            ")",
            "{",
            "1st:",
            "%x.y",
            "=",
            "add",
            "nsw",
            "i32",
            "-3",
            ",",
            "0x0000000000000007",
            "ret",
            "i32",
            "%x.y",
            "}"
        ]
    );
}

#[test]
fn literals_keep_their_text() {
    let mut scanner = Scanner::new("1.5e+3 -inf -nan(0x1) 0xK4000 0xH3C00 s0xff u0xff f0x3c00");
    assert_eq!(scanner.scan(), Token::Float("1.5e+3"));
    assert_eq!(scanner.scan(), Token::Float("-inf"));
    assert_eq!(scanner.scan(), Token::Float("-nan(0x1)"));
    assert_eq!(
        scanner.scan(),
        Token::FloatBits {
            prefix: "0xK",
            bits: 0x4000 << 64,
            num_bits: 80
        }
    );
    assert_eq!(
        scanner.scan(),
        Token::FloatBits {
            prefix: "0xH",
            bits: 0x3C00,
            num_bits: 16
        }
    );
    let Token::Integer(signed) = scanner.scan() else {
        panic!("an integer")
    };
    assert_eq!(signed.value(), (-1).into());
    assert_eq!(
        scanner.scan(),
        Token::Integer(IntegerText::Hex {
            signed: false,
            digits: "ff"
        })
    );
    assert_eq!(scanner.scan(), Token::F0x("3c00"));
}

#[test]
fn labels_strings_and_metadata_names() {
    let mut scanner = Scanner::new("-3: .L.entry: \"a b\": $c: \"x\\41\\\\\" !n\\41me ...");
    assert_eq!(scanner.scan(), Token::Label(Cow::Borrowed(b"-3")));
    assert_eq!(scanner.scan(), Token::Label(Cow::Borrowed(b".L.entry")));
    assert_eq!(scanner.scan(), Token::Label(Cow::Borrowed(b"a b")));
    assert_eq!(scanner.scan(), Token::Label(Cow::Borrowed(b"$c")));
    assert_eq!(
        scanner.scan(),
        Token::StringLiteral(Cow::Owned(b"xA\\".to_vec()))
    );
    assert_eq!(
        scanner.scan(),
        Token::MetadataName(Cow::Owned(b"nAme".to_vec()))
    );
    assert_eq!(scanner.scan(), Token::Punct("..."));
    assert_eq!(scanner.scan(), Token::Eos);
}

#[test]
fn errors_are_reported_by_line() {
    let (tokens, diagnostics) = tokens("ret\n+5 0x 0xH12345 \"open");
    assert_eq!(tokens, ["ret", "error", "error", "error", "\"open\""]);
    assert_eq!(
        diagnostics,
        [
            "line 2: Integer literal cannot have a plus sign",
            "line 2: Expected hexadecimal digits after 0x",
            "line 2: Hexadecimal constant too large for 0xH",
            "line 2: String constant has no end",
        ]
    );
}

#[test]
fn bytes_that_are_no_utf8_stay_bytes() {
    // Python reads the file with `surrogateescape`: a quoted name keeps the byte, and a byte
    // outside quotes is no name character.
    let mut scanner = Scanner::new(&b"@\"a\xff\" %\"\xfe\\41\" !\"m\x80\" \xfd"[..]);
    assert_eq!(scanner.scan(), Token::Symbol(Cow::Borrowed(b"a\xff")));
    assert_eq!(
        scanner.scan(),
        Token::ValueName(Cow::Owned(b"\xfeA".to_vec()))
    );
    assert_eq!(scanner.scan(), Token::Punct("!"));
    assert_eq!(
        scanner.scan(),
        Token::StringLiteral(Cow::Borrowed(b"m\x80"))
    );
    assert_eq!(scanner.scan(), Token::Eos);
    assert_eq!(scanner.diagnostics, ["line 1: Unexpected char '\\udcfd'"]);
}

#[test]
fn ascii_runs_end_at_the_same_byte_as_unicode_names_and_label_suffixes() {
    let mut scanner = Scanner::new(&b"\0\t;\xff\nret.\xce\xb1-2: %x\xce\xb2 \nret\xff i32"[..]);
    assert_eq!(
        scanner.scan(),
        Token::Label(Cow::Borrowed("ret.α-2".as_bytes()))
    );
    assert_eq!(
        (scanner.token_line, scanner.token_start, scanner.position()),
        (2, 5, 14)
    );
    assert_eq!(
        scanner.scan(),
        Token::ValueName(Cow::Borrowed("xβ".as_bytes()))
    );
    assert_eq!(scanner.scan(), Token::Keyword("ret"));
    assert_eq!(
        (scanner.token_line, scanner.token_start, scanner.position()),
        (3, 21, 24)
    );
    assert_eq!(scanner.scan(), Token::INumber("32"));
    assert_eq!(scanner.diagnostics, ["line 3: Unexpected char '\\udcff'"]);
}

#[test]
fn valid_and_byte_input_give_the_same_unicode_token_boundaries() {
    let input = "ret.α: %β 123 4.5 ;";
    let mut raw = input.as_bytes().to_vec();
    raw.push(0xff);
    let mut valid = Scanner::new(input);
    let mut bytes = Scanner::new(&raw);
    for _ in 0..4 {
        assert_eq!(valid.scan(), bytes.scan());
        assert_eq!(valid.position(), bytes.position());
    }
    assert_eq!(valid.scan(), Token::Eos);
    assert_eq!(bytes.scan(), Token::Eos);
    assert!(valid.diagnostics.is_empty());
    assert!(bytes.diagnostics.is_empty());
}
