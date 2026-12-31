//! Shared allocation records, block traversal and queries on scheduled MIR.
//! Python `regalloc/context.py`.

use super::flow::{FlowCursor, FlowInfo};
use super::loop_invariants::CarriedValue;
use super::ordered::{OrderedMap, OrderedSet};
use super::support::operand_constraints as constraints_of;
use crate::graph::block_frequency::BlockFrequencyInfo;
use crate::graph::dfs::postorder;
use crate::graph::loops::{LoopId, LoopRegions};
use crate::hash::{HashMap, HashSet};
use crate::ir::{BlockId, EdgeId, OperandId, OperationId, Trait, ValueId};
use crate::mir::state::is_arbitrary;
use crate::mir::{Context, OperationProperties, Type};
use crate::scheduler::normal::clobbered_register_units;
use crate::scheduler::pressure::{LiveValues, Liveness, PressureBank};
use crate::x86::access::{operand_values, owner_of, value_of_operand};
use crate::x86::placement::is_frame_ready;
use crate::x86::regalloc::evex::EvexForms;
use crate::x86::regalloc::hooks::SlotId;
use crate::x86::registers::{Register, RegisterClass, RegisterUnits, UNIT_COUNT};
use std::rc::Rc;
use std::sync::Arc;

pub(super) type ValueSet = OrderedSet<ValueId>;

/// Locations and SSA representatives keyed by pre-allocation identity.
///
/// `register` names the physical location; `current` names the definition holding those bits
/// there. Copies, reloads, and allocator-added parameters retain the original identity used by
/// liveness and spill-slot bookkeeping. `in_memory` independently promises a valid stack copy.
/// Every incoming edge must satisfy both promises, even when its register already matches.
#[derive(Clone, Debug, Default)]
pub(super) struct AllocState {
    pub(super) register: OrderedMap<ValueId, Register>,
    pub(super) in_memory: ValueSet,
    pub(super) current: OrderedMap<ValueId, ValueId>,
}

impl AllocState {
    pub(super) fn representative(&self, value: ValueId) -> ValueId {
        self.current.get(&value).copied().unwrap_or(value)
    }

    pub(super) fn assigned_units(&self) -> RegisterUnits {
        let mut units = RegisterUnits::EMPTY;
        for register in self.register.values() {
            units.insert(&register.units());
        }
        units
    }
}

/// The allocator's view while walking one block.
///
/// Like `AllocState`, locations are keyed by original identity and `current` names the actual
/// definition to read. Register occupancy uses original identities too, so a change of
/// representative does not change liveness.
pub(super) struct RegAllocState {
    pub(super) block: BlockId,
    pub(super) assigned_units: RegisterUnits,
    /// Units unavailable to every placement while allocating one operation.
    pub(super) held_units: RegisterUnits,
    /// Held units counted as assigned only because of the hold.
    pub(super) held_free: RegisterUnits,
    pub(super) next_uses: FlowCursor,
    pub(super) regunit2value: [Option<ValueId>; UNIT_COUNT],
    pub(super) register: OrderedMap<ValueId, Register>,
    pub(super) current: OrderedMap<ValueId, ValueId>,
    pub(super) in_memory: ValueSet,
    pub(super) instructions_inserted: bool,
    pub(super) tied_preferences: OrderedMap<ValueId, (Register, f64)>,
    /// Safe source and position before the first local preservation move. Only used if this value
    /// subsequently needs a stack copy.
    pub(super) preservation_points: OrderedMap<ValueId, SpillPoint>,
}

/// Where a value left the live set, as a position later inserts cannot shift.
///
/// Held as the operation the store would follow, never the one it would come in front of.
/// Everything the allocator inserts from here on goes in front of that operation too, and the
/// store has to stay ahead of all of them: the eviction freed a register, so one of those inserts
/// may be a copy that takes it over, and a store placed behind that would read the wrong value.
/// `after` is None when the eviction sat at the top of the block. `value` is the actual SSA
/// representative whose register is still valid at that position.
#[derive(Clone, Debug, PartialEq)]
pub(super) struct SpillPoint {
    pub(super) block: BlockId,
    pub(super) after: Option<OperationId>,
    pub(super) value: ValueId,
}

impl SpillPoint {
    pub(super) fn insertion_point(&self, cx: &Context) -> OperationId {
        let operations = cx.block(self.block).operations();
        match self.after {
            Some(after) if !cx.has_trait(after, &Trait::Unscheduled) => {
                let index = operations
                    .iter()
                    .position(|&o| o == after)
                    .expect("the operation");
                operations[index + 1]
            }
            // Frame setup may have been inserted since this point was saved.
            _ => top_of(cx, self.block),
        }
    }
}

/// The operation to insert in front of to land at the top of `block`. Skip unscheduled
/// operations, including frame setup, so allocator-inserted stack accesses follow the definition
/// of their frame state.
pub(super) fn top_of(cx: &Context, block: BlockId) -> OperationId {
    cx.block(block)
        .operations()
        .iter()
        .copied()
        .find(|&o| !cx.has_trait(o, &Trait::Unscheduled))
        .unwrap_or_else(|| panic!("{} holds no instruction", cx.block(block).label.escaped()))
}

/// One value that has to arrive somewhere on the other side of an edge.
///
/// An edge does not carry a shared set of values: a block argument renames, the source holding
/// the edge's operand value and the target the argument. For everything that lives straight
/// through, `source` and `target` are the same value. `operand` is the edge operand to repoint at
/// whatever ends up in the target's register, including allocator-added arguments for
/// straight-through values. It is None for a demoted argument, whose operand is already gone, or
/// a caller that needs only physical reconciliation.
#[derive(Clone, Debug)]
pub(super) struct Transfer {
    pub(super) source: ValueId,
    pub(super) target: ValueId,
    pub(super) operand: Option<OperandId>,
}

/// Calls in one loop and pressure bank, in backward block scans. Each
/// call has a weight and internal count. Each entering value has a
/// half-open range of calls it crosses per block.
#[derive(Default)]
pub(super) struct CallDemand {
    pub(super) bank: usize,
    pub(super) calls: Vec<(f64, usize)>,
    pub(super) runs: Vec<(ValueId, usize, usize)>,
}

pub(crate) struct RegAllocContext {
    /// Private to allocation. Pressure, invariant selection and flow share it.
    /// Carrying rebuilds it once after edits. Allocation adds no blocks.
    pub(super) liveness: crate::scheduler::pressure::Liveness,
    pub(super) unallocatable_units: RegisterUnits,
    pub(super) unallocatable_modeled: Vec<Register>,
    /// Target hooks that depend on the function (x86/regalloc.py `_NarrowMoves`).
    pub(super) moves: Moves,
    /// Per class, a subclass whose registers are cheaper to use and how many of them to keep
    /// free for the values that need them.
    pub(super) cheaper_registers: HashMap<RegisterClass, (RegisterClass, usize)>,
    /// The EVEX forms whose wider classes a new value's definition can write instead of the one
    /// its opcode declares (`wider_result()`, Python's hook of that name).
    pub(crate) evex_forms: Arc<EvexForms>,
    pub(super) loop_rematerialization: OrderedMap<ValueId, OrderedMap<LoopId, f64>>,
    /// The weight of the recreations of each value with a long recreation that is read several
    /// times, were every call to drop it (`prepare_address_recreations`, `keep-addresses`).
    pub(super) address_recreations: HashMap<ValueId, f64>,
    /// Each loop's blocks, nested loops included, in loop tree order: walks over them sum
    /// weights and emit restores.
    pub(super) loop_members: LoopRegions<BlockId>,
    pub(super) loop_read_positions: HashMap<ValueId, Vec<usize>>,
    /// The register units some operation of the loop overwrites: calls, fixed results.
    pub(super) loop_clobbers: Vec<RegisterUnits>,
    /// Whether any block in each loop calls, independent of register clobbers.
    pub(super) calling_loops: Vec<bool>,
    /// In pressure bank order per loop. Empty without a call in a loop.
    pub(super) loop_call_demand: Vec<Vec<CallDemand>>,
    /// Let a recipe the loop reads give up a register that survives calls for a value crossing
    /// them (`make_call_room`). Off on x86, where it traded a constant for more copies at the
    /// back edge as often as not.
    pub(super) call_room_recipes: bool,
    /// Recreate every short recipe an edge moves rather than copy it (`reconcile_edge`): where a
    /// constant costs no more than a copy, as on AArch64. On x86 only a recipe on a move cycle is
    /// recreated.
    pub(super) edge_recipes: bool,

    pub(super) allocated_blocks: HashSet<BlockId>,
    /// One slot per pre-regalloc value, for the whole function.
    pub(super) spill_infos: OrderedMap<ValueId, SlotId>,
    /// Noninterfering phi-connected values may share a slot. Computed on the original MIR.
    pub(super) spill_leader: HashMap<ValueId, ValueId>,
    /// The values sharing each leader's slot, which has to hold every one.
    pub(super) spill_groups: OrderedMap<ValueId, Vec<ValueId>>,
    /// Where each value was evicted from the live set, in allocation order. The store that fills
    /// its slot has to reach all of them, but need not sit at any: `emit_deferred_spills` picks
    /// the placement once they are all known.
    pub(super) spill_points: OrderedMap<ValueId, Vec<SpillPoint>>,
    /// Local restores retained until allocation reveals whether later reads actually share their
    /// register, or eviction gives them separate loads.
    pub(super) local_reloads: OrderedMap<ValueId, SlotId>,
    /// Reload/copy value -> the pre-regalloc value it stands in for.
    pub(super) origin: HashMap<ValueId, ValueId>,
    /// State at each allocated block's entry and exit, so an edge can be reconciled from
    /// whichever end is allocated second.
    pub(super) entry_states: HashMap<BlockId, AllocState>,
    pub(super) exit_states: HashMap<BlockId, AllocState>,
    pub(super) join_preferences: OrderedMap<ValueId, Register>,
    /// Values feeding a block argument that was demoted to memory, per edge. The edge operand is
    /// gone by then, so the store is driven from here.
    pub(super) pending_transfers: OrderedMap<EdgeId, Vec<Transfer>>,
    /// Loop-header transfers by spill leader, in demotion order. A source's
    /// weights are summed in first-pending edge order across all leaders.
    pub(super) slot_back_edges: HashMap<ValueId, Vec<(LoopId, EdgeId, ValueId)>>,
    pub(super) back_edge_order: HashMap<EdgeId, usize>,
    pub(super) successor_reads: HashMap<BlockId, SuccessorReads>,
    /// The arguments that were demoted, to check nothing still refers to them.
    pub(super) demoted_arguments: Vec<ValueId>,
    /// Values a boundary turned out of their register. Their store goes at the definition.
    pub(super) displaced: ValueSet,
    /// Where the edges into a boundary that displaced a value leave the value's register.
    pub(super) displaced_edges: OrderedMap<ValueId, Vec<SpillPoint>>,
    pub(super) flow: Option<Rc<FlowInfo>>,
    pub(super) frequencies: Option<Rc<BlockFrequencyInfo<BlockId>>>,
    /// The branch probabilities of each block's edges, with the frequencies.
    pub(super) probabilities: HashMap<BlockId, Vec<f64>>,
    /// Position of each value in the function, to break ties by.
    pub(super) value_order: HashMap<ValueId, usize>,
    /// Synthetic arguments name live-through representatives at block entry.
    pub(super) boundary_parameters: OrderedMap<BlockId, OrderedMap<ValueId, ValueId>>,
    /// Banks to measure a loop's pressure in. Empty disables the pressure cap.
    pub(super) pressure_banks: Vec<PressureBank>,
    pub(super) carry_loop_invariants: bool,
    /// Each loop's peak demand per pressure bank, its nested loops included.
    pub(super) loop_pressure: HashMap<LoopId, Vec<i64>>,
    /// Header arguments standing in for a value throughout a loop.
    pub(super) carried: OrderedMap<ValueId, CarriedValue>,
    /// Arguments defined in memory by incoming transfers, or carried arguments whose shared slot
    /// was filled before the loop.
    pub(super) filled_on_entry: ValueSet,
    /// Names from REGALLOC_EXPERIMENTS that are enabled.
    /// `entry-takes-clobbered` lets a live-in take a free register the loop clobbers
    /// before its next read even with a filled slot or a recipe arriving elsewhere.
    pub(crate) experiments: Vec<String>,
    /// Indexed by loop number, including the root.
    pub(super) outermost_loops: Vec<LoopId>,
    /// The calls and their positions in their blocks.
    pub(super) call_positions: HashMap<OperationId, usize>,
    pub(super) call_reloads: CallReloads,
    /// For the call-exchange experiment that counts later calls: the blocks reachable from
    /// each block (a set as large as the function for each block, also built for debug checks).
    pub(super) reachable: crate::ir::IdMap<BlockId, crate::ir::IdSet<BlockId>>,
    /// The blocks with a call or from which one is reachable.
    pub(super) calls_ahead: HashSet<BlockId>,
    pub(super) dominators: Option<std::rc::Rc<crate::graph::dominance::DominatorTree<BlockId>>>,
    /// For joins without a call ahead: the blocks from which a call or a loop is reachable, made when
    /// first asked for (`reaches_call_or_loop`).
    pub(super) reaching_calls: std::cell::RefCell<Option<HashSet<BlockId>>>,
    /// What each dispatch block's successors read, `dispatch_reads` says.
    pub(super) dispatch_reads: std::cell::RefCell<HashMap<BlockId, Rc<HashMap<ValueId, f64>>>>,
    /// Per join, the registers its arguments are expected in, with the number of exit states
    /// they were computed from (`join_register_conflicts`).
    pub(super) join_claims: std::cell::RefCell<HashMap<BlockId, JoinClaims>>,
}

/// The number of exit states the claims of a join were computed from, and per argument the
/// units of the registers it arrives in most.
type JoinClaims = (usize, Rc<Vec<(ValueId, RegisterUnits)>>);

impl RegAllocContext {
    pub(crate) fn new(
        liveness: crate::scheduler::pressure::Liveness,
        unallocatable_units: RegisterUnits,
        unallocatable_modeled: Vec<Register>,
        moves: Moves,
        cheaper_registers: HashMap<RegisterClass, (RegisterClass, usize)>,
        pressure_banks: Vec<PressureBank>,
        carry_loop_invariants: bool,
    ) -> Self {
        Self {
            liveness,
            unallocatable_units,
            unallocatable_modeled,
            moves,
            cheaper_registers,
            evex_forms: Arc::default(),
            loop_rematerialization: OrderedMap::new(),
            address_recreations: HashMap::default(),
            loop_members: LoopRegions::default(),
            loop_read_positions: HashMap::default(),
            loop_clobbers: Vec::new(),
            loop_call_demand: Vec::new(),
            call_room_recipes: false,
            edge_recipes: false,
            calling_loops: Vec::new(),
            allocated_blocks: HashSet::default(),
            spill_infos: OrderedMap::new(),
            spill_leader: HashMap::default(),
            spill_groups: OrderedMap::new(),
            spill_points: OrderedMap::new(),
            local_reloads: OrderedMap::new(),
            origin: HashMap::default(),
            entry_states: HashMap::default(),
            exit_states: HashMap::default(),
            join_preferences: OrderedMap::new(),
            successor_reads: HashMap::default(),
            pending_transfers: OrderedMap::new(),
            slot_back_edges: HashMap::default(),
            back_edge_order: HashMap::default(),
            demoted_arguments: Vec::new(),
            displaced: ValueSet::new(),
            displaced_edges: OrderedMap::new(),
            flow: None,
            frequencies: None,
            probabilities: HashMap::default(),
            value_order: HashMap::default(),
            boundary_parameters: OrderedMap::new(),
            pressure_banks,
            carry_loop_invariants,
            loop_pressure: HashMap::default(),
            carried: OrderedMap::new(),
            filled_on_entry: ValueSet::new(),
            experiments: Vec::new(),
            call_positions: HashMap::default(),
            call_reloads: Default::default(),
            outermost_loops: Vec::new(),
            reachable: crate::ir::IdMap::default(),
            calls_ahead: HashSet::default(),
            dominators: None,
            reaching_calls: std::cell::RefCell::new(None),
            dispatch_reads: Default::default(),
            join_claims: Default::default(),
        }
    }
}

/// What the allocator mutates: the IR, the function and the allocator's own context.
pub(crate) struct Env<'a> {
    pub(crate) cx: &'a mut Context,
    pub(crate) function: &'a mut crate::mir::MIFunction,
    pub(crate) ctx: RegAllocContext,
}

/// The move hooks of a function (x86/regalloc.py `_NarrowMoves`): the values read only narrow move
/// as narrow values, and what the allocator adds to hold one is a narrow value; the narrow values
/// in `whole` keep slots of 8 bytes.
#[derive(Default)]
pub(crate) struct Moves {
    pub(crate) narrow: HashSet<ValueId>,
    pub(crate) whole: HashSet<ValueId>,
    /// Whether the target moves whole mask registers (AVX-512BW).
    pub(crate) wide_masks: bool,
    pub(crate) slot_classes: HashMap<SlotId, RegisterClass>,
}

pub(super) fn get_register(cx: &Context, value: ValueId) -> Register {
    match &cx.value(value).ty {
        Type::Register(fixed) => fixed.register,
        Type::Class(class) => class.assigned.expect("an assigned register"),
        other => panic!("a value without a register: {other}"),
    }
}

pub(super) fn origin(ctx: &RegAllocContext, value: ValueId) -> ValueId {
    ctx.origin.get(&value).copied().unwrap_or(value)
}

/// Note that `value`, a restore or copy, stands in for `original`.
pub(super) fn stand_in(ctx: &mut RegAllocContext, value: ValueId, original: ValueId) {
    ctx.origin.insert(value, original);
}

/// The constraint of operand `number` of `operation`.
pub(super) fn operand_constraint_of(
    cx: &Context,
    operation: OperationId,
    number: usize,
) -> Option<Type> {
    cx.properties::<OperationProperties>(operation)?
        .operand_constraints
        .get(number)
        .cloned()
        .flatten()
}

/// The result tied to operand `number` (Python `constraint.tied_to` of an operand).
pub(super) fn tied_result_of(cx: &Context, operation: OperationId, number: usize) -> Option<usize> {
    crate::scheduler::pressure::operand_tied_result(cx, operation, number)
}

/// The operand a result is tied to (Python `result.type.tied_to`).
pub(super) fn tied_operand_of(
    cx: &Context,
    operation: OperationId,
    result: usize,
) -> Option<usize> {
    super::support::result_tied_operand(cx, operation, result)
}

/// Whether recreating `value` is cheaper and safer than storing it.
///
/// Immediates and constant addresses are carried in operation properties, not register operands,
/// so this recognizes them without naming target opcodes. Requiring one register result, other
/// results only states nobody reads or, for a REMATERIALIZABLE definition, anything nobody reads,
/// which the target's rematerialize() leaves out, and no operands but the ARBITRARY or
/// frame-ready state excludes flags, memory/state dependencies, tied instructions, and every
/// computation that reads a register. A load from the constant pool qualifies: nothing orders it;
/// so does the address of a stack slot.
pub(super) fn is_rematerializable(cx: &Context, value: ValueId) -> bool {
    let Some(operation) = owner_of(cx, value) else {
        return false;
    };
    matches!(cx.value(value).ty, Type::Class(_))
        && !cx.has_trait(operation, &Trait::Clobbers)
        && !cx.has_trait(operation, &Trait::Distinct)
        && cx.operation(operation).results().iter().all(|&result| {
            result == value
                || (cx.value(result).uses().is_empty()
                    && (matches!(cx.value(result).ty, Type::State | Type::AntiDependency)
                        || cx.has_trait(operation, &Trait::Rematerializable)))
        })
        && operand_values(cx, operation).into_iter().all(|v| {
            matches!(cx.value(v).ty, Type::State) && (is_arbitrary(cx, v) || is_frame_ready(cx, v))
        })
}

/// Whether `edge` enters a loop header from inside its loop (Python `_is_back_edge`).
pub(super) fn is_back_edge(cx: &Context, ctx: &RegAllocContext, edge: crate::ir::EdgeId) -> bool {
    let flow = ctx.flow.as_ref().expect("lookahead");
    let dest = cx.edge(edge).dest;
    let loop_id = flow.loops.node_to_loop[&dest];
    flow.loops.loops[loop_id.0].depth > 0
        && flow.loops.header(loop_id) == dest
        && ctx.loop_members[&loop_id].contains(&cx.edge(edge).source)
}

/// The registers `operation` takes from a value living across it: those it clobbers and those it
/// reads or writes as fixed operands.
pub(super) fn operation_clobbers(cx: &Context, operation: OperationId) -> RegisterUnits {
    // clobbered_register_units already includes fixed results.
    let mut clobbers = clobbered_register_units(cx, operation);
    for constraint in constraints_of(cx, operation) {
        if let Some(Type::Register(fixed)) = constraint {
            clobbers.insert(&fixed.register.units());
        }
    }
    clobbers
}

pub(super) fn clobbered(clobbered_units: &RegisterUnits, register: Register) -> bool {
    clobbered_units.intersects(&register.units())
}

pub(super) fn available(assigned_units: &RegisterUnits, register: Register) -> bool {
    !assigned_units.intersects(&register.units())
}

pub(super) fn next_use_distance(next_uses: &FlowCursor, value: ValueId) -> i64 {
    next_uses.lookahead(value).distance()
}

/// Nonempty blocks in function order. Within a block, each value's list
/// occupies one contiguous run, from the last call back to the first.
/// The flat storage avoids allocating a map and lists for each switch arm.
#[derive(Default)]
pub(super) struct CallReloads {
    pub(super) blocks: OrderedMap<BlockId, std::ops::Range<usize>>,
    pub(super) records: Vec<Reload>,
}

pub(super) struct Reload {
    pub(super) value: ValueId,
    pub(super) index: u32,
    pub(super) weight: f64,
    pub(super) in_register: f64,
}

impl CallReloads {
    pub(super) fn for_value(
        &self,
        range: &std::ops::Range<usize>,
        value: ValueId,
    ) -> impl Iterator<Item = &Reload> {
        let records = &self.records[range.clone()];
        let start = records.partition_point(|r| r.value < value);
        records[start..]
            .iter()
            .take_while(move |r| r.value == value)
    }
}

/// Whether the allocator places this value at all.
///
/// State values have no register, and a value pinned to a register the target models but does not
/// hand out -- the stack pointer -- is always where it belongs.
pub(super) fn tracked(cx: &Context, ctx: &RegAllocContext, value: ValueId) -> bool {
    match &cx.value(value).ty {
        Type::Class(_) => true,
        Type::Register(fixed) => !ctx.unallocatable_modeled.contains(&fixed.register),
        _ => false,
    }
}

/// The block's arguments that need a place.
///
/// Read `argument.number()` rather than the position in this list to find the operand feeding one:
/// demoting an argument renumbers the rest.
pub(super) fn block_arguments(cx: &Context, ctx: &RegAllocContext, block: BlockId) -> Vec<ValueId> {
    cx.block(block)
        .arguments()
        .iter()
        .copied()
        .filter(|&argument| tracked(cx, ctx, argument) && !ctx.origin.contains_key(&argument))
        .collect()
}

pub(super) fn edge_operand_values(cx: &Context, edge: EdgeId) -> HashSet<ValueId> {
    // An allocator-added parameter may not have an incoming value yet.
    cx.edge(edge)
        .operands()
        .iter()
        .filter_map(|&op| cx.operand(op).value)
        .collect()
}

/// Number of outgoing edges reading each value. Parallel edges count
/// separately, but an operand that is also live through counts only once.
#[derive(Default)]
pub(super) struct SuccessorReads {
    pub(super) counts: HashMap<ValueId, usize>,
}

impl SuccessorReads {
    fn adjust(&mut self, values: impl Iterator<Item = ValueId>, add: bool) {
        for value in values {
            if add {
                *self.counts.entry(value).or_default() += 1;
            } else {
                let count = self.counts.get_mut(&value).expect("counted edge read");
                *count -= 1;
                if *count == 0 {
                    self.counts.remove(&value);
                }
            }
        }
    }

    pub(super) fn adjust_edge(
        &mut self,
        cx: &Context,
        liveness: &Liveness,
        edge: EdgeId,
        add: bool,
    ) {
        let live = &liveness[&cx.edge(edge).dest].live_in;
        self.adjust(live.iter(), add);
        self.adjust(
            edge_operand_values(cx, edge)
                .into_iter()
                .filter(|v| !live.contains(*v)),
            add,
        );
    }

    pub(super) fn update_operands(
        &mut self,
        live: &LiveValues,
        before: &HashSet<ValueId>,
        after: &HashSet<ValueId>,
    ) {
        self.adjust(
            before
                .difference(after)
                .copied()
                .filter(|v| !live.contains(*v)),
            false,
        );
        self.adjust(
            after
                .difference(before)
                .copied()
                .filter(|v| !live.contains(*v)),
            true,
        );
    }
}

pub(super) fn terminator_registers(
    cx: &Context,
    block: BlockId,
) -> impl Iterator<Item = Register> + '_ {
    let terminator = cx.block(block).terminator().expect("a terminator");
    cx.operation(terminator)
        .operands()
        .iter()
        .filter_map(move |&operand| {
            let value = value_of_operand(cx, operand);
            (matches!(cx.value(value).ty, Type::Register(_) | Type::Class(_))
                && !is_arbitrary(cx, value))
            .then(|| get_register(cx, value))
        })
}

/// Whether the allocator runs with the experiment `name` (Python's `REGALLOC_EXPERIMENTS`).
pub(super) fn experiment(ctx: &RegAllocContext, name: &str) -> bool {
    ctx.experiments.iter().any(|e| e == name)
}

/// `postorder` reversed from the entry.
pub(super) fn cfg_rpo(cx: &Context, entry: BlockId) -> Vec<BlockId> {
    let mut result = postorder([entry], |b| cx.successors_iter(b));
    result.reverse();
    result
}
