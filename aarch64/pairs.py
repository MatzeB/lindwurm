"""Pair adjacent transfers and fold base updates after frame lowering.

Before scheduling, bring a loop pointer update back to the block of
its only other reader for a possible post-indexed transfer.

Two loads or stores of the same kind off the same base value at
adjacent offsets that a pair instruction reaches, become one pair at the
place of the first or the second; both search directions stop after
`SEARCH_LIMIT` instructions, as llc's. Neither may be volatile. A load
pair needs distinct registers. Between the two, no conflicting memory
access and no write of a moved operand's register or read or write of
a moved result's register; a load from the function's constant pool
does not conflict with two stores, nor does a plain non-volatile access
that no state orders against either, unless both it and the pair are
off SP or X29 (spills and reloads are not ordered by state). The state
operands order the pair with what came before either access. Before
pairing, the second of two neighbouring stores whose constant (a pool Q
load or a one-instruction integer) was built between them in the first's
register gets a caller-saved register free over its span
(_spread_constant_stores()). Neighbours out of a pair's offset range
that would pair otherwise get a nearer base by an ADD into a free
register where at least two pairs form (_rebase_far_pairs()). Then fold
in-place updates into single or paired transfers without moving the
access or changing its state. Frame saves and restores stay as they are
for unwinding. See doc/aarch64_pairs.md.
"""

from __future__ import annotations

from collections.abc import Hashable
from dataclasses import dataclass, replace
from typing import cast

from ir.ir import INVALID_BLOCK, Block, BlockEdgeOperand, Operation, OpOperand, Value
from ir.mutate import invalidate_operation, replace_uses_with
from isel.rewrite_utils import move_operation
from llvm_ir.globals import GlobalVariable
from mir import analyses
from mir.arbitrary import is_arbitrary
from mir.mifunction import DYNAMIC_STACK, MIFunction
from mir.mioperation import (
    MI_CLOBBERS,
    FixedRegisterOperand,
    FixedRegisterResult,
    MIOperationName,
    MIOperationProperties,
    ReadRegister,
    RegisterClassOperand,
    RegisterClassResult,
    add_mi_operand,
    clobbered_register_units,
    operand_constraints,
)
from mir.mistate import STATE_JOIN, StateType, type_state
from mir.registers import Register, assigned_register, step_backward
from mir.returns_twice import dispatch_block
from passes.analysis import AnalysisManager
from passes.run import managed_pass
from regalloc.post_regalloc_liveness import RegisterLivenessQuery

from .gen import instructions as i
from .gen import registers as r
from .instruction_lists import (
    PAIRED,
    PLAIN_ACCESS_BYTES,
    UNORDERED_LOADS,
    UNORDERED_STORES,
    WRITEBACK_FORMS,
)
from .operands import Displacement, ImmediateOperand, MemoryProperties, PageReference

_UNORDERED = UNORDERED_LOADS | UNORDERED_STORES

# llc's aarch64-load-store-scan-limit.
SEARCH_LIMIT = 20


@dataclass(slots=True)
class _Access:
    op: Operation
    load: bool
    size: int
    pair: MIOperationName
    base: Value
    offset: int
    data: Value
    state_in: Value
    state_out: Value


def _memory(op: Operation) -> MemoryProperties:
    name = op.name
    assert isinstance(name, MIOperationName)
    props = op.props(name.properties_type)
    assert isinstance(props, MemoryProperties)
    return props


def _plain_offset(op: Operation) -> int | None:
    offset = getattr(_memory(op), "offset", None)
    return offset if isinstance(offset, int) else None


def _base(op: Operation) -> Value:
    rn = op.name.OP_Rn  # ty: ignore[unresolved-attribute]
    return op.operands[rn.operand_index].value


def _state_operand(op: Operation) -> Value:
    return next(o.value for o in op.operands if isinstance(o.value.type, StateType))


def _state_result(op: Operation) -> Value:
    return next(v for v in op.results if isinstance(v.type, StateType))


def _access(op: Operation, saves: set[tuple[int, int]]) -> _Access | None:
    kind = PAIRED.get(op.name)
    if kind is None:
        return None
    offset = _plain_offset(op)
    if _memory(op).volatile or offset is None:
        return None
    load, size, pair = kind
    base = _base(op)
    if assigned_register(base) is r.R_SP and any(
        offset < end and start < offset + size for start, end in saves
    ):
        return None
    data = op.results[0] if load else op.operands[0].value
    return _Access(
        op, load, size, pair, base, offset, data, _state_operand(op), _state_result(op)
    )


def _units(value: Value) -> int:
    register = assigned_register(value)
    return 0 if register is None else register.register_units


def _reads(op: Operation) -> int:
    units = 0
    for operand in op.operands:
        units |= _units(operand.value)
    return units


def _writes(op: Operation) -> int:
    units = 0
    for result in op.results:
        units |= _units(result)
    if op.has_trait(MI_CLOBBERS):
        units |= clobbered_register_units(op)
    return units


def _rooted(base: Value) -> tuple[Value, int]:
    """`base` as the value a chain of ADD and SUB immediates starts from
    and the chain's sum: _rebase_far_pairs() adds one, and the prologue
    derives the body's SP and the frame pointer from one SP."""
    delta = 0
    for _ in range(4):
        owner = base.owner
        if not isinstance(owner, Operation):
            break
        if owner.name is i.I_ADDXri:
            add = owner.props(i.ADDXriProperties)
            if not isinstance(add.imm, int):
                break
            delta += add.imm << add.shift
        elif owner.name is i.I_SUBXri:
            sub = owner.props(i.SUBXriProperties)
            if not isinstance(sub.imm, int):
                break
            delta -= sub.imm << sub.shift
        else:
            break
        base = owner.operands[0].value
    return base, delta


def _disjoint(op: Operation, first: _Access, second: _Access) -> bool:
    """Whether `op`, a memory access, stays apart from both: off the same
    base, or off one that ADD immediates relate to it."""
    size = PLAIN_ACCESS_BYTES.get(op.name)
    if size is None:
        return False
    offset = _plain_offset(op)
    if offset is None:
        return False
    low = min(first.offset, second.offset)
    if _base(op) is not first.base:
        root, shift = _rooted(_base(op))
        first_root, delta = _rooted(first.base)
        if root is not first_root:
            return False
        offset += shift
        low += delta
    return offset + size <= low or low + first.size * 2 <= offset


def _state_ancestors(
    value: Value, positions: dict[Operation, float], low: float
) -> set[Operation]:
    """The operations after position `low` whose state `value` follows."""
    found: set[Operation] = set()
    pending = [value]
    while pending:
        owner = pending.pop().owner
        if not isinstance(owner, Operation) or owner in found:
            continue
        if positions.get(owner, -1) <= low:
            continue
        found.add(owner)
        pending.extend(
            o.value for o in owner.operands if isinstance(o.value.type, StateType)
        )
    return found


def _unordered_load(
    op: Operation,
    first: _Access,
    positions: dict[Operation, float],
    before_second: set[Operation],
) -> bool:
    """Whether load `op` between two paired loads keeps no order with them:
    no volatile access, and no state chain from the first or to the second,
    as relaxed atomic loads have."""
    if _memory(op).volatile or op in before_second:
        return False
    return first.op not in _state_ancestors(
        _state_operand(op), positions, positions[first.op] - 1
    )


def _memory_allows(
    between: list[Operation],
    first: _Access,
    second: _Access,
    positions: dict[Operation, float],
    pool: frozenset[str],
) -> bool:
    before_second: set[Operation] | None = None
    ordered: set[Operation] | None = None
    for op in between:
        if not any(isinstance(v.type, StateType) for v in op.results) and not any(
            isinstance(o.value.type, StateType) for o in op.operands
        ):
            continue
        if op.name is STATE_JOIN:
            continue
        if ordered is None:
            ordered = _state_ancestors(
                second.state_in, positions, positions[first.op]
            ) | _state_descendants(first.state_out, positions, positions[second.op])
        if (
            op not in ordered
            and op.name in _UNORDERED
            and not _memory(op).volatile
            and not (_frame_base(_base(op)) and _frame_base(first.base))
        ):
            # No state orders this plain access against either of the two:
            # both may pass it. Spills and reloads all follow the frame
            # setup, not each other, so two frame accesses are checked.
            continue
        if first.load and op.name in UNORDERED_LOADS:
            if before_second is None:
                before_second = _state_ancestors(
                    second.state_in, positions, positions[first.op]
                )
            if _unordered_load(op, first, positions, before_second):
                continue
            return False
        if not first.load and _pool_load(op, pool):
            continue
        if not _disjoint(op, first, second):
            return False
    return True


def _frame_base(base: Value) -> bool:
    """Whether `base` is SP or X29, through which spill slots, which state
    does not order, are accessed."""
    register = assigned_register(_rooted(base)[0])
    return register in (r.R_SP, r.R_FP)


def _state_descendants(
    value: Value, positions: dict[Operation, float], high: float
) -> set[Operation]:
    """The operations before position `high` that follow the state
    `value`."""
    found: set[Operation] = set()
    pending = [value]
    while pending:
        for use in pending.pop().uses:
            if not isinstance(use, OpOperand):
                continue
            owner = use.owner
            if owner in found or positions.get(owner, high) >= high:
                continue
            found.add(owner)
            pending.extend(v for v in owner.results if isinstance(v.type, StateType))
    return found


def _position(block: Block, positions: dict[Operation, float], value: Value) -> float:
    """Where `value` is defined in `block`, -1 before its first operation."""
    owner = value.owner
    if isinstance(owner, Operation) and owner.block is block:
        return positions[owner]
    return -1


def _used_between(
    value: Value,
    block: Block,
    positions: dict[Operation, float],
    start: float,
    end: float,
) -> bool:
    return any(
        isinstance(use, OpOperand)
        and use.owner.block is block
        and start < positions[use.owner] < end
        for use in value.uses
    )


def _placement(
    block: Block,
    positions: dict[Operation, float],
    between: list[Operation],
    first: _Access,
    second: _Access,
) -> _Access | None:
    """The access whose place the pair takes, if either will do."""
    start, end = positions[first.op], positions[second.op]
    reads = writes = 0
    for op in between:
        reads |= _reads(op)
        writes |= _writes(op)
    # The second moves up to the first.
    if second.load:
        ok = not (_units(second.data) & (reads | writes))
    else:
        ok = _position(block, positions, second.data) < start
    if ok:
        return first
    # The first moves down to the second.
    if first.load:
        ok = not _used_between(first.data, block, positions, start, end) and not (
            _units(first.data) & (reads | writes)
        )
    else:
        ok = not (_units(first.data) & writes)
    return second if ok else None


def _insert(
    block: Block, positions: dict[Operation, float], op: Operation, before: Operation
) -> None:
    """Put `op` right before `before`, with a position between its
    neighbours', so that the positions of the block stay ordered.

    Halving cannot run out of a float's bits: `before` is always one of
    the two accesses of the pair being formed, which keeps its integer
    position and is removed with the pair. So every position lies less
    than one below an integer, and at most the three operations a pair
    inserts split the step below any one access."""
    operations = block.operations
    index = operations.index(before)
    above = positions[operations[index - 1]] if index else positions[before] - 1
    positions[op] = (above + positions[before]) / 2
    operations.insert(index, op)


def _join(
    block: Block,
    positions: dict[Operation, float],
    states: tuple[Value, ...],
    before: Operation,
) -> Value:
    """One state after all of `states`, placed right before `before`."""
    unique = tuple(dict.fromkeys(states))
    if len(unique) == 1:
        return unique[0]
    join = Operation(STATE_JOIN, block, MIOperationProperties())
    for state in unique:
        add_mi_operand(join, type_state, state)
    _insert(block, positions, join, before)
    return join.add_result(type_state)


def _pair(
    block: Block,
    positions: dict[Operation, float],
    first: _Access,
    second: _Access,
    at: _Access,
) -> Operation:
    low, high = (first, second) if first.offset < second.offset else (second, first)
    name = first.pair
    pair = Operation(
        name,
        block,
        name.properties_type(offset=low.offset, align=_memory(low.op).align),
    )
    if not first.load:
        for access in (low, high):
            register = assigned_register(access.data)
            assert register is not None
            # The two S operands may have different views. A float
            # lives in S and a short vector reads the low S of D.
            read = operand_constraints(access.op)[0]
            assert isinstance(read, (RegisterClassOperand, FixedRegisterOperand))
            add_mi_operand(
                pair,
                FixedRegisterOperand(register, read.subregister_index),
                access.data,
            )
    base = assigned_register(first.base)
    assert base is not None
    add_mi_operand(pair, FixedRegisterOperand(base), first.base)
    if at is first:
        # What lay between in the state chain now follows the pair; the
        # second's readers follow both. A state from before the first on
        # another chain, which the second followed, the pair follows too.
        state_in = first.state_in
        if (
            second.state_in
            not in (
                first.state_in,
                first.state_out,
            )
            and _position(block, positions, second.state_in) < positions[first.op]
        ):
            state_in = _join(
                block, positions, (first.state_in, second.state_in), first.op
            )
    else:
        # What read the first's state up to the second, the second too,
        # no longer follows it; what reads it later follows the pair.
        start, end = positions[first.op], positions[second.op]
        for use in list(first.state_out.uses):
            if (
                isinstance(use, OpOperand)
                and use.owner.block is block
                and start < positions.get(use.owner, -1) <= end
            ):
                use.set(first.state_in)
        state_in = _join(
            block, positions, (first.state_in, _state_operand(second.op)), second.op
        )
    add_mi_operand(pair, type_state, state_in)
    if first.load:
        for access in (low, high):
            register = assigned_register(access.data)
            assert register is not None
            result = access.data.type
            assert isinstance(result, (RegisterClassResult, FixedRegisterResult))
            replace_uses_with(
                access.data,
                pair.add_result(
                    FixedRegisterResult(register, result.subregister_index)
                ),
            )
    state = pair.add_result(type_state)
    _insert(block, positions, pair, at.op)
    replace_uses_with(first.state_out, state)
    after = state
    if at is first and second.state_in not in (first.state_in, first.state_out):
        after = _join(block, positions, (state, second.state_in), second.op)
    replace_uses_with(second.state_out, after)
    for access in (first, second):
        invalidate_operation(access.op)
    return pair


def _in_reach(first: _Access, second: _Access) -> bool:
    if first.pair is not second.pair:
        return False
    if first.base is not second.base:
        return False
    if abs(first.offset - second.offset) != first.size:
        return False
    low = min(first.offset, second.offset)
    return low % first.size == 0 and -64 * first.size <= low < 64 * first.size


def _run_partner(
    operations: list[Operation], k: int, first: _Access, saves: set[tuple[int, int]]
) -> int:
    """The offset of the partner that keeps pairs aligned to the start of
    the run of neighbouring offsets `first` stands in, among the unpaired
    accesses of its kind within the search distance: in a run 0, 8, 16, 24
    the access at 8 pairs with 0, not with 16, so that 16 and 24 still form
    a pair whatever order the four come in."""
    offsets = set()
    for op in operations[max(0, k - SEARCH_LIMIT) : k + 1 + SEARCH_LIMIT]:
        other = _access(op, saves)
        if (
            other is not None
            and other.pair is first.pair
            and other.base is first.base
            and other.load == first.load
        ):
            offsets.add(other.offset)
    start = first.offset
    while start - first.size in offsets:
        start -= first.size
    if (first.offset - start) // first.size % 2:
        return first.offset - first.size
    return first.offset + first.size


def _not_at(op: Operation, saves: set[tuple[int, int]], offset: int) -> bool:
    access = _access(op, saves)
    return access is None or access.offset != offset


def _candidates(
    operations: list[Operation], k: int, first: _Access, saves: set[tuple[int, int]]
) -> list[int]:
    """Positions to try as partners of `first`: those at the offset that
    keeps its run aligned (`_run_partner()`) first, then the others, each
    group in instruction order."""
    preferred = _run_partner(operations, k, first, saves)
    order = list(range(k + 1, min(k + 1 + SEARCH_LIMIT, len(operations))))
    order.sort(key=lambda n: _not_at(operations[n], saves, preferred))
    return order


def _pair_block(block: Block, saves: set[tuple[int, int]], pool: frozenset[str]) -> int:
    formed = 0
    k = 0
    # Pairs keep these ordered as they replace accesses (_insert()).
    positions: dict[Operation, float] = {op: n for n, op in enumerate(block.operations)}
    while k < len(block.operations):
        operations = block.operations
        first = _access(operations[k], saves)
        if first is None:
            k += 1
            continue
        paired = False
        for n in _candidates(operations, k, first, saves):
            second = _access(operations[n], saves)
            if second is None or not _in_reach(first, second):
                continue
            if first.load and assigned_register(first.data) is assigned_register(
                second.data
            ):
                continue
            between = operations[k + 1 : n]
            if not _memory_allows(between, first, second, positions, pool):
                continue
            at = _placement(block, positions, between, first, second)
            if at is None:
                continue
            _pair(block, positions, first, second, at)
            formed += 1
            paired = True
            break
        # After a pair, look again at what now stands at `k`.
        k += 0 if paired else 1
    return formed


def _save_slots(function: MIFunction) -> set[tuple[int, int]]:
    """The SP-relative bytes of the save area, which only saves and
    restores access."""
    return {
        (slot.offset, slot.offset + 8)
        for slot in function.stack_objects
        if slot.pushed is not None and slot.offset is not None
    }


def neighbour_key(op: Operation) -> tuple[Hashable, int, int] | None:
    """For a load or store that may pair once next to another: its base
    value, pair opcode and, for a load, its state as group, its offset and
    width (`NeighbourKey`). Stores follow each other in state, so theirs
    differs; the first moves down to the second past what computes the
    second's data, which then needs a register of its own."""
    if op.name not in UNORDERED_LOADS and op.name not in UNORDERED_STORES:
        return None
    access = _access(op, set())
    if access is None:
        return None
    size, offset = access.size, access.offset
    # Either partner of a pair whose lower offset the pair reaches.
    if offset % size or not -64 * size <= offset <= 64 * size:
        return None
    if not access.load:
        return (access.base, access.pair), offset, size
    return (access.base, access.state_in, access.pair), offset, size


def _update(op: Operation) -> int | None:
    """Plain 64-bit base update, with no flag result or relocation."""
    if op.name is i.I_ADDXri:
        add = op.props(i.ADDXriProperties)
        if isinstance(add.imm, int):
            return add.imm << add.shift
    elif op.name is i.I_SUBXri:
        sub = op.props(i.SUBXriProperties)
        return -(sub.imm << sub.shift)
    return None


def _update_access(update: Operation) -> Block | None:
    """The only other reader of a pointer updated on its own back edge."""
    amount = _update(update)
    if not amount or not -256 <= amount <= 255:
        return None
    operand = update.operands[0]
    base = operand.value
    uses = update.results[0].uses
    if len(base.uses) != 2 or len(uses) != 1:
        return None
    (use,) = uses
    if (
        not isinstance(use, BlockEdgeOperand)
        or use.owner.dest.arguments[use.number] is not base
    ):
        return None
    first, second = base.uses
    other = first if second is operand else second
    if not isinstance(other, OpOperand):
        return None
    access = other.owner
    if (
        access.name not in WRITEBACK_FORMS
        or _base(access) is not base
        or _plain_offset(access) != 0
        or _memory(access).volatile
    ):
        return None
    return access.block


@managed_pass
def place_aarch64_updates(
    function: MIFunction, *, am: AnalysisManager[MIFunction] | None = None
) -> None:
    """Keep an in-place update with its access for later post-indexing."""
    # An update must not cross a possible second return.
    if dispatch_block(function) is not None:
        return
    am = am or AnalysisManager(function)
    analyses.preserve_flow(am)
    loops = am.get_analysis(analyses.loops)
    tree = am.get_analysis(analyses.dominators)
    moves = []
    for block in function.blocks:
        loop = loops.node2loop.get(block)
        if loop is None or loop is loops.root:
            continue
        for op in block:
            target = _update_access(op)
            if (
                target is not None
                and target is not block
                and loops.node2loop.get(target) is loop
                and tree.dominates(target, block)
            ):
                moves.append((op, target))
    for op, target in moves:
        move_operation(op, target)


def _fold_update(
    access: Operation, update: Operation, name: MIOperationName, amount: int
) -> None:
    """Keep all SSA values, including the base result, and the memory state.
    Detach the consumed ADD or SUB for a single compaction of the block."""
    rn = name.OP_Rn
    assert isinstance(rn, ReadRegister)
    index = rn.operand_index
    base = update.operands[0]
    register = assigned_register(base.value)
    assert register is not None
    if access.operands[index].value is not base.value:
        access.operands[index].set(base.value)
    base.clear()
    update.block = INVALID_BLOCK

    old = _memory(access)
    props = name.properties_type(offset=amount, align=old.align)
    props.operand_constraints = old.operand_constraints
    props.operand_constraints[index] = FixedRegisterOperand(register)
    access.properties = props
    access.name = name
    result = update.results.pop()
    result.owner = access
    result.type = FixedRegisterResult(register, early_clobber=True, tied_to=index)
    access.results.insert(0, result)
    for number, value in enumerate(access.results):
        value.number = number


def _writeback(
    block: Block, pos: int, pre: MIOperationName, post: MIOperationName
) -> bool:
    ops = block.operations
    access = ops[pos]
    offset = _plain_offset(access)
    if offset is None or _memory(access).volatile:
        return False
    base = _base(access)
    register = assigned_register(base)
    if register is None or register in (r.R_SP, r.R_FP, r.R_LR):
        return False
    # Writeback overlapping the data is unpredictable, including W in X.
    units = register.register_units
    if _writes(access) & units or any(
        _units(o.value) & units for o in access.operands[:-2]
    ):
        return False

    # In either direction the first touch of the base must be the update.
    # An earlier update can only feed an access at offset zero.
    for step in (1, -1):
        if step < 0 and offset:
            break
        for distance in range(1, SEARCH_LIMIT + 1):
            k = pos + step * distance
            if not 0 <= k < len(ops):
                break
            op = ops[k]
            if op.block is INVALID_BLOCK or not ((_reads(op) | _writes(op)) & units):
                continue
            amount = _update(op)
            displacement = pre.OP_offset
            assert isinstance(displacement, ImmediateOperand)
            if not amount or not displacement.accepts(amount):
                break
            if assigned_register(op.results[0]) is not register:
                break
            if step > 0:
                if op.operands[0].value is not base or offset not in (0, amount):
                    break
            elif (
                op.results[0] is not base
                or assigned_register(op.operands[0].value) is not register
            ):
                break
            name = post if step > 0 and not offset else pre
            _fold_update(access, op, name, amount)
            return True
    return False


def _writebacks(block: Block) -> None:
    changed = False
    for pos, op in enumerate(block.operations):
        forms = WRITEBACK_FORMS.get(op.name)
        if forms is not None and _writeback(block, pos, *forms):
            changed = True
    if changed:
        block.operations[:] = [op for op in block if op.block is block]


# Caller-saved Q registers: a constant held only from its load to its store
# needs no save.
_SCRATCH_Q = tuple(getattr(r, f"R_Q{n}") for n in (*range(8), *range(16, 32)))
# Groups of far pairs one block may rebase (_rebase_far_pairs()).
_REBASE_ROUNDS = 8
# Caller-saved X registers outside the argument and intra-call ones.
_SCRATCH_X = tuple(getattr(r, f"R_X{n}") for n in range(9, 16))
_MOVES = frozenset((i.I_MOVZWi, i.I_MOVZXi, i.I_MOVNWi, i.I_MOVNXi))
_LOGICAL = frozenset((i.I_ORRWri, i.I_ORRXri))


def _pool_load(op: Operation, pool: frozenset[str]) -> bool:
    """A load from the function's constant pool, which no store changes:
    the private entry stays read-only and the load keeps no order."""
    if op.name not in (i.I_LDRQui, i.I_LDRDui, i.I_LDRSui):
        return False
    ref = cast(Displacement, op.properties).offset
    return (
        isinstance(ref, PageReference)
        and ref.private
        and ref.symbol in pool
        and not _memory(op).volatile
        and is_arbitrary(_state_operand(op))
    )


def _constant_load(value: Value, pool: frozenset[str]) -> Operation | None:
    """The load of a Q constant from the pool, read only by one store."""
    op = value.owner
    if not isinstance(op, Operation) or op.name is not i.I_LDRQui:
        return None
    if len(value.uses) != 1 or not _pool_load(op, pool):
        return None
    return op


def _built_constant(value: Value) -> Operation | None:
    """The one instruction that builds the integer constant `value`, read
    only by one store: MOVZ, MOVN or ORR of the zero register."""
    op = value.owner
    if not isinstance(op, Operation) or len(value.uses) != 1:
        return None
    if op.name in _MOVES:
        return op
    if op.name in _LOGICAL and all(
        assigned_register(o.value) in (r.R_XZR, r.R_WZR) for o in op.operands
    ):
        return op
    return None


def _stored_data(use: OpOperand) -> bool:
    """Whether `use` is the data a plain store writes, which any register can
    hold: a fixed constraint there, as on a spill or a stack argument, only
    names where the value is."""
    return use.number == 0 and use.owner.name in UNORDERED_STORES


def _held_fixed(value: Value) -> bool:
    """Whether a reader other than a store's data takes `value` in a fixed
    register, as a call argument: the value keeps that register."""
    return any(
        isinstance(use, OpOperand)
        and not _stored_data(use)
        and isinstance(operand_constraints(use.owner)[use.number], FixedRegisterOperand)
        for use in value.uses
    )


def _reassign(value: Value, register: Register) -> None:
    """Give `value` `register`, and the stores that take their data fixed in
    its old one the new one."""
    old = value.type
    assert isinstance(old, RegisterClassResult)
    new = RegisterClassResult(old.register_class, old.tied_to, old.early_clobber)
    new.subregister_index = old.subregister_index
    new._register = register
    value.type = new
    for use in value.uses:
        if not isinstance(use, OpOperand):
            continue
        read = operand_constraints(use.owner)[use.number]
        if not isinstance(read, FixedRegisterOperand):
            continue
        assert _stored_data(use)
        before = _memory(use.owner)
        props = replace(before)
        props.operand_constraints = list(before.operand_constraints)
        props.operand_constraints[use.number] = FixedRegisterOperand(
            register, read.subregister_index
        )
        use.owner.properties = props


def _spread_constant_stores(
    block: Block,
    saves: set[tuple[int, int]],
    liveness: RegisterLivenessQuery,
    pool: frozenset[str],
) -> None:
    """Two stores off one base at neighbouring offsets cannot pair when the
    second's constant is built between them in the first's register: a
    loaded Q constant, or an integer one that the allocator rebuilt in the
    register the first store freed. Give the second constant a caller-saved
    register that nothing reads or writes from its definition to its store
    and that is dead after the store, so that pairing finds two."""
    operations = block.operations
    positions = {op: n for n, op in enumerate(operations)}
    # Scratch units live after each operation, from the block's end back.
    live_after: list[int] = [0] * len(operations)
    live = liveness.live_out(block)
    for n in range(len(operations) - 1, -1, -1):
        live_after[n] = live
        live = step_backward(operations[n], live)
    busy_until = -1
    for k, op in enumerate(operations):
        first = _access(op, saves)
        if first is None or first.load:
            continue
        if first.size == 16:
            if _constant_load(first.data, pool) is None:
                continue
            scratch = _SCRATCH_Q
        elif first.pair in (i.I_STPWi, i.I_STPXi):
            scratch = _SCRATCH_X
        else:
            continue
        register = assigned_register(first.data)
        for n in range(k + 1, min(k + 1 + SEARCH_LIMIT, len(operations))):
            second = _access(operations[n], saves)
            if second is None or not _in_reach(first, second):
                continue
            if scratch is _SCRATCH_Q:
                build = _constant_load(second.data, pool)
            else:
                build = _built_constant(second.data)
            if (
                build is None
                or assigned_register(second.data) is not register
                or _held_fixed(second.data)
            ):
                break
            start = positions[build]
            if not k < start < n or start <= busy_until:
                break
            span = operations[start + 1 : n + 1]
            # Untouched between the definition and the store and dead after
            # the store, the register is free over the whole span.
            units = live_after[n]
            for other in span:
                units |= _reads(other) | _writes(other)
            for candidate in scratch:
                if not candidate.register_units & units:
                    _reassign(second.data, candidate)
                    busy_until = n
                    break
            break


def _far_reach(first: _Access, second: _Access) -> int | None:
    """For neighbours that `_in_reach()` refuses only for the pair's
    offset range: the low offset, positive, that an access off a new base
    reaches; None otherwise."""
    if first.pair is not second.pair or first.base is not second.base:
        return None
    if abs(first.offset - second.offset) != first.size:
        return None
    low = min(first.offset, second.offset)
    if low % first.size or low < 64 * first.size or low >= 1 << 24:
        return None
    return low


def _far_candidates(
    block: Block, saves: set[tuple[int, int]], pool: frozenset[str]
) -> list[tuple[int, _Access, _Access]]:
    """Neighbour pairs out of the pair's offset range that would pair
    otherwise, by the checks of `_pair_block()`, each access in one."""
    operations = block.operations
    positions: dict[Operation, float] = {op: n for n, op in enumerate(operations)}
    found: list[tuple[int, _Access, _Access]] = []
    used: set[Operation] = set()
    for k, op in enumerate(operations):
        first = _access(op, saves)
        if first is None or op in used:
            continue
        for n in range(k + 1, min(k + 1 + SEARCH_LIMIT, len(operations))):
            second = _access(operations[n], saves)
            if second is None or operations[n] in used:
                continue
            low = _far_reach(first, second)
            if low is None:
                continue
            if first.load and assigned_register(first.data) is assigned_register(
                second.data
            ):
                continue
            between = operations[k + 1 : n]
            if not _memory_allows(between, first, second, positions, pool):
                continue
            if _placement(block, positions, between, first, second) is None:
                continue
            found.append((low, first, second))
            used.update((op, operations[n]))
            break
    return found


def _new_base(low: int) -> int | None:
    """The offset of a new base for pairs from `low` up: an ADD immediate,
    a multiple of sixteen so that every pair size divides it."""
    base = low & ~15
    if base < 4096:
        return base
    high = low & ~4095
    return high if high < 1 << 24 else None


def _rebase_far_pairs(
    block: Block,
    saves: set[tuple[int, int]],
    liveness: RegisterLivenessQuery,
    pool: frozenset[str],
) -> bool:
    """Give neighbours that only their offset keeps from pairing a base
    nearer to them: ADD of a free caller-saved register to the old base,
    where at least two pairs then form, each saving an instruction where
    the ADD costs one. The register must be free from the ADD to the last
    access and dead after it, as for `_spread_constant_stores()`."""
    candidates = _far_candidates(block, saves, pool)
    if len(candidates) < 2:
        return False
    operations = block.operations
    positions = {op: n for n, op in enumerate(operations)}
    live_after: list[int] = [0] * len(operations)
    live = liveness.live_out(block)
    for n in range(len(operations) - 1, -1, -1):
        live_after[n] = live
        live = step_backward(operations[n], live)
    live_in = live
    groups: dict[Value, list[tuple[int, _Access, _Access]]] = {}
    for candidate in candidates:
        groups.setdefault(candidate[1].base, []).append(candidate)
    changed = False
    for base, group in groups.items():
        group.sort(key=lambda candidate: candidate[0])
        while len(group) >= 2:
            start = _new_base(group[0][0])
            if start is None:
                group.pop(0)
                continue
            window = [c for c in group if 0 <= c[0] - start < 64 * c[1].size]
            # The lowest leaves the group whether a window holds it or not.
            taken = {c[1].op for c in window} | {group[0][1].op}
            group = [c for c in group if c[1].op not in taken]
            if len(window) < 2:
                continue
            ops = [access.op for c in window for access in c[1:]]
            first_at = min(positions[op] for op in ops)
            last_at = max(positions[op] for op in ops)
            units = live_after[last_at] | (
                live_after[first_at - 1] if first_at else live_in
            )
            for op in operations[first_at : last_at + 1]:
                units |= _reads(op) | _writes(op)
            register = next(
                (x for x in _SCRATCH_X if not x.register_units & units), None
            )
            if register is None:
                continue
            base_register = assigned_register(base)
            assert base_register is not None
            add = Operation(
                i.I_ADDXri,
                block,
                i.ADDXriProperties(
                    imm=start >> 12 if start >= 4096 else start,
                    shift=12 if start >= 4096 else 0,
                ),
            )
            add_mi_operand(add, FixedRegisterOperand(base_register), base)
            new_base = add.add_result(FixedRegisterResult(register))
            operations.insert(operations.index(operations[first_at]), add)
            for op in ops:
                _move_base(op, new_base, register, start)
            positions = {op: n for n, op in enumerate(operations)}
            # The block changed: stop here; what else could gain waits.
            return True
    return changed


def _move_base(op: Operation, base: Value, register: Register, delta: int) -> None:
    """Let the access `op` read `base`, `delta` bytes above its old one."""
    rn = op.name.OP_Rn  # ty: ignore[unresolved-attribute]
    index = rn.operand_index
    op.operands[index].set(base)
    old = _memory(op)
    offset = _plain_offset(op)
    assert offset is not None
    props = replace(old, offset=offset - delta)
    props.operand_constraints = list(old.operand_constraints)
    props.operand_constraints[index] = FixedRegisterOperand(register)
    op.properties = props


def pair_aarch64_accesses(function: MIFunction) -> None:
    saves = _save_slots(function)
    pool = frozenset(
        entry.name
        for entry in function.constant_pool
        if isinstance(entry, GlobalVariable)
    )
    liveness = RegisterLivenessQuery(function, frozenset((*_SCRATCH_Q, *_SCRATCH_X)))
    frame_pointer = _frame_pointer(function)
    for block in function.blocks:
        _spread_constant_stores(block, saves, liveness, pool)
        _pair_block(block, saves, pool)
        if frame_pointer is not None:
            moved = _rebase_to_fp(block, saves, pool, *frame_pointer)
            if moved:
                _pair_block(block, saves, pool)
                _restore_unpaired(block, moved, frame_pointer[1])
        # Each round rebases one group of far pairs, then pairs again.
        for _ in range(_REBASE_ROUNDS):
            if not _rebase_far_pairs(block, saves, liveness, pool):
                break
            _pair_block(block, saves, pool)
        _writebacks(block)


def _frame_pointer(function: MIFunction) -> tuple[Value, int] | None:
    """FP as the prologue defines it in the entry block, and its distance
    above the body's SP, where that distance is constant: a frame record
    set up in the entry, no dynamic allocation, nothing aligned over 16."""
    if function.has_property(DYNAMIC_STACK):
        return None
    if any(slot.alignment > 16 for slot in function.stack_objects):
        return None
    record = next(
        (
            s
            for s in function.stack_objects
            if s.pushed is r.R_FP and s.offset is not None
        ),
        None,
    )
    if record is None or record.offset is None:
        return None
    distance = record.offset
    for op in function.entry().operations:
        if op.name is i.I_ADDXri and assigned_register(op.results[0]) is r.R_FP:
            return op.results[0], distance
    return None


def _rebase_to_fp(
    block: Block,
    saves: set[tuple[int, int]],
    pool: frozenset[str],
    fp: Value,
    distance: int,
) -> list[tuple[Operation, Value]]:
    """Move far neighbours off SP that FP reaches as a pair onto FP, as
    llc addresses the top of a frame: no instruction added. The moved
    accesses with their old bases."""
    operations = block.operations
    owner = fp.owner
    assert isinstance(owner, Operation)
    start = operations.index(owner) + 1 if owner.block is block else 0
    moved: list[tuple[Operation, Value]] = []
    for low, first, second in _far_candidates(block, saves, pool):
        if assigned_register(first.base) is not r.R_SP:
            continue
        size = first.size
        if not -64 * size <= low - distance < 64 * size or (low - distance) % size:
            continue
        if min(operations.index(first.op), operations.index(second.op)) < start:
            continue
        for access in (first, second):
            moved.append((access.op, access.base))
            _move_base(access.op, fp, r.R_FP, distance)
    return moved


def _restore_unpaired(
    block: Block, moved: list[tuple[Operation, Value]], distance: int
) -> None:
    """A moved access that did not pair goes back onto its old base, where
    its form reaches it."""
    for op, base in moved:
        if op.block is block:
            _move_base(op, base, r.R_SP, -distance)
