use smallvec::SmallVec;

/// The parts of `text` between the separators outside of brackets and quotes.
pub(super) fn split_top_level(text: &[u8], separator: u8) -> SmallVec<[&[u8]; 16]> {
    let mut result = SmallVec::new();
    let mut depth = 0i32;
    let mut quote = false;
    let mut begin = 0;
    for (i, &ch) in text.iter().enumerate() {
        if ch == b'"' {
            quote = !quote;
            continue;
        }
        if quote {
            continue;
        }
        match ch {
            b'(' | b'[' | b'{' | b'<' => depth += 1,
            b')' | b']' | b'}' | b'>' => depth -= 1,
            _ if ch == separator && depth == 0 => {
                result.push(&text[begin..i]);
                begin = i + 1;
            }
            _ => {}
        }
    }
    result.push(&text[begin..]);
    result
}
