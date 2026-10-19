//! Strict dependency guard for reusing chain bases rather than pure algebra.
use super::*;
use crate::llvm_ir::AttributeKind;
use num_traits::ToPrimitive;

fn safe_constant_operation(
    module: &Module,
    value: ValueId,
    instruction: &crate::llvm_ir::Instruction,
) -> Result<bool, ExpansionError> {
    if !matches!(
        instruction.opcode,
        Opcode::Shl | Opcode::LShr | Opcode::AShr | Opcode::UDiv
    ) || instruction.operands().len() != 2
    {
        return Ok(false);
    }
    let bits = match module.resolve_type(&module.value(value)?.ty)? {
        Type::Integer(bits) | Type::Byte(bits) => *bits,
        _ => return Ok(false),
    };
    let rhs = module
        .operand(instruction.operands()[1])?
        .value
        .ok_or(IrError::BrokenLink)?;
    if module.value(rhs)?.kind != ValueKind::Constant {
        return Ok(false);
    }
    let crate::llvm_ir::IntegerConstantFold::Value(number) = module.fold_integer_constant(rhs)?
    else {
        return Ok(false);
    };
    let number = number.to_bigint();
    Ok(if instruction.opcode == Opcode::UDiv {
        number != BigInt::from(0)
    } else {
        number.to_u32().is_some_and(|amount| amount < bits)
    })
}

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
    let strict = safe_constant_operation(module, value, instruction)?
        || matches!(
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

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn scalar_shift_and_division_proofs_require_safe_counts_and_plain_promises() {
        // Negative cases are legal IR whose execution may be poison or UB;
        // only static proofs are queried here, so no unsafe case is executed.
        let m = crate::llvm_parse::parse_module(
            "define i8 @f(i8 noundef %x, i8 %unknown, i8 noundef %amount) {
entry:
 %left = shl i8 %x, 3
 %logical = lshr i8 %x, 3
 %arithmetic = ashr i8 %x, 3
 %divide = udiv i8 %x, 3
 %exact_shift = lshr exact i8 %x, 3
 %nuw = shl nuw i8 %x, 3
 %nsw = shl nsw i8 %x, 3
 %exact_divide = udiv exact i8 %x, 3
 %large = shl i8 %x, 8
 %negative = lshr i8 %x, -1
 %variable = shl i8 %x, %amount
 %zero = udiv i8 %x, 0
 %unfrozen = shl i8 %unknown, 3
 %frozen = freeze i8 %unknown
 %safe = shl i8 %frozen, 7
 ret i8 %safe
}
define i129 @wide(i129 noundef %x) {
entry:
 %last_bit = shl i129 %x, 128
 %out_of_range = lshr i129 %x, 129
 ret i129 %last_bit
}",
        )
        .unwrap();
        let expected = [
            ("left", true),
            ("logical", true),
            ("arithmetic", true),
            ("divide", true),
            ("exact_shift", false),
            ("nuw", false),
            ("nsw", false),
            ("exact_divide", false),
            ("large", false),
            ("negative", false),
            ("variable", false),
            ("zero", false),
            ("unfrozen", false),
            ("safe", true),
            ("last_bit", true),
            ("out_of_range", false),
        ];
        let mut checked = 0;
        for (_, f) in m.functions() {
            for &b in f.blocks() {
                for &i in m.block(b).unwrap().instructions() {
                    let Some(value) = m.instruction(i).unwrap().result else {
                        continue;
                    };
                    let Some(name) = m.name(value).unwrap() else {
                        continue;
                    };
                    if let Some(&(_, expected)) = expected.iter().find(|&&(label, _)| label == name)
                    {
                        assert_eq!(guaranteed(&m, value).unwrap(), expected, "{name}");
                        checked += 1;
                    }
                }
            }
        }
        assert_eq!(checked, expected.len());
    }
}
