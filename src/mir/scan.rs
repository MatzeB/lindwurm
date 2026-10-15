use super::ParseError;

#[derive(Clone, Debug, PartialEq, Eq)]
pub(super) enum Kind {
    Word(String),
    Quoted(String),
    Punct(char),
    Newline,
    End,
}
#[derive(Clone, Debug)]
pub(super) struct Token {
    pub kind: Kind,
    pub line: usize,
    pub column: usize,
    pub start: usize,
}
fn fail(line: usize, column: usize, message: impl Into<String>) -> ParseError {
    ParseError {
        line,
        column,
        message: message.into(),
    }
}

pub(super) fn scan(input: &str) -> Result<Vec<Token>, ParseError> {
    let bytes = input.as_bytes();
    let mut i = 0;
    let mut line = 1;
    let mut column = 1;
    let mut tokens: Vec<Token> = Vec::new();
    while i < bytes.len() {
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
                    return Err(fail(line, column, "unterminated quoted string"));
                }
                if bytes[i] == b'\\' {
                    i += 1;
                    column += 1;
                    if symbol {
                        let Some(pair) = bytes.get(i..i + 2) else {
                            return Err(fail(
                                line,
                                column,
                                "expected two hexadecimal escape digits",
                            ));
                        };
                        let hex = std::str::from_utf8(pair)
                            .ok()
                            .and_then(|s| u8::from_str_radix(s, 16).ok())
                            .ok_or_else(|| {
                                fail(line, column, "symbol escapes use two hexadecimal digits")
                            })?;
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
                            _ => return Err(fail(line, column, "unknown string escape")),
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
                return Err(fail(token_line, col, "unterminated quoted string"));
            }
            i += 1;
            column += 1;
            Kind::Quoted(
                String::from_utf8(decoded)
                    .map_err(|_| fail(token_line, col, "quoted name is not UTF-8"))?,
            )
        } else if b"{}[]()<>=,:@%^$".contains(&b) {
            i += 1;
            column += 1;
            Kind::Punct(b as char)
        } else {
            if b == b'#' {
                return Err(fail(
                    line,
                    column,
                    "MIR comments use '//'; target operand indices are not supported yet",
                ));
            }
            if b == b'/' {
                return Err(fail(line, column, "unexpected '/'; comments use '//'"));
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
    Ok(tokens)
}
pub(super) fn simple_name(name: &str) -> bool {
    let mut bytes = name.bytes();
    bytes
        .next()
        .is_some_and(|c| c.is_ascii_alphabetic() || b"_.$-".contains(&c))
        && bytes.all(|c| c.is_ascii_alphanumeric() || b"_.$-".contains(&c))
}
pub(super) fn quote_string(s: &str) -> String {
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
pub(super) fn quote_name(s: &str) -> String {
    if simple_name(s) {
        s.into()
    } else {
        quote_string(s)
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
