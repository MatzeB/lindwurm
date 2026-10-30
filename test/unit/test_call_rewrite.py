"""Registered generic-call rewrites share matching, order and block names."""

from __future__ import annotations

from dataclasses import dataclass, field
from io import StringIO

import pytest

from ir.ir import Operation
from isel import call_rewrite
from isel import generic_ops as ops
from isel import matchers as g
from isel.call_rewrite import CallRewrites, RewriteContext, rewrite_calls
from isel.rewrite import emit_before, replace_call, replace_pure
from isel.split_block import BlockNames
from llvm_ir.types import FunctionType, IntegerType
from llvm_parse.parser import parse
from mir.mifunction import MIFunction
from mir.verify import MIVerifyContext, check_function
from test.mir.fixtures import transfer_to_mir

I64 = IntegerType(64)

SOURCE = """
target triple = "x86_64-unknown-linux-gnu"
declare i64 @foo(i64)
declare i64 @foo.vector(i64)
declare i64 @bar(i64)
define i64 @test(i64 %x, ptr %indirect) {
entry:
  %a = call i64 @foo(i64 %x)
  %b = call i64 @foo.vector(i64 %a)
  %c = call i64 @bar(i64 %b)
  %d = call i64 %indirect(i64 %c)
  ret i64 %d
}
"""


def _function() -> MIFunction:
    module = parse(StringIO(SOURCE))
    assert module is not None
    return transfer_to_mir(next(f for f in module.functions if f))


def _verify(function: MIFunction) -> None:
    context = MIVerifyContext()
    check_function(context, function)
    assert not context.errors


@dataclass(slots=True)
class Probe:
    label: str
    seen: list[tuple[str, str]]
    replace: bool = False
    names: list[BlockNames] = field(default_factory=list, repr=False)

    def callback(self, context: RewriteContext, call: Operation) -> bool:
        self.seen.append((self.label, context.callee_name))
        assert call.block.parent is context.function
        assert (
            context.library_function(call, FunctionType(I64, (I64,), False))
            == context.callee_name
        )
        if self.replace:
            replace_pure(call, g.call_arguments(call)[0])
        return self.replace

    def naming_callback(self, context: RewriteContext, call: Operation) -> bool:
        self.names.append(context.names)
        return self.callback(context, call)


def test_exact_then_longest_prefix_and_callback_chain() -> None:
    function = _function()
    seen: list[tuple[str, str]] = []
    general = Probe("general", seen, True)
    short = Probe("short", seen, True)
    decline = Probe("decline", seen)
    specific = Probe("specific", seen, True)
    unused = Probe("unused", seen, True)
    exact = Probe("exact", seen, True)
    rewrites = CallRewrites()
    rewrites.register_prefix("", general.callback)
    rewrites.register_prefix("foo", short.callback)
    rewrites.register_prefix("foo.", decline.callback)
    rewrites.register_prefix("foo.", specific.callback)
    rewrites.register_prefix("foo.", unused.callback)
    rewrites.register("foo", exact.callback)
    assert rewrite_calls(function, rewrites)
    assert seen == [
        ("exact", "foo"),
        ("decline", "foo.vector"),
        ("specific", "foo.vector"),
        ("general", "bar"),
    ]
    assert sum(op.name is ops.I_Call for block in function for op in block) == 1
    _verify(function)


def test_declined_exact_key_does_not_try_less_specific_prefix() -> None:
    seen: list[tuple[str, str]] = []
    rewrites = CallRewrites()
    rewrites.register("foo", Probe("exact", seen).callback)
    rewrites.register_prefix("foo", Probe("prefix", seen).callback)
    assert not rewrite_calls(_function(), rewrites)
    assert seen == [("exact", "foo"), ("prefix", "foo.vector")]


def test_no_match_or_indirect_call_does_not_create_block_names(
    monkeypatch: pytest.MonkeyPatch,
) -> None:
    def forbidden(_function: MIFunction) -> BlockNames:
        raise AssertionError("Block names must be lazy")

    monkeypatch.setattr(call_rewrite, "BlockNames", forbidden)
    function = _function()
    assert not rewrite_calls(function, CallRewrites())
    rewrites = CallRewrites()
    rewrites.register("bar", Probe("decline", []).callback)
    assert not rewrite_calls(function, rewrites)
    _verify(function)


def test_lazy_block_names_are_shared_across_calls() -> None:
    probe = Probe("names", [])
    rewrites = CallRewrites()
    rewrites.register_prefix("", probe.naming_callback)
    assert not rewrite_calls(_function(), rewrites)
    assert len(probe.names) == 3
    assert all(names is probe.names[0] for names in probe.names)


def test_family_priority_preserves_order_inside_each_family() -> None:
    seen: list[tuple[str, str]] = []
    rewrites = CallRewrites()
    rewrites.register_prefix("foo", Probe("foo", seen).callback, priority=2)
    rewrites.register("bar", Probe("bar", seen).callback, priority=1)
    assert not rewrite_calls(_function(), rewrites)
    assert seen == [("bar", "bar"), ("foo", "foo"), ("foo", "foo.vector")]


def test_registration_invalidates_cached_lookup_and_keeps_key_priority() -> None:
    probe = Probe("lookup", [])
    rewrites = CallRewrites()
    assert rewrites.lookup("foo") == ()
    rewrites.register_prefix("f", probe.callback)
    assert len(rewrites.lookup("foo")) == 1
    rewrites.register("foo", probe.callback, priority=3)
    assert rewrites.lookup("foo")[0].priority == 3
    rewrites.register("foo", probe.callback, priority=3)
    assert len(rewrites.lookup("foo")) == 2
    with pytest.raises(ValueError, match="priorities differ"):
        rewrites.register("foo", probe.callback, priority=4)


@dataclass(slots=True)
class DeleteLater:
    later: Operation = field(repr=False)
    visited: list[str] = field(default_factory=list)

    def callback(self, context: RewriteContext, call: Operation) -> bool:
        self.visited.append(context.callee_name)
        replace_pure(self.later, g.call_arguments(self.later)[0])
        replace_pure(call, g.call_arguments(call)[0])
        return True


def test_invalidated_snapshot_call_is_skipped() -> None:
    function = _function()
    calls = [op for block in function for op in block if op.name is ops.I_Call]
    callback = DeleteLater(calls[2])
    rewrites = CallRewrites()
    rewrites.register("foo", callback.callback)
    rewrites.register("bar", callback.callback)
    assert rewrite_calls(function, rewrites)
    assert callback.visited == ["foo"]
    _verify(function)


@dataclass(slots=True)
class Recreate:
    visited: list[str] = field(default_factory=list)

    def callback(self, context: RewriteContext, call: Operation) -> bool:
        self.visited.append(context.callee_name)
        replacement = emit_before(
            call,
            ops.I_Call,
            I64,
            (context.callee, *g.call_arguments(call)),
            function_type=g.attr(call, "function_type"),
            num_arguments=1,
        )
        replace_call(call, replacement)
        return True


def test_new_calls_are_not_revisited() -> None:
    callback = Recreate()
    rewrites = CallRewrites()
    rewrites.register_prefix("foo", callback.callback)
    function = _function()
    assert rewrite_calls(function, rewrites)
    assert callback.visited == ["foo", "foo.vector"]
    assert sum(op.name is ops.I_Call for block in function for op in block) == 4
    _verify(function)
