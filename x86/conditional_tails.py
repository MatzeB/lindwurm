"""Conditional tail jumps: `je handler` in place of `jne .L; jmp handler`.

A block that holds nothing but a direct tail jump needs no code of its own
where branches lead to it: they can name the callee instead.

    cmpq $first, %rsi            cmpq $first, %rsi
    jne .L1                      je first
    jmp first              ->    cmpq $second, %rsi
  .L1:                           je second
    cmpq $second, %rsi           jmpq *%rsi
    ...

`conditional_tails()` finds these blocks in the order emission uses. MIR keeps
them: which branches can name a callee depends only on the final code, and
`x86_emit_function()` and `cfi_rows()` ask when they need to know.

A block qualifies if its only instruction is TAILJMPd64. With no epilogue,
`vzeroupper` or zeroed register in front, the frame, the registers and the
unwind row are those of the branches that lead to it. Conditional branches and
jumps then name the callee. Once nothing else leads to the block, such as a
jump table, an invoke or an inline assembly, which need the address of a
block, its code is left out.

`jcc symbol` has a four-byte displacement: two of them are longer than two
short branches and one jump. In a function optimized for size a block that
several branches lead to stays (`X86Policy.shared_conditional_tails`).

See doc/x86_emit.md, "Conditional tail jumps".
"""

from __future__ import annotations

from collections.abc import Iterable
from dataclasses import dataclass, field

from ir.ir import Block, BlockEdge, Operation
from llvm_ir.target import ObjectFormat
from mir.emitted_blocks import emits_nothing, emitted_blocks
from mir.mifunction import (
    MIFunction,
    block_address,
    block_line_run,
    is_landing_pad,
)
from mir.mioperation import ControlFlowShape, MIOperationName

from .gen.instructions import I_TAILJMPd64
from .policy import X86Policy


@dataclass(slots=True)
class ConditionalTails:
    """`jumps` maps a block that holds only a tail jump to that jump, whose
    target branches name; `layout` is the emitted blocks without those that no
    code is left for. `line_runs` counts the blocks of `layout` in the line run
    that a block starts (`block_line_run()`)."""

    layout: list[Block]
    line_runs: dict[Block, int]
    jumps: dict[Block, Operation] = field(default_factory=dict)


def _tail_jump(block: Block) -> Operation | None:
    if not block.operations:
        return None
    *body, terminator = block.operations
    if (
        terminator.name is not I_TAILJMPd64
        or not all(emits_nothing(operation) for operation in body)
        or is_landing_pad(block)
    ):
        return None
    return terminator


def names_callee(operation: Operation) -> bool:
    """Whether a terminator's jumps can name a callee in place of a block."""
    name = operation.name
    return isinstance(name, MIOperationName) and name.control_flow in (
        ControlFlowShape.CONDITIONAL,
        ControlFlowShape.JUMP,
    )


def _line_runs(layout: list[Block], dropped: set[Block]) -> dict[Block, int]:
    """Layout counted the blocks of a run with the dropped ones."""
    return {
        block: sum(member not in dropped for member in layout[index : index + count])
        for index, block in enumerate(layout)
        if (count := block_line_run(block))
    }


def conditional_tails(
    function: MIFunction, kept_edges: Iterable[BlockEdge] = ()
) -> ConditionalTails:
    """The tail jumps that branches of the laid-out `function` make
    themselves. `kept_edges` hold code, so they lead to their block."""
    layout = emitted_blocks(function.blocks[:-1])
    policy = function.policy
    if (
        # Imported assembly (asm2mir) has no policy and keeps its jumps.
        not isinstance(policy, X86Policy)
        # Windows unwinding finds an epilogue by its instructions.
        or policy.object_format is ObjectFormat.COFF
    ):
        return ConditionalTails(layout, _line_runs(layout, set()))
    emitted = set(layout)
    kept = {block for edge in kept_edges for block in (edge.source, edge.dest)}
    jumps: dict[Block, Operation] = {}
    dropped: set[Block] = set()
    for block in layout:
        jump = _tail_jump(block)
        if jump is None or block is function.entry() or block in kept:
            continue
        sources = [edge.source for edge in block.ins if edge.source in emitted]
        naming = [source for source in sources if names_callee(source.terminator())]
        removable = len(naming) == len(sources) and block_address(block) is None
        if not naming or (
            not policy.shared_conditional_tails and not (removable and len(naming) == 1)
        ):
            continue
        jumps[block] = jump
        if removable:
            dropped.add(block)
    return ConditionalTails(
        [block for block in layout if block not in dropped],
        _line_runs(layout, dropped),
        jumps,
    )
