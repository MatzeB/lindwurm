"""Place selected operations after critical edge splitting.

First fold a constant ADD of a stack address into an address of its own
(fold_frame_offsets()), then remove stores outside their local object
(remove_out_of_bounds_stores()). Only listed register calculations participate in
placement CSE.
Share pool reads after scheduling, when the calls between them are known.
Keep flags local to their consumer.
"""

from __future__ import annotations

from collections.abc import Hashable
from dataclasses import dataclass
from typing import cast

from graph.dominance import DominatorTree
from graph.loops import Loop, LoopInfo
from ir.ir import Block, BlockEdgeOperand, Operation, OpOperand
from ir.mutate import invalidate_operation, replace_uses_with
from ir_transform.cse import StructuralCSE, replace_operation_with
from ir_transform.placement import place_operations
from isel.rewrite_utils import append_operation
from llvm_ir.globals import GlobalVariable
from mir import analyses
from mir.arbitrary import is_arbitrary
from mir.mifunction import MIFunction
from mir.mioperation import (
    MI_CLOBBERS,
    MIOperationName,
    RegisterClassResult,
    add_mi_operand,
    clobbered_register_units,
)
from mir.mistate import type_state
from passes.analysis import AnalysisManager
from passes.run import managed_pass

from .gen import registers as r
from .gen.instructions import (
    ADDXriProperties,
    I_ADDXri,
    I_ANDWri,
    I_ANDXri,
    I_LDRDui,
    I_LDRQui,
    I_LDRSui,
)
from .instruction_lists import DIVISIONS, FP_STORES, PURE, STORES
from .moves import MOVimm, move_immediate_length
from .operands import Displacement, MemoryProperties, PageReference
from .pairs import _rooted
from .stack import STACK_ADDRESS, StackProperties


@dataclass(slots=True)
class _IntegerCSE(StructuralCSE):
    def keep_apart(
        self,
        existing: Operation,
        new: Operation,
        blocks: tuple[Block, Block],
        tree: DominatorTree[Block],
        loops: LoopInfo[Block],
    ) -> bool:
        """Keep two ANDs of a value with the same immediate apart where the
        shared one would live through a loop that one of them starts a
        loop-changed value of: recomputing costs one instruction, sharing
        costs a register over the loop plus the copy that starts the
        value. The same rule for every one-input immediate instruction
        (ORR, EOR, ADD, SUB, UBFM, SBFM) saves less and makes functions
        longer that AND alone leaves alone."""
        if existing.name not in (I_ANDWri, I_ANDXri):
            return False
        crossed = _crossed_loops(blocks, tree, loops)
        return any(
            loop in crossed
            for operation in (existing, new)
            for loop in _started(operation, loops)
        )

    def key(self, operation: Operation) -> Hashable | None:
        if operation.name not in PURE or len(operation.results) != 1:
            return None
        result = operation.results[0].type
        if not isinstance(result, RegisterClassResult):
            return None
        key = super().key(operation)
        if key is None:
            return None
        return key, result.register_class, result.subregister_index


def _inside(loop: Loop[Block], block: Block, loops: LoopInfo[Block]) -> bool:
    """Whether `block` lies in `loop` or one nested in it."""
    inner: Loop[Block] | None = loops.node2loop.get(block)
    while inner is not None:
        if inner is loop:
            return True
        inner = inner.parent
    return False


def _crossed_loops(
    blocks: tuple[Block, Block], tree: DominatorTree[Block], loops: LoopInfo[Block]
) -> list[Loop[Block]]:
    """The loops that hold neither of `blocks` and whose header lies on the
    dominator path from either up to their common dominator: a value
    defined there stays live through them."""
    a, b = blocks
    top = tree.nearest_common_dominator(a, b)
    crossed: list[Loop[Block]] = []
    for start in blocks:
        block: Block | None = start
        while block is not None and block is not top:
            loop = loops.node2loop.get(block)
            if (
                loop is not None
                and loop.depth
                and loop.members[0] is block
                and not _inside(loop, a, loops)
                and not _inside(loop, b, loops)
            ):
                crossed.append(loop)
            block = tree.immediate_dominator(block)
    return crossed


def _started(operation: Operation, loops: LoopInfo[Block]) -> list[Loop[Block]]:
    """The loops whose header the result enters on an edge: the start of a
    value the loop changes, which a definition shared with a reader past
    the loop must copy."""
    started: list[Loop[Block]] = []
    for use in operation.results[0].uses:
        if isinstance(use, BlockEdgeOperand):
            header = use.owner.dest
            loop = loops.node2loop.get(header)
            if loop is not None and loop.depth and loop.members[0] is header:
                started.append(loop)
    return started


def _long_latency(op: Operation) -> bool:
    return op.name in DIVISIONS


# The largest displacement a stack address takes from folded ADDs: one
# unshifted ADD immediate, so that the frame offset beside it stays one or
# two instructions as the ADD from the shared address would.
_MAX_DISPLACEMENT = 4095


def fold_frame_offsets(function: MIFunction) -> None:
    """Make each ADD of a constant to a stack address an address of its own.

    An ADD from SP costs what the ADD from the shared address does, and the
    shared address then need not live across the readers: before a call
    that takes both in argument registers, it held the register the other
    wanted. The address lives on for its other readers. An ADD of such an
    ADD folds as well, whatever the order of the operation lists.
    """
    pending = [
        op
        for block in function.blocks
        for op in block.operations
        if op.name is STACK_ADDRESS
    ]
    while pending:
        source = pending.pop()
        base = source.results[0]
        for use in list(base.uses):
            if not isinstance(use, OpOperand) or use.number != 0:
                continue
            add = use.owner
            if add.name is not I_ADDXri:
                continue
            props = add.props(ADDXriProperties)
            if not isinstance(props.imm, int):
                continue
            displacement = source.props(StackProperties).displacement + (
                props.imm << props.shift
            )
            if displacement > _MAX_DISPLACEMENT:
                continue
            address_props = StackProperties()
            address_props.slot = source.props(StackProperties).slot
            address_props.displacement = displacement
            address = Operation(STACK_ADDRESS, add.block, address_props)
            add_mi_operand(address, type_state, source.operands[0].value)
            append_operation(add.block, address)
            result = address.add_result(RegisterClassResult(r.CLS_GPR64))
            replace_uses_with(add.results[0], result)
            invalidate_operation(add)
            pending.append(address)
        if not base.uses:
            invalidate_operation(source)


def _store_sizes() -> dict[MIOperationName, int]:
    sizes: dict[MIOperationName, int] = {}
    for bits, forms in STORES.items():
        sizes[forms.scaled] = sizes[forms.unscaled] = bits // 8
    for size, (scaled, unscaled) in FP_STORES.items():
        sizes[scaled] = sizes[unscaled] = size
    return sizes


_STORE_SIZES = _store_sizes()


def remove_out_of_bounds_stores(function: MIFunction) -> None:
    """Remove an ordinary store to a local stack object at a constant offset
    that writes a byte outside the object, as x86 combining does
    (`_combine_out_of_bounds_store()`). Executing it would be undefined, and
    LLVM's SROA deletes such stores as dead too; they come from loops that
    the vectorizer unrolled beyond the array they fill, on paths a program
    never takes. Once the frame is laid out, the store would overwrite what
    lies next to the object, the frame record's saved LR among them, and the
    unwind rows could not say where the caller's LR is at a later call."""
    for block in function.blocks:
        for op in list(block.operations):
            size = _STORE_SIZES.get(op.name)  # ty: ignore[invalid-argument-type]
            if size is None:
                continue
            memory = op.props(MemoryProperties)
            offset = getattr(memory, "offset", None)
            if memory.volatile or not isinstance(offset, int):
                continue
            rn = op.name.OP_Rn  # ty: ignore[unresolved-attribute]
            base, delta = _rooted(op.operands[rn.operand_index].value)
            owner = base.owner
            if not isinstance(owner, Operation) or owner.name is not STACK_ADDRESS:
                continue
            props = owner.props(StackProperties)
            slot = props.slot
            start = props.displacement + delta + offset
            if (
                # The argument areas belong to the ABI, and a pushed slot to
                # the frame: neither is an object of the program.
                slot.incoming_offset is not None
                or slot.outgoing_offset is not None
                or slot.pushed is not None
                or 0 <= start <= slot.size_bytes - size
            ):
                continue
            state = next(o.value for o in op.operands if o.value.type is type_state)
            (result,) = op.results
            replace_uses_with(result, state)
            invalidate_operation(op)


@managed_pass
def aarch64_place_operations(
    function: MIFunction, *, am: AnalysisManager[MIFunction] | None = None
) -> None:
    analyses.preserve_flow(am)
    fold_frame_offsets(function)
    remove_out_of_bounds_stores(function)
    place_operations(
        function,
        frozenset({r.R_NZCV}),
        _IntegerCSE(),
        merge_arguments=True,
        long_latency=_long_latency,
        constant_cost=_constant_cost,
        am=am,
    )


def _constant_cost(operation: Operation) -> int:
    """A wide integer takes two to four instructions, anything else one."""
    if operation.name in MOVimm:
        return move_immediate_length(operation)
    return 1


def share_aarch64_literals(function: MIFunction) -> None:
    """Share a pool read in one scheduled block up to the next FP clobber.

    Placement can share the ADRP but cannot tell which readers of the
    load will run before a call. Stop at FP clobbers, including inline
    assembly, but let calls preserving the FP bank pass. Only read private
    pool entries with no ordering or live state result.
    """
    if not function.constant_pool:
        return
    names = {
        entry.name
        for entry in function.constant_pool
        if isinstance(entry, GlobalVariable)
    }
    for block in function:
        loads: dict[Hashable, Operation] = {}
        for op in list(block):
            if op.has_trait(MI_CLOBBERS) and clobbered_register_units(op) & r.FP_UNITS:
                loads.clear()
            elif op.name in (I_LDRQui, I_LDRDui, I_LDRSui):
                ref = cast(Displacement, op.properties).offset
                if (
                    isinstance(ref, PageReference)
                    and ref.private
                    and ref.symbol in names
                    and not op.props(MemoryProperties).volatile
                    and is_arbitrary(op.operands[-1].value)
                    and not op.results[1].uses
                ):
                    key = op.name, op.operands[0].value, ref
                    previous = loads.setdefault(key, op)
                    if previous is not op:
                        replace_operation_with(op, previous)
