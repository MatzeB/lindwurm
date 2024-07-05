from __future__ import annotations

from dataclasses import dataclass, field
from typing import Callable

from ir.mifunction import MIFunction
from ir.mioperation import (
    FixedRegisterConstraint,
    MIOperation,
    RegisterClassConstraint,
    operand_constraints,
)
from ir.mlir import BlockOperand, Operation, OpOperand, OpResult, Type, Value
from target.registers import Register, SubRegIndex


def _get_empty_string() -> str:
    return ""


@dataclass(slots=True)
class CheckContext:
    registers_assigned: bool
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


def push_context_operation(ctx: CheckContext, operation: Operation) -> None:
    def context_str() -> str:
        return f"Operation {operation.name.name}"

    ctx.push_context(context_str)


def push_context_operand(ctx: CheckContext, operand: OpOperand) -> None:
    def context_str() -> str:
        return f"OpOperand {operand.number}"

    ctx.push_context(context_str)


def push_context_result(ctx: CheckContext, result: OpResult) -> None:
    def context_str() -> str:
        return f"Result {result.result_number}"

    ctx.push_context(context_str)


def _check_subregister(
    ctx: CheckContext, register: Register, subregister_index: SubRegIndex | None
) -> None:
    if subregister_index is None:
        return
    if subregister_index not in register.sub_registers:
        subreg_name = subregister_index.name
        ctx.error(f"No subregister {subreg_name} for {register.name}")


def _check_constraint(
    ctx: CheckContext, constraint: Type | None, uses_value: Value | None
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
            register = constraint.register
            if register is None:
                if ctx.registers_assigned:
                    ctx.error("No register assigned")
                return
        else:
            type = uses_value.type
            if not isinstance(
                type, (FixedRegisterConstraint, RegisterClassConstraint)
            ):
                ctx.error("Operand must use register producing value")
                return
            register = type.register
            if register is None:
                # No error here, as we should already print one on def.
                return
        _check_subregister(ctx, register, constraint.subregister_index)
        register_class = constraint.register_class
        if register not in register_class.members:
            class_name = register_class.name
            ctx.error(f"Register {register.name} not a member of {class_name}")


def get_tied_to(constraint: Type | None) -> int | None:
    if isinstance(constraint, RegisterClassConstraint):
        return constraint.tied_to
    return None


def _check_tie(
    ctx: CheckContext, constraint: Type | None, partner_constraint: Type | None
) -> None:
    assert isinstance(
        constraint, (FixedRegisterConstraint, RegisterClassConstraint)
    )
    if not isinstance(
        partner_constraint, (FixedRegisterConstraint, RegisterClassConstraint)
    ):
        ctx.error("tied_to partner has no register constraint")
        return
    register = constraint.register
    partner_register = partner_constraint.register
    if (
        register is not None
        and partner_register is not None
        and register != partner_register
    ):
        # TODO: resolve subregister indices?
        ctx.error("Tied register does not match")


def _check_operation(ctx: CheckContext, operation: MIOperation) -> None:
    constraints = operand_constraints(operation)
    num_constraints = len(constraints)

    push_context_operation(ctx, operation)

    results = operation.results
    for result in results:
        push_context_result(ctx, result)
        result_constraint = result.type
        _check_constraint(ctx, result_constraint, uses_value=None)
        tied_to = get_tied_to(result_constraint)
        if tied_to is not None:
            if tied_to >= num_constraints:
                ctx.error("tied_to bigger than number of operand constraints")
            else:
                partner_constraint: Type | None = constraints[tied_to]
                _check_tie(ctx, result_constraint, partner_constraint)
        ctx.pop_context()

    operands = operation.operands
    if num_constraints > len(operands):
        ctx.error("More constraints than operands")
    else:
        for index in range(num_constraints):
            operand = operands[index]
            if isinstance(operand, BlockOperand):
                continue
            operand_value = operand.value
            if not isinstance(operand_value, Value):
                ctx.error("operand value invalid")
                continue
            operand_constraint = constraints[index]
            push_context_operand(ctx, operand)
            _check_constraint(ctx, operand_constraint, uses_value=operand_value)
            tied_to = get_tied_to(operand_constraint)
            if tied_to is not None:
                if tied_to >= len(results):
                    ctx.error("tied_to bigger than number of results")
                else:
                    partner_constraint = results[tied_to].type
                    _check_tie(ctx, operand_constraint, partner_constraint)
            ctx.pop_context()

    ctx.pop_context()


def chek_function(ctx: CheckContext, function: MIFunction) -> None:
    for block in function.blocks:
        for operation in block.operations:
            assert isinstance(operation, MIOperation)
            _check_operation(ctx, operation)
