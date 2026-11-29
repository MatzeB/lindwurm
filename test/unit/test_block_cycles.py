"""Timed branch stack pairing, PIE relocation and conservative alignment."""

from __future__ import annotations

from pathlib import Path

from scripts.asm_summary import Instruction
from scripts.block_cycles import BlockCost, Segment, alignment, read_capture, summarize

PERF_SCRIPT = (
    "410/410 PERF_RECORD_MMAP2 410/410: "
    "[0x55550000(0x1000) @ 0x1000 <abc>]: r-xp /fixture/test app\n"
    "410/410 100 55550002 "
    "0x55550006/0x55550000/P/-/-/17/COND/- 0x55550006/0x55550000/P/-/-/42/COND/-\n"
    "410/410 100 55550004 "
    "0x55550006/0x55550004/P/-/-/5/COND/- 0x55550002/0x55550004/P/-/-/99/COND/-\n"
    "410/410 100 55550000 "
    "0x55550002/0x55550000/P/-/-/7/COND/- 0x55550006/0x55550004/P/-/-/2/COND/-\n"
    "410/410 PERF_RECORD_COMM exec: replaced:410/410\n"
    "410/410 100 55550000 -\n"
)


def test_timed_pie_profile_keeps_fallthrough_runs() -> None:
    rows = [
        Instruction("hot", 0x2000, 1, "", "add", "%ecx,%eax", size=2),
        Instruction("hot", 0x2002, 1, "", "je", "2008 <hot+0x8>", size=2),
        Instruction("hot", 0x2004, 1, "", "add", "%esi,%edx", size=2),
        Instruction("hot", 0x2006, 1, "", "jne", "2000 <hot>", size=2),
        Instruction("hot", 0x2008, 1, "", "ret", "", size=1),
    ]
    binary = Path("/fixture/test app")
    profile = read_capture(
        PERF_SCRIPT.splitlines(),
        binary,
        [Segment(0x1000, 0x2000, 0x1000)],
        {row.address for row in rows},
    )
    report = summarize(binary, "hot", rows, profile, {0x2004: "body"}, {})
    assert report.total_period == 400 and report.mapped_samples == 3
    assert report.timed_pairs == 3 and report.rejected_pairs == 1
    assert report.blocks[0x2000].ip_cycles == 200
    assert report.blocks[0x2000].lbr_cycles == 0
    body = report.blocks[0x2004]
    assert (body.label, body.ip_cycles, body.lbr_cycles, body.intervals) == (
        "body",
        100,
        5,
        1,
    )
    assert [(r.first, r.last, r.cycles, r.intervals) for r in report.runs] == [
        (0x2000, 0x2004, 17, 1),
    ]
    assert report.blocks[0x2004].taken == 4
    outer, *_ = report.loops
    assert (outer.header, outer.blocks, outer.ip_cycles, outer.lbr_cycles) == (
        0x2000,
        2,
        300,
        22,
    )


def test_alignment_ignores_duplicate_keys_and_labels_by_default() -> None:
    old = {
        1: BlockCost(1, 2, "loc1", "add", None),
        2: BlockCost(2, 3, "", "add", "program.c:42"),
        3: BlockCost(3, 4, "", "ret", None),
    }
    new = {
        4: BlockCost(4, 5, "loc1", "add", None),
        5: BlockCost(5, 6, "", "sub", "program.c:42"),
        6: BlockCost(6, 7, "", "ret", None),
    }
    assert alignment(old, new, False) == {2: (5, "source"), 3: (6, "signature")}
    assert alignment(old, new, True) == {
        1: (4, "label"),
        2: (5, "source"),
        3: (6, "signature"),
    }
    assert alignment(old, new, True, [(1, 5)]) == {
        1: (5, "manual"),
        3: (6, "signature"),
    }
