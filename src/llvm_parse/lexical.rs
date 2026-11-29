pub(super) fn split_top_level(text: &str, separator: char) -> Vec<&str> {
    let mut result = Vec::new();
    let mut depth = 0i32;
    let mut quote = false;
    let mut begin = 0;
    for (i, ch) in text.char_indices() {
        if ch == '"' {
            quote = !quote;
            continue;
        }
        if quote {
            continue;
        }
        match ch {
            '(' | '[' | '{' | '<' => depth += 1,
            ')' | ']' | '}' | '>' => depth -= 1,
            _ if ch == separator && depth == 0 => {
                result.push(&text[begin..i]);
                begin = i + ch.len_utf8();
            }
            _ => {}
        }
    }
    result.push(&text[begin..]);
    result
}
