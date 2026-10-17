#!/usr/bin/env python3
"""Compare preallocated call/frame acceptance with LLVM opt.

Build examples/llvm_roundtrip first. The default cases exercise call/bundle
relations. --protocol also checks setup/argument/teardown intrinsic structure.
Neither mode checks target code generation or dynamic stack lifetime.
"""
from __future__ import annotations

import argparse
import subprocess
import tempfile
from pathlib import Path


def cases(root: Path) -> list[tuple[str, str, bool]]:
    fixture = (root / "tests/fixtures/preallocated_frame.ll").read_text()
    result = [("inherited", fixture, True)]
    for name, old, new in [
        ("missing-bundle", ' [ "preallocated"(token %setup) ]', ""),
        ("wrong-count", "i32 1)", "i32 2)"),
        ("zero-count", "i32 1)", "i32 0)"),
        ("undef-count", "i32 1)", "i32 undef)"),
        ("no-parameters", "ptr preallocated(i32), ptr", "ptr, ptr"),
    ]:
        result.append((name, fixture.replace(old, new), False))
    for tail in ["", "tail ", "notail ", "musttail "]:
        for bundled in [False, True]:
            bundle = ' ["preallocated"(token %s)]' if bundled else ""
            source = f"""declare token @llvm.call.preallocated.setup(i32)
declare void @take(ptr preallocated(i32))
define void @f(ptr preallocated(i32) %p) {{
  %s = call token @llvm.call.preallocated.setup(i32 1)
  {tail}call void @take(ptr preallocated(i32) %p){bundle}
  ret void
}}
"""
            result.append((f"{tail.strip() or 'ordinary'}-bundle-{bundled}", source, bundled != (tail == "musttail ")))
    for indirect in [False, True]:
        target = "%fn" if indirect else "@take"
        source = f"""declare token @llvm.call.preallocated.setup(i32)
declare void @take(ptr)
define void @f(ptr %p, ptr %fn) {{
  %s = call token @llvm.call.preallocated.setup(i32 1)
  call void {target}(ptr preallocated(i32) %p) ["preallocated"(token %s)]
  ret void
}}
"""
        result.append((f"explicit-indirect-{indirect}", source, True))
        result.append((f"explicit-missing-{indirect}", source.replace(' ["preallocated"(token %s)]', ""), False))
    duplicate = fixture.replace('  ret void', '  call void @take(ptr %p, ptr %p) [ "preallocated"(token %setup) ]\n  ret void').replace('  uselistorder ptr %p, { 1, 0 }\n', '')
    result.append(("shared-frame", duplicate, False))
    invoke = fixture.replace('define void @f(ptr %p, ptr %fn) {', 'declare i32 @personality(...)\ndefine void @f(ptr %p, ptr %fn) personality ptr @personality {').replace('call void @take', 'invoke void @take').replace(' [ "preallocated"(token %setup) ]', ' [ "preallocated"(token %setup) ] to label %normal unwind label %exception').replace('  ret void\n', 'normal:\n  ret void\nexception:\n  %lp = landingpad { ptr, i32 } cleanup\n  resume { ptr, i32 } %lp\n')
    result.append(("invoke", invoke, True))
    return result


def protocol_cases(root: Path) -> list[tuple[str, str, bool]]:
    header = """declare token @llvm.call.preallocated.setup(i32)
declare ptr @llvm.call.preallocated.arg(token, i32)
declare void @llvm.call.preallocated.teardown(token)
declare token @llvm.coro.save(ptr)
declare void @llvm.test.consume(token)
declare void @ordinary()
"""
    setup = "%s = call token @llvm.call.preallocated.setup(i32 1)\n"
    argument = "%p = call ptr @llvm.call.preallocated.arg(token %s, i32 {index})"
    marked = argument + " preallocated(i32)"
    bodies = [
        ("unused-zero", "%s = call token @llvm.call.preallocated.setup(i32 0)", True),
        ("unused-negative", "%s = call token @llvm.call.preallocated.setup(i32 -1)", True),
        ("unused-dynamic", "%s = call token @llvm.call.preallocated.setup(i32 %n)", False),
        ("unused-undef", "%s = call token @llvm.call.preallocated.setup(i32 undef)", False),
        ("argument-valid", setup + marked.format(index=0), True),
        ("argument-missing-attribute", setup + argument.format(index=0), False),
        ("argument-negative-index", setup + marked.format(index=-1), False),
        ("argument-out-of-range", setup + marked.format(index=1), False),
        ("argument-dynamic-index", setup + marked.format(index="%n"), False),
        ("argument-undef-index", setup + marked.format(index="undef"), False),
        ("argument-wrong-token", "%s = call token @llvm.coro.save(ptr null)\n" + marked.format(index=0), False),
        ("teardown-valid", "%s = call token @llvm.call.preallocated.setup(i32 0)\n call void @llvm.call.preallocated.teardown(token %s)", True),
        ("teardown-wrong-token", "%s = call token @llvm.coro.save(ptr null)\n call void @llvm.call.preallocated.teardown(token %s)", False),
        ("setup-ordinary-argument-use", setup + "call void @llvm.test.consume(token %s)", False),
        ("ordinary-call-attribute", "call void @ordinary() preallocated(i32)", False),
    ]
    result = [(name, header + "define void @f(i32 %n) {\n " + body + "\n ret void\n}\n", expected)
              for name, body, expected in bodies]
    group = "attributes #0 = {preallocated(i32)}\n"
    result.append(("group-attribute", header + "define void @f() {\n" + setup + argument.format(index=0) + " #0\n ret void\n}\n" + group, True))
    declared = header.replace("declare ptr @llvm.call.preallocated.arg(token, i32)", "declare ptr @llvm.call.preallocated.arg(token, i32) preallocated(i32)")
    result.append(("declared-attribute", declared + "define void @f() {\n" + setup + argument.format(index=0) + "\n ret void\n}\n", False))
    result.append(("ordinary-group-attribute", header + "define void @f() { call void @ordinary() #0\n ret void }\n" + group, False))
    result.append(("unused-wrong-setup-prototype", "declare token @llvm.call.preallocated.setup(i64)\ndefine void @f() { %s = call token @llvm.call.preallocated.setup(i64 1)\n ret void }\n", False))
    fixture = (root / "tests/fixtures/preallocated_protocol.ll").read_text()
    result.append(("protocol-fixture", fixture, True))
    result.append(("folded-protocol-literals", fixture.replace("setup(i32 2)", "setup(i32 trunc (i64 2 to i32))").replace("arg(token %setup, i32 0)", "arg(token %setup, i32 trunc (i64 0 to i32))"), True))
    result.append(("invoke-setup", "declare token @llvm.call.preallocated.setup(i32)\ndeclare i32 @personality(...)\ndefine void @f() personality ptr @personality {\n %s = invoke token @llvm.call.preallocated.setup(i32 0) to label %normal unwind label %exception\nnormal: ret void\nexception: %lp = landingpad {ptr,i32} cleanup\n resume {ptr,i32} %lp\n}\n", False))
    return result


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--opt", default="opt")
    parser.add_argument("--rust-binary", type=Path, default=Path("target/debug/examples/llvm_roundtrip"))
    parser.add_argument("--protocol", action="store_true", help="Include setup/arg/teardown intrinsic structural checks")
    args = parser.parse_args()
    binary = args.rust_binary.resolve(strict=True)
    root = Path(__file__).resolve().parent.parent
    failures = 0
    inputs = cases(root)
    if args.protocol:
        inputs.extend(protocol_cases(root))
    with tempfile.TemporaryDirectory(prefix="llparse-preallocated-") as directory:
        for name, source, expected in inputs:
            path = Path(directory) / f"{name}.ll"
            path.write_text(source)
            llvm = subprocess.run([args.opt, "-passes=verify", "-disable-output", str(path)], capture_output=True, text=True, timeout=30)
            rust = subprocess.run([str(binary), str(path)], capture_output=True, text=True, timeout=30)
            decisions = (llvm.returncode == 0, rust.returncode == 0)
            if decisions != (expected, expected):
                failures += 1
                print(f"{name}: expected={expected}, LLVM={decisions[0]}, Rust={decisions[1]}")
                print(source, llvm.stderr, rust.stderr, sep="\n")
    version = subprocess.run([args.opt, "--version"], capture_output=True, text=True, check=True).stdout
    print(version.strip())
    print(f"matching preallocated acceptance: {len(inputs) - failures}/{len(inputs)}")
    return int(bool(failures))


if __name__ == "__main__":
    raise SystemExit(main())
