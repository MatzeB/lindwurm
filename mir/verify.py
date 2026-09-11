from __future__ import annotations

from dataclasses import dataclass

from ir.ir import (
    TERMINATOR,
    Block,
    BlockArgument,
    BlockOperand,
    Operation,
    OpOperand,
    OpResult,
    Type,
    Value,
)
from ir.verify import (
    VerifyContext,
    check_block_argument,
    check_block_structure,
    check_operand,
    check_operation_structure,
    check_result,
    context_block,
    context_operand,
    context_operation,
    context_result,
)
from target.registers import (
    Register,
    RegisterClass,
    SubRegIndex,
    get_recursive_sub_register,
)

from .mifunction import REGISTERS_ASSIGNED, MIFunction
from .mioperation import (
    MI_CLOBBERS,
    FixedRegisterOperand,
    FixedRegisterResult,
    MIOperation,
    MIOperationName,
    ReferencesOperands,
    RegisterClassOperand,
    RegisterClassResult,
    is_mi_operation,
    operand_constraints,
)
from .mistate import StateType
from .verify_registers import assigned_register, check_register_lifetimes


@dataclass(slots=True)
class MIVerifyContext(VerifyContext):
    """Verify context carrying the one thing MIR checks need to know.

    Before register allocation a RegisterClassResult legitimately has no
    register yet, so most of the register checks only apply afterwards.
    """

    registers_assigned: bool = False


def get_assigned_register(ctx: MIVerifyContext, value: Value) -> Register | None:
    if not ctx.registers_assigned:
        return None
    return assigned_register(value)


def _selected_register(
    register: Register | None, subregister_index: SubRegIndex | None
) -> Register | None:
    if register is None or subregister_index is None:
        return register
    return get_recursive_sub_register(register, subregister_index)


def _check_subregister(
    ctx: MIVerifyContext,
    register: Register,
    subregister_index: SubRegIndex | None,
) -> None:
    if subregister_index is None:
        return
    subregister = get_recursive_sub_register(register, subregister_index)
    if subregister is None:
        subreg_name = subregister_index.name
        ctx.error(f"No subregister {subreg_name} for {register.name}")


def _check_register_class(
    ctx: MIVerifyContext, register: Register, register_class: RegisterClass
) -> None:
    if register not in register_class.members:
        class_name = register_class.name
        ctx.error(f"Register {register.name} not a member of {class_name}")


def _check_result_constraint(ctx: MIVerifyContext, constraint: Type | None) -> None:
    register: Register | None
    if isinstance(constraint, FixedRegisterResult):
        register = constraint.register
        _check_subregister(ctx, register, constraint.subregister_index)
        return
    if isinstance(constraint, RegisterClassResult):
        register = constraint._register
        if register is None:
            if ctx.registers_assigned:
                ctx.error("No register assigned")
            return
        _check_subregister(ctx, register, constraint.subregister_index)
        _check_register_class(ctx, register, constraint.register_class)
        return


def _check_register_value(ctx: MIVerifyContext, value: Value) -> Register | None:
    value_type = value.type
    if isinstance(value_type, FixedRegisterResult):
        return value_type.register
    if isinstance(value_type, RegisterClassResult):
        if value_type._register is None and ctx.registers_assigned:
            ctx.error("No register assigned to operand value")
        return value_type._register
    ctx.error("value is not a register value")
    return None


def _check_operand_constraint(
    ctx: MIVerifyContext, constraint: Type | None, value: Value
) -> None:
    register: Register | None
    if isinstance(constraint, FixedRegisterOperand):
        expected_register = constraint.expected_register
        _check_subregister(ctx, expected_register, constraint.subregister_index)

        register = _check_register_value(ctx, value)
        selected = _selected_register(register, constraint.subregister_index)
        expected = _selected_register(expected_register, constraint.subregister_index)
        if register is not None and ctx.registers_assigned and selected is not expected:
            ctx.error(f"expected value in register {expected}, got {selected}")
        if register is not None and ctx.registers_assigned:
            _check_subregister(ctx, register, constraint.subregister_index)
        return
    if isinstance(constraint, RegisterClassOperand):
        register = _check_register_value(ctx, value)
        # TODO: check that every register in class supports
        # subregister_index?
        if register is not None and ctx.registers_assigned:
            _check_register_class(ctx, register, constraint.register_class)
            _check_subregister(ctx, register, constraint.subregister_index)
        return


def _check_tie(
    ctx: MIVerifyContext,
    operand_value: Value,
    operand_constraint: RegisterClassOperand,
    result_constraint: RegisterClassResult,
) -> None:
    if not ctx.registers_assigned:
        return
    operand_register = _selected_register(
        get_assigned_register(ctx, operand_value), operand_constraint.subregister_index
    )
    if operand_register is None:
        return
    result_register = _selected_register(
        result_constraint._register, result_constraint.subregister_index
    )
    if result_register is not None and operand_register is not result_register:
        ctx.error(
            "Registers on tied operands do not match: "
            f"{operand_register}, {result_register}"
        )


def _check_operand_tie(
    ctx: MIVerifyContext,
    operation: Operation,
    operand: OpOperand,
    constraint: Type | None,
) -> None:
    if not isinstance(constraint, RegisterClassOperand):
        return
    tied_to = constraint.tied_to
    if tied_to is None:
        return
    results = operation.results
    if not 0 <= tied_to < len(results):
        ctx.error("Operand tied_to index is out of range")
        return
    result_constraint = results[tied_to].type
    if not isinstance(result_constraint, RegisterClassResult):
        ctx.error("tied_to partner must have RegisterClassResult constraint")
        return
    _check_tie(ctx, operand.value, constraint, result_constraint)


def _check_operand(
    ctx: MIVerifyContext,
    operation: MIOperation,
    operand: OpOperand | BlockOperand,
    constraint: Type | None,
) -> None:
    with context_operand(ctx, operand):
        if isinstance(operand, BlockOperand):
            block = operand.value
            if not isinstance(block, Block):
                ctx.error("operand value not assigned or invalid")
                return
            if operand not in block.uses:
                ctx.error("operand missing in block use list")
            return
        value = operand._value
        if not isinstance(value, Value):
            ctx.error("operand value not assigned or invalid")
            return
        if operand not in value.uses:
            ctx.error("operand missing in use list")
        _check_operand_constraint(ctx, constraint, value)
        _check_operand_tie(ctx, operation, operand, constraint)


def _check_result_tie(
    ctx: MIVerifyContext,
    operation: MIOperation,
    constraint: Type | None,
) -> None:
    if not isinstance(constraint, RegisterClassResult):
        return
    tied_to = constraint.tied_to
    if tied_to is None:
        return
    operands = operation.operands
    if not 0 <= tied_to < len(operands):
        ctx.error("Result tied_to index is out of range")
        return
    operand = operands[tied_to]
    if not isinstance(operand, OpOperand):
        ctx.error("tied_to partner must be a register operand")
        return
    operand_value = operand._value
    if not isinstance(operand_value, Value):
        return
    constraints = operand_constraints(operation)
    partner = constraints[tied_to] if tied_to < len(constraints) else None
    if not isinstance(partner, RegisterClassOperand):
        ctx.error("tied_to partner must have RegisterClassOperand constraint")
        return
    _check_tie(ctx, operand_value, partner, constraint)


def _check_result(
    ctx: MIVerifyContext, operation: MIOperation, result: OpResult
) -> None:
    with context_result(ctx, result):
        constraint = result.type
        for use in result.uses:
            if use.value is not result:
                ctx.error("Operand in use has wrong value")
        _check_result_constraint(ctx, constraint)
        _check_result_tie(ctx, operation, constraint)


def _check_terminator_operand(
    ctx: MIVerifyContext,
    argument: BlockArgument,
    operand: OpOperand | BlockOperand,
    operand_constraint: Type | None,
) -> None:
    argument_constraint = argument.type
    # Whether the calling convention pinned the register or the allocator picked
    # it, an incoming operand has to be in it, so both kinds of argument are
    # checked. Before allocation neither end has a register and every comparison
    # below is skipped.
    argument_register = _selected_register(
        get_assigned_register(ctx, argument),
        argument_constraint.subregister_index
        if isinstance(argument_constraint, (FixedRegisterResult, RegisterClassResult))
        else None,
    )

    with context_operand(ctx, operand):
        if not isinstance(operand, OpOperand):
            ctx.error("Expected OpOperand to match block argument")
            return
        operand_value = operand._value
        if isinstance(argument_constraint, StateType):
            if not isinstance(operand_constraint, StateType):
                ctx.error(
                    "Expected StateType to match block argument"
                    f", got {operand_constraint}"
                )
            return
        if isinstance(argument_constraint, RegisterClassResult):
            if not isinstance(
                operand_constraint,
                (FixedRegisterOperand, RegisterClassOperand),
            ):
                ctx.error(
                    "Expected register constraint to match block argument"
                    f", got {operand_constraint}"
                )
                return
            if operand_value is None:
                return
            operand_register = _selected_register(
                get_assigned_register(ctx, operand_value),
                operand_constraint.subregister_index,
            )
            if (
                operand_register is not argument_register
                and operand_register is not None
                and argument_register is not None
            ):
                ctx.error(
                    "Register does not match block argument: "
                    f"{operand_register}, expected {argument_register}"
                )
            return
        if isinstance(argument_constraint, FixedRegisterResult):
            if not isinstance(operand_constraint, FixedRegisterOperand):
                ctx.error(
                    "Expected FixedRegisterConstraint to match block argument"
                    f", got {operand_constraint}"
                )
                return
            if operand_value is None:
                return
            operand_register = _selected_register(
                get_assigned_register(ctx, operand_value),
                operand_constraint.subregister_index,
            )
            if (
                operand_register is not None
                and operand_register is not argument_register
            ):
                ctx.error(
                    "Register does not match block argument: "
                    f"{operand_register}, expected {argument_register}"
                )


def _check_referenced_operands(ctx: MIVerifyContext, operation: MIOperation) -> None:
    """Operand indices a properties value holds must still point somewhere."""
    name = operation.name
    if not isinstance(name, MIOperationName):
        return
    operands = operation.operands
    num_operands = len(operands)
    properties = operation.properties
    for spec in name.operands_results:
        if spec.name is None:
            continue
        value = getattr(properties, spec.name, None)
        if not isinstance(value, ReferencesOperands):
            continue
        for index in value.operand_indices():
            if index < 0:
                continue
            if index >= num_operands:
                ctx.error(
                    f"{spec.name} refers to operand {index}, "
                    f"operation has {num_operands}"
                )
            elif isinstance(operands[index], BlockOperand):
                ctx.error(f"{spec.name} refers to block operand {index}")


def _check_operation(
    ctx: MIVerifyContext, block: Block, operation: Operation, is_last: bool
) -> None:
    with context_operation(ctx, operation):
        check_operation_structure(ctx, block, operation, is_last)

        properties = operation.properties
        name = operation.name
        if isinstance(name, MIOperationName) and not isinstance(
            properties, name.properties_type
        ):
            ctx.error(
                f"Wrong properties type: got {type(properties)} "
                f"expected {type(name.properties_type)}"
            )
            return

        constraints = operand_constraints(operation)
        num_constraints = len(constraints)

        for index, result in enumerate(operation.results):
            check_result(ctx, operation, result, index)
            _check_result(ctx, operation, result)

        operands = operation.operands
        num_operands = len(operands)
        if is_mi_operation(operation) and num_constraints != num_operands:
            ctx.error("Number of constraints does not match number of operands")
        if operation.has_trait(MI_CLOBBERS):
            clobbers = getattr(properties, "clobbers", None)
            if not isinstance(clobbers, int) or clobbers < 0:
                ctx.error("Clobbers must be a nonnegative register-unit bitset")
        for index in range(num_operands):
            operand = operands[index]
            check_operand(ctx, operation, operand, index)
            constraint = constraints[index] if index < num_constraints else None
            _check_operand(ctx, operation, operand, constraint)

        _check_referenced_operands(ctx, operation)

        if operation.has_trait(TERMINATOR):
            index = 0
            while index < min(num_constraints, num_operands):
                operand = operands[index]
                index += 1
                if not isinstance(operand, BlockOperand):
                    continue
                dest_block = operand.value
                if dest_block is None:
                    continue

                dest_arguments = dest_block.arguments
                num_arguments = len(dest_arguments)
                if index + num_arguments > min(num_operands, num_constraints):
                    ctx.error("Not enough operands or constraints for block arguments")
                    break
                for argument_index in range(num_arguments):
                    argument = dest_arguments[argument_index]
                    operand = operands[index + argument_index]
                    operand_constraint = constraints[index + argument_index]
                    _check_terminator_operand(
                        ctx, argument, operand, operand_constraint
                    )
                index += num_arguments


def _check_block(
    ctx: MIVerifyContext, function: MIFunction, block: Block, is_end: bool
) -> None:
    with context_block(ctx, block):
        for index, argument in enumerate(block.arguments):
            check_block_argument(ctx, block, index, argument)
            _check_result_constraint(ctx, argument.type)

        if not check_block_structure(ctx, function, block, is_end):
            return

        operations = block.operations
        last = operations[-1]
        for operation in operations:
            _check_operation(ctx, block, operation, is_last=operation is last)


def check_function(ctx: MIVerifyContext, function: MIFunction) -> None:
    ctx.registers_assigned = function.has_property(REGISTERS_ASSIGNED)
    if not function.blocks:
        ctx.error("Function has no blocks")
        return
    initial_errors = len(ctx.errors)
    exit_block = function.exit()
    blocks = set(function.blocks)
    definitions: set[Value] = {
        argument for block in function.blocks for argument in block.arguments
    }
    definitions.update(
        result
        for block in function.blocks
        for operation in block.operations
        for result in operation.results
    )
    for block in function.blocks:
        _check_block(ctx, function, block, is_end=block is exit_block)
        for successor_operand in block.successor_operands():
            if successor_operand.value not in blocks:
                with context_block(ctx, block):
                    ctx.error("Successor is outside the function")
        if ctx.registers_assigned:
            for operation in block.operations:
                for operand in operation.operands:
                    if (
                        isinstance(operand, OpOperand)
                        and isinstance(operand._value, Value)
                        and isinstance(
                            operand._value.type,
                            (FixedRegisterResult, RegisterClassResult),
                        )
                        and operand._value not in definitions
                    ):
                        with (
                            context_block(ctx, block),
                            context_operation(ctx, operation),
                            context_operand(ctx, operand),
                        ):
                            ctx.error("Register value is not defined in this function")
    if ctx.registers_assigned and len(ctx.errors) == initial_errors:
        check_register_lifetimes(ctx, function)
