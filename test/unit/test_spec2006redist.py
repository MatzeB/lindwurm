"""The tests bench_suites/spec2006redist writes: bench.py accepts each, and
every reference they name is committed. No SPEC sources are needed: the
tests are configured without the programs, against an empty checkout."""

from __future__ import annotations

import json
import shutil
import subprocess
from pathlib import Path

import pytest

from test.unit.test_bench import ROOT, bench

SUITE = ROOT / "bench_suites" / "spec2006redist"
PROGRAMS = ("403.gcc", "445.gobmk", "456.hmmer", "462.libquantum")


@pytest.fixture(scope="module")
def workload(tmp_path_factory: pytest.TempPathFactory) -> Path:
    if not shutil.which("cmake") or not shutil.which("ninja"):
        pytest.skip("needs cmake and ninja")
    root = tmp_path_factory.mktemp("spec")
    (root / "modified").mkdir()
    build = tmp_path_factory.mktemp("build")
    subprocess.run(
        [  # noqa: S607 - checked above
            "cmake",
            "-G",
            "Ninja",
            "-S",
            str(SUITE),
            "-B",
            str(build),
            "-DSPEC2006_PROGRAMS=OFF",
            f"-DSPEC2006_REDIST_ROOT={root}",
        ],
        check=True,
        capture_output=True,
    )
    # One translation unit per program stands in for the sources part.
    (build / "compile_commands.json").write_text(
        json.dumps(
            [
                {
                    "directory": ".",
                    "file": f"/src/{program}.c",
                    "command": f"clang -DSPEC_CPU -c /src/{program}.c",
                    "output": f"{program}/CMakeFiles/{program}.dir/main.c.o",
                }
                for program in PROGRAMS
            ]
        )
    )
    return build


def test_every_test_is_accepted(workload: Path) -> None:
    benchmarks, remaining = bench.select_external([f"spec={workload}"], ["spec/"], None)
    assert not remaining
    names = {b.name for b in benchmarks}
    assert len(names) == 37
    assert "spec/445.gobmk/test.capture" in names
    for benchmark in benchmarks:
        assert benchmark.units[0].flags == ("-DSPEC_CPU",)
        assert benchmark.verify_commands and not benchmark.exit_status_only
        missing = [path for path in benchmark.verify_inputs if not path.is_file()]
        assert not missing, f"{benchmark.name}: no reference {missing}"


def test_default_selection(workload: Path) -> None:
    benchmarks, _ = bench.select_external([f"spec={workload}"], [], None)
    names = {b.name.removeprefix("spec/") for b in benchmarks}
    assert names and all(not name.split("/")[1].startswith("ref.") for name in names)
    timed = {b.name.rsplit("/", 1)[1].split(".")[0] for b in benchmarks if b.timed}
    assert timed == {"train"}
