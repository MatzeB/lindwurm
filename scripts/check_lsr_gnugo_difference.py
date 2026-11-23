#!/usr/bin/env python3
"""Check the actual gnugo board-reading loop's order, addresses and footprint.

Extract the original/Python/Rust loop from a saved comparison using its graph.
Replace fscanf only in this test harness with an address-recording callback.
This checks that loop, not the rest of gnugo or arbitrary alternate inputs.
"""

import argparse
import hashlib
import json
from pathlib import Path
import re
import subprocess
import sys

sys.dont_write_bytecode = True
from classify_lsr_differences import parse_module  # noqa: E402
from classify_lsr_differences import printed  # noqa: E402
from compare_x86_strength_reduce import normalize_operand_order  # noqa: E402

VERSIONS = (("original", "normalized-input.ll"), ("python", "python.ll"), ("rust", "rust-output.ll"))


def collapsed_remainder(source: str) -> str:
    """Compare all remaining IR after abstracting the separately checked loop."""
    from llvm_ir.function import Function
    from llvm_ir.instructions import Br, Call, GetElementPtr
    from llvm_ir.transform import clear_operands, erase_instruction

    module = parse_module(source)
    main = next(f for f in module.functions if f.name == "main")
    candidates = [block for block in main if sum(
        isinstance(inst, Call) and isinstance(inst.operands[0], Function)
        and inst.operands[0].name == "__isoc99_fscanf" for inst in block) == 19]
    if len(candidates) != 1:
        raise ValueError("cannot identify remainder abstraction")
    loop = candidates[0]
    exits = set(loop.successors()) - {loop}
    predecessors = set(loop.predecessors()) - {loop}
    if len(exits) != 1 or len(predecessors) != 1:
        raise ValueError("unexpected loop boundary")
    if any(use.user.parent is not loop for inst in loop for use in inst.uses):
        raise ValueError("cannot abstract a loop with live-out values")
    # This is only a diagnostic abstraction after separately checking the
    # loop's effects. Remove only its instructions and now-unused pointer setup.
    for inst in list(loop):
        clear_operands(inst)
    for inst in list(loop):
        erase_instruction(inst)
    loop.append(Br(loop, [next(iter(exits))]))
    preheader = next(iter(predecessors))
    for inst in reversed(list(preheader)):
        if isinstance(inst, GetElementPtr) and not inst.uses:
            erase_instruction(inst)
    for function in module.functions:
        for value in [*function.arguments, *function, *(inst for block in function for inst in block)]:
            value.name = None
    normalize_operand_order(module)
    return printed(module)


def extract(source: str, version: str) -> str:
    from llvm_ir.basic_block import Instruction
    from llvm_ir.function import Function
    from llvm_ir.instructions import Call, GetElementPtr
    from llvm_print.print import setup_dunder_str

    setup_dunder_str()

    module = parse_module(source)
    main = next(f for f in module.functions if f.name == "main")
    def reads(block):
        return [inst for inst in block if isinstance(inst, Call)
                and isinstance(inst.operands[0], Function)
                and inst.operands[0].name == "__isoc99_fscanf"]
    candidates = [block for block in main if len(reads(block)) == 19]
    if len(candidates) != 1:
        raise ValueError("expected one unrolled board-reading loop")
    loop = candidates[0]
    predecessors = set(loop.predecessors()) - {loop}
    exits = set(loop.successors()) - {loop}
    if loop not in loop.successors() or len(predecessors) != 1 or len(exits) != 1:
        raise ValueError("unexpected board loop control flow")
    if any(use.user.parent is not loop for inst in loop for use in inst.uses):
        raise ValueError("board loop now has live-out values")
    for index, block in enumerate(main):
        block.name = f"block{index}"
    for index, inst in enumerate(inst for block in main for inst in block):
        inst.name = f"v{index}"
    next(iter(predecessors)).name = "entry"
    next(iter(exits)).name = "exit"
    loop.name = "loop"
    stream = reads(loop)[0].arguments[0]
    if any(len(call.arguments) != 3 or call.arguments[0] is not stream for call in reads(loop)):
        raise ValueError("unexpected fscanf argument pattern")
    stream.name = "stream"
    # The only lifted data dependencies are pure pointer setup instructions.
    # Keep their actual source types/indices/promises, rather than rebuilding
    # the Rust address expression from its expected mathematical formula.
    prefix, seen = [], set()
    def visit(value):
        if not isinstance(value, Instruction) or value.parent is loop or value is stream or value in seen:
            return
        if not isinstance(value, GetElementPtr):
            raise ValueError(f"unreviewed external dependency: {type(value).__name__}")
        seen.add(value)
        for operand in value.operands:
            visit(operand)
        prefix.append(str(value) + "\n")
    for inst in loop:
        for operand in inst.operands:
            visit(operand)
    body = "\n".join(str(inst) for inst in loop) + "\n"
    body, count = re.subn(r"tail call i32 \(ptr, ptr, \.\.\.\) @__isoc99_fscanf", "call i32 @record", body)
    if count != 19:
        raise ValueError("unexpected call spelling/count")
    # Drop only the reviewed nounwind call group and loop optimization hint.
    group_ids = set(re.findall(r" #([0-9]+)", body))
    for group in group_ids:
        match = re.search(rf"^attributes #{group} = \{{\s*([^}}]*)\}}", source, re.MULTILINE)
        if match is None or match[1].strip() != "nounwind":
            raise ValueError(f"unreviewed call group #{group}")
    body = re.sub(r" #[0-9]+", "", body)
    if set(re.findall(r", !([\w.]+) ![0-9]+", body)) - {"llvm.loop"}:
        raise ValueError("unreviewed loop metadata")
    body = re.sub(r", !llvm.loop ![0-9]+", "", body)
    dependencies = set(re.findall(r"@([\w.]+)", "".join(prefix) + body))
    if dependencies != {"p", ".str.2", "record"}:
        raise ValueError(f"unexpected extracted dependencies: {dependencies}")
    return (f"define void @{version}(ptr %stream) {{\nentry:\n" + "".join(prefix)
            + " br label %loop\nloop:\n" + body + "exit:\n ret void\n}\n")


PREFIX = r'''
@p = global [19 x [19 x i8]] zeroinitializer, align 16
@.str.2 = private constant [3 x i8] c"%c\00"
@count = global i64 0
@failed = global i1 false
declare void @llvm.memset.p0.i64(ptr, i8, i64, i1)
define i32 @record(ptr %stream, ptr %format, ptr %destination) {
entry:
 %count = load i64, ptr @count
 %expected = getelementptr i8, ptr @p, i64 %count
 %address = icmp eq ptr %destination, %expected
 %within = icmp ult i64 %count, 361
 %good = and i1 %address, %within
 %bad = xor i1 %good, true
 %old = load i1, ptr @failed
 %failed = or i1 %old, %bad
 store i1 %failed, ptr @failed
 %next = add i64 %count, 1
 store i64 %next, ptr @count
 br i1 %good, label %write, label %done
write:
 %number = urem i64 %count, 251
 %byte = trunc i64 %number to i8
 store i8 %byte, ptr %destination
 br label %done
done:
 ret i32 1
}
define i1 @check() {
entry:
 %count = load i64, ptr @count
 %length = icmp eq i64 %count, 361
 %failed = load i1, ptr @failed
 %trace = xor i1 %failed, true
 %start = and i1 %length, %trace
 br label %loop
loop:
 %i = phi i64 [0, %entry], [%next, %loop]
 %all = phi i1 [%start, %entry], [%ok, %loop]
 %p = getelementptr i8, ptr @p, i64 %i
 %actual = load i8, ptr %p
 %number = urem i64 %i, 251
 %expected = trunc i64 %number to i8
 %eq = icmp eq i8 %actual, %expected
 %ok = and i1 %all, %eq
 %next = add i64 %i, 1
 %done = icmp eq i64 %next, 361
 br i1 %done, label %exit, label %loop
exit:
 ret i1 %ok
}
'''


def harness() -> str:
    lines = ["define i32 @main() {", "entry:"]
    for index, (version, _) in enumerate(VERSIONS):
        lines += [" store i64 0, ptr @count", " store i1 false, ptr @failed",
                  " call void @llvm.memset.p0.i64(ptr @p, i8 -91, i64 361, i1 false)",
                  f" call void @{version}(ptr @p)", f" %check{index} = call i1 @check()",
                  f" %all{index} = and i1 {'true' if index == 0 else f'%all{index - 1}'}, %check{index}"]
    return "\n".join([*lines, " %status = select i1 %all2, i32 0, i32 1", " ret i32 %status", "}"])


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--comparison-dir", required=True, type=Path)
    parser.add_argument("--output-dir", required=True, type=Path)
    parser.add_argument("--llvm-opt", required=True, type=Path)
    parser.add_argument("--python-root", type=Path, default=Path(__file__).resolve().parent.parent / "python")
    args = parser.parse_args()
    sys.path.insert(0, str(args.python_root.resolve()))
    report = json.loads((args.comparison_dir / "report.json").read_text())
    cases = [c for c in report["cases"] if c["function"] == "main" and "gnugo" in c["path"]]
    if len(cases) != 1:
        raise ValueError("expected one gnugo main case")
    case = args.comparison_dir / cases[0]["directory"]
    functions = [extract((case / filename).read_text(), version) for version, filename in VERSIONS]
    args.output_dir.mkdir(parents=True, exist_ok=False)
    variants = [("board", functions[2], 0)]
    omitted, count = re.subn(r"^.* = call i32 @record[^\n]*\n", "", functions[2], count=1, flags=re.MULTILINE)
    if count != 1:
        raise ValueError("omitted-read negative control did not mutate")
    shifted = functions[2].replace("getelementptr i8, ptr @p, i64 18", "getelementptr i8, ptr @p, i64 19", 1)
    if shifted == functions[2]:
        raise ValueError("shifted-address negative control did not mutate")
    variants += [("negative-omitted", omitted, 1), ("negative-address", shifted, 1)]
    for name, rust, expected in variants:
        path = args.output_dir / f"{name}.ll"
        path.write_text(PREFIX + "\n".join([*functions[:2], rust]) + harness())
        subprocess.run([str(args.llvm_opt), "-passes=verify", "-disable-output", str(path)], check=True, timeout=30)
        result = subprocess.run([str(args.llvm_opt.with_name("lli")), str(path)], check=False, timeout=30)
        if result.returncode != expected:
            raise RuntimeError(f"{name}: expected {expected}, got {result.returncode}")
    remainder = [collapsed_remainder((case / filename).read_text()) for _, filename in VERSIONS[1:]]
    for version, text in zip(("python", "rust"), remainder, strict=True):
        (args.output_dir / f"{version}-remainder.ll").write_text(text)
    if remainder[0] != remainder[1]:
        raise ValueError("IR outside the checked loop also differs; case remains open")
    changed_remainder = (case / "python.ll").read_text().replace("store i32 19, ptr", "store i32 18, ptr", 1)
    if changed_remainder == (case / "python.ll").read_text() or collapsed_remainder(changed_remainder) == remainder[0]:
        raise ValueError("outside-loop negative control was not detected")
    summary = {"python_revision": report["python_revision"], "case": cases[0],
               "callback_events": 1083, "negative_controls": 2,
               "outside_loop_equal": True,
               "outside_loop_negative_controls": 1,
               "sources": {filename: hashlib.sha256((case / filename).read_bytes()).hexdigest() for _, filename in VERSIONS}}
    (args.output_dir / "report.json").write_text(json.dumps(summary, indent=2) + "\n")
    print("passed 1083 original/Python/Rust callback events with exact addresses, order and board contents; two negative controls rejected")


if __name__ == "__main__":
    main()
