#!/usr/bin/env python3
"""Compare actual Python chain grouping, constant deltas and user sets.

All candidate chains are inspected, including heuristic rejections. Symbolic
increments are tagged rather than text-compared; this is not a generation or
final transformation equivalence test.
"""
from __future__ import annotations
import argparse
from io import StringIO
from pathlib import Path
import subprocess
import sys
sys.dont_write_bytecode = True
from compare_lsr_chain_uses import ROOT, REFERENCE

def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--python-root",type=Path,default=Path(__file__).resolve().parent.parent / "python")
    parser.add_argument("--rust-binary",type=Path,required=True)
    args = parser.parse_args()
    assert subprocess.check_output(["git","-C",str(args.python_root),"rev-parse","HEAD"],text=True).strip() == REFERENCE
    sys.path.insert(0,str(args.python_root))
    from llvm_parse.parser import parse
    from llvm_analysis.loops import function_loops
    from llvm_analysis.recurrence import LoopRecurrences, Expression
    from llvm_ir.values import Value
    from llvm_ir.instructions import Phi
    from llvm_ir.data_layout import DataLayout
    from isel.preparation import lower_geps
    from x86.emit_data import DEFAULT_DATA_LAYOUT
    from isel.strength_reduction import _Instance, _wide_operand, collect_uses, dominator_tree
    fixture = ROOT/"tests/fixtures/lsr_chain_uses.ll"
    module = parse(StringIO(fixture.read_text()))
    expected=[]
    count=retained=links=0
    for function in module.functions:
        if not function.basic_blocks:
            continue
        lower_geps(function,DataLayout(DEFAULT_DATA_LAYOUT),scalar_only=True)
        loops=function_loops(function)
        manager=LoopRecurrences(loops)
        dom=dominator_tree(function)
        ranks={id(i):(bidx,index) for bidx,b in enumerate(function) for index,i in enumerate(b)}
        def position(i): return f"{i.parent.name}.{i.parent.instructions.index(i)}"
        def users(values): return ",".join(position(i) for i in sorted(values,key=lambda i:ranks[id(i)]))
        for loop in loops:
            latches=[b for b in loop.header.predecessors() if b in loop.blocks]
            if len(latches)!=1:
                expected.append(f"skip\t{function.name}\t{loop.header.name}")
                continue
            preheader=next(b for b in loop.header.predecessors() if b not in loop.blocks)
            instance=_Instance(loop,preheader,latches[0],dom,None,lambda stem:stem,manager)
            processed=set()
            collect_uses(instance.recurrences,processed)
            candidates=[]
            original=instance._profitable_chain
            def observe(chain):
                profitable=original(chain)
                candidates.append((chain,profitable))
                return profitable
            instance._profitable_chain=observe
            instance._collect_chains(processed)
            for index,(chain,profitable) in enumerate(candidates):
                count+=1
                retained+=int(profitable)
                base=("constant" if chain.base is None else f"value:{chain.base.name}" if isinstance(chain.base,Value)
                      else "expression" if isinstance(chain.base,Expression) else "term")
                source=chain.source.name if chain.source is not None else "-"
                expected.append(f"chain\t{function.name}\t{loop.header.name}\t{index}\t{base}\t{int(profitable)}\t{source}\t{len(chain.increments)}\t{users(chain.near_users)}\t{users(chain.far_users)}")
                for link_index,link in enumerate(chain.increments):
                    links+=1
                    wide=_wide_operand(link.operand)
                    constant=instance.registers.constant_value(link.increment)
                    delta=f"c:{constant}" if constant is not None else "v"
                    slots=([link.user.operands.index(latches[0])-1] if isinstance(link.user,Phi)
                           else [i for i,v in enumerate(link.user.operands) if v is link.operand])
                    expected.append(f"link\t{function.name}\t{loop.header.name}\t{index}\t{link_index}\t{position(link.user)}\t{link.operand.name}\t{wide.name}\t{delta}\t{','.join(map(str,slots))}")
    result=subprocess.run([str(args.rust_binary),str(fixture),"--groups"],capture_output=True,text=True,check=True)
    actual=result.stdout.splitlines()
    if actual!=expected:
        import difflib
        print("\n".join(difflib.unified_diff(expected,actual,fromfile="python",tofile="rust")))
        raise AssertionError("chain grouping differs")
    print(f"matched {count} chains, {links} links, {retained} profitable sources; constant deltas and near/far users agree")
if __name__=="__main__": main()
