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
from mir.mifunction import MIFunction
from mir.mioperation import (
    MIOperationName,
    ReadRegister,
    RegisterClassOperand,
    RegisterClassResult,
    WriteRegister,
    new_mi_operation,
    operand_constraints,
)

from .gen import instructions as ins
from .gen.features import X86Feature
from .mutate import insert_before
from .operands import add_reg_op, add_reg_res
from .policy import X86Policy

# Copies and stack accesses, also those register allocation adds.
_MOVES: dict[MIOperationName, MIOperationName] = {
    ins.I_MOVAPSrr: ins.I_VMOVAPSrr,
    ins.I_MOVSSrr: ins.I_VMOVSSrr,
    ins.I_MOVSDrr: ins.I_VMOVSDrr,
    ins.I_MOVSSrm: ins.I_VMOVSSrm,
    ins.I_MOVSDrm: ins.I_VMOVSDrm,
    ins.I_MOVUPSrm: ins.I_VMOVUPSrm,
    ins.I_MOVSSmr: ins.I_VMOVSSmr,
    ins.I_MOVSDmr: ins.I_VMOVSDmr,
    ins.I_MOVUPSmr: ins.I_VMOVUPSmr,
    ins.I_MOV64toPQIrr: ins.I_VMOV64toPQIrr,
    ins.I_MOVPQIto64rr: ins.I_VMOVPQIto64rr,
    ins.I_MOVDI2PDIrr: ins.I_VMOVDI2PDIrr,
    ins.I_MOVPDI2DIrr: ins.I_VMOVPDI2DIrr,
}
# The same operands in both forms; the VEX destination is untied.
_SAME_INPUTS: dict[MIOperationName, MIOperationName] = {
    **_MOVES,
    ins.I_ADDSSrr: ins.I_VADDSSrr,
    ins.I_ADDSSrm: ins.I_VADDSSrm,
    ins.I_ADDSDrr: ins.I_VADDSDrr,
    ins.I_ADDSDrm: ins.I_VADDSDrm,
    ins.I_SUBSSrr: ins.I_VSUBSSrr,
    ins.I_SUBSSrm: ins.I_VSUBSSrm,
    ins.I_SUBSDrr: ins.I_VSUBSDrr,
    ins.I_SUBSDrm: ins.I_VSUBSDrm,
    ins.I_MULSSrr: ins.I_VMULSSrr,
    ins.I_MULSSrm: ins.I_VMULSSrm,
    ins.I_MULSDrr: ins.I_VMULSDrr,
    ins.I_MULSDrm: ins.I_VMULSDrm,
    ins.I_DIVSSrr: ins.I_VDIVSSrr,
    ins.I_DIVSSrm: ins.I_VDIVSSrm,
    ins.I_DIVSDrr: ins.I_VDIVSDrr,
    ins.I_DIVSDrm: ins.I_VDIVSDrm,
    ins.I_UCOMISSrr: ins.I_VUCOMISSrr,
    ins.I_UCOMISSrm: ins.I_VUCOMISSrm,
    ins.I_UCOMISDrr: ins.I_VUCOMISDrr,
    ins.I_UCOMISDrm: ins.I_VUCOMISDrm,
    ins.I_ADDPSrr: ins.I_VADDPSrr,
    ins.I_ADDPDrr: ins.I_VADDPDrr,
    ins.I_SUBPSrr: ins.I_VSUBPSrr,
    ins.I_SUBPDrr: ins.I_VSUBPDrr,
    ins.I_MULPSrr: ins.I_VMULPSrr,
    ins.I_MULPDrr: ins.I_VMULPDrr,
    ins.I_DIVPSrr: ins.I_VDIVPSrr,
    ins.I_DIVPDrr: ins.I_VDIVPDrr,
    ins.I_CVTTSS2SIrr: ins.I_VCVTTSS2SIrr,
    ins.I_CVTTSS2SI64rr: ins.I_VCVTTSS2SI64rr,
    ins.I_CVTTSD2SIrr: ins.I_VCVTTSD2SIrr,
    ins.I_CVTTSD2SI64rr: ins.I_VCVTTSD2SI64rr,
    ins.I_PADDBrr: ins.I_VPADDBrr,
    ins.I_PADDWrr: ins.I_VPADDWrr,
    ins.I_PADDDrr: ins.I_VPADDDrr,
    ins.I_PADDQrr: ins.I_VPADDQrr,
    ins.I_PSUBBrr: ins.I_VPSUBBrr,
    ins.I_PSUBWrr: ins.I_VPSUBWrr,
    ins.I_PSUBDrr: ins.I_VPSUBDrr,
    ins.I_PSUBQrr: ins.I_VPSUBQrr,
    ins.I_PSLLWri: ins.I_VPSLLWri,
    ins.I_PSLLDri: ins.I_VPSLLDri,
    ins.I_PSLLQri: ins.I_VPSLLQri,
    ins.I_PSRLWri: ins.I_VPSRLWri,
    ins.I_PSRLDri: ins.I_VPSRLDri,
    ins.I_PSRLQri: ins.I_VPSRLQri,
    ins.I_PSRAWri: ins.I_VPSRAWri,
    ins.I_PSRADri: ins.I_VPSRADri,
    ins.I_PSLLDQri: ins.I_VPSLLDQri,
    ins.I_PSRLDQri: ins.I_VPSRLDQri,
    ins.I_ANDPSrr: ins.I_VANDPSrr,
    ins.I_ORPSrr: ins.I_VORPSrr,
    ins.I_XORPSrr: ins.I_VXORPSrr,
    ins.I_SHUFPSrri: ins.I_VSHUFPSrri,
    ins.I_SHUFPDrri: ins.I_VSHUFPDrri,
    ins.I_PSHUFDri: ins.I_VPSHUFDri,
    ins.I_PMULLWrr: ins.I_VPMULLWrr,
    ins.I_PMULUDQrr: ins.I_VPMULUDQrr,
    ins.I_PACKSSDWrr: ins.I_VPACKSSDWrr,
    ins.I_PACKSSWBrr: ins.I_VPACKSSWBrr,
    ins.I_PCMPGTBrr: ins.I_VPCMPGTBrr,
    ins.I_PCMPGTWrr: ins.I_VPCMPGTWrr,
    ins.I_PCMPGTDrr: ins.I_VPCMPGTDrr,
    ins.I_PUNPCKLBWrr: ins.I_VPUNPCKLBWrr,
    ins.I_PUNPCKLWDrr: ins.I_VPUNPCKLWDrr,
    ins.I_PUNPCKLDQrr: ins.I_VPUNPCKLDQrr,
    ins.I_PUNPCKLQDQrr: ins.I_VPUNPCKLQDQrr,
    ins.I_SQRTPSr: ins.I_VSQRTPSr,
    ins.I_SQRTPDr: ins.I_VSQRTPDr,
    ins.I_CVTDQ2PSrr: ins.I_VCVTDQ2PSrr,
    ins.I_CVTDQ2PDrr: ins.I_VCVTDQ2PDrr,
    ins.I_CVTPS2PDrr: ins.I_VCVTPS2PDrr,
    ins.I_CVTPD2PSrr: ins.I_VCVTPD2PSrr,
    ins.I_CVTTPS2DQrr: ins.I_VCVTTPS2DQrr,
    ins.I_CVTTPD2DQrr: ins.I_VCVTTPD2DQrr,
}
# One input in legacy form, and in VEX form another for the upper lanes.
_INT_CONVERSIONS: dict[MIOperationName, MIOperationName] = {
    ins.I_CVTSI2SSrr: ins.I_VCVTSI2SSrr,
    ins.I_CVTSI2SDrr: ins.I_VCVTSI2SDrr,
    ins.I_CVTSI642SSrr: ins.I_VCVTSI642SSrr,
    ins.I_CVTSI642SDrr: ins.I_VCVTSI642SDrr,
}
_FP_UNARY: dict[MIOperationName, MIOperationName] = {
    ins.I_SQRTSSr: ins.I_VSQRTSSr,
    ins.I_SQRTSDr: ins.I_VSQRTSDr,
    ins.I_CVTSS2SDrr: ins.I_VCVTSS2SDrr,
    ins.I_CVTSD2SSrr: ins.I_VCVTSD2SSrr,
}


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
