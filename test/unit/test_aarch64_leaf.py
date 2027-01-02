"""Run integer leaves through the shared compile flow, including MIR resume."""

from __future__ import annotations

import re
import subprocess
import sys
from io import StringIO
from pathlib import Path
from unittest.mock import patch

import pytest

from aarch64.driver import AARCH64_DRIVER
from aarch64.isel.boundary import vector_breakdown
from aarch64.passes import AArch64Options
from llvm_ir.types import (
    IntegerType,
    PointerType,
    Type,
    VectorType,
    typ_double,
    typ_float,
)
from llvm_parse.parser import parse
from mir.targets import resolve_target
from passes.driver import CGContext, cg_function
from passes.refusal import RefusedInputError


def compile_leaf(body: str, triple: str = "aarch64-unknown-linux-gnu") -> str:
    module = parse(
        StringIO(f'target triple = "{triple}"\n{body}\n'), resolve_target=resolve_target
    )
    assert module is not None
    out = StringIO()
    ctx = CGContext(
        out,
        {},
        target=AARCH64_DRIVER,
        options=AArch64Options(check_regalloc=True),
        verify_each=True,
        reparse_after=("all",),
        check_reparse=True,
    )
    cg_function(ctx, module.functions[0], 0)
    return out.getvalue()


def test_ptrtoaddr_address_space() -> None:
    with pytest.raises(RefusedInputError, match=r"ptr addrspace\(270\)"):
        compile_leaf("""define i32 @address(ptr addrspace(270) %p) {
  %v = ptrtoaddr ptr addrspace(270) %p to i32
  ret i32 %v
}""")


@pytest.mark.parametrize(("bits", "reg"), [(32, "w"), (64, "x")])
@pytest.mark.parametrize(
    ("triple", "prefix"), [("aarch64-linux-gnu", ""), ("arm64-apple-macosx14.0.0", "_")]
)
def test_add(bits: int, reg: str, triple: str, prefix: str) -> None:
    body = """define iN @sum(iN %a, iN %b) {
  %s = add iN %a, %b
  ret iN %s
}"""
    text = compile_leaf(body.replace("iN", f"i{bits}"), triple)
    assert (
        f"{prefix}sum:\n\t.cfi_startproc\n\tadd\t{reg}0, {reg}0, {reg}1\n\tret\n"
        in text
    )
    assert (".size" in text) == (prefix == "")


def test_return_copy() -> None:
    text = compile_leaf("define i32 @second(i32 %a, i32 %b) {\n  ret i32 %b\n}")
    assert "\tmov\tw0, w1\n\tret\n" in text


@pytest.mark.parametrize("typ", ["bfloat", "<4 x half>"])
def test_unsupported_type(typ: str) -> None:
    with pytest.raises(RefusedInputError, match=f"@f: .*{typ}"):
        compile_leaf(f"define {typ} @f({typ} %x) {{\n  ret {typ} %x\n}}")


def test_unsupported_operation() -> None:
    with pytest.raises(RefusedInputError, match=r"@f: .*atomic"):
        compile_leaf("""define i32 @f(ptr %p) {
  %r = load atomic i32, ptr %p acquire, align 2
  ret i32 %r
}""")


@pytest.mark.parametrize(
    ("body", "message"),
    [
        (
            "atomicrmw add ptr %p, i128 1 seq_cst, align 16",
            "unsupported AArch64 atomicrmw add i128",
        ),
        (
            "atomicrmw add ptr %p, i32 1 seq_cst, align 2",
            "unsupported AArch64 unaligned atomic atomic_rmw",
        ),
        (
            "cmpxchg ptr %p, i128 0, i128 1 seq_cst seq_cst, align 16",
            "unsupported AArch64 cmpxchg i128",
        ),
    ],
)
def test_unsupported_atomic(body: str, message: str) -> None:
    with pytest.raises(RefusedInputError, match=f"@f: {message}"):
        compile_leaf(f"define void @f(ptr %p) {{\n  %r = {body}\n  ret void\n}}")


def test_atomic_without_lse() -> None:
    """llc makes loops of exclusive accesses or calls helpers then."""
    with pytest.raises(
        RefusedInputError, match="@f: AArch64 atomicrmw or i32 needs LSE"
    ):
        compile_leaf(
            "define void @f(ptr %p) #0 {\n"
            "  %r = atomicrmw or ptr %p, i32 1 monotonic, align 4\n"
            "  ret void\n}\n"
            'attributes #0 = { "target-cpu"="cortex-a53" }'
        )


def test_jump_table_reparsed() -> None:
    """Every pass's MIR, with the table of its dispatch, reads back."""
    cases = "".join(f"    i32 {k}, label %c{k}\n" for k in range(10))
    blocks = "".join(f"c{k}:\n  ret i32 {k * 3 + 1}\n" for k in range(10))
    asm = compile_leaf(
        f"define i32 @f(i32 %x) {{\n  switch i32 %x, label %d [\n{cases}  ]\n"
        f"{blocks}d:\n  ret i32 0\n}}"
    )
    assert "adr\tx" in asm
    assert ".word\t.LBB0_" in asm


def test_no_split_volatile_load() -> None:
    with pytest.raises(RefusedInputError, match="@f: cannot split volatile i24 load"):
        compile_leaf("""define i24 @f(ptr %p) {
  %r = load volatile i24, ptr %p, align 1
  ret i24 %r
}""")


def test_no_split_atomic_store() -> None:
    with pytest.raises(RefusedInputError, match="@f: cannot split atomic i40 store"):
        compile_leaf("""define void @f(ptr %p, i40 %v) {
  store atomic i40 %v, ptr %p release, align 8
  ret void
}""")


@pytest.mark.parametrize(
    ("kind", "body"),
    [
        ("load", "%r = load atomic i128, ptr %p unordered, align 16"),
        ("store", "store atomic i128 0, ptr %p seq_cst, align 16"),
    ],
)
def test_no_wide_atomic_access(kind: str, body: str) -> None:
    """llc pairs exclusive accesses or, with LSE2, uses LDP and STP; wide
    integer lowering must not split such an access into words."""
    with pytest.raises(
        RefusedInputError, match=f"@f: unsupported AArch64 atomic {kind} i128"
    ):
        compile_leaf(f"define void @f(ptr %p) {{\n  {body}\n  ret void\n}}")


def test_min_legal_vector_width_ignored() -> None:
    """Only llc's x86 backend reads it; x86 IR retargeted to AArch64 keeps
    it and compiles as without it."""
    body = "define i32 @f(i32 %a) {attributes} {{\n  ret i32 %a\n}}\n"
    plain = compile_leaf(body.format(attributes=""))
    marked = compile_leaf(
        body.format(attributes="#0")
        + 'attributes #0 = { "min-legal-vector-width"="512" }'
    )
    assert marked == plain


def test_no_va_arg_quad() -> None:
    """llc cannot select `va_arg` of fp128 on AArch64; Clang expands it."""
    with pytest.raises(RefusedInputError, match="@f: unsupported AArch64 va_arg fp128"):
        compile_leaf("""define fp128 @f(ptr %ap) {
  %v = va_arg ptr %ap, fp128
  ret fp128 %v
}""")


def test_musttail_jumps() -> None:
    assert "\tb\tf\n" in compile_leaf("""define i32 @f(i32 %v) {
  %r = musttail call i32 @f(i32 %v)
  ret i32 %r
}""")


def test_fast_tls_wrapper_call_stays_refused() -> None:
    # Not a tail jump either: cxx_fast_tlscc keeps more registers than C.
    with pytest.raises(RefusedInputError, match=r"@w: unsupported call"):
        compile_leaf(
            """define cxx_fast_tlscc ptr @w() {
  %r = tail call ptr @init()
  ret ptr %r
}
declare ptr @init()""",
            "arm64-apple-macosx14.0.0",
        )


def test_musttail_on_the_stack_refused() -> None:
    # Stack arguments would have to go to the incoming area.
    with pytest.raises(RefusedInputError, match=r"@f: .*musttail.*stack"):
        compile_leaf("""define i32 @f(i32 %a, i32 %b, i32 %c, i32 %d, i32 %e,
                       i32 %f, i32 %g, i32 %h, i32 %i) {
  %r = musttail call i32 @f(i32 %a, i32 %b, i32 %c, i32 %d, i32 %e,
                            i32 %f, i32 %g, i32 %h, i32 %i)
  ret i32 %r
}""")


def test_swift_refused() -> None:
    with pytest.raises(RefusedInputError, match=r"@f: .*swiftcc"):
        compile_leaf("define swiftcc i64 @f(i64 %x) { ret i64 %x }")


def test_variadic_musttail_refused() -> None:
    # The unnamed registers would have to be forwarded to the callee.
    with pytest.raises(RefusedInputError, match=r"@f: .*musttail"):
        compile_leaf("""define void @f(i32 %v, ...) {
  musttail call void (i32, ...) @f(i32 %v, ...)
  ret void
}""")


def test_half_needs_fp16() -> None:
    with pytest.raises(RefusedInputError, match=r"@var: AArch64 half needs FP16"):
        compile_leaf(
            'define void @var(half %d, ...) "target-cpu"="cortex-a53" { ret void }'
        )


@pytest.mark.parametrize(
    ("body", "message"),
    [
        ("define void @f({ bfloat, bfloat } %x) { ret void }", "ABI type bfloat"),
        ("define void @f([2 x <4 x half>] %x) { ret void }", r"<4 x half>"),
        (
            "define void @f(ptr %p) {\n  store bfloat 0xR3F80, ptr %p\n  ret void\n}",
            "bfloat",
        ),
        (
            "define double @f(ptr %p) noimplicitfloat {\n"
            "  %x = load double, ptr %p\n  ret double %x\n}",
            "float values without FP registers",
        ),
        (
            'define float @f(ptr %p) "target-features"="-fp-armv8" {\n'
            "  %x = load float, ptr %p\n  ret float %x\n}",
            "float values without FP registers",
        ),
        ("define double @f(double %x) strictfp { ret double %x }", "strictfp"),
    ],
)
def test_float_refusals(body: str, message: str) -> None:
    with pytest.raises(RefusedInputError, match=f"@f: .*{message}"):
        compile_leaf(body)


def test_non_variadic_va_start_refused() -> None:
    with pytest.raises(RefusedInputError, match=r"@var: .*va_start"):
        compile_leaf("""define void @var(ptr %p) {
  call void @llvm.va_start.p0(ptr %p)
  ret void
}
declare void @llvm.va_start.p0(ptr)""")


def test_va_start_after_speculatable_call() -> None:
    asm = compile_leaf("""define i32 @spec(ptr %p, ...) {
  %v = call i32 @work() speculatable nounwind willreturn memory(none)
  call void @llvm.va_start.p0(ptr %p)
  ret i32 %v
}
declare i32 @work() speculatable nounwind willreturn memory(none)
declare void @llvm.va_start.p0(ptr)""")
    assert asm.index("q6, q7") < asm.index("bl\twork")


def test_stack_argument_without_local_frame() -> None:
    args = ", ".join(f"i32 %a{n}" for n in range(9))
    asm = compile_leaf(f"define i32 @f({args}) {{\n  ret i32 %a8\n}}")
    assert "ldr\tw0, [sp]" in asm
    assert "sub\tsp" not in asm


@pytest.mark.parametrize("script", ["cg_test.py", "llpc_backend.py"])
def test_driver_selects_aarch64(script: str, tmp_path: Path) -> None:
    """Accepting the triple must never let the default x86 pipeline run."""
    source = tmp_path / "sum.ll"
    source.write_text(
        """target triple = "aarch64-unknown-linux-gnu"
define i64 @sum(i64 %a, i64 %b) {
  %s = add i64 %a, %b
  ret i64 %s
}
"""
    )
    output = tmp_path / "sum.s"
    driver = Path(__file__).resolve().parents[2] / script
    subprocess.run([sys.executable, driver, source, "-o", output], check=True)
    assert "sum:\n\t.cfi_startproc\n\tadd\tx0, x0, x1\n\tret\n" in output.read_text()


@pytest.mark.parametrize("triple", ["aarch64-linux-gnu", "arm64-apple-macosx14.0.0"])
@pytest.mark.parametrize(
    ("attrs", "cfi"),
    [
        ("", True),
        ("nounwind", False),
        ("nounwind uwtable", True),
        ("uwtable(sync)", True),
    ],
)
def test_leaf_unwind(triple: str, attrs: str, cfi: bool) -> None:
    asm = compile_leaf(f"define void @leaf() {attrs} {{\n  ret void\n}}", triple)
    assert asm.count(".cfi_startproc") == asm.count(".cfi_endproc") == int(cfi)


def test_naked_refused() -> None:
    with pytest.raises(RefusedInputError, match=r"@naked_leaf: .*naked"):
        compile_leaf("define void @naked_leaf() naked {\n  ret void\n}")


@pytest.mark.parametrize("model", ["tiny", "small", "kernel", "medium", "large"])
def test_code_model(model: str) -> None:
    number = ("tiny", "small", "kernel", "medium", "large").index(model)
    body = f"""define void @f() {{ ret void }}
!llvm.module.flags = !{{!0}}
!0 = !{{i32 1, !"Code Model", i32 {number}}}"""
    if model == "small":
        assert "\tret\n" in compile_leaf(body)
    else:
        with pytest.raises(RefusedInputError, match=f"Code Model: {model}"):
            compile_leaf(body)


@pytest.mark.parametrize(
    "flag",
    [
        "branch-target-enforcement",
        "sign-return-address",
        "sign-return-address-all",
        "guarded-control-stack",
    ],
)
def test_protection_flag(flag: str) -> None:
    body = f"""define void @f() {{ ret void }}
!llvm.module.flags = !{{!0}}
!0 = !{{i32 8, !"{flag}", i32 VALUE}}"""
    assert "\tret\n" in compile_leaf(body.replace("VALUE", "0"))
    for value in ("1", "2"):
        with pytest.raises(RefusedInputError, match=f"module flag {flag}"):
            compile_leaf(body.replace("VALUE", value))


@pytest.mark.parametrize(
    ("allocation", "attrs", "reason"),
    [
        ("i64, i64 268435456, align 32", "", "2 GiB"),
        ("i64, i64 268435456", "", "alloca size"),
    ],
)
def test_unsupported_frame(allocation: str, attrs: str, reason: str) -> None:
    with pytest.raises(RefusedInputError, match=reason):
        compile_leaf(f"""define ptr @slot(i64 %n) {attrs} {{
          %p = alloca {allocation}
          ret ptr %p
        }}""")


@pytest.mark.parametrize(
    ("triple", "prefix"),
    [("aarch64-linux-gnu", ".L"), ("arm64-apple-macosx14.0.0", "L")],
)
@pytest.mark.parametrize(
    ("cond", "inverted"),
    [
        ("icmp eq i64 %x, 0", "cbnz\tx0, "),
        ("icmp slt i64 %x, 0", "tbz\tx0, #63, "),
        ("icmp eq i64 %x, 9", "b.ne\t"),
    ],
)
def test_far_branch(triple: str, prefix: str, cond: str, inverted: str) -> None:
    body = """define i64 @far(i64 %x, i64 %yes, i64 %no) {
  %c = COND
  br i1 %c, label %a, label %b
a:
  ret i64 %yes
b:
  ret i64 %no
}"""
    with patch("aarch64.branches._body_size", side_effect=[0, 1 << 18, 2]):
        text = compile_leaf(body.replace("COND", cond), triple)
    assert (
        f"{inverted}{prefix}BB0_0_skip\n\tb\t{prefix}BB0_2\n{prefix}BB0_0_skip:" in text
    )


def test_loop_with_more_case_constants_than_registers() -> None:
    # Each case needs its own MOVZ only on one round in thirty. Keeping
    # the constants in header registers would spill the accumulator: no
    # block of the loop touches the stack, whatever the prologue saves.
    cases = range(30)
    targets = " ".join(f"i32 {n}, label %c{n}" for n in cases)
    arms = "\n".join(
        f"c{n}:\n"
        f"  %v{n} = add i64 %sum, {n + 1}\n"
        f"  store volatile i64 {100 + n}, ptr %p\n"
        "  br label %back"
        for n in cases
    )
    incoming = ", ".join(f"[ %v{n}, %c{n} ]" for n in cases)
    text = compile_leaf(f"""define i64 @cases(i32 %start, i64 %initial, ptr %p) {{
entry:
  br label %header
header:
  %index = phi i32 [ %start, %entry ], [ %next, %back ]
  %sum = phi i64 [ %initial, %entry ], [ %total, %back ]
  switch i32 %index, label %exit [ {targets} ]
{arms}
back:
  %total = phi i64 {incoming}
  %next = add i32 %index, 1
  br label %header
exit:
  ret i64 %sum
}}""")
    blocks = re.split(r"^\.LBB\w*:$", text, flags=re.MULTILINE)
    loop = [block for block in blocks[1:] if "\tret" not in block]
    assert len(loop) > 30
    assert not any("[sp" in block for block in loop)


def test_returns_twice_multipart_result() -> None:
    with pytest.raises(
        RefusedInputError, match=r"@bad: unsupported returns_twice result"
    ):
        compile_leaf("""define i64 @bad(ptr %p) {
  %pair = call { i64, i64 } @multi(ptr %p)
  %v = extractvalue { i64, i64 } %pair, 0
  ret i64 %v
}
declare { i64, i64 } @multi(ptr) returns_twice""")


@pytest.mark.parametrize(
    "option",
    [
        "-trap-unreachable",
        "-emulated-tls",
        "-stack-size-section",
        "-stack-usage-file=missing.su",
        "-use-ctors",
        "-align-loops=16",
        "--object-format=macho",
    ],
)
def test_refuse_codegen_option(option: str, tmp_path: Path) -> None:
    source = tmp_path / "input.ll"
    source.write_text(
        'target triple = "aarch64-linux-gnu"\ndefine void @f() { ret void }\n'
    )
    driver = Path(__file__).resolve().parents[2] / "cg_test.py"
    result = subprocess.run(
        [sys.executable, driver, option, source],
        cwd=tmp_path,
        capture_output=True,
        text=True,
    )
    assert result.returncode != 0
    assert option.split("=")[0] in result.stderr
    assert not result.stdout
    assert not (tmp_path / "missing.su").exists()


def test_fixed_alignment_after_stack_save() -> None:
    with pytest.raises(RefusedInputError, match="over-aligned alloca after"):
        compile_leaf("""define ptr @slot() {
  %s = call ptr @llvm.stacksave.p0()
  %slot = alloca i64, align 64
  call void @llvm.stackrestore.p0(ptr %s)
  ret ptr %slot
}
declare ptr @llvm.stacksave.p0()
declare void @llvm.stackrestore.p0(ptr)
""")


def test_stack_arguments_on_second_return() -> None:
    with pytest.raises(RefusedInputError, match="returns-twice call with stack"):
        compile_leaf("""define i32 @twice(i64 %n) {
  %p = alloca i8, i64 %n
  %r = call i32 @save(ptr %p, i64 1, i64 2, i64 3, i64 4,
                      i64 5, i64 6, i64 7, i64 8)
  ret i32 %r
}
declare i32 @save(ptr, i64, i64, i64, i64, i64, i64, i64, i64) returns_twice
""")


def test_missing_tls_symbol() -> None:
    with pytest.raises(RefusedInputError, match="@w: unsupported extern_weak TLS"):
        compile_leaf("""@w = extern_weak thread_local global i64
define ptr @get() {
  ret ptr @w
}""")


@pytest.mark.parametrize(
    ("model", "pie", "descriptor"),
    [("pic", False, True), ("pic", True, False), ("static", False, False)],
)
def test_tls_model(tmp_path: Path, model: str, pie: bool, descriptor: bool) -> None:
    source = tmp_path / "tls.ll"
    output = tmp_path / "tls.s"
    flags = (
        "!llvm.module.flags = !{!0, !1}\n"
        '!0 = !{i32 8, !"PIC Level", i32 2}\n'
        '!1 = !{i32 7, !"PIE Level", i32 2}\n'
        if pie
        else ""
    )
    source.write_text(
        """target triple = "aarch64-linux-gnu"
@local = dso_local thread_local global i32 1, align 64
@zero = thread_local global i32 0, align 32
@ext = external thread_local global i32
define i32 @sum() {
  %a = load i32, ptr @local
  %b = load i32, ptr @ext
  %sum = add i32 %a, %b
  ret i32 %sum
}
"""
        + flags
    )
    driver = Path(__file__).resolve().parents[2] / "llpc_backend.py"
    subprocess.run(
        [sys.executable, driver, f"-mrelocation-model={model}", source, "-o", output],
        check=True,
    )
    asm = output.read_text()
    assert '.tdata,"awT",@progbits\n.p2align\t6' in asm
    assert '.tbss,"awT",@nobits\n.p2align\t5' in asm
    if descriptor:
        assert asm.count(".tlsdesccall") == 2
    else:
        assert ".tlsdesccall" not in asm
        assert ":tprel_hi12:local" in asm
        assert ":gottprel:ext" in asm


@pytest.mark.parametrize(
    ("body", "message"),
    [
        ('call void asm sideeffect "", "y"(<4 x i32> zeroinitializer)', "constraint y"),
        ('call void asm sideeffect "", "x"(double 1.0)', "x needs a Q value"),
        ('call void asm sideeffect "", "w"(i8 0)', "V register operand i8"),
        ('call void asm sideeffect "", "w"(i128 0)', "V register operand i128"),
        ('call void asm sideeffect "", "{d3}"(double 1.0)', "register {d3}"),
        ('call void asm sideeffect "", "{v32}"(double 1.0)', "register {v32}"),
        ('call void asm sideeffect "${0:x}", "w"(double 1.0)', "modifier x"),
        ('call void asm sideeffect "", "r"(i128 0)', "register pair i128"),
        ('call void asm sideeffect "", "~{sp}"()', "clobber of sp"),
        ('call void asm sideeffect "", "~{x29}"()', "register x29"),
        ('call void asm sideeffect "", "{x29}"(i64 %x)', "register x29"),
        (
            '%p = alloca i8, i64 %x\n call i64 asm sideeffect "", "={x16}"()',
            "register x16",
        ),
        (
            '%p = alloca i8, i64 %x\n call void asm sideeffect "", "{x16}"(ptr %p)',
            "register x16",
        ),
        ('call void asm sideeffect inteldialect "", ""()', "inteldialect"),
        ('call void asm sideeffect "", "I"(i32 4097)', "constraint I"),
        ('call void asm sideeffect "", "K"(i32 0)', "constraint K"),
        ('call void asm sideeffect "", "M"(i32 1234567)', "constraint M"),
    ],
)
def test_asm_refusals(body: str, message: str) -> None:
    with pytest.raises(RefusedInputError, match=message):
        compile_leaf(
            f'define void @f(i64 %x) "frame-pointer"="all" {{ {body}\n ret void }}'
        )


@pytest.mark.parametrize(
    ("triple", "attrs"),
    [
        ("arm64-apple-macosx14", ""),
        ("aarch64-linux-gnu", '"target-features"="+reserve-x18"'),
    ],
)
def test_asm_reserved_x18(triple: str, attrs: str) -> None:
    with pytest.raises(RefusedInputError, match="register x18"):
        compile_leaf(
            f"define void @f() {attrs} {{ "
            'call void asm sideeffect "", "~{x18}"()\n ret void }',
            triple,
        )


def test_darwin_comdat_refused() -> None:
    with pytest.raises(RefusedInputError, match="comdat"):
        compile_leaf(
            "$same = comdat any\ndefine linkonce_odr void @same() comdat { ret void }",
            "arm64-apple-macosx14",
        )


@pytest.mark.parametrize(
    ("body", "message"),
    [
        (
            'define cxx_fast_tlscc void @f() { call void asm sideeffect "", '
            '"~{d8}"() ret void }',
            "FP clobber in cxx_fast_tlscc",
        ),
        ("define cxx_fast_tlscc void @f(i32 %x) { ret void }", "signature"),
        ("define cxx_fast_tlscc void @f(...) { ret void }", "signature"),
        ("define cxx_fast_tlscc i64 @f() { ret i64 0 }", "signature"),
        (
            "define cxx_fast_tlscc void @f() { "
            'call void asm sideeffect "", "~{x14}"()\n ret void }',
            "register x14",
        ),
        (
            "define cxx_fast_tlscc void @f() { call void @init()\n ret void }\n"
            "declare void @init()",
            "dynamic initializer",
        ),
        (
            """define cxx_fast_tlscc void @f() personality ptr @__gxx_personality_v0 {
  invoke void @init() to label %done unwind label %caught
done:
  ret void
caught:
  %ex = landingpad { ptr, i32 } cleanup
  resume { ptr, i32 } %ex
}
declare void @init()
declare i32 @__gxx_personality_v0(...)""",
            "dynamic initializer",
        ),
    ],
)
def test_cxx_fast_tls_refusals(body: str, message: str) -> None:
    with pytest.raises(RefusedInputError, match=message):
        compile_leaf(body, "arm64-apple-macosx14")


def test_cxx_fast_tls_requires_darwin() -> None:
    with pytest.raises(RefusedInputError, match="cxx_fast_tlscc"):
        compile_leaf("define cxx_fast_tlscc ptr @f() { ret ptr null }")


def test_darwin_raw_dtors(tmp_path: Path) -> None:
    source = tmp_path / "dtors.ll"
    source.write_text("""target triple = "arm64-apple-macosx14"
@llvm.global_dtors = appending global [1 x {i32, ptr, ptr}]
    [{i32, ptr, ptr} {i32 65535, ptr @finish, ptr null}]
declare void @finish()
""")
    driver = Path(__file__).resolve().parents[2] / "cg_test.py"
    result = subprocess.run(
        [sys.executable, driver, source], capture_output=True, text=True
    )
    assert result.returncode != 0
    assert result.stderr.strip() == "error: unsupported llvm.global_dtors on Mach-O"


def test_trap_function_name_is_refused() -> None:
    # llc calls the named function instead of trapping.
    with pytest.raises(RefusedInputError, match=r"@f: .*trap-func-name"):
        compile_leaf("""define void @f() {
  call void @llvm.trap() #0
  unreachable
}
declare void @llvm.trap() cold noreturn nounwind
attributes #0 = { "trap-func-name"="handler" }""")


@pytest.mark.parametrize(
    ("typ", "attribute", "linux", "darwin"),
    [
        ("[16 x i8]", "ssp", True, True),
        ("[4 x i32]", "ssp", False, True),
        ("[4 x i32]", "sspstrong", True, True),
        ("[4 x i8]", "ssp", False, False),
        ("i32", "sspreq", True, True),
    ],
)
def test_guard_threshold(typ: str, attribute: str, linux: bool, darwin: bool) -> None:
    body = f"""define void @slot() {attribute} {{
      %p = alloca {typ}
      call void @escape(ptr %p)
      ret void
    }}
    declare void @escape(ptr)
    """
    for triple, enabled in [
        ("aarch64-linux-gnu", linux),
        ("arm64-apple-macosx14", darwin),
    ]:
        text = compile_leaf(body, triple)
        assert ("__stack_chk_fail" in text) == enabled
        assert text.count("__stack_chk_guard") == (4 if enabled else 0)


def test_linux_va_arg_reads_the_stack_area() -> None:
    text = compile_leaf("""define ptr @read(ptr %ap) {
          %v = va_arg ptr %ap, ptr
          ret ptr %v
        }""")
    assert "\tadd\tx2, x1, #8\n\tstr\tx2, [x0]\n\tldr\tx0, [x1]\n" in text


def test_return_address_without_pauth() -> None:
    with pytest.raises(RefusedInputError, match=r"llvm\.returnaddress"):
        compile_leaf("""
        define ptr @pc() "target-features"="-pauth" {
          %v = call ptr @llvm.returnaddress(i32 0)
          ret ptr %v
        }
        declare ptr @llvm.returnaddress(i32 immarg)""")


def test_crc_disabled() -> None:
    with pytest.raises(RefusedInputError, match=r"@f: .*llvm.aarch64.crc32cw"):
        compile_leaf("""define i32 @f(i32 %a, i32 %b) "target-features"="-crc" {
  %c = call i32 @llvm.aarch64.crc32cw(i32 %a, i32 %b)
  ret i32 %c
}
declare i32 @llvm.aarch64.crc32cw(i32, i32)""")


def test_unknown_target_intrinsic_before_state_check() -> None:
    with pytest.raises(
        RefusedInputError,
        match=r"@f: unsupported AArch64 intrinsic llvm.aarch64.sve.and.u.nxv16i8",
    ):
        compile_leaf("""define void @f() {
  %v = call <vscale x 16 x i8> @llvm.aarch64.sve.and.u.nxv16i8(
    <vscale x 16 x i1> zeroinitializer, <vscale x 16 x i8> zeroinitializer,
    <vscale x 16 x i8> zeroinitializer)
  ret void
}
declare <vscale x 16 x i8> @llvm.aarch64.sve.and.u.nxv16i8(
  <vscale x 16 x i1>, <vscale x 16 x i8>, <vscale x 16 x i8>)
  nounwind speculatable willreturn memory(none)""")


def test_vector_minmax_skips_scalar_expansion() -> None:
    asm = compile_leaf("""define void @minimum(ptr %p) {
  %a = load <2 x i32>, ptr %p
  %v = call <2 x i32> @llvm.smin.v2i32(<2 x i32> %a, <2 x i32> zeroinitializer)
  store <2 x i32> %v, ptr %p
  ret void
}
declare <2 x i32> @llvm.smin.v2i32(<2 x i32>, <2 x i32>)""")
    assert "smin\t" in asm


@pytest.mark.parametrize(
    "cc",
    [
        "aarch64_vector_pcs",
        "aarch64_sve_vector_pcs",
        "preserve_allcc",
        "preserve_mostcc",
    ],
)
def test_unsupported_fp_preservation(cc: str) -> None:
    with pytest.raises(RefusedInputError, match=cc):
        compile_leaf(f"define {cc} void @f() {{ ret void }}")
    with pytest.raises(RefusedInputError, match=cc):
        compile_leaf(
            f"define void @f() {{ call {cc} void @g() ret void }}\n"
            f"declare {cc} void @g()"
        )


def test_asm_fp_clobber_without_fp() -> None:
    with pytest.raises(RefusedInputError, match="FP clobber without fp-armv8"):
        compile_leaf(
            'define void @f() "target-features"="-fp-armv8" { '
            'call void asm sideeffect "", "~{d8}"() ret void }'
        )


def test_fp_abnormal_paths() -> None:
    again = compile_leaf(
        """define i32 @again(ptr %buf) uwtable sspreq {
  call void asm sideeffect "", "~{v8}"()
  %r = call i32 @setjmp(ptr %buf) returns_twice
  ret i32 %r
}
declare i32 @setjmp(ptr) returns_twice"""
    )
    pad = compile_leaf(
        """define void @pad() uwtable personality ptr @__gxx_personality_v0 {
  call void asm sideeffect "", "~{q9}"()
  invoke void @work() to label %done unwind label %cleanup
cleanup:
  %e = landingpad {ptr,i32} cleanup
  resume {ptr,i32} %e
done:
  ret void
}
declare void @work()
declare i32 @__gxx_personality_v0(...)"""
    )
    assert ".cfi_offset b8" in again and "bl\tsetjmp" in again
    assert "bl\t__stack_chk_fail" in again
    assert ".cfi_offset b9" in pad and "bl\t_Unwind_Resume" in pad


@pytest.mark.parametrize("attribute", ["noimplicitfloat", '"target-features"="-neon"'])
def test_vector_copy_needs_neon(attribute: str) -> None:
    with pytest.raises(
        RefusedInputError, match="unsupported AArch64 load type <16 x i8>"
    ):
        compile_leaf(
            f"""define void @copy(ptr %d, ptr %s) {attribute} {{
  %v = load <16 x i8>, ptr %s, align 1
  store <16 x i8> %v, ptr %d, align 1
  ret void
}}"""
        )


@pytest.mark.parametrize(
    ("intrinsic", "result", "args", "inputs"),
    [
        (
            "llvm.aarch64.neon.ld2.v16i8.p0",
            "{ <16 x i8>, <16 x i8> }",
            "ptr",
            "ptr %p",
        ),
        (
            "llvm.aarch64.neon.tbl2.v16i8",
            "<16 x i8>",
            "<16 x i8>, <16 x i8>, <16 x i8>",
            ", ".join(["<16 x i8> zeroinitializer"] * 3),
        ),
    ],
)
def test_vector_group_refusal(
    intrinsic: str, result: str, args: str, inputs: str
) -> None:
    with pytest.raises(RefusedInputError, match=re.escape(f"intrinsic {intrinsic}")):
        compile_leaf(f"""define void @group(ptr %p) {{
  %v = call {result} @{intrinsic}({inputs})
  store {result} %v, ptr %p
  ret void
}}
declare {result} @{intrinsic}({args})""")


def test_wide_compare_keeps_its_mask_reader() -> None:
    body = compile_leaf("""define i8 @packed(ptr %p) {
  %a = load <8 x i64>, ptr %p
  %c = icmp ne <8 x i64> %a, zeroinitializer
  %r = bitcast <8 x i1> %c to i8
  ret i8 %r
}""")
    assert body.count("\tcmtst\t") == 4
    assert body.count("\tuzp1\t") == 3
    assert "\taddv\t" in body


def test_odd_mask_padded_with_false_lane() -> None:
    # The lane that pads three to four is cleared before the bits are
    # weighted and added, whatever the padding of the load holds.
    asm = compile_leaf("""define i3 @packed(ptr %p) {
  %a = load <3 x i32>, ptr %p
  %c = icmp slt <3 x i32> %a, zeroinitializer
  %r = bitcast <3 x i1> %c to i3
  ret i3 %r
}""")
    # From a register of zeros: any of its lanes.
    assert re.search(r"ins\tv\d+\.s\[3\], v\d+\.s\[\d\]", asm), asm
    assert "addv\ts" in asm, asm


def test_half_vector_math_refused() -> None:
    with pytest.raises(RefusedInputError, match=r"unsupported AArch64 .*<4 x half>"):
        compile_leaf("""define void @rounded(ptr %p) {
  %x = load <4 x half>, ptr %p
  %v = call <4 x half> @llvm.floor.v4f16(<4 x half> %x)
  store <4 x half> %v, ptr %p
  ret void
}
declare <4 x half> @llvm.floor.v4f16(<4 x half>)""")


_I8, _I16, _I32, _I64 = (IntegerType(bits) for bits in (8, 16, 32, 64))
_PTR = PointerType(0)


@pytest.mark.parametrize(
    ("vector", "expected"),
    [
        (VectorType(typ_float, 4), None),
        (VectorType(typ_double, 1), None),
        (VectorType(IntegerType(1), 4), ("PROMOTE", VectorType(_I16, 4), 1)),
        (VectorType(_I8, 4), ("PROMOTE", VectorType(_I16, 4), 1)),
        (VectorType(_I16, 2), ("PROMOTE", VectorType(_I32, 2), 1)),
        (VectorType(_I8, 2), ("PROMOTE", VectorType(_I32, 2), 1)),
        (VectorType(_I32, 1), ("WIDEN", VectorType(_I32, 2), 1)),
        (VectorType(typ_float, 1), ("WIDEN", VectorType(typ_float, 2), 1)),
        (VectorType(typ_float, 3), ("WIDEN", VectorType(typ_float, 4), 1)),
        (VectorType(_I8, 6), ("WIDEN", VectorType(_I8, 8), 1)),
        (VectorType(typ_float, 8), ("SPLIT", VectorType(typ_float, 4), 2)),
        (VectorType(_I8, 32), ("SPLIT", VectorType(_I8, 16), 2)),
        (VectorType(_I8, 3), ("SCALARS", _I32, 3)),
        (VectorType(typ_double, 3), ("SCALARS", typ_double, 3)),
        (VectorType(_I64, 3), ("SCALARS", VectorType(_I64, 1), 3)),
        (VectorType(_PTR, 1), ("SCALARS", VectorType(_I64, 1), 1)),
        (VectorType(_PTR, 6), ("SCALARS", VectorType(_I64, 1), 6)),
    ],
)
def test_vector_breakdown(
    vector: VectorType, expected: tuple[str, Type, int] | None
) -> None:
    """How a vector that fills no register is passed, as llc's type
    legalization breaks it down."""
    breakdown = vector_breakdown(vector)
    if breakdown is None:
        assert expected is None
        return
    kind, part, count = breakdown
    assert (kind.name, part, count) == expected
