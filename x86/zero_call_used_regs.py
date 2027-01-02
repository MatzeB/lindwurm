"""Zero the registers a caller may see after a return: clang's
`-fzero-call-used-regs=KIND`, the function attribute
`"zero-call-used-regs"="KIND"` (`X86Policy.zero_call_used_regs`).

`x86_zero_call_used_registers()` runs after register allocation, frame
lowering and block layout. In front of every return and tail call it
zeroes the registers LLVM's `PEI::insertZeroCallUsedRegs()` picks:

- the general-purpose registers (`gpr` kinds) or those and the vector
  registers (the others) that the convention lets a callee change, not
  RSP, RBP and the callee-saved ones;
- of those, with `used`, the ones an operation of the function reads or
  writes (a call's clobbers do not count, as LLVM counts no implicit
  operand); with `arg`, the argument registers, and with both the
  arguments the function receives;
- less every register a return or tail call of the function passes on:
  return values, a tail call's arguments and target.

`xorl %eax, %eax` zeroes RAX, `xorps %xmm0, %xmm0` (`vxorps` with AVX,
which zeroes the YMM and ZMM register around it too) XMM0; where the exit
reads the flags, `movl $0` zeroes without touching them. x87 and AVX-512
mask registers are not zeroed: the policy refuses `all`, which includes
them always, and this pass `used` where the function uses them.

A function with `"zero-call-used-regs"="used-gpr"` that computes in RCX
and R8 and returns in RAX ends in

    movl %ecx, %eax
    ...
    xorl %ecx, %ecx
    xorl %r8d, %r8d
    retq
"""

from __future__ import annotations

from collections.abc import Iterable

from ir.ir import INVALID_BLOCK, Operation, Value
from mir.mifunction import REGISTERS_ASSIGNED, MIFunction
from mir.mioperation import (
    ControlFlowShape,
    MIOperationName,
    RegisterClassResult,
    is_mi_operation,
)
from mir.registers import Register, RegisterUnits, assigned_register

from .calling_convention import (
    FP_PARAMETER_REGS,
    GR_CALLEE_SAVED_UNITS,
    GR_PARAMETER_REGS,
)
from .gen import instructions as ins
from .gen.features import X86Feature
from .gen.registers import (
    CLS_GR64,
    CLS_RFP80,
    CLS_VK64,
    CLS_VR128,
    CLS_VR128X,
    R_EFLAGS,
    R_R8,
    R_R9,
    R_R10,
    R_R11,
    R_RAX,
    R_RCX,
    R_RDI,
    R_RDX,
    R_RIP,
    R_RSI,
)
from .mutate import insert_before
from .operands import add_reg_res
from .policy import UnsupportedAttributeError, function_policy

# The caller-saved GPRs of every x86-64 CPU, in register order.
_LEGACY_GPRS = (R_RAX, R_RCX, R_RDX, R_RSI, R_RDI, R_R8, R_R9, R_R10, R_R11)


def x86_zero_call_used_registers(function: MIFunction) -> None:
    assert function.has_property(REGISTERS_ASSIGNED)
    policy = function_policy(function)
    kind = policy.zero_call_used_regs
    if kind == "skip":
        return
    exits = [
        operation
        for block in function.blocks
        for operation in block.operations
        if is_mi_operation(operation)
        and operation.name.control_flow is ControlFlowShape.EXIT  # ty: ignore[unresolved-attribute]
    ]
    if not exits:
        return
    registers = _registers_to_zero(function, kind, policy.features, exits)
    for exit in exits:
        flags = any(
            assigned_register(operand.value) is R_EFLAGS for operand in exit.operands
        )
        for register in registers:
            _zero(exit, register, flags)


def _registers_to_zero(
    function: MIFunction, kind: str, features: X86Feature, exits: list[Operation]
) -> list[Register]:
    only_used = kind.startswith("used")
    only_gpr = "gpr" in kind
    only_arg = kind.endswith("arg")
    # R16 to R31 only where APX gives them.
    general = CLS_GR64.members if X86Feature.FeatureEGPR in features else _LEGACY_GPRS
    candidates: list[Register] = [
        register
        for register in general
        if not register.register_units & GR_CALLEE_SAVED_UNITS and register is not R_RIP
    ]
    if not only_gpr:
        vectors = CLS_VR128X if X86Feature.FeatureAVX512 in features else CLS_VR128
        candidates += vectors.members
    used = _used_units(function) if only_used else 0
    arguments = (
        _units(assigned_register(a) for a in function.entry().arguments)
        if only_used
        else _units((*GR_PARAMETER_REGS, *FP_PARAMETER_REGS))
    )
    passed = 0
    for exit in exits:
        values = [operand.value for operand in exit.operands]
        # Not the result of a tail call, which the callee writes.
        values += [
            operand.value
            for edge in exit.block.outs
            for operand in edge.operands
            if operand.value.owner is not exit
        ]
        passed |= _units(assigned_register(value) for value in values)
    # LLVM zeroes the x87 stack (eight `fldz` and `fstp %st(0)`) and the
    # mask registers too where they are to be zeroed: under `all`, which
    # the policy refuses, and under `used` where the function uses them.
    if kind == "used" and used & (CLS_RFP80.register_units | CLS_VK64.register_units):
        raise UnsupportedAttributeError(
            f'@{function.name}: unsupported "zero-call-used-regs"="used": '
            "zeroing x87 and mask registers"
        )
    return [
        register
        for register in candidates
        if (not only_used or register.register_units & used)
        and (not only_arg or register.register_units & arguments)
        and not register.register_units & passed
    ]


def _units(registers: Iterable[Register | None]) -> RegisterUnits:
    units = 0
    for register in registers:
        if register is not None:
            units |= register.register_units
    return units


def _used_units(function: MIFunction) -> RegisterUnits:
    """The registers of the values the function's operations define or its
    blocks receive, the arguments among them: in SSA, every register an
    operation reads holds one of those. The result of a tail call is the
    callee's, and the arguments of the exit block, which has no operations,
    are what the exits pass on."""
    values: list[Value] = []
    for block in function.blocks:
        if not block.operations:
            continue
        values += block.arguments
        for operation in block.operations:
            if operation.name.control_flow is not ControlFlowShape.EXIT:  # ty: ignore[unresolved-attribute]
                values += operation.results
    return _units(assigned_register(value) for value in values)


def _zero(exit: Operation, register: Register, flags: bool) -> None:
    op: MIOperationName
    if register in CLS_GR64:
        op = ins.I_MOV32ri if flags else ins.I_MOV32r0
        properties = op.properties_type(src=0) if flags else op.properties_type()
        zero = Operation(op, INVALID_BLOCK, properties)
        result = add_reg_res(zero, op.RES_dst)
        assert isinstance(result.type, RegisterClassResult)
        result.type._register = register
        if not flags:
            add_reg_res(zero, op.RES_EFLAGS)
    else:
        op = ins.I_V_SET0 if register in CLS_VR128 else ins.I_AVX512_128_SET0
        zero = Operation(op, INVALID_BLOCK, op.properties_type())
        result = add_reg_res(zero, op.RES_dst)
        assert isinstance(result.type, RegisterClassResult)
        if op is ins.I_AVX512_128_SET0:
            result.type.register_class = CLS_VR128X
        result.type._register = register
    insert_before(exit, zero)
