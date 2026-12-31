"""Expand the `atomicrmw` operations a target has no instruction for into a
loop of compare-exchanges, as LLVM's AtomicExpandPass does.

`atomic_rmw_rule()` makes the rule for unscheduled generic MIR, keyed on
`g.atomic_rmw`, with the target's `NativeAtomicRMW`, whether it selects
an operation by its spelling, type and whether its old value is read, the
integer widths it has a compare-exchange of, and the widest one a single
load reads atomically. Each other one becomes a
load of the old value and a loop that computes the new value and tries to
exchange it:

    %init = load atomic monotonic %p
    br ^atomicrmw.start(%init)
  ^atomicrmw.start(%loaded):
    %new = <operation> %loaded, %value
    %pair = cmpxchg %p, %loaded, %new <ordering> <failure ordering>
    %old = extractvalue %pair, 0
    br (extractvalue %pair, 1), ^atomicrmw.end, ^atomicrmw.start(%old)

What reads the old value or the state after the operation moves into
`^atomicrmw.end` (`split_after()` of isel/split_block.py), and reads `%old`,
which the loop leaves equal to `%loaded` on success. A width beyond the
target's atomic loads is loaded plainly, as LLVM always does: the
exchange checks what was read, torn or not. The failure ordering
is the strongest one the success ordering allows, as LLVM's
`AtomicCmpXchgInst::getStrongestFailureOrdering()`. The exchange is
predicted to succeed, with the weights of `__builtin_expect`, so that the
retry is the cold path.

A floating-point operation is computed on the bits: the loop carries and
exchanges the integer of its width and casts to compute
(`fadd`/`fsub`; `fmax`/`fmin`, `fmaximum`/`fminimum` and
`fmaximumnum`/`fminimumnum` through `float_minmax()` of isel/expand.py).
`half` and `bfloat`, which a target may have no arithmetic of, are
computed in `float`: the loop converts the loaded bits and rounds the
result back (isel/half_bits.py), and the operand is converted once, in
front of the loop. A floating-point `xchg` needs no loop: it is the `xchg`
of the bits, as LLVM's `shouldCastAtomicRMWIInIR()` has it. Vector operations, and types
the target has no compare-exchange of, are left to raise in selection.

`integer_atomic_float_rule()` makes the rule that turns an atomic load or
store of a floating-point type among those it is given into one of the
integer of its width and a bitcast (for unordered and monotonic ones only
where the target asks), as LLVM's `shouldCastAtomicLoadInIR()`
and `shouldCastAtomicStoreInIR()` have it.
"""

from __future__ import annotations

from collections.abc import Callable
from functools import partial

from analysis.branch_probability import taken_probabilities
from ir.ir import Block, Operation, Value
from ir.mutate import invalidate_operation, replace_uses_with
from isel import generic_ops as ops
from isel import matchers as g
from isel.expand import FLOAT_MINMAX_OPERATIONS, float_minmax
from isel.generic_build import (
    build,
    build_iconst,
    build_value,
    build_values,
    function_of,
)
from isel.generic_ops import (
    AtomicCmpXchgProperties,
    AtomicRMWProperties,
    BinOpProperties,
    BranchProperties,
    CastProperties,
    CompareProperties,
    IndicesProperties,
    LLVMValueType,
    LoadProperties,
    MemoryAccessProperties,
    SelectProperties,
    StoreProperties,
)
from isel.half_bits import HALF_TYPES, from_float, to_float
from isel.rewrite import RewriteContext, RewriteRule
from isel.split_block import split_after
from llvm_ir.instructions import AtomicOrdering, Predicate
from llvm_ir.types import (
    IntegerType,
    StructType,
    Type,
    typ_bfloat,
    typ_double,
    typ_float,
    typ_half,
    typ_i1,
)
from mir.mifunction import set_successor_probabilities
from mir.mioperation import MIOperationName, MIOperationProperties
from mir.mistate import input_state, state_operand, state_result, type_state

# Whether the target selects `atomicrmw <operation>` of a type, the old
# value read or not.
type NativeAtomicRMW = Callable[[str, Type, bool], bool]

# The integer the bits of a floating-point type are exchanged as.
_FLOAT_BITS: dict[Type, IntegerType] = {
    typ_half: IntegerType(16),
    typ_bfloat: IntegerType(16),
    typ_float: IntegerType(32),
    typ_double: IntegerType(64),
}

# The strongest failure ordering of each success ordering.
_FAILURE_ORDERING = {
    AtomicOrdering.MONOTONIC: AtomicOrdering.MONOTONIC,
    AtomicOrdering.ACQUIRE: AtomicOrdering.ACQUIRE,
    AtomicOrdering.RELEASE: AtomicOrdering.MONOTONIC,
    AtomicOrdering.ACQUIRE_RELEASE: AtomicOrdering.ACQUIRE,
    AtomicOrdering.SEQUENTIALLY_CONSISTENT: AtomicOrdering.SEQUENTIALLY_CONSISTENT,
}

# The success and retry weights: clang's `__builtin_expect`, LLVM's
# `-likely-branch-weight` and `-unlikely-branch-weight`.
_LIKELY_WEIGHT = 2000
_UNLIKELY_WEIGHT = 1

_BINARY: dict[str, MIOperationName] = {
    "and": ops.I_And,
    "or": ops.I_Or,
    "xor": ops.I_Xor,
    "add": ops.I_Add,
    "sub": ops.I_Sub,
}
_FLOAT_ARITHMETIC: dict[str, MIOperationName] = {"fadd": ops.I_FAdd, "fsub": ops.I_FSub}
# The comparison of the old value with the operand that chooses the old one.
_MINMAX: dict[str, Predicate] = {
    "max": Predicate.SGT,
    "min": Predicate.SLT,
    "umax": Predicate.UGT,
    "umin": Predicate.ULT,
}
_INTEGER_LOOPS = frozenset(
    (
        *_BINARY,
        "xchg",
        "nand",
        *_MINMAX,
        "uinc_wrap",
        "udec_wrap",
        "usub_cond",
        "usub_sat",
    )
)
_FLOAT_LOOPS = frozenset((*_FLOAT_ARITHMETIC, *FLOAT_MINMAX_OPERATIONS))


def _binary(
    block: Block, name: MIOperationName, typ: Type, a: Value, b: Value
) -> Value:
    return build_value(block, name, typ, (a, b), BinOpProperties())


def _compare(block: Block, predicate: Predicate, a: Value, b: Value) -> Value:
    return build_value(
        block, ops.I_ICmp, typ_i1, (a, b), CompareProperties(pred=predicate)
    )


def _select(block: Block, typ: Type, condition: Value, a: Value, b: Value) -> Value:
    return build_value(block, ops.I_Select, typ, (condition, a, b), SelectProperties())


def _cast(block: Block, typ: Type, value: Value) -> Value:
    return build_value(block, ops.I_BitCast, typ, (value,), CastProperties())


def _frozen(block: Block, value: Value, typ: Type) -> Value:
    """`value` as one choice for all its readers, where it may be undef."""
    if g.int_constant(value) is not None or g.float_constant_bits(value) is not None:
        return value
    return build_value(block, ops.I_Freeze, typ, (value,), MIOperationProperties())


def _integer_operation(
    block: Block, kind: str, typ: IntegerType, old: Value, value: Value
) -> Value:
    """What `atomicrmw <kind>` stores where memory holds `old`."""
    function = function_of(block)
    if kind == "xchg":
        return value
    if kind in _BINARY:
        return _binary(block, _BINARY[kind], typ, old, value)
    if kind == "nand":
        conjunction = _binary(block, ops.I_And, typ, old, value)
        return _binary(
            block, ops.I_Xor, typ, conjunction, build_iconst(function, typ, -1)
        )
    value = _frozen(block, value, typ)
    if kind in _MINMAX:
        keep = _compare(block, _MINMAX[kind], old, value)
        return _select(block, typ, keep, old, value)
    zero = build_iconst(function, typ, 0)
    one = build_iconst(function, typ, 1)
    if kind == "uinc_wrap":
        wraps = _compare(block, Predicate.UGE, old, value)
        return _select(
            block, typ, wraps, zero, _binary(block, ops.I_Add, typ, old, one)
        )
    if kind == "udec_wrap":
        is_zero = _compare(block, Predicate.EQ, old, zero)
        above = _compare(block, Predicate.UGT, old, value)
        wraps = _binary(block, ops.I_Or, typ_i1, is_zero, above)
        return _select(
            block, typ, wraps, value, _binary(block, ops.I_Sub, typ, old, one)
        )
    fits = _compare(block, Predicate.UGE, old, value)
    difference = _binary(block, ops.I_Sub, typ, old, value)
    if kind == "usub_cond":
        return _select(block, typ, fits, difference, old)
    assert kind == "usub_sat"
    return _select(block, typ, fits, difference, zero)


def _float_operation(
    block: Block, kind: str, typ: Type, old: Value, value: Value
) -> Value:
    if kind in _FLOAT_ARITHMETIC:
        return _binary(block, _FLOAT_ARITHMETIC[kind], typ, old, value)
    return float_minmax(block, FLOAT_MINMAX_OPERATIONS[kind], typ, old, value)


def _bits(block: Block, value: Value, bits: IntegerType) -> Value:
    """The bits of the floating-point `value`: those of a constant, the
    integer a bitcast made it of, or its bitcast."""
    constant = g.float_constant_bits(value)
    if constant is not None:
        return build_iconst(function_of(block), bits, constant)
    if g.matches(value, ops.I_BitCast):
        source = g.input_value(value, 0)
        if g.value_type(source) == bits:
            return source
    return _cast(block, bits, value)


def _exchange_bits(rmw: Operation, bits: IntegerType) -> None:
    """A floating-point `xchg` as the `xchg` of the bits of its type."""
    block = rmw.block
    typ = g.value_type(rmw.results[0])
    pointer, value = g.data_inputs(rmw)
    old, state = build_values(
        block,
        ops.I_AtomicRMW,
        (bits, type_state),
        (pointer, _bits(block, value, bits), state_operand(rmw).value),
        rmw.props(AtomicRMWProperties),
    )
    replace_uses_with(rmw.results[0], _cast(block, typ, old))
    replace_uses_with(state_result(rmw), state)
    invalidate_operation(rmw)


def _expand(
    ctx: RewriteContext, rmw: Operation, bits: IntegerType, load_bits: int
) -> None:
    properties = rmw.props(AtomicRMWProperties)
    kind = properties.operation
    typ = g.value_type(rmw.results[0])
    pointer, value = g.data_inputs(rmw)
    block = rmw.block
    end, state = split_after(rmw, ctx.names, "atomicrmw.end")
    loop = ctx.names.new("atomicrmw.start")
    promoted = typ in HALF_TYPES
    if promoted:
        # Computed in `float`, the operand converted once.
        value = to_float(block, typ, _bits(block, value, bits))

    initial, initial_state = build_values(
        block,
        ops.I_Load,
        (bits, type_state),
        (pointer, state),
        LoadProperties(
            align=properties.align,
            volatile=properties.volatile,
            ordering=AtomicOrdering.MONOTONIC if bits.bits <= load_bits else None,
            sync_scope=properties.sync_scope,
        ),
    )
    build(block, ops.I_Br, (), BranchProperties())
    block.add_successor(loop, (initial_state, initial))

    loaded = loop.add_argument(LLVMValueType(bits))
    floating = typ != bits
    if not floating:
        new = _integer_operation(loop, kind, bits, loaded, value)
    elif promoted:
        current = to_float(loop, typ, loaded)
        new = from_float(
            loop, typ, _float_operation(loop, kind, typ_float, current, value)
        )
    else:
        current = _cast(loop, typ, loaded)
        new = _cast(loop, bits, _float_operation(loop, kind, typ, current, value))
    pair, exchanged_state = build_values(
        loop,
        ops.I_AtomicCmpXchg,
        (StructType((bits, typ_i1)), type_state),
        (pointer, loaded, new, loop.arguments[0]),
        AtomicCmpXchgProperties(
            align=properties.align,
            volatile=properties.volatile,
            sync_scope=properties.sync_scope,
            success_ordering=properties.ordering,
            failure_ordering=_FAILURE_ORDERING[properties.ordering],
        ),
    )
    old = build_value(loop, ops.I_ExtractValue, bits, (pair,), IndicesProperties((0,)))
    success = build_value(
        loop, ops.I_ExtractValue, typ_i1, (pair,), IndicesProperties((1,))
    )
    build(loop, ops.I_Br, (success,), BranchProperties())
    loop.add_successor(end, (exchanged_state,))
    loop.add_successor(loop, (exchanged_state, old))
    set_successor_probabilities(
        loop, taken_probabilities(_LIKELY_WEIGHT, _UNLIKELY_WEIGHT)
    )
    function = ctx.names.function
    function.blocks.insert(function.blocks.index(end), loop)

    result = _cast(loop, typ, old) if floating else old
    replace_uses_with(rmw.results[0], result)
    replace_uses_with(state_result(rmw), end.arguments[0])
    invalidate_operation(rmw)


def expand_atomic_rmw(
    ctx: RewriteContext,
    rmw: Operation,
    native: NativeAtomicRMW,
    exchange_widths: frozenset[int],
    load_bits: int,
) -> bool:
    """Expand `rmw` unless the target selects it or it is of a type or
    operation this module has no loop for."""
    properties = rmw.props(AtomicRMWProperties)
    kind = properties.operation
    typ = g.value_type(rmw.results[0])
    if properties.elementwise or native(kind, typ, bool(rmw.results[0].uses)):
        return False
    if isinstance(typ, IntegerType) and kind in _INTEGER_LOOPS:
        bits = typ
    elif typ in _FLOAT_BITS and kind == "xchg":
        if not native(kind, _FLOAT_BITS[typ], True):
            return False
        _exchange_bits(rmw, _FLOAT_BITS[typ])
        return True
    elif typ in _FLOAT_BITS and kind in _FLOAT_LOOPS:
        bits = _FLOAT_BITS[typ]
    else:
        return False
    if bits.bits not in exchange_widths:
        return False
    _expand(ctx, rmw, bits, load_bits)
    ctx.invalidate_cfg()
    return True


def atomic_rmw_rule(
    native: NativeAtomicRMW, exchange_widths: frozenset[int], *, load_bits: int
) -> RewriteRule[RewriteContext]:
    """The rule expanding the read-modify-writes `native` rejects, with
    compare-exchanges of `exchange_widths` bits, loading the first value
    atomically up to `load_bits`."""
    return RewriteRule(
        partial(
            expand_atomic_rmw,
            native=native,
            exchange_widths=exchange_widths,
            load_bits=load_bits,
        ),
        operations=(ops.I_AtomicRMW,),
    )


def _integer_atomic_float(
    types: frozenset[Type], relaxed: bool, _ctx: RewriteContext, operation: Operation
) -> bool:
    """An atomic load or store of a type of `types` as one of the integer
    of its width and a bitcast; unordered and monotonic ones only if
    `relaxed`."""
    ordering = operation.props(MemoryAccessProperties).ordering
    if ordering is None or (
        not relaxed and ordering in (AtomicOrdering.UNORDERED, AtomicOrdering.MONOTONIC)
    ):
        return False
    load = operation.name is ops.I_Load
    inputs = g.data_inputs(operation)
    typ = g.value_type(operation.results[0] if load else inputs[0])
    if typ not in types:
        return False
    carrier = _FLOAT_BITS[typ]
    block = operation.block
    state = input_state(operation)
    if load:
        bits, outgoing = build_values(
            block,
            ops.I_Load,
            (carrier, type_state),
            (*inputs, state),
            operation.props(LoadProperties),
        )
        value = build_value(block, ops.I_BitCast, typ, (bits,), CastProperties())
        replace_uses_with(operation.results[0], value)
    else:
        source, address = inputs
        bits = build_value(block, ops.I_BitCast, carrier, (source,), CastProperties())
        (outgoing,) = build_values(
            block,
            ops.I_Store,
            (type_state,),
            (bits, address, state),
            operation.props(StoreProperties),
        )
    replace_uses_with(operation.results[-1], outgoing)
    invalidate_operation(operation)
    return True


def integer_atomic_float_rule(
    types: frozenset[Type], *, relaxed: bool = True
) -> RewriteRule:
    """The rule for atomic loads and stores of floating-point `types`; for
    unordered and monotonic ones too if `relaxed`, where the target's plain
    floating-point accesses are not atomic."""
    return RewriteRule(
        partial(_integer_atomic_float, types, relaxed),
        operations=(ops.I_Load, ops.I_Store),
    )
