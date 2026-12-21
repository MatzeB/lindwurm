//! The tokens of LLVM IR text (Python `llvm_parse/scanner.py` and `tokens.py`).
//!
//! The scanner reads the text once, front to back, and gives the parser one token at a time.
//! A token refers to the text it was read from where it can: names, numbers and words are
//! slices of the input, and only a quoted name or a string with escapes owns its bytes.
//! Python reads one character at a time and pushes back what it read too far; it only ever
//! pushes back characters it has just read, and never a newline, so here that is a step back
//! in the text.
use std::borrow::Cow;
use std::fmt;

use super::keywords::KEYWORDS;
use crate::bytes::ByteStrExt;

/// How an integer literal is written: decimal digits with their sign, or `u0x`/`s0x` and hex
/// digits (Python's `IntegerLiteral` holds the value; the parser computes it from these).
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum IntegerText<'a> {
    Decimal(&'a str),
    Hex { signed: bool, digits: &'a str },
}

impl IntegerText<'_> {
    /// The value if it fits in 64 bits unsigned.
    pub fn to_u64(&self) -> Option<u64> {
        match self {
            IntegerText::Decimal(text) => text.parse().ok(),
            IntegerText::Hex { .. } => None,
        }
        .or_else(|| self.value().try_into().ok())
    }

    /// The value, as Python's `int` reads it.
    pub fn value(&self) -> num_bigint::BigInt {
        use num_bigint::BigInt;
        match *self {
            IntegerText::Decimal(text) => text.parse::<BigInt>().expect("decimal digits"),
            IntegerText::Hex { signed, digits } => {
                let value = BigInt::parse_bytes(digits.as_bytes(), 16).expect("hex digits");
                if signed && value != BigInt::from(0) {
                    // Signed at the width of its highest set bit.
                    let width = value.bits();
                    value - (BigInt::from(1) << width)
                } else {
                    value
                }
            }
        }
    }
}

/// A token (Python's token classes and singletons).
#[derive(Clone, Debug, PartialEq, Eq)]
pub enum Token<'a> {
    /// One of `( ) * , : < = > [ ] { | } ! ...`.
    Punct(&'static str),
    /// A word of [`KEYWORDS`].
    Keyword(&'static str),
    /// The end of the text.
    Eos,
    /// Something the scanner reported as wrong.
    Error,
    Integer(IntegerText<'a>),
    /// A floating point literal as written: decimal, C style hexadecimal, `inf`, `qnan` or
    /// `nan(0x...)`; its value depends on the type it is read as.
    Float(&'a str),
    /// `0x` and the 64 bits of a double.
    HexDouble(u64),
    /// The bits of a value in its own format: `0xK`, `0xL`, `0xM`, `0xH` or `0xR`.
    FloatBits {
        prefix: &'static str,
        bits: u128,
        num_bits: u32,
    },
    /// `f0x` and hex digits: bits of a format as wide as the digits say.
    F0x(&'a str),
    /// A word that is no keyword.
    Identifier(&'a str),
    Symbol(Cow<'a, [u8]>),
    /// `@` and digits.
    SymbolId(&'a str),
    ComdatName(Cow<'a, [u8]>),
    /// `#` and digits.
    AttrGroupId(&'a str),
    /// `#dbg_value` and its like.
    DbgRecordName(&'a str),
    /// `^` and digits.
    SummaryId(&'a str),
    MetadataName(Cow<'a, [u8]>),
    Label(Cow<'a, [u8]>),
    /// Digits and a colon: the block numbered so.
    LabelId(&'a str),
    ValueName(Cow<'a, [u8]>),
    /// `%` and digits.
    ValueId(&'a str),
    /// `i` and the number of bits.
    INumber(&'a str),
    /// `b` and the number of bits.
    BNumber(&'a str),
    StringLiteral(Cow<'a, [u8]>),
}

/// Leading zeros away, as Python's `int` prints a number.
fn number(digits: &str) -> &str {
    let trimmed = digits.trim_start_matches('0');
    if trimmed.is_empty() { "0" } else { trimmed }
}

fn write_name(f: &mut fmt::Formatter<'_>, name: &[u8]) -> fmt::Result {
    write!(f, "{}", name.escaped())
}

/// As Python prints a token (`repr`): what `scan` dumps.
impl fmt::Display for Token<'_> {
    fn fmt(&self, f: &mut fmt::Formatter<'_>) -> fmt::Result {
        match self {
            Token::Punct(text) | Token::Keyword(text) => f.write_str(text),
            Token::Eos => f.write_str("end of stream"),
            Token::Error => f.write_str("error"),
            Token::Integer(text) => write!(f, "{}", text.value()),
            Token::Float(text) | Token::Identifier(text) => f.write_str(text),
            Token::HexDouble(bits) => write!(f, "0x{bits:016X}"),
            Token::FloatBits {
                prefix,
                bits,
                num_bits,
            } => {
                if matches!(*prefix, "0xL" | "0xM") {
                    // These spell the low 64 bits first.
                    write!(
                        f,
                        "{prefix}{:016X}{:016X}",
                        bits & u128::from(u64::MAX),
                        bits >> 64
                    )
                } else {
                    write!(
                        f,
                        "{prefix}{bits:0width$X}",
                        width = (*num_bits / 4) as usize
                    )
                }
            }
            Token::F0x(digits) => write!(f, "f0x{}", digits.to_ascii_uppercase()),
            Token::Symbol(name) => {
                f.write_str("@")?;
                write_name(f, name)
            }
            Token::SymbolId(digits) => write!(f, "@{}", number(digits)),
            Token::ComdatName(name) => {
                f.write_str("$")?;
                write_name(f, name)
            }
            Token::AttrGroupId(digits) => write!(f, "#{}", number(digits)),
            Token::DbgRecordName(name) => write!(f, "#{name}"),
            Token::SummaryId(digits) => write!(f, "^{}", number(digits)),
            Token::MetadataName(name) => {
                f.write_str("!")?;
                write_name(f, name)
            }
            Token::Label(name) => {
                write_name(f, name)?;
                f.write_str(":")
            }
            Token::LabelId(digits) => write!(f, "{}:", number(digits)),
            Token::ValueName(name) => {
                f.write_str("%")?;
                write_name(f, name)
            }
            Token::ValueId(digits) => write!(f, "%{}", number(digits)),
            Token::INumber(digits) => write!(f, "i{}", number(digits)),
            Token::BNumber(digits) => write!(f, "b{}", number(digits)),
            Token::StringLiteral(value) => {
                f.write_str("\"")?;
                for &c in value.iter() {
                    match c {
                        _ if !(20..128).contains(&c) => write!(f, "\\{c:02X}")?,
                        b'\\' => f.write_str("\\\\")?,
                        b'"' => f.write_str("\\22")?,
                        _ => write!(f, "{}", c as char)?,
                    }
                }
                f.write_str("\"")
            }
        }
    }
}

impl Token<'_> {
    /// The token as Python prints it ([`fmt::Display`]), with the bytes of names as they are:
    /// Display shows names that are no UTF-8 lossily.
    pub fn to_bytes(&self) -> Vec<u8> {
        let (prefix, name, suffix): (&[u8], &[u8], &[u8]) = match self {
            Token::Symbol(name) => (b"@", name, b""),
            Token::ComdatName(name) => (b"$", name, b""),
            Token::MetadataName(name) => (b"!", name, b""),
            Token::ValueName(name) => (b"%", name, b""),
            Token::Label(name) => (b"", name, b":"),
            _ => return self.to_string().into_bytes(),
        };
        [prefix, name, suffix].concat()
    }
}

/// The words that are keywords, in Python's order.
pub fn keywords() -> &'static [&'static str] {
    KEYWORDS
}

/// The keyword spelled `word`, if it is one.
pub fn keyword(word: &str) -> Option<&'static str> {
    static TABLE: std::sync::OnceLock<crate::hash::HashMap<&'static str, &'static str>> =
        std::sync::OnceLock::new();
    TABLE
        .get_or_init(|| KEYWORDS.iter().map(|&k| (k, k)).collect())
        .get(word)
        .copied()
}

/// The byte two hex digits spell.
fn hex_byte(digits: &[u8]) -> u8 {
    let value = |digit: u8| (digit as char).to_digit(16).expect("a hex digit") as u8;
    (value(digits[0]) << 4) | value(digits[1])
}

fn is_name_char(c: char) -> bool {
    c.is_alphanumeric() || matches!(c, '.' | '_' | '$' | '-')
}

fn is_name_start(c: char) -> bool {
    c.is_alphabetic() || matches!(c, '.' | '_' | '$' | '-')
}

const HEX_FLOAT_PREFIXES: [(char, &str, u32); 5] = [
    ('K', "0xK", 80),
    ('L', "0xL", 128),
    ('M', "0xM", 128),
    ('H', "0xH", 16),
    ('R', "0xR", 16),
];

fn single_char_token(c: char) -> Option<&'static str> {
    Some(match c {
        '(' => "(",
        ')' => ")",
        '*' => "*",
        ',' => ",",
        ':' => ":",
        '<' => "<",
        '=' => "=",
        '>' => ">",
        '[' => "[",
        ']' => "]",
        '{' => "{",
        '|' => "|",
        '}' => "}",
        _ => return None,
    })
}

/// The character a byte that is not UTF-8 reads as: no name character, as a lone surrogate in
/// Python's `surrogateescape` text is none.
const NOT_UTF8: char = char::REPLACEMENT_CHARACTER;

/// The scanner over one text, its bytes: Python reads the file as `str` with `surrogateescape`.
pub struct Scanner<'a> {
    text: &'a [u8],
    // Only a shortcut for spans scanned as characters. Comments and quoted
    // strings can contain arbitrary bytes, so failure is not a diagnostic.
    validated: Option<&'a str>,
    /// The position of the current character.
    position: usize,
    line: usize,
    error: bool,
    /// The line the token `scan` returned last started on.
    pub token_line: usize,
    /// Where in the text that token starts; it ends at [`Scanner::position`].
    pub token_start: usize,
    /// Every message reported on the input, in order, as `line N: message`.
    pub diagnostics: Vec<String>,
}

impl<'a> Scanner<'a> {
    pub fn new(text: &'a (impl AsRef<[u8]> + ?Sized)) -> Self {
        let text = text.as_ref();
        Scanner {
            text,
            validated: std::str::from_utf8(text).ok(),
            position: 0,
            line: 1,
            error: false,
            token_line: 1,
            token_start: 0,
            diagnostics: Vec::new(),
        }
    }

    pub fn had_error(&self) -> bool {
        self.error
    }

    /// Where the scanner stands: the end of the token `scan` returned last.
    pub fn position(&self) -> usize {
        self.position
    }

    /// The text scanned.
    pub fn text(&self) -> &'a [u8] {
        self.text
    }

    /// The text from `start` to `end`, which the scanner read as characters.
    fn str(&self, start: usize, end: usize) -> &'a str {
        match self.validated {
            Some(text) => &text[start..end],
            None => std::str::from_utf8(&self.text[start..end]).expect("scanned characters"),
        }
    }

    /// The character at `position` and its length in bytes; a byte that is no UTF-8 is
    /// [`NOT_UTF8`], one byte long.
    fn char_at(&self, position: usize) -> Option<(char, usize)> {
        let byte = *self.text.get(position)?;
        if byte < 0x80 {
            return Some((byte as char, 1));
        }
        let end = (position + 4).min(self.text.len());
        let chunk = self.text[position..end].utf8_chunks().next()?;
        Some(match chunk.valid().chars().next() {
            Some(c) => (c, c.len_utf8()),
            None => (NOT_UTF8, 1),
        })
    }

    /// The current character; None at the end.
    fn c(&self) -> Option<char> {
        self.char_at(self.position).map(|(c, _)| c)
    }

    /// The current character as a message shows it.
    fn c_text(&self) -> String {
        match self.char_at(self.position) {
            Some((_, length)) => self.text[self.position..self.position + length]
                .escaped()
                .to_string(),
            None => String::new(),
        }
    }

    fn is(&self, c: char) -> bool {
        self.c() == Some(c)
    }

    fn next(&mut self) {
        if let Some((c, length)) = self.char_at(self.position) {
            if c == '\n' {
                self.line += 1;
            }
            self.position += length;
        }
    }

    /// Step back to `position`, which no newline lies after (Python's `_push_back`).
    fn back_to(&mut self, position: usize) {
        debug_assert!(!self.text[position..self.position].contains(&b'\n'));
        self.position = position;
    }

    fn report(&mut self, message: impl fmt::Display) {
        self.diagnostics
            .push(format!("line {}: {message}", self.line));
        self.error = true;
    }

    /// The characters `accept` takes, from here on; it stops at a byte that is no UTF-8.
    fn scan_while(&mut self, accept: impl Fn(char) -> bool) -> &'a str {
        let start = self.position;
        // No run accepted here includes a newline. Decode individual
        // characters only where a non-ASCII byte actually occurs.
        while let Some(&byte) = self.text.get(self.position) {
            if byte.is_ascii() {
                if !accept(byte as char) {
                    break;
                }
                self.position += 1;
            } else {
                let (c, length) = self.char_at(self.position).unwrap();
                if (c == NOT_UTF8 && length == 1) || !accept(c) {
                    break;
                }
                self.position += length;
            }
        }
        self.str(start, self.position)
    }

    fn digits(&mut self) -> &'a str {
        self.scan_while(|c| c.is_ascii_digit())
    }

    fn hex_digits(&mut self) -> &'a str {
        self.scan_while(|c| c.is_ascii_hexdigit())
    }

    /// `[eE][-+]?[0-9]+` (with `markers` as the letters), or nothing if that is not what follows.
    fn scan_exponent(&mut self, markers: &str) -> bool {
        let start = self.position;
        match self.c() {
            Some(c) if markers.contains(c) => self.next(),
            _ => return false,
        }
        if self.is('+') || self.is('-') {
            self.next();
        }
        if self.digits().is_empty() {
            self.back_to(start);
            return false;
        }
        true
    }

    /// After `0x`: the bits of a floating point value, or a C style hexadecimal floating
    /// point literal. `start` is where the literal began, with its sign.
    fn scan_hex_literal(&mut self, start: usize, sign: bool) -> Token<'a> {
        let mut prefix = None;
        if !sign
            && let Some(&found) = HEX_FLOAT_PREFIXES
                .iter()
                .find(|(letter, ..)| self.c() == Some(*letter))
        {
            prefix = Some(found);
            self.next();
        }
        let digits = self.hex_digits();
        if digits.is_empty() {
            self.report("Expected hexadecimal digits after 0x");
            return Token::Error;
        }
        if self.is('.') {
            self.next();
            self.hex_digits();
            let exponent = self.scan_exponent("pP");
            if prefix.is_some() || !exponent {
                self.report("Malformed hexadecimal floating-point literal");
                return Token::Error;
            }
            return Token::Float(self.str(start, self.position));
        }
        if sign {
            self.report("Hexadecimal floating-point bits cannot have a sign");
            return Token::Error;
        }
        let Some((letter, prefix, num_bits)) = prefix else {
            // The low 64 bits of the value.
            let low = &digits[digits.len().saturating_sub(16)..];
            return Token::HexDouble(u64::from_str_radix(low, 16).expect("hex digits"));
        };
        let hex = |digits: &str| -> u128 {
            if digits.is_empty() {
                0
            } else {
                u128::from_str_radix(digits, 16).expect("hex digits")
            }
        };
        let part = |from: usize, to: usize| &digits[from.min(digits.len())..to.min(digits.len())];
        let (bits, too_long) = match letter {
            // The 16 bits of sign and exponent first, then the significand.
            'K' => (
                (hex(part(0, 4)) << 64) | hex(part(4, 20)),
                digits.len() > 20,
            ),
            // The low 64 bits first; fewer than sixteen digits are all of the high half, as
            // LLVM reads them.
            'L' | 'M' => {
                let bits = if digits.len() < 16 {
                    hex(digits) << 64
                } else {
                    hex(part(0, 16)) | (hex(part(16, 32)) << 64)
                };
                (bits, digits.len() > 32)
            }
            _ => {
                let significant = digits.trim_start_matches('0');
                if significant.len() > 4 {
                    (0, true)
                } else {
                    let bits = hex(significant);
                    (bits, bits >= 1 << 16)
                }
            }
        };
        if too_long {
            self.report(format_args!("Hexadecimal constant too large for {prefix}"));
            return Token::Error;
        }
        Token::FloatBits {
            prefix,
            bits,
            num_bits,
        }
    }

    /// After a sign that no digit follows: `inf`, `qnan`, `nan(0x...)`.
    fn scan_special_float(&mut self, start: usize, sign: char) -> Token<'a> {
        let word = self.scan_while(is_name_char);
        if word == "inf" || word == "qnan" {
            return Token::Float(self.str(start, self.position));
        }
        if (word == "nan" || word == "snan") && self.is('(') {
            self.next();
            let payload = self.scan_while(|c| c != ')' && c != '\n');
            if !self.is(')') {
                self.report("Unclosed nan literal");
                return Token::Error;
            }
            self.next();
            if let Some(hex) = payload.strip_prefix("0x")
                && hex.chars().all(|c| c.is_ascii_hexdigit())
            {
                return Token::Float(self.str(start, self.position));
            }
        }
        self.report(format_args!("Expected number after '{sign}', got '{word}'"));
        Token::Error
    }

    /// The label that begins at `start`, if the name characters that follow end in a colon;
    /// nothing is consumed otherwise.
    fn maybe_scan_label_tail(&mut self, start: usize) -> Option<Token<'a>> {
        let rest = self.position;
        self.scan_while(is_name_char);
        if self.is(':') {
            let label = &self.text[start..self.position];
            self.next();
            return Some(Token::Label(Cow::Borrowed(label)));
        }
        self.back_to(rest);
        None
    }

    fn scan_number(&mut self) -> Token<'a> {
        let start = self.position;
        let mut sign = None;
        if let Some(c @ ('+' | '-')) = self.c() {
            sign = Some(c);
            self.next();
            if !self.c().is_some_and(|c| c.is_ascii_digit()) {
                if c == '-'
                    && let Some(label) = self.maybe_scan_label_tail(start)
                {
                    return label;
                }
                return self.scan_special_float(start, c);
            }
        }
        let digits = self.digits();
        if digits == "0" && self.is('x') {
            self.next();
            return self.scan_hex_literal(start, sign.is_some());
        }
        // Letters behind the digits: `1st:` and `-3x:` are labels.
        if sign != Some('+')
            && self.c().is_some_and(|c| is_name_char(c) && c != '.')
            && let Some(label) = self.maybe_scan_label_tail(start)
        {
            return label;
        }
        if self.is('.') {
            let dot = self.position;
            self.next();
            if self.is('.') {
                // `0...` cannot happen, but do not swallow a following `...`.
                self.back_to(dot);
            } else {
                self.digits();
                self.scan_exponent("eE");
                return Token::Float(self.str(start, self.position));
            }
        }
        if sign == Some('+') {
            self.report("Integer literal cannot have a plus sign");
            return Token::Error;
        }
        if self.is(':') {
            self.next();
            // `-3:` is a label called "-3", `3:` the block numbered 3.
            let text = &self.text[start..self.position - 1];
            return if sign.is_some() {
                Token::Label(Cow::Borrowed(text))
            } else {
                Token::LabelId(digits)
            };
        }
        Token::Integer(IntegerText::Decimal(self.str(start, self.position)))
    }

    fn scan_quoted_name(&mut self) -> Cow<'a, [u8]> {
        match self.scan_quote() {
            Token::StringLiteral(value) => value,
            _ => unreachable!("a quote scans to a string"),
        }
    }

    fn scan_symbol(&mut self) -> Option<Token<'a>> {
        self.next();
        match self.c() {
            Some('"') => Some(Token::Symbol(self.scan_quoted_name())),
            Some(c) if c.is_ascii_digit() => Some(Token::SymbolId(self.digits())),
            Some(c) if is_name_start(c) => Some(Token::Symbol(Cow::Borrowed(
                self.scan_while(is_name_char).as_bytes(),
            ))),
            _ => {
                let c = self.c_text();
                self.report(format_args!("No symbol or string after @, got '{c}'"));
                None
            }
        }
    }

    fn scan_value_name(&mut self) -> Option<Token<'a>> {
        self.next();
        match self.c() {
            Some('"') => Some(Token::ValueName(self.scan_quoted_name())),
            Some(c) if c.is_ascii_digit() => Some(Token::ValueId(self.digits())),
            Some(c) if is_name_start(c) => Some(Token::ValueName(Cow::Borrowed(
                self.scan_while(is_name_char).as_bytes(),
            ))),
            _ => {
                self.report("No symbol after %");
                None
            }
        }
    }

    fn scan_comdat_name(&mut self) -> Option<Token<'a>> {
        let start = self.position;
        self.next();
        match self.c() {
            Some('"') => Some(Token::ComdatName(self.scan_quoted_name())),
            Some(c) if is_name_start(c) => {
                let name = self.scan_while(is_name_char);
                if self.is(':') {
                    // `$` may start a label as well.
                    let label = &self.text[start..self.position];
                    self.next();
                    return Some(Token::Label(Cow::Borrowed(label)));
                }
                Some(Token::ComdatName(Cow::Borrowed(name.as_bytes())))
            }
            _ => {
                self.report("No name after $");
                None
            }
        }
    }

    fn scan_attr_group_id(&mut self) -> Option<Token<'a>> {
        self.next();
        match self.c() {
            Some(c) if c.is_ascii_digit() => Some(Token::AttrGroupId(self.digits())),
            Some(c) if is_name_start(c) => {
                Some(Token::DbgRecordName(self.scan_while(is_name_char)))
            }
            _ => {
                self.report("No number or name after #");
                None
            }
        }
    }

    fn scan_summary_id(&mut self) -> Option<Token<'a>> {
        self.next();
        if self.c().is_some_and(|c| c.is_ascii_digit()) {
            return Some(Token::SummaryId(self.digits()));
        }
        self.report("No number after ^");
        None
    }

    fn scan_exclaim(&mut self) -> Token<'a> {
        self.next();
        if !self.c().is_some_and(|c| is_name_start(c) || c == '\\') {
            return Token::Punct("!");
        }
        let start = self.position;
        let mut name: Option<Vec<u8>> = None;
        while let Some(c) = self.c() {
            if !(is_name_char(c) || c == '\\') {
                break;
            }
            let at = self.position;
            self.next();
            if c != '\\' {
                if let Some(name) = &mut name {
                    name.extend_from_slice(&self.text[at..self.position]);
                }
                continue;
            }
            let owned = name.get_or_insert_with(|| self.text[start..at].to_vec());
            // Up to two more characters: the escape, if it is one.
            let escape_start = self.position;
            self.next();
            self.next();
            let escape = &self.text[escape_start..self.position];
            if escape.len() == 2 && escape.iter().all(u8::is_ascii_hexdigit) {
                owned.push(hex_byte(escape));
            } else {
                // No escape after all: the backslash stands for itself.
                owned.push(b'\\');
                if escape.contains(&b'\n') {
                    self.report("Metadata name ends in a backslash");
                } else {
                    self.back_to(escape_start);
                }
            }
        }
        Token::MetadataName(match name {
            Some(name) => Cow::Owned(name),
            None => Cow::Borrowed(&self.text[start..self.position]),
        })
    }

    fn scan_quote(&mut self) -> Token<'a> {
        // The string ends at the next quote whatever precedes it; only then do the escapes
        // mean anything.
        self.next();
        let start = self.position;
        let end;
        loop {
            match self.c() {
                None => {
                    self.report("String constant has no end");
                    end = self.position;
                    break;
                }
                Some('"') => {
                    end = self.position;
                    self.next();
                    break;
                }
                Some(_) => self.next(),
            }
        }
        let raw = &self.text[start..end];
        if !raw.contains(&b'\\') {
            return Token::StringLiteral(Cow::Borrowed(raw));
        }
        let mut value = Vec::with_capacity(raw.len());
        let mut index = 0;
        while index < raw.len() {
            let c = raw[index];
            index += 1;
            if c != b'\\' {
                value.push(c);
            } else if raw.get(index) == Some(&b'\\') {
                value.push(b'\\');
                index += 1;
            } else if let Some(digits) = raw.get(index..index + 2)
                && digits.iter().all(u8::is_ascii_hexdigit)
            {
                value.push(hex_byte(digits));
                index += 2;
            } else {
                // Not an escape, so the backslash stands for itself.
                value.push(b'\\');
            }
        }
        Token::StringLiteral(Cow::Owned(value))
    }

    fn scan_identifier(&mut self) -> Token<'a> {
        // A label may hold more than a keyword does, so whether this is one only shows at its
        // end.
        let start = self.position;
        let word = self.scan_while(|c| c.is_alphanumeric() || c == '_');
        if matches!(self.text.get(self.position), Some(b'.' | b'$' | b'-')) {
            self.scan_while(is_name_char);
        }
        if self.is(':') {
            let name = &self.text[start..self.position];
            self.next();
            return Token::Label(Cow::Borrowed(name));
        }
        if word.is_empty() {
            // Only ASCII label punctuation can start an empty word.
            let first = self.text[start] as char;
            self.report(format_args!("Unexpected char '{first}'"));
            self.back_to(start + 1);
            return Token::Error;
        }
        self.back_to(start + word.len());
        if let Some(keyword) = keyword(word) {
            return Token::Keyword(keyword);
        }
        let bytes = word.as_bytes();
        if matches!(bytes[0], b'i' | b'b')
            && bytes.len() > 1
            && bytes[1..].iter().all(u8::is_ascii_digit)
        {
            return if bytes[0] == b'i' {
                Token::INumber(&word[1..])
            } else {
                Token::BNumber(&word[1..])
            };
        }
        if bytes.len() > 3
            && matches!(bytes[0], b'u' | b's' | b'f')
            && &bytes[1..3] == b"0x"
            && bytes[3..].iter().all(u8::is_ascii_hexdigit)
        {
            let digits = &word[3..];
            return match bytes[0] {
                b'f' => Token::F0x(digits),
                b's' => Token::Integer(IntegerText::Hex {
                    signed: true,
                    digits,
                }),
                _ => Token::Integer(IntegerText::Hex {
                    signed: false,
                    digits,
                }),
            };
        }
        Token::Identifier(word)
    }

    fn skip_line_comment(&mut self) {
        while self.text.get(self.position).is_some_and(|&b| b != b'\n') {
            self.position += 1;
        }
    }

    /// `/* ... */`
    fn skip_block_comment(&mut self) {
        self.next();
        if !self.is('*') {
            self.report("Unexpected char '/'");
            return;
        }
        let mut previous = None;
        loop {
            self.next();
            let Some(c) = self.c() else {
                self.report("Comment has no end");
                return;
            };
            if previous == Some('*') && c == '/' {
                self.next();
                return;
            }
            previous = Some(c);
        }
    }

    /// The next token.
    pub fn scan(&mut self) -> Token<'a> {
        loop {
            while let Some(&b) = self.text.get(self.position) {
                match b {
                    b' ' | b'\t' | b'\r' | 0 => {}
                    b'\n' => self.line += 1,
                    _ => break,
                }
                self.position += 1;
            }
            let Some(c) = self.c() else {
                self.token_line = self.line;
                self.token_start = self.position;
                return Token::Eos;
            };
            if c == ';' {
                self.skip_line_comment();
                continue;
            }
            if c == '/' {
                self.skip_block_comment();
                continue;
            }
            // Past the whitespace, so this is where the token starts and the line anything
            // wrong with it should be reported against.
            self.token_line = self.line;
            self.token_start = self.position;
            let result = match c {
                '@' => self.scan_symbol(),
                '%' => self.scan_value_name(),
                '$' => self.scan_comdat_name(),
                '#' => self.scan_attr_group_id(),
                '^' => self.scan_summary_id(),
                '!' => Some(self.scan_exclaim()),
                '"' => {
                    let token = self.scan_quote();
                    if self.is(':') {
                        // A quoted label.
                        self.next();
                        match token {
                            Token::StringLiteral(name) => Some(Token::Label(name)),
                            _ => unreachable!("a quote scans to a string"),
                        }
                    } else {
                        Some(token)
                    }
                }
                _ if c.is_alphabetic() || c == '_' => Some(self.scan_identifier()),
                _ if c.is_ascii_digit() || c == '+' || c == '-' => Some(self.scan_number()),
                _ if let Some(token) = single_char_token(c) => {
                    self.next();
                    return Token::Punct(token);
                }
                '.' => {
                    // As LLVM's lexer: a label first, such as `.L.entry:` or the
                    // `..loopexit_crit_edge.i:` of passes that prefix a dot to a name beginning
                    // with one, then `...`.
                    let start = self.position;
                    self.next();
                    if let Some(label) = self.maybe_scan_label_tail(start) {
                        return label;
                    }
                    if !self.is('.') {
                        self.back_to(start);
                        Some(self.scan_identifier())
                    } else {
                        self.next();
                        if !self.is('.') {
                            self.report("Expected ...");
                            continue;
                        }
                        self.next();
                        return Token::Punct("...");
                    }
                }
                _ => {
                    let c = self.c_text();
                    self.report(format_args!("Unexpected char '{c}'"));
                    self.next();
                    continue;
                }
            };
            if let Some(token) = result {
                return token;
            }
        }
    }
}
