"""Exercise SysV varargs against native C callers and va_list consumers."""

from __future__ import annotations

import platform
import shutil
import subprocess
from io import StringIO
from pathlib import Path

import pytest

from llvm_parse.parser import parse
from mir_print.print import print_function
from passes.driver import cg_function
from test.mir.fixtures import parse_mir_fragment
from x86.driver import context as x86_context
from x86.isel.lowering import lower_to_x86
from x86.policy import x86_policy
from x86.print import print_context

SOURCE = """
declare void @llvm.va_start.p0(ptr)
declare void @llvm.va_copy.p0(ptr, ptr)
declare void @llvm.va_end.p0(ptr)
declare void @clobber()
declare i64 @consume_list(ptr)
declare i64 @c_sum(i32, ...)
define i64 @sum(i32 %count, ...) {
entry:
    %ap = alloca {i32, i32, ptr, ptr}, align 8
    call void @llvm.va_start.p0(ptr %ap)
    br label %loop
loop:
    %i = phi i32 [0, %entry], [%next, %body]
    %total = phi i64 [0, %entry], [%added, %body]
    %done = icmp eq i32 %i, %count
    br i1 %done, label %exit, label %body
body:
    %arg = va_arg ptr %ap, i64
    %added = add i64 %total, %arg
    %next = add i32 %i, 1
    br label %loop
exit:
    call void @llvm.va_end.p0(ptr %ap)
    ret i64 %total
}
define i64 @copy_restart(i32 %unused, ...) {
    %ap = alloca {i32, i32, ptr, ptr}, align 8
    %copy = alloca {i32, i32, ptr, ptr}, align 8
    call void @llvm.va_start.p0(ptr %ap)
    %first = va_arg ptr %ap, i64
    call void @llvm.va_copy.p0(ptr %copy, ptr %ap)
    %second = va_arg ptr %ap, i64
    %third = va_arg ptr %ap, i64
    %again = va_arg ptr %copy, i64
    call void @llvm.va_end.p0(ptr %ap)
    call void @llvm.va_start.p0(ptr %ap)
    %restarted = va_arg ptr %ap, i64
    %a = add i64 %first, %second
    %b = add i64 %third, %again
    %c = add i64 %a, %b
    %d = add i64 %c, %restarted
    call void @llvm.va_end.p0(ptr %ap)
    call void @llvm.va_end.p0(ptr %copy)
    ret i64 %d
}
define i64 @skip(i32 %unused, ...) {
    %ap = alloca {i32, i32, ptr, ptr}, align 8
    call void @llvm.va_start.p0(ptr %ap)
    %discard = va_arg ptr %ap, i64
    %result = va_arg ptr %ap, i64
    ret i64 %result
}
define i64 @copy_stack(i32 %unused, ...) {
    %ap = alloca {i32, i32, ptr, ptr}, align 8
    %copy = alloca {i32, i32, ptr, ptr}, align 8
    call void @llvm.va_start.p0(ptr %ap)
    %discard1 = va_arg ptr %ap, i64
    %discard2 = va_arg ptr %ap, i64
    %discard3 = va_arg ptr %ap, i64
    %discard4 = va_arg ptr %ap, i64
    %discard5 = va_arg ptr %ap, i64
    call void @llvm.va_copy.p0(ptr %copy, ptr %ap)
    %sixth = va_arg ptr %ap, i64
    %seventh = va_arg ptr %ap, i64
    %again = va_arg ptr %copy, i64
    %sum = add i64 %sixth, %seventh
    %result = add i64 %sum, %again
    ret i64 %result
}
define i32 @integer(i32 %unused, ...) {
    %ap = alloca {i32, i32, ptr, ptr}, align 8
    call void @llvm.va_start.p0(ptr %ap)
    %value = va_arg ptr %ap, i32
    ret i32 %value
}
define ptr @pointer(i32 %unused, ...) {
    %ap = alloca {i32, i32, ptr, ptr}, align 8
    call void @llvm.va_start.p0(ptr %ap)
    %value = va_arg ptr %ap, ptr
    ret ptr %value
}
define i64 @forward(i32 %unused, ...) {
    %ap = alloca {i32, i32, ptr, ptr}, align 8
    %copy = alloca {i32, i32, ptr, ptr}, align 8
    call void @clobber()
    call void @llvm.va_start.p0(ptr %ap)
    call void @llvm.va_copy.p0(ptr %copy, ptr %ap)
    %value = call i64 @consume_list(ptr %copy)
    call void @llvm.va_end.p0(ptr %copy)
    call void @llvm.va_end.p0(ptr %ap)
    ret i64 %value
}
define i64 @outgoing() {
    %first = call i64 (i32, ...) @sum(i32 8, i64 1, i64 2, i64 3, i64 4,
                                    i64 5, i64 6, i64 7, i64 8)
    %second = call i64 (i32, ...) @c_sum(i32 7, i64 10, i64 20, i64 30,
                                       i64 40, i64 50, i64 60, i64 70)
    %result = add i64 %first, %second
    ret i64 %result
}
define i64 @indirect(ptr %slot) {
    %target = load ptr, ptr %slot
    %result = call i64 (i32, ...) %target(i32 8, i64 1, i64 2, i64 3, i64 4,
                                        i64 5, i64 6, i64 7, i64 8)
    ret i64 %result
}
define i64 @named_stack(i64 %a, i64 %b, i64 %c, i64 %d, i64 %e, i64 %f,
                       i64 %g, i64 %h) {
    %sum = add i64 %g, %h
    ret i64 %sum
}
"""


def _source() -> str:
    source = SOURCE
    for count in (0, 1, 6, 7, 8):
        parameters = ", ".join(f"i64 %arg{i}" for i in range(count))
        if parameters:
            parameters += ", "
        source += f"""
            define i64 @first{count}({parameters}...) {{
                %ap = alloca {{i32, i32, ptr, ptr}}, align 8
                call void @llvm.va_start.p0(ptr %ap)
                %result = va_arg ptr %ap, i64
                ret i64 %result
            }}
        """
    return source


HARNESS = r"""
#include <assert.h>
#include <stdarg.h>
#include <stdlib.h>
extern long sum(int, ...), copy_restart(int, ...), skip(int, ...);
extern long copy_stack(int, ...);
extern int integer(int, ...);
extern void *pointer(int, ...);
extern long forward(int, ...), outgoing(void), indirect(void *);
extern long first0(long, ...), first1(long, ...);
extern long first6(long, long, long, long, long, long, ...);
extern long first7(long, long, long, long, long, long, long, ...);
extern long first8(long, long, long, long, long, long, long, long, ...);
extern long named_stack(long, long, long, long, long, long, long, long);
void clobber(void) {
    __asm__ volatile("xor %%edi, %%edi\n\txor %%esi, %%esi\n\t"
                     "xor %%edx, %%edx\n\txor %%ecx, %%ecx\n\t"
                     "xor %%r8d, %%r8d\n\txor %%r9d, %%r9d\n\t"
                     "xorps %%xmm0, %%xmm0\n\txorps %%xmm7, %%xmm7"
                     ::: "rdi", "rsi", "rdx", "rcx", "r8", "r9", "xmm0", "xmm7");
}
long consume_list(void *p) {
    va_list ap;
    va_copy(ap, *(va_list *)p);
    long total = 0;
    for (int i = 0; i < 10; ++i) {
        total += va_arg(ap, long);
        total += (long)(2 * va_arg(ap, double));
    }
    va_end(ap);
    return total;
}
long c_sum(int n, ...) {
    va_list ap;
    va_start(ap, n);
    long total = 0;
    for (int i = 0; i < n; ++i) total += va_arg(ap, long);
    va_end(ap);
    return total;
}
int main(int argc, char **argv) {
    assert(argc == 2);
    switch (atoi(argv[1])) {
    case 0:
        assert(sum(0) == 0);
        assert(sum(1, 1234567890123L) == 1234567890123L);
        assert(sum(5, 1L, -2L, 3L, -4L, 5L) == 3);
        assert(sum(6, 1L, 2L, 3L, 4L, 5L, 6L) == 21);
        assert(sum(10, 1L, 2L, 3L, 4L, 5L, 6L, 7L, 8L, 9L, 10L) == 55);
        break;
    case 1:
        assert(copy_restart(0, 10L, 20L, 30L) == 90);
        assert(skip(0, 123L, 456L) == 456);
        assert(copy_stack(0, 1L, 2L, 3L, 4L, 5L, 6L, 7L) == 19);
        assert(integer(0, -1234) == -1234);
        assert(pointer(0, argv) == argv);
        break;
    case 2:
        assert(first0(91L) == 91);
        assert(first1(1L, 92L) == 92);
        assert(first6(1L, 2L, 3L, 4L, 5L, 6L, 93L) == 93);
        assert(first7(1L, 2L, 3L, 4L, 5L, 6L, 7L, 94L) == 94);
        assert(first8(1L, 2L, 3L, 4L, 5L, 6L, 7L, 8L, 95L) == 95);
        assert(named_stack(1, 2, 3, 4, 5, 6, 700, 80) == 780);
        break;
    case 3:
        assert(outgoing() == 316);
        long (*target)(int, ...) = c_sum;
        assert(indirect(&target) == 36);
        break;
    case 4:
        assert(forward(0, 1L, 1.5, 2L, 2.5, 3L, 3.5, 4L, 4.5, 5L, 5.5,
                       6L, 6.5, 7L, 7.5, 8L, 8.5, 9L, 9.5, 10L, 10.5) == 175);
        break;
    default: abort();
    }
}
"""


@pytest.fixture(scope="module", params=["llparse", "llvm"])
def varargs_executable(
    request: pytest.FixtureRequest, tmp_path_factory: pytest.TempPathFactory
) -> Path:
    cc = shutil.which("cc")
    if cc is None or platform.system() != "Linux" or platform.machine() != "x86_64":
        pytest.skip("requires Linux x86-64 and a C toolchain")
    directory = tmp_path_factory.mktemp("isel-varargs")
    executable = directory / "varargs"
    harness = directory / "harness.c"
    harness.write_text(HARNESS, encoding="utf-8")
    if request.param == "llvm":
        clang = shutil.which("clang")
        if clang is None:
            pytest.skip("differential check requires clang")
        obj = directory / "varargs.o"
        subprocess.run(
            [clang, "-O2", "-x", "ir", "-", "-c", "-o", str(obj)],
            input=_source(),
            text=True,
            check=True,
            capture_output=True,
        )
    else:
        module = parse(StringIO(_source()))
        assert module is not None
        output = StringIO()
        for number, function in enumerate(module.functions):
            if function.basic_blocks:
                cg_function(x86_context(output, {}), function, number)
        obj = directory / "varargs.s"
        obj.write_text(output.getvalue(), encoding="utf-8")
    subprocess.run(
        [cc, "-O2", str(harness), str(obj), "-o", str(executable)],
        check=True,
        capture_output=True,
    )
    return executable


@pytest.mark.parametrize("case", range(5))
def test_varargs_execution(varargs_executable: Path, case: int) -> None:
    subprocess.run([str(varargs_executable), str(case)], check=True, timeout=10)


def test_varargs_mir_roundtrip() -> None:
    module = parse(StringIO(_source()))
    assert module is not None
    for function in module.functions:
        if not function.basic_blocks:
            continue
        output = StringIO()
        print_function(
            print_context(output),
            lower_to_x86(function, x86_policy(function)),
        )
        text = output.getvalue()
        parsed = parse_mir_fragment(StringIO(text))
        reprinted = StringIO()
        print_function(print_context(reprinted), parsed[0])
        assert reprinted.getvalue() == text


@pytest.mark.parametrize("ty", ["half", "i128", "{i64, i64}"])
def test_unsupported_va_arg_type(ty: str) -> None:
    module = parse(
        StringIO(f"""
        define void @unsupported(ptr %ap) {{
            %value = va_arg ptr %ap, {ty}
            ret void
        }}
    """)
    )
    assert module is not None
    # An i128 va_arg stops at wide integer lowering, which runs first.
    with pytest.raises(
        ValueError,
        match=r"va_arg currently supports only|wide integer operation va_arg on i128",
    ):
        llvm_function = module.functions[0]
        lower_to_x86(llvm_function, x86_policy(llvm_function))


def test_va_start_requires_variadic_function() -> None:
    module = parse(
        StringIO("""
        declare void @llvm.va_start.p0(ptr)
        define void @invalid(ptr %ap) {
            call void @llvm.va_start.p0(ptr %ap)
            ret void
        }
    """)
    )
    assert module is not None
    with pytest.raises(ValueError, match="va_start requires a variadic function"):
        llvm_function = module.functions[-1]
        lower_to_x86(llvm_function, x86_policy(llvm_function))


@pytest.mark.parametrize("suffix", ["", ".p0"])
def test_legacy_and_overloaded_intrinsics(suffix: str) -> None:
    source = SOURCE.replace(".p0", suffix)
    module = parse(StringIO(source))
    assert module is not None
    for number, function in enumerate(module.functions):
        if function.basic_blocks:
            cg_function(x86_context(StringIO(), {}), function, number)


@pytest.mark.parametrize(
    "name,result,parameters,arguments",
    [
        ("llvm.va_start.p0", "i32", "ptr", "ptr %ap"),
        ("llvm.va_start.p0", "void", "", ""),
        ("llvm.va_start.p0", "void", "ptr, ptr", "ptr %ap, ptr %ap"),
        ("llvm.va_start.p0.extra", "void", "ptr", "ptr %ap"),
        ("llvm.va_copy.p0", "i32", "ptr, ptr", "ptr %ap, ptr %ap"),
        ("llvm.va_copy.p0", "void", "ptr", "ptr %ap"),
        ("llvm.va_copy.p1", "void", "ptr, ptr", "ptr %ap, ptr %ap"),
    ],
)
def test_malformed_intrinsic(
    name: str, result: str, parameters: str, arguments: str
) -> None:
    module = parse(
        StringIO(f"""
        declare {result} @{name}({parameters})
        define void @invalid(ptr %ap, ...) {{
            call {result} @{name}({arguments})
            ret void
        }}
    """)
    )
    assert module is not None
    with pytest.raises(ValueError, match="Invalid vararg intrinsic"):
        llvm_function = module.functions[-1]
        lower_to_x86(llvm_function, x86_policy(llvm_function))


@pytest.mark.parametrize(
    "instruction",
    [
        "%value = va_arg ptr addrspace(1) %ap, i64",
        "call void @llvm.va_copy.p0(ptr addrspace(1) %ap, ptr addrspace(1) %ap)",
        "call void @llvm.va_start.p0(ptr addrspace(1) %ap)",
    ],
)
def test_nondefault_address_space(instruction: str) -> None:
    module = parse(
        StringIO(f"""
        declare void @llvm.va_copy.p0(ptr addrspace(1), ptr addrspace(1))
        declare void @llvm.va_start.p0(ptr addrspace(1))
        define void @invalid(ptr addrspace(1) %ap, ...) {{
            {instruction}
            ret void
        }}
    """)
    )
    assert module is not None
    with pytest.raises(ValueError, match="address space zero"):
        llvm_function = module.functions[-1]
        lower_to_x86(llvm_function, x86_policy(llvm_function))
