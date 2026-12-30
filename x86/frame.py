"""The shape of the stack frame: where each stack object goes, how large the
frame is, which callee-saved registers the prologue pushes, and in which block
the frame is set up.

`x86_layout_frame()` decides the offsets and the pushes; prologue/epilogue
lowering (x86/prologue_epilogue.py) emits the instructions, setting the frame
up in the block `save_point()` chooses.
"""

from __future__ import annotations

from collections.abc import Collection, Sequence

from analysis.block_frequency import BlockFrequencyInfo
from graph.dominance import DominatorTree
from graph.loops import Loop, LoopInfo
from ir.ir import (
    TERMINATOR,
    Block,
    Operation,
    OpOperand,
    Value,
)
from mir import analyses
from mir.mifunction import (
    DYNAMIC_STACK,
    FRAME_LAYOUTED,
    MIFunction,
)
from mir.mioperation import (
    IS_CALL,
    ControlFlowShape,
    MIOperationName,
    is_mi_operation,
)
from mir.mistack import FRAME_SETUP, StackObject, frame_setup
from mir.mistate import StateType
from mir.registers import assigned_register
from mir.stack_model import StackModel
from mir.traits import UNSCHEDULED
from passes.analysis import AnalysisManager
from passes.run import managed_pass
from regalloc.callee_saves import (
    CalleeSave,
    SpillSlot,
    callee_saves,
    overlaps,
    saved_value,
)
from regalloc.liveness import compute_liveness
from regalloc.stack_coloring import StackColor, color_stack_objects
from regalloc.stack_lifetimes import LifetimeEvent, color_lifetime_regions

from .callee_saves import X86_CALLEE_SAVE_HOOKS
from .combine import result
from .gen.instructions import I_LEA32r, I_LEA64_32r, I_LEA64r, I_MOV64mr, I_MOV64rm
from .gen.registers import R_EFLAGS, R_RBP, R_RSP
from .inline_asm import InlineAsmProperties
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
    if isinstance(properties, InlineAsmProperties):
        for entry in properties.asm.entries:
            value = entry.address
            if (
                value is not None
                and value.address is not None
                and value.address.relocation is RelocationType.STACK_ADDRESS
                and not any(other is value for _, other in result)
            ):
                result.append(("asm", value))
        return result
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


def _uses_frame(operation: Operation, ready: Value) -> bool:
    """Whether `operation` needs the frame or the stack pointer: it addresses
    a stack object, calls, takes the frame-readiness state, or reads or
    writes RSP."""
    return (
        bool(_operation_stack_addresses(operation))
        or operation.has_trait(IS_CALL)
        or any(
            operand.value is ready or assigned_register(operand.value) is R_RSP
            for operand in operation.operands
        )
        or any(assigned_register(result) is R_RSP for result in operation.results)
    )


def setup_stores(
    setup: Operation,
    block: Block,
    saved: Collection[StackObject] = (),
) -> list[Operation]:
    """The stores that frame setup in `block` can push instead.

    Scanning `block` from its top, where the frame is set up, these are the
    stores of whole registers into 8-byte frame objects of their own, each
    object's first, until an operation that needs the frame
    (`_uses_frame()`): only register operations come before each. Pushing
    them at their places and subtracting the rest of the frame after the
    last one gives the same frame, with a 1- or 2-byte push for each 4- to
    8-byte store; the push writes what the store did, so other accesses
    to the object, after it, are unaffected. The store's state result must
    be unused, as the spills' are: the frame-ready state is only defined
    after the SUB. Stores into `saved`, the slots of the callee-saved
    registers the prologue pushes, go with those pushes and are passed
    over.
    """
    ready = setup.results[0]
    stores: list[Operation] = []
    stored: set[StackObject] = set()
    for operation in block.operations:
        if operation.has_trait(UNSCHEDULED):
            continue
        if operation.has_trait(TERMINATOR):
            break
        addresses = _operation_stack_addresses(operation)
        if operation.name is I_MOV64mr and len(addresses) == 1:
            ((name, properties),) = addresses
            assert properties.address is not None
            slot = properties.address.symbol_or_stackaddress
            if name == "dst" and slot in saved:
                continue
            if (
                name == "dst"
                and isinstance(slot, StackObject)
                and slot.size_bytes == 8
                and slot.incoming_offset is None
                and slot.outgoing_offset is None
                and properties.address.offset == 0
                and properties.index < 0
                and slot not in stored
                and slot.pushed is None
                and not result(operation, I_MOV64mr.RES_state).uses
            ):
                stores.append(operation)
                stored.add(slot)
                continue
        if _uses_frame(operation, ready):
            break
    return stores


def setup_block(
    function: MIFunction,
    policy: X86Policy,
    setup: Operation,
    pushes: Sequence[CalleeSave],
    analysis: AnalysisManager[MIFunction],
) -> Block:
    """The block prologue lowering sets a nonempty frame up in."""
    if not may_shrink_wrap(function, policy):
        return function.entry()
    return save_point(function, setup, pushes, analysis=analysis) or function.entry()


def may_shrink_wrap(function: MIFunction, policy: X86Policy) -> bool:
    """Whether the frame may be set up elsewhere than at the entry
    (`save_point()`): not with both a frame pointer and dynamic stack
    allocations, whose teardown starts from RBP."""
    return not (policy.has_frame_pointer and function.has_property(DYNAMIC_STACK))


def _spill_pushes(
    function: MIFunction,
    policy: X86Policy,
    pushes: Sequence[CalleeSave],
    analysis: AnalysisManager[MIFunction],
) -> list[StackObject]:
    """The slots frame setup pushes a store into (`setup_stores()`), in
    push order."""
    if not policy.prologue_spill_pushes or function.has_property(DYNAMIC_STACK):
        return []
    setup = function._frame_setup or next(
        (
            operation
            for block in function.blocks
            for operation in block.operations
            if operation.name is FRAME_SETUP
        ),
        None,
    )
    if setup is None:
        return []
    block = setup_block(function, policy, setup, pushes, analysis)
    saved = {push.slot for push in pushes}
    return [stored_slot(store) for store in setup_stores(setup, block, saved)]


def stored_slot(store: Operation) -> StackObject:
    """The stack object a store of `setup_stores()` writes."""
    ((_, properties),) = _operation_stack_addresses(store)
    assert properties.address is not None
    slot = properties.address.symbol_or_stackaddress
    assert isinstance(slot, StackObject)
    return slot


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


def flags_live_into(function: MIFunction) -> set[Block]:
    """The blocks flags live into, from the block that branched on them
    (doc/scheduling.md, "Flags across an edge"). A frame set up at the top
    of one, or torn down in front of a jump to one, adjusts the stack
    pointer with a LEA."""
    liveness = compute_liveness(set(), function)
    return {
        block
        for block in function.blocks
        if any(
            assigned_register(value) is R_EFLAGS
            for value in (*block.arguments, *liveness[block].live_in)
        )
    }


def dominated(
    function: MIFunction, dominators: DominatorTree[Block], block: Block
) -> list[Block]:
    return [
        other
        for other in function.blocks
        if dominators.is_reachable(other) and dominators.dominates(block, other)
    ]


def save_point(
    function: MIFunction,
    setup: Operation,
    pushes: Sequence[CalleeSave] = (),
    *,
    analysis: AnalysisManager[MIFunction] | None = None,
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
    if not users:
        return None
    if analysis is None:
        analysis = AnalysisManager(function)
    dominators = analysis.get_analysis(analyses.dominators)
    if not all(dominators.is_reachable(block) for block in users):
        return None
    save = users[0]
    for block in users[1:]:
        save = dominators.nearest_common_dominator(save, block)
    loops = analysis.get_analysis(analyses.loops)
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
    frequencies = analysis.get_analysis(analyses.frequencies)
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


def _pushes(
    function: MIFunction, policy: X86Policy, analysis: AnalysisManager[MIFunction]
) -> list[CalleeSave]:
    """The callee-saved registers the prologue pushes, in push order.

    Those whose slot only ever holds the caller's value, as long as the
    allocator's stores run at least as often as frame setup. A push costs
    about what the store it replaces costs: smaller encodings alone do not
    justify executing saves on additional paths. In a function compiled for
    size they do, as long as at most `size_push_share` of frame setup's
    weight returns without passing a store or entering a loop
    (`_unsaved_returns()`).
    """
    slots = spill_slots(function)
    saves = [
        save
        for save in callee_saves(function, slots, X86_CALLEE_SAVE_HOOKS)
        if not (policy.has_frame_pointer and save.register is R_RBP)
    ]
    if not saves:
        return []
    setup_state = frame_setup(function)
    assert isinstance(setup_state.owner, Operation)
    at = setup_block(function, policy, setup_state.owner, saves, analysis)
    share = policy.size_push_share
    if share is not None and share >= 1.0:
        return saves
    frequencies = analysis.get_analysis(analyses.frequencies)
    setup_weight = frequencies.bounded_weight(at)
    if share is not None:
        loops = analysis.get_analysis(analyses.loops)
        return [
            save
            for save in saves
            if _unsaved_returns(
                function,
                at,
                {store.block for store in slots[save.slot].stores},
                frequencies,
                loops,
            )
            <= share * setup_weight
        ]
    return [
        save
        for save in saves
        if sum(
            frequencies.bounded_weight(store.block) for store in slots[save.slot].stores
        )
        >= setup_weight
    ]


def _unsaved_returns(
    function: MIFunction,
    setup: Block,
    stored: Collection[Block],
    frequencies: BlockFrequencyInfo[Block],
    loops: LoopInfo[Block],
) -> float:
    """How often control returns from `setup` without passing a block of
    `stored` and without entering a loop: the short exits on which a push
    and a pop at `setup` run in addition to the work of the path. On a path
    that runs a loop first they hardly count, so a block inside a loop that
    does not contain `setup` stops the path as a store does; loops around
    `setup` are not entered. The walk asks for each block's innermost loop,
    which also holds for an irreducible loop entered by any of its blocks.

    The weight of `setup` flows along the branch probabilities in reverse
    postorder of the blocks reachable before such a stop. Without loops on
    these paths only an edge back to a loop around `setup` leads to a block
    already passed, and it carries nothing. A return that paths with and
    without a store share counts only the flow that came around the stores,
    not its whole weight.
    """
    exit_block = function.exit()
    around: set[Loop[Block]] = set()
    loop: Loop[Block] | None = loops.node2loop[setup]
    while loop is not None:
        around.add(loop)
        loop = loop.parent
    order: list[Block] = []
    seen = {setup}
    stack = [(setup, 0)]
    stops = set(stored)
    while stack:
        block, index = stack.pop()
        if index < len(block.outs) and block not in stops:
            stack.append((block, index + 1))
            successor = block.outs[index].dest
            if successor is not exit_block and successor not in seen:
                seen.add(successor)
                if loops.node2loop[successor] not in around:
                    stops.add(successor)
                stack.append((successor, 0))
        else:
            order.append(block)
    order.reverse()
    probabilities = frequencies.branches.probabilities
    flow = {setup: frequencies.bounded_weight(setup)}
    total = 0.0
    for block in order:
        if block in stops:
            continue
        inflow = min(flow.get(block, 0.0), frequencies.bounded_weight(block))
        if inflow <= 0.0:
            continue
        for index, edge in enumerate(block.outs):
            probability = probabilities[block][index]
            if not probability:
                continue
            share = inflow * probability
            if edge.dest is exit_block:
                total += share
            else:
                flow[edge.dest] = flow.get(edge.dest, 0.0) + share
    return total


def _align_up(value: int, alignment: int) -> int:
    return (value + alignment - 1) & ~(alignment - 1)


def _lifetime_events(
    function: MIFunction, objects: list[StackObject], pushed: set[StackObject]
) -> dict[StackObject, dict[Operation, LifetimeEvent]]:
    events: dict[StackObject, dict[Operation, LifetimeEvent]] = {
        slot: {}
        for slot in objects
        if slot.lifetime_scoped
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
        elif operation.name in (I_LEA64r, I_LEA32r, I_LEA64_32r):
            # Computing the address does not access the storage. Selection
            # checked explicit accesses against the ordered source markers.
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


def _by_density(
    function: MIFunction,
    units: list[StackColor | StackObject],
    colors: dict[StackObject, StackColor],
    from_top: bool,
    analysis: AnalysisManager[MIFunction],
) -> list[StackColor | StackObject]:
    """`units` in allocation order, starting at the bottom of the frame: the
    most frequently accessed bytes first, nearest the stack pointer, so that
    their accesses get 8-bit displacements, or last, nearest the frame
    pointer, when `from_top` says that stack objects are addressed from it.
    Accesses count with the frequency of their block. Ties keep the order of
    `units`, first reference first."""
    if len(units) < 2:
        return units
    frequencies = analysis.get_analysis(analyses.frequencies)
    weights: dict[StackColor | StackObject, float] = dict.fromkeys(units, 0.0)
    for operation, _, properties in stack_addresses(function):
        address = properties.address
        assert address is not None
        stack_object = address.symbol_or_stackaddress
        assert isinstance(stack_object, StackObject)
        unit = colors.get(stack_object, stack_object)
        if unit in weights:
            weights[unit] += frequencies.bounded_weight(operation.block)
    sign = 1 if from_top else -1
    keys = {
        unit: (sign * weights[unit] / max(unit.size_bytes, 1), index)
        for index, unit in enumerate(units)
    }
    return sorted(units, key=keys.__getitem__)


@managed_pass
def x86_layout_frame(
    function: MIFunction,
    policy: X86Policy | None = None,
    *,
    stack_coloring: bool = True,
    am: AnalysisManager[MIFunction] | None = None,
) -> None:
    """Assign rsp-relative offsets to all stack objects.

    Record each object's body-rsp-relative offset and the frame size, then set
    FRAME_LAYOUTED. The slots of pushed callee-saved registers go at the top,
    in push order, below the frame record when present and otherwise below
    the return address, and below them the spill slots frame setup pushes
    a store into (`setup_stores()`), and below them the stack protector's
    slot (`protector`). Prologue/epilogue lowering
    resolves the symbolic addresses. Objects go in order of access density,
    weighted by block frequency, the densest nearest the register that
    addresses them. By default, private contents-SSA objects with disjoint
    lifetimes share offsets. Opaque objects with proven scoped uses can
    share separate region colors. stack_coloring=False disables both forms
    of sharing.
    """
    analyses.preserve_flow(am)
    assert not function.has_property(FRAME_LAYOUTED), "Frame is already laid out"
    if policy is None:
        policy = function_policy(function)
    analysis = am or AnalysisManager(function)
    pushes = _pushes(function, policy, analysis)
    spill_pushes = _spill_pushes(function, policy, pushes, analysis)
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
    # Pushed slots and the stack protector's slot share no offset.
    uncolored = {push.slot for push in pushes}
    uncolored |= {
        stack_object for stack_object in stack_objects if stack_object.protector
    }
    colors = _colors(function, stack_objects, uncolored, stack_coloring)
    offsets, frame_size = _offsets(
        function, policy, stack_objects, colors, pushes, [], analysis
    )
    if spill_pushes:
        compact = policy.compact_frame
        # A pushed slot keeps its color where the push can be the color's
        # slot (_pushed_colors()); with a compact frame, the others stay
        # stores (_profitable_spill_pushes()), without one they leave it.
        pushed_colors = _pushed_colors(
            function, stack_objects, uncolored, spill_pushes, stack_coloring, compact
        )
        kept = _profitable_spill_pushes(
            function,
            policy,
            stack_objects,
            pushed_colors,
            pushes,
            spill_pushes,
            offsets,
            analysis,
        )
        if kept and len(kept) < len(spill_pushes):
            pushed_colors = _pushed_colors(
                function, stack_objects, uncolored, kept, stack_coloring, compact
            )
        spill_pushes = []
        if kept:
            pushed_offsets, pushed_size = _offsets(
                function, policy, stack_objects, pushed_colors, pushes, kept, analysis
            )
            # Alignment padding could still make a compact frame larger.
            if not compact or pushed_size <= frame_size:
                offsets, frame_size = pushed_offsets, pushed_size
                spill_pushes = kept

    if frame_size >= 1 << 31:
        raise ValueError("Stack frame exceeds the supported signed 32-bit size")

    for push in pushes:
        push.slot.pushed = push.register
    for slot in spill_pushes:
        slot.pushed_store = True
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


# The first displacement from RSP that takes four bytes instead of one.
_DISP8_LIMIT = 128


def _profitable_spill_pushes(
    function: MIFunction,
    policy: X86Policy,
    stack_objects: list[StackObject],
    colors: dict[StackObject, StackColor],
    pushes: Sequence[CalleeSave],
    candidates: list[StackObject],
    dense: dict[StackObject, int],
    analysis: AnalysisManager[MIFunction],
) -> list[StackObject]:
    """The `candidates` whose push saves bytes: not one whose reloads would
    need a 32-bit displacement at the top of the frame where they have an
    8-bit one at the slot's place by density (`dense`); from RBP, the top
    is always near. With `policy.compact_frame`, not a slot either that
    shares its offset with other objects (stack coloring, `colors`) where
    the push cannot hold them all (`_push_holds()`): pushed, it would leave
    them a slot of their own, and the frame would grow. Otherwise the push
    is worth those bytes of stack.

    The result is a prefix of `candidates`: a store that stays a store
    needs the frame, so the pushes end before it. Shortening the prefix
    moves the pushes it keeps nowhere, so the displacement test needs one
    pass."""
    for index, slot in enumerate(candidates):
        color = colors.get(slot)
        if (
            policy.compact_frame
            and color is not None
            and not _push_holds(color, candidates)
        ):
            candidates = candidates[:index]
            break
    if candidates and not policy.has_frame_pointer:
        offsets, _ = _offsets(
            function, policy, stack_objects, colors, pushes, candidates, analysis
        )
        for index, slot in enumerate(candidates):
            if dense[slot] < _DISP8_LIMIT <= offsets[slot]:
                candidates = candidates[:index]
                break
    return candidates


def _push_holds(color: StackColor, pushed: Sequence[StackObject]) -> bool:
    """Whether the push of the one member of `color` among `pushed` can be
    the slot of all its members: they fit its eight bytes, and no other
    member is pushed, which would give the color two offsets."""
    return (
        color.size_bytes <= PUSH_SIZE
        and color.alignment <= PUSH_SIZE
        and sum(member in pushed for member in color.objects) <= 1
    )


def _pushed_colors(
    function: MIFunction,
    stack_objects: list[StackObject],
    saved: set[StackObject],
    pushed: Sequence[StackObject],
    stack_coloring: bool,
    compact: bool,
) -> dict[StackObject, StackColor]:
    """The colors of a frame that pushes the stores into `pushed`. A pushed
    slot can share its color: the push writes the slot where the store
    did, before anything else uses the frame, so the members' lifetimes,
    which coloring found disjoint from the store's, stay so (`_offsets()`
    gives them the pushed slot's offset). A pushed slot whose color the
    push cannot hold (`_push_holds()`) leaves coloring, unless `compact`,
    where `_profitable_spill_pushes()` keeps it a store."""
    excluded = set(saved)
    while True:
        colors = _colors(function, stack_objects, excluded, stack_coloring)
        if compact:
            return colors
        leaving = {
            slot
            for slot in pushed
            if slot in colors and not _push_holds(colors[slot], pushed)
        }
        if not leaving:
            return colors
        excluded |= leaving


def _colors(
    function: MIFunction,
    stack_objects: list[StackObject],
    excluded: set[StackObject],
    stack_coloring: bool,
) -> dict[StackObject, StackColor]:
    """The colors whose members share an offset; pushed slots take none."""
    if not stack_coloring:
        return {}
    colors = color_stack_objects(function, stack_objects, excluded=excluded)
    colors.update(
        color_lifetime_regions(
            function,
            stack_objects,
            _lifetime_events(function, stack_objects, excluded),
        )
    )
    return colors


def _offsets(
    function: MIFunction,
    policy: X86Policy,
    stack_objects: list[StackObject],
    colors: dict[StackObject, StackColor],
    pushes: Sequence[CalleeSave],
    spill_pushes: Sequence[StackObject],
    analysis: AnalysisManager[MIFunction],
) -> tuple[dict[StackObject, int], int]:
    """The offset of every stack object but the incoming ones, and the frame
    size, with `pushes` and `spill_pushes` at the top. Changes nothing."""
    pushed = {push.slot for push in pushes} | set(spill_pushes)
    offsets: dict[StackObject, int] = {}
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
    # The stack protector's slot, above the other locals (`protector`).
    protectors: list[StackObject] = []
    for stack_object in stack_objects:
        if (
            stack_object.alignment <= 0
            or stack_object.alignment & (stack_object.alignment - 1)
            or (
                stack_object.alignment > STACK_ALIGNMENT
                and stack_object.incoming_offset is None
            )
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
        if stack_object.protector:
            protectors.append(stack_object)
            continue
        color = colors.get(stack_object)
        if color is not None and any(member in pushed for member in color.objects):
            continue
        if color is None:
            units.append(stack_object)
        elif color not in placed:
            placed.add(color)
            units.append(color)
    unit_offsets: dict[StackColor | StackObject, int] = {}
    # Alignment padding left behind, as [start, end) ranges a later, smaller
    # unit can take.
    holes: list[tuple[int, int]] = []
    for unit in _by_density(
        function, units, colors, policy.has_frame_pointer, analysis
    ):
        offset = _take_hole(holes, unit.size_bytes, unit.alignment)
        if offset is None:
            offset = _align_up(size, unit.alignment)
            if offset > size:
                holes.append((size, offset))
            size = offset + unit.size_bytes
        unit_offsets[unit] = offset
    for stack_object in protectors:
        offset = _align_up(size, stack_object.alignment)
        unit_offsets[stack_object] = offset
        size = offset + stack_object.size_bytes
    for stack_object in stack_objects:
        color = colors.get(stack_object)
        unit = stack_object if color is None else color
        if unit in unit_offsets:
            offsets[stack_object] = unit_offsets[unit]

    # The frame record is the first push; other pushed registers follow it,
    # then the pushed stores. Its location does not depend on padding: [rbp]
    # holds the caller's rbp and [rbp+8] the return address.
    size += PUSH_SIZE * (len(pushes) + len(spill_pushes))
    if policy.has_frame_pointer:
        size += 8
    if size == 0 and not has_calls(function):
        frame_size = 0
    else:
        # Subtract 8 modulo 16 so rsp is 16-byte aligned inside the body.
        frame_size = (
            _align_up(size + _ENTRY_MISALIGNMENT, STACK_ALIGNMENT) - _ENTRY_MISALIGNMENT
        )
    top = [push.slot for push in pushes] + list(spill_pushes)
    for index, slot in enumerate(top):
        offsets[slot] = frame_size - PUSH_SIZE * (
            index + 1 + int(policy.has_frame_pointer)
        )
    # The members of a pushed slot's color share the pushed slot.
    for slot in spill_pushes:
        color = colors.get(slot)
        if color is not None:
            for member in color.objects:
                offsets[member] = offsets[slot]
    return offsets, frame_size
