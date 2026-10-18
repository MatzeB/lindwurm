"""Test distribution across pytest-xdist workers, and `.mi` test collection."""

from __future__ import annotations

from contextlib import redirect_stderr, redirect_stdout
from io import StringIO
from pathlib import Path

import pytest

# Tests of these modules are independent and numerous: let them spread over all
# workers rather than keeping a module's tests together (`--dist=loadgroup`).
SPREAD_MODULES = frozenset({"test_mir_roundtrip.py"})


def pytest_addoption(parser: pytest.Parser) -> None:
    parser.addoption(
        "--update-mi",
        action="store_true",
        help="rewrite the output blocks of .mi tests instead of checking them",
    )


@pytest.hookimpl(tryfirst=True)
def pytest_collection_modifyitems(items: list[pytest.Item]) -> None:
    """Keep each module on one worker, which shares its module-scoped compiled
    libraries, except for the modules that spread.

    This runs before xdist's own hook in the workers, which reads the groups
    into the node ids that the scheduler distributes by; marks added after it
    group nothing."""
    for item in items:
        module = item.path.name
        if module not in SPREAD_MODULES:
            item.add_marker(pytest.mark.xdist_group(str(item.path)))


def pytest_collect_file(parent: pytest.Collector, file_path: Path) -> MIFile | None:
    """A `.mi` file with a `// RUN:` line is a test; one without is an input
    that other tests read."""
    if file_path.suffix != ".mi":
        return None
    with file_path.open(encoding="utf-8") as stream:
        if not any(line.startswith("// RUN:") for line in stream):
            return None
    return MIFile.from_parent(parent, path=file_path)


class MIFile(pytest.File):
    def collect(self) -> list[MITest]:
        return [MITest.from_parent(self, name=self.path.name)]


class MICheckError(Exception):
    """What the driver printed for a failed check."""


class MITest(pytest.Item):
    """`cg_test.py --check FILE.mi`, or `--update` with `--update-mi`, run
    in-process: importing the backend costs more than most tests run."""

    def runtest(self) -> None:
        # Imported here, so that a run collecting no .mi test does not pay
        # for loading the backend.
        import cg_test  # noqa: PLC0415
        import x86.isel  # noqa: PLC0415

        update = self.config.getoption("--update-mi")
        output = StringIO()
        reuse_flags = x86.isel.REUSE_FLAGS
        status: object = 0
        try:
            with redirect_stdout(output), redirect_stderr(output):
                cg_test.main(["--update" if update else "--check", str(self.path)])
        except SystemExit as exit:
            status = exit.code
        finally:
            # A RUN line may switch this off for its own run.
            x86.isel.REUSE_FLAGS = reuse_flags
        if status:
            raise MICheckError(output.getvalue())
        if update and output.getvalue():
            print(output.getvalue(), end="")

    def repr_failure(
        self,
        excinfo: pytest.ExceptionInfo[BaseException],
        style: str | None = None,
    ) -> str:
        if isinstance(excinfo.value, MICheckError):
            return str(excinfo.value)
        return str(super().repr_failure(excinfo))

    def reportinfo(self) -> tuple[Path, int, str]:
        return self.path, 0, f"mi: {self.name}"
