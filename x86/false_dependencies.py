"""The x86 hooks of scheduler/false_dependencies.py.

The SSE conversions and square roots into a scalar write the low lanes of
their XMM register and keep the rest: `cvtsi2sd %rax, %xmm1` waits for the
last value of %xmm1, although nothing reads the upper half. LLVM lists them
in `X86InstrInfo::hasPartialRegUpdate()`: the conversions from integers
(`cvtsi2ss`/`cvtsi2sd`, 32 and 64 bits), between single and double
precision, `sqrtss`/`sqrtsd`, `rcpss`, `rsqrtss` and `roundss`/`roundsd`,
from registers and from memory. An instruction whose source is its own
destination depends on it anyway and is left alone.

The preferred distance is LLVM's default `-partial-reg-update-clearance`,
64 instructions. The break is `V_SET0`, written `xorps %x, %x`, which the
processor recognizes as independent of %x and executes without a unit.
"""

from __future__ import annotations

from ir.ir import Operation
from mir.mifunction import MIFunction
from mir.mioperation import MIOperationName, RegisterClassResult, WriteRegister
from mir.registers import assigned_register
from scheduler.false_dependencies import break_false_dependencies
from target.registers import Register

from .gen import instructions as ins
from .gen.registers import CLS_VR128
from .mutate import insert_before
from .operands import add_reg_res

PARTIAL_REGISTER_UPDATE_CLEARANCE = 64

PARTIAL_REGISTER_UPDATES: frozenset[MIOperationName] = frozenset(
    {
        ins.I_CVTSI2SSrr,
        ins.I_CVTSI2SSrm,
        ins.I_CVTSI642SSrr,
        ins.I_CVTSI642SSrm,
        ins.I_CVTSI2SDrr,
        ins.I_CVTSI2SDrm,
        ins.I_CVTSI642SDrr,
        ins.I_CVTSI642SDrm,
        ins.I_CVTSD2SSrr,
        ins.I_CVTSD2SSrm,
        ins.I_CVTSS2SDrr,
        ins.I_CVTSS2SDrm,
        ins.I_SQRTSSr,
        ins.I_SQRTSSm,
        ins.I_SQRTSDr,
        ins.I_SQRTSDm,
        ins.I_RCPSSr,
        ins.I_RCPSSm,
        ins.I_RSQRTSSr,
        ins.I_RSQRTSSm,
        ins.I_ROUNDSSri,
        ins.I_ROUNDSSmi,
        ins.I_ROUNDSDri,
        ins.I_ROUNDSDmi,
    }
)


def _partial_update(operation: Operation) -> tuple[Register, int] | None:
    name = operation.name
    if name not in PARTIAL_REGISTER_UPDATES:
        return None
    assert isinstance(name, MIOperationName)
    spec = name.RES_dst
    assert isinstance(spec, WriteRegister)
    register = assigned_register(operation.results[spec.result_index])
    if register is None:
        return None
    for operand in operation.operands:
        source = assigned_register(operand.value)
        if source is not None and source.register_units & register.register_units:
            return None
    return register, PARTIAL_REGISTER_UPDATE_CLEARANCE


def _zero(operation: Operation, register: Register) -> None:
    zero = Operation(ins.I_V_SET0, None, ins.I_V_SET0.properties_type())
    result = add_reg_res(zero, ins.I_V_SET0.RES_dst)
    assert isinstance(result.type, RegisterClassResult)
    assert register in CLS_VR128
    result.type._register = register
    insert_before(operation, zero)


def x86_break_false_dependencies(function: MIFunction) -> None:
    break_false_dependencies(function, _partial_update, _zero)
