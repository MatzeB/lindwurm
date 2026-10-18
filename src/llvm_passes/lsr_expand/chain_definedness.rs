//! Strict dependency guard for reusing chain bases rather than pure algebra.
use super::*;
use crate::llvm_ir::AttributeKind;

fn non_poison_leaf(module: &Module, value: ValueId) -> Result<bool, ExpansionError> {
    let data = module.value(value)?;
    Ok(match data.kind {
        ValueKind::Argument { function, index } => module
            .function(function)?
            .argument_attributes(index)
            .is_some_and(|attributes| {
                attributes
                    .iter()
                    .any(|a| a.kind() == Some(AttributeKind::NoUndef))
            }),
        ValueKind::Instruction(id) => matches!(
            module.instruction(id)?.opcode,
            Opcode::Freeze | Opcode::Alloca
        ),
        ValueKind::Constant => matches!(
            data.constant,
            Some(
                Constant::Integer(_)
                    | Constant::Bool(_)
                    | Constant::Floating(_)
                    | Constant::Null
                    | Constant::ZeroInitializer
                    | Constant::BlockAddress(_)
            )
        ),
        ValueKind::Function(_)
        | ValueKind::Global(_)
        | ValueKind::IndirectSymbol(_)
        | ValueKind::InlineAsm(_) => true,
        _ => false,
    })
}
fn inputs(
    module: &Module,
    value: ValueId,
    original: bool,
) -> Result<Option<Vec<ValueId>>, ExpansionError> {
    let ValueKind::Instruction(id) = module.value(value)?.kind else {
        return Ok(None);
    };
    let instruction = module.instruction(id)?;
    if !original && !super::reuse::plain_properties(instruction) {
        return Ok(None);
    }
    if instruction.opcode == Opcode::Phi {
        if original {
            return Ok(None);
        }
        return Ok(Some(
            instruction
                .phi_incomings()
                .ok_or(IrError::InvalidPhi)?
                .map(|p| module.operand(p.value)?.value.ok_or(IrError::BrokenLink))
                .collect::<Result<_, _>>()?,
        ));
    }
    let strict = matches!(
        instruction.opcode,
        Opcode::Add
            | Opcode::Sub
            | Opcode::Mul
            | Opcode::And
            | Opcode::Or
            | Opcode::Xor
            | Opcode::Trunc
            | Opcode::ZExt
            | Opcode::SExt
            | Opcode::GetElementPtr
            | Opcode::PtrToInt
            | Opcode::IntToPtr
            | Opcode::BitCast
            | Opcode::AddrSpaceCast
            | Opcode::ICmp
    );
    // Select is not strict in both alternatives: it is an atomic boundary in
    // the original, while a new select is safe if every input passes the guard.
    if !(strict || instruction.opcode == Opcode::Select && !original) {
        return Ok(None);
    }
    Ok(Some(
        instruction
            .operands()
            .iter()
            .map(|&s| module.operand(s)?.value.ok_or(IrError::BrokenLink))
            .collect::<Result<_, _>>()?,
    ))
}
/// Original PHIs/selects and unmodeled producers are atomic. Original strict
/// computations contribute their actual SSA dependencies, including any that
/// canonical algebra cancelled. Replacements can use those values, guaranteed
/// non-poison leaves, and plain strict operations, but cannot add new poison
/// promises or unknown dependencies. Conservative failures do not prove a bug.
pub(super) fn preserves(
    module: &Module,
    original: ValueId,
    replacement: ValueId,
) -> Result<bool, ExpansionError> {
    let mut allowed = HashSet::new();
    let mut pending = vec![original];
    while let Some(value) = pending.pop() {
        if !allowed.insert(value) || non_poison_leaf(module, value)? {
            continue;
        }
        if let Some(children) = inputs(module, value, true)? {
            pending.extend(children);
        }
    }
    let mut seen = HashSet::new();
    let mut pending = vec![replacement];
    while let Some(value) = pending.pop() {
        if !seen.insert(value) {
            continue;
        }
        if allowed.contains(&value)
            && matches!(module.value(value)?.kind, ValueKind::Instruction(_))
        {
            continue;
        }
        if non_poison_leaf(module, value)? {
            continue;
        }
        if matches!(module.value(value)?.kind, ValueKind::Argument { .. })
            || matches!(module.value(value)?.constant, Some(Constant::Undef))
        {
            return Ok(false);
        }
        if allowed.contains(&value) {
            continue;
        }
        let Some(children) = inputs(module, value, false)? else {
            return Ok(false);
        };
        pending.extend(children);
    }
    Ok(true)
}

/// A symbolic increment reused across links needs a fixed, defined value;
/// otherwise splitting a multiplication into multiple uses can widen undef.
pub(super) fn guaranteed(module: &Module, root: ValueId) -> Result<bool, ExpansionError> {
    let mut seen = HashSet::new();
    let mut pending = vec![root];
    while let Some(value) = pending.pop() {
        if !seen.insert(value) || non_poison_leaf(module, value)? {
            continue;
        }
        let Some(children) = inputs(module, value, false)? else {
            return Ok(false);
        };
        pending.extend(children);
    }
    Ok(true)
}
