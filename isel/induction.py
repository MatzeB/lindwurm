"""Loop counters prepared before selection: rotated updates, counting down.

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
besides the phi, so the pattern no longer matches.

`count_down_to_exits()` runs before it. A loop that exits at `X == n` (or
leaves while `X != n`) for a counter `X = i + k` and a loop-invariant `n`, and
that computes `n - Y` for some `Y = i + k'`, gets a second counter running
down to zero: `d = n - X` at the top of the header, the exit test `d == 0`,
and `n - Y` rewritten to `d + (k - k')`, truncated where it was narrower. Why
and when both pay is in doc/induction.md.
"""

from __future__ import annotations

from collections.abc import Callable
from dataclasses import dataclass

from graph.loops import Loop, LoopInfo, compute_loopinfo
from llvm_ir.basic_block import BasicBlock, Instruction
from llvm_ir.constants import ConstantInt
from llvm_ir.function import Function
from llvm_ir.gep import signed_index
from llvm_ir.instructions import Add, Br, ICmp, Phi, Predicate, SExt, Sub, Trunc, ZExt
from llvm_ir.transform import (
    erase_instruction,
    insert_before,
    replace_all_uses_with,
    set_operand,
)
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


def _loop_headers(function: Function) -> list[tuple[BasicBlock, set[BasicBlock]]]:
    """Each loop's header with all its blocks, nested loops included."""
    blocks = function.basic_blocks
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
    return headers


def _namer(function: Function) -> Callable[[], str]:
    """Fresh `iv.prep.N` names, unused in `function`."""
    names = {value.name for value in function.arguments}
    names.update(block.name for block in function.basic_blocks)
    names.update(inst.name for block in function.basic_blocks for inst in block)
    serial = 0

    def fresh_name() -> str:
        nonlocal serial
        while (name := f"iv.prep.{serial}") in names:
            serial += 1
        names.add(name)
        return name

    return fresh_name


def rotate_induction_updates(function: Function) -> bool:
    """Rotate counter updates whose old value the exit test reads; return
    whether anything changed."""
    if not function.basic_blocks:
        return False
    fresh_name = _namer(function)
    changed = False
    for header, members in _loop_headers(function):
        for phi, update, step in _candidates(header, members):
            if DEBUG:
                print(f"Rotate %{phi.name} in {function.name}: step {step}")
            _rotate(phi, update, step, members, fresh_name)
            changed = True
    return changed


# ---------------------------------------------------------- counting down


@dataclass(slots=True)
class _CountDown:
    phi: Phi
    step: int
    # The exit compare `X == n` or `X != n`, with X = phi + offset.
    compare: ICmp
    counter: Value
    offset: int
    bound: Value
    # Subtractions `n - Y` and `a - trunc(Y)`, where n extends a, for the
    # counters Y = phi + k; each with that k.
    differences: list[tuple[Sub, int]]
    blocks: set[BasicBlock]


def _offset(value: Value, phi: Phi) -> int | None:
    """k when `value` is `phi + k` for a constant k (0 for the phi itself)."""
    if value is phi:
        return 0
    return _step(value, phi)


def _invariant(value: Value, blocks: set[BasicBlock]) -> bool:
    return not isinstance(value, Instruction) or value.parent not in blocks


def _exits(compare: ICmp, blocks: set[BasicBlock]) -> bool:
    """Whether `compare` decides a branch that leaves the loop."""
    for use in compare.uses:
        branch = use.user
        if (
            isinstance(branch, Br)
            and use.index == 0
            and any(block not in blocks for block in branch.parent.successors())
        ):
            return True
    return False


def _extends(wide: Value, narrow: Value) -> bool:
    """Whether `wide` is `narrow` zero- or sign-extended."""
    return isinstance(wide, (ZExt, SExt)) and wide.operands[0] is narrow


def _differences(counter: Value, bound: Value, blocks: set[BasicBlock]) -> list[Sub]:
    """The subtractions in the loop that compute `bound - counter`, possibly
    at a narrower width: `a - trunc(counter)` where `bound` extends `a`."""
    result: list[Sub] = []
    for use in counter.uses:
        user = use.user
        if isinstance(user, Sub) and use.index == 1 and user.operands[0] is bound:
            if user.parent in blocks:
                result.append(user)
        elif isinstance(user, Trunc):
            for trunc_use in user.uses:
                sub = trunc_use.user
                if (
                    isinstance(sub, Sub)
                    and trunc_use.index == 1
                    and sub.parent in blocks
                    and sub.type == user.type
                    and _extends(bound, sub.operands[0])
                ):
                    result.append(sub)
    return result


def _count_down_candidate(phi: Phi, blocks: set[BasicBlock]) -> _CountDown | None:
    phi_type = phi.type
    if not isinstance(phi_type, IntegerType) or phi_type.bits < 2:
        return None
    operands = phi.operands
    backedge_values = {
        id(operands[index]): operands[index]
        for index in range(0, len(operands), 2)
        if operands[index + 1] in blocks
    }
    if len(backedge_values) != 1:
        return None
    (update,) = backedge_values.values()
    step = _step(update, phi)
    if step is None or signed_index(step, phi_type.bits) == 0:
        return None
    if any(
        isinstance(value := operands[index], Instruction) and value.is_terminator
        for index in range(0, len(operands), 2)
        if operands[index + 1] not in blocks
    ):
        return None
    # The counter itself and the values `phi + k` computed from it.
    counters = [phi, *(use.user for use in phi.uses)]
    for counter in counters:
        if not isinstance(counter, Value) or (offset := _offset(counter, phi)) is None:
            continue
        for use in counter.uses:
            compare = use.user
            if (
                not isinstance(compare, ICmp)
                or compare.pred not in (Predicate.EQ, Predicate.NE)
                or compare.parent not in blocks
                or not _exits(compare, blocks)
            ):
                continue
            bound = compare.operands[1 - use.index]
            if not _invariant(bound, blocks):
                continue
            # Already counting towards zero.
            if isinstance(bound, ConstantInt) and bound.value == 0:
                continue
            differences = [
                (sub, other_offset)
                for other in counters
                if isinstance(other, Value)
                and (other_offset := _offset(other, phi)) is not None
                for sub in _differences(other, bound, blocks)
            ]
            if not differences:
                continue
            return _CountDown(
                phi, step, compare, counter, offset, bound, differences, blocks
            )
    return None


def _count_down(candidate: _CountDown, fresh_name: Callable[[], str]) -> None:
    phi, step, offset = candidate.phi, candidate.step, candidate.offset
    bound, blocks = candidate.bound, candidate.blocks
    phi_type = phi.type
    assert isinstance(phi_type, IntegerType)
    bits = phi_type.bits

    def constant(value: int) -> ConstantInt:
        return ConstantInt(type=phi_type, value=signed_index(value, bits))

    def emit(instruction: Instruction, before: Instruction) -> Instruction:
        instruction.name = fresh_name()
        insert_before(before, instruction)
        return instruction

    # The new phi carries n - X + s, so that `difference`, computed from it
    # at the top of the header, is n - X, and the back edge passes that on.
    header = phi.parent
    first = next(inst for inst in header.instructions if not isinstance(inst, Phi))
    down = emit(Phi(None, phi_type, []), header.instructions[0])
    difference = emit(Add(None, phi_type, down, constant(-step)), first)
    operands: list[Value] = []
    old = phi.operands
    for value, block in zip(old[0::2], old[1::2], strict=True):
        assert isinstance(block, BasicBlock)
        if block in blocks:
            operands += [difference, block]
            continue
        # n - (start + k) + s, folded as far as the constants allow.
        adjust = step - offset
        terminator = block.terminator()
        if isinstance(value, ConstantInt) and isinstance(bound, ConstantInt):
            start: Value = constant(bound.value + adjust - value.value)
        elif isinstance(value, ConstantInt):
            start = bound
            if signed_index(adjust - value.value, bits) != 0:
                start = emit(
                    Add(None, phi_type, bound, constant(adjust - value.value)),
                    terminator,
                )
        else:
            start = emit(Sub(None, phi_type, bound, value), terminator)
            if signed_index(adjust, bits) != 0:
                start = emit(Add(None, phi_type, start, constant(adjust)), terminator)
        operands += [start, block]
    down.operands = operands
    down.__post_init__()

    # The exit test compares the difference with zero.
    compare = candidate.compare
    counter_index = 0 if compare.operands[0] is candidate.counter else 1
    set_operand(compare, counter_index, difference)
    set_operand(compare, 1 - counter_index, constant(0))

    # n - Y, for Y = phi + k', is the difference plus k - k', at its width or
    # truncated to a narrower one.
    for sub, other_offset in candidate.differences:
        subtrahend = sub.operands[1]
        replacement: Value = difference
        if sub.type != phi_type:
            replacement = emit(Trunc(sub.type, None, difference), sub)
        delta = offset - other_offset
        sub_type = sub.type
        assert isinstance(sub_type, IntegerType)
        if signed_index(delta, sub_type.bits) != 0:
            replacement = emit(
                Add(
                    None,
                    sub_type,
                    replacement,
                    ConstantInt(
                        type=sub_type, value=signed_index(delta, sub_type.bits)
                    ),
                ),
                sub,
            )
        replace_all_uses_with(sub, replacement)
        erase_instruction(sub)
        if isinstance(subtrahend, Trunc) and not subtrahend.uses:
            erase_instruction(subtrahend)


def count_down_to_exits(function: Function) -> bool:
    """Give loops that exit at `i == n` and compute `n - i` a counter that
    runs down to zero; return whether anything changed. See doc/induction.md.
    """
    if not function.basic_blocks:
        return False
    fresh_name = _namer(function)
    changed = False
    for header, members in _loop_headers(function):
        for phi in [inst for inst in header.instructions if isinstance(inst, Phi)]:
            candidate = _count_down_candidate(phi, members)
            if candidate is None:
                continue
            if DEBUG:
                print(f"Count %{phi.name} in {function.name} down to exit")
            _count_down(candidate, fresh_name)
            changed = True
    return changed
