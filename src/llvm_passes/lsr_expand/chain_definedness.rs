//! Strict dependency guard for reusing chain bases rather than pure algebra.
use super::*;
use crate::llvm_ir::AttributeKind;
use num_traits::ToPrimitive;

pub(super) fn safe_constant_operation(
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
#[derive(Clone, Copy, PartialEq, Eq)]
enum DependencyMode {
    Original,
    Plain,
    Stable,
}

fn inputs(
    module: &Module,
    value: ValueId,
    mode: DependencyMode,
) -> Result<Option<Vec<ValueId>>, ExpansionError> {
    let ValueKind::Instruction(id) = module.value(value)?.kind else {
        return Ok(None);
    };
    let instruction = module.instruction(id)?;
    if mode == DependencyMode::Plain && !super::reuse::plain_properties(instruction) {
        return Ok(None);
    }
    if instruction.opcode == Opcode::Phi {
        if mode == DependencyMode::Original {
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
    if !(strict || instruction.opcode == Opcode::Select && mode != DependencyMode::Original) {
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
/// A poison pointer used by an earlier load/store already makes that path UB.
/// Restrict the proof to a direct address use that strictly precedes the new
/// expression. Stored values, freezes and accesses on sibling paths do not
/// prove the source pointer defined here.
fn consumed_before(
    module: &Module,
    value: ValueId,
    before: InstructionId,
    placement: &super::placement::Placement,
) -> Result<bool, ExpansionError> {
    let target = module.instruction(before)?.parent;
    for &slot in module.value(value)?.uses() {
        let crate::llvm_ir::OperandOwner::Instruction(user) = module.operand(slot)?.owner else {
            continue;
        };
        let instruction = module.instruction(user)?;
        let pointer = match instruction.opcode {
            Opcode::Load => instruction.operands().first(),
            Opcode::Store => instruction.operands().get(1),
            _ => None,
        };
        if pointer != Some(&slot) {
            continue;
        }
        if instruction.parent == target {
            let list = module.block(target)?.instructions();
            let source_index = list
                .iter()
                .position(|&i| i == user)
                .ok_or(IrError::BrokenLink)?;
            let target_index = list
                .iter()
                .position(|&i| i == before)
                .ok_or(IrError::BrokenLink)?;
            if source_index < target_index {
                return Ok(true);
            }
        } else if placement.strictly_dominates(instruction.parent, target) {
            return Ok(true);
        }
    }
    Ok(false)
}

/// Original PHIs/selects and unmodeled producers are atomic. Original strict
/// computations contribute their actual SSA dependencies, including any that
/// canonical algebra cancelled. Replacements can use those values, guaranteed
/// non-poison leaves, and plain strict operations, but cannot add new poison
/// promises or unknown dependencies. A stable chain head already consumed as
/// an address by a strictly earlier dominating memory access contributes its
/// dependencies too: those poison conditions already made that path undefined.
/// This does not assume a possibly undef pointer keeps the same choice across
/// uses. Conservative failures do not prove a bug.
pub(super) fn preserves(
    module: &Module,
    original: ValueId,
    replacement: ValueId,
    head: ValueId,
    before: InstructionId,
    placement: &super::placement::Placement,
) -> Result<bool, ExpansionError> {
    let mut allowed = HashSet::new();
    let mut pending = vec![original];
    if known_dependencies(module, head, DependencyMode::Stable)?
        && consumed_before(module, head, before, placement)?
    {
        pending.push(head);
    }
    while let Some(value) = pending.pop() {
        if !allowed.insert(value) || non_poison_leaf(module, value)? {
            continue;
        }
        if let Some(children) = inputs(module, value, DependencyMode::Original)? {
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
        let Some(children) = inputs(module, value, DependencyMode::Plain)? else {
            return Ok(false);
        };
        pending.extend(children);
    }
    Ok(true)
}

/// A symbolic increment reused across links needs a fixed, defined value;
/// otherwise splitting a multiplication into multiple uses can widen undef.
#[cfg(test)]
pub(super) fn guaranteed(module: &Module, root: ValueId) -> Result<bool, ExpansionError> {
    known_dependencies(module, root, DependencyMode::Plain)
}

/// No undef choices, even when an existing promise can make the value poison.
/// A consuming dominating branch must separately establish non-poison.
pub(super) fn stable(module: &Module, root: ValueId) -> Result<bool, ExpansionError> {
    known_dependencies(module, root, DependencyMode::Stable)
}

// Stable values have no undef choices even when an existing promise can make
// them poison. They require separate evidence of non-poison before reuse.
fn known_dependencies(
    module: &Module,
    root: ValueId,
    mode: DependencyMode,
) -> Result<bool, ExpansionError> {
    let mut seen = HashSet::new();
    let mut pending = vec![root];
    while let Some(value) = pending.pop() {
        if !seen.insert(value) || non_poison_leaf(module, value)? {
            continue;
        }
        let Some(children) = inputs(module, value, mode)? else {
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
    fn consumed_head_proofs_require_stability_and_an_earlier_dominating_address_use() {
        let cases = [
            ("load", " %read = load i8, ptr %head", "", "", true),
            ("store", " store i8 0, ptr %head", "", "", true),
            ("late", "", "", " %read = load i8, ptr %head", false),
            ("stored_value", " store ptr %head, ptr @sink", "", "", false),
            (
                "frozen",
                " %f = freeze ptr %head\n %read = load i8, ptr %f",
                "",
                "",
                false,
            ),
            (
                "dominating",
                " %read = load i8, ptr %head",
                " br label %target\ntarget:",
                "",
                true,
            ),
            (
                "sibling",
                "",
                " br i1 %c, label %left, label %right\nleft:\n %read = load i8, ptr %head\n br label %target\nright:\n br label %target\ntarget:",
                "",
                false,
            ),
        ];
        for (name, early, path, late, expected) in cases {
            for defined_base in [true, false] {
                let attr = if defined_base { "noundef" } else { "" };
                let source = format!(
                    "@sink = global ptr null
 define ptr @f(ptr {attr} %base, i64 noundef %x, i1 %c) {{
entry:
 %flagged = mul nsw i64 %x, 2
 %head = getelementptr i8, ptr %base, i64 %flagged
 %plain = mul i64 %x, 2
 %original = getelementptr i8, ptr %base, i64 %plain
 {early}
 {path}
 %replacement = getelementptr i8, ptr %head, i64 0
 %anchor = ptrtoint ptr %original to i64
 {late}
 ret ptr %original
}}"
                );
                let m = crate::llvm_parse::parse_module(&source).unwrap();
                m.verify().unwrap();
                let (f, function) = m.functions().next().unwrap();
                let named = |name: &str| {
                    function
                        .blocks()
                        .iter()
                        .flat_map(|&b| m.block(b).unwrap().instructions().iter())
                        .find_map(|&i| {
                            m.instruction(i)
                                .unwrap()
                                .result
                                .filter(|&v| m.name(v).unwrap() == Some(name))
                        })
                        .unwrap()
                };
                let ValueKind::Instruction(before) = m.value(named("anchor")).unwrap().kind else {
                    panic!()
                };
                let placement = super::super::placement::Placement::new(&m, f).unwrap();
                assert_eq!(
                    preserves(
                        &m,
                        named("original"),
                        named("replacement"),
                        named("head"),
                        before,
                        &placement
                    )
                    .unwrap(),
                    expected && defined_base,
                    "{name} defined_base={defined_base}"
                );
            }
        }
    }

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
