"""Generate opcode-object policy tables from supported LLVM instruction names.

Prefix rules belong here rather than in compiler hot paths: emitted tables
reference I_ objects directly. Approximate latency and fusion classifications
are backend policy, not new scheduling information inferred from LLVM.
FMA and vector relations cover the families used by reload folding only.
"""

from __future__ import annotations

import re
from collections.abc import Iterable
from itertools import combinations, product
from typing import TextIO

# Packed 16-byte memory forms for vector selection and reload/pool folding.
_PACKED_MEMORY_FORMS: dict[str, str] = {
    "VPSLLVDrr": "VPSLLVDrm",
    "VPSLLVQrr": "VPSLLVQrm",
    "VPSRLVDrr": "VPSRLVDrm",
    "VPSRLVQrr": "VPSRLVQrm",
    "VPSRAVDrr": "VPSRAVDrm",
    "ADDPSrr": "ADDPSrm",
    "ADDPDrr": "ADDPDrm",
    "SUBPSrr": "SUBPSrm",
    "SUBPDrr": "SUBPDrm",
    "MULPSrr": "MULPSrm",
    "MULPDrr": "MULPDrm",
    "DIVPSrr": "DIVPSrm",
    "DIVPDrr": "DIVPDrm",
    "MINPSrr": "MINPSrm",
    "MINPDrr": "MINPDrm",
    "MAXPSrr": "MAXPSrm",
    "MAXPDrr": "MAXPDrm",
    "ANDPSrr": "ANDPSrm",
    "ORPSrr": "ORPSrm",
    "XORPSrr": "XORPSrm",
    "PADDBrr": "PADDBrm",
    "PADDWrr": "PADDWrm",
    "PADDDrr": "PADDDrm",
    "PADDQrr": "PADDQrm",
    "PADDSBrr": "PADDSBrm",
    "PADDSWrr": "PADDSWrm",
    "PADDUSBrr": "PADDUSBrm",
    "PADDUSWrr": "PADDUSWrm",
    "PSUBBrr": "PSUBBrm",
    "PSUBWrr": "PSUBWrm",
    "PSUBDrr": "PSUBDrm",
    "PSUBQrr": "PSUBQrm",
    "PSUBSBrr": "PSUBSBrm",
    "PSUBSWrr": "PSUBSWrm",
    "PSUBUSBrr": "PSUBUSBrm",
    "PSUBUSWrr": "PSUBUSWrm",
    "PMULLWrr": "PMULLWrm",
    "PMULHWrr": "PMULHWrm",
    "PMULHUWrr": "PMULHUWrm",
    "PMULUDQrr": "PMULUDQrm",
    "PMULLDrr": "PMULLDrm",
    "VPMULLQZ128rr": "VPMULLQZ128rm",
    "VPROLVDZ128rr": "VPROLVDZ128rm",
    "VPROLVQZ128rr": "VPROLVQZ128rm",
    "VPRORVDZ128rr": "VPRORVDZ128rm",
    "VPRORVQZ128rr": "VPRORVQZ128rm",
    "VPMULTISHIFTQBZ128rr": "VPMULTISHIFTQBZ128rm",
    "PMADDUBSWrr": "PMADDUBSWrm",
    "PMADDWDrr": "PMADDWDrm",
    "PMULDQrr": "PMULDQrm",
    "PCMPEQBrr": "PCMPEQBrm",
    "PCMPEQWrr": "PCMPEQWrm",
    "PCMPEQDrr": "PCMPEQDrm",
    "PCMPEQQrr": "PCMPEQQrm",
    "PCMPGTBrr": "PCMPGTBrm",
    "PCMPGTWrr": "PCMPGTWrm",
    "PCMPGTDrr": "PCMPGTDrm",
    "PCMPGTQrr": "PCMPGTQrm",
    "PMINSBrr": "PMINSBrm",
    "PMINSWrr": "PMINSWrm",
    "PMINSDrr": "PMINSDrm",
    "PMINUBrr": "PMINUBrm",
    "PMINUWrr": "PMINUWrm",
    "PMINUDrr": "PMINUDrm",
    "PMAXSBrr": "PMAXSBrm",
    "PMAXSWrr": "PMAXSWrm",
    "PMAXSDrr": "PMAXSDrm",
    "PMAXUBrr": "PMAXUBrm",
    "PMAXUWrr": "PMAXUWrm",
    "PMAXUDrr": "PMAXUDrm",
    "ANDNPSrr": "ANDNPSrm",
    "PSHUFBrr": "PSHUFBrm",
    "PUNPCKLDQrr": "PUNPCKLDQrm",
    # Target intrinsics (x86/isel/simd_intrinsics.py).
    "PACKSSWBrr": "PACKSSWBrm",
    "PACKSSDWrr": "PACKSSDWrm",
    "PACKUSWBrr": "PACKUSWBrm",
    "PACKUSDWrr": "PACKUSDWrm",
    "PSADBWrr": "PSADBWrm",
    "PMULHRSWrr": "PMULHRSWrm",
    "PAVGBrr": "PAVGBrm",
    "PAVGWrr": "PAVGWrm",
    "PSIGNBrr": "PSIGNBrm",
    "PSIGNWrr": "PSIGNWrm",
    "PSIGNDrr": "PSIGNDrm",
    "PHADDWrr": "PHADDWrm",
    "PHADDDrr": "PHADDDrm",
    "PHADDSWrr": "PHADDSWrm",
    "PHSUBWrr": "PHSUBWrm",
    "PHSUBDrr": "PHSUBDrm",
    "PHSUBSWrr": "PHSUBSWrm",
    "HADDPSrr": "HADDPSrm",
    "HADDPDrr": "HADDPDrm",
    "HSUBPSrr": "HSUBPSrm",
    "HSUBPDrr": "HSUBPDrm",
    "VPERMILPSrr": "VPERMILPSrm",
    "VPERMILPDrr": "VPERMILPDrm",
}

# Approximate latencies, with longest/most specific prefixes first.
_PREFIX_LATENCY = (
    ("SQRTS", 18),
    ("SQRTP", 18),
    ("DIVSS", 11),
    ("DIVPS", 11),
    ("DIVSD", 14),
    ("DIVPD", 14),
    ("IDIV", 25),
    ("DIV", 25),
    ("IMUL", 3),
    ("MULX", 4),
    ("MUL", 4),
    ("PMUL", 5),
    ("ADDS", 4),
    ("ADDP", 4),
    ("SUBS", 4),
    ("SUBP", 4),
    ("MINS", 4),
    ("MINP", 4),
    ("MAXS", 4),
    ("MAXP", 4),
    ("FMADD", 4),
    ("FMSUB", 4),
    ("FNMADD", 4),
    ("FNMSUB", 4),
    ("CVT", 5),
    ("UCOMIS", 3),
    ("COMIS", 3),
    ("POPCNT", 3),
    ("LZCNT", 3),
    ("TZCNT", 3),
    ("BSF", 3),
    ("BSR", 3),
    ("CRC32", 3),
    ("PDEP", 3),
    ("PEXT", 3),
)


def _latency(name: str) -> int:
    name = name.removeprefix("V")
    for prefix, latency in _PREFIX_LATENCY:
        if name.startswith(prefix):
            if prefix == "MUL" and name[3:4] in ("S", "P"):
                return 4
            return latency
    return 1


def _fusion_kinds() -> dict[str, str]:
    return {
        f"{prefix}{bits}{form}": kind
        for prefixes, kind, forms in (
            (("TEST",), "test", ("rr", "mr", "ri", "ri32", "i8", "i16", "i32")),
            (
                ("CMP",),
                "cmp",
                ("rr", "mr", "rm", "ri", "ri8", "ri32", "i8", "i16", "i32"),
            ),
            (("AND",), "test", ("rr", "rm", "ri", "ri8", "ri32", "i8", "i16", "i32")),
            (
                ("ADD", "SUB"),
                "cmp",
                ("rr", "rm", "ri", "ri8", "ri32", "i8", "i16", "i32"),
            ),
            (("INC", "DEC"), "inc", ("r", "r_alt")),
        )
        for prefix in prefixes
        for bits in (8, 16, 32, 64)
        for form in forms
    }


# The register widths of the packed forms: XMM, YMM and ZMM.
_VECTOR_WIDTHS = (128, 256, 512)


def _vector_form(name: str, bits: int, supported: set[str]) -> str | None:
    """The VEX form of a 128-bit instruction (`bits` 128), its 256-bit form (a
    `Y` before the operand kinds, `Z256` for `Z128` in an EVEX one) or its
    512-bit EVEX form (`Z` in either place), where one exists."""
    stem = name.rstrip("rmi")
    form = name[len(stem) :]
    if stem.endswith("Z128"):
        target = stem[:-4] + {128: "Z128", 256: "Z256", 512: "Z"}[bits] + form
    else:
        if not stem.startswith("V"):
            stem = "V" + stem
        target = stem + {128: "", 256: "Y", 512: "Z"}[bits] + form
    return target if target in supported else None


def _fma_forms(
    supported: set[str],
) -> dict[tuple[str, bool, bool], tuple[str, str, str]]:
    """213 register/addend and 132 factor forms by precision and sign pair.

    The signs select FMADD/FMSUB/FNMADD/FNMSUB without changing rounding.
    """
    result: dict[tuple[str, bool, bool], tuple[str, str, str]] = {}
    for precision in ("SS", "SD", "PS", "PD"):
        for negative_product in (False, True):
            for negative_addend in (False, True):
                stem = "VFN" if negative_product else "VF"
                stem += "MSUB" if negative_addend else "MADD"
                forms = (
                    f"{stem}213{precision}r",
                    f"{stem}213{precision}m",
                    f"{stem}132{precision}m",
                )
                assert all(form in supported for form in forms), forms
                result[precision, negative_product, negative_addend] = forms
    return result


def _opcode_tuple(names: Iterable[str]) -> str:
    return "(" + "".join(f"I_{name}, " for name in names) + ")"


def _emit_map(
    out: TextIO, name: str, annotation: str, items: Iterable[tuple[str, str]]
) -> None:
    out.write(f"\n{name}: frozendict[{annotation}] = frozendict({{\n")
    out.writelines(f"    {key}: {value},\n" for key, value in items)
    out.write("})\n")


def _emit_set(out: TextIO, name: str, opcodes: Iterable[str]) -> None:
    out.write(f"\n{name}: frozenset[MIOperationName] = frozenset((\n")
    out.writelines(f"    I_{opcode},\n" for opcode in opcodes)
    out.write("))\n")


_FMA_ENCODING = re.compile(
    r"VF(N?MADD|N?MSUB|MADDSUB|MSUBADD)(132|213|231)"
    r"(SS|SD|PS|PD)(Y|Z128|Z256|Z)?([rm])(_Int)?"
)


def _fma_encodings(instruction_order: Iterable[str]) -> Iterable[tuple[str, str]]:
    for name in instruction_order:
        match = _FMA_ENCODING.fullmatch(name)
        if match is not None:
            family, order, element, width, form, intrinsic = match.groups("")
            yield (
                f"I_{name}",
                repr((family, order, element, width, form, bool(intrinsic))),
            )


def write_instruction_groups(
    out: TextIO, supported: set[str], instruction_order: Iterable[str]
) -> None:
    """Emit reference-based policy tables after all I_ definitions exist."""
    out.write("\n# Backend policy groups (x86/llvmtables/instruction_groups.py).\n")
    _write_vector_selection(out, supported)
    _write_memory_selection(out, supported)
    _write_x87_layout_names(out, supported)
    _emit_map(
        out,
        "MACRO_FUSION_KINDS",
        "MIOperationName, str",
        (
            (f"I_{name}", repr(kind))
            for name, kind in _fusion_kinds().items()
            if name in supported
        ),
    )
    for name, prefixes in (
        ("INTEGER_COMPARISONS", ("CMP", "TEST")),
        ("CARRY_FLAG_USERS", ("ADC", "SBB", "SETB_C")),
        ("LATENCY_SCALAR_MOVES", ("MOV",)),
        (
            "X87_STACK_BARRIERS",
            ("FLD", "FST", "FILD", "FIST", "FUCOM", "FCOM", "FXCH", "EMMS"),
        ),
    ):
        _emit_set(
            out, name, (op for op in sorted(supported) if op.startswith(prefixes))
        )
    _emit_map(
        out,
        "INSTRUCTION_LATENCIES",
        "MIOperationName, int",
        (
            (f"I_{name}", str(_latency(name)))
            for name in sorted(supported)
            if _latency(name) != 1
        ),
    )

    # Require explicit pairs to remain supported instead of silently dropping
    # a renamed/removed opcode. Their order is the reload-fold policy's order.
    assert all(
        name in supported for pair in _PACKED_MEMORY_FORMS.items() for name in pair
    )
    _emit_map(
        out,
        "PACKED_MEMORY_FORMS",
        "MIOperationName, MIOperationName",
        (
            (f"I_{register}", f"I_{memory}")
            for register, memory in _PACKED_MEMORY_FORMS.items()
        ),
    )
    fma = _fma_forms(supported)
    _emit_map(
        out,
        "FMA_FORMS",
        "tuple[str, bool, bool], "
        "tuple[MIOperationName, MIOperationName, MIOperationName]",
        ((repr(key), _opcode_tuple(forms)) for key, forms in fma.items()),
    )
    fma_231 = {
        register.replace("213", "231"): addend.replace("213", "231")
        for register, addend, _factor in fma.values()
    }
    assert all(name in supported for pair in fma_231.items() for name in pair)
    _emit_map(
        out,
        "FMA_231_MEMORY_FORMS",
        "MIOperationName, MIOperationName",
        ((f"I_{reg}", f"I_{mem}") for reg, mem in fma_231.items()),
    )
    roots = {name for pair in _PACKED_MEMORY_FORMS.items() for name in pair}
    roots.update(name for forms in fma.values() for name in forms)
    roots.update(name for pair in fma_231.items() for name in pair)
    vector_forms = {
        (name, bits): form
        for name in sorted(roots)
        for bits in _VECTOR_WIDTHS
        if (form := _vector_form(name, bits, supported)) is not None
    }
    _emit_map(
        out,
        "RELOAD_VECTOR_FORMS",
        "tuple[MIOperationName, int], MIOperationName",
        (
            (f"(I_{name}, {bits})", f"I_{target}")
            for (name, bits), target in vector_forms.items()
        ),
    )
    swapped = {
        form
        for register, addend, _factor in fma.values()
        for base in (register, addend)
        for bits in _VECTOR_WIDTHS
        if (form := vector_forms.get((base, bits))) is not None
    }
    _emit_set(out, "FMA_SWAPPED_FACTORS", sorted(swapped))
    commuted: dict[str, str] = {}
    for register, _addend, factor in fma.values():
        for base in (register, factor):
            other = base.replace("213", "231").replace("132", "231")
            assert other in supported, other
            for bits in _VECTOR_WIDTHS:
                left, right = (
                    vector_forms.get((base, bits)),
                    vector_forms.get((other, bits)),
                )
                if left is not None and right is not None:
                    commuted[left], commuted[right] = right, left
    _emit_map(
        out,
        "FMA_COMMUTED",
        "MIOperationName, MIOperationName",
        ((f"I_{left}", f"I_{right}") for left, right in commuted.items()),
    )

    _emit_map(
        out,
        "FMA_ENCODINGS",
        "MIOperationName, tuple[str, str, str, str, str, bool]",
        _fma_encodings(instruction_order),
    )


def _write_vector_selection(out: TextIO, supported: set[str]) -> None:
    """Emit width and intrinsic form relations used by vector selection."""
    overrides = {
        "VCVTUDQ2PSZ128rr": "VCVTUDQ2PSZ256rr",
        "VCVTUDQ2PDZ128rr": "VCVTUDQ2PDZ256rr",
        "VCVTTPS2UDQZ128rr": "VCVTTPS2UDQZ256rr",
        "VCVTTPD2UDQZ128rr": "VCVTTPD2UDQZ256rr",
        "PBLENDVBrr0": "VPBLENDVBYrrr",
        "VPBLENDVBrrr": "VPBLENDVBYrrr",
        "V_SET0": "AVX_SET0",
        "V_SETALLONES": "AVX2_SETALLONES",
        "VPABSQZ128rr": "VPABSQZ256rr",
        "VPSRAQZ128ri": "VPSRAQZ256ri",
        "VPSRAQZ128rr": "VPSRAQZ256rr",
        "VPSRAVQZ128rr": "VPSRAVQZ256rr",
        "VPSLLVWZ128rr": "VPSLLVWZ256rr",
        "VPSRLVWZ128rr": "VPSRLVWZ256rr",
        "VPSRAVWZ128rr": "VPSRAVWZ256rr",
        "VPMULLQZ128rr": "VPMULLQZ256rr",
        "VPMULLQZ128rm": "VPMULLQZ256rm",
        "VPROLDZ128ri": "VPROLDZ256ri",
        "VPROLQZ128ri": "VPROLQZ256ri",
        "VPRORDZ128ri": "VPRORDZ256ri",
        "VPRORQZ128ri": "VPRORQZ256ri",
        "VPROLVDZ128rr": "VPROLVDZ256rr",
        "VPROLVQZ128rr": "VPROLVQZ256rr",
        "VPRORVDZ128rr": "VPRORVDZ256rr",
        "VPRORVQZ128rr": "VPRORVQZ256rr",
        "VPROLVDZ128rm": "VPROLVDZ256rm",
        "VPROLVQZ128rm": "VPROLVQZ256rm",
        "VPRORVDZ128rm": "VPRORVDZ256rm",
        "VPRORVQZ128rm": "VPRORVQZ256rm",
    }
    ymm = {}
    zmm = {}
    for name in sorted(supported):
        stem = name.rstrip("rmi")
        form = name[len(stem) :]
        if stem.endswith("Z128"):
            # An EVEX instruction: `Z256` and `Z` for `Z128`.
            wide = f"{stem[:-4]}Z256{form}"
            widest = f"{stem[:-4]}Z{form}"
        else:
            vex = stem if stem.startswith("V") else "V" + stem
            wide = f"{vex}Y{form}"
            widest = f"{vex}Z{form}"
        if wide in supported:
            ymm[name] = wide
        if stem.endswith("Z") and stem.startswith("V"):
            zmm[name] = name  # Selected for ZMM registers already.
        elif widest in supported:
            zmm[name] = widest
    ymm.update(overrides)
    assert all(op in supported for pair in ymm.items() for op in pair)
    _emit_map(
        out,
        "YMM_FORMS",
        "MIOperationName, MIOperationName",
        ((f"I_{op}", f"I_{wide}") for op, wide in sorted(ymm.items())),
    )
    # The integer logic of AVX-512 names its lane width, which does not
    # matter here.
    zmm.update(
        {
            "PANDrr": "VPANDQZrr",
            "PANDrm": "VPANDQZrm",
            "PANDNrr": "VPANDNQZrr",
            "PANDNrm": "VPANDNQZrm",
            "PORrr": "VPORQZrr",
            "PORrm": "VPORQZrm",
            "PXORrr": "VPXORQZrr",
            "PXORrm": "VPXORQZrm",
            "V_SET0": "AVX512_512_SET0",
            "V_SETALLONES": "AVX512_512_SETALLONES",
            "MOVUPSrm": "VMOVUPSZrm",
            "MOVUPSmr": "VMOVUPSZmr",
        }
    )
    assert all(op in supported for pair in zmm.items() for op in pair)
    _emit_map(
        out,
        "ZMM_FORMS",
        "MIOperationName, MIOperationName",
        ((f"I_{op}", f"I_{wide}") for op, wide in sorted(zmm.items())),
    )

    _emit_form_pairs(
        out,
        supported,
        "PACKED_EXTEND_FORMS",
        "tuple[bool, int, int]",
        (
            ((signed, src, dst), f"PMOV{ext}{a}{b}rr", f"PMOV{ext}{a}{b}rm")
            for signed, ext in ((True, "SX"), (False, "ZX"))
            for src, a in _LANE_LETTERS
            for dst, b in _LANE_LETTERS
            if src < dst
        ),
    )
    _emit_form_pairs(
        out,
        supported,
        "MASKED_MOVE_FORMS",
        "tuple[bool, bool]",
        (
            ((integer, wide), f"{stem}rm", f"{stem}mr")
            for integer, wide, stem in (
                (False, False, "VMASKMOVPS"),
                (False, True, "VMASKMOVPD"),
                (True, False, "VPMASKMOVD"),
                (True, True, "VPMASKMOVQ"),
            )
        ),
    )
    _emit_opcode_map(
        out,
        supported,
        "PACKED_MINMAX_FORMS",
        "tuple[str, int]",
        (
            ((f"{sign}{kind.lower()}", width), f"P{kind}{mode}{letter}rr")
            for sign, mode in (("s", "S"), ("u", "U"))
            for kind in ("MIN", "MAX")
            for width, letter in _LANE_LETTERS
            if width != 64
        ),
    )
    _emit_opcode_map(
        out,
        supported,
        "PACKED_SATURATION_FORMS",
        "tuple[str, int]",
        (
            ((f"{sign}{kind.lower()}.sat", width), f"P{kind}{mode}{letter}rr")
            for sign, mode in (("s", "S"), ("u", "US"))
            for kind in ("ADD", "SUB")
            for width, letter in _LANE_LETTERS
            if width <= 16
        ),
    )
    _emit_opcode_map(
        out,
        supported,
        "PACKED_ABS_FORMS",
        "int",
        (
            (width, f"PABS{letter}rr" if width < 64 else "VPABSQZ128rr")
            for width, letter in _LANE_LETTERS
        ),
    )

    _emit_opcode_map(
        out,
        supported,
        "MOVMSK_INTRINSICS",
        "str",
        (
            ("llvm.x86.sse2.pmovmskb.128", "PMOVMSKBrr"),
            ("llvm.x86.sse.movmsk.ps", "MOVMSKPSrr"),
            ("llvm.x86.sse2.movmsk.pd", "MOVMSKPDrr"),
            ("llvm.x86.avx2.pmovmskb", "VPMOVMSKBYrr"),
            ("llvm.x86.avx.movmsk.ps.256", "VMOVMSKPSYrr"),
            ("llvm.x86.avx.movmsk.pd.256", "VMOVMSKPDYrr"),
        ),
    )
    target = (
        ("llvm.x86.sse2.pmulhu.w", "PMULHUWrr", 128),
        ("llvm.x86.avx2.pmulhu.w", "PMULHUWrr", 256),
        ("llvm.x86.sse2.pmulh.w", "PMULHWrr", 128),
        ("llvm.x86.avx2.pmulh.w", "PMULHWrr", 256),
        ("llvm.x86.sse41.pblendvb", "PBLENDVBrr0", 128),
        ("llvm.x86.avx2.pblendvb", "PBLENDVBrr0", 256),
    )
    assert all(op in supported for _, op, _ in target)
    _emit_map(
        out,
        "TARGET_INSTRUCTIONS",
        "str, tuple[MIOperationName, int]",
        ((repr(key), f"(I_{op}, {bits})") for key, op, bits in target),
    )
    aes = (
        ("llvm.x86.aesni.aesenc", "AESENC", 128),
        ("llvm.x86.aesni.aesenclast", "AESENCLAST", 128),
        ("llvm.x86.aesni.aesdec", "AESDEC", 128),
        ("llvm.x86.aesni.aesdeclast", "AESDECLAST", 128),
        ("llvm.x86.aesni.aesenc.256", "AESENC", 256),
        ("llvm.x86.aesni.aesenclast.256", "AESENCLAST", 256),
        ("llvm.x86.aesni.aesdec.256", "AESDEC", 256),
        ("llvm.x86.aesni.aesdeclast.256", "AESDECLAST", 256),
        ("llvm.x86.aesni.aesenc.512", "AESENC", 512),
        ("llvm.x86.aesni.aesenclast.512", "AESENCLAST", 512),
        ("llvm.x86.aesni.aesdec.512", "AESDEC", 512),
        ("llvm.x86.aesni.aesdeclast.512", "AESDECLAST", 512),
        ("llvm.x86.aesni.aesimc", "AESIMC", 128),
        ("llvm.x86.aesni.aeskeygenassist", "AESKEYGENASSIST", 128),
    )
    forms = []
    for key, stem, bits in aes:
        immediate = stem == "AESKEYGENASSIST"
        count = 1 if immediate or stem == "AESIMC" else 2
        reg = stem + ("rri" if immediate else "rr")
        mem = stem + ("rmi" if immediate else "rm")
        assert reg in supported and mem in supported
        forms.append((repr(key), f"(I_{reg}, {bits}, I_{mem}, {count}, {immediate})"))
    _emit_map(
        out,
        "AES_INSTRUCTIONS",
        "str, tuple[MIOperationName, int, MIOperationName, int, bool]",
        forms,
    )


_LANE_LETTERS = ((8, "B"), (16, "W"), (32, "D"), (64, "Q"))


def _emit_form_pairs(
    out: TextIO,
    supported: set[str],
    table: str,
    key_type: str,
    entries: Iterable[tuple[object, str, str]],
) -> None:
    rows = []
    for key, first, second in entries:
        assert first in supported and second in supported, (table, first, second)
        rows.append((repr(key), _opcode_tuple((first, second))))
    _emit_map(out, table, f"{key_type}, tuple[MIOperationName, MIOperationName]", rows)


def _emit_opcode_map(
    out: TextIO,
    supported: set[str],
    table: str,
    key_type: str,
    entries: Iterable[tuple[object, str]],
) -> None:
    rows = []
    for key, opcode in entries:
        assert opcode in supported, (table, opcode)
        rows.append((repr(key), f"I_{opcode}"))
    _emit_map(out, table, f"{key_type}, MIOperationName", rows)


def _write_memory_selection(out: TextIO, supported: set[str]) -> None:
    widths = (8, 16, 32, 64)
    _emit_opcode_map(
        out,
        supported,
        "ATOMIC_CMPXCHG_FORMS",
        "int",
        ((bits, f"LCMPXCHG{bits}") for bits in widths),
    )
    _emit_opcode_map(
        out,
        supported,
        "ATOMIC_XADD_FORMS",
        "int",
        ((bits, f"LXADD{bits}") for bits in widths),
    )
    _emit_opcode_map(
        out,
        supported,
        "ATOMIC_XCHG_FORMS",
        "int",
        ((bits, f"XCHG{bits}rm") for bits in widths),
    )
    kinds = ("ADD", "SUB", "AND", "OR", "XOR")
    _emit_form_pairs(
        out,
        supported,
        "LOCKED_MEMORY_FORMS",
        "tuple[str, int]",
        (
            (
                (kind.lower(), bits),
                f"LOCK_{kind}{bits}mr",
                f"LOCK_{kind}{bits}mi{'32' if bits == 64 else ''}",
            )
            for kind in kinds
            for bits in widths
        ),
    )
    rows = []
    for kind in kinds:
        family = f"{kind}32rr"
        assert family in supported
        for bits in widths:
            reg = f"{kind}{bits}mr"
            imm = f"{kind}{bits}mi{'32' if bits == 64 else ''}"
            assert reg in supported and imm in supported
            rows.append((f"(I_{family}, {bits})", _opcode_tuple((reg, imm))))
    _emit_map(
        out,
        "MEMORY_RMW_FORMS",
        "tuple[MIOperationName, int], tuple[MIOperationName, MIOperationName]",
        rows,
    )


def _write_x87_layout_names(out: TextIO, supported: set[str]) -> None:
    """Serialize compiler-emitted x87 layouts without building pseudo classes."""
    widths = (32, 64, 80)
    _emit_map(
        out,
        "X87_ABI_NAMES",
        "tuple[int, ...], tuple[str, str]",
        (
            (
                repr(parts),
                repr(
                    tuple(
                        f"X87_{direction}_ABI" + "_".join(map(str, parts))
                        for direction in ("TO", "FROM")
                    )
                ),
            )
            for count in (1, 2)
            for parts in product(widths, repeat=count)
        ),
    )
    natives = (
        "CALL64pcrel32",
        "CALL64r",
        "CALL64m",
        "CALL64pcrel32_INVOKE",
        "CALL64r_INVOKE",
        "CALL64m_INVOKE",
    )
    assert all(native in supported for native in natives)
    # The ABI can return three GPRs, two SSE registers and two x87 registers.
    # Tuple positions refer to the complete return register list.
    _emit_map(
        out,
        "X87_CALL_NAMES",
        "tuple[MIOperationName, tuple[tuple[int, int], ...]], str",
        (
            (
                f"(I_{native}, {layout!r})",
                repr(
                    f"X87_CALL__{native}__"
                    + "_".join(f"{index}F{bits}" for index, bits in layout)
                ),
            )
            for native in natives
            for count in (1, 2)
            for positions in combinations(range(7), count)
            for parts in product(widths, repeat=count)
            for layout in (tuple(zip(positions, parts, strict=True)),)
        ),
    )
