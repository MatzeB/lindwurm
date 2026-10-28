"""The shape of the stack frame: where each stack object goes, how large the
frame is, which callee-saved registers the prologue pushes, and in which block
the frame is set up.

`x86_layout_frame()` decides the offsets and the pushes; prologue/epilogue
lowering (x86/prologue_epilogue.py) emits the instructions, setting the frame
up in the block `save_point()` chooses.
"""

from __future__ import annotations

from collections.abc import Sequence

from analysis.block_frequency import (
    BlockFrequencyInfo,
    compute_block_frequencies,
)
from graph.dominance import DominatorTree, compute_dominator_tree
from graph.loops import compute_loopinfo
from ir.ir import (
    Block,
    Operation,
    OpOperand,
    predecessor_blocks,
    successor_blocks,
)
from mir.branch_probability import mir_branch_probabilities
from mir.mifunction import (
    DYNAMIC_STACK,
    FRAME_LAYOUTED,
    MIFunction,
)
from mir.mioperation import (
    ControlFlowShape,
    MIOperationName,
    is_mi_operation,
)
from mir.mistack import StackObject, frame_setup
from mir.mistate import StateType
from mir.registers import assigned_register
from mir.stack_model import StackModel
from regalloc.liveness import compute_liveness
from regalloc.stack_coloring import StackColor, color_stack_objects
from regalloc.stack_lifetimes import LifetimeEvent, color_lifetime_regions

from .callee_saves import CalleeSave, SpillSlot, callee_saves, overlaps, saved_value
from .gen.instructions import I_MOV64mr, I_MOV64rm
from .gen.registers import R_EFLAGS
from .lifetime import LIFETIME_END, LIFETIME_START
from .operands import AddressProperties, RelocationType
from .policy import X86Policy, function_policy, has_calls

# SysV requires rsp % 16 == 0 at a `call`. The call that entered us pushed the
# return address, so on entry rsp % 16 == 8. A nonempty frame subtracts a size
# congruent to 8 modulo 16, aligning rsp throughout the body.
STACK_ALIGNMENT = 16
_ENTRY_MISALIGNMENT = 8
PUSH_SIZE = 8


def stack_addresses(
    function: MIFunction,
) -> list[tuple[Operation, str, AddressProperties]]:
    """Instructions, property names and symbolic stack addresses, in program order."""
    result: list[tuple[Operation, str, AddressProperties]] = []
    for block in function.blocks:
        for operation in block.operations:
            if not is_mi_operation(operation):
                continue
            result.extend(
                (operation, name, props)
                for name, props in _operation_stack_addresses(operation)
            )
    return result


def _operation_stack_addresses(
    operation: Operation,
) -> list[tuple[str, AddressProperties]]:
    operation_name = operation.name
    assert isinstance(operation_name, MIOperationName)
    properties = operation.properties
    result: list[tuple[str, AddressProperties]] = []
    for spec in operation_name.operands_results:
        name = spec.name
        if name is None:
            continue
        value = getattr(properties, name, None)
        if not isinstance(value, AddressProperties):
            continue
        address = value.address
        if address is None:
            continue
        if address.relocation is not RelocationType.STACK_ADDRESS:
            continue
        if not isinstance(address.symbol_or_stackaddress, StackObject):
            continue
        result.append((name, value))
    return result


def spill_slots(function: MIFunction) -> dict[StackObject, SpillSlot]:
    """The slots nothing but spills and reloads of whole general purpose
    registers access, in first-use order."""
    slots: dict[StackObject, SpillSlot] = {}
    other: set[StackObject] = set()
    for operation, name, properties in stack_addresses(function):
        address = properties.address
        assert address is not None
        slot = address.symbol_or_stackaddress
        assert isinstance(slot, StackObject)
        is_store = operation.name is I_MOV64mr and name == "dst"
        is_load = operation.name is I_MOV64rm and name == "src"
        if (
            not (is_store or is_load)
            or slot.size_bytes != 8
            or slot.incoming_offset is not None
            or slot.outgoing_offset is not None
            or address.offset != 0
            or properties.index >= 0
        ):
            other.add(slot)
            continue
        spill = slots.setdefault(slot, SpillSlot())
        (spill.stores if is_store else spill.loads).append(operation)
    return {slot: spill for slot, spill in slots.items() if slot not in other}


def _frame_users(function: MIFunction, setup: Operation) -> list[Block] | None:
    """The blocks that need the frame: those taking the frame-readiness state
    of FrameSetup, which stack accesses and calls do, or addressing a stack
    object. None when something else holds on to it."""
    blocks: list[Block] = []
    for use in setup.results[0].uses:
        if not isinstance(use, OpOperand):
            return None
        blocks.append(use.owner.block)
    blocks += [operation.block for operation, _, _ in stack_addresses(function)]
    return blocks


def _flags_cross_blocks(function: MIFunction) -> bool:
    """Whether a flags value is read outside the block defining it. The SUB and
    ADD of a frame moved away from the entry and the returns would clobber it."""
    for block in function.blocks:
        values = [*block.arguments, *(r for op in block.operations for r in op.results)]
        for value in values:
            if assigned_register(value) is R_EFLAGS and any(
                not isinstance(use, OpOperand) or use.owner.block is not block
                for use in value.uses
            ):
                return True
    return False


def dominated(
    function: MIFunction, dominators: DominatorTree[Block], block: Block
) -> list[Block]:
    return [
        other
        for other in function.blocks
        if dominators.is_reachable(other) and dominators.dominates(block, other)
    ]


def _block_frequencies(function: MIFunction) -> BlockFrequencyInfo[Block]:
    loops = compute_loopinfo(function.entry(), predecessor_blocks, successor_blocks)
    return compute_block_frequencies(
        loops,
        mir_branch_probabilities(loops),
    )


def save_point(
    function: MIFunction, setup: Operation, pushes: Sequence[CalleeSave] = ()
) -> Block | None:
    """Where to set the frame up instead of the entry, or None for the entry.

    The nearest block dominating every user of the frame, moved out of any
    loop it is in, if it runs less often than the entry: a path that needs no
    frame, such as the base case of a recursion, then does without. Every
    edge leaving the blocks it dominates towards another block has to be a
    plain jump, which critical edge splitting provides, to take the teardown.
    The block also has to be one where the `pushes` fit (`_pushes_fit()`).
    """
    users = _frame_users(function, setup)
    entry = function.entry()
    if not users or _flags_cross_blocks(function):
        return None
    dominators = compute_dominator_tree(entry, predecessor_blocks, successor_blocks)
    if not all(dominators.is_reachable(block) for block in users):
        return None
    save = users[0]
    for block in users[1:]:
        save = dominators.nearest_common_dominator(save, block)
    loops = compute_loopinfo(entry, predecessor_blocks, successor_blocks)
    loop = loops.node2loop[save]
    while loop.parent is not None:
        header = loop.members[0]
        assert isinstance(header, Block)
        dominator = dominators.immediate_dominator(header)
        if dominator is None:
            return None
        save = dominator
        loop = loops.node2loop[save]
    if save is entry:
        return None
    frequencies = _block_frequencies(function)
    if frequencies.bounded_weight(save) >= frequencies.bounded_weight(entry):
        return None
    exit_block = function.exit()
    region = dominated(function, dominators, save)
    for block in region:
        for edge in block.outs:
            dest = edge.dest
            if dest is exit_block or dominators.dominates(save, dest):
                continue
            name = block.terminator().name
            assert isinstance(name, MIOperationName)
            if (
                len(block.outs) != 1
                or name.control_flow is not ControlFlowShape.JUMP
                or not any(
                    isinstance(operand.value.type, StateType)
                    for operand in edge.operands
                )
            ):
                return None
    if pushes and not _pushes_fit(function, save, region, pushes):
        return None
    return save


def _pushes_fit(
    function: MIFunction, save: Block, region: list[Block], pushes: Sequence[CalleeSave]
) -> bool:
    """Whether each register still holds its caller's value at the top of
    `save`, where it is pushed, and whether popping it where control leaves
    the blocks `save` dominates overwrites nothing but that value, which the
    successor must receive as an edge operand for the pop to replace."""
    liveness = compute_liveness(set(), function)
    within = set(region)
    exit_block = function.exit()
    at_top = [*save.arguments, *liveness[save].live_in]
    for push in pushes:
        if saved_value(push, at_top) is None:
            return False
        for block in region:
            for edge in block.outs:
                if edge.dest in within or edge.dest is exit_block:
                    continue
                arriving = liveness[edge.dest].live_in
                for value in liveness[block].live_out:
                    if overlaps(value, push.register) and (
                        value not in push.values or value in arriving
                    ):
                        return False
    return True


def _pushes(function: MIFunction, policy: X86Policy) -> list[CalleeSave]:
    """The callee-saved registers the prologue pushes, in push order.

    Those whose slot only ever holds the caller's value, as long as the
    allocator's stores run at least as often as frame setup. A push costs
    about what the store it replaces costs: smaller encodings alone do not
    justify executing saves on additional paths.
    """
    if policy.has_frame_pointer or function.has_property(DYNAMIC_STACK):
        return []
    slots = spill_slots(function)
    saves = callee_saves(function, slots)
    if not saves:
        return []
    setup_state = frame_setup(function)
    assert isinstance(setup_state.owner, Operation)
    at = save_point(function, setup_state.owner, saves) or function.entry()
    frequencies = _block_frequencies(function)
    setup_weight = frequencies.bounded_weight(at)
    return [
        save
        for save in saves
        if sum(
            frequencies.bounded_weight(store.block) for store in slots[save.slot].stores
        )
        >= setup_weight
    ]


def _align_up(value: int, alignment: int) -> int:
    return (value + alignment - 1) & ~(alignment - 1)


def _lifetime_events(
    function: MIFunction, objects: list[StackObject], pushed: set[StackObject]
) -> dict[StackObject, dict[Operation, LifetimeEvent]]:
    events: dict[StackObject, dict[Operation, LifetimeEvent]] = {
        slot: {}
        for slot in objects
        if slot.lifetime_scoped
        and slot.does_not_escape
        and slot.model is StackModel.OPAQUE
        and slot not in pushed
        and slot.pushed is None
        and slot.incoming_offset is None
        and slot.outgoing_offset is None
        and slot.size_bytes > 0
    }
    if len(events) < 2:
        return {}
    for operation, _, properties in stack_addresses(function):
        address = properties.address
        assert address is not None
        slot = address.symbol_or_stackaddress
        assert isinstance(slot, StackObject)
        if slot not in events:
            continue
        event = LifetimeEvent.ACCESS
        if operation.name in (LIFETIME_START, LIFETIME_END):
            if (
                address.offset != 0
                or properties.base != -1
                or properties.index != -1
                or properties.segment is not None
            ):
                del events[slot]
                continue
            event = (
                LifetimeEvent.START
                if operation.name is LIFETIME_START
                else LifetimeEvent.END
            )
        elif operation.name.name in ("LEA64r", "LEA32r", "LEA64_32r"):
            # The source proof follows every derived pointer use and rejects
            # address observations/captures. Computing that pointer early is
            # harmless: all its memory uses remain ordered inside the region.
            continue
        events[slot][operation] = event
    return events


def _take_hole(holes: list[tuple[int, int]], size: int, alignment: int) -> int | None:
    """The lowest offset in `holes` that fits `size` bytes at `alignment`,
    taken out of them, or None."""
    for index, (start, end) in enumerate(holes):
        offset = _align_up(start, alignment)
        if offset + size > end:
            continue
        rest = [(start, offset), (offset + size, end)]
        holes[index : index + 1] = [hole for hole in rest if hole[0] < hole[1]]
        return offset
    return None


def _stack_accesses(
    function: MIFunction,
    units: list[StackColor | StackObject],
    colors: dict[StackObject, StackColor],
) -> dict[StackColor | StackObject, list[tuple[float, int]]]:
    """The accesses of each of `units`: the frequency of their block and the
    displacement within the unit."""
    frequencies = _block_frequencies(function)
    accesses: dict[StackColor | StackObject, list[tuple[float, int]]] = {
        unit: [] for unit in units
    }
    for operation, _, properties in stack_addresses(function):
        address = properties.address
        assert address is not None
        stack_object = address.symbol_or_stackaddress
        assert isinstance(stack_object, StackObject)
        unit = colors.get(stack_object, stack_object)
        if unit in accesses:
            accesses[unit].append(
                (frequencies.bounded_weight(operation.block), address.offset)
            )
    return accesses


def _by_density(
    units: list[StackColor | StackObject],
    accesses: dict[StackColor | StackObject, list[tuple[float, int]]],
    from_top: bool,
) -> list[StackColor | StackObject]:
    """`units` in allocation order, starting at the bottom of the frame: the
    most frequently accessed bytes first, nearest the stack pointer, so that
    their accesses get 8-bit displacements, or last, nearest the frame
    pointer, when `from_top` says that stack objects are addressed from it.
    Accesses count with the frequency of their block. Ties keep the order of
    `units`, first reference first."""
    if len(units) < 2:
        return units
    sign = 1 if from_top else -1
    keys = {
        unit: (
            sign
            * sum(weight for weight, _ in accesses[unit])
            / max(unit.size_bytes, 1),
            index,
        )
        for index, unit in enumerate(units)
    }
    return sorted(units, key=keys.__getitem__)


def _place(
    units: list[StackColor | StackObject], size: int
) -> tuple[dict[StackColor | StackObject, int], int]:
    """Offsets for `units` in order from `size` up, aligned, smaller units
    filling the padding that alignment leaves; and the size after them."""
    offsets: dict[StackColor | StackObject, int] = {}
    # Alignment padding left behind, as [start, end) ranges a later, smaller
    # unit can take.
    holes: list[tuple[int, int]] = []
    for unit in units:
        offset = _take_hole(holes, unit.size_bytes, unit.alignment)
        if offset is None:
            offset = _align_up(size, unit.alignment)
            if offset > size:
                holes.append((size, offset))
            size = offset + unit.size_bytes
        offsets[unit] = offset
    return offsets, size


def _displacement_bytes(displacement: int) -> int:
    """The bytes an rsp-relative address takes for its displacement."""
    if displacement == 0:
        return 0
    return 1 if -128 <= displacement < 128 else 4


def _displacement_cost(
    units: list[StackColor | StackObject],
    accesses: dict[StackColor | StackObject, list[tuple[float, int]]],
    size: int,
) -> float:
    offsets, _ = _place(units, size)
    return sum(
        weight * _displacement_bytes(offsets[unit] + inner)
        for unit in units
        for weight, inner in accesses[unit]
    )


def _most_accessed_first(
    units: list[StackColor | StackObject],
    accesses: dict[StackColor | StackObject, list[tuple[float, int]]],
    size: int,
) -> list[StackColor | StackObject]:
    """`units` in density order, or with the most accessed of them first
    where that costs fewer displacement bytes: at offset 0 an rsp-relative
    access has none, which saves a byte per access of the whole unit, as
    density saves them for each of its bytes within 8-bit reach. With
    narrow slots of 4 bytes, the densest unit is often not the most
    accessed."""
    if len(units) < 2:
        return units
    weights = {unit: sum(weight for weight, _ in accesses[unit]) for unit in units}
    most = max(units, key=weights.__getitem__)
    if most is units[0]:
        return units
    candidate = [most, *(unit for unit in units if unit is not most)]
    if _displacement_cost(candidate, accesses, size) < _displacement_cost(
        units, accesses, size
    ):
        return candidate
    return units


def x86_layout_frame(
    function: MIFunction,
    policy: X86Policy | None = None,
    *,
    stack_coloring: bool = True,
) -> None:
    """Assign rsp-relative offsets to all stack objects.

    Record each object's body-rsp-relative offset and the frame size, then set
    FRAME_LAYOUTED. The slots of pushed callee-saved registers go at the top,
    in push order, just below the return address. Prologue/epilogue lowering
    resolves the symbolic addresses. Objects go in order of access density,
    weighted by block frequency, the densest nearest the register that
    addresses them. By default, private contents-SSA objects with disjoint
    lifetimes share offsets. Opaque objects with proven scoped, nonescaping
    uses can share separate region colors. stack_coloring=False disables
    both.
    """
    assert not function.has_property(FRAME_LAYOUTED), "Frame is already laid out"
    if policy is None:
        policy = function_policy(function)
    pushes = _pushes(function, policy)
    pushed = {push.slot for push in pushes}
    address_properties = [props for _, _, props in stack_addresses(function)]

    # Collect objects in first-use order, which breaks ties of density.
    stack_objects: list[StackObject] = []
    seen: set[StackObject] = set()
    for properties in address_properties:
        address = properties.address
        assert address is not None
        stack_object = address.symbol_or_stackaddress
        assert isinstance(stack_object, StackObject)
        if stack_object in seen:
            continue
        seen.add(stack_object)
        stack_objects.append(stack_object)

    if function.has_property(DYNAMIC_STACK) and any(
        obj.outgoing_offset is not None for obj in stack_objects
    ):
        # A dynamic alloca's memory starts at the stack pointer, where the
        # outgoing arguments would go: selection gives each call an area of
        # its own instead (x86/isel/_isel_dynamic_stack.py).
        raise AssertionError("Outgoing argument slots with a dynamic stack")
    offsets: dict[StackObject, int] = {}
    colors = (
        color_stack_objects(function, stack_objects, excluded=pushed)
        if stack_coloring
        else {}
    )
    if stack_coloring:
        colors.update(
            color_lifetime_regions(
                function,
                stack_objects,
                _lifetime_events(function, stack_objects, pushed),
            )
        )
    # Reserve the maximum outgoing argument area at rsp+0. Locals and spills
    # must never overlap it, even when their first reference precedes a call.
    size = max(
        (
            obj.outgoing_offset + obj.size_bytes
            for obj in stack_objects
            if obj.outgoing_offset is not None
        ),
        default=0,
    )
    # What gets an offset of its own: a stack color, shared by its members,
    # or an uncolored object.
    units: list[StackColor | StackObject] = []
    placed: set[StackColor] = set()
    for stack_object in stack_objects:
        if (
            stack_object.alignment <= 0
            or stack_object.alignment & (stack_object.alignment - 1)
            or stack_object.alignment > STACK_ALIGNMENT
        ):
            raise ValueError("Stack object requires unsupported alignment")
        if stack_object.incoming_offset is not None:
            if (
                stack_object.outgoing_offset is not None
                or stack_object.incoming_offset < 0
            ):
                raise ValueError("Invalid incoming stack object")
            continue
        if stack_object.outgoing_offset is not None:
            if stack_object.outgoing_offset < 0:
                raise ValueError("Invalid outgoing stack object")
            offsets[stack_object] = stack_object.outgoing_offset
            continue
        if stack_object in pushed:
            continue
        color = colors.get(stack_object)
        if color is None:
            units.append(stack_object)
        elif color not in placed:
            placed.add(color)
            units.append(color)
    accesses = _stack_accesses(function, units, colors)
    order = _by_density(units, accesses, policy.has_frame_pointer)
    if not policy.has_frame_pointer:
        order = _most_accessed_first(order, accesses, size)
    unit_offsets, size = _place(order, size)
    for stack_object in stack_objects:
        color = colors.get(stack_object)
        unit = stack_object if color is None else color
        if unit in unit_offsets:
            offsets[stack_object] = unit_offsets[unit]

    # Pushed registers sit directly below the return address, and so does the
    # frame record, regardless of padding: [rbp] holds the caller's rbp and
    # [rbp+8] the return address.
    size += PUSH_SIZE * len(pushes)
    if policy.has_frame_pointer:
        size += 8
    if size == 0 and not has_calls(function):
        frame_size = 0
    else:
        # Subtract 8 modulo 16 so rsp is 16-byte aligned inside the body.
        frame_size = (
            _align_up(size + _ENTRY_MISALIGNMENT, STACK_ALIGNMENT) - _ENTRY_MISALIGNMENT
        )

    if frame_size >= 1 << 31:
        raise ValueError("Stack frame exceeds the supported signed 32-bit size")

    for index, push in enumerate(pushes):
        push.slot.pushed = push.register
        offsets[push.slot] = frame_size - PUSH_SIZE * (index + 1)
    for stack_object in stack_objects:
        stack_object.offset = (
            frame_size + stack_object.incoming_offset
            if stack_object.incoming_offset is not None
            else offsets[stack_object]
        )
    for properties in address_properties:
        address = properties.address
        assert address is not None
        stack_object = address.symbol_or_stackaddress
        assert isinstance(stack_object, StackObject)
        assert stack_object.offset is not None
        if not -(1 << 31) <= address.offset + stack_object.offset < 1 << 31:
            raise ValueError("Stack address exceeds the signed 32-bit displacement")

    function.frame_size = frame_size
    if frame_size:
        # Also support manually constructed MIR with stack accesses or calls.
        frame_setup(function)
    function.add_property(FRAME_LAYOUTED)
