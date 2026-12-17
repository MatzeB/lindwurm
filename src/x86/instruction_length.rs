//! Rough byte lengths of emitted x86-64 assembly, for padding decisions (Python
//! `x86/instruction_length.py`).
//!
//! `estimated_length(text)` sums an estimate for each instruction line of AT&T assembly as
//! emission writes it, or returns None where the text holds an alignment directive, whose padding
//! it cannot know. Labels and other directives take no bytes; a branch to a label defined in the
//! text is short.
//!
//! The model is deliberately simple: prefixes from the mnemonic and the registers named, one or
//! two opcode bytes, ModRM, SIB and displacement from the memory operand, and the immediate. It is
//! used where a wrong estimate costs only padding that was not needed or a crossing that is not
//! avoided (line runs in emission), never where encodings must be bounded
//! (`x86/loop_alignment.rs` does that).
//!
//! Python matches registers and memory operands with regular expressions; the functions below
//! spell each one out.

use crate::hash::HashSet;

fn all_digits(text: &str) -> bool {
    !text.is_empty() && text.bytes().all(|b| b.is_ascii_digit())
}

/// `^r(?:[abcd]x|si|di|bp|sp|\d+)$`: 64-bit general purpose registers.
fn gpr64(register: &str) -> bool {
    register.strip_prefix('r').is_some_and(|rest| {
        matches!(rest, "ax" | "bx" | "cx" | "dx" | "si" | "di" | "bp" | "sp") || all_digits(rest)
    })
}

/// `[xy]mm` followed by a number the alternatives of `numbers` accept.
fn vector_register(register: &str, numbers: impl Fn(&str) -> bool) -> bool {
    (register.starts_with("xmm") || register.starts_with("ymm")) && numbers(&register[3..])
}

/// `^(?:r\d+[dwb]?|[sd]il|bpl|spl|[xy]mm(?:[89]|1[0-5]))$`: registers needing REX in any width.
fn rex_any(register: &str) -> bool {
    if let Some(rest) = register.strip_prefix('r') {
        let digits = rest.strip_suffix(['d', 'w', 'b']).unwrap_or(rest);
        if all_digits(digits) {
            return true;
        }
    }
    matches!(register, "sil" | "dil" | "bpl" | "spl")
        || vector_register(register, |n| {
            matches!(n, "8" | "9" | "10" | "11" | "12" | "13" | "14" | "15")
        })
}

/// `^(?:[abcd]x|si|di|bp|sp|r\d+w)$`: 16-bit general purpose registers.
fn gpr16(register: &str) -> bool {
    matches!(
        register,
        "ax" | "bx" | "cx" | "dx" | "si" | "di" | "bp" | "sp"
    ) || register
        .strip_prefix('r')
        .and_then(|rest| rest.strip_suffix('w'))
        .is_some_and(all_digits)
}

/// `^(?:zmm\d+|k[0-7]|[xy]mm(?:1[6-9]|2\d|3[01]))$`: registers only EVEX encodes.
fn evex_register(register: &str) -> bool {
    register.strip_prefix("zmm").is_some_and(all_digits)
        || matches!(
            register,
            "k0" | "k1" | "k2" | "k3" | "k4" | "k5" | "k6" | "k7"
        )
        || vector_register(register, |n| {
            n.len() == 2
                && match n.as_bytes() {
                    [b'1', d] => (b'6'..=b'9').contains(d),
                    [b'2', d] => d.is_ascii_digit(),
                    [b'3', d] => matches!(d, b'0' | b'1'),
                    _ => false,
                }
        })
}

fn word_byte(b: u8) -> bool {
    b.is_ascii_alphanumeric() || b == b'_'
}

/// `re.findall(r"%(\w+)", text)`.
fn registers_in(text: &str) -> Vec<&str> {
    let bytes = text.as_bytes();
    let mut found = Vec::new();
    let mut i = 0;
    while i < bytes.len() {
        if bytes[i] == b'%' {
            let start = i + 1;
            let mut end = start;
            while end < bytes.len() && word_byte(bytes[end]) {
                end += 1;
            }
            if end > start {
                found.push(&text[start..end]);
                i = end;
                continue;
            }
        }
        i += 1;
    }
    found
}

/// `%\w+` at `at`: its end.
fn register_at(bytes: &[u8], at: usize) -> Option<usize> {
    if bytes.get(at) != Some(&b'%') {
        return None;
    }
    let mut end = at + 1;
    while end < bytes.len() && word_byte(bytes[end]) {
        end += 1;
    }
    (end > at + 1).then_some(end)
}

/// `,\s*` at `at`: its end.
fn comma_at(bytes: &[u8], at: usize) -> Option<usize> {
    if bytes.get(at) != Some(&b',') {
        return None;
    }
    let mut end = at + 1;
    while end < bytes.len() && bytes[end].is_ascii_whitespace() {
        end += 1;
    }
    Some(end)
}

/// The groups of `_MEMORY.search(operand)`, Python's
/// `([^,(\s]*)\((%\w+)?(?:,\s*(%\w+))?(?:,\s*\d)?\)`: the displacement, base and index.
fn memory_match(operand: &str) -> Option<(&str, Option<&str>, Option<&str>)> {
    let bytes = operand.as_bytes();
    for open in (0..bytes.len()).filter(|&i| bytes[i] == b'(') {
        // The parenthesized part, with the backtracking the expression allows.
        let mut at = open + 1;
        let base = register_at(bytes, at).map(|end| {
            let base = &operand[at..end];
            at = end;
            base
        });
        let scale_close = |from: usize| -> Option<usize> {
            let mut at = from;
            if let Some(after) = comma_at(bytes, at)
                && bytes.get(after).is_some_and(u8::is_ascii_digit)
            {
                at = after + 1;
            }
            (bytes.get(at) == Some(&b')')).then_some(at)
        };
        let mut index = None;
        let mut closed = None;
        if let Some(after) = comma_at(bytes, at)
            && let Some(end) = register_at(bytes, after)
            && scale_close(end).is_some()
        {
            index = Some(&operand[after..end]);
            closed = scale_close(end);
        }
        if closed.is_none() {
            index = None;
            closed = scale_close(at);
        }
        if closed.is_none() {
            continue;
        }
        let mut start = open;
        while start > 0 {
            let b = bytes[start - 1];
            if b == b',' || b == b'(' || b.is_ascii_whitespace() {
                break;
            }
            start -= 1;
        }
        return Some((&operand[start..open], base, index));
    }
    None
}

/// Python's `int(text, 0)`: decimal without leading zeros, or `0x`, `0o` and `0b` with a sign,
/// underscores between digits, and surrounding whitespace; None for anything else. A value
/// beyond i128 saturates, which no rule below tells apart.
fn python_int(text: &str) -> Option<i128> {
    let text = text.trim();
    let (negative, digits) = match text.as_bytes().first() {
        Some(b'-') => (true, &text[1..]),
        Some(b'+') => (false, &text[1..]),
        _ => (false, text),
    };
    let lower = digits.to_ascii_lowercase();
    let (radix, body, prefixed) = if let Some(rest) = lower.strip_prefix("0x") {
        (16, rest.to_string(), true)
    } else if let Some(rest) = lower.strip_prefix("0o") {
        (8, rest.to_string(), true)
    } else if let Some(rest) = lower.strip_prefix("0b") {
        (2, rest.to_string(), true)
    } else {
        (10, lower.clone(), false)
    };
    // Underscores go between digits, or right after a base prefix.
    let body = if prefixed {
        body.strip_prefix('_').unwrap_or(&body).to_string()
    } else {
        body
    };
    if body.is_empty() || body.starts_with('_') || body.ends_with('_') || body.contains("__") {
        return None;
    }
    let clean: String = body.chars().filter(|&c| c != '_').collect();
    if !clean.chars().all(|c| c.is_digit(radix)) {
        return None;
    }
    if radix == 10 && clean.len() > 1 && clean.starts_with('0') && clean.chars().any(|c| c != '0') {
        return None;
    }
    let mut value: i128 = 0;
    for c in clean.chars() {
        let digit = i128::from(c.to_digit(radix).expect("a digit"));
        value = value
            .checked_mul(i128::from(radix))
            .and_then(|v| v.checked_add(digit))
            .unwrap_or(i128::MAX);
    }
    Some(if negative { -value } else { value })
}

/// Split operands at commas outside parentheses.
fn operands_of(text: &str) -> Vec<String> {
    let mut operands = Vec::new();
    let mut depth = 0i32;
    let mut current = String::new();
    for character in text.chars() {
        if character == '(' {
            depth += 1;
        } else if character == ')' {
            depth -= 1;
        } else if character == ',' && depth == 0 {
            operands.push(current.trim().to_string());
            current.clear();
            continue;
        }
        current.push(character);
    }
    if !current.trim().is_empty() {
        operands.push(current.trim().to_string());
    }
    operands
}

/// SIB and displacement bytes of a memory operand.
fn memory_length(operand: &str) -> usize {
    let Some((displacement, base, index)) = memory_match(operand) else {
        return 5; // An absolute address: SIB and disp32.
    };
    if base == Some("%rip") {
        return 4;
    }
    let length = usize::from(index.is_some() || matches!(base, None | Some("%rsp" | "%r12")));
    let Some(base) = base else {
        return length + 4;
    };
    if displacement.is_empty() {
        return length + usize::from(matches!(base, "%rbp" | "%r13"));
    }
    match python_int(displacement) {
        None => length + 4,
        Some(value) => length + if (-128..=127).contains(&value) { 1 } else { 4 },
    }
}

fn immediate_length(mnemonic: &str, operand: &str, vector: bool) -> usize {
    if mnemonic.starts_with("movabs") {
        return 8;
    }
    if vector
        || ["sh", "sa", "ro", "rc", "bt", "enter"]
            .iter()
            .any(|p| mnemonic.starts_with(p))
    {
        return 1;
    }
    if mnemonic.ends_with('b') {
        return 1;
    }
    // Symbols occupy the entire immediate field.
    let Some(mut value) = python_int(&operand[1..]) else {
        return if mnemonic.ends_with('w') { 2 } else { 4 };
    };
    if (1i128 << 31..1i128 << 32).contains(&value) {
        value -= 1i128 << 32;
    }
    if mnemonic.starts_with("mov") || mnemonic.starts_with("test") {
        return if mnemonic.ends_with('w') { 2 } else { 4 };
    }
    if (-128..=127).contains(&value) { 1 } else { 4 }
}

/// Mnemonic prefixes whose opcodes take the 0x0F escape.
const ESCAPED: [&str; 14] = [
    "movz", "movsb", "movsw", "cmov", "set", "bs", "bt", "xadd", "cmpxchg", "shld", "shrd", "nopw",
    "nopl", "ud2",
];
/// Mnemonics with an F3 prefix and the 0x0F escape.
const F3_ESCAPED: [&str; 3] = ["tzcnt", "lzcnt", "popcnt"];
/// General purpose instructions with a VEX prefix (BMI1, BMI2).
const VEX_SCALAR: [&str; 13] = [
    "andn", "bextr", "blsi", "blsmsk", "blsr", "bzhi", "mulx", "pdep", "pext", "rorx", "sarx",
    "shlx", "shrx",
];

fn starts_with_any(text: &str, prefixes: &[&str]) -> bool {
    prefixes.iter().any(|p| text.starts_with(p))
}

/// Python's `text.split(None, 1)`: the first field and the rest, without leading whitespace.
fn split_first(text: &str) -> (&str, &str) {
    let text = text.trim_start();
    match text.find(|c: char| c.is_whitespace()) {
        Some(at) => (&text[..at], text[at..].trim_start()),
        None => (text, ""),
    }
}

/// The estimated bytes of one instruction line, `labels` those a branch reaches with a short
/// displacement.
pub fn instruction_length(line: &str, labels: &HashSet<String>) -> usize {
    let (mut mnemonic, mut rest) = split_first(line);
    let mut length = 0;
    while matches!(mnemonic, "lock" | "rep" | "repe" | "repne" | "notrack") && !rest.is_empty() {
        length += 1;
        (mnemonic, rest) = split_first(rest);
    }
    let operands = operands_of(rest);
    if mnemonic.starts_with('j') && operands.len() == 1 && !rest.contains('*') {
        let mut target = operands[0].as_str();
        if let Some(head) = target.strip_suffix(['f', 'b'])
            && all_digits(head)
        {
            target = head; // A local numeric label, `1f` or `1b`.
        }
        let short = labels.contains(target);
        if mnemonic == "jmp" {
            return length + if short { 2 } else { 5 };
        }
        return length + if short { 2 } else { 6 };
    }
    if mnemonic.starts_with("call") && !rest.contains('*') {
        return length + 5;
    }
    if starts_with_any(mnemonic, &["ret", "leave", "int3", "cltq", "cqto", "cltd"]) {
        return length
            + if starts_with_any(mnemonic, &["cltq", "cqto"]) {
                2
            } else {
                1
            };
    }
    if starts_with_any(mnemonic, &["push", "pop"]) && rest.starts_with('%') {
        return length + if rex_any(rest[1..].trim()) { 2 } else { 1 };
    }
    let mut registers: Vec<String> = Vec::new();
    let mut memory: Option<String> = None;
    let mut immediate: Option<String> = None;
    for operand in &operands {
        let mut operand = operand.strip_prefix('*').unwrap_or(operand).to_string();
        let bytes = operand.as_bytes();
        if bytes.len() >= 4
            && bytes[0] == b'%'
            && matches!(bytes[1], b'c'..=b'g' | b's')
            && bytes[2] == b's'
            && bytes[3] == b':'
        {
            length += 1; // The segment override.
            operand = operand[4..].to_string();
            if !operand.contains('(') {
                memory = Some(if operand.is_empty() {
                    "0".to_string()
                } else {
                    operand
                });
                continue;
            }
        }
        if operand.contains('(') || (!operand.starts_with(['%', '$']) && !operand.is_empty()) {
            memory = Some(operand);
        } else if operand.starts_with('$') {
            immediate = Some(operand);
        } else {
            registers.extend(registers_in(&operand).into_iter().map(str::to_string));
        }
    }
    let in_memory: Vec<&str> = memory.as_deref().map(registers_in).unwrap_or_default();
    let vector = mnemonic.starts_with('v') || starts_with_any(mnemonic, &VEX_SCALAR);
    if vector {
        let evex = registers
            .iter()
            .map(String::as_str)
            .chain(in_memory.iter().copied())
            .any(evex_register);
        length += if evex { 4 } else { 3 };
    } else {
        if registers.iter().any(|r| gpr16(r))
            || (mnemonic.ends_with('w') && registers.is_empty() && memory.is_some())
        {
            length += 1;
        }
        // Indirect calls and jumps take 64-bit registers without REX.W.
        let indirect = starts_with_any(mnemonic, &["call", "jmp"]);
        let wide: &[String] = if indirect { &[] } else { &registers };
        if wide.iter().any(|r| gpr64(r))
            || registers.iter().any(|r| rex_any(r))
            || in_memory.iter().any(|r| rex_any(r))
            || (mnemonic.ends_with('q') && registers.is_empty() && !indirect)
        {
            length += 1;
        }
        if starts_with_any(mnemonic, &F3_ESCAPED) {
            length += 2;
        } else if starts_with_any(mnemonic, &ESCAPED)
            || (mnemonic.starts_with("imul") && operands.len() == 2)
        {
            length += 1;
        } else if registers.iter().any(|r| r.starts_with("xmm")) {
            length += 2; // A mandatory prefix and the escape of legacy SSE.
        }
    }
    length += 1; // The opcode.
    // MOV of an immediate into a 32-bit register encodes it in the opcode.
    let short_move = matches!(mnemonic, "movl" | "movw" | "movb" | "movabsq")
        && immediate.is_some()
        && memory.is_none();
    if !short_move && (!registers.is_empty() || memory.is_some()) {
        length += 1;
    }
    if let Some(memory) = &memory {
        length += memory_length(memory);
    }
    if let Some(immediate) = &immediate {
        length += immediate_length(mnemonic, immediate, vector);
    }
    length
}

/// The estimated bytes of the instructions in `text`, None where it holds an alignment directive.
pub fn estimated_length(text: &str) -> Option<usize> {
    let lines: Vec<&str> = text.lines().map(str::trim).collect();
    let labels: HashSet<String> = lines
        .iter()
        .filter_map(|line| line.strip_suffix(':'))
        .map(str::to_string)
        .collect();
    let mut total = 0;
    for line in lines {
        if line.is_empty() || line.ends_with(':') || line.starts_with('#') {
            continue;
        }
        if line.starts_with('.') {
            if starts_with_any(line, &[".p2align", ".balign", ".align"]) {
                return None;
            }
            continue;
        }
        total += instruction_length(line, &labels);
    }
    Some(total)
}

#[cfg(test)]
mod tests {
    use super::*;

    /// Lengths from GNU as listings (Python `test/unit/test_instruction_length.py`).
    const ENCODED: [(&str, usize); 22] = [
        ("movq\t0x18(%rcx,%rsi,8), %r8", 5),
        ("movl\t(%r8), %r9d", 3),
        ("testl\t%r9d, %r9d", 3),
        ("orq\t$1, %r8", 4),
        ("movq\t%r8, (%rdi)", 3),
        ("decq\t%rsi", 3),
        ("addq\t$8, %rdi", 4),
        ("movl\t$55, %edi", 5),
        ("cmpl\t$4294967295, %eax", 3),
        ("callq\t*%rax", 2),
        ("callq\t*320(%rbx)", 6),
        ("movq\t%fs:x@TPOFF, %rax", 9),
        ("movq\tx(%rip), %rax", 7),
        ("movzbl\t(%rsp), %eax", 4),
        ("imull\t$16777619, %ecx, %ecx", 6),
        ("shrxq\t%rax, %rbx, %rcx", 5),
        ("pushq\t%r15", 2),
        ("popq\t%rbx", 1),
        ("retq", 1),
        ("movabsq\t$81985529216486895, %rax", 10),
        ("leaq\t(%rbp), %rax", 4),
        ("lock\tcmpxchgq\t%rcx, (%rdi)", 5),
    ];

    #[test]
    fn symbols_fill_the_immediate_field() {
        for (mnemonic, bytes) in [
            ("addb", 1),
            ("shlq", 1),
            ("addw", 2),
            ("addq", 4),
            ("movabsq", 8),
        ] {
            assert_eq!(immediate_length(mnemonic, "$symbol", false), bytes);
        }
    }

    #[test]
    fn lengths_match_the_assembler() {
        for (line, length) in ENCODED {
            assert_eq!(
                instruction_length(line, &HashSet::default()),
                length,
                "{line}"
            );
        }
    }

    #[test]
    fn vex_is_estimated_with_three_bytes() {
        assert_eq!(
            instruction_length("vaddsd\t%xmm1, %xmm2, %xmm3", &HashSet::default()),
            5
        );
    }

    #[test]
    fn branches_within_the_text_are_short() {
        let text = ".LBB0_1:\n\tdecq\t%rsi\n\tjne\t.LBB0_1\n\tjmp\t.LBB0_9\n";
        assert_eq!(estimated_length(text), Some(3 + 2 + 5));
        assert_eq!(estimated_length("1:\n\tjp\t1f\n\tjne\t1b\n"), Some(4));
    }

    #[test]
    fn alignment_inside_is_unknown() {
        assert_eq!(estimated_length("\tnop\n\t.p2align\t4\n\tnop\n"), None);
    }

    #[test]
    fn python_int_follows_base_zero() {
        assert_eq!(python_int("0x18"), Some(24));
        assert_eq!(python_int("-8"), Some(-8));
        assert_eq!(python_int("010"), None);
        assert_eq!(python_int("00"), Some(0));
        assert_eq!(python_int("x"), None);
    }
}
