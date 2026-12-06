"""Extended-precision pseudo-instruction definitions for selection and MIR parsing.

The balanced x87 sequences use private frame scratch memory and hold their SSA
values in XMM registers. Selection lives in x86/isel/_isel_fp80.py; importing opcode
definitions does not import the selector.
"""

from __future__ import annotations

from dataclasses import dataclass, field

from ir.ir import OperationName
from isel import generic_ops
from llvm_ir.instructions import Predicate
from llvm_ir.types import typ_double, typ_float
from mir.mioperation import (
    ControlFlowShape,
    MIOperandSpec,
    MIOperationName,
    MIOperationProperties,
    ReadRegister,
    ReadState,
    WriteRegister,
    WriteState,
    mioperation_name,
)
from mir.registers import RegisterClass
from x86.frozendict_compat import frozendict
from x86.gen.instructions import X87_ABI_NAMES
from x86.gen.registers import CLS_GR32, CLS_GR64, CLS_VR128, R_EFLAGS, R_ST0, R_ST1
from x86.operands import AddressOperand, AddressProperties
from x86.traits import MAY_LOAD, MAY_STORE


@dataclass(slots=True, unsafe_hash=True)
class ScratchProperties(MIOperationProperties):
    a: AddressProperties = field(default_factory=AddressProperties)
    b: AddressProperties = field(default_factory=AddressProperties)
    cw: AddressProperties = field(default_factory=AddressProperties)
    trunc_cw: AddressProperties = field(default_factory=AddressProperties)


def _opcode(
    name: str,
    assembly: str,
    source: RegisterClass = CLS_VR128,
    destination: RegisterClass = CLS_VR128,
    *,
    binary: bool = False,
    flags: bool = False,
    early_dst: bool = False,
) -> MIOperationName:
    specs: dict[str, MIOperandSpec] = {
        "OP_state": ReadState(None, 0),
        "OP_src1": ReadRegister("src1", 1, source),
        "OP_a": AddressOperand("a", 128),
        "OP_b": AddressOperand("b", 128),
        "OP_cw": AddressOperand("cw", 16),
        "OP_trunc_cw": AddressOperand("trunc_cw", 16),
    }
    if binary:
        specs["OP_src2"] = ReadRegister("src2", 2, CLS_VR128)
    specs["RES_dst"] = WriteRegister("dst", 0, destination, early_clobber=early_dst)
    if flags:
        specs["RES_EFLAGS"] = WriteRegister(None, 1, R_EFLAGS)
    return mioperation_name(
        name,
        assembly,
        ScratchProperties,
        (),
        namespace="x86",
        text_name=name,
        control_flow=ControlFlowShape.NONE,
        **specs,
    )


BINARY: dict[OperationName, MIOperationName] = {
    kind: _opcode(
        f"X87_{mnemonic.upper()}80",
        (
            "movups\t$src1, $a\n\tmovups\t$src2, $b\n\tfldt\t$b\n\tfldt\t$a\n"
            f"\t{mnemonic}\t%st(1), %st\n\tfstp\t%st(1)\n\tfstpt\t$a\n"
            "\tmovups\t$a, $dst"
        ),
        binary=True,
    )
    for kind, mnemonic in (
        (generic_ops.I_FAdd, "fadd"),
        (generic_ops.I_FSub, "fsub"),
        (generic_ops.I_FMul, "fmul"),
        (generic_ops.I_FDiv, "fdiv"),
    )
}
# Materialize the comparison inside the pseudo. Its private scratch accesses
# pin it to the frame; exported EFLAGS could otherwise require rematerializing
# this state-dependent operation in another block.
COMPARE = {
    pred: _opcode(
        f"X87_CMP80_{pred.name}",
        (
            "movups\t$src1, $a\n\tmovups\t$src2, $b\n\tfldt\t$b\n\tfldt\t$a\n"
            "\tfucomip\t%st(1), %st\n\tfstp\t%st(0)\n"
            f"\tset{condition}\t$a\n\tmovzbl\t$a, $dst"
        )
        + (
            f"\n\tmovl\t$0, $b\n\tset{parity}\t$b\n\t{combine}l\t$b, $dst"
            if parity
            else ""
        ),
        destination=CLS_GR32,
        binary=True,
        flags=True,
        early_dst=bool(parity),
    )
    for pred, condition, parity, combine in (
        (Predicate.OEQ, "e", "np", "and"),
        (Predicate.UNE, "ne", "p", "or"),
        (Predicate.UEQ, "e", "", ""),
        (Predicate.ONE, "ne", "", ""),
        (Predicate.OGT, "a", "", ""),
        (Predicate.OLT, "a", "", ""),
        (Predicate.OGE, "ae", "", ""),
        (Predicate.OLE, "ae", "", ""),
        (Predicate.ULT, "b", "", ""),
        (Predicate.UGT, "b", "", ""),
        (Predicate.ULE, "be", "", ""),
        (Predicate.UGE, "be", "", ""),
        (Predicate.ORD, "np", "", ""),
        (Predicate.UNO, "p", "", ""),
    )
}
EXTEND = {
    typ: _opcode(
        f"X87_EXT{bits}80",
        f"movups\t$src1, $a\n\tfld{suffix}\t$a\n\tfstpt\t$b\n\tmovups\t$b, $dst",
    )
    for typ, bits, suffix in ((typ_float, 32, "s"), (typ_double, 64, "l"))
}
TRUNCATE = {
    typ: _opcode(
        f"X87_TRUNC80{bits}",
        f"movups\t$src1, $a\n\tfldt\t$a\n\tfstp{suffix}\t$b\n\tmov{move}\t$b, $dst",
    )
    for typ, bits, suffix, move in (
        (typ_float, 32, "s", "ss"),
        (typ_double, 64, "l", "sd"),
    )
}
FROM_INT = {
    bits: _opcode(
        f"X87_SI{bits}TO80",
        f"mov{move}\t$src1, $a\n\tfild{suffix}\t$a\n\tfstpt\t$b\n\tmovups\t$b, $dst",
        source=cls,
    )
    for bits, cls, move, suffix in ((32, CLS_GR32, "l", "l"), (64, CLS_GR64, "q", "ll"))
}
TO_INT = {
    bits: _opcode(
        f"X87_80TOSI{bits}",
        "movups\t$src1, $a\n\t"
        "fnstcw\t$cw\n\tfnstcw\t$trunc_cw\n\torw\t$3072, $trunc_cw\n\t"
        "fldcw\t$trunc_cw\n\tfldt\t$a\n\t"
        f"fistp{suffix}\t$b\n\tfldcw\t$cw\n\tmov{move}\t$b, $dst",
        destination=cls,
        flags=True,
    )
    for bits, cls, move, suffix in ((32, CLS_GR32, "l", "l"), (64, CLS_GR64, "q", "ll"))
}
TO_INT_TRUNCATE = {
    bits: _opcode(
        f"X87_80TOSI{bits}_TRUNCATE",
        f"movups\t$src1, $a\n\tfldt\t$a\n\tfisttp{suffix}\t$b\n\tmov{move}\t$b, $dst",
        destination=cls,
    )
    for bits, cls, move, suffix in ((32, CLS_GR32, "l", "l"), (64, CLS_GR64, "q", "ll"))
}
FROM_UINT64 = _opcode(
    "X87_UI64TO80",
    "movq\t$src1, $a\n\tfildll\t$a\n\ttestq\t$src1, $src1\n\tjns\t1f\n\t"
    "movl\t$1602224128, $b\n\tfadds\t$b\n1:\n\tfstpt\t$b\n\tmovups\t$b, $dst",
    source=CLS_GR64,
    flags=True,
)


def unsigned64_result(truncate: bool, load: str = "") -> str:
    """Convert the value on ST0, or load it with the supplied instruction."""
    return (
        "movl\t$1593835520, $b\n\t"
        + (
            ""
            if truncate
            else "fnstcw\t$cw\n\tfnstcw\t$trunc_cw\n\torw\t$3072, $trunc_cw\n\t"
            "fldcw\t$trunc_cw\n\t"
        )
        + load
        + "flds\t$b\n\tfxch\t%st(1)\n\t"
        "fucomi\t%st(1), %st\n\tfldz\n\tfcmovnb\t%st(2), %st\n\t"
        "fstp\t%st(2)\n\tfsubp\t%st, %st(1)\n\t"
        + ("fisttpll\t$b\n\t" if truncate else "fistpll\t$b\n\tfldcw\t$cw\n\t")
        + "setae\t$a\n\tmovzbq\t$a, $dst\n\tshlq\t$63, $dst\n\txorq\t$b, $dst"
    )


TO_UINT64 = {
    truncate: _opcode(
        "X87_80TOUI64" + ("_TRUNCATE" if truncate else ""),
        "movups\t$src1, $a\n\t" + unsigned64_result(truncate, "fldt\t$a\n\t"),
        destination=CLS_GR64,
        flags=True,
        early_dst=True,
    )
    for truncate in (False, True)
}


@dataclass(slots=True, unsafe_hash=True)
class MemoryProperties(ScratchProperties):
    mem: AddressProperties = field(default_factory=AddressProperties)


LOAD80 = mioperation_name(
    "X87_LOAD80",
    "fldt\t$mem\n\tfstpt\t$a\n\tmovups\t$a, $dst",
    MemoryProperties,
    (MAY_LOAD,),
    namespace="x86",
    text_name="X87_LOAD80",
    OP_state=ReadState(None, 0),
    OP_src=AddressOperand("mem", 80),
    OP_a=AddressOperand("a", 128),
    OP_b=AddressOperand("b", 128),
    OP_cw=AddressOperand("cw", 16),
    OP_trunc_cw=AddressOperand("trunc_cw", 16),
    RES_state=WriteState(None, 0),
    RES_dst=WriteRegister("dst", 1, CLS_VR128),
)
STORE80 = mioperation_name(
    "X87_STORE80",
    "movups\t$src1, $a\n\tfldt\t$a\n\tfstpt\t$mem",
    MemoryProperties,
    (MAY_STORE,),
    namespace="x86",
    text_name="X87_STORE80",
    OP_state=ReadState(None, 0),
    OP_src=ReadRegister("src1", 1, CLS_VR128),
    OP_dst=AddressOperand("mem", 80),
    OP_a=AddressOperand("a", 128),
    OP_b=AddressOperand("b", 128),
    OP_cw=AddressOperand("cw", 16),
    OP_trunc_cw=AddressOperand("trunc_cw", 16),
    RES_state=WriteState(None, 0),
)


SQRT80 = _opcode(
    "X87_SQRT80",
    "movups\t$src1, $a\n\tfldt\t$a\n\tfsqrt\n\tfstpt\t$b\n\tmovups\t$b, $dst",
)


def _abi_opcode(name: str, kinds: tuple[int, ...], returning: bool) -> MIOperationName:
    specs: dict[str, MIOperandSpec] = {
        "OP_state": ReadState(None, 0),
        "RES_state": WriteState(None, 0),
        "OP_a": AddressOperand("a", 128),
        "OP_b": AddressOperand("b", 128),
        "OP_cw": AddressOperand("cw", 16),
        "OP_trunc_cw": AddressOperand("trunc_cw", 16),
    }
    code: list[str] = []
    for index, (kind, register, address) in enumerate(
        zip(kinds, (R_ST0, R_ST1), ("a", "b"), strict=False), start=1
    ):
        source = CLS_VR128 if returning else register
        destination = register if returning else CLS_VR128
        specs[f"OP_src{index}"] = ReadRegister(f"src{index}", index, source)
        specs[f"RES_dst{index}"] = WriteRegister(f"dst{index}", index, destination)
        suffix = {32: "s", 64: "l", 80: "t"}[kind]
        if returning:
            # Push the last ABI member first, leaving the first in ST0.
            code[:0] = [f"movups\t$src{index}, ${address}", f"fld{suffix}\t${address}"]
        else:
            code.append(f"fstp{suffix}\t${address}")
    if not returning:
        code.extend(
            f"movups\t${address}, $dst{index}"
            for index, address in enumerate(("a", "b")[: len(kinds)], start=1)
        )
    return mioperation_name(
        name,
        "\n\t".join(code),
        ScratchProperties,
        (),
        namespace="x86",
        text_name=name,
        control_flow=ControlFlowShape.NONE,
        **specs,
    )


ABI_TO = frozendict(
    (kinds, _abi_opcode(to_name, kinds, True))
    for kinds, (to_name, _from_name) in X87_ABI_NAMES.items()
)
ABI_FROM = frozendict(
    (kinds, _abi_opcode(from_name, kinds, False))
    for kinds, (_to_name, from_name) in X87_ABI_NAMES.items()
)


OPCODES = (
    *ABI_TO.values(),
    *ABI_FROM.values(),
    SQRT80,
    LOAD80,
    STORE80,
    *BINARY.values(),
    *COMPARE.values(),
    *EXTEND.values(),
    *TRUNCATE.values(),
    *FROM_INT.values(),
    *TO_INT.values(),
    *TO_INT_TRUNCATE.values(),
    FROM_UINT64,
    *TO_UINT64.values(),
)


def expansion_counts(
    template: str, memory_names: tuple[str, ...]
) -> tuple[int, int, int]:
    """Static instructions, memory reads and writes in one expanded pseudo.

    Labels are free. Private scratch accesses count just like explicit
    memory operands. For conditional templates this conservatively includes
    both paths; it is a static expansion cost, not a latency estimate.
    """
    instructions = loads = stores = 0
    for line in template.splitlines():
        line = line.strip()
        if not line or line.endswith(":"):
            continue
        instructions += 1
        parts = line.split(None, 1)
        mnemonic = parts[0]
        operands = parts[1] if len(parts) == 2 else ""
        memory = any(f"${name}" in operands for name in memory_names)
        if not memory:
            continue
        if mnemonic.startswith(("fst", "fist", "fnst", "set")):
            stores += 1
        elif mnemonic.startswith(("fld", "fild", "fadd", "fsub", "fmul", "fdiv")):
            loads += 1
        elif mnemonic.startswith("mov"):
            destination = operands.rsplit(",", 1)[-1].strip()
            if any(destination == f"${name}" for name in memory_names):
                stores += 1
            else:
                loads += 1
        else:
            # Integer operations on control-word or comparison scratch.
            loads += 1
            destination = operands.rsplit(",", 1)[-1].strip()
            stores += any(destination == f"${name}" for name in memory_names)
    return instructions, loads, stores
