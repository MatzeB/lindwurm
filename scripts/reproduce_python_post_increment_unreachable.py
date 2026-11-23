#!/usr/bin/env python3
"""Reproduce post-increment dominance lookup on an unreachable user (PY-015)."""
import argparse
import hashlib
import json
import subprocess
import sys
from io import StringIO
from pathlib import Path
from types import SimpleNamespace
ROOT = Path(__file__).resolve().parent.parent
parser = argparse.ArgumentParser(description=__doc__)
parser.add_argument("--python-root", type=Path, default=Path(__file__).resolve().parent.parent / "python")
parser.add_argument("--opt", type=Path)
args = parser.parse_args()
python_root = args.python_root.resolve()
sys.path.insert(0, str(python_root))
from llvm_analysis.loops import function_loops
from llvm_analysis.recurrence import LoopRecurrences
from llvm_parse.parser import parse
from isel.strength_reduction import collect_uses, dominator_tree, _Instance
fixture = ROOT / "tests/fixtures/lsr_use_unreachable.ll"
source = fixture.read_text()
if args.opt:
    subprocess.run([str(args.opt), "-passes=verify", "-disable-output", str(fixture)], check=True)
module = parse(StringIO(source))
function = module.functions[0]
loop = function_loops(function)[0]
analysis = LoopRecurrences([loop]).of(loop.header)
latch = next(block for block in loop.header.predecessors() if block in loop.blocks)
scope = SimpleNamespace(blocks=loop.blocks, latch=latch, dominators=dominator_tree(function))
uses = collect_uses(analysis)
reports = []
for use in uses:
    try:
        post = _Instance._should_use_post_increment(scope, use)
    except KeyError as error:
        report = {"user_block": use.user.parent.name, "exception": "KeyError", "missing_block": getattr(error.args[0], "name", None)}
    else:
        report = {"user_block": use.user.parent.name, "post_increment": post}
    reports.append(report)
assert any(report.get("missing_block") == "dead" for report in reports), reports
assert any(report.get("user_block") == "exit" and report.get("post_increment") is True for report in reports), reports
print(json.dumps({
    "python_revision": subprocess.check_output(["git", "-C", str(python_root), "rev-parse", "HEAD"], text=True).strip(),
    "fixture": str(fixture.relative_to(ROOT)),
    "source_sha256": hashlib.sha256(source.encode()).hexdigest(),
    "llvm_verified": args.opt is not None,
    "observations": reports,
}, indent=2))
