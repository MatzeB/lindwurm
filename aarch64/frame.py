"""Lay out a fixed frame and replace stack pseudos after allocation.

Use the shared save point decision before removing spills. Paths
bypassing the region keep the incoming stack and link registers.
Locals and spill slots take the shared placement of
regalloc/frame_layout.py: by density, in holes, and sharing storage by
lifetime regions and spill contents. Fold the final slot displacement
into each memory operand that can reach it from the frame base.
For a constant SP, as in llc, a frame of 512 bytes or more, or
one without locals, moves SP with its first save and last restore
(pre- and post-indexed), the rest of a large one apart. A smaller frame
without outgoing arguments puts its saves at the bottom, below the
locals, so that these two instructions allocate and free all of it;
Darwin keeps them at the top for compact unwind. Reserve X16 only
when a load or store may need a base beyond its own offset range.

A dynamic stack pins the frame at entry. X29 addresses the fixed area
and anchors the CFA while SP moves. Reserve X16 even for small frames
because the signed offset below X29 reaches only 256 bytes.
"""

from __future__ import annotations

from dataclasses import dataclass

from analysis.block_frequency import BlockFrequencyInfo
from ir.ir import Block, BlockEdgeOperand, Operation, OpOperand, Value
from ir.mutate import invalidate_operation, replace_uses_with
from mir import analyses
from mir.mifunction import (
    DYNAMIC_STACK,
    FRAME_LAYOUTED,
    FRAME_LOWERED,
    MIFunction,
    get_stack_object_name,
)
from mir.mioperation import (
    IS_CALL,
    FixedRegisterOperand,
    FixedRegisterResult,
    ReadRegister,
    RegisterClassResult,
    add_mi_operand,
)
from mir.mistack import FRAME_SETUP, StackObject
from mir.mistate import input_state, join_states, state_result, type_state
from mir.registers import Register, assigned_register
from mir.returns_twice import dispatch_block
from mir.stack_model import StackModel
from passes.analysis import AnalysisManager
from passes.refusal import RefusedInputError
from regalloc.callee_saves import (
    CalleeSave,
    CalleeSaveHooks,
    SpillSlot,
    callee_saves,
    drop_unwritten,
    remove_spills,
    remove_unused,
    saved_value,
)
from regalloc.frame_layout import (
    Reference,
    References,
    density_order,
    place_units,
    stack_colors,
)
from regalloc.frame_placement import RegisterValues, choose_save_point, dominated
from regalloc.liveness import compute_liveness
from regalloc.stack_coloring import StackColor
from regalloc.stack_ssa import (
    StackAccess,
    reconstruct_stack_contents,
    remove_stack_contents,
)

from .calls import SAVED_D, TAIL_JUMPS
from .gen import instructions as i
from .gen import registers as r
from .inline_asm import INLINEASM_BR, AsmProperties
from .instruction_lists import (
    FP_LOADS,
    FP_STORES,
    INLINE_ASM,
    LOADS,
    OFFSET_FORMS,
    PAIRED,
    STACK_ACCESSES,
    STACK_LOADS,
    STACK_STORES,
    STORES,
)
from .operands import ImmediateOperand, MemoryProperties
from .policy import AArch64Policy
from .stack import (
    LIFETIME_END,
    LIFETIME_MARKERS,
    LIFETIME_START,
    READ_FP,
    STACK_ADDRESS,
    STACK_LOAD,
    STACK_LOAD_D,
    STACK_LOAD_Q,
    STACK_LOAD_S,
    STACK_STORE,
    STACK_STORE_D,
    STACK_STORE_Q,
    STACK_STORE_S,
    StackProperties,
)

_ORDER = (
    r.R_X19,
    r.R_X20,
    r.R_X21,
    r.R_X22,
    r.R_X23,
    r.R_X24,
    r.R_X25,
    r.R_X26,
    r.R_X27,
    r.R_X28,
)


_PRESERVED = (*_ORDER, *SAVED_D)


def _copy_source(op: Operation) -> Value | None:
    if op.name is i.I_FMOVDr:
        return op.operands[0].value
    if (
        op.name is i.I_ORRXrs
        and assigned_register(op.operands[0].value) is r.R_XZR
        and not op.props(i.ORRXrsProperties).shift
    ):
        return op.operands[1].value
    return None


def _whole(value: Value) -> bool:
    typ = value.type
    return (
        isinstance(typ, (FixedRegisterResult, RegisterClassResult))
        and typ.subregister_index is None
    )


_HOOKS = CalleeSaveHooks(
    order=(*_PRESERVED, r.R_LR),
    whole_register=_whole,
    copy_source=_copy_source,
    stored_value=lambda op: op.operands[0].value,
    reloaded_value=lambda op: op.results[0],
)


# The largest frame the first save can allocate and the last restore
# free, by the size of that group: LDRXpost reaches 255 bytes, LDPXpost
# 504, both rounded down to the stack alignment.
_WRITEBACK_LIMIT = {1: 240, 2: 496}


def _align(n: int, alignment: int = 16) -> int:
    return (n + alignment - 1) & -alignment


@dataclass(slots=True)
class Frame:
    incoming: set[Value]
    groups: list[tuple[Register, ...]]
    slots: dict[Register, StackObject]
    local: int
    size: int
    # The saves lie at the bottom of the frame and allocate all of it.
    bottom: bool
    fp: bool
    save: Block
    region: set[Block]
    sources: dict[Register, Value]


def _placement(
    function: MIFunction,
    policy: AArch64Policy,
    saves: list[CalleeSave],
    slots: dict[Register, StackObject],
    sources: dict[Register, Value],
    am: AnalysisManager[MIFunction],
) -> Block | None:
    """Ignore only the dedicated LR transfers inserted by selection.

    Their slot is known to contain only the incoming LR. Every call,
    even a speculatable one, needs the real save. Count writes including
    W definitions and registers saved only for unwind on noreturn paths.
    """
    # A second return must find the same frame as the first.
    if (
        function.has_property(DYNAMIC_STACK)
        or any(slot.protector for slot in function.stack_objects)
        or dispatch_block(function) is not None
        # An epilogue before the terminator would precede the asm itself.
        or any(b.outs and b.terminator().name is INLINEASM_BR for b in function.blocks)
        or (policy.darwin and policy.async_unwind)
    ):
        return None
    link = slots.get(r.R_LR)
    # Include allocator spills even when replaced by a pair. A register
    # argument is a join, so count the writes on its incoming paths.
    saved_units = sum(reg.register_units for reg in slots)
    users = []
    for block in function.blocks[:-1]:
        needed = False
        for op in block:
            if op.name is STACK_ADDRESS:
                # A derived pointer may outlive the dominated region.
                return None
            if op.name in STACK_ACCESSES:
                if op.props(StackProperties).slot is link:
                    continue
            elif (
                not op.has_trait(IS_CALL)
                and op.name not in INLINE_ASM
                and not any(
                    (dest := assigned_register(v)) is not None
                    and dest.register_units & saved_units
                    for v in op.results
                )
            ):
                continue
            needed = True
        if needed:
            users.append(block)
    ordinary = [save for save in saves if save.register is not r.R_LR]
    save = choose_save_point(function, users, ordinary, analysis=am)
    if save is not None and ordinary:
        live = compute_liveness(set(), function)[save]
        top = [*save.arguments, *live.live_in]
        for push in ordinary:
            value = saved_value(push, top)
            assert value is not None
            sources[push.register] = value
    return save


def _spill_accesses(function: MIFunction, saved: set[StackObject]) -> list[StackAccess]:
    """The spills and reloads of the allocator's slots in schedule order,
    for contents SSA (regalloc/stack_ssa.py): whole slots, read or written
    by nothing else."""
    accesses = []
    for block in function.blocks:
        for op in block.operations:
            if op.name not in STACK_ACCESSES:
                continue
            slot = op.props(StackProperties).slot
            if (
                slot in saved
                or slot.model is not StackModel.DIRECT_ACCESSES
                or not slot.does_not_escape
                or slot.incoming_offset is not None
                or slot.outgoing_offset is not None
            ):
                continue
            store = op.name in STACK_STORES
            accesses.append(
                StackAccess(op, slot, reads=not store, writes=store, full_write=store)
            )
    return accesses


def stack_references(function: MIFunction) -> References:
    """What each stack pseudo does to its slot (regalloc/frame_layout.py).
    An address is no access: the lifetime proof covers the accesses through
    it, which state orders between the markers."""
    references: list[tuple[Operation, StackObject, Reference]] = []
    for block in function.blocks:
        for op in block.operations:
            kind = _REFERENCES.get(op.name)
            if kind is not None:
                references.append((op, op.props(StackProperties).slot, kind))
    return references


_REFERENCES = {
    **dict.fromkeys((*STACK_LOADS, *STACK_STORES), Reference.ACCESS),
    STACK_ADDRESS: Reference.ADDRESS,
    LIFETIME_START: Reference.START,
    LIFETIME_END: Reference.END,
}


def _place_locals(
    function: MIFunction,
    saved: set[StackObject],
    offset: int,
    am: AnalysisManager[MIFunction],
) -> int:
    """Give the locals and spill slots offsets from `offset` up, the most
    densely accessed first, nearest SP, with slots whose accesses pair
    made neighbours (`_pair_neighbours()`); slots that never hold contents
    at the same time share one (regalloc/frame_layout.py). The end."""
    local = [
        slot
        for slot in function.stack_objects
        if not slot.protector
        and not slot.protected_array
        and slot.pushed is None
        and slot.incoming_offset is None
        and slot.outgoing_offset is None
    ]
    references = stack_references(function)
    # Do not color protected arrays into the ordinary locals or fill
    # alignment holes below them with a larger protection class.
    protected = [s for s in function.stack_objects if s.protected_array or s.protector]
    colors = stack_colors(
        function, function.stack_objects, saved.union(protected), references
    )
    units: list[StackColor | StackObject] = list(
        dict.fromkeys(colors.get(slot, slot) for slot in local)
    )
    if len(units) > 1:
        frequencies = am.get_analysis(analyses.frequencies)
        units = density_order(units, colors, references, frequencies, False)
        units = _pair_neighbours(function, units, local, colors, frequencies)
    offsets, end = place_units(units, offset)
    for slot in local:
        slot.offset = offsets[colors.get(slot, slot)]
    for slot in sorted(protected, key=lambda s: (s.protector, s.protected_array)):
        slot.offset = (end + slot.alignment - 1) & -slot.alignment
        end = slot.offset + slot.size_bytes
    return end


# Stack accesses that pair once their slots are neighbours, by direction
# and register bank; the slot's size gives the width.
_PAIR_KINDS = {
    STACK_LOAD: (True, False),
    STACK_STORE: (False, False),
    STACK_LOAD_S: (True, True),
    STACK_STORE_S: (False, True),
    STACK_LOAD_D: (True, True),
    STACK_STORE_D: (False, True),
    STACK_LOAD_Q: (True, True),
    STACK_STORE_Q: (False, True),
}
# How far apart two accesses may stand and still pair (aarch64/pairs.py).
_PAIR_DISTANCE = 20


@dataclass(slots=True)
class _Pending:
    position: int
    kind: tuple[bool, bool, int]
    unit: int
    register: Register | None


def _pair_weights(
    function: MIFunction,
    index: dict[StackColor | StackObject, int],
    colors: dict[StackObject, StackColor],
    frequencies: BlockFrequencyInfo,
) -> dict[tuple[int, int], float]:
    """For two units by their index: how often, by static frequency, an
    access of one and one of the other could pair were they neighbours.
    Each access pairs once, with the first earlier one it can pair with."""
    weights: dict[tuple[int, int], float] = {}
    for block in function.blocks:
        pending: list[_Pending] = []
        frequency = frequencies.bounded_weight(block)
        for position, op in enumerate(block.operations):
            if op.has_trait(IS_CALL):
                pending.clear()
                continue
            kind = _PAIR_KINDS.get(op.name)
            if kind is None:
                continue
            slot = op.props(StackProperties).slot
            unit = colors.get(slot, slot)
            number = index.get(unit)
            if number is None or slot.size_bytes != unit.size_bytes:
                continue
            load = kind[0]
            register = assigned_register(op.results[0]) if load else None
            key = (*kind, unit.size_bytes)
            pending = [p for p in pending if position - p.position <= _PAIR_DISTANCE]
            for other in pending:
                if (
                    other.kind == key
                    and other.unit != number
                    and (not load or other.register is not register)
                ):
                    pending.remove(other)
                    pair = (min(number, other.unit), max(number, other.unit))
                    weights[pair] = weights.get(pair, 0.0) + frequency
                    break
            else:
                pending.append(_Pending(position, key, number, register))
    return weights


def _root(parent: list[int], node: int) -> int:
    while parent[node] != node:
        parent[node] = parent[parent[node]]
        node = parent[node]
    return node


def _pair_neighbours(
    function: MIFunction,
    units: list[StackColor | StackObject],
    local: list[StackObject],
    colors: dict[StackObject, StackColor],
    frequencies: BlockFrequencyInfo,
) -> list[StackColor | StackObject]:
    """`units` in density order with slots whose accesses pair made
    neighbours: the heaviest pairs first, each unit in a line of at most
    two neighbours, and each line placed whole where its densest unit
    stands. A unit holding a slot whose address escapes stays alone."""
    movable = dict.fromkeys(units, True)
    for slot in local:
        if not slot.does_not_escape:
            movable[colors.get(slot, slot)] = False
    index = {unit: n for n, unit in enumerate(units) if movable[unit]}
    weights = _pair_weights(function, index, colors, frequencies)
    if not weights:
        return units
    parent = list(range(len(units)))
    links: list[list[int]] = [[] for _ in units]
    for (a, b), _ in sorted(weights.items(), key=lambda item: (-item[1], item[0])):
        if len(links[a]) == 2 or len(links[b]) == 2:
            continue
        root_a, root_b = _root(parent, a), _root(parent, b)
        if root_a == root_b:
            continue
        parent[root_a] = root_b
        links[a].append(b)
        links[b].append(a)
    order: list[StackColor | StackObject] = []
    placed = [False] * len(units)
    for start in range(len(units)):
        if placed[start]:
            continue
        # Walk to both ends of the line; begin at the denser one.
        line = _line(links, start)
        if line[-1] < line[0]:
            line.reverse()
        for n in line:
            placed[n] = True
            order.append(units[n])
    return order


def _line(links: list[list[int]], start: int) -> list[int]:
    """The line of `links` through `start`, from one end to the other."""
    end, previous = start, -1
    while True:
        step = [n for n in links[end] if n != previous]
        if not step:
            break
        previous, end = end, step[0]
    line = [end]
    previous = -1
    while True:
        step = [n for n in links[line[-1]] if n != previous]
        if not step:
            break
        previous = line[-1]
        line.append(step[0])
    return line


def _overwrites_link(op: Operation) -> bool:
    return op.has_trait(IS_CALL) or (
        op.name in INLINE_ASM
        and bool(op.props(AsmProperties).clobbers & r.R_LR.register_units)
    )


def _layout(function: MIFunction, policy: AArch64Policy) -> Frame:
    spills: dict[StackObject, SpillSlot] = {}
    calls = False
    reads_fp = False
    for block in function.blocks:
        for op in block.operations:
            if op.name in STACK_ACCESSES:
                spill = spills.setdefault(op.props(StackProperties).slot, SpillSlot())
                (spill.loads if op.name in STACK_LOADS else spill.stores).append(op)
            elif op.name is READ_FP:
                reads_fp = True
            elif _overwrites_link(op):
                calls = True
    saves = callee_saves(function, spills, _HOOKS) if spills else []
    saves = drop_unwritten(function, saves, spills)
    # The save area takes no part: its slots are no spills of the body.
    reconstruct_stack_contents(
        function, _spill_accesses(function, {save.slot for save in saves})
    )
    slots = {save.register: save.slot for save in saves}
    fp = (
        reads_fp
        or function.has_property(DYNAMIC_STACK)
        or policy.frame_pointer == "all"
        or (calls and policy.frame_pointer != "none")
    )
    # A non-returning path has no exit edge keeping the caller's values
    # live. An unwinder can still need them at any call on that path.
    written = set(slots)
    if (policy.unwind_table or function.exceptions is not None) and any(
        not b.outs for b in function.blocks[:-1]
    ):
        for block in function.blocks[:-1]:
            for op in block:
                if op.name in INLINE_ASM:
                    written.update(
                        reg
                        for reg in _PRESERVED
                        if reg.register_units & op.props(AsmProperties).clobbers
                    )
                for result in op.results:
                    if (dest := assigned_register(result)) is not None:
                        written.update(
                            reg
                            for reg in _PRESERVED
                            if reg.register_units & dest.register_units
                        )
    # A frame record always has FP first. Darwin saves complete adjacent
    # pairs for compact unwind, even if only one register of a pair is used.
    groups: list[tuple[Register, ...]] = []
    if policy.darwin:
        for a, b in zip(_PRESERVED[::2], _PRESERVED[1::2], strict=True):
            if a in written or b in written:
                groups.append((b, a))
        groups.reverse()
    else:
        for bank in (_ORDER, SAVED_D[::-1]):
            used = [reg for reg in bank if reg in written]
            groups.extend(tuple(used[k : k + 2]) for k in range(0, len(used), 2))
    if fp or calls:
        record = (r.R_FP, r.R_LR) if fp else (r.R_LR,)
        groups.insert(len(groups) if policy.darwin else 0, record)
    for group in groups:
        for reg in group:
            if reg not in slots:
                slots[reg] = StackObject(8, 8, does_not_escape=True)
                get_stack_object_name(function, slots[reg])
            slots[reg].pushed = reg
    offset = 0
    for slot in function.stack_objects:
        if slot.outgoing_offset is not None:
            slot.offset = slot.outgoing_offset
            # A narrow value can own a whole eight-byte argument slot.
            offset = max(offset, slot.offset + max(slot.size_bytes, slot.alignment))
    outgoing = offset
    am = AnalysisManager(function)
    offset = _align(_place_locals(function, set(slots.values()), offset, am))
    area = _align(8 * len(slots))
    # A small frame without outgoing arguments puts the saves at its
    # bottom, so that the first save allocates all of it and the last
    # restore frees it. Darwin keeps the frame record at the top, where
    # compact unwind expects it with the other pairs adjacent below.
    bottom = bool(
        groups
        and not policy.darwin
        and not any(slot.protector for slot in function.stack_objects)
        and not function.has_property(DYNAMIC_STACK)
        and not outgoing
        and offset
        and area + offset <= _WRITEBACK_LIMIT[len(groups[0])]
    )
    end = offset
    if bottom:
        for slot in function.stack_objects:
            if (
                slot.offset is not None
                and slot.pushed is None
                and slot.incoming_offset is None
            ):
                slot.offset += area
        offset = 0
    for group in groups:
        for reg in group:
            slots[reg].offset = offset
            offset += 8
    size = area + end if bottom else _align(offset)
    if size >= 1 << 31:
        raise RefusedInputError(f"@{function.name}: unsupported frame size {size}")
    for slot in function.stack_objects:
        if slot.incoming_offset is not None:
            slot.offset = size + slot.incoming_offset
    function.frame_size = size
    # From 512 bytes on, llc allocates the save area and the rest apart
    # (its limit for one adjustment with the saves); so do we.
    local = size - _align(8 * len(slots)) if slots and size >= 512 else 0
    entry = function.entry()
    sources = {_reg(a): a for a in entry.arguments if assigned_register(a) is not None}
    save_block = (
        _placement(function, policy, saves, slots, sources, am)
        if size and not reads_fp
        else None
    )
    if save_block is None:
        save_block = entry
        region = set(function.blocks[:-1])
    else:
        region = set(
            dominated(function, am.get_analysis(analyses.dominators), save_block)
        )
        region.discard(function.exit())
    for save in saves:
        remove_spills(spills[save.slot])
        if save.register is r.R_LR:
            # RET ordered the reserved LR reload through the return state.
            # The frame restore now takes its place on the same chain.
            for load in spills[save.slot].loads:
                replace_uses_with(state_result(load), input_state(load))
    return Frame(
        {value for save in saves for value in save.values},
        groups,
        slots,
        local,
        size,
        bottom,
        fp,
        save_block,
        region,
        sources,
    )


def _reg(value: Value) -> Register:
    reg = assigned_register(value)
    assert reg is not None
    return reg


def _add(
    ops: list[Operation], block: Block, base: Value, reg: Register, delta: int
) -> Value:
    """An ADD/SUB immediate carries twelve bits, optionally shifted by twelve."""
    name = i.I_SUBXri if delta < 0 else i.I_ADDXri
    rest = abs(delta)
    while True:
        shift = 12 if rest >= 4096 else 0
        imm = min(rest >> shift, 4095)
        rest -= imm << shift
        op = Operation(name, block, name.properties_type(imm=imm, shift=shift))
        add_mi_operand(op, FixedRegisterOperand(_reg(base)), base)
        ops.append(op)
        base = op.add_result(FixedRegisterResult(reg))
        if not rest:
            return base


def _access(
    ops: list[Operation],
    block: Block,
    sp: Value,
    state: Value,
    offset: int,
    regs: tuple[Register, ...],
    store: dict[Register, Value] | None = None,
    width: int = 8,
    scratch: Register | None = None,
) -> Operation:
    pair = len(regs) == 2
    fp = bool(regs[0].register_units & r.FP_UNITS)
    misaligned = offset % width != 0
    assert not (pair and misaligned), (
        f"paired stack access at offset {offset}, no multiple of {width}"
    )
    # The unscaled form reaches -256 to 255, a negative offset or one that
    # is no multiple of the width, as a Q part of a Darwin unnamed block
    # packed at eight; anything else beyond the scaled range needs X16.
    unscaled = -256 <= offset < 0 or (misaligned and 0 <= offset <= 255)
    if fp and pair:
        name = i.I_STPDi if store is not None else i.I_LDPDi
    elif fp:
        name = (FP_STORES if store is not None else FP_LOADS)[width][int(unscaled)]
    elif store is not None:
        name = i.I_STPXi if pair else STORES[width * 8].scaled
    else:
        name = i.I_LDPXi if pair else LOADS[width * 8].scaled
    if unscaled:
        assert not pair
        if not fp:
            name = (STORES if store is not None else LOADS)[width * 8].unscaled
    elif offset < -256 or offset >= width * 4096 or misaligned:
        if scratch is None:
            assert isinstance(block.parent, MIFunction)
            raise RefusedInputError(
                f"@{block.parent.name}: stack offset {offset} needs reserved X16"
            )
        sp = _add(ops, block, sp, scratch, offset)
        offset = 0
    op = Operation(name, block, name.properties_type(offset=offset, align=width))
    sub = r.AArch64SubReg.sub_32 if width < 8 and not fp else None
    for reg in regs:
        if store is None:
            op.add_result(FixedRegisterResult(reg, sub))
        else:
            add_mi_operand(op, FixedRegisterOperand(reg, sub), store[reg])
    add_mi_operand(op, FixedRegisterOperand(_reg(sp)), sp)
    add_mi_operand(op, type_state, state)
    op.add_result(type_state)
    ops.append(op)
    return op


def _writeback(
    ops: list[Operation],
    block: Block,
    sp: Value,
    state: Value,
    amount: int,
    regs: tuple[Register, ...],
    store: dict[Register, Value] | None = None,
) -> Operation:
    """Save `regs` at the new SP while moving SP by `amount` (pre-indexed),
    or restore them from SP and then move it (post-indexed)."""
    pair = len(regs) == 2
    if regs[0].register_units & r.FP_UNITS:
        if store is not None:
            name = i.I_STPDpre if pair else i.I_STRDpre
        else:
            name = i.I_LDPDpost if pair else i.I_LDRDpost
    elif store is not None:
        name = i.I_STPXpre if pair else i.I_STRXpre
    else:
        name = i.I_LDPXpost if pair else i.I_LDRXpost
    op = Operation(name, block, name.properties_type(offset=amount, align=8))
    if store is not None:
        for reg in regs:
            add_mi_operand(op, FixedRegisterOperand(reg), store[reg])
    base = len(op.operands)
    add_mi_operand(op, FixedRegisterOperand(r.R_SP), sp)
    add_mi_operand(op, type_state, state)
    op.add_result(FixedRegisterResult(r.R_SP, early_clobber=True, tied_to=base))
    if store is None:
        for reg in regs:
            op.add_result(FixedRegisterResult(reg))
    op.add_result(type_state)
    ops.append(op)
    return op


def _writes_back(frame: Frame) -> bool:
    """Whether the first save and the last restore move SP: llc's form
    unless locals share a single adjustment with the save area, and ours
    when the saves lie at the bottom of the frame."""
    return bool(frame.groups) and (
        frame.bottom or frame.size - frame.local == _align(8 * len(frame.slots))
    )


def _offset(slot: StackObject) -> int:
    assert slot.offset is not None
    return slot.offset


def _prologue(function: MIFunction, frame: Frame) -> tuple[Value, Value]:
    entry = frame.save
    args = frame.sources
    sp = args[r.R_SP]
    dynamic = function.has_property(DYNAMIC_STACK)
    body_uses = list(sp.uses) if dynamic else []
    # A split edge can forward its predecessor's state directly.
    state = next(
        (arg for arg in entry.arguments if arg.type is type_state),
        function.entry().arguments[0],
    )
    ops: list[Operation] = []
    groups = frame.groups
    if _writes_back(frame):
        first = groups[0]
        assert _offset(frame.slots[first[0]]) == frame.local
        save = _writeback(ops, entry, sp, state, frame.local - frame.size, first, args)
        sp, state = save.results[0], state_result(save)
        groups = groups[1:]
    else:
        sp = _add(ops, entry, sp, r.R_SP, frame.local - frame.size)
    for group in groups:
        offset = _offset(frame.slots[group[0]]) - frame.local
        state = state_result(_access(ops, entry, sp, state, offset, group, args))
    base = None
    if frame.fp:
        base = _add(ops, entry, sp, r.R_FP, _offset(frame.slots[r.R_FP]) - frame.local)
    if frame.local:
        sp = _add(ops, entry, sp, r.R_SP, -frame.local)
    entry.operations[:0] = ops
    if dynamic:
        assert base is not None
        for use in body_uses:
            use.set(sp)
        return base, state
    return sp, state


def _returns(op: Operation) -> bool:
    """RET or a tail jump, which both read LR as their first operand."""
    return op.name is i.I_RET or op.name in TAIL_JUMPS


def _epilogue(op: Operation, sp: Value, frame: Frame) -> dict[Register, Value]:
    block = op.block
    edge = block.outs[0]
    memory = next(o for o in edge.operands if o.value.type is type_state)
    state = memory.value
    if not _returns(op):
        # Return selection already joined the last call. A jump leaving
        # the frame must also restore LR after any speculatable call.
        for call in reversed(block.operations):
            if _overwrites_link(call):
                state = join_states(block, (state, state_result(call)))
                break
    ops: list[Operation] = []
    if _reg(sp) is r.R_FP:
        # SP can be anywhere below the fixed frame. Discard all dynamic
        # allocations before restoring the register save area as usual.
        sp = _add(ops, block, sp, r.R_SP, frame.local - _offset(frame.slots[r.R_FP]))
    elif frame.local:
        sp = _add(ops, block, sp, r.R_SP, frame.local)
    restored = {}
    writes_back = _writes_back(frame)
    groups = frame.groups[1:] if writes_back else frame.groups
    for group in reversed(groups):
        offset = _offset(frame.slots[group[0]]) - frame.local
        load = _access(ops, block, sp, state, offset, group)
        state = state_result(load)
        for reg, result in zip(group, load.results[:-1], strict=True):
            restored[reg] = result
    if writes_back:
        first = frame.groups[0]
        load = _writeback(ops, block, sp, state, frame.size - frame.local, first)
        state = state_result(load)
        restored[r.R_SP] = load.results[0]
        for reg, result in zip(first, load.results[1:-1], strict=True):
            restored[reg] = result
    else:
        restored[r.R_SP] = _add(ops, block, sp, r.R_SP, frame.size - frame.local)
    memory.set(state)
    for operand, arg in zip(edge.operands, edge.dest.arguments, strict=True):
        if (reg := assigned_register(arg)) and reg in restored:
            operand.set(restored[reg])
    if _returns(op) and r.R_LR in restored:
        op.operands[0].set(restored[r.R_LR])
    block.operations[-1:-1] = ops
    return restored


def _teardowns(function: MIFunction, sp: Value, frame: Frame) -> None:
    # The allocator already carried ordinary saves to shared returns on
    # edges. SP, FP, LR and unused partners of Darwin pairs instead
    # reach them directly from the entry.
    fixed = {
        reg: RegisterValues(
            function, frame.region, frame.sources[reg], frame.sources[reg]
        )
        for reg in (r.R_SP, *frame.slots)
        if reg is r.R_LR or frame.sources[reg] not in frame.incoming
    }
    for block in function.blocks[:-1]:
        if block in frame.region and any(
            edge.dest not in frame.region for edge in block.outs
        ):
            restored = _epilogue(block.terminator(), sp, frame)
            for reg, values in fixed.items():
                values.at_end[block] = restored[reg]
    if frame.save is function.entry():
        return
    # A shared return can need register arguments on an earlier join
    # that also reaches the prologue. Read those names at setup too.
    for reg, values in fixed.items():
        for use in list(frame.sources[reg].uses):
            if isinstance(use, OpOperand) and use.owner.block is frame.save:
                use.set(values.at_entry_of(frame.save))
    for block in function.blocks[:-1]:
        if block in frame.region or not _returns(block.terminator()):
            continue
        edge = block.outs[0]
        for operand, arg in zip(edge.operands, edge.dest.arguments, strict=True):
            reg = assigned_register(arg)
            if reg is not None and reg in fixed:
                value = fixed[reg].at_entry_of(block)
                operand.set(value)
                if reg is r.R_LR:
                    block.terminator().operands[0].set(value)


def _replace_setup(op: Operation, state: Value, frame: Frame) -> None:
    for use in list(state_result(op).uses):
        if isinstance(use, BlockEdgeOperand):
            block = use.owner.source
        else:
            assert isinstance(use, OpOperand)
            block = use.owner.block
        use.set(state if block in frame.region else input_state(op))
    invalidate_operation(op)


def _uses_x16(value: Value) -> bool:
    reg = assigned_register(value)
    return reg is not None and bool(reg.register_units & r.R_X16.register_units)


def far_offset(offset: int, width: int) -> bool:
    """Whether a stack access of `width` bytes at `offset` from its base is
    beyond both immediate forms: the scaled one, and the unscaled one for
    an offset that is no multiple of the width."""
    if width in (2, 4, 8, 16) and offset % width:
        return not -256 <= offset <= 255
    return offset >= width * 4096


def _scratch(function: MIFunction) -> Register | None:
    """Recheck actual assignments before using X16, including on MIR input."""
    if not function.has_property(DYNAMIC_STACK) and not any(
        slot.offset is not None and far_offset(slot.offset, slot.size_bytes)
        for slot in function.stack_objects
    ):
        return None
    for block in function.blocks:
        if any(_uses_x16(v) for v in block.arguments):
            return None
        for op in block:
            if any(_uses_x16(v) for v in op.results):
                return None
    return r.R_X16


def _fold_address(address: Value, base: Value, offset: int) -> None:
    """Retarget each direct access independently. Other uses keep the ADD."""
    folds = []
    for use in address.uses:
        if not isinstance(use, OpOperand):
            continue
        access = use.owner
        forms = OFFSET_FORMS.get(access.name)
        if forms is None:
            continue
        rn = forms[0].OP_Rn
        assert isinstance(rn, ReadRegister)
        if use.number != rn.operand_index:
            continue
        old = access.props(MemoryProperties)
        field = getattr(old, "offset", None)
        if not isinstance(field, int):
            continue
        displacement = offset + field
        for name in forms:
            imm = name.OP_offset
            assert isinstance(imm, ImmediateOperand)
            if imm.accepts(displacement):
                folds.append((use, name, displacement))
                break

    shared = len(folds) != len(address.uses)
    for use, name, displacement in folds:
        access = use.owner
        # If we need the ADD anyway, keep an aligned base for LDP/STP.
        pair = PAIRED.get(name)
        if shared and pair is not None and displacement % pair[1]:
            continue
        old = access.props(MemoryProperties)
        props = name.properties_type(
            offset=displacement, align=old.align, volatile=old.volatile
        )
        props.operand_constraints = old.operand_constraints
        props.operand_constraints[use.number] = FixedRegisterOperand(_reg(base))
        access.name = name
        access.properties = props
        use.set(base)


def _lower(op: Operation, sp: Value, scratch: Register | None, origin: int) -> None:
    block = op.block
    ops: list[Operation] = []
    props = op.props(StackProperties)
    offset = _offset(props.slot) - origin + props.displacement
    if op.name is STACK_ADDRESS:
        _fold_address(op.results[0], sp, offset)
        if not op.results[0].uses:
            invalidate_operation(op)
            return
        value = _add(ops, block, sp, _reg(op.results[0]), offset)
        replace_uses_with(op.results[0], value)
    else:
        store = None
        if op.name in STACK_STORES:
            value = op.operands[0].value
            reg = _reg(value)
            store = {reg: value}
        else:
            reg = _reg(op.results[0])
        access = _access(
            ops,
            block,
            sp,
            input_state(op),
            offset,
            (reg,),
            store,
            op.props(StackProperties).slot.size_bytes,
            scratch,
        )
        if op.props(StackProperties).slot.protector:
            access.props(MemoryProperties).volatile = True
        for old, new in zip(op.results, access.results, strict=True):
            replace_uses_with(old, new)
    pos = block.operations.index(op)
    invalidate_operation(op)
    block.operations[pos:pos] = ops


def _remove_lifetimes(function: MIFunction) -> None:
    """Layout has read the markers; their states pass through."""
    for block in function.blocks:
        for op in list(block.operations):
            if op.name in LIFETIME_MARKERS:
                replace_uses_with(state_result(op), input_state(op))
                invalidate_operation(op)


def lower_aarch64_frame(function: MIFunction) -> None:
    policy = function.policy
    assert isinstance(policy, AArch64Policy)
    frame = _layout(function, policy)
    function.add_property(FRAME_LAYOUTED)
    remove_stack_contents(function)
    _remove_lifetimes(function)
    # drop_unwritten() can leave a frame setup without any stack object.
    if function.stack_objects or any(
        op.name is FRAME_SETUP for block in function.blocks for op in block.operations
    ):
        scratch = _scratch(function)
        if frame.size:
            sp, state = _prologue(function, frame)
            _teardowns(function, sp, frame)
        else:
            state = function.entry().arguments[0]
            sp = next(
                v for v in function.entry().arguments if assigned_register(v) is r.R_SP
            )
        origin = _offset(frame.slots[r.R_FP]) if _reg(sp) is r.R_FP else 0
        remove_unused(function, frame.incoming, _HOOKS)
        for block in function.blocks[:-1]:
            for op in list(block.operations):
                if op.name is FRAME_SETUP:
                    _replace_setup(op, state, frame)
                elif op.name is STACK_ADDRESS or op.name in STACK_ACCESSES:
                    _lower(op, sp, scratch, origin)
    function.add_property(FRAME_LOWERED)
