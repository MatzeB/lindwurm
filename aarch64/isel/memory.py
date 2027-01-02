"""AArch64 selection of memory: loads and stores, ordered and atomic
transfers, fences, stack slots of allocas and their lifetimes, jump tables."""

from __future__ import annotations

from functools import partial

from ir.ir import Block, Operation, OpOperand, Value
from ir.mutate import invalidate_operation, replace_uses_with
from isel import matchers as g
from isel.alloca_lifetime import reachable_states, scoped_lifetime
from isel.dynamic_stack import is_dynamic_alloca
from isel.extensions import ExtensionKind
from isel.generic_ext_ops import (
    I_PtrAdd,
)
from isel.generic_ops import (
    AllocaProperties,
    AtomicCmpXchgProperties,
    AtomicRMWProperties,
    BuiltinCallProperties,
    FenceProperties,
    I_Alloca,
    I_ExtractElement,
    I_Global,
    I_InsertElement,
    I_Load,
    I_SExt,
    I_ShuffleVector,
    I_Store,
    I_ZExt,
    LLVMSourceProperties,
    LoadProperties,
    MemoryAccessProperties,
)
from isel.mir_state import load_fold_would_cycle
from llvm_ir.globals import GlobalVariable
from llvm_ir.instructions import AtomicOrdering
from llvm_ir.types import ArrayType, StructType, Type, VectorType
from llvm_transform.stack_protector import DEFAULT_BUFFER_SIZE
from mir.jump_table import MIJumpTable, block_jump_table, set_block_jump_table
from mir.mifunction import (
    MIFunction,
    get_stack_object_name,
)
from mir.mioperation import (
    RegisterClassOperand,
    RegisterClassResult,
    WriteRegister,
    add_mi_operand,
    new_mi_operation,
    operand_constraints,
)
from mir.mistack import StackObject, frame_setup
from mir.mistate import (
    optional_input_state,
    type_state,
)
from passes.refusal import RefusedInputError

from .. import memory
from ..gen import registers as r
from ..gen.instructions import (
    I_ADRP,
    I_BR,
    I_DMB,
    DMBProperties,
    I_ORNWrs,
    I_ORNXrs,
    I_SUBWrs,
    I_SUBXrs,
)
from ..instruction_lists import (
    FLOAT_LOADS,
    FLOAT_STORES,
    LANE_LOADS,
    LOADS,
    PREFETCH,
    SIGNED_LOADS,
    SPLAT_LOADS,
    STORES,
)
from ..policy import AArch64Policy
from ..stack import (
    GUARD_DIRECT,
    GUARD_GOT,
    LIFETIME_END,
    LIFETIME_MARKERS,
    LIFETIME_START,
    STACK_ADDRESS,
    STACK_LOAD,
    STACK_STORE,
    StackProperties,
)
from .atomics import (
    DMB_ISH,
    DMB_ISHLD,
    RMW_FAMILIES,
    STLUR,
    acquires,
    atomic_bits,
    atomic_opcode,
    releases,
)
from .context import Context, _inputs, _instruction, _materialize, _result
from .jump_tables import (
    JUMP_TABLE_DEST32,
    JUMP_TABLE_DEST64,
    JumpTableDestProperties,
    JumpTableReference,
)
from .lanes import lane_bits
from .matchers import _bits, _width, data_bits, is_float_value
from .pages import direct_page
from .vector_legalize import FLOAT_VECTOR_OPS, short_bits
from .vectors import vector_width


def _fixed_slot(function: MIFunction, op: Operation) -> StackObject:
    props = op.props(AllocaProperties)
    count = op.operands[0].value
    n = g.int_constant(count)
    if props.align > 16:
        raise RefusedInputError(
            f"@{function.name}: unsupported alloca alignment {props.align}"
        )
    if (
        op.block is not function.entry()
        or n is None
        or optional_input_state(op) is not None
        or props.inalloca
        or props.swifterror
    ):
        raise RefusedInputError(f"@{function.name}: unsupported AArch64 alloca")
    layout = function.data_layout
    size = layout.alloc_size(props.allocated_type) * (n & ((1 << _bits(count)) - 1))
    align = props.align or layout.abi_alignment(props.allocated_type)
    if size >= 1 << 31 or align > 16:
        raise RefusedInputError(
            f"@{function.name}: unsupported alloca size {size}, alignment {align}"
        )
    return StackObject(max(1, size), align)


def _source_states(ctx: Context) -> set[Value]:
    if ctx.source_states is None:
        ctx.source_states = reachable_states(ctx.source)
    return ctx.source_states


def _alloca_slot(ctx: Context, op: Operation) -> StackObject:
    """As x86: an alloca shares storage only by its proven lifetime regions
    (isel/alloca_lifetime.py)."""
    slot = ctx.alloca_slots.get(op)
    if slot is None:
        slot = ctx.alloca_slots[op] = _fixed_slot(ctx.source, op)
        slot.lifetime_scoped, slot.does_not_escape = scoped_lifetime(
            ctx.source, op.results[0], slot.size_bytes, partial(_source_states, ctx)
        )
    return slot


def _lifetime(ctx: Context, op: Operation, state: Value) -> Value:
    """A marker of a whole alloca in state order, or nothing: unknown pointers
    and partial extents stay opaque."""
    args = g.call_arguments(op)
    pointer = args[-1]
    if not g.matches(pointer, I_Alloca) or is_dynamic_alloca(
        g.operation(pointer), ctx.source
    ):
        return state
    slot = _alloca_slot(ctx, g.operation(pointer))
    size = g.int_constant(args[0]) if len(args) == 2 else -1
    if size not in (-1, slot.size_bytes):
        return state
    name = op.props(BuiltinCallProperties).callee_name
    opcode = LIFETIME_START if name.startswith("llvm.lifetime.start") else LIFETIME_END
    props = StackProperties()
    props.slot = slot
    marker = new_mi_operation(opcode, ctx.block, props)
    add_mi_operand(marker, type_state, state)
    return marker.add_result(type_state)


def _discard_unused_lifetimes(function: MIFunction) -> None:
    """Give no storage to an alloca nothing but its markers refers to."""
    used = {
        op.props(StackProperties).slot
        for block in function.blocks
        for op in block.operations
        if op.name is STACK_ADDRESS
    }
    for block in function.blocks:
        for op in list(block.operations):
            if op.name in LIFETIME_MARKERS:
                slot = op.props(StackProperties).slot
                if slot in used:
                    get_stack_object_name(function, slot)
                    continue
                replace_uses_with(op.results[0], op.operands[0].value)
                invalidate_operation(op)


def _alloca(ctx: Context, op: Operation) -> Value:
    props = StackProperties()
    props.slot = _alloca_slot(ctx, op)
    get_stack_object_name(ctx.function, props.slot)
    address = new_mi_operation(STACK_ADDRESS, ctx.entry, props)
    add_mi_operand(address, type_state, frame_setup(ctx.function))
    return address.add_result(RegisterClassResult(r.CLS_GPR64))


def _low_half_of(data: Value) -> Value | None:
    """The Q-register vector whose low half D vector `data` is shuffled
    from; None otherwise."""
    if not g.matches(data, I_ShuffleVector):
        return None
    vector = g.input_value(data, 0)
    mask = g.vector_mask(data)
    if (
        mask is None
        or vector_width(vector) != 128
        or any(k is not None and k != i for i, k in enumerate(mask))
    ):
        return None
    return vector


def _low_lane_of(data: Value, bits: int) -> Value | None:
    """The vector of 64 or 128 bits whose lane 0 `data` is, its lanes `bits`
    wide (16, 32 or 64); None otherwise."""
    if bits not in (16, 32, 64) or not g.matches(data, I_ExtractElement):
        return None
    vector = g.input_value(data, 0)
    if g.int_constant(g.input_value(data, 1)) != 0 or vector_width(vector) not in (
        64,
        128,
    ):
        return None
    typ = g.value_type(vector)
    if not isinstance(typ, VectorType) or data_bits(data) != bits:
        return None
    return vector


def _ordered_transfer(
    ctx: Context, op: Operation, ordering: AtomicOrdering, bits: int, state: Value
) -> Value:
    """An acquiring load or a releasing store, of one base register. An
    acquire load takes LDAPR where the processor has it, as llc."""
    policy = ctx.function.policy
    assert isinstance(policy, AArch64Policy)
    if op.name is I_Load:
        family = "LDAR"
        if ordering is AtomicOrdering.ACQUIRE and "rcpc" in policy.features:
            family = "LDAPR"
        name = atomic_opcode(family, bits)
        selected = new_mi_operation(name, ctx.block)
        _inputs(ctx, selected, (op.operands[0].value,))
        rt = name.RES_Rt
        assert isinstance(rt, WriteRegister)
        ctx.value_map[op.results[0]] = _result(selected, rt)
    else:
        data, pointer = op.operands[0].value, op.operands[1].value
        offset = _signed_offset(pointer) if "rcpc-immo" in policy.features else None
        if offset is None:
            selected = new_mi_operation(atomic_opcode("STLR", bits), ctx.block)
        else:
            name = STLUR[bits]
            pointer, displacement = offset
            selected = new_mi_operation(
                name, ctx.block, name.properties_type(offset=displacement)
            )
        _inputs(ctx, selected, (None if g.int_constant(data) == 0 else data, pointer))
    add_mi_operand(selected, type_state, state)
    return selected.add_result(type_state)


def _signed_offset(pointer: Value) -> tuple[Value, int] | None:
    """The base and nonzero nine-bit byte offset of a pointer, as STLUR
    takes them."""
    if not g.matches(pointer, I_PtrAdd):
        return None
    base, index = g.data_inputs(g.operation(pointer))
    constant = g.int_constant(index)
    if constant is None or constant == 0 or not -256 <= constant < 256:
        return None
    return base, constant


def _atomic_rmw(ctx: Context, op: Operation, state: Value) -> Value:
    """One LSE instruction; `sub` adds the negated value, `and` clears its
    complement."""
    props = op.props(AtomicRMWProperties)
    bits = atomic_bits(g.value_type(op.results[0]))
    assert bits is not None
    pointer, value = op.operands[0].value, op.operands[1].value
    wide = bits == 64
    width = 64 if wide else 32
    operand: Value | None = None if g.int_constant(value) == 0 else value
    constant = g.int_constant(value)
    if props.operation in ("sub", "and") and constant is not None:
        # Negated or complemented here, as llc does.
        changed = -constant if props.operation == "sub" else ~constant
        mask = (1 << width) - 1
        operand = (
            None if changed & mask == 0 else _materialize(ctx, changed & mask, width)
        )
    elif props.operation == "sub" and operand is not None:
        operand = _instruction(
            ctx, I_SUBXrs if wide else I_SUBWrs, None, operand, shift=0
        )
    elif props.operation == "and":
        operand = _instruction(
            ctx, I_ORNXrs if wide else I_ORNWrs, None, operand, shift=0
        )
    name = atomic_opcode(
        RMW_FAMILIES[props.operation],
        bits,
        acquire=acquires(props.ordering),
        release=releases(props.ordering),
    )
    selected = new_mi_operation(name, ctx.block)
    _inputs(ctx, selected, (operand, pointer))
    add_mi_operand(selected, type_state, state)
    rt = name.RES_Rt
    assert isinstance(rt, WriteRegister)
    ctx.value_map[op.results[0]] = _result(selected, rt)
    return selected.add_result(type_state)


def _cmpxchg(ctx: Context, op: Operation, state: Value) -> Value:
    """CAS; its result is the old value, which `extractvalue 0` reads. The
    orderings merge as llc's: acquire if either acquires, release if the
    success releases or the failure is sequentially consistent."""
    props = op.props(AtomicCmpXchgProperties)
    pointer, expected, new = (o.value for o in op.operands[:3])
    bits = atomic_bits(g.value_type(expected))
    assert bits is not None
    name = atomic_opcode(
        "CAS",
        bits,
        acquire=acquires(props.success_ordering) or acquires(props.failure_ordering),
        release=releases(props.success_ordering)
        or props.failure_ordering is AtomicOrdering.SEQUENTIALLY_CONSISTENT,
    )
    selected = new_mi_operation(name, ctx.block)
    out = name.RES_out
    assert isinstance(out, WriteRegister)
    _inputs(
        ctx,
        selected,
        # The result is tied to the expected value, which needs a register.
        (expected, None if g.int_constant(new) == 0 else new, pointer),
        out,
    )
    add_mi_operand(selected, type_state, state)
    ctx.value_map[op.results[0]] = _result(selected, out)
    return selected.add_result(type_state)


def _prefetch(ctx: Context, op: Operation, state: Value) -> Value:
    """Encode the access kind, cache level and streaming hint as in LowerPREFETCH."""
    pointer, rw, locality, cache = g.call_arguments(op)
    write = g.int_constant(rw)
    level = g.int_constant(locality)
    data = g.int_constant(cache)
    assert write is not None and level is not None and data is not None
    hint = (write << 4) | ((1 - data) << 3) | (2 * (3 - level) if level else 1)
    name, inputs, fields = memory.address(pointer, PREFETCH, 8, op.block)
    selected = new_mi_operation(
        name, ctx.block, name.properties_type(Rt=hint, **fields)
    )
    _inputs(ctx, selected, inputs)
    add_mi_operand(selected, type_state, state)
    return selected.add_result(type_state)


def _fence(ctx: Context, op: Operation, state: Value) -> Value:
    """DMB ISHLD orders earlier loads, DMB ISH all accesses, as llc. A fence
    within one thread makes no code: the state chain orders it."""
    props = op.props(FenceProperties)
    if props.sync_scope == b"singlethread":
        return state
    option = DMB_ISHLD if props.ordering is AtomicOrdering.ACQUIRE else DMB_ISH
    barrier = new_mi_operation(I_DMB, ctx.block, DMBProperties(CRm=option))
    add_mi_operand(barrier, type_state, state)
    return barrier.add_result(type_state)


def _jump_table(ctx: Context, source: Block, term: Operation, state: Value) -> Value:
    """The destination of the table entry, then BR (aarch64/isel/jump_tables.py).
    The table moves to the selected block, its slots the same edges. The
    entry is loaded in the state chain at the end of the block, so that it
    stays below the range check; the state it passes on is returned."""
    table = block_jump_table(source)
    assert table is not None
    selected = MIJumpTable(table.entries)
    set_block_jump_table(ctx.block, selected)
    index = term.operands[0].value
    name = JUMP_TABLE_DEST32 if _width(index) == 32 else JUMP_TABLE_DEST64
    reference = JumpTableReference(selected)
    dest = new_mi_operation(name, ctx.block, JumpTableDestProperties(reference))
    _inputs(ctx, dest, (index,))
    add_mi_operand(dest, type_state, state)
    dst, scratch = name.RES_dst, name.RES_scratch
    assert isinstance(dst, WriteRegister) and isinstance(scratch, WriteRegister)
    target = _result(dest, dst)
    _result(dest, scratch)
    after = dest.add_result(type_state)
    _inputs(ctx, new_mi_operation(I_BR, ctx.block), (target,))
    return after


def _array_class(ctx: Context, typ: Type, threshold: int) -> int:
    if isinstance(typ, ArrayType):
        return 2 if ctx.source.data_layout.alloc_size(typ) >= threshold else 1
    if isinstance(typ, StructType):
        return max(
            (_array_class(ctx, t, threshold) for t in typ.contained_types), default=0
        )
    return 0


def _protect_arrays(ctx: Context) -> None:
    """Carry the allocation type's layout class past instruction selection."""
    if not any(slot.protector for slot in ctx.alloca_slots.values()):
        return
    threshold = DEFAULT_BUFFER_SIZE
    for attr in ctx.source.attributes:
        if (
            attr.name == "stack-protector-buffer-size"
            and isinstance(attr.argument, str)
            and attr.argument.isdecimal()
        ):
            threshold = int(attr.argument)
    for op, slot in ctx.alloca_slots.items():
        if g.int_constant(op.operands[0].value) != 1:
            slot.protected_array = 2 if slot.size_bytes >= threshold else 1
        else:
            slot.protected_array = _array_class(
                ctx, op.props(AllocaProperties).allocated_type, threshold
            )


def _protect_stack(ctx: Context, op: Operation, state: Value) -> Value:
    guard, pointer = g.call_arguments(op)
    if not g.matches(pointer, I_Alloca) or is_dynamic_alloca(
        g.operation(pointer), ctx.source
    ):
        raise RefusedInputError(
            f"@{ctx.source.name}: llvm.stackprotector needs a static slot"
        )
    slot = _alloca_slot(ctx, g.operation(pointer))
    if slot.size_bytes != 8 or _bits(guard) != 64:
        raise RefusedInputError(f"@{ctx.source.name}: invalid llvm.stackprotector slot")
    slot.protector = True
    get_stack_object_name(ctx.function, slot)
    props = StackProperties()
    props.slot = slot
    selected = new_mi_operation(STACK_STORE, ctx.block, props)
    _inputs(ctx, selected, (guard,))
    add_mi_operand(selected, type_state, state)
    return selected.add_result(type_state)


def _guard_read(
    ctx: Context, policy: AArch64Policy, pointer: Value, data: Value, state: Value
) -> Value | None:
    if g.matches(pointer, I_Global):
        symbol = g.operation(pointer).props(LLVMSourceProperties).value
        if not isinstance(symbol, GlobalVariable) or symbol.name != "__stack_chk_guard":
            return None
        name = GUARD_DIRECT if policy.static_guard and not policy.darwin else GUARD_GOT
        selected = new_mi_operation(name, ctx.block)
    elif g.matches(pointer, I_Alloca):
        slot = ctx.alloca_slots.get(g.operation(pointer))
        if slot is None or not slot.protector:
            return None
        props = StackProperties()
        props.slot = slot
        selected = new_mi_operation(STACK_LOAD, ctx.block, props)
    else:
        return None
    add_mi_operand(selected, type_state, state)
    ctx.value_map[data] = selected.add_result(RegisterClassResult(r.CLS_GPR64))
    return selected.add_result(type_state)


def _q_bases(order: list[Operation]) -> dict[Operation, tuple[Value, int]]:
    """Share a base for at least two consecutive pairs of Q accesses."""
    # Use only nonnegative displacements so each access can start out
    # as an ordinary scaled LDR or STR before the late pairing pass.
    scaled_end = 4096 * 16
    pair_end = 64 * 16
    groups: dict[tuple[Value, bool], dict[int, Operation]] = {}
    for op in order:
        load = op.name is I_Load
        if not load and op.name is not I_Store:
            continue
        pointer = op.operands[0 if load else 1].value
        if not g.matches(pointer, I_PtrAdd):
            continue
        data = op.results[0] if load else op.operands[0].value
        if vector_width(data) != 128 or op.props(MemoryAccessProperties).volatile:
            continue
        base, index = g.data_inputs(g.operation(pointer))
        offset = g.int_constant(index)
        if offset is None:
            continue
        if offset % 16:
            # Each private pointer costs an ADD. Keeping the first live
            # through four accesses saves three ADDs for one register.
            # Check the normal match first: a nested offset can bring
            # the total back into scaled reach.
            _, inputs, _ = memory.address(pointer, LOADS[128], 16, op.block)
            if inputs[0] is not pointer or len(pointer.uses) != 1:
                continue
        elif scaled_end - pair_end < offset < scaled_end:
            # First piece of a split access near the end of scaled reach.
            # Group the other pieces by this pointer, not its own base.
            base, offset = pointer, 0
        elif not (0 < offset < pair_end and g.matches(base, I_PtrAdd)):
            continue
        groups.setdefault((base, load), {}).setdefault(offset, op)

    result: dict[Operation, tuple[Value, int]] = {}
    for (base, load), group in groups.items():
        if len(group) < 4:
            continue
        for start in group:
            if start - 16 in group:
                continue
            while start in group:
                end = start + 16
                while end in group and end - start < pair_end:
                    end += 16
                # For a split transfer the last piece must need the
                # pointer anyway. Otherwise keep folding into the root.
                if start == 0:
                    _, index = g.data_inputs(g.operation(base))
                    displacement = g.int_constant(index)
                    assert displacement is not None
                    if displacement + end <= scaled_end:
                        break
                elif start % 16 == 0:
                    break
                if end - start >= 64:
                    anchor = group[start].operands[0 if load else 1].value
                    for offset in range(start, end, 16):
                        result[group[offset]] = anchor, offset - start
                start = end
    return result


def _lane_target(load: Operation) -> tuple[Operation, Operation | None] | None:
    """The insertelement that puts the loaded scalar, its one reader, into a
    vector lane in the load's block, with the shuffle that repeats that lane
    everywhere if it is the insertion's one reader."""
    data = load.results[0]
    if len(data.uses) != 1:
        return None
    (use,) = data.uses
    if not isinstance(use, OpOperand) or use.number != 1:
        return None
    insert = use.owner
    if insert.name is not I_InsertElement or insert.block is not load.block:
        return None
    vector = insert.results[0]
    index = g.int_constant(insert.operands[2].value)
    width = vector_width(vector)
    if index is None or width not in (64, 128):
        return None
    # A narrow integer load has a wider carrier; the lane keeps its bits.
    bits = load.props(MemoryAccessProperties).memory_bits or data_bits(data)
    if not 0 <= index < width // lane_bits(vector) or lane_bits(vector) != bits:
        return None
    if load_fold_would_cycle(load, insert):
        return None
    count = width // lane_bits(vector)
    splats = [
        use
        for use in vector.uses
        if isinstance(use, OpOperand)
        and use.owner.name is I_ShuffleVector
        and use.number < 2
        and _repeats(use.owner, use.number * count + index)
    ]
    if not splats:
        return insert, None
    # Selecting such a shuffle reads the scalar behind the insertion
    # (lanes.shuffle(), float_splat()): fold it too, or keep the load.
    shuffle = splats[0].owner
    if (
        len(vector.uses) != 1
        or vector_width(shuffle.results[0]) not in (64, 128)
        # A product takes the lane of the scalar's own register, as llc.
        or any(
            isinstance(use, OpOperand) and use.owner.name in FLOAT_VECTOR_OPS
            for use in shuffle.results[0].uses
        )
        or load_fold_would_cycle(
            load,
            shuffle,
            data_inputs=tuple(
                o.value for o in shuffle.operands if o.value is not vector
            ),
        )
    ):
        return None
    return insert, shuffle


def _repeats(shuffle: Operation, lane: int) -> bool:
    """Whether every defined lane of `shuffle` is its input lane `lane`."""
    mask = g.vector_mask(shuffle.results[0])
    return (
        mask is not None
        and any(k is not None for k in mask)
        and all(k is None or k == lane for k in mask)
    )


def _base_register_saves(ctx: Context, op: Operation, pointer: Value) -> bool:
    """Whether a transfer off `pointer` as a base register alone costs no
    more than the load it replaces: not where the load would fold its only
    use of a displacement or index, the low part of a page address, or a
    stack address, each of which would take an ADD first."""
    bits = op.props(MemoryAccessProperties).memory_bits or data_bits(op.results[0])
    if direct_page(ctx, pointer, bits // 8, op.block):
        return False
    return not (g.matches(pointer, I_PtrAdd, I_Alloca) and len(pointer.uses) == 1)


def _low_lane_load(
    ctx: Context, op: Operation, insert: Operation, state: Value, alignment: int
) -> Value | None:
    """An integer H, S or D lane loaded into lane 0 of an undefined vector:
    LDR of that width into the vector's register, as llc, with every
    addressing form, instead of a load into a general register and DUP.
    Float lanes load there already; bytes have no such form here."""
    result = insert.results[0]
    bits = lane_bits(result)
    if bits not in FLOAT_LOADS or is_float_value(op.results[0]):
        return None
    forms = FLOAT_LOADS[bits]
    name, inputs, fields = memory.address(
        op.operands[0].value, forms, bits // 8, op.block
    )
    selected = new_mi_operation(
        name,
        ctx.block,
        name.properties_type(**fields, align=alignment, volatile=False),
    )
    _inputs(ctx, selected, inputs)
    add_mi_operand(selected, type_state, state)
    rt = name.RES_Rt
    assert isinstance(rt, WriteRegister)
    value = _result(selected, rt)
    view = RegisterClassResult(
        r.CLS_FPR64 if vector_width(result) == 64 else r.CLS_FPR128
    )
    view.subregister_index = {
        16: r.AArch64SubReg.hsub,
        32: r.AArch64SubReg.ssub,
        64: r.AArch64SubReg.dsub,
    }[bits]
    value.type = view
    ctx.value_map[result] = value
    return selected.add_result(type_state)


def _lane_load(
    ctx: Context, op: Operation, state: Value, alignment: int
) -> Value | None:
    """LD1 of one lane for a load whose one reader inserts it into a vector,
    LD1R where a shuffle repeats that lane in all of them, as llc. Both take
    a base register alone: an address with a displacement or an index would
    need an ADD first and save nothing. An insertion into lane 0 of an
    undefined vector is a load into the register's low lane
    (`_low_lane_load()`)."""
    target = _lane_target(op)
    if target is None:
        return None
    insert, shuffle = target
    pointer = op.operands[0].value
    vector = insert.operands[0].value
    index = g.int_constant(insert.operands[2].value)
    if shuffle is None and not index and g.is_undef_or_poison(vector):
        low = _low_lane_load(ctx, op, insert, state, alignment)
        # A byte takes LD1R off a base register, others their plain load.
        if low is not None or lane_bits(vector) != 8:
            return low
    if not _base_register_saves(ctx, op, pointer):
        return None
    bits = lane_bits(insert.results[0])
    if shuffle is not None:
        result = shuffle.results[0]
        name = SPLAT_LOADS[vector_width(result), bits]
        inputs: tuple[Value, ...] = (pointer,)
        fields: dict[str, int] = {}
    else:
        assert index is not None
        result = insert.results[0]
        if g.is_undef_or_poison(vector):
            name = SPLAT_LOADS[vector_width(result), bits]
            inputs, fields = (pointer,), {}
        else:
            name = LANE_LOADS[vector_width(result), bits]
            inputs, fields = (vector, pointer), {"idx": index}
    selected = new_mi_operation(
        name, ctx.block, name.properties_type(**fields, align=alignment)
    )
    rd = next(spec for spec in name.operands_results if isinstance(spec, WriteRegister))
    _inputs(ctx, selected, inputs, rd)
    add_mi_operand(selected, type_state, state)
    ctx.value_map[result] = _result(selected, rd)
    return selected.add_result(type_state)


def _transfer(
    ctx: Context, op: Operation, state: Value, shared: tuple[Value, int] | None
) -> Value:
    load = op.name is I_Load
    data = op.results[0] if load else op.operands[0].value
    access = op.props(MemoryAccessProperties)
    vector = vector_width(data) or short_bits(data)
    bits = vector or access.memory_bits or data_bits(data)
    policy = ctx.function.policy
    assert isinstance(policy, AArch64Policy)
    alignment = access.align or ctx.source.data_layout.abi_alignment(g.value_type(data))
    # Unordered and monotonic accesses are plain ones, as llc's; the state
    # chain keeps them in place.
    ordering = access.ordering
    if ordering is not None and ordering not in (
        AtomicOrdering.UNORDERED,
        AtomicOrdering.MONOTONIC,
    ):
        return _ordered_transfer(ctx, op, ordering, bits, state)
    if "strict-align" in policy.features and alignment < bits // 8:
        raise RefusedInputError(
            f"@{ctx.source.name}: unaligned {op.name.name} with strict-align"
        )
    if load and not vector and ordering is None and not access.volatile:
        lane = _lane_load(ctx, op, state, alignment)
        if lane is not None:
            return lane
    # Shared extensions can be part of the legalized load. Fold a
    # single local user here, without changing the width of the access.
    dest = data
    signed = load and op.props(LoadProperties).extension is ExtensionKind.SIGN
    if (
        load
        and not vector
        and not is_float_value(data)
        and bits == _bits(data)
        and len(data.uses) == 1
    ):
        (use,) = data.uses
        if isinstance(use, OpOperand) and use.owner.name in (I_SExt, I_ZExt):
            dest = use.owner.results[0]
            signed = use.owner.name is I_SExt
    # A store of +0.0 writes WZR or XZR, as llc's.
    zero = not load and g.float_constant_bits(data) == 0
    lane = (
        None
        if load
        else _low_half_of(data)
        if vector == 64
        else None
        if vector
        else _low_lane_of(data, bits)
    )
    if lane is not None:
        data = lane
    if (
        (vector and vector <= 64)
        or lane is not None
        or (is_float_value(data) and not zero)
    ):
        forms = (FLOAT_LOADS if load else FLOAT_STORES)[bits]
    elif signed:
        forms = SIGNED_LOADS[bits, _width(dest)]
    else:
        forms = (LOADS if load else STORES)[bits]
    pointer = op.operands[0 if load else 1].value
    if (
        load
        and not vector
        and not is_float_value(data)
        and access.volatile
        and bits == 64
        and ordering is None
    ):
        result = _guard_read(ctx, policy, pointer, data, state)
        if result is not None:
            return result
    if pages := direct_page(ctx, pointer, bits // 8, op.block):
        page, ref = pages
        name = forms.scaled
        inputs = (_instruction(ctx, I_ADRP, label=page),)
        props = name.properties_type(
            offset=ref, align=alignment, volatile=access.volatile
        )
    else:
        if shared is not None:
            base, offset = shared
            name, inputs, fields = forms.scaled, (base,), {"offset": offset}
        else:
            name, inputs, fields = memory.address(pointer, forms, bits // 8, op.block)
        props = name.properties_type(
            **fields, align=alignment, volatile=access.volatile
        )
    selected = new_mi_operation(name, ctx.block, props)
    if not load:
        inputs = (None if zero or g.int_constant(data) == 0 else data, *inputs)
    _inputs(ctx, selected, inputs)
    add_mi_operand(selected, type_state, state)
    if load:
        rt = name.RES_Rt
        assert isinstance(rt, WriteRegister)
        ctx.value_map[dest] = _result(selected, rt)
        # An indexed address can use the original W index even when
        # its extension was folded into this load.
        ctx.value_map[data] = ctx.value_map[dest]
    if lane is not None and vector_width(lane) != bits:
        # The lane is the low H, S or D view of its register, as llc
        # stores it.
        read = RegisterClassOperand(
            r.CLS_FPR64 if vector_width(lane) == 64 else r.CLS_FPR128
        )
        read.subregister_index = {
            16: r.AArch64SubReg.hsub,
            32: r.AArch64SubReg.ssub,
            64: r.AArch64SubReg.dsub,
        }[bits]
        operand_constraints(selected)[0] = read
    if vector in (16, 32):
        # Keep D as the allocation unit for the whole cast chain. The
        # actual load or store addresses only its low H or S lane.
        view = r.AArch64SubReg.hsub if vector == 16 else r.AArch64SubReg.ssub
        if load:
            result = RegisterClassResult(r.CLS_FPR64)
            result.subregister_index = view
            selected.results[0].type = result
        else:
            read = RegisterClassOperand(r.CLS_FPR64)
            read.subregister_index = view
            operand_constraints(selected)[0] = read
    return selected.add_result(type_state)
