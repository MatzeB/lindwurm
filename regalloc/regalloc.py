"""Allocate scheduled MIR using immutable lookahead and local spill
decisions.

Requires split critical edges, repaired unspillable register lifetimes and
every block but the exit reachable from the entry (mir/unreachable.py).
Target hooks create copies and stack operations. An optional copy-register
class hook enables preservation before spilling; boundary arguments and
edge reconciliation make every register transfer explicit in SSA. Edge code
goes in front of its source's terminator, also in front of a shared branch;
what another successor would see there is refused (`_check_split_edges()`,
`_check_shared_branch_store()`): allocation adds no blocks. Small
if-hammock joins share soft register homes from the first allocated
incoming path, including empty bypasses. Join arguments also prefer known
loop-header locations on backedges among their available incoming
registers. See doc/regalloc.md."""

from __future__ import annotations

import functools
import math
from bisect import bisect_left
from collections.abc import Callable, Iterable, Iterator
from copy import copy
from dataclasses import dataclass, field
from itertools import chain, groupby
from typing import cast

from analysis.block_frequency import BlockFrequencyInfo
from analysis.register_pressure import (
    PressureBank,
    RegisterPressure,
    compute_register_pressure,
)
from graph.dfs import postorder
from graph.dominance import DominatorTree
from graph.loops import Loop, LoopRegion, loop_regions, outermost_loops
from ir.ir import (
    INVALID_VALUE,
    Block,
    BlockEdge,
    BlockEdgeOperand,
    Operation,
    OpOperand,
    Value,
    predecessor_blocks,
    successor_blocks,
    value_block,
)
from ir.mutate import (
    remove_block_argument,
    replace_block_arguments,
    replace_uses_with,
)
from mir import analyses
from mir.arbitrary import ARBITRARY, is_arbitrary
from mir.dead_code import remove_dead_code
from mir.infinite_loops import never_reached
from mir.mifunction import (
    SCHEDULED,
    MIFunction,
    get_value_name,
    has_profiled_probabilities,
    is_abnormal_entry,
)
from mir.mioperation import (
    IS_CALL,
    MI_CLOBBERS,
    ClobberProperties,
    ControlFlowShape,
    FixedRegisterOperand,
    FixedRegisterResult,
    MIOperation,
    MIOperationName,
    OperandConstraintType,
    RegisterClassOperand,
    RegisterClassResult,
    WriteRegister,
    clobbered_register_units,
    operand_constraints,
    stand_in_type,
)
from mir.mistack import StackObject, is_frame_ready
from mir.mistate import AntiDependencyType, StateType, type_state
from mir.registers import (
    Register,
    RegisterClass,
    RegisterUnits,
    assigned_register,
    step_backward,
)
from mir.returns_twice import is_abnormal_edge
from mir.traits import AS_CHEAP_AS_MOVE, DISTINCT, REMATERIALIZABLE, UNSCHEDULED
from passes.analysis import AnalysisManager

from .check import Transfer as ValueTransfer
from .class_constraints import subclass_of
from .filled_stores import remove_filled_stores
from .flow import (
    LOOP_EXIT_PENALTY,
    NO_NEXT_USE,
    FlowCursor,
    FlowInfo,
    Hint,
    Summary,
    compute_flow,
)
from .liveness import (
    LivenessInfo,
    LiveValues,
    ValueSet,
    compute_liveness,
    print_liveness,
)
from .loop_invariants import CarriedValue, carry_loop_invariants

DEBUG = False

# Default-off alternatives to the allocator's heuristics, by the name that
# `cg_test.py --regalloc-experiment NAME` enables them with. Each reads
# `RegAllocContext.experiments`; doc/regalloc.md, "Experiments", and the
# proposals in doc/regalloc_ideas.md:
# - legacy-evict: victims rank by their whole store and restore cost, with
#   the distance to their next use only breaking ties (_evict_register()),
#   rather than by their store plus their restores per instruction of that
#   distance (_two_part_cost()).
# - call-exchange: the exchange of a caller's value for a value at a call
#   (_exchange_entry_value()) counting as its benefit the reloads after the
#   calls in the blocks reachable from the call, not only those in the
#   call's own block that a register saves; call-exchange-bytes prices both
#   sides by their bytes instead.
# - no-call-exchange: no such exchange at all.
# - join-vote: a join outside loops from which neither a call nor a loop is
#   reachable takes the bundle of the most frequent edges, like every other
#   join, rather than the one that costs the least reconciliation
#   (_call_free_join_model()).
# - join-drops-slot: a join argument keeps the stack copy its model edge
#   brings only where every register would be clobbered before its next
#   use, not also where that saves a store on the back edges of the loops
#   around it (_join_keeps_slot()).
# - join-slot-whole-chain: the price of that copy counts every join the
#   argument feeds in the slot, also those behind the loop that the back edge
#   does not depend on, not only those on the way to it (_slot_needed_after()).
# - dispatch-keeps-rare-reads: a block with many successors that enters a loop
#   fills its registers by next use alone, not leaving out a value with a home
#   in memory, or a recipe, that few of those successors read
#   (_rarely_read_after_dispatch()).
# - dispatch-counts-any-read: the share of a dispatch's rounds that read a
#   value counts a handler as a whole for a read on any of its paths, not
#   each reading block by how often it runs in a round of its handler
#   (_dispatch_reads()).
# - dispatch-keeps-recipes: a value with a recipe competes for the
#   registers of a dispatch by that share like one with a stack copy,
#   rather than being left out whatever its share
#   (_rarely_read_after_dispatch()).
# - dispatch-nearest-reader: whether an argument of a dispatch is lost
#   before its use goes by how often the nearest of its readers runs, not
#   by the share of the rounds that read it (_lost_before_use()).
# - defer-guarded-recipes: leave rematerializable live-ins out of a loop
#   header when a rare successor dominates their reads.
# - keep-filled-stores: the spill stores stay that write what their slot
#   holds on every path to them, which regalloc/filled_stores.py removes
#   once allocation is complete.
# - store-on-edges: an edge that brings a value in its register into a
#   block that has it, or an argument sharing its slot, in memory stores it
#   on the edge, rather than recording that the slot is needed there and
#   leaving the store to deferred placement (reconcile_edge()).
# - entry-admits-unread: an argument of a loop header that the header
#   block does not read gets a register while one is free, also where the
#   header block needs them all for the values it defines and the
#   arguments it reads (_header_demand()). The header then turns it out
#   before its first read, and every back edge brings it back into the
#   register.
# - entry-unread-to-memory: such an argument enters in memory at once,
#   without first trying the register of a dormant resident
#   (_exchange_dormant_live_in()), which the header takes back as well.
# - join-hint-any-edge: the register a loop header holds a value in is
#   withheld from the join that feeds it wherever another argument of the
#   join arrives in that register on any allocated edge, not only where
#   the join is expected to hold that argument there
#   (_join_register_conflicts()).
# - unread-out-first: a block that needs more registers of a bank than are
#   left beside the values living through it unread turns out enough of
#   those at its top (_turn_out_unread()), before its instructions evict
#   values they read.
# - entry-takes-clobbered: a value living through a loop takes a free
#   register the loop clobbers before its next read also where its slot is
#   filled and every read in the loop has a memory form, rather than
#   entering in memory (_slot_serves_loop()).
# - no-back-edge-header: a definition whose value leaves this block on a
#   back edge towards a loop header whose register for it is known
#   (directly, or through a join in front of the header) votes also by the
#   uses past the edge, the header argument's, which the header weighed
#   already, rather than only by those in its own block besides that
#   register (_desire()).
# - no-argument-homes: a definition that feeds a block argument keeps clear
#   of the registers of the block's other arguments only where the block's
#   entry state is known, not also where it is a join in front of a loop
#   header, and reuses a register an operand just vacated even where that
#   is the home of the value the edge passes next to it
#   (_argument_units()).
# - no-header-keeps-recipes: a loop join turns out a rematerializable value
#   the loop header holds in a register like any other value with rare
#   next reads, rather than keeping it there when every edge into the join
#   brings it in that register; the back edge then recreates it every
#   round (_header_keeps()).
# - no-join-free-register: a join argument that no edge brings in a
#   register stays in memory also where it is read before the loop around
#   it is left and an edge would store its value into the slot, rather
#   than taking a free register (_entry_state()).
# - no-join-displaces-live-in: such an argument, finding no free register,
#   stays in memory, rather than taking that of a value living through the
#   join whose next read comes later (_displaced_live_in()), as at a loop
#   entry.
# - keep-addresses: the address of a symbol, which a target's
#   `long_recreation` hook names, keeps a register that calls leave rather
#   than being recreated after each call.
# Successors from which a block counts as a dispatch.
DISPATCH_SUCCESSORS = 8

REGALLOC_EXPERIMENTS: frozenset[str] = frozenset(
    {
        "legacy-evict",
        "call-exchange",
        "call-exchange-bytes",
        "no-call-exchange",
        "join-vote",
        "join-drops-slot",
        "join-slot-whole-chain",
        "dispatch-keeps-rare-reads",
        "dispatch-counts-any-read",
        "dispatch-keeps-recipes",
        "dispatch-nearest-reader",
        "defer-guarded-recipes",
        "keep-filled-stores",
        "store-on-edges",
        "join-hint-any-edge",
        "entry-admits-unread",
        "entry-unread-to-memory",
        "unread-out-first",
        "keep-addresses",
        "entry-takes-clobbered",
        "no-back-edge-header",
        "no-argument-homes",
        "no-header-keeps-recipes",
        "no-join-free-register",
        "no-join-displaces-live-in",
    }
)

type InsertionPoint = Operation


def _cfg_rpo(entry: Block) -> list[Block]:
    result = postorder((entry,), successors=successor_blocks)
    result.reverse()
    return result


@dataclass(slots=True, frozen=True)
class CommutationInfo:
    index0: int
    index1: int

    def commute(self, operation: Operation) -> None:
        index0 = self.index0
        index1 = self.index1
        operands = operation.operands
        operand0 = operands[index0]
        operand1 = operands[index1]
        assert isinstance(operand0, OpOperand)
        assert isinstance(operand1, OpOperand)
        value0 = operand0.value
        value1 = operand1.value
        operand0.set(value1)
        operand1.set(value0)
        _swap_views(operation, index0, index1)


def _swap_views(operation: Operation, index0: int, index1: int) -> None:
    """The parts of their values two swapped operands read go with the
    values: an operand reading the XMM register inside a YMM value
    (`x.vr256<sub_xmm>`) passes that view on to the position the value
    moves to, which would otherwise read an XMM value as a YMM one. A tie
    stays with its position."""
    constraints = operand_constraints(operation)
    if not constraints:
        return
    first = constraints[index0]
    second = constraints[index1]
    if not isinstance(first, RegisterClassOperand) or not isinstance(
        second, RegisterClassOperand
    ):
        return
    if (first.subregister_index, first.outer_class) == (
        second.subregister_index,
        second.outer_class,
    ):
        return
    first.register_class, second.register_class = (
        second.register_class,
        first.register_class,
    )
    first.subregister_index, second.subregister_index = (
        second.subregister_index,
        first.subregister_index,
    )
    first.outer_class, second.outer_class = second.outer_class, first.outer_class


@dataclass(slots=True)
class AllocState:
    """Locations and SSA representatives keyed by pre-allocation identity.

    `register` names the physical location; `current` names the definition
    holding those bits there. Copies, reloads, and allocator-added parameters
    retain the original identity used by liveness and spill-slot bookkeeping.
    `in_memory` independently promises a valid stack copy. Every incoming edge
    must satisfy both promises, even when its register already matches.
    """

    register: dict[Value, Register] = field(default_factory=dict)
    in_memory: ValueSet = field(default_factory=set)
    current: dict[Value, Value] = field(default_factory=dict, repr=False)

    def representative(self, value: Value) -> Value:
        return self.current.get(value, value)

    def assigned_units(self) -> RegisterUnits:
        units: RegisterUnits = 0
        for register in self.register.values():
            units |= register.register_units
        return units

    def describe(self) -> str:
        parts = []
        for value, register in self.register.items():
            memory = "+mem" if value in self.in_memory else ""
            parts.append(f"{value}:${register.name}{memory}")
        for value in self.in_memory:
            if value not in self.register:
                parts.append(f"{value}:mem")
        return " ".join(sorted(parts))


@dataclass(slots=True)
class RegAllocState:
    """The allocator's view while walking one block.

    Like `AllocState`, locations are keyed by original identity and `current`
    names the actual definition to read. Register occupancy uses original
    identities too, so a change of representative does not change liveness.
    """

    ctx: RegAllocContext
    block: Block
    assigned_units: RegisterUnits
    next_uses: FlowCursor
    regunit2value: dict[int, Value | None] = field(default_factory=dict)
    register: dict[Value, Register] = field(default_factory=dict)
    current: dict[Value, Value] = field(default_factory=dict)
    in_memory: ValueSet = field(default_factory=set)
    instructions_inserted: bool = False
    tied_preferences: dict[Value, tuple[Register, float]] = field(
        default_factory=dict, repr=False
    )
    # Safe source and position before the first local preservation move.
    # Only used if this value subsequently needs a stack copy.
    preservation_points: dict[Value, SpillPoint] = field(
        default_factory=dict, repr=False
    )
    # Register units that no placement may take while one operation is
    # allocated (_hold()): the free ones count as assigned, a register given
    # up in them stays so, and eviction and claims pass over the occupied
    # ones. `held_free` are those assigned for the hold only.
    held_units: RegisterUnits = 0
    held_free: RegisterUnits = 0


@dataclass(slots=True)
class SpillPoint:
    """Where a value left the live set, as a position later inserts cannot shift.

    Held as the operation the store would follow, never the one it would come
    in front of. Everything the allocator inserts from here on goes in front of
    that operation too, and the store has to stay ahead of all of them: the
    eviction freed a register, so one of those inserts may be a copy that takes
    it over, and a store placed behind that would read the wrong value. `after`
    is None when the eviction sat at the top of the block. `value` is the
    actual SSA representative whose register is still valid at that position.
    """

    block: Block
    after: Operation | None
    value: Value = field(repr=False)

    def insertion_point(self) -> Operation:
        operations = self.block.operations
        if self.after is None or self.after.has_trait(UNSCHEDULED):
            # Frame setup may have been inserted since this point was saved.
            return _top_of(self.block)
        return operations[operations.index(self.after) + 1]


class NoRegisterError(Exception):
    """No register of a class can be freed for `operation`. A target may
    report it as refused input where the operation's own constraints ask
    for too much, as inline assembly's can; otherwise it is an internal
    error."""

    def __init__(self, register_class: RegisterClass, operation: Operation) -> None:
        super().__init__(f"No register in x.{register_class.name.lower()} can be freed")
        self.register_class = register_class
        self.operation = operation


def _top_of(block: Block) -> Operation:
    """The operation to insert in front of to land at the top of `block`.

    Skip unscheduled operations, including frame setup, so allocator-inserted
    stack accesses follow the definition of their frame state.
    """
    for operation in block.operations:
        if not operation.name.has_trait(UNSCHEDULED):
            return operation
    raise AssertionError(f"{get_value_name(block)} holds no instruction")


@dataclass(slots=True)
class Transfer:
    """One value that has to arrive somewhere on the other side of an edge.

    An edge does not carry a shared set of values: a block argument renames, the
    source holding the edge's operand value and the target the argument.
    For everything that lives straight through, `source` and `target` are the
    same value. `operand` is the edge operand to repoint at whatever ends
    up in the target's register, including allocator-added arguments for
    straight-through values. It is None for a demoted argument, whose operand
    is already gone, or a caller that needs only physical reconciliation.
    """

    source: Value
    target: Value
    operand: BlockEdgeOperand | None = None


@dataclass(slots=True)
class RegAllocContext:
    """Private state for one allocation.

    The target seeds liveness after preparing register classes. Pressure,
    invariant selection and flow share this snapshot, refreshed once if
    carrying changes MIR. Allocation adds no blocks, so it stays valid
    through reconciliation. It never enters the analysis manager or
    survives as a result for other passes.
    """

    liveness: LivenessInfo
    unallocatable_units: RegisterUnits
    unallocatable_modeled: set[Register]

    # A copy of a value in front of an operation, for a register of the
    # class given, or of the value's own class with None. A class of
    # smaller registers than the value's asks for the part of the value
    # they hold: the XMM register inside a YMM one.
    make_copy: Callable[[MIOperation, Value, RegisterClass | None], Value]
    # Recreate a value _is_rematerializable() accepts in front of an
    # operation. It must not write the extra results of a REMATERIALIZABLE
    # definition, which can be live there: x86 recreates the flag-clobbering
    # `xor` zeroing as `mov $0`.
    rematerialize: Callable[[Operation, Value], Value]
    # The operand swaps an operation allows; the allocator takes the first that
    # suits a tied result.
    can_commute: Callable[[Operation], tuple[CommutationInfo, ...]]
    make_spill_slot: Callable[[Value], StackObject]
    spill: Callable[[Operation, Value, StackObject], Value]
    reload: Callable[[Operation, StackObject], Value]
    # Store a rematerializable value to a slot in front of an operation
    # without a register, such as an immediate; False, and no change, where
    # the target has no such store.
    spill_constant: Callable[[Operation, Value, StackObject], bool] = field(
        default=lambda *_: False
    )
    # Exchange the registers of two values in front of an operation: the first
    # value comes out in the second's register and the second in the first's,
    # as new values in that order. None where the target has no swap for
    # their class; reconcile_edge() then goes through memory.
    swap: Callable[[Operation, Value, Value], tuple[Value, Value] | None] = field(
        default=lambda *_: None
    )
    # Read operand `index` of an operation from a stack slot instead of a
    # register: the operation in its memory form, which replaces it in place,
    # and where each of its other operands went. None where it has none. The
    # first set holds the operands whose values the operation reads last, the
    # second the registers holding values that live on past it, wherever they
    # are read: a memory form that writes a register the operation left alone
    # must not overwrite one of those.
    fold_reload: Callable[
        [Operation, int, StackObject, frozenset[int], frozenset[Register]],
        tuple[MIOperation, dict[int, int]] | None,
    ] = field(default=lambda *_: None)
    # Whether fold_reload has a memory form for operand `index` of an
    # operation, without building it.
    folds_reload: Callable[[Operation, int], bool] = field(default=lambda *_: False)
    # Read operand `index` of an operation from where the definition of a
    # rematerializable value reads it, such as the constant pool: as
    # fold_reload, None where the target has no such form.
    fold_constant: Callable[
        [Operation, int, Value], tuple[MIOperation, dict[int, int]] | None
    ] = field(default=lambda *_: None)
    # Pool reads should not move from before an outer loop to an inner entry.
    is_constant_pool_load: Callable[[Operation], bool] = field(default=lambda _: False)
    # What an operation the hooks above inserted does with values: a copy, a
    # swap, a store into a spill slot or a load from one, as for
    # regalloc/check.py; None for anything else.
    classify: Callable[[Operation], ValueTransfer | None] = field(
        default=lambda _: None
    )
    # Registers a non-destructive copy of this value may use; None prohibits
    # preservation. In particular, a fixed incoming register is not its class.
    copy_register_class: Callable[[Value], RegisterClass | None] = field(
        default=lambda _: None
    )
    # Whether copying a rematerializable value from a register is cheaper
    # than recreating it, although both are one instruction: x86's 64-bit
    # immediates, a ten-byte `movabs` against a three-byte `mov`. A loop
    # then keeps such a value in a register for the reads that overwrite it
    # as well (_reads_in_place()).
    copy_cheaper: Callable[[Value], bool] = field(default=lambda _: False)
    # A wider class than its opcode declares that a new value's definition
    # can write in another encoding, None where it has none.
    wider_result: Callable[[Value], RegisterClass | None] = field(
        default=lambda _: None
    )
    # Whether recreating a rematerializable value takes a long instruction
    # or a load, as a symbol's address does: one read several times is then
    # better kept in a register that the calls between its reads leave.
    long_recreation: Callable[[Value], bool] = field(default=lambda _: False)
    # The weight of the recreations of each such value that is read several
    # times, were every call to drop it (_prepare_address_recreations()).
    address_recreations: dict[Value, float] = field(default_factory=dict)
    # The type of a value the allocator adds to hold a value in a class, such
    # as a block argument: mir's stand_in_type(), of the same bits. A target
    # that moves a whole register value as a narrower one gives its stand-ins
    # that narrower type.
    stand_in_type: Callable[[Value, RegisterClass], RegisterClassResult] = field(
        default=stand_in_type
    )
    # Per class, a subclass whose registers are cheaper to use and how many
    # of them to keep free for the values that need them: a free register of
    # the class comes from the subclass while more than that many of its
    # registers are free, and from the rest of the class first once fewer
    # are. x86 under AVX-512 keeps xmm0 to xmm15, which VEX encodes in
    # fewer bytes, for values that may be in xmm16 to xmm31 as well, until
    # four of them are left for the values that only VEX instructions read.
    cheaper_registers: dict[RegisterClass, tuple[RegisterClass, int]] = field(
        default_factory=dict
    )
    loop_rematerialization: dict[Value, dict[Loop[Block], float]] = field(
        default_factory=dict, repr=False
    )
    # Each loop's blocks, nested loops included, in loop tree order: walks
    # over them sum weights and emit restores.
    loop_members: dict[Loop[Block], LoopRegion[Block]] = field(
        default_factory=dict, repr=False
    )
    loop_read_positions: dict[Value, list[int]] = field(
        default_factory=dict, repr=False
    )
    # The register units some operation of the loop overwrites: calls, fixed
    # results.
    loop_clobbers: dict[Loop[Block], RegisterUnits] = field(
        default_factory=dict, repr=False
    )

    calling_loops: set[Loop[Block]] = field(default_factory=set)

    allocated_blocks: set[Block] = field(default_factory=set)
    # One slot per pre-regalloc value, for the whole function.
    spill_infos: dict[Value, StackObject] = field(default_factory=dict)
    # Noninterfering phi-connected values may share a slot. Computed on the
    # original MIR; never infer aliasing merely from similar edge positions.
    spill_leader: dict[Value, Value] = field(default_factory=dict, repr=False)
    # The values sharing each leader's slot, which has to hold every one.
    spill_groups: dict[Value, list[Value]] = field(default_factory=dict, repr=False)
    # Where each value was evicted from the live set, in allocation order. The
    # store that fills its slot has to reach all of them, but need not sit at
    # any: _emit_deferred_spills() picks the placement once they are all known.
    spill_points: dict[Value, list[SpillPoint]] = field(default_factory=dict)
    # Local restores retained until allocation reveals whether later reads
    # actually share their register, or eviction gives them separate loads.
    local_reloads: dict[Value, StackObject] = field(default_factory=dict, repr=False)
    # Reload/copy value -> the pre-regalloc value it stands in for. Scaffolding
    # for this pass only; nothing outside it looks at the relation.
    origin: dict[Value, Value] = field(default_factory=dict)
    # State at each allocated block's entry and exit, so an edge can be
    # reconciled from whichever end is allocated second.
    entry_states: dict[Block, AllocState] = field(default_factory=dict)
    exit_states: dict[Block, AllocState] = field(default_factory=dict)
    join_preferences: dict[Value, Register] = field(default_factory=dict, repr=False)
    # Per join, the registers its arguments are expected in, with the number
    # of exit states they were computed from (_join_register_conflicts()).
    join_claims: dict[Block, tuple[int, dict[Value, RegisterUnits]]] = field(
        default_factory=dict, repr=False
    )
    # Values feeding a block argument that was demoted to memory, per edge. The
    # edge operand is gone by then, so the store is driven from here.
    pending_transfers: dict[BlockEdge, list[Transfer]] = field(default_factory=dict)
    # For join pricing, index only back edges by the destination's slot.
    # Their first pending transfer determines the order of weight additions.
    back_edge_order: dict[BlockEdge, int] = field(default_factory=dict, repr=False)
    slot_back_edges: dict[Value, list[tuple[Loop[Block], BlockEdge, Value]]] = field(
        default_factory=dict, repr=False
    )
    successor_reads: dict[Block, _SuccessorReads] = field(
        default_factory=dict, repr=False
    )
    # The arguments that were demoted, to check nothing still refers to them.
    demoted_arguments: list[Value] = field(default_factory=list)
    # Values a boundary turned out of their register. Their store goes at the
    # definition, which dominates every edge, so no edge has to emit one -- and
    # an edge is a bad place for it, being inside whatever loop it closes.
    displaced: ValueSet = field(default_factory=set)
    # Where the edges into a boundary that displaced a value leave the
    # value's register: the places its slot has to be filled by, and so
    # where its store can go instead of the definition.
    displaced_edges: dict[Value, list[SpillPoint]] = field(default_factory=dict)
    flow: FlowInfo | None = field(default=None, repr=False)
    frequencies: BlockFrequencyInfo[Block] | None = field(default=None, repr=False)
    # Position of each value in the function, to break ties by. Values are
    # compared by identity and hash by address, so anything ordered out of a set
    # of them would come out differently from one run to the next.
    value_order: dict[Value, int] = field(default_factory=dict)
    # Synthetic arguments name live-through representatives at block entry.
    boundary_parameters: dict[Block, dict[Value, Value]] = field(
        default_factory=dict, repr=False
    )
    # Banks to measure a loop's pressure in, to carry invariants through loops
    # (regalloc/loop_invariants.py) and to choose what lives through a loop
    # in registers (_loop_entry_budgets()). Empty disables the pressure cap.
    pressure_banks: tuple[PressureBank, ...] = ()
    # Whether to split invariants at their loop headers at all.
    carry_loop_invariants: bool = True
    # Each loop's peak demand per pressure bank, its nested loops included,
    # measured before allocation starts (libfirm's beloopana).
    loop_pressure: dict[Loop[Block], dict[str, int]] = field(
        default_factory=dict, repr=False
    )
    # Header arguments standing in for a value throughout a loop. They hold
    # its bits, so they share its stack slot.
    carried: dict[Value, CarriedValue] = field(default_factory=dict, repr=False)
    # Arguments defined in memory by incoming transfers, or carried arguments
    # whose shared slot was filled before the loop. No definition store needed.
    filled_on_entry: ValueSet = field(default_factory=set, repr=False)
    # What each dispatch block's successors read, _dispatch_reads() says.
    dispatch_reads: dict[Block, dict[Value, float]] = field(
        default_factory=dict, repr=False
    )
    # Names from REGALLOC_EXPERIMENTS that are enabled.
    experiments: frozenset[str] = frozenset()
    # The outermost loop around each loop (graph.loops.outermost_loops()).
    outermost_loops: dict[Loop[Block], Loop[Block]] = field(
        default_factory=dict, repr=False
    )
    # Unless no-call-exchange: for each block with a call, in function order,
    # the values read after one of its calls before the next call, with those
    # calls from the last to the first: their position in the block, their
    # weight and how often a reload for a read that needs the value in a
    # register runs after them. Also the original positions of the calls
    # (_call_reloads()).
    call_reloads: dict[Block, dict[Value, list[tuple[int, float, float]]]] = field(
        default_factory=dict, repr=False
    )
    call_positions: dict[Operation, int] = field(default_factory=dict, repr=False)
    # The blocks with a call, or with a call in a block reachable from them.
    calls_ahead: set[Block] = field(default_factory=set, repr=False)
    # Under call-exchange and call-exchange-bytes only, which read them
    # (_later_call_reloads()): the blocks reachable from each block, as bits
    # by `block_indices`. They take memory quadratic in the blocks.
    reachable: dict[Block, int] = field(default_factory=dict, repr=False)
    block_indices: dict[Block, int] = field(default_factory=dict, repr=False)
    dominators: DominatorTree[Block] | None = field(default=None, repr=False)
    # For joins without a call ahead: the blocks from which a call or a loop is
    # reachable, made when first asked for (_reaches_call_or_loop()).
    reaching_calls: set[Block] | None = field(default=None, repr=False)


def get_register(value: Value) -> Register:
    value_type = value.type
    assert isinstance(value_type, (FixedRegisterResult, RegisterClassResult))
    return value_type.register


def _iter_bits(value: int) -> Iterator[int]:
    while value > 0:
        bit = value & (~value + 1)
        value ^= bit
        yield bit.bit_length() - 1


def _origin(ctx: RegAllocContext, value: Value) -> Value:
    """The pre-regalloc value a restore or copy stands in for."""
    return ctx.origin.get(value, value)


def _stand_in(ctx: RegAllocContext, value: Value, original: Value) -> None:
    """Note that `value`, a restore or copy, stands in for `original`."""
    ctx.origin[value] = original


def _is_rematerializable(value: Value) -> bool:
    """Whether recreating `value` is cheaper and safer than storing it.

    Immediates and constant addresses are carried in operation properties, not
    register operands, so this recognizes them without naming target opcodes.
    Requiring one register result, other results only states nobody reads or,
    for a REMATERIALIZABLE definition, anything nobody reads, which the
    target's rematerialize() leaves out, and no operands but the ARBITRARY or
    frame-ready state excludes flags,
    memory/state dependencies, tied instructions, and every computation that
    reads a register. A load from the constant pool qualifies: nothing orders
    it; so does the address of a stack slot.
    """
    if not isinstance(value.owner, Operation):
        return False
    operation = value.owner
    return (
        isinstance(value.type, RegisterClassResult)
        and not operation.name.has_trait(MI_CLOBBERS)
        and not operation.name.has_trait(DISTINCT)
        and all(
            result is value
            or (
                not result.uses
                and (
                    isinstance(result.type, (StateType, AntiDependencyType))
                    or operation.name.has_trait(REMATERIALIZABLE)
                )
            )
            for result in operation.results
        )
        and all(
            isinstance(operand.value.type, StateType)
            and (is_arbitrary(operand.value) or is_frame_ready(operand.value))
            for operand in operation.operands
        )
    )


def _assign_register(
    state: RegAllocState, value: Value, register: Register, reason: str = ""
) -> None:
    if DEBUG:
        print(f"  Assign ${register} to {value}{reason}")
    register_units = register.register_units
    assigned_units = state.assigned_units
    assert (assigned_units & register_units) == 0

    original = _origin(state.ctx, value)
    regunit2value = state.regunit2value
    for unit_index in _iter_bits(register_units):
        assert regunit2value.get(unit_index) is None
        regunit2value[unit_index] = original

    state.assigned_units = assigned_units | register_units
    state.register[original] = register
    state.current[original] = value
    value_type = value.type
    if isinstance(value_type, RegisterClassResult):
        # A value keeps one register for its whole life; a restored value is a
        # new value and gets its own.
        assert value_type._register is None or value_type._register is register
        if original is not value:
            _keep_class(value_type, original, register)
        value_type._register = register
    else:
        assert (
            isinstance(value_type, FixedRegisterResult)
            and value_type.register is register
        )


def _keep_class(
    value_type: RegisterClassResult, original: Value, register: Register
) -> None:
    """A restore or copy of a value narrowed to a smaller class
    (regalloc/class_constraints.py) stays in that class where its register
    lies in it, so that moving it later keeps it there too."""
    original_type = original.type
    if (
        isinstance(original_type, RegisterClassResult)
        and original_type.register_class is not value_type.register_class
        and register in original_type.register_class
        and subclass_of(original_type.register_class, value_type.register_class)
    ):
        value_type.register_class = original_type.register_class


def _reload_class(
    ctx: RegAllocContext, original: Value, register_class: RegisterClass
) -> RegisterClass:
    """Where an operand of `register_class` reloads `original`: in the
    value's own class where that is smaller, so that a later operand asking
    for the smaller class finds it there."""
    home = ctx.copy_register_class(original)
    if (
        home is not None
        and home is not register_class
        and subclass_of(home, register_class)
    ):
        return home
    return register_class


def _copy_into_class(
    state: RegAllocState,
    operation: MIOperation,
    operands: list[OpOperand],
    operand: OpOperand,
    value: Value,
    register: Register,
    register_class: RegisterClass,
    pinned: ValueSet,
    last_uses: set[OpOperand],
    dying: list[tuple[Value, Register]],
) -> tuple[Value, Register]:
    """Copy `value` from `register`, outside the class an operand asks
    for, into a register inside it, in front of the operation. Narrowing
    keeps values in the classes their operands need; a value restored into
    a fixed register, or one of a class two operands ask differently of,
    arrives elsewhere. The copy lives for this operand only.

    At the operand's last use, the value dies at a later operand that reads
    it, by origin: one not visited yet may still name it as it was before a
    reload. If only earlier operands read it, which pass 2 has placed, its
    register goes into `dying`, to be freed once every operand is."""
    target = _take_register(state, register_class, operation, pinned)
    copy = _copy_value(state, value, operation, register_class)
    if operand in last_uses:
        origin = _origin(state.ctx, value)
        readers = [
            other
            for other in operands
            if other.value is not INVALID_VALUE
            and other.value.type is not type_state
            and _origin(state.ctx, other.value) is origin
        ]
        position = next(i for i, other in enumerate(readers) if other is operand)
        if position + 1 < len(readers):
            last_uses.add(readers[-1])
        elif position:
            dying.append((value, register))
        else:
            _free_register(state, value, register, " (last use)")
    operand.set(copy)
    _read_copy_whole(operand, copy)
    _assign_register(state, copy, target)
    pinned.add(copy)
    last_uses.add(operand)
    return copy, target


def _free_register(
    state: RegAllocState, value: Value, register: Register, reason: str = ""
) -> None:
    if DEBUG:
        print(f"  Free ${register} / {value}{reason}")
    register_units = register.register_units
    assigned_units = state.assigned_units
    assert (assigned_units & register_units) == register_units

    original = _origin(state.ctx, value)
    regunit2value = state.regunit2value
    for unit_index in _iter_bits(register_units):
        assert regunit2value.get(unit_index) is original
        regunit2value[unit_index] = None
    kept = register_units & state.held_units
    state.assigned_units = (assigned_units & ~register_units) | kept
    state.held_free |= kept
    assert state.register.get(original) is register, f"{original} is not in ${register}"
    del state.register[original]
    del state.current[original]


def _compute_last_uses(
    block: Block, live_outs: LiveValues
) -> tuple[set[OpOperand], dict[Value, Operation]]:
    """Last uses of values that die here, and the last local read of each value.

    Of several operands of one operation reading the same value, the rightmost
    is marked, unless one of them is tied to a result that is not early
    clobber: then that one is, so the result may take the value's register
    over, as `x * x + c` does with its multiplicand. The operation reads all
    its operands before writing the result, so the others still see the value
    (_resolve_operands()).
    """
    seen: ValueSet = set(live_outs)
    last_uses: set[OpOperand] = set()
    last_local: dict[Value, Operation] = {}
    for operation in reversed(block.operations):
        dying: dict[Value, OpOperand] = {}
        repeated = False
        for operand in reversed(operation.operands):
            value = operand.value
            if isinstance(value, Value):
                last_local.setdefault(value, operation)
            if value in dying:
                repeated = True
            elif value not in seen and isinstance(value, Value):
                seen.add(value)
                dying[value] = operand
        if repeated:
            _prefer_tied_last_uses(operation, dying)
        last_uses.update(dying.values())
    return last_uses, last_local


def _prefer_tied_last_uses(operation: Operation, dying: dict[Value, OpOperand]) -> None:
    """Move each marker in `dying` to a tied operand reading the same value."""
    results = operation.results
    operands = operation.operands
    for index, constraint in enumerate(operand_constraints(operation)):
        if not isinstance(constraint, RegisterClassOperand):
            continue
        tied_to = constraint.tied_to
        if tied_to is None:
            continue
        operand = operands[index]
        marked = dying.get(operand.value)
        if marked is None or marked is operand:
            continue
        tied_constraint = results[tied_to].type
        if (
            isinstance(tied_constraint, RegisterClassResult)
            and not tied_constraint.early_clobber
        ):
            dying[operand.value] = operand


def _desired_register(state: RegAllocState, result: Value) -> Register | None:
    return _desire(state, result)[0]


def _desire(state: RegAllocState, result: Value) -> tuple[Register | None, float]:
    """The register `result` would best be in, and how strongly its uses vote
    for it, in weighted uses: infinite for a fixed result."""
    constraint = result.type
    if isinstance(constraint, FixedRegisterResult):
        return constraint.register, math.inf
    if isinstance(constraint, RegisterClassResult):
        ahead = state.next_uses.lookahead(result)
        edge_votes: dict[Register, float] = {}
        through_header = False
        for use in result.uses:
            if not isinstance(use, BlockEdgeOperand):
                continue
            edge = use.owner
            boundary = state.ctx.entry_states.get(edge.dest)
            target = edge.dest.arguments[use.number]
            target_register = (
                boundary.register.get(target)
                if boundary is not None
                else state.ctx.join_preferences.get(target)
            )
            if (
                target_register is not None
                and target_register in constraint.register_class
            ):
                edge_votes[target_register] = edge_votes.get(
                    target_register, 0.0
                ) + _weight(state.ctx, edge.source)
                through_header |= (
                    boundary is not None
                    and edge.source is state.block
                    and _is_back_edge(state.ctx, edge)
                )
            elif (
                boundary is None
                and target_register is None
                and len(edge.dest.ins) > 1
                and isinstance(target.type, RegisterClassResult)
                and state.ctx.flow is not None
            ):
                # A join's home is not seeded until its first arm is allocated.
                # Its known loop-header destination can guide the definitions
                # before that, including a dying tied/commutable chain in the
                # head. Otherwise the join learns the header home too late to
                # keep that chain in the carried register.
                target_ahead = state.ctx.flow.cursor(edge.dest).lookahead(target)
                for hint in _allocated_header_preferences(state.ctx, target):
                    if hint.register in constraint.register_class and not _clobbered(
                        target_ahead.may_clobber, hint.register
                    ):
                        edge_votes[hint.register] = edge_votes.get(
                            hint.register, 0.0
                        ) + min(_edge_weight(state.ctx, edge), hint.weight)
                        through_header |= edge.source is state.block
        hints = ahead.hints
        if through_header and "no-back-edge-header" not in state.ctx.experiments:
            # The uses past the block are the header argument's, through the
            # back edge that leaves this block: the header has weighed them
            # when it chose its register, and counted again here they outvote
            # it for a definition that only flows there. Where the edge leaves
            # a later block, the uses up to it are the definition's own.
            cursor = state.next_uses
            to_end = cursor.block.end - cursor.position
            hints = tuple(hint for hint in hints if hint.distance < to_end)
        votes = {
            hint.register: hint.weight
            for hint in hints
            if hint.register in constraint.register_class
        }
        distances = {hint.register: hint.distance for hint in hints}
        for register, weight in edge_votes.items():
            votes[register] = votes.get(register, 0.0) + weight
        register = min(
            votes,
            key=lambda register: (
                -votes[register],
                distances.get(register, 0),
                register.name,
            ),
            default=None,
        )
        inherited = state.tied_preferences.get(result)
        if inherited is not None and inherited[1] >= votes.get(register, 0.0):
            return inherited
        if register is not None and register in constraint.register_class:
            return register, votes[register]
    return None, 0.0


def _inherit_tied_preferences(state: RegAllocState, last_uses: set[OpOperand]) -> None:
    """Pass known edge destinations backwards through dying tied operands.

    Header registers become known after immutable lookahead was computed.
    Propagate those preferences before choosing the inputs' definition
    registers, when a free compatible register may still satisfy them.
    A dying operand and its tied result can share a register; a still-live
    operand cannot. The dying operands the tied one commutes with inherit as
    well, since _pin_fixed_and_tied() commutes the operation to overwrite
    whichever of them holds the wanted register: SOR's FMA is tied to a
    loop-invariant factor, and the sum it accumulates into is what feeds the
    back edge; salsa20's `x ^= t` may keep `x` in its header register only
    if `x`, not `t`, is what the tied result overwrites. A preference never
    displaces a live value, so the operand that cannot have the register
    simply takes another. The normal availability and eviction checks still
    apply.
    """
    weight = _weight(state.ctx, state.block)
    for operation in reversed(state.block.operations):
        operands = operation.operands
        for index, constraint in enumerate(operand_constraints(operation)):
            if (
                not isinstance(constraint, RegisterClassOperand)
                or constraint.tied_to is None
            ):
                continue
            candidates = [operands[index]]
            for commutation in state.ctx.can_commute(operation):
                if commutation.index0 == index:
                    candidates.append(operands[commutation.index1])
                elif commutation.index1 == index:
                    candidates.append(operands[commutation.index0])
            register, strength = None, 0.0
            for operand in candidates:
                if operand not in last_uses or not isinstance(operand, OpOperand):
                    continue
                value = operand.value
                value_type = value.type
                if not isinstance(value_type, RegisterClassResult):
                    continue
                if register is None:
                    register, strength = _desire(
                        state, operation.results[constraint.tied_to]
                    )
                    if register is None:
                        break
                if register in value_type.register_class:
                    state.tied_preferences[value] = register, min(strength, weight)


def _commutations(
    state: RegAllocState,
    operation: MIOperation,
    index: int,
    desired_register: Register | None,
    last_uses: set[OpOperand],
) -> list[CommutationInfo]:
    """The ways to commute `operation`, one that puts an operand dying in the
    desired register in place of the tied operand `index` first. A fused
    multiply-add can exchange its tied factor for the other factor or for the
    addend: if both die here, overwriting the factor needs no copy either, but
    the sum then leaves the register the loop carries it in."""
    commutations = list(state.ctx.can_commute(operation))
    if desired_register is None or len(commutations) < 2:
        return commutations
    preferred = []
    for info in commutations:
        other = info.index1 if info.index0 == index else info.index0
        operand = operation.operands[other]
        current = (
            _current_value(state, operand.value)
            if index in (info.index0, info.index1) and operand in last_uses
            else None
        )
        if current is not None and get_register(current) is desired_register:
            preferred.append(info)
    return preferred + [info for info in commutations if info not in preferred]


def _tie_coalesces(
    state: RegAllocState,
    tied_constraint: RegisterClassResult,
    tied_avoid_units: RegisterUnits,
    current_register: Register | None,
    desired_register: Register | None,
    desired_weight: float = math.inf,
) -> bool:
    """Whether a tied result can just take over its operand's register.

    Only called for an operand at its last use, so nothing reads the register
    afterwards and the two-address operation may overwrite it in place. The copy
    the caller would otherwise insert is only worth making when it lands the
    result somewhere better: in a register the operand may not stay in, or in
    the one a later fixed-register use wants and can still have. Commuting is
    tried first, so a desired register the other operand holds is already spoken
    for by the time this runs.
    """
    if current_register is None:
        return False
    if _clobbered(tied_avoid_units, current_register) and _survivor_exists(
        tied_avoid_units, tied_constraint.register_class
    ):
        return False
    if current_register not in tied_constraint.register_class:
        return False
    if desired_register is None or desired_register is current_register:
        return True
    # The copy runs every time the operation does: a use wanting the result
    # elsewhere has to run as often to pay for it. Misc/pi counts in a loop
    # with `sbb`, its total read once after it by `printf` in RSI; copying
    # the count into RSI and back each round served that one read.
    if desired_weight < _weight(state.ctx, state.block):
        return True
    # A desired register someone else holds is not on offer here -- the tied
    # path never displaces one -- so copying would only pick an arbitrary
    # third register.
    return not _available(state.assigned_units, desired_register)


def _survivor_exists(avoid_units: RegisterUnits, register_class: RegisterClass) -> bool:
    """Whether some register of the class is outside `avoid_units`.

    A result living across a call that clobbers every register of its class,
    as SysV does all XMM registers, is spilled whichever it takes: copying it
    out of a clobbered register into another gains nothing.
    """
    return any(not _clobbered(avoid_units, register) for register in register_class)


def _keeps_address(state: RegAllocState, original: Value) -> bool:
    """Whether a rematerializable `original` is worth a register that the
    calls ahead leave, although it could be recreated behind each: an
    address that the calls would have recreated often enough to pay for
    saving and restoring that register, once per call of the function."""
    ctx = state.ctx
    saved = ctx.address_recreations.get(original)
    if saved is None:
        return False
    function = state.block.parent
    assert isinstance(function, MIFunction)
    return saved >= 2.0 * _weight(ctx, function.entry())


def _prepare_address_recreations(ctx: RegAllocContext, function: MIFunction) -> None:
    """For each value with a long recreation that is read several times, how
    often it is recreated when every call drops it: the weight of the reads
    that a call lies in front of on a path from its definition or the read
    before. A forward walk over the function finds them for all such values
    at once; a bit per value says whether a register holds it."""
    bits: dict[Value, int] = {}
    for block in function.blocks:
        for operation in block.operations:
            for result in operation.results:
                if (
                    len(result.uses) >= 3
                    and _is_rematerializable(result)
                    and ctx.long_recreation(result)
                ):
                    bits[result] = 1 << len(bits)
    if not bits:
        return
    everything = (1 << len(bits)) - 1
    order = _cfg_rpo(function.entry())
    held_at_end: dict[Block, int] = {}
    recreations: dict[Value, float] = {}
    changed = True
    while changed:
        # Loops start with the best case and lose what their calls drop.
        changed = False
        recreations = dict.fromkeys(bits, 0.0)
        for block in order:
            held = everything
            for edge in block.ins:
                held &= held_at_end.get(edge.source, everything)
            weight = _weight(ctx, block)
            for operation in block.operations:
                for operand in operation.operands:
                    held = _read_address(bits, recreations, operand.value, held, weight)
                if operation.name.has_trait(IS_CALL):
                    held = 0
                for result in operation.results:
                    held |= bits.get(result, 0)
            for edge in block.outs:
                for edge_operand in edge.operands:
                    held = _read_address(
                        bits, recreations, edge_operand.value, held, weight
                    )
            if held_at_end.get(block) != held:
                held_at_end[block] = held
                changed = True
    ctx.address_recreations = recreations


def _read_address(
    bits: dict[Value, int],
    recreations: dict[Value, float],
    value: Value,
    held: int,
    weight: float,
) -> int:
    bit = bits.get(value, 0)
    if bit and not held & bit:
        recreations[value] += weight
    return held | bit


def _avoid_units(state: RegAllocState, value: Value) -> RegisterUnits:
    # Most constants are cheap to recreate. A repeated loop-entry recreation
    # can cost more than a store/reload pair around their definition, though.
    original = _origin(state.ctx, value)
    rematerializable = _is_rematerializable(original)
    if (
        rematerializable
        and (
            original not in state.ctx.loop_rematerialization
            or _rematerialization_cost(state, original)
            <= 4.0 * _weight(state.ctx, value_block(original))
        )
        and not _keeps_address(state, original)
    ):
        return 0
    ahead = state.next_uses.lookahead(original)
    # A phi can change the value's register, but choosing a surviving register
    # at the definition can avoid that edge copy. This is a preference only;
    # actual preservation checks still use this SSA lifetime's may_clobber.
    return ahead.may_clobber if rematerializable else ahead.affinity_clobbers


# How many ties `_tied_chain_avoid_units()` follows.
_TIED_CHAIN_DEPTH = 4


def _tied_chain_avoid_units(state: RegAllocState, value: Value) -> RegisterUnits:
    """What the results `value` hands its register to must avoid.

    A value whose last read in this block, of any number, is a tied operand
    passes its register to that operation's result, and that one perhaps on
    to the next: the chain shares one register only if none of its values
    is clobbered there. bigfib's quotient from MULX is shifted, then the
    next digits are added to it twice; the last sum lives past the next
    MULX, which reads RDX. RDX, vacated by the MULX's factor, looked free to
    the quotient, the chain followed it into RDX, and the sum had to leave
    it again: two copies a limb where llc makes one. The chain is followed
    for a few ties within the block, each the value's last use."""
    units = 0
    current = value
    block = state.block
    positions = state.next_uses.block.positions
    for _ in range(_TIED_CHAIN_DEPTH):
        last: OpOperand | None = None
        for use in current.uses:
            if not isinstance(use, OpOperand) or use.owner.block is not block:
                last = None
                break
            if last is None or positions[use.owner] > positions[last.owner]:
                last = use
        if last is None:
            break
        operation = last.owner
        constraint = operand_constraints(operation)[last.number]
        if (
            not isinstance(constraint, RegisterClassOperand)
            or constraint.tied_to is None
        ):
            break
        if any(
            use is not last and isinstance(use, OpOperand) and use.owner is operation
            for use in current.uses
        ):
            break
        current = operation.results[constraint.tied_to]
        if not isinstance(current.type, RegisterClassResult):
            break
        units |= state.next_uses.lookahead(current).affinity_clobbers
    return units


def _fallback_clobbers(
    state: RegAllocState,
    value: Value,
    register_class: RegisterClass,
    avoid_units: RegisterUnits,
) -> RegisterUnits:
    """Keep cross-phi survival from evicting a loop invariant unnecessarily.

    If no preferred survivor is free, use a free register safe for this SSA
    lifetime. A different surviving register would still need a phi copy.
    Keep the existing definition policy outside loops and where this value
    itself faces the clobber.
    """
    flow = state.ctx.flow
    if not avoid_units or flow is None or flow.loops.node2loop[state.block].depth == 0:
        return avoid_units
    free = _available_from_class(
        state.assigned_units,
        register_class,
        avoid_units,
        state.ctx.cheaper_registers.get(register_class),
    )
    if free is None or not _clobbered(avoid_units, free):
        return avoid_units
    actual = state.next_uses.lookahead(value).may_clobber
    fallback = _available_from_class(
        state.assigned_units,
        register_class,
        actual,
        state.ctx.cheaper_registers.get(register_class),
    )
    if fallback is not None and not _clobbered(actual, fallback):
        return actual
    return avoid_units


def _loop_local_clobbers(
    state: RegAllocState, clobbers: RegisterUnits
) -> RegisterUnits:
    """Of `clobbers`, those inside the loop being allocated.

    A value defined in a loop may take a register that is only clobbered
    after the loop is left: preserving it once at the exit costs less than
    the copy every iteration would make when its loop-carried successor,
    or the operand it is tied to, sits in that register. The loop entry
    counts survival the same way (`_loop_entry_clobbers()`), so the two
    choices agree on the register. Misc/pi counts in a loop with `sbb` and
    hands the count to `printf` in RSI once afterwards.
    """
    flow = state.ctx.flow
    if flow is None:
        return clobbers
    loop = flow.loops.node2loop.get(state.block)
    if loop is None:
        return clobbers
    return clobbers & state.ctx.loop_clobbers[loop]


def _argument_units(state: RegAllocState, result: Value) -> RegisterUnits:
    """The registers of the other arguments of blocks `result` feeds through
    an edge whose entry state is known already: a loop header's, from its
    back edge. Unless no-argument-homes, also those of a join whose entry
    state is not known yet, by the registers the loop header behind it
    holds their values in (_allocated_header_preferences())."""
    joins = (
        "no-argument-homes" not in state.ctx.experiments and state.ctx.flow is not None
    )
    units: RegisterUnits = 0
    for use in result.uses:
        if not isinstance(use, BlockEdgeOperand):
            continue
        dest = use.owner.dest
        boundary = state.ctx.entry_states.get(dest)
        if boundary is None:
            if joins and len(dest.ins) > 1:
                units |= _join_argument_units(state.ctx, dest, use.number)
            continue
        for number, argument in enumerate(dest.arguments):
            if number == use.number:
                continue
            register = boundary.register.get(argument)
            if register is not None:
                units |= register.register_units
    return units


def _join_argument_units(ctx: RegAllocContext, join: Block, skip: int) -> RegisterUnits:
    """The registers the loop header behind `join` holds the values of its
    arguments in, but for argument `skip`: the preferred register of each
    (its own once chosen, otherwise the header's heaviest)."""
    units: RegisterUnits = 0
    for number, argument in enumerate(join.arguments):
        if number == skip or not isinstance(argument.type, RegisterClassResult):
            continue
        register = ctx.join_preferences.get(argument)
        if register is None:
            hints = _allocated_header_preferences(ctx, argument)
            if hints:
                register = max(hints, key=lambda hint: hint.weight).register
        if register is not None:
            units |= register.register_units
    return units


def _free_beside_arguments(
    state: RegAllocState,
    result: Value,
    register_class: RegisterClass,
    avoid_units: RegisterUnits,
) -> Register | None:
    """A free register that is no other argument's, for a value that feeds
    a block argument but cannot have that argument's register.

    The edge copies the arguments' registers in parallel. Defined in the
    register of another argument, the value has to leave it before that
    argument is written; when that argument's value is still live in the
    register this one wants, the two form a cycle, and a swap of three moves
    replaces two. Shootout/lists walks a list with the previous and the
    current node as arguments and loads the next node into the previous
    one's register. A preference among free registers only: None leaves the
    choice to `_take_register()`.
    """
    units = _argument_units(state, result)
    if units == 0:
        return None
    register = _available_from_class(
        state.assigned_units,
        register_class,
        avoid_units | units,
        state.ctx.cheaper_registers.get(register_class),
    )
    if register is None or _clobbered(avoid_units | units, register):
        return None
    return register


def _operation_clobbers(operation: Operation) -> RegisterUnits:
    """The registers `operation` takes from a value living across it: those
    it clobbers and those it reads or writes as fixed operands."""
    clobbers = clobbered_register_units(operation)
    for constraint in operand_constraints(operation):
        if isinstance(constraint, FixedRegisterOperand):
            clobbers |= constraint.expected_register.register_units
    for result in operation.results:
        if isinstance(result.type, FixedRegisterResult):
            clobbers |= result.type.register.register_units
    return clobbers


def _clobbered(clobbered_units: RegisterUnits, register: Register) -> bool:
    register_units = register.register_units
    return (clobbered_units & register_units) != 0


def _available(assigned_units: RegisterUnits, register: Register) -> bool:
    register_units = register.register_units
    return (assigned_units & register_units) == 0


def _hold(state: RegAllocState, units: RegisterUnits) -> tuple[int, int]:
    """Keep every placement out of `units` until `_release()`, also out of
    those occupied now and those given up meanwhile. Returns what
    `_release()` restores; holds nest."""
    previous = state.held_units, state.held_free
    new = units & ~state.held_units
    free = new & ~state.assigned_units
    state.assigned_units |= free
    state.held_units |= new
    state.held_free |= free
    return previous


def _release(state: RegAllocState, previous: tuple[int, int]) -> None:
    held_units, held_free = previous
    state.assigned_units &= ~(state.held_free & ~held_free)
    state.held_units = held_units
    state.held_free = held_free


def _available_from_class(
    assigned_units: RegisterUnits,
    register_class: RegisterClass,
    avoid_units: RegisterUnits = 0,
    cheaper: tuple[RegisterClass, int] | None = None,
) -> Register | None:
    """Free register from `register_class`, preferring ones outside
    `avoid_units`; with `cheaper`, a subclass and a count, those of the
    subclass first while more than the count of them are free, and the
    others first once fewer are (RegAllocContext.cheaper_registers)."""
    fallback: Register | None = None
    order: Iterable[Register] = register_class
    if cheaper is not None:
        subclass, reserve = cheaper
        free = sum(1 for r in subclass if _available(assigned_units, r))
        if free <= reserve:
            order = (
                *(r for r in register_class if r not in subclass),
                *subclass,
            )
    for register in order:
        if not _available(assigned_units, register):
            continue
        if not _clobbered(avoid_units, register):
            return register
        if fallback is None:
            fallback = register
    return fallback


def _current_value(state: RegAllocState, value: Value) -> Value | None:
    """The value naming `value`'s register right now.

    Inside a block that may be a reload or rematerialization rather than the
    pre-regalloc value itself. None means the value is in its stack slot or can
    be rematerialized from its definition.
    """
    return state.current.get(_origin(state.ctx, value))


def duplicate_value(
    ctx: RegAllocContext,
    before: Operation,
    value: Value,
    register_class: RegisterClass | None = None,
) -> Value:
    """A new value with `value`'s contents in front of `before`, for a
    register of `register_class` (make_copy()): a copy, or the definition
    executed again where that is no dearer than a move (AS_CHEAP_AS_MOVE,
    LLVM's isAsCheapAsAMove). Recomputing does not read the register the
    value is in, so that one need not survive until here, and the zeroing
    `xor` a tied `setcc` result starts from turns into one more `mov $0`
    rather than a `mov` from another register. A class of smaller registers
    takes a copy of the part they hold: the definition would write all of
    the value."""
    original = _origin(ctx, value)
    owner = original.owner
    if (
        isinstance(owner, Operation)
        and owner.name.has_trait(AS_CHEAP_AS_MOVE)
        and _is_rematerializable(original)
        and not _narrower(original, register_class)
    ):
        return ctx.rematerialize(before, original)
    return ctx.make_copy(before, value, register_class)


def _narrower(value: Value, register_class: RegisterClass | None) -> bool:
    """Whether the registers of `register_class` are smaller than those of
    `value`'s class, and hold only a part of it."""
    constraint = value.type
    return (
        register_class is not None
        and isinstance(constraint, RegisterClassResult)
        and _class_units(register_class) < _class_units(constraint.register_class)
    )


@functools.cache
def _class_units(register_class: RegisterClass) -> int:
    """How many register units a register of `register_class` has: a YMM
    register those of the XMM register inside it and more."""
    return max(register.register_units.bit_count() for register in register_class)


def _read_copy_whole(operand: OpOperand, copy: Value) -> None:
    """Let `operand`, which read a part of a value, read all of `copy`
    where that holds just the part (a copy into a class of smaller
    registers, make_copy())."""
    constraint = operand_constraints(operand.owner)[operand.number]
    copy_type = copy.type
    if (
        isinstance(constraint, RegisterClassOperand)
        and constraint.subregister_index is not None
        and isinstance(copy_type, RegisterClassResult)
        and _class_units(copy_type.register_class)
        < _class_units(constraint.register_class)
    ):
        constraint.register_class = copy_type.register_class
        constraint.subregister_index = None


def _copy_value(
    state: RegAllocState,
    value: Value,
    insert_before: MIOperation,
    register_class: RegisterClass | None = None,
) -> Value:
    copy = duplicate_value(state.ctx, insert_before, value, register_class)
    if DEBUG:
        print(f"  {copy} = COPY {value}:${get_register(value)}")
    state.instructions_inserted = True
    return copy


def _stack_object(ctx: RegAllocContext, value: Value) -> StackObject:
    """The frame slot `value` spills to, created the first time it is asked for.

    Handing out the address does not fill the slot; the store that does is
    placed by _emit_deferred_spills().
    """
    stack_object = ctx.spill_infos.get(value)
    if stack_object is None:
        leader = ctx.spill_leader.get(value, value)
        stack_object = ctx.spill_infos.get(leader)
        if stack_object is None:
            # A slot as large as the largest of them (x86: a narrow value
            # sharing it with a wider one).
            stack_object = max(
                (
                    ctx.make_spill_slot(member)
                    for member in ctx.spill_groups.get(leader, (value,))
                ),
                key=_slot_size,
            )
            ctx.spill_infos[leader] = stack_object
        ctx.spill_infos[value] = stack_object
    return stack_object


def _slot_size(slot: StackObject) -> int:
    return slot.size_bytes


def _spill_value(
    state: RegAllocState, original: Value, before: Operation, reason: str = ""
) -> None:
    """Give up `original`'s register, noting that its slot has to be filled.

    `before` records where the value left the live set, not where the store
    goes: no instruction is emitted here. A value is defined once and never
    written again, so its bits are the same everywhere between the definition
    and any eviction, and _emit_deferred_spills() places the store once the
    whole function is allocated and every point that needs it is on record.

    Only an eviction that finds the slot still empty is recorded. Each point
    retains the actual SSA representative in a register there. If local
    preservation copies have moved it since, use the first preservation point,
    whose representative was still valid before those copies. A slot
    filled earlier still holds the right bits, and a rematerializable value
    needs no slot at all.
    """
    ctx = state.ctx
    value = state.current[original]
    register = state.register[original]
    rematerializable = _is_rematerializable(original)
    if not rematerializable:
        if original not in state.in_memory:
            point = state.preservation_points.get(original)
            stack_object = _stack_object(ctx, original)
            operations = before.block.operations
            index = operations.index(before)
            ctx.spill_points.setdefault(original, []).append(
                point
                if point is not None
                else SpillPoint(
                    before.block, operations[index - 1] if index else None, value
                )
            )
            if DEBUG:
                print(f"  Spilled {original} to {stack_object}")
        state.in_memory.add(original)
    elif DEBUG:
        print(f"  Dropped rematerializable {original}")
    _free_register(state, value, register, reason)


def _restore_value(
    state: RegAllocState, original: Value, before: Operation, register: Register
) -> Value:
    """Restore `original` into `register` as a new value."""
    ctx = state.ctx
    if _is_rematerializable(original):
        reloaded = ctx.rematerialize(before, original)
        action = "Rematerialized"
    else:
        stack_object = ctx.spill_infos[original]
        reloaded = ctx.reload(before, stack_object)
        ctx.local_reloads[reloaded] = stack_object
        action = "Reloaded"
    _stand_in(ctx, reloaded, original)
    _assign_register(state, reloaded, register, " (reload)")
    state.instructions_inserted = True
    if DEBUG:
        print(f"  {action} {original} into {reloaded}:${register.name}")
    return reloaded


def _register_occupant(state: RegAllocState, register: Register) -> Value | None:
    """The one value whose eviction frees `register`: the only value on any
    of its units. It may hold the whole register, a part of it (a 128-bit
    value in the XMM register inside a YMM one) or more (a 256-bit value
    when an XMM register is wanted)."""
    occupant: Value | None = None
    for unit_index in _iter_bits(register.register_units):
        value = state.regunit2value.get(unit_index)
        if value is None:
            continue
        if occupant is None:
            occupant = value
        elif occupant is not value:
            return None
    return occupant


def _register_occupants(state: RegAllocState, register: Register) -> ValueSet:
    """Values occupying any unit of `register`, including aliasing registers."""
    return {
        value
        for unit_index in _iter_bits(register.register_units)
        if (value := state.regunit2value.get(unit_index)) is not None
    }


def _next_use_distance(next_uses: FlowCursor, value: Value) -> int:
    return next_uses.lookahead(value).distance


def _doomed(state: RegAllocState, value: Value) -> bool:
    """A straight-line clobber will evict this register before its next use."""
    ahead = state.next_uses.lookahead(value)
    return _clobbered(ahead.local_before_use, state.register[value])


def _weight(ctx: RegAllocContext, block: Block) -> float:
    return 1.0 if ctx.frequencies is None else ctx.frequencies.bounded_weight(block)


def _loop_reads(ctx: RegAllocContext, loop: Loop[Block], value: Value) -> bool:
    sites = ctx.loop_read_positions.get(value)
    return sites is not None and ctx.loop_members[loop].has_occurrence(sites)


def _prepare_loop_costs(
    ctx: RegAllocContext, pressure: RegisterPressure | None
) -> None:
    """Cache loop regions, their peak register demand per bank, as libfirm's
    beloopana measures it, and the cost of rebuilding an invariant at entry.

    A spilled invariant expected in a register at the loop header must be
    recreated on backedges even if its next instruction use is conditional.
    That register obligation can cost more than the nearest actual use. It
    only exists for a value the loop reads where it could use the register as
    it is (_reads_in_place()); the others are rebuilt where they are needed.
    """
    assert ctx.flow is not None
    root = ctx.flow.loops.root
    ctx.loop_members = loop_regions(root)
    # Index reads once. An interval query replaces a set of all values read
    # by each loop, which would repeat the inner loops' reads at every level.
    block_clobbers: dict[Block, RegisterUnits] = {}
    calling_blocks: set[Block] = set()
    for index, block in enumerate(ctx.loop_members[root]):
        clobbers = 0
        reads: ValueSet = set()
        for operation in block.operations:
            clobbers |= _operation_clobbers(operation)
            if operation.name.has_trait(IS_CALL):
                calling_blocks.add(block)
            reads.update(operand.value for operand in operation.operands)
        reads.update(operand.value for edge in block.outs for operand in edge.operands)
        block_clobbers[block] = clobbers
        for value in reads:
            ctx.loop_read_positions.setdefault(value, []).append(index)

    for loop in ctx.loop_members:
        # Fold each child summary into its parent. Each operation and each
        # block's register pressure contribute to just one direct summary.
        clobbers = 0
        for member in loop.members:
            if isinstance(member, Loop):
                clobbers |= ctx.loop_clobbers[member]
                if member in ctx.calling_loops:
                    ctx.calling_loops.add(loop)
            else:
                clobbers |= block_clobbers[member]
                if member in calling_blocks:
                    ctx.calling_loops.add(loop)
        ctx.loop_clobbers[loop] = clobbers
        if loop is not root and pressure is not None:
            ctx.loop_pressure[loop] = {
                bank.name: max(
                    ctx.loop_pressure[member][bank.name]
                    if isinstance(member, Loop)
                    else pressure.blocks[member][bank.name].count
                    for member in loop.members
                )
                for bank in ctx.pressure_banks
            }

    # Once the outer loops' summaries are known too (_has_room()), and inner
    # loops first: a value's first loop is the innermost one around it.
    for loop, members in ctx.loop_members.items():
        if loop is root:
            continue
        header = loop.members[0]
        assert isinstance(header, Block)
        for value in ctx.liveness[header].live_in:
            if not _is_rematerializable(value) or value_block(value) in members:
                continue
            if _reads_in_place(ctx, value, loop):
                ctx.loop_rematerialization.setdefault(value, {})[loop] = _weight(
                    ctx, header
                )


def _reads_in_place(ctx: RegAllocContext, value: Value, loop: Loop[Block]) -> bool:
    """Whether `loop` reads `value` where it could use its register as it is.

    A read in a fixed register, a tied one that the instruction overwrites,
    and an edge operand feeding a block argument need a copy anyway, which
    recreating the constant in their place costs no more instructions than.
    Those do not make keeping it in a register through the loop worthwhile,
    but for a tied read of a value whose copy is cheaper (`copy_cheaper`)
    where the loop's peak demand leaves its bank a register for it: the
    saving is in bytes, too little to spill another value for.
    """
    cheaper = ctx.copy_cheaper(value) and _has_room(ctx, value, loop)
    members = ctx.loop_members[loop]
    for use in value.uses:
        if not isinstance(use, OpOperand) or use.owner.block not in members:
            continue
        constraint = operand_constraints(use.owner)[use.number]
        if isinstance(constraint, RegisterClassOperand) and (
            constraint.tied_to is None or cheaper
        ):
            return True
    return False


def _has_room(ctx: RegAllocContext, value: Value, loop: Loop[Block]) -> bool:
    """Whether the registers of `value`'s bank hold the peak demand of `loop`,
    which counts `value` if it lives through the loop, but for the values
    that live through the outermost loop around it unread: those give up a
    register for a store before it and a reload after, at most, such as the
    callee-saved registers, pushed and popped once per call, and constants
    of later code."""
    peak = ctx.loop_pressure.get(loop)
    if peak is None:
        return False
    outermost = ctx.outermost_loops[loop]
    header = loop.members[0]
    assert isinstance(header, Block)
    passing = [
        live
        for live in ctx.liveness[header].live_in
        if not _loop_reads(ctx, outermost, live)
    ]
    return all(
        peak[bank.name] - sum(1 for live in passing if bank.domain(live.type))
        <= len(bank.registers)
        for bank in ctx.pressure_banks
        if bank.domain(value.type)
    )


def _rematerialization_cost(state: RegAllocState, value: Value) -> float:
    cost = state.next_uses.lookahead(value).use_weight
    for loop, weight in state.ctx.loop_rematerialization.get(value, {}).items():
        if (
            state.block is value_block(value)
            or state.block in state.ctx.loop_members[loop]
        ):
            cost = max(cost, weight)
    return cost


def _spill_store_cost(state: RegAllocState, value: Value) -> float:
    """The weighted store that spilling `value` adds: none for a value with a
    valid stack copy, otherwise one at its definition or here, whichever is
    colder. Not for rematerializable values."""
    if value in state.in_memory:
        return 0.0
    return min(
        _weight(state.ctx, value_block(value)),
        _weight(state.ctx, state.block),
    )


def _spill_restore_cost(state: RegAllocState, value: Value) -> float:
    """Additional work until the next restore, in weighted instruction units.

    A stack copy removes the store; a constant needs only rematerialization.
    Callee-save entry values participate in this calculation like any other
    value. Unlike eviction ranking, this includes the cost of spilling for
    an imminent clobber, which a preservation copy might avoid.
    """
    ahead = state.next_uses.lookahead(value)
    if _is_rematerializable(value):
        return _rematerialization_cost(state, value)
    return 2.0 * (_spill_store_cost(state, value) + ahead.use_weight)


def _evict_register(
    state: RegAllocState,
    register_class: RegisterClass,
    before: Operation,
    keep: ValueSet,
    avoid_units: RegisterUnits = 0,
    farther_than: int = -1,
    loop: Loop[Block] | None = None,
) -> Register | None:
    """Free a register in `register_class` by spilling whoever holds it.

    Prefer an inevitable eviction, then values defined outside the loop and
    unused in it. Rank the remaining choices by their store plus their
    restores per instruction of next-use distance (_two_part_cost()), or under
    legacy-evict by their whole store and restore cost with the distance
    breaking ties. An inevitable eviction is free to make early, although a
    preservation copy may avoid it altogether. `loop` can describe an
    invariant's future loop while its definition is being allocated in a
    preheader.
    `farther_than` narrows that to values used further away than the one asking,
    for callers that would rather not evict at all than evict something needed
    sooner than what they are placing.
    """
    victim: Value | None = None
    victim_register: Register | None = None
    victim_key: tuple[bool, bool, float, int] | None = None
    if loop is None and state.ctx.flow is not None:
        loop = state.ctx.flow.loops.node2loop[state.block]
    for register in register_class:
        if _clobbered(avoid_units | state.held_units, register):
            continue
        occupant = _register_occupant(state, register)
        if occupant is None or occupant in keep:
            continue
        distance = _next_use_distance(state.next_uses, occupant)
        doomed = _doomed(state, occupant)
        if not doomed and distance <= farther_than:
            continue
        dormant = (
            loop is not None
            and loop.depth > 0
            and not _loop_reads(state.ctx, loop, occupant)
            and occupant not in state.ctx.demoted_arguments
            and value_block(occupant) not in state.ctx.loop_members[loop]
        )
        if doomed:
            cost = 0.0
        elif "legacy-evict" in state.ctx.experiments:
            cost = _spill_restore_cost(state, occupant)
        else:
            cost = _two_part_cost(state, occupant, distance)
        key = (doomed, dormant, -cost, distance)
        if victim_key is None or key > victim_key:
            victim = occupant
            victim_register = register
            victim_key = key
    if victim is None:
        return None
    assert victim_register is not None
    _spill_value(state, victim, before, " (evicted)")
    return victim_register


def _two_part_cost(state: RegAllocState, value: Value, distance: int) -> float:
    """Eviction cost: the store in full, since it is paid once whatever
    comes next, and the restores per instruction of distance to the next use,
    as LLVM divides a live range's spill weight by its size: a nearer use
    wants the register back sooner, and another eviction follows.

    A value with a valid stack copy thus costs only its restores' density,
    and a value without one cannot become cheaper than its store by waiting
    long. Ranking by the whole cost instead makes a value that was reloaded
    once the cheapest victim of every later eviction, reloaded before each
    of its reads (doc/regalloc_ideas.md); dividing all of it by the distance
    spreads a store that is paid at the eviction, every round in a loop.

    A constant's rematerialization, its loop weight included, is divided
    like a restore: pricing a loop's recreation in full turns out other
    values of that loop instead, which cost more. A value that only waits
    for the return, the caller's value in a callee-saved register, pays its
    store at its definition, the entry, even where the evicting block is
    colder: every path to a return needs its slot, so the save lands on the
    hot paths into the function whatever block evicts it. Its restores stay
    spread like any other value's; counting them in full, too, ranks it on
    another scale than the values it competes with.

    The distance divides without its loop exit penalties, the instructions
    alone: a use beyond a loop exit is otherwise a million instructions off,
    and every value read next in the hot loop after a cold block looks free
    to restore there."""
    if distance < NO_NEXT_USE:
        distance %= LOOP_EXIT_PENALTY
    if _is_rematerializable(value):
        return _rematerialization_cost(state, value) / max(distance, 1)
    ahead = state.next_uses.lookahead(value)
    if value not in state.in_memory and _waits_for_return(value):
        store = _weight(state.ctx, value_block(value))
    else:
        store = _spill_store_cost(state, value)
    return 2.0 * (store + ahead.use_weight / max(distance, 1))


def _waits_for_return(value: Value) -> bool:
    """Whether `value` is an argument of the entry block that nothing reads
    but the edges into the exit: the caller's value in a callee-saved
    register, which the function keeps or restores for its return.

    Turning it out costs a store on the way in and a restore on every way
    out, a push and a pop once frame layout is done, however far away the
    return is, also on the paths that return early without needing the
    register.
    """
    if not isinstance(value.owner, Block) or value.owner.ins:
        return False
    return all(
        isinstance(use, BlockEdgeOperand) and not use.owner.dest.outs
        for use in value.uses
    )


def _take_register(
    state: RegAllocState,
    register_class: RegisterClass,
    before: Operation,
    keep: ValueSet,
    avoid_units: RegisterUnits = 0,
    distance: int = 0,
    loop: Loop[Block] | None = None,
) -> Register:
    """A register from `register_class`, spilling someone out of one if needed.

    `distance` is how far off the next use of whatever is being placed is, which
    decides who is worth turning out for it.
    """
    available = _available_from_class(
        state.assigned_units,
        register_class,
        avoid_units,
        state.ctx.cheaper_registers.get(register_class),
    )
    if available is not None and not _clobbered(avoid_units, available):
        return available
    if avoid_units != 0:
        # Only registers clobbered later are free. Taking one can cost a spill
        # around a call, or a copy into a surviving phi register. Evicting a
        # value that is needed later out of one it may keep is the cheaper
        # trade: it pays for itself once and leaves this value in a register
        # throughout.
        register = _evict_register(
            state,
            register_class,
            before,
            keep,
            avoid_units,
            farther_than=distance,
            loop=loop,
        )
        if register is not None:
            return register
    if available is not None:
        return available
    register = _evict_register(state, register_class, before, keep, avoid_units)
    if register is None and avoid_units != 0:
        # Better to spill around the call than to fail; _check_call_crossing()
        # is what makes sure we never quietly leave a value in a trashed
        # register instead.
        register = _evict_register(state, register_class, before, keep)
    if register is None:
        raise NoRegisterError(register_class, before)
    return register


def _try_preserve(
    state: RegAllocState,
    original: Value,
    before: Operation,
    preferred: Register | None = None,
) -> bool:
    """Move a live value to a surviving register at an actual conflict.

    Free registers are the candidates; only at a call, `_exchange_entry_value()`
    may spill a caller's value waiting in a surviving register for the return
    to make room. The new representative can cross blocks.
    Operand locations remain intact for this instruction; future uses remap
    through `current`. Include dead inputs and unused outputs in the exclusion
    mask: they can have been freed in the allocation state already.
    """
    ctx = state.ctx
    if _is_rematerializable(original):
        return False
    current = state.current[original]
    register_class = ctx.copy_register_class(current)
    if register_class is None or _weight(ctx, state.block) >= _spill_restore_cost(
        state, original
    ):
        return False
    forbidden = ctx.unallocatable_units | clobbered_register_units(before)
    for constraint in operand_constraints(before):
        if isinstance(constraint, FixedRegisterOperand):
            forbidden |= constraint.expected_register.register_units
    for value in (*[operand.value for operand in before.operands], *before.results):
        register = assigned_register(value)
        if register is not None:
            forbidden |= register.register_units
    if preferred is not None:
        register = preferred
        if register not in register_class or not _available(
            forbidden | state.assigned_units, register
        ):
            return False
    else:
        register = _available_from_class(
            forbidden | state.assigned_units,
            register_class,
            _avoid_units(state, original),
            ctx.cheaper_registers.get(register_class),
        )
        if register is None and before in ctx.call_positions:
            register = _exchange_entry_value(
                state, original, before, register_class, forbidden
            )
    if register is None:
        return False
    # Later stores must not read the original register after it has been reused.
    # Remember the point before inserting the copy, without yet requiring a slot.
    if original not in state.in_memory:
        operations = before.block.operations
        index = operations.index(before)
        state.preservation_points.setdefault(
            original,
            SpillPoint(before.block, operations[index - 1] if index else None, current),
        )
    saved = _copy_value(state, current, before)
    assert isinstance(saved.owner, Operation)
    _stand_in(ctx, saved, original)
    _free_register(state, current, state.register[original], " (preserved)")
    _assign_register(state, saved, register, " (preserved)")
    return True


def _exchange_entry_value(
    state: RegAllocState,
    original: Value,
    before: Operation,
    register_class: RegisterClass,
    forbidden: RegisterUnits,
) -> Register | None:
    """A surviving register for `original` at the call `before`, made by
    spilling the caller's value that waits in it for the return
    (_waits_for_return()), if that is cheaper than spilling `original`.

    Spilling `original` costs its store and a reload after this call and
    each later one in this block that `original` is read after, in a
    register, before another call comes (_later_call_reloads()); under
    call-exchange, after the later calls in the blocks reachable from it as
    well, whatever reads it (_call_reloads()). The exchange
    costs the copy, the entry value's store, if it has no valid slot yet,
    and its restore on the way out, at the weight of the block the save
    lands in (_save_block()): shrink-wrapping sets the save up where the
    frame's users begin, and reconciliation restores the entry value on the
    paths through there only. A tie goes to
    the exchange, which is shorter. The first register in the class's order
    that pays goes, as free registers are taken in that order: on x86 that
    keeps RBP and R13, which need a displacement byte as address bases, for
    last. call-exchange-bytes counts a store or
    reload as five bytes, a copy as three and a push or pop as one and a
    half.
    """
    ctx = state.ctx
    copy_weight = _weight(ctx, state.block)
    by_bytes = "call-exchange-bytes" in ctx.experiments
    local = not ({"call-exchange", "call-exchange-bytes"} & ctx.experiments)
    access, move, save = (5.0, 3.0, 1.5) if by_bytes else (1.0, 1.0, 1.0)
    benefit = access * (
        _spill_store_cost(state, original)
        + _later_call_reloads(state, original, before, local=local)
    )
    for register in register_class:
        if _clobbered(forbidden, register):
            continue
        victim = _register_occupant(state, register)
        if victim is None or not _waits_for_return(victim):
            continue
        if not _available(
            state.assigned_units & ~state.register[victim].register_units, register
        ):
            continue
        save_weight = _weight(ctx, _save_block(state, victim))
        stored = victim in state.in_memory
        cost = move * copy_weight + save * save_weight * (1.0 if stored else 2.0)
        if DEBUG:
            print(f"  Call exchange {original} for {victim}: {cost} <= {benefit}")
        if cost <= benefit:
            _spill_value(state, victim, before, " (call exchange)")
            return register
    return None


def _save_block(state: RegAllocState, victim: Value) -> Block:
    """Where the save of the caller's value `victim` lands if it is spilled
    here: the nearest common dominator of this block and its other spill
    points, outside every loop, as stores of a value are placed above their
    points and shrink-wrapping keeps the frame setup out of loops."""
    ctx = state.ctx
    assert ctx.dominators is not None and ctx.flow is not None
    block = state.block
    for point in ctx.spill_points.get(victim, ()):
        block = ctx.dominators.nearest_common_dominator(block, point.block)
    loop = ctx.flow.loops.node2loop[block]
    if loop.depth == 0:
        return block
    header = ctx.outermost_loops[loop].members[0]
    assert isinstance(header, Block)
    above = ctx.dominators.immediate_dominator(header)
    return header if above is None else above


def _later_call_reloads(
    state: RegAllocState, value: Value, before: Operation, *, local: bool = False
) -> float:
    """The weights of the calls from `before` on, in its block and the blocks
    reachable from it, after which `value` would be reloaded; with `local`,
    in its block only, which every path through the call runs, and as often
    as a read that needs the value in a register follows them: a reload that
    folds into its reader, or one into a register that a copy from the
    callee-saved register would fill as well, is no instruction the
    exchange saves, nor is one on a path that seldom reads the value
    (_reads_before_call())."""
    ctx = state.ctx
    position = ctx.call_positions[before]
    origin = _origin(ctx, value)
    total = 0.0
    if local:
        records = ctx.call_reloads.get(state.block, {}).get(origin, ())
        for index, _, in_register in records:
            if index < position:
                break
            total += in_register
        return total
    reachable = ctx.reachable[state.block]
    for block, values in ctx.call_reloads.items():
        follows = reachable >> ctx.block_indices[block] & 1
        if not follows and block is not state.block:
            continue
        for index, weight, _ in values.get(origin, ()):
            if follows or index >= position:
                total += weight
    return total


def _call_reloads(
    tree: DominatorTree[Block], ctx: RegAllocContext, function: MIFunction
) -> None:
    """For the exchange at calls: record, for every value, the calls it
    lives across and is read after before any other call, on some path,
    which a spilled value would be reloaded after. Edge operands are reads
    at the end of their block. Also note the blocks a call follows, found
    back from the calls."""
    ctx.dominators = tree
    blocks = list(function.blocks)
    if not any(
        operation.name.has_trait(IS_CALL)
        for block in blocks
        for operation in block.operations
    ):
        return
    entries: dict[Block, tuple[set[Value], dict[Value, float]]] = {
        block: (set(), {}) for block in blocks
    }
    order = list(reversed(_cfg_rpo(function.entry())))
    local_reads = {
        block: _reads_before_call(ctx, block, entries, None) for block in order
    }
    # A call cuts off every successor read. For the other blocks, successor
    # reads survive unless a definition in this block shadows them.
    definitions = {
        block: {
            *block.arguments,
            *(result for op in block.operations for result in op.results),
        }
        for block in order
        if not any(op.name.has_trait(IS_CALL) for op in block.operations)
    }
    # The weights converge only in the limit around a loop; the sets of
    # values do not depend on them.
    for _ in range(_CALL_RELOAD_ROUNDS):
        changed = False
        for block in order:
            local, local_weights = local_reads[block]
            defined = definitions.get(block)
            if defined is None:
                reads = local, local_weights
            else:
                incoming, weights = _successor_reload_reads(ctx, block, entries)
                incoming.difference_update(defined)
                incoming.update(local)
                weights = {
                    value: weight
                    for value, weight in weights.items()
                    if value not in defined
                }
                weights.update(local_weights)
                reads = incoming, weights
            old_reads, old_weights = entries[block]
            if reads[0] != old_reads or any(
                abs(weight - old_weights.get(value, 0.0)) > 1e-6 * (1.0 + weight)
                for value, weight in reads[1].items()
            ):
                changed = True
            entries[block] = reads
        if not changed:
            break
    for block in blocks:
        records: dict[Value, list[tuple[int, float, float]]] = {}
        _reads_before_call(ctx, block, entries, records)
        if records:
            ctx.call_reloads[block] = records
    calls_ahead = {operation.block for operation in ctx.call_positions}
    pending = list(calls_ahead)
    while pending:
        for edge in pending.pop().ins:
            if edge.source not in calls_ahead:
                calls_ahead.add(edge.source)
                pending.append(edge.source)
    ctx.calls_ahead = calls_ahead
    if {"call-exchange", "call-exchange-bytes"} & ctx.experiments:
        _reachable_blocks(ctx, blocks, order)


def _reachable_blocks(
    ctx: RegAllocContext, blocks: list[Block], order: list[Block]
) -> None:
    """Fill `ctx.reachable`, for `_later_call_reloads()` under the
    call-exchange experiments: a set as large as the function for each
    block, iterated to a fixed point in postorder `order`."""
    ctx.block_indices = {block: index for index, block in enumerate(blocks)}
    reachable = dict.fromkeys(blocks, 0)
    changed = True
    while changed:
        changed = False
        for block in order:
            bits = 0
            for edge in block.outs:
                bits |= reachable[edge.dest] | 1 << ctx.block_indices[edge.dest]
            if bits != reachable[block]:
                reachable[block] = bits
                changed = True
    ctx.reachable = reachable


# Rounds of _call_reloads() at most, for the reload weights around loops.
_CALL_RELOAD_ROUNDS = 16


def _successor_reload_reads(
    ctx: RegAllocContext,
    block: Block,
    entries: dict[Block, tuple[set[Value], dict[Value, float]]],
) -> tuple[set[Value], dict[Value, float]]:
    reads: set[Value] = set()
    in_register: dict[Value, float] = {}
    weight = _weight(ctx, block)
    for edge in block.outs:
        later, later_in_register = entries[edge.dest]
        reads |= later
        dest_weight = _weight(ctx, edge.dest)
        share = _edge_weight(ctx, edge) / dest_weight if dest_weight > 0 else 0.0
        for value, reload_weight in later_in_register.items():
            in_register[value] = in_register.get(value, 0.0) + reload_weight * share
    for value, reload_weight in in_register.items():
        in_register[value] = min(reload_weight, weight)
    return reads, in_register


def _reads_before_call(
    ctx: RegAllocContext,
    block: Block,
    entries: dict[Block, tuple[set[Value], dict[Value, float]]],
    record: dict[Value, list[tuple[int, float, float]]] | None,
) -> tuple[set[Value], dict[Value, float]]:
    """The values read in `block`, or in a block after it, before any call,
    from the block's start, and for those with a read that needs the value
    in a register, how often a reload for it would run; with `record`, note
    each call's reloads.

    A read needs the register unless it is an edge operand, a fixed-register
    or tied operand, which take a copy where they do not take the reload,
    or an operand the target folds a reload into (`folds_reload`). The
    reload runs at the first such read on each path: in this block at its
    weight, after it as often as the successors' reloads run through the
    edges from here."""
    reads: set[Value]
    in_register: dict[Value, float]
    reads, in_register = _successor_reload_reads(ctx, block, entries)
    weight = _weight(ctx, block)
    for edge in block.outs:
        reads.update(operand.value for operand in edge.operands)
    operations = block.operations
    for index in range(len(operations) - 1, -1, -1):
        operation = operations[index]
        reads.difference_update(operation.results)
        for result in operation.results:
            in_register.pop(result, None)
        if operation.name.has_trait(IS_CALL):
            if record is not None:
                ctx.call_positions[operation] = index
                for value in reads:
                    record.setdefault(value, []).append(
                        (index, weight, in_register.get(value, 0.0))
                    )
            reads = set()
            in_register = {}
        constraints = operand_constraints(operation)
        for operand in operation.operands:
            reads.add(operand.value)
            constraint = constraints[operand.number]
            if (
                isinstance(constraint, RegisterClassOperand)
                and constraint.tied_to is None
                and not ctx.folds_reload(operation, operand.number)
            ):
                in_register[operand.value] = weight
    reads.difference_update(block.arguments)
    for argument in block.arguments:
        in_register.pop(argument, None)
    return reads, in_register


def _displace_register(
    state: RegAllocState,
    register: Register,
    before: Operation,
    pinned: ValueSet = frozenset(),  # ty: ignore[invalid-parameter-default]
) -> None:
    """Empty `register`, whatever is in it, because something needs exactly it."""
    regunit2value = state.regunit2value
    for unit_index in _iter_bits(register.register_units):
        value = regunit2value.get(unit_index)
        if value is None:
            continue
        assert value not in pinned, (
            f"${register.name} is needed by this operation and holds "
            f"{value}, which it also reads"
        )
        if not _try_preserve(state, value, before):
            _spill_value(state, value, before, " (displaced)")


def _maybe_free_unused_value(state: RegAllocState, value: Value) -> None:
    if value.uses:
        return
    if value in state.ctx.liveness[state.block].live_out:
        # No uses left in the IR, but the value still has to reach a successor:
        # the operand that fed a block argument is removed when the argument is
        # demoted to memory, and the store happens at the edge.
        return
    value_type = value.type
    if isinstance(value_type, FixedRegisterResult):
        assigned_register = value_type.register
        if assigned_register in state.ctx.unallocatable_modeled:
            return
    elif isinstance(value_type, RegisterClassResult):
        assigned_register = value_type.register
    else:
        return
    _free_register(state, value, assigned_register, " (no uses)")


def _spill_across_call(state: RegAllocState, operation: MIOperation) -> None:
    """Get everything that outlives a call out of the registers it trashes.

    _avoid_units() keeps such values in callee-saved registers to begin with,
    and that is much the better answer, but it cannot always win: there may be
    no callee-saved register left, and a value the calling convention pinned --
    an incoming argument in RSI, say -- was never free to move. Storing it
    before the call and restoring it at its next use always works.
    """
    clobbered = clobbered_register_units(operation)
    # What the operation defines is not at risk from it, and everything else
    # still holding a register here is live past it -- a dead value's register
    # was freed at its last use.
    defined = {_origin(state.ctx, result) for result in operation.results}
    at_risk = [
        value
        for value, register in state.register.items()
        if value not in defined and _clobbered(clobbered, register)
    ]
    for value in at_risk:
        # The store goes in front of the call, so an operand of the call itself
        # still reads the register it was put in.
        if not _try_preserve(state, value, operation):
            _spill_value(state, value, operation, " (across call)")


def _remap_operand(
    state: RegAllocState, operand: OpOperand
) -> tuple[Value, Register | None]:
    """Point `operand` at the value that holds it in a register right now.

    Mutates the operand if the current holder differs from the original value.
    The register is None for a state value, which has none, and for a value
    that currently exists only in its stack slot or defining recipe.
    """
    operand_value = operand.value
    value_type = operand_value.type
    if value_type is type_state:
        return operand_value, None
    if (
        isinstance(value_type, FixedRegisterResult)
        and value_type.register in state.ctx.unallocatable_modeled
    ):
        # Never allocated, so never moved: the stack pointer a dynamic
        # alloca subtracts from is where its definition put it.
        return operand_value, value_type.register
    current_value = _current_value(state, operand_value)
    if current_value is None:
        return operand_value, None
    if current_value is not operand_value:
        operand.set(current_value)
    return current_value, get_register(current_value)


def _duplicate_fixed_operands(
    operands: list[OpOperand],
    constraints: list[OperandConstraintType | None],
    num_constraints: int,
    last_uses: set[OpOperand],
) -> list[tuple[OpOperand, OpOperand]]:
    """The operands that read a fixed register an earlier operand reads too,
    each with that earlier one: a tail jump whose target is also an argument.

    Both read the same value, so only the earlier one is placed: the later is
    cleared, its last use passes to the earlier, and the caller gives it the
    value the earlier one ends up with."""
    first: dict[Register, OpOperand] = {}
    duplicates: list[tuple[OpOperand, OpOperand]] = []
    for index in range(num_constraints):
        constraint = constraints[index]
        if not isinstance(constraint, FixedRegisterOperand):
            continue
        operand = operands[index]
        earlier = first.setdefault(constraint.expected_register, operand)
        if earlier is operand or earlier.value is not operand.value:
            continue
        if operand in last_uses:
            last_uses.discard(operand)
            last_uses.add(earlier)
        operand.clear()
        duplicates.append((operand, earlier))
    return duplicates


def _pin_fixed_and_tied(
    state: RegAllocState,
    operation: MIOperation,
    operands: list[OpOperand],
    results: list[Value],
    constraints: list[OperandConstraintType | None],
    num_constraints: int,
    pinned: ValueSet,
    last_uses: set[OpOperand],
    early_fixed_ties: dict[int, Register],
    exclusive_units: RegisterUnits,
    fixed_result_units: RegisterUnits,
) -> None:
    """Pass 1: Pin fixed registers and tied operands.

    No class operand stays in `exclusive_units`, and no tied one in
    `fixed_result_units` either, where the result would be displaced."""
    next_uses = state.next_uses
    fixed_units = 0
    tie_units = exclusive_units | fixed_result_units
    # The copies this pass makes into fixed registers: values of their own,
    # which read no other operand's register.
    fixed_copies: set[Value] = set()
    indices: Iterable[int] = range(num_constraints)
    if early_fixed_ties:
        # Fix the early-tied homes before choosing registers for any
        # class-constrained ties using the same value.
        indices = (
            *early_fixed_ties,
            *(i for i in indices if i not in early_fixed_ties),
        )
    for index in indices:
        operand = operands[index]
        constraint = constraints[index]
        if isinstance(constraint, StateType):
            continue
        operand_value = operand.value
        if operand_value is INVALID_VALUE:
            continue  # Another operand's duplicate.
        if is_arbitrary(operand_value):
            # Left to pass 2, which places a tied result.
            continue
        current_value, current_register = _remap_operand(state, operand)

        if isinstance(constraint, FixedRegisterOperand):
            expected_register = constraint.expected_register
            if current_register is expected_register:
                fixed_units |= expected_register.register_units
                continue
            if not _available(state.assigned_units, expected_register):
                if expected_register in state.ctx.unallocatable_modeled:
                    continue
                # Fixed inputs form a parallel assignment, including DIV's
                # implicit RAX/RDX inputs, not just call arguments. Preserve
                # a source occupying another input's destination; its operand
                # will remap or reload it when its own turn comes.
                occupants = _register_occupants(state, expected_register)
                if occupants & pinned:
                    assert not fixed_units & expected_register.register_units
                    for occupant in sorted(
                        occupants & pinned, key=state.ctx.value_order.__getitem__
                    ):
                        if not _try_preserve(state, occupant, operation):
                            _spill_value(
                                state, occupant, operation, " (fixed input permutation)"
                            )
                _displace_register(
                    state, expected_register, operation, pinned - {operand_value}
                )
                assert _available(state.assigned_units, expected_register)
            if current_register is None:
                original = _origin(state.ctx, operand_value)
                reloaded = _restore_value(state, original, operation, expected_register)
                operand.set(reloaded)
                fixed_units |= expected_register.register_units
                continue
            copy = _copy_value(state, current_value, insert_before=operation)
            if operand in last_uses:
                # By origin: an operand not visited yet, as one ahead of an
                # early fixed tie that went first, still names the value as
                # it was before a rename.
                origin = _origin(state.ctx, current_value)
                remaining = [
                    other
                    for other in operands
                    if other is not operand
                    and other.value is not INVALID_VALUE
                    and other.value not in fixed_copies
                    and other.value.type is not type_state
                    and _origin(state.ctx, other.value) is origin
                ]
                if remaining:
                    # Another operand reads the value too: duplicated
                    # arguments, or a register operand. It dies at the
                    # instruction, not at this copy; transfer its last-use
                    # marker there, so its register stays until then.
                    last_uses.add(remaining[-1])
                else:
                    _free_register(
                        state, current_value, current_register, " (last use)"
                    )
            operand.set(copy)
            fixed_copies.add(copy)
            _assign_register(state, copy, expected_register)
            # A value of its own, so a later operand's reload must not
            # turn it out (DIV's divisor, reloaded next to its RDX input).
            pinned.add(copy)
            last_uses.add(operand)
            fixed_units |= expected_register.register_units
            # TODO: remember that this copy exists, could potentially
            # re-use it for other things and not immediate free on the op.
            continue

        if isinstance(constraint, RegisterClassOperand):
            tied_to = constraint.tied_to
            if tied_to is None:
                continue
            last_use = operand in last_uses

            # TODO: reload if necessary?

            # Decide early on register for tied result.
            tied_result = results[tied_to]
            tied_constraint = tied_result.type
            assert isinstance(tied_constraint, RegisterClassResult)
            # The tied result inherits this operand's register, so a result
            # living across a call constrains where the operand may sit too.
            tied_avoid_units = _avoid_units(
                state, tied_result
            ) | _tied_chain_avoid_units(state, tied_result)
            local_avoid_units = _loop_local_clobbers(state, tied_avoid_units)
            desired_register, desired_weight = _desire(state, tied_result)
            if desired_register is not None and _clobbered(
                local_avoid_units | tie_units, desired_register
            ):
                desired_register = None
            # Commute when the other operand's register suits the tied result
            # better: it holds the desired register, or it dies here and can
            # simply be overwritten where this operand would need a copy.
            # Also when this operand lives on and the other is a constant in
            # no register: rebuilt in the result's register, it needs no copy.
            # Or a value that dies here and is only in its slot: it has to be
            # reloaded anyway, and reloaded into the result's register, it
            # needs no copy either.
            commuted = False
            rebuilt = False
            for commutation_info in _commutations(
                state, operation, index, desired_register, last_uses
            ):
                other: int | None
                if commutation_info.index0 == index:
                    other = commutation_info.index1
                elif commutation_info.index1 == index:
                    other = commutation_info.index0
                else:
                    other = None
                if other is not None:
                    other_operand = operands[other]
                    other_value = other_operand.value
                    assert isinstance(other_value, Value)
                    other_current = _current_value(state, other_value)
                    other_register = (
                        None if other_current is None else get_register(other_current)
                    )
                    # Both operands the same value: there is nothing to swap.
                    same = _origin(state.ctx, other_value) is _origin(
                        state.ctx, operand_value
                    )
                    if (not same and other_operand in last_uses) and (
                        other_register is desired_register
                        or (
                            not (
                                last_use
                                and _tie_coalesces(
                                    state,
                                    tied_constraint,
                                    local_avoid_units,
                                    current_register,
                                    desired_register,
                                    desired_weight,
                                )
                            )
                            and _tie_coalesces(
                                state,
                                tied_constraint,
                                local_avoid_units,
                                other_register,
                                desired_register,
                                desired_weight,
                            )
                        )
                    ):
                        commutation_info.commute(operation)
                        if not last_use:
                            last_uses.remove(other_operand)
                            last_uses.add(operand)
                        commuted = True
                        break
                    if (
                        not same
                        and not last_use
                        and current_register is not None
                        and other_register is None
                        and not is_arbitrary(other_value)
                        and _is_rematerializable(_origin(state.ctx, other_value))
                    ):
                        commutation_info.commute(operation)
                        # Last uses mark operands: the constant's moves with
                        # it, and the value now read in place keeps its
                        # register while the result's is chosen.
                        if other_operand in last_uses:
                            last_uses.remove(other_operand)
                            last_uses.add(operand)
                        pinned.add(current_value)
                        rebuilt = True
                        break
                    if (
                        not same
                        and not last_use
                        and other_operand in last_uses
                        and current_register is not None
                        and other_current is None
                        and not is_arbitrary(other_value)
                        and not _is_rematerializable(_origin(state.ctx, other_value))
                    ):
                        commutation_info.commute(operation)
                        last_uses.remove(other_operand)
                        last_uses.add(operand)
                        pinned.add(current_value)
                        rebuilt = True
                        break
            if commuted:
                # No need to update `value`, `current_register`, etc. as we
                # immediately continue.
                continue
            # Other operands reading the same value. An early-clobber result
            # overwrites its register before they are read, so they need the
            # value elsewhere: the tied operand takes a copy.
            shared = [
                other
                for other in operands[:num_constraints]
                if other is not operand
                and isinstance(
                    constraints[other.number],
                    (RegisterClassOperand, FixedRegisterOperand),
                )
                and _origin(state.ctx, other.value) is _origin(state.ctx, operand_value)
            ]
            if tied_constraint.early_clobber and shared and last_use:
                last_uses.discard(operand)
                last_uses.add(shared[-1])
                last_use = False
            if rebuilt:
                operand_value = operand.value
                current_value, current_register = _remap_operand(state, operand)
                assert current_register is None

            if (
                last_use
                and (
                    current_register is None
                    or not _clobbered(tie_units, current_register)
                )
                and _tie_coalesces(
                    state,
                    tied_constraint,
                    local_avoid_units,
                    current_register,
                    desired_register,
                    desired_weight,
                )
            ):
                # The result takes the operand's register over as-is.
                # TODO: "freeze" so reg isn't displaced by other tied ops
                continue

            if current_register is None and (
                _narrower(
                    _origin(state.ctx, operand_value), tied_constraint.register_class
                )
                or (tied_constraint.early_clobber and shared)
            ):
                # The operand reads a part of the value, the XMM register
                # inside a YMM one: restored whole first, it gives the tied
                # register a copy of that part. Or other operands read the
                # value too and the result is written before they are read:
                # restored into the result's register it would be theirs as
                # well, so it is restored for them and copied for the tie.
                original = _origin(state.ctx, operand_value)
                original_type = original.type
                assert isinstance(original_type, RegisterClassResult)
                reload_register = _take_register(
                    state,
                    _reload_class(state.ctx, original, original_type.register_class),
                    operation,
                    pinned,
                )
                current_value = _restore_value(
                    state, original, operation, reload_register
                )
                current_register = reload_register
                operand.set(current_value)
                pinned.add(current_value)

            # Grab new or desired_register register and copy into
            copy_to_register = None
            held = _hold(state, fixed_result_units)
            if desired_register is not None:
                _claim_desired(
                    state,
                    operation,
                    tied_result,
                    desired_register,
                    pinned | {_origin(state.ctx, other.value) for other in operands},
                )
            if desired_register is not None and _available(
                state.assigned_units, desired_register
            ):
                copy_to_register = desired_register
            if copy_to_register is None:
                copy_to_register = _take_register(
                    state,
                    tied_constraint.register_class,
                    operation,
                    pinned,
                    tied_avoid_units,
                    _next_use_distance(next_uses, tied_result),
                )
            _release(state, held)

            if current_register is None:
                # Only in memory: the reload lands in the register the tied
                # result wants straight away, so no copy is needed on top.
                original = _origin(state.ctx, operand_value)
                reloaded = _restore_value(state, original, operation, copy_to_register)
                operand.set(reloaded)
                last_uses.add(operand)
                continue
            copy = _copy_value(
                state, current_value, operation, tied_constraint.register_class
            )
            if last_use and shared:
                # The value dies at the instruction, which still reads it
                # through another operand, not at this copy.
                last_uses.discard(operand)
                last_uses.add(shared[-1])
            elif last_use:
                _free_register(state, current_value, current_register, " (last use)")
            operand.set(copy)
            _read_copy_whole(operand, copy)
            _assign_register(state, copy, copy_to_register)
            last_uses.add(operand)
            continue


def _place_arbitrary_tie(
    state: RegAllocState,
    operation: MIOperation,
    result: Value,
    pinned: ValueSet,
    forbidden: RegisterUnits,
) -> None:
    """Place the result tied to an operand that reads an ARBITRARY value,
    outside `forbidden`.

    The operand has no register (mir/arbitrary.py); it reads whatever the
    result's register holds, so the result is placed as if the operation made
    it from nothing.
    """
    constraint = result.type
    assert isinstance(constraint, RegisterClassResult)
    avoid_units = _avoid_units(state, result)
    register = _desired_register(state, result)
    held = _hold(state, forbidden)
    if (
        register is None
        or _clobbered(avoid_units, register)
        or not _available(state.assigned_units, register)
    ):
        register = _take_register(
            state,
            constraint.register_class,
            operation,
            pinned,
            avoid_units,
            _next_use_distance(state.next_uses, result),
        )
    _release(state, held)
    _assign_register(state, result, register)
    pinned.add(result)


def _resolve_operands(
    state: RegAllocState,
    operation: MIOperation,
    operands: list[OpOperand],
    results: list[Value],
    constraints: list[OperandConstraintType | None],
    num_constraints: int,
    pinned: ValueSet,
    last_uses: set[OpOperand],
    *,
    keep_dying: bool = False,
    exclusive_units: RegisterUnits = 0,
    fixed_result_units: RegisterUnits = 0,
) -> list[tuple[Value, Register]]:
    """Pass 2: Resolve remaining operands, free last uses.

    A class operand in `exclusive_units` is copied out of them, and a tied
    one also out of `fixed_result_units`, which its result must not take.

    The operation reads all its operands at once, so a register given up by a
    last use is not free until every operand is in place: a reload made for a
    later operand goes in front of the operation and would overwrite it. The
    frees are collected and done after the loop, once nothing else is placed.
    A tied operand is the exception, its register passes straight to the result
    -- which is then pinned, so that a later reload cannot turn it out either.
    So is a value copied into another register for its operand
    (`_copy_into_class()` and the copies out of `exclusive_units`): it is
    freed at once, as the operation reads the copy, and the copy is pinned.

    Returns the dying operands with the registers they gave up, in operand
    order, for the results to prefer. With `keep_dying` the caller frees
    them, after placing early-clobber results, which must not take them.
    """
    dying: list[tuple[Value, Register]] = []
    # Values whose register a tied operand at its last use passed to the
    # result, by origin: another operand reading the same value reads that
    # register before the operation writes it.
    handed_over: dict[Value, Value] = {}
    for index in range(num_constraints):
        operand = operands[index]
        constraint = constraints[index]
        operand_value = operand.value
        if handed_over and isinstance(constraint, RegisterClassOperand):
            holder = handed_over.get(_origin(state.ctx, operand_value))
            if holder is not None and constraint.tied_to is None:
                operand.set(holder)
                register = get_register(holder)
                assert register is not None
                if register not in constraint.register_class:
                    # A copy in front of the operation, which still reads
                    # the register before the result overwrites it.
                    dying.append(
                        _copy_into_class(
                            state,
                            operation,
                            operands,
                            operand,
                            holder,
                            register,
                            constraint.register_class,
                            pinned,
                            last_uses,
                            dying,
                        )
                    )
                continue
        if handed_over and isinstance(constraint, FixedRegisterOperand):
            # A fixed operand reading the value in the register the tie
            # handed over reads it there before the result is written.
            holder = handed_over.get(_origin(state.ctx, operand_value))
            if holder is not None and get_register(holder) is (
                constraint.expected_register
            ):
                operand.set(holder)
                continue
        if is_arbitrary(operand_value):
            if isinstance(constraint, RegisterClassOperand) and (
                constraint.tied_to is not None
            ):
                _place_arbitrary_tie(
                    state,
                    operation,
                    results[constraint.tied_to],
                    pinned,
                    exclusive_units | fixed_result_units,
                )
            continue
        current_value, current_register = _remap_operand(state, operand)

        if isinstance(constraint, FixedRegisterOperand):
            assert isinstance(current_value, Value)
            # should already be resolved by first pass...
            assert current_register is constraint.expected_register
            if operand in last_uses:
                if current_register in state.ctx.unallocatable_modeled:
                    continue
                dying.append((current_value, current_register))
            continue

        if isinstance(constraint, RegisterClassOperand):
            register_class = constraint.register_class
            avoid = exclusive_units
            held = None
            if constraint.tied_to is not None and fixed_result_units:
                avoid |= fixed_result_units
                held = _hold(state, fixed_result_units)
            if current_register is None:
                original = _origin(state.ctx, operand_value)
                reload_register = _take_register(
                    state,
                    _reload_class(state.ctx, original, register_class),
                    operation,
                    pinned,
                )
                reloaded = _restore_value(state, original, operation, reload_register)
                operand.set(reloaded)
                current_value = reloaded
                current_register = reload_register
            elif current_register not in register_class or _clobbered(
                avoid, current_register
            ):
                current_value, current_register = _copy_into_class(
                    state,
                    operation,
                    operands,
                    operand,
                    current_value,
                    current_register,
                    register_class,
                    pinned,
                    last_uses,
                    dying,
                )
            if held is not None:
                _release(state, held)

            tied_to = constraint.tied_to
            if tied_to is None:
                if (
                    operand in last_uses
                    and current_register not in state.ctx.unallocatable_modeled
                ):
                    dying.append((current_value, current_register))
                continue
            tied_result = results[tied_to]
            tied_constraint = tied_result.type
            assert isinstance(tied_constraint, RegisterClassResult)
            if _narrower(
                _origin(state.ctx, operand_value), tied_constraint.register_class
            ):
                # The operand reads a part of its value, the XMM register
                # inside a YMM one: the tied result starts from a copy of
                # that part.
                current_value, current_register = _copy_into_class(
                    state,
                    operation,
                    operands,
                    operand,
                    current_value,
                    current_register,
                    tied_constraint.register_class,
                    pinned,
                    last_uses,
                    dying,
                )
            if operand in last_uses:
                _free_register(state, current_value, current_register, " (last use)")
                handed_over[_origin(state.ctx, operand_value)] = current_value
            # immediate allocate register to tied result
            _assign_register(state, tied_result, current_register)
            pinned.add(tied_result)
            continue

    if not keep_dying:
        for value, register in dying:
            _free_register(state, value, register, " (last use)")
    return dying


def _carried_back(state: RegAllocState, result: Value, dying: Value) -> bool:
    """Whether `result` flows back into `dying`, an argument of the header
    of the loop being allocated, through the loop's block arguments.

    Then `result` is the argument's next round, and taking its register
    saves the copy on the back edge, as `_loop_local_clobbers()` lets a
    desired register do: a clobber after the loop costs one preservation
    at the exit instead.
    """
    flow = state.ctx.flow
    if flow is None:
        return False
    loop = flow.loops.node2loop[state.block]
    argument = _origin(state.ctx, dying)
    if loop.depth == 0 or argument.owner is not loop.members[0]:
        return False
    members = state.ctx.loop_members[loop]
    pending = [result]
    seen: ValueSet = {result}
    while pending:
        value = pending.pop()
        for use in value.uses:
            if not isinstance(use, BlockEdgeOperand):
                continue
            dest = use.owner.dest
            if dest not in members:
                continue
            target = dest.arguments[use.number]
            if target is argument:
                return True
            if target not in seen and len(seen) < 32:
                seen.add(target)
                pending.append(target)
    return False


def _move_carried_value(
    state: RegAllocState, operation: Operation, result: Value, register: Register
) -> bool:
    """Move an old carried value to its home before defining its successor."""
    flow = state.ctx.flow
    if flow is None or flow.loops.node2loop[state.block].depth == 0:
        return False
    occupant = _register_occupant(state, register)
    if occupant is None:
        return False
    for use in result.uses:
        if not isinstance(use, BlockEdgeOperand):
            continue
        edge = use.owner
        loop = flow.loops.node2loop[edge.dest]
        if (
            loop.depth == 0
            or loop.members[0] is not edge.dest
            or edge.source not in state.ctx.loop_members[loop]
        ):
            continue
        boundary = state.ctx.entry_states.get(edge.dest)
        if (
            boundary is None
            or boundary.register.get(edge.dest.arguments[use.number]) is not register
        ):
            continue
        if _edge_weight(state.ctx, edge) < 0.5 * _weight(state.ctx, state.block):
            continue
        for incoming, argument in zip(edge.operands, edge.dest.arguments, strict=True):
            if _origin(state.ctx, incoming.value) is not occupant:
                continue
            target = boundary.register.get(argument)
            if (
                target is not None
                and not _clobbered(
                    state.next_uses.lookahead(occupant).may_clobber, target
                )
                and _try_preserve(state, occupant, operation, target)
            ):
                return True
    return False


def _claim_desired(
    state: RegAllocState,
    operation: Operation,
    result: Value,
    register: Register,
    pinned: ValueSet,
) -> None:
    """Empty the register `result` wants where that costs nothing.

    An old carried value in it moves to its own header register
    (_move_carried_value()). Occupants with a valid slot, or that a clobber
    evicts before their next use anyway, are displaced: their register is
    worth more to a result that otherwise needs a copy on the back edge.
    """
    if _available(state.assigned_units, register) or _clobbered(
        state.held_units, register
    ):
        return
    _move_carried_value(state, operation, result, register)
    occupants = _register_occupants(state, register)
    if not occupants or not occupants.isdisjoint(pinned):
        return
    stored = {value for value in occupants if _only_stored_ahead(state, value)}
    if all(
        value in stored or value in state.in_memory or _doomed(state, value)
        for value in occupants
    ):
        for value in sorted(stored, key=lambda value: state.ctx.value_order[value]):
            # Its slot is all that is left to fill: a copy elsewhere would
            # only take another register to the back edge.
            _spill_value(state, value, operation, " (stored ahead)")
        _displace_register(state, register, operation, pinned)


def _only_stored_ahead(state: RegAllocState, value: Value) -> bool:
    """Whether all `value` still has to do in its loop is fill a slot.

    No instruction of this loop reads it any more; the back edge passes it,
    possibly through a jump-only block, to a header argument demoted to
    memory, into the slot it shares with the value. That store is due
    either way: made where its register is wanted, it frees the register
    early, while at the edge the value would hold it to the end of the
    round. Edges that leave the loop may still read the register; they
    reload instead, as rarely as they run.
    """
    ctx = state.ctx
    flow = ctx.flow
    if flow is None or value in state.in_memory or _is_rematerializable(value):
        return False
    cursor = state.next_uses
    if cursor.lookahead(value).next_use < cursor.block.end - cursor.position:
        return False
    loop = flow.loops.node2loop.get(state.block)
    if loop is None or loop.depth == 0:
        return False
    members = ctx.loop_members[loop]
    stored = False
    for edge in state.block.outs:
        on_edge = _stored_on(ctx, edge, value, members, 1)
        if on_edge is None:
            return False
        stored |= on_edge
    return stored


def _stored_on(
    ctx: RegAllocContext,
    edge: BlockEdge,
    value: Value,
    members: LoopRegion[Block],
    depth: int,
) -> bool | None:
    """Whether `edge` and the jump-only blocks after it, at most `depth`,
    store `value` into its slot, or None if one of them needs its register.

    An edge that leaves the loop of `members` needs nothing here. Within the
    loop, `value` may only pass to header arguments demoted into its slot.
    """
    dest = edge.dest
    if dest not in members:
        return False
    if any(operand.value is value for operand in edge.operands):
        return None
    leader = ctx.spill_leader.get(value, value)
    stored = False
    for transfer in ctx.pending_transfers.get(edge, ()):
        if transfer.source is value:
            if ctx.spill_leader.get(transfer.target, transfer.target) is not leader:
                return None
            stored = True
    if value not in ctx.liveness[dest].live_in:
        return stored
    if depth == 0 or len(dest.operations) != 1:
        return None
    terminator = dest.operations[0]
    if any(operand.value is value for operand in terminator.operands):
        return None
    for out in dest.outs:
        on_edge = _stored_on(ctx, out, value, members, depth - 1)
        if on_edge is None:
            return None
        stored |= on_edge
    return stored


def _assign_results(
    state: RegAllocState,
    operation: MIOperation,
    results: list[Value],
    pinned: ValueSet,
    vacated: list[tuple[Value, Register]],
) -> None:
    """Pass 3: Assign registers to results.

    A class result takes its wish if that register is free, then a register an
    operand of this operation just died in, then whatever is free. Reusing a
    dying input's register is what a two-address instruction would have
    forced; doing it by preference keeps a loop-carried value in one register
    across `x = x + 1` written as a three-address LEA, so the back edge needs
    no move, and leaves such an LEA in the shape a peephole can turn back into
    an add.
    """
    next_uses = state.next_uses
    for result in results:
        result_type = result.type
        if isinstance(result_type, FixedRegisterResult):
            register = result_type.register
            if not _available(state.assigned_units, register):
                if register in state.ctx.unallocatable_modeled:
                    continue
                # The operation is about to overwrite the register anyway, so
                # whoever is in it has to go somewhere. Reading it as an operand
                # is fine: the store goes in front of the operation.
                _displace_register(state, register, operation)
            _assign_register(state, result, register)
            # Not to be claimed by a class result of the operation after it.
            pinned.add(result)
            continue
        if isinstance(result_type, RegisterClassResult):
            tied_to = result_type.tied_to
            if tied_to is not None:
                # Should already be assigned.
                result_register = result_type._register
                assert result_register is not None
                regunit2value = state.regunit2value
                for unit_index in _iter_bits(result_register.register_units):
                    assert regunit2value.get(unit_index) is result
                continue

            # A value that stays live across a call has to survive in a
            # callee-saved register, so ignore a desired register the callee
            # would trash.
            avoid_units = _avoid_units(state, result) | _tied_chain_avoid_units(
                state, result
            )
            desired_register = _desired_register(state, result)
            can_use_desired = desired_register is not None and not _clobbered(
                _loop_local_clobbers(state, avoid_units), desired_register
            )
            if can_use_desired:
                assert desired_register is not None
                _claim_desired(state, operation, result, desired_register, pinned)
            avoid_units = _fallback_clobbers(
                state, result, result_type.register_class, avoid_units
            )
            # Unless no-argument-homes, an operand's register that is another
            # argument's home is no reuse: the edge would have to move this
            # value out before the other one can go in.
            beside_units = (
                _argument_units(state, result)
                if vacated and "no-argument-homes" not in state.ctx.experiments
                else 0
            )
            reuse = next(
                (
                    vacated_register
                    for vacated_value, vacated_register in vacated
                    if vacated_register in result_type.register_class
                    and not _clobbered(beside_units, vacated_register)
                    and _available(state.assigned_units, vacated_register)
                    and not _clobbered(
                        _loop_local_clobbers(state, avoid_units)
                        if _carried_back(state, result, vacated_value)
                        else avoid_units,
                        vacated_register,
                    )
                ),
                None,
            )
            if can_use_desired and _available(state.assigned_units, desired_register):
                register = desired_register
            elif reuse is not None:
                register = reuse
            else:
                register = _free_beside_arguments(
                    state, result, result_type.register_class, avoid_units
                ) or _take_register(
                    state,
                    result_type.register_class,
                    operation,
                    pinned,
                    avoid_units,
                    _next_use_distance(next_uses, result),
                    loop=next(
                        iter(state.ctx.loop_rematerialization.get(result, {})), None
                    ),
                )
            _assign_register(state, result, register)
            pinned.add(result)


def _allocate_operation(
    state: RegAllocState,
    last_uses: set[OpOperand],
    operation: MIOperation,
) -> None:
    operands = operation.operands
    results = operation.results
    constraints = operand_constraints(operation)
    num_constraints = len(constraints)
    assert num_constraints <= len(operands)

    if DEBUG:
        print(f" Allocating: {operation.name.name}")
    if operation.name is ARBITRARY and is_arbitrary(operation.results[0]):
        # Uncommitted: never live, so it gets no register (mir/arbitrary.py).
        return

    # Values this operation reads or defines, whose registers must survive until
    # it has run: making room for one operand must not evict another.
    pinned: ValueSet = set()
    for index in range(num_constraints):
        operand = operands[index]
        operand_value = operand.value
        if operand_value.type is type_state:
            continue
        pinned.add(_origin(state.ctx, operand_value))

    # Inline assembly may write its clobbers at any point, so no class
    # operand or result may sit in them; only the operands and results
    # fixed to a clobbered register do. A call writes them after reading
    # its operands and returns its results in them.
    clobbers = 0
    if operation.name.has_trait(MI_CLOBBERS) and not operation.name.has_trait(IS_CALL):
        clobbers = cast(ClobberProperties, operation.properties).clobbers
    fixed_result_units = 0
    for result in results:
        if isinstance(result.type, FixedRegisterResult):
            fixed_result_units |= result.type.register.register_units
    whole = None
    if clobbers:
        fixed_operand_units = 0
        for constraint in constraints:
            if isinstance(constraint, FixedRegisterOperand):
                fixed_operand_units |= constraint.expected_register.register_units
        whole = _hold(state, clobbers & ~fixed_operand_units & ~fixed_result_units)

    fixed_early: list[Value] = []
    early_fixed_ties: dict[int, Register] = {}
    early: list[Value] = []
    for result in results:
        constraint = result.type
        if (
            isinstance(constraint, (FixedRegisterResult, RegisterClassResult))
            and constraint.early_clobber
        ):
            if isinstance(constraint, FixedRegisterResult):
                tied = constraint.tied_to
                if tied is not None and not is_arbitrary(operands[tied].value):
                    early_fixed_ties[tied] = constraint.register
                else:
                    fixed_early.append(result)
            elif constraint.tied_to is None:
                early.append(result)
    exclusive_units = clobbers
    for register in early_fixed_ties.values():
        exclusive_units |= register.register_units
    if fixed_early:
        # Reserve these registers before placing any inputs. If an input
        # already holds one, preserve or spill it and resolve its new
        # location below.
        _assign_results(state, operation, fixed_early, pinned, [])
        pinned.update(fixed_early)

    duplicates = _duplicate_fixed_operands(
        operands, constraints, num_constraints, last_uses
    )
    _pin_fixed_and_tied(
        state,
        operation,
        operands,
        results,
        constraints,
        num_constraints,
        pinned,
        last_uses,
        early_fixed_ties,
        exclusive_units,
        fixed_result_units,
    )
    for duplicate, earlier in duplicates:
        duplicate.set(earlier.value)
    vacated = _resolve_operands(
        state,
        operation,
        operands,
        results,
        constraints,
        num_constraints,
        pinned,
        last_uses,
        keep_dying=bool(early),
        exclusive_units=exclusive_units,
        fixed_result_units=fixed_result_units,
    )
    if fixed_early or early:
        results = [
            result
            for result in results
            if result not in fixed_early and result not in early
        ]
    fixed = [r for r in results if isinstance(r.type, FixedRegisterResult)]
    others = [r for r in results if not isinstance(r.type, FixedRegisterResult)]
    if early:
        # Written before the operands are read: placed while every operand
        # still holds its register, and none reused. Not in a register a
        # later fixed result or a clobber of this operation takes either
        # (`={dx},=&r` of inline assembly around cpuid).
        _reserved_assign(state, operation, early, pinned, [], fixed)
        for value, register in vacated:
            _free_register(state, value, register, " (last use)")
    # A fixed result writes its register whatever holds it, so it goes
    # first, and the others take neither its register nor a clobbered one:
    # a class result there would be displaced by a copy in front of the
    # operation, which reads it before it is defined, or overwritten.
    _assign_results(state, operation, fixed, pinned, vacated)
    _reserved_assign(state, operation, others, pinned, vacated, [])
    if whole is not None:
        _release(state, whole)

    # free unused registers
    for result in operation.results:
        _maybe_free_unused_value(state, result)

    if operation.name.has_trait(MI_CLOBBERS):
        _spill_across_call(state, operation)


def _reserved_assign(
    state: RegAllocState,
    operation: MIOperation,
    results: list[Value],
    pinned: ValueSet,
    vacated: list[tuple[Value, Register]],
    fixed: list[Value],
) -> None:
    """`_assign_results()` of `results` in none of the registers that the
    clobbers of `operation` or the `fixed` results still to be placed
    write, free or occupied (_hold()). A call's results come back after its
    clobbers, in any of their registers; those of inline assembly are
    written beside them."""
    if not results:
        return
    units = (
        0 if operation.name.has_trait(IS_CALL) else clobbered_register_units(operation)
    )
    for result in fixed:
        constraint = result.type
        assert isinstance(constraint, FixedRegisterResult)
        units |= constraint.register.register_units
    held = _hold(state, units)
    _assign_results(state, operation, results, pinned, vacated)
    _release(state, held)


def _check_shared_branch_store(
    ctx: RegAllocContext,
    block: Block,
    stored: Value,
    slot_value: Value,
    edge: BlockEdge | None,
) -> None:
    """Refuse a store in front of the shared branch of `block` that another
    successor would find in a slot it reads.

    `stored` goes into the slot of `slot_value`; `edge` is the edge the store
    belongs to, None for a deferred spill, which every successor sees. Slots
    are compared by spill leader, values by origin; a successor's block
    argument expects the value its edge passes. Splitting edges before
    allocation would be the answer (doc/regalloc.md, "Edge reconciliation"):
    allocation no longer makes a block of its own for an edge.
    """
    leader = ctx.spill_leader.get(slot_value, slot_value)
    origin = _origin(ctx, stored)
    for out in block.outs:
        if out is edge:
            continue
        state = ctx.entry_states.get(out.dest)
        if state is None:
            continue
        expected: dict[Value, Value] | None = None
        for value in state.in_memory:
            if ctx.spill_leader.get(value, value) is not leader:
                continue
            if expected is None:
                expected = {t.target: t.source for t in _edge_transfers(ctx, out)}
            wanted = expected.get(value, value)
            if _origin(ctx, wanted) is not origin:
                raise AssertionError(
                    f"{get_value_name(block)}: storing "
                    f"{get_value_name(origin)} into the slot of "
                    f"{get_value_name(leader)} in front of the shared branch "
                    f"overwrites {get_value_name(_origin(ctx, wanted))}, which "
                    f"{get_value_name(out.dest)} reads from it; the edge needs "
                    "a block of its own, split before allocation "
                    '(doc/regalloc.md, "Edge reconciliation")'
                )


def _emit_store(
    ctx: RegAllocContext,
    at: Operation,
    value: Value,
    target: Value,
    shared_edge: BlockEdge | None = None,
    origin: Value | None = None,
) -> None:
    """Store `value`'s register into `target`'s slot, creating it if needed.

    Unlike an eviction this store cannot move: it belongs to one edge, and the
    loads that read it may sit on that same edge. `shared_edge` is the edge
    when its source has other successors, which must not see the store;
    `origin` the value stored when `value` is a reload of it.
    """
    if shared_edge is not None:
        _check_shared_branch_store(
            ctx, shared_edge.source, origin or value, target, shared_edge
        )
    ctx.spill(at, value, _stack_object(ctx, target))


def _emit_restore(
    ctx: RegAllocContext, at: Operation, source: Value, register: Register
) -> Value:
    """Restore `source` into `register` from its slot or defining recipe."""
    if _is_rematerializable(source):
        reloaded = ctx.rematerialize(at, source)
    else:
        stack_object = ctx.spill_infos[source]
        reloaded = ctx.reload(at, stack_object)
    _set_register(ctx, reloaded, register)
    return reloaded


def _set_register(ctx: RegAllocContext, value: Value, register: Register) -> None:
    """Give a value the edge code made the register it is in.

    A value recreated for an edge starts in the class of the one it stands
    for, which that one's readers may have narrowed: x86's store of a high
    byte takes no address in R8 to R15. They do not read the new value, whose
    register is the block argument's, so it may be in any register its
    instruction writes, in another encoding too (`wider_result`)."""
    value_type = value.type
    assert isinstance(value_type, RegisterClassResult)
    if register not in value_type.register_class:
        value_type.register_class = ctx.wider_result(value) or _written_class(value)
    assert register in value_type.register_class
    value_type._register = register


def _written_class(value: Value) -> RegisterClass:
    """The register class the opcode defining `value` declares for it."""
    operation = value.owner
    assert isinstance(operation, Operation)
    name = operation.name
    assert isinstance(name, MIOperationName)
    for spec in name.operands_results:
        if isinstance(spec, WriteRegister) and spec.result_index == value.number:
            assert isinstance(spec.constraint, RegisterClass)
            return spec.constraint
    raise AssertionError(f"{name} declares no register for result {value.number}")


def _emit_move(
    ctx: RegAllocContext, at: Operation, value: Value, register: Register
) -> Value:
    """Copy `value` into `register` as a new value."""
    copy = duplicate_value(ctx, at, value)
    _set_register(ctx, copy, register)
    return copy


def reconcile_edge(
    ctx: RegAllocContext,
    source: AllocState,
    target: AllocState,
    transfers: list[Transfer],
    at: Operation,
    reserved: set[Register] = frozenset(),  # ty: ignore[invalid-parameter-default]
    shared_edge: BlockEdge | None = None,
) -> None:
    """Emit the moves that turn `source` into `target` along one edge.

    Everything goes in front of `at`, the source block's terminator, also
    when it is a shared branch: `shared_edge` is then the edge, whose stores
    no other successor may find (`_check_shared_branch_store()`). `reserved`
    names registers
    still read by the terminator or needed by another successor. Their aliases
    may not be borrowed either (e.g. RAX while a tail call needs AL).

    Registers and slots both participate in a parallel copy. Order stack
    writes after all pending reads of their old contents, including final
    register loads. Break a slot dependency cycle with an edge-local temporary,
    or an early load when its destination register is free. Stack copies finish
    before the register permutation; final loads use the preserved sources.
    Scratch-register evictions use private slots whenever the value's ordinary
    slot may be overwritten by this edge, never a coalesced destination slot.
    """
    stores: list[Transfer] = []
    memory_moves: list[Transfer] = []
    loads: list[tuple[Transfer, Register]] = []
    moves: dict[Register, Transfer] = {}
    # Values that are already in the register the target wants them in. Nothing
    # has to be emitted for them, but their registers are in use all the same.
    in_place: dict[Register, Transfer] = {}
    reserved_units = 0
    for register in reserved:
        reserved_units |= register.register_units
    # Copies made to break a cycle, and the registers they are in.
    copied: dict[Value, Register] = {}
    # Registers moves have filled already, which no scratch use may touch.
    arrived_units = 0

    def holder(value: Value) -> Register | None:
        return copied.get(value) or source.register.get(value)

    def transfer_memory(transfer: Transfer, source_register: Register | None) -> None:
        """Satisfy the destination's stack copy independently of its register.

        A join can inherit both copies from one predecessor even when another
        has only the register. Subsequent eviction may rely on the stack copy,
        so matching registers alone is not sufficient to reconcile that edge.
        """
        if transfer.source in source.in_memory and ctx.spill_leader.get(
            transfer.source, transfer.source
        ) is ctx.spill_leader.get(transfer.target, transfer.target):
            # Record the target alias for later reloads without allocating
            # slots for unrelated transfers while merely inspecting them.
            _stack_object(ctx, transfer.target)
            return
        if transfer.source is transfer.target and (
            transfer.source in source.in_memory
            or transfer.source in ctx.displaced
            or _is_rematerializable(transfer.source)
        ):
            # The same slot is already filled -- by this point, or from the
            # definition for a value some boundary displaced -- or the
            # successor can recreate the same SSA value whenever it needs it.
            if (
                transfer.source in ctx.displaced
                and source_register is not None
                and transfer.source not in source.in_memory
                and not _is_rematerializable(transfer.source)
            ):
                # The edge first needs a valid stack copy here, whether or
                # not it keeps the register: deferred placement may store it
                # ahead of whatever register moves this edge still emits.
                operations = at.block.operations
                index = operations.index(at)
                ctx.displaced_edges.setdefault(transfer.source, []).append(
                    SpillPoint(
                        at.block,
                        operations[index - 1] if index else None,
                        source.representative(transfer.source),
                    )
                )
            return
        if (
            "store-on-edges" not in ctx.experiments
            and source_register is not None
            and transfer.source not in ctx.filled_on_entry
            and not _is_rematerializable(transfer.source)
            and ctx.spill_leader.get(transfer.source, transfer.source)
            is ctx.spill_leader.get(transfer.target, transfer.target)
        ):
            # The value's own slot, which it may share with the argument it
            # is passed to, and which another path may fill: an eviction
            # there, whose store deferred placement has yet to put. A store
            # that dominates this edge serves it as well, since nothing else
            # is stored into the slot while the value lives. So the edge is
            # one more place the slot is needed by, as for a value a boundary
            # displaced, rather than the place of a store of its own.
            _stack_object(ctx, transfer.target)
            _stack_object(ctx, transfer.source)
            ctx.displaced.add(transfer.source)
            operations = at.block.operations
            index = operations.index(at)
            ctx.displaced_edges.setdefault(transfer.source, []).append(
                SpillPoint(
                    at.block,
                    operations[index - 1] if index else None,
                    source.representative(transfer.source),
                )
            )
            return
        if source_register is not None:
            stores.append(transfer)
        else:
            memory_moves.append(transfer)

    for transfer in transfers:
        source_register = source.register.get(transfer.source)
        target_register = target.register.get(transfer.target)
        transfer_source = transfer.source
        if transfer_source.owner is at:
            # Defined by the terminator itself, after all edge moves execute.
            # The registers must already agree; nothing emitted in front of the
            # terminator can fix a mismatch.
            assert source_register is target_register and target_register is not None
            if transfer.operand is not None:
                transfer.operand.set(source.representative(transfer.source))
            continue
        if target_register is None or transfer.target in target.in_memory:
            transfer_memory(transfer, source_register)
        if target_register is None:
            continue
        if source_register is target_register:
            # Matching registers still need the actual incoming SSA definition.
            if transfer.operand is not None:
                transfer.operand.set(source.representative(transfer.source))
            in_place[target_register] = transfer
            continue
        if _clobbered(reserved_units, target_register):
            # Python's -O must not turn this into wrong code.
            raise AssertionError(
                f"{get_value_name(at.block)}: ${target_register.name} is "
                "reserved at the terminator (read by it or by another "
                "successor); the edge needs a block of its own, split before "
                'allocation (doc/regalloc.md, "Edge reconciliation")'
            )
        if source_register is None:
            loads.append((transfer, target_register))
        else:
            assert target_register not in moves, "two values into one register"
            moves[target_register] = transfer

    # These are physical storage identities, not phi/value identities: distinct
    # values can share a slot, and loop arguments overwrite their old instance.
    written_slots = {_stack_object(ctx, t.target) for t in (*stores, *memory_moves)}
    saved_slots: dict[StackObject, StackObject] = {}
    parked: dict[Value, StackObject] = {}

    def read_slot(value: Value) -> StackObject | None:
        if _is_rematerializable(value):
            return None
        slot = parked.get(value) or ctx.spill_infos[value]
        return saved_slots.get(slot, slot)

    def restore(value: Value, register: Register) -> Value:
        slot = read_slot(value)
        if slot is None:
            return _emit_restore(ctx, at, value, register)
        loaded = ctx.reload(at, slot)
        _set_register(ctx, loaded, register)
        return loaded

    def finish_load(transfer: Transfer, register: Register) -> None:
        loaded = restore(transfer.source, register)
        if transfer.operand is not None:
            transfer.operand.set(loaded)

    def park(value: Value) -> None:
        """Preserve a register source without overwriting another edge value."""
        if value in parked or _is_rematerializable(value):
            return
        if value in source.in_memory and ctx.spill_infos[value] not in written_slots:
            parked[value] = ctx.spill_infos[value]
            return
        # A private slot also avoids corrupting an already completed stack
        # destination when a later register cycle needs to park a source.
        slot = ctx.make_spill_slot(value)
        ctx.spill(at, source.representative(value), slot)
        parked[value] = slot

    def blocked_registers() -> RegisterUnits:
        """Registers that may not be overwritten right now.

        What another successor still needs, what is already sitting where the
        target wants it, and what a pending move has yet to read.
        """
        blocked = reserved_units | arrived_units
        for transfer in stores:
            register = holder(transfer.source)
            assert register is not None
            blocked |= register.register_units
        for register in in_place:
            blocked |= register.register_units
        for transfer in moves.values():
            register = holder(transfer.source)
            if register is not None:
                blocked |= register.register_units
        return blocked

    def swap_into(target_register: Register) -> bool:
        nonlocal arrived_units
        """Swap the value bound for `target_register` with the one in it, which
        another pending move reads, if the target can swap the two."""
        transfer = moves[target_register]
        source_register = holder(transfer.source)
        occupant = next(
            (
                (register, other)
                for register, other in moves.items()
                if holder(other.source) is target_register
            ),
            None,
        )
        if source_register is None or occupant is None:
            return False
        swapped = ctx.swap(
            at,
            source.representative(transfer.source),
            source.representative(occupant[1].source),
        )
        if swapped is None:
            return False
        arrived, displaced = swapped
        _set_register(ctx, arrived, target_register)
        _set_register(ctx, displaced, source_register)
        del moves[target_register]
        arrived_units |= target_register.register_units
        if transfer.operand is not None:
            transfer.operand.set(arrived)
        other_register, other = occupant
        if other_register is source_register:
            # A cycle of two: the occupant has arrived as well.
            del moves[other_register]
            arrived_units |= other_register.register_units
            if other.operand is not None:
                other.operand.set(displaced)
            return True
        # The occupant now waits in the register this one left.
        copied[displaced] = source_register
        moves[other_register] = Transfer(displaced, other.target, other.operand)
        return True

    def cycle_register(transfer: Transfer) -> Register | None:
        """A register to take one value of a cycle out of the way: one that
        no pending register move writes either. Final loads run after the
        permutation, so their destinations can be borrowed until then."""
        target_type = transfer.target.type
        if not isinstance(target_type, RegisterClassResult):
            return None
        busy = blocked_registers() | arrived_units
        for register in moves:
            busy |= register.register_units
        for register in target_type.register_class:
            if not _clobbered(ctx.unallocatable_units | busy, register):
                return register
        return None

    def via_memory(target_register: Register) -> None:
        """Free a register source, then restore its transfer after the moves."""
        transfer = moves.pop(target_register, None) or in_place.pop(target_register)
        park(transfer.source)
        loads.append((transfer, target_register))

    def scratch_class(transfer: Transfer) -> RegisterClass:
        value_type = transfer.source.type
        # A fixed argument can pass through any register a copy may use.
        register_class = (
            value_type.register_class
            if isinstance(value_type, RegisterClassResult)
            else ctx.copy_register_class(transfer.source)
        )
        assert register_class is not None
        return register_class

    def can_load_early(transfer: Transfer, register: Register) -> bool:
        # Do not occupy the last scratch register in a bank while stack copies
        # or other endangered loads may still need it. Ordinary sources can be
        # parked, but an early arrival must remain at its final register.
        busy = ctx.unallocatable_units | reserved_units | arrived_units
        busy |= register.register_units
        remaining = [
            *memory_moves,
            *(
                t
                for t, _ in loads
                if t is not transfer and read_slot(t.source) in written_slots
            ),
        ]
        return all(
            any(not _clobbered(busy, r) for r in scratch_class(t)) for t in remaining
        )

    def scratch_register(transfer: Transfer) -> Register:
        """A register free to clobber, for a value that has to pass through one."""
        register_class = scratch_class(transfer)
        while True:
            blocked = blocked_registers()
            for register in register_class:
                if _clobbered(ctx.unallocatable_units, register):
                    continue
                if not _clobbered(blocked, register):
                    return register
            # Save a source in this bank. Stores are still pending here, so
            # they too can keep a register busy and may need a memory source.
            usable_units = 0
            for register in register_class:
                if not _clobbered(ctx.unallocatable_units | reserved_units, register):
                    usable_units |= register.register_units
            victim = next(
                (
                    register
                    for register, candidate in (*moves.items(), *in_place.items())
                    if (occupied := holder(candidate.source)) is not None
                    and _clobbered(usable_units, occupied)
                ),
                None,
            )
            if victim is not None:
                via_memory(victim)
                continue
            store_index = next(
                (
                    index
                    for index, candidate in enumerate(stores)
                    if (occupied := holder(candidate.source)) is not None
                    and _clobbered(usable_units, occupied)
                ),
                None,
            )
            assert store_index is not None, "no register to move memory through"
            candidate = stores.pop(store_index)
            park(candidate.source)
            memory_moves.append(candidate)

    while stores or memory_moves:
        reads = {
            slot
            for t in (*memory_moves, *(t for t, _ in loads))
            if (slot := read_slot(t.source)) is not None
        }
        ready_store = next(
            (
                i
                for i, t in enumerate(stores)
                if _stack_object(ctx, t.target) not in reads
            ),
            None,
        )
        if ready_store is not None:
            transfer = stores.pop(ready_store)
            _emit_store(
                ctx,
                at,
                source.representative(transfer.source),
                transfer.target,
                shared_edge,
                transfer.source,
            )
            continue
        ready_memory = next(
            (
                i
                for i, t in enumerate(memory_moves)
                if _stack_object(ctx, t.target) not in reads
                or _stack_object(ctx, t.target) is read_slot(t.source)
            ),
            None,
        )
        if ready_memory is not None:
            transfer = memory_moves.pop(ready_memory)
            slot = _stack_object(ctx, transfer.target)
            if slot is read_slot(transfer.source):
                continue
            if shared_edge is not None:
                _check_shared_branch_store(
                    ctx,
                    shared_edge.source,
                    transfer.source,
                    transfer.target,
                    shared_edge,
                )
            if _is_rematerializable(transfer.source) and ctx.spill_constant(
                at, transfer.source, slot
            ):
                continue
            scratch = scratch_register(transfer)
            loaded = restore(transfer.source, scratch)
            ctx.spill(at, loaded, slot)
            continue
        # A final load may be the last reader blocking a stack write. Loading
        # early costs nothing extra if its register is no longer a source.
        blocked = blocked_registers()
        early = next(
            (
                i
                for i, (t, register) in enumerate(loads)
                if read_slot(t.source) in written_slots
                and not _clobbered(blocked, register)
                and can_load_early(t, register)
            ),
            None,
        )
        if early is not None:
            transfer, register = loads.pop(early)
            finish_load(transfer, register)
            arrived_units |= register.register_units
            continue
        # Slot cycles, or a load whose register still feeds a pending store:
        # preserve one old slot and redirect every remaining read of it.
        destinations = {_stack_object(ctx, t.target) for t in (*stores, *memory_moves)}
        transfer = next(
            t
            for t in (*memory_moves, *(t for t, _ in loads))
            if read_slot(t.source) in destinations
        )
        slot = read_slot(transfer.source)
        assert slot is not None
        scratch = scratch_register(transfer)
        loaded = ctx.reload(at, slot)
        _set_register(ctx, loaded, scratch)
        temporary = ctx.make_spill_slot(transfer.source)
        ctx.spill(at, loaded, temporary)
        saved_slots[slot] = temporary

    while moves:
        blocked = blocked_registers()
        ready = [register for register in moves if not _clobbered(blocked, register)]
        if not ready:
            # Prefer ordinary copies through a free register. A target swap
            # can decode to several dependent micro-operations (x86 XCHG),
            # whereas register copies may be eliminated by register renaming.
            target_register = next(iter(moves))
            transfer = moves[target_register]
            scratch = cycle_register(transfer)
            if scratch is not None:
                copy = _emit_move(
                    ctx, at, source.representative(transfer.source), scratch
                )
                copied[copy] = scratch
                moves[target_register] = Transfer(
                    copy, transfer.target, transfer.operand
                )
                continue
            if swap_into(target_register):
                continue
            via_memory(target_register)
            continue
        for target_register in ready:
            transfer = moves.pop(target_register)
            moved = _emit_move(
                ctx, at, source.representative(transfer.source), target_register
            )
            arrived_units |= target_register.register_units
            if transfer.operand is not None:
                transfer.operand.set(moved)

    for transfer, target_register in loads:
        finish_load(transfer, target_register)


def _tracked(ctx: RegAllocContext, value: Value) -> bool:
    """Whether the allocator places this value at all.

    State values have no register, and a value pinned to a register the target
    models but does not hand out -- the stack pointer -- is always where it
    belongs.
    """
    value_type = value.type
    if isinstance(value_type, RegisterClassResult):
        return True
    if isinstance(value_type, FixedRegisterResult):
        return value_type.register not in ctx.unallocatable_modeled
    return False


def _block_arguments(ctx: RegAllocContext, block: Block) -> list[Value]:
    """The block's arguments that need a place.

    Read `argument.number` rather than the position in this list to find the
    operand feeding one: demoting an argument renumbers the rest.
    """
    return [
        argument
        for argument in block.arguments
        if _tracked(ctx, argument) and argument not in ctx.origin
    ]


def _edge_transfers(ctx: RegAllocContext, edge: BlockEdge) -> list[Transfer]:
    """Everything that has to arrive at `edge.dest` through `edge`.

    Values living straight through transfer to themselves; a block argument is a
    rename, from the operand feeding it on this edge. Arguments that were
    demoted to memory kept their transfer when the operand was removed.
    """
    block = edge.dest
    transfers = list(ctx.pending_transfers.get(edge, ()))
    for value in ctx.liveness[block].live_in:
        if _tracked(ctx, value):
            parameter = ctx.boundary_parameters.get(block, {}).get(value)
            operand = edge.operands[parameter.number] if parameter is not None else None
            transfers.append(Transfer(value, value, operand))
    for argument in _block_arguments(ctx, block):
        operand = edge.operands[argument.number]
        operand_value = operand.value
        assert isinstance(operand_value, Value)
        if is_arbitrary(operand_value):
            # Any bits will do: the argument keeps what its register holds.
            continue
        transfers.append(Transfer(operand_value, argument, operand))
    return transfers


def _edge_operand_values(edge: BlockEdge) -> ValueSet:
    return {operand.value for operand in edge.operands}


@dataclass(slots=True)
class _SuccessorReads:
    """How many outgoing edges of one block keep each value.

    An edge contributes once per value, including when its destination uses
    the value live through and an operand also carries it. Parallel edges to
    the same destination contribute separately.
    """

    counts: dict[Value, int] = field(default_factory=dict)

    def adjust(self, values: Iterable[Value], delta: int) -> None:
        for value in values:
            count = self.counts.get(value, 0) + delta
            if count:
                self.counts[value] = count
            else:
                del self.counts[value]

    def adjust_edge(self, ctx: RegAllocContext, edge: BlockEdge, delta: int) -> None:
        live = ctx.liveness[edge.dest].live_in
        self.adjust(live, delta)
        self.adjust(
            (value for value in _edge_operand_values(edge) if value not in live), delta
        )

    def update_operands(
        self, live: LiveValues, before: ValueSet, after: ValueSet
    ) -> None:
        self.adjust((value for value in before - after if value not in live), -1)
        self.adjust((value for value in after - before if value not in live), 1)


def _reserved_registers(ctx: RegAllocContext, edge: BlockEdge) -> set[Register]:
    """Registers at the end of `edge.source` that `edge` may not touch.

    Edge moves run before the terminator, so its direct inputs (including tail
    call arguments) must survive. A branch with two successors also has to
    keep the other successor's values intact.
    """
    predecessor = edge.source
    terminator = predecessor.terminator()
    # A read of an ARBITRARY value takes any bits, those of an edge move too.
    direct = {
        get_register(operand.value)
        for operand in terminator.operands
        if isinstance(operand, OpOperand)
        and isinstance(operand.value.type, (FixedRegisterResult, RegisterClassResult))
        and not is_arbitrary(operand.value)
    }
    if len(predecessor.outs) <= 1:
        return direct
    exit_state = ctx.exit_states.get(predecessor)
    if exit_state is None:
        return direct
    reads = ctx.successor_reads.get(predecessor)
    if reads is None:
        reads = ctx.successor_reads[predecessor] = _SuccessorReads()
        for outgoing in predecessor.outs:
            reads.adjust_edge(ctx, outgoing, 1)
    live = ctx.liveness[edge.dest].live_in
    operands = _edge_operand_values(edge)
    return direct | {
        register
        for value, register in exit_state.register.items()
        if reads.counts.get(value, 0) > (value in live or value in operands)
    }


def _reconcile_from(ctx: RegAllocContext, edge: BlockEdge) -> None:
    """Emit the code for `edge` before its source terminator."""
    predecessor, block = edge.source, edge.dest
    if DEBUG:
        print(f"Reconcile {get_value_name(predecessor)} -> {get_value_name(block)}")
    source = ctx.exit_states[predecessor]
    reserved = _reserved_registers(ctx, edge)
    reads = ctx.successor_reads.get(predecessor)
    operands = _edge_operand_values(edge) if reads is not None else set()
    reconcile_edge(
        ctx,
        source,
        ctx.entry_states[block],
        _edge_transfers(ctx, edge),
        predecessor.terminator(),
        reserved,
        edge if len(predecessor.outs) > 1 else None,
    )
    if reads is not None:
        # Reconciliation mutates only the operands of this edge. The cached
        # live-ins are fixed throughout reconciliation.
        reads.update_operands(
            ctx.liveness[block].live_in, operands, _edge_operand_values(edge)
        )

    # Transfers execute before the shared branch, so a live-through restore
    # for one successor is also available to its siblings. Reuse that SSA
    # definition instead of defining the same register twice before the branch.
    # _reserved_registers() then protects it while reconciling later edges.
    if len(predecessor.outs) > 1:
        for value, parameter in ctx.boundary_parameters.get(block, {}).items():
            register = ctx.entry_states[block].register.get(value)
            if register is not None and value not in source.register:
                source.register[value] = register
                source.current[value] = edge.operands[parameter.number].value


def _demote_argument(ctx: RegAllocContext, block: Block, argument: Value) -> None:
    """Decide a block argument lives in memory rather than a register.

    A value in memory needs no block argument at all: the slot is the same one
    on every path into the block, so there is nothing to merge, and a reload
    inside the block is a new value dominated by it.

    What each predecessor has to store is recorded before the IR changes,
    because removing the argument takes the operand naming that value with it.
    Uses of the argument elsewhere turn into reloads as those blocks are
    allocated, which is why the value keeps its identity as a key in
    spill_infos long after it has left the IR.
    """
    if DEBUG:
        print(f"  Demote block argument {argument} to memory")
    _stack_object(ctx, argument)
    loop = ctx.flow.loops.node2loop.get(block) if ctx.flow is not None else None
    if loop is not None and (not loop.depth or loop.members[0] is not block):
        loop = None
    index = argument.number
    for edge in block.ins:
        operand = edge.operands[index]
        operand_value = operand.value
        assert isinstance(operand_value, Value)
        if is_arbitrary(operand_value):
            continue
        ctx.pending_transfers.setdefault(edge, []).append(
            Transfer(operand_value, argument)
        )
        if loop is not None and edge.source in ctx.loop_members[loop]:
            leader = ctx.spill_leader.get(argument, argument)
            ctx.back_edge_order.setdefault(edge, len(ctx.back_edge_order))
            ctx.slot_back_edges.setdefault(leader, []).append(
                (loop, edge, operand_value)
            )
    remove_block_argument(argument)
    ctx.demoted_arguments.append(argument)
    # Incoming transfers define this value in memory. A later boundary may
    # drop a reloaded register copy, but must not store from the removed phi.
    ctx.filled_on_entry.add(argument)


def _join_model_edge(
    ctx: RegAllocContext, block: Block, live_ins: list[Value], next_uses: FlowCursor
) -> BlockEdge:
    """Choose an existing complete location bundle by summed edge frequency.

    Voting independently for each value can create register permutations that
    no predecessor has. Keep registers and stack-copy promises together, and
    ignore dead values and SSA representatives when matching bundles. A tie
    keeps the hottest individual edge, as before.
    """
    voted = _voted_model_edge(ctx, block, live_ins)
    if "join-vote" not in ctx.experiments:
        edges = [edge for edge in block.ins if edge.source in ctx.allocated_blocks]
        cheapest = _call_free_join_model(ctx, block, live_ins, edges, voted, next_uses)
        if cheapest is not None:
            return cheapest
    return voted


def _voted_model_edge(
    ctx: RegAllocContext, block: Block, live_ins: list[Value]
) -> BlockEdge:
    """The bundle of the most frequent edges, as _join_model_edge() says."""
    edges = [edge for edge in block.ins if edge.source in ctx.allocated_blocks]
    hottest = max(edges, key=lambda edge: _edge_weight(ctx, edge))
    # With at most two edges the sum cannot change the chosen bundle. Keep
    # loop entries' memory promises unchanged until every edge is known.
    if len(edges) < 3 or len(edges) != len(block.ins) or not live_ins:
        return hottest
    edges.sort(key=lambda edge: _edge_weight(ctx, edge), reverse=True)
    bundles: dict[
        tuple[tuple[Register | None, bool], ...], tuple[float, BlockEdge]
    ] = {}
    for edge in edges:
        incoming = ctx.exit_states[edge.source]
        locations = tuple(
            (incoming.register.get(value), value in incoming.in_memory)
            for value in live_ins
        )
        weight, representative = bundles.get(locations, (0.0, edge))
        bundles[locations] = weight + _edge_weight(ctx, edge), representative
    return max(bundles.values(), key=lambda bundle: bundle[0])[1]


def _reaches_call_or_loop(ctx: RegAllocContext, block: Block) -> bool:
    """Whether a call or a loop is reachable from the start of `block`: in
    it or in a block after it. Tail calls count; unreachable blocks, which
    the loop forest leaves out, do not."""
    assert ctx.flow is not None
    if ctx.reaching_calls is None:
        function = block.parent
        assert isinstance(function, MIFunction)
        node2loop = ctx.flow.loops.node2loop
        reaching = {
            candidate
            for candidate in function.blocks
            if (loop := node2loop.get(candidate)) is not None
            and (
                loop.depth > 0
                or any(
                    operation.name.has_trait(IS_CALL)
                    for operation in candidate.operations
                )
            )
        }
        work = list(reaching)
        while work:
            for predecessor in predecessor_blocks(work.pop()):
                if predecessor not in reaching:
                    reaching.add(predecessor)
                    work.append(predecessor)
        ctx.reaching_calls = reaching
    return block in ctx.reaching_calls


def _call_free_join_model(
    ctx: RegAllocContext,
    block: Block,
    live_ins: list[Value],
    edges: list[BlockEdge],
    voted: BlockEdge,
    next_uses: FlowCursor,
) -> BlockEdge | None:
    """Unless join-vote, the edge whose location bundle `block`, a join
    outside loops from which neither a call nor a loop is reachable, had
    better take: the one that costs the least reconciliation, None to keep
    the vote's.

    Without a call ahead every live value is read in a register before the
    function returns, or folded as a memory operand. A bundle that keeps a
    value in a register costs a restore or a copy on each edge that brings
    it elsewhere; one that keeps it in memory costs a store on each edge
    that brings it only in a register, and a restore before its next use,
    which may run on fewer paths than the join or fold into the reader
    (gobmk's komaster_trymove and is_ko). Voting by edge frequency counts
    neither: a return join that most paths reach with the caller's values
    in memory made the paths that never left their registers store them,
    and kept the frame setup from moving off those paths
    (doc/regalloc_ideas.md). Without a loop ahead the bundle decides only
    the join's own reconciliation: a loop after it would take the
    registers the bundle leaves it, at a cost this one does not see (zstd's
    ZSTD_btGetAllMatches).

    A bundle may not keep in a register an ordinary value that the vote
    keeps only in memory; the caller's values in callee-saved registers and
    values recreated rather than restored may move either way. An ordinary
    value's restore may fold into its reader, and restoring it on the hot
    edges into the register the cold path left it in pays off only if the
    cold path is taken as often as the static estimate says, which a loop
    guard rarely is (paq8p's ContextMap::mix1, obsequi's pack_safe and
    pack_vuln). The other way, sparing a hot path the store of a value its
    edge brings in a register, stays open (gcc's ggc_alloc).
    """
    if (
        len(edges) < 2
        or len(edges) != len(block.ins)
        or not live_ins
        or _reaches_call_or_loop(ctx, block)
    ):
        return None
    restores = {
        value: min(_weight(ctx, block), next_uses.lookahead(value).use_weight)
        for value in live_ins
    }
    weights = {edge: _edge_weight(ctx, edge) for edge in edges}
    voted_bundle = ctx.exit_states[voted.source]
    others = [
        value
        for value in live_ins
        if not _waits_for_return(value) and not _is_rematerializable(value)
    ]
    candidates = [
        edge
        for edge in edges
        if all(
            value in voted_bundle.register
            or value not in ctx.exit_states[edge.source].register
            for value in others
        )
    ]
    costs = {
        edge: _join_bundle_cost(ctx, edge, live_ins, weights, restores)
        for edge in candidates
    }
    cheapest = min(candidates, key=lambda edge: (costs[edge], -weights[edge]))
    return cheapest if costs[cheapest] < costs[voted] else None


def _join_bundle_cost(
    ctx: RegAllocContext,
    model: BlockEdge,
    live_ins: list[Value],
    weights: dict[BlockEdge, float],
    restores: dict[Value, float],
) -> float:
    """The reconciliation a join costs with `model`'s location bundle, as
    _call_free_join_model() prices it; `restores` holds what restoring or
    recreating a value the bundle keeps in no register costs."""
    bundle = ctx.exit_states[model.source]
    total = 0.0
    for value in live_ins:
        register = bundle.register.get(value)
        in_memory = value in bundle.in_memory
        if register is None:
            total += restores[value]
        for edge, weight in weights.items():
            if edge is model:
                continue
            incoming = ctx.exit_states[edge.source]
            if register is not None and incoming.register.get(value) is not register:
                total += weight
            if (
                in_memory
                and value not in incoming.in_memory
                and value in incoming.register
            ):
                total += weight
    return total


def _entry_state(
    ctx: RegAllocContext, block: Block, next_uses: FlowCursor
) -> AllocState:
    """Where every live value is when `block` starts.

    Live-ins inherit a complete incoming location bundle: the cheapest to
    reconcile at a join outside loops with neither a call nor a loop ahead
    (`_call_free_join_model()`), the most frequent elsewhere.
    Block arguments inherit incoming registers where available, without
    evicting live-ins or filling values that arrive only in memory. Other edges
    reconcile both register and memory requirements using their own actual
    representatives. Joins and loop-header PHIs avoid registers for rare uses
    likely to require another spill or reload. Fixed-register arguments still
    enforce ABI constraints.

    With an unallocated predecessor, rank arguments and live-through values
    together by next use. The pressure budget limits only values needed after
    the loop. A resident value keeps the register it arrives in over body
    preferences unless another loop value claims it; the others follow the
    body's preferences before entry-edge locations.
    Single-predecessor blocks keep inherited locations until pressure or an
    instruction constraint requires a change.
    """
    state = AllocState()
    predecessors = predecessor_blocks(block)
    if is_abnormal_entry(block):
        # Entered with every register clobbered: what lives in is in memory,
        # fixed arguments in their registers (doc/returns_twice.md).
        for value in ctx.liveness[block].live_in:
            if value.owner is not block and _tracked(ctx, value):
                # Stored at the definition, which dominates the block.
                _yield_register(ctx, state, value)
        for argument in _block_arguments(ctx, block):
            argument_type = argument.type
            assert isinstance(argument_type, FixedRegisterResult)
            state.register[argument] = argument_type.register
        return state
    if not predecessors:
        for argument in _block_arguments(ctx, block):
            argument_type = argument.type
            assert isinstance(argument_type, FixedRegisterResult)
            state.register[argument] = argument_type.register
        return state

    allocated = [
        predecessor
        for predecessor in predecessors
        if predecessor in ctx.allocated_blocks
    ]
    assert allocated, (
        f"{get_value_name(block)} is allocated before any of its predecessors"
    )
    live_ins = [value for value in ctx.liveness[block].live_in if _tracked(ctx, value)]
    model_edge = _join_model_edge(ctx, block, live_ins, next_uses)
    model = ctx.exit_states[model_edge.source]
    loop_entry = len(allocated) < len(predecessors)
    if loop_entry:
        # What follows treats the block as its loop's header, which it is
        # while graph/loops.py and _cfg_rpo walk successors in one order: of
        # an irreducible loop, that order picks the header.
        assert ctx.flow is not None
        loop = ctx.flow.loops.node2loop[block]
        assert loop.depth and loop.members[0] is block, (
            f"{get_value_name(block)} is entered before its predecessors "
            "but does not head its loop"
        )
    for value in live_ins:
        assert (
            value in model.register
            or value in model.in_memory
            or _is_rematerializable(value)
        ), (
            f"{value} is live into {get_value_name(block)} but has no "
            f"register, stack slot, or rematerialization recipe at the end of "
            f"{get_value_name(model_edge.source)}"
        )
        if value in model.in_memory:
            state.in_memory.add(value)

        if loop_entry:
            continue

        # Reserved before any argument is placed, so an argument only ever takes
        # a register that is free -- or takes one deliberately, below.
        inherited = model.register.get(value)
        if (
            inherited is not None
            and len(block.ins) > 1
            and _lost_before_use(
                ctx, block, value, inherited, next_uses.lookahead(value)
            )
        ):
            if value not in state.in_memory:
                _yield_register(ctx, state, value)
        elif inherited is not None and _exchanged_on_entry(
            ctx, block, allocated, value
        ):
            state.in_memory.add(value)
        elif inherited is not None:
            state.register[value] = inherited

    # Nearest next use first, so what ends up in memory is what we need last.
    arguments = _block_arguments(ctx, block)
    assigned_units = state.assigned_units() | ctx.unallocatable_units
    entries = [*arguments, *live_ins] if loop_entry else arguments
    budgets = (
        _loop_entry_budgets(ctx, block, entries) if loop_entry else LoopEntryBudget({})
    )
    pending_locations = (
        _loop_entry_locations(ctx, block, entries, next_uses) if loop_entry else {}
    )
    claims: dict[Value, RegisterUnits] = {}
    if loop_entry:
        # Values that arrive in a register are placed before the arguments
        # and anything restored from memory: restoring a loop value into the
        # register of an outer one costs a store and a restore of the outer
        # value around the loop as well as the restore itself, and pays only
        # with enough rounds. Arguments and memory values take what is left.
        # A resident value keeps its register where it can: moving it for a
        # preference of another value costs the move on every entry.
        resident = [
            value
            for value in entries
            if value.owner is not block
            and any(
                value in ctx.exit_states[predecessor].register
                for predecessor in allocated
            )
        ]
        others = [value for value in entries if value not in resident]
        claims = _loop_entry_claims(ctx, block, entries, next_uses, allocated)
        wanted = _loop_entry_claims(
            ctx, block, entries, next_uses, allocated, clobbered_too=True
        )
        homes = {
            value: _incoming_home(ctx, block, value, allocated) for value in resident
        }
    ordered = (
        chain(
            _loop_entry_order(ctx, state, next_uses, resident),
            _loop_entry_order(ctx, state, next_uses, others),
        )
        if loop_entry
        else iter(
            sorted(
                entries,
                key=lambda value: (
                    _next_use_distance(next_uses, value),
                    ctx.value_order[value],
                ),
            )
        )
    )
    for argument in ordered:
        pending_locations.pop(argument, None)
        reserved_units = 0
        for units in pending_locations.values():
            reserved_units |= units
        if loop_entry and argument.owner is block:
            for other, units in wanted.items():
                if other is not argument:
                    reserved_units |= units
        if loop_entry and argument.owner is not block:
            claimed_units = 0
            for other, units in claims.items():
                if other is not argument:
                    claimed_units |= units
            # A resident value that cannot keep its own register does not
            # take another resident value's: that would only move the cost.
            reserved_homes = 0
            for other, home in homes.items():
                if other is not argument and home is not None:
                    reserved_homes |= home.register_units
            _place_loop_live_in(
                ctx,
                block,
                state,
                argument,
                allocated,
                next_uses,
                budgets,
                reserved_units,
                claimed_units,
                reserved_homes,
            )
            assigned_units = state.assigned_units() | ctx.unallocatable_units
            continue
        carried = ctx.carried.get(argument)
        if (
            carried is not None
            and carried.value in model.in_memory
            and ctx.spill_leader.get(argument)
            is ctx.spill_leader.get(carried.value, carried.value)
        ):
            # The slot it shares already holds its bits: losing the register
            # inside the loop needs no store.
            _stack_object(ctx, argument)
            state.in_memory.add(argument)
            ctx.filled_on_entry.add(argument)
        if carried is None and isinstance(argument.type, RegisterClassResult):
            incoming = _origin(ctx, model_edge.operands[argument.number].value)
            ahead = next_uses.lookahead(argument)
            if (
                incoming in model.in_memory
                and ctx.spill_leader.get(argument, argument)
                is ctx.spill_leader.get(incoming, incoming)
                and all(
                    _clobbered(ahead.affinity_clobbers, register)
                    for register in argument.type.register_class
                )
            ):
                # Preserve the existing stack copy when no register can
                # avoid a later clobber, including across phi transfers.
                # Other edges reconcile both the register and stack copy.
                _stack_object(ctx, argument)
                state.in_memory.add(argument)
                ctx.filled_on_entry.add(argument)
        if (
            carried is None
            and not loop_entry
            and argument not in state.in_memory
            and isinstance(argument.type, RegisterClassResult)
            and _join_keeps_slot(ctx, block, argument)
        ):
            # The edges that bring the argument in its slot outweigh those
            # that store it there, and its bits reach that slot downstream
            # anyway: keeping the copy saves the store where it is due.
            _stack_object(ctx, argument)
            state.in_memory.add(argument)
            ctx.filled_on_entry.add(argument)
        argument_type = argument.type
        if isinstance(argument_type, FixedRegisterResult):
            # Entry and exit arguments are pinned by the calling convention.
            register = argument_type.register
            assert _available(assigned_units, register)
            state.register[argument] = register
            assigned_units |= register.register_units
            continue
        assert isinstance(argument_type, RegisterClassResult)
        banks = [bank for bank in ctx.pressure_banks if bank.domain(argument.type)]
        if (
            loop_entry
            and "entry-unread-to-memory" in ctx.experiments
            and budgets.fits(banks, next_uses, argument)
            and not budgets.header_fits(banks)
            and argument.owner is block
            and not _read_in_block(ctx, block, argument)
        ):
            # The header has no register for it even with every dormant
            # resident out: one of theirs would be taken back as well.
            _demote_argument(ctx, block, argument)
            state.in_memory.add(argument)
            continue
        if loop_entry and not (
            budgets.fits(banks, next_uses, argument)
            and (
                budgets.header_fits(banks)
                or argument.owner is not block
                or _read_in_block(ctx, block, argument)
            )
        ):
            # A dormant resident's register leaves the loop's pressure as it
            # is: trade it where turning that value out costs less.
            exchanged = _exchange_dormant_live_in(
                ctx,
                block,
                state,
                next_uses,
                argument,
                argument_type.register_class,
                assigned_units,
                allocated,
            )
            if exchanged is None:
                _demote_argument(ctx, block, argument)
                state.in_memory.add(argument)
                continue
            state.register[argument] = exchanged
            assigned_units = state.assigned_units() | ctx.unallocatable_units
            continue
        register = _argument_register(
            ctx,
            block,
            argument,
            argument_type,
            assigned_units,
            allocated,
            reserved_units,
        )
        avoid_units = 0
        if loop_entry:
            avoid_units = _loop_entry_clobbers(
                ctx,
                block,
                next_uses.lookahead(argument).affinity_clobbers
                | _carried_preferences(ctx, block, argument, allocated)[0],
            )
        if loop_entry and (register is None or _clobbered(avoid_units, register)):
            displaced = _displaced_live_in(
                ctx,
                state,
                next_uses,
                argument_type.register_class,
                assigned_units,
                avoid_units,
                _next_use_distance(next_uses, argument),
                _incoming_units(ctx, block, argument, allocated),
            )
            if displaced is not None:
                value, freed = displaced
                del state.register[value]
                _yield_register(ctx, state, value)
                assigned_units &= ~freed.register_units
                register = _argument_register(
                    ctx,
                    block,
                    argument,
                    argument_type,
                    assigned_units,
                    allocated,
                    reserved_units,
                )
        elif loop_entry and _takes_pending_home(
            ctx,
            block,
            argument,
            register,
            pending_locations,
            allocated,
            next_uses,
            assigned_units,
        ):
            assert register is not None
            owners = [
                _next_use_distance(next_uses, other)
                for other, units in pending_locations.items()
                if _clobbered(units, register)
            ]
            displaced = _displaced_live_in(
                ctx,
                state,
                next_uses,
                argument_type.register_class,
                assigned_units,
                avoid_units | reserved_units,
                max(_next_use_distance(next_uses, argument), *owners),
                _incoming_units(ctx, block, argument, allocated),
            )
            if displaced is not None:
                value, freed = displaced
                del state.register[value]
                _yield_register(ctx, state, value)
                assigned_units &= ~freed.register_units
                register = freed
        if (
            register is None
            and not loop_entry
            and carried is None
            and "no-join-free-register" not in ctx.experiments
            and _next_use_distance(next_uses, argument) < LOOP_EXIT_PENALTY
            and _stored_on_some_edge(ctx, block, argument, allocated)
        ):
            # No edge brings the argument in a register, but it is read
            # before the loop is left: in memory, an edge stores it into its
            # slot and the read reloads it. A free register costs at most
            # the edge's reload. Where every edge has its value in memory
            # already, the read folds or reloads it as cheaply. Failing a
            # free register, Belady at a join as at a loop entry: a value
            # living through that is read later gives up its register.
            register = _available_from_class(
                assigned_units | reserved_units, argument_type.register_class
            )
            displaced = (
                None
                if register is not None
                or "no-join-displaces-live-in" in ctx.experiments
                else _displaced_live_in(
                    ctx,
                    state,
                    next_uses,
                    argument_type.register_class,
                    assigned_units,
                    reserved_units,
                    _next_use_distance(next_uses, argument),
                    _incoming_units(ctx, block, argument, allocated),
                )
            )
            if displaced is not None:
                value, freed = displaced
                del state.register[value]
                _yield_register(ctx, state, value)
                assigned_units &= ~freed.register_units
                register = freed
        # An invariant read only by fixed/tied operands gains nothing from
        # a header register that the loop clobbers: it forces restoration on
        # the fast backedges even when only the slow call needs its bits.
        if (
            register is None
            or (
                loop_entry
                and carried is not None
                and _clobbered(avoid_units, register)
                and not _reads_in_place(ctx, argument, carried.loop)
            )
            or (
                len(block.ins) > 1
                and carried is None
                and _lost_before_use(
                    ctx, block, argument, register, next_uses.lookahead(argument)
                )
            )
        ):
            _demote_argument(ctx, block, argument)
            # Every predecessor stores into the slot on its way here, so the
            # argument arrives in memory.
            state.in_memory.add(argument)
            continue
        state.register[argument] = register
        assigned_units |= register.register_units
        if loop_entry:
            budgets.consume(banks)
            if argument.owner is block and not _read_in_block(ctx, block, argument):
                budgets.consume_header(banks)
    return state


def _join_keeps_slot(ctx: RegAllocContext, block: Block, argument: Value) -> bool:
    """Whether a join argument should keep the stack copy that some of its
    edges bring: the edges whose value is not in the slot then store it, and
    so do those of the joins it feeds in the same slot, and that is cheaper
    than the store due where its bits flow into a slot downstream
    (_slot_needed_after()).

    An interpreter's dispatch join takes the operand pointer of the last
    round from its slot on most edges and a new one on the edge that computes
    it; the back edge passes it on to the header argument, demoted into the
    same slot. Without the copy the back edge stores it on every round, and
    every case that evicts it stores it again. A store on an edge out of a
    block that only jumps costs that jump too.
    """
    if "join-drops-slot" in ctx.experiments:
        return False
    leader = ctx.spill_leader.get(argument, argument)
    if leader not in ctx.spill_groups:
        return False
    filled = unfilled = 0.0
    for edge in block.ins:
        if edge.source not in ctx.allocated_blocks:
            return False
        incoming = _origin(ctx, edge.operands[argument.number].value)
        if is_arbitrary(incoming):
            continue
        weight = _edge_weight(ctx, edge)
        if (
            incoming in ctx.exit_states[edge.source].in_memory
            and ctx.spill_leader.get(incoming, incoming) is leader
        ):
            filled += weight
        else:
            unfilled += _store_weight(edge, weight)
    if filled == 0.0:
        return False
    need, downstream = _slot_needed_after(ctx, block, argument, leader)
    return unfilled + downstream < need


def _store_weight(edge: BlockEdge, weight: float) -> float:
    """What a store on `edge` costs, by frequency. A block with only its
    jump, as critical edge splitting leaves them, goes in layout while
    empty; a store keeps it, and it jumps unless it falls through, in place
    of another block."""
    return 2 * weight if len(edge.source.operations) == 1 else weight


def _slot_needed_after(
    ctx: RegAllocContext, block: Block, argument: Value, leader: Value
) -> tuple[float, float]:
    """How often the bits of `argument` are stored into its slot on the back
    edges of the loops around `block`: the edges that pass it, or a join
    argument it feeds in the same slot, to a header argument demoted into
    that slot. A store on an edge into a loop runs once per entry, no more
    often than those into the join.

    Second, what the joins it feeds on the way cost if they keep the copy
    too, as they must for the back edge to find it in the slot: their edges
    that bring another value store it. A chain of conditional updates, one
    join after the other, pays that at every join for one store saved."""
    demoted: dict[Value, list[BlockEdge]] = {}
    for loop, edge, source in ctx.slot_back_edges.get(leader, ()):
        if block in ctx.loop_members[loop]:
            demoted.setdefault(source, []).append(edge)
    if not demoted:
        return 0.0, 0.0
    need = 0.0
    # In walk order: the downstream costs are summed in it.
    chain: dict[Value, None] = {argument: None}
    feeders: dict[Value, list[Value]] = {}
    work = [argument]
    while work:
        value = work.pop()
        # A previous argument may have skipped an ARBITRARY input. Restore
        # pending edge order even when this slot saw the edges in another order.
        if edges := demoted.get(value):
            edges.sort(key=ctx.back_edge_order.__getitem__)
            for edge in edges:
                need += _edge_weight(ctx, edge)
        for use in value.uses:
            if not isinstance(use, BlockEdgeOperand):
                continue
            target = use.owner.dest.arguments[use.number]
            if ctx.spill_leader.get(target, target) is not leader:
                continue
            feeders.setdefault(target, []).append(value)
            if target not in chain:
                chain[target] = None
                work.append(target)
    if need == 0.0:
        return 0.0, 0.0
    if "join-slot-whole-chain" not in ctx.experiments:
        chain = _reaching_priced_edges(chain, demoted, feeders)
    in_slot = set(ctx.demoted_arguments) | ctx.filled_on_entry
    downstream = 0.0
    for target in chain:
        if target is not argument:
            downstream += _chain_join_cost(ctx, target, chain, in_slot, leader)
    return need, downstream


def _reaching_priced_edges(
    chain: dict[Value, None],
    demoted: dict[Value, list[BlockEdge]],
    feeders: dict[Value, list[Value]],
) -> dict[Value, None]:
    """The members of `chain` whose bits reach an edge in `demoted`: only
    their joins have to keep the copy for that edge to find it in the slot.
    A join behind the loop's exits, such as a return block most paths reach
    without this value, or one on a branch whose value never gets to a
    priced back edge, may drop it."""
    work = [value for value in chain if value in demoted]
    reaching = set(work)
    while work:
        for feeder in feeders.get(work.pop(), ()):
            if feeder not in reaching:
                reaching.add(feeder)
                work.append(feeder)
    return {value: None for value in chain if value in reaching}


def _chain_join_cost(
    ctx: RegAllocContext,
    target: Value,
    chain: dict[Value, None],
    in_slot: ValueSet,
    leader: Value,
) -> float:
    """What the argument `target` of a join downstream stores on its edges
    when it keeps the stack copy too: those that bring neither a value of
    the chain nor one already in the slot."""
    join = target.owner
    assert isinstance(join, Block)
    cost = 0.0
    for edge in join.ins:
        incoming = _origin(ctx, edge.operands[target.number].value)
        if is_arbitrary(incoming) or incoming in chain:
            continue
        if ctx.spill_leader.get(incoming, incoming) is leader and (
            incoming in in_slot
            or (
                edge.source in ctx.allocated_blocks
                and incoming in ctx.exit_states[edge.source].in_memory
            )
        ):
            continue
        cost += _store_weight(edge, _edge_weight(ctx, edge))
    return cost


def _exchanged_on_entry(
    ctx: RegAllocContext, block: Block, allocated: list[Block], value: Value
) -> bool:
    """With the exchange at calls, whether a join outside loops had better
    take the caller's value `value` waiting for the return
    (_waits_for_return()) in memory, since a predecessor brings it there
    only: an exchange at a call gave its register to a value read after
    calls, and restoring it at the join would undo that for the calls after
    it. The other predecessors
    store it on their edges, so only where they run no more often than the
    edges bringing it in memory, which would otherwise restore it; it is
    restored at the returns. Without a call in or after the join, restoring
    it on the edges that bring it in memory costs less, and keeps the store
    off the paths that have no call.
    """
    assert ctx.flow is not None
    if (
        not ctx.call_positions
        or len(allocated) < 2
        or ctx.flow.loops.node2loop[block].depth > 0
        or not _waits_for_return(value)
        or block not in ctx.calls_ahead
    ):
        return False
    in_memory = in_register = 0.0
    for edge in block.ins:
        if edge.source not in ctx.allocated_blocks:
            continue
        incoming = ctx.exit_states[edge.source]
        if value in incoming.register:
            in_register += _edge_weight(ctx, edge)
        elif value in incoming.in_memory:
            in_memory += _edge_weight(ctx, edge)
    return in_memory > 0.0 and in_register <= in_memory


def _lost_before_use(
    ctx: RegAllocContext, block: Block, value: Value, register: Register, ahead: Summary
) -> bool:
    """Whether a loop join's incoming register cannot profitably reach a use.

    An unavoidable local clobber before its first read makes the register
    useless even for hot later reads. Otherwise keep the cold-use policy:
    reject a register only when the next reads run less than a quarter as
    often as the join and it may be clobbered, or arrives mostly in memory.
    Keeping the stack home stores only where the value changes, rather than
    restoring it at a join merely to spill it again before a call.
    """
    assert ctx.flow is not None
    loop = ctx.flow.loops.node2loop.get(block)
    if (
        loop is None
        or loop.depth == 0
        or not isinstance(value.type, RegisterClassResult)
    ):
        return False
    # A clobber in this block before the first use destroys the incoming
    # register on every path. Restoring it at the join can only feed a spill,
    # regardless of how often a later block is expected to read the value.
    if _clobbered(ahead.local_before_use, register):
        return True
    use_weight = ahead.use_weight
    if (
        "dispatch-nearest-reader" not in ctx.experiments
        and len(block.outs) >= DISPATCH_SUCCESSORS
    ):
        # The nearest reader is one successor of many, and how often it
        # runs says nothing of the others: the rounds that read the value
        # do (_dispatch_reads()).
        share = _dispatch_reads(ctx, block).get(value, 0.0)
        use_weight = max(use_weight, share * _weight(ctx, block))
    if 4 * use_weight >= _weight(ctx, block):
        return False
    if _header_keeps(ctx, block, loop, value, register):
        return False
    return _clobbered(ahead.may_clobber, register) or _arrives_in_memory(
        ctx, block, value
    )


# Blocks _header_keeps() walks from a join to its loop's header at most.
_HEADER_WALK_BLOCKS = 32


def _header_keeps(
    ctx: RegAllocContext,
    block: Block,
    loop: Loop[Block],
    value: Value,
    register: Register,
) -> bool:
    """Whether the header of `loop`, the innermost loop of join `block`,
    already holds live-through `value` in `register` and nothing between the
    join and the back edges to the header takes that register: for a value
    with a home in memory, in a loop that calls, where some edge into the
    join has its stack copy; for a rematerializable value, in any
    loop, where every edge into the join brings it in `register`.

    The header then wants the value in `register` on every round. Turning it
    out at the join for a rare read does not spare a restore: it moves the
    restore from the edges that bring the value here in memory to the back
    edges, which run whenever the join does, or adds one there where every
    edge brings it in `register`. Stanford Queens' `Try` reloaded two
    invariants on every round for a recursive call that few rounds make,
    which had stored them; libjpeg-turbo's `consume_data` reloaded two on
    every round of a scan whose every edge into the latch held them.

    A rematerializable value turned out there is recreated in the header's
    register by the back edges on every round (no-header-keeps-recipes
    leaves it to that). Puzzle's `Trial` under PGO recreated three symbol
    addresses on each round of an inner loop that never reads them, for the
    outer loop's rare reads.
    """
    header = loop.members[0]
    assert isinstance(header, Block)
    boundary = ctx.entry_states.get(header)
    if boundary is None or boundary.register.get(value) is not register:
        return False
    recipe = _is_rematerializable(value)
    if recipe and "no-header-keeps-recipes" in ctx.experiments:
        # Recreated where it is needed, at no restore's cost.
        return False
    if not recipe and loop not in ctx.calling_loops:
        return False
    if recipe and any(
        incoming.register.get(value) is not register
        for incoming in (ctx.exit_states.get(edge.source) for edge in block.ins)
        if incoming is not None
    ):
        # An edge that lost the register would recreate the value on its
        # way back to the header on every round that takes it.
        return False
    if not recipe and not any(
        value in incoming.in_memory
        for incoming in (ctx.exit_states.get(edge.source) for edge in block.ins)
        if incoming is not None
    ):
        # No stack copy to fall back on: the join rule decides.
        return False
    members = ctx.loop_members[loop]
    seen = {block}
    work = [block]
    while work:
        current = work.pop()
        for operation in current.operations:
            if _clobbered(_operation_clobbers(operation), register):
                return False
        for successor in successor_blocks(current):
            if successor is header or successor in seen or successor not in members:
                # Paths that leave the loop take the value along as it is.
                continue
            if len(seen) == _HEADER_WALK_BLOCKS:
                return False
            seen.add(successor)
            work.append(successor)
    return True


def _arrives_in_memory(ctx: RegAllocContext, block: Block, value: Value) -> bool:
    """Whether most of what flows into argument `value` of `block`, weighed by
    how often each allocated predecessor runs, comes from memory: a join that
    the paths through a loop reach mostly with the value of a demoted loop
    argument, unchanged."""
    if value.owner is not block:
        return False
    in_memory = in_register = 0.0
    for edge in block.ins:
        exit_state = ctx.exit_states.get(edge.source)
        if exit_state is None:
            continue
        incoming = edge.operands[value.number].value
        weight = _weight(ctx, edge.source)
        if incoming in exit_state.register:
            in_register += weight
        elif incoming in exit_state.in_memory:
            in_memory += weight
    return in_memory > in_register


def _loop_entry_clobbers(
    ctx: RegAllocContext, block: Block, clobbers: RegisterUnits
) -> RegisterUnits:
    """Prefer survival across hazards in the loop, not after its exits."""
    assert ctx.flow is not None
    loop = ctx.flow.loops.node2loop[block]
    return clobbers & ctx.loop_clobbers[loop]


def _loop_entry_priority(
    ctx: RegAllocContext,
    next_uses: FlowCursor,
    assigned: RegisterUnits,
    value: Value,
) -> tuple[int, bool, int]:
    ahead = next_uses.lookahead(value)
    preferred = any(
        _available(assigned, hint.register)
        and not _clobbered(
            _loop_entry_clobbers(ctx, next_uses.block.block, ahead.may_clobber),
            hint.register,
        )
        for hint in ahead.hints
    )
    # Among equally urgent values, satisfy available use preferences before
    # letting an unpreferred choice consume one of those registers.
    return _next_use_distance(next_uses, value), not preferred, ctx.value_order[value]


def _takes_pending_home(
    ctx: RegAllocContext,
    block: Block,
    argument: Value,
    register: Register | None,
    pending_locations: dict[Value, RegisterUnits],
    allocated: list[Block],
    next_uses: FlowCursor,
    assigned_units: RegisterUnits,
) -> bool:
    """Whether loop entry `block` gives `argument`, for want of another, a
    register another loop value still to be placed arrives in, while the
    loop calls, and more of the values that live across its clobbers remain
    than free registers survive them, but no more than survive them at all.

    That value then has to move as well, and whatever it takes in turn, a
    chain of copies on every entry into the loop. With registers short,
    some value goes out of its register for the loop anyway; taking it out
    now leaves the arriving one where it is. A register `argument` arrives
    in itself or wants for a use of its own is no such case.
    """
    if register is None or _clobbered(
        _incoming_units(ctx, block, argument, allocated), register
    ):
        return False
    argument_type = argument.type
    assert isinstance(argument_type, RegisterClassResult)
    hints = (
        *next_uses.lookahead(argument).hints,
        *_carried_preferences(ctx, block, argument, allocated)[1],
    )
    if any(hint.register is register for hint in hints):
        return False
    pending = [
        other
        for other in pending_locations
        if other is not argument
        and isinstance(other.type, RegisterClassResult)
        and any(
            member in argument_type.register_class
            for member in other.type.register_class
        )
        # Only values living across a clobber of the loop compete for the
        # registers that survive it.
        and _loop_entry_clobbers(
            ctx, block, next_uses.lookahead(other).affinity_clobbers
        )
    ]
    if not any(_clobbered(pending_locations[other], register) for other in pending):
        return False
    assert ctx.flow is not None
    loop = ctx.flow.loops.node2loop[block]
    if loop not in ctx.calling_loops:
        # Without a call, the values the loop has no room for can go to
        # memory instead; nothing says a resident has to.
        return False
    clobbers = ctx.loop_clobbers[loop]
    surviving = sum(
        1
        for candidate in argument_type.register_class
        if _available(assigned_units, candidate) and not _clobbered(clobbers, candidate)
    )
    # Where more values cross the loop's clobbers than registers survive
    # them at all, the next-use order decides which go to memory, and an
    # early displacement only hands one of them a register another wanted:
    # Lua's dispatch loop then reloaded a value on its hot paths.
    room = sum(
        1
        for candidate in argument_type.register_class
        if not _clobbered(clobbers | ctx.unallocatable_units, candidate)
    )
    return surviving < len(pending) + 1 <= room


def _loop_entry_locations(
    ctx: RegAllocContext, block: Block, entries: list[Value], next_uses: FlowCursor
) -> dict[Value, RegisterUnits]:
    """Soft reservations for incoming locations of pending loop-used values."""
    locations: dict[Value, RegisterUnits] = {}
    for value in entries:
        # Dormant values may use spare registers, but should not redirect the
        # loop's working values just to preserve an incoming callee-save value.
        if _next_use_distance(next_uses, value) >= LOOP_EXIT_PENALTY:
            continue
        units = 0
        for edge in block.ins:
            state = ctx.exit_states.get(edge.source)
            if state is None:
                continue
            incoming = (
                edge.operands[value.number].value if value.owner is block else value
            )
            register = state.register.get(incoming)
            if register is not None:
                units |= register.register_units
        locations[value] = units
    return locations


def _loop_entry_order(
    ctx: RegAllocContext,
    state: AllocState,
    next_uses: FlowCursor,
    values: list[Value],
) -> Iterator[Value]:
    """Reevaluate register preferences as each equally urgent value is placed."""
    values.sort(key=lambda value: _next_use_distance(next_uses, value))
    for _, group in groupby(
        values, key=lambda value: _next_use_distance(next_uses, value)
    ):
        pending = list(group)
        while pending:
            assigned = state.assigned_units() | ctx.unallocatable_units
            index = min(
                range(len(pending)),
                key=lambda i: _loop_entry_priority(
                    ctx, next_uses, assigned, pending[i]
                ),
            )
            yield pending.pop(index)


@dataclass(slots=True)
class LoopEntryBudget:
    remaining: dict[str, int]
    # The registers the header block leaves for the arguments it does not
    # read, at the point where its temporaries and the entering values it
    # reads need the most. Empty under entry-admits-unread and for a header
    # that clobbers registers.
    header: dict[str, int] = field(default_factory=dict)

    def header_fits(self, banks: list[PressureBank]) -> bool:
        return all(self.header.get(bank.name, 1) > 0 for bank in banks)

    def fits(
        self, banks: list[PressureBank], next_uses: FlowCursor, value: Value
    ) -> bool:
        return _next_use_distance(next_uses, value) < LOOP_EXIT_PENALTY or all(
            self.remaining[bank.name] > 0 for bank in banks
        )

    def consume(self, banks: list[PressureBank]) -> None:
        for bank in banks:
            self.remaining[bank.name] -= 1

    def consume_header(self, banks: list[PressureBank]) -> None:
        for bank in banks:
            if bank.name in self.header:
                self.header[bank.name] -= 1


def _entering(ctx: RegAllocContext, value: Value) -> Value:
    """The value that `value` holds the bits of where it is a header
    argument standing in for one through a loop, itself otherwise. The
    operations of the loop name that value until its blocks are allocated.
    """
    while (carried := ctx.carried.get(value)) is not None:
        value = carried.value
    return value


def _read_in_block(ctx: RegAllocContext, block: Block, value: Value) -> bool:
    """Whether an operation of `block` reads `value`, or the value it
    stands in for (_entering())."""
    while True:
        for use in value.uses:
            if isinstance(use, OpOperand) and use.owner.block is block:
                return True
        carried = ctx.carried.get(value)
        if carried is None:
            return False
        value = carried.value


def _loop_entry_budgets(
    ctx: RegAllocContext, block: Block, entries: list[Value]
) -> LoopEntryBudget:
    """Reserve loop demand before admitting values only needed after the loop."""
    assert ctx.flow is not None
    loop = ctx.flow.loops.node2loop[block]
    peak = ctx.loop_pressure.get(loop, {})
    budgets = LoopEntryBudget({})
    for bank in ctx.pressure_banks:
        incoming = sum(
            1
            for value in entries
            if bank.domain(value.type)
            and (
                value.owner is block or value_block(value) not in ctx.loop_members[loop]
            )
        )
        internal = max(0, peak.get(bank.name, 0) - incoming)
        budgets.remaining[bank.name] = max(0, len(bank.registers) - internal)
        if "entry-admits-unread" not in ctx.experiments:
            demand = _header_demand(ctx, block, bank)
            if demand is not None:
                budgets.header[bank.name] = len(bank.registers) - demand
    return budgets


def _header_demand(
    ctx: RegAllocContext, block: Block, bank: PressureBank
) -> int | None:
    """The most registers of `bank` that `block` needs at once for the
    values it defines and the arguments it reads, or None if the block
    clobbers registers.

    An argument counts from the block's start to its last read there, or
    to the end if it lives on. A value the block defines counts while it
    is live. Neither counts with a recipe: such a value yields its
    register at no cost and is recreated where it is read, as the
    constants hoisted in front of an inner loop are. Values that live
    through the block do not count either, read there or not: one that
    yields is restored for its read, or read in its slot, which costs
    less than keeping an argument out that changes on every round. Across
    a call the question is which registers survive, not how many are
    left, and other rules answer it.
    """
    # An argument standing in for a value and that value are one.
    counted = {
        _entering(ctx, argument)
        for argument in _block_arguments(ctx, block)
        if bank.domain(argument.type)
        and _read_in_block(ctx, block, argument)
        and not _is_rematerializable(_origin(ctx, _entering(ctx, argument)))
    }
    live = set()
    for value in ctx.liveness[block].live_out:
        entering = _entering(ctx, value)
        if entering in counted:
            live.add(entering)
        elif _is_temporary(block, bank, value):
            live.add(value)
    for edge in block.outs:
        for operand in edge.operands:
            value = operand.value
            entering = _entering(ctx, value)
            if entering in counted:
                live.add(entering)
            elif _is_temporary(block, bank, value):
                live.add(value)
    peak = len(live)
    for operation in reversed(block.operations):
        if operation.name.has_trait(MI_CLOBBERS):
            return None
        peak = max(peak, len(live))
        live.difference_update(operation.results)
        for operand in operation.operands:
            value = operand.value
            entering = _entering(ctx, value)
            if entering in counted:
                live.add(entering)
            elif _is_temporary(block, bank, value):
                live.add(value)
    return max(peak, len(live))


def _is_temporary(block: Block, bank: PressureBank, value: Value) -> bool:
    return (
        isinstance(value.owner, Operation)
        and value.owner.block is block
        and bool(bank.domain(value.type))
        and not _is_rematerializable(value)
    )


def _loop_entry_claims(
    ctx: RegAllocContext,
    block: Block,
    entries: list[Value],
    next_uses: FlowCursor,
    allocated: list[Block],
    clobbered_too: bool = False,
) -> dict[Value, RegisterUnits]:
    """The registers each loop-used value wants on most rounds: those of its
    fixed-register uses, and for an argument those its back edges carry the
    next value in. A resident live-in leaves such a register to that value:
    a copy there would recur every round, where its own costs once at entry.

    A register the loop clobbers serves a value's use in it on the first
    round only, so it is no claim against a resident value: that value is
    placed there again on every round whatever register it enters in. It
    still counts with `clobbered_too`, for an argument choosing among
    registers it has no preference of its own for: one that is wanted
    afresh every round is best left free, or the value wanting it copies
    there every round."""
    assert ctx.flow is not None
    claims: dict[Value, RegisterUnits] = {}
    threshold = 0.5 * _weight(ctx, block)
    clobbered = (
        0 if clobbered_too else ctx.loop_clobbers[ctx.flow.loops.node2loop[block]]
    )
    for value in entries:
        if _next_use_distance(next_uses, value) >= LOOP_EXIT_PENALTY:
            continue
        hints = next_uses.lookahead(value).hints
        if clobbered_too:
            # Only what the next value's definition wants: a use of the
            # entering value itself in a clobbered register is served from
            # wherever the value survives the clobber, every round alike.
            hints = ()
        if value.owner is block:
            hints = (*hints, *_carried_preferences(ctx, block, value, allocated)[1])
        units = 0
        for hint in hints:
            if hint.weight >= threshold and not _clobbered(clobbered, hint.register):
                units |= hint.register.register_units
        if units:
            claims[value] = units
    return claims


def _incoming_units(
    ctx: RegAllocContext, block: Block, value: Value, allocated: list[Block]
) -> RegisterUnits:
    """The registers `value` arrives in on the allocated edges into `block`;
    for an argument, those of the values the edges pass it."""
    units = 0
    for edge in block.ins:
        if edge.source not in allocated:
            continue
        incoming = edge.operands[value.number].value if value.owner is block else value
        register = ctx.exit_states[edge.source].register.get(incoming)
        if register is not None:
            units |= register.register_units
    return units


def _incoming_home(
    ctx: RegAllocContext, block: Block, value: Value, allocated: list[Block]
) -> Register | None:
    """The register `value` arrives in on the most frequent allocated edge."""
    weights: dict[Register, float] = {}
    for edge in block.ins:
        if edge.source not in allocated:
            continue
        register = ctx.exit_states[edge.source].register.get(value)
        if register is not None:
            weights[register] = weights.get(register, 0.0) + _edge_weight(ctx, edge)
    home = max(weights.items(), key=lambda item: item[1], default=None)
    return None if home is None else home[0]


def _dispatch_reads(ctx: RegAllocContext, block: Block) -> dict[Value, float]:
    """For each value, the share of `block`'s outgoing edges, by frequency, from
    which a path reads it before coming back to `block`. A successor counts
    by how often its round reads the value, the frequencies of the reading
    blocks relative to the successor's and at most one: a read on a path
    that hardly ever runs, such as the comparison of a promoted indirect
    call in a deallocation, weighs what that path does.
    `dispatch-counts-any-read` counts the successor whole for any read."""
    known = ctx.dispatch_reads.get(block)
    if known is not None:
        return known
    total = sum(_edge_weight(ctx, edge) for edge in block.outs)
    by_frequency = "dispatch-counts-any-read" not in ctx.experiments
    shares: dict[Value, float] = {}
    for edge in block.outs:
        read: dict[Value, float] = {}
        entry = _weight(ctx, edge.dest)
        seen = {block}
        pending = [edge.dest]
        while pending:
            current = pending.pop()
            if current in seen:
                continue
            seen.add(current)
            values = {
                _origin(ctx, operand.value)
                for operation in current.operations
                for operand in operation.operands
            }
            for out in current.outs:
                values.update(_origin(ctx, operand.value) for operand in out.operands)
                pending.append(out.dest)
            reads = 1.0
            if by_frequency and entry > 0:
                reads = min(_weight(ctx, current) / entry, 1.0)
            for value in values:
                read[value] = min(read.get(value, 0.0) + reads, 1.0)
        share = _edge_weight(ctx, edge) / total if total else 0.0
        for value, reads in read.items():
            shares[value] = shares.get(value, 0.0) + share * reads
    ctx.dispatch_reads[block] = shares
    return shares


def _rarely_read_after_dispatch(
    ctx: RegAllocContext, block: Block, state: AllocState, value: Value
) -> bool:
    """Whether loop entry `block`, a dispatch to many successors, does better
    without `value` in a register: it costs nothing to leave there, having
    a stack copy or a recipe, `block` does not read it, and fewer than a
    quarter of the successors do before the dispatch runs again.

    The nearest next use is that of the handler that reads the value
    soonest, however few of them do. Restoring such a value in front of the
    dispatch costs every round what only those handlers need.
    """
    if len(block.outs) < DISPATCH_SUCCESSORS:
        return False
    if value not in state.in_memory and not _is_rematerializable(value):
        return False
    if any(
        _origin(ctx, operand.value) is value
        for operation in block.operations
        for operand in operation.operands
    ):
        return False
    if "dispatch-keeps-recipes" not in ctx.experiments and _is_rematerializable(value):
        # Made again where it is read, it costs one instruction there, in
        # the rounds that read it; held here, it costs the register every
        # round and its recipe again behind every handler that lost it.
        return True
    return 4 * _dispatch_reads(ctx, block).get(value, 0.0) < 1.0


def _defer_guarded_recipe(
    ctx: RegAllocContext, block: Block, value: Value, next_uses: FlowCursor
) -> bool:
    """Keep recipes out of a profiled loop header that rarely reaches a read.

    A register at the header obliges every incoming edge to supply it. If
    the other arm skips all the reads, restoring at those reads can cost
    less than recreating it on a hot backedge that lost the register.
    Require an exclusive cold successor that dominates every read so a
    short next-use distance on one arm does not stand for both.
    """
    if (
        len(block.outs) != 2
        or not has_profiled_probabilities(block)
        or not _is_rematerializable(value)
    ):
        return False
    weight = _weight(ctx, block)
    if 4 * next_uses.lookahead(value).use_weight >= weight:
        return False
    left, right = block.outs
    left_weight = _edge_weight(ctx, left)
    right_weight = _edge_weight(ctx, right)
    cold = left.dest if left_weight <= right_weight else right.dest
    if len(cold.ins) != 1 or 8 * min(left_weight, right_weight) > weight:
        return False
    assert ctx.dominators is not None
    for use in value.uses:
        if isinstance(use, OpOperand):
            reader = use.owner.block
        else:
            assert isinstance(use, BlockEdgeOperand)
            reader = use.owner.source
        if not ctx.dominators.dominates(cold, reader):
            return False
    return True


def _place_loop_live_in(
    ctx: RegAllocContext,
    block: Block,
    state: AllocState,
    value: Value,
    allocated: list[Block],
    next_uses: FlowCursor,
    budgets: LoopEntryBudget,
    reserved_units: RegisterUnits,
    claimed_units: RegisterUnits = 0,
    reserved_homes: RegisterUnits = 0,
) -> None:
    """Place one live-through value in the shared loop-entry priority order.

    A value keeps the register it arrives in when that one is free, survives
    the loop's clobbers and no other loop value claims it; otherwise it
    chooses like an argument among the unclaimed registers, leaving those
    other resident values arrive in (`reserved_homes`) alone: with none
    left, a resident value goes to memory rather than displacing another,
    except in a loop of this block alone (and jump-only blocks), where a
    value read in the loop turns out one needed only after it
    (`_displaced_live_in()`).
    """
    if (
        "dispatch-keeps-rare-reads" not in ctx.experiments
        and _rarely_read_after_dispatch(ctx, block, state, value)
    ):
        return
    if "defer-guarded-recipes" in ctx.experiments and _defer_guarded_recipe(
        ctx, block, value, next_uses
    ):
        return
    # Spare registers can carry an existing value through a loop, but filling
    # them for a value only needed afterwards creates entry/backedge work.
    if _next_use_distance(next_uses, value) >= LOOP_EXIT_PENALTY and not any(
        value in ctx.exit_states[predecessor].register for predecessor in allocated
    ):
        return
    assert ctx.flow is not None
    loop = ctx.flow.loops.node2loop[block]
    assigned = state.assigned_units() | ctx.unallocatable_units
    if (
        _is_rematerializable(value)
        and _loop_reads(ctx, loop, value)
        and value_block(value) not in ctx.loop_members[loop]
        and loop not in ctx.loop_rematerialization.get(value, {})
    ):
        # Fixed, tied, and phi uses need a copy anyway. Recreating a cheap
        # constant there costs no more, without reserving a loop register.
        return
    # A dormant value that arrives in a register keeps one if any is free, no
    # matter the loop's peak demand: that peak may be on a cold path, and
    # turning the value out here stores it on every entry and restores it on
    # every exit. Where pressure does arise, instruction-level eviction
    # prefers dormant values and places their store where it is cheapest.
    banks = [bank for bank in ctx.pressure_banks if bank.domain(value.type)]
    constraint = value.type
    register_class = (
        constraint.register_class
        if isinstance(constraint, RegisterClassResult)
        else ctx.copy_register_class(value)
    )
    if register_class is None:
        assert isinstance(constraint, FixedRegisterResult)
        candidates = (
            [constraint.register] if _available(assigned, constraint.register) else []
        )
    else:
        candidates = [
            register for register in register_class if _available(assigned, register)
        ]
    ahead = next_uses.lookahead(value)
    votes = {hint.register: hint.weight for hint in ahead.hints}
    incoming: dict[Register, float] = {}
    for edge in block.ins:
        if edge.source not in allocated:
            continue
        register = ctx.exit_states[edge.source].register.get(value)
        if register is not None:
            incoming[register] = incoming.get(register, 0.0) + _edge_weight(ctx, edge)
    avoid_units = _loop_entry_clobbers(ctx, block, ahead.may_clobber)
    home = max(incoming, key=lambda register: incoming[register], default=None)
    if (
        home is not None
        and home in candidates
        and not _clobbered(avoid_units, home)
        and not _clobbered(claimed_units, home)
    ):
        register = home
    else:
        unclaimed = [
            register
            for register in candidates
            if not _clobbered(claimed_units | reserved_homes, register)
        ]
        if not unclaimed and not reserved_homes:
            unclaimed = candidates
        register = (
            _loop_entry_register(
                unclaimed, avoid_units, votes, incoming, reserved_units
            )
            if unclaimed
            else None
        )
        if (
            register is not None
            and _clobbered(avoid_units, register)
            and "entry-takes-clobbered" not in ctx.experiments
            and _slot_serves_loop(ctx, state, value, loop)
        ):
            # The loop clobbers the register before the next read on every
            # round that runs the clobber: each such round restores or
            # copies the value, where its slot serves the reads as they are.
            register = None
    # A simple inner loop can restore a hot invariant once at entry by
    # turning out a value needed only after it. Keep complex control flow's
    # conservative residency policy, where local next use cannot price all
    # paths and an admitted value may immediately lose its new register.
    if (
        register is None
        and register_class is not None
        and _next_use_distance(next_uses, value) < LOOP_EXIT_PENALTY
        and all(
            member is block
            or (
                isinstance(member, Block)
                and len(member.operations) == 1
                and isinstance(name := member.terminator().name, MIOperationName)
                and name.control_flow is ControlFlowShape.JUMP
            )
            for member in loop.members
        )
    ):
        displaced = _displaced_live_in(
            ctx,
            state,
            next_uses,
            register_class,
            assigned,
            avoid_units | reserved_units | claimed_units,
            _next_use_distance(next_uses, value),
        )
        if displaced is not None:
            victim, freed = displaced
            if _next_use_distance(next_uses, victim) >= LOOP_EXIT_PENALTY:
                del state.register[victim]
                _yield_register(ctx, state, victim)
                register = freed
    if register is None:
        if value not in state.in_memory:
            _yield_register(ctx, state, value)
        return
    state.register[value] = register
    budgets.consume(banks)


def _slot_serves_loop(
    ctx: RegAllocContext, state: AllocState, value: Value, loop: Loop[Block]
) -> bool:
    """Whether `value` has its slot filled at the entry of `loop` and every
    read of it inside the loop has a memory form (`folds_reload`), with no
    edge of the loop passing it on: in memory it costs the loop nothing.
    A read in a loop nested inside does not count as folded: that loop's
    entry takes the value into a register of its own where it sees fit,
    which would reload it on every round of this one."""
    if value not in state.in_memory:
        return False
    assert ctx.flow is not None
    members = ctx.loop_members[loop]
    for use in value.uses:
        if isinstance(use, BlockEdgeOperand):
            if use.owner.source in members:
                return False
            continue
        assert isinstance(use, OpOperand)
        block = use.owner.block
        if block in members and (
            ctx.flow.loops.node2loop[block] is not loop
            or not ctx.folds_reload(use.owner, use.number)
        ):
            return False
    return True


def _loop_entry_register(
    candidates: list[Register],
    avoid_units: RegisterUnits,
    uses: dict[Register, float],
    incoming: dict[Register, float],
    reserved_units: RegisterUnits = 0,
) -> Register | None:
    """Prefer survival, body uses, and entry locations before avoiding shuffles."""
    if not candidates:
        return None
    surviving = [
        register for register in candidates if not _clobbered(avoid_units, register)
    ]
    candidates = surviving or candidates
    preferred = [register for register in candidates if uses.get(register, 0.0) > 0]
    if preferred:
        best_weight = max(uses[register] for register in preferred)
        candidates = [r for r in preferred if uses[r] == best_weight]
    else:
        # Without a preference of its own, the value leaves the registers
        # other loop values want every round, even the one it arrives in:
        # that copy runs once at the entry, theirs would run every round.
        unwanted = [r for r in candidates if not _clobbered(reserved_units, r)]
        candidates = unwanted or candidates
    return max(
        candidates,
        key=lambda register: (
            incoming.get(register, 0.0),
            not _clobbered(reserved_units, register),
        ),
    )


def _displaced_live_in(
    ctx: RegAllocContext,
    state: AllocState,
    next_uses: FlowCursor,
    register_class: RegisterClass,
    assigned_units: RegisterUnits,
    avoid_units: RegisterUnits,
    distance: int,
    preferred_units: RegisterUnits = 0,
) -> tuple[Value, Register] | None:
    """A live-in worth turning out for something needed `distance` from here.

    Belady at the boundary: the value used furthest away yields, and only when
    it is used further away than the one asking for its register. Among
    values not needed before the loop is left, one in a register the asker
    arrives in (`preferred_units`) yields first: that saves the asker a copy
    at the entry, and any such victim costs the same store and reload.
    Registers are walked in class order so which value is picked does not
    depend on the iteration order of a set of values.
    """
    occupants = {register: value for value, register in state.register.items()}
    victim: tuple[Value, Register] | None = None
    best: tuple[bool, int, int] | None = None
    for register in register_class:
        if _clobbered(avoid_units, register):
            continue
        value = occupants.get(register)
        if value is None or value_block(value) is next_uses.block.block:
            continue
        if not _available(assigned_units & ~register.register_units, register):
            # An aliasing register still holds something else.
            continue
        value_distance = _next_use_distance(next_uses, value)
        key = (
            value_distance >= LOOP_EXIT_PENALTY
            and _clobbered(preferred_units, register),
            value_distance,
            ctx.value_order[value],
        )
        if value_distance <= distance:
            continue
        if best is None or key > best:
            best = key
            victim = (value, register)
    return victim


def _memory_writes(
    ctx: RegAllocContext,
    block: Block,
    argument: Value,
    value: Value,
    weight: float,
    allocated: list[Block],
    depth: int = 4,
) -> float:
    """How often `value`, passed to `argument` on an edge of `weight`, has to
    be stored into the argument's slot were the argument kept in memory.

    Passing the argument itself stores nothing, nor does a value arriving in
    the slot it shares. A join of the loop not allocated yet stores only on
    those of its own edges that bring something new: a loop updating a value
    on a rare path passes it through unchanged on the others.
    """
    if value is argument:
        return 0.0
    carried = ctx.carried.get(argument)
    if carried is not None and value is carried.value:
        return 0.0
    owner = value.owner
    if (
        isinstance(owner, Block)
        and owner is not block
        and owner not in ctx.allocated_blocks
        and depth > 0
    ):
        writes = 0.0
        for edge in owner.ins:
            writes += _memory_writes(
                ctx,
                block,
                argument,
                edge.operands[value.number].value,
                _edge_weight(ctx, edge),
                allocated,
                depth - 1,
            )
        return min(weight, writes)
    return weight


def _argument_memory_cost(
    ctx: RegAllocContext,
    block: Block,
    argument: Value,
    next_uses: FlowCursor,
    allocated: list[Block],
) -> float:
    """Stores into a loop header argument's slot and reloads at its next uses,
    in the weighted units of _spill_restore_cost(), were it kept in memory."""
    writes = 0.0
    for edge in block.ins:
        operand_value = edge.operands[argument.number].value
        if is_arbitrary(operand_value):
            continue
        if edge.source in allocated:
            exit_state = ctx.exit_states[edge.source]
            if (
                operand_value in exit_state.in_memory
                and operand_value not in exit_state.register
                and ctx.spill_leader.get(operand_value, operand_value)
                is ctx.spill_leader.get(argument, argument)
            ):
                continue
        writes += _memory_writes(
            ctx, block, argument, operand_value, _edge_weight(ctx, edge), allocated
        )
    return 2.0 * (writes + next_uses.lookahead(argument).use_weight)


def _dormant_eviction_cost(
    ctx: RegAllocContext,
    block: Block,
    state: AllocState,
    next_uses: FlowCursor,
    value: Value,
) -> float:
    """What turning a dormant live-in out of its register at a loop entry
    costs: its store, unless it has a stack copy, and its restores after the
    loop, or recreation for a constant -- the measure of _spill_restore_cost().
    For a callee-saved entry value that is one store at the entry and one
    restore at the return: a push and a pop."""
    ahead = next_uses.lookahead(value)
    if _is_rematerializable(value):
        return ahead.use_weight
    store = (
        0.0
        if value in state.in_memory
        else min(_weight(ctx, value_block(value)), _weight(ctx, block))
    )
    return 2.0 * (store + ahead.use_weight)


def _exchange_dormant_live_in(
    ctx: RegAllocContext,
    block: Block,
    state: AllocState,
    next_uses: FlowCursor,
    argument: Value,
    register_class: RegisterClass,
    assigned_units: RegisterUnits,
    allocated: list[Block],
) -> Register | None:
    """Give a loop header argument the register of a dormant live-in where
    that costs less than keeping the argument in memory.

    The loop entry budget leaves no room for another value only needed after
    the loop, but a live-in not read before the loop is left holds such a
    register already: exchanging the two does not add to the loop's
    pressure. The cheapest such live-in yields when the argument in memory
    would cost more -- a store on every round that brings it a new value
    against one store and one restore outside the loop for the caller's
    callee-saved values. Returns the register taken, or None.
    """
    assert ctx.flow is not None
    cost = _argument_memory_cost(ctx, block, argument, next_uses, allocated)
    # Living through all of the loop, the argument would lose any register
    # the loop overwrites.
    avoid_units = ctx.loop_clobbers[ctx.flow.loops.node2loop[block]]
    occupants = {register: value for value, register in state.register.items()}
    best: tuple[float, int] | None = None
    victim: tuple[Value, Register] | None = None
    for register in register_class:
        if _clobbered(avoid_units, register):
            continue
        value = occupants.get(register)
        if (
            value is None
            or value.owner is block
            or value_block(value) is block
            or _next_use_distance(next_uses, value) < LOOP_EXIT_PENALTY
        ):
            continue
        if not _available(assigned_units & ~register.register_units, register):
            # An aliasing register still holds something else.
            continue
        key = (
            _dormant_eviction_cost(ctx, block, state, next_uses, value),
            ctx.value_order[value],
        )
        if key[0] < cost and (best is None or key < best):
            best = key
            victim = (value, register)
    if victim is None:
        return None
    value, register = victim
    del state.register[value]
    _yield_register(ctx, state, value)
    return register


def _yield_register(ctx: RegAllocContext, state: AllocState, value: Value) -> None:
    """Turn `value` out of its register, filling its slot from the definition.

    Nothing is emitted here. Leaving it to the edges would put a store on each
    one that still holds the value in a register, and an edge into a loop header
    runs every iteration -- whereas the definition dominates all of them and runs
    once. Recording it as a spill point is what gets it there, and `displaced`
    is what tells reconcile_edge() the slot is already taken care of.

    A rematerializable value needs no slot, so it arrives as neither.
    """
    if _is_rematerializable(value):
        return
    state.in_memory.add(value)
    ctx.displaced.add(value)
    _stack_object(ctx, value)


def _carried_preferences(
    ctx: RegAllocContext,
    block: Block,
    argument: Value,
    allocated: list[Block],
) -> tuple[RegisterUnits, tuple[Hint, ...]]:
    """What the values that edges not allocated yet will carry into `argument`
    have to survive, and where they are wanted.

    Those are the back edges of a loop, typically, and the value one carries
    is best in the argument's register: then the edge needs no copy. So a
    call it lives across counts for the argument, even when the argument
    itself dies before the call, as when the loop's first instruction
    updates the counter it carries.

    The register the carried value is defined in counts too, as often as
    the edge runs (`_defined_registers()`): a loop that carries a call's
    result, as ackermann's does, wants the argument in the call's result
    register, where the entry edge would vote for whatever its own value
    is in.
    """
    assert ctx.flow is not None
    units: RegisterUnits = 0
    hints: list[Hint] = []
    for edge in block.ins:
        if edge.source in allocated:
            continue
        value = edge.operands[argument.number].value
        weight = _edge_weight(ctx, edge)
        for register, share in _defined_registers(value, ctx.allocated_blocks):
            hints.append(Hint(register, 0, weight * share))
        if not isinstance(value.owner, Operation):
            continue
        definition = value.owner
        if definition.block not in ctx.flow.blocks:
            continue
        cursor = ctx.flow.cursor(definition.block)
        cursor.move(definition)
        carried = cursor.lookahead(value)
        units |= carried.may_clobber
        # A register the carried value cannot keep until the back edge is
        # no preference for the argument: the copy happens either way.
        # mandel's inner loop passes its next coordinates to hypot in
        # XMM0 and XMM1 on every round, which that call then clobbers.
        hints.extend(
            hint
            for hint in carried.hints
            if not _clobbered(carried.may_clobber, hint.register)
        )
    return units, tuple(hints)


def _edge_weight(ctx: RegAllocContext, edge: BlockEdge) -> float:
    """How often `edge` runs, by block frequency and branch probability."""
    weight = _weight(ctx, edge.source)
    if ctx.frequencies is not None:
        slot = edge.source.outs.index(edge)
        weight *= ctx.frequencies.branches.probabilities[edge.source][slot]
    return weight


def _defined_registers(
    value: Value, allocated: set[Block]
) -> list[tuple[Register, float]]:
    """The fixed registers `value` is defined in, each with the share of
    `value` it defines: one for a call's result; for a block argument, the
    fixed results its edges pass it, by how often each edge runs among
    them. Already allocated definitions are entry preferences, not evidence
    about the unknown backedge. Static branch probabilities are not at hand
    here, so the remaining edges count alike.
    """
    if value_block(value) in allocated:
        return []
    value_type = value.type
    if isinstance(value_type, FixedRegisterResult):
        return [(value_type.register, 1.0)]
    # An argument demoted to memory is gone from its block already; its
    # reads become reloads once their block is allocated.
    if not isinstance(value.owner, Block):
        return []
    arguments = value.owner.arguments
    if not (0 <= value.number < len(arguments) and arguments[value.number] is value):
        return []
    edges = [edge for edge in value.owner.ins if edge.source not in allocated]
    found: list[tuple[Register, float]] = []
    for edge in edges:
        incoming = edge.operands[value.number].value.type
        if isinstance(incoming, FixedRegisterResult):
            found.append((incoming.register, 1.0 / len(edges)))
    return found


def _join_register_conflicts(
    ctx: RegAllocContext, argument: Value, register: Register
) -> bool:
    """Whether the join of `argument` will give `register` to another of
    its arguments.

    Moving several join arguments independently to their header homes can
    turn their existing incoming placement into a register permutation, so
    a register another argument is expected in is not claimed for a
    backedge hint. An edge that brings another argument there while the
    join holds that argument elsewhere does not count: it costs its own
    transfer whatever `argument` gets, and among the hundreds of edges into
    the latch of an interpreter's dispatch loop there always is one. The
    claims are kept until another block is allocated: every definition in
    front of the join asks.
    """
    block = argument.owner
    assert isinstance(block, Block)
    if "join-hint-any-edge" in ctx.experiments:
        return _arrives_in_register(ctx, block, argument, register)
    stamp = len(ctx.exit_states)
    cached = ctx.join_claims.get(block)
    if cached is None or cached[0] != stamp:
        cached = stamp, _join_claims(ctx, block)
        ctx.join_claims[block] = cached
    for other, units in cached[1].items():
        if other is not argument and _clobbered(units, register):
            return True
    return False


def _arrives_in_register(
    ctx: RegAllocContext, block: Block, argument: Value, register: Register
) -> bool:
    """Whether another argument of `block` arrives in `register` on any
    allocated incoming edge."""
    for edge in block.ins:
        boundary = ctx.exit_states.get(edge.source)
        if boundary is None:
            continue
        for incoming, other in zip(edge.operands, block.arguments, strict=True):
            if other is argument:
                continue
            home = boundary.register.get(incoming.value)
            if home is not None and _clobbered(home.register_units, register):
                return True
    return False


def _join_claims(ctx: RegAllocContext, block: Block) -> dict[Value, RegisterUnits]:
    """Per argument of `block`, the units of the registers the join is
    expected to hold it in.

    An argument that feeds allocated loop headers claims their registers,
    wherever it arrives: the header's vote carries all that flows through
    the join and decides the join for it too, and an edge that brings it
    elsewhere, the first one allocated or a rare one, would otherwise keep
    every argument of the join from its header's register. Any other
    argument claims the registers it arrives in on the allocated edges with
    the greatest frequency together.
    """
    arriving: dict[Value, dict[Register, float]] = {}
    for edge in block.ins:
        boundary = ctx.exit_states.get(edge.source)
        if boundary is None:
            continue
        weight = _edge_weight(ctx, edge)
        for incoming, argument in zip(edge.operands, block.arguments, strict=True):
            home = boundary.register.get(incoming.value)
            if home is not None:
                by_register = arriving.setdefault(argument, {})
                by_register[home] = by_register.get(home, 0.0) + weight
    claims: dict[Value, RegisterUnits] = {}
    for argument, by_register in arriving.items():
        units: RegisterUnits = 0
        for home, _ in _header_registers(ctx, argument):
            units |= home.register_units
        if not units:
            most = max(by_register.values())
            for home, weight in by_register.items():
                if weight == most:
                    units |= home.register_units
        claims[argument] = units
    return claims


def _is_back_edge(ctx: RegAllocContext, edge: BlockEdge) -> bool:
    """Whether `edge` enters a loop header from inside its loop."""
    assert ctx.flow is not None
    loop = ctx.flow.loops.node2loop[edge.dest]
    return (
        loop.depth > 0
        and loop.members[0] is edge.dest
        and edge.source in ctx.loop_members[loop]
    )


def _header_registers(
    ctx: RegAllocContext, argument: Value
) -> list[tuple[Register, float]]:
    """The registers of the allocated loop headers that `argument` feeds on
    back edges, each with its edge's frequency."""
    assert ctx.flow is not None
    found: list[tuple[Register, float]] = []
    for use in argument.uses:
        if not isinstance(use, BlockEdgeOperand):
            continue
        edge = use.owner
        boundary = ctx.entry_states.get(edge.dest)
        if boundary is None:
            continue
        loop = ctx.flow.loops.node2loop[edge.dest]
        if (
            loop.depth == 0
            or loop.members[0] is not edge.dest
            or edge.source not in ctx.loop_members[loop]
        ):
            continue
        register = boundary.register.get(edge.dest.arguments[use.number])
        if register is not None:
            found.append((register, _edge_weight(ctx, edge)))
    return found


def _allocated_header_preferences(
    ctx: RegAllocContext, argument: Value
) -> tuple[Hint, ...]:
    """The known registers a join's value feeds on loop backedges.

    This complements `_carried_preferences()`: the header has already
    chosen a location, and the join should keep the same variable there.
    An edge may read the argument in a later split block, without another
    SSA definition between the join and the header.
    """
    assert ctx.flow is not None
    block = argument.owner
    assert isinstance(block, Block)
    loop = ctx.flow.loops.node2loop[block]
    if loop.depth and loop.members[0] is block:
        # A header's own carried value must not become a preference for its
        # preheader definition. This query describes an ordinary join only.
        return ()
    return tuple(
        Hint(register, 0, weight)
        for register, weight in _header_registers(ctx, argument)
        if not _join_register_conflicts(ctx, argument, register)
    )


def _argument_register(
    ctx: RegAllocContext,
    block: Block,
    argument: Value,
    argument_type: RegisterClassResult,
    assigned_units: RegisterUnits,
    allocated: list[Block],
    reserved_units: RegisterUnits = 0,
) -> Register | None:
    """The register a block argument gets, or None to put it in memory.

    Ordinary joins choose among existing incoming locations, weighted by edge
    frequency and known loop-header destinations. With an unknown backedge,
    body preferences decide first; already allocated predecessors only
    break otherwise unpreferred choices.
    """
    assert ctx.flow is not None
    incoming: dict[Register, float] = {}
    for edge in block.ins:
        predecessor = edge.source
        if predecessor not in allocated:
            continue
        operand = edge.operands[argument.number]
        operand_value = operand.value
        assert isinstance(operand_value, Value)
        register = ctx.exit_states[predecessor].register.get(operand_value)
        if register is None:
            continue
        incoming[register] = incoming.get(register, 0.0) + _edge_weight(ctx, edge)
    if any(edge.source not in ctx.allocated_blocks for edge in block.ins):
        ahead = ctx.flow.cursor(block).lookahead(argument)
        carried_units, carried_hints = _carried_preferences(
            ctx, block, argument, allocated
        )
        avoid_units = ahead.affinity_clobbers | carried_units
        votes: dict[Register, float] = {}
        for hint in carried_hints:
            votes[hint.register] = votes.get(hint.register, 0.0) + hint.weight
        for hint in ahead.hints:
            votes[hint.register] = votes.get(hint.register, 0.0) + hint.weight
        candidates = [
            register
            for register in argument_type.register_class
            if _available(assigned_units, register)
        ]
        return _loop_entry_register(
            candidates,
            _loop_entry_clobbers(ctx, block, avoid_units),
            votes,
            incoming,
            reserved_units,
        )
    # Ordinary boundaries reconcile existing residency; they do not reload a
    # value merely because a future use would prefer it in a register.
    if not incoming:
        if _rematerialized_on_every_edge(ctx, block, argument):
            # Each edge recreates its constant in a register as cheaply as
            # it would for a store into the slot, which then needs a reload.
            return _available_from_class(
                assigned_units | _shared_branch_units(ctx, block),
                argument_type.register_class,
            )
        return None
    candidates = [
        register
        for register in argument_type.register_class
        if register in incoming and _available(assigned_units, register)
    ]
    if candidates:
        hints = _allocated_header_preferences(ctx, argument)
        if hints:
            # Retain ordinary join admission: only an existing incoming
            # register may win, and inherited live-ins have priority. A
            # header location lost before the backedge saves no copy.
            ahead = ctx.flow.cursor(block).lookahead(argument)
            for hint in hints:
                if not _clobbered(ahead.may_clobber, hint.register):
                    incoming[hint.register] = (
                        incoming.get(hint.register, 0.0) + hint.weight
                    )
        # On a tie the arms' shared home wins: SQLite's patternCompare
        # weighs its two ASCII arms, which agree on the character's
        # register, exactly as much as the multibyte arm, which cannot.
        home = ctx.join_preferences.get(argument)
        return max(
            candidates,
            key=lambda register: (incoming[register], register is home),
        )
    # Two distinct destination identities may share one incoming value, or
    # different predecessors may use the same register for different values.
    # Preserve residency with a copy if a compatible register remains free.
    return _available_from_class(
        assigned_units | _shared_branch_units(ctx, block),
        argument_type.register_class,
    )


def _shared_branch_units(ctx: RegAllocContext, block: Block) -> RegisterUnits:
    """What edge code for `block` may not write when it stands in front of
    the shared branch of its one predecessor: the registers the terminator
    reads and those another successor holds or expects a value in. Nothing
    for a block with several predecessors, whose edges have blocks of their
    own (doc/regalloc.md, "Edge reconciliation")."""
    if len(block.ins) != 1:
        return 0
    edge = block.ins[0]
    source = edge.source
    if len(source.outs) < 2:
        return 0
    units = 0
    for operand in source.terminator().operands:
        if (
            isinstance(operand, OpOperand)
            and isinstance(
                operand.value.type, (FixedRegisterResult, RegisterClassResult)
            )
            and not is_arbitrary(operand.value)
        ):
            units |= get_register(operand.value).register_units
    exit_state = ctx.exit_states[source]
    for other in source.outs:
        if other is edge:
            continue
        state = ctx.entry_states.get(other.dest)
        if state is not None:
            for register in state.register.values():
                units |= register.register_units
            continue
        live = ctx.liveness[other.dest].live_in
        passed = _edge_operand_values(other)
        for value, register in exit_state.register.items():
            if value in live or value in passed:
                units |= register.register_units
    return units


def _rematerialized_on_every_edge(
    ctx: RegAllocContext, block: Block, argument: Value
) -> bool:
    """Whether every defined value flowing into `argument` is rematerializable,
    such as the constants of a phi that placement hoisted out of the loop."""
    found = False
    for edge in block.ins:
        value = edge.operands[argument.number].value
        assert isinstance(value, Value)
        if is_arbitrary(value):
            continue
        if not _is_rematerializable(_origin(ctx, value)):
            return False
        found = True
    return found


def _stored_on_some_edge(
    ctx: RegAllocContext, block: Block, argument: Value, allocated: list[Block]
) -> bool:
    """Whether an allocated edge into `block` has the value it passes to
    `argument` outside memory, such as a constant, and so would store it
    into the argument's slot if the argument went to memory."""
    for edge in block.ins:
        if edge.source not in allocated:
            continue
        value = edge.operands[argument.number].value
        assert isinstance(value, Value)
        if is_arbitrary(value):
            continue
        if value not in ctx.exit_states[edge.source].in_memory:
            return True
    return False


def _check_demoted_arguments(ctx: RegAllocContext) -> None:
    """Nothing may still read a block argument that went to memory.

    Every use of one turns into a reload while its block is allocated, which
    happens after the argument itself is gone -- so this is the check that the
    IR is whole again at the end.
    """
    for argument in ctx.demoted_arguments:
        assert not argument.uses, f"demoted block argument {argument} is still used"


def _fold_reload(
    state: RegAllocState,
    last_uses: set[OpOperand],
    operation: MIOperation,
    later_reads: dict[Value, Operation],
) -> MIOperation:
    """Read an operand straight from its stack slot rather than reloading it.

    An operand whose value is in memory only, and which nothing else in the
    block reads, would take a register -- and maybe turn another value out
    of it -- for this read alone. If the target has a memory form for it, the
    operation takes that instead, as libfirm's memory-operand walker does
    after spilling (`check_for_memory_operands()`). Reads in later blocks are
    not considered: a value back in a register there is reloaded there.
    Targets may fold repeated inputs together (such as TEST x,x); their
    fold hook must reject a partial fold that still needs the same reload.
    Repeated inputs must die here: otherwise folding merely moves their
    reload to a successor and can disturb boundary residency and spilling.

    A tied operand has no memory form, as the result overwrites it. Where
    the operation commutes it with an untied operand whose value dies here,
    the two swap: the result overwrites that value instead, which costs
    nothing, and the slot is read in the untied position. LLVM's
    `foldMemoryOperand()` commutes the same way.
    """
    if operation.name.has_trait(UNSCHEDULED) or operation.name is ARBITRARY:
        return operation
    constraints = operand_constraints(operation)
    for index, constraint in enumerate(constraints):
        if (
            not isinstance(constraint, RegisterClassOperand)
            or constraint.tied_to is not None
        ):
            continue
        folded = _fold_operand_reload(state, last_uses, operation, index, later_reads)
        if folded is not None:
            return folded
    for commutation in state.ctx.can_commute(operation):
        # Swapping back must restore the operation: only plain swaps.
        if type(commutation) is not CommutationInfo:
            continue
        for tied, untied in (
            (commutation.index0, commutation.index1),
            (commutation.index1, commutation.index0),
        ):
            tied_constraint = constraints[tied]
            untied_constraint = constraints[untied]
            if (
                not isinstance(tied_constraint, RegisterClassOperand)
                or tied_constraint.tied_to is None
                or not isinstance(untied_constraint, RegisterClassOperand)
                or untied_constraint.tied_to is not None
                or operation.operands[untied] not in last_uses
            ):
                continue
            _commute_reload(commutation, operation, last_uses)
            folded = _fold_operand_reload(
                state, last_uses, operation, untied, later_reads
            )
            if folded is not None:
                return folded
            _commute_reload(commutation, operation, last_uses)
    return operation


def _commute_reload(
    commutation: CommutationInfo, operation: Operation, last_uses: set[OpOperand]
) -> None:
    """Swap the operands of `commutation`; whether an operand is a value's
    last use goes with the value."""
    first = operation.operands[commutation.index0]
    second = operation.operands[commutation.index1]
    assert isinstance(first, OpOperand)
    assert isinstance(second, OpOperand)
    first_dies = first in last_uses
    second_dies = second in last_uses
    commutation.commute(operation)
    if first_dies != second_dies:
        if first_dies:
            last_uses.discard(first)
            last_uses.add(second)
        else:
            last_uses.discard(second)
            last_uses.add(first)


def _fold_operand_reload(
    state: RegAllocState,
    last_uses: set[OpOperand],
    operation: MIOperation,
    index: int,
    later_reads: dict[Value, Operation],
) -> MIOperation | None:
    """`operation` with operand `index` read from its slot, where its value
    is in memory only and nothing later in the block reads it, and the
    target folds it; None otherwise (see `_fold_reload()`)."""
    ctx = state.ctx
    operands = operation.operands
    value = operands[index].value
    if is_arbitrary(value):
        return None
    original = _origin(ctx, value)
    if (
        original in state.register
        or original not in state.in_memory
        or original not in ctx.spill_infos
        or _is_rematerializable(original)
    ):
        return None
    same_value = [
        operand for operand in operands if _origin(ctx, operand.value) is original
    ]
    if any(operand.value is not value for operand in same_value) or (
        len(same_value) > 1 and not any(operand in last_uses for operand in same_value)
    ):
        return None
    if original in later_reads:
        return None
    dying = [(i, operand) for i, operand in enumerate(operands) if operand in last_uses]
    folded = ctx.fold_reload(
        operation,
        index,
        ctx.spill_infos[original],
        frozenset(i for i, _ in dying),
        _registers_living_on(state, operation, last_uses),
    )
    if folded is None:
        return None
    replacement, moved = folded
    # Reading the slot may have set up the frame in front of everything.
    state.instructions_inserted = True
    if DEBUG:
        print(f"  Folded the reload of {original}")
    # The operands that were last uses are the replacement's now.
    for old, operand in dying:
        last_uses.discard(operand)
        if old in moved:
            last_uses.add(replacement.operands[moved[old]])
    return replacement


def _registers_living_on(
    state: RegAllocState, operation: MIOperation, last_uses: set[OpOperand]
) -> frozenset[Register]:
    """The registers whose values live on past `operation`: everything in a
    register now but what `operation` reads last. A value live into the block
    from a predecessor counts as well as one defined in it, and a value read
    in a later block as well as one read later in this one."""
    dying = {
        _origin(state.ctx, operand.value)
        for operand in operation.operands
        if operand in last_uses
    }
    return frozenset(
        register for value, register in state.register.items() if value not in dying
    )


def _allocate_block(
    ctx: RegAllocContext,
    state: RegAllocState,
    block: Block,
) -> None:
    if DEBUG:
        print(f"Block {get_value_name(block)}")

    live_info = ctx.liveness[block]
    last_uses, later_reads = _compute_last_uses(block, live_info.live_out)
    _inherit_tied_preferences(state, last_uses)

    # An argument nothing reads, such as an unused parameter or a landing
    # pad's selector, would hold its register to the end of the block and be
    # spilled across calls on the way.
    for argument in block.arguments:
        register = state.register.get(argument)
        if (
            register is not None
            and not argument.uses
            and argument not in live_info.live_out
        ):
            _free_register(state, argument, register, " (no uses)")

    if "unread-out-first" in ctx.experiments:
        _turn_out_unread(state, block)

    operations = block.operations
    num_operations = len(operations)
    index = 0
    while index < num_operations:
        operation: MIOperation = operations[index]
        state.next_uses.move(operation)
        # Allocation edits the current operation and inserts copies and
        # reloads before it. The scheduled operands after it still name
        # the original values. Consume this operation before its folds.
        for operand in operation.operands:
            value = operand.value
            if later_reads.get(value) is operation:
                del later_reads[value]
        # One operand at a time: a trap may read several from their slots.
        while (
            folded := _fold_reload(state, last_uses, operation, later_reads)
        ) is not operation:
            operation = folded
        _allocate_operation(state, last_uses, operation)
        if state.instructions_inserted:
            index = operations.index(operation)
            num_operations = len(operations)
            state.instructions_inserted = False
        index += 1

    ctx.allocated_blocks.add(block)


def _block_demand(
    ctx: RegAllocContext, block: Block, bank: PressureBank, read: ValueSet
) -> int | None:
    """The most registers of `bank` that `block` needs at once for the values
    it defines and the values of `read` (originals) it reads, from the top to
    their last read there; None if the block clobbers registers, where calls
    decide what stays."""
    live: set[Value] = set()

    def counted(value: Value) -> Value | None:
        origin = _origin(ctx, value)
        if origin in read:
            return origin
        if _is_temporary(block, bank, value):
            return value
        return None

    for value in ctx.liveness[block].live_out:
        if (key := counted(value)) is not None:
            live.add(key)
    for edge in block.outs:
        for operand in edge.operands:
            if (key := counted(operand.value)) is not None:
                live.add(key)
    peak = len(live)
    for operation in reversed(block.operations):
        if operation.name.has_trait(MI_CLOBBERS):
            return None
        peak = max(peak, len(live))
        live.difference_update(operation.results)
        for operand in operation.operands:
            if (key := counted(operand.value)) is not None:
                live.add(key)
    return max(peak, len(live))


def _turn_out_unread(state: RegAllocState, block: Block) -> None:
    """Turn out, at the top of `block`, values that live through it unread,
    as many as the block's own demand leaves no room for (unread-out-first).

    Instruction-level eviction weighs one step: a value with a stack copy
    costs only its restore, divided by the distance to it, while one without
    costs its store in full. In a block that needs more registers than the
    values living through it unread leave, that turns out the values the
    block reads, one after another, each reloaded at its next read and
    turned out again; ECDH's inlined squaring reloaded its two limb pointers
    five times each while 17 values it never reads kept their registers.
    One store and one restore after the block cost less. Values with a
    recipe or a stack copy go first, then those needed latest. Blocks in
    loops are left to the loop-entry rules."""
    ctx = state.ctx
    # Inside a loop, the loop-entry rules have decided what stays in memory
    # for the whole loop; turning out at a block's top on every round
    # second-guesses them (SHA-256's rounds gained back-edge copies).
    if ctx.flow is not None and ctx.flow.loops.node2loop[block].depth:
        return
    reads: ValueSet = set()
    for operation in block.operations:
        for operand in operation.operands:
            reads.add(_origin(ctx, operand.value))
    for bank in ctx.pressure_banks:
        residents = [
            value
            for value in state.register
            if bank.domain(value.type) and value_block(value) is not block
        ]
        read = {value for value in residents if value in reads}
        unread = [
            value
            for value in residents
            if value not in reads and state.current.get(value, value) not in reads
        ]
        if not unread:
            continue
        demand = _block_demand(ctx, block, bank, read)
        if demand is None:
            continue
        excess = demand + len(unread) - len(bank.registers)
        if excess <= 0:
            continue
        unread.sort(
            key=lambda value: (
                not _is_rematerializable(value),
                value not in state.in_memory,
                -_next_use_distance(state.next_uses, value),
            )
        )
        top = _top_of(block)
        for value in unread[:excess]:
            _spill_value(state, value, top, " (unread in a full block)")


def _seed_state(
    ctx: RegAllocContext, block: Block, entry: AllocState, next_uses: FlowCursor
) -> RegAllocState:
    """Start a block's allocation from the state its edges agreed on."""
    state = RegAllocState(
        ctx=ctx,
        block=block,
        assigned_units=ctx.unallocatable_units,
        next_uses=next_uses,
        in_memory=set(entry.in_memory),
    )
    for value, register in entry.register.items():
        current = value
        if value_block(value) is not block:
            register_class = (
                value.type.register_class
                if isinstance(value.type, RegisterClassResult)
                else ctx.copy_register_class(value)
            )
            constraint = (
                ctx.stand_in_type(value, register_class)
                if register_class is not None
                else copy(value.type)
            )
            current = block.add_argument(constraint)
            for edge in block.ins:
                edge.add_operand()
            _stand_in(ctx, current, value)
            ctx.boundary_parameters.setdefault(block, {})[value] = current
        entry.current[value] = current
        _assign_register(state, current, register, " (live-in)")
    return state


def _after_definition(value: Value) -> Operation:
    """The operation to insert in front of to land just after `value` is defined.

    A block argument is defined by the block itself, so its store goes at the
    top; anything else is defined by an operation and goes right behind it.
    Behind a terminator, which defines results only for its first edge, such
    as the call of an invoke, is the top of that edge's block: split critical
    edges make it the only way in.
    """
    if isinstance(value.owner, Block):
        return _top_of(value.owner)
    assert isinstance(value.owner, Operation)
    operation = value.owner
    block = operation.block
    operations = block.operations
    index = operations.index(operation) + 1
    if index < len(operations):
        return operations[index]
    # Inline assembly that may jump has its results on every edge, which
    # selection passes straight on into its successors' arguments.
    name = operation.name
    assert not (
        isinstance(name, MIOperationName)
        and name.control_flow is ControlFlowShape.ASM_GOTO
        and len(block.outs) > 1
    ), f"{value} would be stored behind the asm goto of {get_value_name(block)}"
    successor = block.outs[0].dest
    assert len(successor.ins) == 1, (
        f"{value} is defined by the terminator of "
        f"{get_value_name(block)}, "
        f"and {get_value_name(successor)} has other predecessors"
    )
    return _top_of(successor)


def _dominating_top(
    ctx: RegAllocContext,
    dominators: DominatorTree[Block],
    value: Value,
    needs: list[SpillPoint],
) -> tuple[Operation, float, Value] | None:
    """The least frequent block top that serves every point in `needs`.

    Such a block dominates all of them, lies below the definition, and has
    `value` in its register on entry, which the recorded entry state proves
    for every path into it: a store at its top reads the right bits. Walk the
    dominator tree from the points' nearest common dominator up to the
    definition's block, preferring the deepest block among equally frequent
    ones.
    """
    definition = value_block(value)
    block = needs[0].block
    for need in needs[1:]:
        block = dominators.nearest_common_dominator(block, need.block)
    best: tuple[Operation, float, Value] | None = None
    while block is not definition:
        state = ctx.entry_states.get(block)
        if (
            state is not None
            and value in state.register
            and value not in state.in_memory
            and (best is None or _weight(ctx, block) < best[1])
        ):
            best = (_top_of(block), _weight(ctx, block), state.representative(value))
        parent = dominators.immediate_dominator(block)
        if parent is None:
            break
        block = parent
    return best


def _first_needs(
    dominators: DominatorTree[Block], needs: list[SpillPoint]
) -> list[SpillPoint]:
    """The needs whose block no other need's block strictly dominates: a store
    at the dominating one has filled the slot on every path to the others."""
    return [
        need
        for need in needs
        if not any(
            dominators.strictly_dominates(other.block, need.block) for other in needs
        )
    ]


def _emit_deferred_spills(
    ctx: RegAllocContext,
    function: MIFunction,
    *,
    am: AnalysisManager[MIFunction] | None = None,
) -> None:
    """Fill the slot of every value that was evicted, now that all points known.

    The definition and recorded eviction points each retain a valid SSA
    representative and its physical location. Arbitrary intervening positions need
    a separate proof of register availability, even though the SSA definition
    dominates them.
    Whatever point it takes, the store has to come before every eviction
    point and before every edge that displaced the value at a boundary while
    it was still in its register: those are all the places its slot is first
    needed. The least frequent of these serves:

    - The one eviction point, when that is all there is. Nothing else reaches
      the slot, so the store belongs where the need arose -- often a path that
      is taken rarely, such as the call a value happens to cross.
    - A store at each eviction point and recorded edge, when there are
      several: the cases of a dispatch that each evict the value.
    - For a value only boundaries displaced, the edges into those boundaries
      that still had it in its register, which reconcile_edge() recorded.
      Every path to where it is expected in memory crosses one of them: back
      edges have it in memory already. A store on each of them serves when
      together they run less often than the other choices -- the entry of a
      loop only some calls reach, for a callee-saved register the loop needs.
    - A store at each eviction point and recorded edge together, when a
      value has both, leaving out those another of them dominates
      (_first_needs()). A value evicted on a rare path that boundaries also
      displace elsewhere otherwise has only the definition left, a store on
      every path; this choice loses ties against the definition, though,
      since stores on branches that are not exclusive could each run.
    - The top of a block below the definition that dominates all of them,
      where the value is still in its register (_dominating_top()). Early
      exits then need no store, and so no frame: the entry keeps a value that
      only the paths past them spill in its register.
    - The definition, which dominates every point.

    On ties the later point wins, which leaves the earlier paths alone.

    An eviction point whose block `_keep_unused_loop_values_in_memory()`
    later took to memory has no register to store from. Where every edge
    into that block brings the slot filled, from a predecessor that has the
    value in memory or across an edge need of its own, the point needs no
    store and drops out (`_entered_filled()`), and the stores below the
    definition remain choices, then only where strictly cheaper. Otherwise
    only the definition and the dominating top remain: Lua's dispatch
    stored its frame base every round that way, for handlers that call.
    """
    dominators = (am or AnalysisManager(function)).get_analysis(analyses.dominators)
    # Sorted, because `displaced` is a set of values: iterating it directly would
    # emit these in a different order from one run to the next.
    displaced_only = sorted(
        (
            value
            for value in ctx.displaced
            if value not in ctx.spill_points and value not in ctx.filled_on_entry
        ),
        key=lambda value: ctx.value_order[value],
    )
    for value in [*ctx.spill_points, *displaced_only]:
        points = ctx.spill_points.get(value, [])
        edges = ctx.displaced_edges.get(value, []) if value in ctx.displaced else []
        unavailable = [
            point for point in points if not _point_available(ctx, value, point)
        ]
        if unavailable and all(
            _entered_filled(ctx, value, point.block, edges) for point in unavailable
        ):
            # Their blocks are entered with the slot filled: the needs on the
            # way in stand for them, and the store can still go where those
            # arise rather than at a block that dominates them all.
            points = [point for point in points if point not in unavailable]
            unavailable = []
            lifted = True
        else:
            lifted = False
        available_points = not unavailable
        definition = _weight(ctx, value_block(value))
        # Candidates as (weight, preference, insertion points); later
        # positions prefer lower numbers.
        choices: list[tuple[float, int, list[tuple[Operation, Value]]]] = [
            (definition, 3, [(_after_definition(value), value)])
        ]
        # A carried argument and its entering value have identical bits.
        # When slot coalescing proved that they can share a home, filling it
        # at the entering definition also serves every eviction of the
        # argument. Follow enclosing carried arguments as well: a nested
        # loop need not store an unchanged value on every outer iteration.
        entering = value
        while (carried := ctx.carried.get(entering)) is not None:
            source = carried.value
            if ctx.spill_leader.get(source, source) is not ctx.spill_leader.get(
                value, value
            ):
                break
            choices.append(
                (
                    _weight(ctx, value_block(source)),
                    3,
                    [(_after_definition(source), source)],
                )
            )
            entering = source
        if available_points and len(points) == 1 and value not in ctx.displaced:
            choices.append(
                (
                    _weight(ctx, points[0].block),
                    0,
                    [(points[0].insertion_point(), points[0].value)],
                )
            )
        if not points and edges:
            choices.append(
                (
                    sum(_weight(ctx, edge.block) for edge in edges),
                    1,
                    [(edge.insertion_point(), edge.value) for edge in edges],
                )
            )
        elif available_points and points and edges:
            # Below the definition only when strictly less frequent: the
            # factor keeps sums of rounded weights from beating it on a tie.
            first = _first_needs(dominators, [*points, *edges])
            choices.append(
                (
                    sum(_weight(ctx, need.block) for need in first) * (1 + 1e-9),
                    4,
                    [(need.insertion_point(), need.value) for need in first],
                )
            )
        elif available_points and len(points) > 1 and not edges:
            # A store where each need arises: the cases of a dispatch that
            # evict a value only some of them need otherwise pay for a store
            # in the dispatch, every round.
            choices.append(
                (
                    sum(_weight(ctx, point.block) for point in points),
                    1,
                    [(point.insertion_point(), point.value) for point in points],
                )
            )
        # Complete: a slot is first expected full after an eviction, or at a
        # boundary that displaced the value, where an edge either records
        # that it still had the register or brings it in memory already.
        needs = [*points, *edges]
        if needs:
            top = _dominating_top(ctx, dominators, value, needs)
            if top is not None:
                choices.append((top[1], 2, [(top[0], top[2])]))
        if lifted:
            # Stores below the definition and the dominating top only where
            # strictly cheaper: a split of one block's weight into the needs
            # it covers would add a store and save none.
            choices = [
                (weight * (1 + 1e-9), preference, positions)
                if preference in (0, 1, 4)
                else (weight, preference, positions)
                for weight, preference, positions in choices
            ]
        _, _, positions = min(choices, key=lambda choice: choice[:2])
        for at, representative in positions:
            block = at.block
            if len(block.outs) > 1 and at is block.operations[-1]:
                _check_shared_branch_store(ctx, block, value, value, None)
            ctx.spill(at, representative, ctx.spill_infos[value])


def _point_available(ctx: RegAllocContext, value: Value, point: SpillPoint) -> bool:
    """Whether `point`'s representative still holds `value` in a register:
    a block argument does only while its block's entry has the value in
    one, which `_keep_unused_loop_values_in_memory()` may have taken back
    after the walk recorded the point."""
    representative = point.value
    return (
        representative not in ctx.origin
        or not isinstance(representative.owner, Block)
        or value in ctx.entry_states[representative.owner].register
    )


def _entered_filled(
    ctx: RegAllocContext, value: Value, block: Block, edges: list[SpillPoint]
) -> bool:
    """Whether every edge into `block` brings `value` with its slot filled:
    from a predecessor that has it in memory, or across an edge whose need
    deferred placement serves (`edges`)."""
    needs = {need.block for need in edges}
    for edge in block.ins:
        source = edge.source
        exit_state = ctx.exit_states.get(source)
        if exit_state is None:
            return False
        if value in exit_state.in_memory or source in needs:
            continue
        return False
    return bool(block.ins)


def _snapshot(state: RegAllocState | AllocState) -> AllocState:
    """Retain both logical identities and their current SSA definitions."""
    return AllocState(
        register=dict(state.register),
        in_memory=set(state.in_memory),
        current=dict(state.current),
    )


def _fold_allocated_reloads(ctx: RegAllocContext, function: MIFunction) -> None:
    """Fold adjacent single-read restores after actual residency is known.

    The early fold keeps a restore when a later instruction reads the same
    original value. Allocation may evict that register before the later read,
    leaving this particular restore with only one user after all. No lookahead
    estimate is needed now. Restrict folds to adjacent operations, after spill
    stores and edge transfers have been emitted: nothing can overwrite the
    shared stack slot between the load and its user.

    The hook must not write a register that holds a value living on. Where
    another input of the user has the register of one of its results, that
    input dies there, and the hook hears so with the registers live after
    the user, from a walk back over its block that takes every register as
    live at the block's end: a LEA adding the restore to such an input
    becomes an addition from memory into that register (x86 `_fold_lea()`),
    as selection's LEA ends up after allocation. Elsewhere every assigned
    register counts as living on, and no input as dying, which prohibits
    reties that would require choosing registers again. Existing untied
    memory forms keep their results and assignments. Edge and multiple-user
    restores stay put.
    """
    if not ctx.local_reloads:
        return
    assigned = frozenset(
        register
        for block in function.blocks
        for value in (
            *block.arguments,
            *(result for operation in block.operations for result in operation.results),
        )
        if (register := assigned_register(value)) is not None
    )
    live_after: dict[Block, dict[Operation, RegisterUnits]] = {}
    for reloaded, slot in ctx.local_reloads.items():
        uses = reloaded.uses
        if len(uses) != 1 or not isinstance(use := uses[0], OpOperand):
            continue
        operation = use.owner
        load = reloaded.owner
        assert isinstance(load, Operation)
        if operation.block is not load.block:
            continue
        operations = operation.block.operations
        if operations[operations.index(operation) - 1] is not load:
            continue
        constraint = operand_constraints(operation)[use.number]
        if (
            not isinstance(constraint, RegisterClassOperand)
            or constraint.tied_to is not None
        ):
            continue
        dying = _inputs_dying_into_results(operation, use.number)
        living_on = assigned
        if dying:
            block = operation.block
            if block not in live_after:
                live_after[block] = _registers_live_after(block, assigned)
            units = live_after[block].get(operation)
            if units is None:
                # An earlier fold replaced the user after the walk.
                dying = frozenset()
            else:
                living_on = frozenset(
                    register for register in assigned if register.register_units & units
                )
        ctx.fold_reload(operation, use.number, slot, dying, living_on)


def _inputs_dying_into_results(operation: Operation, skip: int) -> frozenset[int]:
    """The inputs other than `skip` whose register a result of `operation`
    takes: they cannot live on past it."""
    results = {
        register
        for result in operation.results
        if (register := assigned_register(result)) is not None
    }
    return frozenset(
        index
        for index, operand in enumerate(operation.operands)
        if index != skip and assigned_register(operand.value) in results
    )


def _registers_live_after(
    block: Block, assigned: frozenset[Register]
) -> dict[Operation, RegisterUnits]:
    """The units of `assigned` live after each operation of `block`, with all
    of them live at its end."""
    live: RegisterUnits = 0
    for register in assigned:
        live |= register.register_units
    after: dict[Operation, RegisterUnits] = {}
    for operation in reversed(block.operations):
        after[operation] = live
        live = step_backward(operation, live)
    return after


def _fold_allocated_constants(ctx: RegAllocContext, function: MIFunction) -> bool:
    """Fold each rematerializable value that ended up with one untied reader
    in its block into that reader, where the target can read it from memory
    as its definition does: from the constant pool, whose contents never
    change, so the reader need not follow the definition at once. A value
    that also feeds an edge or another read keeps its register. Runs once
    dead code is gone, block arguments nothing reads included; returns
    whether anything folded (doc/regalloc.md, "Reading a constant from
    memory")."""
    folded = False
    for block in function.blocks:
        for operation in list(block.operations):
            if len(operation.results) == 0 or operation.block is not block:
                continue
            for value in operation.results:
                uses = value.uses
                if (
                    len(uses) == 1
                    and isinstance(use := uses[0], OpOperand)
                    and use.owner.block is block
                    and _is_rematerializable(value)
                ):
                    break
            else:
                continue
            reader = use.owner
            constraint = operand_constraints(reader)[use.number]
            if (
                isinstance(constraint, RegisterClassOperand)
                and constraint.tied_to is None
            ):
                folded |= ctx.fold_constant(reader, use.number, value) is not None
    return folded


def _conflict_at_definition(
    conflicts: dict[Value, ValueSet], definitions: ValueSet, live: ValueSet
) -> None:
    """Note that `definitions` are made while `live`, themselves included, are
    live. No other point needs a look: of two values live at once, one is
    defined where the other is live."""
    for value in definitions:
        others = conflicts[value]
        others.update(live)
        others.discard(value)
    for value in live:
        conflicts[value].update(definitions)
        conflicts[value].discard(value)


def _coalesce_spill_slots(ctx: RegAllocContext, function: MIFunction) -> None:
    """Share slots across phi transfers only for noninterfering live ranges.

    Include definitions as well as reads: even a result unused locally can
    overwrite a slot when its deferred store is placed at the definition.
    Check every member when merging groups, not only the endpoints of an edge.
    This does not coalesce registers or change which values are spilled.
    """
    # A carried argument goes first into the slot of the value it stands in
    # for: it is the same bits, and the slot is filled before the loop.
    pairs: list[tuple[Value, Value]] = [
        (carried.value, argument) for argument, carried in ctx.carried.items()
    ]
    for block in function.blocks:
        for edge in block.outs:
            for operand, argument in zip(
                edge.operands, edge.dest.arguments, strict=True
            ):
                source = operand.value
                if (
                    source is not argument
                    and argument not in ctx.carried
                    and isinstance(source.type, RegisterClassResult)
                    and isinstance(argument.type, RegisterClassResult)
                    and source.type.register_class is argument.type.register_class
                    and not _is_rematerializable(source)
                ):
                    pairs.append((source, argument))
    candidates = {value for pair in pairs for value in pair}
    conflicts: dict[Value, ValueSet] = {value: set() for value in candidates}
    for block in function.blocks:
        live = ctx.liveness[block].live_out.keys() & candidates
        for operation in reversed(block.operations):
            if definitions := candidates.intersection(operation.results):
                live.update(definitions)
                _conflict_at_definition(conflicts, definitions, live)
                live.difference_update(definitions)
            live.update(
                operand.value
                for operand in operation.operands
                if operand.value in candidates
            )
        if definitions := candidates.intersection(block.arguments):
            live.update(definitions)
            _conflict_at_definition(conflicts, definitions, live)
    for argument, carried in ctx.carried.items():
        conflicts[argument].discard(carried.value)
        conflicts[carried.value].discard(argument)

    groups = {value: {value} for value in candidates}
    leaders = {value: value for value in candidates}
    for first, second in pairs:
        left, right = leaders[first], leaders[second]
        if left is right or any(
            conflicts[value] & groups[right] for value in groups[left]
        ):
            continue
        for value in groups[right]:
            leaders[value] = left
        groups[left].update(groups.pop(right))
    ctx.spill_leader = leaders
    # Members in the order of `pairs`, not of the sets: _stack_object() makes
    # the slot of the first largest member.
    spill_groups: dict[Value, list[Value]] = {}
    for value in dict.fromkeys(value for pair in pairs for value in pair):
        leader = leaders[value]
        if len(groups[leader]) > 1:
            spill_groups.setdefault(leader, []).append(value)
    ctx.spill_groups = spill_groups


def _value_order(function: MIFunction) -> dict[Value, int]:
    """Number every value by where it appears, for use as a tiebreak.

    Values hash by address, so ordering a set of them is not reproducible from
    one run to the next. Any decision that would otherwise come down to set
    iteration order sorts by this instead.
    """
    order: dict[Value, int] = {}
    for block in function.blocks:
        for argument in block.arguments:
            order[argument] = len(order)
        for operation in block.operations:
            for result in operation.results:
                order[result] = len(order)
    return order


def _simplify_boundary_parameters(ctx: RegAllocContext) -> None:
    """Remove trivial allocator arguments after all incoming edges are wired.

    A parameter whose incoming values other than itself are one value is
    replaced by it, and the parameters its uses on edges feed are looked at
    again, the last fed first. The replacements are worked out from
    summaries and made at the end (replace_block_arguments()): the incoming
    values of each parameter with their numbers of edges, and the
    parameters each one feeds, by its last use in its use list. Done on the
    IR, a block many calls unwind to, with a chain of parameters replaced
    from its end, would be looked at again for each use moved, its edges
    searched each time, and each replacement would move all uses gathered
    so far.
    """
    pending = [
        parameter
        for block, values in ctx.boundary_parameters.items()
        for value, parameter in values.items()
        if value in ctx.entry_states[block].register
    ]
    parameters = set(pending)
    incoming: dict[Value, dict[Value, int]] = {}
    feeds: dict[Value, dict[Value, int]] = {}
    for parameter in pending:
        block = parameter.owner
        assert isinstance(block, Block)
        counts: dict[Value, int] = {}
        for edge in block.ins:
            value = edge.operands[parameter.number].value
            if value is not parameter:
                counts[value] = counts.get(value, 0) + 1
        incoming[parameter] = counts
        fed: dict[Value, int] = {}
        for use in parameter.uses:
            if isinstance(use, BlockEdgeOperand):
                other = use.owner.dest.arguments[use.number]
                if other in parameters:
                    fed[other] = fed.pop(other, 0) + 1
        feeds[parameter] = fed
    # Popping a parameter whose incoming values did not change since it was
    # last looked at finds what it found then: several values.
    changed = set(parameters)
    steps: list[tuple[Value, Value]] = []
    while pending:
        parameter = pending.pop()
        if parameter not in changed or parameter not in parameters:
            continue
        changed.remove(parameter)
        counts = incoming[parameter]
        if len(counts) != 1:
            continue
        (replacement,) = counts
        fed = feeds.pop(parameter)
        for other, count in fed.items():
            if other not in parameters:
                continue
            pending.append(other)
            changed.add(other)
            if other is parameter:
                continue
            other_counts = incoming[other]
            left = other_counts.pop(parameter) - count
            if left:
                other_counts[parameter] = left
            if replacement is not other:
                other_counts[replacement] = other_counts.get(replacement, 0) + count
        into = feeds.get(replacement)
        if into is not None:
            # The uses of the parameter go after those of its replacement.
            # Those feeding parameters already replaced stay behind, or a
            # chain would carry them along to its end.
            for other, count in fed.items():
                if (
                    other in parameters
                    and other is not parameter
                    and other is not replacement
                ):
                    into[other] = into.pop(other, 0) + count
        steps.append((parameter, replacement))
        parameters.remove(parameter)
        del incoming[parameter]
    replace_block_arguments(steps)


def _keep_unused_loop_values_in_memory(ctx: RegAllocContext) -> None:
    """Drop register obligations for spilled values not read inside a loop.

    Run before edge transfers are emitted, when all local spills are known.
    Allocation may have reserved their registers, but no instruction in the
    loop depends on their contents. The deferred store must dominate every
    loop path, and reconciliation restores them on the way to an outside use.
    """
    assert ctx.flow is not None
    root = ctx.flow.loops.root
    demoted = set(ctx.demoted_arguments)
    spilled = ctx.spill_infos.keys() - demoted
    if len(ctx.loop_members) == 1 or not spilled:
        return
    reads = {
        block: {
            _origin(ctx, operand.value)
            for operation in block.operations
            for operand in operation.operands
        }
        | {
            _origin(ctx, operand.value)
            for edge in block.outs
            for operand in edge.operands
        }
        | {
            _origin(ctx, transfer.source)
            for edge in block.outs
            for transfer in ctx.pending_transfers.get(edge, ())
        }
        for block in ctx.entry_states
    }
    # Nested loops share the read and register sites. The register index
    # starts with every obligation. An outer loop can drop one, and forget
    # checks the current boundary states before changing them.
    read_sites: dict[Value, list[int]] = {}
    register_sites: dict[Value, list[int]] = {}
    for index, block in enumerate(ctx.loop_members[root]):
        if ctx.flow.loops.node2loop[block] is root:
            continue
        for value in reads[block] & spilled:
            read_sites.setdefault(value, []).append(index)
        entry = ctx.entry_states[block].register
        exit_registers = ctx.exit_states[block].register
        for value in entry.keys() | exit_registers.keys():
            if value in spilled:
                register_sites.setdefault(value, []).append(index)
    propagated: list[tuple[Block, Value]] = []
    # Count unresolved predecessors only for joins with a register to drop.
    # An absent value can never acquire a slot during this walk.
    blocked: dict[Block, dict[Value, int]] = {}

    def forget(block: Block, value: Value) -> bool:
        entry = ctx.entry_states[block]
        exit_state = ctx.exit_states[block]
        exited = value in exit_state.register
        entered = value in entry.register
        if entered:
            del entry.register[value]
            entry.in_memory.add(value)
        if exited:
            del exit_state.register[value]
            exit_state.in_memory.add(value)
        if entered or exited:
            for edge in block.outs:
                waiting = blocked.get(edge.dest)
                if exited and waiting is not None and waiting.get(value, 0) > 0:
                    waiting[value] -= 1
                propagated.append((edge.dest, value))
        return entered or exited

    pending = [root]
    while pending:
        loop = pending.pop()
        pending.extend(member for member in loop.members if isinstance(member, Loop))
        if loop.depth == 0:
            continue
        members = ctx.loop_members[loop]
        entry_weight = None
        # Visit only actual register obligations. Other blocks cannot change
        # for this value, and may pass thousands of unrelated spill slots.
        for value in ctx.spill_infos:
            retaining = register_sites.get(value)
            if retaining is None or value_block(value) in members:
                continue
            start = bisect_left(retaining, members.start)
            stop = bisect_left(retaining, members.stop, lo=start)
            if start == stop:
                continue
            sites = read_sites.get(value)
            if sites is not None and members.has_occurrence(sites):
                continue
            if not any(value in ctx.exit_states[block].in_memory for block in members):
                continue
            points = [
                point
                for point in ctx.spill_points.get(value, [])
                if point.block in members
            ]
            if points:
                if entry_weight is None:
                    entry_weight = sum(
                        _edge_weight(ctx, edge)
                        for member in members
                        for edge in member.ins
                        if edge.source not in members
                    )
                if sum(_weight(ctx, point.block) for point in points) < entry_weight:
                    # Only evicted on paths rarer than the loop's entry.
                    continue
            if stop - start == members.stop - members.start and all(
                value in ctx.entry_states[block].register
                and value in ctx.exit_states[block].register
                for block in members
            ):
                # Nothing in this loop took its register, so there is nothing
                # to restore on the back edges, and forgetting it would only
                # add a reload after the loop.
                continue
            changed = False
            for index in range(start, stop):
                changed |= forget(members.blocks[retaining[index]], value)
            if changed:
                ctx.displaced.add(value)

    # Continue through unused exit blocks so restores belong near the first
    # real use, not on the loop's conditional exit branch. Keep paths that
    # bypass the loop in registers if any predecessor still supplies one.
    # The block that reads the value gets its reload at its top when it has
    # one predecessor whose branch has another successor that does not want
    # the value in a register: the edge from that predecessor has no block
    # of its own, so the reload would otherwise sit in front of the branch,
    # where every round of a loop exited there executes it. Siblings that
    # all want it share the one reload in front of the branch as before.
    parameter_users: _ParameterUsers | None = None
    while propagated:
        block, value = propagated.pop()
        if value_block(value) is block:
            continue
        edges = block.ins
        if len(edges) == 1:
            boundary = ctx.exit_states[edges[0].source]
            if value not in boundary.in_memory or value in boundary.register:
                continue
            if value in reads[block]:
                if _sibling_edge_lacks(ctx, edges[0], value) or _sibling_needs_register(
                    ctx, edges[0], value
                ):
                    parameter_users = _restore_at_entry(
                        ctx, block, value, parameter_users
                    )
                continue
        elif edges:
            if value in reads[block] or (
                value not in ctx.entry_states[block].register
                and value not in ctx.exit_states[block].register
            ):
                continue
            waiting = blocked.setdefault(block, {})
            missing = waiting.get(value)
            if missing is None:
                missing = 0
                for edge in edges:
                    boundary = ctx.exit_states[edge.source]
                    if value in boundary.register:
                        missing += 1
                    elif value not in boundary.in_memory:
                        missing = -1
                        break
                waiting[value] = missing
            if missing:
                continue
        elif value in reads[block]:
            continue
        forget(block, value)


def _sibling_needs_register(
    ctx: RegAllocContext, edge: BlockEdge, value: Value
) -> bool:
    """Whether the register `edge.dest` expects `value` in is read by the
    terminator of `edge.source` or expected to hold another value by another
    successor: a reload into it in front of the branch would overwrite that
    (doc/regalloc.md, "Edge reconciliation")."""
    register = ctx.entry_states[edge.dest].register.get(value)
    if register is None:
        return False
    units = register.register_units
    for operand in edge.source.terminator().operands:
        if (
            isinstance(operand, OpOperand)
            and isinstance(
                operand.value.type, (FixedRegisterResult, RegisterClassResult)
            )
            and not is_arbitrary(operand.value)
            and get_register(operand.value).register_units & units
        ):
            return True
    origin = _origin(ctx, value)
    for other in edge.source.outs:
        state = ctx.entry_states.get(other.dest)
        if other is edge or state is None:
            continue
        for held, held_register in state.register.items():
            if (
                held_register.register_units & units
                and _origin(ctx, held) is not origin
            ):
                return True
    return False


def _sibling_edge_lacks(ctx: RegAllocContext, edge: BlockEdge, value: Value) -> bool:
    """Whether another edge out of `edge.source` leads to a block that does
    not expect `value` in a register."""
    return any(
        other is not edge and value not in ctx.entry_states[other.dest].register
        for other in edge.source.outs
        if other.dest in ctx.entry_states
    )


type _ParameterUsers = dict[tuple[Value, Value], list[AllocState]]


def _index_boundary_parameter_users(ctx: RegAllocContext) -> _ParameterUsers:
    """Index references by original value and its boundary parameter."""
    parameters = {
        parameter
        for originals in ctx.boundary_parameters.values()
        for parameter in originals.values()
    }
    users: _ParameterUsers = {}
    for boundary in chain(ctx.entry_states.values(), ctx.exit_states.values()):
        for original, representative in boundary.current.items():
            if representative in parameters:
                users.setdefault((original, representative), []).append(boundary)
    return users


def _restore_at_entry(
    ctx: RegAllocContext,
    block: Block,
    value: Value,
    parameter_users: _ParameterUsers | None,
) -> _ParameterUsers | None:
    """Reload `value` at the top of `block` rather than on its one incoming
    edge, which holds it only in memory.

    The block's reads were allocated against the parameter that carries the
    value in from the edge; they read the reload instead, which takes the
    parameter's register, and the parameter goes with the edge's register
    obligation. Later blocks that inherited the parameter as the value's
    representative read the reload too.
    """
    entry = ctx.entry_states[block]
    register = entry.register.get(value)
    parameter = ctx.boundary_parameters.get(block, {}).get(value)
    if register is None or parameter is None:
        return parameter_users
    if never_reached(block) and value in ctx.spill_infos:
        # The synthetic trap reads this value only to keep its unwind home
        # live. Read the slot in the trap's metadata without adding code.
        terminator = block.terminator()
        while parameter.uses:
            use = parameter.uses[0]
            assert isinstance(use, OpOperand) and use.owner is terminator
            folded = ctx.fold_reload(
                terminator, use.number, ctx.spill_infos[value], frozenset(), frozenset()
            )
            assert folded is not None
            terminator, _ = folded
        del entry.register[value]
        entry.in_memory.add(value)
        entry.current.pop(value, None)
        return parameter_users
    reloaded = _emit_restore(ctx, _top_of(block), value, register)
    _stand_in(ctx, reloaded, value)
    replace_uses_with(parameter, reloaded)
    del entry.register[value]
    entry.in_memory.add(value)
    entry.current.pop(value, None)
    if parameter_users is None:
        parameter_users = _index_boundary_parameter_users(ctx)
    # Restores only remove parameter references or replace one with a
    # reload. A trap or the entry above may have dropped an indexed one.
    for boundary in parameter_users.pop((value, parameter), ()):
        if boundary.current.get(value) is parameter:
            boundary.current[value] = reloaded
    return parameter_users


def _hammock_joins(entry: Block, dominators: DominatorTree[Block]) -> set[Block]:
    """Small if regions whose only exit is their join.

    Include nested conditionals, split edges and whole loops inside an arm,
    such as patternCompare's loop over a multibyte character's continuation
    bytes. The region is what the head dominates on the way to the join:
    every edge goes to the join or to a block the head strictly dominates,
    and an edge back in RPO is a loop's own back edge to a header inside
    the region. A side exit, an edge back to the head or a block without
    successors rejects the join, as does a join that is a loop header
    itself; its back edges are not allocated when its arguments are. The
    walk is bounded to 32 blocks.
    """
    order = _cfg_rpo(entry)
    positions = {block: index for index, block in enumerate(order)}
    joins: set[Block] = set()
    for join in order:
        if not 2 <= len(join.ins) <= 8:
            continue
        head = dominators.immediate_dominator(join)
        if head is None or len(head.outs) != 2:
            continue
        if any(dominators.dominates(join, edge.source) for edge in join.ins):
            continue
        pending = [head]
        seen: set[Block] = set()
        valid = True
        while pending and valid:
            block = pending.pop()
            if block is join or block in seen:
                continue
            seen.add(block)
            if len(seen) > 32 or not block.outs:
                valid = False
                break
            for edge in block.outs:
                dest = edge.dest
                if dest is join:
                    if positions[block] < positions[join]:
                        continue
                    valid = False
                    break
                if (
                    dest is head
                    or not dominators.dominates(head, dest)
                    or (
                        positions[dest] <= positions[block]
                        and not dominators.dominates(dest, block)
                    )
                ):
                    valid = False
                    break
                pending.append(dest)
        if valid:
            joins.add(join)
    return joins


def _record_join_preferences(
    ctx: RegAllocContext, block: Block, joins: set[Block]
) -> None:
    """The first allocated incoming edge establishes a shared soft home.

    Later definitions consult this home before selecting their result registers,
    including non-tied instructions whose inputs die at the definition. Entry
    allocation remains authoritative if pressure prevents coalescing an edge.
    """
    boundary = ctx.exit_states[block]
    for outgoing in block.outs:
        edge = outgoing
        # A split bypass edge need not be allocated before the other arm.
        # Its jump changes no registers; consult the head's exit directly.
        bypass = edge.dest
        if (
            bypass not in joins
            and len(bypass.ins) == 1
            and len(bypass.outs) == 1
            and len(bypass.operations) == 1
            and not bypass.terminator().results
            and isinstance(name := bypass.terminator().name, MIOperationName)
            and name.control_flow is ControlFlowShape.JUMP
        ):
            edge = bypass.outs[0]
        if edge.dest not in joins:
            continue
        for operand, argument in zip(edge.operands, edge.dest.arguments, strict=True):
            value = operand.value
            if edge is not outgoing and value.owner is bypass:
                value = outgoing.operands[value.number].value
            # A fixed-register argument, such as a return value at the
            # exit, is at home in its own register, wherever the arm
            # happened to hold the value.
            argument_type = argument.type
            if isinstance(argument_type, FixedRegisterResult):
                register = argument_type.register
            else:
                register = boundary.register.get(_origin(ctx, value))
            if register is not None:
                ctx.join_preferences.setdefault(argument, register)


def _untied_read_classes(reads: list[OpOperand]) -> list[RegisterClass] | None:
    classes: list[RegisterClass] = []
    for use in reads:
        required = operand_constraints(use.owner)[use.number]
        if (
            not isinstance(required, RegisterClassOperand)
            or required.tied_to is not None
        ):
            return None
        classes.append(required.register_class)
    return classes


def _coalesce_header_registers(
    ctx: RegAllocContext, state: RegAllocState, block: Block
) -> None:
    """Share a spare register between disjoint header and backedge lifetimes.

    A header-local argument dies before its incoming next-round value is
    defined. An otherwise unused register can hold both, avoiding the hot
    backedge copy at the cost of a copy on entry. Other assignments stay put.
    """
    assert ctx.flow is not None
    loop = ctx.flow.loops.node2loop[block]
    if loop.depth == 0 or loop.members[0] is not block:
        return
    backedges = [edge for edge in block.ins if edge.source in ctx.loop_members[loop]]
    if sum(_edge_weight(ctx, edge) for edge in backedges) <= sum(
        _edge_weight(ctx, edge) for edge in block.ins if edge not in backedges
    ):
        return
    positions = {operation: index for index, operation in enumerate(block.operations)}
    entry = ctx.entry_states[block]
    occupied = entry.assigned_units() | ctx.unallocatable_units
    for operation in block.operations:
        occupied |= clobbered_register_units(operation)
        for required in operand_constraints(operation):
            if isinstance(required, FixedRegisterOperand):
                occupied |= required.expected_register.register_units
        for value in (
            *operation.results,
            *(operand.value for operand in operation.operands),
        ):
            location = assigned_register(value)
            if location is not None:
                occupied |= location.register_units
    moved_sources: set[Value] = set()
    for argument in _block_arguments(ctx, block):
        constraint = argument.type
        if (
            not isinstance(constraint, RegisterClassResult)
            or argument not in entry.register
            or argument in ctx.spill_infos
            or argument in state.register
        ):
            continue
        reads = [
            use
            for use in argument.uses
            if isinstance(use, OpOperand) and use.owner.block is block
        ]
        if not reads or len(reads) != len(argument.uses):
            continue
        classes = _untied_read_classes(reads)
        if classes is None:
            continue
        sources = {edge.operands[argument.number].value for edge in backedges}
        if len(sources) != 1:
            continue
        source = next(iter(sources))
        source_type = source.type
        if (
            source in moved_sources
            or not isinstance(source.owner, Operation)
            or source.owner.block is not block
            or positions[source.owner] <= max(positions[use.owner] for use in reads)
            or not isinstance(source_type, RegisterClassResult)
            or source_type.tied_to is not None
            or source in ctx.spill_infos
            or state.current.get(source) is not source
            or state.register[source] is entry.register[argument]
        ):
            continue
        source_reads = [
            use
            for use in source.uses
            if isinstance(use, OpOperand) and use.owner.block is block
        ]
        source_classes = _untied_read_classes(source_reads)
        if source_classes is None:
            continue
        for register in constraint.register_class:
            if (
                not _available(occupied, register)
                or register not in source_type.register_class
                or any(register not in cls for cls in (*classes, *source_classes))
            ):
                continue
            _free_register(state, source, state.register[source])
            constraint._register = register
            entry.register[argument] = register
            source_type._register = register
            _assign_register(state, source, register)
            occupied |= register.register_units
            moved_sources.add(source)
            break


def _check_split_edges(function: MIFunction) -> None:
    """Allocation requires split critical edges: an edge from a block with
    several successors leads to a block with one predecessor, so that what
    the edge needs can be placed in front of the shared branch (see
    `_reserved_registers()`), unless it is abnormal, which carries nothing
    but state (doc/returns_twice.md)."""
    for block in function.blocks:
        if len(block.outs) < 2:
            continue
        for edge in block.outs:
            if len(edge.dest.ins) > 1 and not is_abnormal_edge(block, edge.dest):
                raise AssertionError(
                    f"critical edge {get_value_name(block)} -> "
                    f"{get_value_name(edge.dest)} reaches register allocation"
                )


def allocate_registers(
    ctx: RegAllocContext,
    function: MIFunction,
    *,
    am: AnalysisManager[MIFunction] | None = None,
    check_liveness: bool = False,
) -> None:
    assert function.has_property(SCHEDULED)
    _check_split_edges(function)
    if DEBUG:
        print_liveness(function, ctx.liveness)

    am = am or AnalysisManager(function)
    loop_info = am.get_analysis(analyses.loops)
    ctx.frequencies = am.get_analysis(analyses.frequencies)
    # Only loops ask for the pressure, of their own blocks; it stays valid
    # until carrying invariants changes the function.
    pressure = None
    in_loops = {block for block, loop in loop_info.node2loop.items() if loop.depth}
    if ctx.pressure_banks and in_loops:
        pressure = compute_register_pressure(
            function, ctx.pressure_banks, in_loops, liveness=ctx.liveness
        )
    if pressure is not None and ctx.carry_loop_invariants:
        ctx.carried, changed = carry_loop_invariants(
            function,
            pressure,
            ctx.liveness,
            loop_info,
            ctx.frequencies,
            ctx.copy_register_class,
            ctx.stand_in_type,
            _is_rematerializable,
            ctx.rematerialize,
            ctx.is_constant_pool_load,
            ctx.fold_constant,
        )
        if changed:
            updated = compute_liveness(ctx.unallocatable_modeled, function)
            pressure.refresh(changed, ctx.liveness, updated)
            ctx.liveness = updated
        if check_liveness:
            # Discovery order can break ties during allocation.
            fresh = compute_liveness(ctx.unallocatable_modeled, function)
            assert list(ctx.liveness) == list(fresh)
            for block, info in fresh.items():
                cached = ctx.liveness[block]
                assert list(cached.live_in) == list(info.live_in), get_value_name(block)
                assert list(cached.live_out) == list(info.live_out), get_value_name(
                    block
                )
            assert pressure == compute_register_pressure(
                function, ctx.pressure_banks, in_loops, liveness=fresh
            )
            del fresh
    ctx.flow = compute_flow(
        function, ctx.liveness, loop_info, ctx.frequencies, ctx.copy_register_class
    )
    ctx.outermost_loops = outermost_loops(loop_info.root)
    ctx.value_order = _value_order(function)
    _prepare_loop_costs(ctx, pressure)
    if "keep-addresses" in ctx.experiments:
        _prepare_address_recreations(ctx, function)
    if "no-call-exchange" not in ctx.experiments:
        _call_reloads(am.get_analysis(analyses.dominators), ctx, function)
    _coalesce_spill_slots(ctx, function)

    entry = function.entry()
    edges: list[BlockEdge] = []
    joins = _hammock_joins(entry, am.get_analysis(analyses.dominators))
    for block in _cfg_rpo(entry):
        next_uses = ctx.flow.cursor(block)

        entry_state = _entry_state(ctx, block, next_uses)
        ctx.entry_states[block] = entry_state
        if DEBUG:
            print(f"Entry state {get_value_name(block)}: {entry_state.describe()}")
        # Record each edge once, when both endpoint assignments are known.
        # Emit transfers after unused loop register obligations are removed.
        for edge in block.ins:
            if edge.source in ctx.allocated_blocks:
                edges.append(edge)

        state = _seed_state(ctx, block, entry_state, next_uses)
        _allocate_block(ctx, state, block)
        live_out = ctx.liveness[block].live_out
        assert all(value in live_out for value in state.register), (
            f"a register holds a value that dies in {get_value_name(block)}"
        )
        _coalesce_header_registers(ctx, state, block)

        exit_state = _snapshot(state)
        ctx.exit_states[block] = exit_state
        _record_join_preferences(ctx, block, joins)
        if DEBUG:
            print(f"Exit state {get_value_name(block)}: {exit_state.describe()}")
        for edge in block.outs:
            if edge.dest in ctx.allocated_blocks:
                edges.append(edge)

    _keep_unused_loop_values_in_memory(ctx)
    for edge in edges:
        _reconcile_from(ctx, edge)
    ctx.successor_reads.clear()

    # Last, so that every eviction point is on record before the stores that
    # have to reach them are placed.
    _emit_deferred_spills(ctx, function, am=am)
    _check_demoted_arguments(ctx)
    for block, parameters in ctx.boundary_parameters.items():
        for value, parameter in parameters.items():
            if value not in ctx.entry_states[block].register:
                assert not parameter.uses
                remove_block_argument(parameter)
    _simplify_boundary_parameters(ctx)
    if "keep-filled-stores" not in ctx.experiments:
        # Before the folds: a restore read once more than by the store that
        # goes may fold into that reader.
        remove_filled_stores(function, set(ctx.spill_infos.values()), ctx.classify)
    _fold_allocated_reloads(ctx, function)
    # Allocation leaves values nobody reads: a preservation chain a later
    # spill made unnecessary, a definition every use of which got its own
    # rematerialization, and block arguments that SSA reconstruction for
    # restored values created and the block then evicted before reading -- a
    # loop header's back edge recreating a constant for an argument it
    # overwrites at once (patternCompare) -- together with whatever only fed
    # them.
    remove_dead_code(function)
    if _fold_allocated_constants(ctx, function):
        remove_dead_code(function)
