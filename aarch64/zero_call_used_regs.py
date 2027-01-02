"""Zero the registers a caller may see after a return: clang's
`-fzero-call-used-regs=KIND`, the function attribute
`"zero-call-used-regs"="KIND"` (`AArch64Policy.zero_call_used_regs`,
llvm_ir/zero_call_used_regs.py).

`zero_aarch64_call_used_registers()` runs after the pairs pass, whose
store pairs may take a scratch register anew, and before block merging,
which then shares the zeroing tails of returns as one copy; the passes
behind it move or copy whole blocks and tails, and none writes a register
past the zeroing. In front of every RET and every sibling call it
zeroes the registers LLVM's `PEI::insertZeroCallUsedRegs()` and
`AArch64FrameLowering::emitZeroCallUsedRegs()` pick:

- X0 to X18 (not X18 where the platform reserves it), and under the kinds
  without `gpr` Q0 to Q7 and Q16 to Q31: the registers a callee may change,
  as X19 to X30 and D8 to D15 are preserved;
- of those, with `used`, the ones an instruction names in its fields, as
  LLVM counts only explicit operands: a call's arguments, results and
  clobbers do not count; with `arg`, X0 to X8, X15 and Q0 to Q7, and with both
  the arguments the function receives and reads;
- less every register a return or sibling call passes on: return values, a
  sibling call's arguments and target.

An X register is zeroed by `mov xN, #0` (MOVZ), a vector register by
`movi vN.2d, #0`, as llc. Where the CPU has SVE, llc writes `mov zN.d, #0`
instead, which a NEON write equals: it zeroes the bits above 128 as well.
The kinds that would clear SVE predicate registers are refused by the
policy.

A function with `"zero-call-used-regs"="used-gpr"` that computes in X8 and
returns in X0 ends in

    madd x0, x0, x1, x8
    mov  x1, #0
    mov  x8, #0
    ret
"""

from __future__ import annotations

from collections.abc import Iterable

from ir.ir import Operation, Value
from llvm_ir.zero_call_used_regs import ZeroKind
from mir.mifunction import REGISTERS_ASSIGNED, MIFunction
from mir.mioperation import (
    ControlFlowShape,
    MIOperationName,
    ReadRegister,
    RegisterClassResult,
    WriteRegister,
    clobbered_register_units,
    is_mi_operation,
    new_mi_operation,
)
from mir.registers import Register, RegisterUnits, assigned_register

from .emit import writes_zero_register
from .gen import instructions as i
from .gen import registers as r
from .policy import AArch64Policy

# The registers a callee may change, in register order, as llc zeroes them.
_GPRS = tuple(getattr(r, f"R_X{n}") for n in range(19))
_VECTORS = tuple(getattr(r, f"R_Q{n}") for n in (*range(8), *range(16, 32)))
# Argument registers (AArch64RegisterInfo::isArgumentRegister()): X8 of an
# indirect result and X15 of `nest` count, on Linux and Darwin alike.
_ARGUMENTS = (*_GPRS[:9], r.R_X15, *_VECTORS[:8])


def zero_aarch64_call_used_registers(function: MIFunction) -> None:
    assert function.has_property(REGISTERS_ASSIGNED)
    policy = function.policy
    assert isinstance(policy, AArch64Policy)
    if policy.zero_call_used_regs == "skip":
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
    registers = _registers_to_zero(function, policy, exits)
    for exit in exits:
        zeroed = _zeroed_before(exit, registers)
        for register in registers:
            if register not in zeroed:
                _zero(exit, register)


def _registers_to_zero(
    function: MIFunction, policy: AArch64Policy, exits: list[Operation]
) -> list[Register]:
    kind = ZeroKind.of(policy.zero_call_used_regs)
    reserved = (
        r.R_X18.register_units
        if policy.darwin or "reserve-x18" in policy.features
        else 0
    )
    candidates = [g for g in _GPRS if not g.register_units & reserved]
    if not kind.only_gpr:
        candidates += _VECTORS
    used = _used_units(function) if kind.only_used else 0
    arguments = (
        _units(assigned_register(a) for a in function.entry().arguments if a.uses)
        if kind.only_used
        else _units(_ARGUMENTS)
    )
    passed = 0
    for exit in exits:
        values = [operand.value for operand in exit.operands]
        # Not the result of a sibling call, which the callee writes.
        values += [
            operand.value
            for edge in exit.block.outs
            for operand in edge.operands
            if operand.value.owner is not exit
        ]
        passed |= _units(assigned_register(value) for value in values)
    return [
        register
        for register in candidates
        if (not kind.only_used or register.register_units & used)
        and (not kind.only_arg or register.register_units & arguments)
        and not register.register_units & passed
    ]


def _units(registers: Iterable[Register | None]) -> RegisterUnits:
    units = 0
    for register in registers:
        if register is not None:
            units |= register.register_units
    return units


def _used_units(function: MIFunction) -> RegisterUnits:
    """The registers the function's instructions name, as LLVM counts
    only explicit operands: those of the instruction's fields. A call's
    arguments and results follow its fields, and an exit passes its
    operands on; a compare writes the zero register, not the one its
    unread result was given."""
    values: list[Value] = []
    for block in function.blocks:
        for operation in block.operations:
            name = operation.name
            if (
                not isinstance(name, MIOperationName)
                or name.control_flow is ControlFlowShape.EXIT
            ):
                continue
            for spec in name.operands_results:
                if spec.name is None:
                    continue
                if isinstance(spec, ReadRegister):
                    values.append(operation.operands[spec.operand_index].value)
                elif isinstance(spec, WriteRegister) and not (
                    spec.result_index == 0 and writes_zero_register(operation)
                ):
                    values.append(operation.results[spec.result_index])
    return _units(assigned_register(value) for value in values)


def _zeroed_before(exit: Operation, registers: list[Register]) -> set[Register]:
    """Those of `registers` whose last write in the exit's block zeroes
    them whole, which llc's MachineLateInstrsCleanup does not repeat
    either. A write of a W or D register zeroes the rest of it."""
    zeroed: set[Register] = set()
    decided = 0
    operations = exit.block.operations
    for operation in reversed(operations[: operations.index(exit)]):
        written = clobbered_register_units(operation) | _units(
            assigned_register(result) for result in operation.results
        )
        if not written & ~decided:
            continue
        if _zeroes(operation):
            zeroed.update(
                register
                for register in registers
                if register.register_units & written & ~decided
            )
        decided |= (
            _units(
                register for register in registers if register.register_units & written
            )
            | written
        )
    return zeroed


def _zeroes(operation: Operation) -> bool:
    """Whether `operation` writes zero to all of its register."""
    name = operation.name
    properties = operation.properties
    if name in (i.I_MOVZXi, i.I_MOVZWi):
        return getattr(properties, "imm", None) == 0
    if name in (i.I_MOVIv2d_ns, i.I_MOVIv16b_ns, i.I_MOVID):
        return getattr(properties, "imm8", None) == 0
    return False


def _zero(exit: Operation, register: Register) -> None:
    """`mov xN, #0` or `movi vN.2d, #0` in front of `exit`."""
    if register in _GPRS:
        zero = new_mi_operation(
            i.I_MOVZXi, exit.block, i.I_MOVZXi.properties_type(imm=0, shift=0)
        )
        result = RegisterClassResult(r.CLS_GPR64)
    else:
        zero = new_mi_operation(
            i.I_MOVIv2d_ns, exit.block, i.I_MOVIv2d_ns.properties_type(imm8=0)
        )
        result = RegisterClassResult(r.CLS_FPR128)
    result._register = register
    zero.add_result(result)
