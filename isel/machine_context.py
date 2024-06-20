from __future__ import annotations

from dataclasses import dataclass

from target.registers import Register, RegisterClass

from .mioperation import FixedRegisterConstraint, RegisterClassConstraint


@dataclass(slots=True)
class MachineContext:
    fixed_register_constraints: dict[Register, FixedRegisterConstraint]
    register_class_constraints: dict[RegisterClass, RegisterClassConstraint]

    def __init__(self) -> None:
        self.fixed_register_constraints = {}
        self.register_class_constraints = {}

    def fixed_register_constraint(
        self,
        register: Register,
    ) -> FixedRegisterConstraint:
        fixed_register_constraints = self.fixed_register_constraints
        constraint = fixed_register_constraints.get(register)
        if constraint is None:
            constraint = FixedRegisterConstraint(register)
            fixed_register_constraints[register] = constraint
        return constraint

    def register_class_constraint(
        self,
        register_class: RegisterClass,
    ) -> RegisterClassConstraint:
        register_class_constraints = self.register_class_constraints
        constraint = register_class_constraints.get(register_class)
        if constraint is None:
            constraint = RegisterClassConstraint(register_class)
            register_class_constraints[register_class] = constraint
        return constraint
