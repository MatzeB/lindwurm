#!/usr/bin/env python3
"""Compare intrinsic symbol uses, folded callees and invoke exceptions with opt.

Build examples/llvm_roundtrip first. This checks IR verifier acceptance, not
intrinsic lowering, the complete intrinsic signature catalog or code generation.
"""
from __future__ import annotations

import argparse
import subprocess
import tempfile
from pathlib import Path


def invoke(declaration: str, operation: str, gc: str = "") -> str:
    return declaration + '\ndeclare i32 @personality(...)\ndefine void @f() ' + gc + '''personality ptr @personality {
entry:
  ''' + operation + ''' to label %normal unwind label %exception
normal:
  ret void
exception:
  %lp = landingpad {ptr, i32} cleanup
  resume {ptr, i32} %lp
}
'''


def cases() -> list[tuple[str, str, bool]]:
    header = "declare void @llvm.donothing()\n"
    result = []
    for name, body in [
        ("direct", "@llvm.donothing"),
        ("bitcast", "bitcast (ptr @llvm.donothing to ptr)"),
        ("zero-gep", "getelementptr (i8, ptr @llvm.donothing, i64 0)"),
        ("undef-gep", "getelementptr (i8, ptr @llvm.donothing, i64 undef)"),
        ("poison-gep", "getelementptr (i8, ptr @llvm.donothing, i64 poison)"),
        ("inverse-casts", "addrspacecast (ptr addrspace(1) addrspacecast (ptr @llvm.donothing to ptr addrspace(1)) to ptr)"),
        ("cast-chain", "addrspacecast (ptr addrspace(2) addrspacecast (ptr addrspace(1) addrspacecast (ptr @llvm.donothing to ptr addrspace(1)) to ptr addrspace(2)) to ptr)"),
    ]:
        result.append((name, header + f"define void @f() {{ call void {body}()\n ret void }}\n", True))
    for name, body in [
        ("nonzero-gep", "getelementptr (i8, ptr @llvm.donothing, i64 1)"),
        ("range-gep", "getelementptr inrange(0, 1) (i8, ptr @llvm.donothing, i64 0)"),
        ("empty-stride", "getelementptr ([0 x i8], ptr @llvm.donothing, i64 1)"),
    ]:
        result.append((name, header + f"define void @f() {{ call void {body}()\n ret void }}\n", False))
    result.extend([
        ("global", header + "@address = global ptr @llvm.donothing\n", False),
        ("argument", header + "declare void @sink(ptr)\ndefine void @f() { call void @sink(ptr @llvm.donothing)\n ret void }\n", False),
        ("return", header + "define ptr @f() { ret ptr @llvm.donothing }\n", False),
        ("comparison", header + "define i1 @f(ptr %p) { %x = icmp eq ptr @llvm.donothing, %p\n ret i1 %x }\n", False),
        ("ptrtoint-global", header + "@address = global i64 ptrtoint (ptr @llvm.donothing to i64)\n", False),
        ("aggregate-global", header + "@address = global [2 x ptr] [ptr @llvm.donothing, ptr null]\n", False),
        ("unknown-global", "declare void @llvm.unknown()\n@address = global ptr @llvm.unknown\n", False),
        ("body", "define void @llvm.unknown() { ret void }\n", False),
        ("ordinary-global", "declare void @ordinary()\n@address = global ptr @ordinary\n", True),
        ("metadata", header + "!named = !{!0}\n!0 = !{ptr @llvm.donothing}\n", True),
        ("metadata-cast", header + "!named = !{!0}\n!0 = !{ptr addrspace(1) addrspacecast (ptr @llvm.donothing to ptr addrspace(1))}\n", True),
        ("metadata-gep", header + "!named = !{!0}\n!0 = !{ptr getelementptr (i8, ptr @llvm.donothing, i64 1)}\n", False),
        ("incompatible-call", header + "define i32 @f() { %x = call i32 @llvm.donothing()\n ret i32 %x }\n", False),
        ("ordinary-incompatible-call", "declare void @ordinary()\ndefine i32 @f() { %x = call i32 @ordinary()\n ret i32 %x }\n", True),
    ])
    for casted in [False, True]:
        ty = "ptr addrspace(1)" if casted else "ptr"
        suffix = "p1" if casted else "p0"
        value = "addrspacecast (ptr @llvm.donothing to ptr addrspace(1))" if casted else "@llvm.donothing"
        source = header + f"declare void @llvm.lifetime.start.{suffix}(i64 immarg, {ty})\ndefine void @f() {{ call void @llvm.lifetime.start.{suffix}(i64 1, {ty} {value})\n ret void }}\n"
        result.append((f"lifetime-cast-{casted}", source, casted))
    result.extend([
        ("invoke-donothing", invoke(header, "invoke void @llvm.donothing()"), True),
        ("invoke-statepoint", invoke("declare void @wrapped()\ndeclare token @llvm.experimental.gc.statepoint.p0(i64, i32, ptr, i32, i32, ...)", "%t = invoke token (i64, i32, ptr, i32, i32, ...) @llvm.experimental.gc.statepoint.p0(i64 0, i32 0, ptr elementtype(void ()) @wrapped, i32 0, i32 0, i32 0, i32 0)", 'gc "statepoint-example" '), True),
        ("invoke-assume", invoke("declare void @llvm.assume(i1)", "invoke void @llvm.assume(i1 true)"), False),
        ("invoke-unknown", invoke("declare void @llvm.unknown()", "invoke void @llvm.unknown()"), False),
        ("invoke-seh", invoke("declare void @llvm.seh.try.begin()", "invoke void @llvm.seh.try.begin()"), True),
        ("invoke-coro", invoke("declare void @llvm.coro.resume(ptr)", "invoke void @llvm.coro.resume(ptr null)"), True),
        ("invoke-wasm-throw", invoke("declare void @llvm.wasm.throw(i32, ptr)", "invoke void @llvm.wasm.throw(i32 0, ptr null)"), True),
        ("invoke-wasm-rethrow", invoke("declare void @llvm.wasm.rethrow()", "invoke void @llvm.wasm.rethrow()"), True),
        ("invoke-patchpoint", invoke("declare void @llvm.experimental.patchpoint.void(i64, i32, ptr, i32, ...)", "invoke void (i64, i32, ptr, i32, ...) @llvm.experimental.patchpoint.void(i64 0, i32 0, ptr null, i32 0)"), True),
    ])
    result.append(("attached-call", "declare ptr @callee()\ndeclare ptr @llvm.objc.retainAutoreleasedReturnValue(ptr)\ndefine ptr @f() { %r = call ptr @callee() [\"clang.arc.attachedcall\"(ptr @llvm.objc.retainAutoreleasedReturnValue)]\n ret ptr %r }\n", True))
    for callback in ["objc_retainAutoreleasedReturnValue", "objc_unsafeClaimAutoreleasedReturnValue", "llvm.objc.retainAutoreleasedReturnValue", "llvm.objc.unsafeClaimAutoreleasedReturnValue"]:
        for label, operand, expected in [
            ("zero-gep", f"getelementptr (i8, ptr @{callback}, i64 0)", True),
            ("bitcast", f"bitcast (ptr @{callback} to ptr)", True),
            ("inverse-casts", f"addrspacecast (ptr addrspace(1) addrspacecast (ptr @{callback} to ptr addrspace(1)) to ptr)", True),
            ("nonzero-gep", f"getelementptr (i8, ptr @{callback}, i64 1)", False),
        ]:
            source = f'declare ptr @callee()\ndeclare ptr @{callback}(ptr)\ndefine ptr @f() {{ %r = call ptr @callee() ["clang.arc.attachedcall"(ptr {operand})]\n ret ptr %r }}\n'
            result.append((f"arc-{callback}-{label}", source, expected))
    for label, bundle in [("null", '"clang.arc.attachedcall"(ptr null)'), ("empty", '"clang.arc.attachedcall"()')]:
        result.append((f"arc-{label}", f'declare ptr @callee()\ndefine ptr @f() {{ %r = call ptr @callee() [{bundle}]\n ret ptr %r }}\n', False))
    result.append(("arc-alias", 'declare ptr @callee()\ndefine ptr @objc_retainAutoreleasedReturnValue(ptr %p) { ret ptr %p }\n@alias = alias ptr (ptr), ptr @objc_retainAutoreleasedReturnValue\ndefine ptr @f() { %r = call ptr @callee() ["clang.arc.attachedcall"(ptr @alias)]\n ret ptr %r }\n', False))
    return result


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--opt", default="opt")
    parser.add_argument("--rust-binary", type=Path, default=Path("target/debug/examples/llvm_roundtrip"))
    args = parser.parse_args()
    binary = args.rust_binary.resolve(strict=True)
    inputs = cases()
    failures = 0
    with tempfile.TemporaryDirectory(prefix="llparse-intrinsic-uses-") as directory:
        for name, source, expected in inputs:
            path = Path(directory) / f"{name}.ll"
            path.write_text(source)
            llvm = subprocess.run([args.opt, "-passes=verify", "-disable-output", str(path)], capture_output=True, text=True, timeout=30)
            rust = subprocess.run([str(binary), str(path)], capture_output=True, text=True, timeout=30)
            bad_exit = llvm.returncode not in (0, 1) or rust.returncode not in (0, 1)
            llvm_syntax_error = llvm.returncode and "input module is broken" not in llvm.stderr
            rust_semantic_error = any(kind in rust.stderr for kind in ("InvalidCall", "InvalidIntrinsicUse", "InvalidPreallocated"))
            if bad_exit or llvm_syntax_error or (not expected and not rust_semantic_error) or (llvm.returncode == 0, rust.returncode == 0) != (expected, expected):
                failures += 1
                print(f"{name}: expected={expected}, LLVM={llvm.returncode}, Rust={rust.returncode}")
                print(source, llvm.stderr, rust.stderr, sep="\n")
    print(subprocess.run([args.opt, "--version"], capture_output=True, text=True, check=True).stdout.strip())
    print(f"matching intrinsic uses: {len(inputs) - failures}/{len(inputs)}")
    return int(bool(failures))


if __name__ == "__main__":
    raise SystemExit(main())
