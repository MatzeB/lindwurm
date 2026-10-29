"""Select a call of inline assembly as `INLINEASM` (x86/inline_asm.py).

LLVM numbers the constraints outputs first: each direct output is a result
of the call, a struct of them where there are several; an indirect one, as
`=*m`, and every input take the call's arguments in order. Inputs are
registers, fixed or of a class, immediates where the constraint allows one
and the value is a constant, or memory where the argument is its address.
An input tied to an output shares the output's register. An early-clobber
output (`=&r`) is written before the inputs are read: its result is
`early_clobber`, and the allocator keeps it out of every input's register
but its tied one's. One in a named register, as `=&{eax}`, is rejected.

The operation takes the call's state and makes one, whether or not the
assembly has side effects or touches memory: it stays where the program
has it.
"""

from __future__ import annotations

from ir.ir import Operation, Value
from isel import matchers as g
from isel.generic_ops import LLVMSource
from isel.isel import isel_map_state, isel_map_value, isel_parent
from llvm_ir.instructions import InlineAsm
from llvm_ir.types import (
    IntegerType,
    PointerType,
    StructType,
    Type,
    typ_double,
    typ_float,
)
from mir.mioperation import (
    FixedRegisterOperand,
    FixedRegisterResult,
    OperandConstraintType,
    RegisterClassOperand,
    RegisterClassResult,
    ResultConstraintType,
    new_mi_operation,
    operand_constraints,
)
from mir.register import Register, RegisterClass, get_recursive_sub_register

from .. import isel
from ..gen.registers import CLS_GR64, CLS_VR128, X86SubReg
from ..inline_asm import (
    I_INLINEASM,
    AsmOperand,
    AsmOperandKind,
    AsmOperands,
    Constraint,
    InlineAsmError,
    InlineAsmProperties,
    allows_immediate,
    allows_memory,
    allows_register,
    allows_vector,
    parse_constraints,
)
from ..operands import add_state_res
from .isel_context import X86ISel

_SUB_REGISTERS = {
    8: X86SubReg.sub_8bit,
    16: X86SubReg.sub_16bit,
    32: X86SubReg.sub_32bit,
}


def _bits(typ: Type) -> int:
    if isinstance(typ, IntegerType) and typ.bits in (8, 16, 32, 64):
        return typ.bits
    if isinstance(typ, PointerType):
        return 64
    if typ is typ_float:
        return 32
    if typ is typ_double:
        return 64
    raise InlineAsmError(f"inline asm operand of type {typ}")


def _vector(typ: Type) -> bool:
    return typ is typ_float or typ is typ_double


def _full_register(register: Register) -> tuple[Register, X86SubReg | None]:
    """The 64-bit register around a general-purpose register `{eax}` names,
    and the part of it; vector registers are as they are."""
    for full in CLS_GR64:
        if full is register:
            return full, None
        for index in (
            X86SubReg.sub_32bit,
            X86SubReg.sub_16bit,
            X86SubReg.sub_8bit,
            X86SubReg.sub_8bit_hi,
        ):
            if get_recursive_sub_register(full, index) is register:
                return full, index
    return register, None


def _register_class(constraint: Constraint, typ: Type) -> RegisterClass:
    if _vector(typ) and allows_vector(constraint):
        return CLS_VR128
    if not _vector(typ) and allows_register(constraint):
        return CLS_GR64
    raise InlineAsmError(
        f"inline asm constraint '{constraint.codes}' for a value of type {typ}"
    )


def _fixed(register: Register, bits: int) -> tuple[Register, X86SubReg | None]:
    full, index = _full_register(register)
    if full in CLS_GR64 and index is None:
        index = _SUB_REGISTERS.get(bits)
    return full, index


def _result_constraint(constraint: Constraint, typ: Type) -> ResultConstraintType:
    bits = _bits(typ)
    if constraint.register is not None:
        if constraint.early_clobber:
            raise InlineAsmError("inline asm early-clobber output in a named register")
        full, index = _fixed(constraint.register, bits)
        return FixedRegisterResult(full, index)
    register_class = _register_class(constraint, typ)
    result = RegisterClassResult(register_class, early_clobber=constraint.early_clobber)
    if register_class is CLS_GR64:
        result.subregister_index = _SUB_REGISTERS.get(bits)
    return result


def _operand_constraint(
    constraint: Constraint, typ: Type
) -> FixedRegisterOperand | RegisterClassOperand:
    bits = _bits(typ)
    if constraint.register is not None:
        full, index = _fixed(constraint.register, bits)
        return FixedRegisterOperand(full, index)
    register_class = _register_class(constraint, typ)
    operand = RegisterClassOperand(register_class)
    if register_class is CLS_GR64:
        operand.subregister_index = _SUB_REGISTERS.get(bits)
    return operand


def _output_types(call: Operation, count: int) -> list[Type]:
    typ = g.attr(call, "function_type").return_type
    if count == 0:
        return []
    if count == 1:
        return [typ]
    if not isinstance(typ, StructType) or len(typ.contained_types) != count:
        raise InlineAsmError("inline asm outputs do not match its result type")
    return list(typ.contained_types)


def select_inline_asm(ctx: X86ISel, call: Operation) -> tuple[Value, Value | None]:
    """The state after the assembly, and its result where it has one
    output; several are the parts of the call's struct."""
    callee = call.operands[0].value.owner
    assert isinstance(callee, Operation)
    source = callee.properties
    assert isinstance(source, LLVMSource)
    asm = source.value
    assert isinstance(asm, InlineAsm)
    if asm.intel_dialect:
        raise InlineAsmError("inline asm in Intel syntax")
    if asm.can_unwind:
        raise InlineAsmError("inline asm that may unwind")
    constraints = parse_constraints(asm.constraints.decode("utf-8"))
    direct_outputs = [
        constraint
        for constraint in constraints.operands
        if constraint.output and not constraint.indirect
    ]
    output_types = iter(_output_types(call, len(direct_outputs)))
    arguments = iter(enumerate(g.call_arguments(call)))

    block = isel_parent(ctx, call)
    properties = InlineAsmProperties(
        template=asm.asm_string.decode("utf-8", errors="surrogateescape"),
        clobbers=constraints.clobbers,
    )
    operation = new_mi_operation(I_INLINEASM, block, properties)
    isel._isel_state_op(
        ctx, operation, I_INLINEASM.OP_state, isel._state_input(ctx, call)
    )
    state = add_state_res(operation, I_INLINEASM.RES_state)

    entries: list[AsmOperand] = []
    ties: list[tuple[int, int]] = []
    results: list[Value] = []
    for constraint in constraints.operands:
        if constraint.output and not constraint.indirect:
            typ = next(output_types)
            result = operation.add_result(_result_constraint(constraint, typ))
            results.append(result)
            entries.append(AsmOperand(AsmOperandKind.RESULT, result.number, _bits(typ)))
            continue
        position, argument = next(arguments)
        typ = g.value_type(argument)
        if constraint.indirect:
            if constraint.codes and not allows_memory(constraint):
                raise InlineAsmError(f"inline asm constraint *{constraint.codes}")
            operand = isel._isel_reg_op_direct(
                ctx, operation, RegisterClassOperand(CLS_GR64), argument
            )
            bits = _element_bits(call, position)
            entries.append(
                AsmOperand(AsmOperandKind.MEMORY, operand.number, bits, CLS_GR64)
            )
            continue
        if constraint.tied is not None:
            entries.append(
                _tied_input(ctx, operation, constraint, entries, ties, argument, typ)
            )
            continue
        value = g.int_constant(argument)
        if value is not None and allows_immediate(constraint):
            entries.append(AsmOperand(AsmOperandKind.IMMEDIATE, value, _bits(typ)))
            continue
        if constraint.register is None and not (
            allows_register(constraint) or allows_vector(constraint)
        ):
            # A memory operand of a value, which would need a slot to hold it.
            raise InlineAsmError(f"inline asm constraint '{constraint.codes}'")
        operand_constraint: OperandConstraintType = _operand_constraint(constraint, typ)
        operand = isel._isel_reg_op_direct(ctx, operation, operand_constraint, argument)
        entries.append(
            AsmOperand(
                AsmOperandKind.OPERAND,
                operand.number,
                _bits(typ),
                operand_constraint.register_class
                if isinstance(operand_constraint, RegisterClassOperand)
                else None,
            )
        )
    properties.asm = AsmOperands(tuple(entries), tuple(ties))

    isel_map_state(ctx, call, state)
    if len(results) > 1:
        ctx.aggregate_parts[g.result_value(call)] = tuple(results)
        return state, None
    if results:
        isel_map_value(ctx, call, results[0])
        return state, results[0]
    return state, None


def _element_bits(call: Operation, position: int) -> int:
    """The width of the memory an indirect operand names, from its
    `elementtype`, which only matters to a modifier-less register print."""
    attributes = g.attr(call, "argument_attributes") or ()
    for attribute in attributes[position] if position < len(attributes) else ():
        if attribute.name == "elementtype" and isinstance(attribute.argument, Type):
            try:
                return _bits(attribute.argument)
            except InlineAsmError:
                return 64
    return 64


def _tied_input(
    ctx: X86ISel,
    operation: Operation,
    constraint: Constraint,
    entries: list[AsmOperand],
    ties: list[tuple[int, int]],
    argument: Value,
    typ: Type,
) -> AsmOperand:
    """An input in the register of output `constraint.tied`."""
    assert constraint.tied is not None
    if constraint.tied >= len(entries):
        raise InlineAsmError("inline asm input tied to a later operand")
    output = entries[constraint.tied]
    if output.kind is AsmOperandKind.MEMORY:
        # The same memory, which holds the input's value, as LLVM has it.
        return output
    if output.kind is not AsmOperandKind.RESULT:
        raise InlineAsmError("inline asm input tied to an immediate")
    result = operation.results[output.index]
    result_type = result.type
    if isinstance(result_type, FixedRegisterResult):
        fixed = FixedRegisterOperand(
            result_type.register, result_type.subregister_index
        )
        operand = isel._isel_reg_op_direct(ctx, operation, fixed, argument)
        return AsmOperand(AsmOperandKind.OPERAND, operand.number, _bits(typ))
    assert isinstance(result_type, RegisterClassResult)
    register_operand = RegisterClassOperand(result_type.register_class)
    register_operand.subregister_index = result_type.subregister_index
    operand = isel._isel_reg_op_direct(ctx, operation, register_operand, argument)
    constraints = operand_constraints(operation)
    tied = constraints[operand.number]
    assert isinstance(tied, RegisterClassOperand)
    tied.tied_to = result.number
    result_type.tied_to = operand.number
    ties.append((operand.number, result.number))
    return AsmOperand(
        AsmOperandKind.OPERAND,
        operand.number,
        _bits(typ),
        result_type.register_class,
    )
