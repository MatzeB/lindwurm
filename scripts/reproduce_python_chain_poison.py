#!/usr/bin/env python3
"""Expose chain generation reusing a poison-producing nsw head.

Checks the actual helper's strict def-use graph at a known overflowing first
iteration. LLVM verification checks structure, not transformation correctness;
no full automatic-pipeline selection or optimizer-output claim is made.
"""
from __future__ import annotations
import argparse
from io import StringIO
from pathlib import Path
import subprocess
import sys
from types import SimpleNamespace
sys.dont_write_bytecode=True

def main():
    parser=argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--python-root",type=Path,default=Path(__file__).resolve().parent.parent / "python")
    parser.add_argument("--opt",type=Path)
    parser.add_argument("--output",type=Path)
    parser.add_argument("--expect-fixed",action="store_true")
    args=parser.parse_args()
    sys.path.insert(0,str(args.python_root))
    from llvm_parse.parser import parse
    from llvm_analysis.loops import function_loops
    from llvm_analysis.recurrence import LoopRecurrences
    from llvm_ir.instructions import Add, FLAG_NSW, Store
    from llvm_ir.names import Namer
    from llvm_transform.strength_reduction import _Instance,collect_uses,dominator_tree
    from llvm_transform.lsr_expand import Expander
    from x86.strength_reduction import X86StrengthReductionPolicy
    from x86.gen.features import X86Feature
    from llvm_print.print import print_context,print_module
    source=(Path(__file__).resolve().parent.parent/"tests/fixtures/lsr_chain_poison.ll").read_text()
    module=parse(StringIO(source))
    function=module.symbols["f"]
    values={i.name:i for b in function for i in b if i.name is not None}
    head=values["head"]
    assert head.flags & FLAG_NSW
    initial=head.operands[0].operands[0].value
    multiplier=head.operands[1].value
    assert initial*multiplier>2**31-1
    j=values["j"]
    stores=[i for b in function for i in b if isinstance(i,Store) and i.operands[1].name in ("one","two")]
    assert len(stores)==2
    assert all(isinstance(i.operands[0],Add) and i.operands[0].operands[0] is j for i in stores)
    initial_j=j.operands[0].value
    assert [initial_j+i.operands[0].operands[1].value for i in stores]==[2,6]
    def strict_head_dependency(value):
        pending=[value];seen=set()
        while pending:
            v=pending.pop()
            if v is head:return True
            if id(v) in seen:continue
            seen.add(id(v))
            if isinstance(v,Add):pending.extend(v.operands)
        return False
    assert not any(strict_head_dependency(i.operands[0]) for i in stores)
    loops=function_loops(function);(loop,)=loops;manager=LoopRecurrences(loops)
    dom=dominator_tree(function);namer=Namer(function)
    instance=_Instance(loop,next(b for b in loop.header.predecessors() if b not in loop.blocks),loop.header,dom,X86StrengthReductionPolicy(SimpleNamespace(features=X86Feature(0))),namer,manager)
    processed=set();collect_uses(instance.recurrences,processed);instance._collect_chains(processed)
    instance.expander=Expander(manager,dom,namer)
    for chain in instance.chains:instance._generate_chain(chain,[])
    bad=sum(strict_head_dependency(i.operands[0]) for i in stores)
    out=StringIO();print_module(print_context(out,module),module);transformed=out.getvalue()
    if args.output:args.output.write_text(transformed)
    if args.opt:
        for label,text in [("original",source),("transformed",transformed)]:
            subprocess.run([str(args.opt),"-passes=verify","-disable-output","-"],input=text,text=True,check=True,capture_output=True)
            print(f"LLVM verifies {label}")
    if args.expect_fixed:assert bad==0,f"{bad} defined stores now depend on overflowing nsw head"
    else:assert bad==2,"recorded failure no longer reproduces; inspect the reference fix"
    print(f"{bad} previously defined stores now strictly depend on {initial} * {multiplier} with nsw; original first-iteration values are 2 and 6")
if __name__=="__main__":main()
