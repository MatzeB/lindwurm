"""Native calls and their x87 result drain form one scheduling unit.

The callee enters with an empty register stack. On normal return this pseudo
immediately pops ST0/ST1 into private scratch, then defines ordinary XMM values.
An exception leaves from the call itself, before any result loads execute.
"""

from __future__ import annotations

from dataclasses import field, fields, make_dataclass

from mir.mioperation import (
    MIOperandSpec,
    MIOperationName,
    MIOperationProperties,
    WriteRegister,
    mioperation_name,
)
from x86.gen import instructions
from x86.gen.registers import CLS_VR128
from x86.operands import AddressOperand, AddressProperties

_CACHE: dict[tuple[MIOperationName, tuple[tuple[int, int], ...]], MIOperationName] = {}
_PREFIX = "X87_CALL__"


def opcode(
    native: MIOperationName, results: tuple[tuple[int, int], ...]
) -> MIOperationName:
    key = native, results
    if key in _CACHE:
        return _CACHE[key]
    assert 1 <= len(results) <= 2
    name = (
        _PREFIX
        + native.name
        + "__"
        + "_".join(f"{index}F{bits}" for index, bits in results)
    )
    properties_type = make_dataclass(
        name + "Properties",
        [
            (slot, "AddressProperties", field(default_factory=AddressProperties))
            for slot in ("a", "b", "cw", "trunc_cw")
        ],
        bases=(native.properties_type,),
        slots=True,
        unsafe_hash=True,
    )
    specs: dict[str, MIOperandSpec] = {
        "OP_state": native.OP_state,
        "OP_dst": native.OP_dst,
        "RES_state": native.RES_state,
        "OP_a": AddressOperand("a", 128),
        "OP_b": AddressOperand("b", 128),
        "OP_cw": AddressOperand("cw", 16),
        "OP_trunc_cw": AddressOperand("trunc_cw", 16),
    }
    assert native.asmstring is not None
    assembly = [native.asmstring]
    for (index, bits), slot in zip(results, ("a", "b"), strict=False):
        suffix = {32: "s", 64: "l", 80: "t"}[bits]
        assembly.append(f"fstp{suffix}\t${slot}")
        specs[f"RES_fpresult{index}"] = WriteRegister(
            f"fpresult{index}", index + 1, CLS_VR128
        )
    for (index, _), slot in zip(results, ("a", "b"), strict=False):
        assembly.append(f"movups\t${slot}, $fpresult{index}")
    result = mioperation_name(
        name,
        "\n\t".join(assembly),
        properties_type,
        tuple(native.traits),
        namespace="x86",
        text_name=name,
        control_flow=native.control_flow,
        **specs,
    )
    _CACHE[key] = result
    return result


def lookup(name: str) -> MIOperationName | None:
    if not name.startswith(_PREFIX):
        return None
    native_name, separator, layout = name.removeprefix(_PREFIX).partition("__")
    native = getattr(instructions, "I_" + native_name, None)
    if not separator or not isinstance(native, MIOperationName):
        return None
    if native_name not in (
        "CALL64pcrel32",
        "CALL64r",
        "CALL64m",
        "CALL64pcrel32_INVOKE",
        "CALL64r_INVOKE",
        "CALL64m_INVOKE",
    ):
        return None
    try:
        results = tuple(tuple(map(int, word.split("F"))) for word in layout.split("_"))
        if not 1 <= len(results) <= 2 or any(
            len(part) != 2 or part[0] < 0 or part[1] not in (32, 64, 80)
            for part in results
        ):
            return None
        return opcode(native, tuple((part[0], part[1]) for part in results))
    except ValueError:
        return None


def properties(
    name: MIOperationName, original: MIOperationProperties
) -> MIOperationProperties:
    return name.properties_type(
        **{
            item.name: getattr(original, item.name)
            for item in fields(original)
            if item.init
        }
    )


def is_call(name: MIOperationName) -> bool:
    return name.name.startswith(_PREFIX)
