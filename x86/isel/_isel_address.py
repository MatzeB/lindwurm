"""Match x86 base + index * scale + displacement expressions without rewriting IR.

Arithmetic LEAs and memory operands use the same matcher. Each accepted step
opens one generic MIR expression while keeping a representable address; a step which
would need another register or an unencodable displacement leaves that value
to be computed separately. Matching is bounded and does not reassociate the
MIR or transfer its overflow flags to different operations. Selected symbolic
stack addresses are also recognized when generic users or ABI copies form
their addresses, without introducing register dependencies.
"""

from __future__ import annotations

from collections import deque
from dataclasses import dataclass, replace

from graph.loops import Loop, LoopInfo, compute_loopinfo
from ir.ir import (
    Block,
    BlockEdge,
    BlockEdgeOperand,
    Operation,
    OpOperand,
    Value,
    predecessor_blocks,
    successor_blocks,
)
from isel import generic_ops
from isel import matchers as g
from isel.address_uses import call_address_operand
from isel.address_uses import only_addressed as _only_addressed
from isel.generic_analysis.loop_values import is_tested_carried_add
from isel.generic_ext_ops import I_PtrAdd
from isel.generic_ops import LegalizedScalarType
from llvm_ir.data_layout import DataLayout
from llvm_ir.globals import GlobalValue
from llvm_ir.instructions import FLAG_DISJOINT
from llvm_ir.types import IntegerType, PointerType
from mir.branch_probability import successor_weights
from mir.mifunction import MIFunction
from mir.mioperation import IS_CALL
from mir.mistack import StackObject
from mir.mistate import StateType
from mir.symbol import SymbolName
from x86 import generic_ops as xg

from ..gen.instructions import I_LEA64r, LEA64rProperties
from ..generic_ops import I_ThreadPointer, I_TLSOffset
from ..operands import (
    SEGMENT_ADDRESS_SPACES,
    ConstantAddress,
    RelocationType,
    Segment,
)
from ._isel_tls import OFFSET_RELOCATIONS


@dataclass(slots=True)
class AddressMatch:
    address: ConstantAddress | None
    base: Value | None
    index: Value | None
    scale: int  # log2 of the index multiplier
    segment: Segment | None = None


def selected_stack_address(value: Value, offset: int = 0) -> ConstantAddress | None:
    """A selected frame-object address plus an encodable displacement.

    Incoming byval arguments and selected allocas already have stack-object
    LEAs when their generic users are selected. Keep their symbolic frame
    reference instead of introducing a register dependency. Frame layout
    chooses RSP or the maintained frame pointer; arbitrary register-based
    LEAs, truncated addresses and segments do not qualify.
    """
    operation = value.owner
    if not isinstance(operation, Operation) or operation.name is not I_LEA64r:
        return None
    properties = operation.props(LEA64rProperties).src
    address = properties.address
    if (
        properties.base >= 0
        or properties.index >= 0
        or properties.segment is not None
        or address is None
        or address.relocation is not RelocationType.STACK_ADDRESS
        or not isinstance(address.symbol_or_stackaddress, StackObject)
        or not -(1 << 31) <= address.offset + offset < 1 << 31
    ):
        return None
    return replace(address, offset=address.offset + offset)


def _must_materialize(
    definition: Block, blocks: set[Block], edges: set[BlockEdge]
) -> bool:
    """Whether every path from the definition requires its register value.

    Materializing operations and edges collectively post-dominate the
    definition. A path returning to that definition must not count a use of
    the next iteration's value. Uncovered exits, cycles and large searches
    conservatively leave the address foldable.
    """
    pending = [(definition, False)]
    active: set[Block] = set()
    complete: set[Block] = set()
    while pending:
        block, closing = pending.pop()
        if block in complete:
            continue
        if closing:
            active.remove(block)
            complete.add(block)
            continue
        if block in active or len(active) + len(complete) >= 64:
            return False
        if block in blocks:
            complete.add(block)
            continue
        if not block.outs:
            return False
        active.add(block)
        pending.append((block, True))
        for edge in block.outs:
            if edge in edges:
                continue
            if edge.dest is definition:
                return False
            pending.append((edge.dest, False))
    return True


def protected_addresses(function: MIFunction) -> frozenset[Value]:
    """Mark materialized pointer sums and reused scalar carried updates.

    Start with libfirm's distinction between address consumers and consumers
    that materialize a computation. Require those register uses to cover all
    paths from the definition: a cold call must not force a LEA onto a hot
    path that only loads through the address. Multiple branch arms may cover
    the paths together, and edge uses count only on their particular edge.
    A constant add of a direct scalar carried update retains that update:
    unfolding it would undo the sharing generic rewriting kept for the
    backedge, keeping the old argument live alongside its successor.
    """
    protected: set[Value] = set()
    for block in function.blocks:
        for operation in block.operations:
            if operation.name is generic_ops.I_Add:
                left, right = g.data_inputs(operation)
                if g.int_constant(right) is None:
                    left, right = right, left
                if g.int_constant(right) is not None and is_tested_carried_add(left):
                    # Preserve the next+c form retained by generic rewriting.
                    # Its backedge already needs next in a register; unfolding
                    # it into this LEA would overlap old and next again.
                    protected.add(left)
                continue
            if operation.name is not I_PtrAdd:
                continue
            value = g.result_value(operation)
            materializing_blocks: set[Block] = set()
            materializing_edges: set[BlockEdge] = set()
            for use in value.uses:
                if isinstance(use, BlockEdgeOperand):
                    materializing_edges.add(use.owner)
                elif isinstance(use, OpOperand):
                    user = use.owner
                    if user.name is I_PtrAdd:
                        continue
                    if (
                        (user.name is generic_ops.I_Load and use.number == 0)
                        or (user.name is generic_ops.I_Store and use.number == 1)
                        or call_address_operand(user) == use.number
                    ):
                        continue
                    materializing_blocks.add(user.block)
            if (materializing_blocks or materializing_edges) and _must_materialize(
                block, materializing_blocks, materializing_edges
            ):
                protected.add(value)
    return frozenset(protected)


# An edge into a block is cold below this share of its source's successors.
_COLD_EDGE = 1 / 16
# The values a search for a latency-critical use visits at most.
_CRITICAL_SEARCH_LIMIT = 64


def latency_address_folds(
    function: MIFunction, *, protected: frozenset[Value] = frozenset()
) -> dict[Operation, frozenset[Value]]:
    """The loads that take shared pointer sums of their block into their
    address, by the sums: `here = base + 4 * index` feeds both a load in a
    loop and a register use, such as a block argument. A load through the
    LEA of the sum waits for it; folding the sum takes it off the load's
    path, and the LEA stays for the register uses, as LLVM's block-local
    selection does. That pays only where the load's latency matters, so the
    load must be in a loop, its block not cold, and its result must reach
    the block's branch or a value the loop carries. The sum's register uses
    must be on edges or in other blocks; one of its inputs must vary in the
    loop and one stay live anyway, and none may be a carried value the sum
    replaces, so that folding keeps at most one more register live, and
    that only within the block. Stores never take part: nothing
    waits for their address. See doc/x86_isel.md, "Addresses".
    """
    loops: LoopInfo[Block] | None = None
    result: dict[Operation, frozenset[Value]] = {}
    for block in function.blocks:
        for operation in block.operations:
            if operation.name is not generic_ops.I_Load:
                continue
            candidates = _shared_sums(operation.operands[0].value, block)
            if not candidates:
                continue
            if loops is None:
                loops = compute_loopinfo(
                    function.entry(), predecessor_blocks, successor_blocks
                )
            loop = loops.node2loop.get(block)
            if loop is None or loop.depth == 0:
                continue
            sums = frozenset(
                value
                for value in candidates
                if (value in protected or len(value.uses) > 1)
                and _registers_elsewhere(value, operation)
                and _inputs_stay_local(value, loop, loops)
            )
            if (
                sums
                and not _cold(block, loops, function)
                and _feeds_critical_use(g.result_value(operation), block, loop, loops)
            ):
                result[operation] = sums
    return result


def _shared_sums(pointer: Value, block: Block) -> list[Value]:
    """The sums with a variable offset that the address `pointer` is made
    of in `block`: the pointer itself or the base it adds constants to."""
    sums: list[Value] = []
    for _ in range(8):
        operation = g.defining_op(pointer)
        if operation is None or operation.name is not I_PtrAdd:
            break
        base, offset = g.data_inputs(operation)
        if g.int_constant(offset) is None:
            if operation.block is block:
                sums.append(pointer)
            break
        pointer = base
    return sums


def select_compares_load(select: Operation, load: Operation) -> bool:
    """Whether the select tests a direct integer comparison of the load."""
    if (
        select.name is not generic_ops.I_Select
        or select.props(generic_ops.SelectProperties).unpredictable
    ):
        return False
    condition = g.defining_op(select.operands[0].value)
    return (
        condition is not None
        and condition.name is generic_ops.I_ICmp
        and g.result_value(load) in g.data_inputs(condition)
    )


def _registers_elsewhere(value: Value, load: Operation) -> bool:
    """Whether the pointer `value` is needed in a register only
    on its edges and in other blocks: there the LEA can run beside the
    loads. A register use in the block, such as a stored or compared
    pointer, would turn an in-place ADD into a LEA and a copy. A select
    controlled by this load's comparison can use an edge-local LEA when
    CMOV conversion splits the block."""
    block = load.block
    for use in value.uses:
        if not isinstance(use, OpOperand) or use.owner.block is not block:
            continue
        user = use.owner
        if (
            (user.name is generic_ops.I_Load and use.number == 0)
            or (user.name is generic_ops.I_Store and use.number == 1)
            or call_address_operand(user) == use.number
        ):
            continue
        if use.number in (1, 2) and select_compares_load(user, load):
            continue
        if not (
            user.name is I_PtrAdd
            and use.number == 0
            and g.int_constant(user.operands[1].value) is not None
            and _registers_elsewhere(g.result_value(user), load)
        ):
            return False
    return True


def selected_displacement_base(
    operation: Operation, latency_folds: dict[Operation, frozenset[Value]]
) -> frozenset[Value]:
    """Open the base of a conditional pointer advance already folded into
    its comparison. Independent LEAs let CMOV conversion sink each address
    into the arm that needs it."""
    base, offset = g.data_inputs(operation)
    if not latency_folds or g.int_constant(offset) is None:
        return frozenset()
    result = g.result_value(operation)
    for use in base.uses:
        if not isinstance(use, OpOperand):
            continue
        sums = latency_folds.get(use.owner)
        if sums is None or base not in sums:
            continue
        if result.uses and all(
            isinstance(reader, OpOperand)
            and reader.owner.block is operation.block
            and reader.number in (1, 2)
            and select_compares_load(reader.owner, use.owner)
            for reader in result.uses
        ):
            return frozenset((base,))
    return frozenset()


def _in_loop(block: Block, loop: Loop[Block], loops: LoopInfo[Block]) -> bool:
    current: Loop[Block] | None = loops.node2loop.get(block)
    while current is not None and current.depth >= loop.depth:
        if current is loop:
            return True
        current = current.parent
    return False


def _inputs_stay_local(value: Value, loop: Loop[Block], loops: LoopInfo[Block]) -> bool:
    """Whether folding the sum `value` keeps at most one more register live,
    and that only up to the loads: one input varies in `loop`, one stays
    live anyway, invariant in the loop or read elsewhere, and none is
    replaced by the sum. A sum of invariants belongs before the loop, in
    one register; folding it would keep both inputs live across the loop.
    Two inputs that die at the sum would both live on; in zlib's
    second-level lookup that cost two copies and the gain (strategies 0.7%
    slower). A carried pointer that the sum advances in place, as
    `p = p + 8 * i` passed back to the header argument `p` came from, dies
    at the sum whatever its other uses; folding would make the allocator
    keep both, as in stepanov's `deque_test`, which spilled. The index is
    looked at through the scaling the address absorbs."""
    operation = g.defining_op(value)
    assert operation is not None
    inputs = list(g.data_inputs(operation))
    scaling = g.defining_op(inputs[1])
    if (
        scaling is not None
        and scaling.name in (generic_ops.I_Shl, generic_ops.I_Mul)
        and len(inputs[1].uses) == 1
    ):
        lhs, rhs = g.data_inputs(scaling)
        if g.int_constant(lhs) is not None:
            lhs = rhs
        inputs[1] = lhs
    varying = [
        input_value
        for input_value in inputs
        if g.int_constant(input_value) is None
        and _in_loop(g.value_block(input_value), loop, loops)
    ]
    if not varying or not any(
        g.int_constant(input_value) is None
        and (input_value not in varying or len(input_value.uses) > 1)
        for input_value in inputs
    ):
        return False
    carried = {
        input_value for input_value in varying if g.defining_op(input_value) is None
    }
    return not carried or not _passes_to(value, carried, loop, loops)


def _passes_to(
    value: Value, arguments: set[Value], loop: Loop[Block], loops: LoopInfo[Block]
) -> bool:
    """Whether `value` is passed on, through edges and block arguments of
    `loop` alone, to one of the block `arguments`."""
    pending = [value]
    visited = {value}
    while pending:
        current = pending.pop()
        for use in current.uses:
            if not isinstance(use, BlockEdgeOperand):
                continue
            dest = use.owner.dest
            argument = dest.arguments[use.number]
            if argument in arguments:
                return True
            if argument in visited or not _in_loop(dest, loop, loops):
                continue
            if len(visited) >= _CRITICAL_SEARCH_LIMIT:
                return True
            visited.add(argument)
            pending.append(argument)
    return False


def _cold(block: Block, loops: LoopInfo[Block], function: MIFunction) -> bool:
    """Whether every edge into `block` is a rare one of its source's: a
    local estimate, profile-aware, that needs no frequency solve."""
    exit_block = function.exit()
    for edge in block.ins:
        source = edge.source
        outs = source.outs
        if len(outs) < 2:
            return False
        weights = successor_weights(loops, source, exit_block)
        share = sum(
            weight
            for weight, out in zip(weights, outs, strict=True)
            if out.dest is block
        ) / sum(weights)
        if share >= _COLD_EDGE:
            return False
    return bool(block.ins)


def _feeds_critical_use(
    value: Value, block: Block, loop: Loop[Block], loops: LoopInfo[Block]
) -> bool:
    """Whether `value` reaches the conditional branch of `block` through its
    data operations, or a block argument of a header of a loop around
    `block` through those of the loop: the loaded value then delays the
    branch's resolution or the next iteration. Calls end the search."""
    headers: set[Block] = set()
    current: Loop[Block] | None = loop
    while current is not None and current.depth > 0:
        header = current.members[0]
        assert isinstance(header, Block)
        headers.add(header)
        current = current.parent
    terminator = block.terminator()
    # Breadth first: the nearest uses decide before the limit does.
    pending = deque([value])
    visited: set[Value] = {value}
    while pending:
        current_value = pending.popleft()
        for use in current_value.uses:
            if isinstance(use, BlockEdgeOperand):
                dest = use.owner.dest
                if dest in headers:
                    return True
                argument = dest.arguments[use.number]
                if argument not in visited and _in_loop(dest, loop, loops):
                    if len(visited) >= _CRITICAL_SEARCH_LIMIT:
                        return False
                    visited.add(argument)
                    pending.append(argument)
                continue
            assert isinstance(use, OpOperand)
            user = use.owner
            if user is terminator:
                if len(block.outs) > 1:
                    return True
                continue
            if user.block is not block and not _in_loop(user.block, loop, loops):
                continue
            if user.has_trait(IS_CALL):
                continue
            for result in user.results:
                if result in visited or isinstance(result.type, StateType):
                    continue
                if len(visited) >= _CRITICAL_SEARCH_LIMIT:
                    return False
                visited.add(result)
                pending.append(result)
    return False


def _signed(value: int, bits: int) -> int:
    value &= (1 << bits) - 1
    return value - (1 << bits) if value >= 1 << (bits - 1) else value


def sub_has_comparison(sub: Operation) -> bool:
    """Keep SUB when CSE can share its flags with a local input comparison.

    This is independent of selection order and constant interning. Comparisons
    of the arithmetic result are intentionally outside this match: sharing
    those flags requires additional predicate and overflow reasoning.
    """
    lhs, rhs = g.data_inputs(sub)
    for use in lhs.uses:
        if not isinstance(use, OpOperand):
            continue
        comparison = use.owner
        if (
            comparison.name is not generic_ops.I_ICmp
            or g.value_block(comparison) is not g.value_block(sub)
            or (not g.data_uses(comparison))
        ):
            continue
        compare_lhs, compare_rhs = g.data_inputs(comparison)
        if compare_lhs is not lhs:
            continue
        if compare_rhs is rhs:
            return True
        if g.int_constant(rhs) is not None and g.int_constant(compare_rhs) is not None:
            assert isinstance(g.value_type(rhs), IntegerType)
            if _signed(
                g.operation(rhs).props(generic_ops.IConstProperties).value,
                g.integer_bits(rhs),
            ) == _signed(
                g.operation(compare_rhs).props(generic_ops.IConstProperties).value,
                g.integer_bits(rhs),
            ):
                return True
    return False


def _addressed_or_offset_locally(value: Value) -> bool:
    """Whether every use of the pointer `value` is in its block and either
    addresses memory or adds a constant to it, such as the probe of a binary
    search and the pointer past it, `p + 4 * i` and `p + 4 * i + 4`. Each use
    then takes the whole sum as its address, as LLVM's matcher does: the
    load folds `(p,i,4)` and the other pointer is `lea 4(p,i,4)`, where a
    register for the sum would cost a LEA and keep the load out of the
    instruction that reads it. The inputs stay live up to the last use, so
    uses in other blocks keep the sum in a register."""
    block = g.value_block(value)
    for use in value.uses:
        if not isinstance(use, OpOperand) or use.owner.block is not block:
            return False
        user = use.owner
        if (
            (user.name is generic_ops.I_Load and use.number == 0)
            or (user.name is generic_ops.I_Store and use.number == 1)
            or call_address_operand(user) == use.number
        ):
            continue
        if not (
            user.name is I_PtrAdd
            and use.number == 0
            and g.int_constant(user.operands[1].value) is not None
        ):
            return False
    return bool(value.uses)


def _single_local_use(value: Value) -> bool:
    if len(value.uses) != 1:
        return False
    use = value.uses[0]
    return isinstance(use, OpOperand) and use.owner.block is g.value_block(value)


def _scales_addresses(operation: Operation) -> bool:
    """Whether `operation` scales an index by 2, 4 or 8, as a `shl` or a
    `mul` (the stride GEP lowering multiplies by), and every use is the
    offset of a pointer in its block that only addresses memory. Every such
    address folds the scaling, so it needs no register; LLVM's matcher folds
    a shift into the scale whatever its uses. A use as data, or in another
    block, keeps the scaling a value of its own: folding it there too would
    keep the index live alongside it. So would an address that cannot take
    it, so other factors, which no index alone encodes, are left out."""
    if operation.name not in (generic_ops.I_Shl, generic_ops.I_Mul):
        return False
    lhs, rhs = g.data_inputs(operation)
    if operation.name is generic_ops.I_Mul and g.int_constant(lhs) is not None:
        lhs, rhs = rhs, lhs
    amount = g.int_constant(rhs)
    if amount is None or g.int_constant(lhs) is not None:
        return False
    if amount not in ((1, 2, 3) if operation.name is generic_ops.I_Shl else (2, 4, 8)):
        return False
    value = g.result_value(operation)
    block = g.value_block(value)
    for use in value.uses:
        if not isinstance(use, OpOperand):
            return False
        user = use.owner
        if (
            user.name is not I_PtrAdd
            or use.number != 1
            or user.block is not block
            or not _only_addressed(g.result_value(user))
        ):
            return False
    return bool(value.uses)


def _expand_multiple(
    value: Value, factor: int, scale: int
) -> tuple[list[tuple[Value, int]], int] | None:
    """`value * factor` as address terms: a power of two is a scale, and one
    more than that is the same register as base and scaled index."""
    if factor <= 0:
        return None
    if factor & (factor - 1) == 0:
        return [(value, scale + factor.bit_length() - 1)], 0
    rest = factor - 1
    if rest & (rest - 1) == 0:
        return [(value, scale), (value, scale + rest.bit_length() - 1)], 0
    return None


def _disjoint_or(operation: Operation) -> bool:
    """An `or disjoint` adds: its operands have no set bit in common."""
    return operation.name is generic_ops.I_Or and bool(
        operation.props(generic_ops.BinOpProperties).flags & FLAG_DISJOINT
    )


def _promoted_integer(value: Value, bits: int) -> bool:
    """Whether `value` is a narrower integer that legalization computes in a
    `bits`-wide carrier (doc/isel.md): an `i8` sum is a 32-bit sum whose
    low 8 bits are the value, so a LEA64_32r may compute it, and the terms
    it is made of expand as 32-bit ones. Their low bits depend on the low
    bits of the terms alone."""
    value_type = value.type
    return (
        bits == 32
        and isinstance(value_type, LegalizedScalarType)
        and value_type.carrier_bits == bits
        and isinstance(value_type.source_type, IntegerType)
        and value_type.source_type.bits < bits
    )


def _expand(
    value: Value,
    scale: int,
    bits: int,
    data_layout: DataLayout,
    *,
    force: bool,
    block: Block,
    protected: frozenset[Value],
    open_shared: frozenset[Value],
) -> tuple[list[tuple[Value, int]], int] | None:
    """Return replacement terms and a displacement, or keep this value intact."""
    value_type = g.value_type(value)
    if not (
        (isinstance(value_type, IntegerType) and value_type.bits == bits)
        or (isinstance(value_type, PointerType) and bits == 64)
        or _promoted_integer(value, bits)
    ):
        return None

    operation = g.defining_op(value)
    if operation is None:
        return None
    if not force and value in protected and value not in open_shared:
        return None

    if operation.name in (generic_ops.I_IntToPtr, generic_ops.I_PtrToInt):
        source = g.input_value(value, 0)
        source_type = g.value_type(source)
        # Only transparent, equal-width casts can disappear. In particular,
        # (i32 arithmetic) -> pointer must wrap before zero extension.
        if bits == 64 and (
            isinstance(source_type, PointerType)
            or (isinstance(source_type, IntegerType) and source_type.bits == 64)
        ):
            return [(source, scale)], 0
        return None

    if operation.name is I_PtrAdd:
        if (
            not (force or _single_local_use(value) or value in open_shared)
            and g.int_constant(g.input_value(value, 1)) is None
            and not _only_addressed(value)
            and not _addressed_or_offset_locally(value)
        ):
            return None
        assert isinstance(value_type, PointerType)
        base, offset = g.data_inputs(operation)
        space = value_type.address_space_id
        if (
            (space != 0 and space not in SEGMENT_ADDRESS_SPACES)
            or data_layout.index_size_bits(space) != 64
            or (not isinstance(g.value_type(offset), IntegerType))
            or (g.integer_bits(offset) != 64)
        ):
            raise ValueError(
                "X86 PtrAdd requires address space zero or a segment's, "
                "and 64-bit indices"
            )
        return [(base, scale), (offset, scale)], 0

    if operation.name in (generic_ops.I_Add, generic_ops.I_Sub) or _disjoint_or(
        operation
    ):
        lhs, rhs = g.data_inputs(operation)
        # A constant displacement does not consume another address register.
        # Bypass it even when other users still need the computed sum, just
        # for local integer expressions. Keep shared integer expansion local: carrying
        # the original index into another block can extend its lifetime
        # alongside the sum and prevent register coalescing.
        constant_rhs = g.int_constant(rhs) is not None
        constant_lhs = g.int_constant(lhs) is not None
        if not (
            force
            or _single_local_use(value)
            or (
                operation.block is block
                and (
                    constant_rhs
                    or (operation.name is not generic_ops.I_Sub and constant_lhs)
                )
            )
        ):
            return None
        # Keep an arithmetic operation which can consume a load directly.
        if g.matches(rhs, generic_ops.I_Load) and len(g.data_uses(rhs)) == 1:
            return None
        if operation.name is not generic_ops.I_Sub:
            return [(lhs, scale), (rhs, scale)], 0
        if g.int_constant(rhs) is not None and (not sub_has_comparison(operation)):
            return (
                [(lhs, scale)],
                -_signed(
                    g.operation(rhs).props(generic_ops.IConstProperties).value, bits
                )
                * (1 << scale),
            )
    elif not (force or _single_local_use(value) or _scales_addresses(operation)):
        return None
    elif operation.name is generic_ops.I_Shl:
        lhs, rhs = g.data_inputs(operation)
        if (
            g.int_constant(rhs) is not None
            and 0 <= g.operation(rhs).props(generic_ops.IConstProperties).value < bits
        ):
            return (
                [
                    (
                        lhs,
                        scale
                        + g.operation(rhs).props(generic_ops.IConstProperties).value,
                    )
                ],
                0,
            )
    elif operation.name is generic_ops.I_Mul:
        lhs, rhs = g.data_inputs(operation)
        if g.int_constant(lhs) is not None:
            lhs, rhs = rhs, lhs
        if g.int_constant(rhs) is not None and (g.int_constant(lhs) is None):
            return _expand_multiple(
                lhs, g.operation(rhs).props(generic_ops.IConstProperties).value, scale
            )
    return None


def _normalize_terms(
    terms: list[tuple[Value, int]], offset: int, bits: int
) -> tuple[list[tuple[Value, int]], int]:
    """Collect constants when their sum fits; otherwise leave them as registers."""
    registers: list[tuple[Value, int]] = []
    total = offset
    for value, scale in terms:
        constant = g.int_constant(value)
        if constant is not None:
            total += constant * (1 << scale)
        else:
            registers.append((value, scale))
    total = _signed(total, bits)
    if -(1 << 31) <= total < 1 << 31:
        return registers, total
    return terms, offset


def _tls_displacement(value: Value) -> tuple[SymbolName, RelocationType] | None:
    """A thread-local variable's offset that is a link-time constant: from
    the thread pointer (local exec) or in its module's block (local dynamic)."""
    if not g.matches(value, I_TLSOffset):
        return None
    relocation = OFFSET_RELOCATIONS.get(
        g.operation(value).props(xg.TLSOffsetProperties).model
    )
    return (
        None
        if relocation is None
        else (
            SymbolName(g.operation(value).props(xg.TLSSymbolProperties).symbol),
            relocation,
        )
    )


def _encode_terms(
    terms: list[tuple[Value, int]],
    offset: int,
    segment_allowed: bool,
    space_segment: Segment | None = None,
) -> AddressMatch | None:
    if not -(1 << 31) <= offset < 1 << 31:
        return None
    # Thread-local terms that take no register: one offset as the symbolic
    # displacement, and the thread pointer as the %fs segment, where the
    # address is that of an access rather than of a LEA. A pointer in a
    # segment's address space has that segment already.
    tls: tuple[SymbolName, RelocationType] | None = None
    segment = space_segment
    registers: list[tuple[Value, int]] = []
    for value, term_scale in terms:
        if term_scale == 0 and tls is None:
            tls = _tls_displacement(value)
            if tls is not None:
                continue
        if (
            term_scale == 0
            and segment is None
            and segment_allowed
            and g.matches(value, I_ThreadPointer)
            and g.operation(value).props(xg.ThreadPointerProperties).segment
        ):
            segment = Segment.FS
            continue
        registers.append((value, term_scale))
    terms = registers
    if len(terms) > 2 or any(scale > 3 for _, scale in terms):
        return None
    base: Value | None = None
    index: Value | None = None
    scale = 0
    for value, term_scale in terms:
        if term_scale == 0 and base is None:
            base = value
        elif index is None:
            index, scale = value, term_scale
        else:
            return None

    if base is None and index is not None and scale == 1:
        # x*2 as x+x: an index without a base needs a four byte displacement.
        base, scale = index, 0

    base_global = g.payload(base) if base is not None else None
    address = ConstantAddress(offset=offset) if offset else None
    if tls is not None:
        symbol, relocation = tls
        address = ConstantAddress(offset, relocation, symbol)
    elif (
        (segment is None or segment is space_segment)
        and base is not None
        and isinstance(base_global, GlobalValue)
        and base_global.dso_local
        and (index is None)
    ):
        # RIP-relative addressing cannot have an index. With an index (or a
        # preemptable symbol), leave the symbol to be materialized separately.
        address = ConstantAddress(
            offset=offset,
            symbol_or_stackaddress=SymbolName(base_global.name),
            relocation=RelocationType.RIPREL,
        )
        base = None
    return AddressMatch(address, base, index, scale, segment)


def match_address(
    value: Value,
    data_layout: DataLayout,
    *,
    bits: int = 64,
    fold_root: bool = False,
    protected: frozenset[Value] = frozenset(),
    open_shared: frozenset[Value] = frozenset(),
    segment: bool = True,
) -> AddressMatch:
    """Cover a local expression with an address, retaining shared intermediates.

    Memory consumers use the default: shared address calculations stay as SSA
    values. Selecting the defining LEA itself passes fold_root=True so that its
    root is opened even when the result has multiple uses. Other computations
    are only opened when they have one use in the same block, except a
    pointer plus a constant, an integer plus a constant in the address's block,
    a pointer only loads and stores use, as their address, and an index
    scaling by 2, 4 or 8 whose uses are all offsets of such pointers in its
    block. The prepass's
    protected pointers stay intact even with a constant offset: unfolding them
    would keep the old base live alongside the computed pointer and can prevent
    in-place updates. The defining LEA, or a load with a proven loop-exit
    materialization
    policy, can open that root.
    Equal-width casts can always be bypassed: they need no instruction.

    With bits=32, arithmetic and displacements wrap modulo 2**32. Full register
    address inputs are safe for LEA64_32r because only its low result bits matter.
    A memory address uses bits=64 and must not absorb that narrower arithmetic.
    Inputs and residual base/index terms are native MIR values. Opaque constant
    expressions remain values here; their selector can expand them separately.

    A thread-local offset that is a link-time constant becomes the symbolic
    displacement, and with `segment` the thread pointer becomes the %fs
    segment, and a pointer in address space 256, 257 or 258 gets %gs, %fs or
    %ss; a LEA, which ignores segments, passes segment=False.

    `open_shared` holds pointer sums a load opens whatever their other uses
    and protection, from `latency_address_folds()`.
    """
    assert isinstance(value, Value)
    assert bits in (32, 64)
    block = g.value_block(value)
    value_type = g.value_type(value)
    space_segment = (
        SEGMENT_ADDRESS_SPACES.get(value_type.address_space_id)
        if segment and isinstance(value_type, PointerType)
        else None
    )
    terms, offset = _normalize_terms([(value, 0)], 0, bits)
    result = _encode_terms(terms, offset, segment, space_segment)
    assert result is not None
    for _ in range(32):
        for index, (term, scale) in enumerate(terms):
            expanded = _expand(
                term,
                scale,
                bits,
                data_layout,
                force=fold_root and term is value,
                block=block,
                protected=protected,
                open_shared=open_shared,
            )
            if expanded is None:
                continue
            replacements, displacement = expanded
            candidate_terms, candidate_offset = _normalize_terms(
                terms[:index] + replacements + terms[index + 1 :],
                _signed(offset + displacement, bits),
                bits,
            )
            candidate = _encode_terms(
                candidate_terms, candidate_offset, segment, space_segment
            )
            if candidate is None:
                continue
            terms, offset, result = candidate_terms, candidate_offset, candidate
            break
        else:
            break
    return result
