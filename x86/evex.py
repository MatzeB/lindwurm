"""xmm16 to xmm31 under AVX-512: the classes before allocation, the EVEX
opcodes after it.

`widen_evex_classes()` runs right before register allocation. With AVX-512F
and VL, an instruction whose EVEX form the subtarget has (`EVEX_FORMS`,
generated from LLVM's records, with the features each form needs) keeps its
VEX opcode, but its register operands and results take the EVEX classes,
`x.vr128x` and `x.vr256x`, which add xmm16 to xmm31 (ymm16 to ymm31). The
passes before allocation, which match opcodes and classes, see nothing new.
`_narrow_to_use_classes()` in x86/regalloc.py then narrows each value read
where only xmm0 to xmm15 will do back to those.

`x86_use_evex_forms()` runs last: an instruction given a register of xmm16 to
xmm31 takes its EVEX opcode. The assembly is the same, `vaddss` either way,
and the assembler encodes EVEX where a register needs it; LLVM selects EVEX
and re-encodes as VEX what does not (X86CompressEVEX), which comes to the
same.
"""

from __future__ import annotations

from copy import copy
from dataclasses import fields
from functools import cache
from typing import cast

from ir.ir import Operation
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
)
from .policy import X86Policy

# The predicates of EVEX forms, by the feature each requires; a form with
# another predicate is not used.
_PREDICATE_FEATURES = {
    "HasAVX512": X86Feature.FeatureAVX512,
    "HasVLX": X86Feature.FeatureVLX,
    "HasBWI": X86Feature.FeatureBWI,
    "HasDQI": X86Feature.FeatureDQI,
}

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
    for vex_name, (evex_name, predicates) in ins.EVEX_FORMS.items():
        required = [_PREDICATE_FEATURES.get(p) for p in predicates]
        if not all(f is not None and f in features for f in required):
            continue
        vex = getattr(ins, f"I_{vex_name}", None)
        evex = getattr(ins, f"I_{evex_name}", None)
        if (
            isinstance(vex, MIOperationName)
            and isinstance(evex, MIOperationName)
            and _layout(vex) == _layout(evex)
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
    xmm16 to xmm31 as well."""
    forms = evex_forms(policy.features)
    if not forms:
        return
    for block in function.blocks:
        for operation in block.operations:
            evex = forms.get(operation.name)
            if evex is not None:
                _widen(operation, evex)


def _widen(operation: Operation, evex: MIOperationName) -> None:
    constraints = operand_constraints(operation)
    for spec in evex.operands_results:
        if isinstance(spec, ReadRegister):
            constraint = constraints[spec.operand_index]
            if (
                isinstance(constraint, RegisterClassOperand)
                and constraint.subregister_index is None
                and constraint.outer_class is None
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
            if not _outside_class(operation):
                continue
            evex = forms.get(operation.name)
            if evex is not None:
                _widen(operation, evex)
                continue
            constant = _EVEX_CONSTANTS.get(operation.name)
            if constant is not None:
                _retarget(operation, constant)
                typ = operation.results[0].type
                assert isinstance(typ, RegisterClassResult)
                typ.register_class = _WIDE[typ.register_class]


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


def x86_use_evex_forms(function: MIFunction, policy: X86Policy) -> None:
    """Give the instructions allocation put in xmm16 to xmm31 their EVEX
    opcodes."""
    forms = evex_forms(policy.features)
    if not forms:
        return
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
