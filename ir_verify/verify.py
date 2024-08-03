from __future__ import annotations

from contextlib import contextmanager
from dataclasses import dataclass, field
from typing import Callable, Iterator

from ir.mifunction import REGISTERS_ASSIGNED, MIFunction
from ir.mioperation import (
    FixedRegisterConstraint,
    MIOperation,
    MIOperationName,
    RegisterClassConstraint,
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
from target.registers import Register, SubRegIndex, get_recursive_sub_register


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
    constraint = value.type
    if not isinstance(
        constraint, (FixedRegisterConstraint, RegisterClassConstraint)
    ):
        return None
    if not ctx.registers_assigned:
        return None
    return constraint.register


def maybe_get_fixed_register(value: Value) -> Register | None:
    constraint = value.type
    if not isinstance(constraint, FixedRegisterConstraint):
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


def _check_constraint_impl(
    ctx: VerifyContext, constraint: Type | None, uses_value: Value | None
) -> None:
    if isinstance(constraint, FixedRegisterConstraint):
        register: Register | None = constraint.register
        if register is None:
            if ctx.registers_assigned:
                ctx.error("No register in FixedRegisterConstraint")
            return
        _check_subregister(ctx, register, constraint.subregister_index)
    elif isinstance(constraint, RegisterClassConstraint):
        if uses_value is None:
            register = constraint._register
            if register is None:
                if ctx.registers_assigned:
                    ctx.error("No register assigned")
                return
        else:
            type = uses_value.type
            if isinstance(type, RegisterClassConstraint):
                register = type._register
                if register is None:
                    # No error here, as we should already print one on def.
                    return
            elif isinstance(type, FixedRegisterConstraint):
                register = type.register
            else:
                ctx.error("Operand must use register producing value")
                return

        _check_subregister(ctx, register, constraint.subregister_index)
        register_class = constraint.register_class
        if register not in register_class.members:
            class_name = register_class.name
            ctx.error(f"Register {register.name} not a member of {class_name}")


def _check_use_constraint(ctx: VerifyContext, constraint: Type | None) -> None:
    return _check_constraint_impl(ctx, constraint, None)


def _check_def_constraint(
    ctx: VerifyContext, constraint: Type | None, uses_value: Value
) -> None:
    return _check_constraint_impl(ctx, constraint, uses_value)


def get_tied_to(constraint: Type | None) -> int | None:
    if isinstance(constraint, RegisterClassConstraint):
        return constraint.tied_to
    return None


def _check_tie(
    ctx: VerifyContext, constraint: Type | None, partner_constraint: Type | None
) -> None:
    assert isinstance(constraint, RegisterClassConstraint)
    if not isinstance(
        partner_constraint, (FixedRegisterConstraint, RegisterClassConstraint)
    ):
        ctx.error("tied_to partner has no register constraint")
        return
    register = constraint._register
    if register is None:
        return
    partner_register = partner_constraint.register
    if partner_register is not None and register != partner_register:
        # TODO: resolve subregister indices?
        ctx.error("Tied register does not match")


def _check_operand(
    ctx: VerifyContext,
    operation: MIOperation,
    operand: OpOperand | BlockOperand,
    operand_constraint: Type | None,
) -> None:
    with _context_operand(ctx, operand):
        if isinstance(operand, BlockOperand):
            if not isinstance(operand.value, Block):
                ctx.error("operand value not assigned or invalid")
            return
        operand_value = operand._value
        if not isinstance(operand_value, Value):
            ctx.error("operand value not assigned or invalid")
            return
        _check_def_constraint(ctx, operand_constraint, operand_value)
        tied_to = get_tied_to(operand_constraint)
        if tied_to is not None:
            results = operation.results
            if tied_to >= len(results):
                ctx.error("tied_to bigger than number of results")
            else:
                partner_constraint = results[tied_to].type
                _check_tie(ctx, operand_constraint, partner_constraint)


def _check_result(
    ctx: VerifyContext, operation: MIOperation, result: OpResult
) -> None:
    with _context_result(ctx, result):
        result_constraint = result.type
        _check_use_constraint(ctx, result_constraint)
        tied_to = get_tied_to(result_constraint)
        if tied_to is not None:
            constraints = operand_constraints(operation)
            if tied_to >= len(constraints):
                ctx.error("tied_to bigger than number of operand constraints")
            else:
                partner_constraint: Type | None = constraints[tied_to]
                _check_tie(ctx, partner_constraint, result_constraint)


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
        if isinstance(argument_constraint, RegisterClassConstraint):
            if not isinstance(
                operand_constraint,
                (FixedRegisterConstraint, RegisterClassConstraint),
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
        if isinstance(argument_constraint, FixedRegisterConstraint):
            if not isinstance(operand_constraint, FixedRegisterConstraint):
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
            _check_use_constraint(ctx, constraint)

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
