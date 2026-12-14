"""Recompute flags cheaply and expose folded comparisons for scheduling."""

from __future__ import annotations

from copy import copy
from typing import cast

from ir.ir import INVALID_BLOCK, TERMINATOR, Block, Operation, OpOperand, Value
from ir.mutate import invalidate_operation, replace_uses_with
from isel.isel import make_operand_constraint
from mir.mifunction import MIFunction
from mir.mioperation import (
    MI_CLOBBERS,
    AntiDependencyState,
    FixedRegisterOperand,
    FixedRegisterResult,
    MIOperationName,
    ReadRegister,
    ReadState,
    RegisterClassOperand,
    WriteRegister,
    clobbered_register_units,
    operand_constraints,
)
from mir.registers import assigned_register
from mir.traits import UNSCHEDULED

from .combine import operand_value
from .gen import instructions as ins
from .gen.instructions import CARRY_FLAG_USERS, INTEGER_COMPARISONS
from .gen.registers import R_EFLAGS, R_RAX
from .instruction_lists import (
    COMPARISON_OF_SUBTRACTION,
    UNFOLD_COMPARISON,
    UNFOLD_READ_MODIFY_WRITE,
    flag_producer_kind,
)
from .isel import ZERO_SIGN_CONDITIONS, flag_producer_result
from .mutate import insert_before
from .operands import (
    CCODE,
    AddressOperand,
    AddressProperties,
    ImmediateOperand,
    ImmediateSource2Properties,
    MemorySource1Properties,
    add_address_op,
    add_reg_op,
    add_reg_res,
    add_state_op,
    add_state_res,
    adjust_register_operand,
)
from .traits import HAS_SIDEEFFECTS, MAY_STORE

_REPEATABLE_COMPARISONS = frozenset(COMPARISON_OF_SUBTRACTION.values()) | {
    ins.I_CMP8rr,
    ins.I_CMP8ri,
    ins.I_CMP16rr,
    ins.I_CMP16ri,
    ins.I_TEST8rr,
    ins.I_TEST16rr,
    ins.I_TEST32rr,
    ins.I_TEST64rr,
    ins.I_TEST8ri,
    ins.I_TEST16ri,
    ins.I_TEST32ri,
    ins.I_TEST64ri32,
}


def _surviving_comparison(
    operation: Operation, entry: Block, captured: Value | None = None
) -> Value | None:
    """Find identical flags along a bounded, unique-predecessor path.

    The same SSA inputs and operand views must feed both comparisons. Do not
    infer equality from assigned registers, traverse joins or repeat memory
    accesses. Every intervening EFLAGS write, including edge arguments and
    inline-assembly clobbers, ends the search. With `captured`, the flags a
    SETcc kept that `operation` sets again (`_restored_flags()`), those
    flags are found where their producer is reached first.
    """
    block = operation.block
    end = block.operations.index(operation)
    seen: set[Block] = set()
    budget = 64
    while block not in seen and budget:
        seen.add(block)
        for previous in reversed(block.operations[max(0, end - budget) : end]):
            if captured is not None and captured.owner is previous:
                return captured
            if (
                previous.name is operation.name
                and getattr(previous.properties, "src2", None)
                == getattr(operation.properties, "src2", None)
                and operand_constraints(previous) == operand_constraints(operation)
                and len(previous.operands) == len(operation.operands)
                and all(
                    left.value is right.value
                    for left, right in zip(
                        previous.operands, operation.operands, strict=False
                    )
                )
            ):
                return previous.results[0]
            if clobbered_register_units(previous) & R_EFLAGS.register_units or any(
                assigned_register(result) is R_EFLAGS for result in previous.results
            ):
                return None
            budget -= 1
            if not budget:
                return None
        if any(assigned_register(arg) is R_EFLAGS for arg in block.arguments):
            return None
        if block is entry or len(block.ins) != 1:
            return None
        block = block.ins[0].source
        end = len(block.operations)
    return None


def reuse_surviving_comparisons(function: MIFunction) -> None:
    """Remove late register comparisons whose exact flags still dominate.

    Run after allocation and SETCC fixup, before building cached liveness:
    removing a definition extends the surviving flags' cross-block lifetime.

    A comparison that sets the flags a SETcc kept in a byte again, for the
    condition the SETcc tested (`_capture_flags()`, `_flag_of_setcc()`),
    goes where the SETcc's own flags survive to it: once their readers
    before a call have been allocated, the comparison the scheduler left for
    them right after the SETcc.
    """
    for block in function.blocks:
        for operation in reversed(block.operations.copy()):
            if operation.name not in _REPEATABLE_COMPARISONS:
                continue
            flags = _surviving_comparison(operation, function.entry())
            captured = None if flags is not None else _restored_flags(operation)
            if captured is not None:
                flags = _surviving_comparison(operation, function.entry(), captured)
            if flags is not None:
                replace_uses_with(operation.results[0], flags)
                invalidate_operation(operation)


_REPEATABLE_MEMORY_COMPARISONS = frozenset(
    (ins.I_CMP8mi, ins.I_CMP16mi, ins.I_CMP32mi, ins.I_CMP64mi32)
)


def _surviving_memory_comparison(operation: Operation) -> Value | None:
    """Reuse an unordered memory comparison before SETCC changes flag lifetimes.

    Selection folds ordinary loads into these integer CMP forms, not volatile
    or atomic loads. Require exactly the same input state, address, immediate
    and operand views, and an unused second output state. Stay within one
    block and stop at writes, side effects or EFLAGS definitions. Intervening
    ordinary reads do not change the compared memory.
    """
    if len(operation.results) != 2 or operation.results[0].uses:
        return None
    operations = operation.block.operations
    end = operations.index(operation)
    for previous in reversed(operations[max(0, end - 64) : end]):
        if (
            previous.name is operation.name
            and previous.properties == operation.properties
            and operand_constraints(previous) == operand_constraints(operation)
            and len(previous.operands) == len(operation.operands)
            and all(
                left.value is right.value
                for left, right in zip(
                    previous.operands, operation.operands, strict=True
                )
            )
        ):
            return previous.results[1]
        if (
            previous.has_trait(MAY_STORE)
            or previous.has_trait(MI_CLOBBERS)
            or previous.has_trait(HAS_SIDEEFFECTS)
            or clobbered_register_units(previous) & R_EFLAGS.register_units
            or any(assigned_register(value) is R_EFLAGS for value in previous.results)
        ):
            break
    return None


def reuse_surviving_memory_comparisons(function: MIFunction) -> None:
    """Contract duplicate memory CMPs before pre-zeroing their SETCC consumers."""
    for block in function.blocks:
        for operation in reversed(block.operations.copy()):
            if operation.name not in _REPEATABLE_MEMORY_COMPARISONS:
                continue
            flags = _surviving_memory_comparison(operation)
            if flags is not None:
                replace_uses_with(operation.results[1], flags)
                invalidate_operation(operation)


# The flag-producing add has a data result as well as its state and flags.
_UNFOLD_ARITHMETIC = {
    ins.I_ADD32rm: (ins.I_MOV32rm, ins.I_ADD32rr, False),
    ins.I_ADD64rm: (ins.I_MOV64rm, ins.I_ADD64rr, False),
    ins.I_SUB32rm: (ins.I_MOV32rm, ins.I_SUB32rr, False),
    ins.I_SUB64rm: (ins.I_MOV64rm, ins.I_SUB64rr, False),
}


def x86_prepare_flag_rematerialization(flags: Value) -> Value | None:
    """Split a memory CMP, TEST, ADD or SUB into a load and a register operation
    that can be repeated.

    Both replacements start at the old instruction's position. All memory
    users follow the load, so later flag copies never repeat a memory access
    or observe memory after an intervening store/call. Unsupported producers
    are left unchanged. The scheduler chooses which flag users to move/copy.

    An instruction updating memory, `add $1, (p)`, becomes load, register
    operation and store in its place, as libfirm's `ia32_turn_back_dest_am()`
    does: the register operation's flags can be moved, copied or recomputed.

    Any other producer, one that cannot be repeated such as a locked
    instruction or the last `sbb` of a wide subtraction, keeps the condition
    its readers test in a byte with a SETcc right after it; a comparison of
    that byte sets the flags again (`_capture_flags()`).
    """
    operation = flags.owner
    assert isinstance(operation, Operation)
    opcode = operation.name
    if isinstance(opcode, MIOperationName) and opcode in UNFOLD_READ_MODIFY_WRITE:
        return _unfold_read_modify_write(operation, flags)
    if not isinstance(opcode, MIOperationName):
        return _capture_flags(operation, flags)
    arithmetic = opcode in _UNFOLD_ARITHMETIC
    form = _UNFOLD_ARITHMETIC.get(opcode) or UNFOLD_COMPARISON.get(opcode)
    if form is None:
        return _capture_flags(operation, flags)
    if (
        len(operation.results) != (3 if arithmetic else 2)
        or flags is not operation.results[-1]
    ):
        return None
    load_opcode, compare_opcode, memory_left = form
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
        constant = cast(ImmediateSource2Properties, operation.properties).src2
        assert isinstance(constant, int)
        properties = compare_opcode.properties_type(src2=constant)
    else:
        other_spec = opcode.OP_src2 if memory_left else opcode.OP_src1
        assert isinstance(other_spec, ReadRegister)
        other = operation.operands[other_spec.operand_index].value
        assert isinstance(other, Value)
        properties = compare_opcode.properties_type()

    load = Operation(load_opcode, INVALID_BLOCK, load_opcode.properties_type())
    add_state_op(load, load_opcode.OP_state, state)
    add_address_op(
        load,
        load_opcode.OP_src,
        copy(address.address),
        base,
        index,
        address.scale,
        address.segment,
    )
    load_state = add_state_res(load, load_opcode.RES_state)
    loaded = add_reg_res(load, load_opcode.RES_dst)

    compare = Operation(compare_opcode, INVALID_BLOCK, properties)
    if memory_left:
        add_reg_op(compare, compare_opcode.OP_src1, loaded)
        if not immediate:
            assert other is not None
            add_reg_op(compare, compare_opcode.OP_src2, other)
    else:
        assert other is not None
        add_reg_op(compare, compare_opcode.OP_src1, other)
        add_reg_op(compare, compare_opcode.OP_src2, loaded)
    if arithmetic:
        computed = add_reg_res(compare, compare_opcode.RES_dst)
        replace_uses_with(operation.results[1], computed)
    new_flags = add_reg_res(compare, compare_opcode.RES_EFLAGS)

    insert_before(operation, load)
    insert_before(operation, compare)
    replace_uses_with(operation.results[0], load_state)
    replace_uses_with(flags, new_flags)
    invalidate_operation(operation)
    return new_flags


# The integer comparisons fold_compared_loads() makes: (load, register
# comparison, whether the load is the left operand) -> memory comparison.
_FOLD_COMPARISON: dict[
    tuple[MIOperationName, MIOperationName, bool], MIOperationName
] = {
    entry: memory
    for memory, entry in UNFOLD_COMPARISON.items()
    if entry[1] in INTEGER_COMPARISONS
}
_FOLDING_COMPARISONS = frozenset(compare for _, compare, _ in _FOLD_COMPARISON)


def fold_compared_loads(function: MIFunction) -> None:
    """Read memory in the integer CMP or TEST that is the only reader of a
    load in its block: `cmpb %r10b, (%rdx,%rax)` in place of a `movzbl` and
    `cmpb`. Selection folds a load only where all its readers are in its
    block; this catches loads whose readers in other blocks placement's CSE
    merged into one comparison (doc/x86_isel.md). The comparison takes the
    load's place in the state chain, which it may unless what it compares
    the load with depends on the load. Where the scheduler has to repeat its
    flags it splits it up again (`x86_prepare_flag_rematerialization()`)."""
    for block in function.blocks:
        for operation in list(block.operations):
            if operation.name in _FOLDING_COMPARISONS and operation.block is block:
                _fold_compared_load(operation)


def _fold_compared_load(compare: Operation) -> bool:
    opcode = compare.name
    assert isinstance(opcode, MIOperationName)
    if compare.has_trait(UNSCHEDULED) or len(compare.results) != 1:
        return False
    constraints = operand_constraints(compare)
    for memory_left in (True, False):
        spec = opcode.OP_src1 if memory_left else getattr(opcode, "OP_src2", None)
        if not isinstance(spec, ReadRegister):
            continue
        operand = compare.operands[spec.operand_index]
        load = operand.value.owner
        if not isinstance(load, Operation) or load.block is not compare.block:
            continue
        load_opcode = load.name
        if not isinstance(load_opcode, MIOperationName):
            continue
        memory = _FOLD_COMPARISON.get((load_opcode, opcode, memory_left))
        if (
            memory is None
            or load.has_trait(UNSCHEDULED)
            or len(load.results) != 2
            or not isinstance(load_opcode.RES_state, AntiDependencyState)
            or not isinstance(memory.RES_state, AntiDependencyState)
        ):
            continue
        loaded = load.results[cast(WriteRegister, load_opcode.RES_dst).result_index]
        if operand.value is not loaded or len(loaded.uses) != 1:
            continue
        default = make_operand_constraint(spec.constraint)
        adjust_register_operand(default)
        constraint = constraints[spec.operand_index]
        if not (
            isinstance(constraint, RegisterClassOperand)
            and isinstance(default, RegisterClassOperand)
            and constraint.register_class is default.register_class
            and constraint.subregister_index == default.subregister_index
            and constraint.outer_class is None
        ):
            continue
        others = [
            other.value
            for index, other in enumerate(compare.operands)
            if index != spec.operand_index
        ]
        if _depends_on_operation(others, load):
            continue
        _replace_with_memory_comparison(compare, load, memory, memory_left, others)
        return True
    return False


def _depends_on_operation(values: list[Value], operation: Operation) -> bool:
    """Whether one of `values` is computed from a result of `operation` in its
    block."""
    block = operation.block
    seen: set[Operation] = set()
    work = [value.owner for value in values]
    while work:
        owner = work.pop()
        if not isinstance(owner, Operation) or owner.block is not block:
            continue
        if owner is operation:
            return True
        if owner in seen:
            continue
        seen.add(owner)
        work.extend(operand.value.owner for operand in owner.operands)
    return False


def _replace_with_memory_comparison(
    compare: Operation,
    load: Operation,
    memory: MIOperationName,
    memory_left: bool,
    others: list[Value],
) -> None:
    load_opcode = load.name
    assert isinstance(load_opcode, MIOperationName)
    source = load_opcode.OP_src
    assert isinstance(source, AddressOperand) and source.name is not None
    address = getattr(load.properties, source.name)
    assert isinstance(address, AddressProperties)
    state_spec = load_opcode.OP_state
    assert isinstance(state_spec, ReadState)
    state = load.operands[state_spec.operand_index].value
    base = load.operands[address.base].value if address.base >= 0 else None
    index = load.operands[address.index].value if address.index >= 0 else None

    immediate = getattr(compare.properties, "src2", None)
    properties = (
        memory.properties_type(src2=immediate)
        if isinstance(memory.OP_src2, ImmediateOperand)
        else memory.properties_type()
    )
    folded = Operation(memory, INVALID_BLOCK, properties)
    add_state_op(folded, memory.OP_state, state)
    if not isinstance(memory.OP_src2, ImmediateOperand):
        (other,) = others
        add_reg_op(folded, memory.OP_src2 if memory_left else memory.OP_src1, other)
    add_address_op(
        folded,
        memory.OP_src1 if memory_left else memory.OP_src2,
        copy(address.address),
        base,
        index,
        address.scale,
        address.segment,
    )
    folded_state = add_state_res(folded, memory.RES_state)
    flags = add_reg_res(folded, memory.RES_EFLAGS)

    insert_before(compare, folded)
    replace_uses_with(compare.results[0], flags)
    replace_uses_with(
        load.results[cast(AntiDependencyState, load_opcode.RES_state).result_index],
        folded_state,
    )
    invalidate_operation(compare)
    invalidate_operation(load)


def _unfold_read_modify_write(operation: Operation, flags: Value) -> Value | None:
    opcode = operation.name
    assert isinstance(opcode, MIOperationName)
    if len(operation.results) != 2 or flags is not operation.results[1]:
        return None
    load_opcode, register_opcode, store_opcode = UNFOLD_READ_MODIFY_WRITE[opcode]
    address = cast(MemorySource1Properties, operation.properties).src1
    assert isinstance(address, AddressProperties)
    state_spec = opcode.OP_state
    assert isinstance(state_spec, ReadState)
    state = operation.operands[state_spec.operand_index].value
    base = operation.operands[address.base].value if address.base >= 0 else None
    index = operation.operands[address.index].value if address.index >= 0 else None
    assert isinstance(state, Value)
    assert base is None or isinstance(base, Value)
    assert index is None or isinstance(index, Value)

    load = Operation(load_opcode, INVALID_BLOCK, load_opcode.properties_type())
    add_state_op(load, load_opcode.OP_state, state)
    add_address_op(
        load,
        load_opcode.OP_src,
        copy(address.address),
        base,
        index,
        address.scale,
        address.segment,
    )
    load_state = add_state_res(load, load_opcode.RES_state)
    loaded = add_reg_res(load, load_opcode.RES_dst)

    if isinstance(register_opcode.OP_src2, ImmediateOperand):
        constant = cast(ImmediateSource2Properties, operation.properties).src2
        assert isinstance(constant, int)
        compute = Operation(
            register_opcode,
            INVALID_BLOCK,
            register_opcode.properties_type(src2=constant),
        )
        add_reg_op(compute, register_opcode.OP_src1, loaded)
    else:
        other_spec = opcode.OP_src2
        assert isinstance(other_spec, ReadRegister)
        other = operation.operands[other_spec.operand_index].value
        assert isinstance(other, Value)
        compute = Operation(
            register_opcode, INVALID_BLOCK, register_opcode.properties_type()
        )
        add_reg_op(compute, register_opcode.OP_src1, loaded)
        add_reg_op(compute, register_opcode.OP_src2, other)
    computed = add_reg_res(compute, register_opcode.RES_dst)
    new_flags = add_reg_res(compute, register_opcode.RES_EFLAGS)

    store = Operation(store_opcode, INVALID_BLOCK, store_opcode.properties_type())
    add_state_op(store, store_opcode.OP_state, load_state)
    add_reg_op(store, store_opcode.OP_src, computed)
    add_address_op(
        store,
        store_opcode.OP_dst,
        copy(address.address),
        base,
        index,
        address.scale,
        address.segment,
    )
    store_state = add_state_res(store, store_opcode.RES_state)

    insert_before(operation, load)
    insert_before(operation, compute)
    insert_before(operation, store)
    replace_uses_with(operation.results[0], store_state)
    replace_uses_with(flags, new_flags)
    invalidate_operation(operation)
    return new_flags


def recompute_flags(operation: Operation, before: Operation) -> Operation | None:
    """An instruction in front of `before` that sets the flags `operation`
    sets, as far as their users look at them; None if there is none. The
    scheduler's hook for restoring flags after a clobber or in another block
    (`RecomputeUnspillable`).

    For a `sub` that is the `cmp` of the same operands. For the other
    instructions whose flags describe their result, it is `test` of that
    result: all the same flags after `and`, `or` and `xor`, just ZF and SF
    after arithmetic, which is all a compare against zero reads there. The
    carry out of an `add`, where only the carry is read, is `cmp` of the sum
    with its first operand (`_carry_of_sum()`). A `lock cmpxchg` sets the
    flags of `cmp` of the expected value with the old one
    (`_comparison_of_exchange()`). The flags of an instruction that cannot
    be repeated (`_needs_capture()`), read for one flag by a SETcc among
    others, are set again from the SETcc's byte (`_flag_of_setcc()`): the
    old bit of a locked bit test, the zero or sign test of a LOCK ADD, the
    borrow of a wide subtraction.
    """
    op = COMPARISON_OF_SUBTRACTION.get(operation.name)
    if op is None:
        if (comparison := _carry_of_sum(operation, before)) is not None:
            return comparison
        if (comparison := _comparison_of_exchange(operation, before)) is not None:
            return comparison
        if (test := _test_result(operation, before)) is not None:
            return test
        return _flag_of_setcc(operation, before)
    immediate = getattr(operation.properties, "src2", None)
    properties = (
        op.properties_type(src2=immediate)
        if immediate is not None
        else op.properties_type()
    )
    comparison = Operation(name=op, block=INVALID_BLOCK, properties=properties)
    values = [operand.value for operand in operation.operands]
    add_reg_op(comparison, op.OP_src1, values[0])
    if len(values) > 1:
        add_reg_op(comparison, op.OP_src2, values[1])
    add_reg_res(comparison, op.RES_EFLAGS)
    insert_before(before, comparison)
    return comparison


_TEST_OF_WIDTH = {8: ins.I_TEST8rr, 32: ins.I_TEST32rr, 64: ins.I_TEST64rr}

# The `add`s whose carry the sum compared with the first operand says again,
# and that comparison: an immediate stays one.
_CARRY_COMPARISONS = {
    ins.I_ADD64rr: ins.I_CMP64rr,
    ins.I_ADD64rm: ins.I_CMP64rr,
    ins.I_ADD64ri32: ins.I_CMP64ri32,
    ins.I_ADD32rr: ins.I_CMP32rr,
    ins.I_ADD32rm: ins.I_CMP32rr,
    ins.I_ADD32ri: ins.I_CMP32ri,
}
_CARRY_CONDITIONS = frozenset((CCODE.BELOW, CCODE.ABOVE_EQUAL))


def _carry_of_sum(operation: Operation, before: Operation) -> Operation | None:
    """`cmp sum, a` in front of `before` for `sum = add a, b` whose flags are
    read for their carry alone, by `adc`, `sbb` or a below/above-or-equal
    condition: the sum is below `a` exactly when the addition carried, as
    isel reads `a + b <u a` from the `add` (`_add_carry_flags()`). The
    memory operand of `add a, (p)` is not read again."""
    op = _CARRY_COMPARISONS.get(operation.name)
    if op is None:
        return None
    for use in operation.results[-1].uses:
        if not isinstance(use, OpOperand):
            return None
        user = use.owner
        if user.name in CARRY_FLAG_USERS:
            continue
        if getattr(user.properties, "cond", None) not in _CARRY_CONDITIONS:
            return None
    immediate = getattr(operation.properties, "src2", None)
    if isinstance(immediate, int):
        properties = op.properties_type(src2=immediate)
    else:
        properties = op.properties_type()
    comparison = Operation(name=op, block=INVALID_BLOCK, properties=properties)
    add_reg_op(comparison, op.OP_src1, flag_producer_result(operation))
    if not isinstance(immediate, int):
        opcode = operation.name
        assert isinstance(opcode, MIOperationName)
        first_spec = opcode.OP_src1
        assert isinstance(first_spec, ReadRegister)
        first = operation.operands[first_spec.operand_index].value
        add_reg_op(comparison, op.OP_src2, first)
    add_reg_res(comparison, op.RES_EFLAGS)
    insert_before(before, comparison)
    return comparison


# The comparisons that set the flags of a compare-exchange of each width.
_EXCHANGE_COMPARISONS = {
    ins.I_LCMPXCHG8: ins.I_CMP8rr,
    ins.I_LCMPXCHG16: ins.I_CMP16rr,
    ins.I_LCMPXCHG32: ins.I_CMP32rr,
    ins.I_LCMPXCHG64: ins.I_CMP64rr,
}


def _comparison_of_exchange(
    operation: Operation, before: Operation
) -> Operation | None:
    """`cmp expected, old` in front of `before` for `lock cmpxchg`, which
    compares RAX, the expected value, with memory and leaves what memory
    held in RAX either way: every flag is that of the comparison, so any
    condition reads it. The compare-exchange itself cannot be repeated."""
    op = _EXCHANGE_COMPARISONS.get(operation.name)
    if op is None:
        return None
    expected = old = None
    for operand, constraint in zip(
        operation.operands, operand_constraints(operation), strict=True
    ):
        if isinstance(constraint, FixedRegisterOperand):
            expected = operand.value
    for result in operation.results:
        if (
            isinstance(result.type, FixedRegisterResult)
            and result.type.register is R_RAX
        ):
            old = result
    if not isinstance(expected, Value) or old is None:
        return None
    comparison = Operation(
        name=op, block=INVALID_BLOCK, properties=op.properties_type()
    )
    add_reg_op(comparison, op.OP_src1, expected)
    add_reg_op(comparison, op.OP_src2, old)
    add_reg_res(comparison, op.RES_EFLAGS)
    insert_before(before, comparison)
    return comparison


# How to set the flags a condition reads again from the byte `v` of its
# SETcc, 0 or 1, so that the condition holds exactly where `v` is 1: the
# instruction and its immediate (None for `test v, v`). A condition shares
# its flags with its negation alone, which the same instruction serves.
# The 32-bit forms read `v` zero-extended, as a SETcc's result often is.
_BYTE_RESTORES: dict[CCODE, tuple[MIOperationName, int | None]] = {
    # ZF = v, ZF = !v.
    CCODE.EQUAL: (ins.I_CMP8ri, 1),
    CCODE.NOT_EQUAL: (ins.I_TEST8rr, None),
    # CF = !v.
    CCODE.ABOVE_EQUAL: (ins.I_CMP8ri, 1),
    # SF = v: 1 + 127 is negative, 0 + 127 is not; SF = !v: 0 - 1 is.
    CCODE.SIGN: (ins.I_CMP8ri, -127),
    CCODE.NOT_SIGN: (ins.I_CMP8ri, 1),
    # OF = v: 1 + 127 overflows, 0 + 127 does not.
    CCODE.OVERFLOW: (ins.I_CMP8ri, -127),
    # CF = 0, ZF = !v.
    CCODE.ABOVE: (ins.I_TEST8rr, None),
    # SF = OF = 0, ZF = !v.
    CCODE.GREATER: (ins.I_TEST8rr, None),
    # 1 - 1 is zero, 0 - 1 negative without overflow: SF != OF = !v.
    CCODE.GREATER_EQUAL: (ins.I_CMP8ri, 1),
    # One set bit is odd parity: PF = !v.
    CCODE.NOT_PARITY: (ins.I_TEST8rr, None),
}
_WORD_RESTORES: dict[CCODE, tuple[MIOperationName, int | None]] = {
    # CF = v, CF = !v.
    CCODE.BELOW: (ins.I_BT32ri8, 0),
    CCODE.ABOVE_EQUAL: (ins.I_CMP32ri, 1),
    CCODE.EQUAL: (ins.I_CMP32ri, 1),
    CCODE.NOT_EQUAL: (ins.I_TEST32rr, None),
    # SF = v: 1 + (2^31 - 1) is negative, 0 + (2^31 - 1) is not.
    CCODE.SIGN: (ins.I_CMP32ri, -((1 << 31) - 1)),
    CCODE.NOT_SIGN: (ins.I_CMP32ri, 1),
}
# The SETcc that keeps each pair of a condition and its negation, by the
# pair's even member, where the flags are captured in a byte.
_CAPTURES: dict[int, CCODE] = {
    condition.value & ~CCODE.NEGATED.value: condition
    for condition in (
        CCODE.NOT_EQUAL,
        CCODE.ABOVE_EQUAL,
        CCODE.SIGN,
        CCODE.OVERFLOW,
        CCODE.ABOVE,
        CCODE.GREATER,
        CCODE.GREATER_EQUAL,
        CCODE.NOT_PARITY,
    )
}


def _condition_pair(flags: Value) -> int | None:
    """The condition pair all readers of `flags` test, by its even member:
    one condition or its negation, the carry of ADC and SBB being BELOW.
    None where they read other flags too, or read them otherwise."""
    pairs: set[int] = set()
    for use in flags.uses:
        if not isinstance(use, OpOperand):
            return None
        user = use.owner
        if user.name in CARRY_FLAG_USERS:
            pairs.add(CCODE.BELOW.value)
            continue
        cond = getattr(user.properties, "cond", None)
        if not isinstance(cond, CCODE) or cond.value >= CCODE.FLOAT.value:
            return None
        pairs.add(cond.value & ~CCODE.NEGATED.value)
    if len(pairs) != 1:
        return None
    return pairs.pop()


def _restore(
    op: MIOperationName, immediate: int | None, value: Value
) -> tuple[Operation, Value]:
    """`op` of `value`, its flags, detached: `cmp $immediate, value`, or
    `test value, value` or `bt $immediate, value`."""
    properties = (
        op.properties_type(src2=immediate)
        if immediate is not None
        else op.properties_type()
    )
    test = Operation(name=op, block=INVALID_BLOCK, properties=properties)
    add_reg_op(test, op.OP_src1, value)
    if immediate is None:
        add_reg_op(test, op.OP_src2, value)
    return test, add_reg_res(test, op.RES_EFLAGS)


def _needs_capture(operation: Operation) -> bool:
    """Whether `operation` cannot be repeated to set its flags again: it
    stores, has other side effects, or reads flags itself, as `adc` and
    `sbb` do, which are gone where its own are."""
    return (
        operation.has_trait(MAY_STORE)
        or operation.has_trait(HAS_SIDEEFFECTS)
        or any(
            isinstance(operand.value, Value)
            and assigned_register(operand.value) is R_EFLAGS
            for operand in operation.operands
        )
    )


def _flag_of_setcc(operation: Operation, before: Operation) -> Operation | None:
    """For an instruction that cannot be repeated whose flags are read for
    one condition or its negation alone, one of whose readers is a SETcc of a
    byte `v`: an instruction that sets those flags from `v` again
    (`_BYTE_RESTORES`), or from `v` zero-extended (`_WORD_RESTORES`):
    `bt $0, v` for the CF of SETB, `test v, v` for the ZF of SETNE and so
    on."""
    if not _needs_capture(operation):
        return None
    flags = operation.results[-1]
    if _condition_pair(flags) is None:
        return None
    for use in flags.uses:
        if not isinstance(use, OpOperand) or use.owner.name is not ins.I_SETCCr:
            continue
        user = use.owner
        cond = user.props(ins.SETCCrProperties).cond
        byte = user.results[0]
        if cond in _WORD_RESTORES:
            for byte_use in byte.uses:
                if (
                    isinstance(byte_use, OpOperand)
                    and byte_use.owner.name is ins.I_MOVZX32rr8
                ):
                    test, _ = _restore(*_WORD_RESTORES[cond], byte_use.owner.results[0])
                    insert_before(before, test)
                    return test
        if cond in _BYTE_RESTORES:
            test, _ = _restore(*_BYTE_RESTORES[cond], byte)
            insert_before(before, test)
            return test
    return None


def _capture_flags(operation: Operation, flags: Value) -> Value | None:
    """Keep the flags of `operation`, which cannot be repeated, in a byte:
    a SETcc right after it of the one condition pair its readers test, and
    a comparison of that byte which sets those flags again
    (`_BYTE_RESTORES`) and which all readers read instead. That
    comparison can be repeated wherever the flags are clobbered or read in
    another block:

        lock decl (%rdi)          lock decl (%rdi)
                                  setne %al
        call f              ->    call f
        je .done                  testb %al, %al
                                  je .done
    """
    if (
        operation.has_trait(TERMINATOR)
        or not _needs_capture(operation)
        or flags is not operation.results[-1]
    ):
        return None
    pair = _condition_pair(flags)
    if pair is None:
        return None
    capture = _CAPTURES[pair]
    setcc = Operation(
        name=ins.I_SETCCr,
        block=INVALID_BLOCK,
        properties=ins.I_SETCCr.properties_type(cond=capture),
    )
    byte = add_reg_res(setcc, ins.I_SETCCr.RES_dst)
    test, restored = _restore(*_BYTE_RESTORES[capture], byte)
    replace_uses_with(flags, restored)
    add_reg_op(setcc, ins.I_SETCCr.OP_EFLAGS, flags)
    operations = operation.block.operations
    following = operations[operations.index(operation) + 1]
    insert_before(following, setcc)
    insert_before(following, test)
    return restored


def _restored_flags(operation: Operation) -> Value | None:
    """The flags a SETcc read where `operation` sets them again from its
    byte, or from that byte zero-extended (`_BYTE_RESTORES`,
    `_WORD_RESTORES`), and all readers of `operation` test the SETcc's
    condition or its negation; else None."""
    source = operation.operands[0].value
    if any(operand.value is not source for operand in operation.operands[1:]):
        return None
    setcc = source.owner
    restores = _BYTE_RESTORES
    if isinstance(setcc, Operation) and setcc.name is ins.I_MOVZX32rr8:
        setcc = operand_value(setcc, ins.I_MOVZX32rr8.OP_src).owner
        restores = _WORD_RESTORES
    if not isinstance(setcc, Operation) or setcc.name is not ins.I_SETCCr:
        return None
    cond = setcc.props(ins.SETCCrProperties).cond
    if restores.get(cond) != (
        operation.name,
        getattr(operation.properties, "src2", None),
    ):
        return None
    flags = operand_value(setcc, ins.I_SETCCr.OP_EFLAGS)
    if _condition_pair(operation.results[0]) != cond.value & ~CCODE.NEGATED.value:
        return None
    return flags


def _test_result(operation: Operation, before: Operation) -> Operation | None:
    kind = flag_producer_kind(operation)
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
    op = _TEST_OF_WIDTH[width]
    test = Operation(name=op, block=INVALID_BLOCK, properties=op.properties_type())
    result = flag_producer_result(operation)
    add_reg_op(test, op.OP_src1, result)
    add_reg_op(test, op.OP_src2, result)
    add_reg_res(test, op.RES_EFLAGS)
    insert_before(before, test)
    return test
