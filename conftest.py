"""Test distribution across pytest-xdist workers, and `.mi` test collection."""

from __future__ import annotations

from contextlib import redirect_stderr, redirect_stdout
from io import StringIO
from operator import itemgetter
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


# The pytest cache entry with the seconds each group of tests took when it
# last ran.
DURATIONS_KEY = "llparse/group_durations"


def _group(nodeid: str) -> str:
    """The group of the test `nodeid`: its file, or the test itself in a
    module that spreads. xdist appends `@group` to grouped node ids."""
    nodeid = nodeid.split("@", 1)[0]
    path = nodeid.split("::", 1)[0]
    return nodeid if Path(path).name in SPREAD_MODULES else path


@pytest.hookimpl(tryfirst=True)
def pytest_collection_modifyitems(
    config: pytest.Config, items: list[pytest.Item]
) -> None:
    """Keep each module on one worker, which shares its module-scoped compiled
    libraries, except for the modules that spread, and start the groups that
    took longest last time first.

    This runs before xdist's own hook in the workers, which reads the groups
    into the node ids that the scheduler distributes by; marks added after it
    group nothing. xdist hands the groups out in the order of the items
    (`--no-loadscope-reorder`); its own order, by the number of tests, put
    the long `.t` files, one test each, last, to start when the others were
    nearly done. Without durations from an earlier run the groups go by
    their number of tests as before. Every worker reads the same durations,
    and collects the same order."""
    for item in items:
        module = item.path.name
        if module not in SPREAD_MODULES:
            item.add_marker(pytest.mark.xdist_group(str(item.path)))
    cache = getattr(config, "cache", None)
    durations = cache.get(DURATIONS_KEY, {}) if cache is not None else {}
    groups = [_group(item.nodeid) for item in items]
    if durations:
        costs = {group: durations.get(group, 0.0) for group in groups}
    else:
        costs = dict.fromkeys(groups, 0.0)
        for group in groups:
            costs[group] += 1
    keyed = [(-costs[group], item) for group, item in zip(groups, items, strict=True)]
    # Stable: a group's tests keep their order, and so do groups that cost
    # the same.
    keyed.sort(key=itemgetter(0))
    items[:] = [item for _, item in keyed]


class DurationRecorder:
    """Adds up how long each group of tests took, and keeps the sums in the
    pytest cache for the next run to start the longest groups first. Groups
    this run did not reach keep what they had."""

    def __init__(self, cache: pytest.Cache) -> None:
        self.cache = cache
        self.durations: dict[str, float] = {}

    def pytest_runtest_logreport(self, report: pytest.TestReport) -> None:
        group = _group(report.nodeid)
        self.durations[group] = self.durations.get(group, 0.0) + report.duration

    def pytest_sessionfinish(self) -> None:
        if not self.durations:
            return
        durations = self.cache.get(DURATIONS_KEY, {})
        durations.update(
            (group, round(seconds, 2)) for group, seconds in self.durations.items()
        )
        self.cache.set(DURATIONS_KEY, durations)


def pytest_configure(config: pytest.Config) -> None:
    # The controller records; an xdist worker only runs tests. Without the
    # cache plugin (`-p no:cacheprovider`) there is no `config.cache`.
    cache = getattr(config, "cache", None)
    if cache is not None and not hasattr(config, "workerinput"):
        config.pluginmanager.register(DurationRecorder(cache))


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
