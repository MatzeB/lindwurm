//! Reference IV-chain grouping and register heuristic; no graph rewriting.
use super::*;
use crate::llvm_analysis::{
    lsr_registers::Registers,
    recurrence::{Term, TermId},
};
use crate::llvm_ir::OperandOwner;
use num_bigint::BigInt;

pub const MAX_CHAINS: usize = 8;

#[derive(Clone, Debug, PartialEq, Eq, Hash)]
pub enum ChainBase {
    Constant,
    Value(ValueId),
    Term(TermId),
    Expression(Box<Expression>),
}
#[derive(Clone, Debug, PartialEq, Eq)]
pub struct ChainIncrement {
    pub use_: ChainUse,
    /// Full head expression, or invariant delta from the previous link.
    pub increment: Expression,
}
#[derive(Clone, Debug, PartialEq, Eq)]
pub struct Chain {
    pub base: ChainBase,
    pub increments: Vec<ChainIncrement>,
    pub far_users: HashSet<InstructionId>,
    pub near_users: HashSet<InstructionId>,
    /// The reference register-count heuristic, not detailed target costing.
    pub profitable: bool,
    /// Captured before ordinary fixups can replace a profitable head's operand.
    pub source: Option<ValueId>,
}
#[derive(Clone, Debug, PartialEq, Eq)]
pub struct ChainCollection {
    pub header: BlockId,
    pub latch: BlockId,
    /// Includes rejected chains for inspection; profitable marks survivors.
    pub chains: Vec<Chain>,
}

/// Group candidate uses by native expression base, operand width/type and
/// invariant increments. Tracks near/far instruction users, applies the reference
/// register-count heuristic and captures profitable chain sources. At most eight
/// chains are started, including chains later found unprofitable.
///
/// No fixups are suppressed or operands rewritten. All expressions and term
/// keys belong to this analysis arena; rebuild after graph mutation. Returns
/// None without a unique latch and retains collect_chain_uses' typed errors.
pub fn collect_chains(
    analysis: &mut LoopRecurrences<'_>,
    header: BlockId,
    processed: &HashSet<InstructionId>,
) -> Result<Option<ChainCollection>, RecurrenceError> {
    let Some(inventory) = collect_chain_uses(analysis, header, processed)? else {
        return Ok(None);
    };
    let mut chains: Vec<Chain> = Vec::new();
    let mut pending = inventory.uses.iter().peekable();
    for user in inventory.body_users {
        for chain in &mut chains {
            chain.near_users.remove(&user);
        }
        while pending
            .peek()
            .is_some_and(|u| u.kind == ChainUseKind::Body && u.user == user)
        {
            add_use(
                analysis,
                header,
                &mut chains,
                pending.next().unwrap(),
                processed,
            )?;
        }
    }
    for use_ in pending {
        add_use(analysis, header, &mut chains, use_, processed)?;
    }
    for chain in &mut chains {
        chain.profitable = profitable(analysis, header, chain)?;
        if chain.profitable {
            chain.source = source(analysis, header, chain)?;
        }
    }
    Ok(Some(ChainCollection {
        header,
        latch: inventory.latch,
        chains,
    }))
}

fn base(
    analysis: &LoopRecurrences<'_>,
    expression: &Expression,
) -> Result<ChainBase, RecurrenceError> {
    if let Some(value) = expression.base {
        return Ok(ChainBase::Value(value));
    }
    let terms = expression.start.terms();
    if terms.is_empty() {
        return Ok(ChainBase::Constant);
    }
    if expression.start.constant().to_bigint() == BigInt::from(0)
        && let [(term, coefficient)] = terms
        && coefficient.to_bigint() == BigInt::from(1)
        && let Term::Extended { value, .. } = analysis.expressions().term(*term)?
        && value.constant().to_bigint() == BigInt::from(0)
        && let [(inner, factor)] = value.terms()
        && factor.to_bigint() == BigInt::from(1)
        && let Term::Value(value) = analysis.expressions().term(*inner)?
    {
        return Ok(ChainBase::Value(*value));
    }
    let mut ordered = Vec::new();
    for &(term, ref coefficient) in terms {
        let kind = analysis.expressions().term(term)?;
        let rank =
            if coefficient.to_bigint() != BigInt::from(1) || matches!(kind, Term::Product { .. }) {
                2
            } else {
                match kind {
                    Term::Extended { .. } => 1,
                    Term::Quotient { .. } => 3,
                    Term::Recurrence { .. } | Term::MinMax { .. } => 4,
                    _ => 5,
                }
            };
        ordered.push((rank, term, coefficient));
    }
    ordered.sort_by_key(|(rank, _, _)| *rank);
    for (_, term, coefficient) in ordered.into_iter().rev() {
        if coefficient.to_bigint() == BigInt::from(1) {
            return Ok(match analysis.expressions().term(term)? {
                Term::Value(v) => ChainBase::Value(*v),
                _ => ChainBase::Term(term),
            });
        }
    }
    Ok(ChainBase::Expression(Box::new(expression.clone())))
}

fn high_cost(
    analysis: &mut LoopRecurrences<'_>,
    expression: &Expression,
) -> Result<bool, RecurrenceError> {
    for &(term, _) in expression.start.terms() {
        match analysis.expressions().term(term)?.clone() {
            Term::Quotient { .. } => return Ok(true),
            Term::Recurrence {
                header,
                start,
                step,
            } => {
                let mut existing = false;
                for &id in analysis.module().block(header)?.instructions() {
                    let phi = analysis.module().instruction(id)?;
                    if phi.opcode != Opcode::Phi {
                        break;
                    }
                    if let Some(value) =
                        analysis.describe(header, phi.result.ok_or(IrError::InvalidPhi)?)?
                        && value.base.is_none()
                        && value.start == start
                        && value.step == step
                    {
                        existing = true;
                        break;
                    }
                }
                if !existing {
                    return Ok(true);
                }
            }
            _ => {}
        }
    }
    Ok(!expression.has_zero_step())
}

fn add_use(
    analysis: &mut LoopRecurrences<'_>,
    header: BlockId,
    chains: &mut Vec<Chain>,
    use_: &ChainUse,
    processed: &HashSet<InstructionId>,
) -> Result<(), RecurrenceError> {
    let key = base(analysis, &use_.expression)?;
    let mut found = None;
    for (index, chain) in chains.iter().enumerate() {
        let previous = chain.increments.last().unwrap();
        if chain.base != key
            || analysis.module().value(previous.use_.wide_operand)?.ty
                != analysis.module().value(use_.wide_operand)?.ty
            || (use_.kind == ChainUseKind::LatchPhi && previous.use_.kind == ChainUseKind::LatchPhi)
        {
            continue;
        }
        let Some(increment) = Registers::new(analysis, header)?.add(
            &use_.expression,
            &previous.use_.expression,
            -1,
        )?
        else {
            continue;
        };
        if !increment.has_zero_step() {
            continue;
        }
        if Registers::new(analysis, header)?
            .constant_value(&increment)?
            .is_none()
        {
            let from_head = Registers::new(analysis, header)?.add(
                &use_.expression,
                &chain.increments[0].use_.expression,
                -1,
            )?;
            if let Some(value) = from_head
                && Registers::new(analysis, header)?
                    .constant_value(&value)?
                    .is_some()
            {
                continue;
            }
        }
        if !high_cost(analysis, &increment)? {
            found = Some((index, increment));
            break;
        }
    }
    let (index, increment) = if let Some(found) = found {
        found
    } else {
        if use_.kind == ChainUseKind::LatchPhi
            || chains.len() >= MAX_CHAINS
            || use_.expression.has_zero_step()
        {
            return Ok(());
        }
        chains.push(Chain {
            base: key,
            increments: Vec::new(),
            far_users: HashSet::new(),
            near_users: HashSet::new(),
            profitable: false,
            source: None,
        });
        (chains.len() - 1, use_.expression.clone())
    };
    let chain = &mut chains[index];
    chain.increments.push(ChainIncrement {
        use_: use_.clone(),
        increment: increment.clone(),
    });
    if !Registers::new(analysis, header)?.is_zero(&increment)? {
        chain.far_users.extend(chain.near_users.drain());
    }
    let links: HashSet<_> = chain.increments.iter().map(|i| i.use_.user).collect();
    for use_ in analysis.module().value_uses(use_.operand)? {
        let OperandOwner::Instruction(other) = use_.owner else {
            continue;
        };
        if links.contains(&other)
            || (processed.contains(&other) && scev_described(analysis, header, other)?)
        {
            continue;
        }
        chain.near_users.insert(other);
    }
    chain.far_users.remove(&use_.user);
    Ok(())
}

fn profitable(
    analysis: &mut LoopRecurrences<'_>,
    header: BlockId,
    chain: &Chain,
) -> Result<bool, RecurrenceError> {
    if chain.increments.len() < 2 || !chain.far_users.is_empty() {
        return Ok(false);
    }
    let mut cost = 1i32;
    let tail = &chain.increments.last().unwrap().use_;
    if tail.kind == ChainUseKind::LatchPhi
        && analysis
            .describe(
                header,
                analysis
                    .module()
                    .instruction(tail.user)?
                    .result
                    .ok_or(IrError::InvalidPhi)?,
            )?
            .as_ref()
            == Some(&chain.increments[0].increment)
    {
        cost -= 1;
    }
    let mut last = None;
    let (mut constants, mut variables, mut reused) = (0, 0, 0);
    for link in chain.increments.iter().skip(1) {
        if Registers::new(analysis, header)?.is_zero(&link.increment)? {
            continue;
        }
        if Registers::new(analysis, header)?
            .constant_value(&link.increment)?
            .is_some()
        {
            constants += 1;
            continue;
        }
        if last == Some(&link.increment) {
            reused += 1;
        } else {
            variables += 1;
        }
        last = Some(&link.increment);
    }
    if constants > 1 {
        cost -= 1;
    }
    Ok(cost + variables - reused < 0)
}

fn source(
    analysis: &mut LoopRecurrences<'_>,
    header: BlockId,
    chain: &Chain,
) -> Result<Option<ValueId>, RecurrenceError> {
    let head = &chain.increments[0];
    for &slot in analysis.module().instruction(head.use_.user)?.operands() {
        let operand = analysis
            .module()
            .operand(slot)?
            .value
            .ok_or(IrError::BrokenLink)?;
        if !matches!(
            analysis.module().value(operand)?.kind,
            ValueKind::Instruction(_)
        ) {
            continue;
        }
        let Some(described) = analysis.describe(header, operand)? else {
            continue;
        };
        if described.has_zero_step() {
            continue;
        }
        let wide = match analysis.module().value(operand)?.kind {
            ValueKind::Instruction(id)
                if analysis.module().instruction(id)?.opcode == Opcode::Trunc =>
            {
                let slot = *analysis
                    .module()
                    .instruction(id)?
                    .operands()
                    .first()
                    .ok_or(IrError::BrokenLink)?;
                analysis
                    .module()
                    .operand(slot)?
                    .value
                    .ok_or(IrError::BrokenLink)?
            }
            _ => operand,
        };
        if described == head.increment
            || analysis.describe(header, wide)?.as_ref() == Some(&head.increment)
        {
            return Ok(Some(wide));
        }
    }
    Ok(None)
}
