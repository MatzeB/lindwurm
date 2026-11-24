#!/usr/bin/env python3
"""Compare native LCSSA with Python, independently for each named natural loop."""
from __future__ import annotations

import argparse
import contextlib
import difflib
import subprocess
import sys
from io import StringIO
from pathlib import Path


def main() -> int:
    options = argparse.ArgumentParser(description=__doc__)
    options.add_argument("paths", nargs="+", type=Path)
    options.add_argument("--python-root", type=Path, default=Path(__file__).resolve().parent.parent / "python")
    options.add_argument("--rust-binary", type=Path, default=Path("target/debug/examples/form_lcssa"))
    options.add_argument("--cleanup", action="store_true", help="Remove the added trivial exit PHIs after constructing LCSSA")
    options.add_argument("--simplify", action="store_true", help="Prepare the selected loop before constructing LCSSA")
    options.add_argument("--allow-extensions", action="store_true", help="Report native success on Python-declined cases separately")
    args = options.parse_args()
    sys.path.insert(0, str(args.python_root.resolve()))
    from graph.dominance import compute_dominator_tree
    from llvm_analysis.loops import function_loops
    from llvm_parse.parser import parse
    from llvm_print.print import print_context, print_module
    from llvm_transform.loop_simplify import form_lcssa, remove_trivial_phis, simplify_loop

    def normalized(module):
        for function in module.functions:
            for argument in function.arguments:
                argument.name = None
            for block in function:
                block.name = None
                for instruction in block:
                    instruction.name = None
        output = StringIO()
        print_module(print_context(output, module), module)
        return output.getvalue()

    files = sorted({file for path in args.paths for file in (path.rglob("*.ll") if path.is_dir() else [path])})
    counts = dict(matched=0, declined=0, extended=0, mismatched=0, errors=0)
    for path in files:
        try:
            source = path.read_text()
            with contextlib.redirect_stdout(StringIO()):
                module = parse(StringIO(source))
                cases = [(f.name, loop.header.name) for f in module.functions if f.basic_blocks
                         for loop in function_loops(f) if f.name is not None and loop.header.name is not None]
        except Exception as error:
            counts["errors"] += 1
            print(f"PARSE ERROR {path}: {error}")
            continue
        for function_name, header_name in cases:
            label = f"{path}@{function_name}:{header_name}"
            try:
                with contextlib.redirect_stdout(StringIO()):
                    module = parse(StringIO(source))
                    function = next(f for f in module.functions if f.name == function_name)
                    loop = next(loop for loop in function_loops(function) if loop.header.name == header_name)
                    occupied = {v.name for v in function.arguments}
                    for block in function:
                        occupied.add(block.name)
                        occupied.update(i.name for i in block)
                    def fresh(base):
                        name, serial = base, 0
                        while name in occupied:
                            serial += 1
                            name = f"{base}{serial}"
                        occupied.add(name)
                        return name
                    if args.simplify and not simplify_loop(loop, fresh):
                        result = None
                    else:
                        tree = compute_dominator_tree(function.basic_blocks[0], lambda b: b.predecessors(), lambda b: b.successors())
                        result = form_lcssa(loop, tree, fresh)
                    if args.cleanup and result is not None:
                        remove_trivial_phis(result)
                    expected = normalized(module) if result is not None else None
                command = [str(args.rust_binary)] + (["--simplify"] if args.simplify else []) + (["--cleanup"] if args.cleanup else [])
                rust = subprocess.run(command + [str(path), function_name, header_name], capture_output=True, text=True)
                if expected is None and rust.returncode and any(message in rust.stderr for message in (
                    "loop is unsupported or requires general SSA reconstruction", "loop preparation requires unsupported edge handling",
                    "loop requires unsupported value or edge handling",
                )):
                    counts["declined"] += 1
                elif rust.returncode:
                    raise RuntimeError(rust.stderr.strip())
                else:
                    actual = normalized(parse(StringIO(rust.stdout)))
                    if expected is None and args.allow_extensions:
                        counts["extended"] += 1
                        print(f"NATIVE EXTENSION {label}")
                    elif actual == expected:
                        counts["matched"] += 1
                    else:
                        counts["mismatched"] += 1
                        print(f"MISMATCH {label}")
                        if expected is not None:
                            print("".join(difflib.unified_diff(expected.splitlines(True), actual.splitlines(True), fromfile="python", tofile="rust")))
            except Exception as error:
                counts["errors"] += 1
                print(f"ERROR {label}: {error}")
    print(", ".join(f"{key}={value}" for key, value in counts.items()))
    return int(bool(counts["mismatched"] or counts["errors"]))


if __name__ == "__main__":
    raise SystemExit(main())
