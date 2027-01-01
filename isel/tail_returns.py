"""Duplicate returns into the blocks whose tail call they return, as LLVM's
CodeGenPrepare does (`dupRetToEnableTailCallOpts`).

`duplicate_returns_for_tail_calls()` runs on generic MIR before selection.
Instruction selection makes a tail jump only of a call in the returning
block itself (`_match_tail_call()` in x86/isel). A block that ends in a
`tail` or `musttail` call and jumps with the call's state and results
towards a return of them returns directly instead: the jump becomes a copy
of the return, its edge one to the exit with the call's values. The way to
the return may pass blocks that only jump on with their arguments, as a
join of joins does, and the returning block may end lifetimes before it
returns; those lifetime ends are copied behind the call, where selection
passes over them as llc does. A function that returns nothing returns so
after a call whose result nobody reads. Blocks of the way left without
predecessors go; a returning block with one left returns that edge's
values directly, so that their computation can sink into it.

With an `obstacle` from the target, which says why a call before a return
could not become a jump, a copy is undone where the call would stay a
call: it would only duplicate the return (doc/block_merging.md on copies
of returns). Without one, whether a call becomes a jump is for selection
alone.

The pattern comes from `return c ? f(x) : g(x)` and from the library call
that `rewrite_calls()` keeps on its cold path.

In a function with `"disable-tail-calls"="true"` only `musttail` calls
count: the others stay calls, and copying the return for them would only
duplicate it. A function compiled for size copies them too, as llc does,
although it copies no other returns (doc/tail_duplication.md): a call
that becomes a jump often leaves the function without a frame, and the
copy is undone where it would not.
"""

from __future__ import annotations

from collections.abc import Callable, Iterable
from copy import copy
from dataclasses import dataclass

from ir.ir import Block, BlockEdge, Operation, Value
from ir.mutate import (
    invalidate_operation,
    remove_block_argument,
    remove_edge,
    replace_uses_with,
    set_edge_destination,
)
from isel import generic_ops as ops
from isel import matchers as g
from isel.generic_build import build, build_values
from llvm_ir.attributes import Attribute
from llvm_ir.instructions import TailCallKind
from mir.mifunction import MIFunction
from mir.mioperation import MIOperationProperties
from mir.mistate import StateType, state_operand
from mir.pseudo_probe import (
    PseudoProbe,
    append_block_probes,
    block_probes,
    set_block_probes,
)

_TAIL_KINDS = (TailCallKind.TAIL, TailCallKind.MUSTTAIL)


def tail_calls_disabled(attributes: Iterable[Attribute]) -> bool:
    """Whether function attributes say `"disable-tail-calls"="true"`, which
    leaves only `musttail` calls tail calls (LLVM's X86 LowerCall)."""
    return any(
        attribute.name == "disable-tail-calls" and attribute.argument == "true"
        for attribute in attributes
    )


# Blocks the way from a call to its return may pass, the return included.
_WAY_LIMIT = 4

# Why the call before the return of a block cannot jump, or None.
type TailObstacle = Callable[[MIFunction, Block, Operation], str | None]


def _ends_lifetime(op: Operation) -> bool:
    return op.name is ops.I_BuiltinCall and op.props(
        ops.BuiltinCallProperties
    ).callee_name.startswith("llvm.lifetime.end")


@dataclass(slots=True)
class _Way:
    """What an edge leads to: the blocks up to the return, the values of
    their arguments as the edge passes them, the returning block's lifetime
    ends in state order, the state in front of them and the values
    returned."""

    blocks: list[Block]
    values: dict[Value, Value]
    ret: Operation
    exit_block: Block
    ends: list[Operation]
    state: Value
    returned: list[Value]


def _seen(values: dict[Value, Value], value: Value) -> Value:
    return values.get(value, value)


def _way(edge: BlockEdge) -> _Way | None:
    """Follow `edge` through blocks that only jump on with their arguments
    to one that only ends lifetimes and returns."""
    block = edge.dest
    values = {arg: edge.operands[arg.number].value for arg in block.arguments}
    blocks: list[Block] = []
    for _ in range(_WAY_LIMIT):
        if block in blocks or len(block.outs) != 1:
            return None
        blocks.append(block)
        out = block.outs[0]
        terminator = block.terminator()
        if terminator.name is ops.I_Br:
            if len(block.operations) != 1:
                return None
            block = out.dest
            for arg in block.arguments:
                values[arg] = _seen(values, out.operands[arg.number].value)
            continue
        if terminator.name is not ops.I_Return:
            return None
        ends = block.operations[:-1]
        state = out.operands[0].value
        chain: list[Operation] = []
        if not all(_ends_lifetime(op) for op in ends):
            return None
        while isinstance(state.owner, Operation) and state.owner in ends:
            chain.append(state.owner)
            state = state_operand(state.owner).value
        if len(chain) != len(ends) or state.owner is not block:
            return None
        chain.reverse()
        returned = [_seen(values, operand.value) for operand in out.operands[1:]]
        return _Way(
            blocks, values, terminator, out.dest, chain, values[state], returned
        )
    return None


def _tail_call(
    edge: BlockEdge, way: _Way, kinds: tuple[TailCallKind, ...]
) -> Operation | None:
    """The call of one of `kinds` whose state and results `edge` passes on
    to the return, as the last effect of its source, which ends in an
    unconditional jump. A return of nothing takes a call whose results
    nobody reads; the target's obstacle says whether that holds."""
    source = edge.source
    if len(source.outs) != 1 or source.terminator().name is not ops.I_Br:
        return None
    call = way.state.owner
    if (
        not isinstance(way.state.type, StateType)
        or not isinstance(call, Operation)
        or call.name not in ops.NONTERMINATING_CALLS
        or call.block is not source
        or g.call_properties(call).tail_kind not in kinds
    ):
        return None
    results = [r for r in call.results if not isinstance(r.type, StateType)]
    if way.returned and (
        len(way.returned) != len(results)
        or any(a is not b for a, b in zip(way.returned, results, strict=True))
    ):
        return None
    return call


@dataclass(slots=True)
class _Copy:
    """What `_duplicate()` changed, for `_undo()`."""

    built: list[Operation]
    jump: MIOperationProperties
    dest: Block
    values: list[Value]
    probes: tuple[PseudoProbe, ...]


def _duplicate(edge: BlockEdge, way: _Way) -> _Copy:
    source = edge.source
    undo = _Copy(
        [],
        copy(source.terminator().props(MIOperationProperties)),
        edge.dest,
        [operand.value for operand in edge.operands],
        block_probes(source),
    )
    for block in way.blocks:
        append_block_probes(source, block)
    invalidate_operation(source.terminator())
    state = way.state
    for end in way.ends:
        operands = [
            state if isinstance(o.value.type, StateType) else _seen(way.values, o.value)
            for o in end.operands
        ]
        (state,) = build_values(
            source,
            ops.I_BuiltinCall,
            [r.type for r in end.results],
            operands,
            copy(end.props(ops.BuiltinCallProperties)),
        )
        assert isinstance(state.owner, Operation)
        undo.built.append(state.owner)
    undo.built.append(
        build(source, ops.I_Return, (), copy(way.ret.props(MIOperationProperties)))
    )
    set_edge_destination(edge, way.exit_block, [state, *way.returned])
    return undo


def _undo(edge: BlockEdge, undo: _Copy) -> None:
    source = edge.source
    # The edge reads the last copied lifetime end's state: restore it first.
    set_edge_destination(edge, undo.dest, undo.values)
    for op in reversed(undo.built):
        invalidate_operation(op)
    build(source, ops.I_Br, (), undo.jump)
    set_block_probes(source, undo.probes)


def duplicate_returns_for_tail_calls(
    function: MIFunction, *, obstacle: TailObstacle | None = None
) -> bool:
    """Return from the blocks that end in a `tail` call directly where they
    jump, perhaps through blocks that only pass values on, to a block that
    only returns the call's values; where `obstacle` says the call could
    not jump, not."""
    changed = False
    kinds = (
        (TailCallKind.MUSTTAIL,)
        if tail_calls_disabled(function.attributes)
        else _TAIL_KINDS
    )
    touched: dict[Block, None] = {}
    for block in tuple(function.blocks):
        if block is function.entry():
            continue
        for edge in tuple(block.ins):
            if edge.dest is not block:
                continue
            way = _way(edge)
            if way is None:
                continue
            call = _tail_call(edge, way, kinds)
            if call is None:
                continue
            undo = _duplicate(edge, way)
            if (
                obstacle is not None
                and g.call_properties(call).tail_kind is not TailCallKind.MUSTTAIL
                and obstacle(function, edge.source, call) is not None
            ):
                _undo(edge, undo)
                continue
            changed = True
            touched.update(dict.fromkeys(way.blocks))
    removed: set[Block] = set()
    for block in touched:
        _remove_unreached(function, block, removed)
    for block in touched:
        if (
            block not in removed
            and block.terminator().name is ops.I_Return
            and len(block.ins) == 1
        ):
            _forward_arguments(block)
    return changed


def _remove_unreached(function: MIFunction, block: Block, removed: set[Block]) -> None:
    """Remove `block` if nothing leads to it any more, and after it the
    blocks of a way that only it led to."""
    while block not in removed and not block.ins and block is not function.entry():
        (out,) = block.outs
        following = out.dest
        remove_edge(out)
        for op in reversed(block.operations):
            invalidate_operation(op)
        function.blocks.remove(block)
        removed.add(block)
        if following is function.exit():
            return
        block = following


def _forward_arguments(block: Block) -> None:
    """Return the values of `block`'s only in-edge directly, so that what
    computes them can sink into it rather than staying in front of the
    branch that leads there."""
    (edge,) = block.ins
    for argument in tuple(reversed(block.arguments)):
        if isinstance(argument.type, StateType):
            continue
        incoming = edge.operands[argument.number].value
        replace_uses_with(argument, incoming)
        remove_block_argument(argument)
