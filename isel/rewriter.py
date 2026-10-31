"""Ordered generic MIR rewrites selected by operation or direct callee name.

Rewrites.run follows per-block operation snapshots, optionally rescanning the
whole function to a fixpoint. First match wins; a call's exact/longest-prefix
chain precedes its operation chain. Declining callbacks must not mutate MIR.
Contexts share lazy block names and cache the current direct callee.

rewrite_calls retains call preparation's original whole-call snapshot and
family priorities: emitted calls are not revisited, even in new blocks.
Library eligibility helpers retain prototype, linkage and builtin restrictions.
"""

from __future__ import annotations

from collections.abc import Callable, Iterable
from dataclasses import dataclass, field

from ir.ir import INVALID_BLOCK, Block, Operation, OperationName, Value
from isel import generic_ops as ops
from isel import matchers as g
from isel.generic_ops import BuiltinCallProperties
from isel.split_block import BlockNames
from llvm_ir.attributes import Attribute
from llvm_ir.function import Function
from llvm_ir.instructions import TailCallKind
from llvm_ir.linkage import Linkage
from llvm_ir.types import FunctionType
from mir.mifunction import MIFunction, operation_function

_LOCAL = (Linkage.PRIVATE, Linkage.INTERNAL)


def _names(attributes: tuple[Attribute, ...]) -> dict[str, object]:
    return {a.name: a.argument for a in attributes if not a.is_string}


def _callee_attributes(callee: Function) -> dict[str, object]:
    return _names(
        (
            *callee.attributes,
            *(a for group in callee.attribute_groups for a in group.attributes),
        )
    )


def _writes_no_memory(attributes: dict[str, object]) -> bool:
    return (
        "readnone" in attributes
        or "readonly" in attributes
        or attributes.get("memory") in ("none", "read")
    )


def builtin_disabled(attributes: Iterable[Attribute], name: str) -> bool:
    """Whether a function with `attributes` calls the C library's function
    `name` as an ordinary function: `"no-builtins"` (clang's -fno-builtin)
    says so for all of them, `"no-builtin-NAME"` (-fno-builtin-NAME) for
    one, as LLVM's TargetLibraryInfo reads them."""
    disabled = f"no-builtin-{name}"
    return any(a.name in ("no-builtins", disabled) for a in attributes)


def library_function(
    call: Operation, function_type: FunctionType, *, callee: Function | None = None
) -> str | None:
    """The name of the C library function a call calls, if it calls one
    of `function_type` as LLVM's TargetLibraryInfo would recognize it: the
    callee has external linkage and that prototype, the call is not
    `nobuiltin`, `strictfp` or `musttail` and has no operand bundles, and
    the calling function does not turn the builtin off."""
    if call.name is not ops.I_Call or g.call_properties(call).bundles:
        return None
    if callee is None:
        target = g.payload(call.operands[0].value)
        if not isinstance(target, Function):
            return None
        callee = target
    if not isinstance(callee, Function) or callee.linkage in _LOCAL:
        return None
    if (
        g.call_properties(call).function_type != function_type
        or callee.value_type != function_type
    ):
        return None
    if g.call_properties(call).tail_kind is TailCallKind.MUSTTAIL:
        return None
    attributes = _names(tuple(g.call_properties(call).attributes or ()))
    if "strictfp" in attributes:
        return None
    if "nobuiltin" in attributes or (
        "nobuiltin" in _callee_attributes(callee) and "builtin" not in attributes
    ):
        return None
    caller = operation_function(call)
    if caller is not None and builtin_disabled(caller.attributes, callee.name):
        return None
    return callee.name


def call_writes_memory(call: Operation, *, callee: Function | None = None) -> bool:
    if callee is None:
        target = g.payload(call.operands[0].value)
        assert isinstance(target, Function)
        callee = target
    assert isinstance(callee, Function)
    attributes = _names(tuple(g.call_properties(call).attributes or ()))
    return not (
        _writes_no_memory(attributes) or _writes_no_memory(_callee_attributes(callee))
    )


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
    the original family ordering after splits without another operation walk.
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
