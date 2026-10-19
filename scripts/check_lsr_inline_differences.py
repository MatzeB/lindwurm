#!/usr/bin/env python3
"""Execute the nine classified inline LSR differences against original inputs.

Consume a fresh compare_strength_reduction_unit_sources.py output directory.
Raw comparison counts are unchanged. These are concrete defined executions,
not an equivalence proof for arbitrary inputs or all remaining corpus cases.
"""

from __future__ import annotations

import argparse
import hashlib
import json
import re
import subprocess
from pathlib import Path

VERSIONS = ("original", "python", "rust")
FILES = ("input.ll", "python.ll", "rust-output.ll")
MIN = -(1 << 63)
MAX = (1 << 63) - 1

CALLBACK = """
@trace = global i64 0
define void @g(i64 %x) {
entry:
 %old = load i64, ptr @trace
 %scaled = mul i64 %old, 131
 %next = add i64 %scaled, %x
 store i64 %next, ptr @trace
 ret void
}
"""
MEMORY = """
@data = global [256 x i32] zeroinitializer
define void @reset() {
entry:
 br label %loop
loop:
 %i = phi i64 [0, %entry], [%next, %loop]
 %p = getelementptr [256 x i32], ptr @data, i64 0, i64 %i
 store i32 777, ptr %p
 %next = add i64 %i, 1
 %done = icmp eq i64 %next, 256
 br i1 %done, label %exit, label %loop
exit:
 ret void
}
define i1 @check_memory(i64 %n) {
entry:
 br label %loop
loop:
 %i = phi i64 [0, %entry], [%next, %loop]
 %all = phi i1 [true, %entry], [%ok, %loop]
 %p = getelementptr [256 x i32], ptr @data, i64 0, i64 %i
 %actual = load i32, ptr %p
 %lane = urem i64 %i, 4
 %written_lane = icmp ult i64 %lane, 3
 %written_row = icmp ult i64 %i, %n
 %written = and i1 %written_lane, %written_row
 %number = trunc i64 %lane to i32
 %expected = select i1 %written, i32 %number, i32 777
 %eq = icmp eq i32 %actual, %expected
 %ok = and i1 %all, %eq
 %next = add i64 %i, 1
 %done = icmp eq i64 %next, 256
 br i1 %done, label %exit, label %loop
exit:
 ret i1 %ok
}
"""
LIST = """
declare void @free(ptr)
define noalias ptr @checked_malloc(i64 %n) {
entry:
 %base = call ptr @malloc(i64 %n)
 %null = icmp eq ptr %base, null
 br i1 %null, label %exit, label %loop
loop:
 %i = phi i64 [0, %entry], [%next, %loop]
 %p = getelementptr i8, ptr %base, i64 %i
 store i8 -91, ptr %p
 %next = add i64 %i, 1
 %done = icmp eq i64 %next, %n
 br i1 %done, label %exit, label %loop
exit:
 ret ptr %base
}
define i1 @check_list(ptr %base) {
entry:
 %null = icmp eq ptr %base, null
 br i1 %null, label %bad, label %loop
bad:
 ret i1 false
loop:
 %i = phi i64 [0, %entry], [%next, %loop]
 %all = phi i1 [true, %entry], [%ok, %loop]
 %lane = urem i64 %i, 5
 %row_written = icmp ult i64 %i, 100
 %lane_written = icmp ult i64 %lane, 3
 %written = and i1 %row_written, %lane_written
 %offset = mul i64 %i, 24
 %p = getelementptr i8, ptr %base, i64 %offset
 %actual = load i32, ptr %p, align 4
 %number = trunc i64 %i to i32
 %expected = select i1 %written, i32 %number, i32 -1515870811
 %eq = icmp eq i32 %actual, %expected
 %padding = getelementptr i8, ptr %p, i64 4
 %padding_value = load i32, ptr %padding, align 4
 %padding_ok = icmp eq i32 %padding_value, -1515870811
 %link = getelementptr i8, ptr %p, i64 8
 %next_pointer = load ptr, ptr %link, align 8
 %forward = getelementptr i8, ptr %p, i64 24
 %expected_pointer = select i1 %written, ptr %forward, ptr inttoptr (i64 -6510615555426900571 to ptr)
 %link_ok = icmp eq ptr %next_pointer, %expected_pointer
 %tail = getelementptr i8, ptr %p, i64 16
 %tail_value = load i64, ptr %tail, align 8
 %tail_ok = icmp eq i64 %tail_value, -6510615555426900571
 %data_ok = and i1 %eq, %padding_ok
 %pointers_ok = and i1 %link_ok, %tail_ok
 %node_ok = and i1 %data_ok, %pointers_ok
 %ok = and i1 %all, %node_ok
 %next = add i64 %i, 1
 %done = icmp eq i64 %next, 101
 br i1 %done, label %exit, label %loop
exit:
 ret i1 %ok
}
"""


class Main:
    def __init__(self) -> None:
        self.lines = ["define i32 @main() {", "entry:"]
        self.index = 0
        self.all = "true"
        self.calls = 0

    def value(self, instruction: str) -> str:
        value = f"%check{self.index}"
        self.index += 1
        self.lines.append(f" {value} = {instruction}")
        return value

    def emit(self, instruction: str) -> None:
        self.lines.append(f" {instruction}")

    def require(self, condition: str) -> None:
        self.all = self.value(f"and i1 {self.all}, {condition}")

    def equal(self, ty: str, actual: str, expected: int) -> None:
        self.require(self.value(f"icmp eq {ty} {actual}, {expected}"))

    def call(self, version: str, ty: str, arguments: str) -> str | None:
        self.calls += 1
        instruction = f"call {ty} @{version}({arguments})"
        if ty == "void":
            self.emit(instruction)
            return None
        return self.value(instruction)

    def finish(self) -> str:
        status = self.value(f"select i1 {self.all}, i32 0, i32 1")
        return "\n".join([*self.lines, f" ret i32 {status}", "}"]) + "\n"


def combine(directory: Path) -> str:
    types: dict[str, str] = {}
    declarations: dict[str, str] = {}
    definitions = []
    for version, filename in zip(VERSIONS, FILES, strict=True):
        body = []
        for line in (directory / filename).read_text().splitlines():
            if match := re.match(r"^(%\S+)\s*=\s*type\s+(.+)$", line):
                key, value = match.groups()
                normalized = re.sub(r"\s+", "", value)
                if key in types and re.sub(r"\s+", "", types[key]) != normalized:
                    raise ValueError(f"inconsistent type {key}")
                types[key] = value
            elif line.startswith("declare "):
                name = re.search(r"@([^ (]+)\(", line).group(1)
                if name != "g":
                    declarations.setdefault(name, line)
            else:
                body.append(re.sub(r"@f\b", f"@{version}", line))
        definitions.append("\n".join(body))
    if any("@malloc(" in body for body in definitions):
        definitions = [
            body.replace("@malloc(", "@checked_malloc(") for body in definitions
        ]
    return "\n".join(
        [
            *(f"{k} = type {v}" for k, v in types.items()),
            *declarations.values(),
            *definitions,
            CALLBACK,
        ]
    )


def harness(name: str) -> tuple[str, int]:
    m = Main()
    helpers = ""
    for version in VERSIONS:
        if name == "test_any_extend":
            for n in range(2, 34, 2):
                for x in [MIN, MAX, 0, 1023, "poison"]:
                    m.call(version, "void", f"i32 {n}, i64 {x}")
        elif name == "test_chain_head_also_rewritten_as_an_ordinary_fixup":
            helpers = LIST
            result = m.call(version, "ptr", "")
            m.require(m.value(f"call i1 @check_list(ptr {result})"))
            m.emit(f"call void @free(ptr {result})")
        elif name == "test_compare_scales_need_the_scaled_sum_to_fit":
            m.equal("i8", m.call(version, "i8", ""), -1)
        elif name == "test_exit_test_without_maximum":
            for n in [MIN, -128, -1, 0, 1, 2, 3, 7, 31, 128, 512]:
                count = max(n, 1)
                m.equal(
                    "i64", m.call(version, "i64", f"i64 {n}"), count * (count - 1) // 2
                )
        elif name == "test_iv_users":
            helpers = "@data = global [256 x i32] zeroinitializer\n"
            for n in [1, 2, 3, 4, 8, 16, 31, 64]:
                m.emit("store i64 0, ptr @trace")
                m.equal("i64", m.call(version, "i64", f"ptr @data, i64 {n}"), n + 5)
                trace = 0
                for i in range(n):
                    trace = (trace * 131 + i * i) % (1 << 64)
                m.equal("i64", m.value("load i64, ptr @trace"), trace)
        elif name == "test_negated_scale_compare_with_both_offsets":
            for start in range(256):
                m.equal("i1", m.call(version, "i1", f"i8 {start}"), int(start == 42))
        elif name == "test_subexpressions_keep_nested_recurrences":
            for a, b, c in [
                (0, 0, 0),
                (1, 2, 3),
                (MIN, MAX, -7),
                ("poison", "poison", "poison"),
                (MAX, MIN, MAX),
            ]:
                m.call(version, "void", f"i64 {a}, i64 {b}, i64 {c}")
        elif name == "test_unrolled_offsets_share_a_use":
            helpers = MEMORY
            for n in [4, 8, 12, 32, 64]:
                m.emit("call void @reset()")
                m.call(version, "void", f"ptr @data, i64 {n}")
                m.require(m.value(f"call i1 @check_memory(i64 {n})"))
        elif name == "test_uses_in_unreachable_blocks_read_poison":
            for c in [False, True]:
                m.emit("store i64 0, ptr @trace")
                m.equal(
                    "i64",
                    m.call(version, "i64", f"i1 false, i1 {str(c).lower()}"),
                    0 if c else 5,
                )
                m.equal("i64", m.value("load i64, ptr @trace"), 0)
        else:
            raise ValueError(name)
    return helpers + m.finish(), m.calls


CASES = {
    "test_any_extend": "dead setup plus negated countdown",
    "test_chain_head_also_rewritten_as_an_ordinary_fixup": "pointer counter origin and recomputed offset",
    "test_compare_scales_need_the_scaled_sum_to_fit": "counter phase and exit read",
    "test_exit_test_without_maximum": "independent instruction placement",
    "test_iv_users": "dead nonvolatile load removal plus operand order",
    "test_negated_scale_compare_with_both_offsets": "negated equality counter",
    "test_subexpressions_keep_nested_recurrences": "dead arithmetic removal",
    "test_unrolled_offsets_share_a_use": "pointer base origin plus operand order",
    "test_uses_in_unreachable_blocks_read_poison": "counter phase with equivalent live exit read",
}


def verify_program(opt: Path, output: Path, expected_status: int = 0) -> None:
    subprocess.run(
        [str(opt), "-passes=verify", "-disable-output", str(output)],
        check=True,
        timeout=30,
    )
    result = subprocess.run(
        [str(opt.with_name("lli")), str(output)], check=False, timeout=30
    )
    if result.returncode != expected_status:
        raise RuntimeError(
            f"{output}: expected exit {expected_status}, got {result.returncode}"
        )


def negative_control(name: str, text: str) -> str | None:
    changes = {
        "test_compare_scales_need_the_scaled_sum_to_fit": (
            r"ret i8 [^\n]+",
            "ret i8 0",
        ),
        "test_iv_users": (r"call void @g\(i64 [^)]+\)", "call void @g(i64 0)"),
        "test_unrolled_offsets_share_a_use": (
            r"ret void",
            "store i32 0, ptr getelementptr ([256 x i32], ptr @data, i64 0, i64 3)\n  ret void",
        ),
    }
    if name not in changes:
        return None
    match = re.search(r"^define [^\n]*@rust\([\s\S]*?^}", text, re.MULTILINE)
    if match is None:
        raise ValueError("missing Rust function for negative control")
    pattern, replacement = changes[name]
    changed, count = re.subn(pattern, replacement, match.group(), count=1)
    if count != 1 or changed == match.group():
        raise ValueError("negative control did not mutate the Rust function")
    return text[: match.start()] + changed + text[match.end() :]


def main() -> None:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--comparison-dir", required=True, type=Path)
    parser.add_argument("--output-dir", required=True, type=Path)
    parser.add_argument("--llvm-opt", required=True, type=Path)
    args = parser.parse_args()
    args.output_dir.mkdir(parents=True, exist_ok=False)
    report = json.loads((args.comparison_dir / "report.json").read_text())
    cases = {Path(c["path"]).stem: c for c in report["cases"]}
    results = []
    for name, classification in CASES.items():
        directory = args.comparison_dir / cases[name]["directory"]
        generated, calls = harness(name)
        output = args.output_dir / f"{name}.ll"
        output.write_text(combine(directory) + generated)
        verify_program(args.llvm_opt, output)
        rejected = negative_control(name, output.read_text())
        if rejected is not None:
            negative = args.output_dir / f"{name}.negative.ll"
            negative.write_text(rejected)
            verify_program(args.llvm_opt, negative, expected_status=1)
        results.append(
            {
                "case": name,
                "classification": classification,
                "calls": calls,
                "negative_control": rejected is not None,
                "sources": {
                    f: hashlib.sha256((directory / f).read_bytes()).hexdigest()
                    for f in FILES
                },
            }
        )
        print(f"passed {name}: {calls} original/Python/Rust calls", flush=True)
    (args.output_dir / "report.json").write_text(
        json.dumps(
            {
                "python_revision": report["python_revision"],
                "cases": results,
                "calls": sum(r["calls"] for r in results),
                "negative_controls": sum(r["negative_control"] for r in results),
            },
            indent=2,
        )
        + "\n"
    )
    print(
        f"passed all {len(results)} cases; {sum(r['calls'] for r in results)} calls",
        flush=True,
    )


if __name__ == "__main__":
    main()
