//! Exact floating shadow counters for integer-to-float induction reads.
use crate::llvm_analysis::{
    iv_users::collect_counter_uses,
    lsr_policy::StrengthReductionPolicy,
    recurrence::{LoopRecurrences, RecurrenceError},
};
use crate::llvm_ir::{
    AttributeKind, BlockId, BranchOperands, Constant, DataLayout, FastMathFlags, IcmpPredicate,
    InstructionData, InstructionId, IrError, Module, Opcode, OperandId, Type, ValueId, ValueKind,
};
use num_bigint::BigInt;
use num_traits::Signed;

#[derive(Clone, Debug, PartialEq, Eq)]
pub enum ShadowInductionError {
    Ir(IrError),
    Recurrence(RecurrenceError),
}
impl From<IrError> for ShadowInductionError {
    fn from(error: IrError) -> Self {
        Self::Ir(error)
    }
}
impl From<RecurrenceError> for ShadowInductionError {
    fn from(error: RecurrenceError) -> Self {
        Self::Recurrence(error)
    }
}
impl std::fmt::Display for ShadowInductionError {
    fn fmt(&self, f: &mut std::fmt::Formatter<'_>) -> std::fmt::Result {
        write!(f, "{self:?}")
    }
}
impl std::error::Error for ShadowInductionError {}

/// Preparation snapshot. The conversion is retired; later DCE can also retire
/// the original integer counter/update or the newly emitted floating counter.
#[derive(Clone, Debug, PartialEq, Eq)]
pub struct ShadowInduction {
    pub conversion: InstructionId,
    pub integer_phi: InstructionId,
    pub shadow_phi: InstructionId,
    pub shadow_increment: InstructionId,
}
struct Plan {
    cast: InstructionId,
    phi: InstructionId,
    increment: InstructionId,
    incoming: Vec<(bool, BlockId)>,
    destination: Type,
    start: BigInt,
    step: BigInt,
    operation: Opcode,
}
fn input(module: &Module, slot: OperandId) -> Result<ValueId, IrError> {
    module.operand(slot)?.value.ok_or(IrError::BrokenLink)
}
fn instruction(module: &Module, value: ValueId) -> Result<Option<InstructionId>, IrError> {
    Ok(match module.value(value)?.kind {
        ValueKind::Instruction(id) => Some(id),
        _ => None,
    })
}
fn integer(module: &Module, value: ValueId) -> Result<Option<BigInt>, IrError> {
    Ok(match &module.value(value)?.constant {
        Some(Constant::Integer(v)) => Some(v.to_bigint()),
        Some(Constant::Bool(v)) => Some(BigInt::from(if *v { -1 } else { 0 })),
        _ => None,
    })
}
/// Python's `_exit_count_computable()`: whether SCEV would know how often the loop runs, every
/// exit testing a recurrence with a constant step against an invariant; the relational tests also
/// need the recurrence not to wrap. The exits go in function order, as describing operands ranks
/// new terms.
fn exit_count_computable(
    analysis: &mut LoopRecurrences<'_>,
    header: BlockId,
) -> Result<bool, ShadowInductionError> {
    let module = analysis.module();
    let natural = analysis
        .loop_info()
        .loop_for_header(header)?
        .ok_or(RecurrenceError::InvalidLoop(header))?;
    let function = module.block(header)?.parent;
    let mut exiting = Vec::new();
    for &block in module.function(function)?.blocks() {
        if natural.contains(block)
            && module
                .successors(block)?
                .iter()
                .any(|&s| !natural.contains(s))
        {
            exiting.push(block);
        }
    }
    for block in exiting {
        let &branch = module
            .block(block)?
            .instructions()
            .last()
            .ok_or(IrError::BrokenLink)?;
        let Some(BranchOperands::Conditional { condition, .. }) =
            module.instruction(branch)?.branch_operands()
        else {
            return Ok(false);
        };
        let Some(compare) = instruction(module, input(module, condition)?)? else {
            return Ok(false);
        };
        let compare = module.instruction(compare)?;
        let Some(predicate) = compare.icmp_predicate() else {
            return Ok(false);
        };
        let operands: Vec<ValueId> = compare
            .operands()
            .iter()
            .map(|&slot| input(module, slot))
            .collect::<Result<_, _>>()?;
        let mut varying = None;
        let mut count = 0;
        for &operand in &operands {
            let Some(described) = analysis.describe(header, operand)? else {
                return Ok(false);
            };
            if !described.has_zero_step() {
                count += 1;
                varying = Some((operand, described));
            }
        }
        let Some((operand, described)) = varying else {
            return Ok(false);
        };
        if count != 1 || !described.step.is_constant() {
            return Ok(false);
        }
        if !matches!(predicate, IcmpPredicate::Eq | IcmpPredicate::Ne) {
            let module = analysis.module();
            let Some(bits) = analysis
                .expressions()
                .type_bits(&module.value(operand)?.ty)?
            else {
                return Ok(false);
            };
            let signed = matches!(
                predicate,
                IcmpPredicate::Slt | IcmpPredicate::Sle | IcmpPredicate::Sgt | IcmpPredicate::Sge
            );
            if analysis
                .describe_extended(header, operand, signed, 2 * bits)?
                .is_none()
            {
                return Ok(false);
            }
        }
    }
    Ok(true)
}

fn plan(
    analysis: &mut LoopRecurrences<'_>,
    header: BlockId,
    policy: &impl StrengthReductionPolicy,
) -> Result<Option<Plan>, ShadowInductionError> {
    let module = analysis.module();
    let natural = analysis
        .loop_info()
        .loop_for_header(header)?
        .ok_or(RecurrenceError::InvalidLoop(header))?;
    let (Some(preheader), Some(latch)) = (natural.preheader(), natural.latch()) else {
        return Ok(None);
    };
    if !exit_count_computable(analysis, header)? {
        return Ok(None);
    }
    let uses = collect_counter_uses(analysis, header)?;
    for use_ in uses.uses {
        let cast = module.instruction(use_.user)?;
        let signed = match cast.opcode {
            Opcode::SIToFP => true,
            Opcode::UIToFP => false,
            _ => continue,
        };
        let destination = module
            .value(cast.result.ok_or(IrError::BrokenLink)?)?
            .ty
            .clone();
        let destination_type = module
            .resolve_type(&destination)
            .map_err(|_| IrError::InvalidType)?;
        if !policy.legal_shadow_float_type(destination_type) {
            continue;
        }
        let Some(precision) = destination_type.floating_precision() else {
            continue;
        };
        let source = input(module, cast.operands()[0])?;
        let Some(phi) = instruction(module, source)? else {
            continue;
        };
        let phi_data = module.instruction(phi)?;
        if phi_data.opcode != Opcode::Phi || phi_data.parent != header {
            continue;
        }
        let Some(incomings) = phi_data.phi_incomings() else {
            continue;
        };
        let incomings: Vec<_> = incomings.collect();
        if incomings.len() != 2 {
            continue;
        }
        let Some(bits) = analysis
            .expressions()
            .type_bits(&module.value(source)?.ty)?
        else {
            continue;
        };
        if bits > precision {
            continue;
        }
        let mut incoming = vec![];
        let (mut initial, mut increment) = (None, None);
        for pair in incomings {
            let predecessor = input(module, pair.predecessor)?;
            let ValueKind::Block(block) = module.value(predecessor)?.kind else {
                return Err(IrError::InvalidPhi.into());
            };
            let value = input(module, pair.value)?;
            if block == preheader && initial.is_none() {
                initial = Some(value);
                incoming.push((false, block));
            } else if block == latch && increment.is_none() {
                increment = Some(value);
                incoming.push((true, block));
            }
        }
        let (Some(initial), Some(increment)) = (initial, increment) else {
            continue;
        };
        let Some(mut start) = integer(module, initial)? else {
            continue;
        };
        let Some(increment) = instruction(module, increment)? else {
            continue;
        };
        let update = module.instruction(increment)?;
        let operation = match update.opcode {
            Opcode::Add => Opcode::FAdd,
            Opcode::Sub => Opcode::FSub,
            _ => continue,
        };
        let [a, b] = update.operands() else {
            return Err(IrError::InvalidOperandCount.into());
        };
        let (a, b) = (input(module, *a)?, input(module, *b)?);
        let step = if a == source {
            b
        } else if update.opcode == Opcode::Add && b == source {
            a
        } else {
            continue;
        };
        let Some(step) = integer(module, step)?.filter(|n| n.is_positive()) else {
            continue;
        };
        let Some(expression) = analysis.describe(header, source)? else {
            continue;
        };
        if expression.has_zero_step() {
            continue;
        }
        let no_wrap = analysis
            .expression_range(header, &expression, signed, 0)?
            .is_some();
        if !no_wrap {
            let Some(wide) = analysis.describe_extended(header, source, signed, 2 * bits)? else {
                continue;
            };
            let expected = if operation == Opcode::FSub {
                -&step
            } else {
                step.clone()
            };
            if !wide.step.is_constant() || wide.step.constant().to_bigint() != expected {
                continue;
            }
        }
        if !signed && start.is_negative() {
            start += BigInt::from(1) << bits;
        }
        return Ok(Some(Plan {
            cast: use_.user,
            phi,
            increment,
            incoming,
            destination,
            start,
            step,
            operation,
        }));
    }
    Ok(None)
}

/// Replace at most one eligible integer-to-float PHI read per loop with an
/// exact floating recurrence. The target controls legal scalar float types.
/// Source widths fit the destination precision; range or widened flag proofs
/// exclude integer wrap on defined reads. Strict-FP functions are declined:
/// an unused final floating update could otherwise change exception flags.
///
/// The source graph verifies before analysis. Emission stages two instructions
/// and rolls them back on failure; replacing conversion users is verified and
/// transactional. Interned constants may remain after an emission failure.
pub fn reduce_shadow_induction_in_loop(
    module: &mut Module,
    header: BlockId,
    layout: &DataLayout,
    policy: &impl StrengthReductionPolicy,
) -> Result<Option<ShadowInduction>, ShadowInductionError> {
    crate::llvm_transform::verify_between_passes(module)?;
    let function = module.block(header)?.parent;
    let mut analysis = super::loop_analysis::open(module, function, layout)?;
    analysis
        .loop_info()
        .loop_for_header(header)?
        .ok_or(RecurrenceError::InvalidLoop(header))?;
    if module
        .function_attributes(function)?
        .iter()
        .any(|a| a.kind() == Some(AttributeKind::StrictFP))
    {
        return Ok(None);
    }
    let Some(plan) = plan(&mut analysis, header, policy)? else {
        return Ok(None);
    };
    drop(analysis);
    let start = module
        .add_exact_integer_float_constant(plan.destination.clone(), plan.start)?
        .ok_or(IrError::InvalidConstant)?;
    let step = module
        .add_exact_integer_float_constant(plan.destination.clone(), plan.step)?
        .ok_or(IrError::InvalidConstant)?;
    let mut inserted = vec![];
    let emitted = (|| -> Result<_, IrError> {
        let phi = module.insert_instruction_with_operands_before(
            plan.phi,
            Opcode::Phi,
            Some((plan.destination.clone(), Some("IV.S.".into()))),
            InstructionData::Phi(FastMathFlags::default()),
            &[],
        )?;
        inserted.push(phi);
        let shadow = module.instruction(phi)?.result.ok_or(IrError::BrokenLink)?;
        let increment = module.insert_instruction_with_operands_before(
            plan.increment,
            plan.operation,
            Some((plan.destination, Some("IV.S.next.".into()))),
            InstructionData::FloatingArithmetic(FastMathFlags::default()),
            &[shadow, step],
        )?;
        inserted.push(increment);
        let next = module
            .instruction(increment)?
            .result
            .ok_or(IrError::BrokenLink)?;
        let incoming: Vec<_> = plan
            .incoming
            .iter()
            .map(|&(backedge, block)| (if backedge { next } else { start }, block))
            .collect();
        module.set_phi_incomings(phi, &incoming)?;
        let original = module
            .instruction(plan.cast)?
            .result
            .ok_or(IrError::BrokenLink)?;
        let assignments: Vec<_> = module
            .value(original)?
            .uses()
            .iter()
            .map(|&slot| (slot, shadow))
            .collect();
        module.set_function_operands_and_verify(function, &assignments)?;
        Ok((phi, increment))
    })();
    let (shadow_phi, shadow_increment) = match emitted {
        Ok(result) => result,
        Err(error) => {
            module.erase_instructions(&inserted)?;
            return Err(error.into());
        }
    };
    module.erase_instruction(plan.cast)?;
    crate::llvm_transform::verify_between_passes(module)?;
    Ok(Some(ShadowInduction {
        conversion: plan.cast,
        integer_phi: plan.phi,
        shadow_phi,
        shadow_increment,
    }))
}
