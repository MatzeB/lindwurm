"""Compare compiled Rust records, including the ranges in shared storage, with
Python's generated records and the LLVM fields which Python does not retain.
"""

import json
import os
import subprocess
import tempfile
from itertools import zip_longest
from pathlib import Path


def llvm_fields(dump):
    # Independent of the generator's parsing of the flags and schedule classes.
    for line in (dump / "AArch64GenInstrInfo.inc").read_text().splitlines():
        row, _, name = line.partition("// ")
        if row.lstrip().startswith("{") and name and row.strip().endswith("},"):
            fields = row.split(",")
            if fields[0].strip().removeprefix("{").strip().isdigit():
                yield name.strip(), (int(fields[4]), row)


def read_rust(tables, ids):
    with tempfile.TemporaryDirectory() as d:
        path = Path(d) / "ids.rs"
        path.write_text(
            "(" + ",".join("&[" + ",".join(names) + "]" for names in ids) + ")"
        )
        (Path(d) / "aarch64_tables").symlink_to(
            tables.resolve(), target_is_directory=True
        )
        reader = Path(__file__).with_name("read_aarch64_tables.rs")
        binary = Path(d) / "reader"
        env = dict(os.environ, OUT_DIR=d, TABLE_IDS=str(path))
        subprocess.run(
            ["rustc", "--edition=2024", reader, "-o", binary], check=True, env=env
        )
        return subprocess.check_output([binary], text=True).splitlines()


def field_value(value):
    if isinstance(value, bool):
        return str(value).lower()
    if value is None:
        return "-1"
    if hasattr(value, "name"):
        return f"{type(value).__name__} {value.name}"
    return str(value)


def reference(data, dump, ids):
    from aarch64.gen import features, registers as r, instructions as gen
    from aarch64.instruction_lists import PURE
    from dataclasses import fields

    for table in (features.IMPLIES, features.CPU_FEATURES):
        for name, items in table.items():
            yield f"{name} {json.dumps(items)}"
    digits = (len(r.REGISTER_UNITS) + 63) // 64 * 16
    yield f"units {json.dumps(r.REGISTER_UNITS)} {r.FP_UNITS:0{digits}x}"
    yield "indices " + json.dumps([s.name for s in r.AArch64SubReg])
    yield "D " + json.dumps([v.name for v in r.D_REGISTERS])
    for key in ids[0]:
        reg = getattr(r, key)
        record = data[reg.name]
        encoding = int("".join(map(str, reversed(record["HWEncoding"]))), 2)
        while alias := record.get("DwarfAlias"):
            record = data[alias["def"]]
        dwarf = (record.get("DwarfNumbers") or [-1])[0]
        parts = "".join(f" {k.name}={v.name}" for k, v in reg.sub_registers.items())
        yield f"{reg.name} {reg.asmname} {reg.register_units:0{digits}x} {encoding} {dwarf}{parts}"
    for key in ids[1]:
        c = getattr(r, key)
        members = json.dumps([v.name for v in c.members])
        yield f"{c.name} {c.size_bits} {c.alignment} {field_value(c.allocatable)} {c.register_units:0{digits}x} {members}"
    descriptions = dict(llvm_fields(dump))
    types = {
        "int": "Integer",
        "bool": "Boolean",
        "PageReference": "PageReference",
        "int | PageReference": "IntegerOrPage",
    }
    for name in ids[2]:
        op = getattr(gen, "I_" + name)
        base = name if name in data else name.removesuffix("_D")
        schedule, row = descriptions[base]
        effects = " ".join(
            field_value(bool(data[base][field]) or "MCID::" + flag in row)
            for field, flag in [
                ("mayLoad", "MayLoad"),
                ("mayStore", "MayStore"),
                ("hasSideEffects", "UnmodeledSideEffects"),
            ]
        )
        traits = {"MI_OPERATION"}
        if op.control_flow.name != "NONE":
            traits.add("TERMINATOR")
        # Calls and explicit clobber masks would require extra traits.
        if {t.name for t in op.traits} != traits:
            raise ValueError(f"{name}: unrepresented traits {op.traits}")
        yield f"{op.name} {json.dumps(op.asmstring)} {op.control_flow.name.title()} {field_value(op in PURE)} {effects} {schedule}"
        for f in fields(op.properties_type):
            if f.name != "operand_constraints":
                yield f"  {f.name} {types[f.type]}"
        for spec in op.operands_results:
            values = "".join(
                " " + field_value(getattr(spec, f.name))
                for f in fields(spec)
                if f.name != "name"
            )
            yield f"  {spec.name or '-'} {type(spec).__name__}{values}"


def check(data, dump, tables):
    from aarch64.gen import features, registers as r, instructions as gen

    ids = (
        [k for k in vars(r) if k.startswith("R_")],
        [k for k in vars(r) if k.startswith("CLS_")],
        [k[2:] for k in vars(gen) if k.startswith("I_")],
    )
    actual = read_rust(tables, ids)
    header = ""
    for expected, got in zip_longest(reference(data, dump, ids), actual):
        if expected and not expected.startswith(" "):
            header = expected.split()[0]
        if got != expected:
            raise SystemExit(f"{header}: Python {expected!r}, Rust {got!r}")
    print(
        f"Matched {len(ids[0])} registers, {len(r.REGISTER_UNITS)} units, {len(ids[1])} classes, "
        f"{len(features.IMPLIES)} features, {len(features.CPU_FEATURES)} CPUs, {len(ids[2])} instructions"
    )
