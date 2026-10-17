#!/usr/bin/env python3
"""Compare pointer constructor identities with LLVM opt's actual printed values.

Build examples/llvm_roundtrip first. Symbolic expressions are checked as
unevaluated expressions, rather than requiring identical LLVM flag spelling.
"""
from __future__ import annotations

import argparse
import re
import subprocess
import tempfile
from pathlib import Path


def cases() -> list[tuple[str, str, str, str | None]]:
    result = []
    for inbounds in [False, True]:
        flag = "inbounds " if inbounds else ""
        for index in ["0", "undef", "poison", "trunc (i128 18446744073709551616 to i64)"]:
            result.append((f"gep-{inbounds}-{len(result)}", "ptr", f"getelementptr {flag}(i8, ptr @base, i64 {index})", "@base"))
        for base in ["null", "undef", "poison"]:
            result.append((f"base-{base}-{inbounds}", "ptr", f"getelementptr {flag}(i8, ptr {base}, i64 0)", base))
    result.extend([
        ("no-indices", "ptr", "getelementptr (i8, ptr @base)", "@base"),
        ("range-no-indices", "ptr", "getelementptr inrange(0, 1) (i8, ptr @base)", "@base"),
        ("array-zeros", "ptr", "getelementptr ([4 x i8], ptr @base, i64 0, i32 0)", "@base"),
        ("struct-zeros", "ptr", "getelementptr ({i8, i32}, ptr @base, i64 0, i32 0)", "@base"),
        ("sized-scalable-struct-zero", "ptr", "getelementptr ({<vscale x 4 x i32>}, ptr @base, i64 0)", "@base"),
        ("nonzero", "ptr", "getelementptr (i8, ptr @base, i64 1)", None),
        ("range-zero", "ptr", "getelementptr inrange(0, 1) (i8, ptr @base, i64 0)", None),
        ("empty-array-stride", "ptr", "getelementptr ([0 x i8], ptr @base, i64 1)", None),
        ("symbolic", "ptr", "getelementptr (i8, ptr @base, i64 ptrtoint (ptr @base to i64))", None),
        ("cast-forward", "ptr addrspace(1)", "addrspacecast (ptr @base to ptr addrspace(1))", None),
        ("cast-other-space", "ptr addrspace(2)", "addrspacecast (ptr addrspace(1) addrspacecast (ptr @base to ptr addrspace(1)) to ptr addrspace(2))", None),
        ("cast-vector-pair", "<2 x ptr>", "addrspacecast (<2 x ptr addrspace(1)> addrspacecast (<2 x ptr> <ptr @base, ptr @base> to <2 x ptr addrspace(1)>) to <2 x ptr>)", "<ptr @base, ptr @base>"),
    ])
    for space in [1, 42]:
        result.append((f"cast-pair-{space}", "ptr", f"addrspacecast (ptr addrspace({space}) addrspacecast (ptr @base to ptr addrspace({space})) to ptr)", "@base"))
    for flags in ["nuw", "nusw", "nusw nuw"]:
        result.append(("gep-flags-" + flags.replace(" ", "-"), "ptr", f"getelementptr {flags} (i8, ptr @base, i64 0)", "@base"))
    return result


def initializer(output: str, ty: str) -> str:
    line = next(line for line in output.splitlines() if line.startswith("@probe = global "))
    value = line.removeprefix("@probe = global ").removeprefix(ty + " ")
    return re.sub(r", align \d+$", "", value)


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--opt", default="opt")
    parser.add_argument("--rust-binary", type=Path, default=Path("target/debug/examples/llvm_roundtrip"))
    args = parser.parse_args()
    binary = args.rust_binary.resolve(strict=True)
    failures = 0
    invalid_failures = 0
    inputs = cases()
    with tempfile.TemporaryDirectory(prefix="llparse-pointer-folds-") as directory:
        for name, ty, expression, expected in inputs:
            source = f"@base = external global i8\n@probe = global {ty} {expression}\n"
            path = Path(directory) / f"{name}.ll"
            path.write_text(source)
            llvm = subprocess.run([args.opt, "-passes=verify", "-S", "-o", "-", str(path)], capture_output=True, text=True, timeout=30)
            rust = subprocess.run([str(binary), "--print", str(path)], capture_output=True, text=True, timeout=30)
            values = []
            valid = llvm.returncode == rust.returncode == 0
            if valid:
                values = [initializer(result.stdout, ty) for result in [llvm, rust]]
                valid = all(value == expected if expected is not None else value.startswith(("getelementptr", "addrspacecast")) for value in values)
            if not valid:
                failures += 1
                print(f"{name}: expected={expected!r}, values={values!r}")
                print(source, llvm.stderr, rust.stderr, sep="\n")
        invalid = [
            ("opaque-field", "%O = type opaque\n%S = type { %O }\n", "%S"),
            ("function", "", "void ()"),
            ("void", "", "void"),
        ]
        for name, definitions, ty in invalid:
            path = Path(directory) / f"invalid-{name}.ll"
            path.write_text(f"{definitions}@base = external global i8\n@probe = global ptr getelementptr ({ty}, ptr @base, i64 0)\n")
            llvm = subprocess.run([args.opt, "-passes=verify", "-disable-output", str(path)], capture_output=True, text=True, timeout=30)
            rust = subprocess.run([str(binary), str(path)], capture_output=True, text=True, timeout=30)
            if llvm.returncode == 0 or rust.returncode == 0:
                invalid_failures += 1
                print(f"invalid-{name}: LLVM={llvm.returncode}, Rust={rust.returncode}")
                print(llvm.stderr, rust.stderr, sep="\n")
    print(subprocess.run([args.opt, "--version"], capture_output=True, text=True, check=True).stdout.strip())
    print(f"matching pointer constructor folds: {len(inputs) - failures}/{len(inputs)}")
    print(f"matching invalid source rejections: {len(invalid) - invalid_failures}/{len(invalid)}")
    return int(bool(failures or invalid_failures))


if __name__ == "__main__":
    raise SystemExit(main())
