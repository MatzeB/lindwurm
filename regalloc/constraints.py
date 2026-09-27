"""Whole-register domains shared by the two-phase allocator's phases."""

from __future__ import annotations

from ir.ir import Value
from mir.arbitrary import is_arbitrary
from mir.mioperation import FixedRegisterResult, RegisterClassResult
from target.registers import Register

from .regalloc import RegAllocContext


def tracked(ctx: RegAllocContext, value: Value) -> bool:
    constraint = value.type
    return not is_arbitrary(value) and (
        isinstance(constraint, RegisterClassResult)
        or (
            isinstance(constraint, FixedRegisterResult)
            and constraint.register not in ctx.unallocatable_modeled
        )
    )


def locations(
    ctx: RegAllocContext, value: Value, *, definition: bool = False
) -> tuple[Register, ...]:
    constraint = value.type
    if isinstance(constraint, FixedRegisterResult) and (
        definition or ctx.copy_register_class(value) is None
    ):
        return (constraint.register,)
    cls = ctx.copy_register_class(value)
    if cls is None:
        assert isinstance(constraint, RegisterClassResult)
        cls = constraint.register_class
    return tuple(reg for reg in cls if not reg.register_units & ctx.unallocatable_units)


def assign(value: Value, register: Register) -> None:
    constraint = value.type
    if isinstance(constraint, RegisterClassResult):
        constraint._register = register
    else:
        assert isinstance(constraint, FixedRegisterResult)
        assert constraint.register is register
