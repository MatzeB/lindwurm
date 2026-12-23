//! Allocate scheduled MIR using immutable lookahead and local spill decisions (Python
//! `regalloc/regalloc.py`).
//!
//! Requires split critical edges, repaired unspillable register lifetimes and reachability
//! from the entry for every block except the exit. Target hooks create
//! copies and stack operations. Boundary arguments and edge reconciliation make every register
//! transfer explicit in SSA. Small if-hammock joins share soft register homes from the first
//! allocated incoming path, including empty bypasses. Join arguments also prefer known
//! loop-header locations on backedges among their available incoming registers.
//!
//! The functions are the Python ones without their leading underscore. Python's `ctx` and
//! `state.ctx` are `ctx`, the IR is `cx`; both are passed to every function that needs them.
//! The exchange at calls (`call_exchange.rs`) and the joins without a call ahead (`edges.rs`)
//! are the default.

use super::class_constraints::subclass_of;
use super::evex::EvexForms;
use super::flow::{FlowCursor, FlowInfo, LOOP_EXIT_PENALTY, NO_NEXT_USE};
use super::hooks::{self, SlotId};
use super::loop_invariants::CarriedValue;
use super::ordered::{OrderedMap, OrderedSet};
pub use super::support::assigned_register;
pub use super::support::operand_constraints as constraints_of;
use crate::graph::block_frequency::BlockFrequencyInfo;
use crate::graph::loops::{LoopId, LoopRegions, Member, loop_regions};
use crate::hash::{HashMap, HashSet};
use crate::ir::{
    BlockId, EdgeId, OperandId, OperandOwner, OperationId, Trait, ValueId, ValueProducer,
};
use crate::mir::state::is_arbitrary;
use crate::mir::{Context, OperationProperties, Type};
use crate::x86::access::{block_of, operand_values, owner_of, value_block, value_of_operand};
use crate::x86::placement::is_frame_ready;
use crate::x86::registers::{Register, RegisterClass, RegisterUnits};
use crate::x86::schedule::normal::clobbered_register_units;
use crate::x86::schedule::pressure::PressureBank;
use std::rc::Rc;
use std::sync::Arc;

pub type ValueSet = OrderedSet<ValueId>;

/// Locations and SSA representatives keyed by pre-allocation identity.
///
/// `register` names the physical location; `current` names the definition holding those bits
/// there. Copies, reloads, and allocator-added parameters retain the original identity used by
/// liveness and spill-slot bookkeeping. `in_memory` independently promises a valid stack copy.
/// Every incoming edge must satisfy both promises, even when its register already matches.
#[derive(Clone, Debug, Default)]
pub struct AllocState {
    pub register: OrderedMap<ValueId, Register>,
    pub in_memory: ValueSet,
    pub current: OrderedMap<ValueId, ValueId>,
}

impl AllocState {
    pub fn representative(&self, value: ValueId) -> ValueId {
        self.current.get(&value).copied().unwrap_or(value)
    }

    pub fn assigned_units(&self) -> RegisterUnits {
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
pub struct RegAllocState {
    pub block: BlockId,
    pub assigned_units: RegisterUnits,
    /// Units unavailable to every placement while allocating one operation.
    pub held_units: RegisterUnits,
    /// Held units counted as assigned only because of the hold.
    pub held_free: RegisterUnits,
    pub next_uses: FlowCursor,
    pub regunit2value: HashMap<usize, ValueId>,
    pub register: OrderedMap<ValueId, Register>,
    pub current: OrderedMap<ValueId, ValueId>,
    pub in_memory: ValueSet,
    pub instructions_inserted: bool,
    pub tied_preferences: OrderedMap<ValueId, (Register, f64)>,
    /// Safe source and position before the first local preservation move. Only used if this value
    /// subsequently needs a stack copy.
    pub preservation_points: OrderedMap<ValueId, SpillPoint>,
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
pub struct SpillPoint {
    pub block: BlockId,
    pub after: Option<OperationId>,
    pub value: ValueId,
}

impl SpillPoint {
    pub fn insertion_point(&self, cx: &Context) -> OperationId {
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
pub fn top_of(cx: &Context, block: BlockId) -> OperationId {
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
pub struct Transfer {
    pub source: ValueId,
    pub target: ValueId,
    pub operand: Option<OperandId>,
}

pub struct RegAllocContext {
    /// Private to allocation. Pressure, invariant selection and flow share it.
    /// Carrying rebuilds it once after edits. Allocation adds no blocks.
    pub liveness: crate::x86::schedule::pressure::Liveness,
    pub unallocatable_units: RegisterUnits,
    pub unallocatable_modeled: Vec<Register>,
    /// Target hooks that depend on the function (x86/regalloc.py `_NarrowMoves`).
    pub moves: Moves,
    /// Per class, a subclass whose registers are cheaper to use and how many of them to keep
    /// free for the values that need them.
    pub cheaper_registers: HashMap<RegisterClass, (RegisterClass, usize)>,
    /// The EVEX forms whose wider classes a new value's definition can write instead of the one
    /// its opcode declares (`wider_result()`, Python's hook of that name).
    pub evex_forms: Arc<EvexForms>,
    pub loop_rematerialization: OrderedMap<ValueId, OrderedMap<LoopId, f64>>,
    /// The weight of the recreations of each value with a long recreation that is read several
    /// times, were every call to drop it (`prepare_address_recreations`, `keep-addresses`).
    pub address_recreations: HashMap<ValueId, f64>,
    /// Each loop's blocks, nested loops included, in loop tree order: walks over them sum
    /// weights and emit restores.
    pub loop_members: LoopRegions<BlockId>,
    pub loop_read_positions: HashMap<ValueId, Vec<usize>>,
    /// The register units some operation of the loop overwrites: calls, fixed results.
    pub loop_clobbers: Vec<RegisterUnits>,
    /// Whether any block in each loop calls, independent of register clobbers.
    pub calling_loops: Vec<bool>,

    pub allocated_blocks: HashSet<BlockId>,
    /// One slot per pre-regalloc value, for the whole function.
    pub spill_infos: OrderedMap<ValueId, SlotId>,
    /// Noninterfering phi-connected values may share a slot. Computed on the original MIR.
    pub spill_leader: HashMap<ValueId, ValueId>,
    /// The values sharing each leader's slot, which has to hold every one.
    pub spill_groups: OrderedMap<ValueId, Vec<ValueId>>,
    /// Where each value was evicted from the live set, in allocation order. The store that fills
    /// its slot has to reach all of them, but need not sit at any: `emit_deferred_spills` picks
    /// the placement once they are all known.
    pub spill_points: OrderedMap<ValueId, Vec<SpillPoint>>,
    /// Local restores retained until allocation reveals whether later reads actually share their
    /// register, or eviction gives them separate loads.
    pub local_reloads: OrderedMap<ValueId, SlotId>,
    /// Reload/copy value -> the pre-regalloc value it stands in for.
    pub origin: HashMap<ValueId, ValueId>,
    /// State at each allocated block's entry and exit, so an edge can be reconciled from
    /// whichever end is allocated second.
    pub entry_states: HashMap<BlockId, AllocState>,
    pub exit_states: HashMap<BlockId, AllocState>,
    pub join_preferences: OrderedMap<ValueId, Register>,
    /// Values feeding a block argument that was demoted to memory, per edge. The edge operand is
    /// gone by then, so the store is driven from here.
    pub pending_transfers: OrderedMap<EdgeId, Vec<Transfer>>,
    /// Loop-header transfers by spill leader, in demotion order. A source's
    /// weights are summed in first-pending edge order across all leaders.
    pub slot_back_edges: HashMap<ValueId, Vec<(LoopId, EdgeId, ValueId)>>,
    pub back_edge_order: HashMap<EdgeId, usize>,
    pub successor_reads: HashMap<BlockId, super::edges::SuccessorReads>,
    /// The arguments that were demoted, to check nothing still refers to them.
    pub demoted_arguments: Vec<ValueId>,
    /// Values a boundary turned out of their register. Their store goes at the definition.
    pub displaced: ValueSet,
    /// Where the edges into a boundary that displaced a value leave the value's register.
    pub displaced_edges: OrderedMap<ValueId, Vec<SpillPoint>>,
    pub flow: Option<Rc<FlowInfo>>,
    pub frequencies: Option<Rc<BlockFrequencyInfo<BlockId>>>,
    /// The branch probabilities of each block's edges, with the frequencies.
    pub probabilities: HashMap<BlockId, Vec<f64>>,
    /// Position of each value in the function, to break ties by.
    pub value_order: HashMap<ValueId, usize>,
    /// Synthetic arguments name live-through representatives at block entry.
    pub boundary_parameters: OrderedMap<BlockId, OrderedMap<ValueId, ValueId>>,
    /// Banks to measure a loop's pressure in. Empty disables the pressure cap.
    pub pressure_banks: Vec<PressureBank>,
    pub carry_loop_invariants: bool,
    /// Each loop's peak demand per pressure bank, its nested loops included.
    pub loop_pressure: HashMap<LoopId, Vec<i64>>,
    /// Header arguments standing in for a value throughout a loop.
    pub carried: OrderedMap<ValueId, CarriedValue>,
    /// Arguments defined in memory by incoming transfers, or carried arguments whose shared slot
    /// was filled before the loop.
    pub filled_on_entry: ValueSet,
    /// Names from REGALLOC_EXPERIMENTS that are enabled.
    pub experiments: Vec<String>,
    /// Indexed by loop number, including the root.
    pub outermost_loops: Vec<LoopId>,
    /// The calls and their positions in their blocks.
    pub call_positions: HashMap<OperationId, usize>,
    pub call_reloads: super::call_exchange::CallReloads,
    /// Under the call-exchange experiments that count later calls: the blocks reachable from
    /// each block (a set as large as the function for each block, so made for them only).
    pub reachable: crate::ir::IdMap<BlockId, crate::ir::IdSet<BlockId>>,
    /// The blocks with a call or from which one is reachable.
    pub calls_ahead: HashSet<BlockId>,
    pub dominators: Option<std::rc::Rc<crate::graph::dominance::DominatorTree<BlockId>>>,
    /// For joins without a call ahead: the blocks from which a call or a loop is reachable, made when
    /// first asked for (`reaches_call_or_loop`).
    pub reaching_calls: std::cell::RefCell<Option<HashSet<BlockId>>>,
    /// What each dispatch block's successors read, `dispatch_reads` says.
    pub dispatch_reads: std::cell::RefCell<HashMap<BlockId, Rc<HashMap<ValueId, f64>>>>,
    /// Per join, the registers its arguments are expected in, with the number of exit states
    /// they were computed from (`join_register_conflicts`).
    pub join_claims: std::cell::RefCell<HashMap<BlockId, JoinClaims>>,
}

/// The number of exit states the claims of a join were computed from, and per argument the
/// units of the registers it arrives in most.
pub type JoinClaims = (usize, Rc<Vec<(ValueId, RegisterUnits)>>);

impl RegAllocContext {
    pub fn new(
        liveness: crate::x86::schedule::pressure::Liveness,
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
pub struct Env<'a> {
    pub cx: &'a mut Context,
    pub function: &'a mut crate::mir::MIFunction,
    pub ctx: RegAllocContext,
}

/// The move hooks of a function (x86/regalloc.py `_NarrowMoves`): the values read only narrow move
/// as narrow values, and what the allocator adds to hold one is a narrow value; the narrow values
/// in `whole` keep slots of 8 bytes.
#[derive(Default)]
pub struct Moves {
    pub narrow: HashSet<ValueId>,
    pub whole: HashSet<ValueId>,
    /// Whether the target moves whole mask registers (AVX-512BW).
    pub wide_masks: bool,
    pub slot_classes: HashMap<SlotId, RegisterClass>,
}

/// The bytes a slot for `value` takes (`make_spill_slot`'s size), without making it.
fn spill_slot_bytes(cx: &Context, moves: &Moves, value: ValueId) -> u64 {
    let (whole, narrow) = (moves.whole.contains(&value), moves.narrow.contains(&value));
    hooks::spill_slot_bytes(cx, value, whole, narrow, moves.wide_masks)
}

/// `make_copy` of the function's move hooks.
pub fn make_copy(
    env: &mut Env,
    before: OperationId,
    value: ValueId,
    register_class: Option<RegisterClass>,
) -> ValueId {
    let narrow = env.ctx.moves.narrow.contains(&value);
    let wide_masks = env.ctx.moves.wide_masks;
    hooks::make_copy(env.cx, before, value, narrow, register_class, wide_masks)
}

/// `swap` of the function's move hooks: two narrow values swap narrow.
pub fn swap_values(
    env: &mut Env,
    before: OperationId,
    first: ValueId,
    second: ValueId,
) -> Option<(ValueId, ValueId)> {
    let narrow =
        |env: &Env, v: ValueId| env.ctx.moves.narrow.contains(&v) || hooks::is_narrow(env.cx, v);
    let both = narrow(env, first) && narrow(env, second);
    hooks::swap(env.cx, before, first, second, both)
}

/// `make_spill_slot` of the function's move hooks.
pub fn make_spill_slot_for(env: &mut Env, value: ValueId) -> SlotId {
    let whole = env.ctx.moves.whole.contains(&value);
    let narrow = env.ctx.moves.narrow.contains(&value);
    let slot = hooks::make_spill_slot(
        env.cx,
        env.function,
        value,
        whole,
        narrow,
        env.ctx.moves.wide_masks,
    );
    if let Some(class) = hooks::copy_register_class(env.cx, value) {
        env.ctx.moves.slot_classes.insert(slot, class);
    }
    slot
}

/// `reload` in the class of the values the slot holds (xmm16 to xmm31 for those that may be
/// there).
pub fn reload(env: &mut Env, before: OperationId, slot: SlotId) -> ValueId {
    let class = env.ctx.moves.slot_classes.get(&slot).copied();
    hooks::reload(env.cx, env.function, before, slot, class)
}

/// The type of a value in `register_class` that holds `value`, such as a block argument the
/// allocator adds for it: of the same bits, if `value` is only a subregister. A narrow value's
/// stand-in is narrow.
pub fn stand_in_type(
    cx: &Context,
    moves: &Moves,
    value: ValueId,
    register_class: RegisterClass,
) -> Type {
    let mut class = crate::mir::ClassConstraint::new(register_class);
    class.subregister = match &cx.value(value).ty {
        Type::Class(c) => c.subregister,
        Type::Register(f) => f.subregister,
        _ => None,
    };
    if moves.narrow.contains(&value) {
        class.subregister = Some(crate::x86::registers::sub_32bit);
    }
    Type::Class(class)
}

pub fn get_register(cx: &Context, value: ValueId) -> Register {
    match &cx.value(value).ty {
        Type::Register(fixed) => fixed.register,
        Type::Class(class) => class.assigned.expect("an assigned register"),
        other => panic!("a value without a register: {other}"),
    }
}

pub fn origin(ctx: &RegAllocContext, value: ValueId) -> ValueId {
    ctx.origin.get(&value).copied().unwrap_or(value)
}

/// Note that `value`, a restore or copy, stands in for `original`.
pub fn stand_in(ctx: &mut RegAllocContext, value: ValueId, original: ValueId) {
    ctx.origin.insert(value, original);
}

/// The constraint of operand `number` of `operation`.
pub fn operand_constraint_of(cx: &Context, operation: OperationId, number: usize) -> Option<Type> {
    cx.operation(operation)
        .properties::<OperationProperties>()?
        .operand_constraints
        .get(number)
        .cloned()
        .flatten()
}

/// The result tied to operand `number` (Python `constraint.tied_to` of an operand).
pub fn tied_result_of(cx: &Context, operation: OperationId, number: usize) -> Option<usize> {
    crate::x86::schedule::pressure::operand_tied_result(cx, operation, number)
}

/// The operand a result is tied to (Python `result.type.tied_to`).
pub fn tied_operand_of(cx: &Context, operation: OperationId, result: usize) -> Option<usize> {
    super::support::result_tied_operand(cx, operation, result)
}

pub fn iter_bits(units: &RegisterUnits) -> Vec<usize> {
    units.iter_units().collect()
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
pub fn is_rematerializable(cx: &Context, value: ValueId) -> bool {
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

pub fn assign_register(
    env: &mut Env,
    state: &mut RegAllocState,
    value: ValueId,
    register: Register,
) {
    let (cx, ctx) = (&mut *env.cx, &env.ctx);
    let units = register.units();
    assert!(!state.assigned_units.intersects(&units));

    let original = origin(ctx, value);
    for unit in iter_bits(&units) {
        assert!(!state.regunit2value.contains_key(&unit));
        state.regunit2value.insert(unit, original);
    }
    state.assigned_units.insert(&units);
    state.register.insert(original, register);
    state.current.insert(original, value);
    match cx.value(value).ty.clone() {
        Type::Class(mut class) => {
            // A value keeps one register for its whole life; a restored value is a new value and
            // gets its own.
            assert!(class.assigned.is_none() || class.assigned == Some(register));
            if original != value {
                keep_class(cx, &mut class, original, register);
            }
            class.assigned = Some(register);
            cx.set_value_type(value, Type::Class(class));
        }
        Type::Register(fixed) => assert_eq!(fixed.register, register),
        other => panic!("a value without a register class: {other}"),
    }
}

/// A restore or copy of a value narrowed to a smaller class (regalloc/class_constraints.py) stays
/// in that class where its register lies in it, so that moving it later keeps it there too.
fn keep_class(
    cx: &Context,
    value_type: &mut crate::mir::ClassConstraint,
    original: ValueId,
    register: Register,
) {
    if let Type::Class(original_type) = &cx.value(original).ty
        && original_type.class != value_type.class
        && original_type.class.contains(register)
        && subclass_of(original_type.class, value_type.class)
    {
        value_type.class = original_type.class;
    }
}

/// Where an operand of `register_class` reloads `original`: in the value's own class where that
/// is smaller, so that a later operand asking for the smaller class finds it there.
pub fn reload_class(
    cx: &Context,
    _ctx: &RegAllocContext,
    original: ValueId,
    register_class: RegisterClass,
) -> RegisterClass {
    match hooks::copy_register_class(cx, original) {
        Some(home) if home != register_class && subclass_of(home, register_class) => home,
        _ => register_class,
    }
}

/// Copy `value` from `register`, outside the class an operand asks for, into a register inside
/// it, in front of the operation. Narrowing keeps values in the classes their operands need; a
/// value restored into a fixed register, or one of a class two operands ask differently of,
/// arrives elsewhere. The copy lives for this operand only.
#[allow(clippy::too_many_arguments)]
pub fn copy_into_class(
    env: &mut Env,
    state: &mut RegAllocState,
    operation: OperationId,
    operands: &[OperandId],
    operand: OperandId,
    value: ValueId,
    register: Register,
    register_class: RegisterClass,
    pinned: &mut ValueSet,
    last_uses: &mut OrderedSet<OperandId>,
    dying: &mut Vec<(ValueId, Register)>,
) -> (ValueId, Register) {
    let target = take_register(
        env,
        state,
        register_class,
        operation,
        pinned,
        RegisterUnits::EMPTY,
        0,
        None,
    );
    let copy = copy_value(env, state, value, operation, Some(register_class));
    if last_uses.contains(&operand) {
        hand_over_last_use(
            env,
            state,
            operand,
            other_readers(env, operands, operand, value).next_back(),
            (value, register),
            last_uses,
            Some(dying),
        );
    }
    env.cx.set_operand(operand, Some(copy));
    read_copy_whole(env.cx, operation, operand, copy);
    assign_register(env, state, copy, target);
    pinned.insert(copy);
    last_uses.insert(operand);
    (copy, target)
}

/// Readers in operand order. An unvisited operand may still name the value
/// as it was before a reload or rename.
pub(super) fn other_readers<'a>(
    env: &'a Env,
    operands: &'a [OperandId],
    operand: OperandId,
    value: ValueId,
) -> impl DoubleEndedIterator<Item = OperandId> + 'a {
    let original = origin(&env.ctx, value);
    operands.iter().copied().filter(move |&other| {
        other != operand
            && env.cx.operand(other).value.is_some_and(|v| {
                env.cx.value(v).ty != Type::State && origin(&env.ctx, v) == original
            })
    })
}

/// In pass 1 every reader will be visited again. In pass 2 an earlier reader
/// is already placed, so defer freeing its register until all operands are placed.
pub(super) fn hand_over_last_use(
    env: &Env,
    state: &mut RegAllocState,
    operand: OperandId,
    last_other: Option<OperandId>,
    (value, register): (ValueId, Register),
    last_uses: &mut OrderedSet<OperandId>,
    dying: Option<&mut Vec<(ValueId, Register)>>,
) {
    let Some(other) = last_other else {
        free_register(&env.ctx, state, value, register);
        return;
    };
    if let Some(dying) = dying
        && env.cx.operand(other).number() < env.cx.operand(operand).number()
    {
        dying.push((value, register));
    } else {
        last_uses.insert(other);
    }
}

pub fn free_register(
    ctx: &RegAllocContext,
    state: &mut RegAllocState,
    value: ValueId,
    register: Register,
) {
    let units = register.units();
    assert!(state.assigned_units.contains(&units));

    let original = origin(ctx, value);
    for unit in iter_bits(&units) {
        assert_eq!(state.regunit2value.get(&unit), Some(&original));
        state.regunit2value.remove(&unit);
    }
    let kept = units.intersection(&state.held_units);
    state.assigned_units = state.assigned_units.without(&units).union(&kept);
    state.held_free.insert(&kept);
    let assigned = state.register.remove(&original);
    assert_eq!(
        assigned,
        Some(register),
        "{original:?} is not in {register:?}"
    );
    state.current.remove(&original);
}

/// Last uses of values that die here and the last local read of each value.
///
/// Of several operands of one operation reading the same value, the rightmost is marked, unless
/// one of them is tied to a result that is not early clobber: then that one is, so the result may
/// take the value's register over, as `x * x + c` does with its multiplicand. The operation reads
/// all its operands before writing the result, so the others still see the value
/// (`resolve_operands`).
pub fn compute_last_uses(
    cx: &Context,
    block: BlockId,
    live_outs: &[ValueId],
) -> (OrderedSet<OperandId>, HashMap<ValueId, OperationId>) {
    let mut last_local = HashMap::default();
    let mut seen: ValueSet = live_outs.iter().copied().collect();
    let mut last_uses = OrderedSet::new();
    for &operation in cx.block(block).operations().iter().rev() {
        let mut dying: Vec<(ValueId, OperandId)> = Vec::new();
        let mut repeated = false;
        for &operand in cx.operation(operation).operands().iter().rev() {
            let value = value_of_operand(cx, operand);
            last_local.entry(value).or_insert(operation);
            if dying.iter().any(|&(v, _)| v == value) {
                repeated = true;
            } else if !seen.contains(&value) {
                seen.insert(value);
                dying.push((value, operand));
            }
        }
        if repeated {
            prefer_tied_last_uses(cx, operation, &mut dying);
        }
        for (_, operand) in dying {
            last_uses.insert(operand);
        }
    }
    (last_uses, last_local)
}

/// Move each marker in `dying` to a tied operand reading the same value.
fn prefer_tied_last_uses(cx: &Context, operation: OperationId, dying: &mut [(ValueId, OperandId)]) {
    let Some(properties) = cx.operation(operation).properties::<OperationProperties>() else {
        return;
    };
    let operands = cx.operation(operation).operands();
    let results = cx.operation(operation).results();
    for (index, constraint) in properties.operand_constraints.iter().enumerate() {
        if !matches!(constraint, Some(Type::Class(_))) {
            continue;
        }
        let Some(tied_to) = tied_result_of(cx, operation, index) else {
            continue;
        };
        let operand = operands[index];
        let value = value_of_operand(cx, operand);
        let Some(entry) = dying.iter_mut().find(|(v, _)| *v == value) else {
            continue;
        };
        if entry.1 == operand {
            continue;
        }
        if matches!(&cx.value(results[tied_to]).ty, Type::Class(c) if !c.early_clobber) {
            entry.1 = operand;
        }
    }
}

pub fn desired_register(
    cx: &Context,
    ctx: &RegAllocContext,
    state: &RegAllocState,
    result: ValueId,
) -> Option<Register> {
    desire(cx, ctx, state, result).0
}

/// The register `result` would best be in, and how strongly its uses vote for it, in weighted
/// uses: infinite for a fixed result.
pub fn desire(
    cx: &Context,
    ctx: &RegAllocContext,
    state: &RegAllocState,
    result: ValueId,
) -> (Option<Register>, f64) {
    match &cx.value(result).ty {
        Type::Register(fixed) => (Some(fixed.register), f64::INFINITY),
        Type::Class(constraint) => {
            let ahead = state.next_uses.lookahead(result);
            let mut edge_votes: OrderedMap<Register, f64> = OrderedMap::new();
            let mut through_header = false;
            for &use_ in cx.value(result).uses() {
                let OperandOwner::Edge(edge) = cx.operand(use_).owner else {
                    continue;
                };
                let dest = cx.edge(edge).dest;
                let target = cx.block(dest).arguments()[cx.operand(use_).number()];
                let target_register = match ctx.entry_states.get(&dest) {
                    Some(boundary) => boundary.register.get(&target).copied(),
                    None => ctx.join_preferences.get(&target).copied(),
                };
                if let Some(target_register) = target_register
                    && constraint.class.contains(target_register)
                {
                    let weight = weight(ctx, cx.edge(edge).source);
                    let vote = edge_votes.get(&target_register).copied().unwrap_or(0.0) + weight;
                    edge_votes.insert(target_register, vote);
                    through_header |= ctx.entry_states.contains_key(&dest)
                        && cx.edge(edge).source == state.block
                        && is_back_edge(cx, ctx, edge);
                } else if !ctx.entry_states.contains_key(&dest)
                    && target_register.is_none()
                    && cx.block(dest).incoming().len() > 1
                    && matches!(cx.value(target).ty, Type::Class(_))
                    && let Some(flow) = ctx.flow.as_ref()
                {
                    // A join's home is not seeded until its first arm is allocated. Its known
                    // loop-header destination can guide the definitions before that, including a
                    // dying tied/commutable chain in the head. Otherwise the join learns the
                    // header home too late to keep that chain in the carried register.
                    let target_ahead = flow.cursor(dest).lookahead(target);
                    for hint in super::entry::allocated_header_preferences(cx, ctx, target) {
                        if constraint.class.contains(hint.register)
                            && !clobbered(&target_ahead.may_clobber, hint.register)
                        {
                            let vote = edge_votes.get(&hint.register).copied().unwrap_or(0.0)
                                + super::operation::edge_weight(cx, ctx, edge).min(hint.weight);
                            edge_votes.insert(hint.register, vote);
                            through_header |= cx.edge(edge).source == state.block;
                        }
                    }
                }
            }
            let mut hints: Vec<_> = ahead.hints.iter().collect();
            if through_header {
                // The uses past the block are the header argument's, through the back edge that
                // leaves this block: the header has weighed them when it chose its register, and
                // counted again here they outvote it for a definition that only flows there.
                // Where the edge leaves a later block, the uses up to it are the definition's
                // own.
                let to_end = state.next_uses.remaining();
                hints.retain(|hint| hint.distance < to_end);
            }
            // Votes and distances in the order the hints come.
            let mut votes: OrderedMap<Register, f64> = OrderedMap::new();
            for hint in &hints {
                if constraint.class.contains(hint.register) {
                    votes.insert(hint.register, hint.weight);
                }
            }
            let mut distances: HashMap<Register, i64> = HashMap::default();
            for hint in &hints {
                distances.insert(hint.register, hint.distance);
            }
            for (&register, &weight) in edge_votes.iter() {
                let vote = votes.get(&register).copied().unwrap_or(0.0) + weight;
                votes.insert(register, vote);
            }
            // The register with the most votes, then the nearest, then by name: the first of
            // equal keys.
            let mut register: Option<Register> = None;
            for (&candidate, &vote) in votes.iter() {
                let better = match register {
                    None => true,
                    Some(best) => {
                        let (best_vote, best_distance) = (
                            votes.get(&best).copied().unwrap(),
                            distances.get(&best).copied().unwrap_or(0),
                        );
                        let distance = distances.get(&candidate).copied().unwrap_or(0);
                        (-vote, distance, candidate.name())
                            < (-best_vote, best_distance, best.name())
                    }
                };
                if better {
                    register = Some(candidate);
                }
            }
            if let Some(&(preferred, strength)) = state.tied_preferences.get(&result)
                && strength >= register.and_then(|r| votes.get(&r).copied()).unwrap_or(0.0)
            {
                return (Some(preferred), strength);
            }
            if let Some(register) = register
                && constraint.class.contains(register)
            {
                return (Some(register), votes.get(&register).copied().unwrap());
            }
            (None, 0.0)
        }
        _ => (None, 0.0),
    }
}

/// Whether `edge` enters a loop header from inside its loop (Python `_is_back_edge`).
fn is_back_edge(cx: &Context, ctx: &RegAllocContext, edge: crate::ir::EdgeId) -> bool {
    let flow = ctx.flow.as_ref().expect("lookahead");
    let dest = cx.edge(edge).dest;
    let loop_id = flow.loops.node_to_loop[&dest];
    flow.loops.loops[loop_id.0].depth > 0
        && flow.loops.header(loop_id) == dest
        && ctx.loop_members[&loop_id].contains(&cx.edge(edge).source)
}

/// Pass known edge destinations backwards through dying tied operands.
///
/// Header registers become known after immutable lookahead was computed. Propagate those
/// preferences before choosing the inputs' definition registers, when a free compatible register
/// may still satisfy them. A dying operand and its tied result can share a register; a still-live
/// operand cannot. The dying operands the tied one commutes with inherit as well, since
/// `pin_fixed_and_tied` commutes the operation to overwrite whichever of them holds the wanted
/// register. A preference never displaces a live value, so the operand that cannot have the
/// register simply takes another.
pub fn inherit_tied_preferences(
    cx: &Context,
    ctx: &RegAllocContext,
    state: &mut RegAllocState,
    last_uses: &OrderedSet<OperandId>,
) {
    let block_weight = weight(ctx, state.block);
    for &operation in cx.block(state.block).operations().iter().rev() {
        let operands = cx.operation(operation).operands().to_vec();
        for (index, constraint) in constraints_of(cx, operation).iter().enumerate() {
            let Some(Type::Class(_)) = constraint else {
                continue;
            };
            let Some(tied_to) = tied_result_of(cx, operation, index) else {
                continue;
            };
            let mut candidates = vec![operands[index]];
            for commutation in hooks::can_commute(cx, operation) {
                if commutation.index0 == index {
                    candidates.push(operands[commutation.index1]);
                } else if commutation.index1 == index {
                    candidates.push(operands[commutation.index0]);
                }
            }
            let (mut register, mut strength): (Option<Register>, f64) = (None, 0.0);
            for operand in candidates {
                if !last_uses.contains(&operand) {
                    continue;
                }
                let value = value_of_operand(cx, operand);
                let Type::Class(value_type) = &cx.value(value).ty else {
                    continue;
                };
                if register.is_none() {
                    (register, strength) =
                        desire(cx, ctx, state, cx.operation(operation).results()[tied_to]);
                    if register.is_none() {
                        break;
                    }
                }
                if value_type.class.contains(register.unwrap()) {
                    state
                        .tied_preferences
                        .insert(value, (register.unwrap(), strength.min(block_weight)));
                }
            }
        }
    }
}

/// Whether a tied result can just take over its operand's register.
///
/// Only called for an operand at its last use, so nothing reads the register afterwards and the
/// two-address operation may overwrite it in place. The copy the caller would otherwise insert is
/// only worth making when it lands the result somewhere better: in a register the operand may not
/// stay in, or in the one a later fixed-register use wants and can still have. Commuting is tried
/// first, so a desired register the other operand holds is already spoken for by the time this
/// runs.
pub fn tie_coalesces(
    ctx: &RegAllocContext,
    state: &RegAllocState,
    tied_constraint: &crate::mir::ClassConstraint,
    tied_avoid_units: &RegisterUnits,
    current_register: Option<Register>,
    desired_register: Option<Register>,
    desired_weight: f64,
) -> bool {
    let Some(current_register) = current_register else {
        return false;
    };
    if clobbered(tied_avoid_units, current_register)
        && survivor_exists(tied_avoid_units, tied_constraint.class)
    {
        return false;
    }
    if !tied_constraint.class.contains(current_register) {
        return false;
    }
    let Some(desired_register) = desired_register else {
        return true;
    };
    if desired_register == current_register {
        return true;
    }
    // The copy runs every time the operation does: a use wanting the result elsewhere has to run
    // as often to pay for it.
    if desired_weight < weight(ctx, state.block) {
        return true;
    }
    // A desired register someone else holds is not on offer here -- the tied path never displaces
    // one -- so copying would only pick an arbitrary third register.
    !available(&state.assigned_units, desired_register)
}

/// Whether a rematerializable `original` is worth a register that the calls ahead leave, although
/// it could be recreated behind each: an address that the calls would have recreated often enough
/// to pay for saving and restoring that register, once per call of the function.
fn keeps_address(
    cx: &Context,
    ctx: &RegAllocContext,
    state: &RegAllocState,
    original: ValueId,
) -> bool {
    let Some(&saved) = ctx.address_recreations.get(&original) else {
        return false;
    };
    let entry = cx.region(cx.block(state.block).parent).blocks()[0];
    saved >= 2.0 * weight(ctx, entry)
}

/// A set of the values `prepare_address_recreations` follows, by their bits.
#[derive(Clone, PartialEq, Eq)]
struct Held(Vec<u64>);
impl Held {
    fn empty(count: usize) -> Self {
        Self(vec![0; count.div_ceil(64)])
    }
    fn everything(count: usize) -> Self {
        let mut held = Self::empty(count);
        for bit in 0..count {
            held.insert(bit);
        }
        held
    }
    fn insert(&mut self, bit: usize) {
        self.0[bit / 64] |= 1 << (bit % 64);
    }
    fn contains(&self, bit: usize) -> bool {
        self.0[bit / 64] & (1 << (bit % 64)) != 0
    }
    fn intersect(&mut self, other: &Self) {
        for (word, other) in self.0.iter_mut().zip(&other.0) {
            *word &= other;
        }
    }
    fn clear(&mut self) {
        self.0.iter_mut().for_each(|word| *word = 0);
    }
}

/// For each value with a long recreation that is read several times, how often it is recreated
/// when every call drops it: the weight of the reads that a call lies in front of on a path from
/// its definition or the read before (Python's `_prepare_address_recreations`). A forward walk
/// over the function finds them for all such values at once; a bit per value says whether a
/// register holds it.
pub fn prepare_address_recreations(
    cx: &Context,
    ctx: &mut RegAllocContext,
    function: &crate::mir::MIFunction,
) {
    let mut bits: HashMap<ValueId, usize> = HashMap::default();
    let mut values = Vec::new();
    for &block in function.blocks(cx) {
        for &operation in cx.block(block).operations() {
            for &result in cx.operation(operation).results() {
                if cx.value(result).uses().len() >= 3
                    && is_rematerializable(cx, result)
                    && crate::x86::regalloc::hooks::long_recreation(cx, result)
                {
                    bits.insert(result, values.len());
                    values.push(result);
                }
            }
        }
    }
    if values.is_empty() {
        return;
    }
    let count = values.len();
    let everything = Held::everything(count);
    let entry = function.entry(cx).expect("an entry block");
    let order = super::finish::cfg_rpo(cx, entry);
    let mut held_at_end: HashMap<BlockId, Held> = HashMap::default();
    let mut recreations = vec![0.0; count];
    let read =
        |value: Option<ValueId>, held: &mut Held, recreations: &mut Vec<f64>, weight: f64| {
            if let Some(&bit) = value.and_then(|v| bits.get(&v)) {
                if !held.contains(bit) {
                    recreations[bit] += weight;
                }
                held.insert(bit);
            }
        };
    let mut changed = true;
    while changed {
        // Loops start with the best case and lose what their calls drop.
        changed = false;
        recreations = vec![0.0; count];
        for &block in &order {
            let mut held = everything.clone();
            for &edge in cx.block(block).incoming() {
                if let Some(end) = held_at_end.get(&cx.edge(edge).source) {
                    held.intersect(end);
                }
            }
            let weight = weight(ctx, block);
            for &operation in cx.block(block).operations() {
                for &operand in cx.operation(operation).operands() {
                    read(
                        cx.operand(operand).value,
                        &mut held,
                        &mut recreations,
                        weight,
                    );
                }
                if crate::x86::extension_analysis::opcode_of(cx, operation).is_some_and(|o| {
                    o.info()
                        .has_trait(crate::x86::instructions::traits::IS_CALL)
                }) {
                    held.clear();
                }
                for &result in cx.operation(operation).results() {
                    if let Some(&bit) = bits.get(&result) {
                        held.insert(bit);
                    }
                }
            }
            for &edge in cx.block(block).outgoing() {
                for &operand in cx.edge(edge).operands() {
                    read(
                        cx.operand(operand).value,
                        &mut held,
                        &mut recreations,
                        weight,
                    );
                }
            }
            if held_at_end.get(&block) != Some(&held) {
                held_at_end.insert(block, held);
                changed = true;
            }
        }
    }
    ctx.address_recreations = values.into_iter().zip(recreations).collect();
}

pub fn avoid_units(
    cx: &Context,
    ctx: &RegAllocContext,
    state: &RegAllocState,
    value: ValueId,
) -> RegisterUnits {
    // Most constants are cheap to recreate. A repeated loop-entry recreation can cost more than a
    // store/reload pair around their definition, though.
    let original = origin(ctx, value);
    let rematerializable = is_rematerializable(cx, original);
    if rematerializable
        && (!ctx.loop_rematerialization.contains_key(&original)
            || rematerialization_cost(cx, ctx, state, original)
                <= 4.0 * weight(ctx, value_block(cx, original)))
        && !keeps_address(cx, ctx, state, original)
    {
        return RegisterUnits::EMPTY;
    }
    let ahead = state.next_uses.lookahead(original);
    // A phi can change the value's register, but choosing a surviving register at the definition
    // can avoid that edge copy. This is a preference only; actual preservation checks still use
    // this SSA lifetime's may_clobber.
    if rematerializable {
        ahead.may_clobber
    } else {
        ahead.affinity_clobbers
    }
}

/// How many ties `tied_chain_avoid_units` follows.
const TIED_CHAIN_DEPTH: usize = 4;

/// What the results `value` hands its register to must avoid (Python
/// `_tied_chain_avoid_units`).
///
/// A value whose last read in this block is a tied operand passes its register to that
/// operation's result, and that one perhaps on to the next: the chain shares one register only if
/// none of its values is clobbered there. bigfib's quotient from MULX is shifted, then the next
/// digits are added to it twice; the last sum lives past the next MULX, which reads RDX. RDX,
/// vacated by the MULX's factor, looked free to the quotient, the chain followed it into RDX, and
/// the sum had to leave it again: two copies a limb where llc makes one. The chain is followed for
/// a few ties within the block, each the value's last use.
pub fn tied_chain_avoid_units(
    cx: &Context,
    state: &RegAllocState,
    value: ValueId,
) -> RegisterUnits {
    let mut units = RegisterUnits::EMPTY;
    let mut current = value;
    let positions = state.next_uses.block_positions();
    for _ in 0..TIED_CHAIN_DEPTH {
        let mut last: Option<(OperationId, usize)> = None;
        for &use_ in cx.value(current).uses() {
            let operand = cx.operand(use_);
            let OperandOwner::Operation(owner) = operand.owner else {
                last = None;
                break;
            };
            if cx.operation(owner).block != Some(state.block) {
                last = None;
                break;
            }
            if last.is_none_or(|(last_owner, _)| positions[&owner] > positions[&last_owner]) {
                last = Some((owner, operand.number()));
            }
        }
        let Some((operation, number)) = last else {
            break;
        };
        if !matches!(
            operand_constraint_of(cx, operation, number),
            Some(Type::Class(_))
        ) {
            break;
        }
        let Some(tied_to) = tied_result_of(cx, operation, number) else {
            break;
        };
        if cx.value(current).uses().iter().any(|&use_| {
            let operand = cx.operand(use_);
            operand.owner == OperandOwner::Operation(operation) && operand.number() != number
        }) {
            break;
        }
        current = cx.operation(operation).results()[tied_to];
        if !matches!(cx.value(current).ty, Type::Class(_)) {
            break;
        }
        units.insert(&state.next_uses.lookahead(current).affinity_clobbers);
    }
    units
}

/// Keep cross-phi survival from evicting a loop invariant unnecessarily.
///
/// If no preferred survivor is free, use a free register safe for this SSA lifetime. A different
/// surviving register would still need a phi copy. Keep the existing definition policy outside
/// loops and where this value itself faces the clobber.
pub fn fallback_clobbers(
    ctx: &RegAllocContext,
    state: &RegAllocState,
    value: ValueId,
    register_class: RegisterClass,
    avoid_units: RegisterUnits,
) -> RegisterUnits {
    let Some(flow) = &ctx.flow else {
        return avoid_units;
    };
    if avoid_units.is_empty()
        || flow.loops.loops[flow.loops.node_to_loop[&state.block].0].depth == 0
    {
        return avoid_units;
    }
    let free = available_from_class(
        &state.assigned_units,
        register_class,
        &avoid_units,
        ctx.cheaper_registers.get(&register_class).copied(),
    );
    let Some(free) = free else { return avoid_units };
    if !clobbered(&avoid_units, free) {
        return avoid_units;
    }
    let actual = state.next_uses.lookahead(value).may_clobber;
    let fallback = available_from_class(
        &state.assigned_units,
        register_class,
        &actual,
        ctx.cheaper_registers.get(&register_class).copied(),
    );
    match fallback {
        Some(fallback) if !clobbered(&actual, fallback) => actual,
        _ => avoid_units,
    }
}

/// Of `clobbers`, those inside the loop being allocated.
///
/// A value defined in a loop may take a register that is only clobbered after the loop is left:
/// preserving it once at the exit costs less than the copy every iteration would make when its
/// loop-carried successor, or the operand it is tied to, sits in that register. The loop entry
/// counts survival the same way, so the two choices agree on the register.
pub fn loop_local_clobbers(
    ctx: &RegAllocContext,
    state: &RegAllocState,
    clobbers: RegisterUnits,
) -> RegisterUnits {
    let Some(flow) = &ctx.flow else {
        return clobbers;
    };
    let Some(&loop_id) = flow.loops.node_to_loop.get(&state.block) else {
        return clobbers;
    };
    intersection(&clobbers, &ctx.loop_clobbers[loop_id.0])
}

pub fn intersection(a: &RegisterUnits, b: &RegisterUnits) -> RegisterUnits {
    let mut result = *a;
    for (x, y) in result.0.iter_mut().zip(&b.0) {
        *x &= y;
    }
    result
}

/// The registers of the other arguments of blocks `result` feeds through an edge whose entry
/// state is known already: a loop header's, from its back edge. Also
/// those of a join whose entry state is not known yet, by the registers the loop header behind it
/// holds their values in (`allocated_header_preferences`).
pub fn argument_units(cx: &Context, ctx: &RegAllocContext, result: ValueId) -> RegisterUnits {
    let joins = ctx.flow.is_some();
    let mut units = RegisterUnits::EMPTY;
    for &use_ in cx.value(result).uses() {
        let OperandOwner::Edge(edge) = cx.operand(use_).owner else {
            continue;
        };
        let dest = cx.edge(edge).dest;
        let Some(boundary) = ctx.entry_states.get(&dest) else {
            if joins && cx.block(dest).incoming().len() > 1 {
                units.insert(&join_argument_units(
                    cx,
                    ctx,
                    dest,
                    cx.operand(use_).number(),
                ));
            }
            continue;
        };
        for (number, &argument) in cx.block(dest).arguments().iter().enumerate() {
            if number == cx.operand(use_).number() {
                continue;
            }
            if let Some(register) = boundary.register.get(&argument) {
                units.insert(&register.units());
            }
        }
    }
    units
}

/// The registers the loop header behind `join` holds the values of its arguments in, but for
/// argument `skip`: the preferred register of each (its own once chosen, otherwise the header's
/// heaviest) (Python `_join_argument_units`).
fn join_argument_units(
    cx: &Context,
    ctx: &RegAllocContext,
    join: BlockId,
    skip: usize,
) -> RegisterUnits {
    let mut units = RegisterUnits::EMPTY;
    for (number, &argument) in cx.block(join).arguments().iter().enumerate() {
        if number == skip || !matches!(cx.value(argument).ty, Type::Class(_)) {
            continue;
        }
        let mut register = ctx.join_preferences.get(&argument).copied();
        if register.is_none() {
            let hints = super::entry::allocated_header_preferences(cx, ctx, argument);
            let mut best: Option<&super::flow::Hint> = None;
            for hint in &hints {
                if best.is_none_or(|b| hint.weight > b.weight) {
                    best = Some(hint);
                }
            }
            register = best.map(|hint| hint.register);
        }
        if let Some(register) = register {
            units.insert(&register.units());
        }
    }
    units
}

/// A free register that is no other argument's, for a value that feeds a block argument but
/// cannot have that argument's register.
///
/// The edge copies the arguments' registers in parallel. Defined in the register of another
/// argument, the value has to leave it before that argument is written; when that argument's value
/// is still live in the register this one wants, the two form a cycle, and a swap of three moves
/// replaces two. A preference among free registers only: None leaves the choice to `take_register`.
pub fn free_beside_arguments(
    cx: &Context,
    ctx: &RegAllocContext,
    state: &RegAllocState,
    result: ValueId,
    register_class: RegisterClass,
    avoid_units: &RegisterUnits,
) -> Option<Register> {
    let units = argument_units(cx, ctx, result);
    if units.is_empty() {
        return None;
    }
    let both = avoid_units.union(&units);
    let register = available_from_class(
        &state.assigned_units,
        register_class,
        &both,
        ctx.cheaper_registers.get(&register_class).copied(),
    )?;
    if clobbered(&both, register) {
        None
    } else {
        Some(register)
    }
}

/// Whether some register of the class is outside `avoid_units`.
///
/// A result living across a call that clobbers every register of its class, as SysV does all XMM
/// registers, is spilled whichever it takes: copying it out of a clobbered register into another
/// gains nothing.
fn survivor_exists(avoid_units: &RegisterUnits, register_class: RegisterClass) -> bool {
    register_class
        .members()
        .any(|register| !clobbered(avoid_units, register))
}

/// The registers `operation` takes from a value living across it: those it clobbers and those it
/// reads or writes as fixed operands.
pub fn operation_clobbers(cx: &Context, operation: OperationId) -> RegisterUnits {
    // clobbered_register_units already includes fixed results.
    let mut clobbers = clobbered_register_units(cx, operation);
    for constraint in constraints_of(cx, operation) {
        if let Some(Type::Register(fixed)) = constraint {
            clobbers.insert(&fixed.register.units());
        }
    }
    clobbers
}

pub fn clobbered(clobbered_units: &RegisterUnits, register: Register) -> bool {
    clobbered_units.intersects(&register.units())
}

/// Keep placements out of these units, including occupied units given up during
/// the hold. Restore the previous masks on release so holds can nest.
pub fn hold(state: &mut RegAllocState, units: RegisterUnits) -> (RegisterUnits, RegisterUnits) {
    let previous = (state.held_units, state.held_free);
    let new = units.without(&state.held_units);
    let free = new.without(&state.assigned_units);
    state.assigned_units.insert(&free);
    state.held_units.insert(&new);
    state.held_free.insert(&free);
    previous
}

pub fn release(state: &mut RegAllocState, (units, free): (RegisterUnits, RegisterUnits)) {
    state.assigned_units = state
        .assigned_units
        .without(&state.held_free.without(&free));
    state.held_units = units;
    state.held_free = free;
}

pub fn available(assigned_units: &RegisterUnits, register: Register) -> bool {
    !assigned_units.intersects(&register.units())
}

/// Free register from `register_class`, preferring ones outside `avoid_units`; with `cheaper`, a
/// subclass and a count, those of the subclass first while more than the count of them are free,
/// and the others first once fewer are.
pub fn available_from_class(
    assigned_units: &RegisterUnits,
    register_class: RegisterClass,
    avoid_units: &RegisterUnits,
    cheaper: Option<(RegisterClass, usize)>,
) -> Option<Register> {
    let mut fallback: Option<Register> = None;
    let mut order: Vec<Register> = register_class.members().collect();
    if let Some((subclass, reserve)) = cheaper {
        let free = subclass
            .members()
            .filter(|&r| available(assigned_units, r))
            .count();
        if free <= reserve {
            order = register_class
                .members()
                .filter(|r| !subclass.contains(*r))
                .chain(subclass.members())
                .collect();
        }
    }
    for register in order {
        if !available(assigned_units, register) {
            continue;
        }
        if !clobbered(avoid_units, register) {
            return Some(register);
        }
        if fallback.is_none() {
            fallback = Some(register);
        }
    }
    fallback
}

/// The value naming `value`'s register right now.
///
/// Inside a block that may be a reload or rematerialization rather than the pre-regalloc value
/// itself. None means the value is in its stack slot or can be rematerialized from its definition.
pub fn current_value(
    ctx: &RegAllocContext,
    state: &RegAllocState,
    value: ValueId,
) -> Option<ValueId> {
    state.current.get(&origin(ctx, value)).copied()
}

/// A new value with `value`'s contents in front of `before`, for a register of `register_class`
/// (`make_copy`): a copy, or the definition executed again where that is no dearer than a move
/// (AS_CHEAP_AS_MOVE). Recomputing does not read the register the value is in, so that one need
/// not survive until here, and the zeroing `xor` a tied `setcc` result starts from turns into one
/// more `mov $0` rather than a `mov` from another register. A class of smaller registers takes a
/// copy of the part they hold: the definition would write all of the value.
pub fn duplicate_value(
    env: &mut Env,
    before: OperationId,
    value: ValueId,
    register_class: Option<RegisterClass>,
) -> ValueId {
    let original = origin(&env.ctx, value);
    if let Some(owner) = owner_of(env.cx, original)
        && env.cx.has_trait(owner, &Trait::AsCheapAsMove)
        && is_rematerializable(env.cx, original)
        && !narrower(env.cx, original, register_class)
    {
        return hooks::rematerialize(env.cx, before, original);
    }
    make_copy(env, before, value, register_class)
}

/// Whether the registers of `register_class` are smaller than those of `value`'s class, and hold
/// only a part of it.
pub fn narrower(cx: &Context, value: ValueId, register_class: Option<RegisterClass>) -> bool {
    match (register_class, &cx.value(value).ty) {
        (Some(class), Type::Class(constraint)) => {
            class_units(class) < class_units(constraint.class)
        }
        _ => false,
    }
}

/// How many register units a register of `register_class` has: a YMM register those of the XMM
/// register inside it and more.
fn class_units(register_class: RegisterClass) -> u32 {
    static UNITS: std::sync::OnceLock<Vec<u32>> = std::sync::OnceLock::new();
    let units = UNITS.get_or_init(|| {
        (0..crate::x86::registers::CLASS_COUNT)
            .map(|i| {
                RegisterClass(i as u16)
                    .members()
                    .map(|register| register.units().iter_units().count() as u32)
                    .max()
                    .unwrap_or(0)
            })
            .collect()
    });
    units[usize::from(register_class.0)]
}

/// Let `operand` of `operation`, which read a part of a value, read all of `copy` where that
/// holds just the part (a copy into a class of smaller registers, `make_copy`).
pub fn read_copy_whole(
    cx: &mut Context,
    operation: OperationId,
    operand: OperandId,
    copy: ValueId,
) {
    let number = cx.operand(operand).number();
    let Some(Type::Class(mut constraint)) =
        super::support::operand_constraints(cx, operation)[number].clone()
    else {
        return;
    };
    let Type::Class(copy_type) = &cx.value(copy).ty else {
        return;
    };
    if constraint.subregister.is_some()
        && class_units(copy_type.class) < class_units(constraint.class)
    {
        constraint.class = copy_type.class;
        constraint.subregister = None;
        super::support::set_operand_constraint(cx, operation, number, Type::Class(constraint));
    }
}

pub fn copy_value(
    env: &mut Env,
    state: &mut RegAllocState,
    value: ValueId,
    insert_before: OperationId,
    register_class: Option<RegisterClass>,
) -> ValueId {
    let copy = duplicate_value(env, insert_before, value, register_class);
    state.instructions_inserted = true;
    copy
}

/// The frame slot `value` spills to, created the first time it is asked for.
///
/// Handing out the address does not fill the slot; the store that does is placed by
/// `emit_deferred_spills`.
pub fn stack_object(env: &mut Env, value: ValueId) -> SlotId {
    if let Some(&slot) = env.ctx.spill_infos.get(&value) {
        return slot;
    }
    let leader = env.ctx.spill_leader.get(&value).copied().unwrap_or(value);
    let slot = match env.ctx.spill_infos.get(&leader) {
        Some(&slot) => slot,
        None => {
            // A slot as large as the largest of them (x86: a narrow value sharing it with a wider
            // one).
            let members: Vec<ValueId> = env
                .ctx
                .spill_groups
                .get(&leader)
                .cloned()
                .unwrap_or_else(|| vec![value]);
            // The first of the largest: only that slot is made, as the others would be orphans.
            let mut best: Option<(ValueId, u64)> = None;
            for member in members {
                let bytes = spill_slot_bytes(env.cx, &env.ctx.moves, member);
                if best.is_none_or(|(_, b)| bytes > b) {
                    best = Some((member, bytes));
                }
            }
            let (member, _) = best.expect("a member");
            let slot = make_spill_slot_for(env, member);
            env.ctx.spill_infos.insert(leader, slot);
            slot
        }
    };
    env.ctx.spill_infos.insert(value, slot);
    slot
}

/// Give up `original`'s register, noting that its slot has to be filled.
///
/// `before` records where the value left the live set, not where the store goes: no instruction is
/// emitted here. A value is defined once and never written again, so its bits are the same
/// everywhere between the definition and any eviction, and `emit_deferred_spills` places the store
/// once the whole function is allocated and every point that needs it is on record.
///
/// Only an eviction that finds the slot still empty is recorded. Each point retains the actual SSA
/// representative in a register there. If local preservation copies have moved it since, use the
/// first preservation point, whose representative was still valid before those copies. A slot
/// filled earlier still holds the right bits, and a rematerializable value needs no slot at all.
pub fn spill_value(
    env: &mut Env,
    state: &mut RegAllocState,
    original: ValueId,
    before: OperationId,
) {
    let value = *state.current.get(&original).expect("a current value");
    let register = *state.register.get(&original).expect("a register");
    let rematerializable = is_rematerializable(env.cx, original);
    if !rematerializable {
        if !state.in_memory.contains(&original) {
            let point = state.preservation_points.get(&original).cloned();
            stack_object(env, original);
            let block = block_of(env.cx, before);
            let operations = env.cx.block(block).operations();
            let index = operations
                .iter()
                .position(|&o| o == before)
                .expect("the operation");
            let point = point.unwrap_or_else(|| SpillPoint {
                block,
                after: if index > 0 {
                    Some(operations[index - 1])
                } else {
                    None
                },
                value,
            });
            env.ctx
                .spill_points
                .get_or_insert_with(original, Vec::new)
                .push(point);
        }
        state.in_memory.insert(original);
    }
    free_register(&env.ctx, state, value, register);
}

/// Restore `original` into `register` as a new value.
pub fn restore_value(
    env: &mut Env,
    state: &mut RegAllocState,
    original: ValueId,
    before: OperationId,
    register: Register,
) -> ValueId {
    let reloaded = if is_rematerializable(env.cx, original) {
        hooks::rematerialize(env.cx, before, original)
    } else {
        let slot = env.ctx.spill_infos[&original];
        let reloaded = reload(env, before, slot);
        env.ctx.local_reloads.insert(reloaded, slot);
        reloaded
    };
    stand_in(&mut env.ctx, reloaded, original);
    assign_register(env, state, reloaded, register);
    state.instructions_inserted = true;
    reloaded
}

/// The one value whose eviction frees `register`: the only value on any of its units. It may hold
/// the whole register, a part of it (a 128-bit value in the XMM register inside a YMM one) or more
/// (a 256-bit value when an XMM register is wanted).
pub fn register_occupant(state: &RegAllocState, register: Register) -> Option<ValueId> {
    let mut occupant: Option<ValueId> = None;
    for unit in iter_bits(&register.units()) {
        let Some(&value) = state.regunit2value.get(&unit) else {
            continue;
        };
        match occupant {
            None => occupant = Some(value),
            Some(existing) if existing != value => return None,
            _ => {}
        }
    }
    occupant
}

/// Values occupying any unit of `register`, including aliasing registers.
pub fn register_occupants(state: &RegAllocState, register: Register) -> ValueSet {
    iter_bits(&register.units())
        .into_iter()
        .filter_map(|unit| state.regunit2value.get(&unit).copied())
        .collect()
}

pub fn next_use_distance(next_uses: &FlowCursor, value: ValueId) -> i64 {
    next_uses.lookahead(value).distance()
}

/// A straight-line clobber will evict this register before its next use.
pub fn doomed(state: &RegAllocState, value: ValueId) -> bool {
    let ahead = state.next_uses.lookahead(value);
    clobbered(&ahead.local_before_use, state.register[&value])
}

pub fn weight(ctx: &RegAllocContext, block: BlockId) -> f64 {
    match &ctx.frequencies {
        None => 1.0,
        Some(frequencies) => frequencies.frequency(block).min(1_000_000.0),
    }
}

pub fn loop_reads(ctx: &RegAllocContext, id: LoopId, value: ValueId) -> bool {
    ctx.loop_read_positions
        .get(&value)
        .is_some_and(|sites| ctx.loop_members[&id].has_occurrence(sites))
}

/// Cache loop regions, their peak register demand per bank, and the cost of rebuilding an
/// invariant at entry.
///
/// A spilled invariant expected in a register at the loop header must be recreated on backedges
/// even if its next instruction use is conditional. That register obligation can cost more than
/// the nearest actual use. It only exists for a value the loop reads where it could use the
/// register as it is (`reads_in_place`); the others are rebuilt where they are needed.
pub fn prepare_loop_costs(
    cx: &Context,
    ctx: &mut RegAllocContext,
    pressure: Option<&HashMap<BlockId, Vec<i64>>>,
) {
    let flow = ctx.flow.clone().expect("lookahead");
    let root = flow.loops.root;
    ctx.loop_members = loop_regions(&flow.loops);
    // Each read position appears once per block, including reads on outgoing edges.
    // Union each block into its innermost loop as we visit it. Postorder
    // then propagates both summaries without a separate table per block.
    ctx.loop_clobbers = vec![RegisterUnits::EMPTY; flow.loops.loops.len()];
    ctx.calling_loops = vec![false; flow.loops.loops.len()];
    for (index, block) in ctx.loop_members[&root].iter().enumerate() {
        let mut clobbers = RegisterUnits::EMPTY;
        let mut calls = false;
        let mut record = |value| {
            let sites = ctx.loop_read_positions.entry(value).or_default();
            if sites.last() != Some(&index) {
                sites.push(index);
            }
        };
        for &operation in cx.block(block).operations() {
            clobbers.insert(&operation_clobbers(cx, operation));
            calls = calls
                || crate::x86::extension_analysis::opcode_of(cx, operation).is_some_and(|opcode| {
                    opcode
                        .info()
                        .has_trait(crate::x86::instructions::traits::IS_CALL)
                });
            for value in operand_values(cx, operation) {
                record(value);
            }
        }
        for &edge in cx.block(block).outgoing() {
            for &operand in cx.edge(edge).operands() {
                record(value_of_operand(cx, operand));
            }
        }
        let id = flow.loops.node_to_loop[&block].0;
        ctx.loop_clobbers[id].insert(&clobbers);
        ctx.calling_loops[id] |= calls;
    }

    for &loop_id in &ctx.loop_members.postorder {
        let members = &flow.loops.loops[loop_id.0].members;
        if let Some(parent) = flow.loops.loops[loop_id.0].parent {
            let clobbers = ctx.loop_clobbers[loop_id.0];
            ctx.loop_clobbers[parent.0].insert(&clobbers);
            ctx.calling_loops[parent.0] |= ctx.calling_loops[loop_id.0];
        }
        if loop_id != root
            && let Some(pressure) = pressure
        {
            let peaks = (0..ctx.pressure_banks.len())
                .map(|bank| {
                    members
                        .iter()
                        .map(|member| match member {
                            Member::Node(block) => pressure[block][bank],
                            Member::Loop(child) => ctx.loop_pressure[child][bank],
                        })
                        .max()
                        .unwrap()
                })
                .collect();
            ctx.loop_pressure.insert(loop_id, peaks);
        }
    }
    // All outer summaries are available to has_room. Record rematerializations
    // innermost first, the order assign_results uses.
    for &loop_id in &ctx.loop_members.postorder {
        if loop_id == root {
            continue;
        }
        let header = flow.loops.header(loop_id);
        let live_in: Vec<ValueId> = ctx.liveness[&header].live_in.iter().collect();
        for value in live_in {
            if !is_rematerializable(cx, value)
                || ctx.loop_members[&loop_id].contains(&value_block(cx, value))
            {
                continue;
            }
            if reads_in_place(cx, ctx, value, loop_id) {
                let w = weight(ctx, header);
                ctx.loop_rematerialization
                    .get_or_insert_with(value, OrderedMap::new)
                    .insert(loop_id, w);
            }
        }
    }
}

/// Whether `loop` reads `value` where it could use its register as it is.
///
/// A read in a fixed register, a tied one that the instruction overwrites, and an edge operand
/// feeding a block argument need a copy anyway, which recreating the constant in their place costs
/// no more instructions than. Those do not make keeping it in a register through the loop
/// worthwhile, but for a tied read of a value whose copy is cheaper (`copy_cheaper`) where the
/// loop's peak demand leaves its bank a register for it: the saving is in bytes, too little to
/// spill another value for.
pub fn reads_in_place(
    cx: &Context,
    ctx: &RegAllocContext,
    value: ValueId,
    loop_id: LoopId,
) -> bool {
    let cheaper = hooks::copy_cheaper(cx, value) && has_room(cx, ctx, value, loop_id);
    let members = &ctx.loop_members[&loop_id];
    for &use_ in cx.value(value).uses() {
        let OperandOwner::Operation(owner) = cx.operand(use_).owner else {
            continue;
        };
        if !members.contains(&block_of(cx, owner)) {
            continue;
        }
        let number = cx.operand(use_).number();
        if let Some(Type::Class(_)) = operand_constraint_of(cx, owner, number)
            && (tied_result_of(cx, owner, number).is_none() || cheaper)
        {
            return true;
        }
    }
    false
}

/// Whether the registers of `value`'s bank hold the peak demand of `loop`, which counts `value` if
/// it lives through the loop, but for the values that live through the outermost loop around it
/// unread: those give up a register for a store before it and a reload after, at most, such as the
/// callee-saved registers, pushed and popped once per call, and constants of later code.
fn has_room(cx: &Context, ctx: &RegAllocContext, value: ValueId, loop_id: LoopId) -> bool {
    let Some(peak) = ctx.loop_pressure.get(&loop_id) else {
        return false;
    };
    let flow = ctx.flow.as_ref().expect("lookahead");
    let outermost = ctx.outermost_loops[loop_id.0];
    let header = flow.loops.header(loop_id);
    let passing: Vec<ValueId> = ctx.liveness[&header]
        .live_in
        .iter()
        .filter(|live| !loop_reads(ctx, outermost, *live))
        .collect();
    ctx.pressure_banks
        .iter()
        .enumerate()
        .filter(|(_, bank)| bank.domain(Some(&cx.value(value).ty)) != 0)
        .all(|(index, bank)| {
            let crossing = passing
                .iter()
                .filter(|&&live| bank.domain(Some(&cx.value(live).ty)) != 0)
                .count() as i64;
            peak[index] - crossing <= bank.registers.len() as i64
        })
}

pub fn rematerialization_cost(
    cx: &Context,
    ctx: &RegAllocContext,
    state: &RegAllocState,
    value: ValueId,
) -> f64 {
    let mut cost = state.next_uses.lookahead(value).use_weight;
    if let Some(loops) = ctx.loop_rematerialization.get(&value) {
        for (loop_id, &weight) in loops.iter() {
            if Some(state.block) == cx.value_block(value)
                || ctx.loop_members[loop_id].contains(&state.block)
            {
                cost = cost.max(weight);
            }
        }
    }
    cost
}

/// The weighted store that spilling `value` adds: none for a value with a valid stack copy,
/// otherwise one at its definition or here, whichever is colder. Not for rematerializable values.
pub fn spill_store_cost(
    cx: &Context,
    ctx: &RegAllocContext,
    state: &RegAllocState,
    value: ValueId,
) -> f64 {
    if state.in_memory.contains(&value) {
        return 0.0;
    }
    weight(ctx, value_block(cx, value)).min(weight(ctx, state.block))
}

/// Additional work until the next restore, in weighted instruction units.
pub fn spill_restore_cost(
    cx: &Context,
    ctx: &RegAllocContext,
    state: &RegAllocState,
    value: ValueId,
) -> f64 {
    let ahead = state.next_uses.lookahead(value);
    if is_rematerializable(cx, value) {
        return rematerialization_cost(cx, ctx, state, value);
    }
    2.0 * (spill_store_cost(cx, ctx, state, value) + ahead.use_weight)
}

/// Free a register in `register_class` by spilling whoever holds it.
///
/// Prefer an inevitable eviction, then values defined outside the loop and unused in it. Rank the
/// remaining choices by their store plus their restores per instruction of next-use distance
/// (`two_part_cost`). An inevitable eviction is free to make early, although a preservation copy
/// may avoid it altogether. `loop_id` can describe an invariant's future loop while its definition
/// is being allocated in a preheader. `farther_than` narrows that to values used further away than
/// the one asking, for callers that would rather not evict at all than evict something needed
/// sooner than what they are placing.
#[allow(clippy::too_many_arguments)]
pub fn evict_register(
    env: &mut Env,
    state: &mut RegAllocState,
    register_class: RegisterClass,
    before: OperationId,
    keep: &ValueSet,
    avoid_units: &RegisterUnits,
    farther_than: i64,
    loop_id: Option<LoopId>,
) -> Option<Register> {
    let (cx, ctx) = (&*env.cx, &env.ctx);
    let mut victim: Option<ValueId> = None;
    let mut victim_register: Option<Register> = None;
    let mut victim_key: Option<(bool, bool, f64, i64)> = None;
    let mut loop_id = loop_id;
    if loop_id.is_none()
        && let Some(flow) = &ctx.flow
    {
        loop_id = Some(flow.loops.node_to_loop[&state.block]);
    }
    let forbidden = avoid_units.union(&state.held_units);
    for register in register_class.members() {
        if clobbered(&forbidden, register) {
            continue;
        }
        let Some(occupant) = register_occupant(state, register) else {
            continue;
        };
        if keep.contains(&occupant) {
            continue;
        }
        let distance = next_use_distance(&state.next_uses, occupant);
        let doomed_now = doomed(state, occupant);
        if !doomed_now && distance <= farther_than {
            continue;
        }
        let flow = ctx.flow.as_ref();
        let dormant = match (loop_id, flow) {
            (Some(l), Some(flow)) => {
                flow.loops.loops[l.0].depth > 0
                    && !loop_reads(ctx, l, occupant)
                    && !ctx.demoted_arguments.contains(&occupant)
                    && !ctx.loop_members[&l].contains(&value_block(cx, occupant))
            }
            _ => false,
        };
        let cost = if doomed_now {
            0.0
        } else {
            two_part_cost(cx, ctx, state, occupant, distance)
        };
        let key = (doomed_now, dormant, -cost, distance);
        let better = match victim_key {
            None => true,
            Some(best) => key_greater(key, best),
        };
        if better {
            victim = Some(occupant);
            victim_register = Some(register);
            victim_key = Some(key);
        }
    }
    let victim = victim?;
    spill_value(env, state, victim, before);
    victim_register
}

fn key_greater(a: (bool, bool, f64, i64), b: (bool, bool, f64, i64)) -> bool {
    (a.0, a.1)
        .cmp(&(b.0, b.1))
        .then(a.2.partial_cmp(&b.2).unwrap_or(std::cmp::Ordering::Equal))
        .then(a.3.cmp(&b.3))
        == std::cmp::Ordering::Greater
}

/// Eviction cost: the store in full, since it is paid once whatever comes next, and the restores
/// per instruction of distance to the next use, as LLVM divides a live range's spill weight by its
/// size: a nearer use wants the register back sooner, and another eviction follows.
///
/// A value with a valid stack copy thus costs only its restores' density, and a value without one
/// cannot become cheaper than its store by waiting long.
///
/// A constant's rematerialization, its loop weight included, is divided like a restore. A value
/// that only waits for the return, the caller's value in a callee-saved register, pays its store at
/// its definition, the entry, even where the evicting block is colder.
///
/// The distance divides without its loop exit penalties, the instructions alone: a use beyond a
/// loop exit is otherwise a million instructions off, and every value read next in the hot loop
/// after a cold block looks free to restore there.
pub fn two_part_cost(
    cx: &Context,
    ctx: &RegAllocContext,
    state: &RegAllocState,
    value: ValueId,
    distance: i64,
) -> f64 {
    let mut distance = distance;
    if distance < NO_NEXT_USE {
        distance = distance.rem_euclid(LOOP_EXIT_PENALTY);
    }
    if is_rematerializable(cx, value) {
        return rematerialization_cost(cx, ctx, state, value) / distance.max(1) as f64;
    }
    let ahead = state.next_uses.lookahead(value);
    let store = if !state.in_memory.contains(&value) && waits_for_return(cx, value) {
        weight(ctx, value_block(cx, value))
    } else {
        spill_store_cost(cx, ctx, state, value)
    };
    2.0 * (store + ahead.use_weight / distance.max(1) as f64)
}

/// Whether `value` is an argument of the entry block that nothing reads but the edges into the
/// exit: the caller's value in a callee-saved register, which the function keeps or restores for
/// its return.
///
/// Turning it out costs a store on the way in and a restore on every way out, a push and a pop
/// once frame layout is done, however far away the return is, also on the paths that return early
/// without needing the register.
pub fn waits_for_return(cx: &Context, value: ValueId) -> bool {
    let ValueProducer::Block(block) = cx.value(value).owner else {
        return false;
    };
    if !cx.block(block).incoming().is_empty() {
        return false;
    }
    cx.value(value)
        .uses()
        .iter()
        .all(|&u| match cx.operand(u).owner {
            OperandOwner::Edge(edge) => cx.block(cx.edge(edge).dest).outgoing().is_empty(),
            _ => false,
        })
}

/// A register from `register_class`, spilling someone out of one if needed.
///
/// `distance` is how far off the next use of whatever is being placed is, which decides who is
/// worth turning out for it.
#[allow(clippy::too_many_arguments)]
pub fn take_register(
    env: &mut Env,
    state: &mut RegAllocState,
    register_class: RegisterClass,
    before: OperationId,
    keep: &ValueSet,
    avoid_units: RegisterUnits,
    distance: i64,
    loop_id: Option<LoopId>,
) -> Register {
    let available_register = available_from_class(
        &state.assigned_units,
        register_class,
        &avoid_units,
        env.ctx.cheaper_registers.get(&register_class).copied(),
    );
    if let Some(register) = available_register
        && !clobbered(&avoid_units, register)
    {
        return register;
    }
    if !avoid_units.is_empty() {
        // Only registers clobbered later are free. Taking one can cost a spill around a call, or
        // a copy into a surviving phi register. Evicting a value that is needed later out of one
        // it may keep is the cheaper trade: it pays for itself once and leaves this value in a
        // register throughout.
        if let Some(register) = evict_register(
            env,
            state,
            register_class,
            before,
            keep,
            &avoid_units,
            distance,
            loop_id,
        ) {
            return register;
        }
    }
    if let Some(register) = available_register {
        return register;
    }
    let mut register = evict_register(
        env,
        state,
        register_class,
        before,
        keep,
        &avoid_units,
        -1,
        None,
    );
    if register.is_none() && !avoid_units.is_empty() {
        // Better to spill around the call than to fail.
        register = evict_register(
            env,
            state,
            register_class,
            before,
            keep,
            &RegisterUnits::EMPTY,
            -1,
            None,
        );
    }
    register.unwrap_or_else(|| no_register(env, register_class, before))
}

/// Python's NoRegisterError is rejected input only for inline assembly.
/// Here the x86 allocator has both the operation and the function at the failure site.
#[cold]
fn no_register(env: &Env, register_class: RegisterClass, before: OperationId) -> ! {
    use crate::x86::extension_analysis::{opcode_of, property};
    use crate::x86::instructions::{INLINEASM, INLINEASM_BR};
    use crate::x86::operands::PropValue;

    if matches!(opcode_of(env.cx, before), Some(INLINEASM | INLINEASM_BR)) {
        let Some(PropValue::Template(template)) = property(env.cx, before, "template") else {
            panic!("inline assembly without a template")
        };
        crate::raise::raise(crate::raise::Raised::RefusedInput(format!(
            "@{}: inline assembly requires more registers than available: {}",
            env.function.name.escaped(),
            crate::bytes::python_repr(template, false),
        )));
    }
    panic!(
        "No register in x.{} can be freed",
        register_class.name().to_lowercase()
    )
}
