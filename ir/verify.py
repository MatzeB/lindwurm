from __future__ import annotations

from collections import Counter
from collections.abc import Callable
from contextlib import AbstractContextManager
from dataclasses import dataclass, field
from sys import stderr
from types import TracebackType

from ir.ir import (
    BLOCK,
    INVALID_BLOCK,
    INVALID_VALUE,
    TERMINATOR,
    Block,
    BlockEdge,
    BlockEdgeOperand,
    Operand,
    Operation,
    OpOperand,
    Region,
    Value,
    ValueProducer,
)
from ir.print import format_operation_name


def describe_block(block: Block) -> str:
    """Describe a block by its region position when no external name is available."""
    if block is INVALID_BLOCK:
        return "INVALID_BLOCK"
    region = block.parent
    if region is not None:
        for index, candidate in enumerate(region.blocks):
            if candidate is block:
                return f"^block{index}"
    return "<detached>"


@dataclass(slots=True)
class VerifyContext:
    errors: list[str] = field(default_factory=list)
    context: list[Callable[[], str]] = field(default_factory=list)
    block_name: Callable[[Block], str] = describe_block
    # The uses of values with many, as sets, while a caller that walks a
    # whole function and does not change it sets this to a dict for the
    # walk (`in_uses()`); None scans the use lists.
    use_sets: dict[Value, set[Operand]] | None = None

    def push_context(self, context_func: Callable[[], str]) -> None:
        self.context.append(context_func)

    def pop_context(self) -> None:
        self.context.pop()

    def error(self, message: str) -> None:
        strings = []
        for context_func in self.context:
            strings.append(context_func())
            strings.append(": ")
        strings.append(message)
        self.errors.append("".join(strings))


# Use lists up to this long are scanned rather than indexed.
_SCANNED_USES = 8


def in_uses(ctx: VerifyContext, operand: Operand, value: Value) -> bool:
    """Whether `operand` is in the use list of `value`. With `ctx.use_sets`,
    a long list becomes a set once, so that checking every use of a value
    with n uses takes O(n) rather than O(n^2)."""
    uses = value.uses
    use_sets = ctx.use_sets
    if use_sets is None or len(uses) <= _SCANNED_USES:
        return operand in uses
    members = use_sets.get(value)
    if members is None:
        members = use_sets[value] = set(uses)
    return operand in members


def describe_operation(operation: ValueProducer) -> str:
    """Short opcode description; the surrounding context supplies its location."""
    return format_operation_name(operation.name)


class _Context(AbstractContextManager[None]):
    """`ctx` with `format` describing where in the IR the checks inside are.

    A class rather than a `@contextmanager` generator: the verifier enters
    one for every operation, operand and result, and a generator costs
    several times as much. As with one, an exception leaves the context
    pushed."""

    __slots__ = ("ctx", "format")

    def __init__(self, ctx: VerifyContext, format: Callable[[], str]) -> None:
        self.ctx = ctx
        self.format = format

    def __enter__(self) -> None:
        self.ctx.push_context(self.format)

    def __exit__(
        self,
        exc_type: type[BaseException] | None,
        exc_value: BaseException | None,
        traceback: TracebackType | None,
    ) -> None:
        if exc_type is None:
            self.ctx.pop_context()


def context_func(
    ctx: VerifyContext, format: Callable[[], str]
) -> AbstractContextManager[None]:
    return _Context(ctx, format)


def context_str(ctx: VerifyContext, string: str) -> AbstractContextManager[None]:
    return context_func(ctx, lambda: string)


def context_block(ctx: VerifyContext, block: Block) -> AbstractContextManager[None]:
    return context_func(ctx, lambda: f"Block {ctx.block_name(block)}")


def context_operation(
    ctx: VerifyContext, operation: Operation
) -> AbstractContextManager[None]:
    return context_func(
        ctx, lambda: f"Operation {format_operation_name(operation.name)}"
    )


def context_op_operand(
    ctx: VerifyContext, operand: OpOperand
) -> AbstractContextManager[None]:
    return context_func(ctx, lambda: f"OpOperand {operand.number}")


def context_result(ctx: VerifyContext, result: Value) -> AbstractContextManager[None]:
    return context_func(ctx, lambda: f"Result {result.number}")


def context_block_argument(
    ctx: VerifyContext, block_argument: Value
) -> AbstractContextManager[None]:
    return context_func(ctx, lambda: f"Block argument {block_argument.number}")


def context_block_in_edge(
    ctx: VerifyContext, _edge: BlockEdge, index: int
) -> AbstractContextManager[None]:
    return context_func(ctx, lambda: f"In-edge {index}")


def context_block_edge_operand(
    ctx: VerifyContext, operand: BlockEdgeOperand
) -> AbstractContextManager[None]:
    return context_func(ctx, lambda: f"BlockEdge operand {operand.number}")


def print_verify_errors(ctx: VerifyContext, heading: str) -> bool:
    if errors := ctx.errors:
        stderr.write(f"{heading}\n")
        for error in errors:
            stderr.write(f"  {error}\n")
        return True
    return False


def check_op_operand(
    ctx: VerifyContext,
    operation: Operation,
    operand: OpOperand,
    index: int,
) -> None:
    """Structural checks for one operand: type, links and numbering."""
    if not isinstance(operand, OpOperand):
        ctx.error(f"Wrong type {type(operand)} in operands list")
        return
    with context_op_operand(ctx, operand):
        owner = operand.owner
        if owner is not operation:
            ctx.error(
                f"Bad owner link; expected {describe_operation(operation)}, "
                f"got {describe_operation(owner)}"
            )
        if operand.number != index:
            ctx.error(f"Operand number {operand.number} differs from index {index}")
        value = operand.value
        if value is INVALID_VALUE or not isinstance(value, Value):
            ctx.error("operand value not assigned or invalid")
            return
        if not in_uses(ctx, operand, value):
            ctx.error("operand missing in use list")


def check_op_result(
    ctx: VerifyContext, operation: Operation, result: Value, index: int
) -> None:
    """Structural checks for one result: type, links and numbering."""
    if result is INVALID_VALUE:
        ctx.error("Invalid value in results list")
        return
    if not isinstance(result, Value):
        ctx.error(f"Wrong type {type(result)} in results list")
        return
    with context_result(ctx, result):
        owner = result.owner
        if owner is not operation:
            ctx.error(
                f"Bad owner link; expected {describe_operation(operation)}, "
                f"got {describe_operation(owner)}"
            )
        if result.number != index:
            ctx.error(f"Result number {result.number} differs from index {index}")
        for use in result.uses:
            if use.value is not result:
                ctx.error("Operand in use has wrong value")


def check_operation_structure(
    ctx: VerifyContext, block: Block, operation: Operation, is_last: bool
) -> None:
    """Everything about an operation except its operands and results.

    Block link and terminator placement. Does not push a context or walk the
    operand and result lists, so a dialect can drive those itself and
    interleave its own checks.
    """
    if operation.name is BLOCK:
        ctx.error("BLOCK opcode is reserved for block producers")
    operation_block = operation.block
    if operation_block is INVALID_BLOCK or operation_block is not block:
        ctx.error(
            f"Bad block link; expected {ctx.block_name(block)}, got "
            + (
                "INVALID_BLOCK"
                if operation_block is INVALID_BLOCK
                else ctx.block_name(operation_block)
            )
        )

    if not operation.has_trait(TERMINATOR):
        if is_last:
            ctx.error("Last instruction in block is not a terminator")
        return

    if not is_last:
        ctx.error("Terminator must be last instruction in block")


def check_operation(
    ctx: VerifyContext, block: Block, operation: Operation, is_last: bool
) -> None:
    if not isinstance(operation, Operation):
        ctx.error(f"Wrong type {type(operation)} in operations list")
        return
    with context_operation(ctx, operation):
        check_operation_structure(ctx, block, operation, is_last)
        for index, result in enumerate(operation.results):
            check_op_result(ctx, operation, result, index)
        for index, operand in enumerate(operation.operands):
            check_op_operand(ctx, operation, operand, index)


def check_block_argument(
    ctx: VerifyContext, block: Block, index: int, block_argument: Value
) -> None:
    if block_argument is INVALID_VALUE:
        ctx.error("Invalid value in arguments list")
        return
    if not isinstance(block_argument, Value):
        ctx.error(f"Wrong type {type(block_argument)} in arguments list")
        return
    with context_block_argument(ctx, block_argument):
        owner = block_argument.owner
        if owner is not block:
            owner_name = (
                ctx.block_name(owner)
                if isinstance(owner, Block)
                else describe_operation(owner)
            )
            ctx.error(
                f"Bad owner link; expected {ctx.block_name(block)}, got {owner_name}"
            )
        argument_index = block_argument.number
        if argument_index != index:
            ctx.error(f"Bad index; expected {index}, got {argument_index}")


def check_block_structure(
    ctx: VerifyContext,
    region: Region,
    block: Block,
    is_end: bool,
    *,
    check_duplicates: bool = True,
) -> bool:
    """Parent link and emptiness. False means do not descend into the block."""
    if block is INVALID_BLOCK:
        ctx.error("Invalid block in region")
        return False
    if block.name is not BLOCK:
        ctx.error("Block producer must use the BLOCK opcode")
    parent = block.parent
    if parent is not region:
        ctx.error("Block parent is not the region being checked")

    operations = block.operations
    if is_end:
        if operations:
            ctx.error("End block must be empty")
        return False
    if not operations:
        ctx.error("Block should not be empty")
        return False
    # Compared by identity; looked for only when the block has one.
    if check_duplicates and len(set(operations)) != len(operations):
        for operation, count in Counter(operations).items():
            if count > 1:
                ctx.error(
                    f"Operation {describe_operation(operation)} is listed {count} times"
                )
    return True


def check_block_in_edge(
    ctx: VerifyContext, block: Block, edge: BlockEdge, index: int
) -> None:
    with context_block_in_edge(ctx, edge, index):
        if not isinstance(edge, BlockEdge):
            ctx.error(f"Wrong type {type(edge)} expected BlockEdge")
            return
        if edge.dest is not block:
            ctx.error("has wrong destination")
            return
        if edge.source is INVALID_BLOCK or not isinstance(edge.source, Block):
            ctx.error("source is not a valid block")
        else:
            if edge.source.outs.count(edge) != 1:
                ctx.error("edge must occur exactly once in source.outs")
            if edge.source.parent is not block.parent:
                ctx.error("source is in a different region")
        if block.ins.count(edge) != 1:
            ctx.error("edge must occur exactly once in destination.ins")
        block_arguments = block.arguments
        num_arguments = len(block_arguments)
        edge_operands = edge.operands
        num_edge_operands = len(edge_operands)
        if num_edge_operands != num_arguments:
            ctx.error(
                f"operand count ({num_edge_operands}) "
                f"does not match block argument count ({num_arguments})"
            )
        for index, operand in enumerate(edge_operands):
            if not isinstance(operand, BlockEdgeOperand):
                ctx.error(f"Wrong type {type(operand)} expected BlockEdgeOperand")
                continue
            with context_block_edge_operand(ctx, operand):
                owner = operand.owner
                if owner is not edge:
                    ctx.error("Bad owner link; expected this incoming edge")
                operand_number = operand.number
                if operand_number != index:
                    ctx.error(
                        f"Bad operand number; expected {index}, got {operand_number}"
                    )
                value = operand.value
                if value is INVALID_VALUE or not isinstance(value, Value):
                    ctx.error("operand value not assigned or invalid")
                    continue
                if not in_uses(ctx, operand, value):
                    ctx.error("operand missing in use list")


def check_block_out_edge(
    ctx: VerifyContext, block: Block, edge: BlockEdge, index: int
) -> None:
    with context_str(ctx, f"Out-edge {index}"):
        if not isinstance(edge, BlockEdge):
            ctx.error(f"Wrong type {type(edge)} expected BlockEdge")
            return
        if edge.source is not block:
            ctx.error("has wrong source")
            return
        if block.outs.count(edge) != 1:
            ctx.error("edge must occur exactly once in source.outs")
        if edge.dest is INVALID_BLOCK or not isinstance(edge.dest, Block):
            ctx.error("destination is not a valid block")
            return
        if edge.dest.ins.count(edge) != 1:
            ctx.error("edge must occur exactly once in destination.ins")
        if edge.dest.parent is not block.parent:
            ctx.error("destination is in a different region")


def check_block(
    ctx: VerifyContext, region: Region, block: Block, is_end: bool = False
) -> None:
    with context_block(ctx, block):
        block_arguments = block.arguments
        for index, block_argument in enumerate(block_arguments):
            check_block_argument(ctx, block, index, block_argument)
        for index, in_edge in enumerate(block.ins):
            check_block_in_edge(ctx, block, in_edge, index)
        for index, out_edge in enumerate(block.outs):
            check_block_out_edge(ctx, block, out_edge, index)

        if not check_block_structure(ctx, region, block, is_end):
            return

        operations = block.operations
        last = operations[-1]
        for operation in operations:
            check_operation(ctx, block, operation, is_last=operation is last)
