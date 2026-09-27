"""Select 128-bit VEX forms when the function's subtarget permits AVX.

Run at the end of instruction selection, before placement and allocation, so
three-address operations expose their independent destination to the allocator.
After allocation, use_vex_moves covers the copies and spills it introduced.
No YMM values are introduced; the register model continues to track 128 bits.
See doc/x86_vectors.md for the coverage and scalar upper-lane handling.
"""

from __future__ import annotations

from copy import copy
from dataclasses import fields

from ir.ir import Operation, Value
from ir.mutate import invalidate_operation, replace_uses_with
from isel.isel import new_mi_operation
from mir.mifunction import MIFunction
from mir.mioperation import (
    MIOperationName,
    ReadRegister,
    RegisterClassOperand,
    RegisterClassResult,
    WriteRegister,
    operand_constraints,
)

from .gen import instructions as ins
from .gen.features import X86Feature
from .isel import add_reg_op, add_reg_res
from .mutate import insert_before
from .policy import X86Policy

_MOVE_NAMES = (
    "MOVAPSrr",
    "MOVSSrr",
    "MOVSDrr",
    "MOVSSrm",
    "MOVSDrm",
    "MOVUPSrm",
    "MOVSSmr",
    "MOVSDmr",
    "MOVUPSmr",
    "MOV64toPQIrr",
    "MOVPQIto64rr",
    "MOVDI2PDIrr",
    "MOVPDI2DIrr",
)
_SAME_INPUT_NAMES = (
    *_MOVE_NAMES,
    *(
        f"{stem}{precision}{form}"
        for stem in ("ADD", "SUB", "MUL", "DIV", "UCOMI")
        for precision in ("SS", "SD")
        for form in ("rr", "rm")
    ),
    *(
        f"{stem}{precision}rr"
        for stem in ("ADD", "SUB", "MUL", "DIV")
        for precision in ("PS", "PD")
    ),
    *(f"CVTT{source}2{dest}rr" for source in ("SS", "SD") for dest in ("SI", "SI64")),
    *(f"P{stem}{width}rr" for stem in ("ADD", "SUB") for width in ("B", "W", "D", "Q")),
    *(f"PS{stem}{width}ri" for stem in ("LL", "RL") for width in ("W", "D", "Q")),
    "PSRAWri",
    "PSRADri",
    "PSLLDQri",
    "PSRLDQri",
    "ANDPSrr",
    "ORPSrr",
    "XORPSrr",
    "SHUFPSrri",
    "SHUFPDrri",
    "PSHUFDri",
    "PMULLWrr",
    "PMULUDQrr",
    "PACKSSDWrr",
    "PACKSSWBrr",
    "PCMPGTBrr",
    "PCMPGTWrr",
    "PCMPGTDrr",
    "PUNPCKLBWrr",
    "PUNPCKLWDrr",
    "PUNPCKLDQrr",
    "PUNPCKLQDQrr",
    "SQRTPSr",
    "SQRTPDr",
    "CVTDQ2PSrr",
    "CVTDQ2PDrr",
    "CVTPS2PDrr",
    "CVTPD2PSrr",
    "CVTTPS2DQrr",
    "CVTTPD2DQrr",
)


def _forms(names: tuple[str, ...]) -> dict[MIOperationName, MIOperationName]:
    result = {}
    for name in names:
        legacy = getattr(ins, "I_" + name)
        vex = getattr(ins, "I_V" + name)
        assert isinstance(legacy, MIOperationName) and isinstance(vex, MIOperationName)
        result[legacy] = vex
    return result


_SAME_INPUTS = _forms(_SAME_INPUT_NAMES)
_MOVES = _forms(_MOVE_NAMES)
_INT_CONVERSIONS = _forms(
    tuple(f"CVT{source}2{dest}rr" for source in ("SI", "SI64") for dest in ("SS", "SD"))
)
_FP_UNARY = _forms(("SQRTSSr", "SQRTSDr", "CVTSS2SDrr", "CVTSD2SSrr"))


def _retarget(operation: Operation, vex: MIOperationName) -> None:
    """Change encodings with identical operand positions and modeled widths.

    Keep result identities, register assignments and address operand indices.
    The VEX result is untied, so remove both sides of the legacy operand tie.
    """
    properties = vex.properties_type(
        **{
            field.name: copy(getattr(operation.properties, field.name))
            for field in fields(operation.properties)
            if field.init
        }
    )
    for field in fields(operation.properties):
        assert hasattr(properties, field.name)
        setattr(properties, field.name, copy(getattr(operation.properties, field.name)))
    operation.properties = properties
    operation.name = vex
    for constraint in operand_constraints(operation):
        if isinstance(constraint, RegisterClassOperand):
            constraint.tied_to = None
    for spec in vex.operands_results:
        if isinstance(spec, WriteRegister):
            assert spec.tied_to is None
            result_type = operation.results[spec.result_index].type
            if isinstance(result_type, RegisterClassResult):
                result_type.tied_to = None


def _unary(operation: Operation, vex: MIOperationName, upper: Value) -> None:
    # These scalar operations have just one input and result in legacy form.
    # The first VEX input defines upper lanes that scalar LLVM values do not
    # observe. A floating source can itself supply them without adding a
    # dependency; integer conversions use an independent zero instead.
    assert len(operation.operands) == len(operation.results) == 1
    source = operation.operands[0].value
    replacement = Operation(vex, None, vex.properties_type())
    inputs = [spec for spec in vex.operands_results if isinstance(spec, ReadRegister)]
    assert len(inputs) == 2
    add_reg_op(replacement, inputs[0], upper)
    add_reg_op(replacement, inputs[1], source)
    result = add_reg_res(replacement, vex.RES_dst)
    insert_before(operation, replacement)
    replace_uses_with(operation.results[0], result)
    invalidate_operation(operation)


def select_vex(function: MIFunction, policy: X86Policy) -> None:
    """Expose AVX's untied destinations before scheduling and allocation."""
    if X86Feature.FeatureAVX not in policy.features:
        return
    zero: Value | None = None
    for block in function.blocks:
        for operation in list(block.operations):
            name = operation.name
            if (vex := _SAME_INPUTS.get(name)) is not None:
                _retarget(operation, vex)
            elif (vex := _INT_CONVERSIONS.get(name)) is not None:
                if zero is None:
                    definition = new_mi_operation(ins.I_V_SET0, function.entry())
                    zero = add_reg_res(definition, ins.I_V_SET0.RES_dst)
                _unary(operation, vex, zero)
            elif (vex := _FP_UNARY.get(name)) is not None:
                _unary(operation, vex, operation.operands[0].value)


def use_vex_moves(function: MIFunction, policy: X86Policy) -> None:
    """Convert allocation's XMM copies and stack accesses in AVX functions."""
    if X86Feature.FeatureAVX not in policy.features:
        return
    for block in function.blocks:
        for operation in block.operations:
            if (vex := _MOVES.get(operation.name)) is not None:
                _retarget(operation, vex)
