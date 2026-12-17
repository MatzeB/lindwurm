#!/usr/bin/env python3
from __future__ import annotations

import copy
import json
import re
import sys
from collections.abc import Iterable
from dataclasses import dataclass
from sys import stderr
from typing import Any

from .instruction_groups import write_instruction_groups

type Instance = dict[str, Any]
type RegisterInstance = Instance


def is_a(instance: Instance, classname: str) -> bool:
    return classname in instance.get("!superclasses", ())


def iname(instance: Instance) -> str:
    name = instance["!name"]
    assert isinstance(name, str)
    return name


@dataclass(frozen=True, slots=True)
class Property:
    name: str
    python_type: str
    field_spec: str | None


UNKNOWN_OPS: set[str] = set()


@dataclass(frozen=True, slots=True)
class OperandType:
    constructor: str
    extra_args: str | None
    property_type: str | None
    variable_operands: bool = False


FIELD_SPECS = {
    "AddressProperties": "field(init=False, default_factory=AddressProperties)",
    "NoRexAddress": "field(init=False, default_factory=NoRexAddress)",
    "XMMIndexAddress": "field(init=False, default_factory=XMMIndexAddress)",
    "YMMIndexAddress": "field(init=False, default_factory=YMMIndexAddress)",
    "EVEXXMMIndexAddress": "field(init=False, default_factory=EVEXXMMIndexAddress)",
    "EVEXYMMIndexAddress": "field(init=False, default_factory=EVEXYMMIndexAddress)",
    "ZMMIndexAddress": "field(init=False, default_factory=ZMMIndexAddress)",
}

# Conditional moves keep what the select they come from knew of its
# condition, for the branch cmov conversion may make of them
# (x86/cmov_conversion.py): its probabilities, the moved-in value first,
# whether they are the select's own `!prof` weights, and whether the select
# was `!unpredictable`, which keeps it a move. They are hints,
# printed by name after the operands' fields, and two moves that differ in
# them alone are equal.
SELECT_HINTS = frozenset(("CMOV16rr", "CMOV32rr", "CMOV64rr"))
SELECT_HINT_PROPERTIES = (
    Property(
        "probabilities",
        "tuple[int, ...] | None",
        'field(default=None, compare=False, metadata={"hint": True})',
    ),
    Property(
        "profiled",
        "bool",
        'field(default=False, compare=False, metadata={"hint": True})',
    ),
    Property(
        "unpredictable",
        "bool",
        'field(default=False, compare=False, metadata={"hint": True})',
    ),
)

# A call and a jump to another function may have a pseudo probe
# (mir/pseudo_probe.py), which says nothing about the code and prints
# behind the other fields.
PROBED_CALLS = frozenset(
    (
        "CALL64pcrel32",
        "CALL64m",
        "CALL64r",
        "CALL64pcrel32_INVOKE",
        "CALL64m_INVOKE",
        "CALL64r_INVOKE",
        "TAILJMPd64",
        "TAILJMPm64",
        "TAILJMPr64",
    )
)
PROBE_PROPERTY = Property(
    "pseudo_probe",
    "PseudoProbe | None",
    'field(default=None, compare=False, metadata={"probe": True})',
)

# What an immediate field of the encoding holds: a number, or a symbol's
# address that a relocation fills in. Any of them may, whatever its size
# (R_X86_64_8, _16, _32, _32S and _64); which instructions get one is for
# selection to decide (`_match_symbol_immediate()` of x86/isel).
IMMEDIATE = "int | ConstantAddress"

OPERAND_TYPES = {
    "ccode": OperandType("CCodeOperand", None, "CCODE"),
    # Embedded rounding is bits of the EVEX prefix, no immediate field.
    "AVX512RC": OperandType("ImmediateOperand", "2, rounding=True", "int"),
    "i8imm": OperandType("ImmediateOperand", "8", IMMEDIATE),
    "i16imm": OperandType("ImmediateOperand", "16", IMMEDIATE),
    "i32imm": OperandType("ImmediateOperand", "32", IMMEDIATE),
    "i64imm": OperandType("ImmediateOperand", "64", IMMEDIATE),
    "u8imm": OperandType("ImmediateOperand", "8", IMMEDIATE),
    # An unsigned 8-bit immediate of a 16/32/64-bit instruction: the bit index
    # of `bt` and friends.
    "i16u8imm": OperandType("ImmediateOperand", "8", IMMEDIATE),
    "i32u8imm": OperandType("ImmediateOperand", "8", IMMEDIATE),
    "i64u8imm": OperandType("ImmediateOperand", "8", IMMEDIATE),
    "i64i32imm_brtarget": OperandType("CallTargetOperand", None, "ConstantAddress"),
    "i64i32imm": OperandType("ImmediateOperand", "32", IMMEDIATE),
    "brtarget": OperandType("BranchTargetOperand", "-1", None),
    "brtarget8": OperandType("BranchTargetOperand", "8", None),
    # LLVM 23 names the target of branches with only an 8-bit form (JCXZ,
    # LOOP) this way.
    "i8imm_brtarget": OperandType("BranchTargetOperand", "8", None),
    "brtarget16": OperandType("BranchTargetOperand", "16", None),
    "brtarget32": OperandType("BranchTargetOperand", "32", None),
    "i8mem": OperandType(
        "AddressOperand", "8", "AddressProperties", variable_operands=True
    ),
    # The address of an instruction with a high-byte register operand: no
    # register in it may need a REX prefix.
    "i8mem_NOREX": OperandType(
        "AddressOperand", "8", "NoRexAddress", variable_operands=True
    ),
    "i16mem": OperandType(
        "AddressOperand", "16", "AddressProperties", variable_operands=True
    ),
    "i32mem": OperandType(
        "AddressOperand", "32", "AddressProperties", variable_operands=True
    ),
    "i64mem": OperandType(
        "AddressOperand", "64", "AddressProperties", variable_operands=True
    ),
    "i64mem_TC": OperandType(
        "AddressOperand", "64", "AddressProperties", variable_operands=True
    ),
    "i128mem": OperandType(
        "AddressOperand", "128", "AddressProperties", variable_operands=True
    ),
    "f128mem": OperandType(
        "AddressOperand", "128", "AddressProperties", variable_operands=True
    ),
    "i256mem": OperandType(
        "AddressOperand", "256", "AddressProperties", variable_operands=True
    ),
    "f256mem": OperandType(
        "AddressOperand", "256", "AddressProperties", variable_operands=True
    ),
    "i512mem": OperandType(
        "AddressOperand", "512", "AddressProperties", variable_operands=True
    ),
    "f512mem": OperandType(
        "AddressOperand", "512", "AddressProperties", variable_operands=True
    ),
    "f32mem": OperandType(
        "AddressOperand", "32", "AddressProperties", variable_operands=True
    ),
    "f64mem": OperandType(
        "AddressOperand", "64", "AddressProperties", variable_operands=True
    ),
    "lea64mem": OperandType(
        "AddressOperand", "64", "AddressProperties", variable_operands=True
    ),
    # A 64-bit address whose low 32 bits are the result: LEA64_32r, the
    # three-address form of a 32-bit add.
    "lea64_32mem": OperandType(
        "AddressOperand", "64", "AddressProperties", variable_operands=True
    ),
    "anymem": OperandType(
        "AddressOperand", "-1", "AddressProperties", variable_operands=True
    ),
    # Areas whose size the instruction or XCR0 decides: FXSAVE, XSAVE.
    "opaquemem": OperandType(
        "AddressOperand", "-1", "AddressProperties", variable_operands=True
    ),
    # The source of MOVDIR64B and ENQCMD, whose address has the width of the
    # destination's register.
    "i512mem_GR64": OperandType(
        "AddressOperand", "512", "AddressProperties", variable_operands=True
    ),
    # The VSIB addresses of AVX2's gathers: a vector of indices in an XMM or
    # YMM register, the size that of one element.
    "vx32mem": OperandType(
        "AddressOperand", "32", "XMMIndexAddress", variable_operands=True
    ),
    "vx64mem": OperandType(
        "AddressOperand", "64", "XMMIndexAddress", variable_operands=True
    ),
    "vy32mem": OperandType(
        "AddressOperand", "32", "YMMIndexAddress", variable_operands=True
    ),
    "vy64mem": OperandType(
        "AddressOperand", "64", "YMMIndexAddress", variable_operands=True
    ),
    "vx32xmem": OperandType(
        "AddressOperand", "32", "EVEXXMMIndexAddress", variable_operands=True
    ),
    "vx64xmem": OperandType(
        "AddressOperand", "64", "EVEXXMMIndexAddress", variable_operands=True
    ),
    "vy32xmem": OperandType(
        "AddressOperand", "32", "EVEXYMMIndexAddress", variable_operands=True
    ),
    "vy64xmem": OperandType(
        "AddressOperand", "64", "EVEXYMMIndexAddress", variable_operands=True
    ),
    "vz32mem": OperandType(
        "AddressOperand", "32", "ZMMIndexAddress", variable_operands=True
    ),
    "vz64mem": OperandType(
        "AddressOperand", "64", "ZMMIndexAddress", variable_operands=True
    ),
}


def _split_form(name: str) -> tuple[str, str]:
    """`VADDPS`, `rm` for `VADDPSrm`: the operand kinds at the end."""
    stem = name.rstrip("rmi")
    return stem, name[len(stem) :]


# Instructions to which LLVM gives memory or side effects but which take no
# state here, and why. LLVM guesses all three effects for an instruction
# without selection patterns; these the backend orders by other means.
# Every entry has to name an instruction LLVM gives effects, or generation
# fails: a stale entry is as suspect as a missing one.
NO_STATE: dict[str, str] = {
    "RET16": "returns end the function; their exit edge carries the state",
    "RET32": "returns end the function; their exit edge carries the state",
    "RET64": "returns end the function; their exit edge carries the state",
    "LOOP": "a branch on RCX, ordered by the control flow",
    "LOOPE": "a branch on RCX and ZF, ordered by the control flow",
    "LOOPNE": "a branch on RCX and ZF, ordered by the control flow",
    "XBEGIN_2": "a branch to the abort handler, ordered by the control flow",
    "XBEGIN_4": "a branch to the abort handler, ordered by the control flow",
    "MULX64Hrr": "the high half of MULX, register arithmetic only",
    "VZEROUPPER": (
        "inserted after allocation (x86/vzeroupper.py), where positions no longer move"
    ),
}

# Instructions LLVM guesses side effects for that only read memory here,
# and why: they take a load's state, not a store's.
LOAD_ONLY: dict[str, str] = {
    "MULX64Hrm": "the high half of MULX from memory, a load and arithmetic",
}

# Implicitly defined registers an instruction may leave out of its results,
# and why: the verifier requires every other result the opcode declares,
# as a lost EFLAGS result would let a flags value live across the
# instruction (mir/verify.py). Every entry has to name registers the
# instruction defines, or generation fails.
OMITTED_RESULTS: dict[str, tuple[frozenset[str], str]] = {
    "VZEROUPPER": (
        frozenset(f"YMM{number}" for number in range(16)),
        "inserted after allocation (x86/vzeroupper.py) where no upper half "
        "is live, so clearing them changes nothing the MIR describes",
    ),
}

# LLVM's names of the flags and the fields they set.
_EFFECT_FIELDS = {
    "MayLoad": "mayLoad",
    "MayStore": "mayStore",
    "UnmodeledSideEffects": "hasSideEffects",
}


def apply_llvm_effects(data: dict[str, Instance], flags: dict[str, list[str]]) -> None:
    """Give every instruction at least the memory and side effects LLVM
    infers for it (`flags`, x86/llvmtables/instruction_flags.py), so that
    no instruction that reads or writes memory, or has effects LLVM cannot
    model, is left without a state to order it, except those of
    `NO_STATE`. The JSON dump leaves these fields unset where LLVM infers
    them from patterns, which used to leave `rep movsq`, `lock cmpxchg`,
    `xchg` with memory and the fences without state."""
    for name, reason in NO_STATE.items():
        if not flags.get(name):
            raise ValueError(
                f"NO_STATE lists {name} ({reason}), to which LLVM gives no effects"
            )
    for name, reason in LOAD_ONLY.items():
        if flags.get(name) != ["MayLoad", "UnmodeledSideEffects"]:
            raise ValueError(
                f"LOAD_ONLY lists {name} ({reason}), for which LLVM guesses "
                "no load with side effects"
            )
    for name, instance in data.items():
        if not is_a(instance, "X86Inst"):
            continue
        effects = flags.get(name)
        if effects is None:
            raise ValueError(f"No LLVM instruction description of {name}")
        if name in NO_STATE:
            continue
        if name in LOAD_ONLY:
            effects = ["MayLoad"]
        for effect in effects:
            instance[_EFFECT_FIELDS[effect]] = 1


def check_omitted_results(data: dict[str, Instance]) -> None:
    """Every `OMITTED_RESULTS` entry names registers its instruction
    defines: a stale one is as suspect as a missing one."""
    for name, (registers, reason) in OMITTED_RESULTS.items():
        instance = data.get(name)
        defined = {
            data.get(arg["def"], {}).get("!name")
            for arg in (instance or {}).get("Defs", ())
        }
        if instance is None or not registers <= defined:
            raise ValueError(
                f"OMITTED_RESULTS lists {name} ({reason}) with registers it "
                f"does not define: {sorted(registers - defined)}"
            )


def adjust(data: dict[str, Instance], flags: dict[str, list[str]]) -> None:
    apply_llvm_effects(data, flags)
    check_omitted_results(data)
    # We don't attach function return registers to return instructions
    # (but use block-outs instead)
    for i in "RET64", "RET32", "RET16":
        instance = data[i]
        instance["InOperandList"]["args"] = ()

    # TODO: Read pattern to automatically determine?
    for i in (
        "CMOV16rm",
        "CMOV32rm",
        "CMOV64rm",
        "MOVBE16rm",
        "MOVBE32rm",
        "MOVBE64rm",
        "MOV16rm",
        "MOV32rm",
        "MOV64rm",
        "MOVSSrm",
        "MOVSDrm",
        "MOVUPSrm",
        "MOV8rm",
        "MOVSX16rm8",
        "MOVSX32rm16",
        "MOVSX32rm8",
        "MOVSX64rm16",
        "MOVSX64rm32",
        "MOVSX64rm8",
        "MOVZX16rm8",
        "MOVZX32rm16",
        "MOVZX32rm8",
        "MOVZX64rm16",
        "MOVZX64rm8",
    ):
        instance = data[i]
        instance["mayLoad"] = 1

    for i in (
        "SETCCm",
        "MOV64mr",
        "MOVUPSmr",
        "MOVSSmr",
        "MOVSDmr",
        "MOV32mr",
        "MOVBE16mr",
        "MOVBE32mr",
        "MOVBE64mr",
        "MOV16mr",
        "MOV8mr",
        "MOV64mi32",
        "MOV32mi",
        "MOV16mi",
        "MOV8mi",
    ):
        instance = data[i]
        instance["mayStore"] = 1

    # Ordinary LLVM floating-point instructions assume the default FP
    # environment. Constrained intrinsics / dynamic rounding are not selected.
    # Do not introduce an unmodeled physical MXCSR operand for these opcodes.
    scalar_fp = [
        f"{stem}{precision}{form}"
        for stem in ("ADD", "SUB", "MUL", "DIV", "UCOMI", "MIN", "MAX")
        for precision in ("SS", "SD")
        for form in ("rr", "rm")
    ]
    scalar_fp += [
        "CMPSSrri",
        "CMPSDrri",
        "SQRTSSr",
        "SQRTSDr",
        "ROUNDSSri",
        "ROUNDSDri",
        "CVTSS2SDrr",
        "CVTSD2SSrr",
    ]
    # Ordinary fmuladd and its signed product/addend variants all use the
    # default FP environment, including folded loads and alternate ties.
    scalar_fp += [
        f"VF{kind}{form}{precision}{suffix}"
        for kind in ("MADD", "NMADD", "MSUB", "NMSUB")
        for form, suffix in (
            ("132", "m"),
            ("213", "m"),
            ("231", "m"),
            ("213", "r"),
            ("231", "r"),
        )
        for precision in ("SS", "SD")
    ]
    scalar_fp += [
        f"CVT{source}2{dest}{form}"
        for source in ("SI", "SI64")
        for dest in ("SS", "SD")
        for form in ("rr", "rm")
    ]
    scalar_fp += [
        f"CVTT{source}2{dest}rr" for source in ("SS", "SD") for dest in ("SI", "SI64")
    ]
    packed_fp = (
        [
            f"{stem}{precision}{form}"
            for stem in ("ADD", "SUB", "MUL", "DIV", "MIN", "MAX", "HADD", "HSUB")
            for precision in ("PS", "PD")
            for form in ("rr", "rm")
        ]
        + [
            "CMPPSrri",
            "CMPPDrri",
            "SQRTPSr",
            "SQRTPDr",
            "ROUNDPSri",
            "ROUNDPDri",
            "ROUNDPSmi",
            "ROUNDPDmi",
            "CVTDQ2PSrr",
            "CVTPS2PDrr",
            "CVTPD2PSrr",
            "CVTTPS2DQrr",
            "CVTTPD2DQrr",
            "CVTTPS2DQrm",
            "CVTTPD2DQrm",
            "CVTPS2DQrr",
            "CVTPS2DQrm",
        ]
        # llvm.fmuladd of vectors, with signed factors and addends.
        + [
            f"VF{kind}{form}{precision}{suffix}"
            for kind in ("MADD", "NMADD", "MSUB", "NMSUB")
            for form, suffix in (
                ("132", "m"),
                ("213", "m"),
                ("231", "m"),
                ("213", "r"),
                ("231", "r"),
            )
            for precision in ("PS", "PD")
        ]
    )
    # The AVX-512 conversions between floating-point and 64-bit or unsigned
    # integer lanes, which have no SSE or VEX form; selection turns scalar
    # round trips through an integer into them.
    evex_fp = [
        f"VCVT{kind}Z128rr"
        for kind in (
            "TPS2QQ",
            "TPD2QQ",
            "TPS2UQQ",
            "TPD2UQQ",
            "TPS2UDQ",
            "TPD2UDQ",
            "QQ2PS",
            "QQ2PD",
            "UQQ2PS",
            "UQQ2PD",
            "UDQ2PS",
            "UDQ2PD",
        )
    ]
    # Packed unsigned dword conversions also select 256-bit EVEX pieces.
    evex_fp += [
        f"VCVT{kind}Z256rr" for kind in ("TPS2UDQ", "TPD2UDQ", "UDQ2PS", "UDQ2PD")
    ]
    evex_fp += [
        f"VCVT{source}2{dest}Z{form}"
        for source in ("USI", "USI64")
        for dest in ("SS", "SD")
        for form in ("rr", "rm")
    ]
    # The compares into a mask register, whose 512-bit forms
    # model_zmm_like_ymm() models like these.
    evex_fp += [
        f"VCMP{precision}{width}{form}"
        for precision in ("PS", "PD")
        for width in ("Z128", "Z256")
        for form in ("rri", "rmi")
    ]
    vex_fp = ["V" + name for name in scalar_fp + packed_fp if not name.startswith("V")]
    # The 256-bit VEX forms: a Y in front of the operand kinds.
    ymm_fp = [
        f"{stem}Y{form}"
        for name in packed_fp
        for stem, form in [_split_form("V" + name.removeprefix("V"))]
        if f"{stem}Y{form}" in data
    ]
    # The F16C conversions between half and float lanes; the EVEX forms
    # follow these (model_evex_like_vex()).
    vex_fp += [
        f"VCVT{kind}{width}{form}"
        for kind, forms in (("PS2PH", ("rr",)), ("PH2PS", ("rr", "rm")))
        for width in ("", "Y")
        for form in forms
    ]
    # The target intrinsics of x86/isel/simd_intrinsics.py, in their
    # legacy, VEX and 256-bit forms where LLVM has them.
    intrinsic_fp = [
        "RCPPSr",
        "RSQRTPSr",
        "RCPSSr_Int",
        "RSQRTSSr_Int",
        "CVTPD2DQrr",
        "CVTPD2PSrr",
        "CVTPS2PDrr",
        "CVTSD2SSrr_Int",
        "MAXSSrr_Int",
        "MINSSrr_Int",
        "MAXSDrr_Int",
        "MINSDrr_Int",
        "ADDSUBPSrr",
        "ADDSUBPDrr",
        "ROUNDSSri_Int",
        "ROUNDSDri_Int",
        "DPPSrri",
        "DPPDrri",
        "CMPSSrri_Int",
        "CMPSDrri_Int",
    ] + [
        f"CVT{truncate}{precision}2SI{width}rr_Int"
        for truncate in ("", "T")
        for precision in ("SS", "SD")
        for width in ("", "64")
    ]
    intrinsic_fp += [
        f"V{stem}{width}{form}"
        for name in list(intrinsic_fp)
        for stem, form in [_split_form(name)]
        for width in ("", "Y")
    ]
    intrinsic_fp += [
        f"VFMADDSUB213{precision}{width}r"
        for precision in ("PS", "PD")
        for width in ("", "Y")
    ]
    # The masked AVX-512 conversions of x86/isel/masked_conversions.py.
    intrinsic_fp += [
        f"VCVT{truncate}{kind}{width}rr"
        for truncate in ("", "T")
        for kind in (
            "PS2DQ",
            "PS2UDQ",
            "PD2DQ",
            "PD2UDQ",
            "PD2QQ",
            "PD2UQQ",
            "PS2QQ",
            "PS2UQQ",
            "PD2PS",
            "PS2PD",
        )
        for width in ("Z128", "Z256", "Z")
    ] + [
        f"V{stem}{precision}{width}r"
        for stem in ("RCP14", "RSQRT14")
        for precision in ("PS", "PD")
        for width in ("Z128", "Z256", "Z")
    ]
    # And their memory forms, into which a load of the source folds.
    intrinsic_fp += [
        name[:-2] + "rm" if name.endswith("rr") else name[:-1] + "m"
        for name in intrinsic_fp
        if name.endswith(("rr", "r"))
    ]
    # Packed AVX-512 intrinsics, also under a mask that merges or zeroes and
    # in the forms that suppress exceptions (b) or round. Their immediate
    # controls are explicit in MIR.
    masks = ("", "k", "kz", "b", "bk", "bkz")
    unary = [f"{form}{mask}" for form in ("r", "m") for mask in masks]
    binary = [f"{form}{mask}" for form in ("rr", "rm") for mask in masks]
    with_immediate = [f"{form}{mask}" for form in ("rri", "rmi") for mask in masks]
    intrinsic_fp += [
        f"V{stem}{precision}{width}{form}"
        for stem, forms in (
            ("MIN", binary),
            ("MAX", binary),
            ("GETEXP", unary),
            ("GETMANT", with_immediate),
            ("RNDSCALE", with_immediate),
            ("REDUCE", with_immediate),
            ("RANGE", with_immediate),
            ("FIXUPIMM", with_immediate),
            ("FPCLASS", ("ri", "mi")),
            ("SCALEF", binary),
            ("FMADDSUB213", unary),
        )
        for precision in ("PS", "PD", "PH")
        for width in ("Z128", "Z256", "Z")
        for form in forms
    ] + [
        f"V{stem}{width}{form}"
        for stem, forms in (
            ("CVTPS2PH", ("rr", "rrk", "rrkz")),
            ("RCPPH", unary),
            ("RSQRTPH", unary),
            ("CVTPH2PSX", binary),
            ("CVTPS2PHX", binary),
        )
        for width in ("Z128", "Z256", "Z")
        for form in forms
    ]
    intrinsic_fp += [
        f"V{stem}SHZ{form}_Int"
        for stem in ("MIN", "MAX")
        for form in ("rr", "rrk", "rrb", "rrbk")
    ]
    # 512-bit arithmetic and conversions with a rounding of their own, and the
    # plain and memory forms their intrinsics take for the current mode.
    intrinsic_fp += [
        f"V{stem}Z{form}"
        for stem, forms in (
            *(
                (f"{operation}{precision}", ("rr", "rm", "rrb"))
                for operation in ("ADD", "SUB", "MUL", "DIV")
                for precision in ("PS", "PD", "PH")
            ),
            *(
                (f"{operation}{precision}", ("r", "m", "rb"))
                for operation in ("SQRT", "FMADD213", "FMADDSUB213")
                for precision in ("PS", "PD", "PH")
            ),
            *(
                (f"CVT{unsigned}{conversion}", ("rr", "rm", "rrb"))
                for unsigned in ("", "U")
                for conversion in ("DQ2PS", "QQ2PS", "QQ2PD", "W2PH", "DQ2PH", "QQ2PH")
            ),
        )
        for form in forms
    ]
    intrinsic_fp = [name for name in dict.fromkeys(intrinsic_fp) if name in data]
    for name in scalar_fp + packed_fp + vex_fp + ymm_fp + evex_fp + intrinsic_fp:
        instance = data[name]
        instance["Uses"] = [use for use in instance["Uses"] if use["def"] != "MXCSR"]
        if name.endswith(("rm", "mi")):
            instance["mayLoad"] = 1

    # Like their SSE counterparts, the VEX scalar/vector moves must carry
    # memory state; LLVM's instruction patterns supply this fact implicitly.
    for name in (
        "VMOVSSrm",
        "VMOVSDrm",
        "VMOVUPSrm",
        "VMOVUPSYrm",
        "MOVDDUPrm",
        "VMOVDDUPrm",
        "VBROADCASTSSYrm",
        "VBROADCASTSDYrm",
        "VPBROADCASTBYrm",
        "VPBROADCASTWYrm",
        "VPBROADCASTDYrm",
        "VPBROADCASTQYrm",
    ):
        data[name]["mayLoad"] = 1
    # Scalar reads inserted into vectors also load, even when LLVM's
    # intrinsic patterns omit the memory trait. They read exactly one lane.
    for name in (
        "MOVDI2PDIrm",
        "MOVHPDrm",
        "MOVLPDrm",
        "INSERTPSrmi",
        "PINSRBrmi",
        "PINSRWrmi",
        "PINSRDrmi",
        "PINSRQrmi",
    ):
        for spelling in (name, "V" + name):
            data[spelling]["mayLoad"] = 1
    # Packed integer arithmetic with a folded load.
    for stem in [f"P{op}{lanes}" for op in ("ADD", "SUB") for lanes in "BWDQ"] + [
        "PMULLW"
    ]:
        for name in (f"{stem}rm", f"V{stem}rm", f"V{stem}Yrm"):
            data[name]["mayLoad"] = 1
    # Extensions from memory, which reads only as much as the lanes take.
    for kind in ("SX", "ZX"):
        for pair in ("BW", "BD", "BQ", "WD", "WQ", "DQ"):
            stem = f"PMOV{kind}{pair}"
            for name in (f"{stem}rm", f"V{stem}rm", f"V{stem}Yrm"):
                data[name]["mayLoad"] = 1
    for name in ("VMOVSSmr", "VMOVSDmr", "VMOVUPSmr", "VMOVUPSYmr"):
        data[name]["mayStore"] = 1
    # Masked stores: their patterns are intrinsics, which do not say so.
    for stem in ("VMASKMOVPS", "VMASKMOVPD", "VPMASKMOVD", "VPMASKMOVQ"):
        for name in (f"{stem}mr", f"{stem}Ymr"):
            data[name]["mayStore"] = 1

    # Vector instructions whose memory form reads a whole 128-, 256- or
    # 512-bit operand load it; LLVM knows from their patterns.
    for name, instance in data.items():
        args = instance.get("InOperandList", {}).get("args", ())
        if not re.search(r"rm[i0r]?$", name) or instance.get("mayStore") == 1:
            continue
        if any(
            isinstance(arg, dict)
            and arg.get("def")
            in ("i128mem", "f128mem", "i256mem", "f256mem", "i512mem", "f512mem")
            for arg, _ in args
        ):
            instance["mayLoad"] = 1

    for i in ("CALL64pcrel32", "CALL64r", "CALL64m"):
        instance = data[i]
        instance["mayLoad"] = 1
        instance["mayStore"] = 1
        instance["clobbers"] = 1
        instance["callLike"] = 1
        # for now...
        instance["Uses"] = []

    # The calls of thread-local access: `lea sym@TLSGD` or `sym@TLSLD` and the
    # call to __tls_get_addr, which the linker relaxes as one piece, and
    # Darwin's load of a variable's descriptor and indirect call through it.
    # Like calls they take their clobbers per instance, and RAX is their one
    # result; their assembly is in x86/emit.py. They read no memory the
    # program can write, so they take no state (doc/x86_isel.md).
    for name in ("TLS_addr64", "TLS_base_addr64", "TLSCall_64"):
        instance = data[name]
        instance["Uses"] = []
        instance["Defs"] = [d for d in instance["Defs"] if d["def"] == "RAX"]
        instance["clobbers"] = 1
        instance["callLike"] = 1
        instance["AsmString"] = ""
    # The TLS descriptor call (`-mtls-dialect=gnu2`) is one more, which keeps
    # every register but its result and the flags. LLVM defines EAX and kills
    # the rest of RAX after it; the offset it returns is all of RAX.
    desc = data["TLS_desc64"]
    desc["Uses"] = []
    desc["Defs"] = [{"def": "RAX", "kind": "def", "printable": "RAX"}]
    desc["clobbers"] = 1
    desc["callLike"] = 1
    desc["AsmString"] = ""

    # Tail calls are real terminal jumps with an explicit state dependency.
    # Selection supplies the ABI register operands and exit edge, as for a
    # return; frame lowering restores the stack before the jump. The indirect
    # memory form includes a RIP-relative GOT entry. Register targets must
    # survive the epilogue's callee-save restoration: LLVM's GR64_TC excludes
    # those registers. RSP/RIP in that class remain reserved by allocation.
    for name, asm in (
        ("TAILJMPd64", "jmp\t$dst"),
        ("TAILJMPm64", "jmpq\t*$dst"),
        ("TAILJMPr64", "jmpq\t*$dst"),
    ):
        tail = data[name]
        tail["AsmString"] = asm
        tail["Uses"] = []
        tail["hasSideEffects"] = 1
    data["TAILJMPm64"]["mayLoad"] = 1
    data["TAILJMPr64"]["InOperandList"]["args"][0][0] = {
        "def": "GR64_TC",
        "kind": "def",
        "printable": "GR64_TC",
    }

    # The control and status words of x87 and SSE, which llvm.get.rounding
    # and llvm.set.rounding read and write through a stack slot. The
    # floating-point environment is not modeled as registers: the ordinary
    # instructions above drop their MXCSR use. These order by state
    # instead, each like a store, so that a change of the environment stays
    # between the calls and the reads of it around it (doc/x86_isel.md).
    for name in (
        "FNSTCW16m",
        "FLDCW16m",
        "STMXCSR",
        "LDMXCSR",
        "VSTMXCSR",
        "VLDMXCSR",
    ):
        instance = data[name]
        instance["Uses"] = []
        instance["Defs"] = []
        instance["mayStore"] = 1

    # What x86/isel/_isel_system.py selects orders by state too, not by
    # registers: the x87 words FXSAVE and FXRSTOR save and restore, the shadow
    # stack pointer, which every call and return moves, and the direction
    # flag and stack pointer of PUSHF and POPF, which end where they began.
    unmodeled = ("FPSW", "FPCW", "SSP", "DF", "ESP", "RSP")
    for name in (
        "FXSAVE",
        "FXSAVE64",
        "FXRSTOR",
        "FXRSTOR64",
        "INCSSPD",
        "INCSSPQ",
        "RDSSPD",
        "RDSSPQ",
        "SAVEPREVSSP",
        "RSTORSSP",
        "SETSSBSY",
        "CLRSSBSY",
        "RDFLAGS64",
        "WRFLAGS64",
    ):
        instance = data[name]
        for field in ("Uses", "Defs"):
            instance[field] = [
                register
                for register in instance[field]
                if register["def"] not in unmodeled
            ]
    # `llvm.x86.xbegin` goes on at the next instruction whether the
    # transaction starts or aborts; the status is in EAX either way
    # (`_PSEUDO_ASMSTRINGS` in x86/emit.py).
    status = data["XBEGIN"]
    status["OutOperandList"]["args"] = []
    status["Defs"] = copy.deepcopy(data["XABORT_DEF"]["Defs"])
    status["AsmString"] = ""

    # LRINT and LLRINT read the rounding mode and update FP exception
    # flags. Order their conversions with the other environment effects.
    for prefix in ("", "V"):
        for precision in ("SS", "SD"):
            for width in ("", "64"):
                for form in ("rr", "Zrr"):
                    name = f"{prefix}CVT{precision}2SI{width}{form}"
                    if name in data:
                        instance = data[name]
                        instance["Uses"] = [
                            use for use in instance["Uses"] if use["def"] != "MXCSR"
                        ]
                        instance["hasSideEffects"] = 1

    # LLVM leaves `ud2` an ordinary instruction and ends the block without a
    # terminator. Here it is what ends a block control never leaves.
    data["TRAP"]["isTerminator"] = 1

    # An LLVM `invoke` becomes its call as the terminator of its block, with
    # the INVOKE control-flow shape: `outs[0]` is the normal successor,
    # `outs[1]` the landing pad. Making the call the terminator puts every edge
    # copy in front of it, so that nothing the landing pad relies on is left
    # to instructions that run only when the call returns. Operands, results,
    # clobbers and assembly are the call's; assembly has no invokes to match.
    for call in ("CALL64pcrel32", "CALL64m", "CALL64r"):
        invoke = copy.deepcopy(data[call])
        name = f"{call}_INVOKE"
        invoke["!name"] = name
        invoke["isTerminator"] = 1
        invoke["isInvoke"] = 1
        invoke["isCodeGenOnly"] = 1
        data[name] = invoke

    # `llvm.x86.avx.vzeroupper`, the program's own `vzeroupper`: in the state
    # chain like every intrinsic with side effects. Values may live in the
    # vector registers where selection puts it, unlike the one
    # x86/vzeroupper.py inserts (`NO_STATE`, `OMITTED_RESULTS`), so it
    # clobbers what it zeroes, the register units above the XMM registers,
    # per instance (x86/isel/_isel_cache_state.py). LLVM defines YMM0 to
    # YMM15 instead, which drives XMM values out as well.
    explicit = copy.deepcopy(data["VZEROUPPER"])
    explicit["!name"] = "VZEROUPPER_INTRINSIC"
    explicit["hasSideEffects"] = 1
    explicit["isCodeGenOnly"] = 1
    explicit["Defs"] = []
    explicit["clobbers"] = 1
    data["VZEROUPPER_INTRINSIC"] = explicit


@dataclass(frozen=True, slots=True)
class OperandInfo:
    operands_results: list[tuple[str, str]]
    properties: list[Property]
    unsupported: list[str]


SAME_CONSTRAINT = re.compile(
    r"\$(?P<src>[a-zA-Z_][a-zA-Z0-9_]*) = \$(?P<dst>[a-zA-Z_][a-zA-Z0-9_]*)"
)
VSIB_MEMORY = (
    "vx32mem",
    "vx64mem",
    "vy32mem",
    "vy64mem",
    "vx32xmem",
    "vx64xmem",
    "vy32xmem",
    "vy64xmem",
    "vz32mem",
    "vz64mem",
)
EARLY_CLOBBER = re.compile(r"@earlyclobber \$(?P<name>[a-zA-Z_][a-zA-Z0-9_]*)")


def _register_class(data: dict[str, Instance], value: Instance) -> Instance:
    """A RegisterOperand (GR32orGR64, a GR32 with its own printing) stands
    for its register class."""
    if is_a(value, "RegisterOperand"):
        regclass = value.get("RegClass")
        if isinstance(regclass, dict):
            inner = data.get(regclass.get("def", ""), {})
            if is_a(inner, "RegisterClass"):
                return inner
    return value


def process_operands(data: dict[str, Instance], instance: Instance) -> OperandInfo:
    operands_results: list[tuple[str, str]] = []
    properties: list[Property] = []
    unsupported: list[str] = []

    same_constraints: dict[str, str] = {}
    early_clobbers: list[str] = []
    constraints = instance.get("Constraints")
    if constraints:
        constraint_list = constraints.split(",")
        for constraint in constraint_list:
            constraint = constraint.strip()
            if (m := SAME_CONSTRAINT.match(constraint)) is not None:
                # LLVM can put the output on either side of an operand tie.
                same_constraints[m.group("dst")] = m.group("src")
                same_constraints[m.group("src")] = m.group("dst")
            elif (m := EARLY_CLOBBER.match(constraint)) is not None:
                early_clobbers.append(m.group("name"))
            else:
                unsupported.append(f"unsupported constraint '{constraint}'")
    # An early-clobbered result must not share a register with any input
    # but the one it is tied to: the AVX2 gathers fault if the destination,
    # the mask or the index share one. Their results are tied to the
    # pass-through value and the mask and marked `early_clobber`, which
    # keeps the allocator from giving either the register of the index, or
    # of the other one, where selection or CSE made two of the three
    # operands one value, such as the zeros of an unused pass-through and of
    # the index of a broadcast address. Other early clobbers are not
    # modeled.
    in_args = instance["InOperandList"]["args"]
    vsib = any(arg.get("def") in VSIB_MEMORY for arg, _ in in_args)
    for name in early_clobbers:
        if not vsib or name not in same_constraints:
            unsupported.append(f"unsupported constraint '@earlyclobber ${name}'")

    # State handling
    operand_index = 0
    may_load = bool(instance.get("mayLoad"))
    may_store = bool(instance.get("mayStore"))
    has_side_effects = bool(instance.get("hasSideEffects"))
    if may_load or may_store or has_side_effects:
        opinit = f"ReadState(None, {operand_index})"
        operands_results.append(("OP_state", opinit))
        operand_index += 1

    uses = instance.get("Uses", ())
    for use in uses:
        use_def = use["def"]
        use_value = data.get(use_def, {})
        if is_a(use_value, "Register"):
            register_name = iname(use_value)
            name = register_name
            opinit = f"ReadRegister(None, {operand_index}, registers.R_{register_name})"
            operand_index += 1
        else:
            UNKNOWN_OPS.add(use_def)
            unsupported.append(f"unknown operand for def '{use_def}'")
        operands_results.append((f"OP_{name}", opinit))

    in_ops = instance["InOperandList"]
    assert isinstance(in_ops, dict)
    assert in_ops["kind"] == "dag"
    assert in_ops["operator"]["def"] == "ins"
    variable_operands = []
    for arg, name in in_ops["args"]:
        if name is None:
            unsupported.append(f"arg without name ({arg})")
            continue
        assert isinstance(name, str)
        assert isinstance(arg, dict)
        op_name = f"OP_{name}"
        arg_def = arg["def"]
        arg_value = _register_class(data, data.get(arg_def, {}))
        if is_a(arg_value, "RegisterClass"):
            opinit = (
                f"ReadRegister({as_str(name)}, {operand_index}, "
                f"registers.CLS_{iname(arg_value)})"
            )
            operand_index += 1
            operands_results.append((op_name, opinit))
        elif is_a(arg_value, "Register"):
            opinit = (
                f"ReadRegister({as_str(name)}, {operand_index}, "
                f"registers.R_{iname(arg_value)})"
            )
            operand_index += 1
            operands_results.append((op_name, opinit))
        elif (operand_type := OPERAND_TYPES.get(arg_def)) is not None:
            opinit = f"{operand_type.constructor}({as_str(name)}"
            extra_args = operand_type.extra_args
            if extra_args:
                opinit += f", {extra_args}"
            opinit += ")"
            property_type = operand_type.property_type
            if property_type:
                field_spec = FIELD_SPECS.get(property_type)
                property = Property(name, property_type, field_spec)
                properties.append(property)
            if operand_type.variable_operands:
                variable_operands.append((op_name, opinit))
            else:
                operands_results.append((op_name, opinit))
        else:
            UNKNOWN_OPS.add(arg_def)
            unsupported.append(f"Unknown operand kind '{arg_def}'")
            break
    operands_results.extend(variable_operands)

    result_index = 0
    if may_store or has_side_effects:
        opinit = f"WriteState(None, {result_index})"
        result_index += 1
        operands_results.append(("RES_state", opinit))
    elif may_load:
        opinit = f"AntiDependencyState(None, {result_index})"
        result_index += 1
        operands_results.append(("RES_state", opinit))

    out_ops = instance["OutOperandList"]
    assert isinstance(out_ops, dict)
    assert out_ops["kind"] == "dag"
    assert out_ops["operator"]["def"] == "outs"
    for arg, name in out_ops["args"]:
        arg_def = arg["def"]
        arg_value = _register_class(data, data.get(arg_def, {}))
        same = same_constraints.get(name)
        tied_to = ""
        if same is not None:
            same_op = f"OP_{same}"
            tied_to_index = -1
            for index, (op_name, _) in enumerate(operands_results):
                if op_name == same_op:
                    tied_to_index = index
                    break
            if tied_to_index < 0:
                unsupported.append(f"Could not find tied pair '{same}'")
            else:
                tied_to = f", tied_to={tied_to_index}"

        if name in early_clobbers:
            tied_to += ", early_clobber=True"
        if is_a(arg_value, "RegisterClass"):
            opinit = (
                f"WriteRegister({as_str(name)}, {result_index}, "
                f"registers.CLS_{iname(arg_value)}{tied_to})"
            )
            result_index += 1
        elif is_a(arg_value, "Register"):
            opinit = (
                f"WriteRegister({as_str(name)}, {result_index}, "
                f"registers.R_{iname(arg_value)}{tied_to})"
            )
            result_index += 1
        else:
            UNKNOWN_OPS.add(arg_def)
            unsupported.append(f"unknown operand kind '{arg_def}'")
        operands_results.append((f"RES_{name}", opinit))

    defs = instance.get("Defs", ())
    # Both byte division subresults occupy one AX. Keep them together in
    # MIR so an ordinary register spill preserves both.
    if instance.get("!name", "").startswith(("DIV8", "IDIV8")) and {"AL", "AH"} <= {
        arg["def"] for arg in defs
    }:
        defs = [
            {"def": "AX" if arg["def"] == "AL" else arg["def"]}
            for arg in defs
            if arg["def"] != "AH"
        ]
    for arg in defs:
        arg_def = arg["def"]
        arg_value = data.get(arg_def, {})
        if is_a(arg_value, "Register"):
            register_name = arg_value["!name"]
            name = register_name
            omissible = (
                register_name
                in OMITTED_RESULTS.get(instance.get("!name", ""), (frozenset(), ""))[0]
            )
            opinit = (
                f"WriteRegister(None, {result_index}, registers.R_{register_name}"
                + (", omissible=True)" if omissible else ")")
            )
            result_index += 1
        else:
            UNKNOWN_OPS.add(arg_def)
            unsupported.append(f"unknown operand for def '{arg_def}'")
        operands_results.append((f"RES_{name}", opinit))

    if instance.get("clobbers"):
        property = Property(
            name="clobbers", python_type="RegisterUnits", field_spec=None
        )
        properties.append(property)
    if instance.get("!name") in SELECT_HINTS:
        properties.extend(SELECT_HINT_PROPERTIES)
    if instance.get("!name") in PROBED_CALLS:
        properties.append(PROBE_PROPERTY)

    return OperandInfo(
        properties=properties,
        operands_results=operands_results,
        unsupported=unsupported,
    )


def as_tuple(strings: Iterable[str]) -> str:
    result = "("
    first = True
    for s in strings:
        if first:
            first = False
        else:
            result += " "
        result += f"{s},"
    result += ")"
    return result


def as_str(string: str) -> str:
    string = (
        string.replace("\\", "\\\\")
        .replace("\t", "\\t")
        .replace("\n", "\\n")
        .replace('"', '\\"')
    )
    return f'"{string}"'


TRAITMAP: list[tuple[str, str]] = [
    ("isTerminator", "TERMINATOR"),
    ("hasSideEffects", "HAS_SIDEEFFECTS"),
    ("mayLoad", "MAY_LOAD"),
    ("mayStore", "MAY_STORE"),
    ("clobbers", "MI_CLOBBERS"),
    ("callLike", "IS_CALL"),
    ("isReMaterializable", "REMATERIALIZABLE"),
    ("isAsCheapAsAMove", "AS_CHEAP_AS_MOVE"),
    ("hasLockPrefix", "LOCK_PREFIX"),
]


def control_flow_shape(instance: Instance) -> str | None:
    """Return the MIR shape, or `None` for unsupported control flow."""
    if not instance.get("isTerminator"):
        return "NONE"
    if instance.get("isInvoke"):
        return "INVOKE"
    # Exception handling and indirect branches need their own edge conventions.
    name = iname(instance)
    if name in ("JMP64r", "JMP64m"):
        return "INDIRECT"
    if name.startswith(("EH_", "CATCHRET", "CLEANUPRET")):
        return None
    if name == "TRAP":
        return "NORETURN"
    if instance.get("isReturn"):
        return "EXIT" if instance.get("isBarrier") else None
    if instance.get("isBranch") and not instance.get("isIndirectBranch"):
        targets = sum(
            (kind := OPERAND_TYPES.get(arg["def"])) is not None
            and kind.constructor == "BranchTargetOperand"
            for arg, _ in instance["InOperandList"]["args"]
        )
        if targets == 1:
            if instance.get("isBarrier"):
                return "JUMP"
            # JCC has an invertible condition. Counted branches and transaction
            # instructions must retain their opcode and explicit taken target.
            return "CONDITIONAL" if name.startswith("JCC_") else "CONDITIONAL_FIXED"
    return None


# The register classes of VEX operands and the EVEX classes that add
# xmm16 to xmm31 (ymm16 to ymm31) to them.
_EVEX_CLASSES = {
    "VR128": "VR128X",
    "VR256": "VR256X",
    "FR32": "FR32X",
    "FR64": "FR64X",
}

# An EVEX name: the VEX one with Z, Z128 or Z256 (for the VEX Y) in front of
# the operand kinds and their suffixes.
_EVEX_NAME = re.compile(r"^(V.*?)(Z256|Z128|Z)([rmik]+(?:_[A-Za-z]+)*)$")


def _encoding(instance: dict) -> tuple[object, ...]:
    return tuple(
        instance.get(key)
        if not isinstance(instance.get(key), dict)
        else instance[key].get("def")
        for key in ("Opcode", "OpMap", "OpPrefix", "Form", "Constraints", "AsmString")
    )


def _operands_match(vex: dict, evex: dict) -> bool:
    """The same operands by name and kind, the EVEX ones in the classes that
    extend the VEX ones' or the same."""
    for key in ("OutOperandList", "InOperandList"):
        vex_args, evex_args = vex[key]["args"], evex[key]["args"]
        if len(vex_args) != len(evex_args):
            return False
        for (vex_type, vex_name), (evex_type, evex_name) in zip(
            vex_args, evex_args, strict=False
        ):
            if vex_name != evex_name:
                return False
            vex_class, evex_class = vex_type["def"], evex_type["def"]
            if vex_class != evex_class and _EVEX_CLASSES.get(vex_class) != evex_class:
                return False
    return True


def evex_pairs(data: dict) -> dict[str, str]:
    """The EVEX form of each VEX instruction that has one: unmasked, without
    broadcast or embedded rounding, of 128 or 256 bits or scalar, with the
    VEX one's encoding, operands and assembly. LLVM pairs the same
    instructions the other way round to re-encode EVEX as VEX
    (X86CompressEVEXTablesEmitter)."""
    pairs: dict[str, str] = {}
    for name, evex in data.items():
        if not is_a(evex, "X86Inst"):
            continue
        if evex.get("OpEnc", {}).get("def") != "EncEVEX":
            continue
        if any(
            evex.get(flag)
            for flag in (
                "hasEVEX_K",
                "hasEVEX_Z",
                "hasEVEX_B",
                "hasEVEX_RC",
                "hasEVEX_L2",
            )
        ):
            continue
        match = _EVEX_NAME.match(name)
        if match is None:
            continue
        stem, width, kinds = match.groups()
        vex_name = f"{stem}{'Y' if width == 'Z256' else ''}{kinds}"
        vex = data.get(vex_name)
        if (
            vex is None
            or vex.get("OpEnc", {}).get("def") != "EncVEX"
            or _encoding(vex) != _encoding(evex)
            or not _operands_match(vex, evex)
        ):
            continue
        pairs[vex_name] = name
    return pairs


def model_evex_like_vex(data: dict) -> None:
    """Give each EVEX form the implicit registers and memory effects the
    model gives its VEX form, which adjust() has changed for some (MXCSR,
    the state of moves): the same instruction on the same operands, so that
    x86/evex.py can exchange the opcodes."""
    for vex_name, evex_name in evex_pairs(data).items():
        vex, evex = data[vex_name], data[evex_name]
        for key in ("Uses", "Defs", "mayLoad", "mayStore", "hasSideEffects"):
            evex[key] = copy.deepcopy(vex[key])


def model_zmm_like_ymm(data: dict) -> None:
    """Give each 512-bit EVEX form (`Z` before the operand kinds) the
    implicit registers and memory effects of its 256-bit one (`Z256`),
    which model_evex_like_vex() has made those of the VEX form: no VEX form
    has ZMM registers, and the instruction is the same on wider operands."""
    for name, instance in data.items():
        if not isinstance(instance, dict) or "Z256" in name:
            continue
        stem = name.rstrip("rmikz_bBN")
        if not stem.endswith("Z"):
            continue
        ymm = data.get(stem + "256" + name[len(stem) :])
        if not isinstance(ymm, dict):
            continue
        for key in ("Uses", "Defs", "mayLoad", "mayStore", "hasSideEffects"):
            if key not in ymm:
                continue
            value = copy.deepcopy(ymm[key])
            if key == "Uses" and all(
                use["def"] != "MXCSR" for use in instance.get("Uses", ())
            ):
                # adjust() took it from this form and not from the 256-bit one,
                # which no intrinsic needs.
                value = [use for use in value if use["def"] != "MXCSR"]
            instance[key] = value


def _main() -> None:
    out = sys.stdout

    stderr.write("loading...\n")
    data = json.load(sys.stdin)
    with open(sys.argv[1], encoding="utf-8") as stream:
        flags = json.load(stream)

    stderr.write("writing...\n")
    adjust(data, flags)
    model_evex_like_vex(data)
    model_zmm_like_ymm(data)

    out.write(
        """\
# Generated by x86.llvmtables.make_instruction_defs.
# flake8: noqa: E501
from __future__ import annotations

from dataclasses import dataclass, field

from mir.mioperation import (
    AntiDependencyState,
    ControlFlowShape,
    MIOperationName,
    MIOperationProperties,
    IS_CALL,
    MI_CLOBBERS,
    ReadRegister,
    ReadState,
    WriteRegister,
    WriteState,
    mioperation_name,
)
from ir.ir import TERMINATOR
from mir.pseudo_probe import PseudoProbe
from mir.registers import RegisterUnits
from mir.traits import AS_CHEAP_AS_MOVE, REMATERIALIZABLE
from x86.traits import HAS_SIDEEFFECTS, LOCK_PREFIX, MAY_LOAD, MAY_STORE
from x86.operands import (
    AddressOperand,
    AddressProperties,
    BranchTargetOperand,
    CallTargetOperand,
    CCODE,
    CCodeOperand,
    ImmediateOperand,
    ConstantAddress,
    NoRexAddress,
    EVEXXMMIndexAddress,
    EVEXYMMIndexAddress,
    ZMMIndexAddress,
    XMMIndexAddress,
    YMMIndexAddress,
)
from x86.gen import registers
from x86.gen.features import X86Feature
from x86.frozendict_compat import frozendict


"""
    )

    # The properties classes of instructions with the same fields subclass
    # one dataclass of those fields: `@dataclass` takes long, and an
    # instruction's own class only has to be its own type.
    layouts: dict[str, str] = {}
    supported: set[str] = set()
    for name, instance in data.items():
        if not is_a(instance, "X86Inst"):
            continue

        opinfo = process_operands(data, instance)

        unsupported = opinfo.unsupported
        control_flow = control_flow_shape(instance)
        if control_flow is None:
            unsupported.append("unsupported control-flow shape")
        if unsupported:
            out.write(f"I_{name} = None   # unsupported: {'; '.join(unsupported)}\n")
            continue

        properties = opinfo.properties
        if properties:
            data_type = f"{name}Properties"
            body = "".join(
                f"    {property.name}: {property.python_type}"
                + (f" = {property.field_spec}" if property.field_spec else "")
                + "\n"
                for property in properties
            )
            layout = layouts.get(body)
            if layout is None:
                layout = f"_Layout{len(layouts)}"
                layouts[body] = layout
                out.write(
                    "@dataclass(slots=True, unsafe_hash=True)\n"
                    f"class {layout}(MIOperationProperties):\n{body}\n"
                )
            out.write(f"class {data_type}({layout}):\n    __slots__ = ()\n\n")
        else:
            data_type = "MIOperationProperties"

        asmstring = instance["AsmString"]
        if "HasAVXVNNI" in (
            p["def"] for p in instance.get("Predicates", ())
        ) and name.startswith(("VPDPBUSD", "VPDPWSSD")):
            # The assembler defaults to EVEX for these overlapping
            # mnemonics. Preserve the selected VEX encoding.
            asmstring = "{{vex}|{vex}}\t" + asmstring

        traits = []
        for instance_trait, mi_trait in TRAITMAP:
            if instance.get(instance_trait, False):
                traits.append(mi_trait)

        supported.add(name)
        out.write(f"I_{name} = mioperation_name(\n")
        out.write(f"    name={as_str(name)},\n")
        out.write(f"    asmstring={as_str(asmstring) if asmstring else 'None'},\n")
        out.write(f"    properties_type={data_type},\n")
        out.write(f"    traits={as_tuple(traits)},\n")
        out.write('    namespace="x86",\n')
        if control_flow != "NONE":
            out.write(f"    control_flow=ControlFlowShape.{control_flow},\n")
        for name, opinit in opinfo.operands_results:
            out.write(f"    {name}={opinit},\n")
        out.write(")\n")
        out.write("\n")

    # Preserve the consumer's supported predicate set. Other predicates include
    # size preferences and execution mode, not just feature requirements.
    predicate_features = {
        "HasAVX512": "FeatureAVX512",
        "HasVLX": "FeatureVLX",
        "HasBWI": "FeatureBWI",
        "HasDQI": "FeatureDQI",
    }
    out.write(
        "\n# VEX instructions and their EVEX forms with supported feature predicates\n"
        "# (x86/evex.py). Forms with other predicates are not admitted.\n"
        "EVEX_FORMS: frozendict[MIOperationName, "
        "tuple[MIOperationName, tuple[X86Feature, ...]]] = frozendict({\n"
    )
    for vex_name, evex_name in sorted(evex_pairs(data).items()):
        if vex_name not in supported or evex_name not in supported:
            continue
        predicates = [p["def"] for p in data[evex_name].get("Predicates", [])]
        if any(p not in predicate_features for p in predicates):
            continue
        required = [f"X86Feature.{predicate_features[p]}" for p in predicates]
        out.write(f"    I_{vex_name}: (I_{evex_name}, {as_tuple(required)}),\n")
    out.write("})\n")
    write_instruction_groups(
        out, supported, (name for name in data if name in supported)
    )


if __name__ == "__main__":
    _main()
