//! Local ordering by measured register demand and live-value area (Python
//! `scheduler/pressure.py`), and the adjacency pass of the normal scheduler.
//!
//! Input is scheduled, unallocated SSA MIR with repaired unspillable lifetimes. A fresh
//! dependency DAG per block, schedules explored from the bottom, and the input order retained
//! unless a complete legal candidate improves the objective without increasing either bank's
//! peak. No instruction, operand, edge or block membership changes.

use super::adjacency::{adjacent, clustered_order, emits_instruction, requested_pairs};
use super::normal::{Registers, clobbered_register_units};
use super::pressure::{
    Liveness, PressureBank, compute_liveness, instruction_pressure, operand_tied_result,
};
use crate::hash::HashMap;
use crate::ir::{BlockId, EdgeId, OperandOwner, OperationId, Trait, ValueId};
use crate::mir::state::is_arbitrary;
use crate::mir::{Context, MIFunction, OperationProperties, Type};
use crate::x86::access::{owner_of, value_of_operand as value_of};
use crate::x86::extension_analysis::property;
use crate::x86::operands::PropValue;
use crate::x86::registers::RegisterUnits;
use std::cell::RefCell;
use std::rc::Rc;

pub type Policy<'a> = &'a dyn Fn(&Context, OperationId, OperationId) -> bool;
/// Make the first operation of a pair read the result of `mover`, an instruction between the pair,
/// in place of the value `mover` computes it from, where the target can express the same access
/// that way; return its undo, or none (Python `RebaseRead`).
pub type Rebase<'a> =
    &'a dyn Fn(&mut Context, OperationId, OperationId) -> Option<super::adjacency::RebaseUndo>;
/// The operand swaps the allocator may make: (index0, index1) for an operation.
pub type CanCommute<'a> = &'a dyn Fn(&Context, OperationId) -> Vec<(usize, usize)>;

pub struct Options {
    pub beam_width: usize,
    pub beam_max_operations: usize,
    /// Retry short, still-over-capacity blocks with this beam width; zero disables the retry.
    pub retry_beam_width: usize,
    /// Beams tried in turn on a still-over-capacity block of more than `beam_max_operations`
    /// operations, which the ordinary beam leaves to the greedy run; none disables that retry.
    pub large_retry_beam_widths: &'static [usize],
    /// Evaluations of a block's retries together.
    pub retry_max_evaluations: usize,
    pub max_operations: usize,
    pub ready_limit: usize,
    /// Evaluations of each ordinary search of a block.
    pub max_evaluations: usize,
    /// Orders tried per block by moving work in front of a call.
    pub max_call_hoists: usize,
}

pub const DEFAULT_OPTIONS: Options = Options {
    beam_width: 4,
    beam_max_operations: 48,
    retry_beam_width: 16,
    large_retry_beam_widths: &[4, 16],
    retry_max_evaluations: 100_000,
    max_operations: 512,
    ready_limit: 32,
    max_evaluations: 20_000,
    max_call_hoists: 64,
};

/// A set of small integers (Python's int bit masks). A block's values mostly fit two words,
/// kept inline: the search makes new sets at every step.
#[derive(Clone, Debug, PartialEq, Eq, Hash, Default)]
pub struct Bits(smallvec::SmallVec<[u64; 2]>);

impl Bits {
    fn trim(mut self) -> Self {
        while self.0.last() == Some(&0) {
            self.0.pop();
        }
        self
    }
    pub fn single(index: usize) -> Self {
        let mut bits = smallvec::smallvec![0; index / 64 + 1];
        bits[index / 64] = 1 << (index % 64);
        Self(bits)
    }
    pub fn full(count: usize) -> Self {
        let mut bits: smallvec::SmallVec<[u64; 2]> = smallvec::smallvec![u64::MAX; count / 64];
        if !count.is_multiple_of(64) {
            bits.push((1u64 << (count % 64)) - 1);
        }
        Self(bits).trim()
    }
    pub fn set(&mut self, index: usize) {
        if self.0.len() <= index / 64 {
            self.0.resize(index / 64 + 1, 0);
        }
        self.0[index / 64] |= 1 << (index % 64);
    }
    pub fn get(&self, index: usize) -> bool {
        self.0
            .get(index / 64)
            .is_some_and(|limb| limb >> (index % 64) & 1 == 1)
    }
    pub fn is_zero(&self) -> bool {
        self.0.is_empty()
    }
    pub fn count(&self) -> i64 {
        self.0.iter().map(|l| l.count_ones() as i64).sum()
    }
    /// The size of the intersection, without making it.
    pub fn count_and(&self, other: &Self) -> i64 {
        self.0
            .iter()
            .zip(&other.0)
            .map(|(a, b)| (a & b).count_ones() as i64)
            .sum()
    }
    pub fn or(&self, other: &Self) -> Self {
        let n = self.0.len().max(other.0.len());
        Self(
            (0..n)
                .map(|i| self.0.get(i).unwrap_or(&0) | other.0.get(i).unwrap_or(&0))
                .collect(),
        )
        .trim()
    }
    pub fn and(&self, other: &Self) -> Self {
        let n = self.0.len().min(other.0.len());
        Self((0..n).map(|i| self.0[i] & other.0[i]).collect()).trim()
    }
    pub fn and_not(&self, other: &Self) -> Self {
        Self(
            self.0
                .iter()
                .enumerate()
                .map(|(i, l)| l & !other.0.get(i).unwrap_or(&0))
                .collect(),
        )
        .trim()
    }
    pub fn intersects(&self, other: &Self) -> bool {
        self.0.iter().zip(&other.0).any(|(a, b)| a & b != 0)
    }
    /// Try the original suffix first on exact ties.
    fn descending(&self) -> impl Iterator<Item = usize> + '_ {
        self.0.iter().enumerate().rev().flat_map(|(i, &limb)| {
            let mut rest = limb;
            std::iter::from_fn(move || {
                if rest == 0 {
                    return None;
                }
                let bit = 63 - rest.leading_zeros() as usize;
                rest ^= 1 << bit;
                Some(i * 64 + bit)
            })
        })
    }
    /// The members, ascending.
    pub fn members(&self) -> Vec<usize> {
        let mut result = Vec::new();
        for (i, &limb) in self.0.iter().enumerate() {
            let mut rest = limb;
            while rest != 0 {
                let bit = rest.trailing_zeros() as usize;
                result.push(i * 64 + bit);
                rest &= rest - 1;
            }
        }
        result
    }
    /// The members, ascending, without making a list.
    pub fn iter(&self) -> impl Iterator<Item = usize> + '_ {
        self.0.iter().enumerate().flat_map(|(i, &limb)| {
            let mut rest = limb;
            std::iter::from_fn(move || {
                if rest == 0 {
                    return None;
                }
                let bit = rest.trailing_zeros() as usize;
                rest &= rest - 1;
                Some(i * 64 + bit)
            })
        })
    }
    pub fn or_assign(&mut self, other: &Self) {
        if self.0.len() < other.0.len() {
            self.0.resize(other.0.len(), 0);
        }
        for (a, b) in self.0.iter_mut().zip(&other.0) {
            *a |= b;
        }
    }
    /// `self |= first & second`.
    pub fn or_and_assign(&mut self, first: &Self, second: &Self) {
        let n = first.0.len().min(second.0.len());
        if self.0.len() < n {
            self.0.resize(n, 0);
        }
        for i in 0..n {
            self.0[i] |= first.0[i] & second.0[i];
        }
    }
    pub fn clear(&mut self, index: usize) {
        if index / 64 < self.0.len() {
            self.0[index / 64] &= !(1 << (index % 64));
        }
    }
    fn without(&self, index: usize) -> Self {
        let mut result = self.clone();
        if index / 64 < result.0.len() {
            result.0[index / 64] &= !(1 << (index % 64));
        }
        result.trim()
    }
}

/// One operation prepended to an already scheduled suffix.
#[derive(Debug)]
struct Order {
    operation: usize,
    rest: Option<Rc<Order>>,
}

#[derive(Clone, Debug)]
struct State {
    remaining: Bits,
    live: Bits,
    order: Option<Rc<Order>>,
    peaks: Vec<i64>,
    excess_area: i64,
    copies: i64,
    /// Values live across some clobbering operation.
    crossed: Bits,
    live_area: i64,
    unspillable_area: i64,
    adjacency_misses: i64,
    pending_first: i64,
    /// Per carried value: the values that may take its old value's register before it is
    /// defined, while the old value's last read is still to come above; empty once decided.
    carried_watch: Vec<Bits>,
    carried_copies: i64,
}

impl State {
    fn order(&self) -> impl Iterator<Item = usize> + '_ {
        std::iter::successors(self.order.as_deref(), |node| node.rest.as_deref())
            .map(|node| node.operation)
    }
}

/// A value of the block that an edge passes back as the next value of an argument the block
/// reads, the old value.
struct Carried {
    definition: usize,
    old: Bits,
    /// The bank's values, which compete for the old value's register.
    bank: Bits,
}

type Key = [i64; 8];

struct BlockProblem {
    operations: Vec<OperationId>,
    banks: Vec<PressureBank>,
    values: Vec<ValueId>,
    bank_values: Vec<Bits>,
    unspillable_values: Vec<(usize, RegisterUnits)>,
    uses: Vec<Bits>,
    definitions: Vec<Bits>,
    successors: Vec<Bits>,
    predecessors: Vec<Bits>,
    clobbers: Vec<RegisterUnits>,
    /// Per operation: each tied input's bit and the bits of the inputs it can be commuted with.
    ties: Vec<Vec<(Bits, Bits)>>,
    /// Per operation: the banks, as bits of their indices, whose registers it clobbers.
    clobbered_banks: Vec<u32>,
    adjacency_predecessors: HashMap<usize, usize>,
    carried: Vec<Carried>,
    footprints: RefCell<HashMap<(usize, Bits), Vec<i64>>>,
}

impl BlockProblem {
    /// The first ready set in the bottom-up walk.
    fn sources(&self) -> Bits {
        let mut ready = Bits::default();
        for (index, successors) in self.successors.iter().enumerate() {
            if successors.is_zero() {
                ready.set(index);
            }
        }
        ready
    }

    /// Only a predecessor of the operation just placed can become ready.
    fn ready_after(&self, ready: &Bits, state: &State) -> Bits {
        let index = state.order.as_ref().expect("placed operation").operation;
        let mut ready = ready.without(index);
        for pred in self.predecessors[index].iter() {
            if !self.successors[pred].intersects(&state.remaining) {
                ready.set(pred);
            }
        }
        ready
    }

    fn excess(&self, state: &State) -> i64 {
        state
            .peaks
            .iter()
            .zip(&self.banks)
            .map(|(&peak, bank)| (peak - bank.registers.len() as i64).max(0))
            .sum()
    }

    /// Rank partial schedules: peaks below capacity still predict the excess the rest of the
    /// block may add.
    fn key(&self, state: &State) -> Key {
        [
            self.excess(state),
            state.carried_copies,
            state.adjacency_misses,
            state.excess_area,
            state.peaks.iter().sum(),
            state.live_area,
            state.unspillable_area,
            state.copies + state.crossed.count(),
        ]
    }

    /// The part of the final key that predicts instructions: spills, copies on loop edges,
    /// separated pairs, other copies and values saved around calls.
    fn cost_key(&self, state: &State) -> [i64; 5] {
        [
            self.excess(state),
            state.carried_copies,
            state.adjacency_misses,
            state.excess_area,
            state.copies + state.crossed.count(),
        ]
    }

    /// Rank complete schedules: a copy is an instruction, a lower peak within capacity is not.
    fn final_key(&self, state: &State) -> [i64; 8] {
        let cost = self.cost_key(state);
        [
            cost[0],
            cost[1],
            cost[2],
            cost[3],
            cost[4],
            state.peaks.iter().sum(),
            state.live_area,
            state.unspillable_area,
        ]
    }

    fn step(&self, cx: &Context, state: &State, index: usize) -> Option<State> {
        let through = state.live.and_not(&self.definitions[index]);
        // Nothing can clobber an unspillable value required by the suffix. Reading a second,
        // different value of that same physical register also conflicts.
        for (bit, units) in &self.unspillable_values {
            if through.get(*bit) && units.intersects(&self.clobbers[index]) {
                return None;
            }
        }
        let live = through.or(&self.uses[index]);
        let mut unspillable_units = RegisterUnits::EMPTY;
        let mut unspillable_count = 0;
        for (bit, units) in &self.unspillable_values {
            if live.get(*bit) {
                if unspillable_units.intersects(units) {
                    return None;
                }
                unspillable_units.insert(units);
                unspillable_count += 1;
            }
        }
        let crossing_reads = through.and(&self.uses[index]);
        let pressure: Vec<i64> = {
            let mut cache = self.footprints.borrow_mut();
            let footprints = cache
                .entry((index, crossing_reads.clone()))
                .or_insert_with(|| {
                    // value_bit assigns one bit per value, and members visits each bit once.
                    let crossing: Vec<_> = crossing_reads
                        .members()
                        .into_iter()
                        .map(|i| self.values[i])
                        .collect();
                    self.banks
                        .iter()
                        .zip(&self.bank_values)
                        .map(|(bank, mask)| {
                            instruction_pressure::<true>(
                                cx,
                                bank,
                                self.operations[index],
                                &crossing,
                            ) - crossing_reads.count_and(mask)
                        })
                        .collect()
                });
            self.bank_values
                .iter()
                .zip(footprints.iter())
                .map(|(mask, footprint)| through.count_and(mask) + footprint)
                .collect()
        };
        let weight = i64::from(!cx.has_trait(self.operations[index], &Trait::NoCode));
        // A tied input that outlives its instruction is copied first, unless the allocator can
        // commute in an input that dies here instead.
        let mut copies = 0;
        for (tied, partners) in &self.ties[index] {
            if tied.intersects(&through) && partners.and_not(&through).is_zero() {
                copies += 1;
            }
        }
        // Every value of a bank a call clobbers that lives past it takes a callee-saved
        // register, saved and restored, or a spill. Either is paid once, however many calls the
        // value lives across.
        let mut crossed = state.crossed.clone();
        for bank_index in 0..self.banks.len() {
            if self.clobbered_banks[index] >> bank_index & 1 == 1 {
                crossed = crossed.or(&through.and(&self.bank_values[bank_index]));
            }
        }
        let (watch, carried_copies) = self.carry(state, index, &through);
        let (mut misses, mut pending) = (state.adjacency_misses, state.pending_first);
        if weight != 0 {
            if pending >= 0 && pending != index as i64 {
                misses += 1;
            }
            pending = self
                .adjacency_predecessors
                .get(&index)
                .map_or(-1, |&p| p as i64);
        }
        Some(State {
            remaining: state.remaining.without(index),
            live: live.clone(),
            order: Some(Rc::new(Order {
                operation: index,
                rest: state.order.clone(),
            })),
            peaks: state
                .peaks
                .iter()
                .zip(&pressure)
                .map(|(&a, &b)| a.max(b))
                .collect(),
            excess_area: state.excess_area
                + weight
                    * pressure
                        .iter()
                        .zip(&self.banks)
                        .map(|(&count, bank)| (count - bank.registers.len() as i64).max(0))
                        .sum::<i64>(),
            copies: state.copies + copies,
            crossed,
            live_area: state.live_area
                + weight
                    * self
                        .bank_values
                        .iter()
                        .map(|mask| live.count_and(mask))
                        .sum::<i64>(),
            unspillable_area: state.unspillable_area + weight * unspillable_count,
            adjacency_misses: misses,
            pending_first: pending,
            carried_watch: watch,
            carried_copies,
        })
    }

    /// Follow each carried value upwards from its definition to the last read of its old value.
    /// The edge needs a copy if the old value is still live where the new one is defined, or if
    /// something defined in between lives across that definition: it can take the old value's
    /// register, which the new value then cannot have.
    fn carry(&self, state: &State, index: usize, through: &Bits) -> (Vec<Bits>, i64) {
        if self.carried.is_empty() {
            return (state.carried_watch.clone(), state.carried_copies);
        }
        let mut copies = state.carried_copies;
        let mut watch = state.carried_watch.clone();
        let (defined, used) = (&self.definitions[index], &self.uses[index]);
        for (k, carried) in self.carried.iter().enumerate() {
            let mut competitors = watch[k].clone();
            if !competitors.is_zero() {
                if defined.intersects(&competitors) {
                    copies += 1;
                    competitors = Bits::default();
                } else if used.intersects(&carried.old) {
                    competitors = Bits::default();
                }
            }
            if index == carried.definition {
                if through.intersects(&carried.old) {
                    copies += 1;
                } else if !used.intersects(&carried.old) {
                    competitors = through.and_not(used).and(&carried.bank);
                }
            }
            watch[k] = competitors;
        }
        (watch, copies)
    }
}

struct Builder<'a> {
    cx: &'a Context,
    banks: &'a [PressureBank],
    values: Vec<ValueId>,
    value_bits: HashMap<ValueId, Option<usize>>,
    bank_values: Vec<Bits>,
    unspillable_values: Vec<(usize, RegisterUnits)>,
    unspillable_units: RegisterUnits,
}

impl Builder<'_> {
    fn value_bit(&mut self, value: ValueId) -> Option<usize> {
        if let Some(&bit) = self.value_bits.get(&value) {
            return bit;
        }
        let ty = &self.cx.value(value).ty;
        let memberships: Vec<bool> = self.banks.iter().map(|b| b.domain(Some(ty)) != 0).collect();
        let units = match ty {
            Type::Register(fixed) => fixed.register.units().and(&self.unspillable_units),
            _ => RegisterUnits::EMPTY,
        };
        if is_arbitrary(self.cx, value) || !memberships.iter().any(|&m| m) && units.is_empty() {
            self.value_bits.insert(value, None);
            return None;
        }
        let bit = self.values.len();
        self.value_bits.insert(value, Some(bit));
        self.values.push(value);
        for (i, member) in memberships.into_iter().enumerate() {
            if member {
                self.bank_values[i].set(bit);
            }
        }
        if !units.is_empty() {
            self.unspillable_values.push((bit, units));
        }
        Some(bit)
    }

    fn bits(&mut self, value: ValueId) -> Bits {
        self.value_bit(value)
            .map_or_else(Bits::default, Bits::single)
    }
}

trait UnitsAnd {
    fn and(&self, other: &RegisterUnits) -> RegisterUnits;
}

impl UnitsAnd for RegisterUnits {
    fn and(&self, other: &RegisterUnits) -> RegisterUnits {
        let mut result = *self;
        for (a, b) in result.0.iter_mut().zip(&other.0) {
            *a &= b;
        }
        result
    }
}

fn ties_of(
    cx: &Context,
    builder: &mut Builder,
    operation: OperationId,
    can_commute: Option<CanCommute>,
) -> Vec<(Bits, Bits)> {
    let operands = cx.operation(operation).operands().to_vec();
    let commutations = can_commute.map(|f| f(cx, operation)).unwrap_or_default();
    let constraints = cx
        .operation(operation)
        .properties::<OperationProperties>()
        .map_or(&crate::mir::OperandConstraints::Unconstrained(0), |p| {
            &p.operand_constraints
        });
    let mut ties = Vec::new();
    for (index, constraint) in constraints.iter().enumerate() {
        if !matches!(constraint, Some(Type::Class(_)))
            || operand_tied_result(cx, operation, index).is_none()
        {
            continue;
        }
        let tied = builder.bits(value_of(cx, operands[index]));
        if tied.is_zero() {
            continue;
        }
        let mut partners = Bits::default();
        for &(first, second) in &commutations {
            if first == index {
                partners = partners.or(&builder.bits(value_of(cx, operands[second])));
            } else if second == index {
                partners = partners.or(&builder.bits(value_of(cx, operands[first])));
            }
        }
        ties.push((tied.clone(), partners.and_not(&tied)));
    }
    ties
}

/// The values of the block that edges pass as the next value of an argument the block reads and
/// does not pass on. As for the loop-carried order of the normal scheduler, the edges of a
/// successor only this block reaches count too, and so do the edges into the block from
/// elsewhere, for a loop header that computes a next value the rest of the loop carries to its
/// back edge.
fn carried_values(
    cx: &Context,
    block: BlockId,
    operations: &[OperationId],
    builder: &Builder,
    live_out: &Bits,
) -> Vec<Carried> {
    let bit_of = |v: ValueId| builder.value_bits.get(&v).copied().flatten();
    let mut carried = Vec::new();
    // A dispatch loop may have thousands of edges but few uses of its results.
    for (definition, &operation) in operations.iter().enumerate() {
        for &value in cx.operation(operation).results() {
            let Some(new) = bit_of(value) else { continue };
            for &u in cx.value(value).uses() {
                let operand = cx.operand(u);
                let OperandOwner::Edge(edge) = operand.owner else {
                    continue;
                };
                let dest = cx.edge(edge).dest;
                let Some(old) = bit_of(cx.block(dest).arguments()[operand.number()]) else {
                    continue;
                };
                if live_out.get(old) || !passes_on(cx, block, edge) {
                    continue;
                }
                let mut bank = Bits::default();
                for mask in &builder.bank_values {
                    if mask.get(new) {
                        bank.or_assign(mask);
                    }
                }
                carried.push(Carried {
                    definition,
                    old: Bits::single(old),
                    bank,
                });
            }
        }
    }
    carried
}

fn passes_on(cx: &Context, block: BlockId, edge: EdgeId) -> bool {
    let source = cx.edge(edge).source;
    source == block
        || cx.edge(edge).dest == block
        || matches!(cx.block(source).incoming(), [incoming] if cx.edge(*incoming).source==block)
}

fn is_unspillable_value(cx: &Context, value: ValueId, units: &RegisterUnits) -> bool {
    matches!(&cx.value(value).ty, Type::Register(f) if f.register.units().intersects(units))
}

fn build_problem(
    cx: &Context,
    block: BlockId,
    live_out: &[ValueId],
    banks: &[PressureBank],
    unspillable: &Registers,
    can_commute: Option<CanCommute>,
) -> (BlockProblem, State) {
    let operations: Vec<OperationId> = cx
        .block(block)
        .operations()
        .iter()
        .copied()
        .filter(|&o| !cx.has_trait(o, &Trait::Unscheduled))
        .collect();
    let positions: HashMap<OperationId, usize> = operations
        .iter()
        .enumerate()
        .map(|(i, &o)| (o, i))
        .collect();
    let mut builder = Builder {
        cx,
        banks,
        values: Vec::new(),
        value_bits: HashMap::default(),
        bank_values: vec![Bits::default(); banks.len()],
        unspillable_values: Vec::new(),
        unspillable_units: unspillable.units,
    };
    let mut successors = vec![Bits::default(); operations.len()];
    let mut predecessors = vec![Bits::default(); operations.len()];
    let mut uses = Vec::new();
    let mut definitions = Vec::new();
    let mut clobbers = Vec::new();
    let mut ties = Vec::new();
    let mut clobbered_banks = Vec::new();
    for (i, &operation) in operations.iter().enumerate() {
        let inputs: Vec<ValueId> = cx
            .operation(operation)
            .operands()
            .iter()
            .map(|&o| value_of(cx, o))
            .collect();
        let mut dependencies = inputs.clone();
        if cx.has_trait(operation, &Trait::Terminator) {
            for &edge in cx.block(block).outgoing() {
                for &operand in cx.edge(edge).operands() {
                    dependencies.push(value_of(cx, operand));
                }
            }
            // The terminator is last even when it has no data dependency on an operation whose
            // result is live in another block.
            for (j, successor) in successors.iter_mut().enumerate() {
                if j != i {
                    successor.set(i);
                    predecessors[i].set(j);
                }
            }
        }
        for value in dependencies {
            if let Some(owner) = owner_of(cx, value)
                && let Some(&predecessor) = positions.get(&owner)
                && predecessor != i
            {
                successors[predecessor].set(i);
                predecessors[i].set(predecessor);
            }
        }
        let mut read_bits = Bits::default();
        for &value in &inputs {
            read_bits = read_bits.or(&builder.bits(value));
        }
        uses.push(read_bits);
        let mut result_bits = Bits::default();
        for &value in cx.operation(operation).results() {
            result_bits = result_bits.or(&builder.bits(value));
        }
        definitions.push(result_bits);
        clobbers.push(clobbered_register_units(cx, operation).and(&unspillable.units));
        ties.push(ties_of(cx, &mut builder, operation, can_commute));
        let mut banks_clobbered = 0u32;
        if cx.has_trait(operation, &Trait::Clobbers)
            && let Some(PropValue::Clobbers(units)) = property(cx, operation, "clobbers")
        {
            for (bank_index, bank) in banks.iter().enumerate() {
                if bank.mask(units) != 0 {
                    banks_clobbered |= 1 << bank_index;
                }
            }
        }
        clobbered_banks.push(banks_clobbered);
    }
    let mut live = Bits::default();
    for &value in live_out {
        // A value that only passes through costs the allocator nothing here when it gives up its
        // register: its next read is beyond the block, so it is the first to go. Only
        // unspillable ones stay in the model.
        if builder.value_bits.contains_key(&value)
            || is_unspillable_value(cx, value, &unspillable.units)
        {
            live = live.or(&builder.bits(value));
        }
    }
    let carried = carried_values(cx, block, &operations, &builder, &live);
    let problem = BlockProblem {
        operations,
        banks: banks.to_vec(),
        values: builder.values,
        bank_values: builder.bank_values,
        unspillable_values: builder.unspillable_values,
        uses,
        definitions,
        successors,
        predecessors,
        clobbers,
        ties,
        clobbered_banks,
        adjacency_predecessors: HashMap::default(),
        carried,
        footprints: RefCell::new(HashMap::default()),
    };
    let initial = State {
        remaining: Bits::full(problem.operations.len()),
        live: live.clone(),
        order: None,
        peaks: problem
            .bank_values
            .iter()
            .map(|mask| live.count_and(mask))
            .collect(),
        excess_area: 0,
        copies: 0,
        crossed: Bits::default(),
        live_area: 0,
        unspillable_area: 0,
        adjacency_misses: 0,
        pending_first: -1,
        carried_watch: vec![Bits::default(); problem.carried.len()],
        carried_copies: 0,
    };
    (problem, initial)
}

/// Within capacity, preserve adjacent pairs with hard edges following the incumbent.
/// An overfull block may split a pair to reduce spill demand.
fn keep_clusters(
    cx: &Context,
    problem: &mut BlockProblem,
    baseline: &State,
    pairs: &[(OperationId, OperationId)],
) {
    if problem.excess(baseline) != 0 {
        return;
    }
    for &(first, second) in pairs {
        if !adjacent(cx, &problem.operations, first, second) {
            continue;
        }
        let b = problem
            .operations
            .iter()
            .position(|&o| o == second)
            .unwrap();
        let a = problem.adjacency_predecessors[&b];
        for (index, &operation) in problem.operations.iter().enumerate() {
            if !emits_instruction(cx, operation) {
                continue;
            }
            if index < a {
                problem.successors[index].set(a);
                problem.predecessors[a].set(index);
            } else if index > b {
                problem.successors[b].set(index);
                problem.predecessors[index].set(b);
            }
        }
    }
}

fn evaluate_order(
    cx: &Context,
    problem: &BlockProblem,
    initial: &State,
    operations: &[OperationId],
) -> Option<State> {
    let positions: HashMap<OperationId, usize> = problem
        .operations
        .iter()
        .enumerate()
        .map(|(i, &o)| (o, i))
        .collect();
    let mut state = initial.clone();
    for &operation in operations.iter().rev() {
        if cx.has_trait(operation, &Trait::Unscheduled) {
            continue;
        }
        state = problem.step(cx, &state, positions[&operation])?;
    }
    Some(state)
}

/// Cluster requested pairs after flag repair, within a pressure budget. Prefer adjacency over
/// smaller live areas/peaks while a bank still fits. If it already exceeds capacity, do not
/// increase its peak, and never add a copy on a loop edge. SSA dependencies and physical
/// unspillable lifetimes always take precedence.
///
/// Where the clustered order fails those checks, `rebase` may let the pair's first operation read
/// the result of an instruction between them instead of that instruction's input.
pub fn schedule_adjacent(
    cx: &mut Context,
    function: &MIFunction,
    banks: &[PressureBank],
    unspillable: &Registers,
    policy: Policy,
    rebase: Option<Rebase>,
    liveness: Option<&Liveness>,
) -> Result<(), String> {
    let mut computed = None;
    for &block in function.blocks(cx).to_vec().iter() {
        let operations = cx.block(block).operations().to_vec();
        let pairs = requested_pairs(cx, &operations, policy);
        if pairs.iter().all(|&(a, b)| adjacent(cx, &operations, a, b)) {
            continue;
        }
        let liveness = liveness
            .unwrap_or_else(|| computed.get_or_insert_with(|| compute_liveness(cx, function)));
        let live_out = &liveness[&block].live_out.order;
        let (mut problem, mut initial) =
            build_problem(cx, block, live_out, banks, unspillable, None);
        let Some(mut baseline) = evaluate_order(cx, &problem, &initial, &operations) else {
            return Err("adjacency scheduling requires repaired unspillable lifetimes".into());
        };
        let limits: Vec<i64> = baseline
            .peaks
            .iter()
            .zip(banks)
            .map(|(&peak, bank)| peak.max(bank.registers.len() as i64))
            .collect();
        let mut operations = operations;
        for (first, second) in pairs {
            if adjacent(cx, &operations, first, second) {
                continue;
            }
            let Some(candidate) = clustered_order(cx, &operations, first, second) else {
                continue;
            };
            let score = evaluate_order(cx, &problem, &initial, &candidate);
            if acceptable(score.as_ref(), &baseline, &limits) {
                operations = candidate;
                baseline = score.expect("accepted");
                continue;
            }
            let Some(rebase) = rebase else {
                continue;
            };
            if operations != cx.block(block).operations() {
                cx.reorder_operations(block, operations.clone());
            }
            if let Some((new_problem, new_initial, score)) = rebased_order(
                cx,
                block,
                first,
                second,
                rebase,
                (live_out, banks, unspillable),
                &baseline,
                &limits,
            ) {
                problem = new_problem;
                initial = new_initial;
                baseline = score;
                operations = cx.block(block).operations().to_vec();
            }
        }
        if operations != cx.block(block).operations() {
            cx.reorder_operations(block, operations);
        }
    }
    Ok(())
}

fn acceptable(score: Option<&State>, baseline: &State, limits: &[i64]) -> bool {
    score.is_some_and(|score| {
        score.carried_copies <= baseline.carried_copies
            && score
                .peaks
                .iter()
                .zip(limits)
                .all(|(&peak, &limit)| peak <= limit)
    })
}

/// Try `rebase` with each instruction between `first` and `second`, and cluster the pair behind
/// it. Keep the first rewrite whose order passes the checks against `baseline`, and return the
/// block problem of that order with its score; undo the others and leave the block as it was
/// (Python `_rebased_order`).
#[allow(clippy::too_many_arguments)]
fn rebased_order(
    cx: &mut Context,
    block: BlockId,
    first: OperationId,
    second: OperationId,
    rebase: Rebase,
    context: (&[ValueId], &[PressureBank], &Registers),
    baseline: &State,
    limits: &[i64],
) -> Option<(BlockProblem, State, State)> {
    let (live_out, banks, unspillable) = context;
    let operations = cx.block(block).operations().to_vec();
    let start = operations.iter().position(|&o| o == first)?;
    let end = operations.iter().position(|&o| o == second)?;
    for &mover in &operations[start + 1..end] {
        if !super::adjacency::emits_instruction(cx, mover) {
            continue;
        }
        let Some(undo) = rebase(cx, first, mover) else {
            continue;
        };
        if let Some(candidate) = clustered_order(cx, &operations, first, second) {
            cx.reorder_operations(block, candidate.clone());
            let (problem, initial) = build_problem(cx, block, live_out, banks, unspillable, None);
            let score = evaluate_order(cx, &problem, &initial, &candidate);
            if acceptable(score.as_ref(), baseline, limits) {
                return Some((problem, initial, score.expect("accepted")));
            }
            cx.reorder_operations(block, operations.clone());
        }
        undo.undo(cx);
    }
    None
}

fn evaluate_indices(
    cx: &Context,
    problem: &BlockProblem,
    initial: &State,
    order: &[usize],
) -> Option<State> {
    let mut state = initial.clone();
    for &index in order.iter().rev() {
        state = problem.step(cx, &state, index)?;
    }
    Some(state)
}

#[derive(Default)]
pub struct Statistics {
    pub blocks_considered: usize,
    pub blocks_changed: usize,
    pub candidate_evaluations: usize,
    pub budget_exhaustions: usize,
    /// Searches given up because no ready operation stayed within the peak bound and the
    /// unspillable lifetimes.
    pub dead_ends: usize,
    pub oversized_blocks: usize,
    pub blocks_retried: usize,
    pub retry_improvements: usize,
    pub retry_evaluations: usize,
}

/// Move work that follows a call, with what it needs from behind the call, in front of it,
/// where that improves the cost key. The search builds schedules from the bottom: it places such
/// work below the call while the call is still unscheduled and only sees what living across the
/// call costs once it reaches the call.
fn hoist_above_calls(
    cx: &Context,
    problem: &BlockProblem,
    initial: &State,
    state: State,
    options: &Options,
    statistics: &mut Statistics,
) -> State {
    if problem.clobbered_banks.iter().all(|&banks| banks == 0) {
        return state;
    }
    let natural: Vec<_> = state.order().collect();
    let calls: Vec<_> = natural
        .iter()
        .copied()
        .filter(|&i| problem.clobbered_banks[i] != 0)
        .collect();
    let predecessors = &problem.predecessors;
    let mut order = natural;
    let mut best = state;
    let mut tries = 0;
    for call in calls {
        let mut position = order.iter().position(|&i| i == call).expect("a call");
        let mut after = Bits::default();
        for &index in &order[position + 1..] {
            after.set(index);
        }
        // A copy: the loop reorders `order`.
        #[allow(clippy::unnecessary_to_owned)]
        for candidate in order[position + 1..].to_vec() {
            if !after.get(candidate) {
                continue;
            }
            // What the candidate needs from behind the call moves with it.
            let mut group = Bits::default();
            let mut pending = Bits::single(candidate);
            loop {
                let Some(bit) = pending.iter().next() else {
                    break;
                };
                pending.clear(bit);
                if !group.get(bit) {
                    group.set(bit);
                    pending.or_and_assign(&predecessors[bit], &after);
                }
            }
            if group.iter().any(|i| predecessors[i].get(call)) {
                continue;
            }
            // Only a group in which an input from in front of the call dies can shorten what
            // crosses it.
            let (mut reads, mut defined, mut later) =
                (Bits::default(), Bits::default(), Bits::default());
            for i in group.iter() {
                reads.or_assign(&problem.uses[i]);
                defined.or_assign(&problem.definitions[i]);
            }
            for i in after.and_not(&group).iter() {
                later.or_assign(&problem.uses[i]);
            }
            if reads
                .and_not(&defined)
                .and_not(&later)
                .and_not(&initial.live)
                .is_zero()
            {
                continue;
            }
            if tries == options.max_call_hoists {
                statistics.budget_exhaustions += 1;
                statistics.candidate_evaluations += tries;
                return best;
            }
            tries += 1;
            let behind = order[position + 1..].to_vec();
            let mut trial: Vec<usize> = order[..position].to_vec();
            trial.extend(behind.iter().copied().filter(|&i| group.get(i)));
            trial.push(call);
            trial.extend(behind.iter().copied().filter(|&i| !group.get(i)));
            let score = evaluate_indices(cx, problem, initial, &trial);
            // Lower peaks alone do not pay for moving work: what lives across a call is stored
            // and reloaded whatever the peak.
            if let Some(score) = score
                && problem.cost_key(&score) < problem.cost_key(&best)
            {
                // The rest of the loop walks the old order behind the call; what moved is no
                // longer behind it.
                order = trial;
                best = score;
                position = order.iter().position(|&i| i == call).expect("a call");
                after = after.and_not(&group);
            }
        }
    }
    statistics.candidate_evaluations += tries;
    best
}

/// Only compare equivalent suffix sets; future live sets then agree.
fn dominates(first: &State, second: &State) -> bool {
    first.remaining == second.remaining
        && first.live == second.live
        && first.peaks.iter().zip(&second.peaks).all(|(a, b)| a <= b)
        && first.excess_area <= second.excess_area
        && first.copies <= second.copies
        && first.crossed.and_not(&second.crossed).is_zero()
        && first.live_area <= second.live_area
        && first.unspillable_area <= second.unspillable_area
        && first.adjacency_misses <= second.adjacency_misses
        && first.pending_first == second.pending_first
        && first.carried_copies <= second.carried_copies
        && first.carried_watch == second.carried_watch
}

/// Restart a search that still exceeds capacity with wider beams, within the retry budget: the
/// beam of `retry_beam_width` for a block the ordinary beam searched, `large_retry_beam_widths` in
/// turn for a longer one (Python `_retry_pressure`).
///
/// Clobbers can force unavoidable excess: those blocks keep their ordinary result, as do blocks
/// whose excess is that of their exit already, which no order lowers. Partial schedules cannot
/// replace a complete incumbent; a failed or exhausted retry returns it unchanged.
fn retry_pressure(
    cx: &Context,
    problem: &BlockProblem,
    initial: &State,
    mut incumbent: State,
    options: &Options,
    statistics: &mut Statistics,
) -> State {
    let widths: &[usize] = if problem.operations.len() > options.beam_max_operations {
        options.large_retry_beam_widths
    } else if options.retry_beam_width > options.beam_width {
        std::slice::from_ref(&options.retry_beam_width)
    } else {
        &[]
    };
    let mut budget = options.retry_max_evaluations;
    // Every schedule has at least the peaks of the block's exit.
    let floor = problem.excess(initial);
    if widths.is_empty()
        || problem.excess(&incumbent) <= floor
        || problem.clobbered_banks.iter().any(|&b| b != 0)
    {
        return incumbent;
    }
    statistics.blocks_retried += 1;
    let mut improved = false;
    for &width in widths {
        if budget == 0 || problem.excess(&incumbent) <= floor {
            break;
        }
        let before = statistics.candidate_evaluations;
        let candidate = search(
            cx,
            problem,
            initial,
            &incumbent,
            options,
            statistics,
            width,
            Some(budget),
        );
        let used = statistics.candidate_evaluations - before;
        statistics.retry_evaluations += used;
        budget = budget.saturating_sub(used);
        if problem.excess(&candidate) >= problem.excess(&incumbent)
            || candidate.carried_copies > incumbent.carried_copies
            || candidate.adjacency_misses > incumbent.adjacency_misses
            || candidate.copies + candidate.crossed.count()
                > incumbent.copies + incumbent.crossed.count()
        {
            continue;
        }
        incumbent = candidate;
        improved = true;
    }
    if improved {
        statistics.retry_improvements += 1;
    }
    incumbent
}

// Python's parameters.
#[allow(clippy::too_many_arguments)]
fn search(
    cx: &Context,
    problem: &BlockProblem,
    initial: &State,
    baseline: &State,
    options: &Options,
    statistics: &mut Statistics,
    width: usize,
    max_evaluations: Option<usize>,
) -> State {
    let mut beam = vec![initial.clone()];
    let mut ready_sets = vec![problem.sources()];
    let mut evaluations = 0;
    let budget = max_evaluations.unwrap_or(options.max_evaluations);
    // No bank's peak goes beyond the baseline's, but for one that fits and stays within capacity:
    // such a peak costs nothing (`final_key`).
    let bound: Vec<i64> = baseline
        .peaks
        .iter()
        .zip(&problem.banks)
        .map(|(&peak, bank)| peak.max(bank.registers.len() as i64))
        .collect();
    for _ in 0..problem.operations.len() {
        let mut candidates = Vec::new();
        for (state, ready) in beam.iter().zip(&ready_sets) {
            let mut legal = 0;
            for index in ready.descending() {
                if evaluations >= budget {
                    statistics.budget_exhaustions += 1;
                    statistics.candidate_evaluations += evaluations;
                    return baseline.clone();
                }
                evaluations += 1;
                let Some(candidate) = problem.step(cx, state, index) else {
                    continue;
                };
                if candidate.peaks.iter().zip(&bound).any(|(a, b)| a > b) {
                    continue;
                }
                candidates.push((problem.key(&candidate), candidates.len(), candidate, ready));
                legal += 1;
                if legal >= options.ready_limit {
                    break;
                }
            }
        }
        if candidates.is_empty() {
            statistics.dead_ends += 1;
            statistics.candidate_evaluations += evaluations;
            return baseline.clone();
        }
        // Trial number breaks exact ties. Only survivors get a new ready set.
        candidates.sort_unstable_by_key(|&(key, number, ..)| (key, number));
        beam.clear();
        let mut next_ready = Vec::new();
        for (_, _, candidate, ready) in candidates {
            if beam.iter().any(|other| dominates(other, &candidate)) {
                continue;
            }
            next_ready.push(problem.ready_after(ready, &candidate));
            beam.push(candidate);
            if beam.len() == width {
                break;
            }
        }
        ready_sets = next_ready;
    }
    statistics.candidate_evaluations += evaluations;
    let best = beam
        .into_iter()
        .min_by_key(|c| problem.key(c))
        .expect("a candidate");
    if problem.final_key(&best) < problem.final_key(baseline) {
        best
    } else {
        baseline.clone()
    }
}

/// Each scheduled operation reads its immediate predecessor or is the terminator.
fn single_order(cx: &Context, operations: &[OperationId]) -> bool {
    let mut previous = None;
    for &operation in operations {
        if cx.has_trait(operation, &Trait::Unscheduled) {
            continue;
        }
        if previous.is_some()
            && !cx.has_trait(operation, &Trait::Terminator)
            && !cx
                .operation(operation)
                .operands()
                .iter()
                .any(|&operand| owner_of(cx, value_of(cx, operand)) == previous)
        {
            return false;
        }
        previous = Some(operation);
    }
    true
}

/// Improve block orders after flag normalization, with bounded search. Input order is always a
/// candidate. Large blocks use a width-one search; oversized blocks and incomplete searches
/// retain the input. An additional greedy run makes the beam experiment at least as good as that
/// run's score. `can_commute` gives the operand swaps the allocator may make, so that a tied
/// input it can swap for one that dies costs no copy.
// Python's parameters.
#[allow(clippy::too_many_arguments)]
pub fn schedule_pressure(
    cx: &mut Context,
    function: &MIFunction,
    banks: &[PressureBank],
    unspillable: &Registers,
    options: &Options,
    policy: Option<Policy>,
    can_commute: Option<CanCommute>,
    rebase: Option<Rebase>,
) -> Result<Statistics, String> {
    let mut statistics = Statistics::default();
    // Neither reordering nor rebasing changes the block boundaries.
    let liveness = compute_liveness(cx, function);
    if let Some(policy) = policy {
        schedule_adjacent(
            cx,
            function,
            banks,
            unspillable,
            policy,
            rebase,
            Some(&liveness),
        )?;
    }
    for &block in function.blocks(cx).to_vec().iter() {
        let size = cx
            .block(block)
            .operations()
            .iter()
            .filter(|&&o| !cx.has_trait(o, &Trait::Unscheduled))
            .count();
        if size < 2 {
            continue;
        }
        if size > options.max_operations {
            statistics.oversized_blocks += 1;
            continue;
        }
        if single_order(cx, cx.block(block).operations()) {
            continue;
        }
        statistics.blocks_considered += 1;
        let (mut problem, initial) = build_problem(
            cx,
            block,
            &liveness[&block].live_out.order,
            banks,
            unspillable,
            can_commute,
        );
        let pairs = policy
            .map(|p| requested_pairs(cx, &problem.operations, p))
            .unwrap_or_default();
        for &(first, second) in &pairs {
            let index = |op| problem.operations.iter().position(|&o| o == op).unwrap();
            problem
                .adjacency_predecessors
                .insert(index(second), index(first));
        }
        let baseline = evaluate_indices(cx, &problem, &initial, &(0..size).collect::<Vec<_>>())
            .ok_or("pressure scheduling requires repaired unspillable lifetimes")?;
        keep_clusters(cx, &mut problem, &baseline, &pairs);
        let mut best = search(
            cx,
            &problem,
            &initial,
            &baseline,
            options,
            &mut statistics,
            1,
            None,
        );
        if size <= options.beam_max_operations && options.beam_width > 1 {
            let alternative = search(
                cx,
                &problem,
                &initial,
                &baseline,
                options,
                &mut statistics,
                options.beam_width,
                None,
            );
            if problem.final_key(&alternative) < problem.final_key(&best) {
                best = alternative;
            }
        }
        best = retry_pressure(cx, &problem, &initial, best, options, &mut statistics);
        best = hoist_above_calls(cx, &problem, &initial, best, options, &mut statistics);
        if best.order().eq(0..size) {
            continue;
        }
        let mut order: Vec<OperationId> = cx
            .block(block)
            .operations()
            .iter()
            .copied()
            .filter(|&o| cx.has_trait(o, &Trait::Unscheduled))
            .collect();
        order.extend(best.order().map(|i| problem.operations[i]));
        cx.reorder_operations(block, order);
        statistics.blocks_changed += 1;
    }
    if let Some(policy) = policy {
        schedule_adjacent(
            cx,
            function,
            banks,
            unspillable,
            policy,
            rebase,
            Some(&liveness),
        )?;
    }
    Ok(statistics)
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::mir::{ClassConstraint, new_context, x86_instructions::instruction_op};
    use crate::x86::{
        instructions::{JMP_1, MOV64rr},
        registers::CLS_GR64,
    };
    fn op(cx: &mut Context, block: BlockId, inputs: &[ValueId]) -> ValueId {
        // Only the data dependencies matter in these synthetic DAGs.
        let name = instruction_op(cx, MOV64rr);
        let operation = cx.add_operation(block, name, OperationProperties::machine(MOV64rr));
        for &input in inputs {
            cx.add_operand(OperandOwner::Operation(operation), Some(input));
        }
        cx.add_result(operation, Type::Class(ClassConstraint::new(CLS_GR64)))
    }
    #[test]
    fn ready_sets_follow_the_placed_operation() {
        let mut seed = 311u32;
        let mut next = || {
            seed = seed.wrapping_mul(1664525).wrapping_add(1013904223);
            seed
        };
        let mut cx = new_context();
        for size in std::iter::repeat_n(12, 20).chain([64, 129]) {
            let function = MIFunction::new(&mut cx, "dag");
            let block = cx.add_block(function.body, "entry", Default::default());
            let mut values = Vec::new();
            for _ in 0..size {
                let inputs: Vec<_> = values
                    .iter()
                    .copied()
                    .filter(|_| next() >> 30 == 0)
                    .collect();
                values.push(op(&mut cx, block, &inputs));
            }
            crate::x86::builder::MachineBuilder::new(JMP_1, block)
                .build(&mut cx)
                .unwrap();
            let (problem, mut state) =
                build_problem(&cx, block, &[], &[], &Registers::new(&[]), None);
            let mut ready = problem.sources();
            while !state.remaining.is_zero() {
                let expected: Vec<_> = state
                    .remaining
                    .members()
                    .into_iter()
                    .rev()
                    .filter(|&i| !problem.successors[i].intersects(&state.remaining))
                    .collect();
                assert!(ready.descending().eq(expected.iter().copied()));
                let index = expected[next() as usize % expected.len()];
                state = problem.step(&cx, &state, index).unwrap();
                ready = problem.ready_after(&ready, &state);
            }
            assert!(ready.is_zero());
        }
    }

    #[test]
    fn blocks_with_a_single_order_are_not_searched() {
        let mut cx = new_context();
        let function = MIFunction::new(&mut cx, "chain");
        let block = cx.add_block(function.body, "entry", Default::default());
        let first = op(&mut cx, block, &[]);
        op(&mut cx, block, &[first]);
        crate::x86::builder::MachineBuilder::new(JMP_1, block)
            .build(&mut cx)
            .unwrap();
        let run = |cx: &mut Context| {
            schedule_pressure(
                cx,
                &function,
                &[],
                &Registers::new(&[]),
                &DEFAULT_OPTIONS,
                None,
                None,
                None,
            )
            .unwrap()
        };
        let stats = run(&mut cx);
        assert_eq!(
            (stats.blocks_considered, stats.candidate_evaluations),
            (0, 0)
        );
        op(&mut cx, block, &[first]);
        let mut order = cx.block(block).operations().to_vec();
        order.swap(2, 3);
        cx.reorder_operations(block, order);
        assert_eq!(run(&mut cx).blocks_considered, 1);
    }
}
