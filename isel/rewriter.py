"""Ordered generic MIR rewrites selected by operation or callee name.

`Rewrites` keeps a chain of rules per operation name. Rules for a callee
name, exact or by longest prefix, are dispatched by one rule that `on_call()`
and `on_call_prefix()` install at the head of the call operations' chains,
so a call tries its callee's chain before the other rules of its opcode.
The first rule that returns True wins; a declining rule must not mutate MIR.

`apply_rewrites()` follows per-block operation snapshots, optionally
rescanning the whole function to a fixpoint. `rewrite_calls()` takes one
snapshot of the calls and runs it by family priority: emitted calls are not
revisited, even in new blocks. An erased operation is named INVALID and has
no rules, so dispatch skips stale snapshot entries by itself.

Callee names and library-call eligibility are in isel/calls.py.
"""

from __future__ import annotations

from collections.abc import Callable
from dataclasses import dataclass, field

from ir.ir import Block, Operation, OperationName
from isel import generic_ops as ops
from isel.calls import callee_name
from isel.split_block import BlockNames
from mir.mifunction import MIFunction

# The operations whose rules include those of their callee's name.
_CALLS = (ops.I_Call, ops.I_BuiltinCall)


@dataclass(slots=True)
class RewriteContext:
    """Function-local state shared by the rules of one run.

    Targets may derive a context with their own fields. The block names are
    made when a rule first asks for them.
    """

    function: MIFunction = field(repr=False)
    _names: BlockNames | None = field(default=None, init=False, repr=False)

    @property
    def names(self) -> BlockNames:
        if self._names is None:
            self._names = BlockNames(self.function)
        return self._names


@dataclass(slots=True, frozen=True)
class Rewrite[C: RewriteContext]:
    """True handles the operation and stops its chain; False must not mutate it."""

    callback: Callable[[C, Operation], bool] = field(repr=False)
    # Only rewrite_calls uses family priorities; apply_rewrites follows scan
    # order.
    priority: int = 0


@dataclass(slots=True)
class Rewrites[C: RewriteContext]:
    """Ordered operation rules and exact/longest-prefix callee rules.

    A call's selected callee chain runs before the rest of its operation
    chain. A declined exact key does not fall back to less specific prefixes.
    Registration finishes before running.
    """

    _operations: dict[OperationName, tuple[Rewrite[C], ...]] = field(
        default_factory=dict, init=False, repr=False
    )
    _exact: dict[str, list[Rewrite[C]]] = field(
        default_factory=dict, init=False, repr=False
    )
    _prefix: dict[str, list[Rewrite[C]]] = field(
        default_factory=dict, init=False, repr=False
    )
    _prefixes: tuple[str, ...] = field(default=(), init=False)
    _cache: dict[str, tuple[Rewrite[C], ...]] = field(
        default_factory=dict, init=False, repr=False
    )

    def on_operation(
        self, name: OperationName, callback: Callable[[C, Operation], bool]
    ) -> None:
        self._operations[name] = (*self.rules(name), Rewrite(callback))

    def on_call(
        self,
        callee_name: str,
        callback: Callable[[C, Operation], bool],
        *,
        priority: int = 0,
    ) -> None:
        self._register(self._exact, callee_name, callback, priority)

    def on_call_prefix(
        self,
        prefix: str,
        callback: Callable[[C, Operation], bool],
        *,
        priority: int = 0,
    ) -> None:
        self._register(self._prefix, prefix, callback, priority)
        self._prefixes = tuple(sorted(self._prefix, key=len, reverse=True))

    def _register(
        self,
        table: dict[str, list[Rewrite[C]]],
        key: str,
        callback: Callable[[C, Operation], bool],
        priority: int,
    ) -> None:
        if not self._exact and not self._prefix:
            dispatch = Rewrite[C](self._dispatch_callee)
            for name in _CALLS:
                self._operations[name] = (dispatch, *self.rules(name))
        callbacks = table.setdefault(key, [])
        if callbacks and callbacks[0].priority != priority:
            raise ValueError(f"Rewrite priorities differ for {key!r}")
        callbacks.append(Rewrite(callback, priority))
        self._cache.clear()

    def rules(self, name: OperationName) -> tuple[Rewrite[C], ...]:
        """The chain of an operation name, its callee dispatch first."""
        return self._operations.get(name, ())

    def lookup(self, callee_name: str) -> tuple[Rewrite[C], ...]:
        """The chain of the exact key, or else of the longest prefix."""
        cached = self._cache.get(callee_name)
        if cached is not None:
            return cached
        callbacks = self._exact.get(callee_name)
        if callbacks is None:
            callbacks = next(
                (self._prefix[p] for p in self._prefixes if callee_name.startswith(p)),
                (),
            )
        result = tuple(callbacks)
        self._cache[callee_name] = result
        return result

    def _dispatch_callee(self, ctx: C, operation: Operation) -> bool:
        name = callee_name(operation)
        return bool(name) and _apply(ctx, operation, self.lookup(name))


def _apply[C: RewriteContext](
    ctx: C, operation: Operation, rules: tuple[Rewrite[C], ...]
) -> bool:
    return any(rule.callback(ctx, operation) for rule in rules)


def apply_rewrites[C: RewriteContext](
    function: MIFunction, rewrites: Rewrites[C], ctx: C, *, fixpoint: bool = False
) -> bool:
    """Use per-block snapshots; optionally rescan the whole function to stability.

    This retains the old lowering loop's order: each block is snapshotted as
    it is reached, rather than snapshotting the entire function up front.
    New operations in the current block wait for a later scan. The first
    successful rule wins for each operation.
    """
    assert ctx.function is function
    changed = False
    while True:
        again = False
        for block in function:
            for operation in tuple(block.operations):
                if _apply(ctx, operation, rewrites.rules(operation.name)):
                    again = True
        changed |= again
        if not fixpoint or not again:
            return changed


def rewrite_calls(function: MIFunction, rewrites: Rewrites[RewriteContext]) -> bool:
    """The call-preparation stage's one snapshot with family priority order.

    A call belongs to the family of its callee chain's priority, and to
    family 0 without one. Unlike apply_rewrites, this never visits emitted
    calls, even in blocks created by earlier callbacks. Block-only
    rebucketing preserves family ordering after splits without another
    operation walk.
    """
    families: dict[int, list[Operation]] = {}
    for block in function:
        for operation in block:
            if operation.name not in _CALLS or not rewrites.rules(operation.name):
                continue
            name = callee_name(operation)
            named = rewrites.lookup(name) if name else ()
            families.setdefault(named[0].priority if named else 0, []).append(operation)
    ctx = RewriteContext(function)
    changed = False
    for priority in sorted(families):
        calls = families[priority]
        if len(families) > 1:
            calls = _current_block_order(function, calls)
        for operation in calls:
            changed |= _apply(ctx, operation, rewrites.rules(operation.name))
    return changed


def _current_block_order(
    function: MIFunction, calls: list[Operation]
) -> list[Operation]:
    blocks: dict[Block, list[Operation]] = {}
    for call in calls:
        blocks.setdefault(call.block, []).append(call)
    return [call for block in function for call in blocks.get(block, ())]
