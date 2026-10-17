#!/usr/bin/env python3
"""Compare LLVM's special function/call type boundaries, preserving varargs.

This tests token, metadata and x86_amx placement, not intrinsic catalogs or
lowering. All inputs use current textual syntax; LLVM syntax errors fail the
comparison rather than count as successful semantic rejections.
"""
from __future__ import annotations
import argparse
import subprocess
import tempfile
from pathlib import Path


def cases():
    result = []
    for ty, literal in [("metadata", "!0"), ("token", "none"), ("x86_amx", "undef")]:
        suffix = "\n!0 = !{}\n" if ty == "metadata" else "\n"
        for name in ["ordinary", "llvm.unknown"]:
            intrinsic = name.startswith("llvm.")
            result.append((f"{name}-parameter-{ty}", f"declare void @{name}({ty})\n", intrinsic))
            if ty != "metadata":
                result.append((f"{name}-return-{ty}", f"declare {ty} @{name}()\n", intrinsic))
            result.append((f"{name}-fixed-call-{ty}", f"declare void @{name}({ty})\ndefine void @f() {{ call void @{name}({ty} {literal})\n ret void }}" + suffix, intrinsic))
            result.append((f"{name}-vararg-call-{ty}", f"declare void @{name}(...)\ndefine void @f() {{ call void (...) @{name}({ty} {literal})\n ret void }}" + suffix, True))
        result.append((f"indirect-parameter-{ty}", f"define void @f(ptr %fp) {{ call void %fp({ty} {literal})\n ret void }}" + suffix, ty == "x86_amx"))
        result.append((f"mismatched-parameter-{ty}", f"declare void @ordinary()\ndefine void @f() {{ call void @ordinary({ty} {literal})\n ret void }}" + suffix, ty == "x86_amx"))
        if ty != "metadata":
            result.append((f"indirect-return-{ty}", f"define void @f(ptr %fp) {{ %r = call {ty} %fp()\n ret void }}\n", False))
            result.append((f"mismatched-return-{ty}", f"declare void @ordinary()\ndefine void @f() {{ %r = call {ty} @ordinary()\n ret void }}\n", False))
    for ty in ["token", "x86_amx"]:
        for label, callee in [
            ("zero-gep", "getelementptr (i8, ptr @llvm.unknown, i64 0)"),
            ("cancelled-casts", "addrspacecast (ptr addrspace(1) addrspacecast (ptr @llvm.unknown to ptr addrspace(1)) to ptr)"),
        ]:
            result.append((f"{label}-return-{ty}", f"declare {ty} @llvm.unknown()\ndefine void @f() {{ %r = call {ty} {callee}()\n ret void }}\n", True))
    return result


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--opt", default="opt")
    parser.add_argument("--rust-binary", type=Path, required=True)
    args = parser.parse_args()
    binary = args.rust_binary.resolve(strict=True)
    failures = 0
    inputs = cases()
    with tempfile.TemporaryDirectory(prefix="llparse-special-types-") as directory:
        for name, source, expected in inputs:
            path = Path(directory) / f"{name}.ll"
            path.write_text(source)
            llvm = subprocess.run([args.opt, "-passes=verify", "-disable-output", str(path)], capture_output=True, text=True, timeout=30)
            rust = subprocess.run([str(binary), str(path)], capture_output=True, text=True, timeout=30)
            syntax_error = llvm.returncode and "input module is broken" not in llvm.stderr
            unexpected_failure = llvm.returncode not in (0, 1) or rust.returncode not in (0, 1)
            semantic_rust_error = any(kind in rust.stderr for kind in ("InvalidType", "InvalidCall", "InvalidIntrinsicUse"))
            if unexpected_failure or (not expected and not semantic_rust_error) or syntax_error or (llvm.returncode == 0, rust.returncode == 0) != (expected, expected):
                failures += 1
                print(f"mismatch: {name} expected={expected}, LLVM={llvm.returncode}, Rust={rust.returncode}\n{source}\n{llvm.stderr}\n{rust.stderr}")
    print(subprocess.run([args.opt,"--version"],capture_output=True,text=True,check=True).stdout.strip())
    print(f"matching special function/call types: {len(inputs)-failures}/{len(inputs)}")
    return int(bool(failures))


if __name__ == "__main__":
    raise SystemExit(main())
