"""
Vector masks as integer lanes, before vector legalization.

## Interface

`lower_vector_masks(function, layout, target)` replaces `<N x i1>` values by
`<N x iW>` integer masks, each lane all ones or all zeros, as packed compares
produce them; W is the lane width of the compare that makes a mask
(`MaskTarget.compare_width()`). Masks connected through mask operations form
a group, and a group is rewritten only where every operation that makes or
reads one of its masks has an integer form:

- made by `icmp`/`fcmp` (kept, read by a `sext` to their width), by `trunc`
  of an integer vector (`0 - (x & 1)`), by `and`/`or`/`xor`, `select`,
  `freeze`, `shufflevector` and `insertelement` of masks, or as block
  arguments; mask constants become integer constants;
- read by a `select` of data, a blend `(m & a) | (~m & b)` at the data's lane
  width, the data bitcast to integers if it is floating point; by `zext`
  (`m & 1`) and `sext` (the mask) to integer vectors; by `extractelement`
  (the lane's bit of the mask's sign bits, which all extracts of a mask
  share); by a `bitcast` to `iN` and the `or`, `and` and
  `xor` reductions, which take the mask's sign bits with the target's
  `movmsk` intrinsic (`MaskTarget.movmsk()`) on each 128-bit chunk; by a
  masked load or store the target keeps (isel/masked_memory.py), which
  then reads the mask at the data's lane width (`set_masked_mask()`).

Masks of different widths meet through integer `sext`/`trunc` of the masks.
A select under a constant mask takes the operand where all lanes agree, else
blends under the mask as an integer constant. Each group is decided on its
own. Groups with anything else stay `<N x i1>`, as do those with a mask in
`exclude`, which the caller knows to go lane by lane: there a `select` or
`cmov` per lane beats an integer blend per lane. So do compares whose
lanes are only extracted, as those of expanded masked loads and stores: a
scalar compare per lane is as cheap, unless another group of their graph is
rewritten, whose compares take the same vectors. Vector legalization
unrolls what makes or reads a mask left so. The pass returns whether it
changed the function.

The design follows LLVM's promotion of `<N x i1>` to the compare's result
type (`getSetCCResultType()`) during type legalization; doc/x86_vectors.md
has the reasoning and the x86 side.

Function-level layout queries require an owning MIR module.
"""

from __future__ import annotations

from dataclasses import dataclass, field

from ir.ir import (
    INVALID_BLOCK,
    Block,
    BlockEdgeOperand,
    Operation,
    OperationName,
    OpOperand,
    Value,
)
from ir.mutate import invalidate_operation, remove_block_argument, replace_uses_with
from isel import generic_ops as ops
from isel import matchers as g
from isel.calls import build_call_properties, specialize_call
from isel.generic_ops import BuiltinCallProperties, LLVMValueType
from isel.masked_memory import masked_kind, masked_parts, set_masked_mask
from isel.rewrite_utils import as_value, insert_before
from isel.vector_legalize import vector_components
from llvm_ir.constants import (
    Constant,
    ConstantAggregateZero,
    ConstantInt,
    ConstantVector,
    PoisonValue,
    UndefValue,
)
from llvm_ir.data_layout import DataLayout
from llvm_ir.instructions import Predicate
from llvm_ir.types import (
    FunctionType,
    IntegerType,
    PointerType,
    Type,
    VectorType,
    typ_double,
    typ_float,
    typ_i1,
)
from mir.mifunction import MIFunction
from mir.mioperation import MIOperationName
from mir.mistate import type_state

from .rewrite_utils import declare_function


class MaskTarget:
    """What the target compares and how it reads a mask's sign bits."""

    __slots__ = ()

    def compare_width(self, compare: Operation) -> int | None:
        """The lane width of the mask a vector `icmp`/`fcmp` makes, None if
        it has no packed form."""
        raise NotImplementedError

    def movmsk(self, width: int) -> tuple[str, VectorType] | None:
        """The intrinsic returning an `i32` with the sign bit of each lane of
        a 128-bit mask of `width`-bit lanes, and the vector type it takes;
        None if there is none for the width."""
        raise NotImplementedError


def _is_mask(value: Value) -> bool:
    if value.type is type_state:
        return False
    typ = g.value_type(value)
    return isinstance(typ, VectorType) and typ.element_type == typ_i1


def _constant_mask(value: Value) -> list[bool | None] | None:
    """The lanes of a constant mask, None for an undefined one."""
    source = g.payload(value)
    typ = g.value_type(value)
    if not isinstance(typ, VectorType):
        return None
    if isinstance(value.owner, Operation) and value.owner.name in (
        ops.I_UndefValue,
        ops.I_PoisonValue,
    ):
        return [None] * typ.num_elements
    if isinstance(source, ConstantAggregateZero):
        return [False] * typ.num_elements
    if isinstance(source, (UndefValue, PoisonValue)):
        return [None] * typ.num_elements
    if isinstance(source, ConstantVector):
        lanes: list[bool | None] = []
        for element in source.operands:
            if isinstance(element, ConstantInt):
                lanes.append(bool(element.value))
            elif isinstance(element, (UndefValue, PoisonValue)):
                lanes.append(None)
            else:
                return None
        return lanes
    return None


def _is_constant(value: Value) -> bool:
    return isinstance(value.owner, Operation) and _is_constant_op(value.owner)


# Operations that make a mask from masks.
_MASK_LOGIC = frozenset((ops.I_And, ops.I_Or, ops.I_Xor, ops.I_Freeze))
_REDUCTIONS = ("or", "and", "xor")


@dataclass(slots=True)
class _Context:
    function: MIFunction = field(repr=False)
    layout: DataLayout
    target: MaskTarget
    width: dict[Value, int] = field(default_factory=dict, repr=False)
    new: dict[Value, Value] = field(default_factory=dict, repr=False)
    converted: dict[tuple[Value, int], Value] = field(default_factory=dict, repr=False)
    dead: list[Operation] = field(default_factory=list, repr=False)
    bits: dict[Value, Value] = field(default_factory=dict, repr=False)


def _element_bits(typ: Type) -> int | None:
    if isinstance(typ, IntegerType) and typ.bits in (8, 16, 32, 64):
        return typ.bits
    if typ is typ_float:
        return 32
    if typ is typ_double:
        return 64
    return None


def _data_bits(ctx: _Context, typ: VectorType) -> int | None:
    """The lane width of the mask a masked access of `typ` reads."""
    if isinstance(typ.element_type, PointerType):
        return ctx.layout.store_size(typ.element_type) * 8
    return _element_bits(typ.element_type)


def _makes_mask(ctx: _Context, operation: Operation) -> bool:
    """Whether `operation`, defining a mask, has an integer form."""
    name = operation.name
    if name in (ops.I_ICmp, ops.I_FCmp):
        return ctx.target.compare_width(operation) is not None
    if name is ops.I_Trunc:
        source = g.value_type(operation.operands[0].value)
        return (
            isinstance(source, VectorType)
            and _element_bits(source.element_type) is not None
            and isinstance(source.element_type, IntegerType)
        )
    if name in _MASK_LOGIC:
        return True
    if name is ops.I_Select:
        return _is_mask(g.data_inputs(operation)[0])
    if name is ops.I_ShuffleVector:
        return True
    if name is ops.I_InsertElement:
        return g.int_constant(g.data_inputs(operation)[2]) is not None
    return False


def _reads_mask(ctx: _Context, operation: Operation, value: Value) -> bool:
    """Whether `operation`, reading mask `value` and making no mask, has an
    integer form."""
    name = operation.name
    inputs = g.data_inputs(operation)
    result = operation.results[0] if operation.results else None
    result_type = g.value_type(result) if result is not None else None
    if name is ops.I_Select:
        if inputs[0] is not value or value in inputs[1:]:
            return False
        assert isinstance(result_type, VectorType)
        return _element_bits(result_type.element_type) is not None
    if name in (ops.I_ZExt, ops.I_SExt):
        return (
            isinstance(result_type, VectorType)
            and isinstance(result_type.element_type, IntegerType)
            and _element_bits(result_type.element_type) is not None
        )
    if name is ops.I_ExtractElement:
        return inputs[0] is value and g.int_constant(inputs[1]) is not None
    if name is ops.I_BitCast:
        return (
            isinstance(result_type, IntegerType)
            and result_type.bits <= 64
            and ctx.layout.little_endian
        )
    if name is ops.I_BuiltinCall and masked_kind(operation) is not None:
        stored, pointer, _, mask, passthru, typ = masked_parts(operation)
        return (
            mask is value
            and value not in (stored, pointer, passthru)
            and _data_bits(ctx, typ) is not None
        )
    if name is ops.I_BuiltinCall:
        target = operation.props(BuiltinCallProperties).callee_name
        args = g.call_arguments(operation)
        return (
            target.startswith("llvm.vector.reduce.")
            and target.split(".")[3] in _REDUCTIONS
            and args == [value]
        )
    return False


def _groups(ctx: _Context) -> list[list[Value]]:
    """The masks of the function, joined into groups by the mask operations
    between them and the edges of mask block arguments."""
    parent: dict[Value, Value] = {}

    def find(value: Value) -> Value:
        root = value
        while parent[root] is not root:
            root = parent[root]
        while parent[value] is not root:
            parent[value], value = root, parent[value]
        return root

    def union(a: Value, b: Value) -> None:
        ra, rb = find(a), find(b)
        if ra is not rb:
            parent[ra] = rb

    masks: list[Value] = []
    for block in ctx.function:
        for argument in block.arguments:
            if _is_mask(argument):
                masks.append(argument)
                parent[argument] = argument
        for operation in block:
            if _is_constant_op(operation):
                continue
            for result in operation.results:
                if _is_mask(result):
                    masks.append(result)
                    parent[result] = result
    for value in masks:
        if isinstance(value.owner, Block):
            for edge in value.owner.ins:
                passed = edge.operands[value.number].value
                if passed in parent:
                    union(value, passed)
        else:
            assert isinstance(value.owner, Operation)
            for operand in value.owner.operands:
                if operand.value in parent:
                    union(value, operand.value)
    groups: dict[Value, list[Value]] = {}
    for value in masks:
        groups.setdefault(find(value), []).append(value)
    return list(groups.values())


def _is_constant_op(operation: Operation) -> bool:
    return operation.name in (
        ops.I_Constant,
        ops.I_IConst,
        ops.I_FConst,
        ops.I_UndefValue,
        ops.I_PoisonValue,
    )


def _supported(ctx: _Context, group: list[Value]) -> bool | None:
    """Whether every operation that makes or reads a mask of `group` has an
    integer form; `None` where it has, but the group is only compares whose
    lanes are read one by one."""
    members = set(group)
    lanes_only = True
    for value in group:
        owner = value.owner
        if isinstance(owner, Block):
            for edge in owner.ins:
                passed = edge.operands[value.number].value
                if passed not in members and _constant_mask(passed) is None:
                    return False
        elif not isinstance(owner, Operation) or not _makes_mask(ctx, owner):
            return False
        else:
            for operand in owner.operands:
                v = operand.value
                if _is_mask(v) and v not in members and _constant_mask(v) is None:
                    return False
        for use in value.uses:
            if isinstance(use, BlockEdgeOperand):
                argument = use.owner.dest.arguments[use.number]
                if argument not in members:
                    return False
                continue
            assert isinstance(use, OpOperand)
            user = use.owner
            if any(result in members for result in user.results):
                continue
            if not _reads_mask(ctx, user, value):
                return False
            if user.name is not ops.I_ExtractElement:
                lanes_only = False
    if lanes_only and all(
        isinstance(v.owner, Operation) and v.owner.name in (ops.I_ICmp, ops.I_FCmp)
        for v in group
    ):
        return None
    return True


def _lowered_groups(ctx: _Context, excluded: set[Value]) -> list[list[Value]]:
    """The groups to rewrite: those whose every operation has an integer form
    (`_supported()`) and that have no mask the caller excludes. A compare
    whose lanes are only read one by one, as expanded masked loads and
    stores read theirs, is better off as a scalar compare per lane, unless
    another group of its connected vector graph
    (`vector_components()`) is rewritten: its operands are vectors then
    anyway, and a packed compare costs less than taking them apart."""
    graph: dict[Value, int] = {}
    for index, (component, arguments) in enumerate(vector_components(ctx.function)):
        for operation in component:
            for result in operation.results:
                graph[result] = index
        for argument in arguments:
            graph[argument] = index
    decided: list[tuple[list[Value], bool | None, set[int]]] = []
    packed: set[int] = set()
    for group in _groups(ctx):
        graphs = {graph[value] for value in group if value in graph}
        supported = (
            False
            if any(value in excluded for value in group)
            else _supported(ctx, group)
        )
        if supported:
            packed |= graphs
        decided.append((group, supported, graphs))
    return [
        group
        for group, supported, graphs in decided
        if supported or (supported is None and graphs & packed)
    ]


def _widths(ctx: _Context, group: list[Value]) -> None:
    """The lane width of each mask: its compare's, a truncated vector's, or
    that of the first mask it is made from."""
    pending = list(group)
    for value in group:
        owner = value.owner
        if isinstance(owner, Operation):
            if owner.name in (ops.I_ICmp, ops.I_FCmp):
                width = ctx.target.compare_width(owner)
                assert width is not None
                ctx.width[value] = width
            elif owner.name is ops.I_Trunc:
                source = g.value_type(owner.operands[0].value)
                assert isinstance(source, VectorType)
                bits = _element_bits(source.element_type)
                assert bits is not None
                ctx.width[value] = bits
    changed = True
    while changed:
        changed = False
        for value in pending:
            if value in ctx.width:
                continue
            owner = value.owner
            if isinstance(owner, Block):
                sources = [edge.operands[value.number].value for edge in owner.ins]
            else:
                assert isinstance(owner, Operation)
                sources = [operand.value for operand in owner.operands]
            for source in sources:
                if source in ctx.width:
                    ctx.width[value] = ctx.width[source]
                    changed = True
                    break
    for value in group:
        # Only constants and masks without a compare: any width does.
        ctx.width.setdefault(value, 32)


def _emit(
    anchor: Operation,
    name: OperationName,
    typ: Type,
    inputs: list[Value],
    attributes: dict[str, object] | None = None,
) -> Value:
    attrs = dict(attributes or {})
    properties = (
        build_call_properties(name, attrs, anchor.properties)
        if isinstance(name, MIOperationName)
        and issubclass(name.properties_type, ops.CallProperties)
        else ops.generic_properties(name, attrs, anchor)
    )
    if (
        isinstance(
            properties,
            (
                ops.BinOpProperties,
                ops.CastProperties,
                ops.CompareProperties,
                ops.CallProperties,
                ops.FNegProperties,
                ops.SelectProperties,
            ),
        )
        and "flags" not in attrs
    ):
        properties.flags = 0
    operation = Operation(name, anchor.block, properties)
    for value in inputs:
        operation.add_operand(value)
    result = operation.add_result(LLVMValueType(typ))
    anchor.block.operations.insert(anchor.block.operations.index(anchor), operation)

    specialize_call(operation)
    return result


def _constant(anchor: Operation, constant: Constant) -> Value:
    value = as_value(anchor.block, constant)
    insert_before(anchor, value)
    return value


def _splat(anchor: Operation, lanes: int, bits: int, number: int) -> Value:
    element = IntegerType(bits)
    value = ConstantInt(element, number)
    return _constant(
        anchor, ConstantVector(VectorType(element, lanes), [value] * lanes)
    )


def _integer_constant(anchor: Operation, lanes: list[bool | None], bits: int) -> Value:
    element = IntegerType(bits)
    return _constant(
        anchor,
        ConstantVector(
            VectorType(element, len(lanes)),
            [
                UndefValue(element)
                if lane is None
                else ConstantInt(element, -1 if lane else 0)
                for lane in lanes
            ],
        ),
    )


def _after_definition(ctx: _Context, value: Value) -> Operation:
    """Where to put what all readers of mask `value` share: right after its
    integer mask is defined, whose block dominates every reader; in front of
    the first reader, readers in blocks it does not dominate would not see
    it."""
    new = ctx.new[value]
    owner = new.owner
    if isinstance(owner, Block):
        return owner.operations[0]
    assert isinstance(owner, Operation)
    operations = owner.block.operations
    return operations[operations.index(owner) + 1]


def _mask(ctx: _Context, anchor: Operation, value: Value, bits: int) -> Value:
    """`value`, a mask of the group or a constant one, as `bits`-bit lanes."""
    lanes = _constant_mask(value) if _is_constant(value) else None
    if lanes is not None:
        return _integer_constant(anchor, lanes, bits)
    key = (value, bits)
    if key in ctx.converted:
        return ctx.converted[key]
    base = ctx.new[value]
    width = ctx.width[value]
    if width == bits:
        return base
    typ = g.value_type(value)
    assert isinstance(typ, VectorType)
    # The lanes are all ones or zeros: truncation and sign extension keep that.
    # Every reader shares the conversion.
    result = _emit(
        _after_definition(ctx, value),
        ops.I_SExt if bits > width else ops.I_Trunc,
        VectorType(IntegerType(bits), typ.num_elements),
        [base],
    )
    ctx.converted[key] = result
    return result


def _not(anchor: Operation, mask: Value) -> Value:
    typ = g.value_type(mask)
    assert isinstance(typ, VectorType)
    assert isinstance(typ.element_type, IntegerType)
    ones = _splat(anchor, typ.num_elements, typ.element_type.bits, -1)
    return _emit(anchor, ops.I_Xor, typ, [mask, ones])


def _blend(anchor: Operation, mask: Value, a: Value, b: Value) -> Value:
    """`(mask & a) | (~mask & b)`, with simpler forms for zero or all-ones
    operands."""
    typ = g.value_type(a)
    a_lanes = _constant_mask_int(a)
    b_lanes = _constant_mask_int(b)
    if b_lanes == "zero":
        return _emit(anchor, ops.I_And, typ, [mask, a])
    if a_lanes == "zero":
        return _emit(anchor, ops.I_And, typ, [_not(anchor, mask), b])
    if a_lanes == "ones":
        return _emit(anchor, ops.I_Or, typ, [mask, b])
    if b_lanes == "ones":
        return _emit(anchor, ops.I_Or, typ, [_not(anchor, mask), a])
    taken = _emit(anchor, ops.I_And, typ, [mask, a])
    other = _emit(anchor, ops.I_And, typ, [_not(anchor, mask), b])
    return _emit(anchor, ops.I_Or, typ, [taken, other])


def _constant_mask_int(value: Value) -> str | None:
    source = g.payload(value)
    if isinstance(source, ConstantAggregateZero):
        return "zero"
    if isinstance(source, ConstantVector) and all(
        isinstance(e, ConstantInt) for e in source.operands
    ):
        values = {e.value for e in source.operands if isinstance(e, ConstantInt)}
        if values == {0}:
            return "zero"
        if values == {-1}:
            return "ones"
    return None


def _make(ctx: _Context, value: Value) -> None:
    """The integer mask of group member `value`, from its definition."""
    owner = value.owner
    typ = g.value_type(value)
    assert isinstance(typ, VectorType)
    width = ctx.width[value]
    mask_type = VectorType(IntegerType(width), typ.num_elements)
    if isinstance(owner, Block):
        return  # Made with the block arguments.
    assert isinstance(owner, Operation)
    name = owner.name
    inputs = g.data_inputs(owner)
    if name in (ops.I_ICmp, ops.I_FCmp):
        ctx.new[value] = _emit(owner, ops.I_SExt, mask_type, [value])
        return
    ctx.dead.append(owner)
    if name is ops.I_Trunc:
        low = _emit(
            owner,
            ops.I_And,
            mask_type,
            [inputs[0], _splat(owner, typ.num_elements, width, 1)],
        )
        zero = _splat(owner, typ.num_elements, width, 0)
        ctx.new[value] = _emit(owner, ops.I_Sub, mask_type, [zero, low])
    elif name in _MASK_LOGIC:
        operands = [_mask(ctx, owner, v, width) for v in inputs]
        ctx.new[value] = _emit(owner, name, mask_type, operands)
    elif name is ops.I_Select:
        c, a, b = (_mask(ctx, owner, v, width) for v in inputs)
        ctx.new[value] = _blend(owner, c, a, b)
    elif name is ops.I_ShuffleVector:
        a, b = (_mask(ctx, owner, v, width) for v in inputs[:2])
        ctx.new[value] = _emit(owner, name, mask_type, [a, b, inputs[2]])
    elif name is ops.I_InsertElement:
        element = _emit(owner, ops.I_SExt, IntegerType(width), [inputs[1]])
        ctx.new[value] = _emit(
            owner,
            name,
            mask_type,
            [_mask(ctx, owner, inputs[0], width), element, inputs[2]],
        )
    else:
        raise AssertionError(f"no integer form for mask {name.name}")


def _call(anchor: Operation, name: str, typ: Type, arguments: list[Value]) -> Value:
    function_type = FunctionType(typ, tuple(g.value_type(v) for v in arguments), False)
    callee = declare_function(anchor, name, function_type)
    return _emit(
        anchor,
        ops.I_BuiltinCall,
        typ,
        [_constant(anchor, callee), *arguments],
        {
            "function_type": function_type,
            "num_arguments": len(arguments),
            "argument_attributes": (),
        },
    )


def _sign_bits(ctx: _Context, anchor: Operation, value: Value, bits: int) -> Value:
    """An `iN` (N the lanes, at most 64) of the mask's lanes, lane 0 lowest,
    from the target's `movmsk` on each 128-bit chunk. Each pair of chunks
    joins in 32 bits first, `movmsk(lo) | movmsk(hi) << lanes`, the result
    of one `movmsk` of both, which a target with such an instruction for
    256 bits makes of it once their vector stays whole (x86's
    `join_movmsk_pairs()`)."""
    typ = g.value_type(value)
    assert isinstance(typ, VectorType)
    lanes = typ.num_elements
    width = ctx.width[value]
    target_width = width if ctx.target.movmsk(width) is not None else 8
    movmsk = ctx.target.movmsk(target_width)
    assert movmsk is not None
    name, operand_type = movmsk
    mask = _mask(ctx, anchor, value, target_width)
    per_chunk = 128 // target_width
    result_type = IntegerType(bits)
    parts: list[Value] = []
    for first in range(0, lanes, per_chunk):
        count = min(per_chunk, lanes - first)
        indices = [
            ConstantInt(IntegerType(32), first + i)
            if i < count
            else UndefValue(IntegerType(32))
            for i in range(per_chunk)
        ]
        chunk = _emit(
            anchor,
            ops.I_ShuffleVector,
            VectorType(IntegerType(target_width), per_chunk),
            [
                mask,
                _constant(anchor, PoisonValue(g.value_type(mask))),
                _constant(
                    anchor,
                    ConstantVector(VectorType(IntegerType(32), per_chunk), indices),
                ),
            ],
        )
        if g.value_type(chunk) != operand_type:
            chunk = _emit(anchor, ops.I_BitCast, operand_type, [chunk])
        part = _call(anchor, name, IntegerType(32), [chunk])
        if count < per_chunk:
            part = _emit(
                anchor,
                ops.I_And,
                IntegerType(32),
                [part, _int(anchor, 32, (1 << count) - 1)],
            )
        if first // per_chunk % 2:
            high = _emit(
                anchor, ops.I_Shl, IntegerType(32), [part, _int(anchor, 32, per_chunk)]
            )
            parts[-1] = _emit(anchor, ops.I_Or, IntegerType(32), [parts[-1], high])
        else:
            parts.append(part)
    result: Value | None = None
    for n, part in enumerate(parts):
        if bits != 32:
            part = _emit(
                anchor, ops.I_ZExt if bits > 32 else ops.I_Trunc, result_type, [part]
            )
        if n:
            part = _emit(
                anchor,
                ops.I_Shl,
                result_type,
                [part, _int(anchor, bits, 2 * per_chunk * n)],
            )
        result = (
            part
            if result is None
            else _emit(anchor, ops.I_Or, result_type, [result, part])
        )
    assert result is not None
    return result


def _int(anchor: Operation, bits: int, number: int) -> Value:
    if number >= 1 << (bits - 1):
        number -= 1 << bits
    return _constant(anchor, ConstantInt(IntegerType(bits), number))


def _read(ctx: _Context, user: Operation, value: Value) -> None:
    """Replace `user`, reading mask `value` and making no mask; a masked
    access reads the integer mask instead."""
    name = user.name
    if name is ops.I_BuiltinCall and masked_kind(user) is not None:
        *_, typ = masked_parts(user)
        bits = _data_bits(ctx, typ)
        assert bits is not None
        set_masked_mask(user, _mask(ctx, user, value, bits))
        return
    inputs = g.data_inputs(user)
    result = user.results[0]
    typ = g.value_type(result)
    replacement: Value
    if name is ops.I_Select:
        assert isinstance(typ, VectorType)
        bits = _element_bits(typ.element_type)
        assert bits is not None
        integer = VectorType(IntegerType(bits), typ.num_elements)
        a, b = inputs[1:]
        if typ != integer:
            a = _emit(user, ops.I_BitCast, integer, [a])
            b = _emit(user, ops.I_BitCast, integer, [b])
        replacement = _blend(user, _mask(ctx, user, value, bits), a, b)
        if typ != integer:
            replacement = _emit(user, ops.I_BitCast, typ, [replacement])
    elif name in (ops.I_ZExt, ops.I_SExt):
        assert isinstance(typ, VectorType) and isinstance(typ.element_type, IntegerType)
        bits = typ.element_type.bits
        replacement = _mask(ctx, user, value, bits)
        if name is ops.I_ZExt:
            replacement = _emit(
                user,
                ops.I_And,
                typ,
                [replacement, _splat(user, typ.num_elements, bits, 1)],
            )
    elif name is ops.I_ExtractElement:
        # The lane's sign bit from the mask's sign bits, which every extract
        # of the mask shares.
        vector = g.value_type(value)
        assert isinstance(vector, VectorType)
        bits = max(8, 1 << (vector.num_elements - 1).bit_length())
        if value not in ctx.bits:
            ctx.bits[value] = _sign_bits(
                ctx, _after_definition(ctx, value), value, bits
            )
        word = ctx.bits[value]
        index = g.int_constant(inputs[1])
        assert index is not None
        if index:
            word = _emit(
                user, ops.I_LShr, IntegerType(bits), [word, _int(user, bits, index)]
            )
        replacement = _emit(user, ops.I_Trunc, typ_i1, [word])
    elif name is ops.I_BitCast:
        assert isinstance(typ, IntegerType)
        replacement = _sign_bits(ctx, user, value, max(typ.bits, 8))
        if g.value_type(replacement) != typ:
            replacement = _emit(user, ops.I_Trunc, typ, [replacement])
    else:
        assert name is ops.I_BuiltinCall
        kind = user.props(BuiltinCallProperties).callee_name.split(".")[3]
        vector = g.value_type(value)
        assert isinstance(vector, VectorType)
        lanes = vector.num_elements
        folded = _fold_chunks(ctx, user, value, kind) if kind != "xor" else None
        if folded is not None:
            value, lanes = folded
        bits = max(8, 1 << (lanes - 1).bit_length())
        word = _sign_bits(ctx, user, value, bits)
        word_type = IntegerType(bits)
        if kind == "or":
            replacement = _emit(
                user,
                ops.I_ICmp,
                typ_i1,
                [word, _int(user, bits, 0)],
                {"pred": Predicate.NE},
            )
        elif kind == "and":
            replacement = _emit(
                user,
                ops.I_ICmp,
                typ_i1,
                [word, _int(user, bits, (1 << lanes) - 1)],
                {"pred": Predicate.EQ},
            )
        else:
            count = _call(user, f"llvm.ctpop.i{bits}", word_type, [word])
            replacement = _emit(user, ops.I_Trunc, typ_i1, [count])
    replace_uses_with(result, replacement)
    # A reduction orders nothing: what came after it follows what came before.
    states = [r for r in user.results if r.type is type_state]
    if states:
        before = [o.value for o in user.operands if o.value.type is type_state]
        assert len(states) == 1 and len(before) == 1
        replace_uses_with(states[0], before[0])
    ctx.dead.append(user)


def _fold_chunks(
    ctx: _Context, anchor: Operation, value: Value, kind: str
) -> tuple[Value, int] | None:
    """For an `or` or `and` reduction of a mask wider than a register: its
    128-bit chunks or-ed or and-ed together into one, whose sign bits answer
    the reduction as the whole mask's would, as LLVM does."""
    typ = g.value_type(value)
    assert isinstance(typ, VectorType)
    width = ctx.width[value]
    per_chunk = 128 // width
    if typ.num_elements <= per_chunk or typ.num_elements % per_chunk:
        return None
    mask = _mask(ctx, anchor, value, width)
    chunk_type = VectorType(IntegerType(width), per_chunk)
    index_type = IntegerType(32)
    result: Value | None = None
    for first in range(0, typ.num_elements, per_chunk):
        chunk = _emit(
            anchor,
            ops.I_ShuffleVector,
            chunk_type,
            [
                mask,
                _constant(anchor, PoisonValue(g.value_type(mask))),
                _constant(
                    anchor,
                    ConstantVector(
                        VectorType(index_type, per_chunk),
                        [ConstantInt(index_type, first + i) for i in range(per_chunk)],
                    ),
                ),
            ],
        )
        result = (
            chunk
            if result is None
            else _emit(
                anchor,
                ops.I_Or if kind == "or" else ops.I_And,
                chunk_type,
                [result, chunk],
            )
        )
    assert result is not None
    # A new mask of the same width, for _sign_bits() to read.
    folded = _emit(anchor, ops.I_Freeze, chunk_type, [result])
    ctx.width[folded] = width
    ctx.new[folded] = folded
    return folded, per_chunk


def _constant_selects(ctx: _Context) -> bool:
    """Selects of data under a constant mask: the operand where every lane
    takes the same, else a blend with the mask as integer constant."""
    changed = False
    for block in ctx.function:
        for operation in list(block.operations):
            if operation.name is not ops.I_Select or not operation.results:
                continue
            cond, a, b = g.data_inputs(operation)
            if not _is_mask(cond) or not _is_constant(cond):
                continue
            lanes = _constant_mask(cond)
            typ = g.value_type(operation.results[0])
            if lanes is None or not isinstance(typ, VectorType):
                continue
            bits = _element_bits(typ.element_type)
            if bits is None:
                continue
            if all(lane is not False for lane in lanes):
                replacement = a
            elif all(lane is not True for lane in lanes):
                replacement = b
            else:
                integer = VectorType(IntegerType(bits), typ.num_elements)
                x, y = a, b
                if typ != integer:
                    x = _emit(operation, ops.I_BitCast, integer, [x])
                    y = _emit(operation, ops.I_BitCast, integer, [y])
                replacement = _blend(
                    operation, _integer_constant(operation, lanes, bits), x, y
                )
                if typ != integer:
                    replacement = _emit(operation, ops.I_BitCast, typ, [replacement])
            replace_uses_with(operation.results[0], replacement)
            for operand in operation.operands:
                operand.clear()
            invalidate_operation(operation)
            changed = True
    return changed


def lower_vector_masks(
    function: MIFunction,
    target: MaskTarget,
    exclude: set[Value] | None = None,
) -> bool:
    """Replace the masks of supported groups by integer masks (see the module
    documentation). Groups with a mask in `exclude` stay."""
    layout = function.data_layout
    ctx = _Context(function, layout, target)
    changed = _constant_selects(ctx)
    groups = _lowered_groups(ctx, exclude or set())
    if not groups:
        return changed
    for group in groups:
        _widths(ctx, group)
    # Block arguments first, so that loops find their masks.
    arguments: list[Value] = []
    for group in groups:
        for value in group:
            if isinstance(value.owner, Block):
                typ = g.value_type(value)
                assert isinstance(typ, VectorType)
                ctx.new[value] = value.owner.add_argument(
                    LLVMValueType(
                        VectorType(IntegerType(ctx.width[value]), typ.num_elements)
                    )
                )
                arguments.append(value)
    members = {value for group in groups for value in group}
    for group in groups:
        for value in group:
            _make(ctx, value)
    for argument in arguments:
        assert isinstance(argument.owner, Block)
        for edge in argument.owner.ins:
            passed = edge.operands[argument.number].value
            anchor = edge.source.terminator()
            edge.add_operand(_mask(ctx, anchor, passed, ctx.width[argument]))
    readers: list[tuple[Operation, Value]] = []
    for value in members:
        for use in list(value.uses):
            if isinstance(use, BlockEdgeOperand):
                continue
            assert isinstance(use, OpOperand)
            user = use.owner
            if any(result in members for result in user.results):
                continue
            if user.name is ops.I_SExt and ctx.new.get(value) is user.results[0]:
                continue  # The compare's own extension.
            readers.append((user, value))
    for user, value in dict.fromkeys(readers):
        _read(ctx, user, value)
    # Old mask operations go; compares stay, read by their extension.
    for operation in ctx.dead:
        for operand in operation.operands:
            operand.clear()
    for argument in arguments:
        remove_block_argument(argument)
    for operation in ctx.dead:
        if operation.block is not INVALID_BLOCK:
            for result in operation.results:
                assert not result.uses, operation
            invalidate_operation(operation)
    return True
