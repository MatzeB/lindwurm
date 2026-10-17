#!/usr/bin/env python3
"""Compare native effective subprogram flags with LLVM's verified canonical IR.

LLVM-009 loses unknown high bits in mixed masks during printing. Those two
expected differences are counted separately; the native query retains all bits.
"""
from __future__ import annotations

import argparse
import re
import subprocess
import tempfile
from pathlib import Path

BITS = {
    "DISPFlagVirtual": 1,
    "DISPFlagPureVirtual": 2,
    "DISPFlagLocalToUnit": 4,
    "DISPFlagDefinition": 8,
    "DISPFlagOptimized": 16,
    "DISPFlagPure": 32,
    "DISPFlagElemental": 64,
    "DISPFlagRecursive": 128,
    "DISPFlagMainSubprogram": 256,
    "DISPFlagDeleted": 512,
    "DISPFlagObjCDirect": 2048,
}


def source(fields: str, definition: bool) -> str:
    unit = ", unit: !1" if definition else ""
    fields = ", " + fields if fields else ""
    return f'''!llvm.dbg.cu = !{{!1}}
!llvm.module.flags = !{{!5}}
!keep = !{{!0}}
!0 = distinct !DISubprogram(scope: !2, name: "f", type: !3{unit}{fields})
!1 = distinct !DICompileUnit(language: DW_LANG_C, file: !2, emissionKind: FullDebug)
!2 = !DIFile(filename: "native.c", directory: "")
!3 = !DISubroutineType(types: !4)
!4 = !{{}}
!5 = !{{i32 2, !"Debug Info Version", i32 3}}
'''


def cases():
    result = [("default", "", 8), ("declaration", "isDefinition: false", 0)]
    for local in [False, True]:
        for definition in [False, True]:
            for optimized in [False, True]:
                for virtuality in range(3):
                    fields = (
                        f"isLocal: {str(local).lower()}, "
                        f"isDefinition: {str(definition).lower()}, "
                        f"isOptimized: {str(optimized).lower()}, virtuality: {virtuality}"
                    )
                    flags = virtuality | (4 if local else 0) | (8 if definition else 0) | (16 if optimized else 0)
                    result.append((fields, fields, flags))
                    result.append((fields + "-override-zero", fields + ", spFlags: 0", 0))
                    result.append((fields + "-override-symbols", fields + ", spFlags: DISPFlagPure | DISPFlagOptimized", 48))
    result.extend([
        ("symbolic-virtuality", "isDefinition: false, virtuality: DW_VIRTUALITY_pure_virtual", 2),
        ("known-and-reserved-mask", "spFlags: 4095", 4095),
        ("standalone-unknown-mask", "spFlags: 4096", 4096),
        ("mixed-unknown-mask", "spFlags: 4100", 4100),
        ("numeric-symbol-mask", "spFlags: 4294967295", 4294967295),
    ])
    return result


def llvm_flags(output: str) -> int:
    line = next(line for line in output.splitlines() if "!DISubprogram(" in line)
    words = re.search(r"spFlags: ([^,)]+)", line)[1]
    flags = 0
    for word in words.split("|"):
        word = word.strip()
        flags |= BITS[word] if word in BITS else int(word, 0)
    return flags


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--opt", default="opt")
    parser.add_argument("--rust-binary", required=True, type=Path)
    args = parser.parse_args()
    binary = args.rust_binary.resolve(strict=True)
    inputs = cases()
    failures = 0
    exceptions = 0
    with tempfile.TemporaryDirectory(prefix="llparse-debug-flags-") as directory:
        path = Path(directory) / "input.ll"
        for name, fields, expected in inputs:
            path.write_text(source(fields, bool(expected & 8)))
            llvm = subprocess.run([args.opt, "-passes=verify", "-S", "-o", "-", str(path)], capture_output=True, text=True, timeout=30)
            rust = subprocess.run([str(binary), str(path)], capture_output=True, text=True, timeout=30)
            if llvm.returncode or rust.returncode or llvm.stderr or rust.stderr:
                failures += 1
                print(f"failed {name}: LLVM={llvm.returncode}, Rust={rust.returncode}\n{llvm.stderr}\n{rust.stderr}")
                continue
            actual = (llvm_flags(llvm.stdout), int(rust.stdout.strip().removeprefix("flags=")))
            llvm_expected = {"mixed-unknown-mask": 4, "numeric-symbol-mask": 4095}.get(name, expected)
            if llvm_expected != expected:
                exceptions += 1
            if actual != (llvm_expected, expected):
                failures += 1
                print(f"mismatch {name}: expected={expected}, LLVM/Rust={actual}")
    print(subprocess.run([args.opt, "--version"], capture_output=True, text=True, check=True).stdout.strip())
    print(f"checked subprogram flag cases: {len(inputs)}, failures={failures}, documented LLVM-009 exceptions={exceptions}")
    return int(bool(failures))


if __name__ == "__main__":
    raise SystemExit(main())
