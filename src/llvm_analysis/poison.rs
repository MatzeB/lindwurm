//! Whether an LLVM IR value may be poison or undef, for rewrites that must not add either
//! (Python's `llvm_analysis/poison.py`).
//!
//! [`may_be_poison`] answers conservatively: false only for values known to be neither, which
//! are integer, floating-point and null constants, the addresses of globals, `noundef` arguments
//! and call results, `freeze`, and arithmetic, casts, compares and selects of such values
//! without poison-generating flags (and shifts by a constant within the width).
//!
//! [`propagates_poison_of`] gives the values whose poison makes a value poison: a branch on it
//! is undefined behaviour where any of them is poison, so code that such a branch dominates may
//! take them as not poison (LLVM's `programUndefinedIfPoison()`).
use super::recurrence::{Factor, Linear, RecurrenceError, RecurrenceExpressions, Term, TermId};
use crate::llvm_ir::{
    Attribute, AttributeKind, Constant, IrError, Module, Opcode, Type, ValueId, ValueKind,
};

const DEPTH: u32 = 6;

fn noundef(attributes: &[Attribute]) -> bool {
    attributes
        .iter()
        .any(|a| a.kind() == Some(AttributeKind::NoUndef))
}

/// Python's `_PLAIN`: poison only where an operand is.
fn plain(opcode: Opcode) -> bool {
    matches!(
        opcode,
        Opcode::Add
            | Opcode::Sub
            | Opcode::Mul
            | Opcode::And
            | Opcode::Or
            | Opcode::Xor
            | Opcode::ZExt
            | Opcode::SExt
            | Opcode::Trunc
            | Opcode::ICmp
            | Opcode::Select
    )
}

fn shift(opcode: Opcode) -> bool {
    matches!(opcode, Opcode::Shl | Opcode::LShr | Opcode::AShr)
}

/// Python's `_POISON_FLAGS`: nsw, nuw, exact, disjoint, nneg and samesign.
fn poison_flags(instruction: &crate::llvm_ir::Instruction) -> bool {
    instruction
        .integer_flags()
        .is_some_and(|f| f.nuw || f.nsw || f.exact || f.disjoint)
        || instruction
            .cast_flags()
            .is_some_and(|f| f.nuw || f.nsw || f.nneg)
        || instruction.icmp_properties().is_some_and(|p| p.samesign)
}

fn operand_values(
    module: &Module,
    instruction: &crate::llvm_ir::Instruction,
) -> Result<Vec<ValueId>, IrError> {
    instruction
        .operands()
        .iter()
        .map(|&slot| module.operand(slot)?.value.ok_or(IrError::BrokenLink))
        .collect()
}

/// Whether `value` may be poison or undef (see the module documentation).
pub fn may_be_poison(module: &Module, value: ValueId) -> Result<bool, IrError> {
    may_be_poison_at(module, value, DEPTH)
}

fn may_be_poison_at(module: &Module, value: ValueId, depth: u32) -> Result<bool, IrError> {
    let data = module.value(value)?;
    let id = match data.kind {
        ValueKind::Constant => {
            return Ok(!matches!(
                data.constant,
                Some(
                    Constant::Integer(_)
                        | Constant::Bool(_)
                        | Constant::Floating(_)
                        | Constant::Null
                )
            ));
        }
        ValueKind::Global(_) | ValueKind::Function(_) | ValueKind::IndirectSymbol(_) => {
            return Ok(false);
        }
        ValueKind::Argument { function, index } => {
            return Ok(!module
                .function(function)?
                .argument_attributes(index)
                .is_some_and(noundef));
        }
        ValueKind::Instruction(id) => id,
        _ => return Ok(true),
    };
    let instruction = module.instruction(id)?;
    match instruction.opcode {
        Opcode::Freeze => return Ok(false),
        Opcode::Call | Opcode::Invoke | Opcode::CallBr => {
            return Ok(!instruction
                .call_properties()
                .is_some_and(|p| noundef(&p.return_attributes)));
        }
        _ => {}
    }
    if depth == 0 || poison_flags(instruction) {
        return Ok(true);
    }
    let operands = operand_values(module, instruction)?;
    if shift(instruction.opcode) {
        let amount = module.value(operands[1])?;
        let bits = match module.resolve_type(&data.ty) {
            Ok(Type::Integer(bits)) => i64::from(*bits),
            _ => return Ok(true),
        };
        let amount = match &amount.constant {
            Some(Constant::Integer(v)) if matches!(amount.kind, ValueKind::Constant) => {
                v.to_bigint()
            }
            Some(Constant::Bool(b)) if matches!(amount.kind, ValueKind::Constant) => {
                num_bigint::BigInt::from(i64::from(*b))
            }
            _ => return Ok(true),
        };
        if amount < num_bigint::BigInt::from(0) || amount >= num_bigint::BigInt::from(bits) {
            return Ok(true);
        }
        return may_be_poison_at(module, operands[0], depth - 1);
    }
    if plain(instruction.opcode) {
        for operand in operands {
            if may_be_poison_at(module, operand, depth - 1)? {
                return Ok(true);
            }
        }
        return Ok(false);
    }
    Ok(true)
}

/// Python's `_PROPAGATING`: instructions that are poison where any operand is.
fn propagating(opcode: Opcode) -> bool {
    matches!(
        opcode,
        Opcode::Add
            | Opcode::Sub
            | Opcode::Mul
            | Opcode::And
            | Opcode::Or
            | Opcode::Xor
            | Opcode::ZExt
            | Opcode::SExt
            | Opcode::Trunc
            | Opcode::ICmp
            | Opcode::Shl
            | Opcode::LShr
            | Opcode::AShr
            | Opcode::GetElementPtr
    )
}

/// `value` and the values whose poison makes it poison, through arithmetic, casts, compares,
/// address arithmetic and the condition of a `select`, in Python's order.
pub fn propagates_poison_of(module: &Module, value: ValueId) -> Result<Vec<ValueId>, IrError> {
    let mut found = Vec::new();
    let mut seen = std::collections::HashSet::new();
    let mut pending = vec![(value, DEPTH)];
    while let Some((current, left)) = pending.pop() {
        if !seen.insert(current) {
            continue;
        }
        found.push(current);
        if left == 0 {
            continue;
        }
        let ValueKind::Instruction(id) = module.value(current)?.kind else {
            continue;
        };
        let instruction = module.instruction(id)?;
        if propagating(instruction.opcode) {
            for operand in operand_values(module, instruction)? {
                pending.push((operand, left - 1));
            }
        } else if instruction.opcode == Opcode::Select {
            pending.push((operand_values(module, instruction)?[0], left - 1));
        }
    }
    Ok(found)
}

/// What Python's `_collect_values` collects: a value, or a term that stands where Python puts
/// a term object itself (a recurrence factor of a product).
#[derive(Clone, Copy, Debug, PartialEq, Eq, Hash)]
pub enum PoisonInput {
    Value(ValueId),
    Term(TermId),
}

fn collect_values(
    expressions: &RecurrenceExpressions<'_>,
    linear: &Linear,
    found: &mut Vec<PoisonInput>,
) -> Result<(), RecurrenceError> {
    for &(term, _) in linear.terms() {
        collect_term(expressions, term, found)?;
    }
    Ok(())
}

fn push(found: &mut Vec<PoisonInput>, input: PoisonInput) {
    if !found.contains(&input) {
        found.push(input);
    }
}

fn collect_term(
    expressions: &RecurrenceExpressions<'_>,
    term: TermId,
    found: &mut Vec<PoisonInput>,
) -> Result<(), RecurrenceError> {
    match expressions.term(term)? {
        Term::Value(value) => push(found, PoisonInput::Value(*value)),
        Term::Recurrence { start, step, .. } => {
            collect_values(expressions, start, found)?;
            collect_values(expressions, step, found)?;
        }
        Term::Quotient { numerator, .. } => collect_values(expressions, numerator, found)?,
        Term::MinMax { operands, .. } => {
            for operand in operands {
                collect_values(expressions, operand, found)?;
            }
        }
        Term::Extended { value, .. } => collect_values(expressions, value, found)?,
        Term::Product { factors, .. } => {
            for factor in factors {
                match factor {
                    Factor::Sum(linear) => collect_values(expressions, linear, found)?,
                    Factor::Term(inner) => match expressions.term(*inner)? {
                        Term::Extended { .. } | Term::Quotient { .. } | Term::MinMax { .. } => {
                            collect_term(expressions, *inner, found)?
                        }
                        Term::Value(value) => push(found, PoisonInput::Value(*value)),
                        _ => push(found, PoisonInput::Term(*inner)),
                    },
                }
            }
        }
    }
    Ok(())
}

/// Python's `poison_inputs`: the values `linear` reads, nested in its terms too, that may be
/// poison, in the order of its terms. Arithmetic on the form without poison-generating flags is
/// poison only where one of them is: a rewrite that turns a form into another adds poison unless
/// the new form's inputs are among the old one's.
pub fn poison_inputs(
    expressions: &RecurrenceExpressions<'_>,
    linear: &Linear,
) -> Result<Vec<PoisonInput>, RecurrenceError> {
    let module = expressions.module();
    let mut found = Vec::new();
    collect_values(expressions, linear, &mut found)?;
    let mut inputs = Vec::new();
    for input in found {
        let poison = match input {
            PoisonInput::Value(value) => may_be_poison(module, value)?,
            PoisonInput::Term(_) => true,
        };
        if poison {
            inputs.push(input);
        }
    }
    Ok(inputs)
}

/// Python's `_normalization_adds_poison`: whether reading `{start,+,step}` after the increment
/// adds poison. The register is then `{start - step,+,step}`, whose start reads the step, so its
/// first value is poison where an input of the step is and none of the start's
/// (`ScalarEvolutionNormalization` subtracts it regardless). Values in `assumed` are taken as
/// not poison.
pub fn normalization_adds_poison(
    expressions: &RecurrenceExpressions<'_>,
    expression: &super::recurrence::Expression,
    assumed: &[ValueId],
) -> Result<bool, RecurrenceError> {
    let start = poison_inputs(expressions, &expression.start)?;
    for input in poison_inputs(expressions, &expression.step)? {
        if start.contains(&input) {
            continue;
        }
        if let PoisonInput::Value(value) = input
            && assumed.contains(&value)
        {
            continue;
        }
        return Ok(true);
    }
    Ok(false)
}

/// Python's `_branched_on`: the values a branch of a block that strictly dominates `block` is
/// poison with. Code in `block` runs only after a branch on them, so it may take them as not
/// poison (`programUndefinedIfPoison()`).
pub fn branched_on(
    module: &Module,
    tree: &crate::graph::dominance::DominatorTree<crate::llvm_ir::BlockId>,
    block: crate::llvm_ir::BlockId,
) -> Result<Vec<ValueId>, IrError> {
    let mut found = Vec::new();
    let mut dominator = tree.immediate_dominator(block);
    while let Some(current) = dominator {
        if let Some(&branch) = module.block(current)?.instructions().last() {
            let instruction = module.instruction(branch)?;
            let condition = match instruction.opcode {
                Opcode::Br if instruction.operands().len() == 3 => Some(instruction.operands()[0]),
                Opcode::Switch => instruction.operands().first().copied(),
                _ => None,
            };
            if let Some(slot) = condition {
                let value = module.operand(slot)?.value.ok_or(IrError::BrokenLink)?;
                for value in propagates_poison_of(module, value)? {
                    if !found.contains(&value) {
                        found.push(value);
                    }
                }
            }
        }
        dominator = tree.immediate_dominator(current);
    }
    Ok(found)
}

/// Python's `_post_increment_adds_poison`: whether a use by `user` reading the counter
/// `expression` after the increment adds poison, beyond what a dominating branch makes
/// undefined and what the user is poison with anyway.
pub fn post_increment_adds_poison(
    expressions: &RecurrenceExpressions<'_>,
    tree: &crate::graph::dominance::DominatorTree<crate::llvm_ir::BlockId>,
    user: crate::llvm_ir::InstructionId,
    expression: &super::recurrence::Expression,
) -> Result<bool, RecurrenceError> {
    let module = expressions.module();
    let instruction = module.instruction(user)?;
    let mut assumed = branched_on(module, tree, instruction.parent)?;
    if instruction.opcode != Opcode::Phi
        && let Some(result) = instruction.result
    {
        assumed.extend(propagates_poison_of(module, result)?);
    }
    normalization_adds_poison(expressions, expression, &assumed)
}
