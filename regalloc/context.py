"""The records register allocation shares between its phases, and the small
queries they all use.

`RegAllocContext` holds one function's allocation: the target's hooks, the
analyses computed before the walk over the blocks, and what the walk
records for later phases (entry and exit states, spill points, origins).
`AllocState` is the location of each value at a block boundary,
`RegAllocState` the state of the block being allocated. Besides them the
names of the experiments (`REGALLOC_EXPERIMENTS`), transfers, spill points,
and queries such as a value's origin (`_origin()`), whether it can be
recreated (`_is_rematerializable()`), register unit sets and a block's
tracked arguments and edge operands.

Imports no other module of the allocator; each of them builds on this one.
The target creates the context (x86/regalloc.py) and allocate_registers()
(regalloc/regalloc.py) fills it in the order that module describes."""

from __future__ import annotations

from collections.abc import Callable, Iterable, Iterator
from dataclasses import dataclass, field

from analysis.block_frequency import BlockFrequencyInfo
from analysis.register_pressure import (
    PressureBank,
)
from graph.dfs import postorder
from graph.dominance import DominatorTree
from graph.loops import Loop, LoopRegion
from ir.ir import (
    Block,
    BlockEdge,
    BlockEdgeOperand,
    Operation,
    OpOperand,
    Value,
    successor_blocks,
)
from mir.arbitrary import is_arbitrary
from mir.mifunction import (
    MIFunction,
    get_value_name,
)
from mir.mioperation import (
    MI_CLOBBERS,
    FixedRegisterOperand,
    FixedRegisterResult,
    MIOperation,
    RegisterClassOperand,
    RegisterClassResult,
    clobbered_register_units,
    operand_constraints,
    stand_in_type,
)
from mir.mistack import StackObject, is_frame_ready
from mir.mistate import AntiDependencyType, StateType
from mir.registers import (
    Register,
    RegisterClass,
    RegisterUnits,
)
from mir.target_dialect import TargetDialect
from mir.traits import DISTINCT, REMATERIALIZABLE, UNSCHEDULED

from .check import Transfer as ValueTransfer
from .flow import (
    FlowCursor,
    FlowInfo,
)
from .frame_layout import References
from .liveness import (
    LivenessInfo,
    LiveValues,
    ValueSet,
)
from .loop_invariants import CarriedValue

# Default-off alternatives to the allocator's heuristics, by the name that
# `cg_test.py --regalloc-experiment NAME` enables them with. Each reads
# `RegAllocContext.experiments`; doc/regalloc.md, "Experiments", and the
# proposals in doc/regalloc_ideas.md:
# - call-exchange: the exchange of a caller's value for a value at a call
#   (_exchange_entry_value()) counting as its benefit the reloads after the
#   calls in the blocks reachable from the call, not only those in the
#   call's own block that a register saves.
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
#   filled, rather than entering in memory, or where it is a recipe that
#   arrives in another register, rather than being rebuilt where it is read
#   (_place_loop_live_in()).
# - join-takes-arrivals: where the target spares join arrivals, an argument
#   of an ordinary join that takes any free register takes the first free
#   one, also where a later argument of the join arrives in it, rather than
#   leaving those to them (_awaited_units()).
# - join-skips-memory: an argument of an ordinary join takes a register
#   wherever one is free, also where the edges that bring it only in its
#   slot would each reload it, rather than staying in memory where that
#   costs less (_memory_cheaper()).
# - join-constants-light: an ordinary join weighs the registers that only
#   recreatable values arrive in next to nothing, so that the edges that
#   bring a computed value decide where the argument lives
#   (_light_constant_arrivals()), also where the target does not opt in
#   (`light_join_constants`).
# - homes-side-exits: an if region may have paths that leave it and still
#   give its join a shared home (_hammock_joins()), also where the target
#   does not opt in (`side_exit_homes`).
# - keep-addresses: the address of a symbol, which a target's
#   `long_recreation` hook names, keeps a register that calls leave rather
#   than being recreated after each call.

# Successors from which a block counts as a dispatch.
DISPATCH_SUCCESSORS = 8

REGALLOC_EXPERIMENTS: frozenset[str] = frozenset(
    {
        "call-exchange",
        "join-drops-slot",
        "join-slot-whole-chain",
        "dispatch-keeps-rare-reads",
        "dispatch-counts-any-read",
        "dispatch-keeps-recipes",
        "dispatch-nearest-reader",
        "defer-guarded-recipes",
        "join-hint-any-edge",
        "entry-admits-unread",
        "entry-unread-to-memory",
        "unread-out-first",
        "keep-addresses",
        "entry-takes-clobbered",
        "join-takes-arrivals",
        "join-skips-memory",
        "join-constants-light",
        "homes-side-exits",
    }
)

type InsertionPoint = Operation


def _cfg_rpo(entry: Block) -> list[Block]:
    result = postorder((entry,), successors=successor_blocks)
    result.reverse()
    return result


@dataclass(slots=True)
class CallDemand:
    """The calls of a loop in one pressure bank, for _make_call_room().

    `calls` holds each call's weight and how many values defined in the
    loop cross it. `runs` holds the live-ins the loop reads and the
    header's arguments by value, each with the range [first, end) of the
    calls in `calls` it crosses, one run per block: only the entry knows
    which of them arrive in a register.
    """

    calls: list[tuple[float, int]] = field(default_factory=list)
    runs: list[tuple[Value, int, int]] = field(default_factory=list, repr=False)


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

    def __init__(
        self, register_class: RegisterClass, operation: Operation, spelling: str
    ) -> None:
        super().__init__(f"No register in {spelling} can be freed")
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
    # Every access to a stack object in program order, as frame layout takes
    # them (regalloc/frame_layout.py); None where the target lists none, and
    # stores into a slot nothing reads afterwards then stay.
    stack_references: Callable[[MIFunction], References] | None = None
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
    # Opt into keeping long recipes across calls when a register is
    # available. The keep-addresses experiment permits eviction too.
    keep_long_recreations: bool = False
    # An argument of an ordinary join that takes any free register leaves
    # those the join's later arguments arrive in (_awaited_units()). On x86
    # this means fewer copies statically but more executed in zstd's sequence
    # decoder, so only AArch64 opts in.
    spare_join_arrivals: bool = False
    # An ordinary join weighs the registers that only recreatable values
    # arrive in next to nothing (_light_constant_arrivals()). AArch64 opts
    # in; x86 is unmeasured, the join-constants-light experiment turns it on.
    light_join_constants: bool = False
    # Give a join a shared home also where paths leave its if region
    # (_hammock_joins()). AArch64 opts in; x86 is unmeasured, the
    # homes-side-exits experiment turns it on.
    side_exit_homes: bool = False
    # Price infrequent reads by their combined weight instead of keeping
    # every recipe at the loop header when the bank is over capacity.
    release_sparse_recipes: bool = False
    # Copy fixed call inputs out of the way before occupying their
    # registers. A cycle may use a temporary clobbered by the call.
    order_call_inputs: bool = False
    # Let a recipe the loop reads give up a register that survives calls
    # for a value crossing them (_make_call_room()). Off on x86, where it
    # traded a constant for more copies at the back edge as often as not.
    call_room_recipes: bool = False
    # Recreate every short recipe an edge moves rather than copy it
    # (reconcile_edge()): where a constant costs no more than a copy, as on
    # AArch64. On x86 only a recipe on a move cycle is recreated.
    edge_recipes: bool = False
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
    # How the target spells its register classes, for diagnostics.
    dialect: TargetDialect | None = None
    loop_rematerialization: dict[Value, dict[Loop[Block], float]] = field(
        default_factory=dict, repr=False
    )
    # Per loop with calls and pressure bank, the values crossing the calls
    # (_prepare_call_demand(), read by _make_call_room()).
    loop_call_demand: dict[Loop[Block], dict[str, CallDemand]] = field(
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
    # Whether to clone rematerializable invariants on entry to the loop.
    rebuild_loop_invariants: bool = True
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
    # For each block with a call, in function order,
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
    # Under call-exchange only, which reads them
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


def _next_use_distance(next_uses: FlowCursor, value: Value) -> int:
    return next_uses.lookahead(value).distance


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


def _is_back_edge(ctx: RegAllocContext, edge: BlockEdge) -> bool:
    """Whether `edge` enters a loop header from inside its loop."""
    assert ctx.flow is not None
    loop = ctx.flow.loops.node2loop[edge.dest]
    return (
        loop.depth > 0
        and loop.members[0] is edge.dest
        and edge.source in ctx.loop_members[loop]
    )
