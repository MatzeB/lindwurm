#!/usr/bin/env python3
"""Compare preallocated call/frame acceptance with LLVM opt.

Build examples/llvm_roundtrip first. These cases exercise call/bundle relations,
not the complete preallocation intrinsic protocol or target code generation.
"""
from __future__ import annotations

import argparse
import subprocess
import tempfile
from pathlib import Path


def cases(root: Path) -> list[tuple[str, str, bool]]:
    fixture = (root / "tests/fixtures/preallocated_frame.ll").read_text()
    result = [("inherited", fixture, True)]
    for name, old, new in [
        ("missing-bundle", ' [ "preallocated"(token %setup) ]', ""),
        ("wrong-count", "i32 1)", "i32 2)"),
        ("zero-count", "i32 1)", "i32 0)"),
        ("undef-count", "i32 1)", "i32 undef)"),
        ("no-parameters", "ptr preallocated(i32), ptr", "ptr, ptr"),
    ]:
        result.append((name, fixture.replace(old, new), False))
    for tail in ["", "tail ", "notail ", "musttail "]:
        for bundled in [False, True]:
            bundle = ' ["preallocated"(token %s)]' if bundled else ""
            source = f"""declare token @llvm.call.preallocated.setup(i32)
declare void @take(ptr preallocated(i32))
define void @f(ptr preallocated(i32) %p) {{
  %s = call token @llvm.call.preallocated.setup(i32 1)
  {tail}call void @take(ptr preallocated(i32) %p){bundle}
  ret void
}}
"""
            result.append((f"{tail.strip() or 'ordinary'}-bundle-{bundled}", source, bundled != (tail == "musttail ")))
    for indirect in [False, True]:
        target = "%fn" if indirect else "@take"
        source = f"""declare token @llvm.call.preallocated.setup(i32)
declare void @take(ptr)
define void @f(ptr %p, ptr %fn) {{
  %s = call token @llvm.call.preallocated.setup(i32 1)
  call void {target}(ptr preallocated(i32) %p) ["preallocated"(token %s)]
  ret void
}}
"""
        result.append((f"explicit-indirect-{indirect}", source, True))
        result.append((f"explicit-missing-{indirect}", source.replace(' ["preallocated"(token %s)]', ""), False))
    duplicate = fixture.replace('  ret void', '  call void @take(ptr %p, ptr %p) [ "preallocated"(token %setup) ]\n  ret void').replace('  uselistorder ptr %p, { 1, 0 }\n', '')
    result.append(("shared-frame", duplicate, False))
    invoke = fixture.replace('define void @f(ptr %p, ptr %fn) {', 'declare i32 @personality(...)\ndefine void @f(ptr %p, ptr %fn) personality ptr @personality {').replace('call void @take', 'invoke void @take').replace(' [ "preallocated"(token %setup) ]', ' [ "preallocated"(token %setup) ] to label %normal unwind label %exception').replace('  ret void\n', 'normal:\n  ret void\nexception:\n  %lp = landingpad { ptr, i32 } cleanup\n  resume { ptr, i32 } %lp\n')
    result.append(("invoke", invoke, True))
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
    with tempfile.TemporaryDirectory(prefix="llparse-preallocated-") as directory:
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
    print(f"matching preallocated acceptance: {len(inputs) - failures}/{len(inputs)}")
    return int(bool(failures))


if __name__ == "__main__":
    raise SystemExit(main())
