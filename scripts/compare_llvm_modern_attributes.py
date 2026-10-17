#!/usr/bin/env python3
"""Compare recently added attribute kinds, placement and contracts with opt.

Positive Rust output is verified by LLVM as well. Negative syntax errors and
crashes are failures, rather than evidence of semantic rejection.
"""
from __future__ import annotations
import argparse
import subprocess
import tempfile
from pathlib import Path


def cases():
    result=[]
    for name in ["hybrid_patchable","nodivergencesource","sanitize_type","sanitize_numerical_stability","sanitize_realtime","sanitize_realtime_blocking","coro_elide_safe"]:
        result += [
            (name, f"declare void @f() {name}\n", True),
            (f"{name}-return", f"declare {name} i32 @f()\n", False),
            (f"{name}-parameter", f"declare void @f(i32 {name})\n", False),
            (f"{name}-call", f"declare void @callee()\ndefine void @f() {{ call void @callee() {name}\n ret void }}\n", True),
        ]
    for ty in ["i8","float","ptr","{i32}","void"]:
        result.append((f"noext-return-{ty}",f"declare noext {ty} @f()\n",True))
        if ty != "void": result.append((f"noext-parameter-{ty}",f"declare void @f({ty} noext)\n",True))
    for ty in ["ptr","i32","<2 x ptr>"]:
        result.append((f"dead-on-return-{ty}",f"declare void @f({ty} dead_on_return)\n",ty=="ptr"))
    result += [
        ("dead-on-return-position","declare dead_on_return ptr @f()\n",False),
        ("realtime-conflict","declare void @f() sanitize_realtime sanitize_realtime_blocking\n",False),
        ("group-conflict","declare void @f() sanitize_realtime #0\nattributes #0 = { sanitize_realtime_blocking }\n",False),
        ("call-conflict","declare void @callee()\ndefine void @f() { call void @callee() sanitize_realtime sanitize_realtime_blocking\n ret void }\n",False),
        ("noext-mixed","declare noext zeroext i8 @f(i8 noext signext)\n",True),
        ("noext-function-position","declare void @f() noext\n",False),
        ("alignstack-return","declare alignstack(8) i32 @f()\n",True),
    ]
    return result


def main():
    parser=argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--opt",default="opt")
    parser.add_argument("--rust-binary",type=Path,required=True)
    parser.add_argument("paths",nargs="*",type=Path)
    args=parser.parse_args()
    binary=args.rust_binary.resolve(strict=True)
    inputs=cases()+[(str(p),p.read_text(),True) for p in args.paths]
    failures=0
    with tempfile.TemporaryDirectory(prefix="llparse-modern-attributes-") as directory:
        path=Path(directory)/"input.ll"
        printed=Path(directory)/"printed.ll"
        for name,source,expected in inputs:
            path.write_text(source)
            llvm=subprocess.run([args.opt,"-passes=verify","-disable-output",str(path)],capture_output=True,text=True,timeout=30)
            rust=subprocess.run([str(binary),"--print",str(path)],capture_output=True,text=True,timeout=30)
            bad_exit=llvm.returncode not in (0,1) or rust.returncode not in (0,1)
            semantic_llvm_error=any(message in llvm.stderr for message in ("input module is broken", "this attribute does not apply to return values", "this attribute does not apply to parameters", "this attribute does not apply to functions"))
            bad_diagnostic=(llvm.returncode and not semantic_llvm_error) or (not expected and "InvalidAttribute" not in rust.stderr)
            if bad_exit or bad_diagnostic or (llvm.returncode==0,rust.returncode==0)!=(expected,expected):
                failures+=1
                print(f"mismatch {name}: expected={expected}, LLVM={llvm.returncode}, Rust={rust.returncode}\n{source}\n{llvm.stderr}\n{rust.stderr}")
                continue
            if expected:
                printed.write_text(rust.stdout)
                verify=subprocess.run([args.opt,"-passes=verify","-disable-output",str(printed)],capture_output=True,text=True,timeout=30)
                if verify.returncode:
                    failures+=1
                    print(f"invalid Rust output {name}:\n{rust.stdout}\n{verify.stderr}")
    print(subprocess.run([args.opt,"--version"],capture_output=True,text=True,check=True).stdout.strip())
    print(f"matching modern attributes: {len(inputs)-failures}/{len(inputs)}")
    return int(bool(failures))


if __name__=="__main__":
    raise SystemExit(main())
