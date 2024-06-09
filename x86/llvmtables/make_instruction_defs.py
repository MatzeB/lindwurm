#!/usr/bin/env python3
from __future__ import annotations

import json
import re
import sys
from sys import stderr
from typing import Any, Iterable

from target.registers import register_classes, registers
from x86.registers import init as x86_registers_init

from .insntable import operandkinds

SKIP = {
    "EH_RETURN",
    "EH_RETURN64",
}


def stringtuple(strings: Iterable[str]) -> str:
    escaped = [repr(s) for s in strings]
    if len(escaped) == 1:
        escaped.append("")
    return f"({', '.join(escaped)})"


def fixups(data: dict[str, Any]) -> None:
    def add_def(opname: str, regname: str) -> None:
        op = data[opname]
        reg = registers[regname]
        defs = op["Defs"]
        assert len(defs) == 0
        defs.append({"def": reg.name, "kind": "def", "printable": reg.name})

    def add_use(opname: str, regname: str) -> None:
        op = data[opname]
        reg = registers[regname]
        uses = op["Uses"]
        assert len(uses) == 0
        uses.append({"def": reg.name, "kind": "def", "printable": reg.name})

    for x in ("DS", "ES", "FS", "GS", "SS", "CS"):
        if x != "CS":
            add_def(f"POP{x}16", x)
            add_def(f"POP{x}32", x)
            if x in ("FS", "GS"):
                add_def(f"POP{x}64", x)
        add_use(f"PUSH{x}16", x)
        add_use(f"PUSH{x}32", x)
        if x in ("FS", "GS"):
            add_use(f"PUSH{x}64", x)

    for op in (
        "ADD_FPrST0",
        "DIVR_FPrST0",
        "DIV_FPrST0",
        "MUL_FPrST0",
        "SUB_FPrST0",
        "SUBR_FPrST0",
        "ADD_FST0r",
        "COMP_FST0r",
        "COM_FST0r",
        "DIVR_FST0r",
        "DIV_FST0r",
        "MUL_FST0r",
        "SUBR_FST0r",
        "SUB_FST0r",
        "ADD_FrST0",
        "DIVR_FrST0",
        "DIV_FrST0",
        "MUL_FrST0",
        "SUBR_FrST0",
        "SUB_FrST0",
        "CMOVBE_F",
        "CMOVB_F",
        "CMOVE_F",
        "CMOVNBE_F",
        "CMOVNB_F",
        "CMOVNE_F",
        "CMOVNP_F",
        "CMOVP_F",
    ):
        x = data[op]
        assert isinstance(x, dict)
        assert len(x["Uses"]) <= 1
        x["Uses"].append({"def": "ST0", "kind": "def", "printable": "ST0"})

    # Add extra entries for pseudos
    for suffix, cls, memcls in (
        ("ss", "FR32", "f32mem"),
        ("sd", "FR64", "f64mem"),
        ("ps", "VR128", "f128mem"),
        ("pd", "VR128", "f128mem"),
    ):
        mnemonics = []
        for cond in (
            "eq",
            "lt",
            "le",
            "unord",
            "neq",
            "nlt",
            "nle",
            "ord",
            "eq_u",
            "nge",
            "ngt",
            "false",
            "neq_oq",
            "ge",
            "gt",
            "true",
            "eq_os",
            "lt_oq",
            "le_oq",
            "unord_s",
            "neq_us",
            "nlt_uq",
            "nle_uq",
            "ord_s",
            "eq_us",
            "nge_uq",
            "ngt_uq",
            "false_os",
            "neq_os",
            "ge_oqs",
            "gt_oqs",
            "true_us",
        ):
            mnemonics.append(f"vcmp{cond}{suffix}")

        suffix_up = suffix.upper()
        data[f"VCMPCC{suffix_up}rm"] = {
            "!superclasses": [
                "X86Inst",
            ],
            "AllNames": mnemonics,
            "AsmString": (
                "{mnemonics[0]}\t{$src2, $src1, $dst|$dst, $src1, $src2}"
            ),
            "InOperandList": {
                "args": [
                    [{"def": cls, "kind": "def", "printable": cls}, "src1"],
                    [
                        {"def": memcls, "kind": "def", "printable": memcls},
                        "src2",
                    ],
                ],
            },
            "OutOperandList": {
                "args": [
                    [{"def": cls, "kind": "def", "printable": cls}, "dst"]
                ],
            },
            "Defs": [],
            "Uses": [{"def": "MXCSR", "kind": "def", "printable": "MXCSR"}],
            "hasVEX_4V": 1,
            "ignoresVEX_L": 1,
            "isCodeGenOnly": 1,
            "mayRaiseFPException": 1,
        }
        data[f"VCMPCC{suffix_up}rr"] = {
            "!superclasses": [
                "X86Inst",
            ],
            "AllNames": mnemonics,
            "AsmString": (
                "{mnemonics[0]}\t{$src2, $src1, $dst|$dst, $src1, $src2}"
            ),
            "InOperandList": {
                "args": [
                    [{"def": cls, "kind": "def", "printable": cls}, "src1"],
                    [{"def": cls, "kind": "def", "printable": cls}, "src2"],
                ],
            },
            "OutOperandList": {
                "args": [
                    [{"def": cls, "kind": "def", "printable": cls}, "dst"]
                ],
            },
            "Defs": [],
            "Uses": [{"def": "MXCSR", "kind": "def", "printable": "MXCSR"}],
            "hasVEX_4V": 1,
            "ignoresVEX_L": 1,
            "isCodeGenOnly": 1,
            "mayRaiseFPException": 1,
        }


def _main() -> None:
    x86_registers_init()

    stderr.write("loading...\n")

    data = json.load(sys.stdin)

    fixups(data)

    stderr.write("writing...\n")
    out = sys.stdout

    out.write(
        """\
# Warning: Autogenerated by make_insndefs.py
from __future__ import annotations

from insntable import *

"""
    )

    curly = re.compile("{(?P<body>[^}]+)}")
    att_intel_switch = re.compile(r"{(?P<att>[^\|\}]*)\|(?P<intel>[^\|\}]*)}")
    same_constraint = re.compile(
        r"^\$(?P<op0>[a-z_][a-z_0-9]*) = \$(?P<op1>[a-z_][a-z_0-9]*)$"
    )

    for key, value in data.items():
        if not isinstance(value, dict):
            continue

        if key in SKIP:
            continue

        superclasses = value.get("!superclasses", ())
        if "X86Inst" not in superclasses:
            continue

        variant = value.get("AsmVariantName", "")
        if variant != "" and variant != "att":
            continue

        asmstring = value.get("AsmString")
        if asmstring is None or asmstring == "" or asmstring.startswith("#"):
            continue

        if value.get("isPseudo", False):
            stderr.write(f"ignoring {key}: pseudo / codegenonly\n")
            continue

        # Example: "add{q}\t{$src2, $src1|$src1, $src2}",
        splits = asmstring.split("\t")
        if len(splits) > 2:
            stderr.write(
                f"ignoring {key}: multiple tabs in AsmString {asmstring!r}\n"
            )
            continue

        s0 = splits[0]

        mnemonics = value.get("AllNames")
        if mnemonics is None:
            mnemonics = [s0]

        while True:
            new_mnemonics = []
            for mnem in mnemonics:
                if (m := mnem.find("${cond}")) >= 0:
                    for c in (
                        "a",
                        "ae",
                        "b",
                        "be",
                        "c",
                        "cxz",
                        "e",
                        "g",
                        "ge",
                        "l",
                        "le",
                        "na",
                        "nae",
                        "nb",
                        "nbe",
                        "nc",
                        "ne",
                        "ng",
                        "nge",
                        "nl",
                        "nle",
                        "no",
                        "np",
                        "ns",
                        "nz",
                        "o",
                        "p",
                        "s",
                        "z",
                    ):
                        mnemonic = mnem[:m] + c + mnem[m + len("${cond}") :]
                        new_mnemonics.append(mnemonic)
                    continue
                if m := att_intel_switch.search(mnem):
                    att = m.group("att")
                    mnemonic = mnem[: m.start()] + att + mnem[m.end() :]
                    new_mnemonics.append(mnemonic)
                    continue
                if m := curly.search(mnem):
                    body = m.group("body")
                    new_mnemonics += (
                        mnem[: m.start()] + mnem[m.end() :],
                        mnem[: m.start()] + body + mnem[m.end() :],
                    )
                    continue
                new_mnemonics.append(mnem)
            if new_mnemonics == mnemonics:
                break
            mnemonics = new_mnemonics

        bad = False
        same_constraints = {}
        constraints = value.get("Constraints", "")
        for constraint in constraints.split(","):
            constraint = constraint.strip()
            if not constraint:
                continue
            if m := same_constraint.match(constraint):
                op0 = m.group("op0")
                op1 = m.group("op1")
                same_constraints[op1] = op0
                same_constraints[op0] = op1
            elif constraint.startswith("@earlyclobber "):
                pass  # ignore early clobber constraints for now
            else:
                stderr.write(
                    f"ignoring {key}: unknown constraint: {constraint}\n"
                )
                bad = True

        operands: list[str] = []
        opmap: dict[str, int] = {}

        in_operand_list = value.get("InOperandList", {}).get("args", ())
        for entry, name in in_operand_list:
            defstr = entry.get("def", "<missing def>")
            if defstr in register_classes:
                operand = f"regopread({defstr})"
            elif defstr in operandkinds:
                operand = defstr
            else:
                stderr.write(f"Unknown def '{defstr}'\n")
                bad = True
                continue
            opmap[name] = len(operands)
            operands.append(operand)

        out_operand_list = value.get("OutOperandList", {}).get("args", ())
        for entry, name in out_operand_list:
            defstr = entry.get("def", "<missing def>")
            if defstr in register_classes:
                same = same_constraints.get(name)
                if same is not None:
                    other_idx = opmap.get(same)
                    if other_idx is None:
                        stderr.write("Invalid same constraint\n")
                        bad = True
                    else:
                        operand = f"regopsame({other_idx}, writes=True)"
                        opmap[name] = other_idx
                else:
                    operand = f"regopwrite({defstr})"
                    opmap[name] = len(operands)
            else:
                stderr.write(f"Unknown def '{defstr}'\n")
                bad = True
                continue
            operands.append(operand)

        defs = value.get("Defs", ())
        fixed_regmap = {}
        for entry in defs:
            defstr = entry.get("def", "<missing def>")
            if defstr in register_classes:
                operand = f"regopwrite({defstr})"
            elif defstr in registers:
                register = registers[defstr]
                # regclass = register.natural_class.name  # TODO: sketchy
                operand = f"regopwrite(fixed_register={defstr})"
                fixed_regmap[register.asmname] = len(operands)
            else:
                stderr.write(f"Unknown def '{defstr}'\n")
                bad = True
                continue
            operands.append(operand)

        uses = value.get("Uses", ())
        for entry in uses:
            defstr = entry.get("def", "<missing def>")
            if defstr in register_classes:
                operand = f"regopread({defstr})"
            elif defstr in registers:
                register = registers[defstr]
                # regclass = register.natural_class.name  # TODO: sketchy
                operand = f"regopread(fixed_register={defstr})"
                fixed_regmap[register.asmname] = len(operands)
            else:
                stderr.write(f"Unknown def '{defstr}'\n")
                bad = True
                continue
            operands.append(operand)

        parse = []

        if len(splits) > 1:
            s1 = splits[1]

            while True:
                if m := att_intel_switch.search(s1):
                    s1 = s1[: m.start()] + m.group("att") + s1[m.end() :]
                    continue
                break

            s1 = s1.replace(" ", "")
            ops = s1.split(",")
            for op in ops:
                if op.startswith("{*}"):
                    # ignore star for now...
                    op = op[3:]

                if op[0] == "$":
                    operand_idx = opmap.get(op[1:])
                    if operand_idx is None:
                        stderr.write(f"Error: Reference to unknown op '{op}'\n")
                        bad = True
                        break
                    parse.append(operand_idx)
                elif op[0] == "%":
                    regname = op[1:]
                    operand_idx = fixed_regmap.get(regname)
                    if operand_idx is None:
                        stderr.write(f"regmap: {fixed_regmap}\n")
                        stderr.write(
                            "Error: "
                            f"Reference to unexpected fixed register '{op}'\n"
                        )
                        bad = True
                        break
                    parse.append(operand_idx)
                else:
                    stderr.write(f"Error: Unexpected op '{op}'\n")
                    bad = True
                    break

        if bad:
            stderr.write(f"Skipping. key: {key} AsmString: {asmstring}\n")
            continue

        attributes = []

        for attr, py_name in (
            ("isCall", "is_call"),
            ("isCompare", "is_compare"),
            ("isReturn", "is_return"),
            ("isTerminator", "is_terminator"),
            ("isBranch", "is_branch"),
            ("isIndirectBranhc", "is_indirect_branch"),
            ("mayLoad", "may_load"),
            ("mayStore", "may_store"),
            ("hasSideEffects", "has_side_effects"),
        ):
            if value.get(attr, False):
                attributes.append(py_name)

        out.write(f"i({stringtuple(mnemonics)}, (")
        if not attributes:
            out.write("), (")
        else:
            out.write("\n")
            for attribute in attributes:
                out.write(f"    {attribute},\n")
            out.write("    ), (")

        if not operands:
            out.write("), (")
        else:
            out.write("\n")
            for operand in operands:
                out.write(f"    {operand},\n")
            out.write("    ), (")

        for operand_idx in parse:
            out.write(f"{operand_idx:d}, ")
        out.write("))\n")


if __name__ == "__main__":
    _main()
