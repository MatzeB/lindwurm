#!/usr/bin/env python3
"""Compare conservative inalloca provenance acceptance with LLVM opt.

Build examples/llvm_roundtrip first. Variadic wrong-index discrepancies are
covered separately in llvm_inalloca.rs and doc/llvm_bugs.md (LLVM-007); this
matrix deliberately avoids crashing affected LLVM verifiers.
"""
from __future__ import annotations

import argparse
import subprocess
import tempfile
from pathlib import Path


def cases(root: Path) -> list[tuple[str, str, bool]]:
    result = [("fixture", (root / "tests/fixtures/inalloca_provenance.ll").read_text(), True)]
    for marked in [False, True]:
        for name, expression, traces in [
            ("direct", "", True),
            ("cast", "%p = bitcast ptr %a to ptr", True),
            ("inbounds", "%p = getelementptr inbounds i8, ptr %a, i64 %i", True),
            ("zero-barrier", "%p = getelementptr i8, ptr %a, i64 0", False),
            ("returned", "%p = call ptr @id(ptr %a)", True),
            ("unknown-return", "%p = call ptr @unknown(ptr %a)", False),
            ("freeze", "%p = freeze ptr %a", False),
            ("select", "%p = select i1 %c, ptr %a, ptr null", False),
        ]:
            marker = "inalloca " if marked else ""
            value = "%p" if expression else "%a"
            source = f"""declare void @take(ptr inalloca(i8))
declare ptr @id(ptr returned)
declare ptr @unknown(ptr)
define void @f(i64 %i, i1 %c) {{
  %a = alloca {marker}i8
  {expression}
  call void @take(ptr {value})
  ret void
}}
"""
            result.append((f"{name}-{'marked' if marked else 'ordinary'}", source, marked or not traces))
    for name, value in [
        ("argument", "%p"),
        ("null", "null"),
        ("global", "@g"),
    ]:
        source = f"@g = global i8 0\ndeclare void @take(ptr inalloca(i8))\ndefine void @f(ptr %p) {{\n call void @take(ptr {value})\n ret void }}\n"
        result.append((name, source, True))
    for marked in [False, True]:
        marker = "inalloca " if marked else ""
        source = f"define void @f(ptr %fn) {{ %a = alloca {marker}i8\n call void %fn(ptr inalloca(i8) %a)\n ret void }}\n"
        result.append((f"indirect-{marked}", source, marked))
        source = f"""declare void @take(ptr inalloca(i8))
declare i32 @personality(...)
define void @f() personality ptr @personality {{
  %a = alloca {marker}i8
  invoke void @take(ptr %a) to label %normal unwind label %exception
normal:
  ret void
exception:
  %lp = landingpad {{ ptr, i32 }} cleanup
  resume {{ ptr, i32 }} %lp
}}
"""
        result.append((f"invoke-{marked}", source, marked))
    return result


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--opt", default="opt")
    parser.add_argument("--rust-binary", type=Path, default=Path("target/debug/examples/llvm_roundtrip"))
    args = parser.parse_args()
    binary = args.rust_binary.resolve(strict=True)
    root = Path(__file__).resolve().parent.parent
    failures = 0
    inputs = cases(root)
    with tempfile.TemporaryDirectory(prefix="llparse-inalloca-") as directory:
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
    print(version.strip())
    print(f"matching inalloca acceptance: {len(inputs) - failures}/{len(inputs)}")
    return int(bool(failures))


if __name__ == "__main__":
    raise SystemExit(main())
