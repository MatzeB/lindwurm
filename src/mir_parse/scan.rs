use crate::bytes::ByteString;
#[derive(Clone, Debug, PartialEq, Eq)]
pub(crate) enum Kind {
    Word(String),
    Quoted(crate::bytes::ByteString),
    /// A byte string, `b"..."` (Python's `QuotedBytes`).
    QuotedBytes(Vec<u8>),
    Punct(char),
    Newline,
    End,
    /// A malformed token; the parser reports its message if it ever reads it. Text in
    /// another language (a `data { }` block) is scanned again by the parser, so
    /// scanning does not stop at the first error.
    Error(String),
}
#[derive(Clone, Debug)]
pub(crate) struct Token {
    pub kind: Kind,
    pub line: usize,
    pub column: usize,
    pub start: usize,
}

pub(crate) fn scan(input: &(impl AsRef<[u8]> + ?Sized)) -> Vec<Token> {
    let input = input.as_ref();
    scan_from(input, 0, 1, 1)
}
/// Scan `input` from byte `offset`, which is at `line` and `column`.
pub(crate) fn scan_from(
    input: &(impl AsRef<[u8]> + ?Sized),
    offset: usize,
    line: usize,
    column: usize,
) -> Vec<Token> {
    let input = input.as_ref();
    let mut line = line;
    let mut column = column;
    let mut i = offset;
    let mut tokens: Vec<Token> = Vec::new();
    let bytes = input;
    // A malformed token becomes an error token; scanning resumes on the next line.
    macro_rules! bad {
        ($label:lifetime, $line:expr, $column:expr, $message:expr) => {{
            let message: String = $message.into();
            tokens.push(Token {
                kind: Kind::Error(message),
                line: $line,
                column: $column,
                start: i.min(bytes.len()),
            });
            while i < bytes.len() && bytes[i] != b'\n' {
                i += 1;
            }
            continue $label;
        }};
    }
    'tokens: while i < bytes.len() {
        let b = bytes[i];
        if b == b' ' || b == b'\t' || b == b'\r' {
            i += 1;
            column += 1;
            continue;
        }
        if b == b'/' && bytes.get(i + 1) == Some(&b'/') {
            while i < bytes.len() && bytes[i] != b'\n' {
                i += 1;
                column += 1;
            }
            continue;
        }
        let (start, col, token_line) = (i, column, line);
        let kind = if b == b'\n' {
            i += 1;
            line += 1;
            column = 1;
            Kind::Newline
        } else if b == b'"'
            || (b == b'b'
                && bytes.get(i + 1) == Some(&b'"')
                && !tokens
                    .last()
                    .is_some_and(|t| matches!(t.kind, Kind::Punct('@' | '%'))))
        {
            let symbol = tokens
                .last()
                .is_some_and(|t| matches!(t.kind, Kind::Punct('@' | '%')));
            let byte_string = b == b'b';
            if byte_string {
                i += 1;
                column += 1;
            }
            i += 1;
            column += 1;
            let mut decoded = Vec::new();
            while i < bytes.len() && bytes[i] != b'"' {
                if bytes[i] == b'\n' {
                    bad!('tokens, line, column, "unterminated quoted string");
                }
                if bytes[i] == b'\\' {
                    i += 1;
                    column += 1;
                    if symbol {
                        let Some(pair) = bytes.get(i..i + 2) else {
                            bad!('tokens, line, column, "expected two hexadecimal escape digits");
                        };
                        let Some(hex) = std::str::from_utf8(pair)
                            .ok()
                            .and_then(|s| u8::from_str_radix(s, 16).ok())
                        else {
                            bad!('tokens, line, column, "symbol escapes use two hexadecimal digits");
                        };
                        decoded.push(hex);
                        i += 2;
                        column += 2;
                    } else if bytes.get(i).is_some_and(u8::is_ascii_hexdigit) {
                        // `\HH`, a byte in two hexadecimal digits, as LLVM writes string escapes.
                        if !bytes.get(i + 1).is_some_and(u8::is_ascii_hexdigit) {
                            bad!('tokens, line, column + 1, "expected two hex digits in an escape");
                        }
                        let hex = std::str::from_utf8(&bytes[i..i + 2]).expect("hex digits");
                        decoded.push(u8::from_str_radix(hex, 16).expect("hex digits"));
                        i += 2;
                        column += 2;
                    } else {
                        let escaped = match bytes.get(i) {
                            Some(b'n') => b'\n',
                            Some(b'r') => b'\r',
                            Some(b't') => b'\t',
                            Some(b'"') => b'"',
                            Some(b'\\') => b'\\',
                            _ => bad!('tokens, line, column, "unknown string escape"),
                        };
                        decoded.push(escaped);
                        i += 1;
                        column += 1;
                    }
                } else {
                    decoded.push(bytes[i]);
                    i += 1;
                    column += 1;
                }
            }
            if i == bytes.len() {
                bad!('tokens, token_line, col, "unterminated quoted string");
            }
            i += 1;
            column += 1;
            if byte_string {
                Kind::QuotedBytes(decoded)
            } else {
                Kind::Quoted(decoded.into())
            }
        } else if b"{}[]()<>=,:@%^$".contains(&b) {
            i += 1;
            column += 1;
            Kind::Punct(b as char)
        } else {
            if b == b'#' && !bytes.get(i + 1).is_some_and(u8::is_ascii_digit) {
                bad!('tokens, line, column, "MIR comments use '//'; operand indices are '#' and digits");
            }
            if b == b'#' {
                // An operand index in an address: `#12`.
                i += 1;
                column += 1;
            }
            if b == b'/' {
                bad!('tokens, line, column, "unexpected '/'; comments use '//'");
            }
            while i < bytes.len()
                && !bytes[i].is_ascii_whitespace()
                && !b"{}[]()<>=,:@%^$\"/#".contains(&bytes[i])
            {
                i += 1;
                column += 1;
            }
            // Names that are no UTF-8 are quoted, and their bytes kept.
            match std::str::from_utf8(&input[start..i]) {
                Ok(word) => Kind::Word(word.to_string()),
                Err(_) => bad!('tokens, token_line, col, "a word that is not UTF-8; quote it"),
            }
        };
        tokens.push(Token {
            kind,
            line: token_line,
            column: col,
            start,
        });
    }
    tokens.push(Token {
        kind: Kind::End,
        line,
        column,
        start: i,
    });
    tokens
}
pub(crate) fn simple_name(name: impl AsRef<[u8]>) -> bool {
    let mut bytes = name.as_ref().iter().copied();
    bytes
        .next()
        .is_some_and(|c| c.is_ascii_alphabetic() || b"_.$-".contains(&c))
        && bytes.all(|c| c.is_ascii_alphanumeric() || b"_.$-".contains(&c))
}
/// A quoted string, including when its contents resemble an identifier; bytes that are no
/// UTF-8 are written as they are, as Python writes the surrogates of its `str`.
pub fn quote_string(s: impl AsRef<[u8]>) -> ByteString {
    let s = s.as_ref();
    let mut out = ByteString::with_capacity(s.len() + 2);
    out.push('"');
    for &byte in s {
        match byte {
            b'\\' => out.push_str("\\\\"),
            b'"' => out.push_str("\\\""),
            b'\n' => out.push_str("\\n"),
            b'\r' => out.push_str("\\r"),
            b'\t' => out.push_str("\\t"),
            _ => out.push_bytes(&[byte]),
        }
    }
    out.push('"');
    out
}
/// `data` as a byte string `b"..."`, readable where it is text: printable ASCII as it is, `\\`,
/// `\"`, `\n`, `\r` and `\t`, and any other byte as `\HH` (Python's `quote_bytes`).
pub fn quote_bytes(data: &[u8]) -> String {
    let mut out = String::from("b\"");
    for &byte in data {
        match byte {
            b'\\' => out.push_str("\\\\"),
            b'"' => out.push_str("\\\""),
            b'\n' => out.push_str("\\n"),
            b'\r' => out.push_str("\\r"),
            b'\t' => out.push_str("\\t"),
            0x20..0x7f => out.push(byte as char),
            _ => {
                out.push_str(&format!("\\{byte:02X}"));
            }
        }
    }
    out.push('"');
    out
}
/// `name` as the scanner reads it back: as it is if it is an identifier, in quotes otherwise.
pub(crate) fn quote_name(name: impl AsRef<[u8]>) -> ByteString {
    let name = name.as_ref();
    let mut bytes = name.iter();
    let identifier = bytes
        .next()
        .is_some_and(|c| c.is_ascii_alphabetic() || b"_.".contains(c))
        && bytes.all(|c| c.is_ascii_alphanumeric() || b"_.".contains(c));
    if identifier {
        name.into()
    } else {
        quote_string(name)
    }
}
/// A block label: the names of the frame and jump table pseudo-blocks are always quoted.
pub(crate) fn quote_block_name(label: &[u8]) -> ByteString {
    if matches!(label, b"frame" | b"jump_tables") {
        quote_string(label)
    } else {
        quote_name(label)
    }
}

/// Byte strings in MIR text (`b"..."`, the byte properties of `g.inline_asm_call` and atomics):
/// text stays readable, and every byte value reads back unchanged (Python's
/// `test_mir_quoted_bytes.py`).
#[cfg(test)]
mod quoted_bytes_tests {
    use super::*;

    fn read(text: &str) -> Vec<u8> {
        match &scan(text)[0].kind {
            Kind::QuotedBytes(data) => data.clone(),
            other => panic!("not a byte string: {other:?}"),
        }
    }

    #[test]
    fn quote_bytes_and_read_back() {
        let cases: [(&[u8], &str); 5] = [
            (b"", r#"b"""#),
            (b"addl $$1, $0\n\tretq", r#"b"addl $$1, $0\n\tretq""#),
            (b"a\"b\\c\r", r#"b"a\"b\\c\r""#),
            (b"\x00\x1f\x7f\x80\xff", r#"b"\00\1F\7F\80\FF""#),
            ("é".as_bytes(), r#"b"\C3\A9""#),
        ];
        for (data, quoted) in cases {
            assert_eq!(quote_bytes(data), quoted);
            assert_eq!(read(quoted), data);
        }
    }

    #[test]
    fn every_byte_reads_back() {
        let data: Vec<u8> = (0..=255).collect();
        assert_eq!(read(&quote_bytes(&data)), data);
    }

    #[test]
    fn literal_text_is_utf8() {
        assert_eq!(read(r#"b"é \41""#), "é A".as_bytes());
    }

    #[test]
    fn a_string_and_a_name_b_stay_what_they_are() {
        let kinds: Vec<Kind> = scan(r#""text" b "x" bb"y""#)
            .into_iter()
            .map(|t| t.kind)
            .collect();
        assert_eq!(
            kinds,
            [
                Kind::Quoted("text".into()),
                Kind::Word("b".into()),
                Kind::Quoted("x".into()),
                Kind::Word("bb".into()),
                Kind::Quoted("y".into()),
                Kind::End,
            ]
        );
    }

    #[test]
    fn lone_hex_digit_is_rejected() {
        assert!(
            scan(r#"b"\4x""#)
                .iter()
                .any(|t| matches!(t.kind, Kind::Error(_)))
        );
    }

    #[test]
    fn hex_escapes_in_a_quoted_name() {
        assert_eq!(scan(r#""\41\62""#)[0].kind, Kind::Quoted("Ab".into()));
    }
}
