"""Ordered generic MIR rewrites selected by operation or callee name.

`Rewrites` keeps a chain of rules per operation name. Rules for a callee
name, exact or by prefix, are dispatched by one rule that `on_call()` and
`on_call_prefix()` install at the head of the call operations' chains, so a
call tries its callee's chain before the other rules of its opcode. Callee
keys do not overlap: a name selects at most one of them. The first rule that
returns True wins; a declining rule must not mutate MIR. A rule that changes
its operation's opcode in place hands it on to the chain of the new name,
and rules that change opcodes in a cycle raise.

Modules export rules as `RewriteRule` constants named `R_*`, each with its
keys; a client builds its registry from the ones it wants with
`rewrites_of()`, which also makes their order explicit and refuses a rule
without a key and one given twice for a key. The chains hold the rules, not
only their callbacks, so whatever watches a run can tell them apart.

`apply_rewrites()` follows per-block operation snapshots, optionally
rescanning the whole function to a fixpoint. `rewrite_calls()` takes one
snapshot of the calls: emitted calls are not revisited, even in new blocks.
`rewrite_operation()` applies the rules to one operation, as a scan would.
An erased operation is named INVALID and has no rules, so dispatch skips
stale snapshot entries by itself.

`set_observer()` hands every visit to something that runs the chain itself:
statistics, limits and the check of the rule contract in
isel/rewrite_debug.py. Without one the runners walk the chains directly.

Callee names and library-call eligibility are in isel/calls.py.
"""

from __future__ import annotations

from collections.abc import Callable
from dataclasses import dataclass, field
from functools import partial
from typing import Any

from ir.ir import Operation, OperationName
from isel import generic_ops as ops
from isel.calls import callee_name
from isel.split_block import BlockNames
from mir.mifunction import MIFunction

# The operations whose rules include those of their callee's name. A
# builtin call that branches and an invoke have no callee rules.
_CALLS = (ops.I_Call, ops.I_BuiltinCall)
# The fixpoint scans after which apply_rewrites() gives up: twenty times
# the most that any function of the tests and a sample of llvm-test-suite
# needed (5) on 2026-10-31.
_MAX_SCANS = 100


@dataclass(slots=True)
class RewriteContext:
    """Function-local state shared by the rules of one run.

    Targets may derive a context with their own fields. The block names are
    made when a rule first asks for them.
    """

    function: MIFunction = field(repr=False)
    _names: BlockNames | None = field(default=None, init=False, repr=False)

    def invalidate_cfg(self) -> None:
        """Discard CFG analyses after a rule changes control flow."""

    @property
    def names(self) -> BlockNames:
        if self._names is None:
            self._names = BlockNames(self.function)
        return self._names


# True handles the operation and stops its chain; False must not mutate it.
type Rule[C: RewriteContext] = Callable[[C, Operation], bool]


@dataclass(slots=True, frozen=True)
class RewriteRule[C: RewriteContext]:
    """A rule with the keys it applies under: operation names, exact callee
    names and callee-name prefixes. Modules export their rules as `R_*`
    constants, and a client picks the ones its situation wants and passes
    them to `rewrites_of()` in the order rules sharing a key are tried.
    `name` is for a rule that no constant and no function name tells apart
    (isel/rewrite_debug.py, `rule_name()`)."""

    callback: Rule[C] = field(repr=False)
    operations: tuple[OperationName, ...] = ()
    callees: tuple[str, ...] = ()
    callee_prefixes: tuple[str, ...] = ()
    name: str = ""


# The name of the rule that runs a call's callee chain.
CALLEE_DISPATCH = "callee dispatch"

# What takes the place of walking a chain: the context, the operation and
# its chain, returning whether a rule handled it.
type Observer = Callable[[Any, Operation, tuple[RewriteRule[Any], ...]], bool]

_observer: Observer | None = None


def set_observer(observer: Observer | None) -> Observer | None:
    """Hand every visit of the runners to `observer`, or with None walk the
    chains directly again; return what was installed before."""
    global _observer
    previous = _observer
    _observer = observer
    return previous


def _callback_name(callback: object) -> str:
    while isinstance(callback, partial):
        callback = callback.func
    return getattr(callback, "__name__", repr(callback))


def rewrites_of[C: RewriteContext](*rules: RewriteRule[C]) -> Rewrites[C]:
    """A registry of `rules`, tried in this order where they share a key.

    A rule without a key would never run, and a callback given twice for a
    key would only be tried twice: both raise."""
    rewrites = Rewrites[C]()
    for rule in rules:
        if not (rule.operations or rule.callees or rule.callee_prefixes):
            raise ValueError(f"Rewrite rule {_callback_name(rule.callback)} has no key")
        rewrites.add(rule, unique=True)
    return rewrites


@dataclass(slots=True)
class Rewrites[C: RewriteContext]:
    """Ordered operation rules and non-overlapping callee rules.

    A call's callee chain runs before the rest of its operation chain.
    `add()` puts a rule under each of its keys. Each `on_*` method takes a
    callback and one key or a tuple of keys, and adds a rule of them;
    repeating a key appends to its chain. Registration finishes before
    running.
    """

    _operations: dict[OperationName, tuple[RewriteRule[C], ...]] = field(
        default_factory=dict, init=False, repr=False
    )
    _exact: dict[str, tuple[RewriteRule[C], ...]] = field(
        default_factory=dict, init=False, repr=False
    )
    _prefix: dict[str, tuple[RewriteRule[C], ...]] = field(
        default_factory=dict, init=False, repr=False
    )
    _cache: dict[str, tuple[RewriteRule[C], ...]] = field(
        default_factory=dict, init=False, repr=False
    )

    def add(self, rule: RewriteRule[C], *, unique: bool = False) -> None:
        """Append `rule` to the chain of each of its keys; with `unique`,
        refuse a callback that a chain already holds."""
        for name in rule.operations:
            chain = self.rules(name)
            if unique:
                _check_unique(chain, rule, name.name)
            self._operations[name] = (*chain, rule)
        for key in rule.callees:
            self._register(self._exact, key, rule, unique)
        for key in rule.callee_prefixes:
            self._register(self._prefix, key, rule, unique)

    def on_operation(
        self,
        names: OperationName | tuple[OperationName, ...],
        callback: Rule[C],
    ) -> None:
        self.add(
            RewriteRule(
                callback, operations=names if isinstance(names, tuple) else (names,)
            )
        )

    def on_call(self, callee_names: str | tuple[str, ...], callback: Rule[C]) -> None:
        self.add(
            RewriteRule(
                callback,
                callees=(callee_names,)
                if isinstance(callee_names, str)
                else callee_names,
            )
        )

    def on_call_prefix(
        self, prefixes: str | tuple[str, ...], callback: Rule[C]
    ) -> None:
        self.add(
            RewriteRule(
                callback,
                callee_prefixes=(prefixes,) if isinstance(prefixes, str) else prefixes,
            )
        )

    def _register(
        self,
        table: dict[str, tuple[RewriteRule[C], ...]],
        key: str,
        rule: RewriteRule[C],
        unique: bool,
    ) -> None:
        chain = table.get(key)
        if chain is None:
            self._check_overlap(key, prefix=table is self._prefix)
            chain = ()
        elif unique:
            _check_unique(chain, rule, repr(key))
        if not self._exact and not self._prefix:
            dispatch = RewriteRule(self._dispatch_callee, name=CALLEE_DISPATCH)
            for name in _CALLS:
                self._operations[name] = (dispatch, *self.rules(name))
        table[key] = (*chain, rule)
        self._cache.clear()

    def _check_overlap(self, key: str, *, prefix: bool) -> None:
        """Refuse a key that would share a callee name with an existing one."""
        if prefix:
            clash = next((e for e in self._exact if e.startswith(key)), None)
            if clash is None:
                clash = next(
                    (p for p in self._prefix if p.startswith(key) or key.startswith(p)),
                    None,
                )
        else:
            clash = next((p for p in self._prefix if key.startswith(p)), None)
        if clash is not None:
            raise ValueError(f"Callee key {key!r} overlaps {clash!r}")

    def rules(self, name: OperationName) -> tuple[RewriteRule[C], ...]:
        """The chain of an operation name, its callee dispatch first."""
        return self._operations.get(name, ())

    def lookup(self, callee_name: str) -> tuple[RewriteRule[C], ...]:
        """The chain of the one key that selects `callee_name`, if any."""
        cached = self._cache.get(callee_name)
        if cached is not None:
            return cached
        result = self._exact.get(callee_name)
        if result is None:
            result = next(
                (
                    rules
                    for p, rules in self._prefix.items()
                    if callee_name.startswith(p)
                ),
                (),
            )
        self._cache[callee_name] = result
        return result

    def _dispatch_callee(self, ctx: C, operation: Operation) -> bool:
        name = callee_name(operation)
        return bool(name) and _apply(ctx, operation, self.lookup(name))


def _check_unique[C: RewriteContext](
    chain: tuple[RewriteRule[C], ...], rule: RewriteRule[C], key: str
) -> None:
    if any(other.callback == rule.callback for other in chain):
        raise ValueError(
            f"Rewrite rule {_callback_name(rule.callback)} is given twice for {key}"
        )


def _apply[C: RewriteContext](
    ctx: C, operation: Operation, rules: tuple[RewriteRule[C], ...]
) -> bool:
    if _observer is not None:
        return _observer(ctx, operation, rules)
    # A loop: the generator any() takes costs more than most chains.
    for rule in rules:  # noqa: SIM110
        if rule.callback(ctx, operation):
            return True
    return False


def _apply_renamed[C: RewriteContext](
    rewrites: Rewrites[C], ctx: C, operation: Operation, name: OperationName
) -> None:
    """Follow `operation`, which a rule of `name` renamed in place, through
    the chains of its new names until one leaves the name as it is."""
    seen: set[OperationName] | None = None
    while (current := operation.name) is not name:
        # An erased operation is named INVALID, which has no rules.
        rules = rewrites.rules(current)
        if not rules:
            return
        if seen is None:
            seen = {name}
        if current in seen:
            raise RuntimeError(f"Rewrites change opcodes in a cycle: {current.name}")
        seen.add(current)
        name = current
        if not _apply(ctx, operation, rules):
            return


def rewrite_operation[C: RewriteContext](
    rewrites: Rewrites[C], ctx: C, operation: Operation
) -> bool:
    """Apply the chain of `operation`'s name, and of the names its rules
    give it; return whether one handled it."""
    name = operation.name
    rules = rewrites.rules(name)
    if not rules or not _apply(ctx, operation, rules):
        return False
    if operation.name is not name:
        _apply_renamed(rewrites, ctx, operation, name)
    return True


def apply_rewrites[C: RewriteContext](
    rewrites: Rewrites[C], ctx: C, *, fixpoint: bool = False
) -> bool:
    """Use per-block snapshots; optionally rescan the whole function to stability.

    This retains the old lowering loop's order: each block is snapshotted as
    it is reached, rather than snapshotting the entire function up front.
    New operations in the current block wait for a later scan, and so do
    blocks a rule adds. The first successful rule wins for each operation.
    A fixpoint that has not settled after `_MAX_SCANS` scans raises, naming
    the operations whose rules still changed something: rules that undo
    each other would otherwise run forever.
    """
    changed = False
    for _ in range(_MAX_SCANS if fixpoint else 1):
        rewritten: list[OperationName] = []
        for block in tuple(ctx.function.blocks):
            for operation in tuple(block.operations):
                name = operation.name
                rules = rewrites.rules(name)
                if rules and _apply(ctx, operation, rules):
                    rewritten.append(name)
                    if operation.name is not name:
                        _apply_renamed(rewrites, ctx, operation, name)
        if not rewritten:
            return changed
        changed = True
        if not fixpoint:
            return changed
    names = ", ".join(sorted({name.name for name in rewritten}))
    raise RuntimeError(f"Rewrites did not settle in {_MAX_SCANS} scans: {names}")


def rewrite_calls[C: RewriteContext](rewrites: Rewrites[C], ctx: C) -> bool:
    """The call-preparation stage's one snapshot of the calls.

    Unlike apply_rewrites, this never visits emitted calls, even in blocks
    created by earlier callbacks. Families that must see each other's
    results run one registry after the other with the same context, which
    keeps sharing its block names.
    """
    others = [name for name in rewrites._operations if name not in _CALLS]
    if others:
        names = ", ".join(sorted(name.name for name in others))
        raise ValueError(f"rewrite_calls() runs only call rules, not {names}")
    calls = [
        operation
        for block in ctx.function
        for operation in block
        if operation.name in _CALLS
    ]
    changed = False
    for operation in calls:
        changed |= rewrite_operation(rewrites, ctx, operation)
    return changed
