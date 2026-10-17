"""Expand masked vector loads and stores in unscheduled generic MIR.

`expand_masked_memory()` runs before vector legalization, for targets without
masked memory instructions, as LLVM's ScalarizeMaskedMemIntrin does. Each
`llvm.masked.load`/`llvm.masked.store`/`llvm.masked.gather`/
`llvm.masked.scatter` becomes ordinary memory operations; a gather's or
scatter's lanes take their own addresses:

- with a mask of all ones, the vector load or store, or for a gather one
  load per lane, all from the call's state, as the lanes of a split load
  are; for a scatter one store per lane;
- with another constant mask, one scalar access per active lane;
- with a variable mask, a branch per lane around its scalar access. The block
  splits at the call; what depends on the call moves to the last join, and
  each join takes the state and, for a load, the lane's value as arguments.

Lanes a mask turns off are not accessed: they may lie outside the object. A
load's result takes the pass-through operand there. The lanes keep the
call's order in the state chain. Effects the rest of the block orders
independently of the call come before the first lane once the block splits.

A target keeps the calls it has instructions for through its legality hook,
LLVM's `isLegalMaskedLoad`/`isLegalMaskedStore`/`isLegalMaskedGather`/
`isLegalMaskedScatter`: it receives a `MaskedAccess` describing the call
and answers whether vector legalization and selection take the call as it
is. A load or store with a mask of all ones becomes the plain vector access
without asking: it is always as cheap.

A call the target keeps reads its mask as integer lanes of the data's
width once `lower_vector_masks()` has run, as LLVM's x86 lowering passes
`VMASKMOV` a vector mask: the mask pass rewrites the masks it promotes
(`set_masked_mask()`), and `lower_masked_memory_masks()` then gives a
constant mask its integer lanes and expands the calls whose mask stayed
`<N x i1>` after all.
"""

from __future__ import annotations

from collections.abc import Callable
from dataclasses import dataclass
from enum import Enum
from math import gcd

from ir.ir import INVALID_BLOCK, Block, Operation, OperationName, OpOperand, Value
from ir.mutate import invalidate_operation, replace_uses_with, set_edge_source
from isel import generic_ops as ops
from isel import matchers as g
from isel.gather import form_gather
from isel.generic_ops import GenericAttributes, LLVMValueType
from isel.rewrite import as_value, declare_function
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
from mir.jump_table import block_jump_table, set_block_jump_table
from mir.mifunction import MIFunction, set_value_name
from mir.mistate import StateType, type_state
from mir.state_join import join_states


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


# True where the target takes the call as it is.
MaskedMemoryLegality = Callable[[MaskedAccess], bool]

_KINDS = {
    "llvm.masked.load.": MaskedKind.LOAD,
    "llvm.masked.store.": MaskedKind.STORE,
    "llvm.masked.gather.": MaskedKind.GATHER,
    "llvm.masked.scatter.": MaskedKind.SCATTER,
}


def _target(call: Operation) -> str:
    return g.attr(call.operands[0].value, "name", "") or ""


def masked_kind(call: Operation) -> MaskedKind | None:
    """The kind of masked memory intrinsic `call` calls, if any."""
    if call.name is not ops.I_Call:
        return None
    target = _target(call)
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
    if _target(call).startswith(("llvm.masked.store.", "llvm.masked.scatter.")):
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
        return 1
    if kind is MaskedKind.STORE:
        return 2
    return None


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
    old = g.attr(call, "function_type")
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
    call.operands[1 + _mask_index(call)].set(mask)
    callee = declare_function(call, name, function_type)
    old = call.operands[0].value
    call.operands[0].set(_constant(block, callee, call))
    if not old.uses and isinstance(old.owner, Operation):
        invalidate_operation(old.owner)
    call.properties = GenericAttributes(
        {"function_type": function_type}, call.properties
    )


def _emit(
    block: Block,
    anchor: Operation,
    name: OperationName,
    typ: Type,
    inputs: list[Value],
    *,
    state: Value | None = None,
    align: int | None = None,
    before: Operation | None = None,
) -> Operation:
    attrs: dict[str, object] = {}
    if align is not None:
        attrs.update(align=align, volatile=False, ordering=None, elementwise=False)
    # Below the call's own attributes: the LLVM call it came from.
    source = anchor.properties
    while isinstance(source, GenericAttributes):
        source = source.source
    operation = Operation(name, block, GenericAttributes(attrs, source))
    for value in inputs:
        operation.add_operand(value)
    if typ is not typ_void:
        operation.add_result(LLVMValueType(typ))
    if state is not None:
        operation.add_operand(state)
        operation.add_result(type_state)
    if before is None:
        block.operations.append(operation)
    else:
        block.operations.insert(block.operations.index(before), operation)
    return operation


def _zero(typ: Type) -> Constant:
    if isinstance(typ, IntegerType):
        return ConstantInt(typ, 0)
    if isinstance(typ, PointerType):
        return ConstantPointerNull(typ)
    return ConstantFP(typ, bits=0)


def _constant(block: Block, constant: object, before: Operation | None = None) -> Value:
    value = as_value(block, constant)  # ty: ignore[invalid-argument-type]
    assert isinstance(value.owner, Operation)
    if before is not None:
        block.operations.remove(value.owner)
        block.operations.insert(block.operations.index(before), value.owner)
    return value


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

    def lane(
        self, block: Block, value: Value, number: int, before: Operation | None
    ) -> Value:
        # A constant's lane is a constant: Queens' stored ones, pass-through
        # values.
        vector_type = g.value_type(value)
        assert isinstance(vector_type, VectorType)
        element_type = vector_type.element_type
        if g.matches(value, ops.I_PoisonValue, ops.I_UndefValue):
            return _constant(block, PoisonValue(element_type), before)
        payload = g.payload(value) if g.matches(value, ops.I_Constant) else None
        if isinstance(payload, ConstantVector):
            element = payload.operands[number]
            assert isinstance(element, Constant)
            return _constant(block, element, before)
        if isinstance(payload, ConstantAggregateZero):
            return _constant(block, _zero(element_type), before)
        index = _constant(block, ConstantInt(IntegerType(32), number), before)
        return _emit(
            block,
            self.call,
            ops.I_ExtractElement,
            element_type,
            [value, index],
            before=before,
        ).results[0]

    def access(
        self, block: Block, number: int, state: Value, before: Operation | None = None
    ) -> tuple[Value, Value | None]:
        """Lane `number`'s access in `block`: the state after it and, for a
        load, the value."""
        offset = number * self.size
        address = self.pointer
        if self.scattered:
            # Every lane's address has the call's alignment.
            address = self.lane(block, self.pointer, number, before)
            offset = 0
        elif offset:
            typ = g.value_type(address)
            assert isinstance(typ, PointerType)
            bits = self.layout.index_size_bits(typ.address_space_id)
            index = _constant(block, ConstantInt(IntegerType(bits), offset), before)
            address = _emit(
                block, self.call, ops.I_PtrAdd, typ, [address, index], before=before
            ).results[0]
        align = gcd(self.align, offset) if offset else self.align
        if self.stored is not None:
            element = self.lane(block, self.stored, number, before)
            store = _emit(
                block,
                self.call,
                ops.I_Store,
                typ_void,
                [element, address],
                state=state,
                align=align,
                before=before,
            )
            return store.results[0], None
        load = _emit(
            block,
            self.call,
            ops.I_Load,
            self.typ.element_type,
            [address],
            state=state,
            align=align,
            before=before,
        )
        return load.results[1], load.results[0]

    def skipped(self, block: Block, number: int, before: Operation | None) -> Value:
        """A load's value of a lane the mask turns off."""
        assert self.passthru is not None
        return self.lane(block, self.passthru, number, before)

    def vector(
        self, block: Block, lanes: list[Value], before: Operation | None
    ) -> Value:
        result = _constant(block, PoisonValue(self.typ), before)
        for number, lane in enumerate(lanes):
            index = _constant(block, ConstantInt(IntegerType(32), number), before)
            result = _emit(
                block,
                self.call,
                ops.I_InsertElement,
                self.typ,
                [result, lane, index],
                before=before,
            ).results[0]
        return result


def _state_operand(call: Operation) -> OpOperand:
    (operand,) = (o for o in call.operands if isinstance(o.value.type, StateType))
    return operand


def _state_result(call: Operation) -> Value:
    (result,) = (r for r in call.results if isinstance(r.type, StateType))
    return result


def _finish(call: Operation, state: Value, value: Value | None) -> None:
    replace_uses_with(_state_result(call), state)
    if value is not None:
        replace_uses_with(call.results[0], value)
    invalidate_operation(call)


def _constant_mask(mask: Value) -> list[bool] | None:
    payload = g.payload(mask) if g.matches(mask, ops.I_Constant) else None
    if isinstance(payload, ConstantVector) and all(
        isinstance(v, ConstantInt) for v in payload.operands
    ):
        return [bool(v.value) for v in payload.operands]  # ty: ignore[unresolved-attribute]
    return None


def _expand_constant(call: Operation, lanes: _Lanes, mask: list[bool]) -> None:
    block = call.block
    assert block is not INVALID_BLOCK
    state = _state_operand(call).value
    if all(mask) and lanes.scattered and lanes.stored is None:
        # A gather of every lane: the lanes are independent of each other.
        accesses = [
            lanes.access(block, number, state, call) for number in range(len(mask))
        ]
        values: list[Value] = []
        for _, value in accesses:
            assert value is not None
            values.append(value)
        _finish(
            call,
            join_states(block, [after for after, _ in accesses], fallback=state),
            lanes.vector(block, values, call),
        )
        return
    if all(mask) and not lanes.scattered:
        # The whole vector: legalization splits it as any other.
        inputs = [lanes.stored] if lanes.stored is not None else []
        access = _emit(
            block,
            call,
            ops.I_Store if lanes.stored is not None else ops.I_Load,
            typ_void if lanes.stored is not None else lanes.typ,
            [*inputs, lanes.pointer],
            state=state,
            align=lanes.align,
            before=call,
        )
        _finish(
            call,
            access.results[-1],
            None if lanes.stored is not None else access.results[0],
        )
        return
    values: list[Value] = []
    for number, active in enumerate(mask):
        if active:
            state, value = lanes.access(block, number, state, call)
        else:
            value = (
                None if lanes.stored is not None else lanes.skipped(block, number, call)
            )
        if value is not None:
            values.append(value)
    _finish(
        call,
        state,
        None if lanes.stored is not None else lanes.vector(block, values, call),
    )


def _dependents(call: Operation) -> set[Operation]:
    """The operations of the call's block that read its results, transitively,
    and the terminator: they move behind the last lane."""
    block = call.block
    assert block is not INVALID_BLOCK
    selected = {block.terminator()}
    pending = [call]
    while pending:
        operation = pending.pop()
        for result in operation.results:
            for use in result.uses:
                if (
                    isinstance(use, OpOperand)
                    and use.owner.block is block
                    and use.owner not in selected
                ):
                    selected.add(use.owner)
                    pending.append(use.owner)
    return selected


class _Blocks:
    def __init__(self, function: MIFunction) -> None:
        self.function = function
        self.names = set(function.value_names.values())

    def new(self, stem: str) -> Block:
        name = stem
        index = 0
        while name in self.names:
            index += 1
            name = f"{stem}.{index}"
        self.names.add(name)
        block = Block(parent=self.function)
        set_value_name(block, name)
        block.add_argument(type_state)
        return block


def _expand_variable(call: Operation, lanes: _Lanes, blocks: _Blocks) -> None:
    block = call.block
    assert block is not INVALID_BLOCK
    moved = _dependents(call)
    final = blocks.new("masked.end")
    for operation in tuple(block.operations):
        if operation in moved:
            block.operations.remove(operation)
            operation.block = final
            final.operations.append(operation)
    for edge in tuple(block.outs):
        set_edge_source(edge, final)
    if (table := block_jump_table(block)) is not None:
        set_block_jump_table(block, None)
        set_block_jump_table(final, table)
    # States the moved operations read that the call does not produce come
    # from effects the block orders independently of it: they go first.
    own_state = _state_result(call)
    boundary = [
        operand
        for operand in [
            *(operand for operation in final for operand in operation.operands),
            *(operand for edge in final.outs for operand in edge.operands),
        ]
        if isinstance(operand.value.type, StateType)
        and not (
            isinstance(operand.value.owner, Operation) and operand.value.owner in moved
        )
    ]
    others = [o.value for o in boundary if o.value is not own_state]
    state = join_states(
        block,
        [_state_operand(call).value, *others],
        fallback=_state_operand(call).value,
    )
    for operand in boundary:
        operand.set(final.arguments[0])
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
        bit = lanes.lane(current, lanes.mask, number, None)
        bit = _emit(current, call, ops.I_Freeze, typ_i1, [bit]).results[0]
        _emit(current, call, ops.I_Br, typ_void, [bit])
        skipped = (
            [lanes.skipped(current, number, current.terminator())]
            if lanes.stored is None
            else []
        )
        current.add_successor(access, (state,))
        current.add_successor(join, (state, *skipped))
        lane_state, loaded = lanes.access(access, number, access.arguments[0])
        _emit(access, call, ops.I_Br, typ_void, [])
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
    result = (
        lanes.vector(final, values, final.operations[0] if final.operations else None)
        if lanes.stored is None
        else None
    )
    _finish(call, final.arguments[0], result)
    position = blocks.function.blocks.index(block) + 1
    blocks.function.blocks[position:position] = [*new_blocks, final]


def _never(_access: MaskedAccess) -> bool:
    return False


def expand_masked_memory(
    function: MIFunction, layout: DataLayout, legal: MaskedMemoryLegality = _never
) -> bool:
    """Replace every masked vector load and store, gather and scatter that
    `legal` does not keep by ordinary accesses."""
    calls = [
        (op, kind) for block in function for op in block if (kind := masked_kind(op))
    ]
    blocks = _Blocks(function)
    expanded = False
    for call, kind in calls:
        lanes = _Lanes(call, layout)
        if g.attr(call, "bundles"):
            raise ValueError("Masked memory with operand bundles is not supported")
        mask = _constant_mask(lanes.mask)
        plain = mask is not None and all(mask) and not lanes.scattered
        if not plain and legal(MaskedAccess(kind, lanes.typ, lanes.align)):
            if kind is not MaskedKind.GATHER:
                continue
            if mask is not None and any(mask):
                # Variable masks need the lanes' width first, which only
                # constant ones have (doc/x86_vectors.md, "Gathers").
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
                continue
        expanded = True
        if mask is not None:
            _expand_constant(call, lanes, mask)
        else:
            _expand_variable(call, lanes, blocks)
    return expanded


def _lane_bits(typ: VectorType, layout: DataLayout) -> int:
    return layout.store_size(typ.element_type) * 8


def lower_masked_memory_masks(function: MIFunction, layout: DataLayout) -> bool:
    """After `lower_vector_masks()`: give the masked calls left with a
    constant `<N x i1>` mask its lanes as integers of the data's width, and
    expand those whose variable mask stayed `<N x i1>`, as the mask pass
    leaves a group whose other readers go lane by lane."""
    changed = False
    blocks = _Blocks(function)
    calls = [op for block in function for op in block if masked_kind(op)]
    for call in calls:
        *_, mask, _, typ = masked_parts(call)
        mask_type = g.value_type(mask)
        assert isinstance(mask_type, VectorType)
        if mask_type.element_type != typ_i1:
            continue
        changed = True
        lanes = _constant_mask(mask)
        undefined = g.matches(mask, ops.I_PoisonValue, ops.I_UndefValue)
        if lanes is None and not undefined:
            _expand_variable(call, _Lanes(call, layout), blocks)
            continue
        block = call.block
        assert block is not INVALID_BLOCK
        bits = IntegerType(_lane_bits(typ, layout))
        integer = ConstantVector(
            VectorType(bits, typ.num_elements),
            [
                ConstantInt(bits, -1 if active else 0)
                for active in (lanes or [False] * typ.num_elements)
            ],
        )
        set_masked_mask(call, _constant(block, integer, call))
    return changed
