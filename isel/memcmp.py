"""Expand `memcmp` and `bcmp` calls of small constant sizes into loads and
comparisons, as LLVM's ExpandMemCmp does.

`rewrite_memcmp()` rewrites unscheduled generic MIR before memory intrinsics
and vectors are legalized. The target's `MemCmpPolicy` gives the number of
load pairs a call may take and the load widths. A call is expanded when it
calls the C library's function (`library_function()`) with a constant size
that so many loads cover:

- When only equality matters (`bcmp`, or a `memcmp` whose result is only
  compared with zero), all pairs are compared in one block: each pair's
  `xor`, the `or` of them, compared with zero. Widths above eight bytes are
  vectors of bytes, whose zero test is a bitcast to one integer compared
  with zero, which the target selects as a whole-vector test. The
  comparisons of the result with zero become that test; any other use of
  a `bcmp` reads it extended to `i32`.
- A three-way `memcmp` compares the bytes big-endian: with one load per
  side, a subtraction (one or two bytes), the comparison that the result's
  only user makes, or `llvm.ucmp`; with more, a block per load, which
  leaves for a block selecting -1 or 1 from the first pair that differs.

Loads from a constant global are its bytes. See doc/isel.md, "Comparing
memory".

Function-level layout queries require an owning MIR module.
"""

from __future__ import annotations

from dataclasses import dataclass, field
from functools import partial
from itertools import pairwise
from math import gcd

from ir.ir import Block, Operation, OpOperand, Value
from ir.mutate import invalidate_operation, replace_uses_with
from isel import generic_ops as ops
from isel import matchers as g
from isel.calls import build_call, build_call_properties, library_function
from isel.generic_build import (
    build,
    build_constant,
    build_value,
    build_values,
    function_of,
)
from isel.generic_ext_ops import I_PtrAdd
from isel.generic_ops import (
    BinOpProperties,
    BranchProperties,
    CastProperties,
    CompareProperties,
    LLVMValueType,
    LoadProperties,
    SelectProperties,
)
from isel.rewrite import RewriteContext, RewriteRule
from isel.rewrite_utils import declare_function
from isel.split_block import BlockNames, split_after
from llvm_ir.constant_bytes import constant_global_bytes
from llvm_ir.constants import Constant, ConstantInt, ConstantVector
from llvm_ir.data_layout import DataLayout
from llvm_ir.globals import GlobalVariable
from llvm_ir.instructions import Predicate
from llvm_ir.types import (
    FunctionType,
    IntegerType,
    PointerType,
    Type,
    VectorType,
    typ_i1,
    typ_void,
)
from mir.arbitrary import arbitrary_state
from mir.mifunction import MIFunction
from mir.mioperation import MIOperationName, MIOperationProperties
from mir.mistate import input_state, join_states, type_state

I8 = IntegerType(8)
I32 = IntegerType(32)


@dataclass(slots=True, frozen=True)
class MemCmpPolicy:
    """Load pairs per call (0 expands nothing) and the widths in bytes,
    descending powers of two ending in 1: for equality, where widths above
    8 are byte vectors, and for three-way results, at most 8. With
    `allow_overlap`, the last load may repeat bytes of the one before."""

    max_loads: int = 2
    equality_sizes: tuple[int, ...] = (8, 4, 2, 1)
    three_way_sizes: tuple[int, ...] = (8, 4, 2, 1)
    allow_overlap: bool = True

    def __post_init__(self) -> None:
        for sizes in (self.equality_sizes, self.three_way_sizes):
            if (
                not sizes
                or sizes[-1] != 1
                or any(s & (s - 1) for s in sizes)
                or any(a <= b for a, b in pairwise(sizes))
            ):
                raise ValueError("Invalid memcmp load sizes")
        if self.max_loads < 0 or self.three_way_sizes[0] > 8:
            raise ValueError("Invalid memcmp policy")


# A load of each side: its size and offset in bytes.
Load = tuple[int, int]


def _greedy(size: int, sizes: tuple[int, ...], max_loads: int) -> list[Load]:
    loads: list[Load] = []
    offset = 0
    for width in sizes:
        count = size // width
        if len(loads) + count > max_loads:
            return []
        for _ in range(count):
            loads.append((width, offset))
            offset += width
        size %= width
    return loads


def _overlapping(size: int, width: int, max_loads: int) -> list[Load]:
    count, rest = divmod(size, width)
    if width < 2 or rest == 0 or count + 1 > max_loads:
        return []
    return [(width, i * width) for i in range(count)] + [(width, size - width)]


def load_sequence(
    size: int, sizes: tuple[int, ...], policy: MemCmpPolicy, *, equality: bool
) -> list[Load]:
    """The loads that compare `size` bytes, empty if it takes more than the
    policy allows: LLVM's greedy split, or overlapping loads of the widest
    size where those are fewer or the split takes more than two. For
    equality overlapping loads also win a tie, as loads of one width
    compare without extensions."""
    usable = tuple(s for s in sizes if s <= size)
    greedy = _greedy(size, usable, policy.max_loads)
    if policy.allow_overlap and (not greedy or len(greedy) > 2 or equality):
        overlapping = _overlapping(size, usable[0], policy.max_loads)
        if overlapping and (
            not greedy
            or len(overlapping) < len(greedy)
            or (equality and len(overlapping) == len(greedy))
        ):
            return overlapping
    return greedy


@dataclass(slots=True)
class _Side:
    """One of the compared ranges: its pointer, alignment and, if it is
    one, the constant global and offset it starts at."""

    pointer: Value = field(repr=False)
    alignment: int
    constant: tuple[GlobalVariable, int] | None = field(repr=False)


@dataclass(slots=True)
class _Builder:
    """Emits in `block`. Loads read `state` and collect their states in
    `reads`."""

    call: Operation = field(repr=False)
    block: Block = field(repr=False)
    state: Value = field(repr=False)
    layout: DataLayout = field(repr=False)
    reads: list[Value] = field(default_factory=list, repr=False)

    def value(self, item: Value | Constant) -> Value:
        if isinstance(item, Value):
            return item
        return build_constant(function_of(self.block), item)

    def op(
        self,
        name: MIOperationName,
        typ: Type,
        operands: tuple[Value | Constant, ...],
        properties: MIOperationProperties,
    ) -> Value:
        values = tuple(self.value(o) for o in operands)
        operation = build_value(
            self.block,
            name,
            typ,
            values,
            properties,
        )
        return operation

    def intrinsic(self, name: str, typ: Type, arguments: tuple[Value, ...]) -> Value:
        """A call of a pure intrinsic, ordered after nothing."""
        function_type = FunctionType(
            typ, tuple(g.value_type(a) for a in arguments), False
        )
        target = build_constant(
            function_of(self.block),
            declare_function(function_of(self.call), name, function_type),
        )
        operation = build_call(
            self.block,
            typ,
            (target, *arguments),
            build_call_properties(
                ops.I_Call,
                {"function_type": function_type, "num_arguments": len(arguments)},
            ),
        )
        function = self.block.parent
        assert isinstance(function, MIFunction)
        operation.add_operand(arbitrary_state(function))
        operation.add_result(type_state)
        return operation.results[0]

    def load(self, side: _Side, load: Load) -> Value:
        size, offset = load
        typ = _load_type(size)
        if side.constant is not None:
            variable, base = side.constant
            data = constant_global_bytes(variable, base + offset, size, self.layout)
            if data is not None:
                return self.value(_constant(typ, data))
        address = side.pointer
        if offset:
            index = IntegerType(self.layout.index_size_bits())
            address = self.op(
                I_PtrAdd,
                g.value_type(address),
                (address, ConstantInt(index, offset)),
                MIOperationProperties(),
            )
        value, state = build_values(
            self.block,
            ops.I_Load,
            (typ, type_state),
            (address, self.state),
            LoadProperties(
                align=gcd(side.alignment, offset) if offset else side.alignment,
                volatile=False,
                ordering=None,
                elementwise=False,
            ),
        )
        self.reads.append(state)
        return value

    def joined_reads(self) -> Value:
        return join_states(self.block, self.reads, fallback=self.state)


def _load_type(size: int) -> IntegerType | VectorType:
    return IntegerType(size * 8) if size <= 8 else VectorType(I8, size)


def _constant(typ: IntegerType | VectorType, data: bytes) -> Constant:
    if isinstance(typ, IntegerType):
        return ConstantInt(typ, int.from_bytes(data, "little", signed=True))
    return ConstantVector(
        typ, [ConstantInt(I8, b - 256 if b > 127 else b) for b in data]
    )


def _or_tree(builder: _Builder, values: list[Value], typ: Type) -> Value:
    """Pairwise, as LLVM's getCompareLoadPairs."""
    while len(values) > 1:
        paired = [
            builder.op(ops.I_Or, typ, (values[i], values[i + 1]), BinOpProperties())
            for i in range(0, len(values) - 1, 2)
        ]
        if len(values) % 2:
            paired.append(values[-1])
        values = paired
    return values[0]


def _difference(
    builder: _Builder, sides: tuple[_Side, _Side], loads: list[Load]
) -> tuple[Value, Value]:
    """Two values that are unequal exactly where the ranges differ."""
    pairs = [
        (load, builder.load(sides[0], load), builder.load(sides[1], load))
        for load in loads
    ]
    if len(pairs) == 1 and loads[0][0] <= 8:
        return pairs[0][1], pairs[0][2]
    tests: list[tuple[Value, Value]] = []
    for vector in (False, True):
        group = [p for p in pairs if (p[0][0] > 8) is vector]
        if not group:
            continue
        width = max(size for (size, _), _, _ in group)
        typ = _load_type(width)
        differences = []
        for (size, _), a, b in group:
            difference = builder.op(
                ops.I_Xor, _load_type(size), (a, b), BinOpProperties()
            )
            if size != width:
                difference = builder.op(
                    ops.I_ZExt, typ, (difference,), CastProperties()
                )
            differences.append(difference)
        total = _or_tree(builder, differences, typ)
        if vector:
            typ = IntegerType(width * 8)
            total = builder.op(ops.I_BitCast, typ, (total,), CastProperties())
        assert isinstance(typ, IntegerType)
        tests.append((total, builder.value(ConstantInt(typ, 0))))
    if len(tests) == 1:
        return tests[0]
    # Only without overlapping loads do vectors and integers mix.
    differs = [
        builder.op(ops.I_ICmp, typ_i1, test, CompareProperties(pred=Predicate.NE))
        for test in tests
    ]
    return _or_tree(builder, differs, typ_i1), builder.value(ConstantInt(typ_i1, 0))


def _zero_comparison(operand: OpOperand) -> Predicate | None:
    """The predicate of an equality comparison of the value with zero that
    `operand` is in."""
    user = operand.owner
    if user.name is not ops.I_ICmp or len(user.operands) != 2:
        return None
    predicate = user.props(CompareProperties).pred
    other = user.operands[1 - operand.number].value
    if predicate in (Predicate.EQ, Predicate.NE) and g.int_constant(other) == 0:
        return predicate
    return None


def _only_compared_with_zero(result: Value) -> bool:
    return all(
        isinstance(use, OpOperand) and _zero_comparison(use) is not None
        for use in result.uses
    )


def _replace(operation: Operation, value: Value) -> None:
    replace_uses_with(operation.results[0], value)
    invalidate_operation(operation)


def _expand_equality(
    call: Operation, sides: tuple[_Side, _Side], loads: list[Load], layout: DataLayout
) -> None:
    state = input_state(call)
    builder = _Builder(call, call.block, state, layout)
    lhs, rhs = _difference(builder, sides, loads)
    result = call.results[0]
    differs: Value | None = None
    for use in tuple(result.uses):
        predicate = _zero_comparison(use) if isinstance(use, OpOperand) else None
        if predicate is not None:
            assert isinstance(use, OpOperand)
            _replace(
                use.owner,
                builder.op(
                    ops.I_ICmp, typ_i1, (lhs, rhs), CompareProperties(pred=predicate)
                ),
            )
            continue
        if differs is None:
            test = builder.op(
                ops.I_ICmp, typ_i1, (lhs, rhs), CompareProperties(pred=Predicate.NE)
            )
            differs = builder.op(ops.I_ZExt, I32, (test,), CastProperties())
        use.set(differs)
    replace_uses_with(call.results[1], builder.joined_reads())
    invalidate_operation(call)


def _swapped(builder: _Builder, side: _Side, load: Load, typ: IntegerType) -> Value:
    """The loaded bytes as a big-endian number of type `typ`."""
    size = load[0]
    value = builder.load(side, load)
    if size > 1:
        value = builder.intrinsic(
            f"llvm.bswap.i{size * 8}", IntegerType(size * 8), (value,)
        )
    if size * 8 != typ.bits:
        value = builder.op(ops.I_ZExt, typ, (value,), CastProperties())
    return value


# What the only user of a three-way result asks, as an unsigned comparison
# of the loaded numbers: by the user's predicate and constant.
_USER_PREDICATES = {
    (Predicate.SLT, 0): Predicate.ULT,
    (Predicate.SLE, 0): Predicate.ULE,
    (Predicate.SGT, 0): Predicate.UGT,
    (Predicate.SGE, 0): Predicate.UGE,
    (Predicate.SGT, -1): Predicate.UGE,
    (Predicate.SLT, 1): Predicate.ULE,
}


def _user_predicate(result: Value) -> tuple[Operation, Predicate] | None:
    """The only user of a three-way result and the comparison of the
    numbers it stands for: a signed comparison with 0 (or -1 and 1, as
    instcombine writes some), or the sign bit shifted down (`lshr 31`)."""
    uses = tuple(result.uses)
    if len(uses) != 1 or not isinstance(uses[0], OpOperand) or uses[0].number != 0:
        return None
    user = uses[0].owner
    constant = (
        g.int_constant(user.operands[1].value) if len(user.operands) > 1 else None
    )
    if user.name is ops.I_LShr and constant == 31:
        return user, Predicate.ULT
    if user.name is ops.I_ICmp and constant is not None:
        predicate = _USER_PREDICATES.get((user.props(CompareProperties).pred, constant))
        if predicate is not None:
            return user, predicate
    return None


def _expand_one_load(
    call: Operation, sides: tuple[_Side, _Side], load: Load, layout: DataLayout
) -> None:
    """LLVM's getMemCmpOneBlock."""
    state = input_state(call)
    builder = _Builder(call, call.block, state, layout)
    size = load[0]
    result = call.results[0]
    if size <= 2:
        a, b = (_swapped(builder, side, load, I32) for side in sides)
        replace_uses_with(result, builder.op(ops.I_Sub, I32, (a, b), BinOpProperties()))
    else:
        typ = IntegerType(size * 8)
        a, b = (_swapped(builder, side, load, typ) for side in sides)
        asked = _user_predicate(result)
        if asked is not None:
            user, predicate = asked
            test = builder.op(
                ops.I_ICmp, typ_i1, (a, b), CompareProperties(pred=predicate)
            )
            if user.name is ops.I_LShr:
                test = builder.op(ops.I_ZExt, I32, (test,), CastProperties())
            _replace(user, test)
        else:
            name = f"llvm.ucmp.i32.i{size * 8}"
            replace_uses_with(result, builder.intrinsic(name, I32, (a, b)))
    replace_uses_with(call.results[1], builder.joined_reads())
    invalidate_operation(call)


def _branch(
    block: Block, condition: Value | None, *targets: tuple[Block, tuple[Value, ...]]
) -> None:
    build(
        block,
        ops.I_Br,
        typ_void,
        () if condition is None else (condition,),
        BranchProperties(),
    )
    for target, operands in targets:
        block.add_successor(target, operands)


def _expand_blocks(
    call: Operation,
    sides: tuple[_Side, _Side],
    loads: list[Load],
    layout: DataLayout,
    names: BlockNames,
) -> None:
    """LLVM's multi-block expansion: a block per load, from the call's on,
    each going to the next if its pair is equal and else to `res_block`,
    which selects the result from the pair; the end block takes 0 from the
    last."""
    block = call.block
    end, state = split_after(call, names, "endblock")
    result = end.add_argument(LLVMValueType(I32))
    replace_uses_with(call.results[0], result)
    replace_uses_with(call.results[1], end.arguments[0])
    width = max(size for size, _ in loads)
    typ = IntegerType(width * 8)
    blocks = [block, *(names.new("loadbb") for _ in loads[1:])]
    selection = names.new("res_block")
    function = names.function
    for new in (*blocks[1:], selection):
        function.blocks.insert(function.blocks.index(end), new)
    for index, load in enumerate(loads):
        current = blocks[index]
        builder = _Builder(
            call, current, state if index == 0 else current.arguments[0], layout
        )
        last = index == len(loads) - 1
        following = end if last else blocks[index + 1]
        if load[0] == 1:
            a, b = (_swapped(builder, side, load, I32) for side in sides)
            difference = builder.op(ops.I_Sub, I32, (a, b), BinOpProperties())
            joined = builder.joined_reads()
            if last:
                _branch(current, None, (end, (joined, difference)))
            else:
                differs = builder.op(
                    ops.I_ICmp,
                    typ_i1,
                    (difference, ConstantInt(I32, 0)),
                    CompareProperties(pred=Predicate.NE),
                )
                _branch(
                    current,
                    differs,
                    (end, (joined, difference)),
                    (following, (joined,)),
                )
            continue
        a, b = (_swapped(builder, side, load, typ) for side in sides)
        equal = builder.op(
            ops.I_ICmp, typ_i1, (a, b), CompareProperties(pred=Predicate.EQ)
        )
        joined = builder.joined_reads()
        onward = (joined, builder.value(ConstantInt(I32, 0))) if last else (joined,)
        _branch(current, equal, (following, onward), (selection, (joined, a, b)))
    first = selection.add_argument(LLVMValueType(typ))
    second = selection.add_argument(LLVMValueType(typ))
    builder = _Builder(call, selection, selection.arguments[0], layout)
    less = builder.op(
        ops.I_ICmp, typ_i1, (first, second), CompareProperties(pred=Predicate.ULT)
    )
    chosen = builder.op(
        ops.I_Select,
        I32,
        (less, ConstantInt(I32, -1), ConstantInt(I32, 1)),
        SelectProperties(),
    )
    _branch(selection, None, (end, (selection.arguments[0], chosen)))
    invalidate_operation(call)


def rewrite_memcmp(ctx: RewriteContext, call: Operation, policy: MemCmpPolicy) -> bool:
    """Expand one eligible library comparison after planning its complete loads."""
    layout = ctx.function.data_layout
    index = IntegerType(layout.index_size_bits())
    pointer = PointerType(0)
    prototype = FunctionType(I32, (pointer, pointer, index), False)
    name = library_function(call, prototype)
    if name is None:
        return False
    first, second, length = g.call_arguments(call)
    size = g.int_constant(length)
    if size is None or size <= 0:
        return False
    equality = name == "bcmp" or _only_compared_with_zero(call.results[0])
    sizes = policy.equality_sizes if equality else policy.three_way_sizes
    loads = load_sequence(size, sizes, policy, equality=equality)
    if not loads:
        return False
    sides = (
        _Side(first, g.argument_alignment(call, 0), g.constant_source(first, layout)),
        _Side(second, g.argument_alignment(call, 1), g.constant_source(second, layout)),
    )
    if equality:
        _expand_equality(call, sides, loads, layout)
    elif len(loads) == 1:
        _expand_one_load(call, sides, loads[0], layout)
    else:
        _expand_blocks(call, sides, loads, layout, ctx.names)
    return True


def memcmp_rules(policy: MemCmpPolicy) -> tuple[RewriteRule[RewriteContext], ...]:
    """The rule for `memcmp` and `bcmp` under `policy`, none where the
    policy allows no loads."""
    if policy.max_loads == 0:
        return ()
    return (
        RewriteRule(partial(rewrite_memcmp, policy=policy), callees=("memcmp", "bcmp")),
    )
