#!/usr/bin/env python3
"""Record guarded recurrence ranges and backedge bounds from Python llparse."""
from __future__ import annotations
import argparse
import difflib
import hashlib
import json
import subprocess
import sys
from io import StringIO
from pathlib import Path
sys.dont_write_bytecode = True
from generate_loop_recurrence_expectations import FIXTURES as DESCRIPTION_FIXTURES

ROOT = Path(__file__).resolve().parent.parent
FIXTURES = [*DESCRIPTION_FIXTURES, "recurrence_ranges.ll"]
# The existing native descriptor extends the modeled masked expression. Python
# extends an opaque masked SSA value and loses its guard-derived precision.
# Keep the original reference observation and verify the native refinement
# separately; this is not a Python correctness defect.
NATIVE_DIFFERENCES = [{
    "key": ["recurrence_ranges.ll", "guarded", "loop", "value", "sext"],
    "python": ["-128:120", "?"],
    "native": ["0:96", "0:96"],
    "reason": "Native descriptor retains the guard-refined mask expression; exhaustive guarded input test proves the tighter range.",
}]


def native_expectation(text, fixture):
    rows = [row.split("\t") for row in text.splitlines() if row.split("\t")[0] == fixture]
    for row in rows:
        for difference in NATIVE_DIFFERENCES:
            if row[:5] == difference["key"]:
                assert row[5:] == difference["python"], row
                row[5:] = difference["native"]
    return "\n".join("\t".join(row[1:]) for row in rows) + "\n"



def generate(python_root: Path):
    sys.path.insert(0, str(python_root))
    from llvm_analysis.loops import function_loops
    from llvm_analysis.recurrence import LoopRecurrences, Rec
    from llvm_ir.data_layout import DataLayout
    from llvm_parse.parser import parse
    from isel.preparation import lower_geps
    from x86.emit_data import DEFAULT_DATA_LAYOUT

    lines = []
    hashes = {}
    def encode(known):
        return "?" if known is None else f"{known[0]}:{known[1]}"
    for fixture in FIXTURES:
        source = (ROOT / "tests/fixtures" / fixture).read_text()
        hashes[fixture] = hashlib.sha256(source.encode()).hexdigest()
        module = parse(StringIO(source))
        for function in module.functions:
            if not function.basic_blocks:
                continue
            original_names = {value.name for value in function.arguments}
            original_names.update(instruction.name for block in function for instruction in block if instruction.name is not None)
            lower_geps(function, DataLayout(module.data_layout or DEFAULT_DATA_LAYOUT), scalar_only=True)
            loops = function_loops(function)
            manager = LoopRecurrences(loops)
            values = [*function.arguments, *(instruction for block in function for instruction in block)]
            for loop in loops:
                header = loop.header
                analysis = manager.of(header)
                def emit(*fields):
                    lines.append("\t".join(map(str, [fixture, function.name, header.name, *fields])))
                count = manager.max_backedge_count(header)
                emit("count", "?" if count is None else count)
                for value, bounds in sorted(manager.guards(header).items(), key=lambda item: item[0].name):
                    emit("guard", value.name, encode(bounds))
                for value in values:
                    if value.name is None or value.name not in original_names:
                        continue
                    expression = analysis.describe_any(value)
                    if expression is None:
                        continue
                    emit("value", value.name, encode(manager.value_range(expression.start, True, header)), encode(manager.value_range(expression.start, False, header)))
                    if not expression.is_invariant() and not analysis.varies(expression):
                        rec = manager.linear(expression.start.bits, 0, [(Rec(header, expression.start, expression.step), 1)])
                        emit("counter", value.name, encode(manager.value_range(rec, True, header)), encode(manager.value_range(rec, False, header)))
    text = "\n".join(lines) + "\n"
    sources = ["llvm_analysis/recurrence.py", "llvm_analysis/loops.py", "isel/preparation.py"]
    manifest = {
        "python_revision": subprocess.check_output(["git", "-C", str(python_root), "rev-parse", "HEAD"], text=True).strip(),
        "inputs": {name: hashlib.sha256((python_root / name).read_bytes()).hexdigest() for name in sources},
        "fixtures": hashes,
        "observations": len(lines),
        "native_differences": NATIVE_DIFFERENCES,
        "output_sha256": hashlib.sha256(text.encode()).hexdigest(),
    }
    return text, json.dumps(manifest, indent=2) + "\n"


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--python-root", type=Path, default=Path(__file__).resolve().parent.parent / "python")
    parser.add_argument("--check", action="store_true")
    parser.add_argument("--rust-binary", type=Path)
    args = parser.parse_args()
    text, manifest = generate(args.python_root.resolve())
    for name, content in [("python_recurrence_ranges.tsv", text), ("python_recurrence_ranges.json", manifest)]:
        path = ROOT / "tests/fixtures" / name
        if args.check:
            if path.read_text() != content:
                raise SystemExit(f"out of date: {path}")
        else:
            path.write_text(content)
    if args.rust_binary:
        for fixture in FIXTURES:
            expected = native_expectation(text, fixture)
            result = subprocess.run([str(args.rust_binary.resolve(strict=True)), str(ROOT / "tests/fixtures" / fixture)], capture_output=True, text=True, timeout=30)
            if result.returncode or result.stderr or result.stdout != expected:
                difference = "".join(difflib.unified_diff(expected.splitlines(True), result.stdout.splitlines(True), fromfile="Python", tofile="Rust"))
                raise SystemExit(f"range mismatch: {fixture}\n{result.stderr}\n{difference}")
        print(f"live native ranges checked against {len(text.splitlines())} Python observations ({len(NATIVE_DIFFERENCES)} documented precision refinement)")
    print("recurrence range expectations are current" if args.check else "generated recurrence range expectations")

if __name__ == "__main__":
    main()
