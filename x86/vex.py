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

from ir.ir import INVALID_BLOCK, Operation, Value
from ir.mutate import invalidate_operation, replace_uses_with
from mir.arbitrary import ARBITRARY, ArbitraryProperties
from mir.mifunction import MIFunction
from mir.mioperation import (
    MIOperationName,
    MIOperationProperties,
    ReadRegister,
    RegisterClassOperand,
    RegisterClassResult,
    WriteRegister,
    new_mi_operation,
    operand_constraints,
)

from .gen.features import X86Feature
from .gen.registers import CLS_VR128
from .instruction_lists import (
    VEX_FP_UNARY,
    VEX_INT_CONVERSIONS,
    VEX_MOVES,
    VEX_SAME_INPUTS,
)
from .mutate import insert_before
from .operands import add_reg_op, add_reg_res, add_reg_res_direct
from .policy import X86Policy

_SAME_INPUTS = VEX_MOVES | VEX_SAME_INPUTS


def _retarget(operation: Operation, vex: MIOperationName) -> None:
    """Change encodings with identical operand positions and modeled widths.

    Keep result identities, register assignments and address operand indices.
    The VEX result is untied, so remove both sides of the legacy operand tie.
    """
    properties = vex.properties_type(
        **{
            field.name: copy(getattr(operation.properties, field.name))
            for field in fields(operation.props(MIOperationProperties))
            if field.init
        }
    )
    for field in fields(operation.props(MIOperationProperties)):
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
    # dependency; integer conversions leave them arbitrary instead.
    assert len(operation.operands) == len(operation.results) == 1
    source = operation.operands[0].value
    # The rounding immediate, the legacy form's second operand, is the VEX
    # form's third.
    immediate = getattr(operation.properties, "src2", None)
    replacement = Operation(
        vex,
        INVALID_BLOCK,
        vex.properties_type()
        if immediate is None
        else vex.properties_type(src3=immediate),
    )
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
    upper: Value | None = None
    for block in function.blocks:
        for operation in list(block.operations):
            name = operation.name
            if (vex := _SAME_INPUTS.get(name)) is not None:
                _retarget(operation, vex)
            elif (vex := VEX_INT_CONVERSIONS.get(name)) is not None:
                if upper is None:
                    upper = next(
                        (
                            op.results[0]
                            for op in function.entry().operations
                            if op.name is ARBITRARY
                            and isinstance(op.properties, ArbitraryProperties)
                            and op.properties.register_class is CLS_VR128
                        ),
                        None,
                    )
                    if upper is None:
                        definition = new_mi_operation(
                            ARBITRARY, function.entry(), ArbitraryProperties(CLS_VR128)
                        )
                        upper = add_reg_res_direct(
                            definition, RegisterClassResult(CLS_VR128)
                        )
                _unary(operation, vex, upper)
            elif (vex := VEX_FP_UNARY.get(name)) is not None:
                _unary(operation, vex, operation.operands[0].value)


def use_vex_moves(function: MIFunction, policy: X86Policy) -> None:
    """Convert allocation's XMM copies and stack accesses in AVX functions."""
    if X86Feature.FeatureAVX not in policy.features:
        return
    for block in function.blocks:
        for operation in block.operations:
            if (vex := VEX_MOVES.get(operation.name)) is not None:
                _retarget(operation, vex)
