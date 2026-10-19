#!/usr/bin/env python3
"""Execute the corpus internet_checksum difference, including vector/scalar tails.

Use an existing compare_x86_strength_reduce.py output directory. Extract only
this function into host-neutral LLVM programs; production IR is not rewritten.
Compare original, Python and Rust with an independent wrapping integer oracle.
"""

from __future__ import annotations

import argparse
import hashlib
import json
import re
import subprocess
from pathlib import Path

VERSIONS = (
    ("original", "normalized-input.ll"),
    ("python", "python.ll"),
    ("rust", "rust-output.ll"),
)
SIZE = 2048
MASK = (1 << 64) - 1


def extract(source: str, version: str) -> str:
    match = re.search(
        r"^define[^\n]*@internet_checksum\([^\n]*\{\n[\s\S]*?^}", source, re.MULTILINE
    )
    if match is None:
        raise ValueError("missing internet_checksum definition")
    text = match.group().replace("@internet_checksum(", f"@{version}(", 1)
    # Group attributes here are target tuning; metadata is TBAA/loop hints.
    # Keep all instruction promises and function/parameter result attributes.
    text = re.sub(r" #\d+(?= \{)", "", text)
    metadata = set(re.findall(r", !([\w.]+) !\d+", text))
    if not metadata <= {"tbaa", "llvm.loop"}:
        raise ValueError(f"unreviewed metadata: {metadata}")
    text = re.sub(r", ![\w.]+ !\d+", "", text)
    globals_used = set(re.findall(r"@([\w.]+)", text)) - {version}
    if globals_used != {"llvm.vector.reduce.add.v4i64"}:
        raise ValueError(f"unexpected dependencies: {globals_used}")
    return text + "\n"


def patterns() -> list[bytes]:
    state = 0x12345678
    random = []
    for _ in range(SIZE):
        state = (state * 1664525 + 1013904223) & 0xFFFFFFFF
        random.append(state >> 24)
    return [
        bytes(SIZE),
        bytes([255]) * SIZE,
        bytes([0, 255]) * (SIZE // 2),
        bytes([255, 0]) * (SIZE // 2),
        bytes((i * 37 + 19) & 255 for i in range(SIZE)),
        bytes(random),
    ]


def expected(data: bytes, length: int) -> int:
    # Match the source algorithm: complement each little-endian 16-bit word
    # in u64, wrap the sum, add an odd byte, fold carries, then swap bytes.
    if length < 0:
        return 0
    total = 0
    for i in range(0, length - 1, 2):
        word = data[i] | data[i + 1] << 8
        total = (total + ((~word) & MASK)) & MASK
    if length & 1:
        total = (total + data[length - 1]) & MASK
    while total >= 65536:
        total = (total >> 16) + (total & 65535)
    return ((total << 8) & 65280) | (total >> 8)


def harness() -> tuple[str, int]:
    data_patterns = patterns()
    lengths = [
        -(1 << 31),
        -1,
        *range(97),
        127,
        128,
        129,
        130,
        131,
        255,
        256,
        257,
        511,
        512,
        513,
        1023,
        1024,
        1025,
        2047,
        2048,
    ]
    lines = []
    for i, data in enumerate(data_patterns):
        encoded = "".join(f"\\{byte:02X}" for byte in data)
        lines.append(
            f'@data{i} = private constant [{SIZE} x i8] c"{encoded}", align 16'
        )
    lines.append("define i32 @main() {\nentry:")
    count = 0
    for i, data in enumerate(data_patterns):
        for length in lengths:
            oracle = expected(data, length)
            for version, _ in VERSIONS:
                lines.extend(
                    [
                        f" %v{count} = call i64 @{version}(ptr @data{i}, i32 {length})",
                        f" %ok{count} = icmp eq i64 %v{count}, {oracle}",
                        f" %all{count} = and i1 {'true' if count == 0 else f'%all{count - 1}'}, %ok{count}",
                    ]
                )
                count += 1
    lines.extend(
        [f" %status = select i1 %all{count - 1}, i32 0, i32 1", " ret i32 %status", "}"]
    )
    return "\n".join(lines) + "\n", count


def verify(opt: Path, path: Path, status: int) -> None:
    subprocess.run(
        [str(opt), "-passes=verify", "-disable-output", str(path)],
        check=True,
        timeout=30,
    )
    result = subprocess.run(
        [str(opt.with_name("lli")), str(path)], check=False, timeout=60
    )
    if result.returncode != status:
        raise RuntimeError(f"{path}: expected status {status}, got {result.returncode}")


def main() -> None:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--comparison-dir", required=True, type=Path)
    parser.add_argument("--output-dir", required=True, type=Path)
    parser.add_argument("--llvm-opt", required=True, type=Path)
    args = parser.parse_args()
    report = json.loads((args.comparison_dir / "report.json").read_text())
    cases = [row for row in report["cases"] if row["function"] == "internet_checksum"]
    if len(cases) != 1:
        raise ValueError(f"expected one internet_checksum case, got {len(cases)}")
    case = args.comparison_dir / cases[0]["directory"]
    args.output_dir.mkdir(parents=True, exist_ok=False)
    functions = [
        extract((case / filename).read_text(), version)
        for version, filename in VERSIONS
    ]
    tail, calls = harness()
    prefix = "declare i64 @llvm.vector.reduce.add.v4i64(<4 x i64>)\n"
    program = prefix + "\n".join(functions) + tail
    output = args.output_dir / "checksum.ll"
    output.write_text(program)
    verify(args.llvm_opt, output, 0)
    # Both mutants are LLVM-valid and terminate; each must fail the oracle.
    for name, mutation in [
        ("return", lambda s: re.sub(r"ret i64 [^\n]+", "ret i64 0", s, count=1)),
        (
            "scalar_complement",
            lambda s: re.sub(r"(xor i64 %[^,\n]+), -1", r"\1, 0", s, count=1),
        ),
    ]:
        changed = mutation(functions[2])
        if changed == functions[2]:
            raise ValueError(f"negative control {name} did not mutate Rust")
        path = args.output_dir / f"checksum-negative-{name}.ll"
        path.write_text(prefix + "\n".join([*functions[:2], changed]) + tail)
        verify(args.llvm_opt, path, 1)
    summary = {
        "python_revision": report["python_revision"],
        "case": cases[0],
        "calls": calls,
        "scenarios": calls // 3,
        "negative_controls": 2,
        "sources": {
            filename: hashlib.sha256((case / filename).read_bytes()).hexdigest()
            for _, filename in VERSIONS
        },
    }
    (args.output_dir / "report.json").write_text(json.dumps(summary, indent=2) + "\n")
    print(f"passed {calls} original/Python/Rust calls; two negative controls rejected")


if __name__ == "__main__":
    main()
