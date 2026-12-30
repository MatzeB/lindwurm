"""Shrink reads from the vector constant pool after memory folding."""

from __future__ import annotations

from dataclasses import replace

from ir.ir import Operation
from isel.pool_entries import float_pool_entry, vector_pool_entry
from llvm_ir.constants import ConstantInt, ConstantVector
from llvm_ir.globals import GlobalVariable
from llvm_ir.types import IntegerType, typ_double, typ_float
from mir.mifunction import MIFunction
from mir.mioperation import MIOperationName, WriteRegister, operand_constraints
from mir.registers import Register, RegisterClass, assigned_register
from mir.symbol import SymbolName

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

# These EVEX forms differ only in the size and spelling of their memory
# operand. In particular, several floating-point broadcast forms add an
# implicit MXCSR operand and cannot be substituted after allocation.
_EMBEDDED_BROADCASTS = {
    ins.I_VPADDDZrm: ins.I_VPADDDZrmb,
    ins.I_VPADDQZrm: ins.I_VPADDQZrmb,
    ins.I_VPSUBDZrm: ins.I_VPSUBDZrmb,
    ins.I_VPSUBQZrm: ins.I_VPSUBQZrmb,
    ins.I_VPANDDZrm: ins.I_VPANDDZrmb,
    ins.I_VPANDQZrm: ins.I_VPANDQZrmb,
    ins.I_VPORDZrm: ins.I_VPORDZrmb,
    ins.I_VPORQZrm: ins.I_VPORQZrmb,
    ins.I_VPXORDZrm: ins.I_VPXORDZrmb,
    ins.I_VPXORQZrm: ins.I_VPXORQZrmb,
    ins.I_VPMULLDZrm: ins.I_VPMULLDZrmb,
    ins.I_VPMINSDZrm: ins.I_VPMINSDZrmb,
    ins.I_VPMINUDZrm: ins.I_VPMINUDZrmb,
    ins.I_VPMAXSDZrm: ins.I_VPMAXSDZrmb,
    ins.I_VPMAXUDZrm: ins.I_VPMAXUDZrmb,
    # Compares and bit tests into a mask register.
    ins.I_VPCMPDZrmi: ins.I_VPCMPDZrmbi,
    ins.I_VPCMPDZ256rmi: ins.I_VPCMPDZ256rmbi,
    ins.I_VPCMPQZrmi: ins.I_VPCMPQZrmbi,
    ins.I_VPCMPQZ256rmi: ins.I_VPCMPQZ256rmbi,
    ins.I_VPCMPUDZrmi: ins.I_VPCMPUDZrmbi,
    ins.I_VPCMPUDZ256rmi: ins.I_VPCMPUDZ256rmbi,
    ins.I_VPCMPUQZrmi: ins.I_VPCMPUQZrmbi,
    ins.I_VPCMPUQZ256rmi: ins.I_VPCMPUQZ256rmbi,
    ins.I_VPTESTMDZrm: ins.I_VPTESTMDZrmb,
    ins.I_VPTESTMDZ256rm: ins.I_VPTESTMDZ256rmb,
    ins.I_VPTESTMQZrm: ins.I_VPTESTMQZrmb,
    ins.I_VPTESTMQZ256rm: ins.I_VPTESTMQZ256rmb,
    ins.I_VPTESTNMDZrm: ins.I_VPTESTNMDZrmb,
    ins.I_VPTESTNMDZ256rm: ins.I_VPTESTNMDZ256rmb,
    ins.I_VPTESTNMQZrm: ins.I_VPTESTNMQZrmb,
    ins.I_VPTESTNMQZ256rm: ins.I_VPTESTNMQZ256rmb,
}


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
    if old in _EMBEDDED_BROADCASTS:
        name = _EMBEDDED_BROADCASTS[old]
        address_field = "src2"
    elif old is ins.I_VMOVUPSYrm or old is ins.I_VMOVUPSZrm:
        name = None
        address_field = "src"
    else:
        return False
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
    if name is None:
        register = assigned_register(operation.results[1])
        if register is None:
            return False
        name = _wide_broadcast(old, period, register, features)
        if name is None:
            return False
    else:
        spec = name.OP_src2
        assert isinstance(spec, AddressOperand)
        size = spec.size
        if size < period:
            return False
        if size > period:
            bits |= bits << period
            period = size
    if period == 128:
        entry = vector_pool_entry(function, bits)
    else:
        entry = float_pool_entry(
            function, typ_float if period == 32 else typ_double, bits
        )
    # A compare keeps its predicate.
    predicate = getattr(operation.properties, "cc", None)
    properties = (
        name.properties_type()
        if predicate is None
        else name.properties_type(cc=predicate)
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
