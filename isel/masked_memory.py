"""Expand masked vector loads and stores in unscheduled generic MIR.

`rewrite_masked_memory()` runs before vector legalization, for targets without
masked memory instructions, as LLVM's ScalarizeMaskedMemIntrin does. Each
`llvm.masked.load`/`llvm.masked.store`/`llvm.masked.gather`/
`llvm.masked.scatter` becomes ordinary memory operations; a gather's or
scatter's lanes take their own addresses:

- with a mask of all ones, the vector load or store, or for a gather one
  load per lane, all from the call's state, as the lanes of a split load
  are; for a scatter one store per lane;
- with a mask of all zeros (`zeroinitializer`, a vector of `false`) or an
  undefined one, no access: a load's or gather's result is its
  pass-through, as LLVM's InstSimplify and InstCombine fold them;
- with another constant mask, one scalar access per active lane;
- with a variable mask, a branch per lane around its scalar access. The block
  splits at the call; what depends on the call moves to the last join, and
  each join takes the state and, for a load, the lane's value as arguments.

Lanes a mask turns off are not accessed: they may lie outside the object. A
load's result takes the pass-through operand there. The lanes keep the
call's order in the state chain. Effects the rest of the block orders
independently of the call come before the first lane once the block splits.
Poison pass-through lanes need no insert. A constant-mask load read only
by a shuffle builds the requested permutation directly, without first
constructing the sparse vector; its scalar accesses keep their order.

A target keeps the calls it has instructions for through its legality hook,
LLVM's `isLegalMaskedLoad`/`isLegalMaskedStore`/`isLegalMaskedGather`/
`isLegalMaskedScatter`: it receives a `MaskedAccess` describing the call
and answers whether vector legalization and selection take the call as it
is. A load or store of an odd number of lanes is first asked for widened
to the next power of two (`_widen()`), the added lanes masked off, as
LLVM's type legalization widens one; a load with a constant mask tells
the target the size of a byte tiling its lanes complete with other loads
(`masked_load_tiling()`), which it may rather read as one plain load
once the lanes are expanded. A load or store with a mask of all
ones becomes the plain vector access without asking: it is always as
cheap; under a mask of all zeros a call goes without asking as well.

A call the target keeps reads its mask as integer lanes of the data's
width once `lower_vector_masks()` has run, as LLVM's x86 lowering passes
`VMASKMOV` a vector mask: the mask pass rewrites the masks it promotes
(`set_masked_mask()`), and `lower_masked_memory_masks()` then gives a
constant mask its integer lanes and expands the calls whose mask stayed
`<N x i1>` after all. A call whose mask only then turns out to be all
zeros or undefined goes there as well.

Function-level layout queries require an owning MIR module.
"""

from __future__ import annotations

from collections.abc import Callable
from dataclasses import dataclass, replace
from enum import Enum
from functools import partial
from math import gcd

from ir.ir import INVALID_BLOCK, Block, Operation, OpOperand, Value
from ir.mutate import invalidate_operation, replace_uses_with
from isel import generic_ops as ops
from isel import matchers as g
from isel.calls import builtin_name, callee_properties
from isel.gather import form_gather, form_scatter
from isel.generic_build import (
    build,
    build_constant,
    build_iconst,
    build_poison,
    build_value,
    build_values,
    function_of,
)
from isel.generic_ext_ops import I_PtrAdd
from isel.generic_ops import (
    BranchProperties,
    BuiltinCallProperties,
    CastProperties,
    LLVMValueType,
)
from isel.loaded_bytes import masked_load_tiling
from isel.memory_disambiguate import DisambiguationPolicy
from isel.rewrite import RewriteContext, RewriteRule, rewrite_calls, rewrites_of
from isel.rewrite_utils import declare_function
from isel.split_block import BlockNames, split_after
from llvm_ir.constants import (
    Constant,
    ConstantAggregateZero,
    ConstantFP,
    ConstantInt,
    ConstantPointerNull,
    ConstantVector,
    PoisonValue,
)
from llvm_ir.data_layout import DataLayout
from llvm_ir.types import (
    FunctionType,
    IntegerType,
    PointerType,
    Type,
    VectorType,
    typ_double,
    typ_float,
    typ_i1,
    typ_void,
)
from mir.mifunction import MIFunction
from mir.mioperation import MIOperationProperties
from mir.mistate import join_states, state_operand, state_result, type_state


class MaskedKind(Enum):
    LOAD = "load"
    STORE = "store"
    GATHER = "gather"
    SCATTER = "scatter"


@dataclass(frozen=True, slots=True)
class MaskedAccess:
    """What a legality hook decides on: the kind of call, the vector it
    loads or stores, and the alignment it promises, 1 where it gives none;
    for a gather or scatter, that of each lane."""

    kind: MaskedKind
    typ: VectorType
    align: int
    # Asked for a load or store of an odd number of lanes, widened to the
    # next power of two with the added lanes masked off (`_widen()`).
    widened: bool = False
    # The lanes of a widened access's constant mask, the added ones off;
    # None for a variable mask or an access not widened.
    mask: tuple[bool, ...] | None = None
    # For a widened load with a constant mask, the bytes of the largest
    # complete tiling its active lanes take part in, as the combine of
    # isel/loaded_bytes.py reads one once they are expanded; 0 for none.
    byte_tiling: int = 0


# True where the target takes the call as it is.
MaskedMemoryLegality = Callable[[MaskedAccess], bool]

_KINDS = {
    "llvm.masked.load.": MaskedKind.LOAD,
    "llvm.masked.store.": MaskedKind.STORE,
    "llvm.masked.gather.": MaskedKind.GATHER,
    "llvm.masked.scatter.": MaskedKind.SCATTER,
}


def masked_kind(call: Operation) -> MaskedKind | None:
    """The kind of masked memory intrinsic `call` calls, if any."""
    if call.name is not ops.I_BuiltinCall:
        return None
    target = call.props(BuiltinCallProperties).callee_name
    for prefix, kind in _KINDS.items():
        if target.startswith(prefix):
            return kind
    return None


def masked_parts(
    call: Operation,
) -> tuple[Value | None, Value, int | None, Value, Value | None, VectorType]:
    """`(stored value, pointer, alignment, mask, pass-through, vector type)`
    of a masked load or store, the alignment None where the call gives none.
    LLVM 21 passes it as an argument; later versions as an attribute. A
    gather's or scatter's pointer is a vector, one per lane."""
    arguments = g.call_arguments(call)
    name = builtin_name(call)
    if name.startswith(("llvm.masked.store.", "llvm.masked.scatter.")):
        stored, pointer, *rest = arguments
        passthru = None
        typ = g.value_type(stored)
    else:
        stored = None
        pointer, *rest = arguments
        passthru = rest.pop()
        typ = g.value_type(call.results[0])
    if len(rest) == 2:
        align = g.int_constant(rest[0])
        if align is None:
            raise ValueError("Masked memory alignment must be constant")
        mask = rest[1]
    else:
        (mask,) = rest
        align = None
    assert isinstance(typ, VectorType)
    return stored, pointer, align, mask, passthru, typ


def masked_address_operand(operation: Operation) -> int | None:
    """The operand number of the address of a masked load or store, which
    the access can compute in its address mode as a plain one does; None
    for anything else, gathers and scatters included."""
    kind = masked_kind(operation)
    if kind is MaskedKind.LOAD:
        return 0
    if kind is MaskedKind.STORE:
        return 1
    return None


def constant_masked_load(
    operation: Operation,
) -> tuple[Value, tuple[bool, ...]] | None:
    """The pointer and active lanes of a masked load with a constant mask,
    None for any other operation."""
    if masked_kind(operation) is not MaskedKind.LOAD:
        return None
    _, pointer, _, mask, _, _ = masked_parts(operation)
    active = constant_mask(mask)
    return None if active is None else (pointer, tuple(active))


def _mask_index(call: Operation) -> int:
    """The position of the mask among the call's arguments: last of a store,
    in front of the pass-through of a load."""
    stored = masked_kind(call) in (MaskedKind.STORE, MaskedKind.SCATTER)
    return len(g.call_arguments(call)) - (1 if stored else 2)


def _type_name(typ: Type) -> str:
    """LLVM's intrinsic name mangling of a vector type: `v8f32`, `v4i64`,
    `v4p0`."""
    if isinstance(typ, VectorType):
        return f"v{typ.num_elements}{_type_name(typ.element_type)}"
    if isinstance(typ, IntegerType):
        return f"i{typ.bits}"
    if isinstance(typ, PointerType):
        return f"p{typ.address_space_id}"
    if typ is typ_float:
        return "f32"
    if typ is typ_double:
        return "f64"
    raise ValueError(f"No intrinsic name for {typ}")


def masked_signature(
    call: Operation, typ: VectorType, mask: Type, pointer: Type | None = None
) -> tuple[str, FunctionType]:
    """The name and function type of masked call `call` with data of `typ`,
    a mask of type `mask` and, for a gather or scatter, pointers of type
    `pointer`; the other parameters keep theirs."""
    kind = masked_kind(call)
    assert kind is not None
    old = g.call_properties(call).function_type
    parameters = list(old.parameter_types)
    stored = kind in (MaskedKind.STORE, MaskedKind.SCATTER)
    if stored:
        parameters[0] = typ
        address = 1
    else:
        parameters[-1] = typ
        address = 0
    if pointer is not None:
        parameters[address] = pointer
    parameters[_mask_index(call)] = mask
    function_type = FunctionType(
        typ_void if stored else typ, tuple(parameters), old.variable_arguments
    )
    name = (
        f"llvm.masked.{kind.value}.{_type_name(typ)}.{_type_name(parameters[address])}"
    )
    return name, function_type


def set_masked_mask(call: Operation, mask: Value) -> None:
    """Make masked call `call` read `mask`, an integer mask after mask
    lowering, and name the intrinsic of that type."""
    block = call.block
    assert block is not INVALID_BLOCK
    *_, typ = masked_parts(call)
    name, function_type = masked_signature(call, typ, g.value_type(mask))
    call.operands[_mask_index(call)].set(mask)
    properties = call.props(BuiltinCallProperties)
    properties.function_type = function_type
    target = declare_function(function_of(call), name, function_type)
    call.properties = callee_properties(target, properties)


def _zero(typ: Type) -> Constant:
    if isinstance(typ, IntegerType):
        return ConstantInt(typ, 0)
    if isinstance(typ, PointerType):
        return ConstantPointerNull(typ)
    return ConstantFP(typ, bits=0)


class _Lanes:
    """Emits the accesses of one masked call's lanes, each where it is put."""

    def __init__(self, call: Operation, layout: DataLayout) -> None:
        self.call = call
        self.layout = layout
        stored, pointer, align, mask, passthru, typ = masked_parts(call)
        self.stored = stored
        self.pointer = pointer
        # A gather or scatter: each lane has its own address.
        self.scattered = isinstance(g.value_type(pointer), VectorType)
        self.mask = mask
        self.passthru = passthru
        self.typ = typ
        element = typ.element_type
        if isinstance(element, IntegerType) and element.bits % 8:
            raise ValueError("Masked memory lanes must be whole bytes")
        self.size = layout.store_size(element)
        # Without an alignment argument, nothing is promised.
        self.align = align or 1

    def lane(self, block: Block, value: Value, number: int) -> Value:
        # A constant's lane is a constant: Queens' stored ones, pass-through
        # values.
        function = function_of(block)
        vector_type = g.value_type(value)
        assert isinstance(vector_type, VectorType)
        element_type = vector_type.element_type
        if g.matches(value, ops.I_PoisonValue, ops.I_UndefValue):
            return build_poison(function, element_type)
        payload = g.payload(value) if g.matches(value, ops.I_Constant) else None
        if isinstance(payload, ConstantVector):
            element = payload.operands[number]
            assert isinstance(element, Constant)
            return build_constant(function, element)
        if isinstance(payload, ConstantAggregateZero):
            return build_constant(function, _zero(element_type))
        index = build_iconst(function, IntegerType(32), number)
        return build_value(
            block,
            ops.I_ExtractElement,
            element_type,
            [value, index],
            MIOperationProperties(),
        )

    def access(
        self, block: Block, number: int, state: Value
    ) -> tuple[Value, Value | None]:
        """Lane `number`'s access in `block`: the state after it and, for a
        load, the value."""
        offset = number * self.size
        address = self.pointer
        if self.scattered:
            # Every lane's address has the call's alignment.
            address = self.lane(block, self.pointer, number)
            offset = 0
        elif offset:
            typ = g.value_type(address)
            assert isinstance(typ, PointerType)
            bits = self.layout.index_size_bits(typ.address_space_id)
            index = build_iconst(function_of(block), IntegerType(bits), offset)
            address = build_value(
                block,
                I_PtrAdd,
                typ,
                [address, index],
                MIOperationProperties(),
            )
        align = gcd(self.align, offset) if offset else self.align
        if self.stored is not None:
            element = self.lane(block, self.stored, number)
            (outgoing,) = build_values(
                block,
                ops.I_Store,
                (type_state,),
                (element, address, state),
                ops.StoreProperties(align=align),
            )
            return outgoing, None
        value, outgoing = build_values(
            block,
            ops.I_Load,
            (self.typ.element_type, type_state),
            (address, state),
            ops.LoadProperties(align=align),
        )
        return outgoing, value

    def skipped(self, block: Block, number: int) -> Value:
        """A load's value of a lane the mask turns off."""
        assert self.passthru is not None
        return self.lane(block, self.passthru, number)

    def vector(
        self,
        block: Block,
        lanes: list[Value],
        typ: VectorType | None = None,
    ) -> Value:
        typ = typ or self.typ
        result = build_poison(function_of(block), typ)
        for number, lane in enumerate(lanes):
            if g.matches(lane, ops.I_PoisonValue):
                continue
            index = build_iconst(function_of(block), IntegerType(32), number)
            result = build_value(
                block,
                ops.I_InsertElement,
                typ,
                [result, lane, index],
                MIOperationProperties(),
            )
        return result


def _finish(call: Operation, state: Value, value: Value | None) -> None:
    replace_uses_with(state_result(call), state)
    if value is not None:
        replace_uses_with(call.results[0], value)
    invalidate_operation(call)


def constant_mask(mask: Value) -> list[bool] | None:
    """The lanes of a constant `mask`, None for a variable one. An undefined
    mask turns every lane off, as LLVM's `maskIsAllZeroOrUndef()` takes it."""
    payload = g.payload(mask) if g.matches(mask, ops.I_Constant) else None
    if isinstance(payload, ConstantAggregateZero) or g.matches(
        mask, ops.I_PoisonValue, ops.I_UndefValue
    ):
        typ = g.value_type(mask)
        assert isinstance(typ, VectorType)
        return [False] * typ.num_elements
    if isinstance(payload, ConstantVector) and all(
        isinstance(v, ConstantInt) for v in payload.operands
    ):
        return [bool(v.value) for v in payload.operands]  # ty: ignore[unresolved-attribute]
    return None


def _compact_load(call: Operation, lanes: _Lanes, values: list[Value]) -> bool:
    """Build a sole consumer's lane permutation directly, rather than a
    sparse vector followed by a shuffle. Scalar loads keep their order."""
    result = call.results[0]
    if len(result.uses) != 1:
        return False
    use = result.uses[0]
    if not isinstance(use, OpOperand) or use.number != 0:
        return False
    shuffle = use.owner
    if shuffle.name is not ops.I_ShuffleVector:
        return False
    mask = g.vector_mask(shuffle.results[0])
    if mask is None or any(i is None or i >= len(values) for i in mask):
        return False
    typ = g.value_type(shuffle.results[0])
    assert isinstance(typ, VectorType)
    selected = [values[i] for i in mask if i is not None]
    vector = lanes.vector(call.block, selected, typ)
    replace_uses_with(shuffle.results[0], vector)
    invalidate_operation(shuffle)
    return True


def _expand_constant(call: Operation, lanes: _Lanes, mask: list[bool]) -> None:
    block = call.block
    assert block is not INVALID_BLOCK
    state = state_operand(call).value
    if not any(mask):
        # No lane is accessed: a load is its pass-through, a store nothing.
        _finish(call, state, None if lanes.stored is not None else lanes.passthru)
        return
    if all(mask) and lanes.scattered and lanes.stored is None:
        # A gather of every lane: the lanes are independent of each other.
        accesses = [lanes.access(block, number, state) for number in range(len(mask))]
        values: list[Value] = []
        for _, value in accesses:
            assert value is not None
            values.append(value)
        _finish(
            call,
            join_states(block, [after for after, _ in accesses], fallback=state),
            lanes.vector(block, values),
        )
        return
    if all(mask) and not lanes.scattered:
        # The whole vector: legalization splits it as any other.
        if lanes.stored is not None:
            (outgoing,) = build_values(
                block,
                ops.I_Store,
                (type_state,),
                (lanes.stored, lanes.pointer, state),
                ops.StoreProperties(align=lanes.align),
            )
            value = None
        else:
            value, outgoing = build_values(
                block,
                ops.I_Load,
                (lanes.typ, type_state),
                (lanes.pointer, state),
                ops.LoadProperties(align=lanes.align),
            )
        _finish(call, outgoing, value)
        return
    values: list[Value] = []
    for number, active in enumerate(mask):
        if active:
            state, value = lanes.access(block, number, state)
        else:
            value = None if lanes.stored is not None else lanes.skipped(block, number)
        if value is not None:
            values.append(value)
    compact = lanes.stored is None and _compact_load(call, lanes, values)
    _finish(
        call,
        state,
        None if lanes.stored is not None or compact else lanes.vector(block, values),
    )


def expand_constant_masked(call: Operation, layout: DataLayout) -> None:
    """Expand masked load or store `call`, whose mask is constant (`<N x i1>`
    or integer lanes), into accesses of its active lanes, as for a target
    that does not keep it."""
    *_, mask, _, _ = masked_parts(call)
    active = constant_mask(mask)
    assert active is not None
    _expand_constant(call, _Lanes(call, layout), active)


def _expand_variable(call: Operation, lanes: _Lanes, blocks: BlockNames) -> None:
    block = call.block
    final, state = split_after(call, blocks, "masked.end")
    current = block
    values: list[Value] = []
    new_blocks: list[Block] = []
    for number in range(lanes.typ.num_elements):
        last = number == lanes.typ.num_elements - 1
        join = final if last else blocks.new(f"masked.next{number}")
        lane_value = (
            join.add_argument(LLVMValueType(lanes.typ.element_type))
            if lanes.stored is None
            else None
        )
        access = blocks.new(f"masked.lane{number}")
        bit = lanes.lane(current, lanes.mask, number)
        bit = build_value(
            current,
            ops.I_Freeze,
            typ_i1,
            [bit],
            MIOperationProperties(),
        )
        build(current, ops.I_Br, [bit], BranchProperties())
        skipped = [lanes.skipped(current, number)] if lanes.stored is None else []
        current.add_successor(access, (state,))
        current.add_successor(join, (state, *skipped))
        lane_state, loaded = lanes.access(access, number, access.arguments[0])
        build(access, ops.I_Br, [], BranchProperties())
        access.add_successor(
            join, (lane_state, *([loaded] if loaded is not None else []))
        )
        new_blocks.append(access)
        if not last:
            new_blocks.append(join)
        if lane_value is not None:
            values.append(lane_value)
        state = join.arguments[0]
        current = join
    result = lanes.vector(final, values) if lanes.stored is None else None
    _finish(call, final.arguments[0], result)
    position = blocks.function.blocks.index(block) + 1
    blocks.function.blocks[position:position] = new_blocks


def _never(_access: MaskedAccess) -> bool:
    return False


def rewrite_masked_memory(
    ctx: RewriteContext, call: Operation, legal: MaskedMemoryLegality, kind: MaskedKind
) -> bool:
    """Keep target-legal accesses; expand the rest without touching masked lanes."""
    layout = ctx.function.data_layout
    lanes = _Lanes(call, layout)
    if g.call_properties(call).bundles:
        raise ValueError("Masked memory with operand bundles is not supported")
    mask = constant_mask(lanes.mask)
    # The plain vector access, or none at all: neither needs the target.
    plain = mask is not None and (not any(mask) or (all(mask) and not lanes.scattered))
    if (
        not plain
        and kind is MaskedKind.SCATTER
        and mask is not None
        and sum(mask) > 1
        and g.value_type(lanes.pointer)
        == VectorType(PointerType(0), lanes.typ.num_elements)
        and layout.index_size_bits(0) == 64
        and legal(MaskedAccess(kind, lanes.typ, lanes.align))
    ):
        assert lanes.stored is not None
        form_scatter(call, layout, lanes.pointer, lanes.align, mask, lanes.stored)
        return True
    if not plain and _widen(call, lanes, legal, kind, mask):
        return True
    if (
        kind is not MaskedKind.SCATTER
        and not plain
        and legal(MaskedAccess(kind, lanes.typ, lanes.align))
    ):
        if kind is not MaskedKind.GATHER or mask is None:
            return False
        if any(mask):
            assert lanes.passthru is not None
            form_gather(
                call,
                layout,
                lanes.pointer,
                lanes.align,
                lanes.mask,
                lanes.passthru,
                lanes.typ,
            )
            return True
    if mask is not None:
        _expand_constant(call, lanes, mask)
    else:
        _expand_variable(call, lanes, ctx.names)
    return True


def _lanes_of(block: Block, value: Value, other: Value, indices: list[int]) -> Value:
    """`value`'s lanes, or those of `other` from `len(value)` on, as
    `indices` choose them."""
    typ = g.value_type(value)
    assert isinstance(typ, VectorType)
    i32 = IntegerType(32)
    shuffle = ConstantVector(
        VectorType(i32, len(indices)), [ConstantInt(i32, i) for i in indices]
    )
    return build_value(
        block,
        ops.I_ShuffleVector,
        VectorType(typ.element_type, len(indices)),
        (value, other, build_constant(function_of(block), shuffle)),
        MIOperationProperties(),
    )


def _widen(
    call: Operation,
    lanes: _Lanes,
    legal: MaskedMemoryLegality,
    kind: MaskedKind,
    known: list[bool] | None,
) -> bool:
    """Make a load or store of an odd number of lanes one of the next power
    of two, the added lanes masked off, where the target takes that, as
    LLVM's type legalization widens a masked load or store
    (`WidenVecRes_MLOAD`): the access stays that of the mask, and a load's
    lanes come out through a shuffle that later ones may fold."""
    count = lanes.typ.num_elements
    if (
        kind not in (MaskedKind.LOAD, MaskedKind.STORE)
        or lanes.typ.scalable
        or count & (count - 1) == 0
    ):
        return False
    wide = VectorType(lanes.typ.element_type, 1 << count.bit_length())
    added = wide.num_elements - count
    bits = None if known is None else (*known, *[False] * added)
    tiling = 0
    if bits is not None and kind is MaskedKind.LOAD:
        tiling = masked_load_tiling(
            call,
            constant_masked_load,
            function_of(call).data_layout,
            DisambiguationPolicy(),
            64,
        )
    if not legal(MaskedAccess(kind, wide, lanes.align, True, bits, tiling)):
        return False
    block = call.block
    assert block is not INVALID_BLOCK
    function = function_of(block)
    # Lane `count` is the first of the second operand: false for the mask.
    indices = [*range(count), *[count] * added]
    mask_type = g.value_type(lanes.mask)
    assert isinstance(mask_type, VectorType)
    if bits is not None:
        # A constant of its own, no vector of the odd width (`_read_wide()`).
        mask = build_constant(
            function,
            ConstantVector(
                VectorType(typ_i1, wide.num_elements),
                [ConstantInt(typ_i1, int(b)) for b in bits],
            ),
        )
    elif g.matches(lanes.mask, ops.I_BitCast) and isinstance(
        bits_type := g.value_type(source := g.input_value(lanes.mask, 0)),
        IntegerType,
    ):
        # The bits of an integer, zero-extended: the added lanes are off by
        # themselves, without a shuffle that would go lane by lane.
        extended = build_value(
            block,
            ops.I_ZExt,
            IntegerType(wide.num_elements),
            (source,),
            CastProperties(),
        )
        mask = build_value(
            block,
            ops.I_BitCast,
            VectorType(typ_i1, wide.num_elements),
            (extended,),
            CastProperties(),
        )
        assert bits_type.bits == count
    else:
        zero = build_constant(function, ConstantAggregateZero(mask_type))
        mask = _lanes_of(block, lanes.mask, zero, indices)
    data = lanes.stored if kind is MaskedKind.STORE else lanes.passthru
    assert data is not None
    if g.matches(data, ops.I_PoisonValue, ops.I_UndefValue):
        # No vector of the odd width in between (`_read_wide()`).
        data = build_poison(function, wide)
    else:
        data = _lanes_of(block, data, build_poison(function, lanes.typ), indices)
    name, function_type = masked_signature(call, wide, g.value_type(mask))
    arguments = list(g.call_arguments(call))
    arguments[_mask_index(call)] = mask
    arguments[0 if kind is MaskedKind.STORE else -1] = data
    properties = replace(call.props(BuiltinCallProperties), function_type=function_type)
    target = declare_function(function, name, function_type)
    state = state_operand(call).value
    if kind is MaskedKind.STORE:
        (outgoing,) = build_values(
            block,
            ops.I_BuiltinCall,
            (type_state,),
            (*arguments, state),
            callee_properties(target, properties),
        )
        _finish(call, outgoing, None)
        return True
    value, outgoing = build_values(
        block,
        ops.I_BuiltinCall,
        (LLVMValueType(wide), type_state),
        (*arguments, state),
        callee_properties(target, properties),
    )
    poison = build_poison(function, wide)
    result = call.results[0]
    for use in list(result.uses):
        _read_wide(use, value, count)
    narrow = (
        _lanes_of(block, value, poison, list(range(count))) if result.uses else None
    )
    _finish(call, outgoing, narrow)
    return True


def _read_wide(use: object, wide: Value, count: int) -> None:
    """Make a shuffle that reads the `count` lanes of a widened load from
    its first operand, the second undefined, read them from `wide`: no
    vector of the odd width remains between them, which would keep the
    graph from wider pieces."""
    if not isinstance(use, OpOperand) or use.number != 0:
        return
    shuffle = use.owner
    if shuffle.name is not ops.I_ShuffleVector or not g.matches(
        shuffle.operands[1].value, ops.I_PoisonValue, ops.I_UndefValue
    ):
        return
    mask = g.vector_mask(shuffle.results[0])
    if mask is None:
        return
    block = shuffle.block
    assert block is not INVALID_BLOCK
    function = function_of(block)
    i32 = IntegerType(32)
    lanes = [
        PoisonValue(i32) if i is None or i >= count else ConstantInt(i32, i)
        for i in mask
    ]
    typ = g.value_type(wide)
    assert isinstance(typ, VectorType)
    value = build_value(
        block,
        ops.I_ShuffleVector,
        g.value_type(shuffle.results[0]),
        (
            wide,
            build_poison(function, typ),
            build_constant(
                function, ConstantVector(VectorType(i32, len(lanes)), lanes)
            ),
        ),
        MIOperationProperties(),
    )
    replace_uses_with(shuffle.results[0], value)
    invalidate_operation(shuffle)


def masked_memory_rules(
    legal: MaskedMemoryLegality = _never,
) -> tuple[RewriteRule[RewriteContext], ...]:
    """A rule per kind of masked memory intrinsic, keeping the accesses
    `legal` accepts."""
    return tuple(
        RewriteRule(
            partial(rewrite_masked_memory, legal=legal, kind=kind),
            callee_prefixes=(prefix,),
        )
        for prefix, kind in _KINDS.items()
    )


def expand_masked_memory(
    function: MIFunction, legal: MaskedMemoryLegality = _never
) -> bool:
    """Apply only the masked load/store/gather/scatter rewrite family."""
    return rewrite_calls(
        rewrites_of(*masked_memory_rules(legal)), RewriteContext(function)
    )


def _lane_bits(typ: VectorType, layout: DataLayout) -> int:
    return layout.store_size(typ.element_type) * 8


def lower_masked_memory_masks(function: MIFunction) -> bool:
    """After `lower_vector_masks()`: give the masked calls left with a
    constant `<N x i1>` mask its lanes as integers of the data's width, and
    expand those whose variable mask stayed `<N x i1>`, as the mask pass
    leaves a group whose other readers go lane by lane. A gather left with
    an integer mask becomes `g.gather` (`form_gather()`)."""
    layout = function.data_layout
    changed = False
    blocks = BlockNames(function)
    calls = [op for block in function for op in block if masked_kind(op)]
    for call in calls:
        *_, mask, _, typ = masked_parts(call)
        mask_type = g.value_type(mask)
        assert isinstance(mask_type, VectorType)
        if mask_type.element_type != typ_i1:
            continue
        changed = True
        lanes = constant_mask(mask)
        if lanes is None:
            _expand_variable(call, _Lanes(call, layout), blocks)
            continue
        if not any(lanes):
            _expand_constant(call, _Lanes(call, layout), lanes)
            continue
        bits = IntegerType(_lane_bits(typ, layout))
        integer = ConstantVector(
            VectorType(bits, typ.num_elements),
            [ConstantInt(bits, -1 if active else 0) for active in lanes],
        )
        set_masked_mask(call, build_constant(function, integer))
    for block in function:
        for call in list(block.operations):
            if masked_kind(call) is not MaskedKind.GATHER:
                continue
            _, pointer, align, mask, passthru, typ = masked_parts(call)
            assert passthru is not None
            form_gather(call, layout, pointer, align or 1, mask, passthru, typ)
            changed = True
    return changed
