#!/usr/bin/env python3
"""Compare extended hexadecimal float word placement against Clang's IR reader.

Build examples/llvm_roundtrip first. Exercises every accepted payload length for
0xK, 0xL and 0xM without depending on Rust reader/printer agreement alone.
"""

from __future__ import annotations

import argparse
import re
import subprocess
import tempfile
from pathlib import Path


def payloads(source: str) -> dict[str, str]:
    return dict(re.findall(r"^@(\w+) = .*\b(0x[KLM][0-9A-Fa-f]+)\s*$", source, re.M))


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--clang", default="clang")
    parser.add_argument("--rust-binary", type=Path, default=Path("target/debug/examples/llvm_roundtrip"))
    args = parser.parse_args()
    binary = args.rust_binary.resolve(strict=True)
    digits = "123456789ABCDEF0123456789ABCDEF01"
    rows = []
    for ty, prefix, limit in [("x86_fp80", "K", 20), ("fp128", "L", 32), ("ppc_fp128", "M", 32)]:
        for length in range(1, limit + 1):
            rows.append(f"@{prefix}{length} = global {ty} 0x{prefix}{digits[:length]}")
    for index, bits in enumerate([
        0, 0x80000000000000000000, 1,
        0x00008000000000000000, 0x80008000000000000000,
        0x00010000000000001234, 0x92340000000000001234,
        0x7FFF0000000000000000, 0x7FFF8000000000000000, 0x7FFF8000000000000001,
    ]):
        rows.append(f"@X{index} = global x86_fp80 0xK{bits:020X}")
        rows.append(f"@B{index} = global x86_fp80 bitcast (i80 {bits} to x86_fp80)")
    with tempfile.TemporaryDirectory(prefix="llparse-hex-floats-") as directory:
        source = Path(directory) / "input.ll"
        output = Path(directory) / "clang.ll"
        source.write_text("\n".join(rows) + "\n")
        # Only compare literal encodings: Clang can add target/module properties
        # and global attributes that have no bearing on these payload bits.
        subprocess.run([args.clang, "-S", "-emit-llvm", "-x", "ir", str(source),
                        "-o", str(output)], check=True, capture_output=True, text=True)
        result = subprocess.run([str(binary), "--print", str(source)],
                                check=True, capture_output=True, text=True)
        expected = payloads(output.read_text())
        actual = payloads(result.stdout)
        if len(expected) != len(rows) or len(actual) != len(rows):
            raise ValueError(f"missing encodings: LLVM={len(expected)}, Rust={len(actual)}, expected={len(rows)}")
        mismatches = [name for name in expected if expected[name] != actual.get(name)]
        for name in mismatches:
            print(f"{name}: LLVM={expected[name]}, Rust={actual.get(name)}")
        version = subprocess.run([args.clang, "--version"], check=True,
                                 capture_output=True, text=True).stdout.splitlines()[0]
        print(version)
        print(f"matching hexadecimal payloads: {len(rows) - len(mismatches)}/{len(rows)}")
        return int(bool(mismatches))


if __name__ == "__main__":
    raise SystemExit(main())
