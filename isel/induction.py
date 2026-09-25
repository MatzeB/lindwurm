"""Rotate induction variable updates to the top of their loop.

`rotate_induction_updates()` rewrites a loop counter whose exit test reads the
value from before the update, so that the loop carries the updated value
instead. Given a header phi `i` whose back edges all pass `i.next = add i, s`,
used by nothing else:

    loop:                                   loop:
      %i = phi [%i0, %pre], [%i.next, %l]     %j = phi [%i0 - s, %pre], [%i', %l]
      ...uses of %i...                        %i' = add %j, s
      %i.next = add %i, s                     ...uses of %i' ...
      %c = icmp ult %i, 3                     %c = icmp ult %i', 3
      br %c, %exit, %loop                     br %c, %exit, %loop

The phi now carries `i - s`, and `i'` is the old `i` computed from it. The
back edge passes `i'` itself, so the old and the updated value are never live
at once: the add updates its register in place, and nothing is left for the
back edge to do. This is the shape LLVM's loop strength reduction gives such
loops by making the exit test a post-increment user (`OptimizeLoopTermCond()`).

Wrapping arithmetic makes the rewrite exact for every value, so it needs no
`nsw`/`nuw`; the new instructions carry none. Entry values that are constants
fold; others get an `add` at the end of each entering block. The pass is
target independent, deterministic and idempotent: afterwards `i'` has users
besides the phi, so the pattern no longer matches. Why and when it pays is in
doc/induction.md.
"""

from __future__ import annotations

from collections.abc import Callable

from graph.loops import Loop, LoopInfo, compute_loopinfo
from llvm_ir.basic_block import BasicBlock, Instruction
from llvm_ir.constants import ConstantInt
from llvm_ir.function import Function
from llvm_ir.gep import signed_index
from llvm_ir.instructions import Add, Br, ICmp, Phi, Sub
from llvm_ir.transform import erase_instruction, insert_before, set_operand
from llvm_ir.types import IntegerType
from llvm_ir.values import Value

DEBUG = False


def _members(loop: Loop[BasicBlock]) -> set[BasicBlock]:
    """Every block of `loop`, including those of nested loops."""
    result: set[BasicBlock] = set()
    stack: list[Loop[BasicBlock] | BasicBlock] = list(loop.members)
    while stack:
        member = stack.pop()
        if isinstance(member, Loop):
            stack.extend(member.members)
        else:
            result.add(member)
    return result


def _step(update: Value, phi: Phi) -> int | None:
    """`s` when `update` computes `phi + s` with a constant `s`."""
    if not isinstance(update, (Add, Sub)):
        return None
    lhs, rhs = update.operands
    if isinstance(update, Add) and lhs is not phi:
        lhs, rhs = rhs, lhs
    if lhs is not phi or not isinstance(rhs, ConstantInt):
        return None
    return -rhs.value if isinstance(update, Sub) else rhs.value


def _read_at_exit(phi: Phi, update: Instruction, blocks: set[BasicBlock]) -> bool:
    """Whether the value before the update is still wanted when the loop
    decides to exit: an exit test compares it, or code after the loop reads
    it. Then it and the updated value are live at once."""
    for use in phi.uses:
        user = use.user
        if user is update or not isinstance(user, Instruction):
            continue
        if user.parent not in blocks:
            return True
        if not isinstance(user, ICmp):
            continue
        for compare_use in user.uses:
            branch = compare_use.user
            if (
                isinstance(branch, Br)
                and compare_use.index == 0
                and any(block not in blocks for block in branch.parent.successors())
            ):
                return True
    return False


def _candidates(
    header: BasicBlock, blocks: set[BasicBlock]
) -> list[tuple[Phi, Instruction, int]]:
    result: list[tuple[Phi, Instruction, int]] = []
    for phi in header.instructions:
        if not isinstance(phi, Phi):
            break
        phi_type = phi.type
        if not isinstance(phi_type, IntegerType) or phi_type.bits < 2:
            continue
        operands = phi.operands
        backedge_values = {
            id(operands[index]): operands[index]
            for index in range(0, len(operands), 2)
            if operands[index + 1] in blocks
        }
        if len(backedge_values) != 1:
            continue
        (update,) = backedge_values.values()
        if not isinstance(update, Instruction) or update.parent not in blocks:
            continue
        step = _step(update, phi)
        if step is None or signed_index(step, phi_type.bits) == 0:
            continue
        # Uses beyond the phi's back edges already want the updated value,
        # as in the usual `icmp %i.next, %n`; nothing to gain then.
        if any(use.user is not phi for use in update.uses):
            continue
        if not _read_at_exit(phi, update, blocks):
            continue
        # The entry value moves into an add in front of the entering block's
        # terminator, so it must not be that terminator's own result.
        if any(
            isinstance(value := operands[index], Instruction) and value.is_terminator
            for index in range(0, len(operands), 2)
            if operands[index + 1] not in blocks
        ):
            continue
        result.append((phi, update, step))
    return result


def _rotate(
    phi: Phi,
    update: Instruction,
    step: int,
    blocks: set[BasicBlock],
    fresh_name: Callable[[], str],
) -> None:
    phi_type = phi.type
    assert isinstance(phi_type, IntegerType)
    header = phi.parent
    first = next(inst for inst in header.instructions if not isinstance(inst, Phi))
    current = Add(None, phi_type, phi, ConstantInt(type=phi_type, value=step))
    current.name = fresh_name()
    insert_before(first, current)

    # Everything that read the counter reads the recomputed one; the update
    # is what fed the back edges, which now take the recomputed value too.
    for use in list(phi.uses):
        if use.user is not current:
            set_operand(use.user, use.index, current)
    operands = phi.operands
    for index in range(0, len(operands), 2):
        block = operands[index + 1]
        assert isinstance(block, BasicBlock)
        if block in blocks:
            set_operand(phi, index, current)
            continue
        entry_value = operands[index]
        if isinstance(entry_value, ConstantInt):
            start: Value = ConstantInt(
                type=phi_type,
                value=signed_index(entry_value.value - step, phi_type.bits),
            )
        else:
            start = Add(
                None,
                phi_type,
                entry_value,
                ConstantInt(type=phi_type, value=signed_index(-step, phi_type.bits)),
            )
            start.name = fresh_name()
            insert_before(block.terminator(), start)
        set_operand(phi, index, start)
    assert not update.uses
    erase_instruction(update)


def rotate_induction_updates(function: Function) -> bool:
    """Rotate counter updates whose old value the exit test reads; return
    whether anything changed."""
    blocks = function.basic_blocks
    if not blocks:
        return False
    predecessors: dict[BasicBlock, list[BasicBlock]] = {block: [] for block in blocks}
    for block in blocks:
        for successor in block.successors():
            predecessors[successor].append(block)
    loops: LoopInfo[BasicBlock] = compute_loopinfo(
        blocks[0], predecessors.__getitem__, BasicBlock.successors
    )
    headers: list[tuple[BasicBlock, set[BasicBlock]]] = []
    seen: set[int] = set()
    for block in blocks:
        loop = loops.node2loop.get(block)
        while loop is not None and loop.depth > 0:
            if id(loop) not in seen:
                seen.add(id(loop))
                header = loop.members[0]
                assert isinstance(header, BasicBlock)
                headers.append((header, _members(loop)))
            loop = loop.parent

    names = {value.name for value in function.arguments}
    names.update(block.name for block in blocks)
    names.update(inst.name for block in blocks for inst in block)
    serial = 0

    def fresh_name() -> str:
        nonlocal serial
        while (name := f"iv.prep.{serial}") in names:
            serial += 1
        names.add(name)
        return name

    changed = False
    for header, members in headers:
        for phi, update, step in _candidates(header, members):
            if DEBUG:
                print(f"Rotate %{phi.name} in {function.name}: step {step}")
            _rotate(phi, update, step, members, fresh_name)
            changed = True
    return changed
