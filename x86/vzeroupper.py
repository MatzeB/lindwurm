"""Insert `vzeroupper` where legacy SSE code would otherwise run with the
upper half of a YMM register dirty: in front of the calls, returns and
tail calls that some path reaches dirty, as LLVM's VZeroUpperInserter
does, or, for those in a loop that writes no YMM register, on the edges
into that loop. At acyclic clean/dirty joins it can instead clean only
the uniformly dirty incoming paths, subject to liveness and frequency.

`x86_insert_vzeroupper()` runs after register allocation and frame
lowering, before block layout. See doc/x86_vectors.md, "vzeroupper".
"""

from __future__ import annotations

from collections.abc import Iterable
from typing import cast

from analysis.block_frequency import (
    BlockFrequencyInfo,
    compute_block_frequencies,
)
from graph.demand_placement import DemandPlacementIndex, PlacementBudget
from graph.loops import Loop, LoopInfo, compute_loopinfo
from ir.ir import (
    INVALID_BLOCK,
    Block,
    Operation,
    Value,
    predecessor_blocks,
    successor_blocks,
)
from mir.branch_probability import mir_branch_probabilities
from mir.mifunction import (
    REGISTERS_ASSIGNED,
    SCHEDULED,
    MIFunction,
)
from mir.mioperation import (
    IS_CALL,
    ClobberProperties,
    ControlFlowShape,
    FixedRegisterResult,
    MIOperationName,
    MIOperationProperties,
    RegisterClassResult,
    is_mi_operation,
)
from regalloc.liveness import LivenessInfo, compute_liveness

from .gen.instructions import (
    I_AVX512_512_SET0,
    I_AVX_SET0,
    I_VZEROALL,
    I_VZEROUPPER,
    I_VZEROUPPER_INTRINSIC,
)
from .gen.registers import CLS_VR256, CLS_VR256X, CLS_VR512, CLS_VR512_0_15
from .mutate import insert_before


def x86_insert_vzeroupper(function: MIFunction) -> None:
    """Put a `VZEROUPPER` in front of each operation
    `_vzeroupper_points()` names. It goes without the YMM results its
    instruction description lists: it keeps the low halves, and nothing in
    a YMM register class is live where it goes, so it changes no value the
    MIR describes."""
    assert function.has_property(REGISTERS_ASSIGNED)
    assert function.has_property(SCHEDULED)
    for point in _vzeroupper_points(function):
        insert_before(
            point,
            Operation(
                name=I_VZEROUPPER,
                block=INVALID_BLOCK,
                properties=MIOperationProperties(),
            ),
        )


# The classes of values that may have nonzero bits above the low 128: YMM
# registers, the 32 of EVEX instructions among them, and ZMM registers.
_WIDE_CLASSES = (CLS_VR256, CLS_VR256X, CLS_VR512, CLS_VR512_0_15)


def _is_ymm(value: Value) -> bool:
    """Whether `value` may have a nonzero upper half: not a VEX instruction's
    XMM result serving as a 256-bit value (`sub_xmm`), which zeroes it. An
    EVEX instruction's result has the class of all 32 YMM registers; a ZMM
    value dirties the upper halves of the YMM register inside too."""
    constraint = value.type
    return (
        isinstance(constraint, RegisterClassResult)
        and any(constraint.register_class is cls for cls in _WIDE_CLASSES)
        and constraint.subregister_index is None
    ) or (
        isinstance(constraint, FixedRegisterResult)
        and (constraint.register in CLS_VR256X or constraint.register in CLS_VR512)
    )


def _cleans_ymm(operation: Operation) -> bool:
    """Whether `operation` is a `vzeroupper` or `vzeroall`, inserted here or
    the program's own (x86/isel/_isel_cache_state.py), whose YMM results
    are zero in their upper halves."""
    name = operation.name
    return name is I_VZEROUPPER or name is I_VZEROUPPER_INTRINSIC or name is I_VZEROALL


def _dirties_ymm(operation: Operation) -> bool:
    """Whether `operation` writes the upper half of a YMM register with
    anything but zero (the AVX_SET0 and AVX512_512_SET0 idioms zero the whole
    register)."""
    if operation.name is I_AVX_SET0 or operation.name is I_AVX512_512_SET0:
        return False
    return any(_is_ymm(result) for result in operation.results)


def _clears_ymm(operation: Operation) -> bool:
    """Calls, returns and tail calls, which want the upper halves clean. A
    call whose clobbers keep the YMM registers, such as that of a TLS
    descriptor, is none: a YMM value may live across it."""
    name = operation.name
    if not isinstance(name, MIOperationName):
        return False
    if name.control_flow is ControlFlowShape.EXIT:
        return True
    if not name.has_trait(IS_CALL):
        return False
    clobbers = cast(ClobberProperties, operation.properties).clobbers
    return all(clobbers & register.register_units for register in CLS_VR256.members)


def _passes_ymm(operation: Operation) -> bool:
    """Whether a call, return or tail call hands on a YMM value, a vector of
    256 bits the calling convention passes or returns in a YMM register:
    `vzeroupper` would destroy it, and LLVM's VZeroUpperInserter leaves
    such an instruction alone."""
    values = [operand.value for operand in operation.operands]
    if operation.name.control_flow is ControlFlowShape.EXIT:  # ty: ignore[unresolved-attribute]
        values.extend(
            operand.value for edge in operation.block.outs for operand in edge.operands
        )
    return any(_is_ymm(value) for value in values)


def _dirty_points(
    blocks: list[Block], sites: frozenset[Operation]
) -> tuple[Operation, ...]:
    """The calls, returns, tail calls and `sites` that some path reaches
    dirty. As LLVM's VZeroUpperInserter: the function starts clean, an
    instruction that writes a YMM register dirties, and a `vzeroupper` or a
    call, which returns clean, cleans. A function with a YMM argument
    starts dirty. The points come in block and operation order."""
    dirty_out = dict.fromkeys(blocks, False)
    entry = blocks[0].parent.entry() if blocks else None  # ty: ignore[unresolved-attribute]
    dirty_entry = entry is not None and any(_is_ymm(a) for a in entry.arguments)
    points: list[Operation] = []
    changed = True
    while changed:
        # Dirtiness only grows, so this ends; the last pass finds the points.
        changed = False
        points.clear()
        for block in blocks:
            dirty = (block is entry and dirty_entry) or any(
                dirty_out.get(edge.source, False) for edge in block.ins
            )
            for operation in block.operations:
                if not is_mi_operation(operation):
                    continue
                if _cleans_ymm(operation):
                    dirty = False
                elif operation in sites or _clears_ymm(operation):
                    if operation not in sites and _passes_ymm(operation):
                        # Dirty after it where it returns a YMM value.
                        dirty = _dirties_ymm(operation)
                        continue
                    if dirty:
                        points.append(operation)
                    dirty = False
                elif _dirties_ymm(operation):
                    dirty = True
            if dirty and not dirty_out[block]:
                dirty_out[block] = True
                changed = True
    return tuple(points)


def _vzeroupper_points(function: MIFunction) -> tuple[Operation, ...]:
    """The operations `vzeroupper` goes in front of: legacy SSE code that
    runs while an upper half is dirty pays for it, with a state transition
    on older cores and a false dependency on the upper halves on newer ones.

    A call in a loop that writes no YMM register is reached dirty on the
    first iteration only, but a `vzeroupper` in front of it runs on every
    one. Where that loop can be entered with no YMM value live, and its
    entries run less often, `vzeroupper` goes on the edges into it instead
    (`_loop_entry_sites()`). Elsewhere no 256-bit value is live across a
    call or return, so `vzeroupper` there destroys nothing; on loop
    edges, `_site()` checks the liveness. A call or return that passes a
    YMM value gets none (`_passes_ymm()`)."""
    blocks = [block for block in function.blocks if block.operations]
    points = _dirty_points(blocks, frozenset())
    if not points:
        return points
    sites = _loop_entry_sites(function, points)
    points = _dirty_points(blocks, sites) if sites else points
    sites |= _join_entry_sites(function, blocks, points, sites)
    return _dirty_points(blocks, sites) if sites else points


# Reachable paths whose upper halves are clean, dirty, or either.
_CLEAN, _DIRTY = 1, 2


def _dirty_states(blocks: list[Block], sites: frozenset[Operation]) -> dict[Block, int]:
    """May-clean/may-dirty path facts, including planned cleanup sites.

    Unlike the may-dirty query, these distinguish a uniformly dirty incoming
    edge from a mixed one. Unreachable blocks have neither fact. Transfers
    agree with `_dirty_points()`: calls clean unless they pass YMM values.
    """
    outgoing = dict.fromkeys(blocks, 0)
    if not blocks:
        return outgoing
    entry = blocks[0].parent.entry()  # ty: ignore[unresolved-attribute]
    initial = _DIRTY if any(_is_ymm(a) for a in entry.arguments) else _CLEAN
    changed = True
    while changed:
        changed = False
        for block in blocks:
            state = initial if block is entry else 0
            for edge in block.ins:
                state |= outgoing.get(edge.source, 0)
            if not state:
                continue
            for operation in block.operations:
                if not is_mi_operation(operation):
                    continue
                if _cleans_ymm(operation) or operation in sites:
                    state = _CLEAN
                elif _clears_ymm(operation):
                    state = (
                        _DIRTY
                        if _passes_ymm(operation) and _dirties_ymm(operation)
                        else _CLEAN
                    )
                elif _dirties_ymm(operation):
                    state = _DIRTY
            merged = outgoing[block] | state
            if merged != outgoing[block]:
                outgoing[block] = merged
                changed = True
    return outgoing


def _join_entry_sites(
    function: MIFunction,
    blocks: list[Block],
    points: tuple[Operation, ...],
    sites: frozenset[Operation],
) -> frozenset[Operation]:
    """Move cleanup of acyclic clean/dirty joins onto pure dirty edges.

    Only uniformly classified predecessors qualify, and dirty predecessors
    must have this join as their sole successor. No dirtying operation or
    earlier call may intervene in the join before the original point.
    Liveness must allow every site and summed frequency must improve.
    """
    if not any(
        point not in sites and 2 <= len(point.block.ins) <= 8 for point in points
    ):
        return frozenset()
    loops = compute_loopinfo(function.entry(), predecessor_blocks, successor_blocks)
    frequencies = _block_frequencies(loops)
    states = _dirty_states(blocks, sites)
    liveness: LivenessInfo | None = None
    selected: set[Operation] = set()
    for point in points:
        block = point.block
        loop = loops.node2loop.get(block)
        if point in sites or (loop is not None and loop.parent is not None):
            continue
        if not 2 <= len(block.ins) <= 8:
            continue
        # In edge order: the summed frequencies below depend on it.
        predecessors = list(dict.fromkeys(edge.source for edge in block.ins))
        if any(states.get(pred, 0) not in (_CLEAN, _DIRTY) for pred in predecessors):
            continue
        dirty = [pred for pred in predecessors if states[pred] == _DIRTY]
        if not dirty or len(dirty) == len(predecessors):
            continue
        if any(
            len(pred.outs) != 1
            or (
                (loop := loops.node2loop.get(pred)) is not None
                and loop.parent is not None
            )
            for pred in dirty
        ):
            continue
        prefix = block.operations[: block.operations.index(point)]
        if any(
            is_mi_operation(op) and (_dirties_ymm(op) or _clears_ymm(op) or op in sites)
            for op in prefix
        ):
            continue
        old_cost = frequencies.bounded_weight(block)
        new_cost = sum(frequencies.bounded_weight(pred) for pred in dirty)
        if not new_cost < old_cost * (1.0 - 1e-9):
            continue
        if liveness is None:
            liveness = compute_liveness(set(), function)
        placed = [_site(pred, False, liveness) for pred in dirty]
        if all(op is not None for op in placed):
            selected.update(op for op in placed if op is not None)
    return frozenset(selected)


def _loop_blocks(loop: Loop[Block]) -> list[Block]:
    blocks: list[Block] = []
    stack: list[Block | Loop[Block]] = [loop]
    while stack:
        item = stack.pop()
        if isinstance(item, Loop):
            stack.extend(item.members)
        else:
            blocks.append(item)
    return blocks


def _loop_entry_sites(
    function: MIFunction, points: Iterable[Operation]
) -> frozenset[Operation]:
    """Each call reached dirty that is in a loop writing no YMM register is
    a demand of the outermost such loop. Its scope is the loop around it,
    which writes one, or the function. The demand placement helper, queried
    for one iteration of that scope, puts sites on the edges into the loop
    (doc/demand_placement.md). The plan is taken when no YMM value is live
    at any site and the sites run less often than the calls."""
    entry = function.entry()
    loops = compute_loopinfo(entry, predecessor_blocks, successor_blocks)
    dirtying: set[Loop[Block]] = set()
    for block in function.blocks:
        if any(_dirties_ymm(op) for op in block.operations if is_mi_operation(op)):
            loop = loops.node2loop.get(block)
            while loop is not None and loop not in dirtying:
                dirtying.add(loop)
                loop = loop.parent
    groups: dict[tuple[Loop[Block], Loop[Block]], list[Operation]] = {}
    for point in points:
        loop = loops.node2loop.get(point.block)
        if loop is None:
            continue
        inner = None
        while loop.parent is not None and loop not in dirtying:
            inner = loop
            loop = loop.parent
        if inner is not None:
            groups.setdefault((loop, inner), []).append(point)
    if not groups:
        return frozenset()

    frequencies = _block_frequencies(loops)
    liveness: LivenessInfo | None = None
    indices: dict[Loop[Block], DemandPlacementIndex[Block] | None] = {}
    budget = PlacementBudget()
    sites: set[Operation] = set()
    for (scope, _), calls in groups.items():
        if scope not in indices:
            indices[scope] = _scope_index(loops, scope)
        index = indices[scope]
        if index is None:
            continue
        plan = index.plan([call.block for call in calls], budget)
        if plan is None:
            continue
        covered = set(plan.covered)
        # The calls' loop writes no YMM register, and the hull is that loop.
        assert not any(
            _dirties_ymm(op)
            for block in covered
            for op in block.operations
            if is_mi_operation(op)
        )
        old_cost = sum(frequencies.bounded_weight(call.block) for call in calls)
        new_cost = sum(frequencies.bounded_weight(site) for site in plan.sites)
        if not new_cost < old_cost * (1.0 - 1e-9):
            continue
        if liveness is None:
            liveness = compute_liveness(set(), function)
        placed = [_site(site, site in covered, liveness) for site in plan.sites]
        if all(operation is not None for operation in placed):
            sites.update(operation for operation in placed if operation is not None)
    return frozenset(sites)


def _block_frequencies(loops: LoopInfo[Block]) -> BlockFrequencyInfo[Block]:
    return compute_block_frequencies(
        loops,
        mir_branch_probabilities(loops),
    )


def _scope_index(
    loops: LoopInfo[Block], scope: Loop[Block]
) -> DemandPlacementIndex[Block] | None:
    """The placement index of one iteration of `scope`, or None where the
    scope has entries other than its header."""
    if scope.parent is None:
        return DemandPlacementIndex.build(loops, successor_blocks)
    members = set(_loop_blocks(scope))
    header = scope.members[0]
    for block in members:
        if block is not header and any(
            edge.source not in members for edge in block.ins
        ):
            return None
    return DemandPlacementIndex.build(loops, successor_blocks, scope)


def _site(block: Block, inside: bool, liveness: LivenessInfo) -> Operation | None:
    """The operation `vzeroupper` goes in front of for a site: the start of
    a block inside the loop, or the end of one leaving towards it. None
    where a YMM value is live there, which `vzeroupper` would destroy."""
    operations = [op for op in block.operations if is_mi_operation(op)]
    if not operations:
        return None
    if inside:
        live: Iterable[Value] = [*block.arguments, *liveness[block].live_in]
        operation = operations[0]
    else:
        operation = operations[-1]
        live = [
            *liveness[block].live_out,
            *(operand.value for operand in operation.operands),
            *(operand.value for edge in block.outs for operand in edge.operands),
        ]
    if any(_is_ymm(value) for value in live):
        return None
    return operation
