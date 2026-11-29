#!/usr/bin/env python3
"""Attribute Linux/x86 cycle samples and timed LBR intervals within one ELF symbol.

Record with perf on an Intel P-core, analyze a perf.data file (or the
documented perf script text), then compare the JSON reports. Sampled IP
cycles, timed branch intervals and sampled taken branches are separate
measurements. A timed interval spanning several blocks stays intact.
"""

from __future__ import annotations

import argparse
import itertools
import json
import os
import re
import subprocess
import sys
from collections import Counter, defaultdict
from collections.abc import Iterable, Sequence
from dataclasses import asdict, dataclass, field
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent.parent))
from graph.loops import Loop, compute_loopinfo
from scripts import asm_summary
from scripts.asm_summary import Instruction

SCRIPT_FIELDS = "pid,tid,period,ip,brstack"
SAMPLE = re.compile(r"^\s*(\d+)/\d+\s+(\d+)\s+([0-9a-fA-F]+)(?:\s+(.*))?$")
MMAP = re.compile(
    r"PERF_RECORD_MMAP2? (\d+)/\d+: \[(0x[0-9a-f]+)\((0x[0-9a-f]+)\)"
    r" @ ((?:0x)?[0-9a-f]+).*?\]: (?:[rwxps-]{4} )?(.+)$"
)
EXEC = re.compile(r"PERF_RECORD_COMM exec: .*:(\d+)/\d+$")
FORK = re.compile(r"PERF_RECORD_FORK\((\d+):\d+\):\((\d+):\d+\)")
DIRECT_TARGET = re.compile(r"^(?:0x)?([0-9a-f]+)\s+<")
COMMENT = re.compile(r"\s*#.*")
THROTTLED = re.compile(r"^\s*THROTTLE events:\s+(\d+)", re.MULTILINE)


@dataclass(frozen=True, slots=True)
class Segment:
    offset: int
    vaddr: int
    size: int


@dataclass(frozen=True, slots=True)
class Mapping:
    start: int
    end: int
    offset: int


@dataclass(frozen=True, slots=True)
class Branch:
    source: int
    target: int
    cycles: int


@dataclass(slots=True)
class Capture:
    samples: int = 0
    total_period: int = 0
    lost_records: int = 0
    timed_pairs: int = 0
    mapped_samples: int = 0
    ip: Counter[int] = field(default_factory=Counter)
    edges: Counter[tuple[int, int | None]] = field(default_factory=Counter)
    destinations: set[int] = field(default_factory=set)
    runs: Counter[tuple[int, int]] = field(default_factory=Counter)
    observations: Counter[tuple[int, int]] = field(default_factory=Counter)


@dataclass(slots=True)
class BlockCost:
    address: int
    end: int
    label: str
    signature: str
    source: str | None
    ip_cycles: int = 0
    lbr_cycles: int = 0
    intervals: int = 0
    taken: int = 0
    transfer: str = ""


@dataclass(slots=True)
class RunCost:
    first: int
    last: int
    cycles: int = 0
    intervals: int = 0


@dataclass(slots=True)
class LoopCost:
    header: int
    depth: int
    blocks: int
    ip_cycles: int
    lbr_cycles: int
    taken: int


@dataclass(slots=True)
class Analysis:
    function: str
    binary: str
    samples: int
    lost_records: int
    throttled: int | None
    total_period: int
    mapped_samples: int
    timed_pairs: int
    rejected_pairs: int
    blocks: dict[int, BlockCost]
    runs: list[RunCost]
    loops: list[LoopCost]
    jumps: list[tuple[int, int, int]]


def parse_branches(text: str) -> list[Branch]:
    """perf prints entries newest first as FROM/TO/FLAGS.../CYCLES/TYPE/SPEC."""
    result = []
    for record in text.split():
        if record == "-":
            continue
        fields = record.split("/")
        try:
            result.append(
                Branch(int(fields[0], 16), int(fields[1], 16), int(fields[5]))
            )
        except (IndexError, ValueError) as exc:
            raise ValueError(f"invalid perf brstack entry {record!r}") from exc
    return result


def elf_address(
    mappings: Sequence[Mapping], segments: Sequence[Segment], address: int
) -> int | None:
    for mapping in reversed(mappings):
        if mapping.start <= address < mapping.end:
            offset = mapping.offset + address - mapping.start
            for segment in segments:
                if segment.offset <= offset < segment.offset + segment.size:
                    return segment.vaddr + offset - segment.offset
    return None


def read_capture(
    lines: Iterable[str],
    binary: Path,
    segments: Sequence[Segment],
    instructions: set[int],
) -> Capture:
    """Use exec and mmap records to resolve PIE addresses in each process."""
    capture = Capture()
    mappings: dict[int, list[Mapping]] = defaultdict(list)
    for line in lines:
        if match := MMAP.search(line):
            owner, addr, length, offset, path = match.groups()
            pid, start, end = int(owner), int(addr, 16), int(addr, 16) + int(length, 16)
            maps = mappings[pid]
            maps[:] = [item for item in maps if item.end <= start or item.start >= end]
            if path == str(binary) or (
                path.startswith("/") and Path(path).resolve() == binary
            ):
                maps.append(Mapping(start, end, int(offset, 16)))
            continue
        if match := EXEC.search(line):
            mappings.pop(int(match[1]), None)
            continue
        if match := FORK.search(line):
            child, parent = map(int, match.groups())
            if child != parent:
                mappings[child] = mappings[parent].copy()
            continue
        if "PERF_RECORD_LOST" in line:
            capture.lost_records += 1
            continue
        match = SAMPLE.match(line)
        if match is None:
            continue
        pid, period, ip = int(match[1]), int(match[2]), int(match[3], 16)
        capture.samples += 1
        capture.total_period += period
        maps = mappings.get(pid)
        if not maps:
            continue
        capture.mapped_samples += 1
        addr = elf_address(maps, segments, ip)
        if addr is not None and addr in instructions:
            capture.ip[addr] += period

        entries = parse_branches(match[4] or "")
        previous: Branch | None = None
        previous_source = None
        for branch in entries:
            source = elf_address(maps, segments, branch.source)
            target = elf_address(maps, segments, branch.target)
            if source is not None and source in instructions:
                capture.edges[source, target] += 1
            if target is not None and target in instructions:
                capture.destinations.add(target)
            # The NEWER entry contains the time since the OLDER entry.
            if previous is not None and previous.cycles:
                capture.timed_pairs += 1
                if (
                    target is not None
                    and target in instructions
                    and previous_source is not None
                    and previous_source in instructions
                ):
                    key = (target, previous_source)
                    capture.runs[key] += previous.cycles
                    capture.observations[key] += 1
            previous, previous_source = branch, source
    return capture


def transfer(row: Instruction) -> str:
    mnemonic = row.mnemonic
    if asm_summary.is_conditional(mnemonic):
        return "conditional"
    if mnemonic.startswith(("jmp", "ljmp")):
        if row.operands.lstrip().startswith("*"):
            return (
                "memory-indirect jump"
                if "(" in row.operands or "%" not in row.operands
                else "register-indirect jump"
            )
        return "direct jump"
    if mnemonic.startswith(("call", "lcall")):
        return "call"
    if mnemonic.startswith(("ret", "lret", "iret")):
        return "return"
    if mnemonic in ("syscall", "sysenter", "int", "int3", "ud2", "hlt"):
        return "stop"
    return ""


def direct_target(row: Instruction) -> int | None:
    match = DIRECT_TARGET.match(row.operands.strip())
    return int(match[1], 16) if match else None


def signature(rows: Sequence[Instruction]) -> str:
    """Ignore linked addresses for direct transfers and RIP-relative symbols."""
    lines = []
    for row in rows:
        if asm_summary.is_padding(row):
            continue
        operands = COMMENT.sub("", row.operands).strip()
        if transfer(row) and direct_target(row) is not None:
            operands = row.operands.split("<", 1)[1].rstrip(">")
            if "+" in operands:
                operands = "<local>"
        operands = re.sub(r"-?(?:0x[0-9a-f]+|\d+)\(%rip\)", "(%rip)", operands)
        lines.append(f"{row.prefixes} {row.mnemonic} {operands}".strip())
    return "\n".join(lines)


def recover_blocks(
    rows: Sequence[Instruction],
    capture: Capture,
    labels: dict[int, str],
    locations: dict[int, str],
) -> tuple[dict[int, BlockCost], dict[int, int]]:
    positions = {row.address for row in rows}
    starts = capture.destinations | labels.keys() | {rows[0].address}
    starts.update(
        target
        for row in rows
        if transfer(row) in ("conditional", "direct jump")
        if (target := direct_target(row)) in positions
    )
    for row, following in itertools.pairwise(rows):
        if transfer(row) or row.address + row.size != following.address:
            starts.add(following.address)

    blocks: dict[int, BlockCost] = {}
    row_block: dict[int, int] = {}
    first = 0
    for stop in range(1, len(rows) + 1):
        if stop != len(rows) and rows[stop].address not in starts:
            continue
        body = rows[first:stop]
        address, last = body[0].address, body[-1]
        blocks[address] = BlockCost(
            address,
            last.address + last.size,
            labels.get(address, ""),
            signature(body),
            next(
                (locations[row.address] for row in body if row.address in locations),
                None,
            ),
            ip_cycles=sum(capture.ip[row.address] for row in body),
            transfer=transfer(last),
        )
        row_block.update((row.address, address) for row in body)
        first = stop
    return blocks, row_block


def valid_interval(rows: Sequence[Instruction], start: int, end: int) -> bool:
    """A consecutive LBR pair follows physical fallthrough between its endpoints."""
    if end < start or not transfer(rows[end]):
        return False
    for index in range(start, end):
        row = rows[index]
        if transfer(row) not in ("", "conditional"):
            return False
        if row.address + row.size != rows[index + 1].address:
            return False
    return True


def loop_costs(
    blocks: dict[int, BlockCost],
    successors: dict[int, set[int]],
    runs: Sequence[RunCost],
) -> list[LoopCost]:
    preds: dict[int, list[int]] = {address: [] for address in (*blocks, -1)}
    for source, targets in successors.items():
        for target in sorted(targets):
            preds[target].append(source)
    successors[-1] = {next(iter(blocks))}
    info = compute_loopinfo(
        -1, preds.__getitem__, lambda node: sorted(successors[node])
    )
    ordered = [member for member in info.root.members if isinstance(member, Loop)]
    contents: dict[Loop[int], set[int]] = {}
    index = 0
    while index < len(ordered):
        loop = ordered[index]
        ordered.extend(member for member in loop.members if isinstance(member, Loop))
        index += 1
    costs = []
    addresses = list(blocks)
    ranks = {address: rank for rank, address in enumerate(addresses)}
    for loop in reversed(ordered):
        header = loop.members[0]
        assert isinstance(header, int)
        body: set[int] = set()
        for member in loop.members:
            if isinstance(member, Loop):
                body.update(contents.pop(member))
            else:
                body.add(member)
        contents[loop] = body
        costs.append(
            LoopCost(
                header,
                loop.depth,
                len(body),
                sum(blocks[address].ip_cycles for address in body),
                sum(blocks[address].lbr_cycles for address in body)
                + sum(
                    run.cycles
                    for run in runs
                    if all(
                        address in body
                        for address in addresses[ranks[run.first] : ranks[run.last] + 1]
                    )
                ),
                sum(blocks[address].taken for address in body),
            )
        )
    return sorted(costs, key=lambda cost: (-cost.ip_cycles, cost.header))


def summarize(
    binary: Path,
    function: str,
    rows: Sequence[Instruction],
    capture: Capture,
    labels: dict[int, str],
    locations: dict[int, str],
    throttled: int | None = None,
) -> Analysis:
    blocks, row_block = recover_blocks(rows, capture, labels, locations)
    successors: dict[int, set[int]] = {address: set() for address in blocks}
    for row in rows:
        source = row_block[row.address]
        if (target := direct_target(row)) in blocks and transfer(row) in (
            "conditional",
            "direct jump",
        ):
            successors[source].add(target)
    for block, following in zip(
        blocks.values(), list(blocks.values())[1:], strict=False
    ):
        if (
            block.transfer in ("", "conditional", "call")
            and block.end == following.address
        ):
            successors[block.address].add(following.address)

    jumps = Counter[tuple[int, int]]()
    by_address = {row.address: row for row in rows}
    for (source, target), count in capture.edges.items():
        kind = transfer(by_address[source])
        if not kind:
            continue
        start = row_block[source]
        blocks[start].taken += count
        if target in blocks and kind.endswith("jump"):
            successors[start].add(target)
            jumps[start, target] += count
        elif target in blocks and kind == "conditional":
            successors[start].add(target)

    runs: dict[tuple[int, int], RunCost] = {}
    rejected = 0
    positions = {row.address: index for index, row in enumerate(rows)}
    for (start, end), cycles in capture.runs.items():
        count = capture.observations[start, end]
        if not valid_interval(rows, positions[start], positions[end]):
            rejected += count
            continue
        first, last = row_block[start], row_block[end]
        if first == last:
            blocks[first].lbr_cycles += cycles
            blocks[first].intervals += count
        else:
            run = runs.setdefault((first, last), RunCost(first, last))
            run.cycles += cycles
            run.intervals += count
    return Analysis(
        function,
        str(binary),
        capture.samples,
        capture.lost_records,
        throttled,
        capture.total_period,
        capture.mapped_samples,
        capture.timed_pairs,
        rejected,
        blocks,
        sorted(runs.values(), key=lambda run: (-run.cycles, run.first, run.last)),
        loop_costs(blocks, successors, list(runs.values())),
        [(start, end, count) for (start, end), count in jumps.most_common()],
    )


def tool_output(command: Sequence[str]) -> str:
    return subprocess.run(command, check=True, stdout=subprocess.PIPE, text=True).stdout


def disassemble(binary: Path, function: str, objdump: str) -> list[Instruction]:
    text = tool_output(
        [objdump, "-d", "--insn-width=15", f"--disassemble={function}", str(binary)]
    )
    rows = asm_summary.objdump_rows(text)
    if not rows or rows[0].function != function or any(row.size == 0 for row in rows):
        raise ValueError(
            f"cannot disassemble {function!r} with instruction sizes in {binary}"
        )
    return rows


def executable_segments(binary: Path, readelf: str) -> list[Segment]:
    segments = []
    for line in tool_output([readelf, "-lW", str(binary)]).splitlines():
        fields = line.split()
        if fields and fields[0] == "LOAD" and "E" in fields[6:-1]:
            segments.append(
                Segment(int(fields[1], 16), int(fields[2], 16), int(fields[4], 16))
            )
    if not segments:
        raise ValueError(f"no executable ELF load segment in {binary}")
    return segments


def source_locations(
    binary: Path, rows: Sequence[Instruction], addr2line: str
) -> dict[int, str]:
    # Feed addresses on stdin so one function cannot exhaust argv space.
    process = subprocess.run(
        [addr2line, "-e", str(binary)],
        input="".join(f"{row.address:#x}\n" for row in rows),
        stdout=subprocess.PIPE,
        text=True,
        check=True,
    )
    return {
        row.address: location
        for row, location in zip(rows, process.stdout.splitlines(), strict=True)
        if not location.startswith("??:")
    }


def read_labels(path: Path, instructions: set[int]) -> dict[int, str]:
    labels = {}
    for line in path.read_text(encoding="utf-8").splitlines():
        if not line.strip() or line.lstrip().startswith("#"):
            continue
        address, label = line.split(maxsplit=1)
        numeric = int(address, 16)
        if numeric in instructions:
            labels[numeric] = label
    return labels


def block_name(block: BlockCost) -> str:
    return f"{block.label}@{block.address:#x}" if block.label else f"{block.address:#x}"


def print_block(block: BlockCost) -> None:
    suffix = f" {block.source}" if block.source else ""
    print(
        f"{block_name(block):>24} {block.ip_cycles:>13,} {block.lbr_cycles:>12,}"
        f" {block.intervals:>9,} {block.taken:>9,}{suffix}"
    )


def show(analysis: Analysis, top: int, layout: bool) -> None:
    blocks = analysis.blocks
    ip_total = sum(block.ip_cycles for block in blocks.values())
    lbr_total = sum(block.lbr_cycles for block in blocks.values()) + sum(
        run.cycles for run in analysis.runs
    )
    print(f"{analysis.function} in {analysis.binary}")
    print(
        f"{analysis.samples:,} samples, {analysis.total_period:,} IP-period cycles"
        " overall,"
        f" {analysis.lost_records:,} lost-event records"
    )
    if analysis.throttled is not None:
        print(f"{analysis.throttled:,} throttling events")
    print(
        f"{ip_total:,} IP-period cycles in function, {lbr_total:,} observed LBR cycles,"
        f" {analysis.rejected_pairs:,} discontinuous in-function intervals discarded"
    )
    print("\n                   Block     IP cycles   LBR cycles Intervals     Taken")
    hottest = sorted(
        blocks.values(),
        key=lambda block: (-block.ip_cycles, -block.lbr_cycles, block.address),
    )
    for block in hottest[:top]:
        print_block(block)
    print("\nFallthrough runs (cycles between taken branches)")
    for run in analysis.runs[:top]:
        print(
            f"{block_name(blocks[run.first])} .. {block_name(blocks[run.last])}"
            f"  {run.cycles:>11,} cycles  {run.intervals:>9,} intervals"
            f"  {run.cycles / run.intervals:.1f} cycles per interval"
        )
    print("\nLoops (inclusive)")
    for loop in analysis.loops[:top]:
        print(
            f"{block_name(blocks[loop.header])} depth {loop.depth}"
            f" / {loop.blocks} blocks"
            f"  IP {loop.ip_cycles:,}  LBR {loop.lbr_cycles:,}  taken {loop.taken:,}"
        )
    if layout:
        show_layout(analysis, hottest[:top], top)


def crosses(start: int, end: int, window: int) -> bool:
    return end > start and start // window != (end - 1) // window


def show_layout(analysis: Analysis, hottest: Sequence[BlockCost], top: int) -> None:
    blocks = analysis.blocks
    print("\nLayout of hot blocks")
    addresses = sorted(block.address for block in hottest)
    distances = {last: last - first for first, last in itertools.pairwise(addresses)}
    for block in hottest:
        width = block.end - block.address
        print(
            f"{block_name(block)}  {width} bytes"
            f"  prev-hot distance {distances.get(block.address, '-')} bytes"
            f"  crosses 64B {crosses(block.address, block.end, 64)}"
            f"  crosses 32B {crosses(block.address, block.end, 32)}"
            f"  sampled taken/byte {block.taken / width:.1f}  {block.transfer}"
        )
    print("\nSampled in-function jumps (dispatch fanout is a lower bound)")
    fanout = Counter(source for source, _, _ in analysis.jumps)
    for source, target, count in analysis.jumps[:top]:
        print(
            f"{block_name(blocks[source])} -> {block_name(blocks[target])}"
            f"  {target - source:+,} bytes from source block  {count:,} entries"
            f"  {blocks[source].transfer}, {fanout[source]} observed targets"
        )


def alignment(
    old: dict[int, BlockCost],
    new: dict[int, BlockCost],
    use_labels: bool,
    pairs: Sequence[tuple[int, int]] = (),
) -> dict[int, tuple[int, str]]:
    """Use supplied anchors, then keys occurring once on both sides."""
    matched: dict[int, tuple[int, str]] = {}
    claimed: set[int] = set()
    for a, b in pairs:
        if a not in old or b not in new:
            raise ValueError(f"pair {a:#x} {b:#x} must name two block starts")
        if a in matched or b in claimed:
            raise ValueError(f"pair {a:#x} {b:#x} reuses a block")
        matched[a] = b, "manual"
        claimed.add(b)
    methods = (
        ("label", "signature", "source") if use_labels else ("signature", "source")
    )
    for method in methods:
        old_keys: dict[str, list[int]] = defaultdict(list)
        new_keys: dict[str, list[int]] = defaultdict(list)
        for address, block in old.items():
            value = getattr(block, method)
            if value:
                old_keys[value].append(address)
        for address, block in new.items():
            value = getattr(block, method)
            if value:
                new_keys[value].append(address)
        for value, old_addresses in old_keys.items():
            new_addresses = new_keys.get(value, [])
            if len(old_addresses) != 1 or len(new_addresses) != 1:
                continue
            a, b = old_addresses[0], new_addresses[0]
            if a not in matched and b not in claimed:
                matched[a] = b, method
                claimed.add(b)
    return matched


def load_analysis(path: Path) -> Analysis:
    data = json.loads(path.read_text(encoding="utf-8"))
    data["blocks"] = {
        int(address): BlockCost(**block) for address, block in data["blocks"].items()
    }
    data["runs"] = [RunCost(**run) for run in data["runs"]]
    data["loops"] = [LoopCost(**loop) for loop in data["loops"]]
    return Analysis(**data)


def diff(args: argparse.Namespace) -> None:
    old_report, new_report = load_analysis(args.old), load_analysis(args.new)
    if old_report.function != new_report.function:
        raise ValueError("diff expects the same function in both reports")
    old, new = old_report.blocks, new_report.blocks
    pairs = []
    if args.pairs is not None:
        for line in args.pairs.read_text(encoding="utf-8").splitlines():
            text = line.split("#", 1)[0].strip()
            if text:
                a, b = text.split()
                pairs.append((int(a, 16), int(b, 16)))
    matched = alignment(old, new, args.match_labels, pairs)
    old_total, new_total = (
        sum(block.ip_cycles for block in old.values()),
        sum(block.ip_cycles for block in new.values()),
    )
    new_matched = {b for b, _ in matched.values()}
    print(
        f"{old_report.function} IP-period cycles {old_total:,} -> {new_total:,}"
        f" ({new_total - old_total:+,})"
    )
    print(
        f"Matched {len(matched):,}/{len(old):,} old blocks"
        f" and {len(matched):,}/{len(new):,} new blocks"
    )
    rows = [
        (new[b].ip_cycles - old[a].ip_cycles, a, b, method)
        for a, (b, method) in matched.items()
    ]
    print("\nLargest matched IP-cycle changes")
    for delta, a, b, method in sorted(rows, key=lambda row: (-abs(row[0]), row[1]))[
        : args.top
    ]:
        a_cost, b_cost = old[a], new[b]
        print(
            f"{delta:+,}  {block_name(a_cost)} -> {block_name(b_cost)} [{method}]"
            f"  IP {a_cost.ip_cycles:,} -> {b_cost.ip_cycles:,}"
            f"  LBR {a_cost.lbr_cycles:,}/{a_cost.intervals:,}"
            f" -> {b_cost.lbr_cycles:,}/{b_cost.intervals:,}"
            f"  taken {a_cost.taken:,} -> {b_cost.taken:,}"
        )
    for heading, blocks, present in (("Old", old, matched), ("New", new, new_matched)):
        unmatched = [
            block for address, block in blocks.items() if address not in present
        ]
        print(
            f"\n{heading} unmatched blocks,"
            f" {sum(block.ip_cycles for block in unmatched):,} IP cycles"
        )
        for block in sorted(
            unmatched, key=lambda block: (-block.ip_cycles, block.address)
        )[: args.top]:
            print_block(block)
    show_run_diff(old_report, new_report, matched, args.top)


def show_run_diff(
    old: Analysis, new: Analysis, matched: dict[int, tuple[int, str]], top: int
) -> None:
    new_runs = {(run.first, run.last): run for run in new.runs}
    rows = []
    for run in old.runs:
        path = [addr for addr in old.blocks if run.first <= addr <= run.last]
        if not all(addr in matched for addr in path):
            continue
        aligned = [matched[addr][0] for addr in path]
        other = new_runs.get((aligned[0], aligned[-1]))
        if other is None:
            continue
        target_path = [addr for addr in new.blocks if other.first <= addr <= other.last]
        if target_path == aligned:
            rows.append((run, other))
    if rows:
        print("\nAligned fallthrough runs by observed LBR cycle change")
    for a, b in sorted(rows, key=lambda row: -abs(row[1].cycles - row[0].cycles))[:top]:
        a_path = (
            f"{block_name(old.blocks[a.first])} .. {block_name(old.blocks[a.last])}"
        )
        b_path = (
            f"{block_name(new.blocks[b.first])} .. {block_name(new.blocks[b.last])}"
        )
        print(
            f"{a_path} -> {b_path}"
            f"  LBR {a.cycles:,}/{a.intervals:,} -> {b.cycles:,}/{b.intervals:,}"
            f"  avg {a.cycles / a.intervals:.1f} -> {b.cycles / b.intervals:.1f}"
        )


def analyze(args: argparse.Namespace) -> None:
    binary = args.binary.resolve(strict=True)
    rows = disassemble(binary, args.function, args.objdump)
    instructions = {row.address for row in rows}
    segments = executable_segments(binary, args.readelf)
    labels = read_labels(args.labels, instructions) if args.labels else {}
    locations = (
        source_locations(binary, rows, args.addr2line) if args.source_lines else {}
    )
    throttled = None
    if args.script is not None:
        with args.script.open(encoding="utf-8") as lines:
            capture = read_capture(lines, binary, segments, instructions)
    else:
        stats = tool_output([args.perf, "report", "--stats", "-i", str(args.data)])
        match = THROTTLED.search(stats)
        throttled = int(match[1]) if match is not None else 0
        command = [
            args.perf,
            "script",
            "-i",
            str(args.data),
            "-F",
            SCRIPT_FIELDS,
            "--show-mmap-events",
            "--show-task-events",
            "--show-lost-events",
        ]
        capture = capture_script(command, binary, segments, instructions)
    if not capture.mapped_samples:
        raise ValueError(
            f"no samples with an executable mapping for {binary};"
            " check the recorded path and perf script options"
        )
    if not capture.timed_pairs:
        print(
            "warning: no timed LBR pairs found;"
            " only IP cycles and sampled branch counts are available",
            file=sys.stderr,
        )
    if capture.lost_records:
        print(
            "warning: perf reported data loss; use a lower sample rate",
            file=sys.stderr,
        )
    if throttled:
        print(
            "warning: the kernel throttled sampling; record with a larger --period",
            file=sys.stderr,
        )
    report = summarize(
        binary, args.function, rows, capture, labels, locations, throttled
    )
    if args.json is not None:
        args.json.write_text(
            json.dumps(asdict(report), indent=2) + "\n", encoding="utf-8"
        )
    show(report, args.top, args.layout)


def capture_script(
    command: Sequence[str],
    binary: Path,
    segments: Sequence[Segment],
    instructions: set[int],
) -> Capture:
    with subprocess.Popen(command, stdout=subprocess.PIPE, text=True) as process:
        stream = process.stdout
        assert stream is not None
        # Close on parse failure before Popen waits for a pipe writer.
        with stream:
            capture = read_capture(stream, binary, segments, instructions)
        status = process.wait()
        if status:
            raise subprocess.CalledProcessError(status, command)
    return capture


def cpu_list(text: str) -> set[int]:
    cpus = set()
    for part in text.strip().split(","):
        first, _, last = part.partition("-")
        cpus.update(range(int(first), int(last or first) + 1))
    return cpus


def record(args: argparse.Namespace) -> None:
    command = args.command
    if command and command[0] == "--":
        command = command[1:]
    if not command:
        raise ValueError("record expects an executable after --")
    allowed = os.sched_getaffinity(0)
    p_cores = cpu_list(
        Path("/sys/bus/event_source/devices/cpu_core/cpus").read_text(encoding="utf-8")
    )
    if args.cpu not in allowed & p_cores:
        raise ValueError(f"CPU {args.cpu} is not an allowed cpu_core CPU")
    sys.stdout.flush()
    # pin perf's child before it execs the workload. perf itself stays off
    # both hardware threads of the measured core when other CPUs are allowed.
    siblings = cpu_list(
        Path(
            f"/sys/devices/system/cpu/cpu{args.cpu}/topology/thread_siblings_list"
        ).read_text(encoding="utf-8")
    )
    controller = allowed - siblings
    capture = [
        args.perf,
        "record",
        "-o",
        str(args.output),
        "-e",
        "cpu_core/cycles/u",
        "-c",
        str(args.period),
        "-j",
        "any,u",
        "--",
        "taskset",
        "-c",
        str(args.cpu),
        *command,
    ]
    if controller:
        capture = ["taskset", "-c", ",".join(map(str, sorted(controller))), *capture]
    subprocess.run(capture, check=True)


def positive_int(value: str) -> int:
    number = int(value)
    if number < 1:
        raise argparse.ArgumentTypeError("expected a positive integer")
    return number


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    actions = parser.add_subparsers(dest="action", required=True)
    recording = actions.add_parser("record", help="record user cycles and timed LBRs")
    recording.add_argument("--perf", default="perf")
    recording.add_argument(
        "--cpu", type=int, required=True, help="measurement P-core logical CPU"
    )
    recording.add_argument("--period", type=positive_int, default=2_000_003)
    recording.add_argument("-o", "--output", type=Path, required=True)
    recording.add_argument("command", nargs=argparse.REMAINDER)
    recording.set_defaults(run=record)
    analysis = actions.add_parser("analyze", help="attribute samples to one function")
    source = analysis.add_mutually_exclusive_group(required=True)
    source.add_argument("--data", type=Path, help="perf.data from record")
    source.add_argument(
        "--script",
        type=Path,
        help="saved perf script text including mmap and task events",
    )
    analysis.add_argument("--binary", type=Path, required=True)
    analysis.add_argument("--function", required=True)
    analysis.add_argument(
        "--labels", type=Path, help="text file with ELF address and label on each line"
    )
    analysis.add_argument(
        "--source-lines", action="store_true", help="look up DWARF lines with addr2line"
    )
    analysis.add_argument("--json", type=Path)
    analysis.add_argument("--layout", action="store_true")
    analysis.add_argument("--top", type=positive_int, default=12)
    for tool in ("perf", "objdump", "readelf", "addr2line"):
        analysis.add_argument(f"--{tool}", default=tool)
    analysis.set_defaults(run=analyze)
    comparison = actions.add_parser(
        "diff", help="compare two symbol analysis JSON files"
    )
    comparison.add_argument("old", type=Path)
    comparison.add_argument("new", type=Path)
    comparison.add_argument(
        "--pairs", type=Path, help="verified old and new ELF block starts in hex"
    )
    comparison.add_argument(
        "--match-labels",
        action="store_true",
        help="prefer unique labels known to be stable across both builds",
    )
    comparison.add_argument("--top", type=positive_int, default=12)
    comparison.set_defaults(run=diff)
    args = parser.parse_args()
    try:
        args.run(args)
    except (OSError, ValueError, subprocess.CalledProcessError) as exc:
        print(f"block_cycles: {exc}", file=sys.stderr)
        return 1
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
