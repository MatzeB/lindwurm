"""Values that cross a function boundary in several registers, one value for
each register (`split_aarch64_boundaries()`).

LLVM passes each leaf of a struct or array argument or result on its own and
an i128 as two i64 halves, low first; `abi_groups()` says which, in the
groups AAPCS64 places together (`_locations()` in aarch64/leaf.py):

    i64, ptr, i8            one register or stack slot each
    i128                    a pair: an even register first on Linux, or 16
                            aligned bytes of stack, never split
    [2 x i64], [2 x i128]   a block: consecutive registers, or all on the
                            stack, which closes the registers to later ones
    [2 x i32], { i64, i64 } two leaves, placed one by one: an array of
                            integers of up to 32 bits is no block

The pass runs before `split_aggregates()` and wide integer lowering: the
entry and exit take one argument for each register, calls one operand and
one result. An `insertvalue` chain or a join of limbs rebuilds the whole
value where it arrives, `extractvalue`, truncations and shifts take it apart
where it leaves, and the passes after connect the parts to their leaves.
A call keeps its LLVM function type, from which its locations follow.
"""

from __future__ import annotations

from dataclasses import dataclass, replace
from enum import Enum, auto

from ir.ir import Block, Operation, Value
from ir.mutate import invalidate_operation, remove_block_argument, replace_uses_with
from isel import generic_ops as ops
from isel import matchers as g
from isel.aggregates import leaves
from isel.generic_build import (
    build,
    build_iconst,
    build_poison,
    build_value,
    function_of,
)
from isel.generic_ext_ops import I_JoinIntegers
from isel.generic_ops import (
    BinOpProperties,
    CastProperties,
    IndicesProperties,
    LLVMValueType,
)
from isel.generic_print import type_text
from llvm_ir.data_layout import DataLayout
from llvm_ir.types import (
    ArrayType,
    IntegerType,
    PointerType,
    StructType,
    Type,
)
from mir.mifunction import MIFunction, inherit_value_name
from mir.mioperation import MIOperationName, MIOperationProperties
from mir.mistate import type_state
from passes.refusal import RefusedInputError

_I64 = IntegerType(64)
_I128 = IntegerType(128)


class GroupKind(Enum):
    SINGLE = auto()
    PAIR = auto()
    BLOCK = auto()


@dataclass(frozen=True, slots=True)
class AbiGroup:
    """Parts AAPCS64 places together, in the order they are passed."""

    kind: GroupKind
    parts: tuple[Type, ...]
    # The alignment of the first part on the stack, of an i128 16.
    stack_align: int = 8


def _scalar(typ: Type) -> bool:
    return (isinstance(typ, IntegerType) and typ.bits <= 64) or (
        isinstance(typ, PointerType) and typ.address_space_id == 0
    )


def _leaves(typ: Type) -> list[Type]:
    if isinstance(typ, StructType):
        return [leaf for member in typ.element_types for leaf in _leaves(member)]
    if isinstance(typ, ArrayType):
        return _leaves(typ.element_type) * typ.num_elements
    return [typ]


def abi_groups(name: str, typ: Type) -> list[AbiGroup]:
    """The groups `typ` is passed in, or a refusal for a type no integer
    register holds."""
    if _scalar(typ):
        return [AbiGroup(GroupKind.SINGLE, (typ,))]
    if typ == _I128:
        return [AbiGroup(GroupKind.PAIR, (_I64, _I64), 16)]
    if isinstance(typ, (StructType, ArrayType)):
        members = _leaves(typ)
        # LLVM keeps the leaves of an array of one type of 64 or 128 bits
        # together, as integers of up to 32 bits are not
        # (functionArgumentNeedsConsecutiveRegisters).
        if (
            isinstance(typ, ArrayType)
            and members
            and all(m == members[0] for m in members)
        ):
            first = members[0]
            if first == _I128:
                return [AbiGroup(GroupKind.BLOCK, (_I64, _I64) * len(members), 16)]
            if isinstance(first, PointerType) or (
                isinstance(first, IntegerType) and 32 < first.bits <= 64
            ):
                return [AbiGroup(GroupKind.BLOCK, tuple(members))]
        return [group for m in members for group in abi_groups(name, m)]
    raise RefusedInputError(f"@{name}: unsupported ABI type {type_text(typ)}")


def abi_parts(name: str, typ: Type) -> list[Type]:
    """The parts of `typ`, one for each register or stack slot."""
    return [part for group in abi_groups(name, typ) for part in group.parts]


def _splits(typ: Type) -> bool:
    return isinstance(typ, (StructType, ArrayType)) or typ == _I128


def _take_apart(block: Block, value: Value, layout: DataLayout) -> list[Value]:
    """The parts of `value`, built in `block`."""
    typ = g.value_type(value)
    if typ == _I128:
        low = build_value(block, ops.I_Trunc, _I64, (value,), CastProperties())
        shift = build_iconst(function_of(block), _I128, 64)
        high_wide = build_value(
            block, ops.I_LShr, _I128, (value, shift), BinOpProperties()
        )
        high = build_value(block, ops.I_Trunc, _I64, (high_wide,), CastProperties())
        return [low, high]
    if not _splits(typ):
        return [value]
    parts: list[Value] = []
    for leaf in leaves(typ, layout):
        member = build_value(
            block,
            ops.I_ExtractValue,
            leaf.typ,
            (value,),
            IndicesProperties(indices=leaf.path),
        )
        parts.extend(_take_apart(block, member, layout))
    return parts


def _put_together(
    block: Block, typ: Type, parts: list[Value], layout: DataLayout
) -> Value:
    """The value of type `typ` with `parts`, which this consumes from the
    front, built in `block`."""
    if typ == _I128:
        low, high = parts.pop(0), parts.pop(0)
        return build_value(
            block, I_JoinIntegers, _I128, (low, high), MIOperationProperties()
        )
    if not _splits(typ):
        return parts.pop(0)
    whole = build_poison(function_of(block), typ)
    for leaf in leaves(typ, layout):
        member = _put_together(block, leaf.typ, parts, layout)
        whole = build_value(
            block,
            ops.I_InsertValue,
            typ,
            (whole, member),
            IndicesProperties(indices=leaf.path),
        )
    return whole


def _split_entry(function: MIFunction, layout: DataLayout) -> None:
    entry = function.entry()
    old = list(entry.arguments[1:])
    if not any(_splits(g.value_type(a)) for a in old):
        return
    for argument in old:
        typ = g.value_type(argument)
        if not _splits(typ):
            new = entry.add_argument(argument.type)
            inherit_value_name(argument, new)
            replace_uses_with(argument, new)
            continue
        parts = [
            entry.add_argument(LLVMValueType(part))
            for part in abi_parts(function.name, typ)
        ]
        whole = _put_together(entry, typ, list(parts), layout)
        replace_uses_with(argument, whole)
    for argument in old:
        remove_block_argument(argument)


def _split_exit(function: MIFunction, layout: DataLayout) -> None:
    exit_block = function.exit()
    old = list(exit_block.arguments[1:])
    if not any(_splits(g.value_type(a)) for a in old):
        return
    for argument in old:
        typ = g.value_type(argument)
        if not _splits(typ):
            exit_block.add_argument(argument.type)
            continue
        parts = abi_parts(function.name, typ)
        if len(parts) > 8:
            raise RefusedInputError(
                f"@{function.name}: unsupported AArch64 return in memory"
            )
        for part in parts:
            exit_block.add_argument(LLVMValueType(part))
    for edge in list(exit_block.ins):
        values = [operand.value for operand in edge.operands[1 : 1 + len(old)]]
        for value in values:
            for part in _take_apart(edge.source, value, layout):
                edge.add_operand(part)
    for argument in old:
        remove_block_argument(argument)


def _split_call(function: MIFunction, call: Operation, layout: DataLayout) -> None:
    props = g.call_properties(call)
    arguments = g.call_arguments(call)
    data = [r for r in call.results if r.type is not type_state]
    fixed = len(tuple(props.function_type.parameter_types))
    if not any(_splits(g.value_type(v)) for v in (*arguments, *data)):
        return
    if any(_splits(g.value_type(v)) for v in arguments[fixed:]):
        raise RefusedInputError(
            f"@{function.name}: unsupported AArch64 variadic argument in parts"
        )
    block = call.block
    assert isinstance(call.name, MIOperationName)
    flat = [part for v in arguments for part in _take_apart(block, v, layout)]
    target = [] if call.name in ops.SPECIAL_CALLS else [call.operands[0].value]
    rest = [o.value for o in call.operands[len(target) + len(arguments) :]]
    new = build(
        block,
        call.name,
        (*target, *flat, *rest),
        replace(props, num_arguments=len(flat)),
    )
    for result in call.results:
        if result.type is type_state:
            replace_uses_with(result, new.add_result(type_state))
            continue
        typ = g.value_type(result)
        if not _splits(typ):
            value = new.add_result(result.type)
            inherit_value_name(result, value)
            replace_uses_with(result, value)
            continue
        parts = [
            new.add_result(LLVMValueType(p)) for p in abi_parts(function.name, typ)
        ]
        if len(parts) > 8:
            raise RefusedInputError(
                f"@{function.name}: unsupported AArch64 return in memory"
            )
        replace_uses_with(result, _put_together(block, typ, parts, layout))
    invalidate_operation(call)


def split_aarch64_boundaries(function: MIFunction) -> None:
    """Give the entry, the exit and the calls of `function` one value for
    each register or stack slot of a value AAPCS64 passes in several."""
    layout = function.data_layout
    _split_entry(function, layout)
    _split_exit(function, layout)
    for block in function.blocks:
        for operation in list(block.operations):
            if operation.name is ops.I_Call:
                _split_call(function, operation, layout)
