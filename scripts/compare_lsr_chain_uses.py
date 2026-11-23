#!/usr/bin/env python3
"""Compare native IV-chain discovery with the pinned Python collection walk.

Instrument _chain_instruction to record operands accepted by describe(wide),
without forming chains or applying profitability. This tests candidate discovery,
not final chain grouping, costs or transformation parity.
"""
from __future__ import annotations
import argparse
from io import StringIO
from pathlib import Path
import subprocess
import sys
from types import SimpleNamespace, MethodType
sys.dont_write_bytecode = True
ROOT = Path(__file__).resolve().parent.parent
REFERENCE = "af583f584cd339bab94fe36ddfd19d3b73b85670"

def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--python-root",type=Path,default=Path(__file__).resolve().parent.parent / "python")
    parser.add_argument("--rust-binary",type=Path,required=True)
    args = parser.parse_args()
    assert subprocess.check_output(["git","-C",str(args.python_root),"rev-parse","HEAD"],text=True).strip() == REFERENCE
    sys.path.insert(0,str(args.python_root))
    from llvm_parse.parser import parse
    from llvm_analysis.loops import function_loops
    from llvm_analysis.recurrence import LoopRecurrences
    from llvm_ir.instructions import Phi
    from llvm_ir.data_layout import DataLayout
    from isel.preparation import lower_geps
    from x86.emit_data import DEFAULT_DATA_LAYOUT
    from isel.strength_reduction import _Instance, _wide_operand, collect_uses, dominator_tree
    fixture = ROOT/"tests/fixtures/lsr_chain_uses.ll"
    module = parse(StringIO(fixture.read_text()))
    expected = []
    uses = loops_checked = 0
    for function in module.functions:
        if not function.basic_blocks:
            continue
        lower_geps(function,DataLayout(DEFAULT_DATA_LAYOUT),scalar_only=True)
        loops = function_loops(function)
        manager = LoopRecurrences(loops)
        dom = dominator_tree(function)
        for loop in loops:
            loops_checked += 1
            latches = [b for b in loop.header.predecessors() if b in loop.blocks]
            if len(latches) != 1:
                expected.append(f"skip\t{function.name}\t{loop.header.name}")
                continue
            latch = latches[0]
            path = [latch]
            while path[-1] is not loop.header:
                path.append(dom.immediate_dominator(path[-1]))
            path.reverse()
            expected.append(f"path\t{function.name}\t{loop.header.name}\t{','.join(b.name for b in path)}")
            scope = SimpleNamespace(loop=loop,latch=latch,dominators=dom,recurrences=manager.of(loop.header))
            scope._scev_described = MethodType(_Instance._scev_described,scope)
            processed = set()
            collect_uses(scope.recurrences,processed)
            def record(_chains,user,operand,_processed):
                nonlocal uses
                wide = _wide_operand(operand)
                if scope.recurrences.describe(wide) is None:
                    return
                slots = ([user.operands.index(latch)-1] if isinstance(user,Phi)
                         else [i for i,v in enumerate(user.operands) if v is operand])
                expected.append(f"use\t{function.name}\t{loop.header.name}\t{user.parent.name}\t{user.parent.instructions.index(user)}\t{operand.name}\t{wide.name}\t{','.join(map(str,slots))}")
                uses += 1
            scope._chain_instruction = record
            _Instance._collect_chains(scope,processed)
    result = subprocess.run([str(args.rust_binary),str(fixture)],capture_output=True,text=True,check=True)
    actual = result.stdout.splitlines()
    if actual != expected:
        import difflib
        print("\n".join(difflib.unified_diff(expected,actual,fromfile="python",tofile="rust")))
        raise AssertionError("chain candidate discovery differs")
    print(f"matched {loops_checked} loops and {uses} candidate operands (including exact slot indices)")
if __name__ == "__main__":
    main()
