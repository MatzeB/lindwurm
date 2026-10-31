"""CPU-tuned CMP/TEST/ALU + Jcc scheduling policy.

The pinned LLVM table uses TuningBranchFusion and TuningMacroFusion, not
per-opcode tuning bits. Keep unsupported forms conservative, particularly
memory-immediate and RIP-relative accesses. See doc/x86_macro_fusion.md.
"""

from __future__ import annotations

from dataclasses import dataclass
from typing import cast

from ir.ir import Operation
from mir.mioperation import FixedRegisterResult, MIOperationName

from .gen.features import X86Feature
from .gen.registers import R_EFLAGS
from .operands import (
    CCODE,
    AddressOperand,
    AddressProperties,
    ConditionProperties,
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
