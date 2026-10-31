"""The tests the SPEC CPU2006 suite writes: bench.py accepts each, and every
reference they name is committed. The suite lives in the compilerbench
repository, at ~/dev/compilerbench/spec2006-redist or where
$SPEC2006_REDIST_SUITE names it; without it the tests skip. No SPEC sources
are needed: the tests are configured without the programs, against an empty
checkout."""

from __future__ import annotations

import json
import os
import shutil
import subprocess
from pathlib import Path

import pytest

from test.unit.test_bench import bench

SUITE = Path(
    os.environ.get("SPEC2006_REDIST_SUITE", "~/dev/compilerbench/spec2006-redist")
).expanduser()
PROGRAMS = ("403.gcc", "445.gobmk", "456.hmmer", "462.libquantum")


@pytest.fixture(scope="module")
def workload(tmp_path_factory: pytest.TempPathFactory) -> Path:
    if not shutil.which("cmake") or not shutil.which("ninja"):
        pytest.skip("needs cmake and ninja")
    if not (SUITE / "CMakeLists.txt").is_file():
        pytest.skip(f"no SPEC CPU2006 suite at {SUITE}")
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
                    "file": f"/src/{program}.ll",
                    "command": f"clang -DSPEC_CPU -c /src/{program}.ll",
                    "output": f"{program}/CMakeFiles/{program}.dir/main.ll.o",
                }
                for program in PROGRAMS
            ]
        )
    )
    return build


def test_every_test_is_accepted(workload: Path) -> None:
    assert not (workload / "bench.toml").exists()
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
        run_type = benchmark.name.rsplit("/", 1)[1].split(".")[0]
        assert benchmark.timed == (run_type != "test")
        assert (benchmark.skipped is not None) == (run_type == "ref")


def test_default_selection(workload: Path) -> None:
    benchmarks, _ = bench.select_external([f"spec={workload}"], [], None)
    names = {b.name.removeprefix("spec/") for b in benchmarks}
    assert names == {
        "403.gcc/test.cccp",
        "403.gcc/train.integrate",
        "445.gobmk/test.capture",
        "445.gobmk/test.connect",
        "445.gobmk/test.connect_rot",
        "445.gobmk/test.connection",
        "445.gobmk/test.connection_rot",
        "445.gobmk/test.cutstone",
        "445.gobmk/test.dniwog",
        "445.gobmk/train.arb",
        "445.gobmk/train.arend",
        "445.gobmk/train.arion",
        "445.gobmk/train.atari_atari",
        "445.gobmk/train.blunder",
        "445.gobmk/train.buzco",
        "445.gobmk/train.nicklas2",
        "445.gobmk/train.nicklas4",
        "456.hmmer/test.bombesin",
        "456.hmmer/train.leng100",
        "462.libquantum/test.33_5",
        "462.libquantum/train.143_25",
    }
    timed = {b.name.rsplit("/", 1)[1].split(".")[0] for b in benchmarks if b.timed}
    assert timed == {"train"}
