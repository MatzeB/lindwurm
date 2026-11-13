"""Pinned benchmark tools from the root flake: compilers and DynamoRIO.

`flake_package()` builds a package of the repository's flake.nix once per
benchmark state directory. Its out-link under STATE/toolchains, named after
the package and a hash of the files that define it, is both the cache and a
garbage collector root for Nix; while the link resolves, later runs reuse it
without starting Nix, offline as well.

`parse_toolchain()` reads bench.py's `--toolchain`: `llvm21` and `llvm23`
are the flake's bench-llvm21 and bench-llvm23, `path` the compilers on PATH
as they are, `path:DIR` the compilers in DIR (doc/bench.md, "Toolchain").
`GCC_PACKAGE`, the flake's bench-gcc, is the compiler of bench.py's `gcc`
configuration, whatever the toolchain.
"""

from __future__ import annotations

import hashlib
import shutil
import subprocess
from dataclasses import dataclass
from pathlib import Path

from scripts import bench_cache

ROOT = Path(__file__).resolve().parent.parent
# The files every package of the flake depends on.
FLAKE_FILES = (ROOT / "flake.nix", ROOT / "flake.lock")
TOOLCHAINS = {"llvm21": "bench-llvm21", "llvm23": "bench-llvm23"}
DEFAULT_TOOLCHAIN = "llvm23"
GCC_PACKAGE = "bench-gcc"
# CMake, Ninja and tclsh, which build the llvm-test-suite, and GNU Make,
# bench.py's fallbacks for tools the shell lacks.
BUILD_TOOLS_PACKAGE = "bench-build-tools"
MAKE_PACKAGE = "bench-make"
# Every tool bench.py runs by name but the host's perf, git and nix: the
# PATH of the processes it starts unless --host-path.
PATH_PACKAGE = "bench-path"
BOLT_PACKAGE = "bolt"
BUILD_TIMEOUT = 3600


class ToolchainError(RuntimeError):
    pass


@dataclass(frozen=True, slots=True)
class ToolchainSpec:
    """A `--toolchain` value: a flake `package`, a `directory`, or neither,
    which leaves PATH as it is."""

    spec: str
    package: str | None = None
    directory: Path | None = None


def parse_toolchain(spec: str) -> ToolchainSpec:
    if spec in TOOLCHAINS:
        return ToolchainSpec(spec, package=TOOLCHAINS[spec])
    if spec == "path":
        return ToolchainSpec(spec)
    kind, separator, directory = spec.partition(":")
    if kind == "path" and separator and directory:
        return ToolchainSpec(spec, directory=Path(directory).expanduser().resolve())
    choices = ", ".join((*TOOLCHAINS, "path", "path:DIR"))
    raise ToolchainError(f"unknown toolchain {spec!r}; use one of {choices}")


def input_files(paths: tuple[Path, ...]) -> list[Path]:
    """`paths` with directories replaced by the files below them, sorted."""
    files: list[Path] = []
    for path in paths:
        if path.is_dir():
            files += sorted(p for p in path.rglob("*") if p.is_file())
        else:
            files.append(path)
    return files


def package_key(package: str, inputs: tuple[Path, ...]) -> str:
    """A hash of `package` and the contents of the files that define it."""
    digest = hashlib.sha256(package.encode() + b"\0")
    for path in input_files(inputs):
        name = path.relative_to(ROOT) if path.is_relative_to(ROOT) else path
        digest.update(str(name).encode() + b"\0")
        digest.update(hashlib.sha256(path.read_bytes()).digest())
    return digest.hexdigest()


def package_link(state: Path, package: str, inputs: tuple[Path, ...]) -> Path:
    return state / "toolchains" / f"{package}-{package_key(package, inputs)[:16]}"


def nix_build(package: str, out_link: Path | None) -> Path:
    if shutil.which("nix") is None:
        raise ToolchainError(
            f"building {package} of {ROOT / 'flake.nix'} needs Nix, which is "
            "not on PATH; --toolchain path uses the compilers on PATH instead"
        )
    reference = f"{ROOT}#{package}"
    command = [
        "nix",
        "--extra-experimental-features",
        "nix-command flakes",
        "build",
        "--print-out-paths",
        "--no-update-lock-file",
        *(["--out-link", str(out_link)] if out_link else ["--no-link"]),
        reference,
    ]
    try:
        result = subprocess.run(
            command,
            capture_output=True,
            text=True,
            timeout=BUILD_TIMEOUT,
            check=False,
        )
    except subprocess.TimeoutExpired as error:
        raise ToolchainError(f"nix build {reference}: timeout") from error
    if result.returncode:
        tail = "\n".join(result.stderr.strip().splitlines()[-15:])
        raise ToolchainError(
            f"nix build {reference} failed; the first build downloads from the "
            f"binary cache, which needs the network:\n{tail}"
        )
    outputs = result.stdout.split()
    if len(outputs) != 1:
        raise ToolchainError(f"nix build {reference}: expected one output path")
    return Path(outputs[0])


def flake_package(
    package: str, inputs: tuple[Path, ...] = FLAKE_FILES, state: Path | None = None
) -> Path:
    """The store path of `package`, built at most once per `state`."""
    if state is None:
        return nix_build(package, None)
    link = package_link(state, package, inputs)
    if link.exists():
        # The use of the link, for eviction; the store path is not ours.
        bench_cache.touch(link, follow=False)
        return link.resolve()
    link.parent.mkdir(parents=True, exist_ok=True)
    nix_build(package, link)
    return link.resolve()
