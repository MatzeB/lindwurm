"""Constraints, explicit SSA, and native execution for spill-first allocation."""

from __future__ import annotations

import ctypes
import itertools
import platform
import shutil
import subprocess
from io import StringIO
from pathlib import Path

import pytest

import x86.regalloc
from cg_test import CGContext, cg_function
from llvm_parse.parser import parse
from mir.verify import MIVerifyContext, check_function
from passes.run import PassRunContext
from regalloc.preference import Choices, Key, Preferences, match
from test.mir.fixtures import parse_mir_fragment
from x86.gen.registers import R_RAX, R_RBX, R_RCX, R_XMM0
from x86.regalloc import x86_allocate_registers


def test_matching_agrees_with_exhaustive_search() -> None:
    registers = (R_RAX, R_RBX, R_RCX)
    for mask in range(1 << 9):
        choices: Choices = {
            i: tuple(
                reg for j, reg in enumerate(registers) if mask & (1 << (i * 3 + j))
            )
            for i in range(3)
        }
        expected = any(
            all(reg in choices[i] for i, reg in enumerate(permutation))
            for permutation in itertools.permutations(registers)
        )
        failure: set[Key] = set()
        plain = match(choices, failure=failure)
        assert (plain is not None) == expected
        if expected:
            assert not failure
        else:
            # Hall's condition: the witness competes for fewer locations
            # than roles, including the singleton empty-domain case.
            neighbors = {reg for key in failure for reg in choices[key]}
            assert len(neighbors) < len(failure)
        preference_cases: tuple[Preferences | None, ...] = (
            None,
            {0: R_RAX, 1: R_RAX, 2: R_RCX},
        )
        for preferences in preference_cases:
            result = match(choices, preferences)
            assert (result is not None) == expected
            if result is not None:
                assert len(set(result.values())) == 3
                assert all(reg in choices[key] for key, reg in result.items())
                if preferences:
                    actual_cost = sum(
                        reg is not preferences[key] for key, reg in result.items()
                    )
                    optimum = min(
                        sum(reg is not preferences[i] for i, reg in enumerate(p))
                        for p in itertools.permutations(registers)
                        if all(reg in choices[i] for i, reg in enumerate(p))
                    )
                    assert actual_cost == optimum


def test_pressure_witness_unifies_overlapping_subclasses_but_excludes_xmm() -> None:
    choices: Choices = {
        "xmm": (R_XMM0,),
        "fixed": (R_RAX,),
        "subset_a": (R_RAX, R_RBX),
        "subset_b": (R_RBX, R_RCX),
        "full": (R_RAX, R_RBX, R_RCX),
    }
    failure: set[Key] = set()
    assert match(choices, failure=failure) is None
    assert failure == {"fixed", "subset_a", "subset_b", "full"}
    choices["full"] = ()
    assert match(choices, failure=failure) is None
    assert failure == {"full"}


_CONSTRAINTS = """
define i64 @constraints(i64 %a, i64 %b, i64 %s) {
  %q = udiv i64 %a, %b
  %r = urem i64 %a, %b
  %x = shl i64 %q, %s
  %y = add i64 %x, %r
  %z = xor i64 %y, %a
  %v = add i64 %z, %b
  %w = xor i64 %v, %s
  ret i64 %w
}

define double @called(double %a, double %b, i64 %x) noinline {
  %f = sitofp i64 %x to double
  %v = fsub double %a, %b
  %w = fadd double %v, %f
  ret double %w
}

define double @caller(double %a, double %b, i64 %x, i1 %take) {
  br i1 %take, label %yes, label %no
yes:
  %v = call double @called(double %b, double %a, i64 %x)
  br label %join
no:
  %n = fmul double %a, %b
  br label %join
join:
  %p = phi double [%v, %yes], [%n, %no]
  %r = fadd double %p, %a
  %s = fsub double %r, %b
  ret double %s
}

define i64 @duplicate(i64 %x, ptr %callee) {
  %r = call i64 %callee(i64 %x, i64 %x, i64 %x, i64 %x, i64 %x, i64 %x)
  %s = add i64 %r, %x
  ret i64 %s
}

define i64 @tail_duplicate(i64 %x, ptr %callee) {
  %r = tail call i64 %callee(i64 %x, i64 %x, i64 %x, i64 %x, i64 %x, i64 %x)
  ret i64 %r
}

define i64 @call_loop(i64 %n, ptr %callee) {
entry:
  %empty = icmp eq i64 %n, 0
  br i1 %empty, label %exit, label %loop
loop:
  %i = phi i64 [0, %entry], [%next, %loop]
  %sum = phi i64 [0, %entry], [%added, %loop]
  %v = call i64 %callee(i64 %i)
  %added = add i64 %sum, %v
  %next = add i64 %i, 1
  %done = icmp eq i64 %next, %n
  br i1 %done, label %exit, label %loop
exit:
  %result = phi i64 [0, %entry], [%added, %loop]
  ret i64 %result
}

"""


def _lanes(first: int) -> str:
    return ", ".join(f"i32 {first + lane}" for lane in range(8))


# Four 8-lane accumulators legalize into 32 integer loop arguments. Their
# back-edge operands are reloaded at the edge before the arguments themselves
# are demoted; each such reload must be stored right away, not behind the
# reloads and stores of later rounds.
_VECTOR_SUMS = f"""
define i32 @four_vector_sums(i64 %n) {{
    entry:
  br label %loop

loop:
  %i = phi i64 [ 0, %entry ], [ %next, %loop ]
  %a = phi <8 x i32> [ zeroinitializer, %entry ], [ %a.next, %loop ]
  %b = phi <8 x i32> [ zeroinitializer, %entry ], [ %b.next, %loop ]
  %c = phi <8 x i32> [ zeroinitializer, %entry ], [ %c.next, %loop ]
  %d = phi <8 x i32> [ zeroinitializer, %entry ], [ %d.next, %loop ]
  %a.next = sub <8 x i32> %a, <{_lanes(1)}>
  %b.next = sub <8 x i32> %b, <{_lanes(9)}>
  %c.next = sub <8 x i32> %c, <{_lanes(17)}>
  %d.next = sub <8 x i32> %d, <{_lanes(25)}>
  %next = add i64 %i, 1
  %again = icmp ult i64 %next, %n
  br i1 %again, label %loop, label %exit

exit:
  %ab = add <8 x i32> %a.next, %b.next
  %abc = add <8 x i32> %ab, %c.next
  %abcd = add <8 x i32> %abc, %d.next
  %sum = call i32 @llvm.vector.reduce.add.v8i32(<8 x i32> %abcd)
  ret i32 %sum
}}

declare i32 @llvm.vector.reduce.add.v8i32(<8 x i32>)
"""


def test_demoted_back_edge_reloads_are_stored_immediately(tmp_path: Path) -> None:
    module = parse(StringIO(_VECTOR_SUMS))
    assert module is not None
    function = next(function for function in module.functions if function)
    output = StringIO()
    cg_function(
        CGContext(output, {}, regalloc="two-phase", check_regalloc=True), function, 0
    )
    cc = shutil.which("cc")
    if cc is None or platform.system() != "Linux" or platform.machine() != "x86_64":
        pytest.skip("requires Linux x86-64 and a C toolchain")
    assembly, library = tmp_path / "sums.s", tmp_path / "sums.so"
    assembly.write_text(output.getvalue())
    subprocess.run(
        [cc, "-shared", "-fPIC", str(assembly), "-o", str(library)],
        check=True,
        capture_output=True,
    )
    sums = ctypes.CDLL(str(library)).four_vector_sums
    sums.argtypes = [ctypes.c_uint64]
    sums.restype = ctypes.c_int32
    for count in (1, 2, 17):
        assert sums(count) == -528 * count


def test_closed_cycle_without_an_exit() -> None:
    function = next(
        iter(
            parse_mir_fragment(
                StringIO("""
func @forever scheduled {
  ^entry(%a:x.rdi, %b:x.rsi):
    x.JMP_1
    > ^loop %a, %b
  ^loop(%x:x.gr64, %y:x.gr64):
    x.JMP_1
    > ^loop %y, %x
  ^exit():
}
""")
            )
        )
    )
    x86_allocate_registers(function, allocator="two-phase")
    verify = MIVerifyContext()
    check_function(verify, function)
    assert not verify.errors, "\n".join(verify.errors)


def test_dead_phi_cleanup_cascades_without_constraining_abi_arguments() -> None:
    function = next(
        iter(
            parse_mir_fragment(
                StringIO("""
func @dead_phis scheduled {
  ^entry(%a:x.rdi, %b:x.rsi):
    %s:state = g.arbitrary [state]
    x.JMP_1
    > ^middle %a, %b
  ^middle(%x:x.gr64, %y:x.gr64):
    x.JMP_1
    > ^join %x, %y
  ^join(%unused_x:x.gr64, %unused_y:x.gr64):
    %t:state = x.TRAP %s:state
  ^exit():
}
""")
            )
        )
    )
    x86_allocate_registers(function, allocator="two-phase")
    assert len(function.entry().arguments) == 2
    assert all(not block.arguments for block in function.blocks[1:])
    verify = MIVerifyContext()
    check_function(verify, function)
    assert not verify.errors, "\n".join(verify.errors)


def test_final_ssa_survives_roundtrip_without_allocator_state(
    monkeypatch: pytest.MonkeyPatch,
) -> None:
    def no_fallback(*_args: object) -> None:
        pytest.fail("two-phase must not fall back to the current allocator")

    monkeypatch.setattr(x86.regalloc, "allocate_registers", no_fallback)
    module = parse(StringIO(_CONSTRAINTS))
    assert module is not None
    for function in module.functions:
        if not function:
            continue
        output = StringIO()
        ctx = CGContext(
            output,
            {},
            regalloc="two-phase",
            pass_context=PassRunContext(
                stop_after="x86.regalloc.x86_allocate_registers"
            ),
        )
        cg_function(ctx, function, 0)
        parsed = list(parse_mir_fragment(StringIO(output.getvalue())))
        assert len(parsed) == 1
        verify = MIVerifyContext()
        check_function(verify, parsed[0])
        assert not verify.errors, "\n".join(verify.errors)


def test_invoke_is_rejected_before_mutation() -> None:
    source = Path(__file__).parents[1] / "x86/calls/invoke.ll"
    module = parse(StringIO(source.read_text()))
    assert module is not None
    function = next(function for function in module.functions if function)
    output = StringIO()
    ctx = CGContext(
        output,
        {},
        pass_context=PassRunContext(stop_before="x86.regalloc.x86_allocate_registers"),
    )
    cg_function(ctx, function, 0)
    before = output.getvalue()
    allocated = next(iter(parse_mir_fragment(StringIO(before))))
    original = str(allocated)
    with pytest.raises(NotImplementedError, match="invoke/unwind"):
        x86_allocate_registers(allocated, allocator="two-phase")
    assert str(allocated) == original


def test_fixed_tied_call_clobber_and_duplicate_inputs_execute(tmp_path: Path) -> None:
    cc = shutil.which("cc")
    if cc is None or platform.system() != "Linux" or platform.machine() != "x86_64":
        pytest.skip("requires Linux x86-64 and a C toolchain")
    module = parse(StringIO(_CONSTRAINTS))
    assert module is not None
    output = StringIO()
    for number, function in enumerate(module.functions):
        if function:
            cg_function(CGContext(output, {}, regalloc="two-phase"), function, number)
    assembly, library = tmp_path / "constraints.s", tmp_path / "constraints.so"
    assembly.write_text(output.getvalue())
    subprocess.run(
        [cc, "-shared", "-fPIC", str(assembly), "-o", str(library)],
        check=True,
        capture_output=True,
    )
    compiled = ctypes.CDLL(str(library))
    run = compiled.constraints
    run.argtypes = [ctypes.c_uint64] * 3
    run.restype = ctypes.c_uint64
    mask = (1 << 64) - 1
    for a, b, s in itertools.product(
        (0, 37, 129, (1 << 63) + 117), (1, 3, 29), (0, 1, 33, 63)
    ):
        q, r = divmod(a, b)
        expected = (((((q << s) + r) & mask) ^ a) + b) & mask
        assert run(a, b, s) == expected ^ s
    caller = compiled.caller
    caller.argtypes = [ctypes.c_double, ctypes.c_double, ctypes.c_int64, ctypes.c_bool]
    caller.restype = ctypes.c_double
    for a, b, x, take in itertools.product(
        (3.25, -1.5), (0.25, 7.0), (-13, 25), (False, True)
    ):
        expected = ((b - a + x) if take else a * b) + a - b
        assert caller(a, b, x, take) == expected
    callback_type = ctypes.CFUNCTYPE(ctypes.c_uint64, *([ctypes.c_uint64] * 6))
    callback = callback_type(
        lambda a, b, c, d, e, f: a + 2 * b + 3 * c + 4 * d + 5 * e + 6 * f
    )
    duplicate = compiled.duplicate
    duplicate.argtypes = [ctypes.c_uint64, callback_type]
    duplicate.restype = ctypes.c_uint64
    for value in (0, 1, 123456):
        assert duplicate(value, callback) == value * 22
    tail = compiled.tail_duplicate
    tail.argtypes = duplicate.argtypes
    tail.restype = ctypes.c_uint64
    for value in (0, 1, 123456):
        assert tail(value, callback) == value * 21
    unary_type = ctypes.CFUNCTYPE(ctypes.c_uint64, ctypes.c_uint64)
    unary = unary_type(lambda x: 3 * x + 1)
    loop = compiled.call_loop
    loop.argtypes = [ctypes.c_uint64, unary_type]
    loop.restype = ctypes.c_uint64
    for count in (0, 1, 2, 17):
        assert loop(count, unary) == 3 * count * (count - 1) // 2 + count
