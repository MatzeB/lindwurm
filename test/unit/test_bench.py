from __future__ import annotations

import importlib.util
import sys
from pathlib import Path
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


def test_padding_goes_in_front_of_all_code(tmp_path: Path) -> None:
    asm = tmp_path / "x.s"
    asm.write_text("\t.text\n\t.globl\tf\nf:\n\tretq\n")
    assert bench.padded(asm, 0) == asm
    text = bench.padded(asm, 8).read_text()
    assert text.index(".skip\t8, 0xcc") < text.index("f:")


def test_padding_without_a_text_directive(tmp_path: Path) -> None:
    asm = tmp_path / "x.s"
    asm.write_text("f:\n\tretq\n")
    text = bench.padded(asm, 4).read_text()
    assert text.startswith("\t.text\n\t.skip\t4, 0xcc\n")


def test_perf_csv_is_read_by_event() -> None:
    output = (
        "3591234567,,cpu_core/cycles/u,1000,100.00,,\n"
        "<not counted>,,cpu_atom/cycles/u,0,0.00,,\n"
        "7100000,,cpu_core/branch-misses/u,1000,100.00,,\n"
    )
    events = ("cycles", "branch-misses")
    names = ["cpu_core/cycles/u", "cpu_core/branch-misses/u"]
    assert bench.parse_perf(output, events, names) == {
        "cycles": 3591234567.0,
        "branch-misses": 7100000.0,
    }


def test_static_counts(tmp_path: Path) -> None:
    asm = tmp_path / "x.s"
    asm.write_text(
        "f:\n\tmovq\t%rbx, 8(%rsp)\n\tjmp\t.L1\n.L1:\n\t.p2align\t4\n\tretq\n"
    )
    assert bench.static_counts(asm) == {"insts": 3, "jmp": 1, "rsp": 1}


def _suite(tmp_path: Path) -> Path:
    for name in ("Shootout/sieve.c", "BenchmarkGame/nsieve-bits.c", "Shootout/fib2.c"):
        path = tmp_path / "SingleSource" / "Benchmarks" / name
        path.parent.mkdir(parents=True, exist_ok=True)
        path.write_text("int main(void) { return 0; }\n")
    reference = (
        tmp_path / "SingleSource" / "Benchmarks" / "Shootout/fib2.reference_output"
    )
    reference.write_text("0\nexit 0\n")
    return tmp_path


LISTING = """
# comment
[[benchmark]]
path = "Shootout/sieve.c"

[[benchmark]]
path = "BenchmarkGame/nsieve-bits.c"

[[benchmark]]
path = "Shootout/fib2.c"
flags = ["-DX"]

[[benchmark]]
path = "Shootout/fib2.c"
args = ["30"]
timed = false

[[benchmark]]
path = "Shootout/sieve.c"
stdin = { numbers = 3 }
"""


def test_names_select_benchmarks(tmp_path: Path) -> None:
    suite = _suite(tmp_path)
    listing = tmp_path / "benchmarks.toml"
    listing.write_text(LISTING)
    names = [b.name for b in bench.select([], suite, listing)]
    assert names == [
        "Shootout/sieve",
        "BenchmarkGame/nsieve-bits",
        "Shootout/fib2",
        "Shootout/fib2@30",
        "Shootout/sieve@stdin3",
    ]
    # A whole last component wins over part of another name.
    assert [b.name for b in bench.select(["sieve"], suite, listing)] == [
        "Shootout/sieve"
    ]
    (fib2,) = bench.select(["fib2"], suite, listing)
    (fib2_30,) = bench.select(["fib2@30"], suite, listing)
    assert fib2.flags == ("-DX",)
    assert fib2.reference is not None and fib2.stdin is None and fib2.timed
    # Other arguments than the suite's own have no reference output.
    assert fib2_30.args == ("30",) and fib2_30.reference is None
    assert not fib2_30.timed
    with pytest.raises(SystemExit):
        bench.select(["nothing"], suite, listing)


def test_generated_input() -> None:
    assert bench.numbers_text(3) == "-300\n-293\n-286\n"


def test_unknown_keys_are_rejected(tmp_path: Path) -> None:
    suite = _suite(tmp_path)
    listing = tmp_path / "benchmarks.toml"
    listing.write_text('[[benchmark]]\npath = "Shootout/fib2.c"\nargz = ["1"]\n')
    with pytest.raises(SystemExit, match="argz"):
        bench.select([], suite, listing)


def test_local_ll_takes_arguments(tmp_path: Path) -> None:
    ll = tmp_path / "q.ll"
    ll.write_text("")
    (benchmark,) = bench.select([f"{ll}:13 x"], tmp_path)
    assert benchmark.is_ll and benchmark.args == ("13", "x")


def test_configurations() -> None:
    assert bench.parse_config("llc").label == "llc"
    config = bench.parse_config(f"mine=llpc:{ROOT}")
    assert (config.label, config.kind, config.root) == ("mine", "llpc", ROOT)
    with pytest.raises(SystemExit):
        bench.parse_config("gcc")
    with pytest.raises(SystemExit):
        bench.parse_config("llc:/tmp")
