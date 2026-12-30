#!/usr/bin/env python3
"""Compare the Rust `cg_test` generic MIR with Python's for the `.ll` files of the llparse tests.

    scripts/llvm2mir_compare.py WORKDIR [--python-repo python] [--refresh] [files...]

WORKDIR holds the oracle (`oracle/`: Python's `cg_test.py --stop-after=isel.llvm2mir.llvm2mir`
output, made on first use or with --refresh), the Rust output (`rust/`) and `results.txt`. Each
file is `exact`, `names` (equal up to the names of values and blocks), `diff` or `error`.

The oracle remembers the Python revision it was made at (`.python-revision`, the commit and a hash
of uncommitted changes); at another revision it is made again. Run `cargo build --bin cg_test`
first: the script refuses a `target/debug/cg_test` older than the Rust sources.
"""

import argparse
import hashlib
import random
import shlex
import collections
import os
import re
import signal
import subprocess
import sys
import threading
from concurrent.futures import ThreadPoolExecutor
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
BIN = ROOT / "target/debug/cg_test"


# The children that are running now. A killed script would leave them running under launchd, each
# busy for as long as its input takes, so the script kills them before it goes.
_children: set[subprocess.Popen[str]] = set()
_children_lock = threading.Lock()


def run(command: list, timeout: float, **kwargs) -> subprocess.CompletedProcess[str]:
    """`subprocess.run` with captured text output, whose child dies with the script. The output
    keeps its bytes (as surrogates) and its line endings, as the compilers write them."""
    with subprocess.Popen(command, stdout=subprocess.PIPE, stderr=subprocess.PIPE, **kwargs) as child:
        with _children_lock:
            _children.add(child)
        try:
            stdout, stderr = child.communicate(timeout=timeout)
        except subprocess.TimeoutExpired:
            child.kill()
            child.communicate()
            raise
        finally:
            with _children_lock:
                _children.discard(child)
    return subprocess.CompletedProcess(
        command,
        child.returncode,
        stdout.decode("utf-8", "surrogateescape"),
        stderr.decode("utf-8", "surrogateescape"),
    )


def read_output(path: Path) -> str:
    """A compiler output stored by `write_output`."""
    with open(path, encoding="utf-8", errors="surrogateescape", newline="") as file:
        return file.read()


def write_output(path: Path, text: str) -> None:
    """Store a compiler output with its bytes and line endings."""
    with open(path, "w", encoding="utf-8", errors="surrogateescape", newline="") as file:
        file.write(text)


def kill_children() -> None:
    with _children_lock:
        for child in _children:
            child.kill()


def die(signum: int, _frame: object) -> None:
    kill_children()
    signal.signal(signum, signal.SIG_DFL)
    os.kill(os.getpid(), signum)


for _signum in (signal.SIGTERM, signal.SIGHUP, signal.SIGINT):
    signal.signal(_signum, die)


def python_revision(repo: Path) -> str:
    """The commit of the Python repository, with a hash of its uncommitted changes if any."""
    def git(*command: str) -> str:
        return subprocess.run(
            ["git", "-C", str(repo), *command], capture_output=True, text=True, check=True
        ).stdout

    revision = git("rev-parse", "HEAD").strip()
    changes = git("diff", "HEAD") + git("status", "--porcelain", "--untracked-files=no")
    if changes:
        revision += "+" + hashlib.sha256(changes.encode()).hexdigest()[:12]
    return revision


def check_binary() -> None:
    """Exit where `BIN` is missing or older than a Rust source, the build script or the manifest."""
    if not BIN.exists():
        sys.exit(f"{BIN} is missing: run `cargo build --bin cg_test`")
    built = BIN.stat().st_mtime
    # The other binaries' sources are not cg_test's: cargo does not relink it for them.
    other_bins = {p for p in (ROOT / "src/bin").glob("*.rs") if p.stem != BIN.name}
    sources = [
        ROOT / "build.rs",
        ROOT / "Cargo.toml",
        *(p for p in (ROOT / "src").rglob("*.rs") if p not in other_bins),
    ]
    newer = [p for p in sources if p.exists() and p.stat().st_mtime > built]
    if newer:
        sys.exit(
            f"{BIN} is older than {newer[0].relative_to(ROOT)}"
            + (f" and {len(newer) - 1} more" if len(newer) > 1 else "")
            + ": run `cargo build --bin cg_test`"
        )


def normalize(text: str) -> str:
    """Rename values and blocks by first appearance within each function."""
    parts = []
    for part in re.split(r"(?m)^(?=func @)", text):
        names: dict[str, str] = {}

        def rename(match: re.Match[str]) -> str:
            key = match.group(0)
            if key not in names:
                names[key] = key[0] + str(len(names))
            return names[key]

        parts.append(re.sub(r'[%^](?:"[^"]*"|[\w.$-]+)', rename, part))
    return "".join(parts)


def main() -> None:
    parser = argparse.ArgumentParser(description=__doc__.split("\n")[0])
    parser.add_argument("workdir", type=Path)
    parser.add_argument("--python-repo", type=Path, default=Path(__file__).resolve().parent.parent / "python")
    parser.add_argument("--refresh", action="store_true", help="make the oracle again")
    parser.add_argument(
        "--stop-after", default="isel.llvm2mir.llvm2mir", help="the pass to compare the output after"
    )
    parser.add_argument(
        "--from-stage",
        help="run the pass on Python's output after this earlier stage (MIR input, --run-pass) "
        "instead of running the pipeline on the `.ll` file",
    )
    parser.add_argument(
        "--per-function",
        action="store_true",
        help="compare function by function; Rust reports functions a stage cannot handle "
        "(LLPARSE_KEEP_GOING) and the rest are compared",
    )
    parser.add_argument(
        "--extra-args",
        default="",
        help="options for both Python's and Rust's cg_test, such as `--scheduler=current`",
    )
    parser.add_argument(
        "--asm",
        action="store_true",
        help="compare the assembly of the whole pipeline (no --stop-after), file by file",
    )
    parser.add_argument(
        "--corpus",
        type=Path,
        action="append",
        default=[],
        help="compare the `.ll` files below this directory (searched recursively; may be repeated) "
        "instead of the Python repo's tests",
    )
    parser.add_argument(
        "--sample",
        type=int,
        help="compare only this many of the files, chosen by --seed (a large --corpus)",
    )
    parser.add_argument(
        "--seed", type=int, default=0, help="the random seed of --sample (default 0)"
    )
    parser.add_argument("-j", "--jobs", type=int, default=8, help="files compared at a time (default 8)")
    parser.add_argument(
        "--python-timeout",
        type=int,
        default=300,
        metavar="SECONDS",
        help="skip a file Python takes longer for (default 300); raise it and --refresh, or "
        "delete the file's .why in WORKDIR, to compare such a file",
    )
    parser.add_argument(
        "--slice",
        type=int,
        help="with --sample N: the files N*slice to N*(slice+1) of one shuffle of the corpus by "
        "--seed, so that the slices of one seed never share a file",
    )
    parser.add_argument("files", nargs="*", help="`.ll` paths relative to the Python repo")
    args = parser.parse_args()
    repo = args.python_repo
    if args.corpus:
        default = sorted(str(p.resolve()) for directory in args.corpus for p in directory.rglob("*.ll"))
    else:
        # AArch64-only fixtures are outside the x86 comparison.
        default = sorted(
            str(p.relative_to(repo)) for p in (repo / "test").rglob("*.ll")
            if not p.is_relative_to(repo / "test/aarch64")
            and not p.is_relative_to(repo / "test/unit/aarch64_run")
            and p != repo / "test/debuginfo/aarch64.ll"
        )
    if args.slice is not None:
        if args.sample is None:
            parser.error("--slice needs --sample")
        shuffled = list(default)
        random.Random(args.seed).shuffle(shuffled)
        default = sorted(shuffled[args.slice * args.sample : (args.slice + 1) * args.sample])
    elif args.sample is not None and args.sample < len(default):
        default = sorted(random.Random(args.seed).sample(default, args.sample))
    files = args.files or default
    suffix = "" if args.stop_after == "isel.llvm2mir.llvm2mir" else "-" + args.stop_after.rsplit(".", 1)[-1]
    def suffix_of(stage: str) -> str:
        return "" if stage == "isel.llvm2mir.llvm2mir" else "-" + stage.rsplit(".", 1)[-1]

    from_leaf = "-from-" + args.from_stage.rsplit(".", 1)[-1] if args.from_stage else ""
    extra = shlex.split(args.extra_args)
    stop = ["--asm=full"] if args.asm else [f"--stop-after={args.stop_after}"]
    tag = ("+" + re.sub(r"\W+", "", args.extra_args) if extra else "") + ("+asm" if args.asm else "")
    oracle = args.workdir / ("oracle" + suffix + from_leaf + tag)
    rust = args.workdir / ("rust" + suffix + ("-from-" + args.from_stage.rsplit(".", 1)[-1] if args.from_stage else "") + tag)
    source_dir = args.workdir / ("oracle" + suffix_of(args.from_stage)) if args.from_stage else None
    oracle.mkdir(parents=True, exist_ok=True)
    rust.mkdir(parents=True, exist_ok=True)
    check_binary()
    revision = python_revision(repo)
    stamp = oracle / ".python-revision"
    if not args.refresh and (not stamp.exists() or stamp.read_text() != revision):
        for cached in (*oracle.glob("*.mi"), *oracle.glob("*.why")):
            cached.unlink()
    stamp.write_text(revision)
    if source_dir is not None:
        source_stamp = source_dir / ".python-revision"
        if not source_stamp.exists() or source_stamp.read_text() != revision:
            sys.exit(f"{source_dir} was made at another Python revision: compare --stop-after={args.from_stage} first")

    def key(path: str) -> str:
        return path.replace("/", "__") + ".mi"

    def why(path: str) -> Path:
        """Where the reason is kept why there is no Python output for `path`."""
        return oracle / (key(path) + ".why")

    def skipped(path: str) -> tuple[str, str, str]:
        return path, "skipped", read_output(why(path))

    def no_oracle(path: str, reason: str) -> None:
        write_output(why(path), reason)
        write_output(oracle / key(path), "")

    def make_oracle(path: str) -> None:
        target = oracle / key(path)
        # An empty output without its reason is from before reasons were kept: make it again.
        if target.exists() and not args.refresh and (read_output(target) or why(path).exists()):
            return
        if source_dir is not None:
            # Python on the same MIR input, running just the pass.
            given = source_dir / key(path)
            if not given.exists() or not read_output(given):
                no_oracle(path, f"no Python output after {args.from_stage}")
                return
            command = [repo / ".venv/bin/python", "cg_test.py", f"--run-pass={args.stop_after}", *extra, str(given)]
        else:
            command = [repo / ".venv/bin/python", "cg_test.py", *stop, *extra, path]
        try:
            result = run(command, timeout=args.python_timeout, cwd=repo)
        except subprocess.TimeoutExpired:
            no_oracle(path, f"Python timed out after {args.python_timeout} s")
            return
        if result.returncode != 0 or not result.stdout:
            last = (result.stderr.strip().splitlines() or ["no output"])[-1][:200]
            no_oracle(path, f"Python fails: {last}")
            return
        write_output(target, result.stdout)
        why(path).unlink(missing_ok=True)

    def split_functions(text: str) -> dict[str, str]:
        parts = re.split(r"(?m)^(?=func @)", text)
        result = {}
        for part in parts[1:] if parts and not parts[0].startswith("func @") else parts:
            match = re.match(r"func @(\S+)", part)
            if match:
                # The import lines before the next function belong to no function.
                text = re.sub(r"(?m)^[gx] = import \w+\n", "", part)
                # A data block before the next function belongs to no function.
                text = re.sub(r"(?ms)^data \{\n.*?^\}\n", "", text)
                result[match.group(1)] = text.strip("\n")
        return result

    function_results: list[tuple[str, str, str, str]] = []

    def compare_functions(path: str) -> tuple[str, str, str]:
        want = read_output(oracle / key(path))
        if not want:
            return skipped(path)
        command = [BIN, *stop, *extra, path]
        if source_dir is not None:
            command = [BIN, f"--run-pass={args.stop_after}", *extra, str(source_dir / key(path))]
        env = dict(os.environ, LLPARSE_KEEP_GOING="1")
        try:
            result = run(command, timeout=300, cwd=repo, env=env)
        except subprocess.TimeoutExpired:
            return path, "error", "cg_test timed out"
        write_output(rust / key(path), result.stdout)
        if result.returncode != 0:
            return path, "error", (result.stderr.strip().splitlines() or [""])[0][:100]
        wanted = split_functions(want)
        got = split_functions(result.stdout)
        unsupported = {}
        for line in result.stderr.splitlines():
            match = re.match(r"unsupported @(\S+?): (.*)", line)
            if match:
                unsupported[match.group(1)] = match.group(2)
        for name in wanted:
            if name in unsupported:
                function_results.append((path, name, "unsupported", unsupported[name][:120]))
            elif name not in got:
                function_results.append((path, name, "missing", ""))
            elif got[name] == wanted[name]:
                function_results.append((path, name, "exact", ""))
            elif normalize(got[name]) == normalize(wanted[name]):
                function_results.append((path, name, "names", ""))
            else:
                function_results.append((path, name, "diff", ""))
        return path, "compared", ""

    def compare(path: str) -> tuple[str, str, str]:
        if args.per_function:
            return compare_functions(path)
        want = read_output(oracle / key(path))
        if not want:
            return skipped(path)
        if source_dir is not None:
            if not read_output(source_dir / key(path)):
                return skipped(path)
            command = [BIN, f"--run-pass={args.stop_after}", *extra, str(source_dir / key(path))]
        else:
            command = [BIN, *stop, *extra, path]
        try:
            result = run(command, timeout=300, cwd=repo)
        except subprocess.TimeoutExpired:
            return path, "error", "cg_test timed out"
        write_output(rust / key(path), result.stdout)
        if result.returncode != 0:
            return path, "error", (result.stderr.strip().splitlines() or [""])[0][:100]
        if result.stdout == want:
            return path, "exact", ""
        if normalize(result.stdout) == normalize(want):
            return path, "names", ""
        return path, "diff", ""

    def make_and_compare(path: str) -> tuple[str, str, str]:
        # File by file, so that a difference shows before the rest of a large sample is done.
        make_oracle(path)
        outcome = compare(path)
        if outcome[1] in ("diff", "error"):
            print(*outcome, flush=True)
        return outcome

    with ThreadPoolExecutor(args.jobs) as pool:
        results = list(pool.map(make_and_compare, files))
    if args.corpus:
        for path, status, message in results:
            if status == "skipped":
                print(f"skipped {path}: {message}")
    counts = collections.Counter(status for _, status, _ in results)
    print(dict(counts))
    # Both files carry the whole identity of the run, so that none is mistaken for another's.
    identity = suffix + from_leaf + tag
    for message, count in collections.Counter(m for _, s, m in results if s == "error").most_common(15):
        print(f"{count:4} {message}")
    (args.workdir / ("results" + identity + ".txt")).write_text(
        "".join(f"{status} {path} {message}\n" for path, status, message in results)
    )
    if args.per_function:
        by_status = collections.Counter(status for _, _, status, _ in function_results)
        print("functions:", dict(by_status))
        for message, count in collections.Counter(
            m for _, _, s, m in function_results if s == "unsupported"
        ).most_common(25):
            print(f"{count:5} {message}")
        (args.workdir / ("functions" + identity + ".txt")).write_text(
            "".join(f"{s} {p} @{n} {m}\n" for p, n, s, m in sorted(function_results))
        )
        sys.exit(0 if by_status["diff"] + by_status["missing"] == 0 else 1)
    sys.exit(0 if counts["exact"] + counts["skipped"] == len(results) else 1)


if __name__ == "__main__":
    main()
