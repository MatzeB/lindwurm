#!/usr/bin/env python3
"""Collect archived llpc/llc instruction and cycle ratios; write a pivot page.

Only summary JSON, CSV, Markdown and a known round-summary HTML format are
opened. Compiler inputs, assembly,
objects, instruction rows, profiler directories, caches and symlinks are never
read; work_directory is an opaque measurement identifier, never a path to open.
Each supported shape has an explicit adapter. Unsupported summaries and absent
metadata are recorded in coverage.md, rather than interpreted speculatively.

Ratios are always llpc/llc. Hardware retired instructions are not substituted
for profiler Ir. Function summaries have a separate metric_scope, because their
image-local instruction counts exclude shared libraries. Configurations, CPU,
mode, toolchain and march remain dimensions. Dates carry their source; an mtime
is an archive timestamp, not a claimed measurement date. Run metadata may be
supplemented by named report references in the dated benchmark log.
"""

# ruff: noqa: E501, RUF001

from __future__ import annotations

import argparse
import csv
import gzip
import hashlib
import json
import math
import os
import re
import tomllib
from collections import Counter, defaultdict
from collections.abc import Iterable, Mapping, Sequence
from dataclasses import asdict, dataclass, field, replace
from datetime import UTC, datetime
from html.parser import HTMLParser
from pathlib import Path

type JSON = dict[str, "JSON"] | list["JSON"] | str | int | float | bool | None
type Record = dict[str, JSON]

SUITES = {
    "bzip2",
    "cpython",
    "doom",
    "quake2",
    "openssl",
    "xz",
    "zlib",
    "zstd",
    "function",
    "spec2006-redist",
    "llvm-test-suite",
}
# Path prefixes and suite names seen in archived harness versions.
WORKLOAD_ALIASES = {
    "SingleSource/Benchmarks/": "",
    "MultiSource/Benchmarks/": "",
    "MultiSource/Applications/": "Applications/",
    "External/SPEC/": "SPEC/",
    "spec2006redist/": "spec2006-redist/",
    "spec2006/": "spec2006-redist/",
    "spec/": "spec2006-redist/",
    "functions/": "function/",
    "function_bench/": "function/",
    "zstd_bench/": "zstd/",
}
SKIP_DIRS = {
    ".git",
    "cache",
    "data",
    "ir",
    "asm",
    "asms",
    "assembly",
    "objdump",
    "objects",
    "instruction_rows",
    "raw-perf",
    "annotated",
    "raw",
    "cached_ir",
    "headroom",
}
METADATA_NAMES = {
    "execution.json",
    "run.json",
    "meta.json",
    "summary.json",
    "status.json",
    "verification.json",
    "provenance.json",
    "identity.json",
    "cpu.json",
    "lscpu.json",
    "compiler-hashes.json",
    "frozen-compilers.json",
    "compiler_snapshots.json",
    "report.md",
    "README.md",
    "status.md",
}
DATE_RE = re.compile(
    r"\b(20\d\d-\d\d-\d\d)(?:[T ](\d\d:\d\d(?::\d\d(?:\.\d+)?)?)(Z|[+-]\d\d:\d\d| UTC)?)?"
)
CYCLE_KEYS = ("cycles_llpc_llc", "cycles_llpc_over_llc", "cycles_ratio")
IR_KEYS = ("Ir_llpc_llc", "Ir_llpc_over_llc", "Ir_ratio", "ir_ratio")


@dataclass(slots=True)
class Row:
    run: str
    date: str | None
    date_source: str
    llpc_commit: str | None
    machine: str
    mode: str
    suite: str
    workload: str
    function: str | None
    cycles_ratio: float | None
    ir_ratio: float | None
    llpc_status: str | None
    llc_status: str | None
    source_file: str
    toolchain: str = "unknown"
    march: str = "unknown"
    configuration: str = "llpc"
    llc_configuration: str = "llc"
    metric_scope: str = "process"
    ir_source: str = "unknown"
    metadata_source: str = ""
    flags: str = ""
    variant: str = ""


@dataclass(slots=True)
class Extraction:
    rows: list[Row] = field(repr=False)
    adapter: str
    reason: str = ""


@dataclass(slots=True)
class Context:
    path: Path
    root: Path
    log_sections: list[tuple[str, str, str]] = field(repr=False)
    metadata: dict[Path, str] = field(repr=False)
    fallback_suite: str = ""
    templates: dict[str, Row] = field(default_factory=dict, repr=False)

    def relative(self) -> str:
        return self.path.relative_to(self.root).as_posix()

    def family(self) -> str:
        return (
            self.path.relative_to(self.root)
            .parts[0]
            .removesuffix(".md")
            .removesuffix(".json")
        )

    def run(self) -> str:
        rel = self.path.relative_to(self.root)
        if len(rel.parts) == 1:
            return rel.stem
        parts = list(rel.parts[:-1])
        if parts[-1] in SUITES:
            parts.pop()
        if self.path.stem not in {
            "benchmark",
            "opt_report",
            "workload_comparisons",
            "report",
            "README",
            "summary",
            "status",
            "default",
            "results",
            "round_report",
        }:
            parts.append(self.path.stem)
        return "/".join(parts)

    def evidence(self) -> tuple[str, str]:
        """Prefer nearby metadata; log matches are exact archived family names."""
        parts: list[str] = []
        sources: list[str] = []
        parent = self.path.parent
        family_path = self.root / self.family()
        for directory in dict.fromkeys([parent, family_path]):
            if directory == self.root:
                continue
            for name in sorted(METADATA_NAMES):
                key = directory / name
                if key != self.path and key in self.metadata:
                    parts.append(self.metadata[key])
                    sources.append(str(key.relative_to(self.root)))
        sibling = self.root / (self.family() + ".md")
        if sibling != self.path and sibling in self.metadata:
            parts.append(self.metadata[sibling])
            sources.append(sibling.name)
        matching = [x for x in self.log_sections if self.family() in x[2]]
        # The first (newest) log mention may describe an old run retrospectively.
        # Keep all text as evidence; dates are selected separately below.
        for _, heading, body in matching:
            parts.append(heading + "\n" + body)
            sources.append("benchmark_log.md: " + heading)
        return "\n".join(parts), "; ".join(sources)[:400]


def obj(value: JSON) -> Record:
    return value if isinstance(value, dict) else {}


def records(value: JSON) -> list[Record]:
    return [x for x in value if isinstance(x, dict)] if isinstance(value, list) else []


def number(value: JSON) -> float | None:
    if isinstance(value, bool) or value is None:
        return None
    try:
        result = float(
            str(value).strip().replace(",", "").removesuffix("×").removesuffix("x")
        )
    except ValueError:
        return None
    return result if math.isfinite(result) and result > 0 else None


def divide(left: JSON, right: JSON) -> float | None:
    a, b = number(left), number(right)
    return a / b if a is not None and b is not None else None


def first_number(data: Mapping[str, JSON], keys: Sequence[str]) -> float | None:
    return next((v for k in keys if (v := number(data.get(k))) is not None), None)


def date_value(text: str) -> str | None:
    match = DATE_RE.search(text)
    if not match:
        return None
    day, clock, zone = match.groups()
    try:
        if clock and zone:
            dt = datetime.fromisoformat(
                day
                + "T"
                + clock
                + zone.replace(" UTC", "+00:00").replace("Z", "+00:00")
            )
            return (
                dt.astimezone(UTC).isoformat(timespec="seconds").replace("+00:00", "Z")
            )
        return day
    except ValueError:
        return None


def named_date(data: Record) -> tuple[str | None, str]:
    for key in (
        "started",
        "start",
        "started_utc",
        "date_utc",
        "date",
        "completed_utc",
        "generated_utc",
        "finished_at",
    ):
        if isinstance(value := data.get(key), str) and (date := date_value(value)):
            return date, key
    return None, ""


def normal_workload(name: str, fallback_suite: str = "") -> tuple[str, str]:
    name = name.strip().strip("`")
    name = re.sub(r"-[0-9a-f]{16}$", "", name)
    name = CATALOG_ALIASES.get(name, name)
    for old, new in WORKLOAD_ALIASES.items():
        if name.startswith(old):
            name = new + name[len(old) :]
            break
    first = name.split("/", 1)[0]
    suite = first if first in SUITES else fallback_suite or "llvm-test-suite"
    if suite != "llvm-test-suite" and not name.startswith(suite + "/"):
        name = suite + "/" + name
    return suite, name


def catalog_aliases() -> dict[str, str]:
    path = Path(__file__).with_name("benchmarks.toml")
    result: dict[str, str] = {}
    if path.exists():
        for item in tomllib.loads(path.read_text(encoding="utf-8")).get(
            "benchmark", []
        ):
            raw = str(item.get("path", ""))
            for prefix in (
                "SingleSource/Benchmarks/",
                "MultiSource/Benchmarks/",
                "MultiSource/Applications/",
            ):
                short = raw.removeprefix(prefix)
                if short != raw:
                    canonical = (
                        "Applications/" if "Applications" in prefix else ""
                    ) + short
                    result[raw.replace("/", "_")] = canonical
            if Path(raw).suffix in {".c", ".cpp", ".cc", ".cxx"}:
                raw = str(Path(raw).with_suffix(""))
            canonical = raw
            for prefix in (
                "SingleSource/Benchmarks/",
                "MultiSource/Benchmarks/",
                "MultiSource/Applications/",
            ):
                if canonical.startswith(prefix):
                    canonical = (
                        "Applications/" if "Applications" in prefix else ""
                    ) + canonical[len(prefix) :]
                    break
            result[raw.replace("/", "_")] = canonical
            for prefix in (
                "SingleSource/Benchmarks/",
                "MultiSource/Benchmarks/",
                "MultiSource/Applications/",
            ):
                canonical = (
                    "Applications/" if "Applications" in prefix else ""
                ) + raw.removeprefix(prefix)
                result[(prefix + raw).replace("/", "_")] = canonical
    return result


CATALOG_ALIASES = catalog_aliases()


def machine_from(text: str) -> str:
    found: set[str] = set()
    if re.search(r"\b(?:Genoa|EPYC[ -]+9\d\d\d)\b", text, re.IGNORECASE):
        found.add("vultr-1 Genoa")
    if re.search(r"\b(?:Rome|EPYC[ -]+7[234]\d\d)\b", text, re.IGNORECASE):
        found.add("old Rome vultr")
    if re.search(r"\bi5-1340P\b", text, re.IGNORECASE) or text.strip() == "laptop":
        found.add("laptop")
    return next(iter(found)) if len(found) == 1 else "unknown"


def setup_machine(ctx: Context, data: Record) -> tuple[str, str]:
    for key in ("machine", "host", "cpu_model"):
        machine = machine_from(str(data.get(key, "")))
        if machine != "unknown":
            return machine, "source field " + key
    for directory in dict.fromkeys([ctx.path.parent, ctx.root / ctx.family()]):
        for name in ("cpu.json", "lscpu.json", "report.md", "README.md"):
            path = directory / name
            machine = machine_from(ctx.metadata.get(path, "")[:2000])
            if machine != "unknown":
                return machine, str(path.relative_to(ctx.root))
    for _, _, body in sorted(ctx.log_sections):
        if ctx.family() not in body:
            continue
        setup = body[:1800]
        machine = machine_from(setup)
        if machine != "unknown":
            return machine, "explicit benchmark_log setup"
        # The log's preamble declares the laptop default. A reference to a
        # remote machine or a cross-machine comparison blocks that fallback.
        if not re.search(r"Genoa|Rome|EPYC|vultr", setup, re.IGNORECASE):
            return "laptop", "benchmark_log default i5-1340P setup"
    return "unknown", "no unambiguous host evidence"


def _metadata_row(
    ctx: Context,
    data: Record,
    workload: str,
    *,
    configuration: str = "llpc",
    function: str | None = None,
) -> Row:
    evidence, sources = ctx.evidence()
    machine, machine_source = setup_machine(ctx, data)
    sources += "; machine: " + machine_source
    date, date_key = named_date(data)
    date_source = "source field " + date_key
    if date is None:
        for name in ("execution.json", "run.json"):
            text = ctx.metadata.get(ctx.path.parent / name, "")
            try:
                other = obj(json.loads(text))
            except json.JSONDecodeError:
                continue
            date, date_key = named_date(other)
            if date:
                date_source = name + ":" + date_key
                break
    if date is None:
        matches = [x for x in ctx.log_sections if ctx.family() in x[2]]
        if matches:
            date, heading, _ = min(matches, key=lambda x: x[0])
            date_source = "log heading (earliest explicit run reference): " + heading
    if date is None:
        date = (
            datetime.fromtimestamp(ctx.path.stat().st_mtime, UTC)
            .isoformat(timespec="seconds")
            .replace("+00:00", "Z")
        )
        date_source = "file mtime (archive timestamp; measurement date unknown)"
    auxiliary: Record = {}
    for directory in reversed(
        list(dict.fromkeys([ctx.path.parent, ctx.root / ctx.family()]))
    ):
        for name in ("summary.json", "verification.json", "execution.json", "run.json"):
            try:
                auxiliary.update(
                    obj(json.loads(ctx.metadata.get(directory / name, "{}")))
                )
            except json.JSONDecodeError:
                pass
    combined = auxiliary | data
    commit: str | None = None
    for key in (
        "llpc_commit",
        "measurement_commit",
        "measured_code_commit",
        "source_commit",
        "llparse_commit",
    ):
        if re.fullmatch(r"[0-9a-f]{7,40}", str(combined.get(key, ""))):
            commit = str(combined[key])
            break
    if commit is None:
        pattern = r"(?:llpc|llparse|compiler|main|snapshot|measured(?: code)?)[^\n]{0,45}?[` (]([0-9a-f]{8,40})\b"
        match = re.search(pattern, evidence, re.IGNORECASE)
        if match:
            commit = match[1]
    command = str(combined.get("command", ""))
    lto = str(combined.get("lto", "off"))
    if match := re.search(r"--lto(?:=|\s+)(thin|full)", command):
        lto = match[1]
    pgo = combined.get("pgo", "off")
    mode = lto if lto not in {"off", "None", ""} else "plain"
    if pgo is not None and pgo is not False and str(pgo) not in {"off", "none", ""}:
        mode = "pgo-" + mode
    if (
        not any(key in combined for key in ("lto", "pgo", "mode"))
        and "bench.py" not in command
    ):
        explicit_modes = [
            part
            for part in ctx.path.parts
            if part in {"plain", "thin", "full", "pgo-thin", "pgo-plain"}
        ]
        mode = explicit_modes[-1] if explicit_modes else "unknown"
    if isinstance(data.get("mode"), str):
        mode = {
            "baseline": "plain",
            "off": "plain",
            "pgo_thin": "pgo-thin",
            "pgo+thin": "pgo-thin",
        }.get(str(data["mode"]), str(data["mode"]))
    tc = combined.get("toolchain")
    toolchain = (
        str(obj(tc).get("spec", "unknown"))
        if isinstance(tc, dict)
        else str(tc or "unknown")
    )
    if toolchain == "unknown" and (
        match := re.search(r"(?:LLVM|llvm|llc)[ -]*(2[13](?:\.\d+\.\d+)?)", evidence)
    ):
        toolchain = "llvm" + match[1].split(".")[0]
    suite = str(data.get("suite", "")) or ctx.fallback_suite
    if not suite:
        suite = next((part for part in ctx.path.parts if part in SUITES), "")
    if not suite:
        hints = {
            name
            for name in SUITES
            if name != "llvm-test-suite"
            and re.search(r"(?:^|_)" + re.escape(name) + r"(?:_|$)", ctx.family())
        }
        if len(hints) == 1:
            suite = next(iter(hints))
    suite = {
        "llvm": "llvm-test-suite",
        "spec": "spec2006-redist",
        "spec2006": "spec2006-redist",
    }.get(suite, suite)
    suite, workload = normal_workload(workload, suite)
    return Row(
        ctx.run(),
        date,
        date_source,
        commit,
        machine,
        mode,
        suite,
        workload,
        function,
        None,
        None,
        None,
        None,
        ctx.relative(),
        toolchain,
        str(data.get("march", "unknown")),
        configuration,
        metadata_source=sources,
    )


def base_row(
    ctx: Context,
    data: Record,
    workload: str,
    *,
    configuration: str = "llpc",
    function: str | None = None,
) -> Row:
    keys = (
        "machine",
        "host",
        "cpu_model",
        "march",
        "work_directory",
        "started",
        "start",
        "date",
        "date_utc",
        "generated_utc",
        "llpc_commit",
        "measurement_commit",
        "measured_code_commit",
        "source_commit",
        "llparse_commit",
        "command",
        "lto",
        "pgo",
        "mode",
        "toolchain",
        "suite",
    )
    key = json.dumps({k: data[k] for k in keys if k in data}, sort_keys=True)
    template = ctx.templates.get(key)
    if template is None:
        template = _metadata_row(ctx, data, "")
        ctx.templates[key] = template
    suite, name = normal_workload(workload, template.suite)
    return replace(
        template,
        suite=suite,
        workload=name,
        configuration=configuration,
        function=function,
    )


def failed(status: str | None) -> bool:
    return status is not None and status.lower() not in {
        "ok",
        "pass",
        "passed",
        "success",
        "correct",
        "true",
        "0",
    }


def valid_ratios(row: Row) -> Row:
    if failed(row.llpc_status) or failed(row.llc_status):
        row.cycles_ratio = row.ir_ratio = None
    return row


def configuration_commit(ctx: Context, data: Record, label: str) -> str | None:
    for config in records(data.get("configs")):
        if config.get("label") == label:
            for key in ("commit", "revision", "head"):
                if re.fullmatch(r"[0-9a-f]{7,40}", str(config.get(key, ""))):
                    return str(config[key])
    for name in (
        "frozen-compilers.json",
        "compiler_snapshots.json",
        "compiler-hashes.json",
    ):
        for directory in dict.fromkeys([ctx.path.parent, ctx.root / ctx.family()]):
            try:
                value = obj(json.loads(ctx.metadata.get(directory / name, "{}"))).get(
                    label
                )
            except json.JSONDecodeError:
                continue
            candidates = (
                [value]
                if not isinstance(value, dict)
                else [value.get(k) for k in ("commit", "revision", "head")]
            )
            for candidate in candidates:
                if isinstance(candidate, str) and re.fullmatch(
                    r"[0-9a-f]{7,40}", candidate
                ):
                    return candidate
    return None


def bench_adapter(ctx: Context, data: Record) -> Extraction:
    """bench.py paired result records, including custom llpc/llc labels."""
    items = records(data.get("results"))
    configs = {
        str(c.get("label")): str(c.get("kind")) for c in records(data.get("configs"))
    }
    if not configs:
        configs = {
            str(r.get("config")): str(r.get("config"))
            for r in items
            if r.get("config") in {"llpc", "llc"}
        }
    llpcs = [c for c, kind in configs.items() if kind == "llpc"]
    llcs = [c for c, kind in configs.items() if kind == "llc"]
    if not llpcs or not llcs:
        return Extraction(
            [],
            "bench-results",
            "no identifiable llpc/llc configuration pair (compiler-to-itself ledger)",
        )
    pairs = {(str(r.get("benchmark")), str(r.get("config"))): r for r in items}
    rows: list[Row] = []
    for workload in sorted({str(r.get("benchmark")) for r in items}):
        for pc in llpcs:
            for lc in llcs:
                a, b = pairs.get((workload, pc), {}), pairs.get((workload, lc), {})
                if not a and not b:
                    continue
                row = base_row(ctx, data, workload, configuration=pc)
                row.llc_configuration = lc
                explicit_commit = configuration_commit(ctx, data, pc)
                if explicit_commit is not None or len(llpcs) > 1:
                    row.llpc_commit = explicit_commit
                row.llpc_status = str(a.get("status", "missing"))
                row.llc_status = str(b.get("status", "missing"))
                ac, bc = obj(a.get("counters")), obj(b.get("counters"))
                row.cycles_ratio = divide(ac.get("cycles"), bc.get("cycles"))
                row.ir_ratio = divide(ac.get("Ir"), bc.get("Ir"))
                row.ir_source = str(a.get("profiler", "profiler Ir"))
                row.flags = str(a.get("detail", "")) + (
                    "; noisy/disturbed timing"
                    if number(a.get("disturbed")) or number(b.get("disturbed"))
                    else ""
                )
                rows.append(valid_ratios(row))
                af = {
                    str(f.get("function")): f
                    for f in records(a.get("instruction_summary"))
                    if f.get("scope") == "function"
                }
                bf = {
                    str(f.get("function")): f
                    for f in records(b.get("instruction_summary"))
                    if f.get("scope") == "function"
                }
                for fn in sorted(af.keys() | bf.keys()):
                    fr = replace(
                        row,
                        function=fn,
                        metric_scope="function image instructions",
                        cycles_ratio=None,
                        ir_ratio=divide(
                            af.get(fn, {}).get("instructions"),
                            bf.get(fn, {}).get("instructions"),
                        ),
                    )
                    # Missing functions are inlining/symbol differences, not 0/0 ratios.
                    if fr.ir_ratio is not None:
                        rows.append(valid_ratios(fr))
    return Extraction(rows, "bench-results")


def ratio_records_adapter(
    ctx: Context, items: list[Record], metadata: Record
) -> Extraction:
    """Explicit ratio columns or named raw llpc/llc counters (CSV/JSON/MD)."""
    rows: list[Row] = []
    for item in items:
        name = item.get("workload", item.get("program", item.get("benchmark")))
        if not isinstance(name, str):
            continue
        # Reject generic instruction columns unless a format explicitly names
        # profiler counts. Perf instructions are a different measurement.
        cycles = first_number(item, CYCLE_KEYS) or divide(
            item.get("llpc_cycles", item.get("cycles_llpc")),
            item.get("llc_cycles", item.get("cycles_llc")),
        )
        ir = first_number(item, IR_KEYS) or divide(
            item.get("llpc_Ir", item.get("Ir_llpc")),
            item.get("llc_Ir", item.get("Ir_llc")),
        )
        if (
            cycles is None
            and ir is None
            and not any(
                k in item for k in (*CYCLE_KEYS, *IR_KEYS, "llpc_status", "llc_status")
            )
        ):
            continue
        combined = metadata | {
            k: item[k]
            for k in ("suite", "mode", "date", "machine", "llpc_commit")
            if k in item
        }
        row = base_row(
            ctx,
            combined,
            name,
            function=str(item["function"]) if item.get("function") else None,
        )
        row.cycles_ratio, row.ir_ratio = cycles, ir
        row.variant = "; ".join(
            f"{k}={item[k]}"
            for k in ("corpus", "timing_method", "stage")
            if item.get(k)
        )
        row.llpc_status = str(item["llpc_status"]) if item.get("llpc_status") else None
        row.llc_status = str(item["llc_status"]) if item.get("llc_status") else None
        row.metric_scope = "function image instructions" if row.function else "process"
        row.ir_source = "explicit Ir ratio/counts"
        row.flags = str(
            item.get(
                "flags", item.get("provisional_noise", item.get("timing_noisy", ""))
            )
        )
        rows.append(valid_ratios(row))
    return Extraction(rows, "ratio-columns")


def class_rows_adapter(ctx: Context, items: list[Record]) -> Extraction:
    """bench_diff dynamic instruction-class rows; never static class rows."""
    if "static" in ctx.path.name:
        return Extraction(
            [],
            "class-rows",
            "static instruction counts are outside the requested metrics",
        )
    grouped: dict[tuple[str, str, str], Record] = {}
    for item in items:
        grouped[
            str(item.get("benchmark")),
            str(item.get("function", "")),
            str(item.get("config")),
        ] = item
    rows: list[Row] = []
    for (workload, fn, cfg), item in grouped.items():
        if cfg != "llpc":
            continue
        other = grouped.get((workload, fn, "llc"))
        if other is None:
            continue
        row = base_row(ctx, {}, workload, function=fn or None)
        row.ir_ratio = divide(item.get("instructions"), other.get("instructions"))
        row.metric_scope = "function image instructions" if fn else "image instructions"
        row.ir_source = "bench_diff dynamic"
        rows.append(row)
    return Extraction(
        rows,
        "dynamic-classes",
        "no explicitly labelled llpc/llc pair" if not rows else "",
    )


def nested_workloads_adapter(ctx: Context, items: list[Record]) -> Extraction:
    """workload-results.json: cycles/Ir dictionaries keyed by compiler."""
    rows: list[Row] = []
    for item in items:
        if not isinstance(item.get("workload"), str):
            continue
        for cfg in ("base", "llpc"):
            cy, ir = obj(item.get("cycles")), obj(item.get("Ir"))
            if cfg not in cy and cfg not in ir:
                continue
            row = base_row(ctx, {}, str(item["workload"]), configuration=cfg)
            row.cycles_ratio = divide(cy.get(cfg), cy.get("llc"))
            row.ir_ratio = divide(ir.get(cfg), ir.get("llc"))
            rows.append(row)
    return Extraction(rows, "nested-workload-counters")


def function_totals_adapter(ctx: Context, items: list[Record]) -> Extraction:
    rows: list[Row] = []
    for item in items:
        if not isinstance(item.get("function"), str):
            continue
        row = base_row(
            ctx, {}, "aggregate-all-workloads", function=str(item["function"])
        )
        row.metric_scope = "function aggregate across workloads"
        row.ir_source = "function-totals summary"
        row.ir_ratio = divide(item.get("llpc"), item.get("llc"))
        if row.ir_ratio is not None:
            rows.append(row)
    return Extraction(rows, "function-totals")


def config_totals_adapter(ctx: Context, items: list[Record]) -> Extraction:
    normalized: list[JSON] = []
    for item in items:
        normalized.append(
            {
                "benchmark": item.get("benchmark"),
                "config": item.get("config"),
                "status": item.get("status", "ok"),
                "counters": {"cycles": item.get("cycles"), "Ir": item.get("Ir")},
            }
        )
    return bench_adapter(ctx, {"results": normalized})


class RoundTables(HTMLParser):
    """Read summary cells only; never execute the archived page's scripts."""

    def __init__(self) -> None:
        super().__init__()
        self.active = False
        self.cell = False
        self.value: str | None = None
        self.text: list[str] = []
        self.row: list[str] = []
        self.rows: list[list[str]] = []

    def handle_starttag(self, tag: str, attrs: list[tuple[str, str | None]]) -> None:
        attributes = dict(attrs)
        if tag == "table":
            self.active = attributes.get("id") == "t-programs"
        if self.active and tag == "tr":
            self.row = []
        if self.active and tag in {"td", "th"}:
            self.cell = True
            self.value = attributes.get("data-v")
            self.text = []

    def handle_data(self, data: str) -> None:
        if self.cell:
            self.text.append(data)

    def handle_endtag(self, tag: str) -> None:
        if self.active and tag in {"td", "th"}:
            self.row.append(
                self.value if self.value is not None else "".join(self.text).strip()
            )
            self.cell = False
        if self.active and tag == "tr":
            self.rows.append(self.row)
        if tag == "table":
            self.active = False


def round_html_adapter(ctx: Context, text: str) -> Extraction:
    parser = RoundTables()
    parser.feed(text)
    expected = [
        "Suite",
        "Workload",
        "llpc instructions",
        "llc/llpc",
        "prev",
        "llpc cycles",
        "llc/llpc",
        "prev",
        "spread",
        "llpc bytes",
        "llc/llpc",
        "prev",
        "whole process",
    ]
    if not parser.rows or parser.rows[0] != expected:
        return Extraction([], "round-html", "unknown table schema or ratio direction")
    rows: list[Row] = []
    for cells in parser.rows[1:]:
        if len(cells) != 13:
            continue
        row = base_row(
            ctx,
            {"suite": "llvm-test-suite" if cells[0] == "llvm" else cells[0]},
            cells[1],
        )
        # This report's columns explicitly use the inverse direction.
        row.cycles_ratio = divide(1, cells[6])
        row.ir_ratio = divide(1, cells[12])
        row.ir_source = "round_report whole-process Ir (inverse column)"
        row.flags = "rounded HTML ratios; no original JSON retained"
        rows.append(row)
        if ratio := divide(1, cells[3]):
            rows.append(
                replace(
                    row,
                    cycles_ratio=None,
                    ir_ratio=ratio,
                    metric_scope="image instructions",
                    ir_source="round_report image instructions (inverse column)",
                )
            )
    return Extraction(rows, "round-html")


def adapt_json(ctx: Context, value: JSON) -> Extraction:
    data = obj(value)
    items = records(value)
    if items and {"benchmark", "config", "Ir"} <= items[0].keys():
        return config_totals_adapter(ctx, items)
    if items and ctx.path.name.startswith("function-totals"):
        return function_totals_adapter(ctx, items)
    if records(data.get("results")) and all(
        "benchmark" in r and "config" in r for r in records(data.get("results"))
    ):
        return bench_adapter(ctx, data)
    if (
        items
        and {"config", "instructions", "scope", "benchmark", "function"}
        <= items[0].keys()
    ):
        return class_rows_adapter(ctx, items)
    if (
        items
        and isinstance(items[0].get("cycles"), dict)
        and isinstance(items[0].get("Ir"), dict)
    ):
        return nested_workloads_adapter(ctx, items)
    if items:
        result = ratio_records_adapter(ctx, items, {})
        if result.rows:
            return result
    return Extraction(
        [],
        "unsupported-json",
        "unknown summary schema; no ratio interpretation attempted",
    )


def markdown_tables(text: str) -> list[list[Record]]:
    """Only explicitly labelled ratio/raw-counter tables; no prose estimates."""
    tables: list[list[Record]] = []
    headers: list[str] = []
    current: list[Record] = []
    names = {
        "benchmark": "workload",
        "workload": "workload",
        "program": "workload",
        "function": "function",
        "suite": "suite",
        "llpc cycles": "llpc_cycles",
        "llc cycles": "llc_cycles",
        "llpc ir": "llpc_Ir",
        "llc ir": "llc_Ir",
        "cycles llpc/llc": "cycles_ratio",
        "llpc/llc cycles": "cycles_ratio",
        "ir llpc/llc": "Ir_ratio",
        "llpc/llc ir": "Ir_ratio",
        "cycles ratio": "cycles_ratio",
        "ir ratio": "Ir_ratio",
    }
    for line in [*text.splitlines(), ""]:
        if not line.startswith("|"):
            if current:
                tables.append(current)
            headers, current = [], []
            continue
        fields = [
            x.strip().strip("`").replace("**", "")
            for x in line.strip().strip("|").split("|")
        ]
        if not headers:
            headers = [names.get(x.lower(), x) for x in fields]
        elif all(re.fullmatch(r"[: -]+", x) for x in fields):
            continue
        elif len(fields) == len(headers):
            current.append(dict(zip(headers, fields, strict=True)))
    return tables


def excluded(path: Path) -> str:
    parts = path.parts
    if path.is_symlink():
        return "symlink (not followed)"
    if any(
        x in SKIP_DIRS
        or x.endswith((".d", ".objects", ".external_ir", ".ll_files", ".llpc_source"))
        for x in parts
    ):
        return "raw/cache/compiler-artifact directory (not opened)"
    name = path.name.lower()
    if any(
        x in name
        for x in (
            "dynamorio",
            "objdump",
            ".instructions.",
            ".padding.",
            ".perf.",
            "hot-",
            "-hot",
            "manifest",
            "opcodes",
            "perf-samples",
            "perf-quality",
        )
    ):
        return "raw instructions/profiler/static inventory (not opened)"
    if path.suffix == ".html" and path.name != "round_full.html":
        return "HTML export (JSON preferred; unsupported HTML schema)"
    if path.suffix not in {".json", ".csv", ".md", ".html"}:
        return "not a summary JSON/CSV/Markdown file (not opened)"
    if path.stat().st_size > 500_000_000:
        return "summary exceeds read budget (not opened)"
    return ""


def paths_below(root: Path, output: Path) -> Iterable[Path]:
    """Do not follow directory symlinks, including links to deleted states."""
    for parent, directories, files in os.walk(root, followlinks=False):
        directories[:] = [
            d
            for d in directories
            if d not in SKIP_DIRS
            and not d.endswith(
                (".d", ".objects", ".external_ir", ".ll_files", ".llpc_source")
            )
            and not (Path(parent) / d).is_symlink()
            and Path(parent) / d != output
        ]
        for name in sorted(files):
            yield Path(parent) / name


def log_sections(text: str) -> list[tuple[str, str, str]]:
    result: list[tuple[str, str, str]] = []
    chunks = re.split(r"(?m)^(## .*20\d\d-\d\d-\d\d[^\n]*)\n", text)
    for i in range(1, len(chunks) - 1, 2):
        if date := date_value(chunks[i]):
            result.append((date, chunks[i], chunks[i + 1]))
    return result


def score(row: Row) -> tuple[int, int]:
    quality = (
        3 if row.ir_source in {"dynamorio", "callgrind", "bolt", "profiler Ir"} else 1
    )
    return quality, sum(
        v is not None
        for v in (row.cycles_ratio, row.ir_ratio, row.llpc_status, row.llc_status)
    )


def compatible_setup(a: Row, b: Row) -> bool:
    return all(
        x == y or "unknown" in {x, y}
        for x, y in (
            (a.machine, b.machine),
            (a.toolchain, b.toolchain),
            (a.march, b.march),
        )
    )


def merge_rows(a: Row, b: Row) -> Row:
    first, second = (a, b) if score(a) >= score(b) else (b, a)
    row = replace(first)
    row.source_file = first.source_file
    for field_name in ("machine", "toolchain", "march"):
        if getattr(row, field_name) == "unknown":
            setattr(row, field_name, getattr(second, field_name))
    if row.llpc_commit is None:
        row.llpc_commit = second.llpc_commit
    if row.date_source.startswith("file mtime") and not second.date_source.startswith(
        "file mtime"
    ):
        row.date, row.date_source = second.date, second.date_source
    if not failed(row.llpc_status) and not failed(row.llc_status):
        if row.cycles_ratio is None:
            row.cycles_ratio = second.cycles_ratio
        if row.ir_ratio is None:
            row.ir_ratio = second.ir_ratio
    return row


def deduplicate(rows: list[Row]) -> tuple[list[Row], int]:
    groups: dict[tuple[object, ...], list[Row]] = defaultdict(list)
    # Resolve known setups first; an unknown setup may merge only if unambiguous.
    for row in sorted(
        rows,
        key=lambda r: (
            sum(v == "unknown" for v in (r.machine, r.toolchain, r.march)),
            -score(r)[0],
        ),
    ):
        key = (
            row.run,
            row.mode,
            row.suite,
            row.workload,
            row.function,
            row.configuration,
            row.llc_configuration,
            row.metric_scope,
            row.variant,
        )
        bucket = groups[key]
        matches = [
            i for i, previous in enumerate(bucket) if compatible_setup(row, previous)
        ]
        if len(matches) == 1:
            i = matches[0]
            bucket[i] = merge_rows(bucket[i], row)
        else:
            bucket.append(row)
    result = [row for bucket in groups.values() for row in bucket]
    return sorted(
        result,
        key=lambda r: (
            r.date or "",
            r.run,
            r.workload,
            r.function or "",
            r.configuration,
        ),
    ), len(rows) - len(result)


def coverage_text(
    rows: list[Row], files: list[tuple[str, str, int, str]], duplicates: int
) -> str:
    groups: dict[str, list[Row]] = defaultdict(list)
    for row in rows:
        groups[row.run].append(row)
    lines = [
        "# Ratio-history coverage",
        "",
        "Ratios are llpc/llc. Hardware `instructions` are not substituted for profiler Ir.",
        "Function/image instruction rows stay separate from process Ir. Failed pairs have no ratios.",
        "Mtime dates are archive timestamps: their measurement dates are unknown.",
        "Unknown setup tags are retained and visible as filters. No benchmark state is opened.",
        "",
        f"Rows: {len(rows):,}; duplicate rows discarded: {duplicates:,}.",
        "",
        "| Run | Date / source | Machine | Mode | Workloads | Cycles | Ir |",
        "|---|---|---|---|---:|---|---|",
    ]
    for run, rr in sorted(groups.items()):
        dates = sorted({str(r.date) for r in rr})
        source = (
            "mtime fallback"
            if all(r.date_source.startswith("file mtime") for r in rr)
            else "explicit/log (see rows)"
        )
        lines.append(
            f"| {run} | {', '.join(dates[:3])} / {source} | {', '.join(sorted({r.machine for r in rr}))} | {', '.join(sorted({r.mode for r in rr}))} | {len({r.workload for r in rr})} | {'yes' if any(r.cycles_ratio is not None for r in rr) else 'no'} | {'yes' if any(r.ir_ratio is not None for r in rr) else 'no'} |"
        )
    represented = {r.run.split("/")[0] for r in rows}
    unrepresented = sorted(
        {
            path.split("/")[0].removesuffix(".md").removesuffix(".json")
            for path, _, _, _ in files
        }
        - represented
    )
    lines += [
        "",
        "## Source families without an identifiable paired comparison",
        "",
        "These families have zero extracted workloads; setup/date and ratios are not inferred:",
        "",
    ]
    lines.extend("- " + family for family in unrepresented)
    lines += ["", "## Rows by run family", "", "| Family | Rows |", "|---|---:|"]
    for family, count in sorted(Counter(r.run.split("/")[0] for r in rows).items()):
        lines.append(f"| {family} | {count:,} |")
    lines += [
        "",
        "## Source files and skipped summaries",
        "",
        "Each discovered file is accounted for below. Excluded files were not opened.",
        "Unknown formats require an explicit adapter; tables with ambiguous direction are skipped. Raw/cache subtrees and symlink directories are pruned without opening their contents: asm, ir, cache, instruction_rows, *.d, *.objects.",
        "",
        "| File | Adapter / exclusion | Rows before dedupe | Reason |",
        "|---|---|---:|---|",
    ]
    for path, adapter, count, reason in files:
        lines.append(
            f"| {path.replace('|', '&#124;')} | {adapter} | {count} | {reason.replace('|', '&#124;')} |"
        )
    return "\n".join(lines) + "\n"


def collect(root: Path, output: Path, log: Path) -> tuple[list[Row], str]:
    paths = sorted(paths_below(root, output))
    sections = log_sections(log.read_text(encoding="utf-8")) if log.exists() else []
    metadata = {
        p: p.read_text(errors="replace")[:150_000]
        for p in paths
        if not excluded(p)
        and (p.name in METADATA_NAMES or (p.parent == root and p.suffix == ".md"))
    }
    all_rows: list[Row] = []
    files: list[tuple[str, str, int, str]] = []
    hashes: dict[str, str] = {}
    paths.sort(key=lambda p: (len(p.relative_to(root).parts), p.as_posix()))
    for path in paths:
        rel = path.relative_to(root).as_posix()
        if reason := excluded(path):
            files.append((rel, "excluded", 0, reason))
            continue
        ctx = Context(path, root, sections, metadata)
        try:
            text = path.read_text(errors="replace")
            digest = hashlib.sha256(text.encode()).hexdigest()
            if digest in hashes:
                files.append(
                    (rel, "duplicate-file", 0, "identical to " + hashes[digest])
                )
                continue
            hashes[digest] = rel
            if path.suffix == ".json":
                result = adapt_json(ctx, json.loads(text))
            elif path.suffix == ".html":
                result = round_html_adapter(ctx, text)
            elif path.suffix == ".csv":
                result = ratio_records_adapter(
                    ctx, list(csv.DictReader(text.splitlines())), {}
                )
                if not result.rows:
                    result.reason = (
                        "no explicitly named llpc/llc cycles or profiler Ir columns"
                    )
            else:
                result = Extraction(
                    [], "markdown-tables", "no unambiguous ratio/raw-counter table"
                )
                for table in markdown_tables(text):
                    result.rows.extend(ratio_records_adapter(ctx, table, {}).rows)
                if result.rows:
                    result.reason = ""
        except (ValueError, TypeError, KeyError, csv.Error) as exc:
            result = Extraction([], "parse-error", str(exc)[:150])
        files.append((rel, result.adapter, len(result.rows), result.reason))
        all_rows.extend(result.rows)
    # The benchmark log itself can hold the only surviving ratio table.
    if log.exists():
        for date, heading, body in sections:
            ctx = Context(log, log.parent, [], {})
            for table in markdown_tables(body):
                result = ratio_records_adapter(ctx, table, {"date": date})
                for row in result.rows:
                    row.run = (
                        "benchmark_log/"
                        + re.sub(r"[^a-zA-Z0-9._-]+", "-", heading[3:])[:120]
                    )
                    row.date_source = "log heading: " + heading
                    row.machine = machine_from(body)
                    row.source_file = "doc/benchmark_log.md"
                all_rows.extend(result.rows)
    rows, duplicates = deduplicate(all_rows)
    return rows, coverage_text(rows, files, duplicates)


HTML = r"""<!doctype html>
<html lang="en"><head><meta charset="utf-8"><meta name="viewport" content="width=device-width,initial-scale=1">
<title>llpc / llc ratio history</title>
<link rel="stylesheet" href="https://cdnjs.cloudflare.com/ajax/libs/pivottable/2.23.0/pivot.min.css">
<script src="https://cdnjs.cloudflare.com/ajax/libs/jquery/3.7.1/jquery.min.js"></script>
<script src="https://cdnjs.cloudflare.com/ajax/libs/jqueryui/1.13.3/jquery-ui.min.js"></script>
<script src="https://cdnjs.cloudflare.com/ajax/libs/pivottable/2.23.0/pivot.min.js"></script>
<style>
:root{color-scheme:light dark;--bg:#fafafa;--fg:#17212c;--line:#b7c2ce;--cell:#fff}*{box-sizing:border-box}body{margin:0;padding:clamp(12px,3vw,32px);font:15px system-ui;background:var(--bg);color:var(--fg)}main{max-width:1600px;margin:auto;min-width:0}h1{font-size:1.6rem}p{line-height:1.5}.controls{display:flex;flex-wrap:wrap;gap:12px;margin:20px 0}label{display:flex;flex-direction:column;gap:5px;max-width:100%}select,input,button{font:inherit;padding:7px;max-width:100%;border:1px solid var(--line);border-radius:5px;background:var(--cell);color:var(--fg)}select{max-width:280px}#pivot-wrap{overflow:auto;max-width:100%;border:1px solid var(--line);max-height:75vh}#pivot{width:max-content;min-width:100%}#timeline{width:100%;height:460px;display:block}#legend{display:flex;gap:12px;flex-wrap:wrap}#legend span{overflow-wrap:anywhere;max-width:100%}.pvtUi{color:var(--fg)}.pvtUi td.pvtAxisContainer,.pvtUi td.pvtVals,.pvtUi td.pvtRendererArea{background:var(--cell)}.pvtAxisContainer li span.pvtAttr{background:var(--bg);color:var(--fg)}table.pvtTable{font-size:12px}table.pvtTable tbody tr td,table.pvtTable thead tr th,table.pvtTable tbody tr th{color:var(--fg);background:var(--cell)}.pvtFilterBox{background:var(--cell);color:var(--fg)}.notice{color:#8b5300}svg text{fill:var(--fg)}.check{display:flex;flex-direction:row;align-items:center}details{margin:16px 0}code{overflow-wrap:anywhere}@media(prefers-color-scheme:dark){:root{--bg:#121820;--fg:#e5edf6;--line:#526175;--cell:#1c2632}.notice{color:#ffc776}}
</style></head><body><main>
<h1>llpc / llc ratio history</h1>
<p>Below <b>1.0</b> favors llpc; above favors llc. Cells use geometric means of positive ratios, with parity-centered colors. Machine, mode, compiler configuration and toolchain remain separate column dimensions. Missing ratios and failed checks are never treated as zero.</p>
<p id="summary"></p><p id="error" class="notice"></p>
<div class="controls"><label>Metric<select id="metric"><option value="ir_ratio">Executed instructions (Ir)</option><option value="cycles_ratio">Cycles</option></select></label><label>View<select id="view"><option value="table">Pivot table</option><option value="timeline">Timeline</option></select></label><label>Run window<select id="run-limit"><option value="12">Latest 12 runs</option><option value="30">Latest 30 runs</option><option value="0">All runs</option></select></label><label>Count scope<select id="scope"><option value="process">Process / workload</option><option value="function image instructions">Per-function image instructions</option><option value="image instructions">Image instructions</option></select></label></div>
<div class="controls" id="filters"></div>
<div id="pivot-wrap"><div id="pivot"></div></div>
<div id="chart-wrap" hidden><div class="controls"><label>Timeline grouping<select id="group"><option value="suite">Suite geometric mean</option><option value="workload">Per workload</option></select></label><label class="check"><input id="common" type="checkbox" checked>Common workloads across selected runs (per setup)</label></div><p id="chart-note"></p><svg id="timeline" role="img" aria-label="Ratio timeline"></svg><div id="legend"></div></div>
<details><summary>Provenance and interpretation</summary><p>Dates tagged as file mtime are archive dates; measurement dates remain unknown. Unknown machines/toolchains are retained. Function counts are image-local and are not process Ir. Geometric means weight workloads equally. A different workload subset can change a suite mean: the timeline defaults to common workloads. Static instructions and hardware retired-instruction counters are excluded. No cycle estimate is substituted for a measurement. Use the source_file and date_source pivot filters to audit provenance. JSON/CSV and coverage.md accompany this page.</p><p>Data is embedded; only these exact-version libraries are fetched: jQuery 3.7.1 (2023), jQuery UI 1.13.3 (2024), PivotTable.js 2.23.0 (2018). No publishing, telemetry or report-state access.</p></details>
<script id="ratio-data" type="application/json">__DATA__</script>
<script>
'use strict';
const PACKED=JSON.parse(document.getElementById('ratio-data').textContent);
const DATA=PACKED.rows.map(values=>Object.fromEntries(PACKED.columns.map((k,i)=>[k,values[i]])));
const $id=id=>document.getElementById(id);
const dimensions=['machine','mode','suite','run','configuration','toolchain','variant','workload','function'];
for(const key of dimensions){const label=document.createElement('label');label.append(document.createTextNode(key));const select=document.createElement('select');select.id='filter-'+key;select.add(new Option('All',''));for(const value of [...new Set(DATA.map(r=>r[key]).filter(v=>v!==null&&v!==''))].sort())select.add(new Option(value,value));select.onchange=render;label.append(select);$id('filters').append(label);}
function selected(){const rows=DATA.filter(r=>r.metric_scope===$id('scope').value&&dimensions.every(k=>!$id('filter-'+k).value||String(r[k])===$id('filter-'+k).value));const limit=Number($id('run-limit').value);if(!limit)return rows;const usable=rows.filter(r=>r[$id('metric').value]!==null);const candidates=usable.length?usable:rows;const runs=[...new Set(candidates.map(r=>r.run))].sort((a,b)=>{const da=rows.find(r=>r.run===a).date||'',db=rows.find(r=>r.run===b).date||'';return db.localeCompare(da)||a.localeCompare(b);}).slice(0,limit);return rows.filter(r=>runs.includes(r.run));}
function gm(values){return values.length?Math.exp(values.reduce((s,v)=>s+Math.log(v),0)/values.length):null;}
function color(v){if(v===null||Math.abs(v-1)<1e-12)return 'transparent';const t=Math.min(1,Math.abs(Math.log(v))/Math.log(1.5));return v>1?`rgba(220,70,70,${0.08+0.65*t})`:`rgba(20,165,115,${0.08+0.65*t})`;}
function aggregator(metric){return ()=>()=>{let sum=0,n=0;return {push:r=>{const v=r[metric];if(typeof v==='number'&&v>0){sum+=Math.log(v);n++;}},value:()=>n?Math.exp(sum/n):null,format:v=>v===null?'—':v.toFixed(3)+'×',numInputs:0};};}
function heatmap(data,opts){const table=$($.pivotUtilities.renderers.Table(data,opts));table.find('td.pvtVal').each(function(){const v=$(this).data('value');if(typeof v==='number'&&v>0)this.style.backgroundColor=color(v);});return table;}
function render(){const rows=selected(),metric=$id('metric').value;const table=$id('view').value==='table';$id('pivot-wrap').hidden=!table;$id('chart-wrap').hidden=table;$id('summary').textContent=`${DATA.length.toLocaleString()} archived rows; ${rows.length.toLocaleString()} selected; ${rows.filter(r=>r[metric]!==null).length.toLocaleString()} usable ${metric} values. __EMBED_NOTE__`;
if(!window.jQuery||!$.pivotUtilities){$id('error').textContent='The pinned CDN libraries could not load. Embedded data remains available; check network access.';return;}
if(table){$('#pivot').empty().pivotUI(rows,{rows:['workload'],cols:['machine','mode','toolchain','configuration','variant','run'],vals:[],aggregators:{'Geometric mean ratio':aggregator(metric)},aggregatorName:'Geometric mean ratio',renderers:{'Parity heatmap':heatmap,'Table':$.pivotUtilities.renderers.Table},rendererName:'Parity heatmap',hiddenAttributes:['cycles_ratio','ir_ratio'],unusedAttrsVertical:true},true);}else timeline(rows,metric);}
function svg(tag,attrs,text){const e=document.createElementNS('http://www.w3.org/2000/svg',tag);for(const[k,v]of Object.entries(attrs))e.setAttribute(k,String(v));if(text!==undefined)e.textContent=text;return e;}
function timeline(rows,metric){const canvas=$id('timeline');canvas.replaceChildren();$id('legend').replaceChildren();const values=rows.filter(r=>typeof r[metric]==='number'&&r[metric]>0&&r.date);const setup=r=>[r.machine,r.mode,r.toolchain,r.configuration,r.variant,r.suite,...(r.machine==='unknown'||r.toolchain==='unknown'||r.mode==='unknown'?['unverified setup: '+r.run]:[])].join(' / ');const buckets=new Map();for(const r of values){const s=setup(r);if(!buckets.has(s))buckets.set(s,new Map());const runs=buckets.get(s);const rk=r.date+' | '+r.run;if(!runs.has(rk))runs.set(rk,[]);runs.get(rk).push(r);}
const series=new Map();let used=0;for(const[s,runs]of buckets){let common=null;for(const rr of runs.values()){const keys=new Set(rr.map(r=>r.workload+'\0'+(r.function||'')));common=common===null?keys:new Set([...common].filter(k=>keys.has(k)));}for(const[run,rr]of runs){const groups=new Map();for(const r of rr){if($id('common').checked&&!common.has(r.workload+'\0'+(r.function||'')))continue;const key=$id('group').value==='suite'?s:s+' / '+r.workload+(r.function?' / '+r.function:'');if(!groups.has(key))groups.set(key,[]);groups.get(key).push(r[metric]);used++;}for(const[key,vs]of groups){if(!series.has(key))series.set(key,[]);series.get(key).push({run,value:gm(vs),n:vs.length});}}}
const ticks=[...new Set([...series.values()].flat().map(p=>p.run))].sort();$id('chart-note').textContent=`${series.size} series, ${ticks.length} date/run positions, ${used} rows. Hover points for ratios and contributing counts. Lines connect measured points; missing runs have no points. ${$id('common').checked?'Common workloads only.':'WARNING: workload sets may change between runs.'}`;if(!ticks.length){canvas.append(svg('text',{x:20,y:30},'No matched ratios; change filters or disable common-workload filtering.'));return;}
const W=Math.max(320,canvas.clientWidth),H=460,L=60,R=20,T=20,B=120;canvas.setAttribute('viewBox',`0 0 ${W} ${H}`);const all=[1,...[...series.values()].flat().map(p=>p.value)];let lo=Math.min(...all),hi=Math.max(...all);const pad=Math.max(.025,(hi-lo)*.08);lo=Math.max(0,lo-pad);hi+=pad;const x=i=>L+i*(W-L-R)/Math.max(1,ticks.length-1),y=v=>H-B-(v-lo)*(H-B-T)/(hi-lo);
for(let i=0;i<=5;i++){const v=lo+(hi-lo)*i/5;canvas.append(svg('line',{x1:L,x2:W-R,y1:y(v),y2:y(v),stroke:'#8090a0','stroke-opacity':.25}),svg('text',{x:L-7,y:y(v)+4,'text-anchor':'end','font-size':11},v.toFixed(2)+'×'));}canvas.append(svg('line',{x1:L,x2:W-R,y1:y(1),y2:y(1),stroke:'#8090a0','stroke-dasharray':'5 3'}));
const step=Math.max(1,Math.ceil(ticks.length/Math.max(2,W/130)));ticks.forEach((tick,i)=>{if(i%step===0||i===ticks.length-1)canvas.append(svg('text',{transform:`translate(${x(i)},${H-B+16}) rotate(35)`,'font-size':10},tick.slice(0,10)+' '+tick.split(' | ')[1].slice(-25)));});let index=0;for(const[key,points]of series){const c=`hsl(${index++*137.508%360} 65% 48%)`;const ordered=points.sort((a,b)=>a.run.localeCompare(b.run));for(let i=1;i<ordered.length;i++){const a=ordered[i-1],b=ordered[i];canvas.append(svg('line',{x1:x(ticks.indexOf(a.run)),y1:y(a.value),x2:x(ticks.indexOf(b.run)),y2:y(b.value),stroke:c,'stroke-width':2}));}for(const p of ordered){const dot=svg('circle',{cx:x(ticks.indexOf(p.run)),cy:y(p.value),r:4,fill:c});dot.append(svg('title',{},`${key}\n${p.run}\n${p.value.toFixed(6)}×; n=${p.n}`));canvas.append(dot);}const label=document.createElement('span');label.textContent=key;label.style.color=c;$id('legend').append(label);}}
for(const id of ['metric','view','scope','group','common','run-limit'])$id(id).onchange=render;
window.addEventListener('resize',()=>{if($id('view').value==='timeline')render();});render();
</script></main></body></html>"""


def write_outputs(rows: list[Row], coverage: str, output: Path) -> dict[str, int]:
    output.mkdir(parents=True, exist_ok=True)
    dictionaries = [asdict(r) for r in rows]
    encoded = json.dumps(
        dictionaries, separators=(",", ":"), ensure_ascii=False, allow_nan=False
    ).encode()
    (output / "ratios.json").write_bytes(encoded)
    if len(encoded) > 10_000_000:
        (output / "ratios.json.gz").write_bytes(gzip.compress(encoded, mtime=0))
    with (output / "ratios.csv").open("w", newline="") as stream:
        writer = csv.DictWriter(stream, fieldnames=list(Row.__dataclass_fields__))
        writer.writeheader()
        writer.writerows(dictionaries)
    embedded = encoded
    note = "All rows embedded."
    if len(encoded) > 15_000_000:
        embedded = json.dumps(
            [r for r in dictionaries if r["function"] is None],
            separators=(",", ":"),
            ensure_ascii=False,
        ).encode()
        note = (
            "Page embeds workload totals only; full function rows remain in JSON/CSV."
        )
    page_rows = json.loads(embedded)
    page_columns = [
        k for k in Row.__dataclass_fields__ if k not in {"metadata_source", "flags"}
    ]
    packed = {
        "columns": page_columns,
        "rows": [[r.get(k) for k in page_columns] for r in page_rows],
    }
    text = (
        json.dumps(packed, separators=(",", ":"), ensure_ascii=False)
        .replace("<", "\\u003c")
        .replace("\u2028", "\\u2028")
        .replace("\u2029", "\\u2029")
    )
    html = HTML.replace("__DATA__", text).replace("__EMBED_NOTE__", note)
    if len(html.encode()) > 16_000_000:
        raise ValueError("HTML exceeds 16 MB even after reducing to workload totals")
    (output / "ratio_history.html").write_text(html)
    (output / "coverage.md").write_text(
        coverage + "\n## Embedded page\n\n" + note + "\n"
    )
    family_counts = Counter(r.run.split("/")[0] for r in rows)
    runs: dict[str, list[Row]] = defaultdict(list)
    for row in rows:
        if row.function is None:
            runs[row.run].append(row)
    summary = [
        "# Ratio history delivery",
        "",
        f"Rows: {len(rows):,}. JSON: {len(encoded):,} bytes; gzip: {(output / 'ratios.json.gz').stat().st_size if (output / 'ratios.json.gz').exists() else 0:,} bytes. HTML: {len(html.encode()):,} bytes.",
        "",
        note,
        "",
        "## Rows per run family",
        "",
        "| Family | Rows |",
        "|---|---:|",
    ]
    summary.extend(
        f"| {family} | {count:,} |" for family, count in sorted(family_counts.items())
    )
    summary += [
        "",
        "## Workload-run gaps",
        "",
        "Cycles absent means no usable paired cycle ratio. Mtime means the measurement date is unknown, even though an archive timestamp is available. Full details and skipped formats are in coverage.md.",
        "",
        "| Run | No cycles | Measurement date unknown | Machine unknown |",
        "|---|---|---|---|",
    ]
    for run, rr in sorted(runs.items()):
        no_cycles = not any(r.cycles_ratio is not None for r in rr)
        unknown_date = any(r.date_source.startswith("file mtime") for r in rr)
        unknown_machine = any(r.machine == "unknown" for r in rr)
        if no_cycles or unknown_date or unknown_machine:
            summary.append(
                f"| {run} | {'yes' if no_cycles else ''} | {'yes' if unknown_date else ''} | {'yes' if unknown_machine else ''} |"
            )
    (output / "summary.md").write_text("\n".join(summary) + "\n")
    return {
        "rows": len(rows),
        "json_bytes": len(encoded),
        "html_bytes": len(html.encode()),
    }


def main() -> None:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--root", type=Path, default=Path.home() / "bench_reports_keep")
    parser.add_argument("--output", type=Path)
    parser.add_argument("--log", type=Path, default=Path("doc/benchmark_log.md"))
    args = parser.parse_args()
    root = args.root.absolute()
    output = (args.output or root / "ratio_history").absolute()
    rows, coverage = collect(root, output, args.log)
    print(json.dumps(write_outputs(rows, coverage, output), indent=2))


if __name__ == "__main__":
    main()
