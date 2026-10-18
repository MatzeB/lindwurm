#!/usr/bin/env python3
"""Record IVUsers traversal order, slots and processed nodes from Python llparse."""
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
FIXTURES = [*DESCRIPTION_FIXTURES, "iv_users.ll"]


def generate(python_root: Path):
    sys.path.insert(0, str(python_root))
    from llvm_analysis.loops import function_loops
    from llvm_analysis.recurrence import Extended, Product, Quotient, MinMax, Rec, Linear, LoopRecurrences, type_bits
    from llvm_ir.values import Value
    from llvm_ir.instructions import DbgRecord
    from llvm_ir.data_layout import DataLayout
    from llvm_parse.parser import parse
    from isel.preparation import lower_geps
    from isel.strength_reduction import collect_uses
    from x86.emit_data import DEFAULT_DATA_LAYOUT
    lines = []
    hashes = {}
    for fixture in FIXTURES:
        source = (ROOT / "tests/fixtures" / fixture).read_text()
        hashes[fixture] = hashlib.sha256(source.encode()).hexdigest()
        module = parse(StringIO(source))
        for function in module.functions:
            if not function.basic_blocks:
                continue
            lower_geps(function, DataLayout(module.data_layout or DEFAULT_DATA_LAYOUT), scalar_only=True)
            loops = function_loops(function)
            manager = LoopRecurrences(loops)
            labels = {}
            for block in function:
                for index, instruction in enumerate(instruction for instruction in block if not isinstance(instruction, DbgRecord)):
                    labels[instruction] = (len(labels), f"{block.name}:{index}")
            def encode(form):
                def term(value):
                    if isinstance(value, Value):
                        return value.name
                    if isinstance(value, Rec):
                        return f"r{value.header.name}({encode(value.start)};{encode(value.step)})"
                    if isinstance(value, MinMax):
                        return f"{value.kind}{value.bits}(" + ",".join(sorted(encode(operand) for operand in value.operands)) + ")"
                    if isinstance(value, Quotient):
                        return f"q{value.divisor}({encode(value.numerator)})"
                    if isinstance(value, Product):
                        factors = sorted(f"l({encode(factor)})" if isinstance(factor, Linear) else term(factor) for factor in value.factors)
                        return f"p{value.bits}(" + ",".join(factors) + ")"
                    assert isinstance(value, Extended), value
                    original = value.value
                    if isinstance(original, Value):
                        original = manager.linear(type_bits(original.type), 0, [(original, 1)])
                    return f"{'s' if value.signed else 'u'}{value.bits}({encode(original)})"
                return f"{form.bits}:{form.constant}:" + ";".join(sorted(f"{term(value)}={coefficient}" for value, coefficient in form.terms))
            for loop in loops:
                processed = set()
                uses = collect_uses(manager.of(loop.header), processed)
                prefix = [fixture, function.name, loop.header.name]
                for index, use in enumerate(uses):
                    slots = ",".join(str(index) for index, operand in enumerate(use.user.operands) if operand is use.operand)
                    base = use.expression.base.name if use.expression.base is not None else "-"
                    lines.append("\t".join([*prefix, "use", str(index), labels[use.operand][1], labels[use.user][1], slots, str(use.post_increment).lower(), base, encode(use.expression.start), encode(use.expression.step)]))
                visited = ",".join(labels[value][1] for value in sorted(processed, key=lambda value: labels[value][0])) or "-"
                lines.append("\t".join([*prefix, "processed", visited]))
    text = "\n".join(lines) + "\n"
    sources = ["llvm_analysis/recurrence.py", "llvm_analysis/loops.py", "isel/preparation.py", "isel/strength_reduction.py"]
    manifest = {
        "python_revision": subprocess.check_output(["git", "-C", str(python_root), "rev-parse", "HEAD"], text=True).strip(),
        "inputs": {name: hashlib.sha256((python_root / name).read_bytes()).hexdigest() for name in sources},
        "fixtures": hashes,
        "observations": len(lines),
        "uses": sum(row.split("\t")[3] == "use" for row in lines),
        "loops": sum(row.split("\t")[3] == "processed" for row in lines),
        "output_sha256": hashlib.sha256(text.encode()).hexdigest(),
    }
    return text, json.dumps(manifest, indent=2) + "\n"


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--python-root", type=Path, default=Path.home() / "dev/llparse")
    parser.add_argument("--check", action="store_true")
    parser.add_argument("--rust-binary", type=Path)
    args = parser.parse_args()
    text, manifest = generate(args.python_root.resolve())
    for name, content in [("python_iv_users.tsv", text), ("python_iv_users.json", manifest)]:
        path = ROOT / "tests/fixtures" / name
        if args.check:
            if path.read_text() != content:
                raise SystemExit(f"out of date: {path}")
        else:
            path.write_text(content)
    if args.rust_binary:
        for fixture in FIXTURES:
            expected = "\n".join("\t".join(row.split("\t")[1:]) for row in text.splitlines() if row.split("\t")[0] == fixture) + "\n"
            result = subprocess.run([str(args.rust_binary.resolve(strict=True)), str(ROOT / "tests/fixtures" / fixture)], capture_output=True, text=True, timeout=30)
            if result.returncode or result.stderr or result.stdout != expected:
                difference = "".join(difflib.unified_diff(expected.splitlines(True), result.stdout.splitlines(True), fromfile="Python", tofile="Rust"))
                raise SystemExit(f"IV user mismatch: {fixture}\n{result.stderr}\n{difference}")
        print(f"live native IV users match all {len(text.splitlines())} Python observations")
    print("IV user expectations are current" if args.check else "generated IV user expectations")

if __name__ == "__main__":
    main()
