#!/usr/bin/env python3
"""Isolate recursive IVUsers traversal after warming all recurrence descriptions."""
import argparse
import json
import subprocess
import sys
from io import StringIO
from pathlib import Path
parser = argparse.ArgumentParser(description=__doc__)
parser.add_argument("--python-root", type=Path, default=Path(__file__).resolve().parent.parent / "python")
parser.add_argument("--length", type=int, default=8192)
parser.add_argument("--opt", type=Path)
args = parser.parse_args()
python_root = args.python_root.resolve()
sys.path.insert(0, str(python_root))
from llvm_analysis.loops import function_loops
from llvm_analysis.recurrence import LoopRecurrences
from llvm_parse.parser import parse
from isel.strength_reduction import collect_uses
source = "declare void @sink(i64)\ndefine void @f(i1 %again) {\nentry: br label %loop\nloop:\n%iv = phi i64 [ 0, %entry ], [ %next, %loop ]\n"
for index in range(args.length):
    operand = "iv" if index == 0 else f"v{index - 1}"
    source += f"%v{index} = add i64 %{operand}, 1\n"
source += f"%next = add i64 %iv, 1\ncall void @sink(i64 %v{args.length - 1})\nbr i1 %again, label %loop, label %exit\nexit: ret void\n}}\n"
if args.opt:
    subprocess.run([str(args.opt), "-passes=verify", "-disable-output", "-"], input=source, text=True, capture_output=True, check=True)
module = parse(StringIO(source))
function = next(function for function in module.functions if function.basic_blocks)
loop = function_loops(function)[0]
analysis = LoopRecurrences([loop]).of(loop.header)
warmed = 0
for block in function:
    for instruction in block:
        analysis.describe_any(instruction)
        warmed += 1
processed = set()
try:
    uses = collect_uses(analysis, processed)
except RecursionError as error:
    result = {"status": "RecursionError", "message": str(error)}
else:
    result = {"status": "success", "uses": len(uses)}
print(json.dumps({
    "python_revision": subprocess.check_output(["git", "-C", str(python_root), "rev-parse", "HEAD"], text=True).strip(),
    "length": args.length,
    "recursion_limit": sys.getrecursionlimit(),
    "warmed_instructions": warmed,
    "processed_instructions": len(processed),
    "llvm_verified": args.opt is not None,
    "result": result,
}, indent=2))
