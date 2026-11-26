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
    may_be_poison_at(module, value, DEPTH, &Plain::default())
}

/// Instructions whose poison-generating flags count as gone: Rust clears the wrap flags of a
/// reused counter's updates later than Python does (`plain_soon`).
pub type Plain = std::collections::HashSet<crate::llvm_ir::InstructionId>;

fn may_be_poison_at(
    module: &Module,
    value: ValueId,
    depth: u32,
    plain: &Plain,
) -> Result<bool, IrError> {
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
    if depth == 0 || !poison_only_from_operands(module, instruction, plain.contains(&id))? {
        return Ok(true);
    }
    for operand in operand_values(module, instruction)? {
        if may_be_poison_at(module, operand, depth - 1, plain)? {
            return Ok(true);
        }
    }
    Ok(false)
}

/// Python's `_poison_only_from_operands`: whether `instruction` is poison only where an operand
/// is: flag-free arithmetic, a cast, compare or select, or a shift by a constant within the
/// width, and address arithmetic without `inbounds` and wrap flags.
fn poison_only_from_operands(
    module: &Module,
    instruction: &crate::llvm_ir::Instruction,
    flagless: bool,
) -> Result<bool, IrError> {
    if instruction.opcode == Opcode::GetElementPtr {
        let Some(properties) = instruction.gep_properties() else {
            return Ok(false);
        };
        return Ok(properties.ptr_add
            || flagless
            || !(properties.inbounds || properties.nusw || properties.nuw));
    }
    if !(plain(instruction.opcode) || shift(instruction.opcode))
        || (!flagless && poison_flags(instruction))
    {
        return Ok(false);
    }
    if shift(instruction.opcode) {
        let bits = match instruction.result {
            Some(result) => match module.resolve_type(&module.value(result)?.ty) {
                Ok(Type::Integer(bits)) => i64::from(*bits),
                _ => return Ok(false),
            },
            None => return Ok(false),
        };
        let amount = module.value(operand_values(module, instruction)?[1])?;
        let amount = match (&amount.kind, &amount.constant) {
            (ValueKind::Constant, Some(Constant::Integer(v))) => v.to_bigint(),
            (ValueKind::Constant, Some(Constant::Bool(b))) => {
                num_bigint::BigInt::from(i64::from(*b))
            }
            _ => return Ok(false),
        };
        return Ok(amount >= num_bigint::BigInt::from(0) && amount < num_bigint::BigInt::from(bits));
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
    steps: bool,
) -> Result<(), RecurrenceError> {
    for &(term, _) in linear.terms() {
        collect_term(expressions, term, found, steps)?;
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
    steps: bool,
) -> Result<(), RecurrenceError> {
    match expressions.term(term)? {
        Term::Value(value) => push(found, PoisonInput::Value(*value)),
        Term::Recurrence { start, step, .. } => {
            collect_values(expressions, start, found, steps)?;
            if steps {
                collect_values(expressions, step, found, true)?;
            }
        }
        Term::Quotient { numerator, .. } => collect_values(expressions, numerator, found, steps)?,
        Term::MinMax { operands, .. } => {
            for operand in operands {
                collect_values(expressions, operand, found, steps)?;
            }
        }
        Term::Extended { value, .. } => collect_values(expressions, value, found, steps)?,
        Term::Product { factors, .. } => {
            for factor in factors {
                match factor {
                    Factor::Sum(linear) => collect_values(expressions, linear, found, steps)?,
                    Factor::Term(inner) => match expressions.term(*inner)? {
                        Term::Extended { .. } | Term::Quotient { .. } | Term::MinMax { .. } => {
                            collect_term(expressions, *inner, found, steps)?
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
///
/// With `always`, only the inputs the form reads in every iteration: without the steps of
/// enclosing recurrences, which are multiplied by a count that is 0 in their first iteration.
pub fn poison_inputs(
    expressions: &RecurrenceExpressions<'_>,
    linear: &Linear,
    always: bool,
) -> Result<Vec<PoisonInput>, RecurrenceError> {
    let module = expressions.module();
    let mut found = Vec::new();
    collect_values(expressions, linear, &mut found, !always)?;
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
    let start = poison_inputs(expressions, &expression.start, true)?;
    for input in poison_inputs(expressions, &expression.step, false)? {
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

fn phi_incoming_values(
    module: &Module,
    instruction: &crate::llvm_ir::Instruction,
) -> Result<Vec<(ValueId, crate::llvm_ir::BlockId)>, IrError> {
    let mut values = Vec::new();
    for pair in instruction.phi_incomings().ok_or(IrError::InvalidPhi)? {
        let value = module
            .operand(pair.value)?
            .value
            .ok_or(IrError::BrokenLink)?;
        let block = module.phi_incoming_edge(pair.value)?.source;
        values.push((value, block));
    }
    Ok(values)
}

/// Python's `poison_sources`: the values that may make `value` poison. None where it cannot be
/// poison, the operands' sources for flag-free arithmetic, casts, compares and selects, those of
/// the incoming values for a phi, and the value itself otherwise; a value in `known` is a source
/// of its own too. `sub i64 %x, %x` has the source `%x`, though it is 0 wherever it is not
/// poison.
pub fn poison_sources(
    module: &Module,
    value: ValueId,
    known: &[PoisonInput],
) -> Result<Vec<ValueId>, IrError> {
    poison_sources_with(module, value, known, &Plain::default())
}

/// [`poison_sources`] with the flags of `plain`'s instructions taken as gone.
pub fn poison_sources_with(
    module: &Module,
    value: ValueId,
    known: &[PoisonInput],
    plain: &Plain,
) -> Result<Vec<ValueId>, IrError> {
    let mut found: Vec<ValueId> = Vec::new();
    let mut phis = std::collections::HashSet::new();
    let mut pending = vec![(value, DEPTH)];
    while let Some((current, left)) = pending.pop() {
        if found.contains(&current) || !may_be_poison_at(module, current, DEPTH, plain)? {
            continue;
        }
        if known.contains(&PoisonInput::Value(current)) {
            found.push(current);
            continue;
        }
        let id = match module.value(current)?.kind {
            ValueKind::Instruction(id) => Some(id),
            _ => None,
        };
        let instruction = id.map(|id| module.instruction(id)).transpose()?;
        if let Some(instruction) = instruction
            && instruction.opcode == Opcode::Phi
            && left > 0
        {
            // A phi is poison where the value it takes is; a cycle adds nothing.
            if phis.insert(current) {
                for (incoming, _) in phi_incoming_values(module, instruction)? {
                    pending.push((incoming, left - 1));
                }
            }
            continue;
        }
        if left > 0
            && let Some(instruction) = instruction
            && poison_only_from_operands(
                module,
                instruction,
                id.is_some_and(|id| plain.contains(&id)),
            )?
        {
            for operand in operand_values(module, instruction)? {
                pending.push((operand, left - 1));
            }
            continue;
        }
        found.push(current);
    }
    Ok(found)
}

/// Python's `_increment_steps`: the steps the increments from `phi` to `increment` add, which
/// the plain-increment test accepted.
fn increment_steps(
    module: &Module,
    phi: ValueId,
    increment: ValueId,
    steps: &mut Vec<ValueId>,
) -> Result<(), IrError> {
    if let ValueKind::Instruction(id) = module.value(increment)?.kind
        && module.instruction(id)?.opcode == Opcode::Phi
    {
        for (incoming, _) in phi_incoming_values(module, module.instruction(id)?)? {
            increment_steps(module, phi, incoming, steps)?;
        }
        return Ok(());
    }
    let mut current = increment;
    while current != phi {
        let ValueKind::Instruction(id) = module.value(current)?.kind else {
            return Err(IrError::BrokenLink);
        };
        let operands = operand_values(module, module.instruction(id)?)?;
        steps.push(operands[1]);
        current = operands[0];
    }
    Ok(())
}

/// Python's `_reuse_adds_poison` (`lsr_expand.py`): whether header phi `phi` may be poison
/// where an expansion of `described`, its description, is not, which equal descriptions do not
/// rule out: `(%x - %x) - 1` is described as -1, but is poison where `%x` is. Its start must
/// have no source of poison the description's start does not read, and its steps none that the
/// start or step do not.
pub fn reuse_adds_poison(
    expressions: &RecurrenceExpressions<'_>,
    phi: ValueId,
    latch: crate::llvm_ir::BlockId,
    increment: ValueId,
    described: &super::recurrence::Expression,
) -> Result<bool, RecurrenceError> {
    let module = expressions.module();
    let mut start_inputs = poison_inputs(expressions, &described.start, true)?;
    if let Some(base) = described.base
        && !start_inputs.contains(&PoisonInput::Value(base))
    {
        start_inputs.push(PoisonInput::Value(base));
    }
    let step_inputs = poison_inputs(expressions, &described.step, true)?;
    let ValueKind::Instruction(id) = module.value(phi)?.kind else {
        return Err(IrError::InvalidPhi.into());
    };
    for (incoming, block) in phi_incoming_values(module, module.instruction(id)?)? {
        if block == latch {
            continue;
        }
        for source in poison_sources(module, incoming, &start_inputs)? {
            if !start_inputs.contains(&PoisonInput::Value(source)) {
                return Ok(true);
            }
        }
    }
    let mut steps = Vec::new();
    increment_steps(module, phi, increment, &mut steps)?;
    let mut inputs = start_inputs;
    for input in step_inputs {
        if !inputs.contains(&input) {
            inputs.push(input);
        }
    }
    for step in steps {
        for source in poison_sources(module, step, &inputs)? {
            if !inputs.contains(&PoisonInput::Value(source)) {
                return Ok(true);
            }
        }
    }
    Ok(false)
}

/// Python's `_PhiPoison`: what may make a header phi poison besides itself, and the
/// poison-generating flags of its increment (integer flags, or a GEP's inbounds, nusw, nuw).
#[derive(Clone, Debug, PartialEq, Eq)]
pub struct PhiPoison {
    sources: Vec<ValueId>,
    /// nsw, nuw, exact, disjoint, nneg, samesign.
    flags: [bool; 6],
    gep: [bool; 3],
}

fn flag_bits(instruction: &crate::llvm_ir::Instruction) -> [bool; 6] {
    let integer = instruction.integer_flags().unwrap_or_default();
    let cast = instruction.cast_flags().unwrap_or_default();
    let samesign = instruction.icmp_properties().is_some_and(|p| p.samesign);
    [
        integer.nsw || cast.nsw,
        integer.nuw || cast.nuw,
        integer.exact,
        integer.disjoint,
        cast.nneg,
        samesign,
    ]
}

/// Python's `_congruent_poison`: the sources of the start of header phi `phi` and of what its
/// increment adds, and the poison-generating flags of an increment that adds to the phi.
pub fn congruent_poison(
    module: &Module,
    phi: ValueId,
    latch: crate::llvm_ir::BlockId,
) -> Result<PhiPoison, IrError> {
    let mut sources: Vec<ValueId> = Vec::new();
    let add = |sources: &mut Vec<ValueId>, found: Vec<ValueId>| {
        for source in found {
            if !sources.contains(&source) {
                sources.push(source);
            }
        }
    };
    let ValueKind::Instruction(id) = module.value(phi)?.kind else {
        return Err(IrError::InvalidPhi);
    };
    let incoming = phi_incoming_values(module, module.instruction(id)?)?;
    for &(value, block) in &incoming {
        if block != latch {
            add(&mut sources, poison_sources(module, value, &[])?);
        }
    }
    let increment = incoming
        .iter()
        .find(|&&(_, block)| block == latch)
        .ok_or(IrError::InvalidPhi)?
        .0;
    let mut flags = [false; 6];
    let mut gep = [false; 3];
    let instruction = match module.value(increment)?.kind {
        ValueKind::Instruction(id) => Some(module.instruction(id)?),
        _ => None,
    };
    let operands = match instruction {
        Some(instruction) => operand_values(module, instruction)?,
        None => Vec::new(),
    };
    let reads_phi = operands.first() == Some(&phi);
    match instruction {
        Some(instruction)
            if reads_phi
                && (matches!(instruction.opcode, Opcode::Add | Opcode::Sub)
                    || (instruction.opcode == Opcode::GetElementPtr
                        && instruction.gep_properties().is_some_and(|p| p.ptr_add))) =>
        {
            add(&mut sources, poison_sources(module, operands[1], &[])?);
            flags = flag_bits(instruction);
        }
        Some(instruction) if reads_phi && instruction.opcode == Opcode::GetElementPtr => {
            for &index in &operands[1..] {
                add(&mut sources, poison_sources(module, index, &[])?);
            }
            let properties = instruction.gep_properties().ok_or(IrError::BrokenLink)?;
            gep = [properties.inbounds, properties.nusw, properties.nuw];
        }
        _ => {
            let found: Vec<ValueId> = poison_sources(module, increment, &[])?
                .into_iter()
                .filter(|&source| source != phi)
                .collect();
            add(&mut sources, found);
        }
    }
    Ok(PhiPoison {
        sources,
        flags,
        gep,
    })
}

/// Python's `_poison_within`: whether a phi with poison `kept` may replace one with
/// `replaced`, being poison in no case where the other is not.
pub fn poison_within(kept: &PhiPoison, replaced: &PhiPoison) -> bool {
    kept.sources.iter().all(|s| replaced.sources.contains(s))
        && kept
            .flags
            .iter()
            .zip(&replaced.flags)
            .all(|(&flag, &other)| !flag || other)
        && kept
            .gep
            .iter()
            .zip(&replaced.gep)
            .all(|(&flag, &other)| !flag || other)
}

/// Python's `expression_values` (`recurrence.py`): the values an expansion of `expression`
/// reads, its base and those of its start and step, nested in their terms too.
pub fn expression_values(
    expressions: &RecurrenceExpressions<'_>,
    expression: &super::recurrence::Expression,
) -> Result<Vec<PoisonInput>, RecurrenceError> {
    let mut found = Vec::new();
    if let Some(base) = expression.base {
        found.push(PoisonInput::Value(base));
    }
    collect_values(expressions, &expression.start, &mut found, true)?;
    collect_values(expressions, &expression.step, &mut found, true)?;
    Ok(found)
}
