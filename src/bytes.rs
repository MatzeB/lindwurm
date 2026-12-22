//! Byte strings: LLVM names, strings, sections and inline assembly are bytes, which need not be
//! UTF-8 (Python reads them as `str` with `surrogateescape`, which keeps every byte).
//!
//! A [`ByteStr`] is a slice of bytes and a [`ByteString`] owns its bytes; neither implements
//! `Display`, so no `format!` can turn one into text and lose a byte on the way. Output writes
//! the bytes themselves, and messages show a name through [`ByteStrExt::escaped`], spelled as
//! Python's messages show the `str` (bytes that are not UTF-8 as `\udcXX`).

use std::borrow::Borrow;
use std::fmt;
use std::ops::Deref;

/// A byte string, borrowed.
pub type ByteStr = [u8];

/// A byte string, owned.
#[derive(Clone, Default, PartialEq, Eq, PartialOrd, Ord, Hash)]
pub struct ByteString(Vec<u8>);

impl ByteString {
    pub const fn new() -> Self {
        Self(Vec::new())
    }

    pub fn as_bytes(&self) -> &ByteStr {
        &self.0
    }

    pub fn into_bytes(self) -> Vec<u8> {
        self.0
    }

    pub fn push_bytes(&mut self, bytes: &[u8]) {
        self.0.extend_from_slice(bytes);
    }

    pub fn push_str(&mut self, text: &str) {
        self.0.extend_from_slice(text.as_bytes());
    }

    pub fn push(&mut self, c: char) {
        let mut buffer = [0; 4];
        self.push_str(c.encode_utf8(&mut buffer));
    }

    pub fn with_capacity(capacity: usize) -> Self {
        Self(Vec::with_capacity(capacity))
    }

    pub fn truncate(&mut self, length: usize) {
        self.0.truncate(length);
    }

    pub fn clear(&mut self) {
        self.0.clear();
    }

    pub fn insert_bytes(&mut self, at: usize, bytes: &[u8]) {
        self.0.splice(at..at, bytes.iter().copied());
    }

    /// The bytes from `at` on, which this one no longer holds.
    pub fn split_off(&mut self, at: usize) -> ByteString {
        ByteString(self.0.split_off(at))
    }

    // The slice methods with a text or byte argument, as `str` has them, so that a name compares
    // with text as Python's `str` does.
    pub fn starts_with(&self, prefix: impl AsRef<[u8]>) -> bool {
        self.0.starts_with(prefix.as_ref())
    }

    pub fn ends_with(&self, suffix: impl AsRef<[u8]>) -> bool {
        self.0.ends_with(suffix.as_ref())
    }

    pub fn strip_prefix(&self, prefix: impl AsRef<[u8]>) -> Option<&ByteStr> {
        self.0.strip_prefix(prefix.as_ref())
    }

    pub fn strip_suffix(&self, suffix: impl AsRef<[u8]>) -> Option<&ByteStr> {
        self.0.strip_suffix(suffix.as_ref())
    }

    pub fn to_str(&self) -> Option<&str> {
        std::str::from_utf8(&self.0).ok()
    }

    pub fn escaped(&self) -> Escaped<'_> {
        Escaped(&self.0)
    }

    /// The bytes as a `String` if they are UTF-8, without replacing any.
    pub fn into_utf8(self) -> Result<String, std::string::FromUtf8Error> {
        String::from_utf8(self.0)
    }

    /// The bytes as text: as they are if UTF-8, as [`escaped`](Self::escaped) shows them
    /// otherwise. For matching against known names, which no escaped spelling is.
    pub fn to_text(&self) -> String {
        match self.to_str() {
            Some(text) => text.to_string(),
            None => self.escaped().to_string(),
        }
    }
}

impl PartialEq<ByteString> for str {
    fn eq(&self, other: &ByteString) -> bool {
        self.as_bytes() == other.0
    }
}

impl PartialEq<ByteString> for &str {
    fn eq(&self, other: &ByteString) -> bool {
        self.as_bytes() == other.0
    }
}

impl PartialEq<ByteString> for String {
    fn eq(&self, other: &ByteString) -> bool {
        self.as_bytes() == other.0
    }
}

impl Deref for ByteString {
    type Target = ByteStr;
    fn deref(&self) -> &ByteStr {
        &self.0
    }
}

impl AsRef<[u8]> for ByteString {
    fn as_ref(&self) -> &[u8] {
        &self.0
    }
}

impl Borrow<[u8]> for ByteString {
    fn borrow(&self) -> &[u8] {
        &self.0
    }
}

impl From<Vec<u8>> for ByteString {
    fn from(bytes: Vec<u8>) -> Self {
        Self(bytes)
    }
}

impl From<&[u8]> for ByteString {
    fn from(bytes: &[u8]) -> Self {
        Self(bytes.to_vec())
    }
}

impl From<&str> for ByteString {
    fn from(text: &str) -> Self {
        Self(text.as_bytes().to_vec())
    }
}

impl From<String> for ByteString {
    fn from(text: String) -> Self {
        Self(text.into_bytes())
    }
}

impl From<&ByteString> for ByteString {
    fn from(name: &ByteString) -> Self {
        name.clone()
    }
}

impl From<ByteString> for Vec<u8> {
    fn from(name: ByteString) -> Self {
        name.0
    }
}

impl PartialEq<String> for ByteString {
    fn eq(&self, other: &String) -> bool {
        self.0 == other.as_bytes()
    }
}

impl PartialEq<str> for ByteString {
    fn eq(&self, other: &str) -> bool {
        self.0 == other.as_bytes()
    }
}

impl PartialEq<&str> for ByteString {
    fn eq(&self, other: &&str) -> bool {
        self.0 == other.as_bytes()
    }
}

impl PartialEq<[u8]> for ByteString {
    fn eq(&self, other: &[u8]) -> bool {
        self.0 == other
    }
}

impl PartialEq<&[u8]> for ByteString {
    fn eq(&self, other: &&[u8]) -> bool {
        self.0 == *other
    }
}

impl fmt::Debug for ByteString {
    fn fmt(&self, f: &mut fmt::Formatter<'_>) -> fmt::Result {
        write!(f, "{:?}", self.0.escaped().to_string())
    }
}

/// Text-like operations on byte strings.
pub trait ByteStrExt {
    /// The bytes as text, if they are UTF-8.
    fn to_str(&self) -> Option<&str>;
    /// The bytes as a message shows them (Python's `str` of a `surrogateescape` name, as its
    /// standard error writes it): UTF-8 as it is, every other byte as `\udcXX`.
    fn escaped(&self) -> Escaped<'_>;
    /// The bytes as text: as they are if UTF-8, as [`escaped`](Self::escaped) shows them
    /// otherwise. For matching against known names, which no escaped spelling is.
    fn to_text(&self) -> String {
        match self.to_str() {
            Some(text) => text.to_string(),
            None => self.escaped().to_string(),
        }
    }
    /// The parts before and after the first `separator`.
    fn split_once_at(&self, separator: u8) -> Option<(&ByteStr, &ByteStr)>;
    /// Where `needle` first occurs.
    fn find_slice(&self, needle: &[u8]) -> Option<usize>;
    fn contains_slice(&self, needle: &[u8]) -> bool;
    /// The value the bytes spell, as `str::parse` reads it; bytes that are no UTF-8 spell none.
    fn parse_ascii<T: std::str::FromStr>(&self) -> Result<T, NotParsed>;
    /// The parts before and after the first `separator`.
    fn split_once_slice(&self, separator: &[u8]) -> Option<(&ByteStr, &ByteStr)>;
    /// The parts before and after the first ASCII white space.
    fn split_once_whitespace(&self) -> Option<(&ByteStr, &ByteStr)>;
    /// The parts between the `separator`s.
    fn split_at_byte(&self, separator: u8) -> std::slice::Split<'_, u8, impl FnMut(&u8) -> bool>;
    /// The words between runs of ASCII white space.
    fn split_ascii_words(&self) -> impl Iterator<Item = &ByteStr>;
    /// The bytes followed by `suffix` as text, as Python's `f"{name}{suffix}"` spells a name
    /// made from another.
    fn with_suffix(&self, suffix: impl std::fmt::Display) -> ByteString;
    /// Every `from` replaced by `to`, as `str::replace` does.
    fn replace_bytes(&self, from: &[u8], to: &[u8]) -> ByteString;
    /// The lines, as `str::lines` splits text: at `\n` and `\r\n`, with no empty last line.
    fn byte_lines(&self) -> impl Iterator<Item = &ByteStr>;
    /// Without the white space `str::trim` removes at either end; a byte that is no UTF-8 is
    /// none.
    fn trim_text(&self) -> &ByteStr;
    /// The words between runs of white space, as `str::split_whitespace` splits text; a byte
    /// that is no UTF-8 belongs to a word.
    fn text_words(&self) -> Vec<&ByteStr>;
}

impl ByteStrExt for [u8] {
    fn to_str(&self) -> Option<&str> {
        std::str::from_utf8(self).ok()
    }

    fn with_suffix(&self, suffix: impl std::fmt::Display) -> ByteString {
        use std::io::Write;
        let mut out = self.to_vec();
        write!(out, "{suffix}").expect("writing to a vector");
        ByteString(out)
    }

    fn escaped(&self) -> Escaped<'_> {
        Escaped(self)
    }

    fn replace_bytes(&self, from: &[u8], to: &[u8]) -> ByteString {
        let mut out = Vec::with_capacity(self.len());
        let mut rest = self;
        while let Some(at) = rest.find_slice(from).filter(|_| !from.is_empty()) {
            out.extend_from_slice(&rest[..at]);
            out.extend_from_slice(to);
            rest = &rest[at + from.len()..];
        }
        out.extend_from_slice(rest);
        ByteString(out)
    }

    fn text_words(&self) -> Vec<&ByteStr> {
        let mut words = Vec::new();
        let mut start: Option<usize> = None;
        let mut at = 0;
        for chunk in self.utf8_chunks() {
            for c in chunk.valid().chars() {
                if c.is_whitespace() {
                    if let Some(from) = start.take() {
                        words.push(&self[from..at]);
                    }
                } else if start.is_none() {
                    start = Some(at);
                }
                at += c.len_utf8();
            }
            if !chunk.invalid().is_empty() && start.is_none() {
                start = Some(at);
            }
            at += chunk.invalid().len();
        }
        if let Some(from) = start {
            words.push(&self[from..]);
        }
        words
    }

    fn trim_text(&self) -> &ByteStr {
        let mut start = 0;
        for chunk in self.utf8_chunks() {
            let valid = chunk.valid();
            let kept = valid.trim_start();
            start += valid.len() - kept.len();
            if !kept.is_empty() || !chunk.invalid().is_empty() {
                break;
            }
        }
        let rest = &self[start..];
        // From the end: the last chunk's trailing white space, unless invalid bytes end it.
        let mut end = rest.len();
        while end > 0 {
            let Some(c) = rest[..end]
                .utf8_chunks()
                .last()
                .filter(|chunk| chunk.invalid().is_empty())
                .and_then(|chunk| chunk.valid().chars().next_back())
            else {
                break;
            };
            if !c.is_whitespace() {
                break;
            }
            end -= c.len_utf8();
        }
        &rest[..end]
    }

    fn byte_lines(&self) -> impl Iterator<Item = &ByteStr> {
        let body = self.strip_suffix(b"\n").unwrap_or(self);
        let empty = self.is_empty();
        body.split(|&byte| byte == b'\n')
            .filter(move |_| !empty)
            .map(|line| line.strip_suffix(b"\r").unwrap_or(line))
    }

    fn split_once_at(&self, separator: u8) -> Option<(&ByteStr, &ByteStr)> {
        let at = self.iter().position(|&byte| byte == separator)?;
        Some((&self[..at], &self[at + 1..]))
    }

    fn find_slice(&self, needle: &[u8]) -> Option<usize> {
        if needle.is_empty() {
            return Some(0);
        }
        self.windows(needle.len())
            .position(|window| window == needle)
    }

    fn contains_slice(&self, needle: &[u8]) -> bool {
        self.find_slice(needle).is_some()
    }

    fn split_once_whitespace(&self) -> Option<(&ByteStr, &ByteStr)> {
        let at = self.iter().position(u8::is_ascii_whitespace)?;
        Some((&self[..at], &self[at + 1..]))
    }

    fn parse_ascii<T: std::str::FromStr>(&self) -> Result<T, NotParsed> {
        self.to_str()
            .ok_or(NotParsed)?
            .parse()
            .map_err(|_| NotParsed)
    }

    fn split_once_slice(&self, separator: &[u8]) -> Option<(&ByteStr, &ByteStr)> {
        let at = self.find_slice(separator)?;
        Some((&self[..at], &self[at + separator.len()..]))
    }

    fn split_at_byte(&self, separator: u8) -> std::slice::Split<'_, u8, impl FnMut(&u8) -> bool> {
        self.split(move |&byte| byte == separator)
    }

    fn split_ascii_words(&self) -> impl Iterator<Item = &ByteStr> {
        self.split(u8::is_ascii_whitespace)
            .filter(|word| !word.is_empty())
    }
}

/// Output text: `write!` appends to a byte string as to a `String`.
impl fmt::Write for ByteString {
    fn write_str(&mut self, text: &str) -> fmt::Result {
        self.push_str(text);
        Ok(())
    }
}

/// The number of characters of Python's `str` of the bytes, read with `surrogateescape`: one
/// per UTF-8 character and one per other byte.
pub fn python_len(bytes: &[u8]) -> usize {
    bytes
        .utf8_chunks()
        .map(|chunk| chunk.valid().chars().count() + chunk.invalid().len())
        .sum()
}

/// `items` with `separator` between them, as `[String]::join`.
pub fn join<T: AsRef<[u8]>>(items: &[T], separator: &str) -> ByteString {
    let mut out = ByteString::new();
    for (index, item) in items.iter().enumerate() {
        if index > 0 {
            out.push_str(separator);
        }
        out.push_bytes(item.as_ref());
    }
    out
}

impl FromIterator<ByteString> for ByteString {
    fn from_iter<I: IntoIterator<Item = ByteString>>(iter: I) -> Self {
        let mut out = ByteString::new();
        for item in iter {
            out.push_bytes(&item);
        }
        out
    }
}

/// A part of output that [`bwrite!`] and [`bformat!`] put in: text as `Display` writes it, and
/// bytes as they are.
pub trait Piece {
    fn put(&self, out: &mut ByteString);
}

impl<T: fmt::Display + ?Sized> Piece for T {
    fn put(&self, out: &mut ByteString) {
        use fmt::Write;
        let _ = write!(out, "{self}");
    }
}

impl Piece for ByteString {
    fn put(&self, out: &mut ByteString) {
        out.push_bytes(&self.0);
    }
}

impl Piece for &ByteString {
    fn put(&self, out: &mut ByteString) {
        out.push_bytes(&self.0);
    }
}

/// Bytes as a [`Piece`], for a slice of them.
#[derive(Clone, Copy)]
pub struct Raw<'a>(pub &'a [u8]);

impl Piece for Raw<'_> {
    fn put(&self, out: &mut ByteString) {
        out.push_bytes(self.0);
    }
}

/// Append `template` to `out` with each `{}` replaced by the next piece; `{{` and `}}` are
/// braces. The [`bwrite!`] macro calls it.
pub fn write_pieces(out: &mut ByteString, template: &str, pieces: &[&dyn Piece]) {
    let mut pieces = pieces.iter();
    let mut rest = template;
    while let Some(at) = rest.find(['{', '}']) {
        out.push_str(&rest[..at]);
        let tail = &rest[at..];
        if let Some(after) = tail.strip_prefix("{}") {
            pieces
                .next()
                .expect("a piece for each {} of the template")
                .put(out);
            rest = after;
        } else if let Some(after) = tail.strip_prefix("{{").or_else(|| tail.strip_prefix("}}")) {
            out.push_str(&tail[..1]);
            rest = after;
        } else {
            panic!("bwrite! takes only {{}} in its template: {template:?}");
        }
    }
    out.push_str(rest);
    debug_assert!(pieces.next().is_none(), "a piece too many for {template:?}");
}

/// `write!` for output that holds bytes: `bwrite!(out, "\t.globl\t{}\n", symbol)` with `out` a
/// [`ByteString`] and each piece a [`Piece`]. Only `{}` stands for a piece.
#[macro_export]
macro_rules! bwrite {
    ($out:expr, $template:literal $(, $piece:expr)* $(,)?) => {
        $crate::bytes::write_pieces(
            $out,
            $template,
            &[$(&$piece as &dyn $crate::bytes::Piece),*],
        )
    };
}

/// `format!` for output that holds bytes: a [`ByteString`] (see [`bwrite!`]).
#[macro_export]
macro_rules! bformat {
    ($template:literal $(, $piece:expr)* $(,)?) => {{
        let mut out = $crate::bytes::ByteString::new();
        $crate::bwrite!(&mut out, $template $(, $piece)*);
        out
    }};
}

/// What [`ByteStrExt::parse_ascii`] gives for bytes that spell no value.
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub struct NotParsed;

/// A byte string as messages show it ([`ByteStrExt::escaped`]).
#[derive(Clone, Copy)]
pub struct Escaped<'a>(&'a [u8]);

impl fmt::Display for Escaped<'_> {
    fn fmt(&self, f: &mut fmt::Formatter<'_>) -> fmt::Result {
        for chunk in self.0.utf8_chunks() {
            f.write_str(chunk.valid())?;
            for byte in chunk.invalid() {
                write!(f, "\\udc{byte:02x}")?;
            }
        }
        Ok(())
    }
}

impl fmt::Debug for Escaped<'_> {
    fn fmt(&self, f: &mut fmt::Formatter<'_>) -> fmt::Result {
        write!(f, "{:?}", self.to_string())
    }
}

fn python_printable(c: char) -> bool {
    // U+0000 is not printable. Every boundary toggles the answer.
    const BOUNDARIES: &[u32] = &include!(concat!(env!("OUT_DIR"), "/printable.rs"));
    BOUNDARIES.partition_point(|&n| n <= c as u32) % 2 == 1
}

/// Python's `repr()` of a `bytes` (`is_bytes`, with its `b` prefix) or of a `str` whose bytes
/// that are no UTF-8 are surrogates.
pub fn python_repr(text: &[u8], is_bytes: bool) -> String {
    use std::fmt::Write as _;
    let quote = if text.contains(&b'\'') && !text.contains(&b'"') {
        '"'
    } else {
        '\''
    };
    let mut out = String::new();
    if is_bytes {
        out.push('b');
    }
    out.push(quote);
    let push = |c: char, out: &mut String| match c {
        '\\' => out.push_str("\\\\"),
        '\t' => out.push_str("\\t"),
        '\n' => out.push_str("\\n"),
        '\r' => out.push_str("\\r"),
        c if c == quote => {
            out.push('\\');
            out.push(c);
        }
        c if (c as u32) < 0x20 || c as u32 == 0x7F || (is_bytes && c as u32 >= 0x80) => {
            write!(out, "\\x{:02x}", c as u32).unwrap();
        }
        c if !c.is_ascii() && !python_printable(c) => {
            let n = c as u32;
            match n {
                ..=0xff => write!(out, "\\x{n:02x}"),
                0x100..=0xffff => write!(out, "\\u{n:04x}"),
                _ => write!(out, "\\U{n:08x}"),
            }
            .unwrap();
        }
        c => out.push(c),
    };
    if is_bytes {
        for &byte in text {
            push(byte as char, &mut out);
        }
    } else {
        // A byte that is no UTF-8 is a surrogate of Python's `str`, which repr() escapes.
        for chunk in text.utf8_chunks() {
            for c in chunk.valid().chars() {
                push(c, &mut out);
            }
            for byte in chunk.invalid() {
                write!(out, "\\udc{byte:02x}").unwrap();
            }
        }
    }
    out.push(quote);
    out
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn messages_show_bytes_as_python_does() {
        assert_eq!(
            b"a\xff\xc3\xa9\x80".escaped().to_string(),
            "a\\udcffé\\udc80"
        );
        assert_eq!(
            format!("{:?}", ByteString::from(&b"x\xfe"[..])),
            "\"x\\\\udcfe\""
        );
    }

    #[test]
    fn text_operations() {
        let text: &ByteStr = b"key=value=more";
        assert_eq!(
            text.split_once_at(b'='),
            Some((&b"key"[..], &b"value=more"[..]))
        );
        assert_eq!(text.find_slice(b"value"), Some(4));
        assert_eq!(b"42".parse_ascii::<u32>(), Ok(42));
        assert_eq!(b"4\xff".parse_ascii::<u32>(), Err(NotParsed));
        let owned = ByteString::from("abc");
        assert!(owned == "abc" && owned != "abd");
    }

    #[test]
    fn pieces_keep_bytes() {
        let name = ByteString::from(&b"f\xff"[..]);
        let out = crate::bformat!("{{{}}} {} {}", name, 42, Raw(b"\x80"));
        assert_eq!(out.as_bytes(), b"{f\xff} 42 \x80");
        assert_eq!(python_len(b"a\xff\xc3\xa9"), 3);
        assert_eq!(b" \t a\xff b \xc2\xa0\n".trim_text(), b"a\xff b");
        assert_eq!(b"  \xff ".trim_text(), b"\xff");
        assert_eq!(b" \n ".trim_text(), b"");
        assert_eq!(
            b" jmp\t.L\xff  x\xc2\xa0y ".text_words(),
            vec![&b"jmp"[..], b".L\xff", b"x", b"y"]
        );
    }
}
