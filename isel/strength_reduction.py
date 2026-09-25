"""Loop strength reduction before selection, after LLVM's LoopStrengthReduce.

The pass is being built in the stages of doc/strength_reduction.md. So far:

`collect_uses()` finds the uses of a loop's counters, as LLVM's `IVUsers`
does: starting from the header phis that are recurrences, it follows users
that are recurrences of the loop themselves, and records each user that is
not, with the operand it reads. Each such `CounterUse` gets the kind that
tells what the user can absorb:

- `ADDRESS`: the pointer of a load, store or atomic access, which the target
  may compute within the access;
- `ICMP_ZERO`: an `eq`/`ne` comparison against a loop-invariant `n`, whose
  expression is `n - x`: any value that is zero exactly when that is will do;
- `BASIC`: anything else, which needs the value itself.

A use records the block where it reads the value: the incoming block for a
phi, which may be outside the loop.
"""

from __future__ import annotations

from dataclasses import dataclass
from enum import Enum, auto

from llvm_analysis.recurrence import Expression, Recurrences
from llvm_ir.basic_block import BasicBlock, Instruction
from llvm_ir.instructions import (
    AtomicCmpXchg,
    AtomicRMW,
    ICmp,
    Load,
    Phi,
    Predicate,
    Store,
)
from llvm_ir.types import IntegerType, Type
from llvm_ir.values import Value


class UseKind(Enum):
    ADDRESS = auto()
    ICMP_ZERO = auto()
    BASIC = auto()


@dataclass(slots=True)
class CounterUse:
    """`user` reads `operand`, a recurrence of the loop, at the operand
    positions `indices`."""

    kind: UseKind
    user: Instruction
    operand: Instruction
    indices: tuple[int, ...]
    # What the use needs: the operand's value, or for ICMP_ZERO `n - x`.
    expression: Expression
    # Where the value is read: the user's block, or a phi's incoming block.
    block: BasicBlock
    # For ADDRESS, the type accessed in memory.
    access_type: Type | None = None


def _access_type(user: Instruction, operand: Value) -> Type | None:
    """The type `user` accesses in memory at `operand`, if it is its pointer."""
    if isinstance(user, Load) and user.operands[Load.OP_ptr] is operand:
        return user.type
    if isinstance(user, Store) and user.operands[Store.OP_ptr] is operand:
        return user.operands[Store.OP_value].type
    if isinstance(user, AtomicRMW) and user.operands[0] is operand:
        return user.type
    if isinstance(user, AtomicCmpXchg) and user.operands[0] is operand:
        return user.operands[1].type
    return None


def _classify(
    recurrences: Recurrences, user: Instruction, operand: Instruction
) -> tuple[UseKind, Expression, Type | None]:
    expression = recurrences.describe(operand)
    assert expression is not None
    access = _access_type(user, operand)
    if access is not None:
        return UseKind.ADDRESS, expression, access
    if isinstance(user, ICmp) and user.pred in (Predicate.EQ, Predicate.NE):
        lhs, rhs = user.operands
        other = rhs if lhs is operand else lhs
        bound = recurrences.describe(other)
        if other is not operand and bound is not None and bound.is_invariant():
            bits = expression.start.bits
            difference = recurrences.combine(IntegerType(bits), bound, expression, -1)
            # Pointers compare as their difference only with the same base.
            if difference is not None and difference.base is None:
                return UseKind.ICMP_ZERO, difference, None
    return UseKind.BASIC, expression, None


def _varies(recurrences: Recurrences, value: Value) -> bool:
    expression = recurrences.describe(value)
    return expression is not None and not expression.is_invariant()


def collect_uses(recurrences: Recurrences) -> list[CounterUse]:
    """The uses of the loop's counters that are not counters themselves, in
    the order of a walk from the header phis."""
    header = recurrences.header
    blocks = recurrences.blocks
    uses: list[CounterUse] = []
    processed: set[Instruction] = set()
    worklist: list[Instruction] = [
        phi
        for phi in header.instructions
        if isinstance(phi, Phi) and _varies(recurrences, phi)
    ]
    processed.update(worklist)
    position = 0
    while position < len(worklist):
        value = worklist[position]
        position += 1
        users: list[Instruction] = []
        for use in value.uses:
            user = use.user
            assert isinstance(user, Instruction)
            if user not in users:
                users.append(user)
        for user in users:
            if user in processed:
                continue
            inside = user.parent in blocks
            if inside and _varies(recurrences, user):
                processed.add(user)
                worklist.append(user)
                continue
            if isinstance(user, Phi):
                # A phi reads its operands at the end of each incoming
                # block, and those that are not recurrences separately.
                operands = user.operands
                for index in range(0, len(operands), 2):
                    if operands[index] is not value:
                        continue
                    incoming = operands[index + 1]
                    assert isinstance(incoming, BasicBlock)
                    expression = recurrences.describe(value)
                    assert expression is not None
                    uses.append(
                        CounterUse(
                            UseKind.BASIC, user, value, (index,), expression, incoming
                        )
                    )
                continue
            kind, expression, access = _classify(recurrences, user, value)
            indices = tuple(
                index for index, operand in enumerate(user.operands) if operand is value
            )
            parent = user.parent
            assert parent is not None
            uses.append(
                CounterUse(kind, user, value, indices, expression, parent, access)
            )
    return uses
