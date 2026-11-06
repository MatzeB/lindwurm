"""CPU-tuned CMP/TEST/ALU + Jcc scheduling policy.

The pinned LLVM table uses TuningBranchFusion and TuningMacroFusion, not
per-opcode tuning bits. Keep unsupported forms conservative, particularly
memory-immediate and RIP-relative accesses. `rebase_read()` lets a compare
whose address reads a register before a `lea` adds a constant to it read
the `lea`'s result instead, so the `lea` can go first and the compare stay
next to its branch. See doc/x86_macro_fusion.md.
"""

from __future__ import annotations

from collections.abc import Callable
from dataclasses import dataclass, replace
from typing import cast

from ir.ir import Operation, Value
from mir.mioperation import FixedRegisterResult, MIOperationName

from .gen.features import X86Feature
from .gen.registers import R_EFLAGS
from .operands import (
    CCODE,
    AddressOperand,
    AddressProperties,
    ConditionProperties,
    ConstantAddress,
    RelocationType,
)

_KINDS = {
    f"{prefix}{bits}{form}": kind
    for prefixes, kind, forms in (
        (("TEST",), "test", ("rr", "mr", "ri", "ri32", "i8", "i16", "i32")),
        (("CMP",), "cmp", ("rr", "mr", "rm", "ri", "ri8", "ri32", "i8", "i16", "i32")),
        (("AND",), "test", ("rr", "rm", "ri", "ri8", "ri32", "i8", "i16", "i32")),
        (("ADD", "SUB"), "cmp", ("rr", "rm", "ri", "ri8", "ri32", "i8", "i16", "i32")),
        (("INC", "DEC"), "inc", ("r", "r_alt")),
    )
    for prefix in prefixes
    for bits in (8, 16, 32, 64)
    for form in forms
}
_EQUALITY_SIGNED = frozenset(
    {
        CCODE.EQUAL,
        CCODE.NOT_EQUAL,
        CCODE.LESS,
        CCODE.LESS_EQUAL,
        CCODE.GREATER,
        CCODE.GREATER_EQUAL,
    }
)
_UNSIGNED = frozenset({CCODE.BELOW, CCODE.BELOW_EQUAL, CCODE.ABOVE, CCODE.ABOVE_EQUAL})


@dataclass(slots=True, frozen=True)
class X86MacroFusion:
    features: X86Feature

    @property
    def enabled(self) -> bool:
        return bool(
            self.features
            & (X86Feature.TuningBranchFusion | X86Feature.TuningMacroFusion)
        )

    def should_schedule_adjacent(self, first: Operation, second: Operation) -> bool:
        if not self.enabled:
            return False
        if second.name.name not in ("JCC_1", "JCC_4"):
            return False
        if not any(
            operand.value.owner is first
            and isinstance(operand.value.type, FixedRegisterResult)
            and operand.value.type.register is R_EFLAGS
            for operand in second.operands
        ):
            return False
        kind = _KINDS.get(first.name.name)
        if kind is None:
            return False
        opcode = first.name
        assert isinstance(opcode, MIOperationName)
        for spec in opcode.operands_results:
            if isinstance(spec, AddressOperand):
                assert spec.name is not None
                properties = getattr(first.properties, spec.name)
                assert isinstance(properties, AddressProperties)
                address = properties.address
                if address is not None and address.relocation not in (
                    RelocationType.ABSOLUTE,
                    RelocationType.STACK_ADDRESS,
                ):
                    return False
        condition = cast(ConditionProperties, second.properties).cond
        assert isinstance(condition, CCODE)
        if self.features & X86Feature.TuningBranchFusion:
            return first.name.name.startswith(("CMP", "TEST"))
        if kind == "test":
            return True
        if kind == "cmp":
            return condition in _EQUALITY_SIGNED | _UNSIGNED
        return condition in _EQUALITY_SIGNED

    def rebase_read(
        self, first: Operation, mover: Operation
    ) -> Callable[[], None] | None:
        """Make the address of `first` read the result of `mover`, a
        `lea` of a register plus a constant, in place of that register,
        with the constant taken off the displacement; return the undo.

        Only a plain base or index register is rebased, of an address with
        no symbol or relative to a stack object (an indexed access is never
        a modeled constant-offset one, so its offset may become negative),
        never a value `first` also reads otherwise, and the displacement
        must stay a signed 32-bit one."""
        step_register = _lea_step(mover)
        if step_register is None:
            return None
        step, register = step_register
        found = _address(first)
        if found is None:
            return None
        name, properties = found
        if type(properties) is not AddressProperties or properties.segment:
            return None
        address = properties.address
        if address is not None and not (
            address.relocation is RelocationType.STACK_ADDRESS
            or (
                address.relocation is RelocationType.ABSOLUTE
                and address.symbol_or_stackaddress is None
            )
        ):
            return None
        uses = [
            index
            for index, operand in enumerate(first.operands)
            if operand.value is register
        ]
        if not uses or any(
            index not in (properties.base, properties.index) for index in uses
        ):
            return None
        delta = 0
        if properties.base in uses:
            delta += step
        if properties.index in uses:
            delta += step << properties.scale
        offset = (address.offset if address is not None else 0) - delta
        if not -(1 << 31) <= offset < 1 << 31:
            return None
        result = mover.results[0]
        moved: ConstantAddress | None = None
        if address is not None and address.relocation is not RelocationType.ABSOLUTE:
            moved = replace(address, offset=offset)
        elif offset:
            moved = ConstantAddress(offset)
        rebased = replace(properties, address=moved)
        for index in uses:
            first.operands[index].set(result)
        setattr(first.properties, name, rebased)
        return _Undo(first, uses, register, name, properties)


@dataclass(slots=True)
class _Undo:
    operation: Operation
    uses: list[int]
    register: Value
    name: str
    properties: AddressProperties

    def __call__(self) -> None:
        for index in self.uses:
            self.operation.operands[index].set(self.register)
        setattr(self.operation.properties, self.name, self.properties)


def _address(operation: Operation) -> tuple[str, AddressProperties] | None:
    """The one address operand of `operation`, by property name."""
    opcode = operation.name
    if not isinstance(opcode, MIOperationName):
        return None
    found: tuple[str, AddressProperties] | None = None
    for spec in opcode.operands_results:
        if isinstance(spec, AddressOperand):
            if found is not None:
                return None
            assert spec.name is not None
            properties = getattr(operation.properties, spec.name)
            assert isinstance(properties, AddressProperties)
            found = spec.name, properties
    return found


def _lea_step(operation: Operation) -> tuple[int, Value] | None:
    """The constant and the register of a 64-bit `lea` that only adds the
    two."""
    if operation.name.name != "LEA64r":
        return None
    found = _address(operation)
    if found is None:
        return None
    properties = found[1]
    address = properties.address
    if (
        type(properties) is not AddressProperties
        or properties.segment is not None
        or properties.base < 0
        or properties.index >= 0
        or address is None
        or address.relocation is not RelocationType.ABSOLUTE
        or address.symbol_or_stackaddress is not None
    ):
        return None
    return address.offset, operation.operands[properties.base].value
