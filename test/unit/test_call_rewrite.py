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
from isel.lower_memops import register_memory_intrinsics
from isel.masked_memory import register_masked_memory
from isel.memcmp import register_memcmp
from isel.partial_libcalls import register_partial_libcalls
from isel.rewrite import emit_before, replace_call, replace_pure
from isel.split_block import BlockNames
from llvm_ir.types import FunctionType, IntegerType
from llvm_parse.parser import parse
from mir.mifunction import MIFunction
from mir.print import print_file
from mir.verify import MIVerifyContext, check_function
from test.mir.fixtures import transfer_to_mir
from x86.isel.call_rewrites import x86_call_rewrites
from x86.isel.lower_generic import x86_fast_sqrt
from x86.isel.memops import (
    masked_memory_legality,
    memcmp_policy,
    memory_lowering_policy,
)
from x86.policy import x86_policy
from x86.print import print_context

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


def _function(source: str = SOURCE) -> MIFunction:
    module = parse(StringIO(source))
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


def _unexpected_names(_function: MIFunction) -> BlockNames:
    raise AssertionError("Block names must be lazy")


def test_no_match_or_indirect_call_does_not_create_block_names(
    monkeypatch: pytest.MonkeyPatch,
) -> None:
    monkeypatch.setattr(call_rewrite, "BlockNames", _unexpected_names)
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


MIXED = """
target triple = "x86_64-unknown-linux-gnu"
declare double @sqrt(double)
declare i32 @memcmp(ptr, ptr, i64)
declare void @llvm.memcpy.p0.p0.i64(ptr, ptr, i64, i1)
declare <2 x double> @llvm.masked.load.v2f64.p0(ptr, i32, <2 x i1>, <2 x double>)
define double @mixed(ptr %p, ptr %q, i1 %bit, double %x) {
entry:
 %mask0 = insertelement <2 x i1> poison, i1 %bit, i32 0
 %mask = insertelement <2 x i1> %mask0, i1 %bit, i32 1
 %v = call <2 x double> @llvm.masked.load.v2f64.p0(
     ptr %p, i32 8, <2 x i1> %mask, <2 x double> poison)
 %a = call i32 @memcmp(ptr %p, ptr %q, i64 15)
 %r = call double @sqrt(double %x)
 call void @llvm.memcpy.p0.p0.i64(ptr %p, ptr %q, i64 31, i1 false)
 %b = call i32 @memcmp(ptr %q, ptr %p, i64 7)
 %s = call double @sqrt(double %r)
 %lane = extractelement <2 x double> %v, i32 0
 %sum = add i32 %a, %b
 %number = sitofp i32 %sum to double
 %first = fadd double %number, %lane
 %result = fadd double %first, %s
 ret double %result
}
"""


def _text(function: MIFunction) -> str:
    assert function.module is not None
    output = StringIO()
    print_file(print_context(output), function.module)
    return output.getvalue()


def test_family_priority_matches_separate_snapshots_after_block_splits() -> None:
    separate, combined = _function(MIXED), _function(MIXED)
    module = parse(StringIO(MIXED))
    assert module is not None
    policy = x86_policy(next(f for f in module.functions if f))
    scalar = CallRewrites()
    register_partial_libcalls(scalar, x86_fast_sqrt)
    comparison = CallRewrites()
    register_memcmp(comparison, memcmp_policy(policy))
    memory = CallRewrites()
    register_memory_intrinsics(memory, memory_lowering_policy(policy))
    masked = CallRewrites()
    register_masked_memory(masked, masked_memory_legality(policy))
    for rewrites in (scalar, comparison, memory, masked):
        rewrite_calls(separate, rewrites)
    assert rewrite_calls(combined, x86_call_rewrites(policy))
    _verify(separate)
    _verify(combined)
    assert _text(combined) == _text(separate)
