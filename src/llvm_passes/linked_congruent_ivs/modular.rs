//! Share only the observed low bits of plain integer recurrences.
//!
//! Equal strict seed dependencies, seeds differing by K modulo 2^b and
//! congruent literal steps imply C == S+K modulo 2^b at every header visit.
//! Plain arithmetic followed by plain truncation observes that same relation.
//! Wider escapes and promises before truncation invalidate this argument.
use super::*;
use crate::llvm_passes::lsr_expand::{InstructionEmitter, stable_value_for_congruence};
use num_bigint::BigInt;
use std::collections::{HashMap, HashSet};

struct Cycle {
    phi: ValueId,
    update: InstructionId,
    seed: ValueId,
    entry: BlockId,
    latch: BlockId,
    bits: u32,
    step: BigInt,
    private_update: bool,
}

fn integer(module: &Module, value: ValueId) -> Result<Option<BigInt>, IrError> {
    Ok(match &module.value(value)?.constant {
        Some(Constant::Integer(n)) => Some(n.to_bigint()),
        Some(Constant::Bool(n)) => Some(BigInt::from(u8::from(*n))),
        Some(Constant::ZeroInitializer) => Some(BigInt::from(0)),
        _ => None,
    })
}
fn operands(module: &Module, id: InstructionId) -> Result<Vec<ValueId>, IrError> {
    module
        .instruction(id)?
        .operands()
        .iter()
        .map(|&s| module.operand(s)?.value.ok_or(IrError::BrokenLink))
        .collect()
}

fn cycles(
    module: &Module,
    header: BlockId,
    live: &crate::llvm_passes::dce::LiveInstructions,
) -> Result<Vec<Cycle>, CongruentIvError> {
    let dominance = module.dominance_info(module.block(header)?.parent)?;
    let Some(tree) = dominance.dominator_tree() else {
        return Ok(vec![]);
    };
    if !tree.is_reachable(header) {
        return Ok(vec![]);
    }
    let predecessors: HashSet<_> = module.predecessors(header)?.into_iter().collect();
    let mut cycles = vec![];
    for &id in module.block(header)?.instructions() {
        let phi = module.instruction(id)?;
        if phi.opcode != Opcode::Phi {
            break;
        }
        let value = result(module, id)?;
        let Type::Integer(bits) = module.value(value)?.ty else {
            continue;
        };
        if !live.contains(module, &id)? || !phi.metadata().is_empty() || phi.operands().len() != 4 {
            continue;
        }
        let incoming = operands(module, id)?;
        for (back, initial) in [(0, 2), (2, 0)] {
            let ValueKind::Instruction(update) = module.value(incoming[back])?.kind else {
                continue;
            };
            let data = module.instruction(update)?;
            if !matches!(data.opcode, Opcode::Add | Opcode::Sub)
                || data.integer_flags() != Some(IntegerFlags::default())
                || !data.metadata().is_empty()
                || data.operands().len() != 2
            {
                continue;
            }
            let args = operands(module, update)?;
            if args[0] != value {
                continue;
            }
            let Some(mut step) = integer(module, args[1])? else {
                continue;
            };
            if data.opcode == Opcode::Sub {
                step = -step
            }
            let (ValueKind::Block(entry), ValueKind::Block(latch)) = (
                module.value(incoming[initial + 1])?.kind,
                module.value(incoming[back + 1])?.kind,
            ) else {
                continue;
            };
            if entry == latch
                || predecessors != HashSet::from([entry, latch])
                || !tree.is_reachable(entry)
                || !tree.is_reachable(latch)
                || !tree.is_reachable(data.parent)
                || tree.dominates(header, entry)
                || !tree.dominates(header, latch)
                || !tree.dominates(data.parent, latch)
                || !stable_value_for_congruence(module, incoming[initial])?
            {
                continue;
            }
            let uses = module.value(incoming[back])?.uses();
            let private_update =
                uses.len() == 1 && module.operand(uses[0])?.owner == OperandOwner::Instruction(id);
            cycles.push(Cycle {
                phi: value,
                update,
                seed: incoming[initial],
                entry,
                latch,
                bits,
                step,
                private_update,
            });
            break;
        }
    }
    Ok(cycles)
}

/// Return the widest observed truncation, rejecting any path that can observe
/// upper bits or promise-definedness before truncation. Traverse users rather
/// than operands; even one escaping address, update, freeze or compare blocks
/// the substitution. The private recurrence update is checked separately.
fn observed_bits(module: &Module, cycle: &Cycle) -> Result<Option<u32>, IrError> {
    if !cycle.private_update {
        return Ok(None);
    }
    let mut pending = vec![(cycle.phi, false)];
    let mut active = HashSet::new();
    let mut widths = HashMap::new();
    while let Some((value, ready)) = pending.pop() {
        if widths.contains_key(&value) {
            continue;
        }
        if !ready && !active.insert(value) {
            return Ok(None);
        }
        let mut width = 0;
        let mut children = vec![];
        for &slot in module.value(value)?.uses() {
            let OperandOwner::Instruction(user) = module.operand(slot)?.owner else {
                return Ok(None);
            };
            if value == cycle.phi && user == cycle.update {
                continue;
            }
            let inst = module.instruction(user)?;
            if !inst.metadata().is_empty() {
                return Ok(None);
            }
            if inst.opcode == Opcode::Trunc && inst.cast_flags() == Some(Default::default()) {
                let Type::Integer(bits) = module.value(result(module, user)?)?.ty else {
                    return Ok(None);
                };
                width = width.max(bits);
            } else if matches!(inst.opcode, Opcode::Add | Opcode::Sub | Opcode::Mul)
                && inst.integer_flags() == Some(Default::default())
            {
                children.push(result(module, user)?);
            } else {
                return Ok(None);
            }
        }
        if ready || children.iter().all(|child| widths.contains_key(child)) {
            for child in children {
                width = width.max(widths[&child]);
            }
            widths.insert(value, width);
            active.remove(&value);
        } else {
            pending.push((value, true));
            pending.extend(children.into_iter().map(|child| (child, false)));
        }
    }
    Ok(widths
        .get(&cycle.phi)
        .copied()
        .filter(|&n| n > 0 && n < cycle.bits))
}

#[derive(Clone)]
struct Form {
    constant: BigInt,
    coefficients: HashMap<ValueId, BigInt>,
    // Keep cancelled dependencies: algebraic zero can still carry poison.
    dependencies: HashSet<ValueId>,
}
enum Parts {
    Integer(BigInt),
    Atom,
    Sum(ValueId, ValueId, bool),
    Cast(ValueId),
}
fn parts(module: &Module, value: ValueId, bits: u32) -> Result<Parts, IrError> {
    if let Some(n) = integer(module, value)? {
        return Ok(Parts::Integer(n));
    }
    if let ValueKind::Instruction(id) = module.value(value)?.kind {
        let inst = module.instruction(id)?;
        let args = operands(module, id)?;
        if inst.metadata().is_empty() {
            if matches!(inst.opcode, Opcode::Add | Opcode::Sub)
                && inst.integer_flags() == Some(Default::default())
                && args.len() == 2
            {
                return Ok(Parts::Sum(args[0], args[1], inst.opcode == Opcode::Sub));
            }
            if matches!(inst.opcode, Opcode::Trunc | Opcode::ZExt | Opcode::SExt)
                && inst.cast_flags() == Some(Default::default())
                && args.len() == 1
                && matches!(module.value(args[0])?.ty, Type::Integer(width) if width >= bits)
            {
                return Ok(Parts::Cast(args[0]));
            }
        }
    }
    Ok(Parts::Atom)
}

// Iterative DAG evaluation avoids a recursion limit and repeated shared work.
fn form(module: &Module, root: ValueId, bits: u32) -> Result<Option<Form>, IrError> {
    let mask = (BigInt::from(1) << bits) - 1;
    let mut cache: HashMap<ValueId, Form> = HashMap::new();
    let mut active = HashSet::new();
    let mut pending = vec![(root, false)];
    while let Some((value, ready)) = pending.pop() {
        if cache.contains_key(&value) {
            continue;
        }
        if !ready && !active.insert(value) {
            return Ok(None);
        }
        let part = parts(module, value, bits)?;
        let children = match part {
            Parts::Sum(a, b, _) => vec![a, b],
            Parts::Cast(a) => vec![a],
            _ => vec![],
        };
        if !ready && !children.iter().all(|child| cache.contains_key(child)) {
            pending.push((value, true));
            pending.extend(children.into_iter().map(|child| (child, false)));
            continue;
        }
        let mut result = match part {
            Parts::Integer(n) => Form {
                constant: n,
                coefficients: HashMap::new(),
                dependencies: HashSet::new(),
            },
            Parts::Atom => Form {
                constant: BigInt::from(0),
                coefficients: HashMap::from([(value, BigInt::from(1))]),
                dependencies: HashSet::from([value]),
            },
            Parts::Cast(a) => cache[&a].clone(),
            Parts::Sum(a, b, subtract) => {
                let mut f = cache[&a].clone();
                let sign = if subtract { -1 } else { 1 };
                f.constant += &cache[&b].constant * sign;
                for (&v, coefficient) in &cache[&b].coefficients {
                    *f.coefficients.entry(v).or_default() += coefficient * sign;
                }
                f.dependencies.extend(&cache[&b].dependencies);
                f
            }
        };
        result.constant &= &mask;
        result.coefficients.retain(|_, n| {
            *n &= &mask;
            *n != BigInt::from(0)
        });
        cache.insert(value, result);
        active.remove(&value);
    }
    Ok(cache.remove(&root))
}

pub(super) fn replace_low_observed_ivs(
    module: &mut Module,
    header: BlockId,
    layout: &DataLayout,
) -> Result<usize, CongruentIvError> {
    let function = module.block(header)?.parent;
    let mut merged = 0;
    loop {
        let live = crate::llvm_passes::dce::live_instructions(module, function)?;
        let candidates = cycles(module, header, &live)?;
        let Some(anchor) = module
            .block(header)?
            .instructions()
            .iter()
            .copied()
            .find(|&id| {
                module
                    .instruction(id)
                    .is_ok_and(|i| i.opcode != Opcode::Phi)
            })
        else {
            return Ok(merged);
        };
        if matches!(
            module.instruction(anchor)?.opcode,
            Opcode::LandingPad | Opcode::CatchPad | Opcode::CleanupPad | Opcode::CatchSwitch
        ) {
            return Ok(merged);
        }
        let mut change = None;
        for target in &candidates {
            let Some(bits) = observed_bits(module, target)? else {
                continue;
            };
            let Some(initial) = form(module, target.seed, bits)? else {
                continue;
            };
            let mask = (BigInt::from(1) << bits) - 1;
            for source in &candidates {
                if target.phi == source.phi
                    || target.bits != source.bits
                    || target.entry != source.entry
                    || target.latch != source.latch
                    || ((&target.step - &source.step) & &mask) != BigInt::from(0)
                {
                    continue;
                }
                let Some(start) = form(module, source.seed, bits)? else {
                    continue;
                };
                if start.coefficients != initial.coefficients
                    || start.dependencies != initial.dependencies
                {
                    continue;
                }
                let mut offset = (&initial.constant - &start.constant) & &mask;
                if offset >= (BigInt::from(1) << (bits - 1)) {
                    offset -= BigInt::from(1) << bits;
                }
                change = Some((target.phi, source.phi, source.bits, offset));
                break;
            }
            if change.is_some() {
                break;
            }
        }
        let Some((target, source, bits, offset)) = change else {
            return Ok(merged);
        };
        let replacement = if offset == BigInt::from(0) {
            source
        } else {
            let mut emitter = InstructionEmitter::new(module, function, layout)?;
            let offset = emitter.integer_constant(bits, offset)?;
            emitter.binary(Opcode::Add, source, offset, anchor)?
        };
        if replace(module, target, replacement)? {
            merged += 1;
        }
        // Rebuild use/liveness/seed proofs after each verified replacement.
    }
}
