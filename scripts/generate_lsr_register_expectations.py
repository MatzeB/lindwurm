#!/usr/bin/env python3
"""Record actual Python Registers results, including optional any-extension queries."""
from __future__ import annotations
import argparse
import difflib
import hashlib
import json
import subprocess
import sys
from io import StringIO
from pathlib import Path
sys.dont_write_bytecode=True
from generate_loop_recurrence_expectations import FIXTURES as DESCRIPTION_FIXTURES
ROOT=Path(__file__).resolve().parent.parent
FIXTURES=[*DESCRIPTION_FIXTURES, "lsr_registers.ll"]

def generate(python_root, extensions=False, refinements=None):
    refinements=[] if refinements is None else refinements
    sys.path.insert(0,str(python_root))
    from llvm_analysis.loops import function_loops
    from llvm_analysis.recurrence import Extended, Product, Quotient, MinMax, Rec, Linear, LoopRecurrences, type_bits, wrap
    from llvm_ir.values import Value
    from llvm_ir.data_layout import DataLayout
    from llvm_parse.parser import parse
    from isel.preparation import lower_geps
    from llvm_transform.lsr_formula import Registers
    from llvm_print.print import print_context,print_type
    from x86.target_info import DEFAULT_DATA_LAYOUT
    lines=[]
    hashes={}
    for fixture in [*FIXTURES, *(["lsr_extensions.ll"] if extensions else [])]:
        source=(ROOT/"tests/fixtures"/fixture).read_text()
        hashes[fixture]=hashlib.sha256(source.encode()).hexdigest()
        module=parse(StringIO(source))
        for function in module.functions:
            if not function.basic_blocks:continue
            original={v.name for v in [*function.arguments,*(i for b in function for i in b)] if v.name is not None}
            lower_geps(function,scalar_only=True)
            loops=function_loops(function)
            manager=LoopRecurrences(loops)
            def encode(form):
                def term(value):
                    if isinstance(value,Value):return value.name
                    if isinstance(value,Rec):return f"r{value.header.name}({encode(value.start)};{encode(value.step)})"
                    if isinstance(value,MinMax):return f"{value.kind}{value.bits}("+",".join(sorted(encode(o) for o in value.operands))+")"
                    if isinstance(value,Quotient):return f"q{value.divisor}({encode(value.numerator)})"
                    if isinstance(value,Product):return f"p{value.bits}("+",".join(sorted(f"l({encode(f)})" if isinstance(f,Linear) else term(f) for f in value.factors))+")"
                    assert isinstance(value,Extended),value
                    inner=value.value
                    if isinstance(inner,Value):inner=manager.linear(type_bits(inner.type),0,[(inner,1)])
                    return f"{'s' if value.signed else 'u'}{value.bits}({encode(inner)})"
                return f"{form.bits}:{form.constant}:"+";".join(sorted(f"{term(v)}={c}" for v,c in form.terms))
            def register(value):
                if value is None:return ["-"]
                out=StringIO();print_type(print_context(out,module),value.type)
                return [out.getvalue(),value.base.name if value.base is not None else "-",encode(value.start),encode(value.step)]
            for loop in loops:
                analysis=manager.of(loop.header)
                registers=Registers(analysis)
                for value in [*function.arguments,*(i for b in function for i in b)]:
                    if value.name is None or value.name not in original:continue
                    expression=analysis.describe_any(value)
                    if expression is None:continue
                    prefix=[fixture,function.name,loop.header.name,value.name]
                    if extensions:
                        narrow=registers.bits(expression)
                        for bits in [narrow+1,2*narrow,2*narrow+1]:
                            result=registers.any_extend(expression,bits)
                            key=[*prefix,"extend",str(bits)]
                            lines.append("\t".join([*key,*register(result)]))
                            if result is not None:
                                def fold_constant_extensions(form):
                                    constant=form.constant
                                    terms=[]
                                    for term,factor in form.terms:
                                        if isinstance(term,Extended) and isinstance(term.value,Linear) and not term.value.terms:
                                            c=wrap(term.value.constant,term.value.bits) if term.signed else term.value.constant % (1 << term.value.bits)
                                            constant+=factor*c
                                        else:terms.append((term,factor))
                                    return manager.linear(form.bits,constant,terms)
                                from llvm_analysis.recurrence import Expression
                                folded=Expression(result.type,fold_constant_extensions(result.start),fold_constant_extensions(result.step),result.base)
                                if folded!=result:refinements.append("\t".join([*key,*register(folded)]))
                        continue
                    parts=registers.subexpressions(expression)
                    constant=registers.constant_value(expression)
                    unknown=registers.unknown_value(expression)
                    outer=registers.outer_recurrence(expression)
                    lines.append("\t".join([*prefix,"summary",str(registers.is_zero(expression)).lower(),str(constant) if constant is not None else "-",unknown.name if unknown is not None else "-",outer.header.name if outer else "-",str(len(parts))]))
                    for index,part in enumerate(parts):lines.append("\t".join([*prefix,"part",str(index),*register(part)]))
                    for divisor in [0,1,-1,2,-2,3,8]:lines.append("\t".join([*prefix,"divide",str(divisor),*register(registers.exact_divide(expression,divisor))]))
    text="\n".join(lines)+"\n"
    inputs=["llvm_transform/lsr_formula.py","llvm_analysis/recurrence.py","llvm_analysis/loops.py","isel/preparation.py"]
    manifest=dict(python_revision=subprocess.check_output(["git","-C",str(python_root),"rev-parse","HEAD"],text=True).strip(),inputs={f:hashlib.sha256((python_root/f).read_bytes()).hexdigest() for f in inputs},fixtures=hashes,observations=len(lines),descriptions=sum(r.split("\t")[4]=="summary" for r in lines),output_sha256=hashlib.sha256(text.encode()).hexdigest())
    if extensions:
        manifest["descriptions"]=len({tuple(r.split("\t")[:4]) for r in lines})
        manifest["constant_extension_refinements"]={"count":len(refinements),"reason":"The native arena folds extensions of constant forms; alternatives are computed by constant folding in Python's algebra, without Rust output.","output_sha256":hashlib.sha256(("\n".join(refinements)+"\n").encode()).hexdigest()}
        manifest["mode"]="Register any-extension, including guard-independent range distribution"
    return text,json.dumps(manifest,indent=2)+"\n"

def main():
    parser=argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--python-root",type=Path,default=Path(__file__).resolve().parent.parent / "python")
    parser.add_argument("--check",action="store_true")
    parser.add_argument("--rust-binary",type=Path)
    parser.add_argument("--extend",action="store_true")
    args=parser.parse_args()
    refinements=[]
    text,manifest=generate(args.python_root.resolve(),args.extend,refinements)
    stem="python_lsr_extensions" if args.extend else "python_lsr_registers"
    outputs=[("tsv",text),("json",manifest)]
    if args.extend:outputs.append(("refinements.tsv","\n".join(refinements)+"\n"))
    for ext,content in outputs:
        path=ROOT/"tests/fixtures"/f"{stem}.{ext}"
        if args.check:
            # The manifest records provenance at generation time. Check the results.
            if path.suffix == '.json':
                continue
            if path.read_text()!=content:raise SystemExit(f"out of date: {path}")
        else:path.write_text(content)
    if args.rust_binary:
        for fixture in [*FIXTURES, *(["lsr_extensions.ll"] if args.extend else [])]:
            alternatives={tuple(row.split("\t")[:6]):row for row in refinements}
            expected="\n".join("\t".join(alternatives.get(tuple(row.split("\t")[:6]),row).split("\t")[1:]) for row in text.splitlines() if row.split("\t")[0]==fixture)+"\n"
            result=subprocess.run([str(args.rust_binary.resolve(strict=True)),str(ROOT/"tests/fixtures"/fixture)],capture_output=True,text=True,timeout=30)
            if result.returncode or result.stderr or result.stdout!=expected:
                diff="".join(difflib.unified_diff(expected.splitlines(True),result.stdout.splitlines(True),fromfile="Python",tofile="Rust"))
                raise SystemExit(f"register mismatch: {fixture}\n{result.stderr}\n{diff}")
        print(f"live native registers match {len(text.splitlines())} Python observations ({len(refinements)} constant-extension normalizations)")
    print("register expectations are current" if args.check else "generated register expectations")
if __name__=="__main__":main()
