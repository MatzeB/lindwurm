#!/usr/bin/env python3
"""Compare assembly pipelines on Linux. See doc/pass_costs.md for accounting."""

import argparse
import collections
import json
import os
from pathlib import Path
import re
import statistics
import subprocess
import time

ROOT = Path(__file__).resolve().parents[1]
LLC = ["-O2", "-relocation-model=static"]
RUST = ["--relocation-model=static"]
MODES = ("llc", "rust", "llc-timed", "rust-timed", "llc-unchecked")
DAG = "Instruction Selection and Scheduling"
PASSES = "Pass execution timing report"
SELECTION = "X86 DAG->DAG Instruction Selection"
FRAME = "x86.frame.x86_layout_frame"


def mapping():
    groups = {}
    for line in (ROOT / "doc/pass_costs.md").read_text().splitlines():
        if line.startswith("| ") and not line.startswith("| Group "):
            group, *cells = (c.strip() for c in line[1:-1].split("|"))
            groups[group] = [re.findall(r"`([^`]+)`", c) for c in cells]
    for side in range(2):
        names = [name for cells in groups.values() for name in cells[side]]
        assert len(names) == len(set(names))
    return groups


def count_mir(cmd, llvm):
    count = 0
    body = False
    with subprocess.Popen(cmd, stdout=subprocess.PIPE) as proc:
        for line in proc.stdout:
            if line.startswith(b"body:" if llvm else b"func @"):
                body = True
            elif line.startswith(b"..." if llvm else b"}"):
                body = False
            elif body and line.startswith(b"    ") and not line.startswith(
                (b"     ", b"    liveins:", b"    successors:", b"    ;", b"    }")
            ):
                count += 1
        if proc.wait() or not count:
            raise RuntimeError(cmd)
    return count


def prepare(args, inputs):
    pipeline = subprocess.check_output(
        [args.llvm / "llc", *LLC, "-debug-pass=Structure", inputs[0], "-o", os.devnull],
        stderr=subprocess.STDOUT,
    ).decode()
    (args.out / "pipeline.txt").write_text(pipeline)
    names = {s.strip() for s in pipeline.splitlines() if s and
             not s.startswith("Pass Arguments:") and not s.endswith("Pass Manager")}
    missing = names - {p for cells in mapping().values() for p in cells[0]}
    if missing:
        raise ValueError(f"Unmapped LLVM passes {missing}")
    with (args.out / "inputs.tsv").open("w") as table:
        print("input\tfunctions\tIR\tllc MIR\tLindwurm MIR", file=table)
        for src in inputs:
            info = subprocess.check_output(
                [args.llvm / "opt", "-passes=print<func-properties>", "-disable-output", src],
                stderr=subprocess.STDOUT,
            )
            sizes = list(map(int, re.findall(rb"TotalInstructionCount: (\d+)", info)))
            left = count_mir([args.llvm / "llc", *LLC, "-stop-after=finalize-isel",
                              src, "-o", "-"], True)
            right = count_mir([args.cg, *RUST, "--stop-after=x86_select_instructions",
                               src], False)
            print(src.stem, len(sizes), sum(sizes), left, right, sep="\t",
                  file=table, flush=True)


def measure(args, src, mode, prefix):
    env = os.environ.copy()
    if mode.startswith("llc"):
        cmd = [args.llvm / "llc", *LLC, "-filetype=asm"]
        if mode == "llc-timed":
            cmd.append("-time-passes")
        if mode == "llc-unchecked":
            cmd.append("-disable-verify")
    else:
        cmd = [args.cg, *RUST, "--asm=full"]
        if mode == "rust-timed":
            env["LLPARSE_TIMING"] = "1"
    counters = prefix.with_suffix(".perf")
    with prefix.with_suffix(".log").open("wb") as log:
        subprocess.run([args.perf, "stat", "--no-big-num", "-e", "cycles:u,instructions:u",
                        "-o", counters, *cmd, src, "-o", os.devnull],
                       check=True, env=env, stderr=log)
    data = counters.read_text()

    def get(label):
        return float(re.search(r"^\s*([\d.]+)\s+" + label, data, re.M)[1])

    return dict(wall=get("seconds time elapsed") * 1000, user=get("seconds user") * 1000,
                cycles=get("cycles:u"), instructions=get("instructions:u"))


def run(args, inputs):
    os.sched_setaffinity(0, {args.cpu})
    topology = Path(f"/sys/devices/system/cpu/cpu{args.cpu}/topology/thread_siblings_list")
    print("CPU", args.cpu, "siblings", topology.read_text().strip(), flush=True)
    counts = (args.out / "inputs.tsv").read_text().splitlines()[1:]
    if [p.stem for p in inputs] != [line.split("\t")[0] for line in counts]:
        raise ValueError("Prepare the same input set before measuring")
    start = time.monotonic()
    with (args.out / "runs.jsonl").open("x") as runs:
        for src in inputs:
            for r in range(-args.warmups, args.rounds):
                for mode in MODES[r % len(MODES):] + MODES[:r % len(MODES)]:
                    prefix = args.out / f"{src.stem}-{r}-{mode}"
                    values = measure(args, src, mode, prefix)
                    if r >= 0:
                        print(json.dumps([src.stem, r, mode, values]), file=runs, flush=True)
                print(src.stem, r, round(time.monotonic() - start, 2), flush=True)


def llvm_times(text):
    # LLVM's last time column is wall time. The optional CPU columns vary.
    timers = collections.Counter()
    for title, body in re.findall(r"^===-+===\n +(.+?)\n===-+===\n(.*?)(?=^===|\Z)",
                                  text, re.M | re.S):
        title = title.strip()
        if title not in (PASSES, "LLVM IR Parsing", DAG, "Register Allocation"):
            raise ValueError(f"Unaccounted timer group {title}")
        for line in body.splitlines():
            match = re.search(r"(\d+\.\d+)\s+\( *[\d.]+%\)  ([^%]+)$", line)
            if not match:
                if "%)" in line:
                    raise ValueError(line)
                continue
            name = re.sub(r" #\d+$", "", match[2].strip())
            if name != "Total":
                timers[title, name] += float(match[1]) * 1000
    if not timers[PASSES, SELECTION]:
        raise ValueError("No LLVM instruction selection timer")
    return timers


def split(text, side, groups):
    detail = collections.Counter()
    if side == 0:
        timers = llvm_times(text)
        detail[f"Nested {DAG} / balance"] = timers[PASSES, SELECTION] - sum(
            ms for (title, _), ms in timers.items() if title == DAG
        )
        for (title, name), ms in timers.items():
            if title in (PASSES, "LLVM IR Parsing"):
                detail[name] += ms
            elif title == DAG and name in groups["DAG scheduling"][0]:
                detail[name] += ms
                detail[SELECTION] -= ms
            else:
                detail[f"Nested {title} / {name}"] += ms
    else:
        for ms, name in re.findall(r"^\s*([\d.]+) ms\s+\d+x  (.+)$", text, re.M):
            detail[name] += float(ms)
        if not detail["x86.emit.x86_emit_function"] or "(verify)" not in detail:
            raise ValueError("Expected actual emission and post-allocation verification")
        detail[FRAME] -= detail["(stack coloring)"]
    rows = {}
    remaining = {name for name in detail if not name.startswith("Nested ")}
    for group, cells in groups.items():
        rows[group] = sum(detail[name] for name in cells[side])
        remaining.difference_update(cells[side])
    if remaining:
        raise ValueError(f"Unmapped timers {remaining}")
    return rows, detail


def medians(samples):
    return {key: statistics.median(s.get(key, 0) for s in samples)
            for key in sorted(set().union(*samples))}


def summarize(out, name, runs, groups, details):
    totals = {mode: medians([r[mode] for r in runs]) for mode in MODES}
    verification = statistics.median(r["llc"]["wall"] - r["llc-unchecked"]["wall"]
                                     for r in runs)
    results = []
    for side, tool in enumerate(("llc", "rust")):
        mode = tool + "-timed"
        samples = [split((out / f"{name}-{r}-{mode}.log").read_text(), side, groups)
                   for r in range(len(runs))]
        rows = medians([s[0] for s in samples])
        for timer, ms in medians([s[1] for s in samples]).items():
            print(name, tool, timer, f"{ms:.4f}", sep="\t", file=details)
        if side == 0:
            rows["Direct module verification"] = verification - rows["Pipeline IR verification"]
        wall = totals[mode]["wall"]
        rows["Residual"] = wall - sum(rows.values())
        rows["Timed total"] = wall
        rows["Scheduling total"] = (rows["DAG scheduling"] + rows["Machine scheduling"]
                                    + rows["Post-RA scheduler"])
        rows["Allocation total"] = (rows["Register allocation"] + rows["Stack SSA and edge moves"]
                                    + rows["Stack coloring"])
        rows["Timed less checks"] = wall - (verification if side == 0 else rows["Full MIR verification"])
        for suffix, source in (("off", tool), ("on", mode)):
            for metric in ("wall", "user", "cycles", "instructions"):
                rows[f"{metric} {suffix}"] = totals[source][metric]
        results.append(rows)
    return results


def table(report, title, pair, groups):
    print(f"\n## {title}\n", file=report)
    print("| Group | llc ms | Lindwurm ms | Lindwurm / llc |\n|---|---:|---:|---:|", file=report)
    for label in [*groups, "Residual", "Timed total", "Scheduling total", "Allocation total",
                  "Timed less checks"]:
        a, b = (row[label] for row in pair)
        ratio = f"{b/a:.2f}" if a > 0 and b > 0 else "—"
        print(f"| {label} | {a:.3f} | {b:.3f} | {ratio} |", file=report)
    print("\n| Tool | Metric | Timers off | Timers on | Change |\n|---|---|---:|---:|---:|",
          file=report)
    for tool, row in zip(("llc", "Lindwurm"), pair):
        for metric in ("wall", "user", "cycles", "instructions"):
            a, b = row[metric + " off"], row[metric + " on"]
            unit = " ms" if metric in ("wall", "user") else ""
            change = f"{b/a-1:+.2%}" if a else "—"
            print(f"| {tool} | {metric}{unit} | {a:.3f} | {b:.3f} | {change} |", file=report)


def report(args):
    data = collections.defaultdict(lambda: collections.defaultdict(dict))
    for name, r, mode, metrics in map(json.loads, (args.out / "runs.jsonl").read_text().splitlines()):
        data[name][r][mode] = metrics
    groups = mapping()
    with (args.out / "details.tsv").open("w") as details:
        print("input\ttool\ttimer\tmedian_ms", file=details)
        results = {name: summarize(args.out, name, list(runs.values()), groups, details)
                   for name, runs in data.items()}
    total = [{key: sum(pair[side][key] for pair in results.values()) for key in rows}
             for side, rows in enumerate(next(iter(results.values())))]
    with (args.out / "report.md").open("w") as md:
        print("# Assembly generation\n", file=md)
        print(f"Measured rounds per input: {len(next(iter(data.values())))}. "
              "The ratio is Lindwurm divided by llc.\n", file=md)
        print("Groups through Residual sum to Timed total. Subsequent lines are subtotals "
              "or independent measurements. Direct verification is a signed estimate. "
              "See doc/pass_costs.md for attribution and details.tsv for individual timers.", file=md)
        print("\n```\n" + (args.out / "inputs.tsv").read_text() + "```", file=md)
        table(md, "Sum of input medians", total, groups)
        for name, pair in results.items():
            table(md, name, pair, groups)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("action", choices=("prepare", "run", "report"))
    parser.add_argument("out", type=Path)
    parser.add_argument("inputs", type=Path, nargs="*")
    parser.add_argument("--llvm", type=Path, help="LLVM bin directory")
    parser.add_argument("--cg", type=Path, default=ROOT / "target/dist/cg_test")
    parser.add_argument("--perf", default="perf")
    parser.add_argument("--cpu", type=int)
    parser.add_argument("--rounds", type=int, default=5)
    parser.add_argument("--warmups", type=int, default=1)
    args = parser.parse_args()
    args.out.mkdir(parents=True, exist_ok=True)
    for key in list(os.environ):
        if key.startswith("LLPARSE_"):
            del os.environ[key]
    os.environ["LC_ALL"] = "C"
    if args.action != "report":
        if not args.llvm or not args.inputs:
            parser.error("provide --llvm and input files")
        inputs = sorted(args.inputs, key=lambda p: p.stat().st_size)
        if len(set(src.stem for src in inputs)) != len(inputs):
            parser.error("input stems must be unique")
        if args.action == "prepare":
            prepare(args, inputs)
            return
        if args.cpu is None or args.rounds < 1 or args.warmups < 0:
            parser.error("provide --cpu, positive rounds and nonnegative warmups")
        run(args, inputs)
    report(args)


if __name__ == "__main__":
    main()
