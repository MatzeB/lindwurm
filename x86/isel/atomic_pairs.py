"""Atomic accesses of 128 bits as CMPXCHG16B, before wide integers are split
into i64 limbs (isel/wide_integers.py), which leaves atomic accesses whole.

`R_CMPXCHG_PAIR` makes a `cmpxchg` of i128 the compare-exchange of its two
halves, low first, which selection makes LOCK CMPXCHG16B with the expected
value in RDX:RAX and the new one in RCX:RBX:

    %pair = cmpxchg ptr %p, i128 %e, i128 %n seq_cst seq_cst

becomes

    %r = x86.cmpxchg_pair %p, extract(%e, 0), extract(%e, 1),
         extract(%n, 0), extract(%n, 1)        ; {i64, i64, i1}
    %old = join_integers(extractvalue %r, 0, extractvalue %r, 1)

and the `extractvalue`s of `%pair` read `%old` and `extractvalue %r, 2`.

An atomic load of i128 is the aligned 16-byte vector load where AVX makes
that atomic, as LLVM has it; otherwise it is the compare-exchange of zero
with zero, which returns the value and stores it back unchanged only where
it is zero. An atomic store is the aligned vector store with AVX, a fence
after it where it is `seq_cst`; otherwise an `atomicrmw xchg` whose result
nothing reads, which isel/atomic_expand.py makes a compare-exchange loop,
as it does every other RMW of i128 (`atomic_widths()`).

CMPXCHG16B needs the CX16 feature, which x86-64 before x86-64-v2 does not
promise, and 16-byte alignment, without which it faults: either missing,
these accesses raise, where LLVM calls libatomic's `__atomic_*_16`.
"""

from __future__ import annotations

from functools import partial
from math import gcd

from ir.ir import Block, BlockEdgeOperand, Operation, OpOperand, Value
from ir.mutate import invalidate_operation, remove_block_argument, replace_uses_with
from isel import matchers as g
from isel.generic_build import (
    build_iconst,
    build_poison,
    build_value,
    build_values,
    function_of,
)
from isel.generic_ext_ops import I_ExtractInteger, I_JoinIntegers, I_PtrAdd
from isel.generic_ops import (
    AtomicCmpXchgProperties,
    AtomicRMWProperties,
    FenceProperties,
    I_AtomicCmpXchg,
    I_AtomicRMW,
    I_ExtractElement,
    I_ExtractValue,
    I_Fence,
    I_InsertElement,
    I_Load,
    I_Store,
    IndicesProperties,
    LLVMValueType,
    LoadProperties,
    StoreProperties,
    piece_properties,
)
from isel.rewrite import RewriteContext, RewriteRule
from llvm_ir.instructions import AtomicOrdering
from llvm_ir.types import IntegerType, StructType, VectorType, typ_i1
from mir.mifunction import MIFunction
from mir.mioperation import MIOperationProperties
from mir.mistate import input_state, state_operand, state_result, type_state

from ..gen.features import X86Feature
from ..generic_ops import I_CmpXchgPair
from ..policy import X86Policy

_I64 = IntegerType(64)
_I128 = IntegerType(128)
_HALVES = VectorType(_I64, 2)
_PAIR = StructType((_I64, _I64, typ_i1))
_CAS_RESULT = StructType((_I128, typ_i1))


def atomic_widths(policy: X86Policy) -> frozenset[int]:
    """The widths with a compare-exchange: 8 to 64 bits, and 128 with CX16."""
    widths = frozenset((8, 16, 32, 64))
    if X86Feature.FeatureCX16 in policy.features:
        return widths | {128}
    return widths


def _require(policy: X86Policy, align: int, what: str) -> None:
    if X86Feature.FeatureCX16 not in policy.features:
        raise ValueError(
            f"Unsupported {what} of i128: CMPXCHG16B needs the cx16 feature "
            "(x86-64-v2), libatomic calls are not made"
        )
    # Without an alignment, `cmpxchg` and `atomicrmw` have their size's.
    if align and align < 16:
        raise ValueError(
            f"Unsupported {what} of i128 aligned to {align}: CMPXCHG16B needs 16"
        )


def _half(block: Block, value: Value, index: int) -> Value:
    return build_value(
        block, I_ExtractInteger, _I64, (value,), IndicesProperties((index,))
    )


def _join(block: Block, low: Value, high: Value) -> Value:
    return build_value(
        block, I_JoinIntegers, _I128, (low, high), MIOperationProperties()
    )


def _member(block: Block, aggregate: Value, index: int) -> Value:
    typ = _PAIR.contained_types[index]
    return build_value(
        block, I_ExtractValue, typ, (aggregate,), IndicesProperties((index,))
    )


def _exchange(
    where: Operation,
    pointer: Value,
    expected: tuple[Value, Value],
    new: tuple[Value, Value],
    properties: AtomicCmpXchgProperties,
) -> tuple[Value, Value, Value]:
    """The old value, success and state of the compare-exchange of 128 bits
    in place of `where`."""
    block = where.block
    pair, state = build_values(
        block,
        I_CmpXchgPair,
        (_PAIR, type_state),
        (pointer, *expected, *new, state_operand(where).value),
        properties,
    )
    old = _join(block, _member(block, pair, 0), _member(block, pair, 1))
    return old, _member(block, pair, 2), state


def _store_cas_result(operation: Operation, parts: tuple[Value, Value]) -> None:
    properties = operation.props(StoreProperties)
    if properties.volatile or properties.ordering is not None:
        raise ValueError("Cannot split a volatile or atomic cmpxchg result store")
    block = operation.block
    function = function_of(operation)
    layout = function.data_layout
    _, pointer = g.data_inputs(operation)
    state = input_state(operation)
    alignment = properties.align or layout.abi_alignment(_CAS_RESULT)
    for value, offset in zip(
        parts, layout.struct_layout(_CAS_RESULT).field_offsets, strict=True
    ):
        address = pointer
        if offset:
            address = build_value(
                block,
                I_PtrAdd,
                g.value_type(pointer),
                (pointer, build_iconst(function, _I64, offset)),
                MIOperationProperties(),
            )
        (state,) = build_values(
            block,
            I_Store,
            (type_state,),
            (value, address, state),
            piece_properties(I_Store, operation, align=gcd(alignment, offset)),
        )
    replace_uses_with(state_result(operation), state)
    invalidate_operation(operation)


def _replace_cas_readers(
    value: Value, parts: tuple[Value, Value], old_arguments: set[Value] | None = None
) -> None:
    for use in tuple(value.uses):
        if isinstance(use, BlockEdgeOperand):
            if (
                old_arguments is not None
                and use.owner.dest.arguments[use.number] in old_arguments
            ):
                # The edge's aggregate argument will be removed once its
                # scalar operands have been wired.
                continue
        elif isinstance(use, OpOperand):
            reader = use.owner
            if reader.name is I_ExtractValue:
                (index,) = reader.props(IndicesProperties).indices
                replace_uses_with(reader.results[0], parts[index])
                invalidate_operation(reader)
                continue
            if reader.name is I_Store and use.number == 0:
                _store_cas_result(reader, parts)
                continue
        raise ValueError("Unsupported use of a whole i128 cmpxchg result")


def split_cmpxchg_arguments(function: MIFunction) -> bool:
    """Give a PHI of a cmpxchg result separate old-value and success arguments."""
    arguments = {
        argument: (
            block.add_argument(LLVMValueType(_I128)),
            block.add_argument(LLVMValueType(typ_i1)),
        )
        for block in function.blocks[1:-1]
        for argument in tuple(block.arguments[1:])
        if g.value_type(argument) == _CAS_RESULT
    }
    if not arguments:
        return False
    for argument in arguments:
        block = argument.owner
        assert isinstance(block, Block)
        for edge in block.ins:
            incoming = edge.operands[argument.number].value
            if incoming in arguments:
                parts = arguments[incoming]
            else:
                parts = tuple(
                    build_value(
                        edge.source,
                        I_ExtractValue,
                        typ,
                        (incoming,),
                        IndicesProperties((index,)),
                    )
                    for index, typ in enumerate(_CAS_RESULT.contained_types)
                )
            for part in parts:
                edge.add_operand(part)
    old = set(arguments)
    for argument, parts in arguments.items():
        _replace_cas_readers(argument, parts, old)
    for argument in arguments:
        remove_block_argument(argument)
    return True


def lower_cmpxchg_pair(
    _ctx: RewriteContext, cmpxchg: Operation, policy: X86Policy
) -> bool:
    """A `cmpxchg` of i128 as `x86.cmpxchg_pair` of its halves."""
    result_type = g.value_type(cmpxchg.results[0])
    assert isinstance(result_type, StructType)
    if result_type.contained_types[0] != _I128:
        return False
    properties = cmpxchg.props(AtomicCmpXchgProperties)
    _require(policy, properties.align, "cmpxchg")
    block = cmpxchg.block
    pointer, expected, new = g.data_inputs(cmpxchg)
    old, success, state = _exchange(
        cmpxchg,
        pointer,
        (_half(block, expected, 0), _half(block, expected, 1)),
        (_half(block, new, 0), _half(block, new, 1)),
        AtomicCmpXchgProperties(
            align=properties.align,
            volatile=properties.volatile,
            sync_scope=properties.sync_scope,
            success_ordering=properties.success_ordering,
            failure_ordering=properties.failure_ordering,
            weak=properties.weak,
        ),
    )
    _replace_cas_readers(cmpxchg.results[0], (old, success))
    replace_uses_with(state_result(cmpxchg), state)
    invalidate_operation(cmpxchg)
    return True


def _vector_atomic(policy: X86Policy) -> bool:
    """Whether an aligned 16-byte vector access is atomic: with AVX, as Intel
    and AMD document and LLVM relies on."""
    return X86Feature.FeatureAVX in policy.features


def lower_atomic_load_pair(
    _ctx: RewriteContext, load: Operation, policy: X86Policy
) -> bool:
    """An atomic load of i128: a vector load, or a compare-exchange."""
    properties = load.props(LoadProperties)
    if properties.ordering is None or g.value_type(load.results[0]) != _I128:
        return False
    _require(policy, properties.align, "atomic load")
    block = load.block
    function = function_of(block)
    (pointer,) = g.data_inputs(load)
    if _vector_atomic(policy):
        # Volatile keeps it one access, and in the state chain.
        vector, state = build_values(
            block,
            I_Load,
            (_HALVES, type_state),
            (pointer, state_operand(load).value),
            LoadProperties(align=properties.align, volatile=True),
        )
        old = _join(
            block,
            *(
                build_value(
                    block,
                    I_ExtractElement,
                    _I64,
                    (vector, build_iconst(function, _I64, index)),
                    MIOperationProperties(),
                )
                for index in range(2)
            ),
        )
    else:
        ordering = properties.ordering
        if ordering is AtomicOrdering.UNORDERED:
            ordering = AtomicOrdering.MONOTONIC
        zero = build_iconst(function, _I64, 0)
        old, _success, state = _exchange(
            load,
            pointer,
            (zero, zero),
            (zero, zero),
            AtomicCmpXchgProperties(
                align=properties.align,
                volatile=properties.volatile,
                sync_scope=properties.sync_scope,
                success_ordering=ordering,
                failure_ordering=ordering,
            ),
        )
    replace_uses_with(load.results[0], old)
    replace_uses_with(state_result(load), state)
    invalidate_operation(load)
    return True


def lower_atomic_store_pair(
    _ctx: RewriteContext, store: Operation, policy: X86Policy
) -> bool:
    """An atomic store of i128: a vector store, or an exchange."""
    properties = store.props(StoreProperties)
    value, pointer = g.data_inputs(store)
    if properties.ordering is None or g.value_type(value) != _I128:
        return False
    _require(policy, properties.align, "atomic store")
    block = store.block
    function = function_of(block)
    ordering = properties.ordering
    if _vector_atomic(policy):
        vector = build_poison(function, _HALVES)
        for index in range(2):
            vector = build_value(
                block,
                I_InsertElement,
                _HALVES,
                (
                    vector,
                    _half(block, value, index),
                    build_iconst(function, _I64, index),
                ),
                MIOperationProperties(),
            )
        (state,) = build_values(
            block,
            I_Store,
            (type_state,),
            (vector, pointer, state_operand(store).value),
            StoreProperties(align=properties.align, volatile=True),
        )
        if ordering is AtomicOrdering.SEQUENTIALLY_CONSISTENT:
            (state,) = build_values(
                block,
                I_Fence,
                (type_state,),
                (state,),
                FenceProperties(ordering, properties.sync_scope),
            )
    else:
        if ordering is AtomicOrdering.UNORDERED:
            ordering = AtomicOrdering.MONOTONIC
        _old, state = build_values(
            block,
            I_AtomicRMW,
            (_I128, type_state),
            (pointer, value, state_operand(store).value),
            AtomicRMWProperties(
                operation="xchg",
                ordering=ordering,
                align=properties.align,
                volatile=properties.volatile,
                sync_scope=properties.sync_scope,
            ),
        )
    replace_uses_with(state_result(store), state)
    invalidate_operation(store)
    return True


def atomic_pair_rules(policy: X86Policy) -> tuple[RewriteRule[RewriteContext], ...]:
    return (
        RewriteRule(
            partial(lower_cmpxchg_pair, policy=policy), operations=(I_AtomicCmpXchg,)
        ),
        RewriteRule(
            partial(lower_atomic_load_pair, policy=policy), operations=(I_Load,)
        ),
        RewriteRule(
            partial(lower_atomic_store_pair, policy=policy), operations=(I_Store,)
        ),
    )
