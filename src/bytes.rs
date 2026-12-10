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
}
