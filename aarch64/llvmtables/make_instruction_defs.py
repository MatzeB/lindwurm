"""Write the listed real AArch64 instructions, rejecting unknown layouts."""

from __future__ import annotations

import json
import sys

from llvmtables import Record
from llvmtables.instruction_flags import apply_effects
from llvmtables.instructions import (
    constraints,
    implicit_registers,
    is_a,
    operand_def,
    operands,
    register_class,
)
from llvmtables.property_layouts import PropertyLayouts

from .make_register_defs import CLASSES

# Each family has unsigned scaled, signed unscaled and W/X index forms.
_MEMORY = (
    "LDRBB",
    "LDRHH",
    "LDRW",
    "LDRX",
    "LDRQ",
    "LDRSBW",
    "LDRSBX",
    "LDRSHW",
    "LDRSHX",
    "LDRSW",
    "STRBB",
    "STRHH",
    "STRW",
    "STRX",
    "STRQ",
    "LDRH",
    "STRH",
    "LDRS",
    "LDRD",
    "STRS",
    "STRD",
)
_WRITEBACK = (
    *(
        base + when
        for base in (
            *_MEMORY,
            "STPQ",
            "LDPQ",
            "STPD",
            "LDPD",
            "STPS",
            "LDPS",
            "STPX",
            "LDPX",
            "STPW",
            "LDPW",
            "LDPSW",
        )
        for when in ("pre", "post")
    ),
)
# A lane loaded into a vector, and a loaded lane in every lane, both off a
# base register alone.
LANE_LOADS = (
    *(f"LD1i{lane}" for lane in (8, 16, 32, 64)),
    *(
        f"LD1Rv{arrangement}"
        for arrangement in ("8b", "16b", "4h", "8h", "2s", "4s", "1d", "2d")
    ),
)

_MEMORY_OPCODES = (
    *LANE_LOADS,
    "STPQi",
    "LDPQi",
    "STPDi",
    "LDPDi",
    "STPSi",
    "LDPSi",
    "STPXi",
    "LDPXi",
    "STPWi",
    "LDPWi",
    "LDPSWi",
    *_WRITEBACK,
    *tuple(
        opcode
        for base in _MEMORY
        for opcode in (
            base + "ui",
            base[:2] + "U" + base[2:] + "i",
            base + "roW",
            base + "roX",
        )
    ),
)

# Acquiring loads, releasing stores, and the LSE read-modify-writes in their
# four orderings (none, A acquire, L release, AL both) and widths.
_ORDERED = (
    *(f"{base}{size}" for base in ("LDAR", "LDAPR", "STLR") for size in "BHWX"),
    *(f"STLUR{size}i" for size in "BHWX"),
)
_LSE = tuple(
    f"{base}{order}{size}"
    for base in (
        "CAS",
        "SWP",
        "LDADD",
        "LDCLR",
        "LDSET",
        "LDEOR",
        "LDSMAX",
        "LDSMIN",
        "LDUMAX",
        "LDUMIN",
    )
    for order in ("", "A", "L", "AL")
    for size in "BHWX"
)
ATOMIC_OPCODES = (*_ORDERED, *_LSE)

PREFETCH_OPCODES = ("PRFMui", "PRFUMi", "PRFMroW", "PRFMroX")

# SMOV: a lane sign-extended into W or X, as LLVM names the forms.
_SMOV_FORMS = ((8, 32), (8, 64), (16, 32), (16, 64), (32, 64))

_HORIZONTAL = tuple(
    f"{op}Vv{size // bits}i{bits}v"
    for op in ("ADD", "SMIN", "SMAX", "UMIN", "UMAX")
    for size in (64, 128)
    for bits in (8, 16, 32)
    if size != 2 * bits
)

OPCODES = (
    *_HORIZONTAL,
    *(f"{op}Pv2i32" for op in ("ADD", "SMIN", "SMAX", "UMIN", "UMAX")),
    "ADDPv2i64p",
    *(
        f"{op}{form}"
        for op in ("FMINNM", "FMAXNM", "FMIN", "FMAX")
        for form in ("Pv2i32p", "Pv2i64p", "Vv4i32v")
    ),
    "ADDPv16i8",
    "FMOVHr",
    "FMOVSr",
    "FMOVDr",
    "FMOVSi",
    "FMOVDi",
    "FMOVWSr",
    "FMOVXDr",
    "FMOVSWr",
    "FMOVDXr",
    "MOVID",
    "FCSELHrrr",
    "FCSELSrrr",
    "FCSELDrrr",
    "FMOVHi",
    "FMOVWHr",
    "FMOVHWr",
    *(
        f"{op}v{shape}"
        for op in (
            "FADD",
            "FSUB",
            "FMUL",
            "FDIV",
            "SCVTF",
            "UCVTF",
            "FCVTZS",
            "FCVTZU",
            "FCMEQ",
            "FCMGE",
            "FCMGT",
            "FNEG",
            "FABS",
            "FSQRT",
            "FRINTM",
            "FRINTP",
            "FRINTZ",
            "FRINTA",
            "FRINTX",
            "FRINTI",
            "FRINTN",
            "FMINNM",
            "FMAXNM",
            "FMIN",
            "FMAX",
            "FMLA",
            "FMLS",
        )
        for shape in ("2f32", "4f32", "2f64")
    ),
    *(
        f"{op}v{shape}_indexed"
        for op in ("FMUL", "FMLA", "FMLS")
        for shape in ("2i32", "4i32", "2i64")
    ),
    "DUPi32",
    *(f"FCMP{size}r{form}" for size in "HSD" for form in "ri"),
    *(f"FCCMP{size}rr" for size in "HSD"),
    *(f"{op}v1i64" for op in ("SCVTF", "UCVTF", "FCVTZS", "FCVTZU")),
    "FCMEQ64",
    "FCMGE64",
    "FCMGT64",
    "FCVTLv2i32",
    "FCVTNv2i32",
    "FCVTDSr",
    "FCVTSDr",
    *(f"FCVT{a}{b}r" for a, b in ("SH", "HS", "DH", "HD")),
    *(f"FRINT{mode}{size}r" for mode in "MPZAXIN" for size in "HSD"),
    *(f"{op}{size}rr" for op in ("FMINNM", "FMAXNM", "FMIN", "FMAX") for size in "HSD"),
    *(f"FCVTASU{gpr}{fpr}r" for gpr in "WX" for fpr in "HSD"),
    *(
        f"{op}U{gpr}{fpr}ri"
        for op in ("SCVTF", "UCVTF")
        for gpr in "WX"
        for fpr in "HSD"
    ),
    *(
        f"{op}U{gpr}{fpr}r"
        for op in ("FCVTZS", "FCVTZU")
        for gpr in "WX"
        for fpr in "HSD"
    ),
    "DUPi64",
    "TBLv16i8One",
    "TBLv8i8One",
    "TBXv16i8One",
    "TBXv8i8One",
    "INSvi8lane",
    "INSvi16lane",
    "INSvi32lane",
    "INSvi64lane",
    *(
        f"{op}{size}rr"
        for op in ("FADD", "FSUB", "FMUL", "FDIV", "FNMUL")
        for size in "HSD"
    ),
    *(f"{op}{size}r" for op in ("FNEG", "FABS", "FSQRT") for size in "HSD"),
    *(
        f"{op}{size}rrr"
        for op in ("FMADD", "FMSUB", "FNMADD", "FNMSUB")
        for size in "HSD"
    ),
    *(f"XTNv{64 // bits}i{bits}" for bits in (8, 16, 32)),
    *(
        f"SHRNv{size // bits}i{bits}_shift"
        for size in (64, 128)
        for bits in (8, 16, 32)
    ),
    *(
        f"{op}v{size // bits}i{bits}_v{64 // bits}i{2 * bits}"
        for op in ("SMULL", "UMULL", "SMLAL", "UMLAL", "SMLSL", "UMLSL")
        for size in (64, 128)
        for bits in (8, 16, 32)
    ),
    *(
        f"{op}v{size // bits}i{bits}_shift"
        for op in ("SSHLL", "USHLL")
        for size in (64, 128)
        for bits in (8, 16, 32)
    ),
    *(f"{op}v{n}i8" for op in ("NOT", "BSL", "BIF", "BIT") for n in (8, 16)),
    *(
        f"{op}v{size // bits}i{bits}"
        for op in ("CMEQ", "CMGE", "CMGT", "CMHS", "CMHI", "CMTST")
        for size in (64, 128)
        for bits in (8, 16, 32, 64)
    ),
    # Compares with zero.
    *(
        f"{op}v{size // bits}i{bits}rz"
        for op in ("CMEQ", "CMGE", "CMGT", "CMLE", "CMLT")
        for size in (64, 128)
        for bits in (8, 16, 32, 64)
    ),
    *(
        f"{op}v{shape}rz"
        for op in ("FCMEQ", "FCMGE", "FCMGT", "FCMLE", "FCMLT")
        for shape in ("1i64", "2i32", "4i32", "2i64")
    ),
    "EXTv8i8",
    "EXTv16i8",
    *(
        f"{op}{part}v{size // bits}i{bits}"
        for op in ("ZIP", "UZP", "TRN")
        for part in (1, 2)
        for size in (64, 128)
        for bits in (8, 16, 32, 64)
        if size != bits
    ),
    *(
        f"{op}v{lanes}i8"
        for op in ("AND", "ORR", "EOR", "REV16", "REV32", "REV64", "RBIT", "CNT")
        for lanes in (8, 16)
    ),
    # Pairwise widening sums of CNT's byte counts for wider lanes.
    *(
        f"UADDLPv{size // bits}i{bits}_v{size // (2 * bits)}i{2 * bits}"
        for size in (64, 128)
        for bits in (8, 16, 32)
    ),
    *(
        f"{op}v{size // bits}i{bits}"
        for op in (
            "ADD",
            "SUB",
            "UQADD",
            "UQSUB",
            "SQADD",
            "SQSUB",
            "MUL",
            "MLA",
            "MLS",
            "NEG",
            "USHL",
            "SSHL",
            "ABS",
            "SMAX",
            "SMIN",
            "UMAX",
            "UMIN",
            "CLZ",
        )
        for size in (64, 128)
        for bits in (8, 16, 32, 64)
        if bits != 64
        or op not in ("MUL", "MLA", "MLS", "SMAX", "SMIN", "UMAX", "UMIN", "CLZ")
    ),
    *(
        f"{op}v{size // bits}i{bits}_shift"
        for op in ("SHL", "SSHR", "USHR", "SRI", "SSRA", "USRA")
        for size in (64, 128)
        for bits in (8, 16, 32, 64)
        if bits != size
    ),
    "MOVIv16b_ns",
    "MOVIv8b_ns",
    "MOVIv2d_ns",
    "MOVIv2i32",
    "MOVIv4i32",
    "MOVIv4i16",
    "MOVIv8i16",
    "MOVIv2s_msl",
    "MOVIv4s_msl",
    "MVNIv2i32",
    "MVNIv4i32",
    "MVNIv4i16",
    "MVNIv8i16",
    "MVNIv2s_msl",
    "MVNIv4s_msl",
    "FMOVv2f32_ns",
    "FMOVv4f32_ns",
    "FMOVv2f64_ns",
    *(
        f"DUPv{size // lane}i{lane}{kind}"
        for size in (64, 128)
        for lane in (8, 16, 32, 64)
        if size != lane
        for kind in ("gpr", "lane")
    ),
    *(f"UMOVvi{lane}" for lane in (8, 16, 32, 64)),
    *(f"SMOVvi{lane}to{width}" for lane, width in _SMOV_FORMS),
    *(f"INSvi{lane}gpr" for lane in (8, 16, 32, 64)),
    *PREFETCH_OPCODES,
    *_MEMORY_OPCODES,
    *ATOMIC_OPCODES,
    "DMB",
    "ADRP",
    "ADDWrs",
    "ADDXrs",
    "ADDWrx",
    "ADDXrx",
    "ADDWri",
    "ADDXri",
    "SUBWrs",
    "SUBXrs",
    "SUBWrx",
    "SUBXrx",
    "SUBWri",
    "SUBXri",
    "SUBSWrs",
    "SUBSXrs",
    "SUBSWrx",
    "SUBSXrx",
    "ANDWrs",
    "ANDXrs",
    "ANDWri",
    "ANDXri",
    "ORRWrs",
    "ORRXrs",
    "ORRWri",
    "ORRXri",
    "EORWrs",
    "EORXrs",
    "ORNWrs",
    "ORNXrs",
    "BICWrs",
    "BICXrs",
    "EONWrs",
    "EONXrs",
    "EORWri",
    "EORXri",
    "UBFMWri",
    "UBFMXri",
    "SBFMWri",
    "SBFMXri",
    "BFMWri",
    "BFMXri",
    "EXTRWrri",
    "EXTRXrri",
    "LSLVWr",
    "LSLVXr",
    "LSRVWr",
    "LSRVXr",
    "ASRVWr",
    "ASRVXr",
    "RORVWr",
    "RORVXr",
    "RBITWr",
    "RBITXr",
    "XPACI",
    "CRC32Brr",
    "CRC32Hrr",
    "CRC32Wrr",
    "CRC32Xrr",
    "CRC32CBrr",
    "CRC32CHrr",
    "CRC32CWrr",
    "CRC32CXrr",
    "CLZWr",
    "CLZXr",
    "REV16Wr",
    "REVWr",
    "REVXr",
    "CSNEGWr",
    "CSNEGXr",
    "MADDWrrr",
    "MADDXrrr",
    "MSUBWrrr",
    "MSUBXrrr",
    "UMULHrr",
    "SMULHrr",
    "UMADDLrrr",
    "SMADDLrrr",
    "UMSUBLrrr",
    "SMSUBLrrr",
    "SDIVWr",
    "SDIVXr",
    "UDIVWr",
    "UDIVXr",
    "MOVNWi",
    "MOVNXi",
    "MOVZWi",
    "MOVZXi",
    "MOVKWi",
    "MOVKXi",
    "ADDSWri",
    "ADDSXri",
    "ANDSWri",
    "ANDSXri",
    "ANDSWrs",
    "ANDSXrs",
    "BICSWrs",
    "BICSXrs",
    "ADDSWrs",
    "ADDSXrs",
    "ADCSWr",
    "ADCSXr",
    "ADCWr",
    "ADCXr",
    "SBCSWr",
    "SBCSXr",
    "SBCWr",
    "SBCXr",
    "ADDSWrx",
    "ADDSXrx",
    "SUBSWri",
    "SUBSXri",
    "CCMPWi",
    "CCMPXi",
    "CCMPWr",
    "CCMPXr",
    "CCMNWi",
    "CCMNXi",
    "CSELWr",
    "CSELXr",
    "CSINCWr",
    "CSINCXr",
    "CSINVWr",
    "CSINVXr",
    "B",
    "Bcc",
    "CBZW",
    "CBZX",
    "CBNZW",
    "CBNZX",
    "TBZW",
    "TBZX",
    "TBNZW",
    "TBNZX",
    "BR",
    "RET",
)

# Split the two machine operands hidden in a shifted or extended register.
_MODIFIED = {
    "arith_extended_reg32_i32": ("extend", "ExtendOperand('extend', 6)"),
    "arith_extended_reg32_i64": ("extend", "ExtendOperand('extend', 6)"),
    "arith_extended_reg32to64_i64": ("extend", "ExtendOperand('extend', 6)"),
    "arith_shifted_reg32": ("shift", "ShiftOperand('shift', 32, False)"),
    "arith_shifted_reg64": ("shift", "ShiftOperand('shift', 64, False)"),
    "logical_shifted_reg32": ("shift", "ShiftOperand('shift', 32, True)"),
    "logical_shifted_reg64": ("shift", "ShiftOperand('shift', 64, True)"),
}
_IMMEDIATES = {
    "logical_vec_hw_shift": (1, 8),
    "logical_vec_shift": (2, 8),
    "prfop": (5, 1),
    "tbz_imm0_31_diag": (5, 1),
    "ccode": (4, 1),
    "imm32_0_15": (4, 1),
    "imm32_0_31": (5, 1),
    "imm0_31": (5, 1),
    "imm0_63": (6, 1),
    "imm0_255": (8, 1),
    "movimm32_imm": (16, 1),
    "movimm32_shift": (1, 16),
    "movimm64_shift": (2, 16),
    "barrier_op": (4, 1),
    # MOVI D: each bit sets one byte of the result.
    "simdimmtype10": (8, 1),
}


def write_instruction(
    name: str,
    data: dict[str, Record],
    flags: dict[str, list[str]],
    layouts: PropertyLayouts,
    *,
    low_lane: bool = False,
) -> None:
    record = data[name]
    apply_effects(name, record, flags)
    if low_lane:
        # A lane in the low 64 bits can use a D value directly. INS also
        # writes the high half back unchanged, but that part is dead.
        name += "_D"
    ties, early, unknown = constraints(record)
    # A write-back result is the base register, tied, and must not share a
    # register with the transferred ones (LLVM's early clobber).
    if name in _WRITEBACK and early == ["wback"]:
        early = []
        early_clobber = {"wback"}
    else:
        early_clobber = set()
    if early or unknown or record["isPseudo"] or not is_a(record, "AArch64Inst"):
        raise ValueError(f"{name}: unsupported instruction or constraints")
    # Branch destinations are CFG edges. RET's exit edge carries state; BR's
    # edges are the possible targets of an `indirectbr`.
    flow = {"RET": "EXIT", "B": "JUMP", "Bcc": "CONDITIONAL", "BR": "INDIRECT"}.get(
        name
    )
    if name.startswith(("CBZ", "CBNZ", "TBZ", "TBNZ")):
        flow = "CONDITIONAL"
    memory = name.removesuffix("_D") in _MEMORY_OPCODES
    # Atomic accesses and the barrier have effects LLVM marks as side effects;
    # the state chain orders them.
    ordered = name in ATOMIC_OPCODES or name == "DMB"
    loads = (memory and name.startswith("LD")) or (
        ordered and not name.startswith("ST")
    )
    stores = (memory and name.startswith("ST")) or (
        ordered and not name.startswith(("LDAR", "LDAPR"))
    )
    if (
        bool(record["mayLoad"]) != loads
        or bool(record["mayStore"]) != stores
        or (
            flow is None
            and (
                (
                    record["hasSideEffects"]
                    and not ordered
                    and name not in PREFETCH_OPCODES
                )
                or record["isTerminator"]
                or record["isCall"]
            )
        )
    ):
        raise ValueError(f"{name}: unsupported effects")
    specs: list[str] = []
    fields: list[str] = []
    types: dict[str, str] = {}
    inputs: dict[str, int] = {}
    for arg, key in operands(record, "ins"):
        kind = operand_def(arg)
        if key is None or (kind not in _MODIFIED and arg["kind"] != "def"):
            raise ValueError(f"{name}: unsupported input {arg}")
        if flow and kind in ("am_b_target", "am_brcond", "am_tbrcond"):
            continue
        if kind == "i32imm" and name in ("EXTv8i8", "EXTv16i8"):
            bits = 3 if name == "EXTv8i8" else 4
            specs.append(f"OP_{key}=ImmediateOperand({key!r}, {bits})")
            fields.append(key)
            continue
        if kind == "tbz_imm32_63":
            specs.append(f"OP_{key}=ImmediateOperand({key!r}, 6, minimum=32)")
            fields.append(key)
            continue
        if kind == "adrplabel":
            specs.append(f"OP_{key}=PageOperand({key!r})")
            fields.append(key)
            types[key] = "PageReference"
            continue
        if kind in ("simm7s4", "simm7s8", "simm7s16"):
            step = int(kind.removeprefix("simm7s"))
            specs.append(f"OP_{key}=ImmediateOperand({key!r},7,{step},signed=True)")
            fields.append(key)
            continue
        if kind == "simm9" or kind in (
            "uimm12s1",
            "uimm12s2",
            "uimm12s4",
            "uimm12s8",
            "uimm12s16",
        ):
            bits = 9 if kind == "simm9" else 12
            step = 1 if bits == 9 else int(kind.removeprefix("uimm12s"))
            operand = "ImmediateOperand"
            if bits == 12:
                operand = "LowOperand"
                types[key] = "int | PageReference"
            specs.append(
                f"OP_{key}={operand}({key!r},{bits},{step},signed={bits == 9})"
            )
            fields.append(key)
            continue
        if kind.startswith(("ro_Wextend", "ro_Xextend")):
            if (
                data[kind]["MIOperandInfo"]["printable"]
                != "(ops i32imm:$signed, i32imm:$doshift)"
            ):
                raise ValueError(f"{name}: unsupported extension {kind}")
            for field in ("signed", "doshift"):
                specs.append(f"OP_{field}=ImmediateOperand({field!r}, 1)")
                fields.append(field)
            continue
        if kind in ("fpimm16", "fpimm32", "fpimm64", "fpimm8"):
            specs.append(f"OP_{key}=FPImmediateOperand({key!r}, 8)")
            fields.append(key)
            continue
        if kind in ("logical_imm32", "logical_imm64"):
            width = 32 if kind == "logical_imm32" else 64
            specs.append(f"OP_{key}=LogicalImmediateOperand({key!r}, {width})")
            fields.append(key)
            continue
        if kind == "move_vec_shift":
            # MSL admits 8 and 16 only. Encode the choice as a single bit.
            specs.append(f"OP_{key}=ImmediateOperand({key!r}, 1)")
            fields.append(key)
            continue
        if kind.startswith(("vecshiftL", "vecshiftR")):
            # A narrowing shift counts up to half its source lane.
            narrow = kind.endswith("Narrow")
            width = int(kind[9:].removesuffix("Narrow")) >> narrow
            bits = width.bit_length() - 1
            # Right shift counts 1..width use 0..width-1 in MIR.
            specs.append(f"OP_{key}=ImmediateOperand({key!r}, {bits})")
            fields.append(key)
            continue
        if kind.startswith("VectorIndex"):
            bits = 4 - "BHSD".index(kind[-1]) - low_lane
            specs.append(f"OP_{key}=ImmediateOperand({key!r},{bits})")
            fields.append(key)
            continue
        if kind in _IMMEDIATES:
            bits, step = _IMMEDIATES[kind]
            specs.append(f"OP_{key}=ImmediateOperand({key!r}, {bits}, {step})")
            fields.append(key)
            continue
        if kind in ("addsub_shifted_imm32", "addsub_shifted_imm64"):
            operand = "ImmediateOperand"
            if name == "ADDXri":
                operand = "LowOperand"
                types[key] = "int | PageReference"
            specs.extend(
                [
                    f"OP_{key}={operand}({key!r}, 12)",
                    "OP_shift=ImmediateOperand('shift',1,12)",
                ]
            )
            fields.extend((key, "shift"))
            continue
        cls = register_class(data, data[kind])["!name"]
        # Only the indexed factor takes its lane from a D register.
        if (
            low_lane
            and cls == "FPR128"
            and (not name.endswith("_indexed_D") or key == "Rm")
        ):
            cls = "FPR64"
        # A base register that only takes a zero offset, which is all
        # selection gives it.
        if cls == "GPR64sp0":
            cls = "GPR64sp"
        if kind in _MODIFIED:
            cls = data[kind]["MIOperandInfo"]["args"][0][0]["def"]
            field, _ = _MODIFIED[kind]
            if arg.get("args") != [[None, "Rm"], [None, field]]:
                raise ValueError(f"{name}: unsupported register operand {arg}")
            key = "Rm"
        if cls not in CLASSES:
            raise ValueError(f"{name}: unsupported input {kind}")
        specs.append(f"OP_{key}=ReadRegister({key!r}, {len(inputs)}, r.CLS_{cls})")
        inputs[key] = len(inputs)
        if kind in _MODIFIED:
            field, spec = _MODIFIED[kind]
            specs.append(f"OP_{field}={spec}")
            fields.append(field)
    for reg in implicit_registers(record, "Uses"):
        if reg == "FPCR":
            # The rounding mode and the other controls, which no selected
            # code changes: strictfp is refused, as the x86 MXCSR use.
            continue
        if reg != "NZCV":
            raise ValueError(f"{name}: unsupported implicit use")
        specs.append(f"OP_NZCV=ReadRegister(None,{len(inputs)}, r.R_NZCV)")
    outputs = operands(record, "outs")
    for i, (arg, key) in enumerate(outputs):
        kind = operand_def(arg)
        cls = register_class(data, data[kind])["!name"]
        # Horizontal operations write a scalar B, H or S and clear
        # the rest. Keep the result in D through the low-lane transfer.
        if name in _HORIZONTAL:
            cls = "FPR64"
        if (
            low_lane
            and cls == "FPR128"
            and name.startswith(("INSvi", "USHLL", "SSHLL", "LD1i"))
        ):
            cls = "FPR64"
        if cls not in CLASSES or key is None or arg["kind"] != "def":
            raise ValueError(f"{name}: unsupported result {kind}")
        tied = inputs[ties[key]] if key in ties else None
        clobber = ", early_clobber=True" if key in early_clobber else ""
        specs.append(
            f"RES_{key}=WriteRegister({key!r}, {i}, r.CLS_{cls}, "
            f"tied_to={tied}{clobber})"
        )
    defs = [
        reg
        for reg in implicit_registers(record, "Defs")
        # The cumulative exception flags, which nothing reads either.
        if reg != "FPSR"
    ]
    for i, reg in enumerate(defs, len(outputs)):
        if reg != "NZCV":
            raise ValueError(f"{name}: unsupported definition {reg}")
        specs.append(f"RES_{reg}=WriteRegister(None, {i}, r.R_{reg})")
    if memory or ordered or name in PREFETCH_OPCODES:
        specs.append(f"OP_state=ReadState(None,{len(inputs)})")
        specs.append(f"RES_state=WriteState(None,{len(outputs)})")
    properties = "MemoryProperties" if memory else "MIOperationProperties"
    if fields:
        base = "MemoryProperties" if memory else "MIOperationProperties"
        properties = f"{name}Properties"
        body = "".join(f"    {field}: {types.get(field, 'int')}\n" for field in fields)
        print(layouts.declare(properties, base, body))
    print(
        f"I_{name}=mioperation_name(name={name!r}, asmstring={record['AsmString']!r}, "
        f"namespace='aarch64', properties_type={properties},"
    )
    if flow:
        print(f"traits=(TERMINATOR,), control_flow=ControlFlowShape.{flow},")
    else:
        print("traits=(),")
    print(", ".join(specs), ")")


# A short extension only reads D and only its low D result is used.
_LOW_EXTENDS = frozenset(
    f"{op}v{64 // bits}i{bits}_shift" for op in ("SSHLL", "USHLL") for bits in (8, 16)
)


def main() -> None:
    data = json.load(sys.stdin)
    with open(sys.argv[1], encoding="utf-8") as file:
        flags = json.load(file)
    print("""# Generated by aarch64.llvmtables.make_instruction_defs.
from __future__ import annotations
from dataclasses import dataclass
from ir.ir import TERMINATOR
from mir.mioperation import (ControlFlowShape, MIOperationProperties,
    ReadRegister, WriteRegister, ReadState, WriteState, mioperation_name)
from aarch64.operands import (FPImmediateOperand, ImmediateOperand,
    LogicalImmediateOperand, ShiftOperand,
    PageOperand,LowOperand,PageReference,MemoryProperties,ExtendOperand)
from aarch64.gen import registers as r
""")
    layouts = PropertyLayouts()
    for name in OPCODES:
        write_instruction(name, data, flags, layouts)
        if (
            name.startswith(("UMOVvi", "SMOVvi", "INSvi", "XTNv", "LD1i"))
            or name.endswith(("lane", "_indexed"))
            or name == "DUPi32"
            or name in _LOW_EXTENDS
        ):
            write_instruction(name, data, flags, layouts, low_lane=True)


if __name__ == "__main__":
    main()
