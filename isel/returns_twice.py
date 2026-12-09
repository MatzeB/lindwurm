"""The abnormal edges of a function with returns-twice calls, made on its
first MIR (doc/returns_twice.md).

`add_abnormal_edges()` runs at the end of the transfer (`llvm2mir()`), on
the unscheduled generic MIR of one function:

1. Each call that returns twice (`returns_twice()`: `setjmp`, `vfork`)
   ends its block as an invoke: what depends on it moves into its new
   *arrival* block (`split_after()` of isel/split_block.py), which takes
   its result as an argument. An `invoke` that returns twice gets its
   arrival on its normal edge.
2. Each call that may jump back (`may_jump_back()`) and that an arrival or
   the receiver of a `__builtin_setjmp` reaches ends its block the same
   way, and every such call, the returns-twice ones included, gets an edge
   into the function's one dispatch block, which leads to each arrival
   and receiver. An `invoke` takes it behind its landing pad.
3. SSA repair (`_Repair`): a value some use of which its definition no
   longer dominates, now that the abnormal edges count, is stored into a
   slot of its own at the end of the block defining it and loaded at the
   start of each arrival it is live into that the definition does not
   dominate; block arguments at the iterated dominance frontier of those
   definitions join them. No block entered abnormally joins: the dispatch
   block's edges pass nothing but ARBITRARY values, such as the result of
   a second return, which the jump sets.

For example

    %r:llvm<i32>, %s1:state = g.call [...] %setjmp, %buf, %s0
    %c:llvm<i1> = g.icmp [pred=$g.eq] %r, %zero
    g.br %c
    > ^then %s1
    > ^else %s1

becomes

    %r:llvm<i32>, %s1:state = g.invoke [...] %setjmp, %buf, %s0
    > ^bb.arrival %s1, %r
    > ^dispatch %s1
  ^bb.arrival(%s2:state, %v:llvm<i32>) abnormal_entry:
    %c:llvm<i1> = g.icmp [pred=$g.eq] %v, %zero
    g.br %c
    > ^then %s2
    > ^else %s2
  ^dispatch(%s3:state) abnormal_entry:
    %u:llvm<i32> = g.arbitrary
    g.abnormal_dispatch
    > ^bb.arrival %s3, %u
"""

from __future__ import annotations

from collections.abc import Sequence
from dataclasses import dataclass, field

from graph.dominance import DominatorTree, compute_dominator_tree, dominance_frontiers
from ir.critical_edges import split_edge
from ir.ir import (
    Block,
    BlockEdgeOperand,
    Operand,
    Operation,
    OpOperand,
    Value,
    predecessor_blocks,
    successor_blocks,
)
from ir.mutate import invalidate_operation, remove_edge, replace_uses_with
from isel import generic_ops as ops
from isel import matchers as g
from isel.generic_build import build, build_iconst, build_values
from isel.generic_ops import (
    AllocaProperties,
    BranchProperties,
    CallProperties,
    InlineAsmCallProperties,
    LLVMSourceProperties,
    LLVMValueType,
    LoadProperties,
    StoreProperties,
)
from isel.split_block import BlockNames, split_after
from llvm_ir.attributes import Attribute
from llvm_ir.function import Function
from llvm_ir.intrinsics import function_attributes
from llvm_ir.types import IntegerType, PointerType
from llvm_transform.returns_twice import LONGJMP_ASM
from mir.arbitrary import ARBITRARY, ArbitraryProperties
from mir.mifunction import (
    MIFunction,
    block_address,
    get_value_name,
    is_abnormal_entry,
    set_abnormal_entry,
    set_block_address,
    set_successor_probabilities,
    set_value_name,
    successor_probabilities,
)
from mir.mioperation import MIOperationProperties
from mir.mistate import StateType, state_operand, state_result, type_state
from mir.returns_twice import ABNORMAL_DISPATCH

# An abnormal edge is taken at most once per setjmp, a call returns as a
# rule: the normal edge's numerator over 2^31 and the abnormal one's.
_NORMAL = (1 << 31) - 1
_ABNORMAL = 1


def _call_attributes(call: Operation) -> list[Attribute]:
    """The attributes of `call` and of the function its `g.global` callee
    names."""
    properties = call.props(CallProperties)
    attributes = list(properties.attributes)
    if (function := _callee(call)) is not None:
        attributes += function_attributes(function)
    return attributes


def _has(attributes: list[Attribute], name: str) -> bool:
    return any(not a.is_string and a.name == name for a in attributes)


def returns_twice(operation: Operation) -> bool:
    """Whether `operation` is a call that may return twice: one marked
    `returns_twice`, at the call site or on its callee."""
    return operation.name in (ops.I_Call, ops.I_Invoke) and _has(
        _call_attributes(operation), "returns_twice"
    )


def arrival_call(block: Block) -> Operation | None:
    """The returns-twice invoke whose arrival `block` is: the one whose
    normal edge enters it; None for a receiver."""
    if not is_abnormal_entry(block):
        return None
    for edge in block.ins:
        source = edge.source
        if edge is not source.outs[0] or not source.operations:
            continue
        terminator = source.terminator()
        if terminator.name is ops.I_Invoke and returns_twice(terminator):
            return terminator
    return None


def may_jump_back(operation: Operation) -> bool:
    """Whether `operation` is a call that may jump to a returns-twice call
    of its caller: any call of a function with effects but one that is
    `nocallback`, which LLVM defines to come back only by returning or
    unwinding: a function declared here, defined in another module.
    Intrinsics and inline assembly do not jump, but for the jump of a
    `__builtin_longjmp`, which is refused here."""
    if (
        operation.name is ops.I_InlineAsmCall
        and operation.props(InlineAsmCallProperties).asm_string == LONGJMP_ASM
    ):
        raise ValueError(
            "__builtin_longjmp in a function with returns-twice calls is not supported"
        )
    if operation.name not in (ops.I_Call, ops.I_Invoke):
        return False
    if state_result(operation) is None:
        # Without effects it cannot reach a `longjmp`.
        return False
    # `nocallback` is a promise about other modules: it has no effect on
    # a function this module defines, nor on a call that may reach one.
    callee = _callee(operation)
    if callee is None or callee.defined_in_module():
        return True
    return not _has(_call_attributes(operation), "nocallback")


def _callee(call: Operation) -> Function | None:
    """The function the `g.global` callee of `call` names, if it does."""
    if not call.operands:
        return None
    owner = call.operands[0].value.owner
    target = owner.properties if isinstance(owner, Operation) else None
    function = target.value if isinstance(target, LLVMSourceProperties) else None
    return function if isinstance(function, Function) else None


@dataclass(slots=True)
class _Edges:
    function: MIFunction
    names: BlockNames
    dispatch: Block
    # Where the dispatch block leads.
    receivers: list[Block] = field(default_factory=list)
    # The calls with an abnormal edge.
    jumping: list[Operation] = field(default_factory=list)


def add_abnormal_edges(function: MIFunction, receivers: list[Block]) -> bool:
    """Make each returns-twice call and each call that may jump back an
    invoke into the dispatch block, which leads to each arrival and to each
    of `receivers`, the blocks where a `__builtin_longjmp` lands, and
    repair SSA. Whether the function has abnormal edges."""
    calls = [
        operation
        for block in function.blocks
        for operation in block.operations
        if returns_twice(operation)
    ]
    if not calls and not receivers:
        return False
    if not calls and not _jumpers_reached(receivers):
        # Nothing here can jump, so no receiver is ever entered.
        for receiver in receivers:
            _retire_receiver(function, receiver)
        return False
    dispatch = Block(parent=function)
    set_value_name(dispatch, "dispatch")
    set_abnormal_entry(dispatch)
    # Behind every block but the exit, which stays last.
    function.blocks.insert(len(function.blocks) - 1, dispatch)
    dispatch.add_argument(type_state)
    edges = _Edges(function, BlockNames(function), dispatch)
    for call in calls:
        edges.receivers.append(_arrival(edges, call))
    for receiver in receivers:
        set_abnormal_entry(receiver)
        edges.receivers.append(receiver)
    _jumping_calls(edges)
    # In function order, as the dispatch block's edges are added.
    order = {block: index for index, block in enumerate(function.blocks)}
    edges.receivers.sort(key=order.__getitem__)
    edges.jumping.sort(key=lambda call: order[call.block])
    for call in edges.jumping:
        _add_abnormal_edge(edges, call)
    for receiver in edges.receivers:
        values = [dispatch.arguments[0]]
        for argument in receiver.arguments[1:]:
            # The jump sets the result.
            (value,) = build_values(
                dispatch, ARBITRARY, (argument.type,), (), ArbitraryProperties()
            )
            values.append(value)
        dispatch.add_successor(receiver, values)
    build(dispatch, ABNORMAL_DISPATCH, (), MIOperationProperties())
    _repair_ssa(function, dispatch)
    return True


def _jumpers_reached(receivers: list[Block]) -> bool:
    """Whether a call that may jump back follows one of `receivers`, where
    the `__builtin_setjmp` they belong to has run: only such a call can
    enter a receiver."""
    reached: dict[Block, None] = {}
    pending = list(receivers)
    while pending:
        block = pending.pop()
        if block in reached:
            continue
        reached[block] = None
        pending.extend(successor_blocks(block))
    return any(
        may_jump_back(operation) for block in reached for operation in block.operations
    )


def _retire_receiver(function: MIFunction, receiver: Block) -> None:
    """Remove the never-entered `receiver`. Its address stays stored in the
    jump buffer, so the label moves to the block the receiver leads to, the
    `__builtin_setjmp`'s continuation, which nothing else names."""
    (edge,) = receiver.outs
    join = edge.dest
    label = block_address(receiver)
    assert block_address(join) is None
    set_block_address(receiver, None)
    set_block_address(join, label)
    remove_edge(edge)
    for operation in tuple(receiver.operations):
        for operand in operation.operands:
            operand.clear()
        invalidate_operation(operation)
    assert not receiver.ins
    function.blocks.remove(receiver)
    receiver.parent = None


def _arrival(edges: _Edges, call: Operation) -> Block:
    """End the block of the returns-twice `call` with it and give it an
    arrival, which takes its result."""
    block = call.block
    if call.name is ops.I_Invoke:
        arrival = _split_normal_edge(edges, call, "arrival")
    else:
        arrival = _end_block(edges, call, "arrival")
    set_abnormal_entry(arrival)
    results = [r for r in call.results if not isinstance(r.type, StateType)]
    if results:
        (result,) = results
        argument = arrival.add_argument(result.type)
        replace_uses_with(result, argument)
        block.outs[0].add_operand(result)
    edges.jumping.append(call)
    return arrival


def _end_block(edges: _Edges, call: Operation, suffix: str) -> Block:
    """Make `call` the invoke ending its block, with what depends on it
    moved into a new block behind it, its normal destination."""
    block = call.block
    rest, state = split_after(call, edges.names, f"{get_value_name(block)}.{suffix}")
    state_operand(call).set(state)
    call.name = ops.I_Invoke
    block.operations.remove(call)
    block.operations.append(call)
    after = state_result(call)
    assert after is not None
    block.add_successor(rest, [after])
    return rest


def _split_normal_edge(edges: _Edges, invoke: Operation, suffix: str) -> Block:
    """Put a new block on the normal edge of `invoke`, which only that edge
    enters; the new block."""
    block = invoke.block
    edge = block.outs[0]
    new = split_edge(edges.function, edge)
    name = f"{get_value_name(block)}.{suffix}"
    index = 0
    while name in edges.names.names:
        index += 1
        name = f"{get_value_name(block)}.{suffix}.{index}"
    edges.names.names.add(name)
    set_value_name(new, name)
    # The state goes through the new block's argument, as in every block.
    state = new.add_argument(type_state)
    (operand,) = (o for o in edge.operands if isinstance(o.value.type, StateType))
    block.outs[0].add_operand(operand.value)
    operand.set(state)
    build(new, ops.I_Br, (), BranchProperties())
    return new


def _jumping_calls(edges: _Edges) -> None:
    """Give each call that may jump back and that a receiver reaches a
    block of its own that it ends, and collect them."""
    reached: dict[Block, None] = {}
    pending = list(edges.receivers)
    while pending:
        block = pending.pop()
        if block in reached or block is edges.dispatch:
            continue
        reached[block] = None
        pending.extend(successor_blocks(block))
    work = [block for block in edges.function.blocks if block in reached]
    while work:
        block = work.pop(0)
        terminator = block.operations[-1] if block.operations else None
        if (
            terminator is not None
            and terminator.name is ops.I_Invoke
            and terminator not in edges.jumping
            and may_jump_back(terminator)
        ):
            edges.jumping.append(terminator)
            _isolate_invoke_results(edges, terminator)
        call = next(
            (
                operation
                for operation in block.operations
                if operation is not terminator and may_jump_back(operation)
            ),
            None,
        )
        if call is None:
            continue
        rest = _end_block(edges, call, "resume")
        edges.jumping.append(call)
        # Both halves may hold more calls that jump.
        work[:0] = [block, rest]


def _isolate_invoke_results(edges: _Edges, invoke: Operation) -> None:
    """Give an invoke with an abnormal edge and a result a normal
    destination of its own, where its result counts as defined."""
    if all(isinstance(r.type, StateType) for r in invoke.results):
        return
    if len(invoke.block.outs[0].dest.ins) > 1:
        _split_normal_edge(edges, invoke, "normal")


def _add_abnormal_edge(edges: _Edges, call: Operation) -> None:
    block = call.block
    weights: tuple[int, ...]
    if len(block.outs) == 2:
        # An invoke's landing pad stays its second edge; the abnormal one
        # takes its share from the likelier of the two.
        normal, unwind = successor_probabilities(block) or (_NORMAL, _ABNORMAL)
        if normal >= unwind:
            normal -= _ABNORMAL
        else:
            unwind -= _ABNORMAL
        weights = (normal, unwind, _ABNORMAL)
    else:
        weights = (_NORMAL, _ABNORMAL)
    after = state_result(call)
    assert after is not None
    block.add_successor(edges.dispatch, [after])
    set_successor_probabilities(block, weights)


def _definition_block(value: Value) -> Block:
    """Where `value` counts as defined: a block argument in its block, an
    invoke's result at the start of its normal destination, which only its
    normal edge enters, any other result in its operation's block."""
    owner = value.owner
    if isinstance(owner, Block):
        return owner
    assert isinstance(owner, Operation)
    if owner.name is ops.I_Invoke and not isinstance(value.type, StateType):
        return owner.block.outs[0].dest
    return owner.block


def _use_block(use: Operand) -> Block:
    """Where a use takes place: an edge's at the end of its source."""
    if isinstance(use, OpOperand):
        return use.owner.block
    assert isinstance(use, BlockEdgeOperand)
    return use.owner.source


def _undominated_uses(
    tree: DominatorTree[Block], value: Value, home: Block
) -> list[Operand]:
    uses: list[Operand] = []
    for use in value.uses:
        if (
            isinstance(use, BlockEdgeOperand)
            and isinstance(value.owner, Operation)
            and use.owner is value.owner.block.outs[0]
        ):
            # A result on its operation's first edge: an invoke's normal one.
            continue
        block = _use_block(use)
        if not tree.is_reachable(block):
            # Code that never runs; it keeps what it reads.
            continue
        if not tree.dominates(home, block):
            uses.append(use)
    return uses


def _repair_ssa(function: MIFunction, dispatch: Block) -> None:
    """Rewrite each use its definition does not dominate to read the value
    that reaches it, as the module docstring says."""
    tree = compute_dominator_tree(
        function.entry(), predecessor_blocks, successor_blocks
    )
    frontiers = dominance_frontiers(tree, predecessor_blocks)
    values: list[Value] = []
    for block in function.blocks:
        values.extend(block.arguments)
        for operation in block.operations:
            values.extend(operation.results)
    for value in values:
        home = _definition_block(value)
        if not tree.is_reachable(home):
            continue
        uses = _undominated_uses(tree, value, home)
        if uses:
            _Repair(function, tree, frontiers, dispatch, value, home).run(uses)


@dataclass(slots=True)
class _Repair:
    """The SSA repair of one value, defined in `home`: it goes to memory
    at the end of `home` and comes back at the start of each arrival it is
    live into that `home` does not dominate, and block arguments join
    those definitions where they meet."""

    function: MIFunction
    tree: DominatorTree[Block]
    frontiers: dict[Block, dict[Block, None]]
    dispatch: Block
    value: Value
    home: Block
    # The value at the start of each block that defines or joins it anew.
    definitions: dict[Block, Value] = field(default_factory=dict)
    undefined: Value | None = None

    def run(self, uses: list[Operand]) -> None:
        live = self._live_in(uses, ())
        arrivals = [
            edge.dest
            for edge in self.dispatch.outs
            if edge.dest in live and not self.tree.dominates(self.home, edge.dest)
        ]
        if arrivals:
            self._reload(arrivals)
            live = self._live_in(uses, arrivals)
        # The iterated dominance frontier of the definitions, where the
        # value is live; in function order.
        pending = [self.home, *arrivals]
        seen: set[Block] = set()
        while pending:
            block = pending.pop()
            for join in self.frontiers.get(block, ()):
                if join not in seen:
                    seen.add(join)
                    pending.append(join)
        # No block entered abnormally joins: no code may stand on its edges
        # from the dispatch block, and where the value is live into one
        # but has no load there, its definition dominates it, so that
        # whatever reaches it is the value itself.
        joins = [
            block
            for block in self.function.blocks
            if block in seen
            and block in live
            and block not in self.definitions
            and not is_abnormal_entry(block)
        ]
        for join in joins:
            self.definitions[join] = join.add_argument(self.value.type)
        for join in joins:
            for edge in join.ins:
                edge.add_operand(self._at_end(edge.source))
        for use in uses:
            if isinstance(use, OpOperand):
                use.set(self._at_start(use.owner.block))
            else:
                use.set(self._at_end(_use_block(use)))

    def _live_in(self, uses: list[Operand], arrivals: Sequence[Block]) -> set[Block]:
        """The blocks the value is live into, up from `uses` to `home` or
        one of `arrivals`."""
        stops = {self.home, *arrivals}
        live: set[Block] = set()
        pending: list[Block] = []
        for use in uses:
            block = _use_block(use)
            if isinstance(use, OpOperand) or block not in stops:
                pending.append(block)
        while pending:
            block = pending.pop()
            if block in live:
                continue
            live.add(block)
            if block in stops:
                continue
            pending.extend(predecessor_blocks(block))
        return live

    def _reload(self, arrivals: list[Block]) -> None:
        """Store the value at the end of `home` and load it at the start of
        each of `arrivals`; a state needs neither, its arrival's own state
        argument follows it."""
        if isinstance(self.value.type, StateType):
            for arrival in arrivals:
                self.definitions[arrival] = arrival.arguments[0]
            return
        typ = g.value_type(self.value)
        layout = self.function.data_layout
        align = layout.abi_alignment(typ)
        entry = self.function.entry()
        (slot,) = build_values(
            entry,
            ops.I_Alloca,
            (LLVMValueType(PointerType(0)),),
            (build_iconst(self.function, IntegerType(32), 1),),
            AllocaProperties(allocated_type=typ, align=align),
        )
        set_value_name(slot, f"{get_value_name(self.value) or 'value'}.slot")
        _store_at_end(self.home, self.value, slot, align)
        for arrival in arrivals:
            state = arrival.arguments[0]
            loaded, after = build_values(
                arrival,
                ops.I_Load,
                (self.value.type, type_state),
                (slot, state),
                LoadProperties(align=align),
            )
            (keep,) = (
                use
                for use in state.uses
                if isinstance(use, OpOperand) and use.owner is loaded.owner
            )
            replace_uses_with(state, after)
            keep.set(state)
            self.definitions[arrival] = loaded

    def _at_start(self, block: Block) -> Value:
        definition = self.definitions.get(block)
        if definition is not None:
            return definition
        idom = self.tree.immediate_dominator(block)
        return self._undefined_value() if idom is None else self._at_end(idom)

    def _at_end(self, block: Block) -> Value:
        current: Block | None = block
        while current is not None and self.tree.is_reachable(current):
            if current is self.home:
                return self.value
            definition = self.definitions.get(current)
            if definition is not None:
                return definition
            current = self.tree.immediate_dominator(current)
        return self._undefined_value()

    def _undefined_value(self) -> Value:
        """What a path that never passed a definition reads: the dispatch
        block's state for a state, else an ARBITRARY there. No path that
        runs has it."""
        if isinstance(self.value.type, StateType):
            return self.dispatch.arguments[0]
        if self.undefined is None:
            (self.undefined,) = build_values(
                self.dispatch, ARBITRARY, (self.value.type,), (), ArbitraryProperties()
            )
        return self.undefined


def _store_at_end(block: Block, value: Value, slot: Value, align: int) -> None:
    """Store `value` into `slot` at the end of `block`, in front of a
    terminator that takes a state, such as a call that may jump back,
    else behind every effect the block's edges pass on."""
    terminator = block.terminator()
    operand = state_operand(terminator) if _takes_state(terminator) else None
    if operand is not None:
        (after,) = build_values(
            block,
            ops.I_Store,
            (type_state,),
            (value, slot, operand.value),
            StoreProperties(align=align),
        )
        operand.set(after)
        return
    states = {
        operand.value
        for edge in block.outs
        for operand in edge.operands
        if isinstance(operand.value.type, StateType)
    }
    if not states:
        # Nothing runs behind the block.
        return
    (state,) = states
    (after,) = build_values(
        block,
        ops.I_Store,
        (type_state,),
        (value, slot, state),
        StoreProperties(align=align),
    )
    for edge in block.outs:
        for operand in edge.operands:
            if operand.value is state:
                operand.set(after)


def _takes_state(operation: Operation) -> bool:
    return any(isinstance(o.value.type, StateType) for o in operation.operands)
