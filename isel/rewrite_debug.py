"""Watch the rewrite runners: statistics per rule, limits on how often a
rule applies, and a check of the rule contract.

Nothing here runs unless `rewrite_debugging()` installs a `RewriteDebug` as
the observer of isel/rewrite.py; the runners then hand every visit of an
operation to `RewriteDebug.apply()` instead of walking the chain themselves.

- Statistics count the calls and the applications of each rule
  (`print_rewrite_statistics()`).
- A limit lets a rule apply that many times and then skips it, zero
  switching it off: which rule a difference comes from, and then which of
  its applications. A rule that lowers what selection cannot take is
  limited at the price of a failing compilation.
- The check compares the function before and after every rule call: a rule
  that declines must leave it as it was, and one that accepts must have
  changed it. It costs a walk of the function per call, so it is for tests
  and for looking at one function.

A rule goes by its explicit name, else by the `R_*` constant of the module
its callback is defined in, else by the callback's name.
"""

from __future__ import annotations

import sys
from collections import Counter
from collections.abc import Iterator
from contextlib import contextmanager
from dataclasses import dataclass, field, fields, is_dataclass
from functools import partial
from typing import Any, TextIO

from ir.ir import Operation
from isel.rewrite import CALLEE_DISPATCH, RewriteContext, RewriteRule, set_observer
from mir.mifunction import MIFunction


class RewriteContractError(RuntimeError):
    """A rule declined after changing the function, or accepted without."""


def _callback_function(callback: object) -> object:
    while isinstance(callback, partial):
        callback = callback.func
    return getattr(callback, "__func__", callback)


def rule_name(rule: RewriteRule[Any]) -> str:
    """The name statistics, limits and messages know `rule` by."""
    if rule.name:
        return rule.name
    function = _callback_function(rule.callback)
    module = sys.modules.get(getattr(function, "__module__", ""))
    if module is not None:
        for key, value in vars(module).items():
            if value is rule and key.startswith("R_"):
                return key
    return getattr(function, "__name__", repr(function)).lstrip("_")


def _properties_key(properties: object) -> object:
    """The fields of a properties record, lists copied: comparing a record
    with itself would miss a change made in place."""
    if isinstance(properties, type) or not is_dataclass(properties):
        return properties
    values: list[object] = []
    for item in fields(properties):
        value = getattr(properties, item.name)
        values.append(tuple(value) if isinstance(value, list) else value)
    return type(properties), tuple(values)


def function_fingerprint(function: MIFunction) -> list[tuple[object, ...]]:
    """What the contract check compares: blocks with their arguments and
    edges, operations with name, operands, results, result types and
    properties. Two fingerprints of one function are equal while no rule
    changed any of that."""
    entries: list[tuple[object, ...]] = []
    for block in function.blocks:
        entries.append(
            (
                block,
                tuple(block.arguments),
                tuple(
                    (edge.dest, tuple(operand.value for operand in edge.operands))
                    for edge in block.outs
                ),
            )
        )
        for operation in block.operations:
            entries.append(
                (
                    operation,
                    operation.name,
                    tuple(operand.value for operand in operation.operands),
                    tuple(operation.results),
                    tuple(result.type for result in operation.results),
                    _properties_key(operation.properties),
                )
            )
    return entries


_OPERATION_PARTS = ("operation", "name", "operands", "results", "types", "properties")


def _difference(
    before: list[tuple[object, ...]], after: list[tuple[object, ...]]
) -> str:
    """Where two fingerprints first differ, for the error message."""
    if len(before) != len(after):
        return f"{len(after) - len(before):+d} blocks and operations"
    for old, new in zip(before, after, strict=True):
        if old == new:
            continue
        if len(old) != len(_OPERATION_PARTS) or len(new) != len(old):
            return "a block's arguments or edges"
        name = old[1]
        parts = [
            part
            for part, a, b in zip(_OPERATION_PARTS, old, new, strict=True)
            if a != b
        ]
        return f"{getattr(name, 'name', '?')}: {', '.join(parts)}"
    return "nothing"


@dataclass(slots=True)
class RewriteDebug:
    """What one watched run counts, limits and checks."""

    # Whether every rule call is checked against the rule contract.
    check: bool = False
    # Applications after which a rule, by name, is skipped.
    limits: dict[str, int] = field(default_factory=dict)
    calls: Counter[str] = field(default_factory=Counter, init=False)
    applications: Counter[str] = field(default_factory=Counter, init=False)
    # The last application of each limited rule: what it rewrote, where.
    last_limited: dict[str, str] = field(default_factory=dict, init=False)
    # The limited rules that some chain held.
    met: set[str] = field(default_factory=set, init=False)
    _names: dict[RewriteRule[Any], str] = field(
        default_factory=dict, init=False, repr=False
    )

    def name(self, rule: RewriteRule[Any]) -> str:
        name = self._names.get(rule)
        if name is None:
            name = self._names[rule] = rule_name(rule)
        return name

    def apply(
        self,
        ctx: RewriteContext,
        operation: Operation,
        rules: tuple[RewriteRule[Any], ...],
    ) -> bool:
        """The chain as the runner applies it, watched."""
        function = ctx.function
        before = function_fingerprint(function) if self.check else None
        for rule in rules:
            if rule.name == CALLEE_DISPATCH:
                # The callee's chain comes back here, rule by rule.
                if rule.callback(ctx, operation):
                    return True
                continue
            name = self.name(rule)
            limit = self.limits.get(name)
            if limit is not None:
                self.met.add(name)
                if self.applications[name] >= limit:
                    continue
            self.calls[name] += 1
            opcode = operation.name.name
            handled = rule.callback(ctx, operation)
            if before is not None:
                after = function_fingerprint(function)
                if not handled and after != before:
                    raise RewriteContractError(
                        f"{name} declined {opcode} in {function.name} but "
                        f"changed {_difference(before, after)}"
                    )
                if handled and after == before:
                    raise RewriteContractError(
                        f"{name} accepted {opcode} in {function.name} "
                        "without changing anything the check compares"
                    )
            if handled:
                self.applications[name] += 1
                if limit is not None:
                    self.last_limited[name] = f"{opcode} in {function.name}"
                return True
        return False


@contextmanager
def rewrite_debugging(debug: RewriteDebug | None) -> Iterator[None]:
    """Watch the rewrite runners with `debug` inside the block; None
    watches nothing."""
    if debug is None:
        yield
        return
    previous = set_observer(debug.apply)
    try:
        yield
    finally:
        set_observer(previous)


def print_rewrite_statistics(debug: RewriteDebug, out: TextIO) -> None:
    """Applications and calls per rule, the most applied first, and the
    last application of each limited rule."""
    total = sum(debug.applications.values())
    out.write(f"rewrite rules: {total} applications\n")
    rows = sorted(
        (-debug.applications[name], name, calls) for name, calls in debug.calls.items()
    )
    out.writelines(
        f"  {-applications:8d} of {calls:8d}  {name}\n"
        for applications, name, calls in rows
    )


def print_rewrite_limits(debug: RewriteDebug, out: TextIO) -> None:
    """What each limit did: the rule's last application, or that no chain
    held a rule of that name."""
    for name, limit in debug.limits.items():
        if name not in debug.met:
            out.write(f"rewrite limit: no rule named {name} was tried\n")
        elif name in debug.last_limited:
            out.write(
                f"rewrite limit: {name} applied {debug.applications[name]} "
                f"of at most {limit} times, last to {debug.last_limited[name]}\n"
            )
        else:
            out.write(f"rewrite limit: {name} never applied\n")
