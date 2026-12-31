"""INLINEASM and its bindings in LLVM operand order.

Each r or m entry reads an ordinary X register, each v entry a V register
(w, x or a named V register). Memory constraints only name a base. Fixed
registers, early writes and ties live in the usual register constraints.
Preserve the ties in MIR text for the reader. A V register prints as vN,
or with the modifier b, h, s, d or q as that view, as llc prints it.
"""

from __future__ import annotations

from collections.abc import Iterable, Mapping, Sequence
from dataclasses import dataclass, field, replace
from enum import Enum
from functools import partial

from asm_emit.format import AssemblyFormat, ObjectFormat, block_address_assembly_label
from ir.ir import TERMINATOR, Block, Operation, OperationName
from isel.inline_asm import expand_template
from llvm_ir.linkage import Linkage
from mir.mioperation import (
    MI_CLOBBERS,
    ControlFlowShape,
    FixedRegisterResult,
    MIOperandSpec,
    MIOperationProperties,
    ReadState,
    RegisterClassOperand,
    RegisterClassResult,
    WriteState,
    mioperation_name,
    operand_constraints,
    remapped_operand_index,
)
from mir.registers import RegisterClass, assigned_register
from mir.symbol import SymbolName
from passes.refusal import RefusedInputError

from .gen import registers as r


class Kind(Enum):
    RESULT = "o"
    INPUT = "r"
    VECTOR = "v"
    MEMORY = "m"
    IMMEDIATE = "i"
    SYMBOL = "s"
    PRIVATE = "p"
    SP = "sp"
    FLAGS = "cc"
    LABEL = "l"


@dataclass(frozen=True, slots=True)
class Binding:
    kind: Kind
    index: int = 0
    symbol: SymbolName | None = None
    tied: int | None = None

    def text(self) -> str:
        if self.kind in (Kind.SP, Kind.FLAGS):
            return self.kind.value
        text = f"{self.kind.value}{self.index}"
        if self.symbol is not None:
            return f"{text}:{self.symbol}"
        return text if self.tied is None else f"{text}:{self.tied}"


def parse_binding(text: str) -> Binding:
    if text in ("sp", "cc"):
        return Binding(Kind(text))
    number, _, detail = text[1:].partition(":")
    kind = Kind(text[:1])
    if kind in (Kind.SYMBOL, Kind.PRIVATE) and detail:
        return Binding(kind, int(number), SymbolName(detail))
    if kind in (Kind.INPUT, Kind.VECTOR) and detail:
        return Binding(kind, int(number), tied=int(detail))
    if detail or kind not in (
        Kind.RESULT,
        Kind.INPUT,
        Kind.VECTOR,
        Kind.MEMORY,
        Kind.IMMEDIATE,
        Kind.LABEL,
    ):
        raise ValueError(f"invalid inline asm operand '{text}'")
    return Binding(kind, int(number))


_READS = (Kind.INPUT, Kind.VECTOR, Kind.MEMORY)


@dataclass(slots=True)
class Bindings:
    entries: tuple[Binding, ...] = ()

    def operand_indices(self) -> Iterable[int]:
        return (b.index for b in self.entries if b.kind in _READS)

    def operand_classes(self) -> Iterable[tuple[int, RegisterClass]]:
        return (
            (b.index, r.CLS_FPR128 if b.kind is Kind.VECTOR else r.CLS_GPR64)
            for b in self.entries
            if b.kind in _READS
        )

    def remap_operands(self, mapping: Sequence[int | None]) -> None:
        self.entries = tuple(
            replace(b, index=remapped_operand_index(mapping, b.index))
            if b.kind in _READS
            else b
            for b in self.entries
        )

    def verify_references(self, operation: Operation) -> Iterable[str]:
        for b in self.entries:
            if b.kind in _READS and not 0 < b.index < len(operation.operands):
                yield "inline asm reads a missing operand"
            if b.kind is Kind.RESULT and not 0 < b.index < len(operation.results):
                yield "inline asm writes a missing result"
            if b.kind is Kind.LABEL and not (
                operation.name is INLINEASM_BR
                and 0 < b.index < len(operation.block.outs)
            ):
                yield "inline asm label has no destination"
            if b.tied is not None and not (
                0 < b.tied < len(operation.results)
                and isinstance(
                    typ := operation.results[b.tied].type,
                    (FixedRegisterResult, RegisterClassResult),
                )
                and typ.tied_to == b.index
            ):
                yield "inline asm tie differs from its register binding"


@dataclass(slots=True, unsafe_hash=True)
class AsmProperties(MIOperationProperties):
    template: str = ""
    asm: Bindings = field(default_factory=Bindings, hash=False)
    clobbers: int = 0

    def symbol_references(self, _name: OperationName) -> Iterable[SymbolName]:
        return (b.symbol for b in self.asm.entries if b.symbol is not None)


INLINEASM = mioperation_name(
    "INLINEASM",
    None,
    AsmProperties,
    (MI_CLOBBERS,),
    namespace="aarch64",
    text_name="INLINEASM",
    OP_state=ReadState(None, 0),
    OP_asm=MIOperandSpec("asm"),
    RES_state=WriteState(None, 0),
)


INLINEASM_BR = mioperation_name(
    "INLINEASM_BR",
    None,
    AsmProperties,
    (MI_CLOBBERS, TERMINATOR),
    namespace="aarch64",
    text_name="INLINEASM_BR",
    control_flow=ControlFlowShape.ASM_GOTO,
    OP_state=ReadState(None, 0),
    OP_asm=MIOperandSpec("asm"),
    RES_state=WriteState(None, 0),
)


def restore_ties(op: Operation) -> None:
    for b in op.props(AsmProperties).asm.entries:
        if b.tied is None:
            continue
        if not 0 < b.index < len(op.operands) or not 0 < b.tied < len(op.results):
            raise ValueError("invalid inline asm tie")
        dst = op.results[b.tied].type
        if not isinstance(dst, (FixedRegisterResult, RegisterClassResult)):
            raise ValueError("inline asm tie requires a register")
        dst.tied_to = b.index
        src = operand_constraints(op)[b.index]
        if isinstance(src, RegisterClassOperand):
            src.tied_to = b.tied


def _operand(
    op: Operation,
    fmt: AssemblyFormat,
    labels: Mapping[Block, str],
    number: int,
    modifier: str | None,
) -> str:
    entries = op.props(AsmProperties).asm.entries
    if number >= len(entries):
        raise RefusedInputError(f"inline asm operand {number} out of range")
    b = entries[number]
    if b.kind is Kind.LABEL and modifier in (None, "l"):
        return labels[op.block.outs[b.index].dest]
    if b.symbol is not None and modifier in (None, "c"):
        symbol = block_address_assembly_label(fmt, b.symbol) or fmt.symbol_name(
            b.symbol, Linkage.PRIVATE if b.kind is Kind.PRIVATE else Linkage.EXTERNAL
        )
        return symbol + (f"{b.index:+d}" if b.index else "")
    if b.kind is Kind.IMMEDIATE:
        if modifier in ("w", "x") and not b.index:
            return modifier + "zr"
        if modifier in (None, "c", "n", "w", "x"):
            return str(-b.index if modifier == "n" else b.index)
    if b.kind in (*_READS, Kind.RESULT, Kind.SP):
        if b.kind is Kind.SP:
            reg = r.R_SP
        else:
            value = (
                op.results[b.index]
                if b.kind is Kind.RESULT
                else op.operands[b.index].value
            )
            reg = assigned_register(value)
            assert reg is not None
        if reg.register_units & r.FP_UNITS:
            # llc's: vN without a modifier, else the view it names.
            if modifier is None or modifier in "bhsdq":
                return f"{modifier or 'v'}{reg.asmname[1:]}"
        elif modifier == "a" or (modifier is None and b.kind is Kind.MEMORY):
            return f"[{reg.asmname}]"
        elif b.kind is not Kind.MEMORY:
            if modifier == "w":
                return reg.sub_registers[r.AArch64SubReg.sub_32].asmname
            if modifier in (None, "x"):
                return reg.asmname
    raise RefusedInputError(
        f"unsupported inline asm operand {number} modifier {modifier}"
    )


def assembly(
    op: Operation, fmt: AssemblyFormat, uid: int, labels: Mapping[Block, str]
) -> str:
    darwin = fmt.object_format is ObjectFormat.MACHO
    template = op.props(AsmProperties).template
    text = expand_template(
        template,
        partial(_operand, op, fmt, labels),
        uid,
        error=RefusedInputError,
        comment=";" if darwin else "//",
        private=fmt.private_label(""),
    )
    start, end = (
        ("; InlineAsm Start", "; InlineAsm End") if darwin else ("//APP", "//NO_APP")
    )
    body = "".join(f"\t{line}\n" for line in text.split("\n") if line)
    return f"\t{start}\n{body}\t{end}\n"
