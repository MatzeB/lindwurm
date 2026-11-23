#!/usr/bin/env python3
"""Compare supported cg_test.py stages with Python llparse.

Report unsupported Rust inputs according to whether Python changes them.
"""

from __future__ import annotations

import argparse
import contextlib
import difflib
import json
import subprocess
import sys
from io import StringIO
from pathlib import Path


def normalize_operand_order(module) -> None:
    """Reorder only PHI incoming pairs and symmetric integer comparisons.

    This operates on the oracle's graph after the pass has finished. It does
    not remove instructions, change PHI associations or reorder instructions.
    """
    from llvm_ir.instructions import ICmp, Phi, Predicate
    from llvm_ir.transform import set_operand
    from llvm_print.print import print_context, print_type_and_value

    for function in module.functions:
        blocks = list(function)
        block_order = {block: index for index, block in enumerate(blocks)}
        locals_ = [*function.arguments, *(inst for block in blocks for inst in block)]
        local_order = {value: index for index, value in enumerate(locals_)}

        def value_key(value):
            if value in local_order:
                return (0, local_order[value])
            text = StringIO()
            print_type_and_value(print_context(text, module), value)
            return (1, text.getvalue())

        for block in blocks:
            for instruction in block:
                if isinstance(instruction, Phi):
                    operands = instruction.operands
                    pairs = list(zip(operands[::2], operands[1::2], strict=True))
                    pairs.sort(key=lambda pair: (block_order[pair[1]], value_key(pair[0])))
                    ordered = [operand for pair in pairs for operand in pair]
                elif isinstance(instruction, ICmp) and instruction.pred in (Predicate.EQ, Predicate.NE):
                    ordered = sorted(instruction.operands, key=value_key)
                else:
                    continue
                for index, operand in enumerate(ordered):
                    set_operand(instruction, index, operand)


def main() -> int:
    options = argparse.ArgumentParser(description=__doc__)
    options.add_argument("paths", nargs="*", type=Path)
    options.add_argument("--replay", type=Path, help="Use paths from a corpus probe JSON report")
    options.add_argument("--stage", choices=("strength", "geps"), default="strength")
    options.add_argument("--per-function", action="store_true")
    options.add_argument("--rust-arg", action="append", default=[], help="Forward an extra binary argument; repeat and use --rust-arg=--flag for options")
    options.add_argument(
        "--ignore-local-names", action="store_true",
        help="Compare numbered local values/blocks, allowing passes to retain different debug names",
    )
    options.add_argument("--classify-operand-order", action="store_true", help="Separately count exact mismatches explained solely by PHI pair or symmetric integer-compare operand order")
    options.add_argument("--output-dir", type=Path, help="Save input and both canonical outputs per case; destination must be empty")
    options.add_argument("--rust-roundtrip", type=Path, help="Feed the verified Rust reader/printer output to Python before its pass, isolating pass differences from reader normalization (llvm_roundtrip binary)")
    options.add_argument("--max-functions", type=int, metavar="N", help="check at most N definitions per file in per-function mode")
    options.add_argument("--sample-files", type=int, metavar="N", help="sample N evenly spaced files from the sorted input")
    options.add_argument("--max-bytes", type=int, metavar="N", help="skip files larger than N bytes before sampling")
    options.add_argument("--python-root", type=Path, default=Path(__file__).resolve().parent.parent / "python")
    options.add_argument(
        "--rust-binary",
        type=Path,
        default=None,
    )
    args = options.parse_args()
    if args.output_dir:
        if args.output_dir.exists() and any(args.output_dir.iterdir()):
            options.error("--output-dir must be empty")
        args.output_dir.mkdir(parents=True, exist_ok=True)

    sys.path.insert(0, str(args.python_root.resolve()))
    from llvm_ir.data_layout import DataLayout  # noqa: PLC0415
    from llvm_parse.parser import parse  # noqa: PLC0415
    from llvm_print.print import print_context, print_module  # noqa: PLC0415
    from isel.preparation import lower_geps  # noqa: PLC0415
    from x86.target_info import resolve_module_target  # noqa: PLC0415
    from x86.policy import x86_policy  # noqa: PLC0415
    from x86.strength_reduction import x86_strength_reduce  # noqa: PLC0415

    def canonical(source: str, run_pass: bool, selected: str | None = None, operand_order: bool = False) -> str:
        with contextlib.redirect_stdout(StringIO()), contextlib.redirect_stderr(StringIO()):
            module = parse(StringIO(source), llvm_intrinsic_attributes=True)
            if module is None:
                raise ValueError("Python parser returned no module")
            if run_pass:
                original_target = module.target_triple, module.data_layout
                resolve_module_target(module)
                for function in module.functions:
                    if function.basic_blocks and (selected is None or function.name == selected):
                        if args.stage == "geps":
                            lower_geps(function, scalar_only=True)
                        else:
                            x86_strength_reduce(function, x86_policy(function))
            if run_pass:
                module.target_triple, module.data_layout = original_target
            if args.ignore_local_names:
                for function in module.functions:
                    for argument in function.arguments:
                        argument.name = None
                    for block in function:
                        block.name = None
                        for instruction in block:
                            instruction.name = None
            if operand_order:
                normalize_operand_order(module)
            output = StringIO()
            print_module(print_context(output, module), module)
            # Intrinsic declarations are a reader matter (LLVM replaces their
            # argument attributes, Python keeps them); compare_llvm_roundtrip.py
            # covers them. The layout line is covered there too.
            return "".join(
                line
                for line in output.getvalue().splitlines(keepends=True)
                if not (line.startswith("target datalayout") or (line.startswith("declare ") and "@llvm." in line))
            )

    def definitions(source: str) -> list[str]:
        with contextlib.redirect_stdout(StringIO()), contextlib.redirect_stderr(StringIO()):
            module = parse(StringIO(source), llvm_intrinsic_attributes=True)
            if module is None:
                raise ValueError("Python parser returned no module")
            return [function.name for function in module.functions if function.basic_blocks]

    if args.replay:
        files = [Path(row["path"]) for row in json.loads(args.replay.read_text())["results"]]
    else:
        if not args.paths:
            options.error("provide input paths or --replay")
        files = sorted(
            {file for path in args.paths for file in (path.rglob("*.ll") if path.is_dir() else [path])}
        )
    if args.max_bytes is not None:
        files = [file for file in files if file.stat().st_size <= args.max_bytes]
    if args.sample_files is not None and len(files) > args.sample_files:
        if args.sample_files < 1:
            options.error("--sample-files must be positive")
        if args.sample_files == 1:
            files = [files[0]]
        else:
            files = [files[i * (len(files) - 1) // (args.sample_files - 1)] for i in range(args.sample_files)]
    counts = {"matched": 0, "mismatched": 0, "rust_unsupported": 0, "unsupported_changed": 0, "unsupported_unchanged": 0, "rust_failed": 0, "python_unsupported": 0}
    checked = 0
    order_only = 0
    saved_cases = []
    for path in files:
        try:
            original_source = path.read_text()
            source = original_source
            if args.rust_roundtrip:
                normalized = subprocess.run([str(args.rust_roundtrip), "--print", str(path)], capture_output=True, text=True, check=False)
                if normalized.returncode:
                    counts["rust_failed"] += 1
                    print(f"RUST NORMALIZATION ERROR {path}: {normalized.stderr.strip()}")
                    continue
                source = normalized.stdout
            before = canonical(source, False)
            cases = definitions(source) if args.per_function else [None]
            if args.max_functions is not None and args.per_function:
                cases = cases[: args.max_functions]
        except Exception as error:
            counts["python_unsupported"] += 1
            print(f"PYTHON ERROR {path}: {error}")
            continue
        for selected in cases:
            checked += 1
            label = f"{path}@{selected}" if selected is not None else str(path)
            case_dir = args.output_dir / f"case-{checked:05}" if args.output_dir else None
            if case_dir:
                case_dir.mkdir()
                (case_dir / "input.ll").write_text(original_source)
                if args.rust_roundtrip:
                    (case_dir / "normalized-input.ll").write_text(source)
                saved_cases.append({"path": str(path), "function": selected, "directory": case_dir.name})
            try:
                expected = canonical(source, True, selected)
                if case_dir:
                    (case_dir / "python.ll").write_text(expected)
            except Exception as error:
                counts["python_unsupported"] += 1
                print(f"PYTHON ERROR {label}: {error}")
                continue
            binary = args.rust_binary or (Path(__file__).resolve().parent.parent / "target/debug/examples" / ("scalar_gep_preparation" if args.stage == "geps" else "x86_strength_reduce"))
            command = [str(binary), *args.rust_arg]
            if selected is not None:
                command += ["--function", selected]
            command.append(str(path))
            result = subprocess.run(command, capture_output=True, text=True, check=False)
            if case_dir:
                (case_dir / "rust-output.ll").write_text(result.stdout)
                (case_dir / "rust.stderr").write_text(result.stderr)
            if result.returncode:
                if ("scalar GEP preparation is not supported" if args.stage == "geps" else "loop strength reduction is not ported yet") in result.stderr:
                    counts["rust_unsupported"] += 1
                    if expected == before:
                        counts["unsupported_unchanged"] += 1
                        print(f"UNSUPPORTED UNCHANGED {label}")
                    else:
                        counts["unsupported_changed"] += 1
                        print(f"UNSUPPORTED CHANGED {label}")
                else:
                    counts["rust_failed"] += 1
                    print(f"RUST ERROR {label}: {result.stderr.strip()}")
                continue
            try:
                actual = canonical(result.stdout, False)
                if case_dir:
                    (case_dir / "rust.ll").write_text(actual)
            except Exception as error:
                counts["python_unsupported"] += 1
                print(f"PYTHON ERROR {label}: {error}")
                continue
            if expected == actual:
                counts["matched"] += 1
            else:
                counts["mismatched"] += 1
                only_order = args.classify_operand_order and canonical(expected, False, operand_order=True) == canonical(actual, False, operand_order=True)
                order_only += int(only_order)
                print(f"MISMATCH {label} (Python changed={expected != before}, operand-order-only={only_order if args.classify_operand_order else 'unchecked'})")
                print(
                    "".join(
                        list(
                            difflib.unified_diff(
                                expected.splitlines(keepends=True),
                                actual.splitlines(keepends=True),
                                fromfile="Python stage",
                                tofile="Rust stage",
                            )
                        )[:40]
                    )
                )
    print(f"checked {checked} cases from {len(files)} files: " + ", ".join(f"{key}={value}" for key, value in counts.items()))
    if args.classify_operand_order:
        print(f"of the {counts['mismatched']} exact mismatches: operand_order_only={order_only}, remaining={counts['mismatched'] - order_only}")
    if args.output_dir:
        revision = subprocess.run(["git", "-C", str(args.python_root), "rev-parse", "HEAD"], capture_output=True, text=True, check=False)
        (args.output_dir / "report.json").write_text(json.dumps({"checked": checked, "counts": counts, "operand_order_only": order_only if args.classify_operand_order else None, "python_root": str(args.python_root.resolve()), "python_revision": revision.stdout.strip() if revision.returncode == 0 else None, "stage": args.stage, "ignore_local_names": args.ignore_local_names, "rust_roundtrip": str(args.rust_roundtrip.resolve()) if args.rust_roundtrip else None, "rust_binary": str(args.rust_binary.resolve()) if args.rust_binary else None, "rust_args": args.rust_arg, "cases": saved_cases}, indent=2) + "\n")
    return int(counts["mismatched"] > 0 or counts["rust_failed"] > 0)


if __name__ == "__main__":
    raise SystemExit(main())
