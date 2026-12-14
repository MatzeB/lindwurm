"""xmm16 to xmm31 under AVX-512: the classes before allocation, the EVEX
opcodes after it.

`widen_evex_classes()` runs right before register allocation. With AVX-512F
and VL, an instruction whose EVEX form the subtarget has (`EVEX_FORMS`,
generated from LLVM's records, with the features each form needs) keeps its
VEX opcode, but its register operands and results take the EVEX classes,
`x.vr128x` and `x.vr256x`, which add xmm16 to xmm31 (ymm16 to ymm31), and one
that reads the low part of a ZMM register in place reads it from all 32. Block
arguments take the EVEX classes too. The
passes before allocation, which match opcodes and classes, see nothing new.
`_narrow_to_use_classes()` in x86/regalloc.py then narrows each value read
where only xmm0 to xmm15 will do back to those.

`x86_use_evex_forms()` runs last: an instruction given a register of xmm16 to
xmm31 takes its EVEX opcode. The assembly is the same, `vaddss` either way,
and the assembler encodes EVEX where a register needs it; LLVM selects EVEX
and re-encodes as VEX what does not (X86CompressEVEX), which comes to the
same. Only scalar loads get another instruction on some CPUs
(`_INTEGER_SCALAR_LOADS`).
"""

from __future__ import annotations

from collections.abc import Iterable
from copy import copy
from dataclasses import fields
from functools import cache
from typing import cast

from ir.ir import Block, Operation, Value
from mir.arbitrary import ARBITRARY
from mir.mifunction import MIFunction
from mir.mioperation import (
    FixedRegisterOperand,
    MIOperationName,
    MIOperationProperties,
    ReadRegister,
    RegisterClassOperand,
    RegisterClassResult,
    WriteRegister,
    operand_constraints,
)
from mir.registers import Register, RegisterClass, assigned_register

from .gen import instructions as ins
from .gen.features import X86Feature
from .gen.registers import (
    CLS_FR32X,
    CLS_FR64X,
    CLS_VR128,
    CLS_VR128X,
    CLS_VR256,
    CLS_VR256X,
    CLS_VR512,
    CLS_VR512_0_15,
)
from .instruction_lists import VEX_MOVES
from .policy import X86Policy

# The VEX classes and the EVEX classes that extend them.
_WIDE: dict[RegisterClass, RegisterClass] = {
    CLS_VR128: CLS_VR128X,
    CLS_VR256: CLS_VR256X,
}

# The EVEX classes of operand specifications as the register model has them:
# scalars in XMM registers.
_MODELED: dict[RegisterClass, RegisterClass] = {
    CLS_FR32X: CLS_VR128X,
    CLS_FR64X: CLS_VR128X,
    CLS_VR128X: CLS_VR128X,
    CLS_VR256X: CLS_VR256X,
}

# The registers only EVEX instructions reach.
_EXTENDED_UNITS = (CLS_VR128X.register_units | CLS_VR256X.register_units) & ~(
    CLS_VR128.register_units | CLS_VR256.register_units
)


@cache
def evex_forms(features: X86Feature) -> dict[MIOperationName, MIOperationName]:
    """The VEX instructions whose EVEX forms `features` provide, and those
    forms; none without AVX-512F and VL."""
    if (
        X86Feature.FeatureAVX512 not in features
        or X86Feature.FeatureVLX not in features
    ):
        return {}
    forms: dict[MIOperationName, MIOperationName] = {}
    for vex, (evex, required) in ins.EVEX_FORMS.items():
        if all(feature in features for feature in required) and _layout(vex) == _layout(
            evex
        ):
            forms[vex] = evex
    return forms


def _layout(name: MIOperationName) -> tuple[object, ...]:
    """What exchanging the opcodes must keep: the operands and results by
    position and kind, their ties, the traits and the properties' fields."""
    specs = tuple(
        (
            type(spec).__name__,
            spec.name,
            getattr(spec, "operand_index", None),
            getattr(spec, "result_index", None),
            getattr(spec, "tied_to", None),
            getattr(spec, "size", None),
        )
        for spec in name.operands_results
    )
    properties_type = cast(type[MIOperationProperties], name.properties_type)
    properties = tuple(field.name for field in fields(properties_type))
    return specs, name.traits, properties


def _wide_class(
    register_class: RegisterClass, spec: Register | RegisterClass
) -> RegisterClass | None:
    wide = _WIDE.get(register_class)
    return wide if wide is not None and _MODELED.get(spec) is wide else None


def widen_evex_classes(function: MIFunction, policy: X86Policy) -> None:
    """Let the operands and results of instructions with an EVEX form take
    xmm16 to xmm31 as well, and block arguments, which no instruction
    limits: what reads and feeds them does, in _narrow_to_use_classes().
    Zero and all-ones have AVX-512 forms of their own (_EVEX_CONSTANTS)."""
    forms = evex_forms(policy.features)
    if not forms:
        return
    for block in function.blocks:
        _widen_values(block.arguments)
        for operation in block.operations:
            evex = forms.get(operation.name)
            if evex is not None:
                _widen(operation, evex)
            elif operation.name in _EVEX_CONSTANTS or operation.name is ARBITRARY:
                _widen_values(operation.results)


def _widen_values(values: Iterable[Value]) -> None:
    for value in values:
        typ = value.type
        if isinstance(typ, RegisterClassResult) and typ.subregister_index is None:
            typ.register_class = _WIDE.get(typ.register_class, typ.register_class)


def is_wide_argument(value: Value) -> bool:
    """Whether `value` is a block argument that may be in xmm16 to xmm31."""
    typ = value.type
    return (
        isinstance(value.owner, Block)
        and isinstance(typ, RegisterClassResult)
        and typ.subregister_index is None
        and typ.register_class in _WIDE.values()
    )


def wider_result(
    value: Value, forms: dict[MIOperationName, MIOperationName]
) -> RegisterClass | None:
    """The class with xmm16 to xmm31 for `value`, a result in a class
    without them, if the EVEX form of its instruction in `forms`
    (evex_forms()) writes it: a copy, reload or recreated value that
    allocation may put there (admit_extended_registers())."""
    operation = value.owner
    typ = value.type
    if (
        not isinstance(operation, Operation)
        or not isinstance(typ, RegisterClassResult)
        or typ.subregister_index is not None
    ):
        return None
    wide = _WIDE.get(typ.register_class)
    name = cast(MIOperationName, operation.name)
    if wide is None or not forms:
        return None
    if name in _EVEX_CONSTANTS:
        return wide
    # The allocator's XMM moves are SSE ones until use_vex_moves().
    evex = forms.get(VEX_MOVES.get(name, name))
    if evex is None:
        return None
    for spec in evex.operands_results:
        if isinstance(spec, WriteRegister) and spec.result_index == value.number:
            return _wide_class(typ.register_class, spec.constraint)
    return None


def recreated_low(
    value: Value, forms: dict[MIOperationName, MIOperationName]
) -> RegisterClass | None:
    """The class of `value` if recreating it can only write xmm0 to xmm15:
    its instruction reads no register, which is what allocation recreates
    rather than copies or reloads, and has no EVEX form in `forms`."""
    operation = value.owner
    typ = value.type
    if (
        not isinstance(operation, Operation)
        or not isinstance(typ, RegisterClassResult)
        or typ.register_class not in _WIDE
        or operation.name is ARBITRARY
        or any(
            isinstance(constraint, (RegisterClassOperand, FixedRegisterOperand))
            for constraint in operand_constraints(operation)
        )
        or wider_result(value, forms) is not None
    ):
        return None
    return typ.register_class


def _widen(operation: Operation, evex: MIOperationName) -> None:
    constraints = operand_constraints(operation)
    for spec in evex.operands_results:
        if isinstance(spec, ReadRegister):
            constraint = constraints[spec.operand_index]
            if not isinstance(constraint, RegisterClassOperand):
                continue
            if (
                constraint.register_class is CLS_VR512_0_15
                and constraint.subregister_index is not None
            ):
                # The low part of a ZMM register read in place.
                if spec.constraint in _MODELED:
                    constraint.register_class = CLS_VR512
            elif (
                constraint.subregister_index is None and constraint.outer_class is None
            ):
                wide = _wide_class(constraint.register_class, spec.constraint)
                if wide is not None:
                    constraint.register_class = wide
        elif isinstance(spec, WriteRegister):
            typ = operation.results[spec.result_index].type
            if isinstance(typ, RegisterClassResult) and typ.subregister_index is None:
                wide = _wide_class(typ.register_class, spec.constraint)
                if wide is not None:
                    typ.register_class = wide


def admit_extended_registers(function: MIFunction, policy: X86Policy) -> None:
    """Give the classes of their EVEX forms to the instructions allocation
    put in xmm16 to xmm31 outside their classes: the copies, reloads and
    rematerializations it makes take their class from the value they
    stand in for, but a register from where they go. A copy of a value of
    `x.vr256` for a tied operand of `x.vr256x` gets the tied result's
    register, which may be ymm16, and so does an edge's copy to a block
    argument that lives there. Runs after use_vex_moves(), when the moves
    are VEX ones; a zero or all-ones pseudo becomes the AVX-512 one."""
    forms = evex_forms(policy.features)
    if not forms:
        return
    for block in function.blocks:
        for operation in block.operations:
            constant = _EVEX_CONSTANTS.get(operation.name)
            if constant is not None:
                # Its class may be the wide one already.
                if _extended(operation):
                    _retarget(operation, constant)
                    _widen_values(operation.results)
                continue
            if not _outside_class(operation):
                continue
            evex = forms.get(operation.name)
            if evex is not None:
                _widen(operation, evex)


# Zero and all-ones pseudos, as allocation's rematerializations make them,
# and their AVX-512 forms, `vpxord` and `vpternlogd`, which reach xmm16 to
# xmm31.
_EVEX_CONSTANTS: dict[MIOperationName, MIOperationName] = {
    ins.I_V_SET0: ins.I_AVX512_128_SET0,
    ins.I_AVX_SET0: ins.I_AVX512_256_SET0,
    ins.I_V_SETALLONES: ins.I_AVX512_128_SETALLONES,
    ins.I_AVX2_SETALLONES: ins.I_AVX512_256_SETALLONES,
}

# What each of them stands in for, for regalloc/check.py.
EVEX_CONSTANT_ORIGINS: dict[MIOperationName, MIOperationName] = {
    evex: vex for vex, evex in _EVEX_CONSTANTS.items()
}


def _outside_class(operation: Operation) -> bool:
    """Whether a register operand or result of `operation` is in xmm16 to
    xmm31 but not in the class of its constraint."""
    for value, constraint in (
        *(
            (o.value, c)
            for o, c in zip(
                operation.operands, operand_constraints(operation), strict=True
            )
        ),
        *((r, r.type) for r in operation.results),
    ):
        if not isinstance(constraint, (RegisterClassOperand, RegisterClassResult)):
            continue
        register = assigned_register(value)
        if (
            register is not None
            and register.register_units & _EXTENDED_UNITS
            and register not in constraint.register_class
        ):
            return True
    return False


# Scalar loads that some CPUs take longer for in the EVEX form, and the loads
# of the same bits that they do not.
_INTEGER_SCALAR_LOADS: dict[MIOperationName, MIOperationName] = {
    ins.I_VMOVSDrm: ins.I_VMOVQI2PQIZrm,
    ins.I_VMOVSSrm: ins.I_VMOVDI2PDIZrm,
    ins.I_VMOVDDUPrm: ins.I_VPBROADCASTQZ128rm,
}


def x86_use_evex_forms(function: MIFunction, policy: X86Policy) -> None:
    """Give the instructions allocation put in xmm16 to xmm31 their EVEX
    opcodes. With `integer_scalar_evex_loads` those of scalar loads are the
    integer moves, `vmovq` for `vmovsd`."""
    forms = evex_forms(policy.features)
    if not forms:
        return
    if policy.integer_scalar_evex_loads:
        forms = forms | _INTEGER_SCALAR_LOADS
    for block in function.blocks:
        for operation in block.operations:
            # Without a pair the instruction is EVEX already, as VPMULLQ.
            use_evex_form(operation, forms)


def use_evex_form(
    operation: Operation, forms: dict[MIOperationName, MIOperationName]
) -> None:
    """Give `operation` its EVEX opcode of `forms` (evex_forms()) if a
    register of it is in xmm16 to xmm31; for a pass after allocation that
    puts a register into an operand's constraint, which the VEX opcode's
    class does not admit, as the undefined source of a conversion."""
    evex = forms.get(operation.name)
    if evex is not None and _extended(operation):
        _retarget(operation, evex)


def _retarget(operation: Operation, evex: MIOperationName) -> None:
    """The same operation under the EVEX opcode, whose properties have the
    same fields (`_layout()`)."""
    old = operation.props(MIOperationProperties)
    properties = evex.properties_type(
        **{
            field.name: copy(getattr(old, field.name))
            for field in fields(old)
            if field.init
        }
    )
    for field in fields(old):
        if not field.init:
            setattr(properties, field.name, copy(getattr(old, field.name)))
    operation.properties = properties
    operation.name = evex


def _extended(operation: Operation) -> bool:
    """Whether an operand or result of `operation` is in xmm16 to xmm31."""
    registers = [
        assigned_register(value)
        for value in (*operation.results, *(o.value for o in operation.operands))
    ]
    # An undefined source has its register in its constraint only
    # (x86/false_dependencies.py).
    registers += [
        constraint.expected_register
        for constraint in operand_constraints(operation)
        if isinstance(constraint, FixedRegisterOperand)
    ]
    return any(
        register is not None and register.register_units & _EXTENDED_UNITS
        for register in registers
    )
