//! Temporary lexical scanning shared by LLVM readers; no IR model dependency.
/// `input` with the `/* ... */` comments outside quoted strings and `;` comments replaced by
/// spaces (newlines kept, so line numbers hold): LLVM prints them in calls such as
/// `is.fpclass(float %x, /* (nan) */ i32 3)`, and Python's scanner skips them.
pub(super) fn blank_block_comments(input: &str) -> std::borrow::Cow<'_, str> {
    if !input.contains("/*") {
        return std::borrow::Cow::Borrowed(input);
    }
    let mut output = String::with_capacity(input.len());
    let mut quote = false;
    let mut line_comment = false;
    let mut block_comment = false;
    let mut chars = input.chars().peekable();
    while let Some(c) = chars.next() {
        if block_comment {
            if c == '*' && chars.peek() == Some(&'/') {
                chars.next();
                output.push_str("  ");
                block_comment = false;
            } else {
                output.push(if c == '\n' { '\n' } else { ' ' });
            }
            continue;
        }
        match c {
            '\n' => line_comment = false,
            '"' if !line_comment => quote = !quote,
            ';' if !quote => line_comment = true,
            '/' if !quote && !line_comment && chars.peek() == Some(&'*') => {
                chars.next();
                output.push_str("  ");
                block_comment = true;
                continue;
            }
            _ => {}
        }
        output.push(c);
    }
    std::borrow::Cow::Owned(output)
}

/// Remove an LLVM `;` comment outside quoted strings.
pub(super) fn strip_comment(line: &str) -> &str {
    let bytes = line.as_bytes();
    let mut quote = false;
    let mut i = 0;
    while i < bytes.len() {
        match bytes[i] {
            b'"' => quote = !quote,
            b';' if !quote => return &line[..i],
            _ => {}
        }
        i += 1;
    }
    line
}

pub(super) fn delimiter_depth(text: &str) -> i32 {
    let mut depth = 0;
    let mut quote = false;
    let bytes = text.as_bytes();
    let mut i = 0;
    while i < bytes.len() {
        match bytes[i] {
            b'"' => quote = !quote,
            b'(' | b'[' | b'{' | b'<' if !quote => depth += 1,
            b')' | b']' | b'}' | b'>' if !quote => depth -= 1,
            _ => {}
        }
        i += 1;
    }
    depth
}

pub(super) fn quote_open(text: &str) -> bool {
    let mut open = false;
    for byte in text.bytes() {
        if byte == b'"' {
            open = !open;
        }
    }
    open
}

pub(super) fn header_has_body_start(header: &str) -> bool {
    header.trim_end().ends_with('{') && delimiter_depth(header) == 1
}

pub(super) fn split_inline_function(header: &str) -> Option<(&str, &str)> {
    let at = find_sigil(header, b'@', 0)?;
    let (_, end) = sigil_name(header, at)?;
    let open_paren = end + header[end..].find('(')?;
    let close_paren = closing_delimiter(header, open_paren, b'(', b')')?;
    let open = close_paren + 1 + header[close_paren + 1..].find('{')?;
    let close = header.rfind('}')?;
    if close <= open || !header[close + 1..].trim().is_empty() {
        return None;
    }
    Some((&header[..open + 1], header[open + 1..close].trim()))
}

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

pub(super) fn closing_delimiter(text: &str, start: usize, open: u8, close: u8) -> Option<usize> {
    let mut depth = 0;
    let mut quote = false;
    for (i, b) in text.bytes().enumerate().skip(start) {
        if b == b'"' {
            quote = !quote;
        }
        if quote {
            continue;
        }
        if b == open {
            depth += 1;
        }
        if b == close {
            depth -= 1;
            if depth == 0 {
                return Some(i);
            }
        }
    }
    None
}

fn find_next_sigil(text: &str, from: usize) -> Option<usize> {
    let bytes = text.as_bytes();
    let mut quote = false;
    let mut i = 0;
    while i < bytes.len() {
        match bytes[i] {
            b'"' => quote = !quote,
            b'%' | b'@' if !quote && i >= from => return Some(i),
            _ => {}
        }
        i += 1;
    }
    None
}
fn find_sigil(text: &str, sigil: u8, from: usize) -> Option<usize> {
    let mut offset = from;
    while let Some(at) = find_next_sigil(text, offset) {
        if text.as_bytes()[at] == sigil {
            return Some(at);
        }
        offset = at + 1;
    }
    None
}
fn sigil_name(text: &str, start: usize) -> Option<(String, usize)> {
    let bytes = text.as_bytes();
    if !matches!(bytes.get(start), Some(b'%' | b'@')) {
        return None;
    }
    let mut i = start + 1;
    if bytes.get(i) == Some(&b'"') {
        i += 1;
        let begin = i;
        while i < bytes.len() {
            if bytes[i] == b'"' {
                return Some((text[begin..i].to_string(), i + 1));
            }
            i += 1;
        }
        return None;
    }
    while i < bytes.len()
        && (bytes[i].is_ascii_alphanumeric() || matches!(bytes[i], b'_' | b'.' | b'$' | b'-'))
    {
        i += 1;
    }
    (i > start + 1).then(|| (text[start + 1..i].to_string(), i))
}
