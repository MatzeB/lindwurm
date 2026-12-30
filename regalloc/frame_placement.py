"""Choose a frame region after allocation and repair its register SSA.

Targets supply the blocks needing the frame and the ordinary callee saves.
They build the prologue and teardowns. RegisterValues joins restored and
original fixed registers on paths leaving the region.
"""

from __future__ import annotations

from collections.abc import Sequence

from graph.dominance import DominatorTree
from ir.ir import Block, BlockEdgeOperand, Operand, OpOperand, Value
from ir.mutate import remove_block_argument
from mir import analyses
from mir.mifunction import MIFunction
from mir.mioperation import ControlFlowShape, FixedRegisterResult, MIOperationName
from mir.mistate import StateType
from mir.registers import assigned_register
from passes.analysis import AnalysisManager
from regalloc.callee_saves import CalleeSave, overlaps, saved_value
from regalloc.liveness import compute_liveness


def dominated(
    function: MIFunction, dominators: DominatorTree[Block], block: Block
) -> list[Block]:
    return [
        other
        for other in function.blocks
        if dominators.is_reachable(other) and dominators.dominates(block, other)
    ]


def choose_save_point(
    function: MIFunction,
    users: Sequence[Block],
    pushes: Sequence[CalleeSave] = (),
    *,
    analysis: AnalysisManager[MIFunction] | None = None,
) -> Block | None:
    """Where to set the frame up instead of the entry, or None for the entry.

    The nearest block dominating every user of the frame, moved out of any
    loop it is in, if it runs less often than the entry: a path that needs no
    frame, such as the base case of a recursion, then does without. Every
    edge leaving the blocks it dominates towards another block has to be a
    plain jump, which critical edge splitting provides, to take the teardown.
    The block also has to be one where the `pushes` fit (`_pushes_fit()`).
    """
    entry = function.entry()
    if not users:
        return None
    if analysis is None:
        analysis = AnalysisManager(function)
    dominators = analysis.get_analysis(analyses.dominators)
    if not all(dominators.is_reachable(block) for block in users):
        return None
    save = users[0]
    for block in users[1:]:
        save = dominators.nearest_common_dominator(save, block)
    loops = analysis.get_analysis(analyses.loops)
    loop = loops.node2loop[save]
    while loop.parent is not None:
        header = loop.members[0]
        assert isinstance(header, Block)
        dominator = dominators.immediate_dominator(header)
        if dominator is None:
            return None
        save = dominator
        loop = loops.node2loop[save]
    if save is entry:
        return None
    frequencies = analysis.get_analysis(analyses.frequencies)
    if frequencies.bounded_weight(save) >= frequencies.bounded_weight(entry):
        return None
    exit_block = function.exit()
    region = dominated(function, dominators, save)
    for block in region:
        for edge in block.outs:
            dest = edge.dest
            if dest is exit_block or dominators.dominates(save, dest):
                continue
            name = block.terminator().name
            assert isinstance(name, MIOperationName)
            if (
                len(block.outs) != 1
                or name.control_flow is not ControlFlowShape.JUMP
                or not any(
                    isinstance(operand.value.type, StateType)
                    for operand in edge.operands
                )
            ):
                return None
    if pushes and not _pushes_fit(function, save, region, pushes):
        return None
    return save


def _pushes_fit(
    function: MIFunction, save: Block, region: list[Block], pushes: Sequence[CalleeSave]
) -> bool:
    """Whether each register still holds its caller's value at the top of
    `save`, where it is pushed, and whether popping it where control leaves
    the blocks `save` dominates overwrites nothing but that value, which the
    successor must receive as an edge operand for the pop to replace."""
    liveness = compute_liveness(set(), function)
    within = set(region)
    exit_block = function.exit()
    at_top = [*save.arguments, *liveness[save].live_in]
    for push in pushes:
        if saved_value(push, at_top) is None:
            return False
        for block in region:
            for edge in block.outs:
                if edge.dest in within or edge.dest is exit_block:
                    continue
                arriving = liveness[edge.dest].live_in
                for value in liveness[block].live_out:
                    if overlaps(value, push.register) and (
                        value not in push.values or value in arriving
                    ):
                        return False
    return True


class RegisterValues:
    """The SSA values of one register around a shrink-wrapped frame: the
    entry's value, `body` inside `region`, what a teardown leaves at the
    end of a block (`at_end`), and block arguments where those meet."""

    def __init__(
        self, function: MIFunction, region: set[Block], entry: Value, body: Value
    ) -> None:
        self.region = region
        register = assigned_register(entry)
        assert register is not None
        self.register = register
        self.body = body
        self.at_end: dict[Block, Value] = {}
        self.at_entry = {function.entry(): entry}

    def _known_end(self, block: Block) -> Value | None:
        restored = self.at_end.get(block)
        if restored is not None:
            return restored
        return self.body if block in self.region else self.at_entry.get(block)

    def at_end_of(self, block: Block) -> Value:
        known = self._known_end(block)
        return known if known is not None else self.at_entry_of(block)

    def at_entry_of(self, block: Block) -> Value:
        known = self.at_entry.get(block)
        if known is not None:
            return known

        # Visit predecessors in edge order. A join publishes its argument
        # before the walk follows its edges, so a backedge can read it.
        pending: list[tuple[Block, list[Value]]] = [(block, [])]
        while pending:
            current, incoming = pending[-1]
            edges = current.ins
            if len(edges) != 1 and current not in self.at_entry:
                self.at_entry[current] = current.add_argument(
                    FixedRegisterResult(self.register)
                )
            if len(incoming) < len(edges):
                source = edges[len(incoming)].source
                value = self._known_end(source)
                if value is None:
                    pending.append((source, []))
                else:
                    incoming.append(value)
                continue
            pending.pop()
            if len(edges) == 1:
                self.at_entry[current] = incoming[0]
            else:
                argument = self.at_entry[current]
                for edge, value in zip(edges, incoming, strict=True):
                    edge.add_operand(value)
                others = {value for value in incoming if value is not argument}
                if len(others) == 1:
                    # Every non-self edge brings the same value.
                    (value,) = others
                    _replace_argument(argument, value, self.at_entry)
        return self.at_entry[block]

    def rename(self, uses: Sequence[Operand]) -> None:
        """Point `uses`, which read the entry's value, to the value where
        each is."""
        for use in uses:
            if isinstance(use, BlockEdgeOperand):
                use.set(self.at_end_of(use.owner.source))
                continue
            assert isinstance(use, OpOperand)
            block = use.owner.block
            use.set(self.body if block in self.region else self.at_entry_of(block))


def _replace_argument(
    argument: Value, value: Value, at_entry: dict[Block, Value]
) -> None:
    for use in list(argument.uses):
        use.set(value)
    for block, known in at_entry.items():
        if known is argument:
            at_entry[block] = value
    remove_block_argument(argument)
