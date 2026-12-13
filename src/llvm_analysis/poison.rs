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
use crate::hash::HashSet;
use crate::llvm_ir::{
    Attribute, AttributeKind, Constant, IrError, Module, Opcode, Type, ValueId, ValueKind,
};

const DEPTH: u32 = 6;

/// Python's `_MIN_MAX`: intrinsics poison only where an operand is.
const MIN_MAX: [&str; 4] = ["llvm.smax.", "llvm.umax.", "llvm.smin.", "llvm.umin."];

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
fn poison_flags(instruction: crate::llvm_ir::InstructionRef<'_>) -> bool {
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
    instruction: crate::llvm_ir::InstructionRef<'_>,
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
pub type Plain = crate::hash::HashSet<crate::llvm_ir::InstructionId>;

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
                data.constant(),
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
                .argument_attributes(index as usize)
                .is_some_and(noundef));
        }
        ValueKind::Instruction(id) => id,
        _ => return Ok(true),
    };
    let instruction = module.instruction(id)?;
    match instruction.opcode {
        Opcode::Freeze => return Ok(false),
        Opcode::Call | Opcode::Invoke | Opcode::CallBr
            if !poison_only_from_operands(module, instruction, plain.contains(&id))? =>
        {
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
    instruction: crate::llvm_ir::InstructionRef<'_>,
    flagless: bool,
) -> Result<bool, IrError> {
    match instruction.opcode {
        Opcode::PtrToInt | Opcode::IntToPtr => return Ok(true),
        Opcode::UDiv | Opcode::URem | Opcode::SDiv | Opcode::SRem => {
            // Only a constant divisor rules out undefined behaviour, which is not poison but
            // must not be speculated either; `exact` is a flag.
            if !flagless && poison_flags(instruction) {
                return Ok(false);
            }
            let divisor = module.value(operand_values(module, instruction)?[1])?;
            let (zero, all_ones) = match (&divisor.kind, divisor.constant()) {
                (ValueKind::Constant, Some(Constant::Integer(v))) => {
                    let v = v.to_bigint();
                    (
                        v == num_bigint::BigInt::from(0),
                        v == num_bigint::BigInt::from(-1),
                    )
                }
                (ValueKind::Constant, Some(Constant::Bool(b))) => (!*b, *b),
                _ => return Ok(false),
            };
            let signed = matches!(instruction.opcode, Opcode::SDiv | Opcode::SRem);
            return Ok(!(zero || (signed && all_ones)));
        }
        Opcode::Call => {
            let Some(call) = instruction.call_operands() else {
                return Ok(false);
            };
            let callee = module
                .operand(call.callee)?
                .value
                .ok_or(IrError::BrokenLink)?;
            let name = module.name(callee)?.unwrap_or_default();
            return Ok(MIN_MAX
                .iter()
                .any(|prefix| name.starts_with(prefix.as_bytes())));
        }
        _ => {}
    }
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
            Some(result) => match module.resolve_type(module.value_type(result)?) {
                Ok(Type::Integer(bits)) => i64::from(*bits),
                _ => return Ok(false),
            },
            None => return Ok(false),
        };
        let amount = module.value(operand_values(module, instruction)?[1])?;
        let amount = match (&amount.kind, amount.constant()) {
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
    let mut seen = crate::hash::HashSet::default();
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

/// Python's `_post_increment_adds_poison`: whether a use by `user` reading the counter
/// `expression` after the increment adds poison, beyond what dominating code makes undefined
/// and what the user is poison with anyway.
pub fn post_increment_adds_poison(
    expressions: &RecurrenceExpressions<'_>,
    tree: &crate::graph::dominance::DominatorTree<crate::llvm_ir::BlockId>,
    user: crate::llvm_ir::InstructionId,
    expression: &super::recurrence::Expression,
) -> Result<bool, RecurrenceError> {
    if !normalization_adds_poison(expressions, expression, &[])? {
        // Most do not, and what dominating code says takes a walk.
        return Ok(false);
    }
    let module = expressions.module();
    let instruction = module.instruction(user)?;
    // Python's `_assumed_before`: code of a block that strictly dominates the user's.
    let mut assumed = match tree.immediate_dominator(instruction.parent) {
        Some(dominator) => assumed_not_poison_once(module, tree, dominator)?,
        None => Vec::new(),
    };
    if instruction.opcode != Opcode::Phi
        && let Some(result) = instruction.result
    {
        assumed.extend(propagates_poison_of(module, result)?);
    }
    normalization_adds_poison(expressions, expression, &assumed)
}

fn phi_incoming_values(
    module: &Module,
    instruction: crate::llvm_ir::InstructionRef<'_>,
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
    let mut phis = crate::hash::HashSet::default();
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
        if left > 0
            && let Some(instruction) = instruction
            && propagating(instruction.opcode)
        {
            // Poison where a flag does not hold, and where an operand is.
            for operand in operand_values(module, instruction)? {
                pending.push((operand, left - 1));
            }
        }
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

/// What Python's `_reuse_adds_poison` (`lsr_expand.py`) reads of a header phi's description:
/// the inputs its start always reads (with its base), and those of its step.
#[derive(Clone, Debug, PartialEq, Eq)]
pub struct ReuseInputs {
    pub latch: crate::llvm_ir::BlockId,
    pub preheader: crate::llvm_ir::BlockId,
    start: Vec<PoisonInput>,
    step: Vec<PoisonInput>,
}

impl ReuseInputs {
    pub fn new(
        expressions: &RecurrenceExpressions<'_>,
        latch: crate::llvm_ir::BlockId,
        preheader: crate::llvm_ir::BlockId,
        described: &super::recurrence::Expression,
    ) -> Result<Self, RecurrenceError> {
        let mut start = poison_inputs(expressions, &described.start, true)?;
        if let Some(base) = described.base
            && !start.contains(&PoisonInput::Value(base))
        {
            start.push(PoisonInput::Value(base));
        }
        let step = poison_inputs(expressions, &described.step, true)?;
        Ok(Self {
            latch,
            preheader,
            start,
            step,
        })
    }
}

/// Python's `poison_only_without_flags`: whether `value` has poison-generating flags and would
/// be poison only where an operand is without them: `add nsw i64 %x, 1` or `zext nneg i32 %x to
/// i64`. A rewrite that clears them takes it out of `poison_sources()`, whose answer already
/// holds its operands'.
pub fn poison_only_without_flags(module: &Module, value: ValueId) -> Result<bool, IrError> {
    let ValueKind::Instruction(id) = module.value(value)?.kind else {
        return Ok(false);
    };
    let instruction = module.instruction(id)?;
    if !propagating(instruction.opcode)
        || !(plain(instruction.opcode) || shift(instruction.opcode))
        || !poison_flags(instruction)
    {
        return Ok(false);
    }
    if shift(instruction.opcode) {
        return poison_only_from_operands(module, instruction, true);
    }
    Ok(true)
}

/// Python's `_flagged_only`: whether every source not in `inputs` is poison only through flags,
/// which go into `flagged`.
fn flagged_only(
    module: &Module,
    sources: &[ValueId],
    inputs: &[PoisonInput],
    flagged: &mut Vec<crate::llvm_ir::InstructionId>,
) -> Result<bool, IrError> {
    for &source in sources {
        if inputs.contains(&PoisonInput::Value(source)) {
            continue;
        }
        if !poison_only_without_flags(module, source)? {
            return Ok(false);
        }
        let ValueKind::Instruction(id) = module.value(source)?.kind else {
            return Ok(false);
        };
        if !flagged.contains(&id) {
            flagged.push(id);
        }
    }
    Ok(true)
}

/// Python's `_reuse_poison`: none where header phi `phi` may be poison where an expansion of its
/// description is not, which equal descriptions do not rule out: `(%x - %x) - 1` is described as
/// -1, but is poison where `%x` is. Its start must have no source of poison the description's
/// start does not read, and its steps none that the start or step do not; values in `assumed`
/// cannot be poison when the loop is entered. Otherwise the instructions whose flags must go for
/// that, as for a start `zext nneg i32 %n to i64` of the description's `zext i32 %n to i64`. The
/// flags of `plain`'s instructions count as gone.
pub fn reuse_poison(
    module: &Module,
    phi: ValueId,
    increment: ValueId,
    inputs: &ReuseInputs,
    assumed: &[ValueId],
    plain: &Plain,
) -> Result<Option<Vec<crate::llvm_ir::InstructionId>>, IrError> {
    let mut start_inputs = inputs.start.clone();
    for &value in assumed {
        if !start_inputs.contains(&PoisonInput::Value(value)) {
            start_inputs.push(PoisonInput::Value(value));
        }
    }
    let mut flagged = Vec::new();
    let ValueKind::Instruction(id) = module.value(phi)?.kind else {
        return Err(IrError::InvalidPhi);
    };
    for (incoming, block) in phi_incoming_values(module, module.instruction(id)?)? {
        if block == inputs.latch {
            continue;
        }
        let sources = poison_sources_with(module, incoming, &start_inputs, plain)?;
        if !flagged_only(module, &sources, &start_inputs, &mut flagged)? {
            return Ok(None);
        }
    }
    let mut steps = Vec::new();
    increment_steps(module, phi, increment, &mut steps)?;
    let mut all = start_inputs;
    for input in &inputs.step {
        if !all.contains(input) {
            all.push(*input);
        }
    }
    for step in steps {
        let sources = poison_sources_with(module, step, &all, plain)?;
        if !flagged_only(module, &sources, &all, &mut flagged)? {
            return Ok(None);
        }
    }
    Ok(Some(flagged))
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

fn flag_bits(instruction: crate::llvm_ir::InstructionRef<'_>) -> [bool; 6] {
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
/// `replaced`, being poison in no case where the other is not, values in `assumed` being no
/// poison.
pub fn poison_within(kept: &PhiPoison, replaced: &PhiPoison, assumed: &[ValueId]) -> bool {
    kept.sources
        .iter()
        .all(|s| replaced.sources.contains(s) || assumed.contains(s))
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

/// Python's `undefined_if_poison`: the operands of `instruction` that make it undefined
/// behaviour where they are poison: a branch's or switch's condition, an argument for a
/// `noundef` parameter and the callee of a call, the address of a memory access, and a divisor.
pub fn undefined_if_poison(
    module: &Module,
    instruction: crate::llvm_ir::InstructionRef<'_>,
) -> Result<Vec<ValueId>, IrError> {
    use crate::llvm_ir::InstructionOperands as Roles;
    let value = |slot| -> Result<ValueId, IrError> {
        module.operand(slot)?.value.ok_or(IrError::BrokenLink)
    };
    let operands = instruction.operands();
    Ok(match instruction.opcode {
        Opcode::Br if operands.len() == 3 => vec![value(operands[0])?],
        Opcode::Switch => vec![value(operands[0])?],
        Opcode::Load | Opcode::Store | Opcode::AtomicRmw | Opcode::CmpXchg => {
            match instruction.operand_roles() {
                Some(
                    Roles::Load { address }
                    | Roles::Store { address, .. }
                    | Roles::AtomicRmw { address, .. }
                    | Roles::CmpXchg { address, .. },
                ) => vec![value(address)?],
                _ => vec![],
            }
        }
        Opcode::UDiv | Opcode::SDiv | Opcode::URem | Opcode::SRem => vec![value(operands[1])?],
        Opcode::Call | Opcode::Invoke | Opcode::CallBr => {
            let Some(call) = instruction.call_operands() else {
                return Ok(vec![]);
            };
            let mut found = vec![value(call.callee)?];
            let attributes = instruction
                .call_properties()
                .map(|p| p.argument_attributes.as_slice())
                .unwrap_or_default();
            for (&argument, attributes) in call.arguments.iter().zip(attributes) {
                if noundef(attributes) {
                    found.push(value(argument)?);
                }
            }
            found
        }
        _ => vec![],
    })
}

/// Python's `assumed_not_poison`: the values that cannot be poison once `block` has run to its
/// end: those whose poison makes an instruction of `block` or of a block that dominates it
/// undefined behaviour, and what they propagate poison from. `cache` keeps the answer per
/// block.
pub fn assumed_not_poison(
    module: &Module,
    tree: &crate::graph::dominance::DominatorTree<crate::llvm_ir::BlockId>,
    block: crate::llvm_ir::BlockId,
    cache: &mut crate::hash::HashMap<crate::llvm_ir::BlockId, Vec<ValueId>>,
) -> Result<Vec<ValueId>, IrError> {
    if let Some(found) = cache.get(&block) {
        return Ok(found.clone());
    }
    let mut chain = Vec::new();
    let mut current = Some(block);
    while let Some(member) = current
        && !cache.contains_key(&member)
    {
        chain.push(member);
        current = tree.immediate_dominator(member);
    }
    let mut found = Assumed::from(current.map(|c| cache[&c].clone()).unwrap_or_default());
    for &member in chain.iter().rev() {
        found.add_block(module, member)?;
        cache.insert(member, found.values.clone());
    }
    Ok(found.values)
}

/// [`assumed_not_poison`] for a single question: without the answers for the blocks on the way,
/// each a copy of all values found so far.
pub fn assumed_not_poison_once(
    module: &Module,
    tree: &crate::graph::dominance::DominatorTree<crate::llvm_ir::BlockId>,
    block: crate::llvm_ir::BlockId,
) -> Result<Vec<ValueId>, IrError> {
    let mut chain = vec![block];
    while let Some(dominator) = tree.immediate_dominator(chain[chain.len() - 1]) {
        chain.push(dominator);
    }
    let mut found = Assumed::from(Vec::new());
    for &member in chain.iter().rev() {
        found.add_block(module, member)?;
    }
    Ok(found.values)
}

/// The values of [`assumed_not_poison`] in the order they are found, each once.
struct Assumed {
    values: Vec<ValueId>,
    seen: HashSet<ValueId>,
}
impl From<Vec<ValueId>> for Assumed {
    fn from(values: Vec<ValueId>) -> Self {
        let seen = values.iter().copied().collect();
        Assumed { values, seen }
    }
}
impl Assumed {
    fn add_block(
        &mut self,
        module: &Module,
        block: crate::llvm_ir::BlockId,
    ) -> Result<(), IrError> {
        for &id in module.block(block)?.instructions() {
            for operand in undefined_if_poison(module, module.instruction(id)?)? {
                for value in propagates_poison_of(module, operand)? {
                    if self.seen.insert(value) {
                        self.values.push(value);
                    }
                }
            }
        }
        Ok(())
    }
}
