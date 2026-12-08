"""Prepare a function with returns-twice calls for its abnormal edges.

`prepare_returns_twice(function)` finds the calls that return twice
(`returns_twice` at the call site or on the callee: `setjmp`, `vfork`) and
the calls that may jump back to one (`may_jump_back()`), and gives each a
block of its own that it ends, followed by nothing but a branch: the
transfer to MIR makes those calls invokes with an abnormal edge into the
dispatch block (isel/llvm2mir.py, mir/returns_twice.py). An `invoke` ends
its block already; one that returns twice gets a new block on its normal
edge for its arrival, and so does one with a result whose normal
destination has other predecessors, where a demoted result is stored. It then demotes
to the stack every value used where, with those edges, its definition no
longer dominates the use: an entry-block alloca, a store behind the
definition, a load in front of each such use. A returns-twice call's own
result counts as defined at the start of its arrival, the block behind it,
where the transfer gives it a block argument. For example

    %r = call i32 @setjmp(ptr @buf)
    %c = icmp eq i32 %r, 0

becomes

    %r = call i32 @setjmp(ptr @buf)
    br label %setjmp.arrival
  setjmp.arrival:
    store i32 %r, ptr %r.demoted    ; only if a use needs it
    %c = icmp eq i32 %r, 0

and a later use of `%r` that the dispatch block reaches without passing
the arrival loads `%r.demoted`. See doc/returns_twice.md.
"""

from __future__ import annotations

from dataclasses import dataclass, field

from graph.dominance import DominatorTree, compute_dominator_tree
from llvm_ir.attributes import Attribute
from llvm_ir.basic_block import BasicBlock, Instruction
from llvm_ir.constants import BlockAddress
from llvm_ir.function import Argument, Function
from llvm_ir.instructions import (
    Alloca,
    Br,
    Call,
    CallBase,
    InlineAsm,
    Invoke,
    Load,
    Phi,
    PtrAdd,
    Store,
)
from llvm_ir.intrinsics import function_attributes
from llvm_ir.names import Namer
from llvm_ir.transform import (
    erase_instruction,
    insert_before,
    replace_all_uses_with,
    set_operand,
)
from llvm_ir.types import FunctionType, IntegerType, PointerType, typ_void
from llvm_ir.values import Value

SJLJ_SETJMP = "llvm.eh.sjlj.setjmp"
SJLJ_LONGJMP = "llvm.eh.sjlj.longjmp"
# Intrinsics that jump: to a `__builtin_setjmp`'s receiver.
JUMPING_INTRINSICS = frozenset((SJLJ_LONGJMP,))


@dataclass(slots=True)
class ReturnsTwicePlan:
    """What the transfer turns into abnormal edges."""

    # Where the dispatch block leads, in function order: the arrival behind
    # each returns-twice call, and the receiver of each `__builtin_setjmp`.
    receivers: list[BasicBlock] = field(default_factory=list)
    # Each returns-twice call and its arrival, which takes its result.
    arrivals: dict[CallBase, BasicBlock] = field(default_factory=dict)
    # Every call with an abnormal edge, the returns-twice ones included,
    # in function order; each ends its block, followed by a branch.
    jumping: list[CallBase] = field(default_factory=list)


def call_attributes(call: CallBase) -> list[Attribute]:
    """The attributes of `call` and of its direct callee."""
    attributes = [*call.attributes]
    for group in call.attribute_groups:
        attributes += group.attributes
    target = call.operands[CallBase.OP_target]
    if isinstance(target, Function):
        attributes += function_attributes(target)
    return attributes


def _has(attributes: list[Attribute], name: str) -> bool:
    return any(not a.is_string and a.name == name for a in attributes)


def _intrinsic(call: CallBase) -> str | None:
    target = call.operands[CallBase.OP_target]
    if isinstance(target, Function) and target.isIntrinsic():
        return target.name
    return None


def returns_twice(instruction: Instruction) -> bool:
    """Whether `instruction` is a call that may return twice: one marked
    `returns_twice`; `llvm.eh.sjlj.setjmp` is not a call here, as
    `prepare_returns_twice()` lowers it."""
    return (
        isinstance(instruction, CallBase)
        and _intrinsic(instruction) is None
        and _has(call_attributes(instruction), "returns_twice")
    )


def may_jump_back(call: CallBase) -> bool:
    """Whether `call` may jump to a returns-twice call of its caller: any
    call but one of an intrinsic (except those that jump) or of inline
    assembly, or one that is `nocallback`, which LLVM defines to jump back
    only by returning or unwinding."""
    name = _intrinsic(call)
    if name is not None:
        return name in JUMPING_INTRINSICS
    if isinstance(call.operands[CallBase.OP_target], InlineAsm):
        return False
    return not _has(call_attributes(call), "nocallback")


def prepare_returns_twice(function: Function) -> ReturnsTwicePlan | None:
    """Split and demote as the module docstring says; None for a function
    without returns-twice calls, which stays as it is. `__builtin_longjmp`
    becomes its jump everywhere (`lower_builtin_longjmp()`)."""
    calls = [
        instruction
        for block in function.basic_blocks
        for instruction in block.instructions
        if isinstance(instruction, CallBase)
        and (returns_twice(instruction) or _intrinsic(instruction) == SJLJ_SETJMP)
    ]
    if not calls:
        lower_builtin_longjmp(function)
        return None
    namer = Namer(function)
    plan = ReturnsTwicePlan()
    for call in calls:
        if _intrinsic(call) == SJLJ_SETJMP:
            if isinstance(call, Invoke):
                raise ValueError("An invoke of llvm.eh.sjlj.setjmp")
            plan.receivers.append(_lower_builtin_setjmp(function, call, namer))
            continue
        arrival = (
            _split_normal_edge(function, call, namer, "arrival")
            if isinstance(call, Invoke)
            else _split_after(function, call, namer, "arrival")
        )
        plan.arrivals[call] = arrival
        plan.receivers.append(arrival)
        plan.jumping.append(call)
    reached = _reachable(plan.receivers)
    for block in function.basic_blocks:
        if block not in reached:
            continue
        for instruction in list(block.instructions):
            if not isinstance(instruction, CallBase) or instruction in plan.arrivals:
                continue
            if not may_jump_back(instruction):
                continue
            if _intrinsic(instruction) is not None:
                raise ValueError(
                    "__builtin_longjmp in a function with returns-twice calls is "
                    "not supported"
                )
            if not isinstance(instruction, Invoke):
                # The rest of the block lands behind the call, and is
                # visited next, as `reached` grows with it.
                reached.add(_split_after(function, instruction, namer, "resume"))
            plan.jumping.append(instruction)
    # An invoke's result counts as defined at the start of its normal
    # destination (`_home()`), where a demoted one is stored: a block only
    # its normal edge enters.
    for block in list(function.basic_blocks):
        invoke = block.instructions[-1] if block.instructions else None
        if not isinstance(invoke, Invoke) or invoke.type is typ_void:
            continue
        normal = invoke.normal_destination
        assert isinstance(normal, BasicBlock)
        if _predecessor_count(function, normal) > 1:
            _split_normal_edge(function, invoke, namer, "normal")
    # In function order: the transfer adds the abnormal edges in this order.
    jumping = set(plan.jumping)
    plan.jumping = [
        instruction
        for block in function.basic_blocks
        for instruction in block.instructions
        if isinstance(instruction, CallBase) and instruction in jumping
    ]
    _demote(function, plan, namer)
    lower_builtin_longjmp(function)
    return plan


def lower_builtin_longjmp(function: Function) -> None:
    """Replace each `llvm.eh.sjlj.longjmp(buf)` by its jump, as LLVM's x86
    backend makes it: the frame pointer from `buf[0]`, the stack pointer
    from `buf[2]`, then a jump to the receiver at `buf[1]`."""
    for block in function.basic_blocks:
        for call in list(block.instructions):
            if not isinstance(call, CallBase) or _intrinsic(call) != SJLJ_LONGJMP:
                continue
            module = function._parent
            assert module is not None
            jump = InlineAsm(
                type=PointerType(0),
                asm_string=_LONGJMP_ASM,
                constraints=b"r,~{rcx},~{rdx},~{memory}",
                side_effects=True,
            )
            replacement = Call(
                None,
                FunctionType(typ_void, (PointerType(0),), False),
                jump,
                call.arguments[:1],
                False,
            )
            replacement.attributes = (Attribute("noreturn"), Attribute("nounwind"))
            insert_before(call, replacement)
            erase_instruction(call)


# Loads the receiver and stack pointer before the frame pointer, which may
# be the buffer's register.
_LONGJMP_ASM = (
    b"movq 8($0), %rcx\n\tmovq 16($0), %rdx\n\tmovq ($0), %rbp\n\t"
    b"movq %rdx, %rsp\n\tjmpq *%rcx"
)


def _lower_builtin_setjmp(
    function: Function, call: CallBase, namer: Namer
) -> BasicBlock:
    """`%r = llvm.eh.sjlj.setjmp(buf)`, whose caller has stored the frame
    and stack pointers to `buf[0]` and `buf[2]`, becomes a store of the
    receiver's address to `buf[1]`, and a phi of 0 from here and 1 from the
    receiver, where a `__builtin_longjmp` lands. The receiver."""
    module = function._parent
    assert module is not None
    block = call.parent
    arrival = _split_after(function, call, namer, "arrival")
    receiver = BasicBlock()
    receiver.name = namer(f"{block.name or 'bb'}.receiver")
    receiver._parent = function
    function.basic_blocks.insert(function.basic_blocks.index(arrival) + 1, receiver)
    branch = Br(None, (arrival,))
    branch._parent = receiver
    receiver.instructions.append(branch)
    i64 = IntegerType(64)
    slot = PtrAdd(None, call.arguments[0], module.constants.integer(i64, 8))
    insert_before(call, slot)
    address = BlockAddress(PointerType(0), (function, receiver))
    insert_before(call, Store(None, address, slot, 8))
    typ = call.type
    phi = Phi(
        None,
        typ,
        (
            module.constants.integer(typ, 0),
            block,
            module.constants.integer(typ, 1),
            receiver,
        ),
    )
    phi.name = call.name
    phi._parent = arrival
    arrival.instructions.insert(0, phi)
    replace_all_uses_with(call, phi)
    erase_instruction(call)
    return receiver


def _split_after(
    function: Function, call: CallBase, namer: Namer, suffix: str
) -> BasicBlock:
    """Move what follows `call` in its block into a new block behind it, and
    end the call's block with a branch there; the new block."""
    block = call.parent
    rest = BasicBlock()
    rest.name = namer(f"{block.name or 'bb'}.{suffix}")
    rest._parent = function
    function.basic_blocks.insert(function.basic_blocks.index(block) + 1, rest)
    index = block.instructions.index(call) + 1
    moved = block.instructions[index:]
    del block.instructions[index:]
    for instruction in moved:
        instruction._parent = rest
        rest.instructions.append(instruction)
    # The successors' phis now come from `rest`.
    for successor in dict.fromkeys(_successors(rest)):
        for phi in successor.instructions:
            if not isinstance(phi, Phi):
                break
            for operand_index in range(1, len(phi.operands), 2):
                if phi.operands[operand_index] is block:
                    set_operand(phi, operand_index, rest)
    branch = Br(None, (rest,))
    branch._parent = block
    block.instructions.append(branch)
    return rest


def _split_normal_edge(
    function: Function, invoke: Invoke, namer: Namer, suffix: str
) -> BasicBlock:
    """Put a new block on the normal edge of `invoke`, which only that edge
    enters; the new block."""
    block = invoke.parent
    normal = invoke.normal_destination
    assert isinstance(normal, BasicBlock)
    edge = BasicBlock()
    edge.name = namer(f"{block.name or 'bb'}.{suffix}")
    edge._parent = function
    function.basic_blocks.insert(function.basic_blocks.index(block) + 1, edge)
    branch = Br(None, (normal,))
    branch._parent = edge
    edge.instructions.append(branch)
    set_operand(invoke, len(invoke.operands) - 2, edge)
    # The unwind destination is a landing pad, never the normal one.
    for phi in normal.instructions:
        if not isinstance(phi, Phi):
            break
        for operand_index in range(1, len(phi.operands), 2):
            if phi.operands[operand_index] is block:
                set_operand(phi, operand_index, edge)
    return edge


def _predecessor_count(function: Function, block: BasicBlock) -> int:
    return sum(
        successor is block
        for source in function.basic_blocks
        for successor in _successors(source)
    )


def _successors(block: BasicBlock) -> list[BasicBlock]:
    if not block.instructions:
        return []
    terminator = block.instructions[-1]
    return [
        operand for operand in terminator.operands if isinstance(operand, BasicBlock)
    ]


def _reachable(starts: list[BasicBlock]) -> set[BasicBlock]:
    seen: set[BasicBlock] = set()
    stack = list(starts)
    while stack:
        block = stack.pop()
        if block in seen:
            continue
        seen.add(block)
        stack.extend(_successors(block))
    return seen


# The dispatch block, a node of the graph the dominators are computed on.
_DISPATCH = BasicBlock()


@dataclass(slots=True)
class _Graph:
    """The CFG with the abnormal edges: from each block a jumping call ends
    to the dispatch node, and from there to each arrival."""

    function: Function
    plan: ReturnsTwicePlan
    sources: list[BasicBlock]
    predecessors: dict[BasicBlock, list[BasicBlock]]

    def successors(self, block: BasicBlock) -> list[BasicBlock]:
        if block is _DISPATCH:
            return list(self.plan.receivers)
        successors = _successors(block)
        if block in self.sources:
            successors.append(_DISPATCH)
        return successors

    def predecessor_list(self, block: BasicBlock) -> list[BasicBlock]:
        return self.predecessors.get(block, [])


def _graph(function: Function, plan: ReturnsTwicePlan) -> _Graph:
    sources = [call.parent for call in plan.jumping]
    graph = _Graph(function, plan, sources, {})
    for block in [*function.basic_blocks, _DISPATCH]:
        for successor in graph.successors(block):
            graph.predecessors.setdefault(successor, []).append(block)
    return graph


def _demote(function: Function, plan: ReturnsTwicePlan, namer: Namer) -> None:
    """Demote each value some use of which its definition no longer
    dominates in the graph with the abnormal edges."""
    graph = _graph(function, plan)
    entry = function.basic_blocks[0]
    tree = compute_dominator_tree(entry, graph.predecessor_list, graph.successors)
    values: list[tuple[Value, BasicBlock]] = [
        (argument, entry) for argument in function.arguments
    ]
    for block in function.basic_blocks:
        values.extend(
            (instruction, _home(instruction, plan))
            for instruction in block.instructions
            if instruction.type is not typ_void
        )
    for value, home in values:
        if isinstance(value, Alloca) and home is entry:
            continue
        uses = [
            use
            for use in value.uses
            if isinstance(use.user, Instruction)
            and not _dominated(tree, home, _use_block(use.user, use.index))
        ]
        if uses:
            _demote_value(function, value, home, uses, plan, namer)


def _home(instruction: Instruction, plan: ReturnsTwicePlan) -> BasicBlock:
    """Where `instruction` counts as defined: a returns-twice call's result
    at the start of its arrival, an invoke's at the start of its normal
    destination, which only its normal edge enters, the others in their
    block."""
    if isinstance(instruction, CallBase) and instruction in plan.arrivals:
        return plan.arrivals[instruction]
    if isinstance(instruction, Invoke):
        normal = instruction.normal_destination
        assert isinstance(normal, BasicBlock)
        return normal
    return instruction.parent


def _use_block(user: Instruction, index: int) -> BasicBlock:
    """Where a use takes place: a phi's at the end of the incoming block."""
    if isinstance(user, Phi):
        incoming = user.operands[index + 1]
        assert isinstance(incoming, BasicBlock)
        return incoming
    return user.parent


def _dominated(
    tree: DominatorTree[BasicBlock], home: BasicBlock, block: BasicBlock
) -> bool:
    if not tree.is_reachable(block):
        # Code that never runs; it keeps what it uses.
        return True
    return tree.dominates(home, block)


def _demote_value(
    function: Function,
    value: Value,
    home: BasicBlock,
    uses: list,
    plan: ReturnsTwicePlan,
    namer: Namer,
) -> None:
    module = function._parent
    assert module is not None
    layout = module.data_layout
    typ = value.type
    entry = function.basic_blocks[0]
    align = layout.abi_alignment(typ)
    slot = Alloca(None, module.constants.integer(IntegerType(32), 1), typ, align)
    slot.name = namer(f"{value.name or 'value'}.demoted")
    insert_before(entry.instructions[0], slot)
    store = Store(None, value, slot, align)
    insert_before(_store_point(value, home, slot, plan), store)
    for use in uses:
        user = use.user
        index = use.index
        load = Load(None, typ, slot, align)
        load.name = namer(f"{value.name or 'value'}.reload")
        if isinstance(user, Phi):
            incoming = user.operands[index + 1]
            assert isinstance(incoming, BasicBlock)
            insert_before(incoming.instructions[-1], load)
        else:
            insert_before(user, load)
        set_operand(user, index, load)


def _store_point(
    value: Value,
    home: BasicBlock,
    slot: Alloca,
    plan: ReturnsTwicePlan,
) -> Instruction:
    """The instruction the store of a demoted `value` goes in front of: the
    first behind the definition that is no phi."""
    if isinstance(value, Argument):
        return slot.parent.instructions[slot.parent.instructions.index(slot) + 1]
    assert isinstance(value, Instruction)
    if isinstance(value, Invoke):
        return _first_non_phi(home)
    if value in plan.arrivals or (
        isinstance(value, CallBase) and value in plan.jumping
    ):
        # Its block ends behind it; the store goes into the block it
        # continues in, which only it enters.
        block = home if value in plan.arrivals else _successors(value.parent)[0]
        return _first_non_phi(block)
    if isinstance(value, Phi):
        return _first_non_phi(value.parent)
    block = value.parent
    return block.instructions[block.instructions.index(value) + 1]


def _first_non_phi(block: BasicBlock) -> Instruction:
    return next(i for i in block.instructions if not isinstance(i, Phi))
