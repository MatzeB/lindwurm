"""Branch and select on the parts of a logical and/or in generic MIR.

`R_SELECT_CONDITION_CHAIN`, a rewrite rule, rewrites `select (and c1, c2),
x, y` into `select c1, (select c2, x, y), y`, and `select (or c1, c2), x, y`
into `select c1, x, (select c2, x, y)`: a chain of conditional moves instead of
materializing both conditions and combining them (DAGCombiner's
normalization to select sequences). `split_branch_conditions()` gives a
branch on such a condition one branch per part, in new blocks, the way
SelectionDAGBuilder::FindMergedConditions() does, where a target's policy
does not keep the parts together. Both accept `and`/`or` of `i1` and their
logical forms, `select a, b, false` and `select a, true, b`. Run on
unscheduled generic MIR before ABI materialization and legalization. The
algorithm, what LLVM does and what is left are in doc/isel.md.
"""

from __future__ import annotations

from collections.abc import Callable
from dataclasses import dataclass

from analysis.branch_probability import (
    HOT_PROBABILITY,
    probabilities_from_masses,
)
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
from ir.mutate import invalidate_operation, set_edge_source
from isel.generic_build import build, build_value
from isel.generic_ops import (
    BranchProperties,
    CompareProperties,
    SelectProperties,
    piece_properties,
)
from isel.rewrite import RewriteContext, RewriteRule
from isel.rewrite_utils import move_operation
from llvm_ir.constants import ConstantPointerNull
from llvm_ir.instructions import Predicate
from llvm_ir.types import IntegerType, PointerType, typ_double, typ_float, typ_void
from mir.mifunction import (
    MIFunction,
    get_value_name,
    has_profiled_probabilities,
    set_successor_probabilities,
    set_value_name,
    successor_probabilities,
)
from mir.mioperation import MIOperationProperties
from mir.mistate import type_state

from . import generic_ops as ops
from . import matchers as g

_I1 = IntegerType(1)

# Definitions that are not instructions in LLVM terms: constants and globals,
# which transfer puts in the entry block.
_CONSTANTS = (
    ops.I_IConst,
    ops.I_FConst,
    ops.I_Constant,
    ops.I_Global,
    ops.I_ThreadLocal,
    ops.I_UndefValue,
    ops.I_PoisonValue,
)


def logical_parts(value: Value) -> tuple[bool, Value, Value] | None:
    """Whether `value` is an `i1` and (True) or or (False), bitwise or logical
    (LLVM's m_LogicalAnd/m_LogicalOr), with its two parts; or None."""
    if not isinstance(value.owner, Operation) or g.value_type(value) != _I1:
        return None
    operation = value.owner
    if operation.name in (ops.I_And, ops.I_Or):
        first, second = g.data_inputs(operation)
        return operation.name is ops.I_And, first, second
    if operation.name is ops.I_Select:
        condition, true_value, false_value = g.data_inputs(operation)
        if g.value_type(condition) != _I1:
            return None
        if g.int_constant(false_value) == 0:
            return True, condition, true_value
        if g.int_constant(true_value) in (1, -1):
            return False, condition, false_value
    return None


def _single_use(value: Value) -> bool:
    return len(value.uses) == 1


def _split_select_hints(outer: Operation, inner: Operation, is_and: bool) -> None:
    """Give the selects of a split and/or their shares of what the original
    knew of its condition, as the branches of a split condition get theirs:
    `outer` selects on the first part, `inner` on the second."""
    properties = outer.props(ops.SelectProperties)
    hints = inner.props(ops.SelectProperties)
    hints.flags = properties.flags
    hints.unpredictable = properties.unpredictable
    probabilities = properties.probabilities
    if probabilities is None or len(probabilities) != 2:
        properties.probabilities = None
        properties.profiled = False
        return
    properties.probabilities = _part_probabilities(probabilities, is_and, 0, 2)
    hints.probabilities = _part_probabilities(probabilities, is_and, 1, 2)
    hints.profiled = properties.profiled


def _split_select(_ctx: RewriteContext, root: Operation) -> bool:
    """Turn a select of a scalar integer, pointer or floating-point value on a
    single-use and/or into a chain of selects, and so the inner selects of
    that chain whose conditions are and/or as well."""
    worklist = [root]
    changed = False
    while worklist:
        select = worklist.pop()
        typ = g.value_type(select.results[0])
        # An i1 select may itself be a logical and/or; rewriting it would only
        # produce another.
        if typ == _I1 or not (
            isinstance(typ, (IntegerType, PointerType))
            or typ in (typ_float, typ_double)
        ):
            continue
        condition, true_value, false_value = g.data_inputs(select)
        parts = logical_parts(condition)
        if parts is None or not _single_use(condition):
            continue
        is_and, first, second = parts
        inner = build(
            select.block,
            ops.I_Select,
            typ,
            (second, true_value, false_value),
            SelectProperties(),
        )
        _split_select_hints(select, inner, is_and)
        select.operands[0].set(first)
        select.operands[1 if is_and else 2].set(inner.results[0])
        invalidate_operation(g.operation(condition))
        worklist += (select, inner)
        changed = True
    return changed


# combinespec: combine.select.condition-chain (backend, target-dependent).
R_SELECT_CONDITION_CHAIN = RewriteRule(_split_select, operations=(ops.I_Select,))


@dataclass(slots=True, frozen=True)
class BranchSplitPolicy:
    """Whether a branch on an and/or keeps its parts together, as
    TargetLowering::getJumpConditionMergingParams() and
    SelectionDAGBuilder::shouldKeepJumpConditionsTogether() decide it.

    Only what the right-hand part needs alone counts: at most `base_cost` of
    it (`latency()` per operation) is cheaper to compute than to branch
    around. `likely_bias` adds to that budget where the branch probably needs
    both parts anyway; a negative `unlikely_bias` splits wherever it probably
    needs only the first. `and_of_equalities` adds to the budget of an `and`
    of two equality tests, and `split_or_of_equalities` never keeps an `or` of
    two together: bitwise operations cannot combine them.
    """

    latency: Callable[[Operation], int]
    base_cost: int = 2
    likely_bias: int = 0
    unlikely_bias: int = -1
    and_of_equalities: int = 1
    split_or_of_equalities: bool = True


def _is_equality(value: Value) -> bool:
    return (
        g.matches(value, ops.I_ICmp)
        and g.operation(value).props(CompareProperties).pred is Predicate.EQ
    )


class _Edges:
    """Which branch edges are hot: from the block's probabilities, else from
    LLVM's structural heuristics, staying in a loop against leaving it, and
    not going where only `unreachable` follows."""

    def __init__(self, function: MIFunction) -> None:
        self.loops: LoopInfo[Block] = compute_loopinfo(
            function.entry(), predecessor_blocks, successor_blocks
        )

    def _contains(self, loop: Loop[Block], block: Block) -> bool:
        inner = self.loops.node2loop.get(block)
        while inner is not None:
            if inner is loop:
                return True
            inner = inner.parent
        return False

    def hot(self, block: Block, successor: Block, other: Block) -> bool:
        """LLVM's `isEdgeHot()`: above 80% probability. A block without
        probabilities has the structural part of LLVM's estimate."""
        probabilities = successor_probabilities(block)
        if probabilities is not None:
            share = sum(
                probability
                for edge, probability in zip(block.outs, probabilities, strict=True)
                if edge.dest is successor
            )
            return share > HOT_PROBABILITY

        def dead_end(target: Block) -> bool:
            return target.operations[-1].name is ops.I_Unreachable

        if dead_end(other) and not dead_end(successor):
            return True
        loop = self.loops.node2loop.get(block)
        return (
            loop is not None
            and loop.depth > 0
            and self._contains(loop, successor)
            and not self._contains(loop, other)
        )


def _operation_of(value: Value) -> Operation | None:
    """The instruction defining `value`, in LLVM's sense: not a constant."""
    if not isinstance(value.owner, Operation) or value.owner.name in _CONSTANTS:
        return None
    return value.owner


# What a condition depends on: operations, and block arguments, which LLVM
# would have as phis.
type _Node = Operation | Value


def _node(value: Value) -> _Node | None:
    if isinstance(value.owner, Block):
        return None if value.type is type_state else value
    return _operation_of(value)


def _inputs(node: _Node) -> list[Value]:
    if isinstance(node, Value):
        assert isinstance(node.owner, Block)
        return [edge.operands[node.number].value for edge in node.owner.ins]
    return g.data_inputs(node)


def _users(node: _Node) -> list[_Node | None]:
    """Data readers of `node`, excluding MIR-only state-chain uses.

    LLVM loads have no state result. Counting its users here would make every
    chained load look independently necessary and erase its latency cost.
    """
    uses = (
        node.uses
        if isinstance(node, Value)
        else [
            use
            for result in node.results
            if result.type is not type_state
            for use in result.uses
        ]
    )
    users: list[_Node | None] = []
    for use in uses:
        if isinstance(use, OpOperand):
            users.append(use.owner)
        elif isinstance(use, BlockEdgeOperand):
            users.append(use.owner.dest.arguments[use.number])
        else:
            users.append(None)
    return users


def _dependencies(
    value: Value,
    into: dict[_Node, None],
    known: dict[_Node, None] | None = None,
    depth: int = 0,
) -> bool:
    """Collect what `value` depends on through its data inputs, as LLVM's
    collectInstructionDeps() does through operands, phis included, leaving
    out what is in `known`; False when that goes too deep."""
    if depth >= 6:
        return False
    node = _node(value)
    if node is None or node in into or (known is not None and node in known):
        return True
    into[node] = None
    return all(
        _dependencies(operand, into, known, depth + 1) for operand in _inputs(node)
    )


def _keep_together(
    policy: BranchSplitPolicy,
    edges: _Edges,
    branch: Operation,
    is_and: bool,
    first: Value,
    second: Value,
) -> bool:
    budget = policy.base_cost
    if is_and and _is_equality(first) and _is_equality(second):
        budget += policy.and_of_equalities
    if (
        policy.split_or_of_equalities
        and not is_and
        and _is_equality(first)
        and _is_equality(second)
    ):
        return False
    block = branch.block
    taken, not_taken = (edge.dest for edge in block.outs)
    # LLVM names the successors the other way round: its "likely" means that
    # the false edge is hot.
    likely: bool | None = None
    if edges.hot(block, not_taken, taken):
        likely = True
    elif edges.hot(block, taken, not_taken):
        likely = False
    if likely is not None:
        if is_and is likely:
            budget += policy.likely_bias
        elif policy.unlikely_bias < 0:
            return False
        else:
            budget -= policy.unlikely_bias
    if budget <= 0:
        return False
    first_needs: dict[_Node, None] = {}
    _dependencies(first, first_needs)
    second_needs: dict[_Node, None] = {}
    if not _dependencies(second, second_needs, first_needs):
        return False
    condition = g.operation(branch.operands[0].value)
    # What something else needs as well costs the same either way.
    while True:
        drop = next(
            (
                node
                for node in second_needs
                if any(
                    user is not condition and user not in second_needs
                    for user in _users(node)
                )
            ),
            None,
        )
        if drop is None:
            break
        del second_needs[drop]
    cost = 0
    for node in second_needs:
        if isinstance(node, Operation):
            cost += policy.latency(node)
        if cost > budget:
            return False
    return True


def _available_part(value: Value, block: Block) -> bool:
    """A local part or a comparison whose inputs already dominate this use.

    LLVM first clones cross-block comparisons in CodeGenPrepare. Our SSA
    selector can branch directly on such a comparison and scheduling repairs
    flags locally, so do not require that preparatory clone. Other external
    computations retain the same-block restriction; shared logical subtrees
    remain opaque leaves.
    """
    if isinstance(value.owner, Block):
        function = block.parent
        return value.owner is block or (
            isinstance(function, MIFunction) and value.owner is function.entry()
        )
    operation = _operation_of(value)
    return (
        operation is None
        or operation.block is block
        or operation.name in (ops.I_ICmp, ops.I_FCmp)
    )


def _leaves(value: Value, is_and: bool, block: Block, root: bool) -> list[Value] | None:
    """The parts a tree of one kind of and/or in `block` splits into, as
    FindMergedConditions() walks it; None for a single part."""
    parts = logical_parts(value)
    if (
        parts is None
        or parts[0] is not is_and
        or g.value_block(value) is not block
        or (not root and not _single_use(value))
        or not _available_part(parts[1], block)
        or not _available_part(parts[2], block)
    ):
        return None
    result: list[Value] = []
    for part in parts[1:]:
        leaves = _leaves(part, is_and, block, root=False)
        result += [part] if leaves is None else leaves
    return result


def _comparison_operands(value: Value) -> tuple[Value, Value] | None:
    if not g.matches(value, ops.I_ICmp):
        return None
    first, second = g.data_inputs(g.operation(value))
    return first, second


def _folds(is_and: bool, first: Value, second: Value) -> bool:
    """SelectionDAGBuilder::ShouldEmitAsBranches() of two parts: comparisons
    of the same two values fold into one, and `x != null | y != null` into
    `(x | y) != 0`, as `x == null & y == null` does."""
    a = _comparison_operands(first)
    b = _comparison_operands(second)
    if a is None or b is None:
        return False
    if (a[0] is b[0] and a[1] is b[1]) or (a[0] is b[1] and a[1] is b[0]):
        return True
    predicate = g.operation(first).props(CompareProperties).pred
    if (
        predicate is not g.operation(second).props(CompareProperties).pred
        or a[1] is not b[1]
    ):
        return False
    zero = a[1]
    if g.int_constant(zero) != 0 and not isinstance(
        g.payload(zero), ConstantPointerNull
    ):
        return False
    return (is_and and predicate is Predicate.EQ) or (
        not is_and and predicate is Predicate.NE
    )


# combinespec: combine.branch.split-logical-condition (backend, target-dependent).
def split_branch_conditions(function: MIFunction, policy: BranchSplitPolicy) -> bool:
    """Give conditional branches on an and/or one branch per part where
    `policy` does not keep them together; return whether MIR changed.

    The parts branch in order, each in a block of its own after the first:
    an `and` goes to its false destination at the first false part, an `or`
    to its true destination at the first true one. A comparison only the
    and/or used, an operation of the branch's block, moves into the block
    that tests it.
    """
    edges: _Edges | None = None
    names = set(function.value_names.values())
    changed = False
    for block in list(function.blocks):
        branch = block.operations[-1] if block.operations else None
        if (
            branch is None
            or branch.name is not ops.I_Br
            or len(block.outs) != 2
            or len(g.data_inputs(branch)) != 1
        ):
            continue
        condition = g.data_inputs(branch)[0]
        parts = logical_parts(condition)
        taken, not_taken = block.outs
        if (
            parts is None
            or taken.dest is not_taken.dest
            or not _single_use(condition)
            or taken.operands[0].value is not not_taken.operands[0].value
            or branch.props(BranchProperties).unpredictable
        ):
            continue
        is_and, first, second = parts
        if (
            g.matches(first, ops.I_ExtractElement)
            and g.matches(second, ops.I_ExtractElement)
            and g.data_inputs(g.operation(first))[0]
            is g.data_inputs(g.operation(second))[0]
        ):
            continue
        if edges is None:
            edges = _Edges(function)
        if _keep_together(policy, edges, branch, is_and, first, second):
            continue
        leaves = _leaves(condition, is_and, block, root=True)
        if leaves is None:
            continue
        if len(leaves) == 2 and _folds(is_and, *leaves):
            continue
        _split(function, block, branch, is_and, leaves, names)
        changed = True
    return changed


def _part_probabilities(
    probabilities: tuple[int, ...], is_and: bool, position: int, count: int
) -> tuple[int, ...]:
    """The probabilities of the branch on part `position` of `count`, as
    SelectionDAG's FindMergedConditions() splits them: the parts share the
    edge each can leave by evenly. For an `and` of two with (pT, pF) the
    first branch goes on with pT + pF/2 and leaves with pF/2, the second
    goes on with pT and leaves with pF/2, each normalized."""
    taken, not_taken = probabilities
    last, early = (taken, not_taken) if is_and else (not_taken, taken)
    leave = early / count
    onward = last + early * (count - position - 1) / count
    masses = (onward, leave) if is_and else (leave, onward)
    return probabilities_from_masses(masses)


def _frozen(block: Block, part: Value, branch: Operation) -> Value:
    """`part`, frozen at the end of `block` (before `branch` if it is
    there) unless it is known to be defined.

    A branch on undef or poison is undefined behavior, as in LLVM IR ("Poison
    in generic MIR", doc/isel.md), and a combined condition can be defined
    where a part is not: `and undef, false` is false. A branch on that undef
    part alone would be undefined where the source branch was not, so each
    new branch tests its part frozen. Selection drops the freeze."""
    if g.known_defined(part):
        return part
    if branch.block is block:
        return build_value(
            branch.block, ops.I_Freeze, _I1, (part,), MIOperationProperties()
        )
    return build_value(
        block,
        ops.I_Freeze,
        _I1,
        (part,),
        piece_properties(ops.I_Freeze, branch),
        simplify=False,
    )


def _split(
    function: MIFunction,
    block: Block,
    branch: Operation,
    is_and: bool,
    leaves: list[Value],
    names: set[str],
) -> None:
    taken, not_taken = block.outs
    # The edge every part can leave by, and the one only the last part takes.
    early, last = (not_taken, taken) if is_and else (taken, not_taken)
    probabilities = successor_probabilities(block)
    profiled = has_profiled_probabilities(block)

    def unique(stem: str) -> str:
        name = stem
        number = 0
        while name in names:
            number += 1
            name = f"{stem}.{number}"
        names.add(name)
        return name

    tests: list[Block] = []
    for _ in leaves[1:]:
        test = Block(parent=function)
        set_value_name(test, unique(f"{get_value_name(block) or 'block'}.cond.split"))
        test.add_argument(type_state)
        tests.append(test)
    # The and/or tree goes; its parts are what the branches test.
    condition = branch.operands[0].value
    branch.operands[0].set(_frozen(block, leaves[0], branch))
    tree = [g.operation(condition)]
    index = 0
    while index < len(tree):
        node = tree[index]
        index += 1
        for value in g.data_inputs(node):
            if (
                value not in leaves
                and isinstance(value.owner, Operation)
                and value.owner not in tree
                and logical_parts(value) is not None
            ):
                tree.append(value.owner)
    for node in tree:
        if all(not result.uses for result in node.results):
            invalidate_operation(node)
    state = early.operands[0].value
    # Only the last test can take `last`.
    set_edge_source(last, tests[-1])
    last.operands[0].set(tests[-1].arguments[0])
    sources = [block, *tests]
    for position, (source, leaf) in enumerate(zip(sources, leaves, strict=True)):
        if source is not block:
            operation = _operation_of(leaf)
            if (
                operation is not None
                and operation.block is block
                and operation.name in (ops.I_ICmp, ops.I_FCmp)
                and all(not result.uses for result in operation.results)
            ):
                move_operation(operation, source)
            build(
                source,
                ops.I_Br,
                typ_void,
                (_frozen(source, leaf, branch),),
                piece_properties(ops.I_Br, branch),
            )
        source_state = state if source is block else source.arguments[0]
        if position < len(tests):
            onward: BlockEdge = source.add_successor(tests[position], (source_state,))
        else:
            onward = last
        if source is block:
            leave = early
        else:
            leave = source.add_successor(
                early.dest,
                (source_state, *(operand.value for operand in early.operands[1:])),
            )
        source.outs[:] = [onward, leave] if is_and else [leave, onward]
        if probabilities is not None:
            set_successor_probabilities(
                source,
                _part_probabilities(probabilities, is_and, position, len(leaves)),
                profiled,
            )
    position = function.blocks.index(block) + 1
    function.blocks[position:position] = tests
