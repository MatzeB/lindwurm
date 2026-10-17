#!/usr/bin/env python3
"""Compare assumption schemas with opt, recording the known LLVM-008 gap.

Positive Rust output is independently verified by opt. The two malformed inputs
following ignore/string facts must be rejected by Rust even when LLVM's verifier
skips them; these are reported separately from matching cases. Legacy attribute
tags from pre-LLVM-21 catalogues are outside this LLVM-21 comparison.
"""
from __future__ import annotations
import argparse
import subprocess
import tempfile
from pathlib import Path


def source(bundle: str, target: str = "llvm.assume") -> str:
    return f'declare void @{target}(i1)\ndefine void @f(ptr %p, ptr %q, i64 %n, i1 %c) {{ call void @{target}(i1 %c) [{bundle}]\n ret void }}\n'


def cases():
    result=[]
    for name in ["nonnull","noundef","byval","byref","range","initializes","noext","dead_on_return","nofree","readonly"]:
        for count in [0,1,2]:
            args=", ".join(["ptr %p","i64 8"][:count])
            result.append((f"{name}-{count}",source(f'"{name}"({args})'),count==1,count==1))
    for name in ["cold","nounwind","willreturn","sanitize_type","hybrid_patchable"]:
        for count in [0,1]:
            result.append((f"{name}-{count}",source(f'"{name}"('+('ptr %p' if count else '')+')'),count==0,count==0))
    for name in ["dereferenceable","dereferenceable_or_null","captures","memory","allocsize","allockind","nofpclass","uwtable","vscale_range","alignstack"]:
        for argument,valid in [("i64 8",True),("i128 1208925819614629174706176",True),("i1 true",True),("i64 %n",False),("i64 undef",False),("ptr %q",False)]:
            valid = valid or name == "dereferenceable" and argument in ("i64 %n", "i64 undef")
            result.append((f"{name}-{argument}",source(f'"{name}"(ptr %p, {argument})'),valid,valid))
    for label,bundle,valid in [
        ("dereferenceable-integer-subject",'"dereferenceable"(i64 0, i64 8)',False),
        ("dereferenceable-pointer-argument",'"dereferenceable"(ptr %p, ptr %q)',False),
        ("dereferenceable-missing",'"dereferenceable"(ptr %p)',False),
        ("align-dynamic",'"align"(ptr %p, i64 %n)',True),
        ("align-offset",'"align"(ptr %p, i64 %n, i1 %c)',True),
        ("align-zero",'"align"(ptr %p, i8 0)',True),
        ("align-not-power-two",'"align"(ptr %p, i8 3)',True),
        ("align-no-subject",'"align"(i64 8)',False),
        ("align-integer-subject",'"align"(i64 0, i64 8)',False),
        ("align-pointer-value",'"align"(ptr %p, ptr %q)',False),
        ("align-pointer-offset",'"align"(ptr %p, i64 8, ptr %q)',False),
        ("align-too-many",'"align"(ptr %p, i64 8, i64 0, i64 0)',False),
        ("separate",'"separate_storage"(ptr %p, ptr %q)',True),
        ("separate-same",'"separate_storage"(ptr %p, ptr %p)',True),
        ("separate-missing",'"separate_storage"(ptr %p)',False),
        ("separate-integer",'"separate_storage"(ptr %p, i64 0)',False),
        ("unknown",'"extension"()',False),
        ("ignore",'"ignore"()',True),
        ("ignore-two",'"ignore"(ptr %p, i64 %n)',True),
        ("ignore-three",'"ignore"(ptr %p, ptr %q, i64 %n)',False),
        ("duplicate",'"nonnull"(ptr %p), "nonnull"(ptr %q)',True),
        ("nonnull-integer",'"nonnull"(i64 0)',True),
        ("ignore-valid",'"ignore"(), "nonnull"(ptr %p)',True),
        ("string-valid",'"no-nans-fp-math"(), "nonnull"(ptr %p)',True),
        ("after-align",'"align"(ptr %p, i64 8), "nonnull"()',False),
        ("after-separate",'"separate_storage"(ptr %p, ptr %q), "nonnull"()',False),
    ]:
        result.append((label,source(bundle),valid,valid))
    for tag in ["marked_for_windows_hot_patching","allow_direct_access_in_hot_patch_function","less-precise-fpmad","no-infs-fp-math","no-nans-fp-math","approx-func-fp-math","no-signed-zeros-fp-math","unsafe-fp-math","no-jump-tables","no-inline-line-tables","profile-sample-accurate","use-sample-profile","loader-replaceable","denormal-fp-math","denormal-fp-math-f32"]:
        for count in [0,2,3]:
            args=", ".join(["ptr %p","i64 8","i64 0"][:count]);valid=count<=2
            result.append((f"{tag}-{count}",source(f'"{tag}"({args})'),valid,valid))
    for prefix in ['"ignore"()', '"no-nans-fp-math"()']:
        result.append(("LLVM-008-"+prefix,source(prefix+', "nonnull"()'),True,False))
    result.append(("ordinary-extension",source('"extension"()',"ordinary"),True,True))
    for signature in ["void @llvm.assume(i32)","i32 @llvm.assume(i1)","void @llvm.assume(...)"]:
        result.append(("unused-"+signature,"declare "+signature+"\n",True,True))
    return result


def main():
    parser=argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--opt",default="opt")
    parser.add_argument("--rust-binary",required=True,type=Path)
    parser.add_argument("paths",nargs="*",type=Path)
    args=parser.parse_args();binary=args.rust_binary.resolve(strict=True)
    inputs=cases()+[(str(p),p.read_text(),True,True) for p in args.paths]
    failures=exceptions=0
    with tempfile.TemporaryDirectory(prefix="llparse-assume-") as directory:
        path=Path(directory)/"input.ll";printed=Path(directory)/"printed.ll"
        for name,text,llvm_expected,rust_expected in inputs:
            path.write_text(text)
            llvm=subprocess.run([args.opt,"-passes=verify","-disable-output",str(path)],capture_output=True,text=True,timeout=30)
            rust=subprocess.run([str(binary),"--print",str(path)],capture_output=True,text=True,timeout=30)
            bad_exit=llvm.returncode not in (0,1) or rust.returncode not in (0,1)
            bad_diagnostic=(llvm.returncode and "input module is broken" not in llvm.stderr) or (not rust_expected and not any(kind in rust.stderr for kind in ("InvalidAssumption","InvalidIntrinsicUse","InvalidCall","InvalidPreallocated")))
            if bad_exit or bad_diagnostic or (llvm.returncode==0,rust.returncode==0)!=(llvm_expected,rust_expected):
                failures+=1;print(f"mismatch {name}: expected={(llvm_expected,rust_expected)}, actual={(llvm.returncode,rust.returncode)}\n{text}\n{llvm.stderr}\n{rust.stderr}");continue
            if llvm_expected != rust_expected: exceptions+=1
            if rust_expected:
                printed.write_text(rust.stdout)
                verified=subprocess.run([args.opt,"-passes=verify","-disable-output",str(printed)],capture_output=True,text=True,timeout=30)
                if verified.returncode: failures+=1;print(f"invalid Rust output {name}:\n{rust.stdout}\n{verified.stderr}")
    print(subprocess.run([args.opt,"--version"],capture_output=True,text=True,check=True).stdout.strip())
    print(f"checked assumption cases: {len(inputs)}, failures={failures}, documented LLVM-008 exceptions={exceptions}")
    return int(bool(failures))


if __name__=="__main__":
    raise SystemExit(main())
