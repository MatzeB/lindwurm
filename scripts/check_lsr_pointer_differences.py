#!/usr/bin/env python3
"""Execute the actual emptyTT/find_byte_order differences against independent oracles.

Use saved original/Python/Rust functions, preserving instruction promises and
semantic attribute groups. Only target tuning and reviewed TBAA/loop hints are
removed for host execution. Negative controls must verify and fail the oracle.
"""
import argparse
import hashlib
import json
from pathlib import Path
import re
import subprocess
import sys

sys.dont_write_bytecode = True
from classify_lsr_differences import parse_module  # noqa: E402
from lsr_graph_order import equal_under_pure_placement  # noqa: E402
from lsr_pointer_formulas import commute_constant_byte_offsets, rebase_load_pointer_counters  # noqa: E402

VERSIONS = (("original", "normalized-input.ll"), ("python", "python.ll"), ("rust", "rust-output.ll"))
N = 1050011


def extract(source, name, version, dependencies):
    match = re.search(r"^define[^\n]*@" + name + r"\([^\n]*\{\n[\s\S]*?^}", source, re.MULTILINE)
    if match is None:
        raise ValueError(f"missing {name}")
    body = match[0].replace(f"@{name}(", f"@{version}(", 1)
    kinds = set(re.findall(r", !([\w.]+) !\d+", body))
    if not kinds <= {"tbaa", "llvm.loop"}:
        raise ValueError(f"unreviewed metadata: {kinds}")
    body = re.sub(r", ![\w.]+ !\d+", "", body)
    if set(re.findall(r"@([\w.]+)", body)) - {version} != dependencies:
        raise ValueError("unexpected function dependencies")
    groups = {}
    for number in set(re.findall(r" #(\d+)", body)):
        group = re.search(rf"^attributes #{number} = \{{([^}}]*)\}}", source, re.MULTILINE)
        if group is None:
            raise ValueError(f"missing group #{number}")
        attributes = group[1]
        tuning = set(re.findall(r'"([^"=]+)"=', attributes))
        if not tuning <= {"min-legal-vector-width", "no-trapping-math", "stack-protector-buffer-size", "target-cpu", "target-features", "tune-cpu"}:
            raise ValueError(f"unreviewed target attributes: {tuning}")
        groups[number] = re.sub(r'"[^"=]+"="[^"\n]*"', "", attributes).strip()
    return body + "\n", groups


def empty_prefix():
    lookup = bytes(b if b & 31 == 31 else (b - ((b & 31) if b & 31 < 16 else 4)) & 255 for b in range(256))
    encoded = "".join(f"\\{b:02X}" for b in lookup)
    return f'''
@buffer = global [{N + 64} x i8] zeroinitializer, align 16
@lookup = private constant [256 x i8] c"{encoded}"
@he = global ptr null, align 8
@hits = global i64 0, align 8
@posed = global i64 0, align 8
define void @fill(i64 %seed) {{
entry:
 %start = getelementptr i8, ptr @buffer, i64 32
 store ptr %start, ptr @he
 store i64 7, ptr @hits
 store i64 11, ptr @posed
 br label %loop
loop:
 %i = phi i64 [0, %entry], [%next, %loop]
 %relative = sub i64 %i, 32
 %inside = icmp ult i64 %relative, {N}
 %scaled = mul i64 %relative, 37
 %number = add i64 %scaled, %seed
 %byte = trunc i64 %number to i8
 %value = select i1 %inside, i8 %byte, i8 -91
 %p = getelementptr i8, ptr @buffer, i64 %i
 store i8 %value, ptr %p
 %next = add i64 %i, 1
 %done = icmp eq i64 %next, {N + 64}
 br i1 %done, label %exit, label %loop
exit: ret void
}}
define i1 @check(i64 %seed) {{
entry:
 %head = load ptr, ptr @he
 %expected_head = getelementptr i8, ptr @buffer, i64 32
 %head_ok = icmp eq ptr %head, %expected_head
 %hits = load i64, ptr @hits
 %hits_ok = icmp eq i64 %hits, 0
 %posed = load i64, ptr @posed
 %posed_ok = icmp eq i64 %posed, 0
 %globals = and i1 %hits_ok, %posed_ok
 %initial = and i1 %head_ok, %globals
 br label %loop
loop:
 %i = phi i64 [0, %entry], [%next, %loop]
 %all = phi i1 [%initial, %entry], [%ok, %loop]
 %relative = sub i64 %i, 32
 %inside = icmp ult i64 %relative, {N}
 %scaled = mul i64 %relative, 37
 %number = add i64 %scaled, %seed
 %index = and i64 %number, 255
 %lookup = getelementptr [256 x i8], ptr @lookup, i64 0, i64 %index
 %changed = load i8, ptr %lookup
 %expected = select i1 %inside, i8 %changed, i8 -91
 %p = getelementptr i8, ptr @buffer, i64 %i
 %actual = load i8, ptr %p
 %eq = icmp eq i8 %actual, %expected
 %ok = and i1 %all, %eq
 %next = add i64 %i, 1
 %done = icmp eq i64 %next, {N + 64}
 br i1 %done, label %exit, label %loop
exit: ret i1 %ok
}}
'''


def empty_main(versions):
    lines = ["define i32 @main() {", "entry:"]
    count = 0
    for seed in (0, 17, 255):
        for version in versions:
            lines += [f" call void @fill(i64 {seed})", f" call void @{version}()",
                      f" %ok{count} = call i1 @check(i64 {seed})",
                      f" %all{count} = and i1 {'true' if count == 0 else f'%all{count-1}'}, %ok{count}"]
            count += 1
    return "\n".join([*lines, f" %status = select i1 %all{count-1}, i32 0, i32 1", " ret i32 %status", "}\n"])


def swap16(value):
    return ((value & 255) << 8) | ((value >> 8) & 255)


def byte_scenarios():
    tables = [[], [504], [504, 2048, 2100], [504, 2048, 2100, 3120, 4096],
              [257 * (i + 1) for i in range(31)],
              [1, 65536, 0x80000000, 65535, 0xFFFFFFFF, 65537], [504] * 8]
    aliases = [(33, 34, 35, 36), (33, 33, 35, 36), (35, 35, 35, 35),
               (38, 34, 35, 36), (0, 1, 35, 4), (33, 34, 1, 36)]
    rows = []
    for table in tables:
        selected = [table[i] for i in sorted({0, len(table) // 2, len(table) - 1})] if table else []
        candidates = sorted({0, 1, 65535, 65536, 0x80000000, 0xFFFFFFFF, *selected, *(swap16(n) for n in selected)})
        for value in candidates:
            for high in (0, 3):
                for pointers in aliases:
                    state = [*table, *([0] * (32 - len(table))), 0x7E7E7E7E, 0x10203, 0x80001234, value, 0xFF001234, 0x6D6D6D6D, high]
                    expected = state.copy()
                    wanted = expected[pointers[2]]
                    if table and wanted not in table and any(wanted == swap16(n) for n in table):
                        # Stores happen sequentially, so aliases can swap a cell
                        # twice or change the flag before its final toggle.
                        for pointer in pointers:
                            expected[pointer] = swap16(expected[pointer])
                        expected[38] = int(expected[38] == 0)
                    rows.append([*state, *pointers, *expected])
    return rows


def byte_prefix(rows):
    data = ",\n".join("[82 x i32] [" + ", ".join(f"i32 {n}" for n in row) + "]" for row in rows)
    return f'''
@known_size = global [32 x i32] zeroinitializer, align 16
@payload = global [6 x i32] zeroinitializer, align 16
@high_byte_first = global i32 0, align 4
@states = private constant [{len(rows)} x [82 x i32]] [{data}]
declare i16 @llvm.bswap.i16(i16)
define ptr @cell(i64 %index) {{
entry:
 %table = icmp ult i64 %index, 32
 br i1 %table, label %known, label %other
known:
 %p = getelementptr i32, ptr @known_size, i64 %index
 ret ptr %p
other:
 %payload = icmp ult i64 %index, 38
 br i1 %payload, label %value, label %flag
value:
 %offset = sub i64 %index, 32
 %q = getelementptr i32, ptr @payload, i64 %offset
 ret ptr %q
flag: ret ptr @high_byte_first
}}
define void @fill(i64 %case) {{
entry: br label %loop
loop:
 %i = phi i64 [0, %entry], [%next, %loop]
 %source = getelementptr [{len(rows)} x [82 x i32]], ptr @states, i64 0, i64 %case, i64 %i
 %v = load i32, ptr %source
 %dest = call ptr @cell(i64 %i)
 store i32 %v, ptr %dest
 %next = add i64 %i, 1
 %done = icmp eq i64 %next, 39
 br i1 %done, label %exit, label %loop
exit: ret void
}}
define i1 @check(i64 %case) {{
entry: br label %loop
loop:
 %i = phi i64 [0, %entry], [%next, %loop]
 %all = phi i1 [true, %entry], [%ok, %loop]
 %offset = add i64 %i, 43
 %source = getelementptr [{len(rows)} x [82 x i32]], ptr @states, i64 0, i64 %case, i64 %offset
 %expected = load i32, ptr %source
 %p = call ptr @cell(i64 %i)
 %actual = load i32, ptr %p
 %eq = icmp eq i32 %expected, %actual
 %ok = and i1 %all, %eq
 %next = add i64 %i, 1
 %done = icmp eq i64 %next, 39
 br i1 %done, label %exit, label %loop
exit: ret i1 %ok
}}
'''


def byte_main(count, versions):
    lines = ["define i32 @main() {", "entry: br label %loop", "loop:",
             " %case = phi i64 [0, %entry], [%next, %loop]",
             " %all = phi i1 [true, %entry], [%ok, %loop]"]
    for j in range(4):
        lines += [f" %p{j} = getelementptr [{count} x [82 x i32]], ptr @states, i64 0, i64 %case, i64 {39+j}",
                  f" %i{j} = load i32, ptr %p{j}", f" %wide{j} = zext i32 %i{j} to i64",
                  f" %arg{j} = call ptr @cell(i64 %wide{j})"]
    for index, version in enumerate(versions):
        lines += [" call void @fill(i64 %case)",
                  f" call void @{version}(ptr %arg0, ptr %arg1, ptr %arg2, ptr %arg3)",
                  f" %check{index} = call i1 @check(i64 %case)",
                  f" %all{index} = and i1 {'%all' if index == 0 else f'%all{index-1}'}, %check{index}"]
    lines += [f" %ok = and i1 %all{len(versions)-1}, true", " %next = add i64 %case, 1",
              f" %done = icmp eq i64 %next, {count}", " br i1 %done, label %exit, label %loop",
              "exit:", " %status = select i1 %ok, i32 0, i32 1", " ret i32 %status", "}\n"]
    return "\n".join(lines)


def verify(opt, path, expected):
    subprocess.run([str(opt), "-passes=verify", "-disable-output", str(path)], check=True, timeout=30)
    result = subprocess.run([str(opt.with_name("lli")), str(path)], check=False, timeout=60)
    if result.returncode != expected:
        raise RuntimeError(f"{path}: expected exit {expected}, got {result.returncode}")


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--comparison-dir", type=Path, required=True)
    parser.add_argument("--output-dir", type=Path, required=True)
    parser.add_argument("--llvm-opt", type=Path, required=True)
    parser.add_argument("--python-root", type=Path, default=Path(__file__).resolve().parent.parent / "python")
    args = parser.parse_args()
    sys.path.insert(0, str(args.python_root.resolve()))
    report = json.loads((args.comparison_dir / "report.json").read_text())
    args.output_dir.mkdir(parents=True, exist_ok=False)
    results = []
    for name, project, dependencies in [
        ("emptyTT", commute_constant_byte_offsets, {"he", "hits", "posed"}),
        ("find_byte_order", rebase_load_pointer_counters, {"known_size", "high_byte_first", "llvm.bswap.i16"}),
    ]:
        cases = [c for c in report["cases"] if c["function"] == name]
        if len(cases) != 1:
            raise ValueError(f"expected one {name} case")
        case = args.comparison_dir / cases[0]["directory"]
        expected, actual = [parse_module((case / f).read_text()) for f in ("python.ll", "rust.ll")]
        projections = project(expected, name)
        if not projections or not equal_under_pure_placement(expected, actual, allow_layout=True):
            raise ValueError(f"unaccounted difference in {name}")
        functions, groups = [], {}
        for version, filename in VERSIONS:
            function, attrs = extract((case / filename).read_text(), name, version, dependencies)
            functions.append(function)
            for number, value in attrs.items():
                if number in groups and groups[number] != value:
                    raise ValueError("attribute group changed across versions")
                groups[number] = value
        attrs = "\n".join(f"attributes #{n} = {{ {value} }}" for n, value in sorted(groups.items()))
        if name == "emptyTT":
            prefix = empty_prefix()
            tail = empty_main([v for v, _ in VERSIONS])
            negative_tail = empty_main(["rust"])
            negative_address = re.sub(r"(getelementptr i8, ptr [^,\n]+, i64 )1\b", r"\g<1>2", functions[2], count=1)
            calls = 9
        else:
            rows = byte_scenarios()
            prefix = byte_prefix(rows)
            tail = byte_main(len(rows), [v for v, _ in VERSIONS])
            negative_tail = byte_main(len(rows), ["rust"])
            negative_address = re.sub(r"(getelementptr i8, ptr [^,\n]+, i64 )4\b", r"\g<1>8", functions[2], count=1)
            calls = len(rows) * 3
        omitted, count = re.subn(r"^\s*store i(?:8|32) [^\n]+\n", "", functions[2], count=1, flags=re.MULTILINE)
        if count != 1 or negative_address == functions[2]:
            raise ValueError("negative control did not mutate")
        for label, rust, main_ir, status in [("positive", functions[2], tail, 0),
                                             ("omitted-store", omitted, negative_tail, 1),
                                             ("wrong-address", negative_address, negative_tail, 1)]:
            path = args.output_dir / f"{name}-{label}.ll"
            path.write_text(prefix + "\n".join([*functions[:2], rust]) + main_ir + attrs + "\n")
            verify(args.llvm_opt, path, status)
        results.append({"case": cases[0], "calls": calls, "projections": projections, "negative_controls": 2,
                        "sources": {f: hashlib.sha256((case / f).read_bytes()).hexdigest() for _, f in VERSIONS}})
        print(name, calls, "original/Python/Rust calls pass; two negative controls rejected", flush=True)
    (args.output_dir / "report.json").write_text(json.dumps({"python_revision": report["python_revision"], "cases": results}, indent=2) + "\n")


if __name__ == "__main__":
    main()
