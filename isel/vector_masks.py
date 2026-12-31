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
  of an integer vector (`0 - (x & 1)`), by a `bitcast` of an `iN` where
  the target has an intrinsic for it (`MaskTarget.from_bits()`), by
  `and`/`or`/`xor`, `select`,
  `freeze`, `shufflevector` and `insertelement` of masks, or as block
  arguments; mask constants become integer constants;
- read by a `select` of data, a blend `(m & a) | (~m & b)` at the data's lane
  width, the data bitcast to integers if it is floating point; by `zext`
  (`m & 1`) and `sext` (the mask) to integer vectors; by `extractelement`
  (the lane's bit of the mask's sign bits, which all extracts of a mask
  share); by a `bitcast` to `iN` and the `or`, `and` and
  `xor` reductions, which take the mask's sign bits with the target's
  `movmsk` intrinsic (`MaskTarget.movmsk()`) on each 128-bit chunk, or
  with one intrinsic of the whole mask where the target has it
  (`MaskTarget.whole_movmsk()`); by a
  masked load or store the target keeps (isel/masked_memory.py), which
  then reads the mask at the data's lane width (`set_masked_mask()`); by
  a target call that names its mask argument and the width it reads it at
  (`MaskTarget.mask_argument()`, `set_mask_argument()`), such as x86's
  compress and expand.

Masks of different widths meet through integer `sext`/`trunc` of the masks.
A mask made from masks of different widths takes the width that needs the
fewest such conversions, counting the widths its readers take it at
(`_settle_widths()`); without a difference, that of its first source.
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

from collections.abc import Set as AbstractSet
from dataclasses import dataclass, field

from ir.ir import (
    INVALID_BLOCK,
    Block,
    BlockEdgeOperand,
    Operation,
    OpOperand,
    Value,
    value_block,
)
from ir.mutate import invalidate_operation, remove_block_argument, replace_uses_with
from isel import generic_ops as ops
from isel import matchers as g
from isel.call_state import UNORDERED_ATTRIBUTES
from isel.calls import build_call, build_call_properties, callee_properties
from isel.generic_build import build_constant, build_value, function_of
from isel.generic_ops import (
    BinOpProperties,
    BuiltinCallProperties,
    CastProperties,
    CompareProperties,
    LLVMValueType,
)
from isel.masked_memory import masked_kind, masked_parts, set_masked_mask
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
from mir.mioperation import MIOperationName, MIOperationProperties
from mir.mistate import type_state

from .rewrite_utils import declare_function

_I1 = LLVMValueType(typ_i1)
_I32 = LLVMValueType(IntegerType(32))


class MaskTarget:
    """What the target compares and how it reads a mask's sign bits."""

    __slots__ = ()

    def compare_width(self, compare: Operation) -> int | None:
        """The lane width of the mask a vector `icmp`/`fcmp` makes, None if
        it has no packed form."""
        raise NotImplementedError

    def read_mask_bits(self, user: Operation, lanes: Value) -> Value | None:
        """Lower a scalar bitcast, extract or reduction of the mask from
        its all-ones or zero lanes. None keeps the shared sign-bit path.
        The caller replaces the reader and threads its state.
        """
        return None

    def movmsk(self, width: int) -> tuple[str, VectorType] | None:
        """The intrinsic returning an `i32` with the sign bit of each lane of
        a 128-bit mask of `width`-bit lanes, and the vector type it takes;
        None if there is none for the width."""
        raise NotImplementedError

    def whole_movmsk(self, typ: VectorType) -> tuple[str, IntegerType] | None:
        """An intrinsic that takes the sign bits of all lanes of a mask of
        type `typ` at once, lane 0 lowest, and the integer it returns;
        None where the chunks of `movmsk()` take them."""
        return None

    def from_bits(
        self, typ: VectorType, read: AbstractSet[int]
    ) -> tuple[str, int] | None:
        """An intrinsic that makes the lanes of a mask of type `typ`
        (`<N x i1>`) from the bits of an `iN`, lane 0 from bit 0, and the
        lane width it makes them at, one of `read` where the target can;
        None where a mask made so stays `<N x i1>`. Whether there is one
        does not depend on `read`."""
        return None

    def mask_argument(self, call: Operation) -> tuple[int, int] | None:
        """For a target call that reads a mask under its own rules, which
        the target selects only with an integer mask, the index of its mask
        argument and the lane width it reads the mask at; None for others."""
        return None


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
    if name is ops.I_BitCast:
        return _bits_width(ctx, operation, frozenset()) is not None
    return False


def _bits_width(
    ctx: _Context, operation: Operation, read: AbstractSet[int]
) -> int | None:
    """The lane width at which the target makes the mask a `bitcast` of an
    `iN` defines, whose group is read at the widths `read`
    (`MaskTarget.from_bits()`), None if it does not."""
    source = g.value_type(operation.operands[0].value)
    if not isinstance(source, IntegerType):
        return None
    typ = g.value_type(operation.results[0])
    assert isinstance(typ, VectorType)
    made = ctx.target.from_bits(typ, read)
    return made[1] if made is not None else None


def _read_widths(ctx: _Context, value: Value, members: AbstractSet[Value]) -> set[int]:
    """The lane widths at which the readers of mask `value` that make no
    mask of `members` take it."""
    widths: set[int] = set()
    for use in value.uses:
        if isinstance(use, BlockEdgeOperand):
            continue
        assert isinstance(use, OpOperand)
        user = use.owner
        if any(result in members for result in user.results):
            continue
        width = _read_width(ctx, user)
        if width is not None:
            widths.add(width)
    return widths


def _reads_mask(ctx: _Context, operation: Operation, value: Value) -> bool:
    """Whether `operation`, reading mask `value` and making no mask, has an
    integer form."""
    name = operation.name
    inputs = g.data_inputs(operation)
    # The data result: a store has only its state.
    result = next((v for v in operation.results if v.type is not type_state), None)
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
    if name is ops.I_BuiltinCall and (reader := ctx.target.mask_argument(operation)):
        index, _ = reader
        arguments = g.call_arguments(operation)
        return arguments[index] is value and arguments.count(value) == 1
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
    lanes are read one by one. False for a group with a mask made from the
    bits of an integer whose lanes are read one by one: those are bit
    tests of the integer."""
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
    # A lane of an integer's bits is a bit test of the integer.
    return not lanes_only or not any(
        isinstance(v.owner, Operation) and v.owner.name is ops.I_BitCast for v in group
    )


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
    members = set(group)
    read = {width for value in group for width in _read_widths(ctx, value, members)}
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
            elif owner.name is ops.I_BitCast:
                width = _bits_width(ctx, owner, read)
                assert width is not None
                ctx.width[value] = width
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
    _settle_widths(ctx, group)


def _read_width(ctx: _Context, user: Operation) -> int | None:
    """The lane width at which `user`, which makes no mask, reads one
    (`_read()`); `None` where it takes the mask's sign bits at any width."""
    name = user.name
    if name is ops.I_BuiltinCall:
        if (reader := ctx.target.mask_argument(user)) is not None:
            return reader[1]
        if masked_kind(user) is None:
            return None
        *_, typ = masked_parts(user)
        return _data_bits(ctx, typ)
    if name in (ops.I_Select, ops.I_ZExt, ops.I_SExt):
        typ = g.value_type(user.results[0])
        assert isinstance(typ, VectorType)
        return _element_bits(typ.element_type)
    return None


def _settle_widths(ctx: _Context, group: list[Value]) -> None:
    """Give the masks made from masks the lane widths that need the fewest
    conversions.

    `_widths()` gave each the width of its first source. A mask of 64-bit
    compares combined with one of 32-bit compares for a masked store of
    32-bit lanes would so be widened, combined and narrowed again, where
    the narrowed first mask, which a masked load reads anyway, combines
    with the second as it is. Conversions are counted as `_mask()` makes
    them, one for each mask and width (`_conversions()`). First the masks
    that mask operations join take one width together, then single masks
    change theirs, each time only where that leaves strictly fewer
    conversions, and to the narrowest such width: fewer pieces carry it.

    Masks that no compare or truncation feeds, lanes inserted one by one or
    constants, keep the default width: no mask arrives in lanes of its own
    there, and what building byte lanes from scalars costs is not a count
    of conversions."""
    members = set(group)
    made = [
        value
        for value in group
        if isinstance(value.owner, Block)
        or (
            isinstance(value.owner, Operation)
            and value.owner.name
            not in (ops.I_ICmp, ops.I_FCmp, ops.I_Trunc, ops.I_BitCast)
        )
    ]
    if not made:
        return
    sources: dict[Value, list[Value]] = {}
    for value in made:
        owner = value.owner
        if isinstance(owner, Block):
            passed = [edge.operands[value.number].value for edge in owner.ins]
        else:
            assert isinstance(owner, Operation)
            passed = [operand.value for operand in owner.operands]
        sources[value] = list(dict.fromkeys(v for v in passed if v in members))
    # The widths at which readers that make no mask take each mask.
    taken = {value: _read_widths(ctx, value, members) for value in group}
    candidates = sorted({ctx.width[value] for value in group}.union(*taken.values()))
    if len(candidates) < 2:
        return
    best = _conversions(ctx, sources, taken)
    # The made masks that are sources of one another go together.
    cluster_of: dict[Value, list[Value]] = {}
    clusters: list[list[Value]] = []
    for value in made:
        cluster_of[value] = [value]
        clusters.append(cluster_of[value])
    for value in made:
        for source in sources[value]:
            other = cluster_of.get(source)
            mine = cluster_of[value]
            if other is not None and other is not mine:
                other.extend(mine)
                for member in mine:
                    cluster_of[member] = other
                mine.clear()
    # Those with a source of a width of its own: a compare or a truncation.
    settled = [
        cluster
        for cluster in clusters
        if any(
            source not in cluster_of for value in cluster for source in sources[value]
        )
    ]
    for cluster in settled:
        chosen = [ctx.width[value] for value in cluster]
        for width in candidates:
            for value in cluster:
                ctx.width[value] = width
            count = _conversions(ctx, sources, taken)
            if count < best:
                best, chosen = count, [width] * len(cluster)
        for value, width in zip(cluster, chosen, strict=True):
            ctx.width[value] = width
    changed = True
    while changed:
        changed = False
        for value in (value for cluster in settled for value in cluster):
            chosen_width = ctx.width[value]
            for width in candidates:
                ctx.width[value] = width
                count = _conversions(ctx, sources, taken)
                if count < best:
                    best, chosen_width, changed = count, width, True
            ctx.width[value] = chosen_width


def _conversions(
    ctx: _Context,
    sources: dict[Value, list[Value]],
    taken: dict[Value, set[int]],
) -> int:
    """How many conversions of masks to other lane widths the widths of
    `ctx` need: of the sources of each mask made from masks to its width,
    and of each mask to the widths its readers take it at. Readers share
    the conversion of a mask to a width."""
    converted: set[tuple[Value, int]] = set()
    for value, widths in taken.items():
        own = ctx.width[value]
        for width in widths:
            if width != own:
                converted.add((value, width))
    for value, passed in sources.items():
        width = ctx.width[value]
        for source in passed:
            if ctx.width[source] != width:
                converted.add((source, width))
    return len(converted)


def _integer_vector(bits: int, lanes: int) -> LLVMValueType:
    return LLVMValueType(VectorType(IntegerType(bits), lanes))


def _constant(block: Block, constant: Constant) -> Value:
    return build_constant(function_of(block), constant)


def _splat(block: Block, lanes: int, bits: int, number: int) -> Value:
    element = IntegerType(bits)
    value = ConstantInt(element, number)
    return _constant(block, ConstantVector(VectorType(element, lanes), [value] * lanes))


def _integer_constant(block: Block, lanes: list[bool | None], bits: int) -> Value:
    element = IntegerType(bits)
    return _constant(
        block,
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


def _at_definition(ctx: _Context, value: Value) -> Block:
    """The block for what all readers of mask `value` share: the one that
    defines its integer mask, which dominates every reader; the block of
    the first reader need not dominate the others."""
    return value_block(ctx.new[value])


def _mask(ctx: _Context, block: Block, value: Value, bits: int) -> Value:
    """`value`, a mask of the group or a constant one, as `bits`-bit lanes."""
    lanes = _constant_mask(value) if _is_constant(value) else None
    if lanes is not None:
        return _integer_constant(block, lanes, bits)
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
    result = build_value(
        _at_definition(ctx, value),
        ops.I_SExt if bits > width else ops.I_Trunc,
        _integer_vector(bits, typ.num_elements),
        [base],
        CastProperties(),
    )
    ctx.converted[key] = result
    return result


def _not(block: Block, mask: Value) -> Value:
    typ = g.value_type(mask)
    assert isinstance(typ, VectorType)
    assert isinstance(typ.element_type, IntegerType)
    ones = _splat(block, typ.num_elements, typ.element_type.bits, -1)
    return build_value(
        block, ops.I_Xor, LLVMValueType(typ), [mask, ones], BinOpProperties()
    )


def _blend(block: Block, mask: Value, a: Value, b: Value) -> Value:
    """`(mask & a) | (~mask & b)`, with simpler forms for zero or all-ones
    operands."""
    typ = LLVMValueType(g.value_type(a))
    a_lanes = _constant_mask_int(a)
    b_lanes = _constant_mask_int(b)
    if b_lanes == "zero":
        return build_value(block, ops.I_And, typ, [mask, a], BinOpProperties())
    if a_lanes == "zero":
        return build_value(
            block, ops.I_And, typ, [_not(block, mask), b], BinOpProperties()
        )
    if a_lanes == "ones":
        return build_value(block, ops.I_Or, typ, [mask, b], BinOpProperties())
    if b_lanes == "ones":
        return build_value(
            block, ops.I_Or, typ, [_not(block, mask), a], BinOpProperties()
        )
    taken = build_value(block, ops.I_And, typ, [mask, a], BinOpProperties())
    other = build_value(
        block, ops.I_And, typ, [_not(block, mask), b], BinOpProperties()
    )
    return build_value(block, ops.I_Or, typ, [taken, other], BinOpProperties())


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
    mask_type = _integer_vector(width, typ.num_elements)
    assert isinstance(owner, Operation)
    name = owner.name
    inputs = g.data_inputs(owner)
    if name in (ops.I_ICmp, ops.I_FCmp):
        ctx.new[value] = build_value(
            owner.block, ops.I_SExt, mask_type, [value], CastProperties()
        )
        return
    ctx.dead.append(owner)
    if name is ops.I_Trunc:
        low = build_value(
            owner.block,
            ops.I_And,
            mask_type,
            [inputs[0], _splat(owner.block, typ.num_elements, width, 1)],
            BinOpProperties(),
        )
        zero = _splat(owner.block, typ.num_elements, width, 0)
        ctx.new[value] = build_value(
            owner.block, ops.I_Sub, mask_type, [zero, low], BinOpProperties()
        )
    elif name in _MASK_LOGIC:
        assert isinstance(name, MIOperationName)
        operands = [_mask(ctx, owner.block, v, width) for v in inputs]
        ctx.new[value] = build_value(
            owner.block,
            name,
            mask_type,
            operands,
            MIOperationProperties() if name is ops.I_Freeze else BinOpProperties(),
        )
    elif name is ops.I_BitCast:
        made = ctx.target.from_bits(typ, {width})
        assert made is not None and made[1] == width
        ctx.new[value] = _call(owner.block, made[0], mask_type.llvm_type, [inputs[0]])
    elif name is ops.I_Select:
        c, a, b = (_mask(ctx, owner.block, v, width) for v in inputs)
        ctx.new[value] = _blend(owner.block, c, a, b)
    elif name is ops.I_ShuffleVector:
        a, b = (_mask(ctx, owner.block, v, width) for v in inputs[:2])
        ctx.new[value] = build_value(
            owner.block, name, mask_type, [a, b, inputs[2]], MIOperationProperties()
        )
    elif name is ops.I_InsertElement:
        element = build_value(
            owner.block,
            ops.I_SExt,
            LLVMValueType(IntegerType(width)),
            [inputs[1]],
            CastProperties(),
        )
        ctx.new[value] = build_value(
            owner.block,
            name,
            mask_type,
            [_mask(ctx, owner.block, inputs[0], width), element, inputs[2]],
            MIOperationProperties(),
        )
    else:
        raise AssertionError(f"no integer form for mask {name.name}")


def _make_dependencies(ctx: _Context, value: Value) -> None:
    """Materialize mask definitions before their readers in unscheduled MIR."""
    stack = [value]
    while stack:
        current = stack[-1]
        owner = current.owner
        assert isinstance(owner, Operation)
        for operand in owner.operands:
            source = operand.value
            if source in ctx.width and source not in ctx.new:
                stack.append(source)
                break
        else:
            _make(ctx, stack.pop())


def _call(block: Block, name: str, typ: Type, arguments: list[Value]) -> Value:
    function_type = FunctionType(typ, tuple(g.value_type(v) for v in arguments), False)
    callee = declare_function(function_of(block), name, function_type)
    return build_call(
        block,
        typ,
        [_constant(block, callee), *arguments],
        build_call_properties(
            ops.I_BuiltinCall,
            {
                "attributes": UNORDERED_ATTRIBUTES,
                "function_type": function_type,
                "num_arguments": len(arguments),
                "argument_attributes": (),
            },
        ),
    ).results[0]


def _sign_bits(ctx: _Context, block: Block, value: Value, bits: int) -> Value:
    """An `iN` (N the lanes, at most 64) of the mask's lanes, lane 0 lowest,
    from the target's `movmsk` on each 128-bit chunk. Each pair of chunks
    joins in 32 bits first, `movmsk(lo) | movmsk(hi) << lanes`, the result
    of one `movmsk` of both, which a target with such an instruction for
    256 bits makes of it once their vector stays whole (x86's
    `R_JOIN_MOVMSK_PAIRS`)."""
    typ = g.value_type(value)
    assert isinstance(typ, VectorType)
    lanes = typ.num_elements
    width = ctx.width[value]
    target_width = width if ctx.target.movmsk(width) is not None else 8
    movmsk = ctx.target.movmsk(target_width)
    assert movmsk is not None
    name, operand_type = movmsk
    mask = _mask(ctx, block, value, target_width)
    whole = ctx.target.whole_movmsk(g.value_type(mask))  # ty: ignore[invalid-argument-type]
    if whole is not None:
        whole_name, whole_type = whole
        bits_of = _call(block, whole_name, whole_type, [mask])
        if whole_type.bits == bits:
            return bits_of
        return build_value(
            block,
            ops.I_ZExt if bits > whole_type.bits else ops.I_Trunc,
            LLVMValueType(IntegerType(bits)),
            [bits_of],
            CastProperties(),
        )
    per_chunk = 128 // target_width
    result_type = LLVMValueType(IntegerType(bits))
    chunk_type = _integer_vector(target_width, per_chunk)
    parts: list[Value] = []
    for first in range(0, lanes, per_chunk):
        count = min(per_chunk, lanes - first)
        indices = [
            ConstantInt(IntegerType(32), first + i)
            if i < count
            else UndefValue(IntegerType(32))
            for i in range(per_chunk)
        ]
        chunk = build_value(
            block,
            ops.I_ShuffleVector,
            chunk_type,
            [
                mask,
                _constant(block, PoisonValue(g.value_type(mask))),
                _constant(
                    block,
                    ConstantVector(VectorType(IntegerType(32), per_chunk), indices),
                ),
            ],
            MIOperationProperties(),
        )
        if g.value_type(chunk) != operand_type:
            chunk = build_value(
                block,
                ops.I_BitCast,
                LLVMValueType(operand_type),
                [chunk],
                CastProperties(),
            )
        part = _call(block, name, _I32.llvm_type, [chunk])
        if count < per_chunk:
            part = build_value(
                block,
                ops.I_And,
                _I32,
                [part, _int(block, 32, (1 << count) - 1)],
                BinOpProperties(),
            )
        if first // per_chunk % 2:
            high = build_value(
                block,
                ops.I_Shl,
                _I32,
                [part, _int(block, 32, per_chunk)],
                BinOpProperties(),
            )
            parts[-1] = build_value(
                block, ops.I_Or, _I32, [parts[-1], high], BinOpProperties()
            )
        else:
            parts.append(part)
    result: Value | None = None
    for n, part in enumerate(parts):
        if bits != 32:
            part = build_value(
                block,
                ops.I_ZExt if bits > 32 else ops.I_Trunc,
                result_type,
                [part],
                CastProperties(),
            )
        if n:
            part = build_value(
                block,
                ops.I_Shl,
                result_type,
                [part, _int(block, bits, 2 * per_chunk * n)],
                BinOpProperties(),
            )
        result = (
            part
            if result is None
            else build_value(
                block, ops.I_Or, result_type, [result, part], BinOpProperties()
            )
        )
    assert result is not None
    return result


def _int(block: Block, bits: int, number: int) -> Value:
    if number >= 1 << (bits - 1):
        number -= 1 << bits
    return _constant(block, ConstantInt(IntegerType(bits), number))


def _read(ctx: _Context, user: Operation, value: Value) -> None:
    """Replace `user`, reading mask `value` and making no mask; a masked
    access reads the integer mask instead."""
    block = user.block
    name = user.name
    if name is ops.I_BuiltinCall and masked_kind(user) is not None:
        *_, typ = masked_parts(user)
        bits = _data_bits(ctx, typ)
        assert bits is not None
        set_masked_mask(user, _mask(ctx, block, value, bits))
        return
    if name is ops.I_BuiltinCall and (reader := ctx.target.mask_argument(user)):
        index, bits = reader
        set_mask_argument(user, index, _mask(ctx, block, value, bits))
        return
    inputs = g.data_inputs(user)
    result = user.results[0]
    typ = g.value_type(result)
    replacement: Value
    if name is ops.I_Select:
        assert isinstance(typ, VectorType)
        bits = _element_bits(typ.element_type)
        assert bits is not None
        integer = _integer_vector(bits, typ.num_elements)
        a, b = inputs[1:]
        if typ != integer.llvm_type:
            a = build_value(block, ops.I_BitCast, integer, [a], CastProperties())
            b = build_value(block, ops.I_BitCast, integer, [b], CastProperties())
        replacement = _blend(block, _mask(ctx, block, value, bits), a, b)
        if typ != integer.llvm_type:
            replacement = build_value(
                block,
                ops.I_BitCast,
                LLVMValueType(typ),
                [replacement],
                CastProperties(),
            )
    elif name in (ops.I_ZExt, ops.I_SExt):
        assert isinstance(typ, VectorType) and isinstance(typ.element_type, IntegerType)
        bits = typ.element_type.bits
        replacement = _mask(ctx, block, value, bits)
        if name is ops.I_ZExt:
            replacement = build_value(
                block,
                ops.I_And,
                LLVMValueType(typ),
                [replacement, _splat(block, typ.num_elements, bits, 1)],
                BinOpProperties(),
            )
    elif (handled := ctx.target.read_mask_bits(user, ctx.new[value])) is not None:
        replacement = handled
    elif name is ops.I_ExtractElement:
        # The lane's sign bit from the mask's sign bits, which every extract
        # of the mask shares.
        vector = g.value_type(value)
        assert isinstance(vector, VectorType)
        bits = max(8, 1 << (vector.num_elements - 1).bit_length())
        if value not in ctx.bits:
            ctx.bits[value] = _sign_bits(ctx, _at_definition(ctx, value), value, bits)
        word = ctx.bits[value]
        index = g.int_constant(inputs[1])
        assert index is not None
        if index:
            word = build_value(
                block,
                ops.I_LShr,
                LLVMValueType(IntegerType(bits)),
                [word, _int(block, bits, index)],
                BinOpProperties(),
            )
        replacement = build_value(block, ops.I_Trunc, _I1, [word], CastProperties())
    elif name is ops.I_BitCast:
        assert isinstance(typ, IntegerType)
        replacement = _sign_bits(ctx, block, value, max(typ.bits, 8))
        if g.value_type(replacement) != typ:
            replacement = build_value(
                block, ops.I_Trunc, LLVMValueType(typ), [replacement], CastProperties()
            )
    else:
        assert name is ops.I_BuiltinCall
        kind = user.props(BuiltinCallProperties).callee_name.split(".")[3]
        vector = g.value_type(value)
        assert isinstance(vector, VectorType)
        lanes = vector.num_elements
        folded = _fold_chunks(ctx, block, value, kind) if kind != "xor" else None
        if folded is not None:
            value, lanes = folded
        bits = max(8, 1 << (lanes - 1).bit_length())
        word = _sign_bits(ctx, block, value, bits)
        word_type = IntegerType(bits)
        if kind == "or":
            replacement = build_value(
                block,
                ops.I_ICmp,
                _I1,
                [word, _int(block, bits, 0)],
                CompareProperties(pred=Predicate.NE),
            )
        elif kind == "and":
            replacement = build_value(
                block,
                ops.I_ICmp,
                _I1,
                [word, _int(block, bits, (1 << lanes) - 1)],
                CompareProperties(pred=Predicate.EQ),
            )
        else:
            count = _call(block, f"llvm.ctpop.i{bits}", word_type, [word])
            replacement = build_value(
                block, ops.I_Trunc, _I1, [count], CastProperties()
            )
    replace_uses_with(result, replacement)
    # A reduction orders nothing: what came after it follows what came before.
    states = [r for r in user.results if r.type is type_state]
    if states:
        before = [o.value for o in user.operands if o.value.type is type_state]
        assert len(states) == 1 and len(before) == 1
        replace_uses_with(states[0], before[0])
    ctx.dead.append(user)


def _fold_chunks(
    ctx: _Context, block: Block, value: Value, kind: str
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
    mask = _mask(ctx, block, value, width)
    chunk_type = _integer_vector(width, per_chunk)
    index_type = IntegerType(32)
    result: Value | None = None
    for first in range(0, typ.num_elements, per_chunk):
        chunk = build_value(
            block,
            ops.I_ShuffleVector,
            chunk_type,
            [
                mask,
                _constant(block, PoisonValue(g.value_type(mask))),
                _constant(
                    block,
                    ConstantVector(
                        VectorType(index_type, per_chunk),
                        [ConstantInt(index_type, first + i) for i in range(per_chunk)],
                    ),
                ),
            ],
            MIOperationProperties(),
        )
        result = (
            chunk
            if result is None
            else build_value(
                block,
                ops.I_Or if kind == "or" else ops.I_And,
                chunk_type,
                [result, chunk],
                BinOpProperties(),
            )
        )
    assert result is not None
    # A new mask of the same width, for _sign_bits() to read.
    folded = build_value(
        block, ops.I_Freeze, chunk_type, [result], MIOperationProperties()
    )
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
                integer = _integer_vector(bits, typ.num_elements)
                x, y = a, b
                if typ != integer.llvm_type:
                    x = build_value(
                        operation.block, ops.I_BitCast, integer, [x], CastProperties()
                    )
                    y = build_value(
                        operation.block, ops.I_BitCast, integer, [y], CastProperties()
                    )
                replacement = _blend(
                    operation.block,
                    _integer_constant(operation.block, lanes, bits),
                    x,
                    y,
                )
                if typ != integer.llvm_type:
                    replacement = build_value(
                        operation.block,
                        ops.I_BitCast,
                        LLVMValueType(typ),
                        [replacement],
                        CastProperties(),
                    )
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
    changed |= _constant_mask_arguments(ctx)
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
                    _integer_vector(ctx.width[value], typ.num_elements)
                )
                arguments.append(value)
    # In group order, visiting dependencies first when a rewrite appended
    # their definitions after a reader.
    members = dict.fromkeys(value for group in groups for value in group)
    for value in members:
        if value not in ctx.new:
            _make_dependencies(ctx, value)
    for argument in arguments:
        assert isinstance(argument.owner, Block)
        for edge in argument.owner.ins:
            passed = edge.operands[argument.number].value
            edge.add_operand(_mask(ctx, edge.source, passed, ctx.width[argument]))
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


def _constant_mask_arguments(ctx: _Context) -> bool:
    """Give the target calls of `MaskTarget.mask_argument()` that read a
    constant mask, which is in no group, its integer constant."""
    changed = False
    for block in ctx.function:
        for call in list(block.operations):
            if call.name is not ops.I_BuiltinCall:
                continue
            reader = ctx.target.mask_argument(call)
            if reader is None:
                continue
            index, bits = reader
            mask = g.call_arguments(call)[index]
            lanes = _constant_mask(mask) if _is_constant(mask) else None
            if lanes is not None:
                set_mask_argument(call, index, _integer_constant(block, lanes, bits))
                changed = True
    return changed


def extend_mask_arguments(function: MIFunction, target: MaskTarget) -> bool:
    """After `lower_vector_masks()`, give the target calls of
    `MaskTarget.mask_argument()` whose mask stayed `<N x i1>`, one that a
    function or a load returns or whose lanes a scalar choice selects, its
    sign extension: the target has no other form for them, and vector
    legalization extends the mask lane by lane."""
    changed = False
    for block in function:
        for call in list(block.operations):
            if call.name is not ops.I_BuiltinCall:
                continue
            reader = target.mask_argument(call)
            if reader is None:
                continue
            index, bits = reader
            mask = g.call_arguments(call)[index]
            if not _is_mask(mask):
                continue
            typ = g.value_type(mask)
            assert isinstance(typ, VectorType)
            extended = build_value(
                block,
                ops.I_SExt,
                _integer_vector(bits, typ.num_elements),
                [mask],
                CastProperties(),
            )
            set_mask_argument(call, index, extended)
            changed = True
    return changed


def set_mask_argument(call: Operation, index: int, mask: Value) -> None:
    """Make `call` read `mask`, an integer mask, as its argument `index`,
    with the function type that says so (`MaskTarget.mask_argument()`)."""
    call.operands[index].set(mask)
    properties = call.props(BuiltinCallProperties)
    old = properties.function_type
    parameters = list(old.parameter_types)
    parameters[index] = g.value_type(mask)
    properties.function_type = FunctionType(
        old.return_type, tuple(parameters), old.variable_arguments
    )
    target = declare_function(
        function_of(call), properties.callee_name, properties.function_type
    )
    call.properties = callee_properties(target, properties)
