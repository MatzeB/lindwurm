"""Read ELF-style assembly and recover explicit basic-block successors."""

from __future__ import annotations

import re
from dataclasses import dataclass, field
from typing import TextIO

from ir.ir import TERMINATOR
from mir.mifunction import MIFunction
from target.registers import Register
from x86.gen.instructions import I_JCC_1, I_JMP_1, I_RET64, I_TAILJMPd64
from x86.gen.registers import R_RAX

from .matcher import Instruction, match_instruction
from .operands import SYMBOL, AssemblyError, call_target


@dataclass(slots=True)
class AssemblyBlock:
    labels: list[str] = field(default_factory=list)
    instructions: list[Instruction] = field(default_factory=list)
    successors: list[int] = field(default_factory=list)


@dataclass(slots=True)
class AssemblyFunction:
    name: str
    blocks: list[AssemblyBlock] = field(default_factory=list)


# Only directives known not to emit instructions or data are ignored *inside*
# functions. In particular .byte, .quad, .fill, .org, and .intel_syntax must fail.
IGNORED_DIRECTIVES = {
    ".file",
    ".loc",
    ".globl",
    ".global",
    ".local",
    ".hidden",
    ".protected",
    ".type",
    ".p2align",
    ".align",
    ".balign",
    ".text",
    ".addrsig",
    ".addrsig_sym",
}


def _finish(function: AssemblyFunction, declared: set[str]) -> None:
    blocks = function.blocks
    # Compiler end labels do not describe an executable block.
    if blocks and not blocks[-1].instructions:
        blocks.pop()
    if not blocks:
        raise AssemblyError(f"function {function.name} has no instructions")
    labels = {
        label: index for index, block in enumerate(blocks) for label in block.labels
    }
    for index, block in enumerate(blocks):
        last = block.instructions[-1]
        opcode = last.opcode
        successors = []
        if opcode in (I_JCC_1, I_JMP_1):
            target = last.bindings["dst"]
            if (
                opcode is I_JMP_1
                and isinstance(target, str)
                and target not in labels
                and target in declared
            ):
                last.opcode = opcode = I_TAILJMPd64
                last.bindings["dst"] = call_target(target)
            elif not isinstance(target, str) or target not in labels:
                raise AssemblyError(
                    f"line {last.line}: unknown branch target {target!r}"
                )
            else:
                successors.append(labels[target])
        if opcode is I_JCC_1 or not opcode.has_trait(TERMINATOR):
            if index + 1 == len(blocks):
                raise AssemblyError(f"line {last.line}: function falls through its end")
            successors.append(index + 1)
            if opcode is not I_JCC_1:
                block.instructions.append(Instruction(I_JMP_1, {}, last.line))
        elif (
            opcode is not I_RET64
            and opcode is not I_JMP_1
            and opcode is not I_TAILJMPd64
        ):
            raise AssemblyError(
                f"line {last.line}: unsupported terminator {opcode.name}"
            )
        block.successors = successors
    reachable = {0}
    pending = [0]
    while pending:
        for successor in blocks[pending.pop()].successors:
            if successor not in reachable:
                reachable.add(successor)
                pending.append(successor)
    if len(reachable) != len(blocks):
        raise AssemblyError(
            f"function {function.name} contains unreachable instructions"
        )


def read_assembly(stream: TextIO) -> list[AssemblyFunction]:
    functions: list[AssemblyFunction] = []
    current: AssemblyFunction | None = None
    declared: set[str] = set()
    objects: set[str] = set()
    seen_labels: set[str] = set()
    in_text = True  # Bare snippets need no .text directive.
    for line_number, original in enumerate(stream, 1):
        text = original.split("#", 1)[0].strip()
        if not text:
            continue
        try:
            declaration = re.fullmatch(
                rf"\.type\s+({SYMBOL})\s*,\s*[@%](function|object)", text
            )
            if declaration:
                if declaration[2] == "function":
                    declared.add(declaration[1])
                else:
                    objects.add(declaration[1])
                continue
            label = re.fullmatch(rf"({SYMBOL}):", text)
            if label:
                name = label[1]
                if name in seen_labels:
                    raise AssemblyError(f"duplicate label {name}")
                seen_labels.add(name)
                if name in declared or (
                    current is None
                    and in_text
                    and name not in objects
                    and not name.startswith(".")
                ):
                    current = AssemblyFunction(name)
                    functions.append(current)
                if current is not None:
                    if not current.blocks or current.blocks[-1].instructions:
                        current.blocks.append(AssemblyBlock())
                    current.blocks[-1].labels.append(name)
                continue
            directive = text.split(None, 1)[0]
            if directive in (".size", ".cfi_endproc"):
                if current is not None:
                    current = None
                continue
            if directive.startswith("."):
                if current is not None and not (
                    directive in IGNORED_DIRECTIVES or directive.startswith(".cfi_")
                ):
                    raise AssemblyError(
                        f"unsupported directive inside function: {directive}"
                    )
                if directive in (".intel_syntax", ".code16", ".code32"):
                    raise AssemblyError("only 64-bit AT&T syntax is supported")
                if current is None:
                    if directive in (".text", ".data", ".bss", ".rodata"):
                        in_text = directive == ".text"
                    elif directive == ".section":
                        section = re.fullmatch(
                            r'\.section\s+([^,]+)(?:,\s*"([^"]*)".*)?', text
                        )
                        if section is None:
                            raise AssemblyError("unsupported section directive")
                        name = section[1].strip().strip('"')
                        in_text = (
                            name == ".text"
                            or name.startswith(".text.")
                            or (section[2] is not None and "x" in section[2])
                        )
                continue
            if current is None:
                raise AssemblyError("instruction outside a function")
            block = current.blocks[-1]
            if block.instructions and block.instructions[-1].opcode.has_trait(
                TERMINATOR
            ):
                block = AssemblyBlock()
                current.blocks.append(block)
            block.instructions.append(match_instruction(text, line_number))
        except AssemblyError as error:
            raise AssemblyError(f"line {line_number}: {error}") from error
    # Resolve after reading declarations for later functions as well as earlier
    # ones, including bare function labels from snippets.
    declared.update(function.name for function in functions)
    for function in functions:
        _finish(function, declared)
    return functions


def parse_assembly(
    stream: TextIO, *, return_registers: tuple[Register, ...] = (R_RAX,)
) -> list[MIFunction]:
    """Import functions, assuming SysV callee-saves and the stated return regs.

    Assembly has no type signature. Pass ``return_registers=()`` for void, or
    provide the physical registers holding the result. Entry arguments are
    inferred from registers live at function entry.
    """
    from .ssa import build_ssa

    return [build_ssa(function, return_registers) for function in read_assembly(stream)]
