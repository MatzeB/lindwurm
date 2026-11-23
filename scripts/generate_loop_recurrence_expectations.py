#!/usr/bin/env python3
"""Record native-value recurrence descriptions from the pinned Python reference."""
from __future__ import annotations

import argparse
import difflib
import hashlib
import json
import subprocess
import sys
from io import StringIO
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
FIXTURES = ["recurrence_expressions.ll", "recurrence_merges.ll", "recurrence_invariants.ll", "recurrence_entries.ll", "recurrence_products.ll", "recurrence_quotients.ll", "recurrence_minmax.ll", "recurrence_enclosing.ll", "recurrence_extensions.ll", "recurrence_shifted.ll"]


def generate(python_root: Path, extended: bool = False, refinements: list[str] | None = None):
    sys.path.insert(0, str(python_root))
    from llvm_analysis.loops import function_loops
    from llvm_analysis.recurrence import _Extension, Extended, Product, Quotient, MinMax, Rec, Linear, LoopRecurrences, type_bits
    from llvm_ir.values import Value
    from llvm_ir.types import IntegerType
    from llvm_ir.data_layout import DataLayout
    from llvm_parse.parser import parse
    from isel.preparation import lower_geps
    from x86.emit_data import DEFAULT_DATA_LAYOUT

    lines = []
    refinements = [] if refinements is None else refinements
    hashes = {}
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
                terms = sorted(f"{term(value)}={coefficient}" for value, coefficient in form.terms)
                return f"{form.bits}:{form.constant}:" + ";".join(terms)

            values = [*function.arguments, *(instruction for block in function for instruction in block)]
            for loop in loops:
                analysis = manager.of(loop.header)
                for value in values:
                    if value.name is None or value.name not in original_names:
                        continue
                    if extended and not isinstance(value.type, IntegerType):
                        continue
                    queries = [(True, 2 * type_bits(value.type) + 1), (False, 2 * type_bits(value.type) + 1)] if extended else [(None, None)]
                    for signed, bits in queries:
                        expression = analysis._describe(value, _Extension(signed, bits)) if extended else analysis.describe_any(value)
                        if expression is None:
                            continue
                        base = expression.base.name if expression.base is not None else "-"
                        prefix = [str(signed).lower(), str(bits)] if extended else []
                        key = [fixture, function.name, loop.header.name, value.name, *prefix]
                        row = [*key, str(analysis.varies(expression)).lower(), base, encode(expression.start), encode(expression.step)]
                        lines.append("\t".join(row))
                        if extended and expression.is_invariant() and not expression.start.constant and len(expression.start.terms) == 1:
                            term, coefficient = expression.start.terms[0]
                            opaque = coefficient == 1 and isinstance(term, Extended) and term.value is value
                            normal = analysis.describe(value) if opaque else None
                            if normal is not None and normal.is_invariant() and normal.base is None and manager.value_range(normal.start, signed, loop.header) is not None:
                                # This reference-derived alternative is an exact extension of
                                # an already invariant ordinary description. Python's direct
                                # extended query conservatively leaves that SSA value opaque.
                                start = manager.extend_linear(normal.start, signed, bits)
                                candidate = [*key, "false", "-", encode(start), encode(manager.linear(bits))]
                                if candidate != row:
                                    refinements.append("\t".join(candidate))
    text = "\n".join(lines) + "\n"
    sources = ["llvm_analysis/recurrence.py", "llvm_analysis/loops.py", "isel/preparation.py"]
    manifest = {
        "python_revision": subprocess.check_output(["git", "-C", str(python_root), "rev-parse", "HEAD"], text=True).strip(),
        "inputs": {name: hashlib.sha256((python_root / name).read_bytes()).hexdigest() for name in sources},
        "fixtures": hashes,
        "descriptions": len(lines),
        "output_sha256": hashlib.sha256(text.encode()).hexdigest(),
    }
    if extended:
        manifest["queries"] = "sign/zero extension to twice the source width plus one"
        manifest["invariant_refinements"] = len(refinements)
        manifest["refinements_sha256"] = hashlib.sha256(("\n".join(refinements) + "\n").encode()).hexdigest()
    return text, json.dumps(manifest, indent=2) + "\n"


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--python-root", type=Path, default=Path(__file__).resolve().parent.parent / "python")
    parser.add_argument("--check", action="store_true")
    parser.add_argument("--rust-binary", type=Path, help="Also compare live native diagnostic output")
    parser.add_argument("--extended", action="store_true", help="Record direct sign/zero-extended reads")
    args = parser.parse_args()
    refinements = []
    outputs = list(generate(args.python_root.resolve(), extended=args.extended, refinements=refinements))
    stem = "python_extended_recurrences" if args.extended else "python_loop_recurrences"
    paths = [ROOT / "tests/fixtures" / f"{stem}.tsv", ROOT / "tests/fixtures" / f"{stem}.json"]
    if args.extended:
        paths.append(ROOT / "tests/fixtures/python_extended_recurrence_refinements.tsv")
        outputs.append("\n".join(refinements) + "\n")
    for path, content in zip(paths, outputs):
        if args.check:
            if path.read_text() != content:
                raise SystemExit(f"out of date: {path}")
        else:
            path.write_text(content)
    if args.rust_binary:
        binary = args.rust_binary.resolve(strict=True)
        for fixture in FIXTURES:
            alternatives = {tuple(row.split("\t")[:6]): row for row in refinements}
            expected_rows = [alternatives.get(tuple(row.split("\t")[:6]), row) for row in outputs[0].splitlines() if row.split("\t")[0] == fixture]
            expected = "\n".join("\t".join(row.split("\t")[1:]) for row in expected_rows) + "\n"
            result = subprocess.run([str(binary), str(ROOT / "tests/fixtures" / fixture), *(["--extended"] if args.extended else [])], capture_output=True, text=True, timeout=30)
            if result.returncode or result.stderr or result.stdout != expected:
                difference = "".join(difflib.unified_diff(expected.splitlines(True), result.stdout.splitlines(True), fromfile="Python", tofile="Rust"))
                raise SystemExit(f"native description mismatch: {fixture}\n{result.stderr}\n{difference}")
        if args.extended:
            print(f"live native extended descriptions checked against {len(outputs[0].splitlines())} Python queries ({len(refinements)} reference-derived invariant refinements)")
        else:
            print(f"live native descriptions match Python on {len(outputs[0].splitlines())} values")
    print("loop recurrence expectations are current" if args.check else "generated loop recurrence expectations")


if __name__ == "__main__":
    main()
