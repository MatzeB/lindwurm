#!/usr/bin/env python3
"""One-off: merge the files of tests/ into a few test crates (tests/GROUP/main.rs with a module
per file), so that a test run links a dozen executables instead of two hundred.

    scripts/merge_tests.py [--apply]
"""
import re
import subprocess
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
TESTS = ROOT / "tests"
LIMIT = 11000  # lines per llvm crate

# Tests that include the example support files address the crate root (`crate::...`) and stay
# crates of their own.
files = sorted(p for p in TESTS.glob("*.rs") if "#[path" not in p.read_text())
llvm = [p for p in files if p.stem == "llvm" or p.stem.startswith("llvm_")]
other = [p for p in files if p not in llvm]

groups: dict[str, list[Path]] = {"compiler": other}
chunk, size, number = [], 0, 1
for path in llvm:
    lines = len(path.read_text().splitlines())
    if chunk and size + lines > LIMIT:
        groups[f"llvm{number}"] = chunk
        chunk, size, number = [], 0, number + 1
    chunk.append(path)
    size += lines
if chunk:
    groups[f"llvm{number}"] = chunk

apply = "--apply" in sys.argv
for name, members in groups.items():
    print(f"{name}: {len(members)} files, {sum(len(p.read_text().splitlines()) for p in members)} lines")
if not apply:
    sys.exit(0)

for name, members in groups.items():
    directory = TESTS / name
    directory.mkdir(exist_ok=True)
    modules = []
    for path in members:
        target = directory / path.name
        subprocess.run(["git", "mv", str(path), str(target)], check=True, cwd=ROOT)
        text = target.read_text()
        # A file one directory deeper: its relative paths gain a `..`.
        text = re.sub(r'(include_(?:str|bytes)!\(\s*")\.\./examples', r"\1../../examples", text)
        text = re.sub(r'(include_(?:str|bytes)!\(\s*")(?!\.\./)', r"\1../", text)
        text = text.replace('#[path = "../examples/', '#[path = "../../examples/')
        text = text.replace('#[path = "support/', '#[path = "../support/')
        target.write_text(text)
        modules.append(path.stem)
    (directory / "main.rs").write_text(
        f"//! Merged test crate `{name}`: one module per former test file (scripts/merge_tests.py).\n"
        + "".join(f"mod {m};\n" for m in sorted(modules))
    )
