//! Register pressure of scheduled SSA MIR by bank (Python `analysis/register_pressure.py` and
//! `x86/register_pressure.py`), and block liveness (`regalloc/liveness.py`).

use std::cell::Cell;

use crate::hash::{HashMap, HashSet};
use crate::ir::{BlockId, IdMap, OperationId, Trait, ValueId};
use crate::mir::state::is_arbitrary;
use crate::mir::{Context, MIFunction, OperationProperties, Type};
use crate::x86::access::value_of_operand as value_of;
use crate::x86::extension_analysis::property;
use crate::x86::instructions::OperandSpec;
use crate::x86::operands::PropValue;
use crate::x86::policy::X86Policy;
use crate::x86::registers::*;

/// Disjoint whole registers; aliases map to the same bank position.
#[derive(Clone, Debug)]
pub struct PressureBank {
    pub name: &'static str,
    pub registers: Vec<Register>,
    /// The masks of `domain`, filled on first use (Python's `_masks`): one per register, then
    /// one per register class; `UNKNOWN` until computed.
    masks: Vec<Cell<u64>>,
}

/// A mask no bank has: banks have fewer than 64 registers.
const UNKNOWN: u64 = u64::MAX;

impl PressureBank {
    pub fn new(name: &'static str, registers: Vec<Register>) -> Self {
        assert!(registers.len() < 64, "a bank of more than 63 registers");
        PressureBank {
            name,
            registers,
            masks: vec![Cell::new(UNKNOWN); REGISTERS.len() + CLASSES.len()],
        }
    }

    /// `mask(units)`, remembered at `slot` of the cache.
    fn cached_mask(&self, slot: usize, units: impl FnOnce() -> RegisterUnits) -> u64 {
        let cached = self.masks[slot].get();
        if cached != UNKNOWN {
            return cached;
        }
        let result = self.mask(&units());
        self.masks[slot].set(result);
        result
    }

    /// The positions of the registers that share a unit with `units`, as bits.
    pub fn mask(&self, units: &RegisterUnits) -> u64 {
        let mut result = 0;
        for (i, register) in self.registers.iter().enumerate() {
            if register.units().intersects(units) {
                result |= 1 << i;
            }
        }
        result
    }

    /// The positions a value or operand of this type may use, as bits.
    pub fn domain(&self, constraint: Option<&Type>) -> u64 {
        match constraint {
            Some(Type::Register(fixed)) => {
                self.cached_mask(usize::from(fixed.register.0), || fixed.register.units())
            }
            Some(Type::Class(class)) => self
                .cached_mask(REGISTERS.len() + usize::from(class.class.0), || {
                    class.class.info().units
                }),
            _ => 0,
        }
    }
}

/// GPR/XMM banks for the x86 allocator's whole-register model.
pub fn x86_pressure_banks(
    context: &Context,
    function: &MIFunction,
    policy: &X86Policy,
) -> Vec<PressureBank> {
    // The registers the allocator does not assign (Python imports `RESERVED`).
    let mut excluded = crate::x86::regalloc::prelude::reserved();
    if policy.reserve_frame_pointer(context, function) {
        excluded.push(R_RBP);
    }
    vec![
        PressureBank::new(
            "GPR",
            CLS_GR64
                .members()
                .filter(|r| !excluded.contains(r))
                .collect(),
        ),
        PressureBank::new("XMM", CLS_VR128.members().collect()),
    ]
}

/// The result of an operand whose result is tied to it: operand index to result index, from the
/// description.
pub fn tied_result(opcode: crate::x86::instructions::Opcode, operand: usize) -> Option<usize> {
    opcode
        .info()
        .operands()
        .iter()
        .find_map(|spec| match *spec {
            OperandSpec::WriteRegister {
                result,
                tied_to: Some(tied),
                ..
            } if usize::from(tied) == operand => Some(usize::from(result)),
            _ => None,
        })
}

/// The result tied to operand `number` of `operation`: by the description, or for inline
/// assembly by the ties its properties record.
pub fn operand_tied_result(cx: &Context, operation: OperationId, number: usize) -> Option<usize> {
    let opcode = crate::x86::extension_analysis::opcode_of(cx, operation)?;
    if let Some(PropValue::Asm(asm)) = property(cx, operation, "asm") {
        return asm
            .ties
            .iter()
            .find(|(operand, _)| *operand == number as i64)
            .map(|&(_, result)| result as usize);
    }
    tied_result(opcode, number)
}

struct Read {
    value: ValueId,
    domain: u64,
    tied_to: Option<usize>,
}

/// Maximum compatible read/write pairs, using augmenting paths.
fn match_count(reads: &[u64], writes: &[u64]) -> i64 {
    fn augment(
        read: usize,
        reads: &[u64],
        writes: &[u64],
        seen: &mut HashSet<usize>,
        owners: &mut HashMap<usize, usize>,
    ) -> bool {
        for (write, &domain) in writes.iter().enumerate() {
            if seen.contains(&write) || reads[read] & domain == 0 {
                continue;
            }
            seen.insert(write);
            let owner = owners.get(&write).copied();
            if owner.is_none() || augment(owner.expect("an owner"), reads, writes, seen, owners) {
                owners.insert(write, read);
                return true;
            }
        }
        false
    }
    let mut owners: HashMap<usize, usize> = HashMap::default();
    (0..reads.len())
        .filter(|&read| augment(read, reads, writes, &mut HashSet::default(), &mut owners))
        .count() as i64
}

/// Demand at one instruction, including its footprint and crossing values.
pub fn instruction_pressure(
    cx: &Context,
    bank: &PressureBank,
    operation: OperationId,
    live_after: &[ValueId],
) -> i64 {
    let results = cx.operation(operation).results();
    let mut through: Vec<ValueId> = Vec::new();
    for &value in live_after {
        if !results.contains(&value)
            && bank.domain(Some(&cx.value(value).ty)) != 0
            && !through.contains(&value)
        {
            through.push(value);
        }
    }
    // The writes in the order of the results: (result index, domain).
    let mut writes: Vec<(usize, u64)> = Vec::new();
    for (i, &result) in results.iter().enumerate() {
        let domain = bank.domain(Some(&cx.value(result).ty));
        if domain != 0 && !is_arbitrary(cx, result) {
            writes.push((i, domain));
        }
    }
    let clobbers = if cx.has_trait(operation, &Trait::Clobbers) {
        match property(cx, operation, "clobbers") {
            Some(PropValue::Clobbers(units)) => bank.mask(units),
            _ => 0,
        }
    } else {
        0
    };
    let mut destroyed = clobbers;
    for &(_, domain) in &writes {
        if domain.count_ones() == 1 {
            destroyed |= domain;
        }
    }
    let constraints = cx
        .operation(operation)
        .properties::<OperationProperties>()
        .map(|p| p.operand_constraints.clone())
        .unwrap_or_default();
    let mut reads: Vec<Read> = Vec::new();
    for (number, (&operand, constraint)) in cx
        .operation(operation)
        .operands()
        .iter()
        .zip(&constraints)
        .enumerate()
    {
        let value = value_of(cx, operand);
        if is_arbitrary(cx, value) {
            continue;
        }
        let mut domain = bank.domain(constraint.as_ref());
        if domain == 0 {
            continue;
        }
        let tied = match constraint {
            Some(Type::Class(_)) => operand_tied_result(cx, operation, number),
            _ => None,
        };
        if let Some(tied) = tied {
            domain &= writes
                .iter()
                .find(|(i, _)| *i == tied)
                .expect("a tied result")
                .1;
            assert!(domain != 0, "incompatible tied register constraints");
        }
        // A crossing value already pays for its read, unless that read must use a location
        // destroyed by the instruction. Then retain the value elsewhere and count a transient
        // copy as well.
        if through.contains(&value) && tied.is_none() && domain & !destroyed != 0 {
            continue;
        }
        let mut merged = false;
        for read in &mut reads {
            if read.value == value
                && read.domain & domain != 0
                && (read.tied_to.is_none() || tied.is_none() || read.tied_to == tied)
            {
                read.domain &= domain;
                if tied.is_some() {
                    read.tied_to = tied;
                }
                merged = true;
                break;
            }
        }
        if !merged {
            reads.push(Read {
                value,
                domain,
                tied_to: tied,
            });
        }
    }
    // Ties force a particular reuse; they cannot be consumed by the general matching below. The
    // resulting write still occupies one register.
    let mut tied_writes: Vec<u64> = Vec::new();
    let mut untied_reads: Vec<u64> = Vec::new();
    for read in &reads {
        match read.tied_to {
            None => untied_reads.push(read.domain),
            Some(tied) => {
                let at = writes
                    .iter()
                    .position(|(i, _)| *i == tied)
                    .expect("a tied write");
                tied_writes.push(writes.remove(at).1 & read.domain);
            }
        }
    }
    // Clobbers and outputs are one write footprint. Fixed return registers commonly occur in
    // both. Flexible outputs can occupy clobbered registers too: the mask forbids crossing
    // values, not this instruction's results.
    let clobber_writes: Vec<u64> = (0..bank.registers.len())
        .filter(|&i| clobbers >> i & 1 == 1)
        .map(|i| 1u64 << i)
        .collect();
    let remaining: Vec<u64> = writes.iter().map(|&(_, d)| d).collect();
    let result_writes: Vec<u64> = tied_writes
        .iter()
        .copied()
        .chain(remaining.iter().copied())
        .collect();
    let write_count = result_writes.len() as i64 + clobber_writes.len() as i64
        - match_count(&result_writes, &clobber_writes);
    // For input/output reuse, retain only clobbers not already represented by a fixed result.
    // Flexible-result/clobber overlap is handled separately by the write-side lower bound,
    // avoiding an arbitrary physical choice.
    let mut fixed_results = 0u64;
    for &domain in &result_writes {
        if domain.count_ones() == 1 {
            fixed_results |= domain;
        }
    }
    let reuse_writes: Vec<u64> = remaining
        .iter()
        .copied()
        .chain(
            clobber_writes
                .iter()
                .copied()
                .filter(|d| d & fixed_results == 0),
        )
        .collect();
    let footprint =
        tied_writes.len() as i64 + untied_reads.len() as i64 + reuse_writes.len() as i64
            - match_count(&untied_reads, &reuse_writes);
    // Flexible outputs overlapping clobbers can make the pairwise footprint too large; each such
    // overlap can eliminate one additional write slot.
    let flexible_overlap = result_writes.len() as i64 + clobber_writes.len() as i64
        - clobber_writes
            .iter()
            .filter(|&&d| d & fixed_results != 0)
            .count() as i64
        - write_count;
    through.len() as i64
        + (reads.len() as i64)
            .max(write_count)
            .max(footprint - flexible_overlap)
}

/// An insertion-ordered set of values.
#[derive(Clone, Debug, Default)]
pub struct LiveValues {
    pub order: Vec<ValueId>,
    set: HashSet<ValueId>,
}

impl LiveValues {
    pub fn insert(&mut self, value: ValueId) -> bool {
        if self.set.insert(value) {
            self.order.push(value);
            true
        } else {
            false
        }
    }
    pub fn contains(&self, value: ValueId) -> bool {
        self.set.contains(&value)
    }
    pub fn remove(&mut self, value: ValueId) {
        if self.set.remove(&value) {
            self.order.retain(|&v| v != value);
        }
    }
    pub fn iter(&self) -> impl Iterator<Item = ValueId> + '_ {
        self.order.iter().copied()
    }
}

/// The values live at the boundaries of each block of a function.
pub type Liveness = IdMap<BlockId, BlockLiveness>;

#[derive(Default)]
pub struct BlockLiveness {
    pub live_in: LiveValues,
    pub live_out: LiveValues,
}

/// Sparse SSA liveness at block boundaries. Instruction uses propagate backwards through
/// predecessors to their definition; edge operands are uses after their source terminator.
pub fn compute_liveness(cx: &Context, function: &MIFunction) -> Liveness {
    let blocks = function.blocks(cx);
    let mut liveness: Liveness = IdMap::with_bound(cx.block_bound());
    for &b in blocks {
        liveness.insert(b, BlockLiveness::default());
    }
    fn propagate(
        cx: &Context,
        value: ValueId,
        block: BlockId,
        at_end: bool,
        liveness: &mut Liveness,
    ) {
        if is_arbitrary(cx, value) {
            return;
        }
        let definition = cx.value_block(value);
        let mut pending: Vec<BlockId>;
        if at_end {
            pending = vec![block];
        } else {
            let info = &mut liveness[&block];
            if Some(block) == definition || info.live_in.contains(value) {
                return;
            }
            info.live_in.insert(value);
            pending = cx.predecessors_iter(block).collect();
        }
        while let Some(current) = pending.pop() {
            let info = &mut liveness[&current];
            if info.live_out.contains(value) {
                continue;
            }
            info.live_out.insert(value);
            if Some(current) == definition || info.live_in.contains(value) {
                continue;
            }
            info.live_in.insert(value);
            pending.extend(cx.predecessors_iter(current));
        }
    }
    // Edges read terminator results, so an edge use in the definition block still needs
    // live_out. Visit all blocks: traps, closed cycles and disconnected components too.
    for &block in blocks.iter().rev() {
        for &edge in cx.block(block).outgoing() {
            for &operand in cx.edge(edge).operands() {
                if let Some(value) = cx.operand(operand).value {
                    propagate(cx, value, block, true, &mut liveness);
                }
            }
        }
        for &operation in cx.block(block).operations().iter().rev() {
            for &operand in cx.operation(operation).operands() {
                propagate(cx, value_of(cx, operand), block, false, &mut liveness);
            }
        }
    }
    liveness
}
