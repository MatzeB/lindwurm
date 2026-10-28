"""Balanced x87 expression pseudos, independent of instruction selection.

A postfix program loads register inputs into the x87 stack, computes without
materializing intermediate extended values, and pops its sole result. Every
pseudo leaves the stack empty. The selector bounds its depth and input demand;
the emitter validates the stack program again when expanding it.
"""

from __future__ import annotations

from collections.abc import Iterable, Sequence
from dataclasses import dataclass, field

from llvm_ir.instructions import Predicate
from mir.mioperation import (
    MIOperandSpec,
    MIOperationName,
    ReadState,
    WriteRegister,
    mioperation_name,
    remapped_operand_index,
)
from mir.register import RegisterClass
from x86.fp80 import COMPARE, ScratchProperties
from x86.gen.registers import CLS_GR32, CLS_GR64, CLS_VR128, R_EFLAGS
from x86.operands import AddressOperand


@dataclass(slots=True, unsafe_hash=True)
class ExpressionProgram:
    code: str = ""

    def operand_indices(self) -> Iterable[int]:
        for word in self.code.split():
            if ":" in word:
                yield int(word.split(":", 1)[1])

    def operand_classes(self) -> Iterable[tuple[int, RegisterClass]]:
        for word in self.code.split():
            if ":" in word:
                kind, index = word.split(":", 1)
                cls = (
                    CLS_GR32
                    if kind == "s32"
                    else CLS_GR64
                    if kind == "s64"
                    else CLS_VR128
                )
                yield int(index), cls

    def remap_operands(self, mapping: Sequence[int | None]) -> None:
        words = []
        for word in self.code.split():
            if ":" in word:
                kind, index = word.split(":", 1)
                word = f"{kind}:{remapped_operand_index(mapping, int(index))}"
            words.append(word)
        self.code = " ".join(words)


@dataclass(slots=True, frozen=True)
class ExpressionProgramSpec(MIOperandSpec):
    pass


@dataclass(slots=True, unsafe_hash=True)
class ExpressionProperties(ScratchProperties):
    program: ExpressionProgram = field(default_factory=ExpressionProgram)


OPCODES: dict[str, MIOperationName] = {
    kind: mioperation_name(
        f"X87_EXPR{kind}",
        "",
        ExpressionProperties,
        (),
        namespace="x86",
        text_name=f"X87_EXPR{kind}",
        OP_state=ReadState(None, 0),
        OP_a=AddressOperand("a", 128),
        OP_b=AddressOperand("b", 128),
        OP_cw=AddressOperand("cw", 16),
        OP_trunc_cw=AddressOperand("trunc_cw", 16),
        OP_program=ExpressionProgramSpec("program"),
        RES_dst=WriteRegister("dst", 0, cls),
        RES_EFLAGS=WriteRegister(None, 1, R_EFLAGS),
    )
    for kind, cls in (("80", CLS_VR128), ("32", CLS_GR32), ("64", CLS_GR64))
}


def assembly(program: ExpressionProgram) -> str:
    """An assembly template whose input numbers are MIR operand indices.

    Inputs and private scratch addresses are substituted by the emitter.
    Integer-result programs have one terminal truncating conversion; fcmp
    materializes the same ordered/unordered boolean as the standalone pseudo.
    """
    code: list[str] = []
    sources: list[str | None] = []
    depth = 0
    finished = False
    for word in program.code.split():
        if finished:
            raise ValueError("x87 expression continues after its result")
        if ":" in word:
            kind, number = word.split(":", 1)
            if not number.isdecimal() or int(number) < 1:
                raise ValueError(f"Invalid x87 expression input: {word}")
            if word in sources:
                code.append(f"fld\t%st({sources.index(word)})")
            elif kind in ("f80", "f64", "f32"):
                suffix = {"f80": "t", "f64": "l", "f32": "s"}[kind]
                code.extend((f"movups\t$input{number}, $a", f"fld{suffix}\t$a"))
            elif kind in ("s32", "s64"):
                move, suffix = ("l", "l") if kind == "s32" else ("q", "ll")
                code.extend((f"mov{move}\t$input{number}, $a", f"fild{suffix}\t$a"))
            else:
                raise ValueError(f"Invalid x87 expression input kind: {kind}")
            sources.insert(0, word)
            depth += 1
        elif word in ("add", "sub", "mul", "div"):
            if depth < 2:
                raise ValueError("x87 expression binary stack underflow")
            code.append(f"f{word}p\t%st, %st(1)")
            sources[:2] = [None]
            depth -= 1
        elif word == "neg":
            if depth < 1:
                raise ValueError("x87 expression unary stack underflow")
            code.append("fchs")
            sources[0] = None
        elif word.startswith("cmp."):
            if depth != 2:
                raise ValueError("x87 expression comparison needs two values")
            predicate = Predicate[word.removeprefix("cmp.")]
            # Reuse the standalone predicate's boolean materialization,
            # after its two already-loaded x87 operands.
            template = COMPARE[predicate].asmstring
            start = template.index("fucomip")
            code.append(template[start:])
            sources.clear()
            depth = 0
            finished = True
        elif word in ("out80", "outf32", "outf64"):
            if depth != 1:
                raise ValueError("x87 expression result needs one value")
            suffix = {"out80": "t", "outf32": "s", "outf64": "l"}[word]
            code.extend((f"fstp{suffix}\t$b", "movups\t$b, $dst"))
            sources.clear()
            depth = 0
            finished = True
        elif word in ("outi32", "outi64", "outi32t", "outi64t"):
            if depth != 1:
                raise ValueError("x87 expression conversion needs one value")
            truncate = word.endswith("t")
            wide = "64" in word
            suffix, move = ("ll", "q") if wide else ("l", "l")
            if not truncate:
                code.extend(
                    (
                        "fnstcw\t$cw",
                        "fnstcw\t$trunc_cw",
                        "orw\t$3072, $trunc_cw",
                        "fldcw\t$trunc_cw",
                    )
                )
            code.append(f"fist{'t' if truncate else ''}p{suffix}\t$b")
            if not truncate:
                code.append("fldcw\t$cw")
            code.append(f"mov{move}\t$b, $dst")
            sources.clear()
            depth = 0
            finished = True
        else:
            raise ValueError(f"Invalid x87 expression word: {word}")
        if depth > 8:
            raise ValueError("x87 expression exceeds the register stack")
    if not finished or depth:
        raise ValueError("x87 expression has no balanced result")
    return "\n\t".join(code)
