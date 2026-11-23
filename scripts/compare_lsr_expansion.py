#!/usr/bin/env python3
"""Execute original, native and pinned Python expression expansions with LLVM.

This tests the expansion kernel, not formula selection or final LSR parity.
The fixed fixture uses canonical loops and one named return value per function.
"""
from __future__ import annotations

import argparse
from io import StringIO
from pathlib import Path
import subprocess
import sys
import tempfile

sys.dont_write_bytecode = True
ROOT = Path(__file__).resolve().parent.parent
HISTORICAL_REFERENCE = "25e56113b6db2ba06884855ef1eb7b9d163d6f68"
REFERENCE = "af583f584cd339bab94fe36ddfd19d3b73b85670"
CASES = {"affine": "loop", "complex": "loop", "address": "loop", "nested": "inner", "pointer_nested": "inner"}


def renamed(source: str, prefix: str) -> str:
    # This fixed fixture has single-line declarations and no nonintrinsic calls.
    source = "\n".join(line for line in source.splitlines() if not line.startswith("declare "))
    for name in CASES:
        source = source.replace(f"@{name}(", f"@{prefix}{name}(")
    return source


def main() -> None:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--python-root", type=Path, default=Path(__file__).resolve().parent.parent / "python")
    parser.add_argument("--rust-binary", type=Path, required=True)
    parser.add_argument("--opt", type=Path, required=True)
    args = parser.parse_args()
    revision = subprocess.check_output(["git", "-C", str(args.python_root), "rev-parse", "HEAD"], text=True).strip()
    if revision != REFERENCE:
        raise ValueError(f"reference revision {revision}, expected {REFERENCE}")
    sys.path.insert(0, str(args.python_root))
    from llvm_analysis.loops import function_loops
    from llvm_analysis.recurrence import LoopRecurrences
    from llvm_ir.data_layout import DataLayout
    from llvm_ir.transform import set_operand
    from llvm_parse.parser import parse
    from llvm_print.print import print_context, print_module
    from isel.lsr_expand import Expander, node_of
    from isel.preparation import lower_geps
    from isel.strength_reduction import dominator_tree
    from x86.emit_data import DEFAULT_DATA_LAYOUT

    fixture = ROOT / "tests/fixtures/lsr_expand_dag.ll"
    source = fixture.read_text()
    module = parse(StringIO(source))
    assert module is not None
    fresh_index = 0

    def fresh(_name: str) -> str:
        nonlocal fresh_index
        fresh_index += 1
        return f"expansion.test.{fresh_index}"

    for function in module.functions:
        if function.name not in CASES:
            continue
        lower_geps(function, DataLayout(DEFAULT_DATA_LAYOUT), scalar_only=True)
        header = next(b for b in function if b.name == CASES[function.name])
        original = next(i for b in function for i in b if i.name == "answer")
        ret = next(b for b in function if b.name == "exit").instructions[-1]
        manager = LoopRecurrences(function_loops(function))
        expression = manager.of(header).describe_any(original)
        assert expression is not None
        expander = Expander(manager, dominator_tree(function), fresh)
        set_operand(ret, 0, expander.expand(node_of(expression, header, manager), ret))
    output = StringIO()
    print_module(print_context(output, module), module)
    text = "declare i16 @llvm.smax.i16(i16, i16)\n" + renamed(source, "original__")
    text += "\n" + renamed(output.getvalue(), "python__")
    for name, header in CASES.items():
        result = subprocess.run([str(args.rust_binary.resolve()), str(fixture), name, header, "answer"], text=True, capture_output=True, check=True)
        text += "\n" + renamed(result.stdout, f"rust__{name}__")
    text += "\ndefine i32 @main() {\nentry:\n"
    check = 0
    for seed in range(64):
        n, inner = seed % 7 + 1, seed % 5 + 1
        a, step = seed * 191 - 712, seed * 13 - 97
        signed8 = lambda x: (x + 128) % 256 - 128
        inputs = [
            ("affine", "i64", f"i64 {a}, i64 {step}, i8 {n}, i64 {seed * 37 - 127}"),
            ("complex", "i16", f"i8 {signed8(a)}, i8 {signed8(step)}, i8 {n}, i16 {seed * 131 - 800}"),
            ("address", "ptr", f"ptr inttoptr (i64 4096 to ptr), i64 {a}, i64 {step}, i8 {n}"),
            ("nested", "i64", f"i64 {a}, i64 {step}, i8 {n}, i8 {inner}, i64 {seed * 37 - 127}"),
            ("pointer_nested", "ptr", f"ptr inttoptr (i64 4096 to ptr), i64 {a}, i8 {n}, i8 {inner}"),
        ]
        for name, ty, operands in inputs:
            for variant, prefix in [("python", "python__"), ("rust", f"rust__{name}__")]:
                text += f"  %original{check} = call {ty} @original__{name}({operands})\n"
                text += f"  %{variant}{check} = call {ty} @{prefix}{name}({operands})\n"
                text += f"  %ok{check} = icmp eq {ty} %original{check}, %{variant}{check}\n"
                text += f"  %all{check} = and i1 {'true' if check == 0 else f'%all{check - 1}'}, %ok{check}\n"
                check += 1
    text += f"  %status = select i1 %all{check - 1}, i32 0, i32 1\n  ret i32 %status\n}}\n"
    with tempfile.TemporaryDirectory(prefix="llparse-expansion-") as directory:
        path = Path(directory) / "comparison.ll"
        path.write_text(text)
        subprocess.run([str(args.opt), "-passes=verify", "-disable-output", str(path)], check=True)
        subprocess.run([str(args.opt.with_name("lli")), str(path)], check=True)
    print(f"{check} executions match original loops (320 native, 320 Python); reference {revision}")


if __name__ == "__main__":
    main()
