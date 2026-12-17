"""Rough byte lengths of emitted x86-64 assembly, for padding decisions.

`estimated_length(text)` sums an estimate for each instruction line of AT&T
assembly as emission writes it, or returns None where the text holds an
alignment directive, whose padding it cannot know. Labels and other
directives take no bytes; a branch to a label defined in the text is short.

The model is deliberately simple: prefixes from the mnemonic and the
registers named, one or two opcode bytes, ModRM, SIB and displacement from
the memory operand, and the immediate. It is used where a wrong estimate
costs only padding that was not needed or a crossing that is not avoided
(line runs in emission, doc/block_layout.md), never where encodings must be
bounded (`x86/loop_alignment.py` does that).

    estimated_length("\tmov\t(%r8), %r9d\n\ttest\t%r9d, %r9d\n") == 6
"""

from __future__ import annotations

import re

# 64-bit general purpose registers, and those needing REX in any width.
_GPR64 = re.compile(r"^r(?:[abcd]x|si|di|bp|sp|\d+)$")
_REX_ANY = re.compile(r"^(?:r\d+[dwb]?|[sd]il|bpl|spl|[xy]mm(?:[89]|1[0-5]))$")
_GPR16 = re.compile(r"^(?:[abcd]x|si|di|bp|sp|r\d+w)$")
_EVEX_REGISTER = re.compile(r"^(?:zmm\d+|k[0-7]|[xy]mm(?:1[6-9]|2\d|3[01]))$")
_REGISTER = re.compile(r"%(\w+)")
_MEMORY = re.compile(r"([^,(\s]*)\((%\w+)?(?:,\s*(%\w+))?(?:,\s*\d)?\)")

# Mnemonic prefixes whose opcodes take the 0x0F escape.
_ESCAPED = (
    "movz",
    "movsb",
    "movsw",
    "cmov",
    "set",
    "bs",
    "bt",
    "xadd",
    "cmpxchg",
    "shld",
    "shrd",
    "nopw",
    "nopl",
    "ud2",
)
# Mnemonics with an F3 prefix and the 0x0F escape.
_F3_ESCAPED = ("tzcnt", "lzcnt", "popcnt")
# General purpose instructions with a VEX prefix (BMI1, BMI2).
_VEX_SCALAR = (
    "andn",
    "bextr",
    "blsi",
    "blsmsk",
    "blsr",
    "bzhi",
    "mulx",
    "pdep",
    "pext",
    "rorx",
    "sarx",
    "shlx",
    "shrx",
)


def _operands(text: str) -> list[str]:
    """Split operands at commas outside parentheses."""
    operands: list[str] = []
    depth = 0
    current = ""
    for character in text:
        if character == "(":
            depth += 1
        elif character == ")":
            depth -= 1
        elif character == "," and depth == 0:
            operands.append(current.strip())
            current = ""
            continue
        current += character
    if current.strip():
        operands.append(current.strip())
    return operands


def _memory_length(operand: str) -> int:
    """SIB and displacement bytes of a memory operand."""
    match = _MEMORY.search(operand)
    if match is None:
        return 5  # An absolute address: SIB and disp32.
    displacement, base, index = match.groups()
    if base == "%rip":
        return 4
    length = 1 if index is not None or base in (None, "%rsp", "%r12") else 0
    if base is None:
        return length + 4
    if not displacement:
        return length + (1 if base in ("%rbp", "%r13") else 0)
    try:
        value = int(displacement, 0)
    except ValueError:
        return length + 4
    return length + (1 if -128 <= value <= 127 else 4)


def _immediate_length(mnemonic: str, operand: str, vector: bool) -> int:
    try:
        value = int(operand[1:], 0)
    except ValueError:
        # A symbol's address fills the field of the instruction.
        value = None
    if value is not None and 1 << 31 <= value < 1 << 32:
        value -= 1 << 32  # A 32-bit immediate written unsigned.
    if mnemonic.startswith("movabs"):
        return 8
    if vector or mnemonic.startswith(("sh", "sa", "ro", "rc", "bt", "enter")):
        return 1
    if mnemonic.endswith("b"):
        return 1
    if mnemonic.startswith(("mov", "test")):
        return 2 if mnemonic.endswith("w") else 4
    if value is None:
        return 2 if mnemonic.endswith("w") else 4
    return 1 if -128 <= value <= 127 else 4


def instruction_length(line: str, labels: set[str]) -> int:
    """The estimated bytes of one instruction line, `labels` those a branch
    reaches with a short displacement."""
    fields = line.split(None, 1)
    mnemonic = fields[0]
    rest = fields[1] if len(fields) > 1 else ""
    length = 0
    while mnemonic in ("lock", "rep", "repe", "repne", "notrack") and rest:
        length += 1
        fields = rest.split(None, 1)
        mnemonic = fields[0]
        rest = fields[1] if len(fields) > 1 else ""
    operands = _operands(rest)
    if mnemonic.startswith("j") and len(operands) == 1 and "*" not in rest:
        target = operands[0]
        if target[:-1].isdigit() and target[-1] in "fb":
            target = target[:-1]  # A local numeric label, `1f` or `1b`.
        short = target in labels
        if mnemonic == "jmp":
            return length + (2 if short else 5)
        return length + (2 if short else 6)
    if mnemonic.startswith("call") and "*" not in rest:
        return length + 5
    if mnemonic.startswith(("ret", "leave", "int3", "cltq", "cqto", "cltd")):
        return length + (2 if mnemonic.startswith(("cltq", "cqto")) else 1)
    if mnemonic.startswith(("push", "pop")) and rest.startswith("%"):
        return length + (2 if _REX_ANY.match(rest[1:].strip()) else 1)
    registers: list[str] = []
    memory: str | None = None
    immediate: str | None = None
    for operand in operands:
        operand = operand.removeprefix("*")
        if re.match(r"^%[c-gs]s:", operand):
            length += 1  # The segment override.
            operand = operand[4:]
            if "(" not in operand:
                memory = operand or "0"
                continue
        if "(" in operand or (not operand.startswith(("%", "$")) and operand):
            memory = operand
        elif operand.startswith("$"):
            immediate = operand
        else:
            registers.extend(_REGISTER.findall(operand))
    in_memory = _REGISTER.findall(memory) if memory is not None else []
    vector = mnemonic.startswith("v") or mnemonic.startswith(_VEX_SCALAR)
    if vector:
        evex = any(_EVEX_REGISTER.match(r) for r in registers + in_memory)
        length += 4 if evex else 3
    else:
        if any(_GPR16.match(r) for r in registers) or (
            mnemonic.endswith("w") and not registers and memory is not None
        ):
            length += 1
        # Indirect calls and jumps take 64-bit registers without REX.W.
        wide = () if mnemonic.startswith(("call", "jmp")) else registers
        if (
            any(_GPR64.match(r) for r in wide)
            or any(_REX_ANY.match(r) for r in registers)
            or any(_REX_ANY.match(r) for r in in_memory)
            or (mnemonic.endswith("q") and not registers and wide is registers)
        ):
            length += 1
        if mnemonic.startswith(_F3_ESCAPED):
            length += 2
        elif mnemonic.startswith(_ESCAPED) or (
            mnemonic.startswith("imul") and len(operands) == 2
        ):
            length += 1
        elif any(r.startswith("xmm") for r in registers):
            length += 2  # A mandatory prefix and the escape of legacy SSE.
    length += 1  # The opcode.
    # MOV of an immediate into a 32-bit register encodes it in the opcode.
    short_move = (
        mnemonic in ("movl", "movw", "movb", "movabsq")
        and immediate is not None
        and memory is None
    )
    if not short_move and (registers or memory is not None):
        length += 1
    if memory is not None:
        length += _memory_length(memory)
    if immediate is not None:
        length += _immediate_length(mnemonic, immediate, vector)
    return length


def estimated_length(text: str) -> int | None:
    """The estimated bytes of the instructions in `text`, None where it holds
    an alignment directive."""
    lines = [line.strip() for line in text.splitlines()]
    labels = {line[:-1] for line in lines if line.endswith(":")}
    total = 0
    for line in lines:
        if not line or line.endswith(":") or line.startswith("#"):
            continue
        if line.startswith("."):
            if line.startswith((".p2align", ".balign", ".align")):
                return None
            continue
        total += instruction_length(line, labels)
    return total
