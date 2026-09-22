"""Expose the repeatable part of a folded memory comparison for scheduling."""

from __future__ import annotations

from copy import copy

from ir.ir import Operation, OpResult, Value
from ir.mutate import invalidate_operation, replace_uses_with
from mir.mioperation import MIOperationName, ReadRegister, ReadState

from . import instructions as ins
from .encoding import AddressProperties, ImmediateOperand
from .isel import add_address_op, add_reg_op, add_reg_res, add_state_op, add_state_res
from .mutate import insert_before

# Memory opcode -> (exact-width load, register opcode, memory is left operand).
# In particular CMP rm and CMP mr must retain their subtraction direction.
_UNFOLD: dict[MIOperationName, tuple[MIOperationName, MIOperationName, bool]] = {
    ins.I_CMP8rm: (ins.I_MOVZX32rm8, ins.I_CMP8rr, False),
    ins.I_CMP8mr: (ins.I_MOVZX32rm8, ins.I_CMP8rr, True),
    ins.I_CMP8mi: (ins.I_MOVZX32rm8, ins.I_CMP8ri, True),
    ins.I_TEST8mr: (ins.I_MOVZX32rm8, ins.I_TEST8rr, True),
    ins.I_TEST8mi: (ins.I_MOVZX32rm8, ins.I_TEST8ri, True),
    ins.I_CMP16rm: (ins.I_MOVZX32rm16, ins.I_CMP16rr, False),
    ins.I_CMP16mr: (ins.I_MOVZX32rm16, ins.I_CMP16rr, True),
    ins.I_CMP16mi: (ins.I_MOVZX32rm16, ins.I_CMP16ri, True),
    ins.I_TEST16mr: (ins.I_MOVZX32rm16, ins.I_TEST16rr, True),
    ins.I_TEST16mi: (ins.I_MOVZX32rm16, ins.I_TEST16ri, True),
    ins.I_CMP32rm: (ins.I_MOV32rm, ins.I_CMP32rr, False),
    ins.I_CMP32mr: (ins.I_MOV32rm, ins.I_CMP32rr, True),
    ins.I_CMP32mi: (ins.I_MOV32rm, ins.I_CMP32ri, True),
    ins.I_TEST32mr: (ins.I_MOV32rm, ins.I_TEST32rr, True),
    ins.I_TEST32mi: (ins.I_MOV32rm, ins.I_TEST32ri, True),
    ins.I_CMP64rm: (ins.I_MOV64rm, ins.I_CMP64rr, False),
    ins.I_CMP64mr: (ins.I_MOV64rm, ins.I_CMP64rr, True),
    ins.I_CMP64mi32: (ins.I_MOV64rm, ins.I_CMP64ri32, True),
    ins.I_TEST64mr: (ins.I_MOV64rm, ins.I_TEST64rr, True),
    ins.I_TEST64mi32: (ins.I_MOV64rm, ins.I_TEST64ri32, True),
}


def x86_prepare_flag_rematerialization(flags: OpResult) -> OpResult | None:
    """Split a memory CMP/TEST into a load and a repeatable register operation.

    Both replacements start at the old instruction's position. All memory
    users follow the load, so later flag copies never repeat a memory access
    or observe memory after an intervening store/call. Unsupported producers
    are left unchanged. The scheduler chooses which flag users to move/copy.
    """
    operation = flags.owner
    opcode = operation.name
    if not isinstance(opcode, MIOperationName) or opcode not in _UNFOLD:
        return None
    if len(operation.results) != 2 or flags is not operation.results[1]:
        return None
    load_opcode, compare_opcode, memory_left = _UNFOLD[opcode]
    address = getattr(operation.properties, "src1" if memory_left else "src2")
    assert isinstance(address, AddressProperties)
    state_spec = opcode.OP_state
    assert isinstance(state_spec, ReadState)
    state = operation.operands[state_spec.operand_index].value
    assert isinstance(state, Value)
    base = operation.operands[address.base].value if address.base >= 0 else None
    index = operation.operands[address.index].value if address.index >= 0 else None
    assert base is None or isinstance(base, Value)
    assert index is None or isinstance(index, Value)

    immediate = isinstance(compare_opcode.OP_src2, ImmediateOperand)
    other: Value | None = None
    if immediate:
        constant = operation.properties.src2
        assert isinstance(constant, int)
        properties = compare_opcode.properties_type(src2=constant)
    else:
        other_spec = opcode.OP_src2 if memory_left else opcode.OP_src1
        assert isinstance(other_spec, ReadRegister)
        other = operation.operands[other_spec.operand_index].value
        assert isinstance(other, Value)
        properties = compare_opcode.properties_type()

    load = Operation(load_opcode, None, load_opcode.properties_type())
    add_state_op(load, load_opcode.OP_state, state)
    add_address_op(
        load, load_opcode.OP_src, copy(address.address), base, index, address.scale
    )
    load_state = add_state_res(load, load_opcode.RES_state)
    loaded = add_reg_res(load, load_opcode.RES_dst)

    compare = Operation(compare_opcode, None, properties)
    if memory_left:
        add_reg_op(compare, compare_opcode.OP_src1, loaded)
        if not immediate:
            assert other is not None
            add_reg_op(compare, compare_opcode.OP_src2, other)
    else:
        assert other is not None
        add_reg_op(compare, compare_opcode.OP_src1, other)
        add_reg_op(compare, compare_opcode.OP_src2, loaded)
    new_flags = add_reg_res(compare, compare_opcode.RES_EFLAGS)

    insert_before(operation, load)
    insert_before(operation, compare)
    replace_uses_with(operation.results[0], load_state)
    replace_uses_with(flags, new_flags)
    invalidate_operation(operation)
    return new_flags
