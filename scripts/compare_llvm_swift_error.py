#!/usr/bin/env python3
"""Compare native swifterror acceptance and verified roundtrips with LLVM opt.

Build examples/llvm_roundtrip first. Pass --opt explicitly when LLVM tools are
not on PATH. This checks verifier acceptance, not target machine-code lowering.
"""
from __future__ import annotations

import argparse
import subprocess
import tempfile
from pathlib import Path


def cases(root: Path) -> list[tuple[str, str, bool]]:
    result = [(name, (root / "tests/fixtures" / file).read_text(), True) for name, file in [
        ("storage", "swift_error.ll"), ("escaping-loop", "swift_error_lcssa.ll"),
    ]]
    for name, operation in [
        ("integer-storage", "%e = alloca swifterror i64"),
        ("zero-count", "%e = alloca swifterror ptr, i64 0"),
        ("array-count", "%e = alloca swifterror ptr, i64 2"),
        ("dynamic-count", "%e = alloca swifterror ptr, i64 %n"),
    ]:
        result.append((name, f"define void @f(i64 %n) {{ {operation}\n ret void }}\n", False))
    for name, usage in [
        ("store-escape", "store ptr %e, ptr %p"),
        ("compare-escape", "%x = icmp eq ptr %e, null"),
        ("gep-escape", "%x = getelementptr i8, ptr %e, i64 0"),
        ("freeze-escape", "%x = freeze ptr %e"),
        ("cast-escape", "%x = bitcast ptr %e to ptr"),
        ("unmarked-call", "call void @plain(ptr %e)"),
        ("inherited-origin", "call void @take(ptr %p)"),
        ("explicit-origin", "call void @plain(ptr swifterror %p)"),
    ]:
        source = f"declare void @plain(ptr)\ndeclare void @take(ptr swifterror)\ndefine void @f(ptr %p) {{ %e = alloca swifterror ptr\n {usage}\n ret void }}\n"
        result.append((name, source, False))
    result.extend([
        ("return-escape", "define ptr @f(ptr swifterror %e) { ret ptr %e }\n", False),
        ("self-store", "define void @f() { %e = alloca swifterror ptr\n store ptr %e, ptr %e\n ret void }\n", True),
        ("boolean-one", "define void @f() { %e = alloca swifterror ptr, i1 true\n ret void }\n", True),
        ("combined-markers", "define void @f() { %e = alloca inalloca swifterror ptr\n ret void }\n", True),
        ("combined-integer", "define void @f() { %e = alloca inalloca swifterror i64\n ret void }\n", False),
        ("combined-array", "define void @f() { %e = alloca inalloca swifterror ptr, i32 2\n ret void }\n", False),
        ("indirect-call", "define void @f(ptr %fn, ptr swifterror %e) { call void %fn(ptr swifterror %e)\n ret void }\n", True),
        ("different-prototype", "declare void @take(ptr swifterror)\ndefine void @f(ptr %p) { %x = call i32 @take(ptr %p)\n ret void }\n", True),
        ("variadic-attribute", "declare void @variadic(...)\ndefine void @f(ptr %p) { call void (...) @variadic(ptr swifterror %p)\n ret void }\n", True),
        ("invoke", "declare void @take(ptr swifterror)\ndeclare i32 @personality(...)\ndefine void @f(ptr swifterror %e) personality ptr @personality {\n invoke void @take(ptr %e) to label %normal unwind label %exception\nnormal: ret void\nexception: %lp = landingpad { ptr, i32 } cleanup\n resume { ptr, i32 } %lp\n}\n", True),
    ])
    for marked in [False, True]:
        attribute = "swifterror " if marked else ""
        source = f'define void @f(ptr {attribute}%e) {{\n callbr void asm sideeffect "", "r,!i"(ptr {attribute}%e) to label %normal [label %indirect]\nnormal: ret void\nindirect: ret void\n}}\n'
        result.append(("callbr-swift" if marked else "callbr-ordinary", source, not marked))
    return result


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--opt", default="opt")
    parser.add_argument("--rust-binary", type=Path, default=Path("target/debug/examples/llvm_roundtrip"))
    args = parser.parse_args()
    binary = args.rust_binary.resolve(strict=True)
    root = Path(__file__).resolve().parent.parent
    failures = 0
    with tempfile.TemporaryDirectory(prefix="llparse-swift-error-") as directory:
        inputs = cases(root)
        for name, source, expected in inputs:
            path = Path(directory) / f"{name}.ll"
            path.write_text(source)
            llvm = subprocess.run([args.opt, "-passes=verify", "-disable-output", str(path)], capture_output=True, text=True, timeout=30)
            rust = subprocess.run([str(binary), str(path)], capture_output=True, text=True, timeout=30)
            decisions = (llvm.returncode == 0, rust.returncode == 0)
            if decisions != (expected, expected):
                failures += 1
                print(f"{name}: expected={expected}, LLVM={decisions[0]}, Rust={decisions[1]}")
                print(source, llvm.stderr, rust.stderr, sep="\n")
    version = subprocess.run([args.opt, "--version"], capture_output=True, text=True, check=True).stdout
    print(version.splitlines()[1].strip())
    print(f"matching swifterror acceptance: {len(inputs) - failures}/{len(inputs)}")
    return int(bool(failures))


if __name__ == "__main__":
    raise SystemExit(main())
