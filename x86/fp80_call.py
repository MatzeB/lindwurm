"""Native calls and their x87 result drain form one scheduling unit.

The callee enters with an empty register stack. On normal return this pseudo
immediately pops ST0/ST1 into private scratch, then defines ordinary XMM values.
An exception leaves from the call itself, before any result loads execute.
The factory registers opcode objects for identity-based classification.
The instruction generator supplies MIR names for compiler ABI layouts.
Parsing can also materialize synthetic layouts with arbitrary result indices.
"""

from __future__ import annotations

from dataclasses import field, fields, make_dataclass

from ir.ir import TERMINATOR
from mir.mioperation import (
    MIOperandSpec,
    MIOperationName,
    MIOperationProperties,
    WriteRegister,
    mioperation_name,
)
from x86.frozendict_compat import frozendict
from x86.gen.instructions import (
    X87_CALL_NAMES,
    I_CALL64m,
    I_CALL64m_INVOKE,
    I_CALL64pcrel32,
    I_CALL64pcrel32_INVOKE,
    I_CALL64r,
    I_CALL64r_INVOKE,
)
from x86.gen.registers import CLS_VR128
from x86.operands import AddressOperand, AddressProperties, ConstantAddress

_CACHE: dict[
    tuple[MIOperationName, tuple[tuple[int, int], ...], bool], MIOperationName
] = {}
# Factories retain the opcodes, so classification does not depend on spelling.
_CALL_OPCODES: set[MIOperationName] = set()
_NATIVE_CALLS = frozendict(
    (op.name, op)
    for op in (
        I_CALL64pcrel32,
        I_CALL64r,
        I_CALL64m,
        I_CALL64pcrel32_INVOKE,
        I_CALL64r_INVOKE,
        I_CALL64m_INVOKE,
    )
)
# Text syntax only: keep serialized MIR names independent of registry state.
_PREFIX = "X87_CALL__"


def opcode(
    native: MIOperationName, results: tuple[tuple[int, int], ...], *, home: bool = False
) -> MIOperationName:
    key = native, results, home
    if key in _CACHE:
        return _CACHE[key]
    assert 1 <= len(results) <= 2
    name = X87_CALL_NAMES.get((native, results))
    if name is None:
        # Standalone MIR can name result slots outside the compiler ABI.
        name = (
            _PREFIX
            + native.name
            + "__"
            + "_".join(f"{index}F{bits}" for index, bits in results)
        )
    if home:
        assert results == ((0, 80),) and not native.has_trait(TERMINATOR)
        name += "__HOME"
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
        "OP_a": AddressOperand("a", 80 if home else 128),
    }
    assert native.asmstring is not None
    assembly = [native.asmstring]
    for (index, bits), slot in zip(results, ("a", "b"), strict=False):
        suffix = {32: "s", 64: "l", 80: "t"}[bits]
        assembly.append(f"fstp{suffix}\t${slot}")
        if not home:
            specs[f"RES_fpresult{index}"] = WriteRegister(
                f"fpresult{index}", index + 1, CLS_VR128
            )
    if not home:
        specs.update(
            OP_b=AddressOperand("b", 128),
            OP_cw=AddressOperand("cw", 16),
            OP_trunc_cw=AddressOperand("trunc_cw", 16),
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
    # Publish to the cache only after identity classification is available.
    _CALL_OPCODES.add(result)
    _CACHE[key] = result
    return result


def lookup(name: str) -> MIOperationName | None:
    if not name.startswith(_PREFIX):
        return None
    native_name, separator, layout = name.removeprefix(_PREFIX).partition("__")
    native = _NATIVE_CALLS.get(native_name)
    if not separator or native is None:
        return None
    home = layout.endswith("__HOME")
    layout = layout.removesuffix("__HOME")
    try:
        results = tuple(tuple(map(int, word.split("F"))) for word in layout.split("_"))
        if not 1 <= len(results) <= 2 or any(
            len(part) != 2 or part[0] < 0 or part[1] not in (32, 64, 80)
            for part in results
        ):
            return None
        if home and (results != ((0, 80),) or native.has_trait(TERMINATOR)):
            return None
        return opcode(native, tuple((part[0], part[1]) for part in results), home=home)
    except ValueError:
        return None


def properties(
    name: MIOperationName,
    original: MIOperationProperties,
    *,
    home_address: ConstantAddress | None = None,
) -> MIOperationProperties:
    arguments = {
        item.name: getattr(original, item.name)
        for item in fields(original)
        if item.init
    }
    if home_address is not None:
        arguments["a"] = AddressProperties(address=home_address)
    return name.properties_type(**arguments)


def is_call(name: MIOperationName) -> bool:
    """Whether the factory registered this exact call-and-drain opcode."""
    return name in _CALL_OPCODES


def home_opcode(name: MIOperationName) -> MIOperationName | None:
    """The memory-result form of a scalar extended-precision ordinary call."""
    for native in (I_CALL64pcrel32, I_CALL64r, I_CALL64m):
        if _CACHE.get((native, ((0, 80),), False)) is name:
            return opcode(native, ((0, 80),), home=True)
    return None
