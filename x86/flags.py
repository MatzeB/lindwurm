"""Recompute flags cheaply and expose folded comparisons for scheduling."""

from __future__ import annotations

from copy import copy

from ir.ir import Operation, OpOperand, OpResult, Value
from ir.mutate import invalidate_operation, replace_uses_with
from mir.mioperation import MIOperationName, ReadRegister, ReadState

from .encoding import AddressProperties, ImmediateOperand
from .gen import instructions as ins
from .isel import (
    FLAG_PRODUCERS,
    ZERO_SIGN_CONDITIONS,
    add_address_op,
    add_reg_op,
    add_reg_res,
    add_state_op,
    add_state_res,
    flag_producer_result,
)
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


# Instruction updating memory -> (load, register operation, store). Only the
# 32- and 64-bit forms have flag users (`_match_read_modify_write()`).
_UNFOLD_READ_MODIFY_WRITE: dict[
    MIOperationName, tuple[MIOperationName, MIOperationName, MIOperationName]
] = {}
for _name in ("ADD", "SUB", "AND", "OR", "XOR"):
    for _width, _immediate in ((32, "i"), (64, "i32")):
        _load = getattr(ins, f"I_MOV{_width}rm")
        _store = getattr(ins, f"I_MOV{_width}mr")
        _UNFOLD_READ_MODIFY_WRITE[getattr(ins, f"I_{_name}{_width}m{_immediate}")] = (
            _load,
            getattr(ins, f"I_{_name}{_width}r{_immediate}"),
            _store,
        )
        _UNFOLD_READ_MODIFY_WRITE[getattr(ins, f"I_{_name}{_width}mr")] = (
            _load,
            getattr(ins, f"I_{_name}{_width}rr"),
            _store,
        )


def x86_prepare_flag_rematerialization(flags: OpResult) -> OpResult | None:
    """Split a memory CMP/TEST into a load and a repeatable register operation.

    Both replacements start at the old instruction's position. All memory
    users follow the load, so later flag copies never repeat a memory access
    or observe memory after an intervening store/call. Unsupported producers
    are left unchanged. The scheduler chooses which flag users to move/copy.

    An instruction updating memory, `add $1, (p)`, becomes load, register
    operation and store in its place, as libfirm's `ia32_turn_back_dest_am()`
    does: the register operation's flags can be moved, copied or recomputed.
    """
    operation = flags.owner
    opcode = operation.name
    if isinstance(opcode, MIOperationName) and opcode in _UNFOLD_READ_MODIFY_WRITE:
        return _unfold_read_modify_write(operation, flags)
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


def _unfold_read_modify_write(operation: Operation, flags: OpResult) -> OpResult | None:
    opcode = operation.name
    assert isinstance(opcode, MIOperationName)
    if len(operation.results) != 2 or flags is not operation.results[1]:
        return None
    load_opcode, register_opcode, store_opcode = _UNFOLD_READ_MODIFY_WRITE[opcode]
    address = operation.properties.src1
    assert isinstance(address, AddressProperties)
    state_spec = opcode.OP_state
    assert isinstance(state_spec, ReadState)
    state = operation.operands[state_spec.operand_index].value
    base = operation.operands[address.base].value if address.base >= 0 else None
    index = operation.operands[address.index].value if address.index >= 0 else None
    assert isinstance(state, Value)
    assert base is None or isinstance(base, Value)
    assert index is None or isinstance(index, Value)

    load = Operation(load_opcode, None, load_opcode.properties_type())
    add_state_op(load, load_opcode.OP_state, state)
    add_address_op(
        load, load_opcode.OP_src, copy(address.address), base, index, address.scale
    )
    load_state = add_state_res(load, load_opcode.RES_state)
    loaded = add_reg_res(load, load_opcode.RES_dst)

    if isinstance(register_opcode.OP_src2, ImmediateOperand):
        constant = operation.properties.src2
        assert isinstance(constant, int)
        compute = Operation(
            register_opcode, None, register_opcode.properties_type(src2=constant)
        )
        add_reg_op(compute, register_opcode.OP_src1, loaded)
    else:
        other_spec = opcode.OP_src2
        assert isinstance(other_spec, ReadRegister)
        other = operation.operands[other_spec.operand_index].value
        assert isinstance(other, Value)
        compute = Operation(register_opcode, None, register_opcode.properties_type())
        add_reg_op(compute, register_opcode.OP_src1, loaded)
        add_reg_op(compute, register_opcode.OP_src2, other)
    computed = add_reg_res(compute, register_opcode.RES_dst)
    new_flags = add_reg_res(compute, register_opcode.RES_EFLAGS)

    store = Operation(store_opcode, None, store_opcode.properties_type())
    add_state_op(store, store_opcode.OP_state, load_state)
    add_reg_op(store, store_opcode.OP_src, computed)
    add_address_op(
        store, store_opcode.OP_dst, copy(address.address), base, index, address.scale
    )
    store_state = add_state_res(store, store_opcode.RES_state)

    insert_before(operation, load)
    insert_before(operation, compute)
    insert_before(operation, store)
    replace_uses_with(operation.results[0], store_state)
    replace_uses_with(flags, new_flags)
    invalidate_operation(operation)
    return new_flags


_FLAGS_ONLY: dict[MIOperationName, MIOperationName] = {
    ins.I_SUB32rr: ins.I_CMP32rr,
    ins.I_SUB32ri: ins.I_CMP32ri,
    ins.I_SUB64rr: ins.I_CMP64rr,
    ins.I_SUB64ri32: ins.I_CMP64ri32,
}


def recompute_flags(operation: Operation, before: Operation) -> Operation | None:
    """An instruction in front of `before` that sets the flags `operation`
    sets, as far as their users look at them; None if there is none. The
    scheduler's hook for restoring flags after a clobber or in another block
    (`RecomputeUnspillable`).

    For a `sub` that is the `cmp` of the same operands. For the other
    instructions whose flags describe their result, it is `test` of that
    result: all the same flags after `and`, `or` and `xor`, just ZF and SF
    after arithmetic, which is all a compare against zero reads there.
    """
    op = _FLAGS_ONLY.get(operation.name)
    if op is None:
        return _test_result(operation, before)
    immediate = getattr(operation.properties, "src2", None)
    properties = (
        op.properties_type(src2=immediate)
        if immediate is not None
        else op.properties_type()
    )
    comparison = Operation(name=op, block=None, properties=properties)
    values = [operand.value for operand in operation.operands]
    add_reg_op(comparison, op.OP_src1, values[0])
    if len(values) > 1:
        add_reg_op(comparison, op.OP_src2, values[1])
    add_reg_res(comparison, op.RES_EFLAGS)
    insert_before(before, comparison)
    return comparison


def _test_result(operation: Operation, before: Operation) -> Operation | None:
    kind = FLAG_PRODUCERS.get(operation.name)
    if kind is None:
        return None
    logic, width = kind
    flags = operation.results[-1]
    if not logic:
        for use in flags.uses:
            if not isinstance(use, OpOperand):
                return None
            cond = getattr(use.owner.properties, "cond", None)
            if cond not in ZERO_SIGN_CONDITIONS:
                return None
    op = ins.I_TEST64rr if width == 64 else ins.I_TEST32rr
    test = Operation(name=op, block=None, properties=op.properties_type())
    result = flag_producer_result(operation)
    add_reg_op(test, op.OP_src1, result)
    add_reg_op(test, op.OP_src2, result)
    add_reg_res(test, op.RES_EFLAGS)
    insert_before(before, test)
    return test
