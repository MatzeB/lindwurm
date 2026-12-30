//! LLVM inline assembly constraints, for `INLINEASM` (Python `x86/inline_asm.py`).
//!
//! Only the forms this backend handles are read: registers, fixed registers, memory, immediates
//! (`i`, a constant or a symbol with an addend), effective addresses (`p`, `ip`), SSE registers,
//! flag outputs (`{@ccz}`), ties of inputs to outputs, clobbers and the labels of `callbr` (`!i`).

use super::operands::{AsmOperand, AsmOperandKind, AsmOperands, CondCode, PropValue};
use super::registers::{
    CLS_GR64, CLS_GR64_ABCD, CLS_GR64_NOREX, R_DF, R_EFLAGS, R_FPSW, Register, RegisterClass,
    RegisterUnits, SubRegIndex, sub_8bit, sub_8bit_hi, sub_16bit, sub_32bit,
};
use crate::ir::OperationId;
use crate::mir::{Context, OperationProperties, Type};

/// One comma-separated entry of LLVM's constraint string.
#[derive(Clone, Debug, Default)]
pub struct Constraint {
    pub memory_alternative: bool,
    pub output: bool,
    pub indirect: bool,
    pub early_clobber: bool,
    /// A digit: the output this input shares a register with.
    pub tied: Option<usize>,
    /// `{ax}`, or a letter naming one register such as `a`.
    pub register: Option<Register>,
    pub codes: String,
    /// `^Ws`: a symbol with a constant addend, or a block label.
    pub symbolic: bool,
    /// The condition of a flag output, `{@ccz}`.
    pub condition: Option<CondCode>,
    /// `!i`: an indirect destination of `callbr`, which takes no argument.
    pub label: bool,
}

#[derive(Clone, Debug, Default)]
pub struct Constraints {
    pub memory_clobber: bool,
    pub operands: Vec<Constraint>,
    pub clobbers: RegisterUnits,
}

const LETTER_REGISTERS: [(&str, &str); 6] = [
    ("a", "rax"),
    ("b", "rbx"),
    ("c", "rcx"),
    ("d", "rdx"),
    ("S", "rsi"),
    ("D", "rdi"),
];
/// The suffix spellings accepted by LLVM's X86 `parseConstraintCode()`.
const FLAG_CONDITIONS: [(&str, CondCode); 28] = [
    ("a", CondCode::ABOVE),
    ("ae", CondCode::ABOVE_EQUAL),
    ("b", CondCode::BELOW),
    ("be", CondCode::BELOW_EQUAL),
    ("c", CondCode::BELOW),
    ("e", CondCode::EQUAL),
    ("z", CondCode::EQUAL),
    ("g", CondCode::GREATER),
    ("ge", CondCode::GREATER_EQUAL),
    ("l", CondCode::LESS),
    ("le", CondCode::LESS_EQUAL),
    ("na", CondCode::BELOW_EQUAL),
    ("nae", CondCode::BELOW),
    ("nb", CondCode::ABOVE_EQUAL),
    ("nbe", CondCode::ABOVE),
    ("nc", CondCode::ABOVE_EQUAL),
    ("ne", CondCode::NOT_EQUAL),
    ("nz", CondCode::NOT_EQUAL),
    ("ng", CondCode::LESS_EQUAL),
    ("nge", CondCode::LESS),
    ("nl", CondCode::GREATER_EQUAL),
    ("nle", CondCode::GREATER),
    ("no", CondCode::NOT_OVERFLOW),
    ("np", CondCode::NOT_PARITY),
    ("ns", CondCode::NOT_SIGN),
    ("o", CondCode::OVERFLOW),
    ("p", CondCode::PARITY),
    ("s", CondCode::SIGN),
];

/// Constraint letters this backend satisfies: a general-purpose register, memory, an immediate,
/// an SSE register.
const REGISTER_CODES: &str = "rqQRlg";
const MEMORY_CODES: &str = "moVg";
const IMMEDIATE_CODES: &str = "inegIJKLMNOZ";
const VECTOR_CODES: &str = "xvY";

/// The register a constraint's `{name}` names, as LLVM spells it.
pub fn register_named(name: &str) -> Result<Register, String> {
    static NAMES: std::sync::OnceLock<crate::hash::HashMap<String, Register>> =
        std::sync::OnceLock::new();
    let names = NAMES.get_or_init(|| {
        let mut map = crate::hash::HashMap::default();
        for index in 0..super::gen_tables::registers::REGISTERS.len() {
            let register = Register(index as u16);
            let asm = register.info().asm_name;
            if !asm.is_empty() {
                map.insert(asm.to_lowercase(), register);
            }
        }
        map
    });
    names
        .get(&name.to_lowercase())
        .copied()
        .ok_or_else(|| format!("inline asm register {{{name}}}"))
}

fn clobber(name: &str) -> Result<RegisterUnits, String> {
    let lowered = name.to_lowercase();
    Ok(match lowered.as_str() {
        // The operation orders against every memory access by its state.
        "memory" => RegisterUnits::EMPTY,
        "cc" | "flags" | "eflags" => R_EFLAGS.units(),
        "dirflag" => R_DF.units(),
        "fpsr" => R_FPSW.units(),
        other => register_named(other)?.units(),
    })
}

fn split_prefix(entry: &str) -> (&str, &str) {
    let rest = entry.trim_start_matches(['=', '+', '&', '*', '%']);
    entry.split_at(entry.len() - rest.len())
}

/// Only inline assembly diagnostics rule out a column. A malformed call or
/// a representation error must still stop selection.
pub(crate) enum ColumnError {
    Reject(String),
    Fatal(&'static str),
}

impl From<String> for ColumnError {
    fn from(reason: String) -> Self {
        Self::Reject(reason)
    }
}

impl From<ColumnError> for String {
    fn from(error: ColumnError) -> String {
        match error {
            ColumnError::Reject(reason) => reason,
            ColumnError::Fatal(reason) => reason.into(),
        }
    }
}

type Score<'a> = dyn FnMut(&mut Constraints) -> Result<usize, ColumnError> + 'a;

/// Pick a single column before building operands. A naked body has no
/// selector and takes the first column with only immediate inputs.
pub(crate) fn parse_constraints(
    text: &str,
    mut score: Option<&mut Score<'_>>,
) -> Result<Constraints, String> {
    if text.is_empty() {
        return Ok(Constraints::default());
    }
    if !text.contains('|') {
        return parse_column(text.split(','));
    }
    let count = text
        .split(',')
        .find(|s| s.contains('|'))
        .unwrap()
        .split('|')
        .count();
    // Only the empty constraint string has no operands. An empty
    // alternative is still an entry, even in a single-operand column.
    let mut columns = vec![Vec::new(); count];
    for entry in text.split(',') {
        let (prefix, rest) = split_prefix(entry);
        let shared = rest.starts_with(['~', '!'])
            || (!rest.is_empty() && rest.bytes().all(|b| b.is_ascii_digit()));
        let mut codes = rest.split('|');
        if !shared {
            let n = codes.clone().count();
            if n != count {
                return Err(format!(
                    "inline asm constraint '{entry}' has {n} alternatives, expected {count} in '{text}'"
                ));
            }
        }
        for column in &mut columns {
            let code = if shared { rest } else { codes.next().unwrap() };
            column.push(format!("{prefix}{code}"));
        }
    }

    let mut best = None;
    let mut errors = Vec::new();
    for column in &columns {
        let trial = parse_column(column.iter().map(String::as_str))
            .map_err(ColumnError::Reject)
            .and_then(|mut candidate| {
                let cost = if let Some(score) = &mut score {
                    score(&mut candidate)?
                } else if candidate.operands.iter().all(Constraint::allows_immediate) {
                    0
                } else {
                    return Err(ColumnError::Reject(
                        "naked inline asm requires immediate inputs".into(),
                    ));
                };
                Ok((cost, candidate))
            });
        match trial {
            Ok((_, candidate)) if score.is_none() => return Ok(candidate),
            Ok((cost, candidate)) => {
                if best.as_ref().is_none_or(|(old, _, _)| cost < *old) {
                    best = Some((cost, candidate, column));
                }
            }
            Err(ColumnError::Reject(reason)) => {
                if !errors.contains(&reason) {
                    errors.push(reason);
                }
            }
            Err(ColumnError::Fatal(reason)) => return Err(reason.into()),
        }
    }
    let (_, mut chosen, winner) = best.ok_or_else(|| {
        format!(
            "inline asm constraint '{text}' has no usable alternative: {}",
            errors.join("; ")
        )
    })?;
    // A spill can change one binding only if every other row stays legal.
    // Two independent changes might not have a column together.
    for column in &columns {
        let mut changes = column
            .iter()
            .zip(winner)
            .enumerate()
            .filter(|(_, (a, b))| a != b);
        if let Some((i, (code, _))) = changes.next()
            && changes.next().is_none()
            && code.trim_start_matches('%') == "m"
        {
            let operand = column
                .iter()
                .take(i)
                .filter(|row| !row.starts_with('~'))
                .count();
            chosen.operands[operand].memory_alternative = true;
            break;
        }
    }
    Ok(chosen)
}

fn parse_column<'a>(entries: impl Iterator<Item = &'a str>) -> Result<Constraints, String> {
    let mut result = Constraints::default();
    for entry in entries {
        if entry.starts_with('~') {
            if !(entry.starts_with("~{") && entry.ends_with('}')) {
                return Err(format!("inline asm clobber {entry}"));
            }
            result.memory_clobber |= entry[2..entry.len() - 1].eq_ignore_ascii_case("memory");
            result.clobbers = result.clobbers.union(&clobber(&entry[2..entry.len() - 1])?);
            continue;
        }
        let (prefix, rest) = split_prefix(entry);
        let mut constraint = Constraint {
            output: prefix.contains(['=', '+']),
            early_clobber: prefix.contains('&'),
            indirect: prefix.contains('*'),
            ..Constraint::default()
        };
        if rest == "!i" && !(constraint.output || constraint.indirect || constraint.early_clobber) {
            constraint.label = true;
            result.operands.push(constraint);
            continue;
        }
        if rest == "^Ws" && !(constraint.output || constraint.indirect || constraint.early_clobber)
        {
            constraint.symbolic = true;
            result.operands.push(constraint);
            continue;
        }
        if rest == "^Yk" {
            constraint.codes = rest.into();
            result.operands.push(constraint);
            continue;
        }
        if rest.contains('|') || rest.starts_with(['^', '!']) {
            return Err(format!("inline asm constraint {entry}"));
        }
        if rest.starts_with("{@cc") && rest.ends_with('}') {
            let condition = FLAG_CONDITIONS
                .iter()
                .find(|(name, _)| *name == &rest[4..rest.len() - 1])
                .map(|&(_, condition)| condition);
            if condition.is_none()
                || !constraint.output
                || constraint.indirect
                || constraint.early_clobber
            {
                return Err(format!("inline asm flag output constraint {entry}"));
            }
            constraint.condition = condition;
            result.clobbers = result.clobbers.union(&R_EFLAGS.units());
        } else if rest.starts_with('{') && rest.ends_with('}') {
            constraint.register = Some(register_named(&rest[1..rest.len() - 1])?);
        } else if !rest.is_empty() && rest.bytes().all(|b| b.is_ascii_digit()) {
            constraint.tied = Some(
                rest.parse()
                    .map_err(|_| format!("inline asm constraint {entry}"))?,
            );
        } else if let Some((_, register)) = LETTER_REGISTERS
            .iter()
            .find(|(letter, _)| rest.len() == 1 && *letter == rest)
        {
            constraint.register = Some(register_named(register)?);
        } else if matches!(rest, "p" | "ip" | "pi") {
            if constraint.output || constraint.indirect {
                return Err(format!("inline asm address constraint {entry}"));
            }
            constraint.codes = rest.to_string();
        } else if !rest.is_empty()
            && rest.chars().all(|c| {
                REGISTER_CODES.contains(c)
                    || MEMORY_CODES.contains(c)
                    || IMMEDIATE_CODES.contains(c)
                    || VECTOR_CODES.contains(c)
            })
        {
            constraint.codes = rest.to_string();
        } else {
            return Err(format!("inline asm constraint {entry}"));
        }
        result.operands.push(constraint);
    }
    Ok(result)
}

impl Constraint {
    pub fn allows_register(&self) -> bool {
        self.codes.chars().any(|c| REGISTER_CODES.contains(c))
    }
    pub fn allows_vector(&self) -> bool {
        self.codes.chars().any(|c| VECTOR_CODES.contains(c))
    }
    pub fn allows_memory(&self) -> bool {
        self.codes.chars().any(|c| MEMORY_CODES.contains(c))
    }
    pub fn allows_immediate(&self) -> bool {
        self.codes.chars().any(|c| IMMEDIATE_CODES.contains(c))
    }
}

/// The part of a general-purpose register a value of `bits` is in; none for all of it.
pub fn gpr_subregister(bits: u32) -> Option<SubRegIndex> {
    match bits {
        8 => Some(sub_8bit),
        16 => Some(sub_16bit),
        32 => Some(sub_32bit),
        _ => None,
    }
}

/// The width of a part of a general-purpose register.
pub fn gpr_part_bits(part: Option<SubRegIndex>) -> u32 {
    match part {
        Some(sub_8bit | sub_8bit_hi) => 8,
        Some(sub_16bit) => 16,
        Some(sub_32bit) => 32,
        _ => 64,
    }
}

pub(crate) const GPR_CLASSES: [RegisterClass; 3] = [CLS_GR64, CLS_GR64_NOREX, CLS_GR64_ABCD];

/// The first of r, q, l, Q and R decides. A lone g takes any general register.
/// At eight bits R needs a low byte without REX.
pub(crate) fn gpr_class(codes: &str, bits: u32) -> RegisterClass {
    for code in codes.bytes() {
        match code {
            b'r' | b'q' | b'l' => return CLS_GR64,
            b'R' if bits != 8 => return CLS_GR64_NOREX,
            b'Q' | b'R' => return CLS_GR64_ABCD,
            _ => {}
        }
    }
    CLS_GR64
}

/// Whether a register constraint is a general-purpose register or their class.
fn uses_gpr(constraint: &Type) -> bool {
    match constraint {
        Type::Register(fixed) => CLS_GR64.contains(fixed.register),
        Type::Class(class) => GPR_CLASSES.contains(&class.class),
        _ => false,
    }
}

/// The part of the register a register constraint names.
pub fn constraint_part(constraint: &Type) -> Option<SubRegIndex> {
    match constraint {
        Type::Register(fixed) => fixed.subregister,
        Type::Class(class) => class.subregister,
        _ => None,
    }
}

/// Plain references only, across both variants of a template. A doubled
/// dollar sign starts no reference, even if a brace follows it.
pub(crate) fn permits_memory(mut template: &[u8], number: usize) -> bool {
    while let Some(start) = template.iter().position(|&c| c == b'$') {
        template = &template[start + 1..];
        if let Some(rest) = template.strip_prefix(b"$") {
            template = rest;
        } else if let Some(rest) = template.strip_prefix(b"{") {
            let digits = rest.iter().take_while(|c| c.is_ascii_digit()).count();
            if let Some(modifier) = rest[digits..].strip_prefix(b":") {
                let letters = modifier
                    .iter()
                    .take_while(|c| c.is_ascii_alphabetic())
                    .count();
                if letters != 0
                    && modifier.get(letters) == Some(&b'}')
                    && std::str::from_utf8(&rest[..digits]).unwrap().parse() == Ok(number)
                {
                    return false;
                }
            }
        }
    }
    true
}

impl AsmOperand {
    /// The register constraint of the result or operand the entry names.
    fn constraint<'a>(
        &self,
        results: &[&'a Type],
        operands: &'a crate::mir::OperandConstraints,
    ) -> Option<&'a Type> {
        let index = usize::try_from(self.index).ok()?;
        let constraint = match self.kind {
            AsmOperandKind::Result | AsmOperandKind::FlagOutput => results.get(index).copied(),
            _ => operands.get(index).and_then(Option::as_ref),
        };
        constraint.filter(|c| matches!(c, Type::Register(_) | Type::Class(_)))
    }
}

/// Can this register input read its own spill slot at this width? Mask
/// inputs pass through a conversion and have no such reload fold.
/// Rust stores the tie in AsmOperands, separately from the binding.
pub(crate) fn permits_reload(
    binding: Option<&Type>,
    tied: bool,
    bits: u32,
    template: &[u8],
    number: usize,
) -> bool {
    use super::registers::{CLS_VR128, CLS_VR256, CLS_VR512};
    let Some(Type::Class(binding)) = binding else {
        return false;
    };
    if tied || binding.outer.is_some() || !permits_memory(template, number) {
        return false;
    }
    match binding.class {
        class if GPR_CLASSES.contains(&class) => bits == gpr_part_bits(binding.subregister),
        CLS_VR128 => matches!(bits, 32 | 64 | 128),
        CLS_VR256 => bits == 256,
        CLS_VR512 => bits == 512,
        _ => false,
    }
}

fn valid_slot_read(
    entry: &AsmOperand,
    values: &[Option<&Type>],
    function: &crate::mir::MIFunction,
) -> bool {
    let Some(a) = &entry.address else {
        return false;
    };
    let Some(c) = &a.address else { return false };
    let super::operands::AddressTarget::FrameSlot(name) = &c.target else {
        return false;
    };
    a.base == -1
        && a.index == -1
        && a.segment.is_none()
        && c.offset == 0
        && entry.bits > 0
        && function
            .stack_objects
            .iter()
            .any(|slot| slot.name == *name && u64::from(entry.bits) <= 8 * slot.size_bytes)
        && matches!(values.get(entry.index as usize), Some(Some(Type::State)))
}

impl AsmOperands {
    /// What is wrong with the registers and edges the template's entries and ties refer to, in an
    /// operation with these results, operand constraints and `edges` outgoing edges (Python's
    /// `verify_references`).
    pub fn reference_errors(
        &self,
        results: &[&Type],
        operands: &crate::mir::OperandConstraints,
        edges: usize,
        template: &[u8],
        values: &[Option<&Type>],
        function: &crate::mir::MIFunction,
    ) -> Vec<String> {
        let mut errors = Vec::new();
        for (number, entry) in self.entries.iter().enumerate() {
            if entry.memory_allowed
                && (entry.kind != AsmOperandKind::Operand
                    || entry.spelling.is_some()
                    || !permits_reload(
                        entry.constraint(results, operands),
                        self.ties.iter().any(|&(operand, _)| operand == entry.index),
                        entry.bits,
                        template,
                        number,
                    ))
            {
                errors.push(format!("inline asm operand {number} cannot fold a reload"));
            }
            if entry.kind == AsmOperandKind::Memory {
                if entry.index >= 0 && !valid_slot_read(entry, values, function) {
                    errors.push(format!(
                        "inline asm operand {number} needs slot and frame state"
                    ));
                }
                let Some(address) = entry.address.as_ref().filter(|a| a.scale <= 3) else {
                    errors.push(format!(
                        "inline asm operand {number} needs a valid memory address"
                    ));
                    continue;
                };
                for i in [address.base, address.index] {
                    if i >= 0
                        && let Some(binding) = operands.get(i as usize)
                        && !matches!(binding, Some(Type::Class(c)) if c.subregister.is_none())
                    {
                        errors.push(format!(
                            "inline asm operand {number} needs a full address register"
                        ));
                    }
                }
                continue;
            }
            let address = entry.kind == AsmOperandKind::Address;
            if entry.kind == AsmOperandKind::Label {
                if entry.index <= 0 || entry.index >= edges as i64 {
                    errors.push(format!("inline asm operand {number} has no label edge"));
                }
                continue;
            }
            if !entry.is_direct_register() && !address && entry.kind != AsmOperandKind::FlagOutput {
                continue;
            }
            let Some(constraint) = entry.constraint(results, operands) else {
                errors.push(format!(
                    "inline asm operand {number} has no register binding"
                ));
                continue;
            };
            let part = constraint_part(constraint);
            if address && (!uses_gpr(constraint) || part.is_some()) {
                errors.push(format!(
                    "inline asm operand {number} needs a full address register"
                ));
            }
            if entry.spelling.is_some()
                && (!uses_gpr(constraint) || gpr_part_bits(entry.spelling) >= gpr_part_bits(part))
            {
                errors.push(format!(
                    "inline asm operand {number} has an invalid register view"
                ));
            }
        }
        for &(operand, result) in &self.ties {
            let exists = |index: i64, count| usize::try_from(index).is_ok_and(|i| i < count);
            if !exists(operand, operands.len()) || !exists(result, results.len()) {
                errors.push("inline asm ties a missing operand or result".into());
                continue;
            }
            // Python keeps the last operand tied to a result in its constraint.
            let last = self.ties.iter().rev().find(|&&(_, r)| r == result);
            if !matches!(results[result as usize], Type::Register(_) | Type::Class(_))
                || last.is_some_and(|&(o, _)| o != operand)
            {
                errors.push("inline asm tie differs from its register binding".into());
            }
        }
        errors
    }
}

/// Forget the spelling of the template's registers that their constraints imply: older MIR text
/// repeats the width of each (part of Python's `_finish_inline_asm`).
pub(crate) fn drop_implied_spellings(cx: &mut Context, operation: OperationId) {
    let results: Vec<Type> = cx
        .operation(operation)
        .results()
        .iter()
        .map(|&value| cx.value(value).ty.clone())
        .collect();
    let Some(properties) = cx.properties_mut::<OperationProperties>(operation) else {
        return;
    };
    let results: Vec<&Type> = results.iter().collect();
    let (fields, operands) = properties.fields_and_constraints();
    for value in fields {
        let PropValue::Asm(asm) = value else { continue };
        for entry in &mut asm.entries {
            if entry.spelling.is_none() {
                continue;
            }
            let Some(constraint) = entry.constraint(&results, operands) else {
                continue;
            };
            let part = constraint_part(constraint);
            if !uses_gpr(constraint) || part == entry.spelling || part == Some(sub_8bit_hi) {
                entry.spelling = None;
            }
        }
    }
}

/// Render an integer operand with its dialect's immediate spelling: `$N` in AT&T, `N` in Intel.
pub fn format_immediate(
    value: i128,
    modifier: Option<&str>,
    intel: bool,
) -> Result<String, String> {
    match modifier {
        Some("a" | "c" | "P") => Ok(format!("{value}")),
        Some("n") => Ok(format!("{}", -value)),
        Some("b" | "h" | "w" | "k" | "q" | "V" | "x" | "t" | "g") if intel => {
            Ok(format!("{value}"))
        }
        Some(m) => Err(format!("inline asm modifier {m} of an immediate")),
        None if intel => Ok(format!("{value}")),
        None => Ok(format!("${value}")),
    }
}

#[cfg(test)]
mod column_tests {
    use super::*;

    #[test]
    fn empty_alternative_still_requires_an_operand() {
        assert!(parse_constraints("", None).unwrap().operands.is_empty());
        for (text, expected) in [("{ax}|", "{ax}"), ("|r", "r"), ("|m", "m")] {
            let chosen = parse_constraints(text, Some(&mut |c| Ok(c.operands.len()))).unwrap();
            let single = parse_constraints(expected, None).unwrap();
            assert_eq!(chosen.operands.len(), 1);
            assert_eq!(chosen.operands[0].register, single.operands[0].register);
            assert_eq!(chosen.operands[0].codes, single.operands[0].codes);
        }
    }

    #[test]
    fn column_count() {
        assert_eq!(
            parse_constraints("=*r|m,rm", None).unwrap_err(),
            "inline asm constraint 'rm' has 1 alternatives, expected 2 in '=*r|m,rm'"
        );
    }

    #[test]
    fn unsupported_columns() {
        for text in ["u|t", "u|t|u"] {
            assert_eq!(
                parse_constraints(text, None).unwrap_err(),
                format!(
                    "inline asm constraint '{text}' has no usable alternative: inline asm constraint u; inline asm constraint t"
                )
            );
        }
    }

    #[test]
    fn shared_entries_and_first_minimum() {
        let parsed = parse_constraints("%&+r|q,0,!i,~{cc}", Some(&mut |_| Ok(1))).unwrap();
        let c = &parsed.operands[0];
        assert!(c.output && c.early_clobber);
        assert_eq!(c.codes, "r");
        assert_eq!(parsed.operands[1].tied, Some(0));
        assert!(parsed.operands[2].label);
        assert_eq!(parsed.clobbers, R_EFLAGS.units());
        assert_eq!(
            parse_constraints("r|i|n", None).unwrap().operands[0].codes,
            "i"
        );
    }
}
