"""Pinned DynamoRIO setup and disjoint process-image profile decoding.

The C client counts basic blocks atomically and expands them to instructions.
Rows are main-image addresses; total Ir also includes shared objects. REP is
counted as one machine instruction (unlike Callgrind's VEX loop iterations).
"""

from __future__ import annotations

import csv
import hashlib
import json
import struct
import subprocess
from dataclasses import dataclass
from functools import lru_cache
from pathlib import Path
from typing import Any

OPTIONS = ("-max_elide_jmp", "0", "-max_elide_call", "0")
FORMAT = 3


@dataclass(frozen=True, slots=True)
class Tools:
    root: Path
    version: str
    client_hash: str

    @property
    def runner(self) -> Path:
        return self.root / "bin/drrun"

    @property
    def client(self) -> Path:
        return self.root / "lib/libinstruction_counts.so"

    def identity(self) -> dict[str, object]:
        return {
            "store": str(self.root),
            "version": self.version,
            "client_sha256": self.client_hash,
            "options": OPTIONS,
            "format": FORMAT,
            "rep": "machine-instruction",
        }


@lru_cache(maxsize=1)
def setup() -> Tools:
    """Build the locked source derivation; Nix reuses unchanged store outputs."""
    flake = Path(__file__).resolve().parent.parent / "tools/dynamorio"
    result = subprocess.run(
        ["nix", "build", "--no-link", "--print-out-paths", f"path:{flake}"],  # noqa: S607 - Nix from the development environment
        capture_output=True,
        text=True,
        timeout=1800,
        check=False,
    )
    if result.returncode:
        raise RuntimeError(f"DynamoRIO setup: {result.stderr[-1200:]}")
    root = Path(result.stdout.strip())
    version = subprocess.run(
        [str(root / "bin64/drrun"), "-version"],
        capture_output=True,
        text=True,
        timeout=30,
        check=True,
    ).stdout.strip()
    return Tools(
        root,
        version,
        hashlib.sha256(
            (root / "lib/libinstruction_counts.so").read_bytes()
        ).hexdigest(),
    )


def elf_base(exe: Path) -> int:
    """Lowest PT_LOAD virtual address, for PIE and non-PIE x86-64 ELF."""
    with exe.open("rb") as file:
        header = file.read(64)
        if header[:6] != b"\x7fELF\x02\x01":
            raise RuntimeError(f"DynamoRIO requires little-endian ELF64: {exe}")
        offset = struct.unpack_from("<Q", header, 32)[0]
        size, count = struct.unpack_from("<HH", header, 54)
        addresses = []
        for index in range(count):
            file.seek(offset + index * size)
            program = file.read(size)
            if struct.unpack_from("<I", program)[0] == 1:
                addresses.append(struct.unpack_from("<Q", program, 16)[0])
    if not addresses:
        raise RuntimeError(f"ELF has no loadable segments: {exe}")
    return min(addresses)


def metadata(path: Path) -> dict[str, Any]:
    values: dict[str, Any] = {"file": path.name}
    with path.open(encoding="utf-8") as file:
        for line in file:
            if not line.startswith("# "):
                break
            key, value = line[2:].rstrip("\n").split("=", 1)
            values[key] = int(value) if key in ("pid", "total", "main") else value
    if not {"image", "pid", "reason", "total", "main"} <= values.keys():
        raise RuntimeError(f"incomplete DynamoRIO segment: {path}")
    values["Ir"] = values.pop("total")
    values["other_Ir"] = values["Ir"] - values["main"]
    return values


def check_rejections(directory: Path) -> None:
    """Reject even a successful root if any process wrote a client error.

    The application owns stderr and may redirect or close it. Error sidecars
    use the client's output path instead and survive a child's ignored exit.
    """
    errors = sorted(directory.glob("counts.*.error"))
    if errors:
        details = "\n".join(
            path.read_text(encoding="utf-8", errors="replace").strip()
            or f"empty rejection record: {path.name}"
            for path in errors
        )
        raise RuntimeError(f"DynamoRIO rejected workload: {details}")


def manifest(directory: Path, exe: Path, out: Path, tools: Tools) -> float:
    check_rejections(directory)
    paths = sorted(directory.glob("counts.*.csv"))
    if not paths:
        raise RuntimeError("DynamoRIO wrote no profiles")
    parts = [metadata(path) for path in paths]
    for path, part in zip(paths, parts, strict=True):
        part["file"] = str(path.relative_to(out.parent))
    # Successful execveat is not followed by this pinned runtime. A missing
    # terminal segment also catches other silent detach/lost-child cases.
    pids = {part["pid"] for part in parts}
    exited = {part["pid"] for part in parts if part["reason"] == "exit"}
    if pids != exited:
        raise RuntimeError(
            "DynamoRIO: incomplete process lifetime (successful execveat is "
            "not followed by this runtime, or a child exited abnormally)"
        )
    count = sum(part["Ir"] for part in parts)
    out.write_text(
        json.dumps(
            {
                "format": FORMAT,
                "profiler": "dynamorio",
                "tool": tools.identity(),
                "executable": str(exe.resolve()),
                "Ir": count,
                "profiles": parts,
            },
            indent=1,
        ),
        encoding="utf-8",
    )
    return float(count)


def instruction_data(
    profile: Path, exe: Path
) -> dict[int, tuple[int, int | None, int | None]]:
    """Sum matching-image segments, excluding exec into a different binary."""
    profile = profile.resolve()
    data = json.loads(profile.read_text())
    base = elf_base(exe)
    result: dict[int, tuple[int, int | None, int | None]] = {}
    for part in data["profiles"]:
        if part["image"] != data["executable"]:
            continue
        with (profile.parent / part["file"]).open() as file:
            for row in csv.DictReader(
                line for line in file if not line.startswith("#")
            ):
                address = base + int(row["offset"], 16)
                count, taken, fall = result.get(address, (0, None, None))
                count += int(row["count"])
                if row["taken"]:
                    taken = (taken or 0) + int(row["taken"])
                    fall = (fall or 0) + int(row["fallthrough"])
                result[address] = count, taken, fall
    return result
