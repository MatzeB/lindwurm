#!/usr/bin/env python3
"""Generate modular recurrence algebra expectations from Python llparse."""
from __future__ import annotations

import argparse
import hashlib
import json
import random
import subprocess
import sys
from io import StringIO
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent


def generate(python_root: Path):
    sys.path.insert(0, str(python_root))
    from llvm_analysis.recurrence import Extended, Product, Quotient, MinMax, Rec, Linear, LoopRecurrences, type_bits
    from llvm_ir.values import Value
    from llvm_parse.parser import parse
    from llvm_transform.lsr_formula import linear_quotient

    module = parse(StringIO("declare void @f(i257 %a, i257 %b, i257 %c)\n"))
    arguments = module.functions[0].arguments
    manager = LoopRecurrences([])
    for value in arguments:
        manager.linear(257, 0, [(value, 1)])

    def encode(linear):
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
        return f"{linear.bits}:{linear.constant}:" + ";".join(
            f"{term(value)}={factor}" for value, factor in linear.terms
        )

    randomizer = random.Random(0x1A5)
    lines = ["# op bits destination factor a.constant a.a a.b a.c b.constant b.a b.b b.c expected"]
    for bits in [1, 8, 32, 64, 127, 257]:
        limit = 1 << bits
        samples = [
            ([0, 0, 0, 0], [0, 0, 0, 0], 0),
            ([limit, 1, -1, limit], [0, -1, 1, 0], -1),
            ([-limit - 1, 2, 0, 0], [0, 1, 0, 0], limit + 1),
            ([0, 6, 0, 0], [0, -2, 0, 0], -3),
            ([7, 0, 0, 0], [3, 0, 0, 0], 2),
            ([-(limit >> 1), 0, 0, 0], [-1, 0, 0, 0], -1),
        ]
        for _ in range(8):
            values = [randomizer.randrange(-limit * 4, limit * 4) for _ in range(9)]
            samples.append((values[:4], values[4:8], values[8]))
        for av, bv, factor in samples:
            a = manager.linear(bits, av[0], zip(arguments, av[1:]))
            b = manager.linear(bits, bv[0], zip(arguments, bv[1:]))
            for op in ["linear", "add", "scale", "truncate", "sext", "zext", "quotient", "product", "common", "shared", "product_truncate"]:
                destination = max(1, bits // 2) if op in ("truncate", "product_truncate") else bits * 2 + 1
                if op == "linear": result = a
                elif op == "add": result = manager.add(a, b, factor)
                elif op == "scale": result = manager.scale(a, factor)
                elif op == "truncate": result = manager.linear(destination, a.constant, a.terms)
                elif op in ("sext", "zext"): result = manager.extend_linear(a, op == "sext", destination)
                elif op == "product": result = manager.multiply(a, b)
                elif op == "common": result = manager.add(a, manager.multiply(a, b))
                elif op == "shared": result = manager.add(manager.multiply(a, b), manager.multiply(a, manager.add(b, manager.linear(bits, 1))))
                elif op == "product_truncate":
                    product = manager.multiply(a, b)
                    result = manager.linear(destination, product.constant, product.terms)
                else: result = linear_quotient(a, b)
                expected = ("none" if result is None else str(result)) if op == "quotient" else encode(result)
                lines.append("\t".join(map(str, [op, bits, destination, factor, *av, *bv, expected])))
    text = "\n".join(lines) + "\n"
    sources = ["llvm_analysis/recurrence.py", "llvm_transform/lsr_formula.py"]
    manifest = {
        "python_revision": subprocess.check_output(["git", "-C", str(python_root), "rev-parse", "HEAD"], text=True).strip(),
        "inputs": {name: hashlib.sha256((python_root / name).read_bytes()).hexdigest() for name in sources},
        "cases": len(lines) - 1,
        "output_sha256": hashlib.sha256(text.encode()).hexdigest(),
    }
    return text, json.dumps(manifest, indent=2) + "\n"


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--python-root", type=Path, default=Path(__file__).resolve().parent.parent / "python")
    parser.add_argument("--check", action="store_true")
    args = parser.parse_args()
    outputs = generate(args.python_root.resolve())
    paths = [ROOT / "tests/fixtures/python_recurrence_algebra.tsv", ROOT / "tests/fixtures/python_recurrence_algebra.json"]
    for path, content in zip(paths, outputs):
        if args.check:
            # The manifest records provenance at generation time. Check the results.
            if path.suffix == '.json':
                continue
            if path.read_text() != content:
                raise SystemExit(f"out of date: {path}")
        else:
            path.write_text(content)
    print("recurrence algebra expectations are current" if args.check else "generated recurrence algebra expectations")


if __name__ == "__main__":
    main()
