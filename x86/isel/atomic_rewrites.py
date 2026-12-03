"""Rewrite atomic read-modify-writes whose old value is only tested into
x86's locked instructions that test it, as LLVM's X86 lowering does
(`X86TargetLowering::shouldExpandLogicAtomicRMWInIR()`), before the
compare-exchange expansion of isel/atomic_expand.py sees them.

`R_ATOMIC_BIT_TEST` takes an `or`, `and` or `xor` of 16 to 64 bits that sets,
clears or flips one bit and whose old value is read only for that bit:

    %old = atomicrmw or ptr %p, i32 16 seq_cst
    %bit = and i32 %old, 16
    %set = icmp ne i32 %bit, 0

becomes `llvm.x86.atomic.bts.rm.i32(ptr %p, i32 4)`, `lock bts $4, (p)`,
whose CF is the old bit: `%set` compares the i8 it returns with zero, and
another reader of `%bit` reads `zext(bit) << 4`. The bit is a constant
(a power of two for `or`/`xor`, one clear bit for `and`) or `shl 1, %n`
(`xor` of that with -1 for `and`); the position is then `%n` masked to the
width, as `shl` is poison beyond it and the register form of BT would
address other words. An `and` of the old value with the same bit is the
only reader allowed: anything else needs the whole old value, and the
expansion's loop.

`R_ATOMIC_SIGN_XOR`, tried first, makes an `xor` of the sign bit whose old
value is read an `add` of it, which is the same operation and LOCK XADD,
as LLVM's `shouldExpandLogicAtomicRMWInIR()` prefers it to BTC and to the
loop.

`R_LOWER_ATOMIC_BIT_TEST_VALUES` makes the intrinsics that return the bit
in place, `llvm.x86.atomic.bts.iN(ptr, i8 k)` and its btr and btc, the
`.rm` form shifted back: x86/isel/_isel_atomics.py selects only those.
"""

from __future__ import annotations

from collections.abc import Sequence
from dataclasses import replace

from ir.ir import Operation, OpOperand, Value
from ir.mutate import invalidate_operation, replace_uses_with
from isel import generic_ops as ops
from isel import matchers as g
from isel.calls import build_call, build_call_properties
from isel.generic_build import build_constant, build_iconst, build_value, function_of
from isel.generic_ops import (
    AtomicRMWProperties,
    BinOpProperties,
    BuiltinCallProperties,
    CastProperties,
    CompareProperties,
)
from isel.rewrite import RewriteContext, RewriteRule
from isel.rewrite_utils import declare_function
from llvm_ir.instructions import Predicate
from llvm_ir.types import FunctionType, IntegerType, Type
from mir.mistate import state_operand, state_result, type_state

# The bit test of each read-modify-write.
_BIT_TESTS = {"or": "bts", "and": "btr", "xor": "btc"}
_BIT_TEST_WIDTHS = (16, 32, 64)
_I8 = IntegerType(8)


def _atomic_call(
    where: Operation,
    name: str,
    return_type: Type,
    arguments: Sequence[Value],
    types: Sequence[Type],
) -> tuple[Value, Value]:
    """The result and state of a call of the intrinsic `name` in the block of
    `where`, in its place in the state chain."""
    block = where.block
    function = function_of(block)
    function_type = FunctionType(return_type, tuple(types), False)
    target = build_constant(function, declare_function(function, name, function_type))
    call = build_call(
        block,
        return_type,
        (target, *arguments),
        build_call_properties(
            ops.I_Call,
            {"function_type": function_type, "num_arguments": len(arguments)},
        ),
    )
    call.add_operand(state_operand(where).value)
    state = call.add_result(type_state)
    return call.results[0], state


def _single_bit(
    kind: str, value: Value, bits: int
) -> tuple[int | Value, int | Value] | None:
    """The position of the one bit `value` sets or flips (`or`, `xor`) or
    clears (`and`), and the mask of that bit, each a constant or a value."""
    mask = (1 << bits) - 1
    constant = g.int_constant(value)
    if constant is not None:
        changed = constant & mask if kind != "and" else ~constant & mask
        if changed.bit_count() != 1:
            return None
        return changed.bit_length() - 1, changed
    if kind == "and":
        if not g.matches(value, ops.I_Xor):
            return None
        first, second = g.input_value(value, 0), g.input_value(value, 1)
        if g.int_constant(first) == -1:
            first, second = second, first
        if g.int_constant(second) != -1:
            return None
        value = first
    if g.matches(value, ops.I_Shl) and g.int_constant(g.input_value(value, 0)) == 1:
        return g.input_value(value, 1), value
    return None


def _is_mask(value: Value, mask: int | Value, bits: int) -> bool:
    if isinstance(mask, int):
        constant = g.int_constant(value)
        return constant is not None and constant & ((1 << bits) - 1) == mask
    return value is mask


def _bit_readers(old: Value, mask: int | Value, bits: int) -> list[Operation] | None:
    """The `and`s of `old` with `mask`, if they are all that reads it."""
    readers: list[Operation] = []
    for use in old.uses:
        if not isinstance(use, OpOperand) or use.owner.name is not ops.I_And:
            return None
        reader = use.owner
        first, second = reader.operands[0].value, reader.operands[1].value
        other = second if first is old else first
        if other is old or not _is_mask(other, mask, bits):
            return None
        readers.append(reader)
    return readers or None


def _zero_tests(value: Value) -> list[Operation]:
    """The `icmp eq/ne value, 0` among the readers of `value`."""
    tests = []
    for use in value.uses:
        if not isinstance(use, OpOperand):
            continue
        test = use.owner
        if (
            test.name is ops.I_ICmp
            and test.operands[0].value is value
            and test.props(CompareProperties).pred in (Predicate.EQ, Predicate.NE)
            and g.int_constant(test.operands[1].value) == 0
        ):
            tests.append(test)
    return tests


def rewrite_atomic_bit_test(_ctx: RewriteContext, rmw: Operation) -> bool:
    """Make a single-bit `or`/`and`/`xor` whose old value is read only for
    that bit a locked bit test."""
    properties = rmw.props(AtomicRMWProperties)
    kind = properties.operation
    typ = g.value_type(rmw.results[0])
    if (
        kind not in _BIT_TESTS
        or properties.elementwise
        or not isinstance(typ, IntegerType)
        or typ.bits not in _BIT_TEST_WIDTHS
    ):
        return False
    pointer, value = g.data_inputs(rmw)
    single = _single_bit(kind, value, typ.bits)
    if single is None:
        return False
    position, mask = single
    readers = _bit_readers(rmw.results[0], mask, typ.bits)
    if readers is None:
        return False
    block = rmw.block
    function = function_of(block)
    if isinstance(position, int):
        index = build_iconst(function, typ, position)
    else:
        index = build_value(
            block,
            ops.I_And,
            typ,
            (position, build_iconst(function, typ, typ.bits - 1)),
            BinOpProperties(),
        )
    bit, state = _atomic_call(
        rmw,
        f"llvm.x86.atomic.{_BIT_TESTS[kind]}.rm.i{typ.bits}",
        _I8,
        (pointer, index),
        (g.value_type(pointer), typ),
    )
    zero = build_iconst(function, _I8, 0)
    for reader in readers:
        result = reader.results[0]
        for test in _zero_tests(result):
            test.operands[0].set(bit)
            test.operands[1].set(zero)
        if result.uses:
            replace_uses_with(result, _bit_value(reader, bit, index, typ))
        invalidate_operation(reader)
    replace_uses_with(state_result(rmw), state)
    invalidate_operation(rmw)
    return True


def _bit_value(where: Operation, bit: Value, index: Value, typ: IntegerType) -> Value:
    """`zext(bit) << index`: the old bit in its place."""
    block = where.block
    extended = build_value(block, ops.I_ZExt, typ, (bit,), CastProperties())
    return build_value(block, ops.I_Shl, typ, (extended, index), BinOpProperties())


def rewrite_atomic_sign_xor(_ctx: RewriteContext, rmw: Operation) -> bool:
    """`atomicrmw xor` of the sign bit, the old value read, as `add`."""
    properties = rmw.props(AtomicRMWProperties)
    typ = g.value_type(rmw.results[0])
    constant = g.int_constant(g.data_inputs(rmw)[1])
    if (
        properties.operation != "xor"
        or properties.elementwise
        or not isinstance(typ, IntegerType)
        or constant is None
        or constant & ((1 << typ.bits) - 1) != 1 << (typ.bits - 1)
        or not rmw.results[0].uses
    ):
        return False
    rmw.properties = replace(properties, operation="add")
    return True


R_ATOMIC_SIGN_XOR = RewriteRule(rewrite_atomic_sign_xor, operations=(ops.I_AtomicRMW,))
R_ATOMIC_BIT_TEST = RewriteRule(rewrite_atomic_bit_test, operations=(ops.I_AtomicRMW,))

_BIT_TEST_VALUES = tuple(
    f"llvm.x86.atomic.{kind}.i{bits}"
    for kind in _BIT_TESTS.values()
    for bits in _BIT_TEST_WIDTHS
)


def lower_atomic_bit_test_value(_ctx: RewriteContext, call: Operation) -> bool:
    """`llvm.x86.atomic.bts.iN(ptr, i8 k)` as `zext(bts.rm(ptr, k)) << k`."""
    name = call.props(BuiltinCallProperties).callee_name
    typ = g.call_properties(call).function_type.return_type
    arguments = g.call_arguments(call)
    position = g.int_constant(arguments[1]) if len(arguments) == 2 else None
    if (
        not isinstance(typ, IntegerType)
        or position is None
        or not 0 <= position < typ.bits
        or g.value_type(arguments[1]) != _I8
        or g.call_properties(call).bundles
    ):
        raise ValueError(f"Invalid {name}")
    index = build_iconst(function_of(call), typ, position)
    bit, state = _atomic_call(
        call,
        name.replace(f".i{typ.bits}", f".rm.i{typ.bits}"),
        _I8,
        (arguments[0], index),
        (g.value_type(arguments[0]), typ),
    )
    replace_uses_with(call.results[0], _bit_value(call, bit, index, typ))
    replace_uses_with(state_result(call), state)
    invalidate_operation(call)
    return True


R_LOWER_ATOMIC_BIT_TEST_VALUES = RewriteRule(
    lower_atomic_bit_test_value, callees=_BIT_TEST_VALUES
)
