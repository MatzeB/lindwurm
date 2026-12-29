"""Generate the assembly matcher index from LLVM's instructions.json.

Run by ``make generated``, as::

    python -m asm2mir.generate build/instruction_flags.json \
        < build/instructions.json > asm2mir/gen/table.json

The existing x86 generator owns operand semantics; this table only adds syntax,
named ties, and the encoding information needed to disambiguate that syntax.
"""

from __future__ import annotations

import json
import re
import sys
from typing import Any

from llvmtables.instructions import SAME_CONSTRAINT, is_a
from x86.llvmtables.make_instruction_defs import adjust, process_operands

# ${name} is an operand, whereas {att|intel} selects a dialect.
VARIANT = re.compile(r"(?<!\$)\{([^{}]*)\}")
PLACEHOLDER = re.compile(r"\$\{(\w+)\}|\$(\w+)")


def att_template(template: str) -> str:
    return VARIANT.sub(lambda m: m[1].split("|")[0], template)


def generate(data: dict[str, Any], flags: dict[str, list[str]]) -> list[dict[str, Any]]:
    adjust(data, flags)
    records = []
    for name, instance in sorted(data.items()):
        if not is_a(instance, "X86Inst") or instance.get("isPseudo"):
            continue
        predicates = {p["def"] for p in instance.get("Predicates", [])}
        if predicates & {"Not64BitMode", "In16BitMode", "In32BitMode"}:
            continue
        # Baseline scalar encodings only. APX/EVEX variants may use the same
        # spelling while changing effects, e.g. NF suppresses flag definitions.
        if instance.get("OpEnc", {}).get("def") != "EncNormal":
            continue
        # Generic conditional opcodes are codegen-only because LLVM's assembler
        # uses an alias for each condition. Their AsmStrings are still usable.
        conditional = re.fullmatch(r"CMOV(?:16|32|64)(?:rr|rm)|SETCC[rm]", name)
        if (
            instance.get("isCodeGenOnly")
            and name not in {"JCC_1", "JMP_1"}
            and conditional is None
        ):
            continue
        if process_operands(data, instance).unsupported:
            continue
        # The accumulator-only encoding has identical semantics to the general
        # register/immediate encoding. Assembly cannot say which was intended;
        # choose the general MIR opcode whenever our generator supports it.
        accumulator = re.fullmatch(
            r"(ADC|ADD|AND|CMP|OR|SBB|SUB|TEST|XOR)(8|16|32|64)i(8|16|32)", name
        )
        if accumulator:
            stem, width, immediate_width = accumulator.groups()
            general = f"{stem}{width}ri" + (immediate_width if width == "64" else "")
            if (
                general in data
                and not process_operands(data, data[general]).unsupported
            ):
                continue
        template = att_template(instance["AsmString"])
        remainder = PLACEHOLDER.sub("", template)
        if not template or any(c in remainder for c in "${}|\n;"):
            continue
        ties = [
            [match["src"], match["dst"]]
            for match in SAME_CONSTRAINT.finditer(instance.get("Constraints", ""))
        ]
        signed = [
            operand_name
            for operand, operand_name in instance["InOperandList"]["args"]
            if operand["def"] == "i64i32imm"
        ]
        records.append({"name": name, "asm": template, "ties": ties, "signed": signed})
    return records


def main() -> None:
    with open(sys.argv[1], encoding="utf-8") as stream:
        flags = json.load(stream)
    json.dump(generate(json.load(sys.stdin), flags), sys.stdout, indent=2)
    sys.stdout.write("\n")


if __name__ == "__main__":
    main()
