//! The debug dump of strength reduction, in the words of Python's `DEBUG` output
//! (`llvm_transform/strength_reduction.py`): per loop the uses with their initial formulas, and
//! the plan that was chosen. `LLPARSE_LSR_DEBUG=1` prints it to standard output, so that the
//! dumps of Rust and Python can be compared for any file (`scripts/lsr_debug_python.py`).
use crate::llvm_analysis::lsr_candidates::CandidatePlan;
use crate::llvm_analysis::lsr_fixups::FixupGroup;
use crate::llvm_analysis::lsr_formula::Formula;
use crate::llvm_analysis::lsr_policy::Cost;
use crate::llvm_analysis::lsr_registers::Register;
use crate::llvm_analysis::recurrence::{Factor, Linear, LoopRecurrences, Term, TermId};
use crate::llvm_ir::{BlockId, Constant, Module, Opcode, ValueId, ValueKind};

/// Whether the dump is wanted.
pub fn enabled() -> bool {
    static ENABLED: std::sync::OnceLock<bool> = std::sync::OnceLock::new();
    *ENABLED.get_or_init(|| std::env::var_os("LLPARSE_LSR_DEBUG").is_some_and(|v| v != "0"))
}

/// Python's `_name`: a constant by its value, a global with `@`, anything else with `%`; a
/// value without a name is `%None`.
fn name(module: &Module, value: ValueId) -> String {
    if let Ok(data) = module.value(value)
        && let Some(Constant::Integer(integer)) = &data.constant
    {
        return integer.to_bigint().to_string();
    }
    let text = module
        .name(value)
        .ok()
        .flatten()
        .map_or_else(|| "None".to_string(), str::to_string);
    match module.value(value).map(|v| v.kind.clone()) {
        Ok(ValueKind::Global(_) | ValueKind::Function(_) | ValueKind::IndirectSymbol(_)) => {
            format!("@{text}")
        }
        _ => format!("%{text}"),
    }
}

fn block_name(module: &Module, block: BlockId) -> String {
    module
        .block(block)
        .ok()
        .and_then(|b| module.name(b.value).ok().flatten())
        .map_or_else(|| "None".to_string(), str::to_string)
}

fn term(analysis: &LoopRecurrences<'_>, id: TermId) -> Term {
    analysis
        .expressions()
        .term(id)
        .expect("a term of this analysis")
        .clone()
}

/// Python's `_format_term`.
fn format_term(analysis: &LoopRecurrences<'_>, id: TermId) -> String {
    let module = analysis.module();
    match term(analysis, id) {
        Term::Value(value) => name(module, value),
        Term::MinMax { kind, operands, .. } => {
            let joined: Vec<String> = operands
                .iter()
                .map(|operand| {
                    let text = format_linear(analysis, operand);
                    if operand.terms().len() + usize::from(!operand.constant().is_zero()) > 1 {
                        format!("({text})")
                    } else {
                        text
                    }
                })
                .collect();
            format!("({})", joined.join(&format!(" {} ", kind.as_str())))
        }
        Term::Product { factors, .. } => {
            let parts: Vec<String> = factors
                .iter()
                .map(|factor| match factor {
                    Factor::Sum(linear) => format!("({})", format_linear(analysis, linear)),
                    Factor::Term(id) => format_term(analysis, *id),
                })
                .collect();
            format!("({})", parts.join(" * "))
        }
        Term::Quotient { numerator, divisor } => {
            format!("({} /u {divisor})", format_linear(analysis, &numerator))
        }
        Term::Recurrence {
            header,
            start,
            step,
        } => format!(
            "{{{},+,{}}}<%{}>",
            format_linear(analysis, &start),
            format_linear(analysis, &step),
            block_name(module, header)
        ),
        Term::Extended {
            value,
            signed,
            bits,
        } => {
            let kind = if signed { "sext" } else { "zext" };
            // Python holds a plain value where the extended form is one value.
            let plain = match value.terms() {
                // One times the value; in one bit that is -1 times it (`wrap(1, 1)`).
                [(inner, factor)]
                    if value.constant().is_zero()
                        && factor.to_string() == if value.bits() == 1 { "-1" } else { "1" } =>
                {
                    match term(analysis, *inner) {
                        Term::Value(value) => Some(name(module, value)),
                        _ => None,
                    }
                }
                _ => None,
            };
            let text = plain.unwrap_or_else(|| format!("({})", format_linear(analysis, &value)));
            format!("({kind} {text} to i{bits})")
        }
    }
}

/// Python's `format_linear`.
pub fn format_linear(analysis: &LoopRecurrences<'_>, linear: &Linear) -> String {
    let mut parts: Vec<String> = Vec::new();
    for (id, factor) in linear.terms() {
        let text = format_term(analysis, *id);
        let factor = factor.to_string();
        parts.push(if factor == "1" {
            text
        } else {
            format!("{factor} * {text}")
        });
    }
    if !linear.constant().is_zero() || parts.is_empty() {
        parts.push(linear.constant().to_string());
    }
    parts.join(" + ")
}

/// Python's `format_expression`.
pub fn format_register(analysis: &LoopRecurrences<'_>, register: &Register) -> String {
    let mut start = format_linear(analysis, &register.start);
    if let Some(base) = register.base {
        let base = name(analysis.module(), base);
        start = if register.start.is_zero() {
            base
        } else {
            format!("{base} + {start}")
        };
    }
    if register.step.is_zero() {
        return start;
    }
    format!("{{{start},+,{}}}", format_linear(analysis, &register.step))
}

/// Python's `Formula.format`.
pub fn format_formula(analysis: &LoopRecurrences<'_>, formula: &Formula) -> String {
    let mut parts: Vec<String> = Vec::new();
    if let Some(global) = formula.base_global {
        parts.push(name(analysis.module(), global));
    }
    if formula.base_offset != 0 {
        parts.push(formula.base_offset.to_string());
    }
    for register in &formula.base_regs {
        parts.push(format!("reg({})", format_register(analysis, register)));
    }
    if let Some(scaled) = &formula.scaled {
        parts.push(format!(
            "{}*reg({})",
            scaled.scale,
            format_register(analysis, &scaled.register)
        ));
    }
    if formula.unfolded_offset != 0 {
        parts.push(format!("imm({})", formula.unfolded_offset));
    }
    if parts.is_empty() {
        "0".to_string()
    } else {
        parts.join(" + ")
    }
}

/// The name of Python's class for an instruction of `opcode`, which a fixup without a name is
/// shown by.
fn class_name(opcode: Opcode) -> String {
    let debug = format!("{opcode:?}");
    match debug.as_str() {
        "Icmp" => "ICmp",
        "Fcmp" => "FCmp",
        "Ret" => "Return",
        "Sext" => "SExt",
        "Zext" => "ZExt",
        "Fptrunc" => "FPTrunc",
        "Fpext" => "FPExt",
        "Uitofp" => "UIToFP",
        "Sitofp" => "SIToFP",
        "Fptoui" => "FPToUI",
        "Fptosi" => "FPToSI",
        "Inttoptr" => "IntToPtr",
        "Ptrtoint" => "PtrToInt",
        "Bitcast" => "BitCast",
        "Fadd" => "FAdd",
        "Fsub" => "FSub",
        "Fmul" => "FMul",
        "Udiv" => "UDiv",
        "Sdiv" => "SDiv",
        "Fdiv" => "FDiv",
        "Urem" => "URem",
        "Srem" => "SRem",
        "Frem" => "FRem",
        "Lshr" => "LShr",
        "Ashr" => "AShr",
        "Fneg" => "FNeg",

        other => other,
    }
    .to_string()
}

/// Python's `_format_use`.
pub fn format_use(analysis: &LoopRecurrences<'_>, group: &FixupGroup) -> String {
    let module = analysis.module();
    let offsets = if group.min_offset != group.max_offset || group.min_offset != 0 {
        format!(" [{}, {}]", group.min_offset, group.max_offset)
    } else {
        String::new()
    };
    let fixups: Vec<String> = group
        .fixups
        .iter()
        .map(|fixup| {
            let user = module
                .instruction(fixup.user)
                .ok()
                .map(|instruction| {
                    instruction
                        .result
                        .and_then(|result| module.name(result).ok().flatten())
                        .map_or_else(
                            || {
                                // Python lowers a scalar address computation to a `PtrAdd` of
                                // bytes; what stays a `getelementptr` keeps its class.
                                let bytes = instruction.opcode == Opcode::GetElementPtr
                                    && instruction.operands().len() == 2
                                    && instruction.gep_properties().is_some_and(|p| {
                                        p.source_element_type == crate::llvm_ir::Type::Integer(8)
                                    });
                                if bytes {
                                    "PtrAdd".to_string()
                                } else {
                                    class_name(instruction.opcode)
                                }
                            },
                            str::to_string,
                        )
                })
                .unwrap_or_default();
            format!(
                "{user}{}{}",
                if fixup.post_increment { ".post" } else { "" },
                if fixup.offset != 0 {
                    format!("+{}", fixup.offset)
                } else {
                    String::new()
                }
            )
        })
        .collect();
    format!("{}{offsets} ({})", group.kind.as_str(), fixups.join(", "))
}

/// Python's `Cost.format`.
pub fn format_cost(cost: &Cost) -> String {
    let plural = |n: i64| if n != 1 { "s" } else { "" };
    let mut text = format!(
        "{} instruction{} {} reg{}",
        cost.insns,
        plural(cost.insns),
        cost.num_regs,
        plural(cost.num_regs)
    );
    if cost.addrec_cost != 0 {
        text += &format!(", with addrec cost {}", cost.addrec_cost);
    }
    if cost.num_iv_muls != 0 {
        text += &format!(", plus {} IV mul", cost.num_iv_muls);
    }
    if cost.num_base_adds != 0 {
        text += &format!(
            ", plus {} base add{}",
            cost.num_base_adds,
            plural(cost.num_base_adds)
        );
    }
    if cost.scale_cost != 0 {
        text += &format!(", plus {} scale cost", cost.scale_cost);
    }
    if cost.imm_cost != 0 {
        text += &format!(", plus {} imm cost", cost.imm_cost);
    }
    if cost.setup_cost != 0 {
        text += &format!(", plus {} setup cost", cost.setup_cost);
    }
    text
}

/// What Python's `plan()` prints before it generates the reuse formulas: the uses of the loop
/// with their initial formulas.
pub fn uses_text(analysis: &LoopRecurrences<'_>, candidates: &CandidatePlan) -> String {
    let mut text = format!(
        "LSR on loop %{}:\n",
        block_name(analysis.module(), candidates.header())
    );
    for use_ in candidates.uses() {
        text += &format!("  {}\n", format_use(analysis, &use_.group));
        for formula in use_.formulas() {
            text += &format!("    {}\n", format_formula(analysis, formula));
        }
    }
    text
}

/// What Python's `strength_reduce()` prints for the plan it carries out: the cost and the
/// formula of each use.
pub fn plan_text(
    analysis: &LoopRecurrences<'_>,
    function: &str,
    header: BlockId,
    cost: &Cost,
    selected: &[(FixupGroup, Formula)],
) -> String {
    let mut text = format!(
        "LSR {function} %{}:\n",
        block_name(analysis.module(), header)
    );
    text += &format!("cost {}\n", format_cost(cost));
    for (group, formula) in selected {
        text += &format!(
            "{}: {}\n",
            format_use(analysis, group),
            format_formula(analysis, formula)
        );
    }
    text
}
