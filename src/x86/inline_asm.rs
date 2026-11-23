//! LLVM inline assembly constraints, for `INLINEASM` (Python `x86/inline_asm.py`).
//!
//! Only the forms this backend handles are read: registers, fixed registers, memory, immediates,
//! SSE registers, ties of inputs to outputs and clobbers.

use super::registers::{CLS_GR64, R_DF, R_EFLAGS, R_FPSW, Register, RegisterUnits};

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
/// Constraint letters this backend satisfies: a general-purpose register, memory, an immediate,
/// an SSE register.
const REGISTER_CODES: &str = "rqQRlg";
const MEMORY_CODES: &str = "moVg";
const IMMEDIATE_CODES: &str = "inegIJKLMNOZ";
const VECTOR_CODES: &str = "xvY";

/// The register a constraint's `{name}` names, as LLVM spells it.
pub fn register_named(name: &str) -> Result<Register, String> {
    static NAMES: std::sync::OnceLock<std::collections::HashMap<String, Register>> =
        std::sync::OnceLock::new();
    let names = NAMES.get_or_init(|| {
        let mut map = std::collections::HashMap::new();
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
        if rest.contains('|') || rest.starts_with(['^', '!']) {
            return Err(format!("inline asm constraint {entry}"));
        }
        if rest.starts_with('{') && rest.ends_with('}') {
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

#[allow(dead_code)]
fn unused() -> super::registers::RegisterClass {
    CLS_GR64
}
