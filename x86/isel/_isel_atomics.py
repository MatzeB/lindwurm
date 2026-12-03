"""Select atomic memory operations (doc/x86_isel.md, "Atomics").

x86's ordinary loads and stores are acquire and release already; locked
instructions are full barriers. So, as in LLVM's X86 lowering:

- `fence seq_cst` is MFENCE; a weaker fence, or one for a single thread,
  emits nothing but stays in the state chain, which keeps the compiler
  from moving memory accesses across it.
- `cmpxchg` is LOCK CMPXCHG, the expected value in RAX, and success the
  zero flag; its `{ T, i1 }` result is the old value and a SETE.
- `atomicrmw xchg` is XCHG, implicitly locked; `add` and `sub` whose old
  value is read are LOCK XADD, of the negated operand for `sub`; `add`,
  `sub`, `and`, `or` and `xor` whose old value is not read are the LOCK
  forms on memory, with an immediate where one fits.
- A `seq_cst` store is XCHG, which a later load cannot pass.

`native_atomic_rmw()` says which read-modify-writes these are; the others
(`nand`, `min`/`max`, the floating-point ones, ..., and `and`/`or`/`xor`
whose old value is read) are loops of compare-exchanges before selection
(isel/atomic_expand.py), and a floating-point `xchg` the `xchg` of its
bits. Widths are 8 to 64 bits; the address takes any addressing mode, a
static alloca included.
"""

from __future__ import annotations

import re

from ir.ir import Block, Operation, Value
from isel import matchers as g
from isel.generic_ops import (
    AtomicRMWProperties,
    BuiltinCallProperties,
    FenceProperties,
    MemoryAccessProperties,
)
from isel.isel import Forward, isel_map_state, isel_map_value, isel_parent
from llvm_ir.instructions import AtomicOrdering
from llvm_ir.types import IntegerType, PointerType, StructType, Type
from mir.mioperation import (
    FixedRegisterOperand,
    FixedRegisterResult,
    MIOperationName,
    new_mi_operation,
)

from .. import isel
from ..gen import instructions as insn
from ..gen.registers import R_RAX, X86SubReg
from ..operands import (
    CCODE,
    add_reg_op,
    add_reg_res,
    add_reg_res_direct,
    add_state_res,
)
from ._isel_address import match_address
from .isel_context import X86ISel

_SUB_REGISTERS = {
    8: X86SubReg.sub_8bit,
    16: X86SubReg.sub_16bit,
    32: X86SubReg.sub_32bit,
    64: None,
}
# The read-modify-writes this module selects.
NATIVE_OPERATIONS = frozenset(("xchg", "add", "sub", "and", "or", "xor"))
# The widths of LOCK CMPXCHG.
ATOMIC_EXCHANGE_WIDTHS = frozenset(_SUB_REGISTERS)


def native_atomic_rmw(kind: str, typ: Type, old_value_read: bool) -> bool:
    """Whether `atomicrmw <kind>` of `typ` is selected here: XCHG, LOCK XADD
    and, the old value unread, the LOCK forms on memory. For
    isel/atomic_expand.py, which makes the others compare-exchange loops."""
    if isinstance(typ, PointerType):
        return kind == "xchg"
    if not isinstance(typ, IntegerType) or typ.bits not in ATOMIC_EXCHANGE_WIDTHS:
        return False
    if kind in ("and", "or", "xor"):
        return not old_value_read
    return kind in NATIVE_OPERATIONS


def atomic_bits(typ: Type, what: str) -> int:
    if isinstance(typ, PointerType):
        return 64
    if isinstance(typ, IntegerType) and typ.bits in (8, 16, 32, 64):
        return typ.bits
    raise ValueError(f"Unsupported type in {what}: {typ}")


def _address(ctx: X86ISel, operation: Operation, spec: object, pointer: Value) -> None:
    address = match_address(pointer, ctx.data_layout, protected=ctx.protected_addresses)
    isel._isel_address_op(ctx, operation, spec, address)  # ty: ignore[invalid-argument-type]


def _old_value_read(instruction: Operation) -> bool:
    """Whether anything, an edge included, reads the old value."""
    return bool(instruction.results[0].uses)


def select_fence(ctx: X86ISel, fence: Operation) -> Value | Forward:
    properties = fence.props(FenceProperties)
    if (
        properties.ordering is not AtomicOrdering.SEQUENTIALLY_CONSISTENT
        or properties.sync_scope == b"singlethread"
    ):
        return isel._isel_builtin_state(ctx, fence)
    operation = new_mi_operation(insn.I_MFENCE, isel_parent(ctx, fence))
    isel._isel_state_op(
        ctx, operation, insn.I_MFENCE.OP_state, isel._state_input(ctx, fence)
    )
    state = add_state_res(operation, insn.I_MFENCE.RES_state)
    isel_map_state(ctx, fence, state)
    return state


def select_cmpxchg(ctx: X86ISel, cmpxchg: Operation) -> Value:
    """The state after it; its old value and success are the parts of its
    struct result."""
    known = ctx.state_map.get(cmpxchg)
    if isinstance(known, Value):
        return known
    result_type = g.value_type(cmpxchg.results[0])
    assert isinstance(result_type, StructType)
    bits = atomic_bits(result_type.contained_types[0], "cmpxchg")
    pointer, expected, new = g.data_inputs(cmpxchg)
    op = insn.ATOMIC_CMPXCHG_FORMS[bits]
    block = isel_parent(ctx, cmpxchg)
    operation = new_mi_operation(op, block)
    isel._isel_state_op(ctx, operation, op.OP_state, isel._state_input(ctx, cmpxchg))
    sub_register = _SUB_REGISTERS[bits]
    isel._isel_reg_op_direct(
        ctx, operation, FixedRegisterOperand(R_RAX, sub_register), expected
    )
    isel._isel_reg_op(ctx, operation, op.OP_swap, new)
    _address(ctx, operation, op.OP_ptr, pointer)
    state = add_state_res(operation, op.RES_state)
    old = add_reg_res_direct(operation, FixedRegisterResult(R_RAX, sub_register))
    flags = add_reg_res(operation, op.RES_EFLAGS)
    success = isel._setcc(ctx, block, flags, CCODE.EQUAL)
    ctx.aggregate_parts[g.result_value(cmpxchg)] = (old, success)
    isel_map_state(ctx, cmpxchg, state)
    return state


def select_cmpxchg_pair(ctx: X86ISel, cmpxchg: Operation) -> Value:
    """`x86.cmpxchg_pair` (x86/isel/atomic_pairs.py): LOCK CMPXCHG16B, the
    expected halves in RDX:RAX, the new ones in RCX:RBX. The state after it;
    the old halves and success are the parts of its struct result."""
    known = ctx.state_map.get(cmpxchg)
    if isinstance(known, Value):
        return known
    pointer, expected_low, expected_high, new_low, new_high = g.data_inputs(cmpxchg)
    op = insn.I_LCMPXCHG16B
    block = isel_parent(ctx, cmpxchg)
    operation = new_mi_operation(op, block)
    isel._isel_state_op(ctx, operation, op.OP_state, isel._state_input(ctx, cmpxchg))
    isel._isel_reg_op(ctx, operation, op.OP_RAX, expected_low)
    isel._isel_reg_op(ctx, operation, op.OP_RBX, new_low)
    isel._isel_reg_op(ctx, operation, op.OP_RCX, new_high)
    isel._isel_reg_op(ctx, operation, op.OP_RDX, expected_high)
    _address(ctx, operation, op.OP_ptr, pointer)
    state = add_state_res(operation, op.RES_state)
    low = add_reg_res(operation, op.RES_RAX)
    high = add_reg_res(operation, op.RES_RDX)
    flags = add_reg_res(operation, op.RES_EFLAGS)
    success = isel._setcc(ctx, block, flags, CCODE.EQUAL)
    ctx.aggregate_parts[g.result_value(cmpxchg)] = (low, high, success)
    isel_map_state(ctx, cmpxchg, state)
    return state


def select_atomic_rmw(ctx: X86ISel, rmw: Operation) -> tuple[Value, Value]:
    """The state after it and the old value."""
    known = ctx.state_map.get(rmw)
    if isinstance(known, Value):
        old = ctx.value_map.get(rmw.results[0])
        assert isinstance(old, Value)
        return known, old
    kind = rmw.props(AtomicRMWProperties).operation
    bits = atomic_bits(g.value_type(rmw.results[0]), f"atomicrmw {kind}")
    if kind not in NATIVE_OPERATIONS:
        # isel/atomic_expand.py expands the operations it has loops for.
        raise NotImplementedError(f"atomicrmw {kind} of {g.value_type(rmw.results[0])}")
    pointer, value = g.data_inputs(rmw)
    block = isel_parent(ctx, rmw)
    input_state = isel._state_input(ctx, rmw)
    read = _old_value_read(rmw)
    if (kind, bits) in insn.LOCKED_MEMORY_FORMS and not read:
        state, _flags = _locked(
            ctx, rmw, kind, bits, pointer, value, input_state, incdec=True
        )
        # Nothing reads it; any register does.
        old = isel._isel_undef_value(ctx, rmw)
    else:
        if kind == "xchg":
            op = insn.ATOMIC_XCHG_FORMS[bits]
        elif kind in ("add", "sub"):
            op = insn.ATOMIC_XADD_FORMS[bits]
        else:
            raise NotImplementedError(
                f"atomicrmw {kind} whose result is read was not expanded"
            )
        operation = new_mi_operation(op, block)
        isel._isel_state_op(ctx, operation, op.OP_state, input_state)
        if kind == "sub":
            add_reg_op(operation, op.OP_val, _negate(ctx, block, value, bits))
        else:
            isel._isel_reg_op(ctx, operation, op.OP_val, value)
        _address(ctx, operation, op.OP_ptr, pointer)
        state = add_state_res(operation, op.RES_state)
        old = add_reg_res(operation, op.RES_dst)
        if kind != "xchg":
            add_reg_res(operation, op.RES_EFLAGS)
    isel_map_state(ctx, rmw, state)
    isel_map_value(ctx, rmw, old)
    return state, old


def _negate(ctx: X86ISel, block: Block, value: Value, bits: int) -> Value:
    """`-value`, whose low `bits` are those of the narrower negation."""
    op = insn.I_NEG64r if bits == 64 else insn.I_NEG32r
    negation = new_mi_operation(op, block)
    isel._isel_reg_op(ctx, negation, op.OP_src1, value)
    result = add_reg_res(negation, op.RES_dst)
    add_reg_res(negation, op.RES_EFLAGS)
    return result


def _locked(
    ctx: X86ISel,
    rmw: Operation,
    kind: str,
    bits: int,
    pointer: Value,
    value: Value,
    input_state: Value,
    *,
    incdec: bool,
) -> tuple[Value, Value]:
    """The LOCK form of `kind` on memory, and its state and flags: INC or
    DEC for a step of one where `incdec` and the policy allow, which leave
    CF alone."""
    if incdec and ctx.policy.use_inc_dec and kind in ("add", "sub"):
        step = g.int_constant(value)
        if step is not None and kind == "sub":
            step = -step
        step = None if step is None else step % (1 << bits)
        if step in (1, (1 << bits) - 1):
            op = _INCREMENTS[bits] if step == 1 else _DECREMENTS[bits]
            operation = new_mi_operation(op, isel_parent(ctx, rmw))
            isel._isel_state_op(ctx, operation, op.OP_state, input_state)
            _address(ctx, operation, op.OP_dst, pointer)
            return add_state_res(operation, op.RES_state), add_reg_res(
                operation, op.RES_EFLAGS
            )
    register_form, immediate_form = insn.LOCKED_MEMORY_FORMS[kind, bits]
    immediate = (
        isel._match_arithmetic_immediate(value)
        if bits >= 32
        else isel._match_immediate(value, bits)
    )
    if immediate is not None:
        op = immediate_form
        properties = op.properties_type(src2=immediate)
    else:
        op = register_form
        properties = op.properties_type()
    operation = new_mi_operation(op, isel_parent(ctx, rmw), properties)
    isel._isel_state_op(ctx, operation, op.OP_state, input_state)
    if immediate is None:
        isel._isel_reg_op(ctx, operation, op.OP_src2, value)
    _address(ctx, operation, op.OP_dst, pointer)
    state = add_state_res(operation, op.RES_state)
    return state, add_reg_res(operation, op.RES_EFLAGS)


_INCREMENTS = {
    8: insn.I_LOCK_INC8m,
    16: insn.I_LOCK_INC16m,
    32: insn.I_LOCK_INC32m,
    64: insn.I_LOCK_INC64m,
}
_DECREMENTS = {
    8: insn.I_LOCK_DEC8m,
    16: insn.I_LOCK_DEC16m,
    32: insn.I_LOCK_DEC32m,
    64: insn.I_LOCK_DEC64m,
}
# The conditions that read CF, which INC and DEC leave alone.
_CARRY_READERS = frozenset(
    (CCODE.BELOW, CCODE.ABOVE_EQUAL, CCODE.BELOW_EQUAL, CCODE.ABOVE)
)
_FLAG_TEST_NAME = re.compile(
    r"llvm\.x86\.atomic\.(add|sub|and|or|xor)\.cc\.i(8|16|32|64)"
)


def is_atomic_flag_test(name: str) -> bool:
    return _FLAG_TEST_NAME.fullmatch(name) is not None


def select_atomic_flag_test(ctx: X86ISel, call: Operation) -> tuple[Value, Value]:
    """`llvm.x86.atomic.add.cc.iN(ptr, iN value, i32 cond)` and its sub,
    and, or and xor: the LOCK form of the operation on memory and SETcc of
    `cond`, an X86::CondCode, on its flags, as an i8 0 or 1."""
    known = ctx.state_map.get(call)
    if isinstance(known, Value):
        byte = ctx.value_map.get(g.result_value(call))
        assert isinstance(byte, Value)
        return known, byte
    name = call.props(BuiltinCallProperties).callee_name
    match = _FLAG_TEST_NAME.fullmatch(name)
    assert match is not None
    kind, bits = match.group(1), int(match.group(2))
    arguments = g.call_arguments(call)
    function_type = g.call_properties(call).function_type
    condition = g.int_constant(arguments[2]) if len(arguments) == 3 else None
    if (
        condition is None
        or not 0 <= condition < 16
        or not isinstance(g.value_type(arguments[0]), PointerType)
        or g.value_type(arguments[1]) != IntegerType(bits)
        or function_type.return_type != IntegerType(8)
    ):
        raise ValueError(f"Invalid atomic flag test {name}")
    cond = CCODE(condition)
    state, flags = _locked(
        ctx,
        call,
        kind,
        bits,
        arguments[0],
        arguments[1],
        isel._state_input(ctx, call),
        incdec=cond not in _CARRY_READERS,
    )
    byte = isel._setcc(ctx, isel_parent(ctx, call), flags, cond)
    isel_map_state(ctx, call, state)
    isel_map_value(ctx, call, byte)
    return state, byte


def select_seq_cst_store(ctx: X86ISel, store: Operation) -> Value | None:
    """A `seq_cst` store of an integer or pointer as XCHG, whose implicit
    lock keeps later loads behind it; None for any other store."""
    if (
        store.props(MemoryAccessProperties).ordering
        is not AtomicOrdering.SEQUENTIALLY_CONSISTENT
    ):
        return None
    value, pointer = g.data_inputs(store)
    typ = g.value_type(value)
    if not isinstance(typ, (IntegerType, PointerType)):
        # Floating-point and vector stores raise where they are selected.
        return None
    bits = atomic_bits(typ, "a seq_cst store")
    op = insn.ATOMIC_XCHG_FORMS[bits]
    operation = new_mi_operation(op, isel_parent(ctx, store))
    isel._isel_state_op(ctx, operation, op.OP_state, isel._state_input(ctx, store))
    isel._isel_reg_op(ctx, operation, op.OP_val, value)
    _address(ctx, operation, op.OP_ptr, pointer)
    state = add_state_res(operation, op.RES_state)
    add_reg_res(operation, op.RES_dst)
    isel_map_state(ctx, store, state)
    return state


# The locked bit tests of `llvm.x86.atomic.{bts,btr,btc}.rm`, by operation
# and width: the immediate and the register form.
_BIT_TESTS: dict[tuple[str, int], tuple[MIOperationName, MIOperationName]] = {
    (kind, bits): (
        getattr(insn, f"I_LOCK_{kind.upper()}{bits}m"),
        getattr(insn, f"I_LOCK_{kind.upper()}_RM{bits}rm"),
    )
    for kind in ("bts", "btr", "btc")
    for bits in (16, 32, 64)
}
_BIT_TEST_NAME = re.compile(r"llvm\.x86\.atomic\.(bts|btr|btc)\.rm\.i(16|32|64)")


def is_atomic_bit_test(name: str) -> bool:
    """Whether `name` is one of the `.rm` bit tests `select_atomic_bit_test()`
    selects; lower_generic.py makes the others of them."""
    return _BIT_TEST_NAME.fullmatch(name) is not None


def select_atomic_bit_test(ctx: X86ISel, call: Operation) -> tuple[Value, Value]:
    """`llvm.x86.atomic.bts.rm.iN(ptr, iN position)` and its btr and btc:
    LOCK BTS, BTR or BTC of the bit at `position` in memory, and its old
    value, CF, as an i8 0 or 1. A constant position below the width is the
    immediate form; any other one is the register form, which addresses
    bits beyond the word as the instruction does."""
    known = ctx.state_map.get(call)
    if isinstance(known, Value):
        old = ctx.value_map.get(g.result_value(call))
        assert isinstance(old, Value)
        return known, old
    name = call.props(BuiltinCallProperties).callee_name
    match = _BIT_TEST_NAME.fullmatch(name)
    assert match is not None
    kind, bits = match.group(1), int(match.group(2))
    arguments = g.call_arguments(call)
    function_type = g.call_properties(call).function_type
    if (
        len(arguments) != 2
        or not isinstance(g.value_type(arguments[0]), PointerType)
        or g.value_type(arguments[1]) != IntegerType(bits)
        or function_type.return_type != IntegerType(8)
    ):
        raise ValueError(f"Invalid atomic bit test {name}")
    pointer, position = arguments
    immediate_form, register_form = _BIT_TESTS[kind, bits]
    constant = g.int_constant(position)
    block = isel_parent(ctx, call)
    immediate = constant is not None and 0 <= constant < bits
    if immediate:
        op = immediate_form
        operation = new_mi_operation(op, block, op.properties_type(src2=constant))
    else:
        op = register_form
        operation = new_mi_operation(op, block)
    isel._isel_state_op(ctx, operation, op.OP_state, isel._state_input(ctx, call))
    if not immediate:
        isel._isel_reg_op(ctx, operation, op.OP_src2, position)
    _address(ctx, operation, op.OP_src1, pointer)
    state = add_state_res(operation, op.RES_state)
    flags = add_reg_res(operation, op.RES_EFLAGS)
    old = isel._setcc(ctx, block, flags, CCODE.BELOW)
    isel_map_state(ctx, call, state)
    isel_map_value(ctx, call, old)
    return state, old
