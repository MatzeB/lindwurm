//! Register pressure of scheduled SSA MIR by bank (Python `analysis/register_pressure.py` and
//! `x86/register_pressure.py`), and block liveness (`regalloc/liveness.py`).

use std::cell::{Cell, OnceCell};

use crate::hash::{HashMap, HashSet};
use crate::ir::{BlockId, IdMap, OperationId, Trait, ValueId};
use crate::mir::state::is_arbitrary;
use crate::mir::{Context, MIFunction, OperationProperties, Type};
use crate::x86::access::value_of_operand as value_of;
use crate::x86::extension_analysis::property;
use crate::x86::features::FeatureAVX512;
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

/// GPR/XMM banks for the x86 allocator's whole-register model. With AVX-512 a third bank, MASK,
/// holds K1--7, the mask registers that can guard an instruction.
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
    let mut banks = vec![
        PressureBank::new(
            "GPR",
            CLS_GR64
                .members()
                .filter(|r| !excluded.contains(r))
                .collect(),
        ),
        PressureBank::new("XMM", CLS_VR128.members().collect()),
    ];
    if policy.features.contains(FeatureAVX512) {
        banks.push(PressureBank::new("MASK", CLS_VK64WM.members().collect()));
    }
    banks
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
/// assembly by the ties its properties record. An operand in a fixed register has none, as in
/// Python; the early-clobber result in the same register knows it
/// (`support::fixed_early_tie`).
pub fn operand_tied_result(cx: &Context, operation: OperationId, number: usize) -> Option<usize> {
    let opcode = crate::x86::extension_analysis::opcode_of(cx, operation)?;
    if let Some(PropValue::Asm(asm)) = property(cx, operation, "asm") {
        let constraints = &cx
            .operation(operation)
            .properties::<crate::mir::OperationProperties>()?
            .operand_constraints;
        if !matches!(constraints.get(number), Some(Some(Type::Class(_)))) {
            return None;
        }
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
    if reads.is_empty() || writes.is_empty() {
        return 0;
    }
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
/// With `UNIQUE`, the caller supplies a set in iteration order. For an
/// arbitrary slice count only the first occurrence of each crossing value.
pub fn instruction_pressure<const UNIQUE: bool>(
    cx: &Context,
    bank: &PressureBank,
    operation: OperationId,
    live_after: &[ValueId],
) -> i64 {
    debug_assert!(
        !UNIQUE || {
            let mut seen = HashSet::default();
            live_after.iter().all(|&v| seen.insert(v))
        }
    );
    let results = cx.operation(operation).results();
    let mut through: Vec<ValueId> = Vec::new();
    for &value in live_after {
        if !results.contains(&value)
            && bank.domain(Some(&cx.value(value).ty)) != 0
            && (UNIQUE || !through.contains(&value))
        {
            through.push(value);
        }
    }
    pressure(cx, bank, operation, through.len(), |v| through.contains(&v))
}

/// Charge the instruction footprint against a bank's crossing values.
/// The scheduler supplies a short list, the backwards walk an incremental set.
pub(crate) fn pressure(
    cx: &Context,
    bank: &PressureBank,
    operation: OperationId,
    count: usize,
    crosses: impl Fn(ValueId) -> bool,
) -> i64 {
    let results = cx.operation(operation).results();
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
        .map_or(&crate::mir::OperandConstraints::Unconstrained(0), |p| {
            &p.operand_constraints
        });
    let mut reads: Vec<Read> = Vec::new();
    for (number, (&operand, constraint)) in cx
        .operation(operation)
        .operands()
        .iter()
        .zip(constraints)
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
        if crosses(value) && tied.is_none() && domain & !destroyed != 0 {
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
    if reads.is_empty() && writes.is_empty() && clobbers == 0 {
        return count as i64;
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
    count as i64
        + (reads.len() as i64)
            .max(write_count)
            .max(footprint - flexible_overlap)
}

/// An insertion-ordered set of values. Up to `LINEAR` values a membership query scans the
/// order; a larger set builds a hash set on its first query and keeps it.
#[derive(Clone, Debug, Default)]
pub struct LiveValues {
    pub order: Vec<ValueId>,
    set: OnceCell<HashSet<ValueId>>,
}

impl LiveValues {
    const LINEAR: usize = 16;

    /// The set with exactly the values of `order`, which has no duplicates.
    fn from_order(order: Vec<ValueId>) -> Self {
        LiveValues {
            order,
            set: OnceCell::new(),
        }
    }
    fn linear(&self) -> bool {
        self.set.get().is_none() && self.order.len() <= Self::LINEAR
    }
    fn set(&self) -> &HashSet<ValueId> {
        self.set
            .get_or_init(|| self.order.iter().copied().collect())
    }
    fn set_mut(&mut self) -> &mut HashSet<ValueId> {
        self.set();
        self.set.get_mut().expect("a set")
    }
    pub fn insert(&mut self, value: ValueId) -> bool {
        let added = if self.linear() {
            !self.order.contains(&value)
        } else {
            self.set_mut().insert(value)
        };
        if added {
            self.order.push(value);
        }
        added
    }
    pub fn contains(&self, value: ValueId) -> bool {
        if self.linear() {
            self.order.contains(&value)
        } else {
            self.set().contains(&value)
        }
    }
    pub fn remove(&mut self, value: ValueId) {
        let present = if self.linear() {
            self.order.contains(&value)
        } else {
            self.set_mut().remove(&value)
        };
        if present {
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

/// Block membership during `compute_liveness`, for each value that crosses a block boundary
/// (numbered on its first entry): a bit per block for live-in and one for live-out. A set per
/// block would cost a hash per entry. The bits are rows of all blocks per value while they take
/// at most `DENSE_BYTES`, then chunks of 64 blocks per value, few as live ranges are mostly
/// local. The insertions are logged in order, to build the ordered sets at the end.
struct LiveBits {
    /// The position of a block among the function's blocks, by block id.
    position: Vec<u32>,
    /// The number of a crossing value, by value id; `u32::MAX` before its first entry.
    number: Vec<u32>,
    /// The values numbered so far.
    count: usize,
    /// Words per row of blocks.
    words: usize,
    /// For each value, its live-in row, then its live-out row; empty once `chunks` are used.
    dense: Vec<u64>,
    /// The chunks of each value, ascending, once the rows would be too large.
    chunks: Option<Vec<Vec<Chunk>>>,
    /// (block position, value) in the order of insertion.
    entered_in: Vec<(u32, ValueId)>,
    entered_out: Vec<(u32, ValueId)>,
}

const DENSE_BYTES: usize = 4 << 20;

#[derive(Clone, Copy)]
struct Chunk {
    /// The block positions `64 * index ..`.
    index: u32,
    live_in: u64,
    live_out: u64,
}

/// The chunk `index` in `chunks`, added if missing.
fn chunk(chunks: &mut Vec<Chunk>, index: u32) -> &mut Chunk {
    let at = chunks.partition_point(|c| c.index < index);
    if chunks.get(at).is_none_or(|c| c.index != index) {
        chunks.insert(
            at,
            Chunk {
                index,
                live_in: 0,
                live_out: 0,
            },
        );
    }
    &mut chunks[at]
}

impl LiveBits {
    fn new(cx: &Context, blocks: &[BlockId]) -> Self {
        let mut position = vec![u32::MAX; cx.block_bound()];
        for (i, &b) in blocks.iter().enumerate() {
            position[b.index()] = u32::try_from(i).expect("block count");
        }
        LiveBits {
            position,
            number: vec![u32::MAX; cx.value_bound()],
            count: 0,
            words: blocks.len().div_ceil(64).max(1),
            dense: Vec::new(),
            chunks: None,
            entered_in: Vec::new(),
            entered_out: Vec::new(),
        }
    }
    /// The number of `value`, given on first use.
    fn number(&mut self, value: ValueId) -> usize {
        let slot = &mut self.number[value.index()];
        if *slot == u32::MAX {
            *slot = u32::try_from(self.count).expect("value count");
            self.count += 1;
            match &mut self.chunks {
                Some(chunks) => chunks.push(Vec::new()),
                None if (self.dense.len() + 2 * self.words) * 8 <= DENSE_BYTES => {
                    self.dense.resize(self.dense.len() + 2 * self.words, 0)
                }
                None => {
                    let rows = std::mem::take(&mut self.dense);
                    let mut chunks: Vec<Vec<Chunk>> = rows
                        .chunks(2 * self.words)
                        .map(|row| {
                            let (live_in, live_out) = row.split_at(self.words);
                            (0..self.words)
                                .filter(|&w| live_in[w] | live_out[w] != 0)
                                .map(|w| Chunk {
                                    index: w as u32,
                                    live_in: live_in[w],
                                    live_out: live_out[w],
                                })
                                .collect()
                        })
                        .collect();
                    chunks.push(Vec::new());
                    self.chunks = Some(chunks);
                }
            }
        }
        *slot as usize
    }
    /// The live-in and live-out bits of value `number` for block `position`, by `update`, which
    /// returns them changed and its result.
    #[inline]
    fn update<R>(
        &mut self,
        number: usize,
        position: u32,
        update: impl FnOnce(bool, bool) -> (bool, bool, R),
    ) -> R {
        let word = position as usize / 64;
        let bit = 1u64 << (position % 64);
        let (live_in, live_out) = match &mut self.chunks {
            Some(chunks) => {
                let chunk = chunk(&mut chunks[number], word as u32);
                (&mut chunk.live_in, &mut chunk.live_out)
            }
            None => {
                let at = number * 2 * self.words + word;
                let (live_in, live_out) = self.dense.split_at_mut(at + self.words);
                (&mut live_in[at], &mut live_out[0])
            }
        };
        let (new_in, new_out, result) = update(*live_in & bit != 0, *live_out & bit != 0);
        if new_in {
            *live_in |= bit;
        }
        if new_out {
            *live_out |= bit;
        }
        result
    }
    /// Live-in of `block` for the value numbered `number`; true when newly added.
    fn enter_in(&mut self, number: usize, block: BlockId, value: ValueId) -> bool {
        let position = self.position[block.index()];
        let added = self.update(number, position, |live_in, _| (!live_in, false, !live_in));
        if added {
            self.entered_in.push((position, value));
        }
        added
    }
    /// Live-out of `block` for the value numbered `number`; when newly added, whether it is
    /// live-in already.
    fn enter_out(&mut self, number: usize, block: BlockId, value: ValueId) -> Option<bool> {
        let position = self.position[block.index()];
        let result = self.update(number, position, |live_in, live_out| {
            (false, !live_out, (!live_out).then_some(live_in))
        });
        if result.is_some() {
            self.entered_out.push((position, value));
        }
        result
    }
}

/// The ordered sets of the logged insertions, by block position.
fn ordered_sets(blocks: usize, entered: &[(u32, ValueId)]) -> Vec<LiveValues> {
    let mut counts = vec![0usize; blocks];
    for &(position, _) in entered {
        counts[position as usize] += 1;
    }
    let mut orders: Vec<Vec<ValueId>> = counts.into_iter().map(Vec::with_capacity).collect();
    for &(position, value) in entered {
        orders[position as usize].push(value);
    }
    orders.into_iter().map(LiveValues::from_order).collect()
}

/// Sparse SSA liveness at block boundaries. Instruction uses propagate backwards through
/// predecessors to their definition; edge operands are uses after their source terminator.
pub fn compute_liveness(cx: &Context, function: &MIFunction) -> Liveness {
    let blocks = function.blocks(cx);
    let mut bits = LiveBits::new(cx, blocks);
    fn propagate(
        cx: &Context,
        value: ValueId,
        block: BlockId,
        at_end: bool,
        bits: &mut LiveBits,
        pending: &mut Vec<BlockId>,
    ) {
        if is_arbitrary(cx, value) {
            return;
        }
        let definition = cx.value_block(value);
        if !at_end && Some(block) == definition {
            return;
        }
        let number = bits.number(value);
        pending.clear();
        if at_end {
            pending.push(block);
        } else {
            if !bits.enter_in(number, block, value) {
                return;
            }
            pending.extend(cx.predecessors_iter(block));
        }
        while let Some(current) = pending.pop() {
            let Some(live_in) = bits.enter_out(number, current, value) else {
                continue;
            };
            if Some(current) == definition || live_in {
                continue;
            }
            bits.enter_in(number, current, value);
            pending.extend(cx.predecessors_iter(current));
        }
    }
    let mut pending: Vec<BlockId> = Vec::new();
    // Edges read terminator results, so an edge use in the definition block still needs
    // live_out. Visit all blocks: traps, closed cycles and disconnected components too.
    for &block in blocks.iter().rev() {
        for &edge in cx.block(block).outgoing() {
            for &operand in cx.edge(edge).operands() {
                if let Some(value) = cx.operand(operand).value {
                    propagate(cx, value, block, true, &mut bits, &mut pending);
                }
            }
        }
        for &operation in cx.block(block).operations().iter().rev() {
            for &operand in cx.operation(operation).operands() {
                propagate(
                    cx,
                    value_of(cx, operand),
                    block,
                    false,
                    &mut bits,
                    &mut pending,
                );
            }
        }
    }
    let live_in = ordered_sets(blocks.len(), &bits.entered_in);
    let live_out = ordered_sets(blocks.len(), &bits.entered_out);
    let mut liveness: Liveness = IdMap::with_bound(cx.block_bound());
    for ((&b, live_in), live_out) in blocks.iter().zip(live_in).zip(live_out) {
        liveness.insert(b, BlockLiveness { live_in, live_out });
    }
    liveness
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::mir::{ClassConstraint, new_context, x86_instructions::instruction_op};
    use crate::x86::instructions::JMP_1;

    #[test]
    fn crossing_values_count_once_even_with_duplicate_inputs() {
        let mut cx = new_context();
        let function = MIFunction::new(&mut cx, "crossing");
        let block = cx.add_block(function.body, "entry", Default::default());
        let ty = Type::Class(ClassConstraint::new(CLS_GR64));
        let a = cx.add_argument(block, ty.clone());
        let b = cx.add_argument(block, ty);
        let name = instruction_op(&mut cx, JMP_1);
        let op = cx.add_operation(block, name, OperationProperties::machine(JMP_1));
        let bank = PressureBank::new("GPR", CLS_GR64.members().collect());
        assert_eq!(
            instruction_pressure::<false>(&cx, &bank, op, &[a, b, a, b]),
            2
        );
        assert_eq!(instruction_pressure::<true>(&cx, &bank, op, &[a, b]), 2);
    }

    #[test]
    fn incremental_pressure_matches_independent_steps() {
        use crate::mir::add_mi_operand;
        use crate::x86::regalloc::support::{
            block_pressure, liveness_step_backward, pressure_steps,
        };
        let mut cx = new_context();
        let function = MIFunction::new(&mut cx, "pressure");
        let block = cx.add_block(function.body, "entry", Default::default());
        let ty = |class| Type::Class(ClassConstraint::new(class));
        let x = cx.add_argument(block, ty(CLS_GR64));
        let y = cx.add_argument(block, ty(CLS_FR32));
        let name = instruction_op(&mut cx, JMP_1);
        let def = cx.add_operation(block, name, OperationProperties::machine(JMP_1));
        let z = cx.add_result(def, ty(CLS_GR32));
        for inputs in [&[x, y, x, z][..], &[y, z]] {
            let op = cx.add_operation(block, name, OperationProperties::machine(JMP_1));
            for &input in inputs {
                let constraint = cx.value(input).ty.clone();
                add_mi_operand(&mut cx, op, Some(input), Some(constraint));
            }
        }
        let banks = [
            PressureBank::new("GPR", CLS_GR64.members().collect()),
            PressureBank::new("XMM", CLS_VR128.members().collect()),
        ];
        let exit = LiveValues::from_order(vec![x, z]);
        let mut live = exit.clone();
        pressure_steps(&cx, block, &banks, &exit, |index, counts| {
            if index == 3 {
                assert_eq!(counts, [2, 0]);
                return;
            }
            let op = cx.block(block).operations()[index];
            assert_eq!(
                counts,
                banks.each_ref().map(|bank| instruction_pressure::<true>(
                    &cx,
                    bank,
                    op,
                    &live.order
                ))
            );
            liveness_step_backward(&cx, op, &mut live);
        });
        let peaks = block_pressure(&cx, block, &banks, &exit);
        assert_eq!(peaks[0].operation_index, Some(0));
    }
}
