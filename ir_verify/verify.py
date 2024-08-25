from __future__ import annotations

from contextlib import contextmanager
from dataclasses import dataclass, field
from typing import Callable, Iterator

from ir.mifunction import REGISTERS_ASSIGNED, MIFunction
from ir.mioperation import (
    FixedRegisterOperand,
    FixedRegisterResult,
    MIOperation,
    MIOperationName,
    RegisterClassOperand,
    RegisterClassResult,
    operand_constraints,
)
from ir.mistate import StateType
from ir.mlir import (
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
from target.registers import (
    Register,
    RegisterClass,
    SubRegIndex,
    get_recursive_sub_register,
)


@dataclass(slots=True)
class VerifyContext:
    registers_assigned: bool = False
    errors: list[str] = field(default_factory=list)
    context: list[Callable[[], str]] = field(default_factory=list)

    def push_context(self, context_func: Callable[[], str]) -> None:
        self.context.append(context_func)

    def pop_context(self) -> None:
        self.context.pop()

    def error(self, message: str) -> None:
        strings = []
        for context_func in self.context:
            strings.append(context_func())
            strings.append(": ")
        strings.append(message)
        self.errors.append("".join(strings))


@contextmanager
def context_str(ctx: VerifyContext, string: str) -> Iterator[None]:
    def context_str() -> str:
        return string

    ctx.push_context(context_str)
    yield
    ctx.pop_context()


@contextmanager
def _context_block(ctx: VerifyContext, block: Block) -> Iterator[None]:
    def context_str() -> str:
        return f"Block {block.name}"

    ctx.push_context(context_str)
    yield
    ctx.pop_context()


@contextmanager
def _context_operation(
    ctx: VerifyContext, operation: Operation
) -> Iterator[None]:
    def context_str() -> str:
        return f"Operation {operation.name.name}"

    ctx.push_context(context_str)
    yield
    ctx.pop_context()


@contextmanager
def _context_operand(
    ctx: VerifyContext, operand: OpOperand | BlockOperand
) -> Iterator[None]:
    def context_str() -> str:
        return f"OpOperand {operand.number}"

    ctx.push_context(context_str)
    yield
    ctx.pop_context()


@contextmanager
def _context_result(ctx: VerifyContext, result: OpResult) -> Iterator[None]:
    def context_str() -> str:
        return f"Result {result.result_number}"

    ctx.push_context(context_str)
    yield
    ctx.pop_context()


def get_assigned_register(ctx: VerifyContext, value: Value) -> Register | None:
    if not ctx.registers_assigned:
        return None
    constraint = value.type
    if isinstance(constraint, FixedRegisterResult):
        return constraint.register
    if isinstance(constraint, RegisterClassResult):
        return constraint._register
    return None


def maybe_get_fixed_register(value: Value) -> Register | None:
    constraint = value.type
    if not isinstance(constraint, FixedRegisterResult):
        return None
    return constraint.register


def _check_subregister(
    ctx: VerifyContext,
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
    ctx: VerifyContext, register: Register, register_class: RegisterClass
) -> None:
    if register not in register_class.members:
        class_name = register_class.name
        ctx.error(f"Register {register.name} not a member of {class_name}")


def _check_result_constraint(
    ctx: VerifyContext, constraint: Type | None
) -> None:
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


def _check_register_value(ctx: VerifyContext, value: Value) -> Register | None:
    value_type = value.type
    if isinstance(value_type, FixedRegisterResult):
        return value_type.register
    if isinstance(value_type, RegisterClassResult):
        return value_type._register
    ctx.error("value is not a register value")
    return None


def _check_operand_constraint(
    ctx: VerifyContext, constraint: Type | None, value: Value
) -> None:
    register: Register | None
    if isinstance(constraint, FixedRegisterOperand):
        expected_register = constraint.expected_register
        _check_subregister(ctx, expected_register, constraint.subregister_index)

        register = _check_register_value(ctx, value)
        if (
            register is not None
            and ctx.registers_assigned
            and register is not expected_register
        ):
            ctx.error(
                "expected value in register "
                f"{expected_register}, got {register}"
            )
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
    ctx: VerifyContext,
    operand_value: Value,
    result_constraint: RegisterClassResult,
) -> None:
    if not ctx.registers_assigned:
        return
    operand_register = get_assigned_register(ctx, operand_value)
    if operand_register is None:
        return
    result_register = result_constraint.register
    if result_register is not None and operand_register is not result_register:
        # TODO: resolve subregister indices?
        ctx.error(
            "Registers on tied operands do not match: "
            f"{operand_register}, {result_register}"
        )


def _check_operand_tie(
    ctx: VerifyContext,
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
    if tied_to >= len(results):
        ctx.error("tied_to bigger than number of results")
    result_constraint = results[tied_to].type
    if not isinstance(result_constraint, RegisterClassResult):
        ctx.error("tied_to partner must have RegisterClassResult constraint")
        return
    _check_tie(ctx, operand.value, result_constraint)


def _check_operand(
    ctx: VerifyContext,
    operation: MIOperation,
    operand: OpOperand | BlockOperand,
    constraint: Type | None,
) -> None:
    with _context_operand(ctx, operand):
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
    ctx: VerifyContext,
    operation: MIOperation,
    constraint: Type | None,
) -> None:
    if not isinstance(constraint, RegisterClassResult):
        return
    tied_to = constraint.tied_to
    if tied_to is None:
        return
    operands = operation.operands
    if tied_to >= len(operands):
        ctx.error("tied_to bigger than number of operand constraints")
    operand = operands[tied_to]
    operand_value = operand._value
    if not isinstance(operand_value, Value):
        return
    _check_tie(ctx, operand_value, constraint)


def _check_result(
    ctx: VerifyContext, operation: MIOperation, result: OpResult
) -> None:
    with _context_result(ctx, result):
        constraint = result.type
        for use in result.uses:
            if use.value is not result:
                ctx.error("Operand in use has wrong value")
        _check_result_constraint(ctx, constraint)
        _check_result_tie(ctx, operation, constraint)


def _check_terminator_operand(
    ctx: VerifyContext,
    argument: BlockArgument,
    operand: OpOperand | BlockOperand,
    operand_constraint: Type | None,
) -> None:
    argument_constraint = argument.type
    argument_register = maybe_get_fixed_register(argument)

    with _context_operand(ctx, operand):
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
            operand_register = get_assigned_register(ctx, operand_value)
            # TODO: apply subregister index?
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
            operand_register = get_assigned_register(ctx, operand_value)
            # TODO: apply subregister index?
            if (
                operand_register is not None
                and operand_register is not argument_register
            ):
                ctx.error(
                    "Register does not match block argument: "
                    f"{operand_register}, expected {argument_register}"
                )


def _check_operation(
    ctx: VerifyContext, operation: Operation, is_last: bool
) -> None:
    # TODO: fixed register operands should not overlap
    # TODO: fixed register results should not overlap

    with _context_operation(ctx, operation):
        block = operation._block
        if block is None:
            ctx.error("Block must not be None")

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
        results = operation.results

        for result in results:
            _check_result(ctx, operation, result)

        operands = operation.operands
        num_operands = len(operands)
        if num_constraints > num_operands:
            ctx.error("More constraints than operands")
        for index in range(num_operands):
            operand = operands[index]
            if index < num_constraints:
                constraint = constraints[index]
            else:
                constraint = None
            _check_operand(ctx, operation, operand, constraint)

        if operation.has_trait(TERMINATOR):
            if not is_last:
                ctx.error("Terminator must be last instruction in block")

            index = 0
            num_operands = len(operands)
            while index < num_constraints:
                operand = operands[index]
                index += 1
                if not isinstance(operand, BlockOperand):
                    continue
                dest_block = operand.value
                if dest_block is None:
                    continue

                dest_arguments = dest_block.arguments
                num_arguments = len(dest_arguments)
                for argument_index in range(num_arguments):
                    argument = dest_arguments[argument_index]
                    operand = operands[index + argument_index]
                    operand_constraint = constraints[index + argument_index]
                    _check_terminator_operand(
                        ctx, argument, operand, operand_constraint
                    )
                index += num_arguments
        elif is_last:
            ctx.error("Last instruction in block is not a terminator")


def _check_block(ctx: VerifyContext, block: Block, may_be_empty: bool) -> None:
    with _context_block(ctx, block):
        for argument in block.arguments:
            constraint = argument.type
            _check_result_constraint(ctx, constraint)

        operations = block.operations
        if not operations:
            if not may_be_empty:
                ctx.error("Block should not be empty")
            return

        last = operations[-1]
        for operation in operations:
            _check_operation(ctx, operation, is_last=operation is last)


def check_function(ctx: VerifyContext, function: MIFunction) -> None:
    ctx.registers_assigned = function.has_property(REGISTERS_ASSIGNED)
    for block in function.blocks:
        may_be_empty = block is function.exit()
        _check_block(ctx, block, may_be_empty)
