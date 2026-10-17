#!/usr/bin/env python3
"""Compare native immediate post-dominators with opt's print<postdomtree>.

Generated CFGs contain exits, unreachable regions, parallel edges, irreducible
cycles and infinite regions. All blocks have simple names for tree decoding.
"""
from __future__ import annotations
import argparse
import random
import re
import subprocess
import tempfile
from pathlib import Path


def decode(text: str) -> dict[tuple[str, str], str]:
    result = {}
    function = None
    stack = []
    for line in text.splitlines():
        match = re.match(r"PostDominatorTree for function: (\S+)", line)
        if match:
            function = match[1]
            stack = []
        match = re.match(r"\s*\[(\d+)\] (<<exit node>>|%[\w.$-]+) ", line)
        if not match:
            continue
        depth = int(match[1])
        name = "<virtual>" if match[2] == "<<exit node>>" else match[2][1:]
        while stack and stack[-1][0] >= depth:
            stack.pop()
        if name != "<virtual>":
            result[(function, name)] = stack[-1][1] if stack else "<virtual>"
        stack.append((depth, name))
    return result


def generated(rng: random.Random, size: int) -> str:
    lines = ["define void @f(i32 %x) {", "entry: br label %b0"]
    for block in range(size):
        edges = [rng.randrange(size) for _ in range(rng.randrange(4))]
        if not edges:
            instruction = "ret void"
        elif len(edges) == 1:
            instruction = f"br label %b{edges[0]}"
        else:
            cases = " ".join(f"i32 {i}, label %b{target}" for i, target in enumerate(edges[1:]))
            instruction = f"switch i32 %x, label %b{edges[0]} [ {cases} ]"
        lines.append(f"b{block}: {instruction}")
    return "\n".join(lines + ["}", ""])


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--opt", default="opt")
    parser.add_argument("--rust-binary", required=True, type=Path)
    parser.add_argument("--random-cases", type=int, default=120)
    parser.add_argument("--seed", type=int, default=42)
    parser.add_argument("paths", nargs="*", type=Path)
    args = parser.parse_args()
    binary = args.rust_binary.resolve(strict=True)
    rng = random.Random(args.seed)
    cases = [(str(p), p.read_text()) for p in args.paths]
    cases += [(f"generated-{i}", generated(rng, rng.randrange(1, 25))) for i in range(args.random_cases)]
    failures = 0
    with tempfile.TemporaryDirectory(prefix="llparse-postdom-") as directory:
        path = Path(directory) / "input.ll"
        for index, (name, source) in enumerate(cases):
            path.write_text(source)
            llvm = subprocess.run([args.opt, "-passes=print<postdomtree>", "-disable-output", str(path)], capture_output=True, text=True, timeout=30)
            rust = subprocess.run([str(binary), str(path)], capture_output=True, text=True, timeout=30)
            expected = decode(llvm.stderr)
            actual = {}
            if rust.returncode == 0:
                for line in rust.stdout.splitlines():
                    function, block, parent = line.split("\t")
                    actual[(function, block)] = parent
            if llvm.returncode or rust.returncode or actual != expected:
                failures += 1
                print(f"mismatch: {name}\n{source}\nLLVM: {expected}\nRust: {actual}\n{llvm.stderr}\n{rust.stderr}", flush=True)
            if (index + 1) % 40 == 0:
                print(f"progress {index + 1}/{len(cases)}", flush=True)
    print(subprocess.run([args.opt, "--version"],capture_output=True,text=True,check=True).stdout.strip())
    print(f"matching post-dominators: {len(cases) - failures}/{len(cases)} (seed={args.seed})")
    return int(bool(failures))


if __name__ == "__main__":
    raise SystemExit(main())
