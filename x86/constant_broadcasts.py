"""Shrink reads from the vector constant pool after memory folding."""

from __future__ import annotations

from dataclasses import fields, replace

from ir.ir import Operation
from isel.pool_entries import float_pool_entry, vector_pool_entry
from llvm_ir.constants import ConstantInt, ConstantVector
from llvm_ir.globals import GlobalVariable
from llvm_ir.types import IntegerType, typ_double, typ_float
from mir.mifunction import MIFunction
from mir.mioperation import (
    MIOperationName,
    MIOperationProperties,
    WriteRegister,
    operand_constraints,
)
from mir.registers import Register, RegisterClass, assigned_register
from mir.symbol import SymbolName

from .embedded_broadcasts import broadcast_form
from .gen import instructions as ins
from .gen.features import X86Feature
from .isel.legalize import prune_constant_pool
from .operands import AddressOperand, AddressProperties, ConstantAddress, RelocationType
from .policy import X86Policy

_YMM_BROADCASTS = {
    32: ins.I_VPBROADCASTDYrm,
    64: ins.I_VPBROADCASTQYrm,
    128: ins.I_VBROADCASTF128rm,
}
_ZMM_BROADCASTS = {
    32: ins.I_VPBROADCASTDZrm,
    64: ins.I_VPBROADCASTQZrm,
    128: ins.I_VBROADCASTI32X4Zrm,
}


def _embedded_broadcast(
    old: MIOperationName, bits: int, features: X86Feature
) -> MIOperationName | None:
    """The embedded broadcast of `bits`-bit elements for the memory form
    `old` after allocation: one with the same operands but for the width of
    the memory one, and that can write the register `old` has."""
    name = broadcast_form(old, bits, features)
    return name if name is not None and _same_operands(old, name) else None


def _same_operands(old: MIOperationName, new: MIOperationName) -> bool:
    """Whether `new` has the operands and results of `old` in the same
    places, all but the memory operand of the same kind."""
    specs = [_spec_place(spec) for spec in old.operands_results]
    return specs == [_spec_place(spec) for spec in new.operands_results]


def _spec_place(spec: object) -> tuple[object, ...]:
    return (
        type(spec),
        getattr(spec, "name", None),
        getattr(spec, "operand_index", None),
        getattr(spec, "result_index", None),
    )


def _splat_period(entry: GlobalVariable) -> tuple[int, int] | None:
    """The smallest useful broadcast width and bit pattern of a pool vector."""
    value = entry.initializer
    if not isinstance(value, ConstantVector) or len(value.operands) not in (4, 8):
        return None
    bits = 0
    for index, operand in enumerate(value.operands):
        if (
            not isinstance(operand, ConstantInt)
            or not isinstance(operand.type, IntegerType)
            or operand.type.bits != 64
        ):
            return None
        bits |= (operand.value & ((1 << 64) - 1)) << (64 * index)
    width = 64 * len(value.operands)
    for period in (32, 64, 128):
        mask = (1 << period) - 1
        chunk = bits & mask
        if chunk * (((1 << width) - 1) // mask) == bits:
            return period, chunk
    return None


def _can_write(name: MIOperationName, register: Register) -> bool:
    result = name.RES_dst
    assert isinstance(result, WriteRegister)
    assert isinstance(result.constraint, RegisterClass)
    return register in result.constraint


def _wide_broadcast(
    old: MIOperationName, period: int, register: Register, features: X86Feature
) -> MIOperationName | None:
    if old is ins.I_VMOVUPSZrm:
        name = _ZMM_BROADCASTS[period]
        return name if _can_write(name, register) else None
    if X86Feature.FeatureAVX2 not in features and period < 128:
        # The same scalar encodings can use AVX floating-point broadcasts.
        name = ins.I_VBROADCASTSSYrm if period == 32 else ins.I_VBROADCASTSDYrm
    else:
        name = _YMM_BROADCASTS[period]
    if _can_write(name, register):
        return name
    # The allocation class of the original load may be wider than its
    # current encoding. Consult the generated VEX/EVEX pairs for the
    # scalar broadcasts, and use the same 128-bit bytes with the integer
    # form where LLVM names the EVEX instruction differently.
    if name is ins.I_VBROADCASTF128rm:
        pair = (
            ins.I_VBROADCASTI32X4Z256rm,
            (X86Feature.FeatureAVX512, X86Feature.FeatureVLX),
        )
    else:
        pair = ins.EVEX_FORMS.get(name)
    if pair is None:
        return None
    evex, required = pair
    if not all(feature in features for feature in required):
        return None
    return evex if _can_write(evex, register) else None


def _broadcast(
    function: MIFunction,
    operation: Operation,
    entries: dict[str, tuple[int, int]],
    features: X86Feature,
) -> bool:
    old = operation.name
    if not isinstance(old, MIOperationName):
        return False
    # A plain load becomes a broadcast load; other readers, whose memory
    # operand may be named `src` too (VSQRTPSYm), an embedded broadcast.
    plain = old is ins.I_VMOVUPSYrm or old is ins.I_VMOVUPSZrm
    if plain:
        address_field = "src"
    else:
        memory = [
            spec.name
            for spec in old.operands_results
            if isinstance(spec, AddressOperand) and spec.name is not None
        ]
        if len(memory) != 1:
            return False
        address_field = memory[0]
    src = getattr(operation.properties, address_field)
    assert isinstance(src, AddressProperties)
    address = src.address
    if (
        not isinstance(address, ConstantAddress)
        or address.relocation is not RelocationType.RIPREL
        or address.offset
        or src.base != -1
        or src.index != -1
        or src.segment is not None
        or not isinstance(address.symbol_or_stackaddress, str)
        or (splat := entries.get(address.symbol_or_stackaddress)) is None
    ):
        return False

    period, bits = splat
    name: MIOperationName | None
    if plain:
        register = assigned_register(operation.results[1])
        if register is None:
            return False
        name = _wide_broadcast(old, period, register, features)
    elif period == 128:
        return False
    else:
        # A dword pattern also repeats as qwords.
        name = _embedded_broadcast(old, period, features)
        if name is None and period == 32:
            name = _embedded_broadcast(old, 64, features)
            bits |= bits << 32
            period = 64
    if name is None:
        return False
    if period == 128:
        entry = vector_pool_entry(function, bits)
    else:
        entry = float_pool_entry(
            function, typ_float if period == 32 else typ_double, bits
        )
    # Immediates, such as the predicate of a compare, stay.
    properties_type = name.properties_type
    assert issubclass(properties_type, MIOperationProperties)
    properties = properties_type(
        **{
            field.name: getattr(operation.properties, field.name)
            for field in fields(properties_type)
            if field.init
            and field.name != address_field
            and hasattr(operation.properties, field.name)
        }
    )
    properties.operand_constraints.extend(operand_constraints(operation))
    address = replace(address, symbol_or_stackaddress=SymbolName(entry.name))
    setattr(properties, address_field, replace(src, address=address))
    operation.name = name
    operation.properties = properties
    return True


def shrink_vector_constant_reads(function: MIFunction, policy: X86Policy) -> None:
    """Keep folds and register assignments while reducing constant-pool reads.

    Dword periods also cover byte and word splats without the byte/word
    broadcasts' extra shuffle on some targets.
    """
    entries = {
        entry.name: splat
        for entry in function.constant_pool
        if isinstance(entry, GlobalVariable)
        and (splat := _splat_period(entry)) is not None
    }
    if not entries:
        return
    changed = False
    for block in function:
        for operation in block:
            changed |= _broadcast(function, operation, entries, policy.features)
    if changed:
        prune_constant_pool(function)
