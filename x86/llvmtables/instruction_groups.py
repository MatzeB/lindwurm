"""Generate opcode-object policy tables from supported LLVM instruction names.

Prefix rules belong here rather than in compiler hot paths: emitted tables
reference I_ objects directly. Approximate latency and fusion classifications
are backend policy, not new scheduling information inferred from LLVM.
FMA and vector relations cover the families used by reload folding only.
"""

from __future__ import annotations

import re
from collections.abc import Iterable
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
    "ANDNPSrr": "ANDNPSrm",
    "PSHUFBrr": "PSHUFBrm",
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


def _vector_form(name: str, wide: bool, supported: set[str]) -> str | None:
    stem = name.rstrip("rmi")
    form = name[len(stem) :]
    if stem.endswith("Z128"):
        target = stem[:-4] + ("Z256" if wide else "Z128") + form
    else:
        if not stem.startswith("V"):
            stem = "V" + stem
        target = stem + ("Y" if wide else "") + form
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
        (name, wide): form
        for name in sorted(roots)
        for wide in (False, True)
        if (form := _vector_form(name, wide, supported)) is not None
    }
    _emit_map(
        out,
        "RELOAD_VECTOR_FORMS",
        "tuple[MIOperationName, bool], MIOperationName",
        (
            (f"(I_{name}, {wide})", f"I_{target}")
            for (name, wide), target in vector_forms.items()
        ),
    )
    swapped = {
        form
        for register, addend, _factor in fma.values()
        for base in (register, addend)
        for wide in (False, True)
        if (form := vector_forms.get((base, wide))) is not None
    }
    _emit_set(out, "FMA_SWAPPED_FACTORS", sorted(swapped))
    commuted: dict[str, str] = {}
    for register, _addend, factor in fma.values():
        for base in (register, factor):
            other = base.replace("213", "231").replace("132", "231")
            assert other in supported, other
            for wide in (False, True):
                left, right = (
                    vector_forms.get((base, wide)),
                    vector_forms.get((other, wide)),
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
