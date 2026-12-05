"""The x86 hooks of scheduler/false_dependencies.py.

The SSE conversions and square roots into a scalar write the low lanes of
their XMM register and keep the rest: `cvtsi2sd %rax, %xmm1` waits for the
last value of %xmm1, although nothing reads the upper half. LLVM lists them
in `X86InstrInfo::hasPartialRegUpdate()`, and so does
`PARTIAL_REGISTER_UPDATES` in x86/instruction_lists.py: the conversions from integers
(`cvtsi2ss`/`cvtsi2sd`, 32 and 64 bits), between single and double
precision, `sqrtss`/`sqrtsd`, `rcpss`, `rsqrtss` and `roundss`/`roundsd`,
from registers and from memory. An instruction whose source is its own
destination depends on it anyway and is left alone.

The preferred distance is LLVM's default `-partial-reg-update-clearance`,
64 instructions. The break is `V_SET0`, written `xorps %x, %x`, which the
processor recognizes as independent of %x and executes without a unit.

Some processors also wait for the last value of the destination of
`popcnt` (TuningPOPCNTFalseDeps) or of `lzcnt` and `tzcnt`
(TuningLZCNTFalseDeps), 32 and 64 bits, although they write all of it;
LLVM's `hasPartialRegUpdate()` adds them for those tunings, and so does
`_partial_update()` with the function's policy. Their break is `MOV32r0`,
written `xorl %e, %e`. It clobbers EFLAGS, which are dead in front of these
instructions since they write them.

Scalar VEX conversions, from registers or memory, may instead have an
ARBITRARY upper-lane source.
After allocation and layout, pick a physical source with a true dependency
or the greatest clearance (128 instructions preferred), the highest register
where several have it, as llc does. A recent source gets a zero only if it is
dead: live values must survive an undefined read. The candidates are the
operand's class, which reaches xmm16 to xmm31 only where allocation put the
destination there (x86/evex.py); a source there gives the instruction its
EVEX opcode right away, as `vcvtsi2ss` in LLVM already is under AVX-512,
since the VEX opcode's class does not admit it.
"""

from __future__ import annotations

from functools import partial

from ir.ir import INVALID_BLOCK, Operation, Value
from mir.arbitrary import is_arbitrary
from mir.mifunction import BLOCKS_LAYOUTED, REGISTERS_ASSIGNED, MIFunction
from mir.mioperation import (
    FixedRegisterOperand,
    MIOperationName,
    ReadRegister,
    RegisterClassOperand,
    RegisterClassResult,
    WriteRegister,
    operand_constraints,
)
from mir.registers import (
    Register,
    RegisterUnits,
    assigned_register,
    get_recursive_sub_register,
    outer_register,
)
from regalloc.liveness import LivenessInfo, compute_liveness, liveness_step_backward
from scheduler.false_dependencies import (
    break_false_dependencies,
    distance_to_last_write,
)

from .evex import evex_forms, use_evex_form
from .gen import instructions as ins
from .gen.features import X86Feature
from .gen.registers import CLS_GR32, CLS_GR64, CLS_VR128, CLS_VR128X, R_EFLAGS
from .instruction_lists import (
    PARTIAL_REGISTER_UPDATES,
    VEX_FP_UNARY,
    VEX_INT_CONVERSIONS,
    VEX_INT_MEMORY_CONVERSIONS,
)
from .mutate import insert_before
from .operands import add_reg_res
from .policy import function_policy

PARTIAL_REGISTER_UPDATE_CLEARANCE = 64
UNDEF_REGISTER_CLEARANCE = 128
_UNDEF_SOURCE_INSTRUCTIONS = frozenset(
    (
        *VEX_INT_CONVERSIONS.values(),
        *VEX_INT_MEMORY_CONVERSIONS.values(),
        *VEX_FP_UNARY.values(),
        ins.I_VCVTUSI2SDZrr,
        ins.I_VCVTUSI2SDZrm,
        ins.I_VCVTUSI2SSZrr,
        ins.I_VCVTUSI2SSZrm,
        ins.I_VCVTUSI642SDZrr,
        ins.I_VCVTUSI642SDZrm,
        ins.I_VCVTUSI642SSZrr,
        ins.I_VCVTUSI642SSZrm,
    )
)


_POPCNT = frozenset(
    (ins.I_POPCNT32rr, ins.I_POPCNT32rm, ins.I_POPCNT64rr, ins.I_POPCNT64rm)
)
_LZCNT_TZCNT = frozenset(
    (
        ins.I_LZCNT32rr,
        ins.I_LZCNT32rm,
        ins.I_LZCNT64rr,
        ins.I_LZCNT64rm,
        ins.I_TZCNT32rr,
        ins.I_TZCNT32rm,
        ins.I_TZCNT64rr,
        ins.I_TZCNT64rm,
    )
)


def false_dependency_instructions(features: X86Feature) -> frozenset[MIOperationName]:
    """The instructions with a false dependency on their destination."""
    names = PARTIAL_REGISTER_UPDATES
    if X86Feature.TuningPOPCNTFalseDeps in features:
        names |= _POPCNT
    if X86Feature.TuningLZCNTFalseDeps in features:
        names |= _LZCNT_TZCNT
    return names


def _partial_update(
    names: frozenset[MIOperationName], operation: Operation
) -> tuple[Register, int] | None:
    name = operation.name
    if name not in names:
        return None
    assert isinstance(name, MIOperationName)
    spec = name.RES_dst
    assert isinstance(spec, WriteRegister)
    register = _value_register(operation.results[spec.result_index])
    if register is None:
        return None
    for operand in operation.operands:
        source = _value_register(operand.value)
        if source is not None and source.register_units & register.register_units:
            return None
    return register, PARTIAL_REGISTER_UPDATE_CLEARANCE


def _value_register(value: Value) -> Register | None:
    """The register that holds `value`: the subregister its type selects of
    the assigned one, as `xmm5` for `x.vr256<sub_xmm>[x.ymm5]`, the low half
    of a YMM value."""
    register = assigned_register(value)
    typ = value.type
    if (
        register is not None
        and isinstance(typ, RegisterClassResult)
        and typ.subregister_index is not None
    ):
        return get_recursive_sub_register(register, typ.subregister_index)
    return register


def _zero(operation: Operation, register: Register) -> None:
    # A 32-bit count, `popcnt %ecx, %eax`, as a 64-bit one: `xorl %eax, %eax`,
    # which writes the whole register, as LLVM's breakPartialRegDependency().
    if register in CLS_GR32:
        register = outer_register(register, CLS_GR64)
    if register in CLS_GR64:
        _zero_integer(operation, register)
        return
    # xmm16 to xmm31 are zeroed by an EVEX `vpxord`, which needs only VL, as
    # LLVM expands AVX512_128_SET0 there.
    op = ins.I_V_SET0 if register in CLS_VR128 else ins.I_AVX512_128_SET0
    zero = Operation(op, INVALID_BLOCK, op.properties_type())
    result = add_reg_res(zero, op.RES_dst)
    assert isinstance(result.type, RegisterClassResult)
    assert register in CLS_VR128X
    if op is ins.I_AVX512_128_SET0:
        result.type.register_class = CLS_VR128X
    result.type._register = register
    insert_before(operation, zero)


def _zero_integer(operation: Operation, register: Register) -> None:
    zero = Operation(ins.I_MOV32r0, INVALID_BLOCK, ins.I_MOV32r0.properties_type())
    result = add_reg_res(zero, ins.I_MOV32r0.RES_dst)
    assert isinstance(result.type, RegisterClassResult)
    result.type._register = register
    flags = add_reg_res(zero, ins.I_MOV32r0.RES_EFLAGS)
    assert assigned_register(flags) is R_EFLAGS
    insert_before(operation, zero)


def _pick_undef_source(
    function: MIFunction,
    operation: Operation,
    forms: dict[MIOperationName, MIOperationName],
) -> Register | None:
    """Reuse a true dependency or maximize an undef source's clearance.

    Prefer the highest register among those with the full clearance, and
    the destination among equally recent ones. Return a recent chosen
    register for a possible break; the caller must check liveness before
    overwriting it. A choice in xmm16 to xmm31 gives `operation` its EVEX
    opcode of `forms`, whose class admits it.
    """
    name = operation.name
    if name not in _UNDEF_SOURCE_INSTRUCTIONS:
        return None
    assert isinstance(name, MIOperationName)
    source = name.OP_src1
    assert isinstance(source, ReadRegister)
    index = source.operand_index
    if not is_arbitrary(operation.operands[index].value):
        return None
    constraints = operand_constraints(operation)
    constraint = constraints[index]
    if (
        not isinstance(constraint, RegisterClassOperand)
        or constraint.tied_to is not None
    ):
        return None
    destination = name.RES_dst
    assert isinstance(destination, WriteRegister)
    register = _value_register(operation.results[destination.result_index])
    assert register is not None and register in constraint.register_class
    for operand in operation.operands:
        actual = _value_register(operand.value)
        if actual is not None and actual in constraint.register_class:
            constraints[index] = FixedRegisterOperand(actual)
            use_evex_form(operation, forms)
            return None
    # Highest first, as llc: a callee writes the low registers, and its
    # writes do not count here.
    # xmm16 to xmm31 (x86/evex.py) only where the destination needs EVEX
    # anyway: the source alone would cost the longer encoding.
    candidates = constraint.register_class.members
    if register in CLS_VR128:
        candidates = [member for member in candidates if member in CLS_VR128]
    best, best_distance = register, -1
    destination_distance = -1
    for candidate in reversed(candidates):
        distance = distance_to_last_write(
            function, operation, candidate.register_units, UNDEF_REGISTER_CLEARANCE
        )
        if candidate is register:
            destination_distance = distance
        if distance > best_distance:
            best, best_distance = candidate, distance
        if distance >= UNDEF_REGISTER_CLEARANCE:
            break
    # A recent source needs a zero, and the destination is free for it.
    if (
        best_distance < UNDEF_REGISTER_CLEARANCE
        and destination_distance == best_distance
    ):
        best = register
    constraints[index] = FixedRegisterOperand(best)
    use_evex_form(operation, forms)
    return best if best_distance < UNDEF_REGISTER_CLEARANCE else None


def _live_units_before(operation: Operation, liveness: LivenessInfo) -> RegisterUnits:
    live = liveness[operation.block].live_out.copy()
    for candidate in reversed(operation.block.operations):
        liveness_step_backward(set(), candidate, live)
        if candidate is operation:
            break
    units = 0
    for value in live:
        register = assigned_register(value)
        if register is not None:
            units |= register.register_units
    return units


def x86_break_false_dependencies(function: MIFunction) -> None:
    assert function.has_property(REGISTERS_ASSIGNED)
    assert function.has_property(BLOCKS_LAYOUTED)
    features = function_policy(function).features
    forms = evex_forms(features)
    liveness: LivenessInfo | None = None
    for block in function.blocks:
        for operation in list(block.operations):
            register = _pick_undef_source(function, operation, forms)
            if register is not None:
                if liveness is None:
                    liveness = compute_liveness(set(), function)
                if (
                    not _live_units_before(operation, liveness)
                    & register.register_units
                ):
                    _zero(operation, register)
    names = false_dependency_instructions(features)
    break_false_dependencies(function, partial(_partial_update, names), _zero)
