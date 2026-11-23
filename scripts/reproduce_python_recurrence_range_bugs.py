#!/usr/bin/env python3
"""Reproduce PY-012/PY-013 using read-only Python source and in-memory IR."""
import argparse
import hashlib
import json
import subprocess
import sys
from io import StringIO
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
parser = argparse.ArgumentParser(description=__doc__)
parser.add_argument("--python-root", type=Path, default=Path(__file__).resolve().parent.parent / "python")
parser.add_argument("--opt", type=Path)
args = parser.parse_args()
python_root = args.python_root.resolve()
sys.path.insert(0, str(python_root))
from llvm_analysis.loops import function_loops
from llvm_analysis.recurrence import LoopRecurrences, Rec
from llvm_parse.parser import parse

fixture = ROOT / "tests/fixtures/recurrence_range_bugs.ll"
source = fixture.read_text()
if args.opt:
    subprocess.run([str(args.opt), "-passes=verify", "-disable-output", str(fixture)], check=True)
module = parse(StringIO(source))
counts = {}
bypass_range = None
for function in module.functions:
    loops = function_loops(function)
    manager = LoopRecurrences(loops)
    counts[function.name] = manager.max_backedge_count(loops[0].header)
    if function.name == "bypass":
        header = loops[0].header
        iv = next(instruction for block in function for instruction in block if instruction.name == "iv")
        expression = manager.of(header).describe(iv)
        form = manager.linear(8, 0, [(Rec(header, expression.start, expression.step), 1)])
        bypass_range = manager.value_range(form, False, header)
        assert bypass_range == (0, 2), bypass_range
assert counts == {"overshoot": 3, "bypass": 2}, counts
counter = 0
actual = 0
seen = set()
while counter < 250:
    assert counter not in seen
    seen.add(counter)
    counter = (counter + 100) & 255
    actual += 1
assert actual == 23 and counter == 252
print(json.dumps({
    "python_revision": subprocess.check_output(["git", "-C", str(python_root), "rev-parse", "HEAD"], text=True).strip(),
    "fixture": str(fixture.relative_to(ROOT)),
    "source_sha256": hashlib.sha256(source.encode()).hexdigest(),
    "llvm_verified": args.opt is not None,
    "PY-012": {"python_max_backedges": counts["overshoot"], "actual_backedges": actual, "exit_counter": counter, "reason": "The third update wraps to 44; the loop reaches 252 after 23 backedges."},
    "PY-013": {"python_max_backedges": counts["bypass"], "choose": False, "actual_backedges": "unbounded", "python_counter_range": bypass_range, "actual_counter_range": [0, 255], "reason": "Every iteration goes through slow; the exit test on fast is never evaluated."},
}, indent=2))
