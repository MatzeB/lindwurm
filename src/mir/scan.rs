#[derive(Clone, Debug, PartialEq, Eq)]
pub(super) enum Kind {
    Word(String),
    Quoted(String),
    Punct(char),
    Newline,
    End,
    /// A malformed token; the parser reports its message if it ever reads it. Text in
    /// another language (a `data { }` block) is scanned again by the parser, so
    /// scanning does not stop at the first error.
    Error(String),
}
#[derive(Clone, Debug)]
pub(super) struct Token {
    pub kind: Kind,
    pub line: usize,
    pub column: usize,
    pub start: usize,
}

pub(super) fn scan(input: &str) -> Vec<Token> {
    scan_from(input, 0, 1, 1)
}
/// Scan `input` from byte `offset`, which is at `line` and `column`.
pub(super) fn scan_from(input: &str, offset: usize, line: usize, column: usize) -> Vec<Token> {
    let mut line = line;
    let mut column = column;
    let mut i = offset;
    let mut tokens: Vec<Token> = Vec::new();
    let bytes = input.as_bytes();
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
        } else if b == b'"' {
            let symbol = tokens
                .last()
                .is_some_and(|t| matches!(t.kind, Kind::Punct('@' | '%')));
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
            match String::from_utf8(decoded) {
                Ok(text) => Kind::Quoted(text),
                Err(_) => bad!('tokens, token_line, col, "quoted name is not UTF-8"),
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
            Kind::Word(input[start..i].to_string())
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
pub(super) fn simple_name(name: &str) -> bool {
    let mut bytes = name.bytes();
    bytes
        .next()
        .is_some_and(|c| c.is_ascii_alphabetic() || b"_.$-".contains(&c))
        && bytes.all(|c| c.is_ascii_alphanumeric() || b"_.$-".contains(&c))
}
pub fn quote_string(s: &str) -> String {
    let mut out = String::from("\"");
    for c in s.chars() {
        match c {
            '\\' => out.push_str("\\\\"),
            '"' => out.push_str("\\\""),
            '\n' => out.push_str("\\n"),
            '\r' => out.push_str("\\r"),
            '\t' => out.push_str("\\t"),
            _ => out.push(c),
        }
    }
    out.push('"');
    out
}
/// `s` as the scanner reads it back: as it is if it is an identifier, in quotes otherwise.
pub(super) fn quote_name(s: &str) -> String {
    let mut chars = s.chars();
    let identifier = chars
        .next()
        .is_some_and(|c| c.is_ascii_alphabetic() || c == '_' || c == '.')
        && chars.all(|c| c.is_ascii_alphanumeric() || c == '_' || c == '.');
    if identifier {
        s.into()
    } else {
        quote_string(s)
    }
}
/// A block label: the names of the frame and jump table pseudo-blocks are always quoted.
pub(super) fn quote_block_name(s: &str) -> String {
    if matches!(s, "frame" | "jump_tables") {
        quote_string(s)
    } else {
        quote_name(s)
    }
}
pub(super) fn quote_symbol(s: &str) -> String {
    if simple_name(s) {
        return s.into();
    }
    let mut out = String::from("\"");
    for b in s.bytes() {
        if b == b'"' || b == b'\\' || !(32..127).contains(&b) {
            out.push_str(&format!("\\{b:02X}"));
        } else {
            out.push(b as char);
        }
    }
    out.push('"');
    out
}
