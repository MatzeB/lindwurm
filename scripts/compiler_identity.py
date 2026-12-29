"""Compiler content manifests shared by benchmarks and the compilation service.

The content hash excludes checkout paths, documentation and tests, and includes
uncommitted compiler files and ignored generated tables when requested.
"""

from __future__ import annotations

import functools
import hashlib
import json
import subprocess
from pathlib import Path


def checked_run(command: list[str], cwd: Path) -> str:
    result = subprocess.run(
        command, cwd=cwd, capture_output=True, text=True, check=True
    )
    return result.stdout.strip()


def digest(value: object) -> str:
    data = json.dumps({"schema": 1, "inputs": value}, sort_keys=True).encode()
    return hashlib.sha256(data).hexdigest()


def file_hash(path: Path) -> str:
    with path.open("rb") as file:
        return hashlib.file_digest(file, "sha256").hexdigest()


def git_version(root: Path) -> str:
    if checkout_dirty(root):
        raise SystemExit(f"{root}: checkout has staged, modified or untracked files")
    return checked_run(["git", "rev-parse", "HEAD"], root)


# Include transitive backend dependencies too: analysis feeds allocation/layout,
# llvm_analysis feeds strength reduction (llvm_transform), and llvm_print,
# mir_parse, mir_print and debuginfo are imported by cg_test.
COMPILER_DIRECTORIES = frozenset(
    (
        "x86",
        "aarch64",
        "llvmtables",
        "isel",
        "ir",
        "mir",
        "mir_parse",
        "mir_print",
        "scheduler",
        "regalloc",
        "passes",
        "llvm_ir",
        "llvm_parse",
        "llvm_print",
        "llvm_analysis",
        "llvm_transform",
        "analysis",
        "graph",
        "ir_transform",
        "debuginfo",
        "asm_emit",
    )
)


def compiler_source_file(name: str) -> bool:
    """Tracked compiler code/data, excluding docs and embedded test trees."""
    path = Path(name)
    return name == "cg_test.py" or (
        path.parts[0] in COMPILER_DIRECTORIES
        and not {"test", "tests", "__pycache__"}.intersection(path.parts)
        and path.suffix not in (".md", ".rst")
        and not path.name.startswith("README")
    )


@functools.cache
def tracked_compiler_hashes(root: Path, _commit: str) -> tuple[tuple[str, str], ...]:
    """A clean commit permits memoizing tracked content; commit is not the key."""
    names = checked_run(["git", "ls-files", "-z"], root).split("\0")
    return tuple(
        (name, file_hash(root / name))
        for name in sorted(names)
        if name and compiler_source_file(name)
    )


# The ignored generated tables the compiler imports.
GENERATED_DIRECTORIES = ("x86/gen", "aarch64/gen", "llvm_ir/gen")


def _generated_files(root: Path) -> list[str]:
    """The files of GENERATED_DIRECTORIES in the checkout."""
    return [
        str(path.relative_to(root))
        for directory in GENERATED_DIRECTORIES
        for path in sorted((root / directory).rglob("*"))
        if path.is_file()
        and "__pycache__" not in path.parts
        and path.suffix not in (".pyc", ".pyo")
    ]


def compiler_files(root: Path, *, dirty: bool) -> dict[str, str]:
    """The compiler's code and data in the checkout, by path, with their
    hashes: tracked files, the generated tables and, for a checkout with
    changes, untracked compiler files too. Docs, tests and scripts are not
    the compiler (`compiler_source_file()`), so changing them keeps the
    hash."""
    if dirty:
        listed = checked_run(
            ["git", "ls-files", "-z", "--cached", "--others", "--exclude-standard"],
            root,
        ).split("\0")
        files = {
            name: file_hash(root / name)
            for name in sorted(set(listed))
            if name and compiler_source_file(name) and (root / name).is_file()
        }
    else:
        files = dict(tracked_compiler_hashes(root, git_version(root)))
    for name in _generated_files(root):
        files[name] = file_hash(root / name)
    return files


def compiler_source_hash(root: Path, *, dirty: bool = False) -> str:
    """Path-independent code/data identity, including ignored generated tables."""
    return digest(sorted(compiler_files(root, dirty=dirty).items()))


def checkout_dirty(root: Path) -> bool:
    return bool(
        checked_run(["git", "status", "--porcelain", "--untracked-files=all"], root)
    )
