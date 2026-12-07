"""Balanced x87 expression pseudos, independent of instruction selection.

A postfix program loads register inputs into the x87 stack, computes without
materializing intermediate extended values, and pops its sole result. Every
pseudo leaves the stack empty. The selector bounds its depth and input demand;
the emitter validates the stack program again when expanding it.
"""

from __future__ import annotations

from collections.abc import Iterable, Mapping, Sequence
from dataclasses import dataclass, field, make_dataclass
from functools import cache

from ir.ir import OperationName
from llvm_ir.instructions import Predicate
from mir.mioperation import (
    MIOperandSpec,
    MIOperationName,
    ReadRegister,
    ReadState,
    WriteRegister,
    mioperation_name,
    remapped_operand_index,
)
from mir.registers import RegisterClass
from x86.fp80 import COMPARE, ScratchProperties, unsigned64_result
from x86.gen.registers import CLS_GR32, CLS_GR64, CLS_VR128, R_EFLAGS
from x86.operands import AddressOperand, AddressProperties

_DIRECT_LOAD_BITS = {"s": 32, "l": 64, "t": 80}
_DIRECT_LOADS = (*_DIRECT_LOAD_BITS, "z", "1")
_DIRECT_SUFFIX = "__DIRECT"


def input_class(kind: str) -> RegisterClass:
    if kind == "s32":
        return CLS_GR32
    if kind in ("s64", "u64"):
        return CLS_GR64
    return CLS_VR128


@dataclass(slots=True, unsafe_hash=True)
class ExpressionProgram:
    code: str = ""

    def operand_indices(self) -> Iterable[int]:
        for word in self.code.split():
            if ":" in word and not word.startswith("fld"):
                yield int(word.split(":", 1)[1])

    def operand_classes(self) -> Iterable[tuple[int, RegisterClass]]:
        for word in self.code.split():
            if ":" in word and not word.startswith("fld"):
                kind, index = word.split(":", 1)
                yield int(index), input_class(kind)

    def remap_operands(self, mapping: Sequence[int | None]) -> None:
        words = []
        for word in self.code.split():
            if ":" in word and not word.startswith("fld"):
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
        None,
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
        # A parity-sensitive comparison may read scratch after writing dst.
        RES_dst=WriteRegister("dst", 0, cls, early_clobber=kind == "32"),
        RES_EFLAGS=WriteRegister(None, 1, R_EFLAGS),
    )
    for kind, cls in (("80", CLS_VR128), ("32", CLS_GR32), ("64", CLS_GR64))
}


@cache
def direct_input_opcode(
    original: MIOperationName, loads: tuple[tuple[int, str], ...]
) -> MIOperationName:
    """Keep input indices stable when register reads become memory reads."""
    name = (
        original.name
        + _DIRECT_SUFFIX
        + "_".join(f"{index}{suffix}" for index, suffix in loads)
    )
    specs = {
        key: spec
        for key, spec in vars(original).items()
        if isinstance(spec, MIOperandSpec)
    }
    fields = [
        ("mem", "AddressProperties", field(default_factory=AddressProperties))
        for spec in specs.values()
        if isinstance(spec, AddressOperand) and spec.name == "mem"
    ]
    for index, suffix in loads:
        for key, spec in specs.items():
            if isinstance(spec, ReadRegister) and spec.operand_index == index:
                specs[key] = ReadState(None, index)
                break
        else:
            # Expression operands were already variadic.
            specs[f"OP_dependency{index}"] = ReadState(None, index)
        if suffix in _DIRECT_LOAD_BITS:
            address = f"fp80_in{index}"
            specs[f"OP_{address}"] = AddressOperand(address, _DIRECT_LOAD_BITS[suffix])
            fields.append(
                (address, "AddressProperties", field(default_factory=AddressProperties))
            )
    specs["OP_program"] = ExpressionProgramSpec("program")
    properties_type = make_dataclass(
        name + "Properties",
        fields,
        bases=(ExpressionProperties,),
        slots=True,
        unsafe_hash=True,
    )
    return mioperation_name(
        name,
        None,
        properties_type,
        tuple(original.traits),
        namespace="x86",
        text_name=name,
        **specs,
    )


def lookup_direct_input(
    name: str, opcodes: Mapping[str, OperationName]
) -> MIOperationName | None:
    original, separator, layout = name.partition(_DIRECT_SUFFIX)
    if not separator:
        return None
    opcode = opcodes.get(original)
    if not isinstance(opcode, MIOperationName) or not issubclass(
        opcode.properties_type, ScratchProperties
    ):
        return None
    words = layout.split("_")
    if any(
        len(word) != 2 or word[0] not in "12345678" or word[1] not in _DIRECT_LOADS
        for word in words
    ):
        return None
    loads = tuple((int(word[0]), word[1]) for word in words)
    if tuple(sorted({index for index, _ in loads})) != tuple(
        index for index, _ in loads
    ):
        return None
    return direct_input_opcode(opcode, loads)


def assembly(
    program: ExpressionProgram,
    resident: str | None = None,
    *,
    keep_result: bool = False,
    consume_resident: bool = False,
    materialize: bool = True,
    spill_input: str | None = None,
    xmm_reads: set[int] | None = None,
) -> str:
    """An assembly template whose input numbers are MIR operand indices.

    Inputs and private scratch addresses are substituted by the emitter.
    Record the actual XMM reads when requested. Consuming a resident on its
    first use may still leave a later read of the same input in the program.
    Integer-result programs have one terminal truncating conversion; fcmp
    materializes the same ordered/unordered boolean as the standalone pseudo.
    """
    code: list[str] = []
    consume = consume_resident
    if consume and (resident is None or program.code.split()[0] != resident):
        raise ValueError("A consumed resident must be the first expression input")
    sources: list[str | None] = [] if resident is None or consume else [resident]
    base = len(sources)
    depth = base
    finished = False
    for word in program.code.split():
        if finished:
            raise ValueError("x87 expression continues after its result")
        if ":" in word:
            kind, number = word.split(":", 1)
            if not number.isdecimal() or int(number) < 1:
                raise ValueError(f"Invalid x87 expression input: {word}")
            if consume:
                consume = False
            elif word in sources:
                code.append(f"fld\t%st({sources.index(word)})")
            elif word == spill_input:
                if kind != "f80":
                    raise ValueError("Only extended inputs may use the x87 spill")
                code.append("fldt\t$b")
            elif kind in ("flds", "fldl", "fldt"):
                code.append(f"{kind}\t$fp80_in{number}")
            elif kind in ("fldz", "fld1"):
                code.append(kind)
            elif kind in ("f80", "f64", "f32"):
                if xmm_reads is not None:
                    xmm_reads.add(int(number))
                suffix = {"f80": "t", "f64": "l", "f32": "s"}[kind]
                code.extend((f"movups\t$input{number}, $a", f"fld{suffix}\t$a"))
            elif kind == "u64":
                # Interpret the input as signed, then add exactly 2**64
                # when the original unsigned value was in the upper half.
                code.extend(
                    (
                        f"movq\t$input{number}, $a",
                        "fildll\t$a",
                        f"testq\t$input{number}, $input{number}",
                        "jns\t1f",
                        "movl\t$1602224128, $a",
                        "fadds\t$a",
                        "1:",
                    )
                )
            elif kind in ("s32", "s64"):
                move, suffix = ("l", "l") if kind == "s32" else ("q", "ll")
                code.extend((f"mov{move}\t$input{number}, $a", f"fild{suffix}\t$a"))
            else:
                raise ValueError(f"Invalid x87 expression input kind: {kind}")
            sources.insert(0, word)
            depth += 1
        elif word == "mem80":
            code.append("fldt\t$mem")
            sources.insert(0, None)
            depth += 1
        elif word == "outst0":
            if depth != 1 or base or resident is not None:
                raise ValueError("An x87 ABI result needs a single resident value")
            depth = 0  # Ownership of ST0 passes to the surrounding ABI code.
            finished = True
        elif word == "outmem80":
            if depth != base + 1 or keep_result:
                raise ValueError("x87 memory store needs one value")
            code.append("fstpt\t$mem")
            depth = base
            finished = True
        elif word in ("add", "sub", "mul", "div", "subr", "divr"):
            if depth < base + 2:
                raise ValueError("x87 expression binary stack underflow")
            code.append(f"f{word}p\t%st, %st(1)")
            sources[:2] = [None]
            depth -= 1
        elif word in ("neg", "sqrt"):
            if depth < base + 1:
                raise ValueError("x87 expression unary stack underflow")
            code.append("fchs" if word == "neg" else "fsqrt")
            sources[0] = None
        elif word.startswith("cmp."):
            if depth != base + 2:
                raise ValueError("x87 expression comparison needs two values")
            predicate = Predicate[word.removeprefix("cmp.")]
            # Reuse the standalone predicate's boolean materialization,
            # after its two already-loaded x87 operands.
            template = COMPARE[predicate].asmstring
            assert template is not None
            start = template.index("fucomip")
            code.append(template[start:])
            sources[:] = sources[-base:] if base else []
            depth = base
            finished = True
        elif word in ("out80", "outf32", "outf64"):
            if depth != base + 1:
                raise ValueError("x87 expression result needs one value")
            suffix = {"out80": "t", "outf32": "s", "outf64": "l"}[word]
            if keep_result:
                if word != "out80":
                    raise ValueError("Only extended results may remain resident")
                if base:
                    code.append("fstp\t%st(1)")
                if materialize:
                    code.append("fld\t%st(0)")
            if not keep_result or materialize:
                code.append(f"fstp{suffix}\t$b")
            if materialize:
                move = {"t": "ups", "s": "ss", "l": "sd"}[suffix]
                code.append(f"mov{move}\t$b, $dst")
            elif word != "out80":
                raise ValueError("Only extended results may omit the register copy")
            sources[:] = sources[-base:] if base else []
            depth = base
            finished = True
        elif word in ("outui64", "outui64t"):
            if depth != base + 1 or depth + 2 > 8:
                raise ValueError(
                    "x87 unsigned conversion needs one value and two temporaries"
                )
            code.append(unsigned64_result(word.endswith("t")))
            depth = base
            finished = True
        elif word in ("outi32", "outi64", "outi32t", "outi64t"):
            if depth != base + 1:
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
            sources[:] = sources[-base:] if base else []
            depth = base
            finished = True
        else:
            raise ValueError(f"Invalid x87 expression word: {word}")
        if depth > 8:
            raise ValueError("x87 expression exceeds the register stack")
    if not finished or depth != base:
        raise ValueError("x87 expression has no balanced result")
    return "\n\t".join(code)
