"""Combine exact byte accesses and integer fields before scalar legalization.

A target opts in with the largest profitable unaligned access. OR/ADD trees of
zero-extended loads tiling the bytes of a value become a wide load, optionally
BSwap and ZExt. A leaf may already be 2 or 4 bytes wide, as when the middle
end merged two bytes of a composition into an i16 load.
Consecutive exclusive state chains storing slices of one integer become a
wide store. Only native and reversed byte orders of 2/4/8 bytes are accepted.
Loads must share an input state, or form an exclusive linear chain. No alias
analysis or list-order assumption is used to move accesses across effects.

A complete vector assembled from the byte/word/dword slices of one native
integer is a bitcast. The fields must exactly tile a 32- or 64-bit word in
the layout's lane order; partial, mixed-source and permuted fields stay
intact. Shared intermediate vectors keep their users. This local rewrite
does not access memory and does not need the target's unaligned-access limit.

Function-level layout queries require an owning MIR module.
"""

from __future__ import annotations

from ir.ir import Operation, OpOperand, Value
from ir.mutate import invalidate_operation, replace_uses_with
from isel import generic_ops as ops
from isel import matchers as g
from isel.generic_build import build, build_value
from isel.generic_ops import (
    BuiltinCallProperties,
    CastProperties,
    LoadProperties,
    MemoryAccessProperties,
    StoreProperties,
)
from isel.rewrite_utils import replace_pure
from isel.store_merging import base_offset
from llvm_ir.data_layout import DataLayout
from llvm_ir.globals import GlobalValue
from llvm_ir.types import IntegerType, VectorType, typ_void
from mir.mifunction import MIFunction
from mir.mioperation import MIOperationProperties
from mir.mistate import input_state, type_state


def rewrite_bswap(call: Operation) -> bool:
    """Normalize scalar bswap intrinsics to the generic width-preserving op."""
    if call.name is not ops.I_BuiltinCall:
        return False
    target_name = call.props(BuiltinCallProperties).callee_name
    if not target_name.startswith("llvm.bswap."):
        return False
    typ = g.call_properties(call).function_type.return_type
    if not isinstance(typ, IntegerType) or typ.bits not in (16, 32, 64):
        return False
    arguments = g.call_arguments(call)
    if (
        target_name != f"llvm.bswap.i{typ.bits}"
        or len(arguments) != 1
        or g.value_type(arguments[0]) != typ
        or g.call_properties(call).function_type.variable_arguments
        or g.call_properties(call).bundles
    ):
        raise ValueError(f"Invalid byte-swap intrinsic {target_name}")
    replace_pure(
        call, build(call.block, ops.I_BSwap, typ, arguments, MIOperationProperties())
    )
    return True


def _simple(access: Operation) -> bool:
    return (
        not access.props(MemoryAccessProperties).volatile
        and access.props(MemoryAccessProperties).ordering is None
    )


def _same_base(a: Value, b: Value) -> bool:
    return a is b or (
        isinstance(g.payload(a), GlobalValue) and g.payload(a) is g.payload(b)
    )


def depends_on(values: list[Value], operations: set[Operation]) -> bool:
    """Whether one of `values` is computed from a result of `operations`,
    following operands of every kind, states included; consumes `values`."""
    seen: set[Value] = set()
    while values:
        value = values.pop()
        if value in seen:
            continue
        seen.add(value)
        if isinstance(value.owner, Operation):
            if value.owner in operations:
                return True
            values.extend(operand.value for operand in value.owner.operands)
    return False


def _byte_order(offsets: list[int], layout: DataLayout) -> bool | None:
    """Offsets in least-to-most-significant byte order; return needs-swap."""
    start = min(offsets)
    expected = list(range(start, start + len(offsets)))
    if offsets == expected:
        return not layout.little_endian
    if offsets == expected[::-1]:
        return layout.little_endian
    return None


def _width(load: Operation) -> int:
    typ = g.value_type(load.results[0])
    assert isinstance(typ, IntegerType)
    return typ.bits // 8


def _load_tree(root: Operation) -> tuple[list[Operation], list[Operation]] | None:
    """Return loads in significance order and pure nodes in deletion order.

    The loads exactly tile the low 2, 4 or 8 bytes of the result.
    """
    block = root.block
    typ = g.value_type(root.results[0])
    if not isinstance(typ, IntegerType) or typ.bits not in (16, 32, 64):
        return None
    pending: list[Value] = [root.results[0]]
    nodes: list[Operation] = []
    # Leaves by their least significant byte.
    leaves: dict[int, Operation] = {}
    while pending:
        value = pending.pop()
        if not isinstance(value.owner, Operation) or value.owner.block is not block:
            return None
        if value is not root.results[0] and len(value.uses) != 1:
            return None
        op = value.owner
        if op.name in (ops.I_Or, ops.I_Add):
            assert len(op.operands) == 2
            nodes.append(op)
            pending.extend(g.data_inputs(op))
            if len(nodes) > 24:
                return None
            continue
        shift = 0
        if op.name is ops.I_Shl:
            amount = g.int_constant(op.operands[1].value)
            if amount is None or amount < 0 or amount >= typ.bits or amount % 8:
                return None
            shift = amount // 8
            nodes.append(op)
            value = op.operands[0].value
            if not isinstance(value.owner, Operation) or len(value.uses) != 1:
                return None
            op = value.owner
        if op.name is not ops.I_ZExt or op.block is not block:
            return None
        nodes.append(op)
        part = op.operands[0].value
        part_type = g.value_type(part)
        if (
            not g.matches(part, ops.I_Load)
            or len(part.uses) != 1
            or not isinstance(part_type, IntegerType)
            or part_type.bits not in (8, 16, 32)
            or shift * 8 + part_type.bits > typ.bits
            or shift in leaves
        ):
            return None
        load = g.operation(part)
        if load.block is not block or not _simple(load):
            return None
        leaves[shift] = load
    # Exact tiling also proves ADD nodes cannot carry into another field:
    # every zero-extended leaf occupies disjoint bits of the result.
    count = 0
    loads = []
    for shift in sorted(leaves):
        if shift != count:
            return None
        loads.append(leaves[shift])
        count += _width(leaves[shift])
    if count not in (2, 4, 8):
        return None
    return loads, nodes


def _load_state(loads: list[Operation]) -> Value | None:
    states = {input_state(load) for load in loads}
    if len(states) == 1:
        return next(iter(states))
    # With parallel reads disabled, accept only a closed, linear read chain.
    outputs = {load.results[-1] for load in loads}
    external = states - outputs
    if len(external) != 1:
        return None
    for state in states & outputs:
        if len(state.uses) != 1:
            return None
        use = state.uses[0]
        if not isinstance(use, OpOperand) or use.owner not in loads:
            return None
    return next(iter(external))


def _combine_load(root: Operation, layout: DataLayout, max_bytes: int) -> bool:
    block = root.block
    match = _load_tree(root)
    if match is None:
        return False
    loads, nodes = match
    count = sum(_width(load) for load in loads)
    if count > max_bytes:
        return False
    addresses = [base_offset(load.operands[0].value, layout) for load in loads]
    if not all(_same_base(addresses[0][0], base) for base, _ in addresses):
        return False
    # The address of every byte of the result, least significant first. A
    # wide leaf holds its own bytes in the target's order.
    offsets = []
    for load, (_, offset) in zip(loads, addresses, strict=True):
        width = _width(load)
        order = range(width) if layout.little_endian else reversed(range(width))
        offsets.extend(offset + byte for byte in order)
    swapped = _byte_order(offsets, layout)
    state = _load_state(loads)
    if swapped is None or state is None:
        return False
    first = loads[[offset for _, offset in addresses].index(min(offsets))]
    pointer = first.operands[0].value
    if depends_on([pointer, state], set(loads)):
        return False
    typ = IntegerType(8 * count)
    # The combined load owns its access attributes, without an origin chain.
    load = build(
        block,
        ops.I_Load,
        typ,
        (pointer,),
        LoadProperties(
            align=first.props(MemoryAccessProperties).align or 1,
            volatile=False,
            ordering=None,
        ),
    )
    load.add_operand(state)
    output = load.add_result(type_state)
    value = load.results[0]
    if swapped:
        value = build_value(block, ops.I_BSwap, typ, (value,), MIOperationProperties())
    result_type = g.value_type(root.results[0])
    if result_type != typ:
        value = build_value(block, ops.I_ZExt, result_type, (value,), CastProperties())
    replace_uses_with(root.results[0], value)
    for node in nodes:
        invalidate_operation(node)
    # Disconnect all internal edges before erasing the serial case's loads.
    for old in loads:
        replace_uses_with(old.results[-1], output)
    for old in loads:
        for operand in old.operands:
            operand.clear()
    for old in loads:
        invalidate_operation(old)
    return True


def _integer_slice(value: Value, bits: int) -> tuple[Value, int] | None:
    """One complete `bits`-wide field of an integer, and its field number."""
    if g.value_type(value) != IntegerType(bits) or not g.matches(value, ops.I_Trunc):
        return None
    value = g.input_value(value, 0)
    shift = 0
    if g.matches(value, ops.I_LShr, ops.I_AShr):
        amount = g.int_constant(g.input_value(value, 1))
        typ = g.value_type(value)
        assert isinstance(typ, IntegerType)
        if amount is None or amount < 0 or amount % bits or amount > typ.bits - bits:
            return None
        shift = amount // bits
        value = g.input_value(value, 0)
    return value, shift


def _store_slice(store: Operation) -> tuple[Value, int] | None:
    return _integer_slice(store.operands[0].value, 8) if _simple(store) else None


def rewrite_integer_slices(operation: Operation, layout: DataLayout) -> bool:
    """Replace complete InsertElement reconstruction of a word with BitCast.

    Keep the scalar width native: this runs after vector type legalization,
    so introducing new wide-integer/vector bridges here would be too late.
    Both logical and arithmetic shifts supply identical complete fields.
    """
    typ = g.value_type(operation.results[0])
    if (
        not isinstance(typ, VectorType)
        or typ.scalable
        or not isinstance(typ.element_type, IntegerType)
        or typ.element_type.bits not in (8, 16, 32)
        or typ.num_elements < 2
    ):
        return False
    bits = typ.element_type.bits
    width = bits * typ.num_elements
    if width not in (32, 64):
        return False
    value = operation.results[0]
    source: Value | None = None
    seen: set[int] = set()
    for _ in range(typ.num_elements):
        if not g.matches(value, ops.I_InsertElement):
            return False
        index = g.int_constant(g.input_value(value, 2))
        if index is None or not 0 <= index < typ.num_elements or index in seen:
            return False
        part = _integer_slice(g.input_value(value, 1), bits)
        field = index if layout.little_endian else typ.num_elements - 1 - index
        if (
            part is None
            or part[1] != field
            or g.value_type(part[0]) != IntegerType(width)
            or (source is not None and part[0] is not source)
        ):
            return False
        source = part[0]
        seen.add(index)
        value = g.input_value(value, 0)
    assert source is not None
    # Every lane is overwritten, regardless of the initial vector. Keep
    # intermediate users, and bypass bitcasts rather than moving an FP
    # producer's bits through an integer register and back to a vector.
    while g.matches(source, ops.I_BitCast):
        source = g.input_value(source, 0)
    replacement = (
        source
        if g.value_type(source) == typ
        else build_value(
            operation.block, ops.I_BitCast, typ, (source,), CastProperties()
        )
    )
    replace_pure(operation, replacement)
    return True


def _merge_stores(stores: list[Operation], layout: DataLayout) -> bool:
    count = len(stores)
    slices = [_store_slice(store) for store in stores]
    if any(part is None for part in slices):
        return False
    parts = [part for part in slices if part is not None]
    source = parts[0][0]
    if any(value is not source for value, _ in parts):
        return False
    if sorted(shift for _, shift in parts) != list(range(count)):
        return False
    addresses = [base_offset(store.operands[1].value, layout) for store in stores]
    if not all(_same_base(addresses[0][0], base) for base, _ in addresses):
        return False
    offsets = [
        offset
        for (_, offset), _ in sorted(
            zip(addresses, parts, strict=True), key=_slice_order
        )
    ]
    swapped = _byte_order(offsets, layout)
    if swapped is None:
        return False
    first = min(zip(stores, addresses, strict=True), key=_address_order)[0]
    pointer = first.operands[1].value
    state = input_state(stores[-1])
    if depends_on([pointer, source, state], set(stores)):
        return False
    anchor = stores[0]
    typ = IntegerType(8 * count)
    if g.value_type(source) != typ:
        source = build_value(
            anchor.block, ops.I_Trunc, typ, (source,), CastProperties()
        )
    if swapped:
        source = build_value(
            anchor.block, ops.I_BSwap, typ, (source,), MIOperationProperties()
        )
    merged = build(
        anchor.block,
        ops.I_Store,
        typ_void,
        (source, pointer),
        StoreProperties(
            align=first.props(MemoryAccessProperties).align or 1,
            volatile=False,
            ordering=None,
        ),
    )
    merged.add_operand(state)
    output = merged.add_result(type_state)
    replace_uses_with(anchor.results[0], output)
    for store in stores:
        invalidate_operation(store)
    return True


def _slice_order(item: tuple[tuple[Value, int], tuple[Value, int]]) -> int:
    return item[1][1]


def _address_order(item: tuple[Operation, tuple[Value, int]]) -> int:
    return item[1][1]


def combine_byte_accesses(function: MIFunction, max_bytes: int) -> bool:
    """Combine exact byte groups; target limit also authorizes unaligned accesses."""
    layout = function.data_layout
    if max_bytes < 2:
        return False
    changed = False
    for block in function:
        # Visit outer roots first so a 64-bit composition is not split in half.
        for op in reversed(tuple(block.operations)):
            if op.name in (ops.I_Or, ops.I_Add):
                changed |= _combine_load(op, layout, max_bytes)
            elif op.name is ops.I_Store:
                stores = [op]
                state = input_state(op)
                while (
                    len(stores) < min(8, max_bytes)
                    and state.owner.name is ops.I_Store
                    and len(state.uses) == 1
                ):
                    store = state.owner
                    assert isinstance(store, Operation)
                    if store.block is not block:
                        break
                    stores.append(store)
                    state = input_state(store)
                for count in (8, 4, 2):
                    if count <= len(stores) and _merge_stores(stores[:count], layout):
                        changed = True
                        break
    return changed
