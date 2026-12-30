"""Registered generic-call rewrites share matching, order and block names."""

from __future__ import annotations

from dataclasses import dataclass, field
from functools import partial
from io import StringIO
from pathlib import Path

import pytest

import cg_test
from ir.ir import Operation
from ir.mutate import replace_uses_with
from isel import generic_ops as ops
from isel import matchers as g
from isel import rewrite
from isel.calls import (
    build_call,
    build_call_properties,
    callee_name,
    direct_callee,
    library_function,
)
from isel.generic_build import (
    build,
    build_constant,
    build_iconst,
    build_splat,
    build_value,
    function_of,
)
from isel.generic_ops import (
    BinOpProperties,
    CastProperties,
    LLVMValueType,
    piece_properties,
)
from isel.lower_memops import memory_intrinsic_rule
from isel.masked_memory import masked_memory_rules
from isel.memcmp import memcmp_rules
from isel.partial_libcalls import partial_libcall_rule
from isel.rewrite import (
    RewriteContext,
    RewriteRule,
    Rewrites,
    Rule,
    apply_rewrites,
    rewrite_calls,
    rewrite_operation,
    rewrites_of,
)
from isel.rewrite_debug import (
    RewriteContractError,
    RewriteDebug,
    print_rewrite_limits,
    print_rewrite_statistics,
    rewrite_debugging,
    rule_name,
)
from isel.rewrite_utils import replace_call, replace_pure
from isel.split_block import BlockNames
from llvm_ir.function import Function
from llvm_ir.instructions import FLAG_NSW
from llvm_ir.types import FunctionType, IntegerType, VectorType
from llvm_parse.parser import parse
from mir.mifunction import MIFunction, get_value_name
from mir.verify import MIVerifyContext, check_function
from mir_print.print import print_file
from test.mir.fixtures import transfer_to_mir
from x86.isel.call_rewrites import x86_rewrite_libcalls, x86_rewrite_memory_calls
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
    return transfer_to_mir(next(f for f in module.functions if f.basic_blocks))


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
        self.seen.append((self.label, callee_name(call)))
        assert call.block.parent is context.function
        assert library_function(call, FunctionType(I64, (I64,), False)) == callee_name(
            call
        )
        if self.replace:
            replace_pure(call, g.call_arguments(call)[0])
        return self.replace

    def naming_callback(self, context: RewriteContext, call: Operation) -> bool:
        self.names.append(context.names)
        return self.callback(context, call)


def test_exact_and_prefix_keys_with_callback_chain() -> None:
    function = _function()
    seen: list[tuple[str, str]] = []
    decline = Probe("decline", seen)
    specific = Probe("specific", seen, True)
    unused = Probe("unused", seen, True)
    rewrites = Rewrites[RewriteContext]()
    rewrites.on_call_prefix("ba", Probe("prefix", seen, True).callback)
    rewrites.on_call_prefix("foo.", decline.callback)
    rewrites.on_call_prefix("foo.", specific.callback)
    rewrites.on_call_prefix("foo.", unused.callback)
    rewrites.on_call("foo", Probe("exact", seen, True).callback)
    assert rewrite_calls(rewrites, RewriteContext(function))
    assert seen == [
        ("exact", "foo"),
        ("decline", "foo.vector"),
        ("specific", "foo.vector"),
        ("prefix", "bar"),
    ]
    assert sum(op.name is ops.I_Call for block in function for op in block) == 1
    _verify(function)


@pytest.mark.parametrize(
    ("first", "second"),
    [
        (("call", "foo.vector"), ("prefix", "foo.")),
        (("prefix", "foo."), ("call", "foo.vector")),
        (("prefix", "foo"), ("prefix", "foo.")),
        (("prefix", "foo."), ("prefix", "foo")),
        (("call", "bar"), ("prefix", "")),
    ],
)
def test_overlapping_callee_keys_are_refused(
    first: tuple[str, str], second: tuple[str, str]
) -> None:
    rewrites = Rewrites[RewriteContext]()
    probe = Probe("probe", [])
    _register(rewrites, *first, probe)
    with pytest.raises(ValueError, match="overlaps"):
        _register(rewrites, *second, probe)


def _register(
    rewrites: Rewrites[RewriteContext], kind: str, key: str, probe: Probe
) -> None:
    if kind == "call":
        rewrites.on_call(key, probe.callback)
    else:
        rewrites.on_call_prefix(key, probe.callback)


def test_repeated_and_disjoint_keys_are_accepted() -> None:
    rewrites = Rewrites[RewriteContext]()
    probe = Probe("probe", [])
    rewrites.on_call(("foo", "foo"), probe.callback)
    rewrites.on_call_prefix(("foo.", "bar"), probe.callback)
    assert len(rewrites.lookup("foo")) == 2
    assert len(rewrites.lookup("foo.vector")) == 1
    assert rewrites.lookup("fo") == ()


def _unexpected_names(_function: MIFunction) -> BlockNames:
    raise AssertionError("Block names must be lazy")


def test_no_match_or_indirect_call_does_not_create_block_names(
    monkeypatch: pytest.MonkeyPatch,
) -> None:
    monkeypatch.setattr(rewrite, "BlockNames", _unexpected_names)
    function = _function()
    assert not rewrite_calls(Rewrites[RewriteContext](), RewriteContext(function))
    rewrites = Rewrites[RewriteContext]()
    rewrites.on_call("bar", Probe("decline", []).callback)
    assert not rewrite_calls(rewrites, RewriteContext(function))
    _verify(function)


def test_lazy_block_names_are_shared_across_calls() -> None:
    probe = Probe("names", [])
    rewrites = Rewrites[RewriteContext]()
    rewrites.on_call_prefix("", probe.naming_callback)
    assert not rewrite_calls(rewrites, RewriteContext(_function()))
    assert len(probe.names) == 3
    assert all(names is probe.names[0] for names in probe.names)


def test_registration_invalidates_cached_lookup() -> None:
    probe = Probe("lookup", [])
    rewrites = Rewrites[RewriteContext]()
    assert rewrites.lookup("foo") == ()
    rewrites.on_call_prefix("f", probe.callback)
    assert len(rewrites.lookup("foo")) == 1
    rewrites.on_call_prefix("f", probe.callback)
    assert len(rewrites.lookup("foo")) == 2


@dataclass(slots=True)
class DeleteLater:
    later: Operation = field(repr=False)
    visited: list[str] = field(default_factory=list)

    def callback(self, context: RewriteContext, call: Operation) -> bool:
        self.visited.append(callee_name(call))
        replace_pure(self.later, g.call_arguments(self.later)[0])
        replace_pure(call, g.call_arguments(call)[0])
        return True


def test_invalidated_snapshot_call_is_skipped() -> None:
    function = _function()
    calls = [op for block in function for op in block if op.name is ops.I_Call]
    callback = DeleteLater(calls[2])
    rewrites = Rewrites[RewriteContext]()
    rewrites.on_call("foo", callback.callback)
    rewrites.on_call("bar", callback.callback)
    assert rewrite_calls(rewrites, RewriteContext(function))
    assert callback.visited == ["foo"]
    _verify(function)


@dataclass(slots=True)
class Recreate:
    visited: list[str] = field(default_factory=list)

    def callback(self, context: RewriteContext, call: Operation) -> bool:
        self.visited.append(callee_name(call))
        callee = direct_callee(call)
        assert callee is not None
        replacement = build_call(
            call.block,
            I64,
            (build_constant(function_of(call), callee), *g.call_arguments(call)),
            build_call_properties(
                ops.I_Call,
                {
                    "function_type": call.props(ops.CallProperties).function_type,
                    "num_arguments": 1,
                },
            ),
        )
        replace_call(call, replacement)
        return True


def test_new_calls_are_not_revisited() -> None:
    callback = Recreate()
    rewrites = Rewrites[RewriteContext]()
    rewrites.on_call_prefix("foo", callback.callback)
    function = _function()
    assert rewrite_calls(rewrites, RewriteContext(function))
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


def test_x86_stages_match_separate_family_runs_after_block_splits() -> None:
    separate, combined = _function(MIXED), _function(MIXED)
    module = parse(StringIO(MIXED))
    assert module is not None
    policy = x86_policy(next(f for f in module.functions if f.basic_blocks))
    for rules in (
        (partial_libcall_rule(x86_fast_sqrt),),
        memcmp_rules(memcmp_policy(policy)),
        (memory_intrinsic_rule(memory_lowering_policy(policy)),),
        masked_memory_rules(masked_memory_legality(policy)),
    ):
        rewrite_calls(rewrites_of(*rules), RewriteContext(separate))
    assert x86_rewrite_libcalls(combined, policy)
    assert x86_rewrite_memory_calls(combined, policy)
    _verify(separate)
    _verify(combined)
    assert _text(combined) == _text(separate)


ARITHMETIC = """
target triple = "x86_64-unknown-linux-gnu"
define i64 @arithmetic(i64 %x, i64 %y) {
entry:
  %a = add i64 %x, %y
  ret i64 %a
}
"""


@dataclass(slots=True)
class OperationProbe:
    label: str
    seen: list[str]
    replace: bool = False

    def callback(self, _ctx: RewriteContext, operation: Operation) -> bool:
        self.seen.append(self.label)
        if self.replace:
            replace_pure(operation, operation.operands[0].value)
        return self.replace


def test_operation_key_order_and_first_success() -> None:
    function = _function(ARITHMETIC)
    seen: list[str] = []
    rewrites = Rewrites[RewriteContext]()
    rewrites.on_operation(ops.I_Sub, OperationProbe("wrong-key", seen).callback)
    rewrites.on_operation(ops.I_Add, OperationProbe("decline", seen).callback)
    rewrites.on_operation(ops.I_Add, OperationProbe("accept", seen, True).callback)
    rewrites.on_operation(ops.I_Add, OperationProbe("unreachable", seen).callback)
    assert apply_rewrites(rewrites, RewriteContext(function))
    assert seen == ["decline", "accept"]
    assert not apply_rewrites(rewrites, RewriteContext(function))
    _verify(function)


@pytest.mark.parametrize("accept_named", [False, True])
def test_named_calls_precede_operation_rules_including_indirect_calls(
    accept_named: bool,
) -> None:
    function = _function()
    seen: list[tuple[str, str]] = []
    generic_seen: list[str] = []
    rewrites = Rewrites[RewriteContext]()
    rewrites.on_operation(ops.I_Call, OperationProbe("call", generic_seen).callback)
    rewrites.on_call_prefix("", Probe("named", seen, accept_named).callback)
    assert apply_rewrites(rewrites, RewriteContext(function)) is accept_named
    assert seen == [("named", "foo"), ("named", "foo.vector"), ("named", "bar")]
    assert generic_seen == ["call"] * (1 if accept_named else 4)
    _verify(function)


@dataclass(slots=True)
class ArithmeticContext(RewriteContext):
    seen: list[str]


def _expand_add(ctx: ArithmeticContext, operation: Operation) -> bool:
    ctx.seen.append("add")
    replacement = build(
        operation.block,
        ops.I_Sub,
        (operand.value for operand in operation.operands),
        BinOpProperties(),
    )
    replacement.add_result(LLVMValueType(I64))
    replace_pure(operation, replacement)
    return True


def _expand_sub(ctx: ArithmeticContext, operation: Operation) -> bool:
    ctx.seen.append("sub")
    replace_pure(operation, operation.operands[0].value)
    return True


@pytest.mark.parametrize("fixpoint", [False, True])
def test_fixpoint_visits_new_operations_and_terminates(fixpoint: bool) -> None:
    function = _function(ARITHMETIC)
    ctx = ArithmeticContext(function, [])
    rewrites = Rewrites[ArithmeticContext]()
    rewrites.on_operation(ops.I_Add, _expand_add)
    rewrites.on_operation(ops.I_Sub, _expand_sub)
    assert apply_rewrites(rewrites, ctx, fixpoint=fixpoint)
    assert ctx.seen == (["add", "sub"] if fixpoint else ["add"])
    assert apply_rewrites(rewrites, ctx) is not fixpoint
    assert ctx.seen == ["add", "sub"]
    assert not apply_rewrites(rewrites, ctx, fixpoint=True)
    _verify(function)


@dataclass(slots=True)
class DeleteOperation:
    later: Operation = field(repr=False)

    def callback(self, _ctx: RewriteContext, operation: Operation) -> bool:
        replace_pure(self.later, self.later.operands[0].value)
        replace_pure(operation, operation.operands[0].value)
        return True


def test_operation_snapshot_skips_invalidated_entries() -> None:
    function = _function(
        ARITHMETIC.replace("ret i64 %a", "%b = sub i64 %a, %y\n  ret i64 %b")
    )
    later = next(op for block in function for op in block if op.name is ops.I_Sub)
    seen: list[str] = []
    rewrites = Rewrites[RewriteContext]()
    rewrites.on_operation(ops.I_Add, DeleteOperation(later).callback)
    rewrites.on_operation(ops.I_Sub, OperationProbe("stale", seen).callback)
    assert apply_rewrites(rewrites, RewriteContext(function))
    assert seen == []
    _verify(function)


@dataclass(slots=True)
class Retarget:
    target: Function = field(repr=False)
    visited: list[str] = field(default_factory=list)

    def callback(self, ctx: RewriteContext, call: Operation) -> bool:
        name = callee_name(call)
        self.visited.append(name)
        if name == "foo":
            call.operands[0].set(build_constant(function_of(call), self.target))
        else:
            replace_pure(call, g.call_arguments(call)[0])
        return True


def test_fixpoint_refreshes_callee_after_in_place_retargeting() -> None:
    function = _function()
    calls = [op for block in function for op in block if op.name is ops.I_Call]
    target = g.payload(calls[2].operands[0].value)
    assert isinstance(target, Function)
    probe = Retarget(target)
    rewrites = Rewrites[RewriteContext]()
    rewrites.on_call("foo", probe.callback)
    rewrites.on_call("bar", probe.callback)
    assert apply_rewrites(rewrites, RewriteContext(function), fixpoint=True)
    assert probe.visited == ["foo", "bar", "bar"]
    _verify(function)


def _expand_into_later_block(ctx: ArithmeticContext, operation: Operation) -> bool:
    ctx.seen.append("add")
    later = next(op for block in ctx.function for op in block if op.name is ops.I_Sub)
    build(
        later.block,
        ops.I_Sub,
        (operand.value for operand in operation.operands),
        BinOpProperties(),
    ).add_result(LLVMValueType(I64))
    replace_pure(operation, operation.operands[0].value)
    return True


def test_single_scan_snapshots_each_block_when_reached() -> None:
    source = ARITHMETIC.replace(
        "ret i64 %a", "br label %later\nlater:\n  %b = sub i64 %a, %y\n  ret i64 %b"
    )
    function = _function(source)
    ctx = ArithmeticContext(function, [])
    rewrites = Rewrites[ArithmeticContext]()
    rewrites.on_operation(ops.I_Add, _expand_into_later_block)
    rewrites.on_operation(ops.I_Sub, _expand_sub)
    assert apply_rewrites(rewrites, ctx)
    assert ctx.seen == ["add", "sub", "sub"]
    assert not apply_rewrites(rewrites, ctx)
    _verify(function)


def _add_to_sub(_ctx: RewriteContext, operation: Operation) -> bool:
    replace_pure(
        operation,
        build(
            operation.block, ops.I_Sub, g.data_inputs(operation), BinOpProperties()
        ).add_result(LLVMValueType(I64)),
    )
    return True


def _sub_to_add(_ctx: RewriteContext, operation: Operation) -> bool:
    replace_pure(
        operation,
        build(
            operation.block, ops.I_Add, g.data_inputs(operation), BinOpProperties()
        ).add_result(LLVMValueType(I64)),
    )
    return True


def test_fixpoint_of_rules_that_undo_each_other_raises() -> None:
    function = _function(ARITHMETIC)
    rewrites = Rewrites[RewriteContext]()
    rewrites.on_operation(ops.I_Add, _add_to_sub)
    rewrites.on_operation(ops.I_Sub, _sub_to_add)
    with pytest.raises(RuntimeError, match="did not settle"):
        apply_rewrites(rewrites, RewriteContext(function), fixpoint=True)


def _rename_add(ctx: ArithmeticContext, operation: Operation) -> bool:
    ctx.seen.append("add")
    operation.name = ops.I_Sub
    return True


def _keep_sub(ctx: ArithmeticContext, _operation: Operation) -> bool:
    ctx.seen.append("sub")
    return False


def _rename_sub(ctx: ArithmeticContext, operation: Operation) -> bool:
    ctx.seen.append("sub")
    operation.name = ops.I_Add
    return True


@pytest.mark.parametrize("single", [False, True])
def test_in_place_opcode_change_runs_the_new_names_rules(single: bool) -> None:
    function = _function(ARITHMETIC)
    ctx = ArithmeticContext(function, [])
    rewrites = Rewrites[ArithmeticContext]()
    rewrites.on_operation(ops.I_Add, _rename_add)
    rewrites.on_operation(ops.I_Sub, _keep_sub)
    if single:
        add = next(op for op in function.entry() if op.name is ops.I_Add)
        assert rewrite_operation(rewrites, ctx, add)
    else:
        assert apply_rewrites(rewrites, ctx)
    assert ctx.seen == ["add", "sub"]
    assert not apply_rewrites(rewrites, ctx)
    assert ctx.seen == ["add", "sub", "sub"]


def test_in_place_opcode_cycle_raises() -> None:
    function = _function(ARITHMETIC)
    rewrites = Rewrites[ArithmeticContext]()
    rewrites.on_operation(ops.I_Add, _rename_add)
    rewrites.on_operation(ops.I_Sub, _rename_sub)
    with pytest.raises(RuntimeError, match="in a cycle: add"):
        apply_rewrites(rewrites, ArithmeticContext(function, []))


def test_rewrite_calls_refuses_rules_of_other_operations() -> None:
    rewrites = Rewrites[RewriteContext]()
    rewrites.on_operation(ops.I_Add, _add_to_sub)
    with pytest.raises(ValueError, match="only call rules"):
        rewrite_calls(rewrites, RewriteContext(_function()))


R_ADD_PROBE = RewriteRule(_add_to_sub, operations=(ops.I_Add,))
R_FOO_PROBE = RewriteRule(Probe("foo", []).callback, callees=("foo",))
R_BAR_PROBE = RewriteRule(Probe("bar", []).callback, callee_prefixes=("ba",))


def test_rewrites_of_registers_each_rule_under_its_keys() -> None:
    rewrites = rewrites_of(R_ADD_PROBE, R_FOO_PROBE, R_BAR_PROBE)
    assert rewrites.rules(ops.I_Add) == (R_ADD_PROBE,)
    assert rewrites.lookup("foo") == (R_FOO_PROBE,)
    assert rewrites.lookup("bar") == (R_BAR_PROBE,)
    assert rewrites.lookup("foo.vector") == ()


def test_rewrites_of_keeps_the_order_of_rules_sharing_a_key() -> None:
    first = RewriteRule(_add_to_sub, operations=(ops.I_Add, ops.I_Sub))
    second = RewriteRule(_sub_to_add, operations=(ops.I_Sub,))
    assert rewrites_of(first, second).rules(ops.I_Sub) == (first, second)
    assert rewrites_of(second, first).rules(ops.I_Sub) == (second, first)


def test_rewrites_of_refuses_a_rule_without_a_key() -> None:
    with pytest.raises(ValueError, match="_add_to_sub has no key"):
        rewrites_of(RewriteRule(_add_to_sub))


@pytest.mark.parametrize(
    "rules",
    [
        (R_ADD_PROBE, R_ADD_PROBE),
        (R_ADD_PROBE, RewriteRule(_add_to_sub, operations=(ops.I_Sub, ops.I_Add))),
        (RewriteRule(_add_to_sub, operations=(ops.I_Add, ops.I_Add)),),
        (R_FOO_PROBE, R_FOO_PROBE),
        (R_BAR_PROBE, R_BAR_PROBE),
    ],
)
def test_rewrites_of_refuses_a_callback_twice_for_a_key(
    rules: tuple[RewriteRule[RewriteContext], ...],
) -> None:
    with pytest.raises(ValueError, match="is given twice for"):
        rewrites_of(*rules)


def test_build_takes_properties_from_a_stated_source_only() -> None:
    function = _function(ARITHMETIC.replace("add i64", "add nsw i64"))
    (add,) = (op for block in function for op in block if op.name is ops.I_Add)
    assert add.props(ops.BinOpProperties).flags == FLAG_NSW
    inputs = g.data_inputs(add)
    plain = build(add.block, ops.I_Add, inputs, BinOpProperties())
    plain.add_result(LLVMValueType(I64))
    assert plain.props(ops.BinOpProperties).flags == 0
    piece = build(add.block, ops.I_Add, inputs, piece_properties(ops.I_Add, add))
    piece.add_result(LLVMValueType(I64))
    assert piece.props(ops.BinOpProperties).flags == FLAG_NSW
    stated = build(
        add.block, ops.I_Add, inputs, piece_properties(ops.I_Add, add, flags=0)
    )
    stated.add_result(LLVMValueType(I64))
    assert stated.props(ops.BinOpProperties).flags == 0


def _the_add(function: MIFunction) -> Operation:
    (add,) = (op for block in function for op in block if op.name is ops.I_Add)
    return add


def test_builders_append_to_the_block() -> None:
    function = _function(ARITHMETIC)
    add = _the_add(function)
    lhs, rhs = g.data_inputs(add)
    seven = build_iconst(function_of(add), I64, 7)
    assert g.int_constant(seven) == 7
    lanes = build_splat(function_of(add), VectorType(I64, 2), 3)
    assert g.value_type(lanes) == VectorType(I64, 2)
    scalar = build_splat(function_of(add), I64, 3)
    assert g.int_constant(scalar) == 3
    difference = build_value(
        add.block, ops.I_Sub, I64, (lhs, seven), BinOpProperties(flags=FLAG_NSW)
    )
    assert g.operation(difference).props(ops.BinOpProperties).flags == FLAG_NSW
    same = build_value(add.block, ops.I_Xor, I64, (difference, rhs), BinOpProperties())
    assert same.type == rhs.type
    # New operations go to the end of the block, in front of its terminator.
    assert add.block.operations[-6:-1] == [
        value.owner for value in (seven, lanes, scalar, difference, same)
    ]
    replace_pure(add, same)
    _verify(function)


def test_a_replacement_takes_the_name_of_what_it_replaces() -> None:
    function = _function(ARITHMETIC)
    add = _the_add(function)
    old = add.results[0]
    name = get_value_name(old)
    assert old not in function.numbered_values
    fresh = build_value(
        add.block, ops.I_Sub, I64, g.data_inputs(add), BinOpProperties()
    )
    replace_pure(add, fresh)
    assert get_value_name(fresh) == name


def test_a_replacement_with_a_name_keeps_it() -> None:
    function = _function(ARITHMETIC)
    add = _the_add(function)
    argument = g.data_inputs(add)[0]
    name = get_value_name(argument)
    assert argument not in function.numbered_values
    replace_pure(add, argument)
    assert get_value_name(argument) == name


def test_a_number_is_not_a_name_to_keep_or_to_hand_on() -> None:
    function = _function(ARITHMETIC)
    add = _the_add(function)
    old = add.results[0]
    name = get_value_name(old)
    # Printing numbers what has no name; the number does not stand in the
    # way of the name.
    numbered = build_value(
        add.block, ops.I_Sub, I64, g.data_inputs(add), BinOpProperties()
    )
    _text(function)
    assert numbered in function.numbered_values
    replace_pure(add, numbered)
    assert get_value_name(numbered) == name
    assert numbered not in function.numbered_values
    # And a number is not handed on.
    sub = g.operation(numbered)
    function.numbered_values.add(numbered)
    other = build_value(
        sub.block, ops.I_Add, I64, g.data_inputs(sub), BinOpProperties()
    )
    replace_pure(sub, other)
    assert other not in function.value_names


def test_a_read_value_is_replaced_by_one_of_its_type_only() -> None:
    function = _function(ARITHMETIC)
    add = _the_add(function)
    narrow = build_value(
        add.block,
        ops.I_Trunc,
        IntegerType(32),
        g.data_inputs(add)[:1],
        CastProperties(),
    )
    with pytest.raises(AssertionError):
        replace_pure(add, narrow)


def test_an_unread_value_retires_for_a_value_of_any_type() -> None:
    function = _function(ARITHMETIC)
    add = _the_add(function)
    old = add.results[0]
    same = build_value(add.block, ops.I_Sub, I64, g.data_inputs(add), BinOpProperties())
    replace_uses_with(old, same)
    narrow = build_value(
        add.block, ops.I_Trunc, IntegerType(32), (same,), CastProperties()
    )
    replace_pure(add, narrow)
    assert narrow not in function.value_names
    _verify(function)


R_DECLINE_SUB = RewriteRule(_keep_sub, operations=(ops.I_Sub,))


def _watched(
    debug: RewriteDebug, *rules: RewriteRule[ArithmeticContext], fixpoint: bool = True
) -> ArithmeticContext:
    ctx = ArithmeticContext(_function(ARITHMETIC), [])
    with rewrite_debugging(debug):
        apply_rewrites(rewrites_of(*rules), ctx, fixpoint=fixpoint)
    return ctx


def _decline_for(_ctx: RewriteContext, _operation: Operation, reason: str) -> bool:
    return not reason


def test_rule_names_prefer_the_constant_then_the_callback() -> None:
    assert rule_name(R_ADD_PROBE) == "R_ADD_PROBE"
    assert rule_name(RewriteRule(_add_to_sub, operations=(ops.I_Add,))) == "add_to_sub"
    assert rule_name(RewriteRule(_add_to_sub, name="named")) == "named"
    bound = RewriteRule(partial(_decline_for, reason="x"), operations=(ops.I_Sub,))
    assert rule_name(bound) == "decline_for"


def test_statistics_count_calls_and_applications() -> None:
    debug = RewriteDebug()
    _watched(debug, R_ADD_PROBE, R_DECLINE_SUB)
    assert debug.calls == {"R_ADD_PROBE": 1, "R_DECLINE_SUB": 1}
    assert debug.applications == {"R_ADD_PROBE": 1}
    out = StringIO()
    print_rewrite_statistics(debug, out)
    assert out.getvalue().splitlines() == [
        "rewrite rules: 1 applications",
        "         1 of        1  R_ADD_PROBE",
        "         0 of        1  R_DECLINE_SUB",
    ]


def test_callee_rules_are_counted_and_the_dispatch_is_not() -> None:
    debug = RewriteDebug(check=True)
    with rewrite_debugging(debug):
        rewrite_calls(
            rewrites_of(R_FOO_PROBE, R_BAR_PROBE), RewriteContext(_function())
        )
    assert debug.calls == {"R_FOO_PROBE": 1, "R_BAR_PROBE": 1}
    assert not debug.applications


def test_a_limit_skips_the_rule_after_its_applications() -> None:
    debug = RewriteDebug(limits={"R_ADD_PROBE": 0, "missing": 3})
    ctx = _watched(debug, R_ADD_PROBE, R_DECLINE_SUB)
    assert not debug.calls
    assert any(op.name is ops.I_Add for block in ctx.function for op in block)
    out = StringIO()
    print_rewrite_limits(debug, out)
    assert out.getvalue().splitlines() == [
        "rewrite limit: R_ADD_PROBE never applied",
        "rewrite limit: no rule named missing was tried",
    ]
    debug = RewriteDebug(limits={"R_ADD_PROBE": 1})
    _watched(debug, R_ADD_PROBE, R_DECLINE_SUB)
    out = StringIO()
    print_rewrite_limits(debug, out)
    assert out.getvalue() == (
        "rewrite limit: R_ADD_PROBE applied 1 of at most 1 times, "
        "last to add in arithmetic\n"
    )


def _decline_after_emitting(_ctx: RewriteContext, operation: Operation) -> bool:
    build(
        operation.block, ops.I_Sub, g.data_inputs(operation), BinOpProperties()
    ).add_result(LLVMValueType(I64))
    return False


def _decline_after_changing_flags(_ctx: RewriteContext, operation: Operation) -> bool:
    operation.props(ops.BinOpProperties).flags = FLAG_NSW
    return False


def _accept_without_change(_ctx: RewriteContext, _operation: Operation) -> bool:
    return True


@pytest.mark.parametrize(
    ("callback", "message"),
    [
        (
            _decline_after_emitting,
            r"decline_after_emitting declined add in arithmetic but changed "
            r"\+1 blocks and operations",
        ),
        (
            _decline_after_changing_flags,
            "decline_after_changing_flags declined add in arithmetic but "
            "changed add: properties",
        ),
        (
            _accept_without_change,
            "accept_without_change accepted add in arithmetic without changing",
        ),
    ],
)
def test_the_check_names_a_rule_that_breaks_the_contract(
    callback: Rule[RewriteContext], message: str
) -> None:
    rule = RewriteRule(callback, operations=(ops.I_Add,))
    with pytest.raises(RewriteContractError, match=message):
        _watched(RewriteDebug(check=True), rule, fixpoint=False)
    # Unwatched, nothing looks.
    apply_rewrites(rewrites_of(rule), RewriteContext(_function(ARITHMETIC)))


def test_the_check_accepts_rules_that_keep_the_contract() -> None:
    debug = RewriteDebug(check=True)
    _watched(debug, R_ADD_PROBE, R_DECLINE_SUB)
    assert debug.applications == {"R_ADD_PROBE": 1}


def test_watching_ends_with_its_block() -> None:
    assert rewrite.set_observer(None) is None
    debug = RewriteDebug()
    with pytest.raises(RuntimeError, match="did not settle"), rewrite_debugging(debug):
        apply_rewrites(
            rewrites_of(R_ADD_PROBE, RewriteRule(_sub_to_add, operations=(ops.I_Sub,))),
            RewriteContext(_function(ARITHMETIC)),
            fixpoint=True,
        )
    assert rewrite.set_observer(None) is None


@pytest.mark.parametrize(
    "path",
    [
        "inputs/queens.ll",
        "inputs/fannkuch.ll",
        "inputs/heapsort.ll",
        "x86/memory/load_narrowing.ll",
        "x86/memory/masked_memory.ll",
        "x86/vector/loop_lanes.ll",
        "x86/arith/free_width_bits.ll",
    ],
)
def test_rules_keep_the_contract_on_whole_compilations(
    path: str, tmp_path: Path
) -> None:
    """The few compilations that run with the check on: every rule of every
    registry, call preparation to scalar legalization."""
    source = Path(__file__).parents[1] / path
    cg_test.main(["--check-rewrites", "-o", str(tmp_path / "out.s"), str(source)])
