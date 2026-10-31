"""Ordered generic MIR rewrites selected by operation or direct callee name.

Rewrites.run follows per-block operation snapshots, optionally rescanning the
whole function to a fixpoint. First match wins; a call's exact/longest-prefix
chain precedes its operation chain. Declining callbacks must not mutate MIR.
Contexts share lazy block names and cache the current direct callee.

rewrite_calls takes one whole-call snapshot per invocation and applies family
priorities: emitted calls are not revisited, even in new blocks.
Library-call eligibility is in isel/calls.py.
"""

from __future__ import annotations

from collections.abc import Callable
from dataclasses import dataclass, field

from ir.ir import INVALID_BLOCK, Block, Operation, OperationName, Value
from isel import generic_ops as ops
from isel import matchers as g
from isel.calls import library_function
from isel.generic_ops import BuiltinCallProperties
from isel.split_block import BlockNames
from llvm_ir.function import Function
from llvm_ir.types import FunctionType
from mir.mifunction import MIFunction


@dataclass(slots=True)
class RewriteContext:
    """Function-local state shared by operation and callee rules.

    Targets may derive a context with their own fields. Callee lookup is lazy
    and cached for the current operand; successful rewrites invalidate it.
    """

    function: MIFunction = field(repr=False)
    _names: BlockNames | None = field(default=None, init=False, repr=False)
    _call: Operation | None = field(default=None, init=False, repr=False)
    _target: Value | None = field(default=None, init=False, repr=False)
    _callee: Function | None = field(default=None, init=False, repr=False)
    _callee_name: str = field(default="", init=False, repr=False)

    @property
    def names(self) -> BlockNames:
        if self._names is None:
            self._names = BlockNames(self.function)
        return self._names

    def callee(self, operation: Operation) -> Function | None:
        """Resolve a direct generic call's function, or None for other values."""
        if operation.block is INVALID_BLOCK or operation.name is not ops.I_Call:
            return None
        target = operation.operands[0].value
        if self._call is not operation or self._target is not target:
            payload = g.payload(target)
            callee = payload if isinstance(payload, Function) else None
            self._bind_callee(
                operation, callee, callee.name if callee is not None else ""
            )
        return self._callee

    def callee_name(self, operation: Operation) -> str:
        """The stored builtin or resolved ordinary direct name; empty otherwise."""
        if operation.name in (ops.I_BuiltinCall, ops.I_BuiltinCallBr):
            return operation.props(BuiltinCallProperties).callee_name
        return self._callee_name if self.callee(operation) is not None else ""

    def library_function(self, call: Operation, prototype: FunctionType) -> str | None:
        callee = self.callee(call)
        if callee is None:
            return None
        return library_function(call, prototype, callee=callee)

    def invalidate_callee(self) -> None:
        self._call = None

    def _bind_callee(self, call: Operation, callee: Function | None, name: str) -> None:
        self._call, self._target = (
            call,
            call.operands[0].value if call.name is ops.I_Call else None,
        )
        self._callee, self._callee_name = callee, name


@dataclass(slots=True, frozen=True)
class Rewrite[C: RewriteContext]:
    """True handles the operation and stops its chain; False must not mutate it."""

    callback: Callable[[C, Operation], bool] = field(repr=False)
    # Only rewrite_calls uses family priorities. run always follows scan order.
    priority: int = 0


@dataclass(slots=True)
class Rewrites[C: RewriteContext]:
    """Ordered operation rules and exact/longest-prefix callee rules.

    A call's selected name chain runs before its operation-name chain. A
    declined exact key does not fall back to less specific prefixes. Registration
    finishes before running. No unkeyed fallback is needed by the current ports.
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
        self._operations[name] = (*self._operations.get(name, ()), Rewrite(callback))

    def on_call(
        self, name: str, callback: Callable[[C, Operation], bool], *, priority: int = 0
    ) -> None:
        self._register(self._exact, name, callback, priority)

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
        name: str,
        callback: Callable[[C, Operation], bool],
        priority: int,
    ) -> None:
        callbacks = table.setdefault(name, [])
        if callbacks and callbacks[0].priority != priority:
            raise ValueError(f"Rewrite priorities differ for {name!r}")
        callbacks.append(Rewrite(callback, priority))
        self._cache.clear()

    def lookup(self, name: str) -> tuple[Rewrite[C], ...]:
        cached = self._cache.get(name)
        if cached is not None:
            return cached
        callbacks = self._exact.get(name)
        if callbacks is None:
            callbacks = next(
                (self._prefix[p] for p in self._prefixes if name.startswith(p)), ()
            )
        result = tuple(callbacks)
        self._cache[name] = result
        return result

    def _apply(
        self, ctx: C, operation: Operation, callbacks: tuple[Rewrite[C], ...]
    ) -> bool:
        for rewrite in callbacks:
            if rewrite.callback(ctx, operation):
                ctx.invalidate_callee()
                return True
        return False

    def run(self, function: MIFunction, ctx: C, *, fixpoint: bool = False) -> bool:
        """Use per-block snapshots; optionally rescan the whole function to stability.

        This retains the old lowering loop's order: each block is snapshotted as
        it is reached, rather than snapshotting the entire function up front.
        New operations in the current block wait for a later scan. Stale entries
        are skipped. The first successful callback wins for each operation.
        """
        assert ctx.function is function
        changed = False
        while True:
            again = False
            for block in function:
                for operation in tuple(block.operations):
                    if operation.block is INVALID_BLOCK:
                        continue
                    if (
                        operation.name in (ops.I_Call, ops.I_BuiltinCall)
                        and (self._exact or self._prefix)
                        and ctx.callee_name(operation)
                        and self._apply(
                            ctx, operation, self.lookup(ctx.callee_name(operation))
                        )
                    ):
                        again = True
                        continue
                    if self._apply(
                        ctx, operation, self._operations.get(operation.name, ())
                    ):
                        again = True
            changed |= again
            if not fixpoint or not again:
                return changed


def rewrite_calls(function: MIFunction, rewrites: Rewrites[RewriteContext]) -> bool:
    """The call-preparation stage's one snapshot with family priority order.

    Unlike run's lowering scans, this never visits emitted calls, even in
    blocks created by earlier callbacks. Block-only rebucketing preserves
    family ordering after splits without another operation walk.
    """
    ctx = RewriteContext(function)
    families: dict[int, list[_Call[RewriteContext]]] = {}
    for block in function:
        for operation in block:
            if operation.name not in (ops.I_Call, ops.I_BuiltinCall):
                continue
            payload = (
                g.payload(operation.operands[0].value)
                if operation.name is ops.I_Call
                else None
            )
            callee = payload if isinstance(payload, Function) else None
            name = (
                operation.props(BuiltinCallProperties).callee_name
                if operation.name is ops.I_BuiltinCall
                else callee.name
                if callee is not None
                else ""
            )
            named = rewrites.lookup(name) if name else ()
            callbacks = (*named, *rewrites._operations.get(operation.name, ()))
            if callbacks:
                families.setdefault(callbacks[0].priority, []).append(
                    _Call(operation, callee, name, callbacks)
                )
    changed = False
    for priority in sorted(families):
        calls = families[priority]
        if len(families) > 1:
            calls = _current_block_order(function, calls)
        for candidate in calls:
            operation = candidate.operation
            if operation.block is INVALID_BLOCK or operation.name not in (
                ops.I_Call,
                ops.I_BuiltinCall,
            ):
                continue
            ctx._bind_callee(operation, candidate.callee, candidate.name)
            changed |= rewrites._apply(ctx, operation, candidate.callbacks)
    return changed


@dataclass(slots=True)
class _Call[C: RewriteContext]:
    operation: Operation = field(repr=False)
    callee: Function | None = field(repr=False)
    name: str
    callbacks: tuple[Rewrite[C], ...] = field(repr=False)


def _current_block_order[C: RewriteContext](
    function: MIFunction, calls: list[_Call[C]]
) -> list[_Call[C]]:
    blocks: dict[Block, list[_Call[C]]] = {}
    for call in calls:
        blocks.setdefault(call.operation.block, []).append(call)
    return [call for block in function for call in blocks.get(block, ())]
