//! Transfer between the source exit and destination entry once both have been allocated.
//! Python `regalloc/reconcile.py`.

use super::context::{
    AllocState, Env, RegAllocContext, SpillPoint, SuccessorReads, Transfer, block_arguments,
    clobbered, edge_operand_values, is_rematerializable, origin, terminator_registers, tracked,
};
use super::ordered::OrderedMap;
use super::state::{duplicate_value, make_spill_slot_for, reload, stack_object};
use crate::hash::{HashMap, HashSet};
use crate::ir::{BlockId, EdgeId, OperationId, ValueId};
use crate::mir::state::is_arbitrary;
use crate::mir::{Context, Type};
use crate::x86::access::{block_of, owner_of, value_of_operand};
use crate::x86::extension_analysis::opcode_of;
use crate::x86::instructions::{Constraint, OperandSpec};
use crate::x86::regalloc::evex::wider_result;
use crate::x86::regalloc::hooks::{self, SlotId};
use crate::x86::registers::{Register, RegisterClass, RegisterUnits};

/// `swap` of the function's move hooks: two narrow values swap narrow.
fn swap_values(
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

#[cold]
pub(super) fn refuse_edge(env: &Env, message: String) -> ! {
    crate::raise::raise(crate::raise::Raised::RefusedInput(format!(
        "@{}: {message}",
        env.function.name.escaped()
    )))
}

const SPLIT_EDGE: &str = r#"the edge needs a block of its own, split before allocation (doc/regalloc.md, "Edge reconciliation")"#;

/// A deferred spill is visible to every successor. An edge transfer must
/// preserve what every other successor reads, including coalesced phi slots.
pub(super) fn check_shared_branch_store(
    env: &Env,
    block: BlockId,
    stored: ValueId,
    slot_value: ValueId,
    edge: Option<EdgeId>,
) {
    let (cx, ctx) = (&*env.cx, &env.ctx);
    let leader = |v| ctx.spill_leader.get(&v).copied().unwrap_or(v);
    let slot = leader(slot_value);
    let stored = origin(ctx, stored);
    for &out in cx.block(block).outgoing() {
        if Some(out) == edge {
            continue;
        }
        let dest = cx.edge(out).dest;
        let Some(state) = ctx.entry_states.get(&dest) else {
            continue;
        };
        let mut expected = None;
        for value in state.in_memory.iter() {
            if leader(value) != slot {
                continue;
            }
            let transfers = expected.get_or_insert_with(|| {
                edge_transfers(cx, ctx, out)
                    .into_iter()
                    .map(|t| (t.target, t.source))
                    .collect::<HashMap<_, _>>()
            });
            let wanted = origin(ctx, transfers.get(&value).copied().unwrap_or(value));
            if wanted != stored {
                let names = crate::mir_print::value_names(cx, env.function);
                let name = |v| {
                    cx.value_name(v)
                        .map(|(name, _)| name.escaped().to_string())
                        .or_else(|| names.get(&v).map(|s| s.trim_start_matches('%').to_string()))
                        .unwrap_or_else(|| format!("{v:?}"))
                };
                refuse_edge(
                    env,
                    format!(
                        "{}: storing {} into the slot of {} in front of the shared branch overwrites {}, which {} reads from it; {SPLIT_EDGE}",
                        cx.block(block).label.escaped(),
                        name(stored),
                        name(slot),
                        name(wanted),
                        cx.block(dest).label.escaped()
                    ),
                );
            }
        }
    }
}

/// Store `value`'s register into `target`'s slot, creating it if needed.
///
/// Unlike an eviction this store cannot move: it belongs to one edge, and the loads that read it
/// may sit on that same edge.
fn emit_store(
    env: &mut Env,
    at: OperationId,
    value: ValueId,
    target: ValueId,
    shared_edge: Option<EdgeId>,
    original: ValueId,
) {
    if let Some(edge) = shared_edge {
        check_shared_branch_store(env, env.cx.edge(edge).source, original, target, Some(edge));
    }
    let slot = stack_object(env, target);
    hooks::spill(env.cx, env.function, at, value, slot);
}

/// Restore `source` into `register` from its slot or defining recipe.
pub(super) fn emit_restore(
    env: &mut Env,
    at: OperationId,
    source: ValueId,
    register: Register,
) -> ValueId {
    let reloaded = if is_rematerializable(env.cx, source) {
        hooks::rematerialize(env.cx, at, source)
    } else {
        let slot = env.ctx.spill_infos[&source];
        reload(env, at, slot)
    };
    set_register(env, reloaded, register);
    reloaded
}

/// Give a value the edge code made the register it is in.
///
/// A value recreated for an edge starts in the class of the one it stands for, which that one's
/// readers may have narrowed: x86's store of a high byte takes no address in R8 to R15. They do
/// not read the new value, whose register is the block argument's, so it may be in any register
/// its instruction writes, in another encoding too (`wider_result()`).
fn set_register(env: &mut Env, value: ValueId, register: Register) {
    let Type::Class(mut class) = env.cx.value(value).ty.clone() else {
        panic!("a register class value")
    };
    if !class.class.contains(register) {
        class.class = wider_result(env.cx, value, &env.ctx.evex_forms)
            .unwrap_or_else(|| written_class(env.cx, value));
    }
    assert!(class.class.contains(register));
    class.assigned = Some(register);
    env.cx.set_value_type(value, Type::Class(class));
}

/// The register class the opcode defining `value` declares for it.
fn written_class(cx: &Context, value: ValueId) -> RegisterClass {
    let operation = owner_of(cx, value).expect("a value the edge code made");
    let opcode = opcode_of(cx, operation).expect("a machine instruction");
    let number = cx.value(value).number();
    opcode
        .info()
        .operands()
        .iter()
        .find_map(|spec| match *spec {
            OperandSpec::WriteRegister {
                result,
                constraint: Constraint::Class(class),
                ..
            } if usize::from(result) == number => Some(class),
            _ => None,
        })
        .unwrap_or_else(|| panic!("{} declares no register for result {number}", opcode.name()))
}

/// Copy `value` into `register` as a new value.
fn emit_move(env: &mut Env, at: OperationId, value: ValueId, register: Register) -> ValueId {
    let copy = duplicate_value(env, at, value, None);
    set_register(env, copy, register);
    copy
}

struct Reconciler<'a, 'b> {
    env: &'a mut Env<'b>,
    source: &'a AllocState,
    at: OperationId,
    stores: Vec<Transfer>,
    memory_moves: Vec<Transfer>,
    loads: Vec<(Transfer, Register)>,
    moves: OrderedMap<Register, Transfer>,
    /// Values that are already in the register the target wants them in. Nothing has to be
    /// emitted for them, but their registers are in use all the same.
    in_place: OrderedMap<Register, Transfer>,
    reserved_units: RegisterUnits,
    /// Copies made to break a cycle, and the registers they are in.
    copied: OrderedMap<ValueId, Register>,
    /// Registers moves have filled already, which no scratch use may touch.
    arrived_units: RegisterUnits,
    written_slots: HashSet<SlotId>,
    saved_slots: HashMap<SlotId, SlotId>,
    parked: HashMap<ValueId, SlotId>,
}

impl Reconciler<'_, '_> {
    fn holder(&self, value: ValueId) -> Option<Register> {
        self.copied
            .get(&value)
            .copied()
            .or_else(|| self.source.register.get(&value).copied())
    }

    /// Whether the move into `start` waits on a chain of moves that comes back to the register it
    /// reads: each move waits on the one that reads its target.
    fn on_cycle(&self, start: Register) -> bool {
        let source = self.holder(self.moves[&start].source);
        let mut register = start;
        for _ in 0..self.moves.len() {
            let reader = self
                .moves
                .iter()
                .filter(|(_, t)| self.holder(t.source) == Some(register))
                .last();
            let Some((&target, _)) = reader else {
                return false;
            };
            if Some(target) == source {
                return true;
            }
            register = target;
        }
        false
    }

    /// Satisfy the destination's stack copy independently of its register.
    ///
    /// A join can inherit both copies from one predecessor even when another has only the
    /// register. Subsequent eviction may rely on the stack copy, so matching registers alone is
    /// not sufficient to reconcile that edge.
    fn transfer_memory(&mut self, transfer: &Transfer, source_register: Option<Register>) {
        let ctx = &self.env.ctx;
        let leader = |v: ValueId| ctx.spill_leader.get(&v).copied().unwrap_or(v);
        if self.source.in_memory.contains(&transfer.source)
            && leader(transfer.source) == leader(transfer.target)
        {
            // Record the target alias for later reloads without allocating slots for unrelated
            // transfers while merely inspecting them.
            stack_object(self.env, transfer.target);
            return;
        }
        if transfer.source == transfer.target
            && (self.source.in_memory.contains(&transfer.source)
                || self.env.ctx.displaced.contains(&transfer.source)
                || is_rematerializable(self.env.cx, transfer.source))
        {
            // The same slot is already filled -- by this point, or from the definition for a value
            // some boundary displaced -- or the successor can recreate the same SSA value
            // whenever it needs it.
            if self.env.ctx.displaced.contains(&transfer.source)
                && source_register.is_some()
                && !self.source.in_memory.contains(&transfer.source)
                && !is_rematerializable(self.env.cx, transfer.source)
            {
                // The edge first needs a valid stack copy here, whether or not it keeps the
                // register: deferred placement may store it ahead of whatever register moves this
                // edge still emits.
                self.record_displaced_edge(transfer.source);
            }
            return;
        }
        if source_register.is_some()
            && !self.env.ctx.filled_on_entry.contains(&transfer.source)
            && !is_rematerializable(self.env.cx, transfer.source)
            && {
                let ctx = &self.env.ctx;
                let leader = |v: ValueId| ctx.spill_leader.get(&v).copied().unwrap_or(v);
                leader(transfer.source) == leader(transfer.target)
            }
        {
            // The value's own slot, which it may share with the argument it is passed to, and
            // which another path may fill: an eviction there, whose store deferred placement
            // has yet to put. A store that dominates this edge serves it as well, since nothing
            // else is stored into the slot while the value lives. So the edge is one more place
            // the slot is needed by, as for a value a boundary displaced, rather than the place
            // of a store of its own.
            stack_object(self.env, transfer.target);
            stack_object(self.env, transfer.source);
            self.env.ctx.displaced.insert(transfer.source);
            self.record_displaced_edge(transfer.source);
            return;
        }
        if source_register.is_some() {
            self.stores.push(transfer.clone());
        } else {
            self.memory_moves.push(transfer.clone());
        }
    }

    /// Record this edge as a place the slot of `value` is needed by: deferred placement may
    /// store it ahead of whatever register moves the edge still emits.
    fn record_displaced_edge(&mut self, value: ValueId) {
        let block = block_of(self.env.cx, self.at);
        let operations = self.env.cx.block(block).operations();
        let index = operations
            .iter()
            .position(|&o| o == self.at)
            .expect("the terminator");
        let after = if index > 0 {
            Some(operations[index - 1])
        } else {
            None
        };
        let point = SpillPoint {
            block,
            after,
            value: self.source.representative(value),
        };
        self.env
            .ctx
            .displaced_edges
            .get_or_insert_with(value, Vec::new)
            .push(point);
    }

    fn read_slot(&self, value: ValueId) -> Option<SlotId> {
        if is_rematerializable(self.env.cx, value) {
            return None;
        }
        let slot = self
            .parked
            .get(&value)
            .copied()
            .unwrap_or_else(|| self.env.ctx.spill_infos[&value]);
        Some(self.saved_slots.get(&slot).copied().unwrap_or(slot))
    }

    fn restore(&mut self, value: ValueId, register: Register) -> ValueId {
        match self.read_slot(value) {
            None => emit_restore(self.env, self.at, value, register),
            Some(slot) => {
                let loaded = reload(self.env, self.at, slot);
                set_register(self.env, loaded, register);
                loaded
            }
        }
    }

    fn finish_load(&mut self, transfer: &Transfer, register: Register) {
        let loaded = self.restore(transfer.source, register);
        if let Some(operand) = transfer.operand {
            self.env.cx.set_operand(operand, Some(loaded));
        }
    }

    /// Preserve a register source without overwriting another edge value.
    fn park(&mut self, value: ValueId) {
        if self.parked.contains_key(&value) || is_rematerializable(self.env.cx, value) {
            return;
        }
        if self.in_own_slot(value) {
            self.parked.insert(value, self.env.ctx.spill_infos[&value]);
            return;
        }
        // A private slot also avoids corrupting an already completed stack destination when a
        // later register cycle needs to park a source.
        let slot = make_spill_slot_for(self.env, value);
        hooks::spill(
            self.env.cx,
            self.env.function,
            self.at,
            self.source.representative(value),
            slot,
        );
        self.parked.insert(value, slot);
    }

    /// Registers that may not be overwritten right now.
    ///
    /// What another successor still needs, what is already sitting where the target wants it, and
    /// what a pending move has yet to read.
    fn blocked_registers(&self) -> RegisterUnits {
        let mut blocked = self.reserved_units.union(&self.arrived_units);
        for transfer in &self.stores {
            let register = self
                .holder(transfer.source)
                .expect("a stored value is in a register");
            blocked.insert(&register.units());
        }
        for (register, _) in self.in_place.iter() {
            blocked.insert(&register.units());
        }
        for transfer in self.moves.values() {
            if let Some(register) = self.holder(transfer.source) {
                blocked.insert(&register.units());
            }
        }
        blocked
    }

    /// Swap the value bound for `target_register` with the one in it, which another pending move
    /// reads, if the target can swap the two.
    fn swap_into(&mut self, target_register: Register) -> bool {
        let transfer = self
            .moves
            .get(&target_register)
            .cloned()
            .expect("a pending move");
        let source_register = self.holder(transfer.source);
        let occupant = self
            .moves
            .iter()
            .find(|(_, other)| self.holder(other.source) == Some(target_register))
            .map(|(register, other)| (*register, other.clone()));
        let (Some(source_register), Some(occupant)) = (source_register, occupant) else {
            return false;
        };
        let swapped = swap_values(
            self.env,
            self.at,
            self.source.representative(transfer.source),
            self.source.representative(occupant.1.source),
        );
        let Some((arrived, displaced)) = swapped else {
            return false;
        };
        set_register(self.env, arrived, target_register);
        set_register(self.env, displaced, source_register);
        self.moves.remove(&target_register);
        self.arrived_units.insert(&target_register.units());
        if let Some(operand) = transfer.operand {
            self.env.cx.set_operand(operand, Some(arrived));
        }
        let (other_register, other) = occupant;
        if other_register == source_register {
            // A cycle of two: the occupant has arrived as well.
            self.moves.remove(&other_register);
            self.arrived_units.insert(&other_register.units());
            if let Some(operand) = other.operand {
                self.env.cx.set_operand(operand, Some(displaced));
            }
            return true;
        }
        // The occupant now waits in the register this one left.
        self.copied.insert(displaced, source_register);
        self.moves.insert(
            other_register,
            Transfer {
                source: displaced,
                target: other.target,
                operand: other.operand,
            },
        );
        true
    }

    /// A register to take one value of a cycle out of the way: one that no pending register move
    /// writes either. Final loads run after the permutation, so their destinations can be borrowed
    /// until then.
    fn cycle_register(&self, transfer: &Transfer) -> Option<Register> {
        // A fixed target, such as a returned value, can wait in any register a copy of its source
        // may use, where parking it would store it: a value already in its slot, or one recreated,
        // costs one restore after the moves, a register two copies.
        if !matches!(self.env.cx.value(transfer.target).ty, Type::Class(_))
            && (is_rematerializable(self.env.cx, transfer.source)
                || self.in_own_slot(transfer.source))
        {
            return None;
        }
        let mut busy = self.blocked_registers().union(&self.arrived_units);
        for (register, _) in self.moves.iter() {
            busy.insert(&register.units());
        }
        let busy = self.env.ctx.unallocatable_units.union(&busy);
        self.scratch_class(transfer)
            .members()
            .find(|&register| !clobbered(&busy, register))
    }

    /// Whether the slot of `value` holds it and no store of this edge overwrites it.
    fn in_own_slot(&self, value: ValueId) -> bool {
        self.source.in_memory.contains(&value)
            && !self
                .written_slots
                .contains(&self.env.ctx.spill_infos[&value])
    }

    /// Free a register source, then restore its transfer after the moves.
    fn via_memory(&mut self, target_register: Register) {
        let transfer = match self.moves.remove(&target_register) {
            Some(t) => t,
            None => self
                .in_place
                .remove(&target_register)
                .expect("a pending transfer"),
        };
        self.park(transfer.source);
        self.loads.push((transfer, target_register));
    }

    fn scratch_class(&self, transfer: &Transfer) -> RegisterClass {
        // A fixed argument can pass through any register a copy may use.
        match &self.env.cx.value(transfer.source).ty {
            Type::Class(class) => class.class,
            _ => {
                hooks::copy_register_class(self.env.cx, transfer.source).expect("a copyable class")
            }
        }
    }

    fn can_load_early(&self, transfer: &Transfer, register: Register) -> bool {
        // Do not occupy the last scratch register in a bank while stack copies or other endangered
        // loads may still need it. Ordinary sources can be parked, but an early arrival must
        // remain at its final register.
        let mut busy = self
            .env
            .ctx
            .unallocatable_units
            .union(&self.reserved_units)
            .union(&self.arrived_units);
        busy.insert(&register.units());
        let mut remaining: Vec<&Transfer> = self.memory_moves.iter().collect();
        for (t, _) in &self.loads {
            if !(std::ptr::eq(t, transfer)
                || t.source == transfer.source && t.target == transfer.target)
                && self
                    .read_slot(t.source)
                    .is_some_and(|s| self.written_slots.contains(&s))
            {
                remaining.push(t);
            }
        }
        remaining.iter().all(|t| {
            self.scratch_class(t)
                .members()
                .any(|r| !clobbered(&busy, r))
        })
    }

    /// A register free to clobber, for a value that has to pass through one.
    fn scratch_register(&mut self, transfer: &Transfer) -> Register {
        let register_class = self.scratch_class(transfer);
        loop {
            let blocked = self.blocked_registers();
            for register in register_class.members() {
                if clobbered(&self.env.ctx.unallocatable_units, register) {
                    continue;
                }
                if !clobbered(&blocked, register) {
                    return register;
                }
            }
            // Save a source in this bank. Stores are still pending here, so they too can keep a
            // register busy and may need a memory source.
            let mut usable_units = RegisterUnits::EMPTY;
            let excluded = self.env.ctx.unallocatable_units.union(&self.reserved_units);
            for register in register_class.members() {
                if !clobbered(&excluded, register) {
                    usable_units.insert(&register.units());
                }
            }
            let victim = self
                .moves
                .iter()
                .chain(self.in_place.iter())
                .find(|(_, candidate)| {
                    self.holder(candidate.source)
                        .is_some_and(|occupied| clobbered(&usable_units, occupied))
                })
                .map(|(register, _)| *register);
            if let Some(victim) = victim {
                self.via_memory(victim);
                continue;
            }
            let store_index = self.stores.iter().position(|candidate| {
                self.holder(candidate.source)
                    .is_some_and(|occupied| clobbered(&usable_units, occupied))
            });
            let store_index = store_index.expect("no register to move memory through");
            let candidate = self.stores.remove(store_index);
            self.park(candidate.source);
            self.memory_moves.push(candidate);
        }
    }
}

/// Emit the moves that turn `source` into `target` along one edge.
///
/// Everything goes in front of `at`, the source block's terminator. Split critical edges guarantee
/// that is a legal home: a block with several predecessors only has predecessors with a single
/// successor, so code at the end of one of them belongs to this edge alone. `reserved` names
/// registers still read by the terminator or needed by another successor. Their aliases may not be
/// borrowed either (e.g. RAX while a tail call needs AL).
///
/// Registers and slots both participate in a parallel copy. Order stack writes after all pending
/// reads of their old contents, including final register loads. Break a slot dependency cycle with
/// an edge-local temporary, or an early load when its destination register is free. Stack copies
/// finish before the register permutation; final loads use the preserved sources. Scratch-register
/// evictions use private slots whenever the value's ordinary slot may be overwritten by this edge,
/// never a coalesced destination slot.
fn reconcile_edge(
    env: &mut Env,
    source: &AllocState,
    target: &AllocState,
    transfers: Vec<Transfer>,
    at: OperationId,
    reserved: &[Register],
    shared_edge: Option<EdgeId>,
) {
    let mut reserved_units = RegisterUnits::EMPTY;
    for register in reserved {
        reserved_units.insert(&register.units());
    }
    let mut r = Reconciler {
        env,
        source,
        at,
        stores: Vec::new(),
        memory_moves: Vec::new(),
        loads: Vec::new(),
        moves: OrderedMap::new(),
        in_place: OrderedMap::new(),
        reserved_units,
        copied: OrderedMap::new(),
        arrived_units: RegisterUnits::EMPTY,
        written_slots: HashSet::default(),
        saved_slots: HashMap::default(),
        parked: HashMap::default(),
    };

    for transfer in &transfers {
        let source_register = source.register.get(&transfer.source).copied();
        let target_register = target.register.get(&transfer.target).copied();
        if owner_of(r.env.cx, transfer.source) == Some(at) {
            // Defined by the terminator itself, after all edge moves execute. The registers must
            // already agree; nothing emitted in front of the terminator can fix a mismatch.
            assert!(source_register == target_register && target_register.is_some());
            if let Some(operand) = transfer.operand {
                r.env
                    .cx
                    .set_operand(operand, Some(source.representative(transfer.source)));
            }
            continue;
        }
        if target_register.is_none() || target.in_memory.contains(&transfer.target) {
            r.transfer_memory(transfer, source_register);
        }
        let Some(target_register) = target_register else {
            continue;
        };
        if source_register == Some(target_register) {
            // Matching registers still need the actual incoming SSA definition.
            if let Some(operand) = transfer.operand {
                r.env
                    .cx
                    .set_operand(operand, Some(source.representative(transfer.source)));
            }
            r.in_place.insert(target_register, transfer.clone());
            continue;
        }
        if clobbered(&r.reserved_units, target_register) {
            let block = block_of(r.env.cx, at);
            refuse_edge(
                r.env,
                format!(
                    "{}: ${} is reserved at the terminator (read by it or by another successor); {SPLIT_EDGE}",
                    r.env.cx.block(block).label.escaped(),
                    target_register.name()
                ),
            );
        }
        match source_register {
            None => r.loads.push((transfer.clone(), target_register)),
            Some(_) => {
                assert!(
                    !r.moves.contains_key(&target_register),
                    "two values into one register"
                );
                r.moves.insert(target_register, transfer.clone());
            }
        }
    }

    // A recipe on a cycle of register moves would go through a scratch register. Recreated after
    // the moves instead, it breaks the cycle for the same one instruction a copy costs.
    // With `edge_recipes` every short recipe is recreated where the edge needs it, so that the
    // definition the copy read need not stay live up to the edge. They go in front of the other
    // loads, right behind the moves: edges whose only difference is such a recipe then end in the
    // same code and share its tail.
    let recipes: Vec<_> = r
        .moves
        .iter()
        .filter(|(_, t)| {
            is_rematerializable(r.env.cx, t.source) && !hooks::long_recreation(r.env.cx, t.source)
        })
        .map(|(&register, _)| register)
        .collect();
    let mut recreated = Vec::new();
    for register in recipes {
        if r.env.ctx.edge_recipes || r.on_cycle(register) {
            let transfer = r.moves.remove(&register).expect("a pending move");
            recreated.push((transfer, register));
        }
    }
    r.loads.splice(0..0, recreated);

    // These are physical storage identities, not phi/value identities: distinct values can share
    // a slot, and loop arguments overwrite their old instance.
    let written: Vec<ValueId> = r
        .stores
        .iter()
        .chain(r.memory_moves.iter())
        .map(|t| t.target)
        .collect();
    for target in written {
        let slot = stack_object(r.env, target);
        r.written_slots.insert(slot);
    }

    while !r.stores.is_empty() || !r.memory_moves.is_empty() {
        let mut reads: HashSet<SlotId> = HashSet::default();
        let readers: Vec<ValueId> = r
            .memory_moves
            .iter()
            .map(|t| t.source)
            .chain(r.loads.iter().map(|(t, _)| t.source))
            .collect();
        for value in readers {
            if let Some(slot) = r.read_slot(value) {
                reads.insert(slot);
            }
        }
        let mut ready_store = None;
        for index in 0..r.stores.len() {
            let target = r.stores[index].target;
            if !reads.contains(&stack_object(r.env, target)) {
                ready_store = Some(index);
                break;
            }
        }
        if let Some(index) = ready_store {
            let transfer = r.stores.remove(index);
            emit_store(
                r.env,
                at,
                source.representative(transfer.source),
                transfer.target,
                shared_edge,
                transfer.source,
            );
            continue;
        }
        let mut ready_memory = None;
        for index in 0..r.memory_moves.len() {
            let (t_target, t_source) = (r.memory_moves[index].target, r.memory_moves[index].source);
            let slot = stack_object(r.env, t_target);
            if !reads.contains(&slot) || Some(slot) == r.read_slot(t_source) {
                ready_memory = Some(index);
                break;
            }
        }
        if let Some(index) = ready_memory {
            let transfer = r.memory_moves.remove(index);
            let slot = stack_object(r.env, transfer.target);
            if Some(slot) == r.read_slot(transfer.source) {
                continue;
            }
            if let Some(edge) = shared_edge {
                check_shared_branch_store(
                    r.env,
                    r.env.cx.edge(edge).source,
                    transfer.source,
                    transfer.target,
                    Some(edge),
                );
            }
            if is_rematerializable(r.env.cx, transfer.source)
                && hooks::spill_constant(r.env.cx, r.env.function, at, transfer.source, slot)
            {
                continue;
            }
            let scratch = r.scratch_register(&transfer);
            let loaded = r.restore(transfer.source, scratch);
            hooks::spill(r.env.cx, r.env.function, at, loaded, slot);
            continue;
        }
        // A final load may be the last reader blocking a stack write. Loading early costs nothing
        // extra if its register is no longer a source.
        let blocked = r.blocked_registers();
        let early = (0..r.loads.len()).find(|&i| {
            let (t, register) = (&r.loads[i].0, r.loads[i].1);
            r.read_slot(t.source)
                .is_some_and(|s| r.written_slots.contains(&s))
                && !clobbered(&blocked, register)
                && r.can_load_early(t, register)
        });
        if let Some(index) = early {
            let (transfer, register) = r.loads.remove(index);
            r.finish_load(&transfer, register);
            r.arrived_units.insert(&register.units());
            continue;
        }
        // Slot cycles, or a load whose register still feeds a pending store: preserve one old slot
        // and redirect every remaining read of it.
        let mut destinations: HashSet<SlotId> = HashSet::default();
        let targets: Vec<ValueId> = r
            .stores
            .iter()
            .chain(r.memory_moves.iter())
            .map(|t| t.target)
            .collect();
        for target in targets {
            destinations.insert(stack_object(r.env, target));
        }
        let candidates: Vec<Transfer> = r
            .memory_moves
            .iter()
            .cloned()
            .chain(r.loads.iter().map(|(t, _)| t.clone()))
            .collect();
        let transfer = candidates
            .into_iter()
            .find(|t| {
                r.read_slot(t.source)
                    .is_some_and(|s| destinations.contains(&s))
            })
            .expect("a slot cycle");
        let slot = r.read_slot(transfer.source).expect("a slot");
        let scratch = r.scratch_register(&transfer);
        let loaded = reload(r.env, at, slot);
        set_register(r.env, loaded, scratch);
        let temporary = make_spill_slot_for(r.env, transfer.source);
        hooks::spill(r.env.cx, r.env.function, at, loaded, temporary);
        r.saved_slots.insert(slot, temporary);
    }

    while !r.moves.is_empty() {
        let blocked = r.blocked_registers();
        let ready: Vec<Register> = r
            .moves
            .keys()
            .filter(|&register| !clobbered(&blocked, register))
            .collect();
        if ready.is_empty() {
            // Prefer ordinary copies through a free register. A target swap can decode to several
            // dependent micro-operations (x86 XCHG), whereas register copies may be eliminated by
            // register renaming. A fixed target, such as a returned value, keeps the swap where the
            // target has one: a free register for it costs three copies.
            let target_register = r.moves.keys().next().expect("a move");
            let transfer = r.moves.get(&target_register).cloned().unwrap();
            if !matches!(r.env.cx.value(transfer.target).ty, Type::Class(_))
                && r.swap_into(target_register)
            {
                continue;
            }
            if let Some(scratch) = r.cycle_register(&transfer) {
                let copy = emit_move(r.env, at, source.representative(transfer.source), scratch);
                r.copied.insert(copy, scratch);
                r.moves.insert(
                    target_register,
                    Transfer {
                        source: copy,
                        target: transfer.target,
                        operand: transfer.operand,
                    },
                );
                continue;
            }
            if r.swap_into(target_register) {
                continue;
            }
            r.via_memory(target_register);
            continue;
        }
        for target_register in ready {
            let transfer = r.moves.remove(&target_register).expect("a ready move");
            let moved = emit_move(
                r.env,
                at,
                source.representative(transfer.source),
                target_register,
            );
            r.arrived_units.insert(&target_register.units());
            if let Some(operand) = transfer.operand {
                r.env.cx.set_operand(operand, Some(moved));
            }
        }
    }

    let loads = std::mem::take(&mut r.loads);
    for (transfer, target_register) in loads {
        r.finish_load(&transfer, target_register);
    }
}

/// Everything that has to arrive at `edge.dest` through `edge`.
///
/// Values living straight through transfer to themselves; a block argument is a rename, from the
/// operand feeding it on this edge. Arguments that were demoted to memory kept their transfer when
/// the operand was removed.
fn edge_transfers(cx: &Context, ctx: &RegAllocContext, edge: EdgeId) -> Vec<Transfer> {
    let block = cx.edge(edge).dest;
    let mut transfers: Vec<Transfer> = ctx
        .pending_transfers
        .get(&edge)
        .cloned()
        .unwrap_or_default();
    for value in ctx.liveness[&block].live_in.iter() {
        if tracked(cx, ctx, value) {
            let operand = ctx
                .boundary_parameters
                .get(&block)
                .and_then(|m| m.get(&value))
                .map(|parameter| cx.edge(edge).operands()[cx.value(*parameter).number()]);
            transfers.push(Transfer {
                source: value,
                target: value,
                operand,
            });
        }
    }
    for argument in block_arguments(cx, ctx, block) {
        let operand = cx.edge(edge).operands()[cx.value(argument).number()];
        let operand_value = value_of_operand(cx, operand);
        if is_arbitrary(cx, operand_value) {
            // Any bits will do: the argument keeps what its register holds.
            continue;
        }
        transfers.push(Transfer {
            source: operand_value,
            target: argument,
            operand: Some(operand),
        });
    }
    transfers
}

/// Registers at the end of `edge.source` that `edge` may not touch.
///
/// Edge moves run before the terminator, so its direct inputs (including tail call arguments) must
/// survive. A branch with two successors also has to keep the other successor's values intact.
fn reserved_registers(cx: &Context, ctx: &mut RegAllocContext, edge: EdgeId) -> Vec<Register> {
    let predecessor = cx.edge(edge).source;
    let mut direct = Vec::new();
    for register in terminator_registers(cx, predecessor) {
        if !direct.contains(&register) {
            direct.push(register);
        }
    }
    if cx.block(predecessor).outgoing().len() <= 1 {
        return direct;
    }
    let Some(exit_state) = ctx.exit_states.get(&predecessor) else {
        return direct;
    };
    let reads = ctx.successor_reads.entry(predecessor).or_insert_with(|| {
        let mut reads = SuccessorReads::default();
        for &outgoing in cx.block(predecessor).outgoing() {
            reads.adjust_edge(cx, &ctx.liveness, outgoing, true);
        }
        reads
    });
    #[cfg(debug_assertions)]
    {
        let mut counts = HashMap::default();
        for &outgoing in cx.block(predecessor).outgoing() {
            let mut values = edge_operand_values(cx, outgoing);
            values.extend(ctx.liveness[&cx.edge(outgoing).dest].live_in.iter());
            for v in values {
                *counts.entry(v).or_insert(0usize) += 1;
            }
        }
        debug_assert_eq!(counts, reads.counts);
    }
    let live = &ctx.liveness[&cx.edge(edge).dest].live_in;
    let operands = edge_operand_values(cx, edge);
    for (value, register) in exit_state.register.iter() {
        let own = usize::from(live.contains(*value) || operands.contains(value));
        if reads.counts.get(value).copied().unwrap_or(0) > own && !direct.contains(register) {
            direct.push(*register);
        }
    }
    direct
}

/// Emit the code for `edge` before its source terminator.
pub(super) fn reconcile_from(env: &mut Env, edge: EdgeId) {
    let (predecessor, block) = (env.cx.edge(edge).source, env.cx.edge(edge).dest);
    let source = env.ctx.exit_states[&predecessor].clone();
    let target = env.ctx.entry_states[&block].clone();
    let transfers = edge_transfers(env.cx, &env.ctx, edge);
    let terminator = env
        .cx
        .block(predecessor)
        .terminator()
        .expect("a terminator");
    let reserved = reserved_registers(env.cx, &mut env.ctx, edge);
    let before = env
        .ctx
        .successor_reads
        .contains_key(&predecessor)
        .then(|| edge_operand_values(env.cx, edge));
    let shared_edge = (env.cx.block(predecessor).outgoing().len() > 1).then_some(edge);
    reconcile_edge(
        env,
        &source,
        &target,
        transfers,
        terminator,
        &reserved,
        shared_edge,
    );

    if let Some(before) = before {
        let reads = env
            .ctx
            .successor_reads
            .get_mut(&predecessor)
            .expect("counted branch");
        reads.update_operands(
            &env.ctx.liveness[&block].live_in,
            &before,
            &edge_operand_values(env.cx, edge),
        );
    }

    // Transfers execute before the shared branch, so a live-through restore for one successor is
    // also available to its siblings. Reuse that SSA definition instead of defining the same
    // register twice before the branch. `reserved_registers` then protects it while reconciling
    // later edges.
    if env.cx.block(predecessor).outgoing().len() > 1 {
        let parameters: Vec<(ValueId, ValueId)> = env
            .ctx
            .boundary_parameters
            .get(&block)
            .map(|m| m.iter().map(|(v, p)| (*v, *p)).collect())
            .unwrap_or_default();
        for (value, parameter) in parameters {
            let register = env.ctx.entry_states[&block].register.get(&value).copied();
            let exit = env
                .ctx
                .exit_states
                .get_mut(&predecessor)
                .expect("an exit state");
            if let Some(register) = register
                && !exit.register.contains_key(&value)
            {
                exit.register.insert(value, register);
                let number = env.cx.value(parameter).number();
                let operand = env.cx.edge(edge).operands()[number];
                let incoming = value_of_operand(env.cx, operand);
                env.ctx
                    .exit_states
                    .get_mut(&predecessor)
                    .unwrap()
                    .current
                    .insert(value, incoming);
            }
        }
    }
}

#[cfg(test)]
mod tests {
    use super::super::context::{Moves, stand_in};
    use super::*;
    use crate::mir::{ClassConstraint, MIFunction, new_context};
    use crate::scheduler::pressure::Liveness;
    use crate::x86::registers::CLS_GR64;

    /// Matching registers still require a store for an argument with its own slot.
    #[test]
    fn register_match_also_supplies_required_stack_copy() {
        use super::super::filled_stores::Transfer::SlotStore;
        use crate::x86::builder::MachineBuilder;
        use crate::x86::instructions::JMP_1;

        for (phi, shared, already_stored) in [
            (false, true, true),
            (true, true, true),
            (true, true, false),
            (true, false, false),
            (true, false, true),
        ] {
            let mut cx = new_context();
            let mut function = MIFunction::new(&mut cx, "copy");
            let [source, dest] = ["source", "dest"]
                .map(|name| cx.add_block(function.body, name, Default::default()));
            let register = CLS_GR64.members().next().unwrap();
            let mut class = ClassConstraint::new(CLS_GR64);
            class.assigned = Some(register);
            let value = cx.add_argument(source, Type::Class(class));
            let target = if phi {
                cx.add_argument(dest, Type::Class(class))
            } else {
                value
            };
            let at = MachineBuilder::new(JMP_1, source)
                .build(&mut cx)
                .unwrap()
                .op;
            let mut env = Env {
                cx: &mut cx,
                function: &mut function,
                ctx: RegAllocContext::new(
                    Liveness::default(),
                    RegisterUnits::EMPTY,
                    vec![],
                    Moves::default(),
                    HashMap::default(),
                    vec![],
                    false,
                ),
            };
            if shared {
                env.ctx.spill_leader.insert(target, value);
            }
            let slot = stack_object(&mut env, value);
            let mut from = AllocState::default();
            from.register.insert(value, register);
            if already_stored {
                from.in_memory.insert(value);
            }
            let mut to = AllocState::default();
            to.register.insert(target, register);
            to.in_memory.insert(target);
            reconcile_edge(
                &mut env,
                &from,
                &to,
                vec![Transfer {
                    source: value,
                    target,
                    operand: None,
                }],
                at,
                &[],
                None,
            );
            let own = env.ctx.spill_infos[&target];
            assert_eq!(slot == own, shared);
            assert_eq!(
                env.ctx.displaced.contains(&value),
                shared && !already_stored
            );
            let ops = env.cx.block(source).operations();
            if shared {
                assert_eq!(ops, &[at]);
            } else {
                let slots = [(env.function.stack_objects[own.0].name.clone(), own)]
                    .into_iter()
                    .collect();
                let stores: Vec<_> = ops
                    .iter()
                    .filter_map(|&op| match hooks::classify_transfer(env.cx, op, &slots) {
                        Some(SlotStore { slot, operand, .. }) => Some((
                            slot,
                            value_of_operand(env.cx, env.cx.operation(op).operands()[operand]),
                        )),
                        _ => None,
                    })
                    .collect();
                assert_eq!(stores, [(own, value)]);
            }
        }
    }

    #[test]
    fn store_in_front_of_a_shared_branch_must_not_reach_a_sibling() {
        let mut cx = new_context();
        let mut function = MIFunction::new(&mut cx, "shared");
        let [source, left, right] = ["source", "left", "right"]
            .map(|label| cx.add_block(function.body, label, Default::default()));
        let [value, other, copy, argument] = [source, source, source, right]
            .map(|b| cx.add_argument(b, Type::Class(ClassConstraint::new(CLS_GR64))));
        cx.set_value_name(value, "value");
        cx.set_value_name(other, "other");
        let to_left = cx.add_successor(source, left, &[]);
        let to_right = cx.add_successor(source, right, &[value]);
        let mut live = Liveness::default();
        live.insert(right, Default::default());
        let mut ctx = RegAllocContext::new(
            live,
            RegisterUnits::EMPTY,
            vec![],
            Moves::default(),
            HashMap::default(),
            vec![],
            false,
        );
        stand_in(&mut ctx, copy, value);
        let mut state = AllocState::default();
        state.in_memory.insert(value);
        ctx.entry_states.insert(right, state);
        let mut env = Env {
            cx: &mut cx,
            function: &mut function,
            ctx,
        };
        let check = |env: &Env, stored, edge| {
            crate::raise::catch(|| check_shared_branch_store(env, source, stored, value, edge))
        };
        let conflict = crate::raise::Raised::RefusedInput(format!(
            "@shared: source: storing other into the slot of value in front of the shared branch overwrites value, which right reads from it; {SPLIT_EDGE}"
        ));
        assert_eq!(check(&env, value, Some(to_left)), Ok(()));
        assert_eq!(check(&env, other, Some(to_left)), Err(conflict.clone()));
        assert_eq!(check(&env, other, None), Err(conflict.clone()));
        assert_eq!(check(&env, other, Some(to_right)), Ok(()));
        // The argument shares a slot with the value its edge passes.
        env.ctx.entry_states.get_mut(&right).unwrap().in_memory = [argument].into_iter().collect();
        env.ctx.spill_leader.insert(argument, value);
        assert_eq!(check(&env, copy, Some(to_left)), Ok(()));
        assert_eq!(check(&env, other, Some(to_left)), Err(conflict));
    }

    #[test]
    fn reserved_registers_follow_reconciled_parallel_edges() {
        let mut cx = new_context();
        let mut function = MIFunction::new(&mut cx, "parallel");
        let [source, target, elsewhere] = ["source", "target", "elsewhere"]
            .map(|label| cx.add_block(function.body, label, Default::default()));
        let mut registers = CLS_GR64.members();
        let [r0, r1, r2] = [(); 3].map(|_| registers.next().unwrap());
        let [passing, original, other, representative] = [r0, r1, r2, r1].map(|register| {
            let mut constraint = ClassConstraint::new(CLS_GR64);
            constraint.assigned = Some(register);
            cx.add_argument(source, Type::Class(constraint))
        });
        crate::x86::builder::MachineBuilder::new(crate::x86::instructions::JMP_1, source)
            .build(&mut cx)
            .unwrap();
        let result = cx.add_argument(target, Type::Class(ClassConstraint::new(CLS_GR64)));
        let first = cx.add_successor(source, target, &[original]);
        cx.add_successor(source, target, &[other]);
        let third = cx.add_successor(source, elsewhere, &[]);
        let mut live = Liveness::default();
        live.insert(target, Default::default());
        live.get_mut(&target).unwrap().live_in.insert(passing);
        live.insert(elsewhere, Default::default());
        let mut ctx = RegAllocContext::new(
            live,
            RegisterUnits::EMPTY,
            vec![],
            Moves::default(),
            HashMap::default(),
            vec![],
            false,
        );
        ctx.exit_states.insert(
            source,
            AllocState {
                register: [(passing, r0), (original, r1), (other, r2)]
                    .into_iter()
                    .collect(),
                current: [(original, representative)].into_iter().collect(),
                ..Default::default()
            },
        );
        ctx.entry_states.insert(
            target,
            AllocState {
                register: [(result, r1), (passing, r0)].into_iter().collect(),
                ..Default::default()
            },
        );
        assert_eq!(reserved_registers(&cx, &mut ctx, first), [r0, r2]);
        assert_eq!(reserved_registers(&cx, &mut ctx, third), [r0, r1, r2]);
        let mut env = Env {
            cx: &mut cx,
            function: &mut function,
            ctx,
        };
        reconcile_from(&mut env, first);
        assert_eq!(
            value_of_operand(env.cx, env.cx.edge(first).operands()[0]),
            representative
        );
        assert_eq!(reserved_registers(env.cx, &mut env.ctx, third), [r0, r2]);
    }
}
