#!/usr/bin/env python3
"""Emit Rust AArch64 machine descriptions from the pin and LLVM TableGen."""

from __future__ import annotations

import argparse
import re
import sys
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
from tablegen import (
    OperandPool,
    layouts_in_order,
    constraints,
    instruction_flags,
    closure,
    def_name,
    is_a,
    load,
    rust_str,
    rust_units,
)

ROOT = Path(__file__).resolve().parent.parent


def strings(names):
    return "&[" + ", ".join(map(rust_str, names)) + "]"


def features(data):
    edges = {
        n: [def_name(v) for v in r["Implies"]]
        for n, r in sorted(data.items())
        if is_a(r, "SubtargetFeature")
    }
    closed = {}
    implies = {}
    for name in edges:
        implies[data[name]["Name"]] = [
            data[k]["Name"] for k in sorted(closure(name, edges, closed))
        ]
    defaults = {}
    for cpu in sorted(
        (r for r in data.values() if is_a(r, "Processor")), key=lambda r: r["Name"]
    ):
        own = {def_name(v) for v in cpu["Features"]}
        keys = own.union(*(closed[k] for k in own))
        defaults[cpu["Name"]] = [data[k]["Name"] for k in sorted(keys)]
    for table, rows in (("IMPLIES", implies), ("CPU_FEATURES", defaults)):
        yield f"pub static {table}: &[FeatureSet] = &["
        for name, members in rows.items():
            yield f"    FeatureSet {{ name: {rust_str(name)}, features: {strings(members)} }},"
        yield "];"


def dwarf_number(data, record):
    while record.get("DwarfAlias"):
        record = data[def_name(record["DwarfAlias"])]
    numbers = record.get("DwarfNumbers")
    return f"Some({numbers[0]})" if numbers and numbers[0] >= 0 else "None"


def registers(data):
    from aarch64.gen import registers as r
    from aarch64.llvmtables.make_register_defs import CLASSES

    regs = [v for k, v in vars(r).items() if k.startswith("R_")]
    units = r.REGISTER_UNITS
    limbs = (len(units) + 63) // 64
    yield f"pub const UNIT_LIMBS: usize = {limbs};"
    yield f"pub const UNIT_COUNT: usize = {len(units)};"
    yield f"pub const REGISTER_COUNT: usize = {len(regs)};"
    yield f"pub const CLASS_COUNT: usize = {len(CLASSES)};"
    yield f"pub const UNIT_NAMES: &[&str] = {strings(units)};"
    yield f"pub const SUBREG_INDEX_NAMES: &[&str] = {strings(x.name for x in r.AArch64SubReg)};"
    for i, x in enumerate(r.AArch64SubReg):
        yield f"pub const {x.name}: SubRegIndex = SubRegIndex({i});"
    for i, reg in enumerate(regs):
        yield f"pub const R_{reg.name}: Register = Register({i});"
    yield f"pub const FP_UNITS: RegisterUnits = {rust_units(r.FP_UNITS, limbs)};"
    yield (
        "pub const D_REGISTERS: &[Register] = &["
        + ", ".join("R_" + v.name for v in r.D_REGISTERS)
        + "];"
    )
    yield "pub static REGISTERS: &[RegisterInfo] = &["
    for reg in regs:
        rec = data[reg.name]
        encoding = sum(bit << i for i, bit in enumerate(rec["HWEncoding"]))
        parts = ", ".join(
            f"({key.name}, R_{child.name})" for key, child in reg.sub_registers.items()
        )
        yield (
            f"    RegisterInfo {{ name: {rust_str(reg.name)}, asm_name: {rust_str(reg.asmname)}, "
            f"units: {rust_units(reg.register_units, limbs)}, sub_registers: &[{parts}], "
            f"encoding: {encoding}, dwarf: {dwarf_number(data, rec)} }},"
        )
    yield "];"
    for i, name in enumerate(CLASSES):
        yield f"pub const CLS_{name}: RegisterClass = RegisterClass({i});"
    yield "pub static CLASSES: &[RegisterClassInfo] = &["
    for name in CLASSES:
        cls = getattr(r, "CLS_" + name)
        members = ", ".join("R_" + m.name for m in cls.members)
        yield (
            f"    RegisterClassInfo {{ name: {rust_str(name)}, units: {rust_units(cls.register_units, limbs)}, "
            f"size_bits: {cls.size_bits}, alignment: {cls.alignment}, allocatable: {str(cls.allocatable).lower()}, members: &[{members}] }},"
        )
    yield "];"


def operand(field):
    from mir.mioperation import ReadRegister, WriteRegister, ReadState, WriteState
    from mir.registers import Register
    from aarch64.operands import (
        ImmediateOperand,
        PageOperand,
        ShiftOperand,
        LogicalImmediateOperand,
    )

    if isinstance(field, (ReadRegister, WriteRegister)):
        target = field.constraint
        constraint = (
            f"Constraint::Register(R_{target.name})"
            if isinstance(target, Register)
            else f"Constraint::Class(CLS_{target.name})"
        )
        if isinstance(field, ReadRegister):
            kind = f"ReadRegister {{ index: {field.operand_index}, constraint: {constraint} }}"
        else:
            tied = "None" if field.tied_to is None else f"Some({field.tied_to})"
            kind = (
                f"WriteRegister {{ index: {field.result_index}, constraint: {constraint}, "
                f"tied_to: {tied}, early_clobber: {str(field.early_clobber).lower()}, omissible: {str(field.omissible).lower()} }}"
            )
    elif isinstance(field, ReadState):
        kind = f"ReadState({field.operand_index})"
    elif isinstance(field, WriteState):
        kind = f"WriteState({field.result_index})"
    elif isinstance(field, ImmediateOperand):
        tag = {
            "ImmediateOperand": "Integer",
            "LowOperand": "Low",
            "ExtendOperand": "Extend",
            "FPImmediateOperand": "Float",
        }[type(field).__name__]
        kind = (
            f"Immediate {{ kind: ImmediateKind::{tag}, bits: {field.bits}, step: {field.step}, "
            f"signed: {str(field.signed).lower()}, minimum: {field.minimum} }}"
        )
    elif isinstance(field, PageOperand):
        kind = "Page"
    elif isinstance(field, ShiftOperand):
        kind = (
            f"Shift {{ width: {field.width}, logical: {str(field.logical).lower()} }}"
        )
    elif isinstance(field, LogicalImmediateOperand):
        kind = f"Logical {{ width: {field.width} }}"
    else:
        raise ValueError(f"Unsupported operand {field}")
    name = "None" if field.name is None else f"Some({rust_str(field.name)})"
    return f"OperandSpec {{ name: {name}, kind: OperandKind::{kind} }}"


def layout(op):
    from dataclasses import fields

    kinds = {
        "int": "Integer",
        "bool": "Boolean",
        "PageReference": "PageReference",
        "int | PageReference": "IntegerOrPage",
    }
    return tuple(
        (f.name, kinds[f.type])
        for f in fields(op.properties_type)
        if f.name != "operand_constraints"
    )


def instructions(data, dump):
    from aarch64.gen import instructions as gen
    from aarch64.instruction_lists import PURE
    from llvmtables.instruction_flags import apply_effects

    info = dump / "AArch64GenInstrInfo.inc"
    flags = instruction_flags(info)
    # SchedClass is the fifth field of MCInstrDesc in the pinned LLVM.
    schedule = {
        m[2]: int(m[1])
        for m in re.finditer(
            r"^\s*\{\s*(?:\d+,\s*){4}(\d+),.*\},\s*// (\w+)\s*$", info.read_text(), re.M
        )
    }
    ops = [op for key, op in vars(gen).items() if key.startswith("I_")]
    layouts = layouts_in_order(layout(op) for op in ops)
    pool = OperandPool()
    yield f"pub const INSTRUCTION_COUNT: usize = {len(ops)};"
    for i, op in enumerate(ops):
        yield f"pub const {op.name}: Opcode = Opcode({i});"
    yield "pub static INSTRUCTIONS: &[InstructionInfo] = &["
    for op in ops:
        # Python also models low-lane transfers as a D-register form
        # of the same LLVM instruction.
        base = op.name if op.name in data else op.name.removesuffix("_D")
        rec = data[base]
        apply_effects(base, rec, flags)
        ties, early, unknown = constraints(rec)
        if unknown:
            raise ValueError((op.name, unknown))
        inputs = {
            s.name: s.operand_index
            for s in op.operands_results
            if hasattr(s, "operand_index")
        }
        for spec in op.operands_results:
            if hasattr(spec, "tied_to"):
                tied = inputs[ties[spec.name]] if spec.name in ties else None
                if spec.tied_to != tied or spec.early_clobber != (spec.name in early):
                    raise ValueError(
                        f"{op.name}: inconsistent constraints for {spec.name}"
                    )
        specs = tuple(map(operand, op.operands_results))
        start = pool.intern(specs)
        effects = [
            str(bool(rec[k])).lower() for k in ("mayLoad", "mayStore", "hasSideEffects")
        ]
        yield (
            f"    InstructionInfo {{ name: {rust_str(op.name)}, asm: {rust_str(op.asmstring)}, "
            f"flow: ControlFlow::{op.control_flow.name.title()}, may_load: {effects[0]}, "
            f"may_store: {effects[1]}, side_effects: {effects[2]}, pure: {str(op in PURE).lower()}, "
            f"schedule_class: {schedule[base]}, first: {start}, count: {len(specs)}, layout: {layouts[layout(op)]} }},"
        )
    yield "];"
    yield "static OPERANDS: &[OperandSpec] = &["
    for spec in pool.specs:
        yield f"    {spec},"
    yield "];"
    yield "static PROPERTY_LAYOUTS: &[&[PropertyField]] = &["
    for fields in layouts:
        yield (
            "    &["
            + ", ".join(
                f"PropertyField {{ name: {rust_str(name)}, kind: PropertyKind::{kind} }}"
                for name, kind in fields
            )
            + "],"
        )
    yield "];"


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--python-repo", type=Path, default=ROOT / "python")
    parser.add_argument("--dump", type=Path, default=ROOT / "build/aarch64/gen")
    parser.add_argument("--out", type=Path, default=ROOT / "build/aarch64_tables")
    parser.add_argument(
        "--check-python",
        type=Path,
        metavar="REPO",
        help="Read the existing Rust tables in --out and compare with REPO/aarch64/gen",
    )
    args = parser.parse_args()
    sys.path.insert(0, str((args.check_python or args.python_repo).resolve()))
    data = load(args.dump / "aarch64.json")
    if args.check_python:
        from check_aarch64_tables import check

        check(data, args.dump, args.out)
        return
    args.out.mkdir(parents=True, exist_ok=True)
    for table in (features, registers, instructions):
        lines = [
            "// @generated by scripts/generate_aarch64_tables.py",
            *(table(data, args.dump) if table is instructions else table(data)),
        ]
        (args.out / (table.__name__ + ".rs")).write_text(
            "\n".join(lines) + "\n", encoding="utf-8"
        )


if __name__ == "__main__":
    main()
