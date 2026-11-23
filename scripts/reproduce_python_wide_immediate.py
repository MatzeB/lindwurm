#!/usr/bin/env python3
"""Reproduce Registers.extract_immediate losing high bits (PY-016)."""
import hashlib
import json
import subprocess
import sys
from io import StringIO
from pathlib import Path
sys.dont_write_bytecode = True
root = Path(__file__).resolve().parent.parent / "python"
sys.path.insert(0, str(root))
from llvm_analysis.loops import function_loops
from llvm_analysis.recurrence import Expression, LoopRecurrences
from llvm_ir.types import IntegerType
from llvm_parse.parser import parse
from isel.lsr_formula import Registers
fixture = Path(__file__).resolve().parent.parent / "tests/fixtures/lsr_fixups.ll"
module = parse(StringIO(fixture.read_text()))
loop = function_loops(module.functions[0])[0]
rec = LoopRecurrences([loop]).of(loop.header)
registers = Registers(rec)
observations = []
for original in [7, (1 << 80) + 7, (1 << 80)]:
    expression = Expression(IntegerType(128), rec.linear(128, original), rec.linear(128, 0))
    immediate, rest = registers.extract_immediate(expression)
    reconstructed = (rest.start.constant + immediate) % (1 << 128)
    observations.append(dict(original=str(original), immediate=immediate, remainder=str(rest.start.constant), reconstructed=str(reconstructed), correct=reconstructed == original))
assert [row["correct"] for row in observations] == [True, False, True]
print(json.dumps(dict(python_revision=subprocess.check_output(["git", "-C", str(root), "rev-parse", "HEAD"], text=True).strip(), source_sha256=hashlib.sha256((root / "isel/lsr_formula.py").read_bytes()).hexdigest(), observations=observations), indent=2))
