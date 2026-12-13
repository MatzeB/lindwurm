//! LLVM inline assembly constraints, for `INLINEASM` (Python `x86/inline_asm.py`).
//!
//! Only the forms this backend handles are read: registers, fixed registers, memory, immediates
//! (`i`, a constant or a symbol with an addend), effective addresses (`p`, `ip`), SSE registers,
//! flag outputs (`{@ccz}`), ties of inputs to outputs, clobbers and the labels of `callbr` (`!i`).

use super::operands::CondCode;
use super::registers::{R_DF, R_EFLAGS, R_FPSW, Register, RegisterUnits};

/// One comma-separated entry of LLVM's constraint string.
#[derive(Clone, Debug, Default)]
pub struct Constraint {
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

/// LLVM's constraint string, as `InlineAsm::ParseConstraints()` reads it, for the forms this
/// backend handles.
pub fn parse_constraints(text: &str) -> Result<Constraints, String> {
    let mut result = Constraints::default();
    if text.is_empty() {
        return Ok(result);
    }
    for entry in text.split(',') {
        if entry.starts_with('~') {
            if !(entry.starts_with("~{") && entry.ends_with('}')) {
                return Err(format!("inline asm clobber {entry}"));
            }
            result.clobbers = result.clobbers.union(&clobber(&entry[2..entry.len() - 1])?);
            continue;
        }
        let mut constraint = Constraint::default();
        let mut rest = entry;
        if let Some(r) = rest.strip_prefix('=') {
            constraint.output = true;
            rest = r;
        }
        if let Some(r) = rest.strip_prefix('&') {
            constraint.early_clobber = true;
            rest = r;
        }
        if let Some(r) = rest.strip_prefix('*') {
            constraint.indirect = true;
            rest = r;
        }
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
