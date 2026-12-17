"""Loop strength reduction before selection, after LLVM's LoopStrengthReduce.

The pass is being built in the stages of doc/strength_reduction.md; so far it
decides, and does not rewrite yet. For an innermost loop in simplified form
(a preheader, one latch), `plan_loop()` follows `LSRInstance`:

1. `collect_uses()` finds the users of the loop's counters, as LLVM's
   `IVUsers`: starting from the header phis, it follows users that are
   recurrences of the loop themselves, and records each other user with the
   operand it reads, in the order of that depth-first walk.
2. The exit test becomes a post-increment use where that pays, as in
   `OptimizeLoopTermCond()`, which moves the compare next to its branch.
   Uses after the loop read the incremented value too. A post-increment use
   is normalized: its expression is that of the value before the increment.
3. Each use becomes a fixup of an `LSRUse` of a kind (`UseKind`): uses whose
   expressions differ by a constant that the kind folds share one.
   Invariant values that the loop also uses elsewhere get fixups of their
   own, so that keeping them in a register counts.
4. The generators of LLVM add formulas to each use, the narrowing heuristics
   trim them when there are too many combinations, and a depth-first search
   picks one formula per use at the lowest `Cost`.

The target speaks through a `StrengthReductionPolicy`
(`llvm_transform/lsr_formula.py`). What differs from LLVM, and why, is in
doc/strength_reduction.md.
"""

from __future__ import annotations

from collections.abc import Callable
from dataclasses import dataclass, field
from fractions import Fraction
from functools import partial
from heapq import heappop, heappush

from graph.dominance import DominatorTree, compute_dominator_tree
from llvm_analysis.loops import LoopBlocks, function_loops
from llvm_analysis.poison import (
    POISON_FLAGS,
    assumed_not_poison,
    poison_sources,
    propagates_poison_of,
)
from llvm_analysis.recurrence import (
    Expression,
    Extended,
    Linear,
    LoopRecurrences,
    MinMax,
    Product,
    Quotient,
    Rec,
    Recurrences,
    Term,
    expression_values,
    poison_inputs,
    type_bits,
    wrap,
)
from llvm_ir.basic_block import BasicBlock, Instruction
from llvm_ir.constant_pool import ConstantPool
from llvm_ir.constants import Constant, ConstantFP, ConstantInt
from llvm_ir.float_format import DOUBLE, SINGLE, X87_EXTENDED, FloatFormat
from llvm_ir.float_format import FORMATS as FLOAT_FORMATS
from llvm_ir.float_format import encode as float_encode
from llvm_ir.function import Function
from llvm_ir.globals import GlobalValue
from llvm_ir.instructions import (
    FLAG_NSW,
    Add,
    And,
    AShr,
    AtomicCmpXchg,
    AtomicRMW,
    BitCast,
    Br,
    Call,
    DbgRecord,
    FAdd,
    FSub,
    GetElementPtr,
    ICmp,
    Invoke,
    LandingPad,
    Load,
    LShr,
    Mul,
    Or,
    Phi,
    Predicate,
    PtrAdd,
    PtrToInt,
    Select,
    SExt,
    Shl,
    SIToFP,
    Store,
    Sub,
    Trunc,
    UDiv,
    UIToFP,
    Xor,
    ZExt,
)
from llvm_ir.names import Namer
from llvm_ir.transform import (
    erase_instruction,
    insert_before,
    replace_all_uses_with,
    set_operand,
)
from llvm_ir.types import IntegerType, PointerType, Type
from llvm_ir.values import Value
from llvm_transform.loop_simplify import (
    enter_loop,
    form_lcssa,
    remove_trivial_phis,
    simplify_loop,
)
from llvm_transform.lsr_expand import (
    AddNode,
    ConstantNode,
    Expander,
    MulNode,
    Node,
    UnknownNode,
    contains_recurrence,
    node_of,
    recurrence_nodes,
    unknown_values,
)
from llvm_transform.lsr_formula import (
    Cost,
    Formula,
    Register,
    Registers,
    StrengthReductionPolicy,
    UseKind,
    always_foldable,
    am_completely_folded,
    am_completely_folded_range,
    i64,
    legal_use,
    linear_quotient,
    significant_bits,
)

DEBUG = False

# LLVM's `lsr-complexity-limit`.
COMPLEXITY_LIMIT = (1 << 16) - 1
# LLVM's `MaxIVUsers`.
MAX_IV_USERS = 200


# ---------------------------------------------------------------- IV users


@dataclass(slots=True)
class CounterUse:
    """`user` reads `operand`, a recurrence of the loop: LLVM's
    `IVStrideUse`."""

    user: Instruction
    operand: Instruction
    # The operand's description.
    expression: Expression
    # Whether the use reads the value after the loop's increment.
    post_increment: bool = False

    __eq__ = object.__eq__
    __hash__ = object.__hash__


def _legal_integer(bits: int) -> bool:
    return bits in (8, 16, 32, 64)


@dataclass(slots=True)
class _UserVisit:
    """An interesting value whose users `collect_uses()` is walking."""

    value: Instruction
    expression: Expression
    users: list[Instruction]
    next: int = 0


class _CounterUsers:
    """The state of `collect_uses()`, which walks the users with an explicit
    stack where `IVUsers::AddUsersIfInteresting` recurses: a long chain of
    them must not exhaust Python's stack."""

    def __init__(
        self,
        recurrences: Recurrences,
        processed: set[Instruction],
        block_positions: dict[BasicBlock, int],
    ) -> None:
        self.recurrences = recurrences
        self.blocks = recurrences.blocks
        self.processed = processed
        self.uses: list[CounterUse] = []
        self.block_positions = block_positions
        self.positions: dict[Instruction, tuple[int, int]] = {}

    def _position(self, user: Instruction) -> tuple[int, int]:
        position = self.positions.get(user)
        if position is None:
            block = user.parent
            place = self.block_positions[block]
            self.positions.update(
                (instruction, (place, index))
                for index, instruction in enumerate(block.instructions)
            )
            position = self.positions[user]
        return position

    def _enter(self, value: Instruction) -> _UserVisit | bool:
        """Mark `value` processed: True where it already was, False where it
        is no interesting value, otherwise its users to walk."""
        processed = self.processed
        if value in processed:
            return True
        processed.add(value)
        bits = type_bits(value.type)
        if bits is None:
            return False
        if isinstance(value.type, IntegerType) and not _legal_integer(bits):
            return False
        # A recurrence of the loop, plus values that vary in it: SCEV's add
        # with exactly one interesting operand.
        expression = self.recurrences.describe_any(value)
        if expression is None or expression.is_invariant():
            return False
        # LLVM's use lists put the newest use first, which for parsed IR is
        # the last in the function. Instructions that lowering added take
        # the place of what they replace.
        users: list[Instruction] = []
        for use in value.uses:
            user = use.user
            if isinstance(user, Instruction) and user not in users:
                users.append(user)
        users.sort(key=self._position, reverse=True)
        return _UserVisit(value, expression, users)

    def add_users_if_interesting(self, value: Instruction) -> None:
        entered = self._enter(value)
        if not isinstance(entered, _UserVisit):
            return
        processed = self.processed
        stack = [entered]
        while stack:
            visit = stack[-1]
            if visit.next == len(visit.users):
                stack.pop()
                if stack:
                    # An interesting user is no use.
                    stack[-1].next += 1
                continue
            user = visit.users[visit.next]
            if isinstance(user, DbgRecord) or (
                isinstance(user, Phi) and user in processed
            ):
                visit.next += 1
                continue
            if user in processed or (
                isinstance(user, Phi) and user.parent not in self.blocks
            ):
                record = True
            else:
                child = self._enter(user)
                if isinstance(child, _UserVisit):
                    stack.append(child)
                    continue
                record = not child
            if record:
                self.uses.append(CounterUse(user, visit.value, visit.expression))
            visit.next += 1


def collect_uses(
    recurrences: Recurrences,
    block_positions: dict[BasicBlock, int],
    processed: set[Instruction] | None = None,
) -> list[CounterUse]:
    """LLVM's `IVUsers` for the loop of `recurrences`. `block_positions` are
    the indices of the function's blocks; `processed` collects every
    instruction the walk looked at, users and operands."""
    if processed is None:
        processed = set()
    walk = _CounterUsers(recurrences, processed, block_positions)
    for phi in recurrences.header.instructions:
        if not isinstance(phi, Phi):
            break
        walk.add_users_if_interesting(phi)
    return walk.uses


# ---------------------------------------------------------------- IV chains

# LLVM's `MaxChains`.
MAX_CHAINS = 8


@dataclass(slots=True)
class ChainIncrement:
    """LLVM's `IVInc`: `user` reads `operand`, which is `increment` more
    than the operand of the previous link; for the head, `increment` is the
    operand's whole expression."""

    user: Instruction
    operand: Instruction
    increment: Expression


@dataclass(slots=True)
class Chain:
    """LLVM's `IVChain`: users of one counter, each computed from the one
    before by an invariant increment."""

    increments: list[ChainIncrement]
    base: object
    far_users: set[Instruction] = field(default_factory=set)
    near_users: set[Instruction] = field(default_factory=set)
    # The head's operand holding its whole expression, resolved while it is
    # still that expression -- generation runs after ordinary fixups are
    # rewritten, which may replace the head's own operand (it is itself an
    # ordinary fixup whenever it is not also the chain's sole member).
    source: Value | None = None


def _wide_operand(operand: Value) -> Value:
    """`getWideOperand`: chains look through truncation."""
    if isinstance(operand, Trunc):
        return operand.operands[0]
    return operand


# --------------------------------------------------------- LSR uses, fixups


@dataclass(slots=True)
class Fixup:
    """An operand to replace: LLVM's `LSRFixup`."""

    user: Instruction
    operand: Value
    post_increment: bool
    # Added to the formula's value.
    offset: int = 0

    __eq__ = object.__eq__
    __hash__ = object.__hash__


@dataclass(slots=True)
class LSRUse:
    kind: UseKind
    access: Type | None
    fixups: list[Fixup] = field(default_factory=list)
    min_offset: int = (1 << 63) - 1
    max_offset: int = -(1 << 63)
    all_fixups_outside_loop: bool = True
    formulae: list[Formula] = field(default_factory=list)
    # The registers of all formulae, in the order they came.
    regs: dict[Register, None] = field(default_factory=dict)
    uniquifier: set[frozenset[tuple[Register, int]]] = field(default_factory=set)

    __eq__ = object.__eq__
    __hash__ = object.__hash__

    def push_fixup(self, fixup: Fixup) -> None:
        self.fixups.append(fixup)
        self.max_offset = max(self.max_offset, fixup.offset)
        self.min_offset = min(self.min_offset, fixup.offset)

    def has_formula_with_same_regs(self, formula: Formula) -> bool:
        return formula.key() in self.uniquifier

    def not_selected_probability(self, register: Register) -> float:
        count = sum(1 for f in self.formulae if f.references(register))
        return (len(self.formulae) - count) / len(self.formulae)

    def insert_formula(self, formula: Formula) -> bool:
        assert formula.is_canonical()
        key = formula.key()
        if key in self.uniquifier:
            return False
        self.uniquifier.add(key)
        self.formulae.append(formula)
        for reg in formula.registers():
            self.regs[reg] = None
        return True

    def delete_formula(self, index: int) -> None:
        """LLVM's `DeleteFormula`: the last formula takes its place."""
        last = len(self.formulae) - 1
        if index != last:
            self.formulae[index] = self.formulae[last]
        self.formulae.pop()

    def recompute_regs(self, index: int, reg_uses: _RegUses) -> None:
        old = self.regs
        self.regs = {}
        for formula in self.formulae:
            for reg in formula.registers():
                self.regs[reg] = None
        for reg in old:
            if reg not in self.regs:
                reg_uses.drop(reg, index)


type _MergeShape = tuple[
    UseKind,
    Type | None,
    tuple[Register, ...],
    Register | None,
    GlobalValue | None,
    int,
    int,
]


def _merge_shape(use: LSRUse, formula: Formula) -> _MergeShape:
    return (
        use.kind,
        use.access,
        tuple(formula.base_regs),
        formula.scaled_reg,
        formula.base_global,
        formula.scale,
        formula.unfolded_offset,
    )


class _UnrolledUses:
    """Index live zero-offset formulas by shape and current use order."""

    def __init__(self, uses: list[LSRUse]) -> None:
        self.shapes: list[set[_MergeShape]] = []
        self.revisions = [0] * len(uses)
        self.buckets: dict[_MergeShape, list[tuple[int, int]]] = {}
        for index, use in enumerate(uses):
            shapes: set[_MergeShape] = set()
            self.shapes.append(shapes)
            if use.kind is UseKind.ICMP_ZERO:
                continue
            for formula in use.formulae:
                if formula.base_offset == 0 and formula.scale in (0, 1):
                    shape = _merge_shape(use, formula)
                    shapes.add(shape)
                    self.buckets.setdefault(shape, []).append((index, 0))

    def _first(self, shape: _MergeShape, bucket: list[tuple[int, int]]) -> int | None:
        while bucket:
            index, revision = bucket[0]
            if (
                index < len(self.shapes)
                and revision == self.revisions[index]
                and shape in self.shapes[index]
            ):
                return index
            heappop(bucket)
        return None

    def find(self, index: int, use: LSRUse, formula: Formula) -> int | None:
        shape = _merge_shape(use, formula)
        bucket = self.buckets.get(shape)
        if bucket is None:
            return None
        first = self._first(shape, bucket)
        if first != index:
            return first
        own = heappop(bucket)
        other = self._first(shape, bucket)
        heappush(bucket, own)
        return other

    def delete_formula(self, index: int, use: LSRUse, formula: Formula) -> None:
        if formula.base_offset == 0 and formula.scale in (0, 1):
            self.shapes[index].discard(_merge_shape(use, formula))

    def swap_remove(self, index: int) -> None:
        moved = self.shapes.pop()
        self.revisions.pop()
        if index < len(self.shapes):
            self.shapes[index] = moved
            self.revisions[index] += 1
            revision = self.revisions[index]
            for shape in moved:
                heappush(self.buckets[shape], (index, revision))


class _RegUses:
    """LLVM's `RegUseTracker`: which uses have formulae with a register."""

    def __init__(self) -> None:
        self.used_by: dict[Register, set[int]] = {}

    def count(self, register: Register, use: int) -> None:
        self.used_by.setdefault(register, set()).add(use)

    def drop(self, register: Register, use: int) -> None:
        indices = self.used_by.get(register)
        if indices is not None:
            indices.discard(use)

    def swap_and_drop_use(self, use: int, last: int) -> None:
        for indices in self.used_by.values():
            had_last = last in indices
            indices.discard(use)
            indices.discard(last)
            if had_last and use != last:
                indices.add(use)

    def used_by_others(self, register: Register, use: int) -> bool:
        return any(index != use for index in self.used_by.get(register, ()))

    def indices(self, register: Register) -> set[int]:
        return self.used_by.get(register, set())


# ------------------------------------------------------------------ result


@dataclass(slots=True)
class LSRPlan:
    """The uses of one loop and the formula chosen for each."""

    loop: LoopBlocks
    preheader: BasicBlock
    latch: BasicBlock
    recurrences: Recurrences
    registers: Registers
    uses: list[LSRUse]
    solution: list[Formula]
    cost: Cost
    # New counters are incremented right before this instruction.
    increment_position: Instruction
    # The uses of the counters the fixups came from, and the chains that
    # took some of them.
    counter_uses: list[CounterUse] = field(default_factory=list)
    chains: list[Chain] = field(default_factory=list)

    def fixup_uses(self) -> list[CounterUse]:
        """The counter uses that are fixups: those not in a chain."""
        chained = {
            (link.user, link.operand)
            for chain in self.chains
            for link in chain.increments[1:]
        }
        return [
            use for use in self.counter_uses if (use.user, use.operand) not in chained
        ]

    def format(self) -> str:
        lines = [f"cost {self.cost.format()}"]
        for use, formula in zip(self.uses, self.solution, strict=False):
            lines.append(f"{_format_use(use)}: {formula.format(self.registers)}")
        return "\n".join(lines)


def _format_use(use: LSRUse) -> str:
    offsets = (
        f" [{use.min_offset}, {use.max_offset}]"
        if use.min_offset != use.max_offset or use.min_offset
        else ""
    )
    fixups = ", ".join(
        f"{fixup.user.name or type(fixup.user).__name__}"
        f"{'.post' if fixup.post_increment else ''}"
        f"{f'+{fixup.offset}' if fixup.offset else ''}"
        for fixup in use.fixups
    )
    return f"{use.kind.name.lower()}{offsets} ({fixups})"


# ------------------------------------------------------------ the instance


def _loop_simplified(
    loop: LoopBlocks,
) -> tuple[BasicBlock, BasicBlock] | None:
    """The preheader and the only latch of a loop in LoopSimplify form."""
    outside = [b for b in loop.header.predecessors() if b not in loop.blocks]
    inside = [b for b in loop.header.predecessors() if b in loop.blocks]
    if len(outside) != 1 or len(inside) != 1:
        return None
    preheader = outside[0]
    if len(preheader.successors()) != 1:
        return None
    for block in loop.blocks:
        for successor in block.successors():
            if successor in loop.blocks:
                continue
            if any(p not in loop.blocks for p in successor.predecessors()):
                return None
    return preheader, inside[0]


def dominator_tree(function: Function) -> DominatorTree[BasicBlock]:
    blocks = function.basic_blocks
    predecessors: dict[BasicBlock, list[BasicBlock]] = {block: [] for block in blocks}
    for block in blocks:
        for successor in block.successors():
            predecessors[successor].append(block)
    return compute_dominator_tree(
        blocks[0], predecessors.__getitem__, BasicBlock.successors
    )


class FunctionCFG:
    """The loops and dominators of a function and the places of its blocks,
    kept while its CFG stays. The transformations here change the CFG only by
    splitting edges, which adds a block."""

    def __init__(self, function: Function) -> None:
        self.function = function
        self._blocks = -1
        self._loops: list[LoopBlocks] = []
        self._dominators: DominatorTree[BasicBlock] | None = None
        self._positions: dict[BasicBlock, int] | None = None

    def _refresh(self) -> None:
        count = len(self.function.basic_blocks)
        if count != self._blocks:
            self._blocks = count
            self._loops = []
            self._dominators = None
            self._positions = None

    def loops(self) -> list[LoopBlocks]:
        """`function_loops()`."""
        self._refresh()
        if not self._loops:
            self._loops = function_loops(self.function)
        return self._loops

    def dominators(self) -> DominatorTree[BasicBlock]:
        self._refresh()
        if self._dominators is None:
            self._dominators = dominator_tree(self.function)
        return self._dominators

    def positions(self) -> dict[BasicBlock, int]:
        """Each block's index in the function."""
        self._refresh()
        if self._positions is None:
            self._positions = {
                block: index for index, block in enumerate(self.function.basic_blocks)
            }
        return self._positions

    def ordered(self, blocks: set[BasicBlock]) -> list[BasicBlock]:
        """`blocks` in function order."""
        return sorted(blocks, key=self.positions().__getitem__)


def _access_type(user: Instruction, operand: Value) -> Type | None:
    """The type `user` accesses in memory at `operand`, if it is its pointer:
    `isAddressUse()` and `getAccessType()`."""
    if isinstance(user, Load) and user.operands[Load.OP_ptr] is operand:
        return user.type
    if isinstance(user, Store) and user.operands[Store.OP_ptr] is operand:
        return user.operands[Store.OP_value].type
    if isinstance(user, AtomicRMW) and user.operands[0] is operand:
        return user.type
    if isinstance(user, AtomicCmpXchg) and user.operands[0] is operand:
        return user.operands[1].type
    return None


def _is_address_use(user: Instruction, operand: Value) -> bool:
    return _access_type(user, operand) is not None


def _formula_reads(formula: Formula, value: Value) -> bool:
    """Whether an expansion of `formula` reads `value`."""
    registers = [*formula.base_regs]
    if formula.scaled_reg is not None:
        registers.append(formula.scaled_reg)
    return any(value in expression_values(register) for register in registers)


def _is_landing_block(block: BasicBlock) -> bool:
    """Whether `block` is an unwind destination, which must start with its
    landing pad behind the phis."""
    for instruction in block.instructions:
        if not isinstance(instruction, Phi):
            return isinstance(instruction, LandingPad)
    return False


def _redirect_incoming(phi: Phi, source: BasicBlock, block: BasicBlock) -> None:
    """`SplitCriticalEdge()`'s phi update with merged identical edges: the
    first entry from `source` comes from `block` instead, in its place, and
    each further one is removed the way `PHINode::removeIncomingValue()`
    does it, by moving the last entry into its slot. Keeping the entry in
    place lets `_rewrite_phi()` go on with the entries after it."""
    blocks = phi.operands[1::2]
    first = next(n for n, incoming in enumerate(blocks) if incoming is source)
    set_operand(phi, 2 * first + 1, block)
    if not any(incoming is source for incoming in blocks[first + 1 :]):
        return
    operands = list(phi.operands)
    while (
        position := next(
            (n for n in range(1, len(operands), 2) if operands[n] is source), None
        )
    ) is not None:
        operands[position - 1 : position + 1] = operands[-2:]
        del operands[-2:]
    for position, operand in enumerate(phi.operands):
        operand.uses[:] = [
            u for u in operand.uses if not (u.user is phi and u.index == position)
        ]
    phi.operands = operands
    phi.__post_init__()


class _Instance:
    """LLVM's `LSRInstance` for one loop."""

    def __init__(
        self,
        loop: LoopBlocks,
        preheader: BasicBlock,
        latch: BasicBlock,
        cfg: FunctionCFG,
        policy: StrengthReductionPolicy,
        fresh_name: Callable[[str], str],
        manager: LoopRecurrences,
    ) -> None:
        self.loop = loop
        self.cfg = cfg
        self.constants = loop.header.parent.parent.constants
        self.blocks = loop.blocks
        self.preheader = preheader
        self.latch = latch
        self.dominators = cfg.dominators()
        self.policy = policy
        self.fresh_name = fresh_name
        self.recurrences = manager.of(loop.header)
        self.registers = Registers(self.recurrences)
        self.counter_uses: list[CounterUse] = []
        self.unreachable_uses: list[CounterUse] = []
        self.uses: list[LSRUse] = []
        self.use_map: dict[tuple[Register, UseKind], int] = {}
        self.reg_uses = _RegUses()
        self.factors: dict[int, None] = {}
        self.types: dict[int, None] = {}
        self.increment_position: Instruction = latch.terminator()
        self.chains: list[Chain] = []
        self._assumed: dict[BasicBlock, dict[Value, None]] = {}
        self.chained: set[tuple[Instruction, Instruction]] = set()
        # A chain's head expression, at its source's own width: generating a
        # chain gets this register for free, so a use that would otherwise
        # need its own narrower register may as well truncate it instead,
        # even though no other ordinary use happens to need it widened too.
        self.chain_registers: set[Register] = set()
        self.lcssa_phis: list[Phi] = []
        # The value that rewriting gave an operand, by user and original
        # operand, where it is the operand's whole expression: not for a
        # comparison against zero, whose two sides then split the formula.
        self.expanded_operands: dict[tuple[Instruction, Value], Value] = {}
        self._nsw: set[Expression] | None = None
        # LLVM's `DeadInsts`: values the rewrite stopped using, deleted with
        # what then becomes dead as well once the rewrite is done.
        self.dead: list[Value] = []

    # Dominance of instructions.

    def _instruction_dominates(self, a: Instruction, b: Instruction) -> bool:
        if a.parent is b.parent:
            block = a.parent
            assert block is not None
            instructions = block.instructions
            return instructions.index(a) <= instructions.index(b)
        assert a.parent is not None and b.parent is not None
        return self.dominators.dominates(a.parent, b.parent)

    def _nearest_common_dominator(self, a: Instruction, b: Instruction) -> Instruction:
        block_a, block_b = a.parent, b.parent
        assert block_a is not None and block_b is not None
        if block_a is block_b:
            instructions = block_a.instructions
            return a if instructions.index(a) <= instructions.index(b) else b
        block = self.dominators.nearest_common_dominator(block_a, block_b)
        if block is block_a:
            return a
        if block is block_b:
            return b
        return block.terminator()

    # Post-increment uses.

    def _unreachable_operands(self, use: CounterUse) -> list[int]:
        """The operands of `use` that never run: all where its user is in an
        unreachable block, and a phi's inputs from unreachable blocks."""
        user = use.user
        operands = user.operands
        dominators = self.dominators
        if not dominators.is_reachable(user.parent):
            return [i for i, value in enumerate(operands) if value is use.operand]
        if not isinstance(user, Phi):
            return []
        indices: list[int] = []
        for index in range(0, len(operands), 2):
            incoming = operands[index + 1]
            assert isinstance(incoming, BasicBlock)
            if operands[index] is use.operand and not dominators.is_reachable(incoming):
                indices.append(index)
        return indices

    def _reachable_use(self, use: CounterUse) -> bool:
        """Whether `use` can run. LLVM rewrites uses in unreachable blocks
        too; here they read poison instead, since nothing dominates them."""
        unreachable = len(self._unreachable_operands(use))
        user = use.user
        if isinstance(user, Phi) and self.dominators.is_reachable(user.parent):
            return unreachable < user.operands[0::2].count(use.operand)
        return not unreachable

    def _poison_unreachable_operands(self, use: CounterUse, dead: list[Value]) -> None:
        indices = self._unreachable_operands(use)
        for index in indices:
            set_operand(use.user, index, self.constants.poison(use.operand.type))
        if indices:
            dead.append(use.operand)

    def _should_use_post_increment(self, use: CounterUse) -> bool:
        """`IVUseShouldUsePostIncValue`: a use after the loop that the latch
        dominates reads the incremented value, unless that adds poison
        (`_normalization_adds_poison()`), which LLVM does not check."""
        user = use.user
        if user.parent in self.blocks:
            return False
        if self._post_increment_adds_poison(use):
            return False
        assert user.parent is not None
        if self.dominators.dominates(self.latch, user.parent):
            return True
        if not isinstance(user, Phi):
            return False
        operands = user.operands
        for index in range(0, len(operands), 2):
            if operands[index] is use.operand:
                incoming = operands[index + 1]
                assert isinstance(incoming, BasicBlock)
                if not self.dominators.dominates(self.latch, incoming):
                    return False
        return True

    def _post_increment_adds_poison(self, use: CounterUse) -> bool:
        """Whether `use` reading the counter after the increment adds poison
        (`_normalization_adds_poison()`), beyond what dominating code makes
        undefined and what the user is poison with anyway."""
        if not _normalization_adds_poison(use.expression, {}):
            # Most do not, and what dominating code says takes a walk.
            return False
        user = use.user
        assumed = dict(self._assumed_before(user.parent))
        if not isinstance(user, Phi):
            assumed.update(propagates_poison_of(user))
        return _normalization_adds_poison(use.expression, assumed)

    def _shared_poison(self, plan: LSRPlan) -> dict[Node, dict[Value, None]]:
        """For each recurrence the solution's registers contain, the
        sources of poison (`poison_sources()`) of every operand whose
        formula reads it: a phi poison only through them adds no poison to
        any of those uses, so the expander may reuse it."""
        header = self.loop.header
        manager = self.recurrences.manager
        shared: dict[Node, dict[Value, None]] = {}
        for use, formula in zip(self.uses, plan.solution, strict=True):
            registers = [*formula.base_regs]
            if formula.scaled_reg is not None:
                registers.append(formula.scaled_reg)
            nodes = [
                node
                for register in registers
                for node in recurrence_nodes(node_of(register, header, manager))
            ]
            for fixup in use.fixups:
                sources = poison_sources(fixup.operand)
                for node in nodes:
                    known = shared.get(node)
                    shared[node] = (
                        sources
                        if known is None
                        else {value: None for value in known if value in sources}
                    )
        return shared

    def _assumed_before(self, block: BasicBlock) -> dict[Value, None]:
        """The values that cannot be poison when `block` starts: an
        instruction of a block that strictly dominates it is undefined
        behaviour where they are (`assumed_not_poison()`)."""
        dominator = self.dominators.immediate_dominator(block)
        if dominator is None:
            return {}
        return assumed_not_poison(dominator, self.dominators, self._assumed)

    def _stride(self, use: CounterUse) -> Linear:
        return use.expression.step

    def _exit_count_computable(self) -> bool:
        """Whether SCEV would know how often the loop runs: every exit tests
        a recurrence with a constant step against an invariant. SCEV's
        relational tests also need the recurrence not to wrap. The exits go
        in function order: describing operands ranks new terms, and a set of
        blocks iterates in address order."""
        for block in self.cfg.ordered(self.blocks):
            if all(s in self.blocks for s in block.successors()):
                continue
            branch = block.terminator()
            if not isinstance(branch, Br) or len(branch.operands) != 3:
                return False
            condition = branch.operands[0]
            if not isinstance(condition, ICmp):
                return False
            described = [self.recurrences.describe(op) for op in condition.operands]
            if any(d is None for d in described):
                return False
            varying = [d for d in described if d is not None and not d.is_invariant()]
            if len(varying) != 1 or varying[0].step.terms:
                return False
            if condition.pred not in (Predicate.EQ, Predicate.NE):
                operand = condition.operands[described.index(varying[0])]
                bits = type_bits(operand.type)
                assert bits is not None
                signed = condition.pred in (
                    Predicate.SLT,
                    Predicate.SLE,
                    Predicate.SGT,
                    Predicate.SGE,
                )
                if (
                    self.recurrences.describe_extended(operand, signed, 2 * bits)
                    is None
                ):
                    return False
        return True

    def _optimize_shadow_iv(self) -> None:
        """`OptimizeShadowIV()`: an int to float conversion of a counter
        becomes a floating-point counter of its own, once per loop."""
        if not self._exit_count_computable():
            return
        for use in self.counter_uses:
            cast = use.user
            if not isinstance(cast, (UIToFP, SIToFP)):
                continue
            signed = isinstance(cast, SIToFP)
            destination = cast.type
            fmt = FLOAT_FORMATS.get(destination)
            if fmt is None or fmt not in (SINGLE, DOUBLE, X87_EXTENDED):
                continue
            phi = cast.operands[0]
            if not isinstance(phi, Phi) or len(phi.operands) != 4:
                continue
            described = self.recurrences.describe(phi)
            if described is None or described.is_invariant():
                continue
            bits = type_bits(phi.type)
            assert bits is not None
            if self.recurrences.describe_extended(phi, signed, 2 * bits) is None:
                continue
            if bits > fmt.precision:
                continue
            entry = 0 if phi.operands[1] is self.preheader else 1
            latch = 1 - entry
            initial = phi.operands[2 * entry]
            if not isinstance(initial, ConstantInt):
                continue
            increment = phi.operands[2 * latch]
            if not isinstance(increment, (Add, Sub)):
                continue
            if increment.operands[0] is phi:
                step = increment.operands[1]
            elif increment.operands[1] is phi:
                step = increment.operands[0]
            else:
                continue
            if not isinstance(step, ConstantInt) or step.value <= 0:
                continue
            start = initial.value if signed else initial.value % (1 << bits)

            shadow = Phi(None, destination, [])
            shadow.name = self.fresh_name("IV.S.")
            insert_before(phi, shadow)
            operation = FAdd if isinstance(increment, Add) else FSub
            next_value = operation(
                None,
                destination,
                shadow,
                _float_constant(self.constants, fmt, destination, step.value),
            )
            next_value.name = self.fresh_name("IV.S.next.")
            insert_before(increment, next_value)
            incoming = [
                (
                    _float_constant(self.constants, fmt, destination, start),
                    phi.operands[2 * entry + 1],
                ),
                (next_value, phi.operands[2 * latch + 1]),
            ]
            if entry == 1:
                incoming.reverse()
            shadow.operands = [value for pair in incoming for value in pair]
            shadow.__post_init__()
            replace_all_uses_with(cast, shadow)
            erase_instruction(cast)
            self.counter_uses = [u for u in self.counter_uses if u.user is not cast]
            return

    def _optimize_loop_term_cond(self) -> None:
        """`OptimizeLoopTermCond()`: in a rotated loop, the exit test reads the
        counter after the increment, with the compare next to its branch.
        As in LLVM since 22, the branch condition can be any instruction
        that reads the counter; only a compare moves."""
        latch = self.latch
        exiting = [
            block
            for block in self.cfg.ordered(self.blocks)
            if any(s not in self.blocks for s in block.successors())
        ]
        if latch not in exiting:
            self.increment_position = latch.terminator()
            return
        post_incs: list[Instruction] = []
        for block in exiting:
            branch = block.terminator()
            if not isinstance(branch, Br) or len(branch.operands) != 3:
                continue
            condition = branch.operands[0]
            if not isinstance(condition, Instruction):
                continue
            # The compare goes next to what reads it: the branch, or the `or`
            # or `and` joining it with other exit tests.
            reader: Instruction = branch
            joined = self._joined_exit_test(condition, block)
            if joined is not None:
                reader, condition = condition, joined
            condition_use = next(
                (use for use in self.counter_uses if use.user is condition), None
            )
            if condition_use is None:
                continue
            if isinstance(condition, ICmp) and reader is branch:
                condition, condition_use = self._optimize_max(
                    condition, condition_use, branch
                )
            if not self.dominators.dominates(block, latch):
                continue
            if self._post_increment_adds_poison(condition_use):
                continue
            if latch is not block and self._may_reuse_before(condition_use, block):
                continue
            if isinstance(condition, ICmp):
                instructions = block.instructions
                position = instructions.index(reader)
                if position == 0 or instructions[position - 1] is not condition:
                    if len(condition.uses) == 1:
                        condition.parent.instructions.remove(condition)
                        condition._parent = None
                        insert_before(reader, condition)
                    else:
                        clone = ICmp(
                            None,
                            condition.pred,
                            condition.operands[0],
                            condition.operands[1],
                        )
                        clone.name = self.fresh_name(
                            f"{self.loop.header.name or ''}.termcond"
                        )
                        insert_before(reader, clone)
                        set_operand(reader, reader.operands.index(condition), clone)
                        condition_use = CounterUse(
                            clone, condition_use.operand, condition_use.expression
                        )
                        self.counter_uses.append(condition_use)
                        condition = clone
            condition_use.post_increment = True
            post_incs.append(condition)
        position = latch.terminator()
        for instruction in post_incs:
            position = self._nearest_common_dominator(position, instruction)
        self.increment_position = position

    def _joined_exit_test(
        self, condition: Instruction, block: BasicBlock
    ) -> ICmp | None:
        """The compare of a counter that `condition`, an `or` or `and` of
        `block` alone, joins with another exit test, as the vectorizer's
        early exits do: `or (icmp ne mask, 0), (icmp eq i.next, n)`. LLVM
        sees only a compare that is the branch condition itself.

        Only a compare of the incremented counter: one of the header's phi
        would start the counter a step early, which costs more than it
        saves in the short searches that usually leave on the first test."""
        if (
            not isinstance(condition, (Or, And))
            or condition.parent is not block
            or condition.type != IntegerType(1)
            or len(condition.uses) != 1
        ):
            return None
        header = self.loop.header
        compares = [
            operand
            for operand in condition.operands
            if isinstance(operand, ICmp)
            and operand.parent is block
            and any(
                use.user is operand
                and not (isinstance(use.operand, Phi) and use.operand.parent is header)
                for use in self.counter_uses
            )
        ]
        return compares[0] if len(compares) == 1 else None

    def _optimize_max(
        self, condition: ICmp, condition_use: CounterUse, branch: Br
    ) -> tuple[ICmp, CounterUse]:
        """`OptimizeMax()`: an exit test `i == max(1, n)` of a counter
        {1,+,1}, the trip count loop rotation leaves where it lost the guard,
        becomes `i < n` without the maximum. Only for a `select`, as in
        LLVM, and only where `branch` leaves the loop when `i` reaches the
        maximum: LLVM requires the maximum to be the trip count, and on the
        other edge `i < n` would be the wrong way round. The trip count is
        loop-invariant, so the select must be defined before the loop: one
        computed in the loop, of the counter or of other values the loop
        changes, is a new bound in each iteration (and would be erased
        along with the compare the loop still reads)."""
        if condition.pred not in (Predicate.EQ, Predicate.NE):
            return condition, condition_use
        _, if_true, if_false = branch.operands
        leaving = if_true if condition.pred is Predicate.EQ else if_false
        staying = if_false if condition.pred is Predicate.EQ else if_true
        if leaving in self.blocks or staying not in self.blocks:
            return condition, condition_use
        select = condition.operands[1]
        if (
            not isinstance(select, Select)
            or len(select.uses) != 1
            or not self.recurrences.is_invariant_value(select)
        ):
            return condition, condition_use
        counter = self.recurrences.describe(condition.operands[0])
        if (
            counter is None
            or counter.base is not None
            or counter.start.terms
            or counter.step.terms
            or counter.start.constant != 1
            or counter.step.constant != 1
        ):
            return condition, condition_use
        maximum = _select_maximum(select)
        if maximum is None:
            return condition, condition_use
        signed, low, other = maximum
        predicate: Predicate | None = None
        bound: Value | None = None
        if isinstance(low, ConstantInt) and low.value == 1:
            predicate = Predicate.SLT if signed else Predicate.ULT
            bound = other
        elif signed and isinstance(low, ConstantInt) and low.value == 0:
            # 1 + smax(0, n), with the select choosing n + 1 or 1.
            for arm in select.operands[1:]:
                if (
                    isinstance(arm, Add)
                    and isinstance(arm.operands[1], ConstantInt)
                    and arm.operands[1].value == 1
                    and arm.operands[0] is other
                ):
                    predicate, bound = Predicate.SLE, other
        if predicate is None or bound is None:
            return condition, condition_use
        if condition.pred is Predicate.EQ:
            predicate = _INVERSE_PREDICATE[predicate]
        replacement = ICmp(None, predicate, condition.operands[0], bound)
        replacement.name = self.fresh_name("scmp")
        insert_before(condition, replacement)
        replace_all_uses_with(condition, replacement)
        compare = select.operands[0]
        self.dead.extend([*condition.operands, *select.operands])
        erase_instruction(condition)
        erase_instruction(select)
        if isinstance(compare, Instruction) and not compare.uses:
            self.dead.extend(compare.operands)
            erase_instruction(compare)
        replaced = CounterUse(
            replacement, condition_use.operand, condition_use.expression
        )
        self.counter_uses[self.counter_uses.index(condition_use)] = replaced
        return replacement, replaced

    def _may_reuse_before(self, condition_use: CounterUse, block: BasicBlock) -> bool:
        """Whether a use that the exiting block does not dominate may share
        the counter before its increment."""
        for use in self.counter_uses:
            if use is condition_use:
                continue
            assert use.user.parent is not None
            if self.dominators.strictly_dominates(use.user.parent, block):
                continue
            a, b = self._stride(condition_use), self._stride(use)
            if a.bits != b.bits:
                # Constant strides compare sign-extended.
                if a.terms or b.terms:
                    continue
                a = self.recurrences.linear(64, a.constant)
                b = self.recurrences.linear(64, b.constant)
            quotient = linear_quotient(b, a)
            if quotient is None:
                continue
            if quotient in (1, -1):
                return True
            if significant_bits(quotient) >= 64:
                return True
            access = _access_type(use.user, use.operand)
            if access is not None:
                for scale in (quotient, -quotient):
                    if self.policy.legal_addressing_mode(access, None, 0, True, scale):
                        return True
        return False

    # Interesting types and factors.

    def _collect_interesting_types_and_factors(self) -> None:
        strides: dict[Linear, None] = {}
        for use in self.counter_uses:
            expression = self._normalized(use)
            self.types[expression.start.bits] = None
            if not expression.step.is_zero():
                strides[expression.step] = None
        ordered = list(strides)
        for i, old in enumerate(ordered):
            for new in ordered[i + 1 :]:
                if old.bits != new.bits:
                    if old.terms or new.terms:
                        continue
                    old = self.recurrences.linear(64, old.constant)
                    new = self.recurrences.linear(64, new.constant)
                factor = linear_quotient(new, old)
                if factor is None:
                    factor = linear_quotient(old, new)
                if (
                    factor is not None
                    and factor != 0
                    and significant_bits(factor) <= 64
                ):
                    self.factors[factor] = None
        if len(self.types) == 1:
            self.types.clear()

    def _normalized(self, use: CounterUse) -> Expression:
        """The expression of the use, before the increment for a
        post-increment use."""
        expression = use.expression
        if not use.post_increment:
            return expression
        rec = self.recurrences
        return Expression(
            expression.type,
            rec.add(expression.start, expression.step, -1),
            expression.step,
            expression.base,
        )

    # Uses and fixups.

    def _reconcile_new_offset(
        self,
        use: LSRUse,
        new_offset: int,
        has_base_reg: bool,
        kind: UseKind,
        access: Type | None,
    ) -> bool:
        if use.kind is not kind:
            return False
        new_access = access
        if kind is UseKind.ADDRESS and access != use.access:
            new_access = None
        new_min, new_max = use.min_offset, use.max_offset
        if new_offset < use.min_offset:
            if not always_foldable(
                self.policy,
                kind,
                new_access,
                None,
                use.max_offset - new_offset,
                has_base_reg,
            ):
                return False
            new_min = new_offset
        elif new_offset > use.max_offset:
            if not always_foldable(
                self.policy,
                kind,
                new_access,
                None,
                new_offset - use.min_offset,
                has_base_reg,
            ):
                return False
            new_max = new_offset
        use.min_offset, use.max_offset, use.access = new_min, new_max, new_access
        return True

    def _get_use(
        self, expression: Register, kind: UseKind, access: Type | None
    ) -> tuple[int, int, Register]:
        """`getUse()`: the use for `expression` without a foldable offset, the
        offset, and the expression without it."""
        offset, rest = self.registers.extract_immediate(expression)
        if not always_foldable(self.policy, kind, access, None, offset, True):
            rest, offset = expression, 0
        key = (rest, kind)
        index = self.use_map.get(key)
        if index is not None:
            use = self.uses[index]
            if self._reconcile_new_offset(use, offset, True, kind, access):
                return index, offset, rest
        index = len(self.uses)
        self.use_map[key] = index
        use = LSRUse(kind, access)
        use.min_offset = use.max_offset = offset
        self.uses.append(use)
        return index, offset, rest

    def _fully_outside(self, fixup: Fixup) -> bool:
        user = fixup.user
        if isinstance(user, Phi):
            operands = user.operands
            for index in range(0, len(operands), 2):
                if (
                    operands[index] is fixup.operand
                    and operands[index + 1] in self.blocks
                ):
                    return False
            return True
        return user.parent not in self.blocks

    def _initial_formula(self, expression: Register) -> Formula:
        """`Formula::initialMatch()`: what dominates the header in one
        register, the rest in another. SCEV counts a recurrence of the loop
        as dominating its header, so the recurrence goes with the invariants;
        values that vary in the loop, a pointer base among them, make the
        other register."""
        formula = Formula(has_base_reg=True)
        for part in self._dominating_split(expression):
            if not self.registers.is_zero(part):
                formula.base_regs.append(part)
        formula.canonicalize()
        return formula

    def _dominating_split(self, expression: Register) -> list[Register]:
        """`DoInitialMatch`: `expression` as what dominates the loop header
        and what varies in the loop, in that order."""
        analysis = self.recurrences
        if not analysis.varies(expression):
            return [expression]
        bits = expression.start.bits
        manager = analysis.manager
        good: list[tuple[Term, int]] = []
        bad: list[tuple[Term, int]] = []
        for term, factor in expression.start.terms:
            if manager.invariant_in(term, self.loop.header):
                good.append((term, factor))
            else:
                bad.append((term, factor))
        base = expression.base
        integer = IntegerType(bits)
        if isinstance(base, Instruction) and base.parent in self.blocks:
            good_base, good_type = None, integer
            bad_base, bad_type = base, expression.type
        else:
            good_base, good_type = base, expression.type
            bad_base, bad_type = None, integer
        dominating = Expression(
            good_type,
            analysis.linear(bits, expression.start.constant, good),
            expression.step,
            good_base,
        )
        varying = Expression(
            bad_type, analysis.linear(bits, 0, bad), analysis.linear(bits), bad_base
        )
        return [dominating, varying]

    def _count_registers(self, formula: Formula, use: int) -> None:
        for reg in formula.registers():
            self.reg_uses.count(reg, use)

    def _insert_formula(self, use: LSRUse, index: int, formula: Formula) -> bool:
        assert legal_use(
            self.policy, use.min_offset, use.max_offset, use.kind, use.access, formula
        ), "illegal formula"
        if not use.insert_formula(formula):
            return False
        self._count_registers(formula, index)
        return True

    def _collect_fixups_and_initial_formulae(self) -> None:
        for counter_use in self.counter_uses:
            user = counter_use.user
            if (user, counter_use.operand) in self.chained:
                # Part of a profitable chain.
                continue
            kind = UseKind.BASIC
            access = _access_type(user, counter_use.operand)
            if access is not None:
                kind = UseKind.ADDRESS
            expression = self._normalized(counter_use)
            if isinstance(user, ICmp) and user.pred in (Predicate.EQ, Predicate.NE):
                lhs, rhs = user.operands
                other = lhs if rhs is counter_use.operand else rhs
                bound = self.recurrences.describe(other)
                if (
                    other is not counter_use.operand
                    and bound is not None
                    and bound.is_invariant()
                ):
                    difference = self.registers.add(bound, expression, -1)
                    if difference is not None and difference.base is None:
                        kind = UseKind.ICMP_ZERO
                        expression = difference
                # -1 and the negations of all interesting strides are now
                # interesting too.
                for factor in list(self.factors):
                    if factor != -1:
                        self.factors[i64(-factor)] = None
                self.factors[-1] = None
            index, offset, expression = self._get_use(expression, kind, access)
            use = self.uses[index]
            fixup = Fixup(user, counter_use.operand, counter_use.post_increment, offset)
            use.fixups.append(fixup)
            use.all_fixups_outside_loop &= self._fully_outside(fixup)
            if not use.formulae:
                formula = self._initial_formula(expression)
                inserted = self._insert_formula(use, index, formula)
                assert inserted

    def _register_operands(self, register: Register) -> list[Register | Value]:
        """The operands of a register as SCEV has them: an add's addends, a
        recurrence's start and step, a product's factors, a cast's operand;
        a `Value` for an opaque value."""
        registers = self.registers
        rec = self.recurrences
        bits = registers.bits(register)
        if registers.is_addrec(register):
            zero = rec.linear(bits)
            start = Expression(register.type, register.start, zero, register.base)
            step = Expression(IntegerType(bits), register.step, zero)
            return [start, step]
        unknown = registers.unknown_value(register)
        if unknown is not None:
            return [unknown]
        parts = registers.subexpressions(register)
        if len(parts) > 1:
            return list(parts)
        start = register.start
        if registers.constant_value(register) is not None:
            return []
        term, factor = start.terms[0]
        if isinstance(term, Quotient):
            numerator = term.numerator
            zero = rec.linear(numerator.bits)
            return [
                *([registers.constant(bits, factor)] if factor != 1 else []),
                Expression(IntegerType(numerator.bits), numerator, zero),
                registers.constant(numerator.bits, term.divisor),
            ]
        if isinstance(term, Rec):
            zero = rec.linear(bits)
            return [
                Expression(IntegerType(bits), term.start, zero, register.base),
                Expression(IntegerType(bits), term.step, zero),
            ]
        result: list[Register | Value] = []
        if factor != 1:
            result.append(registers.constant(bits, factor))
        if isinstance(term, MinMax):
            zero = rec.linear(term.bits)
            for operand in term.operands:
                result.append(Expression(IntegerType(term.bits), operand, zero))
        elif isinstance(term, Product):
            for operand in term.factors:
                if isinstance(operand, Linear):
                    zero = rec.linear(operand.bits)
                    result.append(Expression(IntegerType(operand.bits), operand, zero))
                elif isinstance(operand, Value):
                    result.append(operand)
                else:
                    single = rec.linear(term.bits, 0, [(operand, 1)])
                    zero = rec.linear(term.bits)
                    result.append(Expression(IntegerType(term.bits), single, zero))
        elif isinstance(term, Extended):
            value = term.value
            if isinstance(value, Linear):
                zero = rec.linear(value.bits)
                result.append(Expression(IntegerType(value.bits), value, zero))
            else:
                result.append(value)
        elif factor != 1:
            result.append(term)
        return result

    def _collect_loop_invariant_fixups_and_formulae(self) -> None:
        """Invariant values the formulas use that are needed elsewhere too:
        each gets a basic use of its own, so the solver sees the register is
        taken anyway."""
        worklist: list[Register | Value] = list(self.reg_uses.used_by)
        visited: set[Register | Value] = set()
        registers = self.registers
        header = self.loop.header
        while worklist:
            item = worklist.pop()
            if item in visited:
                continue
            visited.add(item)
            if isinstance(item, Expression):
                worklist.extend(self._register_operands(item))
                continue
            value = item
            if isinstance(value, Instruction) and value.parent in self.blocks:
                continue
            if isinstance(value, Constant):
                continue
            if isinstance(value, Instruction) and _scev_models(value):
                # SCEV sees the values it computes from, not this one.
                worklist.extend(_scev_operands(value))
                continue
            bits = type_bits(value.type)
            if bits is None:
                continue
            for value_use in value.uses:
                user = value_use.user
                if not isinstance(user, Instruction) or isinstance(user, DbgRecord):
                    continue
                use_block = user.parent
                if isinstance(user, Phi):
                    incoming = user.operands[value_use.index + 1]
                    assert isinstance(incoming, BasicBlock)
                    use_block = incoming
                if not self.dominators.is_reachable(use_block):
                    continue
                if not self.dominators.dominates(header, use_block):
                    continue
                if _scev_models(user):
                    continue
                if isinstance(user, ICmp):
                    other = user.operands[1 - value_use.index]
                    described = self.recurrences.describe(other)
                    if described is not None and not described.is_invariant():
                        continue
                if _is_lifetime_marker(user):
                    continue
                if isinstance(value.type, PointerType):
                    register = registers.from_base(value, bits)
                else:
                    register = Expression(
                        value.type,
                        self.recurrences.linear(bits, 0, [(value, 1)]),
                        self.recurrences.linear(bits),
                    )
                index, offset, _ = self._get_use(register, UseKind.BASIC, None)
                use = self.uses[index]
                fixup = Fixup(user, value, False, offset)
                use.fixups.append(fixup)
                use.all_fixups_outside_loop &= self._fully_outside(fixup)
                formula = Formula(base_regs=[register], has_base_reg=True)
                self._insert_formula(use, index, formula)
                self._count_registers(use.formulae[-1], len(self.uses) - 1)
                break

    # Legality and cost of formulas in uses.

    def _legal(self, use: LSRUse, formula: Formula) -> bool:
        return legal_use(
            self.policy, use.min_offset, use.max_offset, use.kind, use.access, formula
        )

    def _completely_folded(self, use: LSRUse, formula: Formula) -> bool:
        return am_completely_folded_range(
            self.policy,
            use.min_offset,
            use.max_offset,
            use.kind,
            use.access,
            formula.base_global,
            formula.base_offset,
            formula.has_base_reg,
            formula.scale,
        )

    def _scaling_factor_cost(self, use: LSRUse, formula: Formula) -> int:
        if not formula.scale:
            return 0
        if not self._completely_folded(use, formula):
            return int(formula.scale != 1)
        if use.kind is not UseKind.ADDRESS:
            return 0
        return max(
            self.policy.scaling_factor_cost(
                use.access,
                formula.base_global,
                i64(formula.base_offset + offset),
                formula.has_base_reg,
                formula.scale,
            )
            for offset in (use.min_offset, use.max_offset)
        )

    def _always_foldable_register(
        self, use: LSRUse, register: Register, has_base_reg: bool
    ) -> bool:
        """`isAlwaysFoldable` of a register: a constant or global that folds
        whatever else the formula has."""
        registers = self.registers
        if registers.is_zero(register):
            return True
        offset, rest = registers.extract_immediate(register)
        symbol, rest = registers.extract_symbol(rest)
        if not registers.is_zero(rest):
            return False
        if offset == 0 and symbol is None:
            return True
        scale = -1 if use.kind is UseKind.ICMP_ZERO else 1
        return am_completely_folded_range(
            self.policy,
            use.min_offset,
            use.max_offset,
            use.kind,
            use.access,
            symbol,
            offset,
            has_base_reg,
            scale,
        )

    def _rate_register(
        self,
        cost: Cost,
        formula: Formula,
        register: Register,
        regs: dict[Register, None],
        use: LSRUse,
    ) -> None:
        registers = self.registers
        outer = registers.outer_recurrence(register)
        if outer is not None:
            # A recurrence of an enclosing loop: free where a phi there
            # computes it already, otherwise a register without setup.
            if not self._existing_phi(register, outer):
                cost.num_regs += 1
            return
        if register in self.chain_registers:
            # A profitable chain's own counter: free, since generating the
            # chain materializes it regardless of whether this formula uses
            # it too.
            return
        if registers.is_addrec(register):
            cost.addrec_cost += 1
            step = register.step
            if step.terms:
                step_register = Expression(
                    IntegerType(step.bits), step, self.recurrences.linear(step.bits)
                )
                if step_register not in regs:
                    self._rate_register(cost, formula, step_register, regs, use)
                    if cost.is_loser():
                        return
        cost.num_regs += 1
        cost.setup_cost = min(
            cost.setup_cost + registers.setup_cost(register, self.policy), 1 << 16
        )

    def _existing_phi(self, register: Register, outer: Rec) -> bool:
        """`isExistingPhi`: whether a header phi of the recurrence's loop
        computes it."""
        analysis = self.recurrences.manager.of(outer.header)
        for phi in outer.header.instructions:
            if not isinstance(phi, Phi):
                break
            described = analysis.describe(phi)
            if (
                described is not None
                and described.base is register.base
                and described.start == outer.start
                and described.step == outer.step
            ):
                return True
        return False

    def _rate_primary_register(
        self,
        cost: Cost,
        formula: Formula,
        register: Register,
        regs: dict[Register, None],
        use: LSRUse,
        loser_regs: set[Register] | None,
    ) -> None:
        if loser_regs is not None and register in loser_regs:
            cost.lose()
            return
        if register not in regs:
            regs[register] = None
            self._rate_register(cost, formula, register, regs, use)
            if loser_regs is not None and cost.is_loser():
                loser_regs.add(register)

    def _rate_formula(
        self,
        cost: Cost,
        formula: Formula,
        regs: dict[Register, None],
        visited: set[Register],
        use: LSRUse,
        loser_regs: set[Register] | None = None,
    ) -> None:
        """`Cost::RateFormula`: add `formula` for `use` to `cost`, given the
        registers `regs` the solution already has."""
        if cost.is_loser():
            return
        assert formula.is_canonical()
        previous_addrec = cost.addrec_cost
        previous_regs = cost.num_regs
        previous_base_adds = cost.num_base_adds
        if formula.scaled_reg is not None:
            if formula.scaled_reg in visited:
                cost.lose()
                return
            self._rate_primary_register(
                cost, formula, formula.scaled_reg, regs, use, loser_regs
            )
            if cost.is_loser():
                return
        for reg in formula.base_regs:
            if reg in visited:
                cost.lose()
                return
            self._rate_primary_register(cost, formula, reg, regs, use, loser_regs)
            if cost.is_loser():
                return
        parts = formula.num_regs()
        if parts > 1:
            cost.num_base_adds += parts - (
                1 + int(bool(formula.scale) and self._completely_folded(use, formula))
            )
        cost.num_base_adds += int(bool(formula.unfolded_offset))
        cost.scale_cost += self._scaling_factor_cost(use, formula)
        for fixup in use.fixups:
            offset = i64(fixup.offset + formula.base_offset)
            if formula.base_global is not None:
                cost.imm_cost += 64
            elif offset:
                cost.imm_cost += significant_bits(offset)
            if (
                use.kind is UseKind.ADDRESS
                and offset
                and not am_completely_folded(
                    self.policy,
                    UseKind.ADDRESS,
                    use.access,
                    formula.base_global,
                    offset,
                    formula.has_base_reg,
                    formula.scale,
                )
            ):
                cost.num_base_adds += 1
        registers_available = self.policy.number_of_registers() - 1
        if cost.num_regs > registers_available:
            if previous_regs > registers_available:
                cost.insns += cost.num_regs - previous_regs
            else:
                cost.insns += cost.num_regs - registers_available
        if (
            use.kind is UseKind.ICMP_ZERO
            and not formula.has_zero_end()
            and not self.policy.can_macro_fuse_compare()
        ):
            cost.insns += 1
        cost.insns += cost.addrec_cost - previous_addrec
        if use.kind is not UseKind.ICMP_ZERO:
            cost.insns += cost.num_base_adds - previous_base_adds

    def _new_cost(self) -> Cost:
        return Cost()

    # Formula generation.

    def _generate_reassociations(
        self, use: LSRUse, index: int, base: Formula, depth: int = 0
    ) -> None:
        if depth >= 3:
            return
        for i in range(len(base.base_regs)):
            self._generate_reassociations_impl(use, index, base, depth, i, False)
        if base.scale == 1:
            self._generate_reassociations_impl(use, index, base, depth, -1, True)

    def _add_immediate_value(self, register: Register) -> int | None:
        """A constant register as the zero-extended value LLVM adds to an
        unfolded offset."""
        value = self.registers.constant_value(register)
        if value is None:
            return None
        bits = self.registers.bits(register)
        return value % (1 << bits)

    def _generate_reassociations_impl(
        self, use: LSRUse, index: int, base: Formula, depth: int, i: int, scaled: bool
    ) -> None:
        registers = self.registers
        base_reg = base.scaled_reg if scaled else base.base_regs[i]
        assert base_reg is not None
        add_ops = registers.subexpressions(base_reg)
        if len(add_ops) == 1:
            return
        for j, part in enumerate(add_ops):
            # Opaque values that vary in the loop are no use apart.
            if registers.unknown_value(part) is not None and self.recurrences.varies(
                part
            ):
                continue
            if self._always_foldable_register(use, part, base.num_regs() > 1):
                continue
            inner = add_ops[:j] + add_ops[j + 1 :]
            if len(inner) == 1 and self._always_foldable_register(
                use, inner[0], base.num_regs() > 1
            ):
                continue
            inner_sum = registers.sum(inner)
            if inner_sum is None or registers.is_zero(inner_sum):
                continue
            formula = base.copy()
            inner_constant = self._add_immediate_value(inner_sum)
            if inner_constant is not None and self.policy.legal_add_immediate(
                i64(formula.unfolded_offset + inner_constant)
            ):
                formula.unfolded_offset = i64(formula.unfolded_offset + inner_constant)
                if scaled:
                    formula.scaled_reg = None
                    formula.scale = 0
                else:
                    del formula.base_regs[i]
            elif scaled:
                formula.scaled_reg = inner_sum
            else:
                formula.base_regs[i] = inner_sum
            part_constant = self._add_immediate_value(part)
            if part_constant is not None and self.policy.legal_add_immediate(
                i64(formula.unfolded_offset + part_constant)
            ):
                formula.unfolded_offset = i64(formula.unfolded_offset + part_constant)
            else:
                formula.base_regs.append(part)
            formula.canonicalize()
            if self._insert_formula(use, index, formula):
                self._generate_reassociations(
                    use,
                    index,
                    use.formulae[-1],
                    depth + 1 + ((len(add_ops).bit_length() - 1) >> 2),
                )

    def _generate_combinations(self, use: LSRUse, index: int, base: Formula) -> None:
        if len(base.base_regs) + (base.scale == 1) + bool(base.unfolded_offset) <= 1:
            return
        base = base.copy()
        base.unscale()
        registers = self.registers
        ops: list[Register] = []
        new_base = base.copy()
        new_base.base_regs = []
        combined_bits: int | None = None
        for reg in base.base_regs:
            if not registers.is_addrec(reg) and not self.recurrences.varies(reg):
                if combined_bits is None:
                    combined_bits = registers.bits(reg)
                ops.append(reg)
            else:
                new_base.base_regs.append(reg)
        if not ops:
            return

        def generate(total: Register | None) -> None:
            if total is None or registers.is_zero(total):
                return
            formula = new_base.copy()
            formula.base_regs.append(total)
            formula.canonicalize()
            self._insert_formula(use, index, formula)

        if len(ops) > 1:
            generate(registers.sum(ops))
        if new_base.unfolded_offset:
            assert combined_bits is not None
            ops.append(registers.constant(combined_bits, new_base.unfolded_offset))
            new_base.unfolded_offset = 0
            generate(registers.sum(ops))

    def _generate_symbolic_offsets(
        self, use: LSRUse, index: int, base: Formula
    ) -> None:
        if base.base_global is not None:
            return
        for i in range(len(base.base_regs)):
            self._generate_symbolic_offsets_impl(use, index, base, i, False)
        if base.scale == 1:
            self._generate_symbolic_offsets_impl(use, index, base, -1, True)

    def _generate_symbolic_offsets_impl(
        self, use: LSRUse, index: int, base: Formula, i: int, scaled: bool
    ) -> None:
        register = base.scaled_reg if scaled else base.base_regs[i]
        assert register is not None
        symbol, rest = self.registers.extract_symbol(register)
        if self.registers.is_zero(rest) or symbol is None:
            return
        formula = base.copy()
        formula.base_global = symbol
        if not self._legal(use, formula):
            return
        if scaled:
            formula.scaled_reg = rest
        else:
            formula.base_regs[i] = rest
        self._insert_formula(use, index, formula)

    def _generate_constant_offsets(
        self, use: LSRUse, index: int, base: Formula
    ) -> None:
        worklist = [use.min_offset]
        if use.max_offset != use.min_offset:
            worklist.append(use.max_offset)
        for i in range(len(base.base_regs)):
            self._generate_constant_offsets_impl(use, index, base, worklist, i, False)
        if base.scale == 1:
            self._generate_constant_offsets_impl(use, index, base, worklist, -1, True)

    def _generate_constant_offsets_impl(
        self,
        use: LSRUse,
        index: int,
        base: Formula,
        worklist: list[int],
        i: int,
        scaled: bool,
    ) -> None:
        registers = self.registers
        register = base.scaled_reg if scaled else base.base_regs[i]
        assert register is not None
        for offset in worklist:
            formula = base.copy()
            formula.base_offset = i64(base.base_offset - offset)
            if not self._legal(use, formula):
                continue
            new = registers.add_constant(register, offset)
            if registers.is_zero(new):
                if scaled:
                    formula.scale = 0
                    formula.scaled_reg = None
                else:
                    formula.delete_base_reg(i)
                formula.canonicalize()
            elif scaled:
                formula.scaled_reg = new
            else:
                formula.base_regs[i] = new
            self._insert_formula(use, index, formula)
        immediate, rest = registers.extract_immediate(register)
        if registers.is_zero(rest) or immediate == 0:
            return
        formula = base.copy()
        formula.base_offset = i64(formula.base_offset + immediate)
        if not self._legal(use, formula):
            return
        if scaled:
            formula.scaled_reg = rest
        else:
            formula.base_regs[i] = rest
            formula.canonicalize()
        self._insert_formula(use, index, formula)

    def _scalable_compare(self, register: Register, factor: int) -> Register | None:
        """`register * factor` where LLVM's round trip through
        `getExactSDiv` proves the product exact, so that comparing it with
        zero is comparing `register`: -1 always; otherwise where the product
        is a constant that fits, or its values over the trip count (one more
        for post-increment reads) fit its type, which is what SCEV's no-wrap
        flags of the recurrence say. Opaque values and products never pass."""
        registers = self.registers
        if factor == -1:
            return registers.multiply(register, factor)
        if registers.is_pointer(register):
            return None
        product = registers.multiply(register, factor)
        if product is None:
            return None
        bits = registers.bits(register)
        constant = registers.constant_value(register)
        if constant is not None:
            value = constant * factor
            return (
                registers.constant(bits, value) if wrap(value, bits) == value else None
            )
        if registers.unknown_value(register) is not None:
            return None
        if not self._divisible(product.start):
            return None
        # The modular product may have lost bits already: ask whether the
        # exact one fits.
        if self._fits_over_loop(register, factor):
            return product
        # IR flags may still say so, as SCEV's flags of the recurrence; its
        # negation too, where the recurrence cannot reach the most negative
        # number.
        if registers.is_addrec(product):
            flagged = self._no_signed_wrap()
            if product in flagged:
                return product
            negated = registers.multiply(product, -1)
            if negated in flagged and _never_negative(negated):
                return product
        return None

    def _divisible(self, linear: Linear) -> bool:
        """Whether `getExactSDiv` divides the products in `linear` back.
        It needs their sign extension to distribute, which SCEV does for a
        product only where it is known non-negative and zero-extends; and
        for an outer recurrence where it does not wrap, with its start and
        step divisible in turn."""
        manager = self.recurrences.manager
        for term, coefficient in linear.terms:
            if isinstance(term, Rec):
                if not (self._divisible(term.start) and self._divisible(term.step)):
                    return False
                single = manager.linear(linear.bits, 0, [(term, 1)])
            elif wrap(coefficient, linear.bits) > 0:
                single = manager.linear(linear.bits, 0, [(term, coefficient)])
            else:
                return False
            known = manager.value_range(single, True, self.loop.header)
            if known is None or (not isinstance(term, Rec) and known[0] < 0):
                return False
        return True

    def _loop_range(self, register: Register) -> tuple[int, int] | None:
        """The values of `register` over the trip count, one more for
        post-increment reads, as signed numbers computed without wrapping."""
        manager = self.recurrences.manager
        start = manager.value_range(register.start, True, self.loop.header)
        if start is None or not self.registers.is_addrec(register):
            return start
        if register.step.terms:
            return None
        count = manager.max_backedge_count(self.loop.header)
        if count is None:
            return None
        step = register.step.constant
        last = [start[0] + step * (count + 1), start[1] + step * (count + 1)]
        return min(start[0], *last), max(start[1], *last)

    def _fits_over_loop(self, register: Register, factor: int = 1) -> bool:
        """Whether `factor` times the values of `register` over the loop fit
        its type as signed numbers."""
        values = self._loop_range(register)
        if values is None:
            return False
        bits = self.registers.bits(register)
        return _fits_signed(values[0] * factor, values[1] * factor, bits)

    def _scaled_sum_fits(self, formula: Formula, offset: int, factor: int) -> bool:
        """Whether `factor` times `formula` plus `offset` cannot wrap over the
        loop, so that the scaled sum is zero just where the sum is. Exact
        products of its parts are not enough: in i8, 4 * (-32 + -32) is
        zero. LLVM checks only the parts; where the range of one is not
        known, the flags that made its product exact are trusted for the
        sum as well, as there."""
        parts = [*formula.base_regs]
        if formula.scaled_reg is not None and formula.scale:
            parts.append(formula.scaled_reg)
        if (
            len(parts) + bool(formula.base_offset + offset + formula.unfolded_offset)
            < 2
        ):
            return True
        low = high = formula.base_offset + offset + formula.unfolded_offset
        bits = 0
        for index, register in enumerate(parts):
            values = self._loop_range(register)
            if values is None:
                return True
            bits = self.registers.bits(register)
            scale = formula.scale if index == len(formula.base_regs) else 1
            low += min(values[0] * scale, values[1] * scale)
            high += max(values[0] * scale, values[1] * scale)
        return _fits_signed(low * factor, high * factor, bits)

    def _no_signed_wrap(self) -> set[Expression]:
        """Recurrences that an `nsw` instruction of the loop computes where a
        wrapped value would be undefined behaviour: it runs every iteration
        and feeds the address of a memory access, as SCEV trusts the flags
        of such instructions (`isSCEVExprNeverPoison`)."""
        if self._nsw is not None:
            return self._nsw
        result: set[Expression] = set()
        for block in self.cfg.ordered(self.blocks):
            if not self.dominators.dominates(block, self.latch):
                continue
            for instruction in block.instructions:
                if not isinstance(instruction, (Add, Sub, Mul, Shl)):
                    continue
                if not instruction.flags & FLAG_NSW:
                    continue
                if not self._feeds_address(instruction):
                    continue
                described = self.recurrences.describe(instruction)
                if described is not None and not described.is_invariant():
                    result.add(described)
        self._nsw = result
        return result

    def _feeds_address(self, value: Instruction) -> bool:
        """Whether `value` is, through PtrAdds, the address of a load or
        store in a block the loop runs every iteration."""
        worklist: list[Value] = [value]
        seen: set[Value] = set()
        while worklist:
            current = worklist.pop()
            if current in seen:
                continue
            seen.add(current)
            for use in current.uses:
                user = use.user
                if not isinstance(user, Instruction):
                    continue
                if _access_type(user, current) is not None:
                    if user.parent in self.blocks and self.dominators.dominates(
                        user.parent, self.latch
                    ):
                        return True
                elif isinstance(user, PtrAdd):
                    worklist.append(user)
        return False

    def _generate_icmp_zero_scales(
        self, use: LSRUse, index: int, base: Formula
    ) -> None:
        if use.kind is not UseKind.ICMP_ZERO:
            return
        type = base.type()
        if type is None:
            return
        bits = type_bits(type)
        assert bits is not None
        if bits > 64:
            return
        if use.min_offset != use.max_offset:
            return
        if any(self.registers.is_pointer(reg) for reg in base.registers()):
            return
        assert base.base_global is None
        for factor in self.factors:
            if wrap(factor, bits) != factor:
                continue
            new_base_offset = base.base_offset * factor
            if new_base_offset != i64(new_base_offset):
                continue
            if (
                not isinstance(type, PointerType)
                and wrap(new_base_offset, bits) != new_base_offset
            ):
                continue
            offset = use.min_offset * factor
            if offset != i64(offset):
                continue
            if not isinstance(type, PointerType) and wrap(offset, bits) != offset:
                continue
            formula = base.copy()
            formula.base_offset = new_base_offset
            if not legal_use(
                self.policy, offset, offset, use.kind, use.access, formula
            ):
                continue
            if not self._scaled_sum_fits(base, use.min_offset, factor):
                continue
            formula.base_offset = i64(formula.base_offset + offset - use.min_offset)
            scaled_regs: list[Register] = []
            for reg in formula.base_regs:
                scaled = self._scalable_compare(reg, factor)
                if scaled is None:
                    break
                scaled_regs.append(scaled)
            else:
                formula.base_regs = scaled_regs
                if formula.scaled_reg is not None:
                    scaled = self._scalable_compare(formula.scaled_reg, factor)
                    if scaled is None:
                        continue
                    formula.scaled_reg = scaled
                if formula.unfolded_offset:
                    unfolded = formula.unfolded_offset * factor
                    if unfolded != i64(unfolded):
                        continue
                    if (
                        not isinstance(type, PointerType)
                        and wrap(unfolded, bits) != unfolded
                    ):
                        continue
                    formula.unfolded_offset = unfolded
                self._insert_formula(use, index, formula)

    def _generate_scales(self, use: LSRUse, index: int, base: Formula) -> None:
        if base.type() is None:
            return
        base = base.copy()
        if base.scale != 0 and not base.unscale():
            return
        assert base.scale == 0
        registers = self.registers
        for factor in self.factors:
            base.scale = factor
            base.has_base_reg = len(base.base_regs) > 1
            if not self._legal(use, base):
                if (
                    use.kind is UseKind.BASIC
                    and legal_use(
                        self.policy,
                        use.min_offset,
                        use.max_offset,
                        UseKind.SPECIAL,
                        use.access,
                        base,
                    )
                    and use.all_fixups_outside_loop
                ):
                    use.kind = UseKind.SPECIAL
                else:
                    continue
            if (
                use.kind is UseKind.ICMP_ZERO
                and not base.has_base_reg
                and base.base_offset == 0
                and base.base_global is None
            ):
                continue
            for i, reg in enumerate(base.base_regs):
                if not registers.is_addrec(reg):
                    continue
                quotient = registers.exact_divide(reg, factor)
                if quotient is None or registers.is_zero(quotient):
                    continue
                formula = base.copy()
                formula.scaled_reg = quotient
                formula.delete_base_reg(i)
                if formula.scale == 1 and not formula.base_regs:
                    continue
                self._insert_formula(use, index, formula)

    def _generate_truncates(self, use: LSRUse, index: int, base: Formula) -> None:
        if base.base_global is not None:
            return
        type = base.type()
        if type is None or isinstance(type, PointerType):
            return
        registers = self.registers
        if any(registers.is_pointer(reg) for reg in base.registers()):
            return
        destination = type_bits(type)
        assert destination is not None
        for source in self.types:
            if source == destination or not self.policy.truncate_free(
                source, destination
            ):
                continue
            formula = base.copy()
            if formula.scaled_reg is not None:
                extended = registers.any_extend(formula.scaled_reg, source)
                if extended is None or registers.is_zero(extended):
                    continue
                formula.scaled_reg = extended
            new_regs: list[Register] = []
            for reg in formula.base_regs:
                extended = registers.any_extend(reg, source)
                if extended is None or registers.is_zero(extended):
                    break
                new_regs.append(extended)
            else:
                formula.base_regs = new_regs
                if not any(
                    self.reg_uses.used_by_others(reg, index)
                    or reg in self.chain_registers
                    for reg in formula.registers()
                ):
                    continue
                formula.canonicalize()
                self._insert_formula(use, index, formula)

    def _generate_cross_use_constant_offsets(self) -> None:
        registers = self.registers
        by_base: dict[Register, dict[int, Register]] = {}
        used_by: dict[Register, set[int]] = {}
        for reg in self.reg_uses.used_by:
            immediate, rest = registers.extract_immediate(reg)
            by_base.setdefault(rest, {})[immediate] = reg
            used_by.setdefault(rest, set()).update(self.reg_uses.indices(reg))
        work: list[tuple[int, int, Register]] = []
        unique: set[tuple[int, int]] = set()
        for rest, immediates in by_base.items():
            if len(immediates) == 1:
                continue
            ordered = sorted(immediates)
            first, last = ordered[0], ordered[-1]
            # (first + last) / 2 rounded towards zero, without overflow.
            average = (first & last) + ((first ^ last) >> 1)
            average += (first ^ last) & ((average % (1 << 64)) >> 63)
            lower = next((imm for imm in ordered if imm >= average), None)
            for immediate in ordered:
                original = immediates[immediate]
                if (
                    registers.constant_value(original) is None
                    and len(used_by[rest]) == 1
                ):
                    continue
                for other in (first, last, lower):
                    if other is None or other == immediate:
                        continue
                    difference = i64(immediate - other)
                    for use_index in sorted(self.reg_uses.indices(original)):
                        if (use_index, difference) not in unique:
                            unique.add((use_index, difference))
                            work.append((use_index, difference, original))
        for use_index, immediate, original in work:
            use = self.uses[use_index]
            bits = registers.bits(original)
            for position in range(len(use.formulae)):
                formula = use.formulae[position].copy()
                formula.unscale()
                if formula.scaled_reg == original:
                    offset = i64(formula.base_offset + immediate * formula.scale)
                    if formula.references(registers.constant(bits, -offset)):
                        continue
                    new = formula.copy()
                    new.base_offset = offset
                    if not self._legal(use, new):
                        continue
                    new.scaled_reg = registers.add_constant(original, -immediate)
                    constant = registers.constant_value(new.scaled_reg)
                    if (
                        constant is not None
                        and (constant < 0) != (new.base_offset < 0)
                        and (abs(constant) * formula.scale) % (1 << bits)
                        <= abs(new.base_offset)
                    ):
                        continue
                    new.canonicalize()
                    self._insert_formula(use, use_index, new)
                    continue
                for n, reg in enumerate(formula.base_regs):
                    if reg != original:
                        continue
                    new = formula.copy()
                    new.base_offset = i64(new.base_offset + immediate)
                    if not self._legal(use, new):
                        unfolded = i64(new.unfolded_offset + immediate)
                        if not self.policy.legal_add_immediate(unfolded):
                            continue
                        new = formula.copy()
                        new.unfolded_offset = unfolded
                    new.base_regs[n] = registers.add_constant(reg, -immediate)
                    if self._worse_constant(new):
                        continue
                    new.canonicalize()
                    self._insert_formula(use, use_index, new)
                    break

    def _worse_constant(self, formula: Formula) -> bool:
        """A constant in a register that, added to the immediate, would come
        closer to zero than the immediate alone."""
        base_offset = formula.base_offset
        for reg in formula.base_regs:
            constant = self.registers.constant_value(reg)
            if constant is None:
                continue
            bits = self.registers.bits(reg)
            total = wrap(constant + base_offset, bits)
            if abs(total) < abs(base_offset) and _trailing_zeros(
                total, bits
            ) >= _trailing_zeros(base_offset, 64):
                return True
        return False

    def _generate_all_reuse_formulae(self) -> None:
        for index, use in enumerate(self.uses):
            for position in range(len(use.formulae)):
                self._generate_reassociations(use, index, use.formulae[position])
            for position in range(len(use.formulae)):
                self._generate_combinations(use, index, use.formulae[position])
        for index, use in enumerate(self.uses):
            for position in range(len(use.formulae)):
                self._generate_symbolic_offsets(use, index, use.formulae[position])
            for position in range(len(use.formulae)):
                self._generate_constant_offsets(use, index, use.formulae[position])
            for position in range(len(use.formulae)):
                self._generate_icmp_zero_scales(use, index, use.formulae[position])
            for position in range(len(use.formulae)):
                self._generate_scales(use, index, use.formulae[position])
        for index, use in enumerate(self.uses):
            for position in range(len(use.formulae)):
                self._generate_truncates(use, index, use.formulae[position])
        self._generate_cross_use_constant_offsets()

    # Narrowing the search space.

    def _filter_out_undesirable_dedicated_registers(self) -> None:
        visited: set[Register] = set()
        loser_regs: set[Register] = set()
        for index, use in enumerate(self.uses):
            best: dict[frozenset[tuple[Register, int]], int] = {}
            changed = False
            position = 0
            while position < len(use.formulae):
                formula = use.formulae[position]
                cost = self._new_cost()
                self._rate_formula(cost, formula, {}, visited, use, loser_regs)
                if not cost.is_loser():
                    shared: dict[Register, int] = {}
                    for reg in formula.registers():
                        if self.reg_uses.used_by_others(reg, index):
                            shared[reg] = shared.get(reg, 0) + 1
                    key = frozenset(shared.items())
                    best_position = best.get(key)
                    if best_position is None:
                        best[key] = position
                        position += 1
                        continue
                    best_cost = self._new_cost()
                    self._rate_formula(
                        best_cost, use.formulae[best_position], {}, visited, use
                    )
                    if self.policy.cost_less(cost, best_cost):
                        use.formulae[position], use.formulae[best_position] = (
                            use.formulae[best_position],
                            use.formulae[position],
                        )
                use.delete_formula(position)
                changed = True
            if changed:
                use.recompute_regs(index, self.reg_uses)

    def _complexity(self) -> int:
        power = 1
        for use in self.uses:
            size = len(use.formulae)
            if size >= COMPLEXITY_LIMIT:
                return COMPLEXITY_LIMIT
            power *= size
            if power >= COMPLEXITY_LIMIT:
                break
        return power

    def _narrow_by_detecting_supersets(self) -> None:
        if self._complexity() < COMPLEXITY_LIMIT:
            return
        registers = self.registers
        for index, use in enumerate(self.uses):
            changed = False
            position = 0
            while position < len(use.formulae):
                formula = use.formulae[position]
                deleted = False
                for i, reg in enumerate(formula.base_regs):
                    constant = registers.constant_value(reg)
                    unknown = registers.unknown_value(reg)
                    new = formula.copy()
                    if constant is not None:
                        new.base_offset = i64(new.base_offset + constant)
                    elif (
                        isinstance(unknown, GlobalValue) and formula.base_global is None
                    ):
                        new.base_global = unknown
                    else:
                        continue
                    del new.base_regs[i]
                    if use.has_formula_with_same_regs(new):
                        use.delete_formula(position)
                        deleted = changed = True
                        break
                if not deleted:
                    position += 1
            if changed:
                use.recompute_regs(index, self.reg_uses)

    def _delete_use(self, index: int) -> None:
        last = len(self.uses) - 1
        if index != last:
            self.uses[index] = self.uses[last]
        self.uses.pop()
        self.reg_uses.swap_and_drop_use(index, last)

    def _narrow_by_collapsing_unrolled_code(self) -> None:
        if self._complexity() < COMPLEXITY_LIMIT:
            return
        candidates = _UnrolledUses(self.uses)
        index = 0
        while index < len(self.uses):
            use = self.uses[index]
            deleted = False
            for formula in use.formulae:
                if formula.base_offset == 0 or formula.scale not in (0, 1):
                    continue
                target_index = candidates.find(index, use, formula)
                if target_index is None:
                    continue
                target = self.uses[target_index]
                if not self._reconcile_new_offset(
                    target, formula.base_offset, False, use.kind, use.access
                ):
                    continue
                target.all_fixups_outside_loop &= use.all_fixups_outside_loop
                for fixup in use.fixups:
                    fixup.offset = i64(fixup.offset + formula.base_offset)
                    target.push_fixup(fixup)
                changed = False
                position = 0
                while position < len(target.formulae):
                    other = target.formulae[position]
                    if not self._legal(target, other):
                        candidates.delete_formula(target_index, target, other)
                        target.delete_formula(position)
                        changed = True
                    else:
                        position += 1
                if changed:
                    target.recompute_regs(target_index, self.reg_uses)
                candidates.swap_remove(index)
                self._delete_use(index)
                deleted = True
                break
            if not deleted:
                index += 1

    def _narrow_by_filter_same_scaled_reg(self) -> None:
        if self._complexity() < COMPLEXITY_LIMIT:
            return
        visited: set[Register] = set()
        count = len(self.uses)
        for index, use in enumerate(self.uses):

            def better(a: Formula, b: Formula) -> bool:
                regs_a = sum(
                    count - len(self.reg_uses.indices(reg)) + 1 for reg in a.base_regs
                )
                regs_b = sum(
                    count - len(self.reg_uses.indices(reg)) + 1 for reg in b.base_regs
                )
                if regs_a != regs_b:
                    return regs_a < regs_b
                cost_a, cost_b = self._new_cost(), self._new_cost()
                self._rate_formula(cost_a, a, {}, visited, use)  # noqa: B023
                self._rate_formula(cost_b, b, {}, visited, use)  # noqa: B023
                return self.policy.cost_less(cost_a, cost_b)

            best: dict[tuple[Register, int], int] = {}
            changed = False
            position = 0
            while position < len(use.formulae):
                formula = use.formulae[position]
                if formula.scaled_reg is None:
                    position += 1
                    continue
                key = (formula.scaled_reg, formula.scale)
                best_position = best.get(key)
                if best_position is None:
                    best[key] = position
                    position += 1
                    continue
                if better(formula, use.formulae[best_position]):
                    use.formulae[position], use.formulae[best_position] = (
                        use.formulae[best_position],
                        use.formulae[position],
                    )
                use.delete_formula(position)
                changed = True
            if changed:
                use.recompute_regs(index, self.reg_uses)

    def _narrow_by_merging_uses_outside_loop(self) -> None:
        if self._complexity() < COMPLEXITY_LIMIT:
            return
        index = 0
        while index < len(self.uses):
            use = self.uses[index]
            if (
                not use.all_fixups_outside_loop
                or not use.formulae
                or use.kind is UseKind.ICMP_ZERO
            ):
                index += 1
                continue
            this = use.formulae[0]
            merge: LSRUse | None = None
            for other in self.uses:
                if other.all_fixups_outside_loop or other.kind is UseKind.ICMP_ZERO:
                    continue
                if not other.formulae:
                    continue
                if any(
                    not legal_use(
                        self.policy,
                        use.min_offset,
                        use.max_offset,
                        other.kind,
                        other.access,
                        formula,
                    )
                    for formula in other.formulae
                ):
                    continue
                first = other.formulae[0]
                if (
                    this.base_regs == first.base_regs
                    and this.scaled_reg == first.scaled_reg
                    and this.base_global is first.base_global
                    and this.scale == first.scale
                    and this.unfolded_offset == first.unfolded_offset
                    and this.base_offset == first.base_offset
                ):
                    merge = other
                    break
            if merge is None:
                index += 1
                continue
            for fixup in use.fixups:
                merge.push_fixup(fixup)
            self._delete_use(index)

    def _simpler_base_for_target(
        self, best: Register, register: Register, access: Type | None
    ) -> bool:
        if best.type != register.type or best.base is not register.base:
            return False
        if best.step != register.step:
            return False
        difference = self.recurrences.add(best.start, register.start, -1)
        if difference.terms:
            return False
        value = i64(difference.constant)
        return self.policy.legal_addressing_mode(
            access, None, value, True, 0
        ) and not self.policy.legal_addressing_mode(access, None, i64(-value), True, 0)

    def _narrow_by_picking_winner_regs(self) -> None:
        taken: set[Register] = set()
        while self._complexity() >= COMPLEXITY_LIMIT:
            best: Register | None = None
            best_count = 0
            for reg in self.reg_uses.used_by:
                if reg in taken:
                    continue
                count = len(self.reg_uses.indices(reg))
                if best is None:
                    best, best_count = reg, count
                    continue
                if count > best_count:
                    best, best_count = reg, count
                if count == best_count:
                    indices = self.reg_uses.indices(reg)
                    first = min(indices) if indices else -1
                    if (
                        first >= 0
                        and self.uses[first].kind is UseKind.ADDRESS
                        and self._simpler_base_for_target(
                            best, reg, self.uses[first].access
                        )
                    ):
                        best, best_count = reg, count
            assert best is not None
            taken.add(best)
            for index, use in enumerate(self.uses):
                if best not in use.regs:
                    continue
                changed = False
                position = 0
                while position < len(use.formulae):
                    if not use.formulae[position].references(best):
                        use.delete_formula(position)
                        changed = True
                        assert use.formulae
                    else:
                        position += 1
                if changed:
                    use.recompute_regs(index, self.reg_uses)

    def _narrow_search_space(self) -> None:
        self._narrow_by_detecting_supersets()
        self._narrow_by_collapsing_unrolled_code()
        if self._complexity() >= COMPLEXITY_LIMIT:
            self._filter_out_undesirable_dedicated_registers()
        self._narrow_by_filter_same_scaled_reg()
        self._narrow_by_merging_uses_outside_loop()
        self._narrow_by_picking_winner_regs()

    # The solver.

    def _solve(self) -> tuple[list[Formula], Cost] | None:
        solution: list[Formula] = []
        best_cost = self._new_cost()
        best_cost.lose()
        workspace: list[Formula] = []
        visited: set[Register] = set()

        def recurse(current: Cost, current_regs: dict[Register, None]) -> None:
            nonlocal solution, best_cost
            use = self.uses[len(workspace)]
            required = [reg for reg in current_regs if reg in use.regs]
            for formula in use.formulae:
                to_find = min(formula.num_regs(), len(required))
                for reg in required:
                    if formula.references(reg):
                        to_find -= 1
                        if to_find == 0:
                            break
                if to_find != 0:
                    continue
                new_cost = current.copy()
                new_regs = dict(current_regs)
                self._rate_formula(new_cost, formula, new_regs, visited, use)
                if self.policy.cost_less(new_cost, best_cost):
                    workspace.append(formula)
                    if len(workspace) != len(self.uses):
                        recurse(new_cost, new_regs)
                        if formula.num_regs() == 1 and len(workspace) == 1:
                            visited.add(formula.registers()[0])
                    else:
                        best_cost = new_cost
                        solution = list(workspace)
                    workspace.pop()

        recurse(self._new_cost(), {})
        if not solution:
            return None
        return solution, best_cost

    # Driver.

    # IV chains.

    def _expression_base(self, expression: Expression) -> object:
        """`getExprBase`: the most complex operand an expression is based on,
        so that chains only link users of one object; None for a constant."""
        if expression.base is not None:
            return expression.base
        start = expression.start
        terms = start.terms
        if not terms:
            return None
        if len(terms) == 1 and not start.constant:
            term, factor = terms[0]
            if factor == 1 and isinstance(term, Extended):
                value = term.value
                if isinstance(value, Value):
                    return value
        # The rightmost operand in SCEV's order that is no product.
        ordered = sorted(terms, key=lambda item: _complexity(item[0], item[1]))
        for term, factor in reversed(ordered):
            if factor == 1:
                return term
        return expression

    def _high_cost_expansion(self, expression: Expression) -> bool:
        """`isHighCostExpansion`: quotients and recurrences of other loops
        that no phi computes are expensive; sums and scaled values are not."""
        registers = self.registers
        for term, _ in expression.start.terms:
            if isinstance(term, Quotient):
                return True
            if isinstance(term, Rec):
                zero = self.recurrences.linear(term.start.bits)
                single = Expression(
                    IntegerType(term.start.bits),
                    self.recurrences.linear(term.start.bits, 0, [(term, 1)]),
                    zero,
                )
                if not self._existing_phi(single, term):
                    return True
        return registers.is_addrec(expression)

    def _chain_instruction(
        self,
        chains: list[Chain],
        user: Instruction,
        operand: Instruction,
        processed: set[Instruction],
    ) -> None:
        """`ChainInstruction`: add `user` to a chain, or start one."""
        wide = _wide_operand(operand)
        described = self.recurrences.describe(wide)
        if described is None:
            return
        base = self._expression_base(described)
        chain: Chain | None = None
        increment: Expression | None = None
        for candidate in chains:
            if candidate.base != base:
                continue
            previous = _wide_operand(candidate.increments[-1].operand)
            if previous.type != wide.type:
                continue
            if isinstance(user, Phi) and isinstance(candidate.increments[-1].user, Phi):
                continue
            previous_expression = self.recurrences.describe(previous)
            if previous_expression is None:
                continue
            difference = self.registers.add(described, previous_expression, -1)
            if difference is None or not difference.is_invariant():
                continue
            if self._profitable_increment(candidate, described, difference):
                chain, increment = candidate, difference
                break
        if chain is None:
            if isinstance(user, Phi) or len(chains) >= MAX_CHAINS:
                return
            if described.is_invariant():
                return
            increment = described
            chain = Chain([ChainIncrement(user, operand, described)], base)
            chains.append(chain)
        else:
            assert increment is not None
            chain.increments.append(ChainIncrement(user, operand, increment))
        if not self.registers.is_zero(increment):
            chain.far_users |= chain.near_users
            chain.near_users = set()
        links = {link.user for link in chain.increments}
        for use in operand.uses:
            other = use.user
            if not isinstance(other, Instruction) or other in links:
                continue
            if other in processed and self._scev_described(other):
                continue
            chain.near_users.add(other)
        chain.far_users.discard(user)

    def _profitable_increment(
        self, chain: Chain, expression: Expression, increment: Expression
    ) -> bool:
        if self.registers.constant_value(increment) is None:
            head = self.recurrences.describe(_wide_operand(chain.increments[0].operand))
            if head is not None:
                from_head = self.registers.add(expression, head, -1)
                if (
                    from_head is not None
                    and self.registers.constant_value(from_head) is not None
                ):
                    return False
        return not self._high_cost_expansion(increment)

    def _scev_described(self, instruction: Instruction) -> bool:
        """Whether SCEV describes `instruction` by its operands rather than
        as an opaque value."""
        bits = type_bits(instruction.type)
        if bits is None:
            return False
        described = self.recurrences.describe_any(instruction)
        opaque = described is None or (
            described.step.is_zero()
            and (
                described.base is instruction
                if described.base is not None
                else described.start
                == self.recurrences.linear(bits, 0, [(instruction, 1)])
            )
        )
        if isinstance(instruction, Phi):
            return not opaque
        return not opaque or _scev_models(instruction)

    def _profitable_chain(self, chain: Chain) -> bool:
        """`isProfitableChain`: fewer registers chained than not."""
        if len(chain.increments) < 2 or chain.far_users:
            return False
        cost = 1
        tail = chain.increments[-1].user
        if (
            isinstance(tail, Phi)
            and self.recurrences.describe(tail) == chain.increments[0].increment
        ):
            cost -= 1
        last: Expression | None = None
        constants = variables = reused = 0
        for link in chain.increments[1:]:
            increment = link.increment
            if self.registers.is_zero(increment):
                continue
            if self.registers.constant_value(increment) is not None:
                constants += 1
                continue
            if increment == last:
                reused += 1
            else:
                variables += 1
            last = increment
        if constants > 1:
            cost -= 1
        cost += variables
        cost -= reused
        return cost < 0

    def _collect_chains(self, processed: set[Instruction]) -> None:
        """`CollectChains`: along the blocks from the header to the latch
        that every iteration runs, users of counters that differ by an
        invariant increment."""
        path: list[BasicBlock] = []
        block: BasicBlock | None = self.latch
        header = self.loop.header
        while block is not None and block is not header:
            path.append(block)
            block = self.dominators.immediate_dominator(block)
        path.append(header)
        chains: list[Chain] = []
        for block in reversed(path):
            for instruction in block.instructions:
                if isinstance(instruction, Phi) or instruction not in processed:
                    continue
                if self._scev_described(instruction):
                    continue
                for chain in chains:
                    chain.near_users.discard(instruction)
                seen: set[Instruction] = set()
                for operand in instruction.operands:
                    if not isinstance(operand, Instruction) or operand in seen:
                        continue
                    described = self.recurrences.describe(operand)
                    if described is None or described.is_invariant():
                        continue
                    seen.add(operand)
                    self._chain_instruction(chains, instruction, operand, processed)
        for phi in header.instructions:
            if not isinstance(phi, Phi):
                break
            if type_bits(phi.type) is None:
                continue
            incoming = phi.operands[phi.operands.index(self.latch) - 1]
            if isinstance(incoming, Instruction):
                self._chain_instruction(chains, phi, incoming, processed)
        self.chains = [chain for chain in chains if self._profitable_chain(chain)]
        for chain in self.chains:
            chain.source = self._chain_source(chain)
            if chain.source is not None:
                self.chain_registers.add(chain.increments[0].increment)
        for chain in self.chains:
            for link in chain.increments[1:]:
                self.chained.add((link.user, link.operand))

    def plan(self) -> LSRPlan | None:
        processed: set[Instruction] = set()
        self.counter_uses = []
        self.unreachable_uses = []
        for use in collect_uses(self.recurrences, self.cfg.positions(), processed):
            if self._reachable_use(use):
                self.counter_uses.append(use)
            else:
                self.unreachable_uses.append(use)
        if not self.counter_uses or len(self.counter_uses) > MAX_IV_USERS:
            return None
        self._optimize_shadow_iv()
        self._optimize_loop_term_cond()
        for use in self.counter_uses:
            if not use.post_increment and self._should_use_post_increment(use):
                use.post_increment = True
        # x86 counts registers as LSR's major cost, which enables chains.
        self._collect_chains(processed)
        self._collect_interesting_types_and_factors()
        self._collect_fixups_and_initial_formulae()
        self._collect_loop_invariant_fixups_and_formulae()
        if not self.uses:
            return None
        if DEBUG:
            print(f"LSR on loop %{self.loop.header.name}:")
            for use in self.uses:
                print(f"  {_format_use(use)}")
                for formula in use.formulae:
                    print(f"    {formula.format(self.registers)}")
        with self.recurrences.manager.memoize_additions():
            self._generate_all_reuse_formulae()
        self._filter_out_undesirable_dedicated_registers()
        self._narrow_search_space()
        result = self._solve()
        if result is None:
            return None
        solution, cost = result
        return LSRPlan(
            self.loop,
            self.preheader,
            self.latch,
            self.recurrences,
            self.registers,
            self.uses,
            solution,
            cost,
            self.increment_position,
            self.counter_uses,
            self.chains,
        )

    # Rewriting: ImplementSolution.

    def implement(self, plan: LSRPlan) -> None:
        """`ImplementSolution()` and the cleanup of `ReduceLoopStrength()`:
        rewrite every fixup with its use's formula, materialize the chains,
        and remove what became dead."""
        header = self.loop.header
        expander = Expander(self.recurrences.manager, self.dominators, self.fresh_name)
        expander.increment_positions[header] = self.increment_position
        expander.shared_poison = self._shared_poison(plan)
        self.expander = expander
        self._remember_tested_invariants()
        dead = self.dead
        for use in [*self.unreachable_uses, *self.counter_uses]:
            self._poison_unreachable_operands(use, dead)
        for use, formula in zip(self.uses, plan.solution, strict=True):
            for fixup in use.fixups:
                self._rewrite(use, fixup, formula, dead)
        for chain in self.chains:
            self._generate_chain(chain, dead)
        _delete_dead(dead)
        expander.sink_joined_increments()
        self._move_increments()
        _delete_dead_phis(header)
        self._replace_congruent_phis()
        _delete_dead_phis(header)
        if self._rewrite_exit_values():
            _delete_dead_phis(header)
        remove_trivial_phis(self.lcssa_phis)

    def _remember_tested_invariants(self) -> None:
        """Preserve already tested trip counts instead of rebuilding their
        arithmetic at a different width in the preheader. A branch consuming
        an icmp of the value proves it non-poison on every following path.
        """
        block = self.dominators.immediate_dominator(self.loop.header)
        while block is not None:
            branch = block.terminator()
            if isinstance(branch, Br) and len(branch.operands) == 3:
                condition = branch.operands[0]
                if isinstance(condition, ICmp):
                    for value in condition.operands:
                        if (
                            not isinstance(value, Instruction)
                            or value.parent in self.blocks
                            or type_bits(value.type) is None
                        ):
                            continue
                        expression = self.recurrences.describe(value)
                        if expression is not None and expression.is_invariant():
                            self.expander.remember_tested(
                                node_of(
                                    expression, self.loop.header, self.expander.manager
                                ),
                                value,
                                block,
                            )
            block = self.dominators.immediate_dominator(block)

    # Exit values: rewriteLoopExitValues in its UnusedIndVarInLoop mode.

    def _exact_exit_count(self, exiting: BasicBlock) -> Linear | None:
        """How often the back edge is taken before the loop leaves through
        `exiting`, where its test compares a counter with an invariant for
        equality: `(bound - start) * step` for a step of 1 or -1, which
        cannot pass the bound, as SCEV's `howFarToZero` has it."""
        branch = exiting.terminator()
        if not isinstance(branch, Br) or len(branch.operands) != 3:
            return None
        condition, if_true, if_false = branch.operands
        if not isinstance(condition, ICmp):
            return None
        blocks = self.blocks
        leaves_on_equal = (
            condition.pred is Predicate.EQ
            and if_true not in blocks
            and if_false in blocks
        ) or (
            condition.pred is Predicate.NE
            and if_false not in blocks
            and if_true in blocks
        )
        if not leaves_on_equal:
            return None
        counter = self.recurrences.describe(condition.operands[0])
        bound = self.recurrences.describe(condition.operands[1])
        if counter is None or bound is None:
            return None
        if counter.is_invariant():
            counter, bound = bound, counter
        if counter.is_invariant() or not bound.is_invariant():
            return None
        if counter.step.terms or counter.step.constant not in (1, -1):
            return None
        if counter.base is not bound.base:
            return None
        distance = self.recurrences.add(bound.start, counter.start, -1)
        return self.recurrences.scale(distance, counter.step.constant)

    def _rewrite_exit_values(self) -> bool:
        """An exit phi reading a counter that the loop uses for nothing else
        but its own update gets the counter's value at the exit instead,
        computed from the exit count where that is cheap; the counter then
        dies."""
        blocks = self.blocks
        exits = {
            successor
            for block in blocks
            for successor in block.successors()
            if successor not in blocks
        }
        if len(exits) != 1:
            return False
        (exit_block,) = exits
        changed = False
        for phi in [inst for inst in exit_block.instructions if isinstance(inst, Phi)]:
            if not phi.uses or type_bits(phi.type) is None:
                continue
            for index in range(0, len(phi.operands), 2):
                value = phi.operands[index]
                exiting = phi.operands[index + 1]
                assert isinstance(exiting, BasicBlock)
                if not isinstance(value, Instruction) or value.parent not in blocks:
                    continue
                if not self._only_counts(value, phi):
                    continue
                described = self.recurrences.describe(value)
                if described is None or described.is_invariant():
                    continue
                if described.step.terms:
                    continue
                count = self._exact_exit_count(exiting)
                if count is None or count.bits != described.start.bits:
                    continue
                final = self.recurrences.add(
                    described.start, count, described.step.constant
                )
                exit_value = Expression(
                    described.type,
                    final,
                    self.recurrences.linear(final.bits),
                    described.base,
                )
                if _expansion_cost(exit_value) > 4:
                    continue
                before = (
                    self.expander._first_insertion(value.parent)
                    if isinstance(value, Phi)
                    else value
                )
                expanded = self.expander.expand(
                    node_of(exit_value, self.loop.header, self.expander.manager), before
                )
                expanded = self.expander.convert(expanded, phi.type, before)
                set_operand(phi, index, expanded)
                changed = True
        return changed

    def _only_counts(self, value: Instruction, exit_phi: Phi) -> bool:
        """Whether `value` is a counter's phi or update that nothing in the
        loop uses but the other of the two, `checkIsIndPhi` and the rest of
        the UnusedIndVarInLoop test."""
        header = self.loop.header
        if isinstance(value, Phi):
            if value.parent is not header:
                return False
            update = value.operands[value.operands.index(self.latch) - 1]
            phi = value
        else:
            if not isinstance(value, (Add, Sub, PtrAdd)):
                return False
            phis = {
                use.user
                for use in value.uses
                if isinstance(use.user, Phi) and use.user.parent is header
            }
            if len(phis) != 1:
                return False
            (phi,) = phis
            update = value
        if not isinstance(update, (Add, Sub, PtrAdd)) or update.operands[0] is not phi:
            return False
        # Replacing either exit value only pays if both halves of the
        # recurrence disappear. Address uses of the phi keep the update
        # alive too, even when the exit reads only the update (and vice versa).
        # Debug records keep nothing alive (LLVM's `isInstructionTriviallyDead`).
        return all(
            use.user is update
            or use.user is exit_phi
            or isinstance(use.user, DbgRecord)
            for use in phi.uses
        ) and all(
            use.user is phi or use.user is exit_phi or isinstance(use.user, DbgRecord)
            for use in update.uses
        )

    def _formula_type(self, formula: Formula, operand_type: Type) -> Type:
        """LLVM's `Ty` in `Expand()`: the formula's type, or the operand's
        where they have the same width."""
        type = formula.type()
        if type is None:
            return operand_type
        if type_bits(type) == type_bits(operand_type):
            return operand_type
        return type

    def _expand_fixup(
        self, use: LSRUse, fixup: Fixup, formula: Formula, before: Instruction
    ) -> Value:
        """`Expand()`: materialize `formula` plus the fixup's offset right
        before `before`; for an ICmpZero use also set the compare's other
        operand."""
        expander = self.expander
        header = self.loop.header
        operand_type = fixup.operand.type
        type = self._formula_type(formula, operand_type)
        bits = type_bits(type)
        assert bits is not None
        integer = IntegerType(bits)
        if use.kind is UseKind.ICMP_ZERO and isinstance(operand_type, PointerType):
            operand_type = integer
            type = integer
        expander.post_increment = {header} if fixup.post_increment else set()

        def unknown(value: Value) -> Node:
            return UnknownNode(value.type, value)

        def total(nodes: list[Node], as_type: Type) -> Node:
            if len(nodes) == 1:
                return nodes[0]
            pointer = next(
                (n.type for n in nodes if isinstance(n.type, PointerType)), None
            )
            return AddNode(pointer or as_type, tuple(nodes))

        # A recurrence of the loop never takes values that vary in it; the
        # initial formula keeps them in a register of their own.
        assert not any(
            self.registers.is_addrec(reg) and self.recurrences.varies(reg)
            for reg in formula.registers()
        )
        operands: list[Node] = []
        for reg in formula.base_regs:
            node = node_of(reg, header, self.expander.manager)
            kept = (
                self._compared_invariant(fixup, node)
                if use.kind is UseKind.ICMP_ZERO
                else None
            )
            operands.append(unknown(kept or expander.expand(node, before)))
        compare_scaled: Value | None = None
        if formula.scale:
            scaled_reg = formula.scaled_reg
            assert scaled_reg is not None
            scaled_node = node_of(scaled_reg, header, self.expander.manager)
            kept = (
                self._compared_invariant(fixup, scaled_node)
                if use.kind is UseKind.ICMP_ZERO
                else None
            )
            scaled = kept or expander.expand(scaled_node, before)
            if use.kind is UseKind.ICMP_ZERO:
                if formula.scale == 1:
                    operands.append(unknown(scaled))
                else:
                    assert formula.scale == -1
                    compare_scaled = scaled
            else:
                if (
                    operands
                    and use.kind is UseKind.ADDRESS
                    and self._completely_folded(use, formula)
                ):
                    flushed = expander.expand(total(operands, type), before)
                    operands = [unknown(flushed)]
                scaled_term: Node = unknown(scaled)
                if formula.scale != 1:
                    scaled_bits = type_bits(scaled.type)
                    assert scaled_bits is not None
                    scaled_term = MulNode(scaled.type, formula.scale, scaled_term)
                operands.append(scaled_term)
        if formula.base_global is not None:
            if operands:
                flushed = expander.expand(total(operands, integer), before)
                operands = [unknown(expander.convert(flushed, integer, before))]
            operands.append(unknown(formula.base_global))
        if operands:
            flushed = expander.expand(total(operands, type), before)
            operands = [unknown(flushed)]
        offset = i64(formula.base_offset + fixup.offset)
        # Whether this side of the compare is the formula negated.
        negated = False
        if offset:
            if use.kind is UseKind.ICMP_ZERO:
                # A negated immediate on the compare's other side.
                if compare_scaled is None:
                    compare_scaled = self.constants.integer(
                        integer, wrap(-offset, bits)
                    )
                else:
                    # -scaled + offset + unfolded == 0 compares as
                    # scaled - unfolded == offset; legality rules out a base
                    # register here.
                    assert not operands
                    operands.append(unknown(compare_scaled))
                    compare_scaled = self.constants.integer(integer, wrap(offset, bits))
                    negated = True
            else:
                operands.append(ConstantNode(integer, wrap(offset, bits)))
        if formula.unfolded_offset:
            unfolded = -formula.unfolded_offset if negated else formula.unfolded_offset
            operands.append(ConstantNode(integer, wrap(unfolded, bits)))
        if not operands:
            operands.append(ConstantNode(integer, 0))
        full = expander.expand(total(operands, type), before)
        full = expander.convert(full, type, before)
        expander.post_increment = set()
        if use.kind is UseKind.ICMP_ZERO:
            compare = fixup.user
            assert isinstance(compare, ICmp)
            other = 1 if compare.operands[0] is fixup.operand else 0
            if formula.scale == -1:
                assert compare_scaled is not None
                value = expander.convert(compare_scaled, operand_type, before)
            else:
                constant = self.constants.integer(integer, wrap(-offset, bits))
                value = expander.convert(constant, operand_type, before)
            set_operand(compare, other, value)
        return full

    def _compared_node(self, value: Value) -> Node | None:
        """The description of `value`, an operand of an exit compare, where
        it is an instruction outside the loop without recurrences."""
        if not isinstance(value, Instruction) or value.parent in self.blocks:
            return None
        expression = self.recurrences.describe(value)
        if expression is None or not expression.is_invariant():
            return None
        node = node_of(expression, self.loop.header, self.expander.manager)
        return None if contains_recurrence(node) else node

    def _compared_invariant(self, fixup: Fixup, node: Node) -> Value | None:
        """An existing value that computes `node`, for the compare of
        `fixup`, as `FindValueInExprValueMap()` finds one by its SCEV before
        the expander builds anything; a rebuilt expression lacks the
        original's flags, so the scan for identical instructions misses it.
        As there in LSR's mode, an expression with a recurrence is always
        built. The first such value in program order that dominates the
        compare and computes `node` without poison-generating flags serves,
        as LLVM's first value of the SCEV does (`_existing_value()`).
        Failing that, the compare keeps its own operand where that computes
        `node`: it reads it there now, so that adds no poison either."""
        if contains_recurrence(node):
            return None
        compare = fixup.user
        assert isinstance(compare, ICmp)
        existing = self._existing_value(node, compare)
        if existing is not None:
            return existing
        for operand in compare.operands:
            if self._compared_node(operand) == node:
                return operand
        return None

    def _existing_value(self, node: Node, compare: ICmp) -> Instruction | None:
        """An instruction outside the loop, available at `compare`, that
        computes `node` from its leaves without poison-generating flags;
        the first in program order. Our analysis keeps no map from
        descriptions to values, so the search walks up from the leaves
        through their users, at most four deep and 64 values."""
        leaves = unknown_values(node)
        found: list[Instruction] = []
        seen: set[Instruction] = set()
        # In walk order: describing users ranks new terms, and the bound on
        # `seen` decides which are looked at.
        # Describing one takes all it is computed from, a whole function of
        # merges at worst, so the other conditions come first.
        frontier: list[Value] = list(leaves)
        for _ in range(4):
            upper: list[Value] = []
            for value in frontier:
                for use in value.uses:
                    user = use.user
                    if not isinstance(user, Instruction) or user in seen:
                        continue
                    if len(seen) >= 64:
                        break
                    seen.add(user)
                    if user.parent is None or user.parent in self.blocks:
                        continue
                    upper.append(user)
                    if (
                        user.type == node.type
                        and self.expander.dominates(user, compare)
                        and _flag_free(user, leaves)
                        and self._compared_node(user) == node
                    ):
                        found.append(user)
            frontier = upper
        if not found:
            return None
        blocks = {block: index for index, block in enumerate(compare.parent.parent)}
        positions = [
            (blocks[value.parent], value.parent.instructions.index(value), number)
            for number, value in enumerate(found)
        ]
        return found[min(positions)[2]]

    def _rewrite(
        self, use: LSRUse, fixup: Fixup, formula: Formula, dead: list[Value]
    ) -> None:
        """`Rewrite()`."""
        user = fixup.user
        if isinstance(user, Phi):
            self._rewrite_phi(use, fixup, formula)
        else:
            compare_side = None
            if use.kind is UseKind.ICMP_ZERO:
                compare_side = 0 if user.operands[0] is fixup.operand else 1
                # The expansion replaces the compare's other side too.
                dead.append(user.operands[1 - compare_side])
            value = self._expand_fixup(use, fixup, formula, user)
            operand_type = fixup.operand.type
            if value.type != operand_type and not (
                use.kind is UseKind.ICMP_ZERO and isinstance(operand_type, PointerType)
            ):
                value = self.expander.convert(value, operand_type, user)
            if compare_side is not None:
                set_operand(user, compare_side, value)
            else:
                self.expanded_operands[user, fixup.operand] = value
                for index, operand in enumerate(user.operands):
                    if operand is fixup.operand:
                        set_operand(user, index, value)
        dead.append(fixup.operand)

    def _rewrite_phi(self, use: LSRUse, fixup: Fixup, formula: Formula) -> None:
        """`RewriteForPHI()`: expand at the end of each incoming block, once
        per block, splitting a critical edge first. LLVM splits an unwind
        edge with `SplitLandingPadPredecessors()`, which gives the new block
        a landing pad of its own; we expand in front of the invoke there,
        on both of its edges. A formula that reads the result of the invoke
        that ends an incoming block cannot go in front of it: the normal
        edge is split for it."""
        phi = fixup.user
        assert isinstance(phi, Phi)
        inserted: dict[BasicBlock, Value] = {}
        index = 0
        while index < len(phi.operands):
            if phi.operands[index] is not fixup.operand:
                index += 2
                continue
            block = phi.operands[index + 1]
            assert isinstance(block, BasicBlock)
            incoming = len(phi.operands) // 2
            phi_header = phi.parent in self.recurrences.manager.loops
            if (
                incoming != 1
                and len(set(block.successors())) > 1
                and not phi_header
                and not _is_landing_block(phi.parent)
            ):
                block = self._split_edge(block, phi.parent)
            else:
                terminator = block.terminator()
                if isinstance(terminator, Invoke) and _formula_reads(
                    formula, terminator
                ):
                    block = self._split_edge(block, phi.parent)
            value = inserted.get(block)
            if value is None:
                terminator = block.terminator()
                value = self._expand_fixup(use, fixup, formula, terminator)
                if value.type != fixup.operand.type:
                    value = self.expander.convert(value, fixup.operand.type, terminator)
                inserted[block] = value
            set_operand(phi, index, value)
            index += 2

    def _split_edge(self, source: BasicBlock, target: BasicBlock) -> BasicBlock:
        """A block on the edges from `source` to `target`, merged into one."""
        function = target.parent
        block = BasicBlock()
        block.name = self.fresh_name(
            f"{source.name or ''}.{target.name or ''}_crit_edge"
        )
        block._parent = function
        function.basic_blocks.insert(function.basic_blocks.index(target), block)
        terminator = source.terminator()
        for index, operand in enumerate(terminator.operands):
            if operand is target:
                set_operand(terminator, index, block)
        block.instructions.append(Br(block, [target]))
        for phi in [inst for inst in target.instructions if isinstance(inst, Phi)]:
            _redirect_incoming(phi, source, block)
        manager = self.recurrences.manager
        for loop in manager.loops.values():
            if source in loop.blocks and target in loop.blocks:
                loop.blocks.add(block)
        self.dominators = self.cfg.dominators()
        self.expander.dominators = self.dominators
        return block

    # IV chains: GenerateIVChain.

    def _can_fold_increment(
        self, increment: Expression, user: Instruction, operand: Value
    ) -> bool:
        constant = self.registers.constant_value(increment)
        if constant is None or significant_bits(constant) > 64:
            return False
        access = _access_type(user, operand)
        if access is None:
            return False
        return always_foldable(
            self.policy, UseKind.ADDRESS, access, None, i64(constant), False
        )

    def _chain_source(self, chain: Chain) -> Value | None:
        """The head's operand holding its whole expression: `getWideOperand`
        of whichever operand `describe()`s as `head.increment`, before
        rewriting can replace it with the formula chosen for its own fixup."""
        head = chain.increments[0]
        for operand in head.user.operands:
            if not isinstance(operand, Instruction):
                continue
            described = self.recurrences.describe(operand)
            if described is None or described.is_invariant():
                continue
            wide = _wide_operand(operand)
            if (
                described == head.increment
                or self.recurrences.describe(wide) == head.increment
            ):
                return wide
        return None

    def _source_adds_poison(self, source: Value, chain: Chain) -> bool:
        """Whether links computed from the program's value `source` may be
        poison where the values they replace are not: `mul nsw i32 %i, 2` is
        poison where it wraps, and links head + 4 would be poison there,
        unless the values they replace are too (`add nsw i32 %i, 1` for a
        source %i whose own increment has `nsw`)."""
        described = self.recurrences.describe(source)
        if described is None:
            return True
        inputs = expression_values(described)
        inputs.update(
            assumed_not_poison(self.preheader, self.dominators, self._assumed)
        )
        added = [v for v in poison_sources(source, inputs) if v not in inputs]
        if not added:
            return False
        for link in chain.increments[1:]:
            replaced = poison_sources(link.operand, inputs)
            if any(value not in replaced for value in added):
                return True
        return False

    def _generate_chain(self, chain: Chain, dead: list[Value]) -> None:
        expander = self.expander
        header = self.loop.header
        source = chain.source
        if source is None:
            return
        # As in LLVM, the links go from the head's operand as rewriting
        # left it: the expansion of the head's own fixup is the same value,
        # from the registers the solution chose, where the original operand
        # would keep its own counter live.
        expanded = self.expanded_operands.get((chain.increments[0].user, source))
        if expanded is not None:
            source = expanded
        elif self._source_adds_poison(source, chain):
            # The links would read a value that flags make poison where the
            # values they replace are not; they keep their operands.
            return
        source_type = source.type
        bits = type_bits(source_type)
        assert bits is not None
        integer = IntegerType(bits)
        zero = self.recurrences.linear(bits)
        accumulated = Expression(integer, zero, zero)
        left_over: Expression | None = None
        bases: list[tuple[Expression, Value]] = [(accumulated, source)]
        expander.post_increment = set()

        def as_node(expression: Expression) -> Node:
            return node_of(expression, header, self.expander.manager)

        for link in chain.increments[1:]:
            before = link.user
            if isinstance(before, Phi):
                before = self.latch.terminator()
            operand_value: Value = source
            increment = self._widen(link.increment, bits)
            if not self.registers.is_zero(increment):
                total = self.registers.add(accumulated, increment)
                assert total is not None
                accumulated = total
                if left_over is None:
                    left_over = increment
                else:
                    summed = self.registers.add(left_over, increment)
                    assert summed is not None
                    left_over = summed
            found = False
            for base_expression, base_value in reversed(bases):
                remainder = self.registers.add(accumulated, base_expression, -1)
                assert remainder is not None
                if self._can_fold_increment(remainder, link.user, link.operand):
                    if not self.registers.is_zero(remainder):
                        step = expander.expand(as_node(remainder), before)
                        combined = AddNode(
                            source_type,
                            (
                                UnknownNode(base_value.type, base_value),
                                UnknownNode(step.type, step),
                            ),
                        )
                        operand_value = expander.expand(combined, before)
                    else:
                        operand_value = base_value
                    found = True
                    break
            if (
                not found
                and left_over is not None
                and not self.registers.is_zero(left_over)
            ):
                step = expander.expand(as_node(left_over), before)
                combined = AddNode(
                    source_type,
                    (UnknownNode(source.type, source), UnknownNode(step.type, step)),
                )
                operand_value = expander.expand(combined, before)
                if not self._can_fold_increment(left_over, link.user, link.operand):
                    bases.append((accumulated, operand_value))
                    source = operand_value
                    left_over = None
            if operand_value.type != link.operand.type:
                operand_value = expander.convert(
                    operand_value, link.operand.type, before
                )
            for index, operand in enumerate(link.user.operands):
                if operand is link.operand:
                    set_operand(link.user, index, operand_value)
            dead.append(link.operand)
        tail = chain.increments[-1].user
        if isinstance(tail, Phi):
            described_source = self.recurrences.describe(source)
            for phi in header.instructions:
                if not isinstance(phi, Phi):
                    break
                if phi.type != source.type:
                    continue
                position = phi.operands.index(self.latch) - 1
                post = phi.operands[position]
                if not isinstance(post, Instruction) or post is source:
                    continue
                if self.recurrences.describe(post) != described_source:
                    continue
                set_operand(phi, position, source)
                dead.append(post)

    def _widen(self, expression: Expression, bits: int) -> Expression:
        """A chain increment at `bits`: increments are differences, so they
        extend signed."""
        own = expression.start.bits
        if own == bits:
            return expression
        constant = self.registers.constant_value(expression)
        assert constant is not None, "variable chain increments of other widths"
        return self.registers.constant(bits, constant)

    # Cleanup.

    def _move_increments(self) -> None:
        """Increments of reused counters move to the increment position, as
        the cost assumed; only across blocks."""
        position = self.increment_position
        for phi in self.loop.header.instructions:
            if not isinstance(phi, Phi) or len(phi.operands) != 4:
                continue
            latch_index = phi.operands.index(self.latch) - 1
            increment = phi.operands[latch_index]
            if not isinstance(increment, (Add, Sub)):
                continue
            if increment.operands[0] is not phi and not (
                isinstance(increment, Add) and increment.operands[1] is phi
            ):
                continue
            step = (
                increment.operands[1]
                if increment.operands[0] is phi
                else increment.operands[0]
            )
            if not isinstance(step, ConstantInt):
                continue
            if increment.parent is position.parent:
                continue
            if not all(
                self._use_dominated(position, use.user, use.index)
                for use in increment.uses
            ):
                continue
            increment.parent.instructions.remove(increment)
            increment._parent = None
            insert_before(position, increment)

    def _use_dominated(self, position: Instruction, user: Value, index: int) -> bool:
        if not isinstance(user, Instruction):
            return False
        if isinstance(user, Phi):
            incoming = user.operands[index + 1]
            assert isinstance(incoming, BasicBlock)
            return self.dominators.dominates(position.parent, incoming)
        return self.expander.dominates(position, user) or position is user

    def _replace_congruent_phis(self) -> None:
        dead: list[Value] = []
        _merge_congruent_phis(
            self.loop.header,
            self.latch,
            self.recurrences,
            self.expander.dominates,
            dead,
            partial(assumed_not_poison, self.preheader, self.dominators, self._assumed),
        )
        _delete_dead(dead)


def _merge_congruent_phis(
    header: BasicBlock,
    latch: BasicBlock,
    analysis: Recurrences,
    dominates: Callable[[Value, Instruction], bool],
    dead: list[Value],
    assumed_on_entry: Callable[[], dict[Value, None]],
) -> int:
    """`replaceCongruentIVs()`: header phis that compute the same recurrence
    become one, wide before narrow, pointers last; return how many phis
    were replaced. `dominates(value, before)` says whether `value` is
    available right before `before`. The increments replaced go to `dead`,
    LLVM's `DeadInsts`. Of two phis the one poison in fewer cases stays,
    or both do; the values `assumed_on_entry()` gives cannot be poison on
    entry. It is called only for two phis with one recurrence."""
    phis = [inst for inst in header.instructions if isinstance(inst, Phi)]
    phis.sort(key=_phi_width)
    constants = header.parent.parent.constants
    seen: dict[Expression, Phi] = {}
    replaced = 0
    for phi in phis:
        if phi._parent is None:
            continue
        described = analysis.describe(phi)
        if described is None:
            continue
        if described.is_constant() and not isinstance(phi.type, PointerType):
            constant = Registers.constant_value(described)
            assert constant is not None
            replace_all_uses_with(phi, constants.integer(phi.type, constant))
            replaced += 1
            continue
        original = seen.get(described)
        if original is None:
            seen[described] = phi
            continue
        if original.type != phi.type:
            continue
        kept = _congruent_poison(original, latch)
        candidate = _congruent_poison(phi, latch)
        assumed = assumed_on_entry()
        if not _poison_within(kept, candidate, assumed):
            if not _poison_within(candidate, kept, assumed):
                continue
            # The later phi is poison in fewer cases: keep it instead.
            seen[described] = phi
            original, phi = phi, original
        _replace_congruent_increment(phi, original, latch, analysis, dominates, dead)
        replace_all_uses_with(phi, original)
        replaced += 1
    return replaced


def _phi_width(phi: Phi) -> tuple[int, int]:
    bits = type_bits(phi.type) or 0
    return (isinstance(phi.type, PointerType), -bits)


def _replace_congruent_increment(
    phi: Phi,
    original: Phi,
    latch: BasicBlock,
    analysis: Recurrences,
    dominates: Callable[[Value, Instruction], bool],
    dead: list[Value],
) -> None:
    increment = phi.operands[phi.operands.index(latch) - 1]
    original_increment = original.operands[original.operands.index(latch) - 1]
    if not isinstance(increment, Instruction) or not isinstance(
        original_increment, Instruction
    ):
        return
    if increment is original_increment:
        return
    if analysis.describe(increment) != analysis.describe(original_increment):
        return
    if not dominates(original_increment, increment):
        # Hoist the original increment above the other, if its step allows.
        step = original_increment.operands[1]
        if not isinstance(original_increment, (Add, Sub, PtrAdd)):
            return
        if original_increment.operands[0] is not original:
            return
        if isinstance(step, Instruction) and not dominates(step, increment):
            return
        original_increment.parent.instructions.remove(original_increment)
        original_increment._parent = None
        # Above a phi that is the other's update, one iteration behind
        # (`%b = phi [%a, latch]` of `%a = phi [%a.next, latch]`): after the
        # phis, as LLVM's `hoistIVInc()` does.
        insert_before(
            _first_non_phi(increment.parent)
            if isinstance(increment, Phi)
            else increment,
            original_increment,
        )
    replace_all_uses_with(increment, original_increment)
    dead.append(increment)


def _first_non_phi(block: BasicBlock) -> Instruction:
    return next(inst for inst in block.instructions if not isinstance(inst, Phi))


def _value_dominates(
    dominators: DominatorTree[BasicBlock], value: Value, before: Instruction
) -> bool:
    """Whether `value` is available right before `before`."""
    if not isinstance(value, Instruction):
        return True
    block = value.parent
    if block is before.parent:
        instructions = block.instructions
        return instructions.index(value) < instructions.index(before)
    return dominators.dominates(block, before.parent)


def _block_count(loop: LoopBlocks) -> int:
    return len(loop.blocks)


def _replace_outer_congruent_phis(function: Function) -> int:
    """`replaceCongruentIVs()` in the loops around the innermost ones, as
    `ReduceLoopStrength()` runs it for every loop it visits, inner loops
    first; only where a loop is in LoopSimplify form already, since these
    loops get no preheader of their own. Return how many phis were
    replaced."""
    loops = [loop for loop in function_loops(function) if not loop.innermost]
    if not loops:
        return 0
    # A loop inside another has fewer blocks; the sort is stable.
    loops.sort(key=_block_count)
    dominators = dominator_tree(function)
    assumed: dict[BasicBlock, dict[Value, None]] = {}
    manager: LoopRecurrences | None = None
    replaced = 0
    for loop in loops:
        simplified = _loop_simplified(loop)
        if simplified is None:
            continue
        if manager is None:
            manager = LoopRecurrences(function_loops(function))
        dead: list[Value] = []
        merged = _merge_congruent_phis(
            loop.header,
            simplified[1],
            manager.of(loop.header),
            partial(_value_dominates, dominators),
            dead,
            partial(assumed_not_poison, simplified[0], dominators, assumed),
        )
        if merged:
            _delete_dead(dead)
            _delete_dead_phis(loop.header)
            # The descriptions of other loops may have read what went.
            manager = None
            replaced += merged
    return replaced


def _float_constant(
    constants: ConstantPool, fmt: FloatFormat, type: Type, value: int
) -> ConstantFP:
    encoded, _ = float_encode(fmt, value < 0, Fraction(abs(value)))
    return constants.floating(type, encoded)


_REMOVABLE = (
    Add,
    Sub,
    Mul,
    Shl,
    LShr,
    AShr,
    And,
    Or,
    Xor,
    UDiv,
    Trunc,
    SExt,
    ZExt,
    PtrToInt,
    BitCast,
    PtrAdd,
    GetElementPtr,
    ICmp,
    Phi,
    Select,
)


def _delete_dead(values: list[Value]) -> None:
    """`RecursivelyDeleteTriviallyDeadInstructions`: instructions without
    uses and side effects, then their operands that became so."""
    worklist = [v for v in values if isinstance(v, Instruction)]
    while worklist:
        instruction = worklist.pop()
        if instruction._parent is None or instruction.uses:
            continue
        if not isinstance(instruction, _REMOVABLE):
            continue
        operands = [op for op in instruction.operands if isinstance(op, Instruction)]
        erase_instruction(instruction)
        worklist.extend(operands)


type _PhiPoison = tuple[dict[Value, None], tuple[int, bool, bool, bool]]


def _congruent_poison(phi: Phi, latch: BasicBlock) -> _PhiPoison:
    """What may make header phi `phi` poison besides itself: the sources
    of its start and of what its increment adds, and the poison-generating
    flags of an increment that adds to the phi."""
    sources: dict[Value, None] = {}
    operands = phi.operands
    for index in range(0, len(operands), 2):
        if operands[index + 1] is not latch:
            sources.update(poison_sources(operands[index]))
    increment = operands[operands.index(latch) - 1]
    flags = (0, False, False, False)
    if isinstance(increment, (Add, Sub, PtrAdd)) and increment.operands[0] is phi:
        sources.update(poison_sources(increment.operands[1]))
        flags = (increment.flags & POISON_FLAGS, False, False, False)
    elif isinstance(increment, GetElementPtr) and increment.operands[0] is phi:
        for index in increment.operands[1:]:
            sources.update(poison_sources(index))
        flags = (0, increment.inbounds, increment.nusw, increment.nuw)
    else:
        sources.update(
            (source, None) for source in poison_sources(increment) if source is not phi
        )
    return sources, flags


def _poison_within(
    kept: _PhiPoison, replaced: _PhiPoison, assumed: dict[Value, None]
) -> bool:
    """Whether a phi with poison `kept` may replace one with `replaced`:
    it is poison in no case where the other is not, values in `assumed`
    being no poison. Equal descriptions do not say so: `(%x - %x) - 1` and
    -1 are both {-1,+,1}."""
    kept_sources, kept_flags = kept
    replaced_sources, replaced_flags = replaced
    if any(
        source not in replaced_sources and source not in assumed
        for source in kept_sources
    ):
        return False
    bits, *gep = kept_flags
    other_bits, *other_gep = replaced_flags
    return bits & ~other_bits == 0 and all(
        not flag or other for flag, other in zip(gep, other_gep, strict=True)
    )


def _normalization_adds_poison(
    expression: Expression, assumed: dict[Value, None]
) -> bool:
    """Whether reading `{start,+,step}` after the increment adds poison: the
    register is then `{start - step,+,step}`, whose start reads the step,
    so its first value is poison where an input of the step is and none of
    the start's (`ScalarEvolutionNormalization` subtracts it regardless).
    `{0,+,%step}` read after the increment is poison in the first iteration
    for a poison `%step`, where the program read 0. Values in `assumed` are
    taken as not poison."""
    start = poison_inputs(expression.start, always=True)
    return any(
        value not in start and value not in assumed
        for value in poison_inputs(expression.step)
    )


def _delete_dead_phis(header: BasicBlock) -> None:
    """`DeleteDeadPHIs`: phis nothing uses but themselves and a chain of
    increments back to them, and then, as `RecursivelyDeleteDeadPHINode()`
    does, what fed the cycle from outside and became dead with it."""
    changed = True
    while changed:
        changed = False
        for phi in [inst for inst in header.instructions if isinstance(inst, Phi)]:
            # Deleting what fed an earlier cycle may have taken this phi.
            cycle = None if phi._parent is None else _dead_cycle(phi)
            if cycle is None:
                continue
            members = set(cycle)
            feeding: list[Value] = [
                operand
                for instruction in cycle
                for operand in instruction.operands
                if isinstance(operand, Instruction) and operand not in members
            ]
            for instruction in cycle:
                for index in range(len(instruction.operands)):
                    operand = instruction.operands[index]
                    operand.uses[:] = [
                        u
                        for u in operand.uses
                        if not (u.user is instruction and u.index == index)
                    ]
                instruction.operands = []
            for instruction in cycle:
                instruction.uses.clear()
                instruction.parent.instructions.remove(instruction)
                instruction._parent = None
            _delete_dead(feeding)
            changed = True


def _flag_free(value: Instruction, leaves: dict[Value, None]) -> bool:
    """Whether `value` computes its description from `leaves` without
    poison-generating flags or `inbounds`, so that it is poison only where
    an expansion of the description is; `canReuseInstruction()` drops such
    flags instead. A walk of more than 16 values gives up, as LLVM's."""
    pending: list[Value] = [value]
    seen: set[Value] = set()
    while pending:
        current = pending.pop()
        if current in seen or current in leaves or isinstance(current, Constant):
            continue
        seen.add(current)
        if len(seen) > 16 or not isinstance(current, Instruction):
            return False
        if current.flags or (
            isinstance(current, GetElementPtr)
            and (current.inbounds or current.nusw or current.nuw)
        ):
            return False
        pending.extend(
            operand
            for operand in current.operands
            if not isinstance(operand, BasicBlock)
        )
    return True


def _dead_cycle(phi: Phi) -> list[Instruction] | None:
    """The phi and the side-effect free instructions that only feed each
    other and it, if nothing else uses any of them."""
    members: list[Instruction] = [phi]
    seen: set[Instruction] = {phi}
    index = 0
    while index < len(members):
        current = members[index]
        index += 1
        for use in current.uses:
            user = use.user
            if not isinstance(user, Instruction) or not isinstance(user, _REMOVABLE):
                return None
            if user not in seen:
                if len(seen) > 16:
                    return None
                seen.add(user)
                members.append(user)
    return members


_INVERSE_PREDICATE = {
    Predicate.SLT: Predicate.SGE,
    Predicate.ULT: Predicate.UGE,
    Predicate.SLE: Predicate.SGT,
}


def _select_maximum(select: Select) -> tuple[bool, Value, Value] | None:
    """`select (icmp a, b), a, b` as a maximum: whether it is signed, and its
    operands with a constant first, as SCEV orders them."""
    compare, if_true, if_false = select.operands
    if not isinstance(compare, ICmp):
        return None
    lhs, rhs = compare.operands
    predicate = compare.pred
    greater = {
        Predicate.SGT: True,
        Predicate.SGE: True,
        Predicate.UGT: False,
        Predicate.UGE: False,
    }
    less = {
        Predicate.SLT: True,
        Predicate.SLE: True,
        Predicate.ULT: False,
        Predicate.ULE: False,
    }
    if predicate in greater and if_true is lhs and if_false is rhs:
        signed = greater[predicate]
    elif predicate in less and if_true is rhs and if_false is lhs:
        signed = less[predicate]
    else:
        return None
    if isinstance(lhs, ConstantInt):
        return signed, lhs, rhs
    return signed, rhs, lhs


def _never_negative(expression: Expression) -> bool:
    """Whether a recurrence without wrapping only has non-negative constant
    coefficients, recurrences of enclosing loops included, so that its
    values never come near the most negative number."""

    def non_negative(linear: Linear) -> bool:
        if linear.constant < 0:
            return False
        for term, factor in linear.terms:
            if not isinstance(term, Rec) or factor != 1:
                return False
            if not non_negative(term.start) or not non_negative(term.step):
                return False
        return True

    return (
        expression.base is None
        and non_negative(expression.start)
        and non_negative(expression.step)
    )


def _expansion_cost(expression: Expression) -> int:
    """About how many instructions an invariant expression takes, for
    LLVM's `SCEVCheapExpansionBudget`."""
    cost = 0
    for term, factor in expression.start.terms:
        cost += 1 + (factor != 1)
        if isinstance(term, (Quotient, Rec)):
            cost += 2
        elif isinstance(term, Product):
            cost += len(term.factors) - 1
        elif isinstance(term, MinMax):
            cost += 2 * (len(term.operands) - 1)
    if expression.start.constant:
        cost += 1
    return max(cost - 1, 0)


def _complexity(term: object, factor: int) -> int:
    """The place of an add operand in SCEV's order of complexity."""
    if factor != 1 or isinstance(term, Product):
        return 2
    if isinstance(term, Extended):
        return 1
    if isinstance(term, Quotient):
        return 3
    if isinstance(term, (Rec, MinMax)):
        return 4
    return 5


def _trailing_zeros(value: int, bits: int) -> int:
    value %= 1 << bits
    if value == 0:
        return bits
    return (value & -value).bit_length() - 1


# SCEV describes these by their operands rather than as opaque values.
_SCEV_OPERATIONS = (
    Add,
    Sub,
    Mul,
    UDiv,
    Trunc,
    SExt,
    ZExt,
    PtrAdd,
    GetElementPtr,
    PtrToInt,
    BitCast,
)
# These too, where their right operand is a constant: shifts are products and
# quotients, masks truncations, `xor -1` a negation, `or` an addition.
_SCEV_WITH_CONSTANT = (Shl, LShr, AShr, And, Or, Xor)
_SCEV_INTRINSICS = ("llvm.smax.", "llvm.smin.", "llvm.umax.", "llvm.umin.")


def _fits_signed(a: int, b: int, bits: int) -> bool:
    """Whether all numbers between `a` and `b` fit `bits` signed."""
    return -(1 << (bits - 1)) <= min(a, b) and max(a, b) < 1 << (bits - 1)


def _intrinsic_name(call: Instruction) -> str:
    """The name of the function a call calls; its target is operand 0."""
    if not isinstance(call, Call):
        return ""
    name = getattr(call.operands[0], "name", None)
    return name if isinstance(name, str) else ""


def _scev_models(instruction: Instruction) -> bool:
    """Whether SCEV describes `instruction` by its operands, so that it is no
    opaque value (`SCEVUnknown`) and a use by it is part of an expression."""
    if isinstance(instruction, _SCEV_OPERATIONS):
        return True
    if isinstance(instruction, _SCEV_WITH_CONSTANT):
        return isinstance(instruction.operands[1], ConstantInt)
    return _intrinsic_name(instruction).startswith(_SCEV_INTRINSICS)


def _scev_operands(instruction: Instruction) -> list[Value]:
    if isinstance(instruction, Call):
        return list(instruction.operands[1 : 1 + instruction.num_arguments])
    return list(instruction.operands)


def _is_lifetime_marker(user: Instruction) -> bool:
    return _intrinsic_name(user).startswith("llvm.lifetime.")


def _prepare(
    cfg: FunctionCFG,
    loop: LoopBlocks,
    policy: StrengthReductionPolicy,
    fresh_name: Callable[[str], str],
) -> _Instance | None:
    """LCSSA phis and the analyses for `loop`, which is in LoopSimplify form."""
    simplified = _loop_simplified(loop)
    assert simplified is not None
    preheader, latch = simplified
    lcssa = form_lcssa(loop, cfg.dominators(), fresh_name, cfg.ordered(loop.blocks))
    if lcssa is None:
        return None
    # Splitting an edge adds to the blocks of these loops; `cfg` drops them then.
    manager = LoopRecurrences(cfg.loops())
    instance = _Instance(loop, preheader, latch, cfg, policy, fresh_name, manager)
    instance.lcssa_phis = lcssa
    return instance


def _enter_outer_loops(
    cfg: FunctionCFG, fresh_name: Callable[[str], str]
) -> tuple[bool, set[BasicBlock]]:
    """See that code can go in front of each loop around another, where the
    expander puts what does not vary in it. Return whether that added blocks,
    which `cfg` does not know, and the blocks of the loops that cannot be
    entered that way: those in them are left alone."""
    changed = False
    closed: set[BasicBlock] = set()
    for loop in cfg.loops():
        if loop.innermost:
            continue
        added = enter_loop(loop, fresh_name)
        if added is None:
            closed |= loop.blocks
        elif added:
            changed = True
    return changed, closed


def plan_loop(
    function: Function,
    loop: LoopBlocks,
    policy: StrengthReductionPolicy,
    fresh_name: Callable[[str], str],
) -> LSRPlan | None:
    """Decide the strength reduction of `loop`, an innermost loop of
    `function`; None where there is nothing to do. The loop gets LoopSimplify
    form and LCSSA phis, and the compare of the exit test may move next to
    its branch."""
    if not loop.innermost:
        return None
    _, closed = _enter_outer_loops(FunctionCFG(function), fresh_name)
    if loop.header in closed or not simplify_loop(loop, fresh_name):
        return None
    instance = _prepare(FunctionCFG(function), loop, policy, fresh_name)
    if instance is None:
        return None
    return instance.plan()


def strength_reduce(
    function: Function,
    policy: StrengthReductionPolicy,
    on_plan: Callable[[BasicBlock, LSRPlan | None], None] | None = None,
) -> bool:
    """Strength-reduce the innermost loops of `function`, then merge the
    congruent phis of the loops around them; return whether the IR
    changed. `on_plan` sees the decision for each loop header before it is
    carried out, None where there is nothing to do."""
    if not function.basic_blocks:
        return False
    fresh_name = Namer(function)
    cfg = FunctionCFG(function)
    changed, closed = _enter_outer_loops(cfg, fresh_name)
    if changed:
        cfg = FunctionCFG(function)
    # LLVM runs LoopSimplify before. All loops first, so that one analysis of
    # the CFG serves them all: innermost loops do not share blocks, and the
    # blocks one gets are in no other.
    loops = [
        (loop, loop.header not in closed and simplify_loop(loop, fresh_name))
        for loop in cfg.loops()
        if loop.innermost
    ]
    for loop, simplified in loops:
        header = loop.header
        instance = _prepare(cfg, loop, policy, fresh_name) if simplified else None
        if instance is None:
            if on_plan is not None:
                on_plan(header, None)
            continue
        changed = True
        plan = instance.plan()
        if on_plan is not None:
            on_plan(header, plan)
        if plan is None:
            _delete_dead(instance.dead)
            remove_trivial_phis(instance.lcssa_phis)
            continue
        if DEBUG:
            print(f"LSR {function.name} %{header.name}:")
            print(plan.format())
        instance.implement(plan)
    if _replace_outer_congruent_phis(function):
        changed = True
    return changed
