"""Lay out a fixed frame and replace stack pseudos after allocation.

The body sees a constant SP. A large frame is allocated in two parts so
the save area stays within a pair instruction's reach. X16 is reserved
for addresses that cannot use the load or store's own offset.
"""

from __future__ import annotations

from dataclasses import dataclass

from ir.ir import Block, Operation, Value
from ir.mutate import invalidate_operation, replace_uses_with
from mir.mifunction import (
    FRAME_LAYOUTED,
    FRAME_LOWERED,
    MIFunction,
    get_stack_object_name,
)
from mir.mioperation import (
    IS_CALL,
    FixedRegisterOperand,
    FixedRegisterResult,
    RegisterClassResult,
    add_mi_operand,
)
from mir.mistack import FRAME_SETUP, StackObject
from mir.mistate import input_state, state_result, type_state
from mir.registers import Register, assigned_register
from passes.refusal import RefusedInputError
from regalloc.callee_saves import (
    CalleeSaveHooks,
    SpillSlot,
    callee_saves,
    remove_spills,
    remove_unused,
)

from .gen import instructions as i
from .gen import registers as r
from .memory import LOADS, STORES
from .policy import AArch64Policy
from .stack import STACK_ADDRESS, STACK_LOAD, STACK_STORE, StackProperties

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


def _copy_source(op: Operation) -> Value | None:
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
    order=(*_ORDER, r.R_LR),
    whole_register=_whole,
    copy_source=_copy_source,
    stored_value=lambda op: op.operands[0].value,
    reloaded_value=lambda op: op.results[0],
)


def _align(n: int, alignment: int = 16) -> int:
    return (n + alignment - 1) & -alignment


@dataclass(slots=True)
class Frame:
    incoming: set[Value]
    groups: list[tuple[Register, ...]]
    slots: dict[Register, StackObject]
    local: int
    size: int
    fp: bool


def _layout(function: MIFunction, policy: AArch64Policy) -> Frame:
    spills: dict[StackObject, SpillSlot] = {}
    calls = False
    for block in function.blocks:
        for op in block.operations:
            if op.name in (STACK_LOAD, STACK_STORE):
                spill = spills.setdefault(op.props(StackProperties).slot, SpillSlot())
                (spill.loads if op.name is STACK_LOAD else spill.stores).append(op)
            elif op.has_trait(IS_CALL):
                calls = True
    saves = callee_saves(function, spills, _HOOKS) if spills else []
    slots = {save.register: save.slot for save in saves}
    for save in saves:
        remove_spills(spills[save.slot])
        if save.register is r.R_LR:
            # RET ordered the reserved LR reload through the return state.
            # The frame restore now takes its place on the same chain.
            for load in spills[save.slot].loads:
                replace_uses_with(state_result(load), input_state(load))
    fp = policy.frame_pointer == "all" or (calls and policy.frame_pointer != "none")
    # A non-returning path has no exit edge keeping the caller's values
    # live. An unwinder can still need them at any call on that path.
    written = set(slots)
    if policy.unwind_table and any(not b.outs for b in function.blocks[:-1]):
        for block in function.blocks[:-1]:
            for op in block:
                for result in op.results:
                    if (reg := assigned_register(result)) is not None and reg in _ORDER:
                        written.add(reg)
    # A frame record always has FP first. Darwin saves complete adjacent
    # pairs for compact unwind, even if only one register of a pair is used.
    groups: list[tuple[Register, ...]] = []
    if policy.darwin:
        for a, b in zip(_ORDER[::2], _ORDER[1::2], strict=True):
            if a in written or b in written:
                groups.append((b, a))
        groups.reverse()
    else:
        used = [reg for reg in _ORDER if reg in written]
        groups = [tuple(used[k : k + 2]) for k in range(0, len(used), 2)]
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
    for slot in function.stack_objects:
        if (
            slot.pushed is None
            and slot.incoming_offset is None
            and slot.outgoing_offset is None
        ):
            offset = _align(offset, slot.alignment)
            slot.offset = offset
            offset += slot.size_bytes
    offset = _align(offset)
    for group in groups:
        for reg in group:
            slots[reg].offset = offset
            offset += 8
    size = _align(offset)
    if size >= 1 << 31:
        raise RefusedInputError(f"@{function.name}: unsupported frame size {size}")
    for slot in function.stack_objects:
        if slot.incoming_offset is not None:
            slot.offset = size + slot.incoming_offset
    function.frame_size = size
    local = size - _align(8 * len(slots)) if slots and size > 512 else 0
    return Frame(
        {value for save in saves for value in save.values},
        groups,
        slots,
        local,
        size,
        fp,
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
) -> Operation:
    pair = len(regs) == 2
    if store is not None:
        name = i.I_STPXi if pair else STORES[width * 8].scaled
    else:
        name = i.I_LDPXi if pair else LOADS[width * 8].scaled
    if offset >= width * 4096:
        sp = _add(ops, block, sp, r.R_X16, offset)
        offset = 0
    op = Operation(name, block, name.properties_type(offset=offset, align=width))
    sub = r.AArch64SubReg.sub_32 if width < 8 else None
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


def _offset(slot: StackObject) -> int:
    assert slot.offset is not None
    return slot.offset


def _prologue(function: MIFunction, frame: Frame) -> tuple[Value, Value]:
    entry = function.entry()
    args = {_reg(a): a for a in entry.arguments if assigned_register(a) is not None}
    sp = args[r.R_SP]
    state = entry.arguments[0]
    ops: list[Operation] = []
    sp = _add(ops, entry, sp, r.R_SP, frame.local - frame.size)
    for group in frame.groups:
        offset = _offset(frame.slots[group[0]]) - frame.local
        state = state_result(_access(ops, entry, sp, state, offset, group, args))
    if frame.fp:
        _add(ops, entry, sp, r.R_FP, _offset(frame.slots[r.R_FP]) - frame.local)
    if frame.local:
        sp = _add(ops, entry, sp, r.R_SP, -frame.local)
    entry.operations[:0] = ops
    return sp, state


def _epilogue(op: Operation, sp: Value, frame: Frame) -> None:
    block = op.block
    edge = block.outs[0]
    state = edge.operands[0].value
    ops: list[Operation] = []
    if frame.local:
        sp = _add(ops, block, sp, r.R_SP, frame.local)
    restored = {}
    for group in reversed(frame.groups):
        offset = _offset(frame.slots[group[0]]) - frame.local
        load = _access(ops, block, sp, state, offset, group)
        state = state_result(load)
        for reg, result in zip(group, load.results[:-1], strict=True):
            restored[reg] = result
    restored[r.R_SP] = _add(ops, block, sp, r.R_SP, frame.size - frame.local)
    edge.operands[0].set(state)
    for operand, arg in zip(edge.operands[1:], edge.dest.arguments[1:], strict=True):
        if (reg := assigned_register(arg)) and reg in restored:
            operand.set(restored[reg])
    if r.R_LR in restored:
        op.operands[0].set(restored[r.R_LR])
    block.operations[-1:-1] = ops


def _lower(op: Operation, sp: Value) -> None:
    block = op.block
    ops: list[Operation] = []
    offset = _offset(op.props(StackProperties).slot)
    if op.name is STACK_ADDRESS:
        value = _add(ops, block, sp, _reg(op.results[0]), offset)
        replace_uses_with(op.results[0], value)
    else:
        store = None
        if op.name is STACK_STORE:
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
        )
        for old, new in zip(op.results, access.results, strict=True):
            replace_uses_with(old, new)
    pos = block.operations.index(op)
    invalidate_operation(op)
    block.operations[pos:pos] = ops


def lower_aarch64_frame(function: MIFunction) -> None:
    policy = function.policy
    assert isinstance(policy, AArch64Policy)
    frame = _layout(function, policy)
    function.add_property(FRAME_LAYOUTED)
    if function.stack_objects:
        if frame.size:
            sp, state = _prologue(function, frame)
        else:
            state = function.entry().arguments[0]
            sp = next(
                v for v in function.entry().arguments if assigned_register(v) is r.R_SP
            )
        for block in function.blocks[:-1]:
            if frame.size and block.terminator().name is i.I_RET:
                _epilogue(block.terminator(), sp, frame)
        remove_unused(function, frame.incoming, _HOOKS)
        for block in function.blocks[:-1]:
            for op in list(block.operations):
                if op.name is FRAME_SETUP:
                    replace_uses_with(state_result(op), state)
                    invalidate_operation(op)
                elif op.name in (STACK_STORE, STACK_LOAD, STACK_ADDRESS):
                    _lower(op, sp)
    function.add_property(FRAME_LOWERED)
