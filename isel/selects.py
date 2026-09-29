"""Turn profitable scalar selects into conditional computation before ISel.

The target supplies profitability; this pass owns CFG/use-list repair and
only sinks an exclusive, bounded slice of ordinary pure arithmetic. Loads,
calls and all other stateful operations retain their execution and order.
See doc/isel.md for poison handling and the edge-hoisting contract.
"""

from __future__ import annotations

from collections.abc import Callable
from dataclasses import dataclass

from isel.metadata import metadata_values
from llvm_ir.basic_block import BasicBlock, Instruction
from llvm_ir.constants import Constant
from llvm_ir.function import Function
from llvm_ir.instructions import (
    Add,
    And,
    AShr,
    BitCast,
    Br,
    FAdd,
    FDiv,
    FMul,
    FNeg,
    FPExt,
    FPTrunc,
    Freeze,
    FSub,
    LShr,
    Mul,
    Or,
    Phi,
    Select,
    SExt,
    Shl,
    Sub,
    Trunc,
    Xor,
    ZExt,
)
from llvm_ir.metadata import MDTuple, ValueAsMetadata
from llvm_ir.transform import erase_instruction, replace_all_uses_with, set_operand
from llvm_ir.types import IntegerType, VectorType
from llvm_ir.values import Value

# A private preparation marker, retained across LLVM print/parse and repeated
# preparation. ISel translates it to the MIR no_edge_hoist block property.
SELECT_ARM_METADATA = "llparse.select.arm"

# No loads, calls (including constrained FP), phi, freeze, integer division,
# or operations whose execution has observable effects. Sinking ordinary FP
# arithmetic is legal under LLVM's default floating-point environment.
_SINKABLE = (
    FAdd,
    FSub,
    FMul,
    FDiv,
    FNeg,
    FPExt,
    FPTrunc,
    Add,
    Sub,
    Mul,
    And,
    Or,
    Xor,
    Shl,
    LShr,
    AShr,
    SExt,
    ZExt,
    Trunc,
    BitCast,
)


@dataclass(slots=True, frozen=True)
class SelectLoweringPolicy:
    profitable: Callable[
        [Select, tuple[Instruction, ...], tuple[Instruction, ...]], bool
    ]
    max_diamonds: int = 32
    max_slice_size: int = 32


def _slice(
    select: Select,
    arm: int,
    prefix: list[Instruction],
    metadata_uses: set[Value],
    limit: int,
) -> tuple[Instruction, ...]:
    needed = {select.operands[arm]}
    selected: set[Instruction] = set()
    result: list[Instruction] = []
    # Reverse program order visits every user before its operands, including
    # a dependency shared by several operations within this one arm.
    for instruction in reversed(prefix):
        if len(result) >= limit:
            break
        if (
            instruction not in needed
            or instruction in metadata_uses
            or not isinstance(instruction, _SINKABLE)
            or any(
                use.user not in selected
                and not (use.user is select and use.index == arm)
                for use in instruction.uses
            )
        ):
            continue
        selected.add(instruction)
        result.append(instruction)
        needed.update(instruction.operands)
    return tuple(reversed(result))


def _lower(
    select: Select,
    true_slice: tuple[Instruction, ...],
    false_slice: tuple[Instruction, ...],
    names: set[str],
    metadata_refs: list[ValueAsMetadata],
) -> None:
    block = select.parent
    function = block.parent

    def unique(stem: str) -> str:
        name = stem
        number = 0
        while name in names:
            number += 1
            name = f"{stem}.{number}"
        names.add(name)
        return name

    def new_block(suffix: str) -> BasicBlock:
        result = BasicBlock()
        result.name = unique(f"select.{suffix}")
        result._parent = function
        return result

    merge = new_block("end")
    index = block.instructions.index(select)
    tail = block.instructions[index + 1 :]
    block.instructions[index + 1 :] = []
    merge.extend(tail)
    # The old terminator now belongs to merge. Repair incoming block operands
    # of successor phis, including self-loops and duplicated switch edges.
    for successor in set(merge.successors()):
        for phi in successor:
            if not isinstance(phi, Phi):
                break
            for operand_index in range(1, len(phi.operands), 2):
                if phi.operands[operand_index] is block:
                    set_operand(phi, operand_index, merge)

    arms: list[BasicBlock] = []
    predecessors: list[BasicBlock] = []
    destinations: list[BasicBlock] = []
    for suffix, instructions in (("true", true_slice), ("false", false_slice)):
        if not instructions:
            predecessors.append(block)
            destinations.append(merge)
            continue
        arm = new_block(suffix)
        arms.append(arm)
        predecessors.append(arm)
        destinations.append(arm)
        for instruction in instructions:
            block.instructions.remove(instruction)
            arm.append(instruction)
        jump = Br(arm, [merge])
        jump.metadata.append((SELECT_ARM_METADATA, MDTuple()))
        arm.append(jump)

    phi = Phi(
        merge,
        select.type,
        [
            select.operands[1],
            predecessors[0],
            select.operands[2],
            predecessors[1],
        ],
    )
    phi.name = select.name
    phi.metadata = [(key, node) for key, node in select.metadata if key == "dbg"]
    merge.instructions.insert(0, phi)
    condition = select.operands[0]
    if not isinstance(condition, Freeze):
        # A poison select result need not be observed. Branching directly on
        # its poison condition would introduce immediate undefined behavior.
        frozen = Freeze(condition.type, block, condition)
        frozen.name = unique("select.cond")
        block.append(frozen)
        condition = frozen
    branch = Br(block, [condition, *destinations])
    branch.metadata = [
        (key, node) for key, node in select.metadata if key in ("dbg", "prof")
    ]
    replace_all_uses_with(select, phi)
    for reference in metadata_refs:
        if reference.value is select:
            reference.value = phi
    erase_instruction(select)
    block.append(branch)
    position = function.basic_blocks.index(block) + 1
    function.basic_blocks[position:position] = [*arms, merge]


def lower_selects(function: Function, policy: SelectLoweringPolicy) -> bool:
    """Lower selected scalar selects in place; return whether anything changed.

    Empty arms bypass their block (a triangle). The budgets bound CFG growth
    and per-arm sinking; the target sees the actual slice that will move.
    """
    if policy.max_diamonds <= 0 or policy.max_slice_size <= 0:
        return False
    # Count existing joins, once even for a two-arm diamond. Re-running
    # preparation must not spend another CFG-growth budget on the same input.
    existing_joins = {
        block.terminator().operands[0]
        for block in function
        if isinstance(block.terminator(), Br)
        and len(block.terminator().operands) == 1
        and any(key == SELECT_ARM_METADATA for key, _ in block.terminator().metadata)
    }
    remaining = policy.max_diamonds - len(existing_joins)
    if remaining <= 0:
        return False
    candidates = [
        inst for block in function for inst in block if isinstance(inst, Select)
    ]
    if not candidates:
        return False
    refs = metadata_values(function)
    metadata_uses = {ref.value for ref in refs}
    names = {
        value.name
        for value in (
            *function.arguments,
            *function.basic_blocks,
            *(inst for block in function for inst in block),
        )
        if value.name is not None
    }
    changed = 0
    for select in candidates:
        if changed >= remaining:
            break
        if (
            not select.uses
            or select.operands[0].type != IntegerType(1)
            or isinstance(select.operands[0], Constant)
            or isinstance(select.type, VectorType)
            or select.operands[1] is select.operands[2]
            or any(key == "unpredictable" for key, _ in select.metadata)
        ):
            continue
        block = select.parent
        prefix = block.instructions[: block.instructions.index(select)]
        true_slice = _slice(select, 1, prefix, metadata_uses, policy.max_slice_size)
        false_slice = _slice(select, 2, prefix, metadata_uses, policy.max_slice_size)
        if (true_slice or false_slice) and policy.profitable(
            select, true_slice, false_slice
        ):
            _lower(select, true_slice, false_slice, names, refs)
            changed += 1
    return changed != 0
