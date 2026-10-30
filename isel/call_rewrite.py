"""Dispatch generic MIR call rewrites registered by the target.

Exact names take precedence over the longest matching prefix. Each selected
key owns an ordered callback chain; a declining callback must not mutate the
call, and success stops the chain. The pass snapshots direct calls once,
resolves each callee once and never revisits emitted calls. Optional ascending
family priorities retain block-creation order without repeating operation walks.
All callbacks share lazy block names through RewriteContext.

Library eligibility also preserves builtin disabling, linkage, prototypes,
strict floating point, operand bundles and musttail restrictions. Recognizing
a library name alone never authorizes replacing an arbitrary call.
"""

from __future__ import annotations

from collections.abc import Callable, Iterable
from dataclasses import dataclass, field

from ir.ir import INVALID_BLOCK, Block, Operation
from isel import generic_ops as ops
from isel import matchers as g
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
    if call.name is not ops.I_Call or g.attr(call, "bundles"):
        return None
    if callee is None:
        target = g.payload(call.operands[0].value)
        if not isinstance(target, Function):
            return None
        callee = target
    if not isinstance(callee, Function) or callee.linkage in _LOCAL:
        return None
    if (
        g.attr(call, "function_type") != function_type
        or callee.value_type != function_type
    ):
        return None
    if g.attr(call, "tail_kind") is TailCallKind.MUSTTAIL:
        return None
    attributes = _names(tuple(g.attr(call, "attributes") or ()))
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
    attributes = _names(tuple(g.attr(call, "attributes") or ()))
    return not (
        _writes_no_memory(attributes) or _writes_no_memory(_callee_attributes(callee))
    )


@dataclass(slots=True)
class _RewriteState:
    function: MIFunction = field(repr=False)
    names: BlockNames | None = field(default=None, repr=False)


@dataclass(slots=True)
class RewriteContext:
    """One original call's target and the shared state of a rewrite walk."""

    function: MIFunction = field(repr=False)
    callee_name: str
    callee: Function = field(repr=False)
    _state: _RewriteState = field(repr=False)

    @property
    def names(self) -> BlockNames:
        """One lazily created block-name allocator for all callbacks."""
        if self._state.names is None:
            self._state.names = BlockNames(self.function)
        return self._state.names

    def library_function(self, call: Operation, prototype: FunctionType) -> str | None:
        """Recognize this already-resolved callee without reading it again."""
        return library_function(call, prototype, callee=self.callee)


@dataclass(slots=True, frozen=True)
class CallRewrite:
    """A callback returns True only when it replaces or rewrites the call.

    Declining callbacks must leave it unchanged. Priority orders independent
    families; all callbacks registered for one key must share its priority.
    """

    callback: Callable[[RewriteContext, Operation], bool] = field(repr=False)
    priority: int = 0


@dataclass(slots=True)
class CallRewrites:
    """Exact names override prefixes; otherwise the longest prefix wins.

    Callbacks of the selected key run in registration order until one succeeds;
    declining the whole key does not fall back to a less specific key. Defaults
    preserve the original call order. A target may give families ascending
    priorities to preserve their previous block-creation order.
    """

    _exact: dict[str, list[CallRewrite]] = field(
        default_factory=dict, init=False, repr=False
    )
    _prefix: dict[str, list[CallRewrite]] = field(
        default_factory=dict, init=False, repr=False
    )
    _prefixes: tuple[str, ...] = field(default=(), init=False)
    _cache: dict[str, tuple[CallRewrite, ...]] = field(
        default_factory=dict, init=False, repr=False
    )

    def register(
        self,
        name: str,
        callback: Callable[[RewriteContext, Operation], bool],
        *,
        priority: int = 0,
    ) -> None:
        """Append a callback for exactly `name`."""
        self._register(self._exact, name, callback, priority)

    def register_prefix(
        self,
        prefix: str,
        callback: Callable[[RewriteContext, Operation], bool],
        *,
        priority: int = 0,
    ) -> None:
        """Append a callback for names beginning with `prefix`."""
        self._register(self._prefix, prefix, callback, priority)
        self._prefixes = tuple(sorted(self._prefix, key=len, reverse=True))

    def _register(
        self,
        table: dict[str, list[CallRewrite]],
        name: str,
        callback: Callable[[RewriteContext, Operation], bool],
        priority: int,
    ) -> None:
        callbacks = table.setdefault(name, [])
        if callbacks and callbacks[0].priority != priority:
            raise ValueError(f"Call rewrite priorities differ for {name!r}")
        callbacks.append(CallRewrite(callback, priority))
        self._cache.clear()

    def lookup(self, name: str) -> tuple[CallRewrite, ...]:
        """The selected callback chain, empty for an unregistered callee."""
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


@dataclass(slots=True)
class _Call:
    operation: Operation = field(repr=False)
    callee: Function = field(repr=False)
    name: str
    callbacks: tuple[CallRewrite, ...] = field(repr=False)


def _current_block_order(function: MIFunction, calls: list[_Call]) -> list[_Call]:
    """Earlier families can split blocks and move unprocessed calls.

    Splits preserve relative operation order within a block. Bucket only the
    registered snapshot calls by their current block, without another walk of
    the function's operations. Within one family the original snapshot order
    is preserved, including across that family's own splits.
    """
    blocks: dict[Block, list[_Call]] = {}
    for call in calls:
        blocks.setdefault(call.operation.block, []).append(call)
    return [call for block in function for call in blocks.get(block, ())]


def rewrite_calls(function: MIFunction, rewrites: CallRewrites) -> bool:
    """Snapshot direct generic calls once and dispatch their selected callbacks.

    Callee payload/name lookup happens once per call; indirect and unregistered
    calls are left alone. Newly emitted calls are not revisited. Invalidated
    snapshot entries are skipped. Callbacks plan each call before mutating it.
    """
    families: dict[int, list[_Call]] = {}
    for block in function:
        for operation in block:
            if operation.name is not ops.I_Call:
                continue
            callee = g.payload(operation.operands[0].value)
            if not isinstance(callee, Function):
                continue
            name = callee.name
            callbacks = rewrites.lookup(name)
            if callbacks:
                families.setdefault(callbacks[0].priority, []).append(
                    _Call(operation, callee, name, callbacks)
                )
    state = _RewriteState(function)
    changed = False
    for priority in sorted(families):
        calls = families[priority]
        if len(families) > 1:
            calls = _current_block_order(function, calls)
        for candidate in calls:
            call = candidate.operation
            if call.block is INVALID_BLOCK or call.name is not ops.I_Call:
                continue
            context = RewriteContext(function, candidate.name, candidate.callee, state)
            for rewrite in candidate.callbacks:
                if rewrite.callback(context, call):
                    changed = True
                    break
    return changed
