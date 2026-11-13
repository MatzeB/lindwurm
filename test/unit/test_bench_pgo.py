"""bench.py --pgo: training inputs, the profile entry, profile-annotated IR
keys and what reports say (doc/bench_pgo.md)."""

from __future__ import annotations

import importlib.util
import json
import sys
from pathlib import Path
from subprocess import CompletedProcess
from types import ModuleType

import pytest

ROOT = Path(__file__).resolve().parents[2]


def _bench() -> ModuleType:
    spec = importlib.util.spec_from_file_location(
        "bench", ROOT / "scripts" / "bench.py"
    )
    assert spec is not None and spec.loader is not None
    module = importlib.util.module_from_spec(spec)
    sys.modules["bench"] = module
    spec.loader.exec_module(module)
    return module


bench = _bench()


def _suite(root: Path) -> Path:
    for name in ("Shootout/sieve.c", "Shootout/fib2.c"):
        path = root / "SingleSource" / "Benchmarks" / name
        path.parent.mkdir(parents=True, exist_ok=True)
        path.write_text("int main(void) { return 0; }\n")
    return root


def _profile(path: Path, sha256: str, train: str = "small") -> object:
    path.write_bytes(sha256.encode())
    return bench.PgoProfile(path, sha256, train)


def test_parse_pgo(tmp_path: Path) -> None:
    assert bench.parse_pgo("off") == ("off", None)
    assert bench.parse_pgo("train") == ("train", None)
    profile = tmp_path / "p.profdata"
    profile.write_bytes(b"x")
    assert bench.parse_pgo(f"path:{profile}") == ("path", profile)
    for wrong in ("on", "path:", f"path:{tmp_path / 'missing'}"):
        with pytest.raises(SystemExit):
            bench.parse_pgo(wrong)
    assert bench.pgo_train_choice("x", {}) == "auto"
    assert bench.pgo_train_choice("x", {"pgo_train": "same"}) == "same"
    with pytest.raises(SystemExit):
        bench.pgo_train_choice("x", {"pgo_train": "ref"})


def test_pgo_is_refused_for_gcc_and_other_programs(tmp_path: Path) -> None:
    suite = _suite(tmp_path / "suite")
    sieve = bench.suite_benchmark(suite, "Shootout/sieve.c")
    llc = bench.Config("llc", "llc")
    assert bench.pgo_refusal([sieve], [llc]) is None
    refusal = bench.pgo_refusal([sieve], [llc, bench.Config("gcc", "gcc")])
    assert refusal is not None and "-c gcc" in refusal
    ll = tmp_path / "x.ll"
    ll.write_text("")
    local = bench.Benchmark("x", ll)
    refusal = bench.pgo_refusal([sieve, local], [llc])
    assert refusal is not None and "x" in refusal


def test_pgo_ir_is_keyed_by_the_profile_contents(
    tmp_path: Path, monkeypatch: pytest.MonkeyPatch
) -> None:
    suite = _suite(tmp_path / "suite")
    benchmark = bench.suite_benchmark(suite, "Shootout/sieve.c")
    state = tmp_path / "state"
    monkeypatch.setattr(bench, "git_version", lambda _root: "commit")
    monkeypatch.setattr(bench, "tool_version", lambda _tool: {"version": "clang 23"})
    plain: list[object] = []
    profiled: list[Path] = []

    def unit_ir(unit: object, out: Path, _march: str) -> Path:
        plain.append(unit)
        out.parent.mkdir(parents=True, exist_ok=True)
        out.write_text("plain", encoding="utf-8")
        return out

    def pgo_unit_ir(_unit: object, out: Path, _march: str, profile: Path) -> None:
        profiled.append(profile)
        out.parent.mkdir(parents=True, exist_ok=True)
        out.write_text(f"with {profile.read_text(encoding='utf-8')}", encoding="utf-8")
        bench.pgo_annotate_ir(out, "")

    monkeypatch.setattr(bench, "_unit_ir", unit_ir)
    monkeypatch.setattr(bench, "_pgo_unit_ir", pgo_unit_ir)
    first = bench.prepare_ir([benchmark], suite, state, "x86-64")
    a = _profile(tmp_path / "a.profdata", "a")
    with_a = bench.prepare_ir(
        [benchmark], suite, state, "x86-64", profiles={benchmark.name: a}
    )
    assert with_a != first
    assert len(plain) == 1 and len(profiled) == 1
    # The same contents elsewhere reuse the entry; other contents do not.
    moved = _profile(tmp_path / "moved.profdata", "a")
    again = bench.prepare_ir(
        [benchmark], suite, state, "x86-64", profiles={benchmark.name: moved}
    )
    assert again == with_a and len(profiled) == 1
    b = _profile(tmp_path / "b.profdata", "b")
    with_b = bench.prepare_ir(
        [benchmark], suite, state, "x86-64", profiles={benchmark.name: b}
    )
    assert with_b != with_a and len(profiled) == 2
    # Programs without a profile keep their plain entries.
    assert bench.prepare_ir([benchmark], suite, state, "x86-64") == first
    assert len(plain) == 1
    [ll] = with_b[benchmark.name]
    assert ll.read_text().endswith("with b")
    assert bench.pgo_ir_counts([ll]) == (0, 0)


def test_profile_use_diagnostics_are_counted_and_kept(tmp_path: Path) -> None:
    diagnostics = (
        "warning: a.c: function control flow change detected (hash mismatch) f "
        "Hash = 1 up to 3 count discarded [-Wbackend-plugin]\n"
        "warning: a.c: no profile data available for function g Hash = 2 "
        "up to 0 count discarded [-Wbackend-plugin]\n"
        "warning: a.c: no profile data available for function h Hash = 3 "
        "up to 0 count discarded [-Wbackend-plugin]\n"
    )
    assert bench.pgo_use_counts(diagnostics) == (1, 2)
    ll = tmp_path / "a.ll"
    ll.write_text("; ModuleID = 'a.c'\n")
    bench.pgo_annotate_ir(ll, diagnostics)
    other = tmp_path / "b.ll"
    other.write_text("; ModuleID = 'b.c'\n")
    bench.pgo_annotate_ir(other, diagnostics)
    assert ll.read_text().splitlines()[1] == "; ModuleID = 'a.c'"
    assert bench.pgo_ir_counts([ll, other]) == (2, 4)
    assert "-w" not in bench.PGO_SUITE_FLAGS
    assert "-Wbackend-plugin" in bench.PGO_SUITE_FLAGS


def _configured(build: Path, verify: str) -> Path:
    directory = build / "MultiSource/Applications/prog"
    directory.mkdir(parents=True, exist_ok=True)
    test = directory / "prog.test"
    test.write_text(f"RUN: cd %S ; %S/prog < commands\nVERIFY: {verify}\n")
    return test


def test_small_input_where_the_configuration_differs(tmp_path: Path) -> None:
    source = tmp_path / "suite" / "MultiSource/Applications/prog"
    source.mkdir(parents=True)
    (source / "prog.c").write_text("int main(void) { return 0; }\n")
    build, small = tmp_path / "build", tmp_path / "small"
    test = _configured(build, "%b/fpcmp-target %o %S/prog.reference_output")
    benchmark = bench.Benchmark(
        "MultiSource/Applications/prog",
        source,
        multi_units=(bench.Unit(source / "prog.c"),),
        lit_test=test,
    )
    assert bench.pgo_small_test(benchmark, build, small) is None
    _configured(small, "%b/fpcmp-target %o %S/prog.reference_output")
    assert bench.pgo_small_test(benchmark, build, small) is None
    small_test = _configured(small, "%b/fpcmp-target %o %S/prog.reference_output.small")
    assert bench.pgo_small_test(benchmark, build, small) == small_test
    assert not bench.pgo_sources_test_small(benchmark)
    (source / "CMakeLists.txt").write_text("if(SMALL_PROBLEM_SIZE)\nendif()\n")
    assert not bench.pgo_sources_test_small(benchmark)
    (source / "sizes.h").write_text("#ifdef SMALL_PROBLEM_SIZE\n#endif\n")
    assert bench.pgo_sources_test_small(benchmark)


def _unit(source: Path, build: Path, *flags: str) -> object:
    """A unit as a configured `build` records it, including from there."""
    return bench.Unit(source, (*flags, f"-I{build}/include", "-DX=1"))


def test_small_configurations_that_change_the_flags_are_another_program(
    tmp_path: Path,
) -> None:
    """The small configuration's own define and paths into its build do not
    change the program; any other flag, such as Polybench's SMALL_DATASET,
    makes the small reference output that of another program."""
    build, small = tmp_path / "build", tmp_path / "small"
    source = tmp_path / "suite" / "prog.c"
    normal = (_unit(source, build),)
    define = "-DSMALL_PROBLEM_SIZE"
    assert not bench.pgo_small_units_differ(
        normal, build, (_unit(source, small, define),), small
    )
    assert not bench.pgo_small_units_differ(
        normal, build, (_unit(source, small, "-D", "SMALL_PROBLEM_SIZE"),), small
    )
    assert bench.pgo_small_units_differ(
        normal, build, (_unit(source, small, define, "-DSMALL_DATASET"),), small
    )
    other = bench.Unit(source, (define, f"-I{small}/include", "-DX=2"))
    assert bench.pgo_small_units_differ(normal, build, (other,), small)
    extra = bench.Unit(tmp_path / "suite" / "small.c")
    assert bench.pgo_small_units_differ(
        normal, build, (_unit(source, small), extra), small
    )


def _configured_program(build: Path, source: Path, reference: str, flags: str) -> None:
    """A configured program `prog` with one unit, its lit test and its entry
    in the compilation database."""
    test = _configured(build, f"%b/fpcmp-target %o %S/{reference}")
    objects = test.parent / "CMakeFiles" / "prog.dir"
    (build / "compile_commands.json").write_text(
        json.dumps(
            [
                {
                    "directory": str(build),
                    "file": str(source),
                    "output": f"{objects}/prog.c.o",
                    "command": f"/usr/bin/clang -O3 {flags} "
                    f"-o {objects}/prog.c.o -c {source}",
                }
            ]
        )
    )


@pytest.mark.parametrize(
    ("small_flags", "kind"),
    [
        ("-DSMALL_PROBLEM_SIZE -DHASHBITS=23", "small"),
        ("-DSMALL_PROBLEM_SIZE -DHASHBITS=15", "same"),
    ],
)
def test_training_input_follows_the_small_configurations_flags(
    tmp_path: Path, monkeypatch: pytest.MonkeyPatch, small_flags: str, kind: str
) -> None:
    """Obsequi's small configuration compiles a smaller hash table, whose
    output the small reference holds: it trains on the measured input."""
    source = tmp_path / "suite" / "MultiSource/Applications/prog" / "prog.c"
    source.parent.mkdir(parents=True)
    source.write_text("int main(void) { return 0; }\n")
    build, small = tmp_path / "build", tmp_path / "small"
    _configured_program(build, source, "prog.reference_output", "-DHASHBITS=23")
    _configured_program(small, source, "prog.reference_output.small", small_flags)
    monkeypatch.setattr(bench, "SUITE_BUILD", build)
    monkeypatch.setattr(bench, "pgo_small_build", lambda _suite, _state: small)
    monkeypatch.setattr(bench, "prepare_benchmark", lambda *_args: "reference")
    benchmark = bench.configured_benchmark(
        build, source.parent, "MultiSource/Applications/prog", {}
    )
    _train, trained, _expected = bench.pgo_training(
        benchmark, "auto", tmp_path / "suite", tmp_path / "state", tmp_path / "rt"
    )
    assert trained == kind


def test_programs_without_a_small_input_train_on_the_measured_one(
    tmp_path: Path,
) -> None:
    suite = _suite(tmp_path / "suite")
    benchmark = bench.suite_benchmark(suite, "Shootout/sieve.c")
    state = tmp_path / "state"
    state.mkdir()
    train, kind, expected = bench.pgo_training(
        benchmark, "auto", suite, state, tmp_path / "runtime"
    )
    assert kind == "same" and expected is None
    assert train is not benchmark and train.args == benchmark.args
    assert train.run_directory.is_relative_to(tmp_path / "runtime")
    with pytest.raises(RuntimeError, match="no small input"):
        bench.pgo_training(benchmark, "small", suite, state, tmp_path / "again")


def test_profile_keys_follow_the_training_run(
    tmp_path: Path, monkeypatch: pytest.MonkeyPatch
) -> None:
    monkeypatch.setattr(bench, "tool_version", lambda _tool: {"version": "23"})
    source = tmp_path / "prog.c"
    source.write_text("int main(void) { return 0; }\n")
    data = tmp_path / "input"
    data.write_text("first")
    benchmark = bench.Benchmark(
        "prog", source, stdin=data, multi_units=(bench.Unit(source),)
    )
    base = {"suite": "s", "commit": "c"}
    first = bench.pgo_profile_key(benchmark, benchmark, "small", base)
    assert bench.pgo_profile_key(benchmark, benchmark, "small", base) == first
    assert bench.pgo_profile_key(benchmark, benchmark, "same", base) != first
    data.write_text("second")
    assert bench.pgo_profile_key(benchmark, benchmark, "small", base) != first
    data.write_text("first")
    benchmark.args = ("-n", "2")
    assert bench.pgo_profile_key(benchmark, benchmark, "small", base) != first
    benchmark.args = ()
    benchmark.multi_units = (bench.Unit(source, ("-DX",)),)
    assert bench.pgo_profile_key(benchmark, benchmark, "small", base) != first


def test_profiles_trained_with_lto_are_entries_of_their_own(
    tmp_path: Path, monkeypatch: pytest.MonkeyPatch
) -> None:
    """A profile trained without LTO keeps the key it had before LTO
    training; thin and full each train their own."""
    monkeypatch.setattr(bench, "tool_version", lambda _tool: {"version": "23"})
    source = tmp_path / "prog.c"
    source.write_text("int main(void) { return 0; }\n")
    benchmark = bench.Benchmark("prog", source, multi_units=(bench.Unit(source),))
    base = {"suite": "s", "commit": "c"}
    plain = bench.pgo_profile_key(benchmark, benchmark, "same", base)
    assert bench.pgo_profile_key(benchmark, benchmark, "same", base, "off") == plain
    assert "lto" not in plain
    assert plain["harness"] == bench.code_identity(bench._pgo_train)
    thin = bench.pgo_profile_key(benchmark, benchmark, "same", base, "thin")
    full = bench.pgo_profile_key(benchmark, benchmark, "same", base, "full")
    assert len({str(plain), str(thin), str(full)}) == 3
    assert thin["harness"] == bench.code_identity(bench._pgo_train_runs)
    assert thin["lto_options"] == bench.LTO_OPTIONS


def _lto_tools(commands: list[list[str]], symbols: str) -> object:
    """A stand-in for bench.run that records commands and writes what
    clang, llvm-lto2 and llvm-dis would."""

    def run(command: list[str], **options: object) -> CompletedProcess[str]:
        commands.append(command)
        cwd = options.get("cwd")
        assert cwd is None or isinstance(cwd, Path)
        if command[:2] == ["llvm-lto2", "dump-symtab"]:
            return CompletedProcess(command, 0, symbols, "")
        if command[:2] == ["llvm-lto2", "run"]:
            assert cwd is not None
            units = [arg for arg in command if arg.endswith(".bc")]
            for task in range(len(units) + 1):
                if "-save-temps" in command:
                    (cwd / f"out.{task}.5.precodegen.bc").write_text(
                        "bc", encoding="utf-8"
                    )
                elif task:
                    (cwd / f"out.{task}").write_text("object", encoding="utf-8")
            return CompletedProcess(command, 0, "", "")
        if "-o" in command:
            Path(command[command.index("-o") + 1]).write_text("made", encoding="utf-8")
        return CompletedProcess(command, 0, "", "")

    return run


def _profile_free(command: list[str]) -> list[str]:
    """A compile command without its profile and diagnostic flags and with
    only the name of its output."""
    drop = {"-w", *bench.PGO_DIAGNOSTICS, *bench.PGO_INSTRUMENT}
    result = [
        arg
        for arg in command
        if arg not in drop and not arg.startswith("-fprofile-use=")
    ]
    out = result.index("-o") + 1
    result[out] = Path(result[out]).name
    return result


@pytest.mark.parametrize("mode", ["thin", "full"])
def test_lto_training_builds_as_the_profile_use_build(
    tmp_path: Path, monkeypatch: pytest.MonkeyPatch, mode: str
) -> None:
    """The instrumented LTO build compiles every unit with the profile-use
    build's pre-link command, generating instead of using the profile, runs
    llvm-lto2 with the same options and resolutions through code
    generation, the runtime's symbols kept visible, and links the objects
    in task order."""
    units = tuple(bench.Unit(tmp_path / f"{name}.c", ("-DX",)) for name in "ab")
    benchmark = bench.Benchmark(
        "MultiSource/X/p", tmp_path, multi_units=units, libraries=("-lz",)
    )
    symbols = "D------X main\nD-----H- __llvm_profile_raw_version\nD------- f\n"
    use: list[list[str]] = []
    monkeypatch.setattr(bench, "run", _lto_tools(use, symbols))
    outputs = [
        tmp_path / "ir" / f"{index}.ll"
        for index in range(bench.lto_module_count(benchmark, mode))
    ]
    profile = tmp_path / "p.profdata"
    bench._lto_ir(benchmark, mode, "x86-64-v3", outputs, profile)
    training: list[list[str]] = []
    monkeypatch.setattr(bench, "run", _lto_tools(training, symbols))
    work = tmp_path / "work"
    work.mkdir()
    exe = bench._pgo_lto_instrumented(benchmark, mode, "x86-64-v3", work)
    assert exe == work / "instrumented"

    def compiles(commands: list[list[str]]) -> list[list[str]]:
        return [c for c in commands if c[0] == "clang" and "-c" in c]

    assert len(compiles(use)) == len(compiles(training)) == 2
    for used, trained in zip(compiles(use), compiles(training), strict=True):
        assert f"-fprofile-use={profile}" in used
        assert ("-flto=thin" if mode == "thin" else "-flto") in trained
        assert all(flag in trained for flag in bench.PGO_INSTRUMENT)
        assert not any(arg.startswith("-fprofile-use") for arg in trained)
        assert _profile_free(used) == _profile_free(trained)
    lto_use = next(c for c in use if c[:2] == ["llvm-lto2", "run"])
    lto_train = next(c for c in training if c[:2] == ["llvm-lto2", "run"])
    assert [arg for arg in lto_use if arg != "-save-temps"] == [
        arg.replace("__llvm_profile_raw_version,plx", "__llvm_profile_raw_version,pl")
        for arg in lto_train
    ]
    assert "-r=0.bc,__llvm_profile_raw_version,plx" in lto_train
    assert "-r=0.bc,f,pl" in lto_train
    link = training[-1]
    assert link[:4] == ["clang", "-fprofile-generate", "-o", str(exe)]
    assert link[4:] == [str(work / "out.1"), str(work / "out.2"), "-lz", "-lm"]


def test_training_profiles_are_cached_and_checked(
    tmp_path: Path, monkeypatch: pytest.MonkeyPatch
) -> None:
    suite = _suite(tmp_path / "suite")
    benchmark = bench.suite_benchmark(suite, "Shootout/sieve.c")
    state = tmp_path / "state"
    monkeypatch.setattr(bench, "git_version", lambda _root: "commit")
    monkeypatch.setattr(bench, "tool_version", lambda _tool: {"version": "23"})
    monkeypatch.setattr(bench, "pgo_profile_summary", lambda _path: {"functions": 1})
    runs: list[Path] = []
    contents = iter(("one", "one", "one", "one", "two"))

    def train(
        _benchmark: object,
        _train: object,
        _expected: object,
        _work: Path,
        _march: str,
        out: Path,
    ) -> None:
        runs.append(out)
        out.write_text(next(contents), encoding="utf-8")

    monkeypatch.setattr(bench, "_pgo_train", train)
    options = {"choice": None, "suite": suite, "state": state, "march": ""}
    first = bench.pgo_profile(benchmark, work=tmp_path / "w1", **options)
    assert isinstance(first, bench.PgoProfile)
    assert first.train == "same" and first.train_equals_measure
    assert first.summary == {"functions": 1}
    second = bench.pgo_profile(benchmark, work=tmp_path / "w2", **options)
    assert isinstance(second, bench.PgoProfile)
    assert second.sha256 == first.sha256 and len(runs) == 1
    checked = bench.pgo_profile(
        benchmark, work=tmp_path / "w3", check_determinism=True, **options
    )
    assert isinstance(checked, bench.PgoProfile) and len(runs) == 3
    failed = bench.pgo_profile(
        benchmark, work=tmp_path / "w4", check_determinism=True, **options
    )
    assert isinstance(failed, str) and "different profiles" in failed


def test_determinism_check_trains_again_in_fresh_runtime(
    tmp_path: Path, monkeypatch: pytest.MonkeyPatch
) -> None:
    suite = _suite(tmp_path / "suite")
    benchmark = bench.suite_benchmark(suite, "Shootout/sieve.c")
    monkeypatch.setattr(bench, "git_version", lambda _root: "commit")
    monkeypatch.setattr(bench, "tool_version", lambda _tool: {"version": "23"})
    monkeypatch.setattr(bench, "pgo_profile_summary", lambda _path: {"functions": 1})
    directories: list[Path] = []

    def train(
        _benchmark: object,
        train: bench.Benchmark,
        _expected: object,
        _work: Path,
        _march: str,
        out: Path,
    ) -> None:
        # Like 456.hmmer, which leaves the file it writes and removes it
        # first in the next run.
        assert train.workdir is not None
        left = train.workdir / "left.new"
        out.write_text("again" if left.exists() else "first", encoding="utf-8")
        left.write_text("", encoding="utf-8")
        directories.append(train.workdir)

    monkeypatch.setattr(bench, "_pgo_train", train)
    checked = bench.pgo_profile(
        benchmark,
        choice=None,
        suite=suite,
        state=tmp_path / "state",
        work=tmp_path / "work",
        march="",
        check_determinism=True,
    )
    assert isinstance(checked, bench.PgoProfile)
    assert len(directories) == 2 and directories[0] == directories[1]


def test_training_follows_the_lto_mode(
    tmp_path: Path, monkeypatch: pytest.MonkeyPatch
) -> None:
    suite = _suite(tmp_path / "suite")
    benchmark = bench.suite_benchmark(suite, "Shootout/sieve.c")
    monkeypatch.setattr(bench, "git_version", lambda _root: "commit")
    monkeypatch.setattr(bench, "tool_version", lambda _tool: {"version": "23"})
    monkeypatch.setattr(bench, "pgo_profile_summary", lambda _path: {})
    built: list[str] = []

    def plain(*args: object) -> None:
        built.append("off")
        Path(str(args[-1])).write_text("off", encoding="utf-8")

    def lto(*args: object, mode: str) -> None:
        built.append(mode)
        Path(str(args[-1])).write_text(mode, encoding="utf-8")

    monkeypatch.setattr(bench, "_pgo_train", plain)
    monkeypatch.setattr(bench, "_pgo_train_runs", lto)
    options = {"choice": None, "suite": suite, "state": tmp_path / "state"}
    profiles = [
        bench.pgo_profile(
            benchmark, work=tmp_path / f"w{index}", march="", lto=mode, **options
        )
        for index, mode in enumerate(("off", "thin", "full", "thin"))
    ]
    # The second thin run reuses the first one's profile.
    assert built == ["off", "thin", "full"]
    hashes = [p.sha256 for p in profiles if isinstance(p, bench.PgoProfile)]
    assert len(hashes) == 4 and len(set(hashes)) == 3 and hashes[1] == hashes[3]


def test_reports_mark_programs_trained_on_their_measured_input(
    tmp_path: Path,
) -> None:
    ll = tmp_path / "a.ll"
    ll.write_text("define void @f() {\n  ret void\n}\n")
    bench.pgo_annotate_ir(ll, "function control flow change detected (hash mismatch)\n")
    profiles = {
        "a": bench.PgoProfile(tmp_path / "a.profdata", "aa", "same"),
        "b": bench.PgoProfile(tmp_path / "b.profdata", "bb", "small"),
    }
    record = bench.pgo_json("train", profiles, {"a": [ll], "b": "clang failed"})
    assert record["programs"]["a"]["train_equals_measure"]
    assert record["programs"]["a"]["hash_mismatches"] == 1
    assert not record["programs"]["b"]["train_equals_measure"]
    notes = bench.pgo_notes(record)
    assert any("measured input" in line and line.endswith(": a") for line in notes)
    assert any("hash mismatches" in line and "a (1)" in line for line in notes)
    assert bench.pgo_notes(None) == []
    # Saved results keep the record, and the page shows it.
    saved = tmp_path / "run.json"
    result = bench.Result("a", "llc", counters={"Ir": 1.0})
    saved.write_text(
        json.dumps(
            {
                "configs": [{"label": "llc", "kind": "llc", "root": "."}],
                "results": [bench.asdict(result)],
                "pgo": record,
            }
        )
    )
    loaded = bench.load_saved_results([saved])
    assert loaded.pgo is not None and set(loaded.pgo["programs"]) == {"a", "b"}
    page = tmp_path / "report.html"
    bench.write_html_report(
        page, loaded.results, loaded.configs, ("Ir",), set(), pgo=loaded.pgo
    )
    text = page.read_text(encoding="utf-8")
    assert "PGO (train)" in text and "measured input" in text


def test_external_programs_take_lto_and_profiles(
    tmp_path: Path, monkeypatch: pytest.MonkeyPatch
) -> None:
    """External workloads of one executable share its IR; --lto and a
    profile route them through the whole-program IR, the plain per-unit
    entries stay for neither."""
    build = tmp_path / "build"
    units = (bench.Unit(tmp_path / "a.c"), bench.Unit(tmp_path / "b.c"))
    workloads = [
        bench.Benchmark(f"s/w{i}", build, multi_units=units, external_build=build)
        for i in range(3)
    ]
    calls: list[tuple[str, str, object]] = []

    def plain(_build: Path, _march: str, benchmark: object) -> list[Path]:
        assert isinstance(benchmark, bench.Benchmark)
        calls.append(("plain", benchmark.name, None))
        return [tmp_path / "plain.ll"]

    def variant(
        benchmark: object, _build: Path, _march: str, lto: str, profile: object
    ) -> list[Path]:
        assert isinstance(benchmark, bench.Benchmark)
        calls.append((lto, benchmark.name, profile))
        return [tmp_path / f"{lto}.ll"]

    monkeypatch.setattr(bench, "external_program_ir", plain)
    monkeypatch.setattr(bench, "external_variant_ir", variant)
    plain_ir = bench.prepare_external_ir(workloads, tmp_path, "", 1)
    assert [c[0] for c in calls] == ["plain"]
    assert set(map(str, plain_ir.values())) == {str([tmp_path / "plain.ll"])}
    calls.clear()
    bench.prepare_external_ir(workloads, tmp_path, "", 1, lto="thin")
    assert [c[0] for c in calls] == ["thin"]
    calls.clear()
    shared = _profile(tmp_path / "p.profdata", "aa")
    own = _profile(tmp_path / "q.profdata", "bb")
    profiles = {"s/w0": shared, "s/w1": shared, "s/w2": own}
    bench.prepare_external_ir(workloads, tmp_path, "", 1, "off", profiles)
    assert sorted((c[0], c[2] is own) for c in calls) == [
        ("off", False),
        ("off", True),
    ]


def test_external_ir_base_follows_the_sources(
    tmp_path: Path, monkeypatch: pytest.MonkeyPatch
) -> None:
    source = tmp_path / "a.c"
    source.write_text("int main(void) { return 0; }\n", encoding="utf-8")
    benchmark = bench.Benchmark(
        "s/w", tmp_path, multi_units=(bench.Unit(source),), external_build=tmp_path
    )

    def scan(units: tuple[object, ...], _march: str) -> list[object]:
        return [bench.file_hash(source) for _unit in units]

    monkeypatch.setattr(bench, "external_source_key", scan)
    bench._external_ir_base.cache_clear()
    first = bench.external_ir_base(benchmark, "x86-64-v3")
    assert first["build"] == str(tmp_path)
    assert bench.external_ir_base(benchmark, "x86-64-v3") == first
    assert bench.external_ir_base(benchmark, "znver4") != first
    # A run scans the sources once; the next run sees the change.
    source.write_text("int main(void) { return 1; }\n", encoding="utf-8")
    assert bench.external_ir_base(benchmark, "x86-64-v3") == first
    bench._external_ir_base.cache_clear()
    assert bench.external_ir_base(benchmark, "x86-64-v3") != first
    bench._external_ir_base.cache_clear()


def test_the_shared_plain_training_build_is_pgo_trains(
    tmp_path: Path, monkeypatch: pytest.MonkeyPatch
) -> None:
    """`_pgo_instrumented()` builds without LTO exactly as `_pgo_train()`,
    which keeps its own copy for the keys of the test suite's profiles."""
    units = tuple(bench.Unit(tmp_path / f"{name}.c", ("-DX",)) for name in "ab")
    benchmark = bench.Benchmark(
        "MultiSource/X/p", tmp_path, multi_units=units, libraries=("-lz",)
    )
    commands: list[list[str]] = []
    monkeypatch.setattr(bench, "run", _lto_tools(commands, ""))

    def stop(*_args: object, **_options: object) -> str:
        raise RuntimeError("built")

    monkeypatch.setattr(bench, "execute", stop)
    monkeypatch.setattr(bench.shutil, "which", lambda _tool: "/bin/setarch")
    work = tmp_path / "work"
    with pytest.raises(RuntimeError, match="built"):
        bench._pgo_train(benchmark, benchmark, None, work, "x86-64-v3", tmp_path / "p")
    trained = list(commands)
    commands.clear()
    exe = bench._pgo_instrumented(benchmark, "off", "x86-64-v3", work)
    assert exe == work / "instrumented"
    assert commands == trained and len(trained) == 3
