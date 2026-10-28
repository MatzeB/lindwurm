"""Explain call-preservation decisions without changing allocation policy.

Run with the cg_test driver arguments, for example:
    python -m analysis.codex11_x87.call_preservation --function NAME FILE.ll -o OUT.s

The wrapper observes the same free-register and cost tests as _try_preserve,
then delegates unchanged. Add -d regalloc.regalloc for the surrounding spill
trace and --check-regalloc for value-flow verification. Costs are heuristic
weights, not measured instruction or cycle counts. RBP may be reserved even
when no modeled SSA value occupies it.
"""

from __future__ import annotations

import sys

import cg_test
import regalloc.regalloc as ra
from ir.ir import Block, Operation, Value
from mir.mifunction import get_value_name
from mir.mioperation import (
    IS_CALL,
    FixedRegisterOperand,
    MIOperationName,
    clobbered_register_units,
    operand_constraints,
)
from mir.register import Register
from mir.registers import assigned_register
from x86.gen.registers import R_R12, R_R13, R_R14, R_R15, R_RBP, R_RBX
from x86.operands import CallTargetOperand

_ORIGINAL_PRESERVE = ra._try_preserve


def _occupants(state: ra.RegAllocState) -> str:
    survivors = []
    for register in (R_RBX, R_RBP, R_R12, R_R13, R_R14, R_R15):
        occupant = ra._register_occupant(state, register)
        label = "free"
        if occupant is not None:
            owner = occupant.owner
            kind = "argument" if isinstance(owner, Block) else owner.name.name
            label = f"%{get_value_name(occupant)}:{kind}"
            if occupant in state.in_memory:
                label += ":mem"
        if state.ctx.unallocatable_units & register.register_units:
            label += ":reserved"
        survivors.append(f"{register.asmname}={label}")
    return " ".join(survivors)


def _probe(
    state: ra.RegAllocState,
    original: Value,
    before: Operation,
    preferred: Register | None = None,
) -> bool:
    if not before.has_trait(IS_CALL) or ra._is_rematerializable(original):
        return _ORIGINAL_PRESERVE(state, original, before, preferred)
    ctx = state.ctx
    register_class = ctx.copy_register_class(state.current[original])
    forbidden = ctx.unallocatable_units | clobbered_register_units(before)
    for constraint in operand_constraints(before):
        if isinstance(constraint, FixedRegisterOperand):
            forbidden |= constraint.expected_register.register_units
    for value in (*[op.value for op in before.operands], *before.results):
        register = assigned_register(value)
        if register is not None:
            forbidden |= register.register_units
    free = (
        []
        if register_class is None
        else [
            r.asmname
            for r in register_class
            if ra._available(forbidden | state.assigned_units, r)
        ]
    )
    target = "<indirect>"
    assert isinstance(before.name, MIOperationName)
    for spec in before.name.operands_results:
        if isinstance(spec, CallTargetOperand):
            assert spec.name is not None
            address = getattr(before.properties, spec.name)
            target = str(getattr(address, "symbol_or_stackaddress", address))
    # Snapshot before the real operation mutates the state; the observer must
    # not run the cost/lookahead queries on a different allocation state.
    occupants = _occupants(state)
    weight = ra._weight(ctx, state.block)
    cost = ra._spill_restore_cost(state, original)
    result = _ORIGINAL_PRESERVE(state, original, before, preferred)
    print(
        "PRESERVE",
        getattr(state.block.parent, "name", ""),
        get_value_name(state.block),
        target,
        f"%{get_value_name(original)}",
        f"success={result}",
        f"weight={weight}",
        f"spill_restore={cost}",
        "free=" + ",".join(free),
        occupants,
    )
    return result


def main() -> None:
    # Observation wrapper retains the exact call signature and delegates policy.
    ra._try_preserve = _probe  # ty: ignore[invalid-assignment]
    try:
        cg_test.main(sys.argv[1:])
    finally:
        ra._try_preserve = _ORIGINAL_PRESERVE


if __name__ == "__main__":
    main()
