//! Constant expressions of generic MIR, read from the LLVM text a `g.constant` holds.
//!
//! A scalar expression is `ptr getelementptr inbounds (double, ptr @values, i64 2)`,
//! `i64 ptrtoint (ptr @object to i64)`, `i64 add (i64 1, i64 2)`; its operands are constants
//! again, written with their types.
use super::rewrite::builder::Const;
use crate::mir::LlvmType;

/// A constant expression: its result type, opcode and flags, and its operands.
#[derive(Clone, Debug)]
pub struct ConstantExpr {
    pub ty: LlvmType,
    pub opcode: String,
    pub flags: Vec<String>,
    /// The source element type of a `getelementptr`.
    pub source_type: Option<LlvmType>,
    /// The operands with their types, as text; a cast's one operand first.
    pub operands: Vec<(LlvmType, String)>,
}

const OPCODES: [&str; 10] = [
    "getelementptr",
    "inttoptr",
    "ptrtoint",
    "ptrtoaddr",
    "bitcast",
    "addrspacecast",
    "trunc",
    "add",
    "sub",
    "xor",
];

/// Split at the commas outside any brackets.
pub fn split_top_level(text: &str) -> Vec<&str> {
    let (mut parts, mut depth, mut start) = (Vec::new(), 0i32, 0);
    for (i, c) in text.char_indices() {
        match c {
            '(' | '[' | '{' | '<' => depth += 1,
            ')' | ']' | '}' | '>' => depth -= 1,
            ',' if depth == 0 => {
                parts.push(text[start..i].trim());
                start = i + 1;
            }
            _ => {}
        }
    }
    parts.push(text[start..].trim());
    parts
}

/// The type at the start of `text` (`ptr addrspace(1)`, `<4 x i64>`, `i32`) and the rest.
pub fn split_type(text: &str) -> Option<(&str, &str)> {
    let text = text.trim();
    if text.starts_with('<') || text.starts_with('[') || text.starts_with('{') {
        let (mut depth, mut open) = (0, 0);
        for (i, c) in text.char_indices() {
            match c {
                '<' | '[' | '{' => depth += 1,
                '>' | ']' | '}' => {
                    depth -= 1;
                    if depth == 0 {
                        open = i + 1;
                        break;
                    }
                }
                _ => {}
            }
        }
        return (open > 0).then(|| (&text[..open], text[open..].trim()));
    }
    let (word, rest) = text.split_once(' ')?;
    if word == "ptr"
        && let Some(after) = rest.strip_prefix("addrspace(")
    {
        let close = after.find(')')?;
        let end = text.len() - after.len() + close + 1;
        return Some((&text[..end], text[end..].trim()));
    }
    Some((word, rest.trim()))
}

/// The expression written in `text`, a constant with its type, if it is one.
pub fn parse_constant_expr(text: &str) -> Option<ConstantExpr> {
    // The opcode is the first of the words that follows the type.
    let mut found: Option<(usize, &str)> = None;
    for opcode in OPCODES {
        let mut from = 0;
        while let Some(at) = text[from..].find(opcode) {
            let start = from + at;
            let end = start + opcode.len();
            let before_ok = start > 0 && text.as_bytes()[start - 1] == b' ';
            let after_ok = text[end..].starts_with([' ', '(']);
            if before_ok && after_ok {
                if found.is_none_or(|(s, _)| start < s) {
                    found = Some((start, opcode));
                }
                break;
            }
            from = end;
        }
    }
    let (start, opcode) = found?;
    let ty = LlvmType::parse(text[..start].trim())?;
    let rest = &text[start + opcode.len()..];
    // The flags may hold `inrange(start, end)`, whose parenthesis does not open the operands. The
    // range only matters to analyses of the IR; selection ignores it, as Python's does.
    let mut open = None;
    let mut flag_text = String::new();
    let mut index = 0;
    while index < rest.len() {
        if rest[index..].starts_with("inrange(") {
            index += rest[index..].find(')')? + 1;
            continue;
        }
        let character = rest[index..].chars().next()?;
        if character == '(' {
            open = Some(index);
            break;
        }
        flag_text.push(character);
        index += character.len_utf8();
    }
    let open = open?;
    let flags: Vec<String> = flag_text.split_whitespace().map(str::to_string).collect();
    let inner = rest[open + 1..].trim_end().strip_suffix(')')?;
    let mut parts = split_top_level(inner);
    let mut source_type = None;
    let mut operands = Vec::new();
    if opcode == "getelementptr" {
        source_type = Some(LlvmType::parse(parts.remove(0))?);
    }
    if matches!(
        opcode,
        "inttoptr" | "ptrtoint" | "ptrtoaddr" | "bitcast" | "addrspacecast" | "trunc"
    ) {
        let operand = parts.first()?;
        let at = operand.rfind(" to ")?;
        parts = vec![operand[..at].trim()];
    }
    for part in parts {
        let (operand_type, value) = split_type(part)?;
        operands.push((LlvmType::parse(operand_type)?, value.to_string()));
    }
    Some(ConstantExpr {
        ty,
        opcode: opcode.to_string(),
        flags,
        source_type,
        operands,
    })
}

/// An operand's constant: a global, null, undef, poison, an integer, or another expression.
pub fn operand_const(ty: &LlvmType, value: &str) -> Option<Const> {
    Some(match (ty, value) {
        (_, "undef") => Const::Undef(ty.clone()),
        (_, "poison") => Const::Poison(ty.clone()),
        (LlvmType::Pointer { .. }, "null") => Const::Null(ty.clone()),
        (LlvmType::Pointer { .. }, name) if name.starts_with('@') => {
            Const::Global(ty.clone(), name[1..].trim_matches('"').to_string())
        }
        (LlvmType::Integer(1), "true") => Const::Int(ty.clone(), 1.into()),
        (LlvmType::Integer(1), "false") => Const::Int(ty.clone(), 0.into()),
        (LlvmType::Integer(_), number) if number.parse::<num_bigint::BigInt>().is_ok() => {
            Const::Int(ty.clone(), number.parse().ok()?)
        }
        (
            LlvmType::Half
            | LlvmType::BFloat
            | LlvmType::Float
            | LlvmType::Double
            | LlvmType::X86Fp80
            | LlvmType::Fp128
            | LlvmType::PpcFp128,
            text,
        ) => {
            // A floating lane or operand is a floating constant, spelled as `llvm2mir` spells
            // them, whatever LLVM wrote (`0x40091EB851EB851F`, `f0x…`, `1.5e+00`).
            let llvm = ty.to_llvm()?;
            let bits = crate::llvm_text::floating::parse_floating_bits(llvm.get(), text)?;
            match crate::llvm_print::format_value_literal(llvm.get(), bits) {
                Some(spelling) => Const::Float(ty.clone(), spelling),
                None => Const::Text(ty.clone(), text.to_string()),
            }
        }
        (_, text) => Const::Text(ty.clone(), text.to_string()),
    })
}
