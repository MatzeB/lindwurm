"""Code for strength reduction's registers and formulas, after LLVM's
SCEVExpander in its LSR mode.

`Expander.expand(node, before)` materializes an expression, given as a tree
of `Node`s that mirrors SCEV's (sums, products, recurrences,
extensions, quotients, opaque values), as LLVM IR instructions and returns
the value. `node_of()` builds the tree of an `Expression`.

- A recurrence of a loop reuses a header phi that computes it and increments
  itself with a plain add, sub or byte PtrAdd, or with a phi that joins
  such increments from the loop's branches, unless its start or step
  reads a recurrence of an enclosing loop after its increment; the reused
  increments lose their `nsw` and `nuw`, which the descriptions do not
  model and new uses may not keep. Otherwise it becomes a new
  phi, `lsr.iv`, with its start expanded in the preheader and its increment
  `lsr.iv.next` placed at the increment position. A post-increment use reads
  the increment. A new phi is reused for the recurrence it was made for as
  well, which its description need not match: the analysis folds the casts
  of `zext(zext(trunc x))` that the expansion made into one extension.
- After the rewrite, `Expander.sink_joined_increments()` lets uses of the
  phi plus the step read a branch's increment that dominates them, and
  makes equal branch increments that only the join reads one at the join.
- Everything else hoists as far out of the loop nest as its operands allow:
  invariants go to the preheader. Sums with a pointer become PtrAdds of the
  pointer, constant products `shl` for powers of two and `mul` otherwise,
  other products `mul`s of their factors, a minimum or maximum a compare
  and a `select` for each operand after the first,
  quotients `lshr` or `udiv`, negated summands a `sub`, a complement
  -1 - x an `xor` with -1.
- An expansion at one place is remembered and reused, and so are identical
  instructions among the six before the insertion point.
- Invariants consumed by a dominating branch are reused when their
  description matches, as SCEVExpander reuses values with the same SCEV.
  The branch proves them non-poison; recurrences still expand literally.
"""

from __future__ import annotations

from collections.abc import Callable
from dataclasses import dataclass

from graph.dominance import DominatorTree
from llvm_analysis.poison import (
    POISON_FLAGS,
    assumed_not_poison,
    poison_only_without_flags,
    poison_sources,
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
    Term,
    poison_inputs,
    type_bits,
    wrap,
)
from llvm_ir.basic_block import BasicBlock, Instruction
from llvm_ir.constants import ConstantInt
from llvm_ir.instructions import (
    FLAG_NSW,
    FLAG_NUW,
    Add,
    ICmp,
    IntToPtr,
    LShr,
    Mul,
    Phi,
    Predicate,
    PtrAdd,
    PtrToInt,
    Select,
    SExt,
    Shl,
    Sub,
    Trunc,
    UDiv,
    Xor,
    ZExt,
)
from llvm_ir.transform import erase_instruction, insert_before, replace_all_uses_with
from llvm_ir.types import IntegerType, PointerType, Type
from llvm_ir.values import Value

# ------------------------------------------------------------------- nodes

_MIN_MAX_PREDICATES = {
    "smax": Predicate.SGT,
    "umax": Predicate.UGT,
    "smin": Predicate.SLT,
    "umin": Predicate.ULT,
}


@dataclass(slots=True, frozen=True)
class Node:
    type: Type


@dataclass(slots=True, frozen=True)
class ConstantNode(Node):
    value: int


@dataclass(slots=True, frozen=True)
class UnknownNode(Node):
    value: Value


@dataclass(slots=True, frozen=True)
class AddNode(Node):
    operands: tuple[Node, ...]


@dataclass(slots=True, frozen=True)
class MulNode(Node):
    """`factor * operand`."""

    factor: int
    operand: Node


@dataclass(slots=True, frozen=True)
class ProductNode(Node):
    operands: tuple[Node, ...]


@dataclass(slots=True, frozen=True)
class MinMaxNode(Node):
    kind: str
    operands: tuple[Node, ...]


@dataclass(slots=True, frozen=True)
class AddRecNode(Node):
    header: BasicBlock
    start: Node
    step: Node


@dataclass(slots=True, frozen=True)
class ExtendNode(Node):
    signed: bool
    operand: Node


@dataclass(slots=True, frozen=True)
class TruncNode(Node):
    operand: Node


@dataclass(slots=True, frozen=True)
class UDivNode(Node):
    operand: Node
    divisor: int


@dataclass(slots=True, frozen=True)
class PtrToIntNode(Node):
    operand: Node


def contains_recurrence(node: Node) -> bool:
    """Whether a recurrence of some loop occurs in `node`."""
    pending = [node]
    while pending:
        current = pending.pop()
        if isinstance(current, AddRecNode):
            return True
        if isinstance(current, (AddNode, ProductNode, MinMaxNode)):
            pending.extend(current.operands)
        elif isinstance(
            current, (MulNode, ExtendNode, TruncNode, UDivNode, PtrToIntNode)
        ):
            pending.append(current.operand)
    return False


def unknown_values(node: Node) -> dict[Value, None]:
    """The values `node` takes as they are, its leaves but constants, in
    the order of a walk of `node`."""
    found: dict[Value, None] = {}
    pending = [node]
    while pending:
        current = pending.pop()
        if isinstance(current, UnknownNode):
            found[current.value] = None
        pending.extend(_children(current))
    return found


def _children(node: Node) -> tuple[Node, ...]:
    if isinstance(node, (AddNode, ProductNode, MinMaxNode)):
        return node.operands
    if isinstance(node, AddRecNode):
        return node.start, node.step
    if isinstance(node, (MulNode, ExtendNode, TruncNode, UDivNode, PtrToIntNode)):
        return (node.operand,)
    return ()


def recurrence_nodes(node: Node) -> list[AddRecNode]:
    """The recurrences in `node`, itself included, nested ones too."""
    found: list[AddRecNode] = []
    pending = [node]
    while pending:
        current = pending.pop()
        if isinstance(current, AddRecNode):
            found.append(current)
        pending.extend(_children(current))
    return found


def _integer(bits: int) -> IntegerType:
    return IntegerType(bits)


def _cast_to_bits(node: Node, bits: int) -> Node:
    """`node` read at `bits`: pointers as integers, wider values truncated."""
    if isinstance(node.type, PointerType):
        node = PtrToIntNode(_integer(64), node)
    own = type_bits(node.type)
    assert own is not None
    if own > bits:
        node = TruncNode(_integer(bits), node)
    return node


def _term_node(term: Term, bits: int) -> Node:
    if isinstance(term, Rec):
        start = _linear_node(term.start, None, _integer(term.start.bits))
        step = _linear_node(term.step, None, _integer(term.step.bits))
        return AddRecNode(_integer(bits), term.header, start, step)
    if isinstance(term, MinMax):
        own_type = _integer(term.bits)
        operands = tuple(
            _linear_node(operand, None, own_type) for operand in term.operands
        )
        return _cast_to_bits(MinMaxNode(own_type, term.kind, operands), bits)
    if isinstance(term, Product):
        product_type = _integer(term.bits)
        operands = tuple(
            _linear_node(factor, None, product_type)
            if isinstance(factor, Linear)
            else _term_node(factor, term.bits)
            for factor in term.factors
        )
        return _cast_to_bits(ProductNode(product_type, operands), bits)
    if isinstance(term, Quotient):
        numerator = _linear_node(term.numerator, None, _integer(term.numerator.bits))
        node: Node = UDivNode(numerator.type, numerator, term.divisor)
        return _cast_to_bits(node, bits)
    if isinstance(term, Extended):
        value = term.value
        if isinstance(value, Linear):
            inner = _linear_node(value, None, _integer(value.bits))
        else:
            inner = UnknownNode(value.type, value)
        inner_bits = type_bits(inner.type)
        assert inner_bits is not None and inner_bits < term.bits
        extended = ExtendNode(_integer(term.bits), term.signed, inner)
        return _cast_to_bits(extended, bits)
    return _cast_to_bits(UnknownNode(term.type, term), bits)


def _linear_node(
    linear: Linear,
    base: Value | None,
    type: Type,
    manager: LoopRecurrences | None = None,
) -> Node:
    """`manager` says where a `base` varies; needed only with one."""
    bits = linear.bits
    operands: list[Node] = []
    if base is not None:
        operands.append(UnknownNode(base.type, base))
    for term, factor in linear.terms:
        if (
            isinstance(term, Rec)
            and factor == 1
            and base is not None
            and manager is not None
            and not (
                isinstance(base, Instruction)
                and base.parent in manager.loops[term.header].blocks
            )
        ):
            # A pointer recurrence of an enclosing loop: the base belongs
            # to its start, as in SCEV, unless it varies in that loop.
            start = _linear_node(term.start, base, type, manager)
            step = _linear_node(term.step, None, _integer(bits))
            operands.remove(UnknownNode(base.type, base))
            base = None
            operands.append(AddRecNode(type, term.header, start, step))
            continue
        node = _term_node(term, bits)
        operands.append(
            node if factor == 1 else MulNode(node.type, wrap(factor, bits), node)
        )
    if linear.constant or not operands:
        if isinstance(type, PointerType) and not operands:
            return ConstantNode(type, linear.constant)
        operands.append(ConstantNode(_integer(bits), linear.constant))
    if len(operands) == 1:
        return operands[0]
    return AddNode(type, tuple(operands))


def node_of(
    expression: Expression, header: BasicBlock, manager: LoopRecurrences
) -> Node:
    """The tree of an expression of the loop with header `header`."""
    type = expression.type
    start = _linear_node(expression.start, expression.base, type, manager)
    if expression.step.is_zero():
        return start
    step = _linear_node(expression.step, None, _integer(expression.step.bits))
    return AddRecNode(type, header, start, step)


def _is_negative(node: Node) -> bool:
    """SCEV's `isNonConstantNegative`: a product by a negative constant."""
    return isinstance(node, MulNode) and node.factor < 0


def _complemented(node: AddNode) -> Node | None:
    """`x` if `node` is -1 - x of an integer `x`."""
    if len(node.operands) != 2 or not isinstance(node.type, IntegerType):
        return None
    bits = node.type.bits
    constant, negated = sorted(
        node.operands, key=lambda op: not isinstance(op, ConstantNode)
    )
    if (
        isinstance(constant, ConstantNode)
        and wrap(constant.value, bits) == -1
        and isinstance(negated, MulNode)
        and wrap(negated.factor, bits) == -1
    ):
        return negated.operand
    return None


def _negate(node: MulNode) -> Node:
    if node.factor == -1:
        return node.operand
    return MulNode(node.type, -node.factor, node.operand)


# ---------------------------------------------------------------- expander


class Expander:
    """Materializes nodes for the loops of one function."""

    def __init__(
        self,
        manager: LoopRecurrences,
        dominators: DominatorTree[BasicBlock],
        fresh_name: Callable[[str], str],
    ) -> None:
        self.manager = manager
        self.constants = dominators.root.node.parent.parent.constants
        self.dominators = dominators
        self.fresh_name = fresh_name
        self.inserted: set[Instruction] = set()
        # Retain insertion anchors even after cleanup erases them. An integer
        # address could otherwise match an unrelated instruction allocated later.
        self._expanded: dict[
            tuple[Node, Instruction, frozenset[BasicBlock]], Value
        ] = {}
        self._available: dict[Node, list[tuple[Instruction, BasicBlock]]] = {}
        # Where the increments of new phis of a loop go.
        self.increment_positions: dict[BasicBlock, Instruction] = {}
        # Loops whose recurrences post-increment uses read incremented.
        self.post_increment: set[BasicBlock] = set()
        self.new_phis: list[Phi] = []
        # The recurrence each new phi was made for. Its description, read
        # from the instructions made, may fold casts the node keeps
        # (zext(zext(trunc x)) as one extension), so does not find it.
        self.phi_nodes: dict[Phi, AddRecNode] = {}
        # Reused header phis whose increment joins those of branches.
        self.reused_joins: list[tuple[Phi, Phi]] = []
        # assumed_not_poison() by block.
        self.assumed: dict[BasicBlock, dict[Value, None]] = {}
        # By recurrence, the sources of poison that every operand has whose
        # rewrite reads it: a phi poison only through them adds no poison.
        self.shared_poison: dict[Node, dict[Value, None]] = {}

    # Loops.

    def _preheader(self, header: BasicBlock) -> BasicBlock:
        blocks = self.manager.loops[header].blocks
        (preheader,) = [p for p in header.predecessors() if p not in blocks]
        return preheader

    def _latch(self, header: BasicBlock) -> BasicBlock:
        blocks = self.manager.loops[header].blocks
        (latch,) = [p for p in dict.fromkeys(header.predecessors()) if p in blocks]
        return latch

    def _loops_of(self, block: BasicBlock) -> list[BasicBlock]:
        """The headers of the loops containing `block`, innermost first."""
        headers = [
            header
            for header, loop in self.manager.loops.items()
            if block in loop.blocks
        ]
        headers.sort(key=lambda header: len(self.manager.loops[header].blocks))
        return headers

    def invariant(self, node: Node, header: BasicBlock) -> bool:
        blocks = self.manager.loops[header].blocks
        if isinstance(node, ConstantNode):
            return True
        if isinstance(node, UnknownNode):
            value = node.value
            return not (isinstance(value, Instruction) and value.parent in blocks)
        if isinstance(node, AddRecNode):
            if node.header is header or self.manager.encloses(header, node.header):
                return False
            return self.invariant(node.start, header) and self.invariant(
                node.step, header
            )
        if isinstance(node, (AddNode, ProductNode, MinMaxNode)):
            return all(self.invariant(op, header) for op in node.operands)
        assert isinstance(
            node, (MulNode, ExtendNode, TruncNode, UDivNode, PtrToIntNode)
        )
        return self.invariant(node.operand, header)

    # Dominance of instructions.

    def dominates(self, value: Value, before: Instruction) -> bool:
        """Whether `value` is available right before `before`."""
        if not isinstance(value, Instruction):
            return True
        block = value.parent
        if block is before.parent:
            instructions = block.instructions
            return instructions.index(value) < instructions.index(before)
        return self.dominators.dominates(block, before.parent)

    # Emitting.

    def _emit(
        self, instruction: Instruction, before: Instruction, name: str
    ) -> Instruction:
        instruction.name = self.fresh_name(name)
        insert_before(before, instruction)
        self.inserted.add(instruction)
        return instruction

    def _first_insertion(self, block: BasicBlock) -> Instruction:
        return next(inst for inst in block.instructions if not isinstance(inst, Phi))

    def _hoisted(self, before: Instruction, *operands: Value) -> Instruction:
        """Out of as many loops as the operands allow."""
        for header in self._loops_of(before.parent):
            blocks = self.manager.loops[header].blocks
            if any(
                isinstance(op, Instruction) and op.parent in blocks for op in operands
            ):
                break
            before = self._preheader(header).terminator()
        return before

    def _binop(
        self, kind: type, lhs: Value, rhs: Value, before: Instruction, name: str
    ) -> Value:
        """`InsertBinop`: fold constants, reuse an identical instruction
        just before, or insert one as far out of loops as possible."""
        if isinstance(lhs, ConstantInt) and isinstance(rhs, ConstantInt):
            bits = type_bits(lhs.type)
            assert bits is not None
            folded = _fold(kind, lhs.value, rhs.value, bits)
            if folded is not None:
                return self.constants.integer(lhs.type, folded)
        found = self._scan(before, kind, (lhs, rhs))
        if found is not None:
            return found
        before = self._hoisted(before, lhs, rhs)
        if kind is PtrAdd:
            return self._emit(PtrAdd(None, lhs, rhs), before, name)
        return self._emit(kind(None, lhs.type, lhs, rhs), before, name)

    def _scan(
        self,
        before: Instruction,
        kind: type,
        operands: tuple[Value, ...],
        result: Type | None = None,
    ) -> Instruction | None:
        """`InsertBinop`'s search: an instruction of `kind` without flags on
        `operands`, of type `result` if given, among the six before
        `before`. Constants come from the module pool and match by identity. An
        `add` or `mul` matches with its operands either way round: the
        program's `mul %a, %n` is our `mul %n, %a`, which LLVM finds as the
        value SCEV already knows for the product."""
        instructions = before.parent.instructions
        index = instructions.index(before)
        swapped = operands[::-1] if kind in _COMMUTATIVE else None
        for candidate in reversed(instructions[max(0, index - 6) : index]):
            if (
                type(candidate) is kind
                and not candidate.flags
                and (result is None or candidate.type == result)
                and (
                    all(
                        a is b
                        for a, b in zip(candidate.operands, operands, strict=False)
                    )
                    or (
                        swapped is not None
                        and all(
                            a is b
                            for a, b in zip(candidate.operands, swapped, strict=False)
                        )
                    )
                )
            ):
                return candidate
        return None

    def _cast(self, kind: type, value: Value, type: Type, before: Instruction) -> Value:
        if isinstance(value, ConstantInt) and isinstance(type, IntegerType):
            bits = type.bits
            source = type_bits(value.type)
            assert source is not None
            number = value.value
            if kind is ZExt:
                number %= 1 << source
            return self.constants.integer(type, wrap(number, bits))
        before = self._hoisted(before, value)
        found = self._scan(before, kind, (value,), type)
        if found is not None:
            return found
        return self._emit(kind(type, None, value), before, "lsr.cast")

    def convert(self, value: Value, type: Type, before: Instruction) -> Value:
        """`value` as `type` of the same or a smaller width: a no-op cast or a
        truncation."""
        if value.type == type:
            return value
        if isinstance(type, PointerType):
            if isinstance(value, ConstantInt) and value.value == 0:
                return self.constants.null(type)
            return self._cast(IntToPtr, value, type, before)
        if isinstance(value.type, PointerType):
            value = self._cast(PtrToInt, value, _integer(64), before)
        bits = type_bits(type)
        own = type_bits(value.type)
        assert bits is not None and own is not None
        if own > bits:
            value = self._cast(Trunc, value, type, before)
        assert value.type == type
        return value

    # Expansion.

    def remember_tested(
        self, node: Node, value: Instruction, guard: BasicBlock
    ) -> None:
        """Reuse an invariant whose poison would reach `guard`'s branch.

        A matching description alone is insufficient: reusing arithmetic
        with poison-generating flags can introduce poison on a new path.
        Only strict descendants of the consuming branch may use this value.
        Recurrences depend on the requested pre/post-increment interpretation
        and are deliberately excluded.
        """
        if not contains_recurrence(node):
            self._available.setdefault(node, []).append((value, guard))

    def _insertion_point(self, node: Node, before: Instruction) -> Instruction:
        """SCEVExpander's `expand()`: out of the loops the expression does not
        vary in; a recurrence of the loop it is in goes to that loop's header,
        unless used after its increment."""
        for header in self._loops_of(before.parent):
            if self.invariant(node, header):
                before = self._preheader(header).terminator()
                continue
            if (
                isinstance(node, AddRecNode)
                and node.header is header
                and header not in self.post_increment
            ):
                first = self._first_insertion(header)
                if before.parent is not header or not self.dominates(first, before):
                    before = first
            break
        return before

    def expand(self, node: Node, before: Instruction) -> Value:
        before = self._insertion_point(node, before)
        # A post-increment expansion of a recurrence is another value.
        key = (node, before, frozenset(self.post_increment))
        known = self._expanded.get(key)
        if known is not None:
            return known
        for value, guard in self._available.get(node, ()):
            if (
                value._parent is not None
                and self.dominators.strictly_dominates(guard, before.parent)
                and self.dominates(value, before)
            ):
                return value
        value = self._visit(node, before)
        self._expanded[key] = value
        return value

    def _visit(self, node: Node, before: Instruction) -> Value:
        if isinstance(node, ConstantNode):
            if isinstance(node.type, PointerType):
                assert node.value == 0
                return self.constants.null(node.type)
            return self.constants.integer(node.type, node.value)
        if isinstance(node, UnknownNode):
            return node.value
        if isinstance(node, AddRecNode):
            return self._add_rec(node, before)
        if isinstance(node, AddNode):
            return self._add(node, before)
        if isinstance(node, MulNode):
            return self._mul(node, before)
        if isinstance(node, ProductNode):
            return self._product(node, before)
        if isinstance(node, MinMaxNode):
            return self._min_max(node, before)
        if isinstance(node, ExtendNode):
            operand = self.expand(node.operand, before)
            return self._cast(SExt if node.signed else ZExt, operand, node.type, before)
        if isinstance(node, TruncNode):
            operand = self.expand(node.operand, before)
            return self._cast(Trunc, operand, node.type, before)
        if isinstance(node, PtrToIntNode):
            operand = self.expand(node.operand, before)
            return self._cast(PtrToInt, operand, node.type, before)
        assert isinstance(node, UDivNode)
        operand = self.expand(node.operand, before)
        divisor = node.divisor
        if divisor & (divisor - 1) == 0:
            shift = self.constants.integer(node.type, divisor.bit_length() - 1)
            return self._binop(LShr, operand, shift, before, "lsr.udiv")
        return self._binop(
            UDiv,
            operand,
            self.constants.integer(node.type, divisor),
            before,
            "lsr.udiv",
        )

    def _relevant_depth(self, node: Node) -> int:
        """How deep in the loop nest the node varies, for ordering sums."""
        if isinstance(node, ConstantNode):
            return -1
        if isinstance(node, UnknownNode):
            value = node.value
            if not isinstance(value, Instruction):
                return -1
            loops = self._loops_of(value.parent)
            return len(loops)
        if isinstance(node, AddRecNode):
            own = len(self._loops_of(node.header))
            return max(
                own, self._relevant_depth(node.start), self._relevant_depth(node.step)
            )
        if isinstance(node, (AddNode, ProductNode, MinMaxNode)):
            return max(self._relevant_depth(op) for op in node.operands)
        assert isinstance(
            node, (MulNode, ExtendNode, TruncNode, UDivNode, PtrToIntNode)
        )
        return self._relevant_depth(node.operand)

    def _add(self, node: AddNode, before: Instruction) -> Value:
        """`visitAddExpr`: pointers first, then outer loops before inner ones,
        negated summands last, constants last; a pointer takes the rest of
        its loop level as one byte offset. A complement, -1 - x, is
        `xor x, -1`, as the program wrote it and as the DAG combiner makes
        SCEVExpander's `sub -1, x`."""
        complement = _complemented(node)
        if complement is not None:
            operand = self.expand(complement, before)
            all_ones = self.constants.integer(node.type, -1)
            return self._binop(Xor, operand, all_ones, before, "lsr.not")
        operands = list(reversed(node.operands))
        operands.sort(
            key=lambda op: (
                not isinstance(op.type, PointerType),
                self._relevant_depth(op),
                _is_negative(op),
            )
        )
        total: Value | None = None
        index = 0
        while index < len(operands):
            operand = operands[index]
            if total is None:
                total = self.expand(operand, before)
                index += 1
                continue
            if isinstance(total.type, PointerType):
                depth = self._relevant_depth(operand)
                group: list[Node] = []
                while (
                    index < len(operands)
                    and self._relevant_depth(operands[index]) == depth
                ):
                    group.append(operands[index])
                    index += 1
                offset_type = _integer(64)
                offset_node = (
                    group[0] if len(group) == 1 else AddNode(offset_type, tuple(group))
                )
                offset = self.convert(
                    self.expand(offset_node, before), offset_type, before
                )
                total = self._binop(PtrAdd, total, offset, before, "scevgep")
                continue
            if isinstance(operand, MulNode) and _is_negative(operand):
                negated = self.expand(_negate(operand), before)
                total = self._binop(Sub, total, negated, before, "lsr.sub")
            else:
                value = self.expand(operand, before)
                if isinstance(total, ConstantInt):
                    total, value = value, total
                total = self._binop(Add, total, value, before, "lsr.add")
            index += 1
        assert total is not None
        return total

    def _mul(self, node: MulNode, before: Instruction) -> Value:
        operand = self.expand(node.operand, before)
        factor = node.factor
        bits = type_bits(node.type)
        assert bits is not None
        if factor == -1:
            zero = self.constants.integer(node.type, 0)
            return self._binop(Sub, zero, operand, before, "lsr.neg")
        unsigned = factor % (1 << bits)
        if unsigned & (unsigned - 1) == 0:
            shift = self.constants.integer(node.type, unsigned.bit_length() - 1)
            return self._binop(Shl, operand, shift, before, "lsr.shl")
        constant = self.constants.integer(node.type, factor)
        return self._binop(Mul, operand, constant, before, "lsr.mul")

    def _product(self, node: ProductNode, before: Instruction) -> Value:
        """`visitMulExpr`: the operands of outer loops first."""
        operands = sorted(node.operands, key=self._relevant_depth)
        total = self.expand(operands[0], before)
        for operand in operands[1:]:
            value = self.expand(operand, before)
            total = self._binop(Mul, total, value, before, "lsr.mul")
        return total

    def _min_max(self, node: MinMaxNode, before: Instruction) -> Value:
        """`visitSMaxExpr` and the like, from the last operand to the first,
        as a compare and a select each."""
        predicate = _MIN_MAX_PREDICATES[node.kind]
        total = self.expand(node.operands[-1], before)
        for operand in reversed(node.operands[:-1]):
            value = self.expand(operand, before)
            at = self._hoisted(before, total, value)
            compare = self._emit(ICmp(None, predicate, total, value), at, node.kind)
            total = self._emit(Select(None, compare, total, value), at, node.kind)
        return total

    # Recurrences.

    def _reusable_phi(self, node: AddRecNode) -> Phi | None:
        """`getAddRecExprPHILiterally`'s reuse: a header phi with this very
        recurrence whose increment is a plain step, `isExpandedAddRecExprPHI`."""
        header = node.header
        if self._reads_post_increment(node):
            # The phi's start or step read the enclosing recurrence before
            # its increment.
            return None
        latch = self._latch(header)
        analysis = self.manager.of(header)
        preheader_end = self._preheader(header).terminator()
        for phi in header.instructions:
            if not isinstance(phi, Phi):
                break
            described = analysis.describe(phi)
            if described is None:
                continue
            if self.phi_nodes.get(phi) != node and (
                node_of(described, header, self.manager) != node
            ):
                continue
            increment = phi.operands[phi.operands.index(latch) - 1]
            if not self._plain_increment_of(phi, increment, preheader_end):
                continue
            flagged = self._reuse_poison(node, phi, latch, increment, described)
            if flagged is not None:
                # As LLVM's `canReuseInstruction()` drops the flags of what
                # it reuses, flags that would make the phi poison where the
                # expansion is not go.
                for instruction in flagged:
                    instruction.flags &= ~POISON_FLAGS
                _drop_wrap_flags(phi, increment)
                if isinstance(increment, Phi) and not any(
                    join is increment for _, join in self.reused_joins
                ):
                    self.reused_joins.append((phi, increment))
                return phi
        return None

    def _reuse_poison(
        self,
        node: AddRecNode,
        phi: Phi,
        latch: BasicBlock,
        increment: Value,
        described: Expression,
    ) -> list[Instruction] | None:
        """`_reuse_poison()` for a phi of the program; the expander's own
        phis and instructions compute their descriptions without flags, so
        they add no poison, nor do sources of poison that every operand
        whose rewrite reads `node` has (`shared_poison`)."""
        if phi in self.inserted:
            return []
        # Mostly the description reads every source itself, and then more
        # values that cannot be poison change nothing: do not collect those
        # of all blocks above the loop.
        if _reuse_poison(phi, latch, increment, described, {}) == []:
            return []
        preheader = self._preheader(phi.parent)
        assumed = dict(assumed_not_poison(preheader, self.dominators, self.assumed))
        assumed.update(dict.fromkeys(self.inserted))
        assumed.update(self.shared_poison.get(node, {}))
        return _reuse_poison(phi, latch, increment, described, assumed)

    def _reads_post_increment(self, node: AddRecNode) -> bool:
        """Whether the start or step of `node` contain a recurrence that
        post-increment uses read incremented."""
        post_increment = self.post_increment
        if not post_increment:
            return False
        stack = [node.start, node.step]
        while stack:
            current = stack.pop()
            if isinstance(current, AddRecNode) and current.header in post_increment:
                return True
            stack.extend(_children(current))
        return False

    def _plain_increment_of(
        self, phi: Phi, increment: Value, preheader_end: Instruction
    ) -> bool:
        """Whether `increment` adds invariants to `phi`. A phi of the loop
        that joins such increments from its branches counts as well: the
        analysis described it, so they all add the same (gcc's
        `htab_traverse`, which advances a pointer in either branch). LLVM's
        `isExpandedAddRecExprPHI` takes one chain only, but SCEV describes
        no such phi of GEPs, and a new phi would recompute the increment."""
        if (
            isinstance(increment, Phi)
            and increment.parent is not phi.parent
            and increment.parent in self.manager.loops[phi.parent].blocks
        ):
            return all(
                self._plain_chain_of(phi, incoming, preheader_end)
                for incoming in increment.operands[0::2]
            )
        return self._plain_chain_of(phi, increment, preheader_end)

    def _plain_chain_of(
        self, phi: Phi, increment: Value, preheader_end: Instruction
    ) -> bool:
        current: Value = increment
        for _ in range(8):
            if not isinstance(current, (Add, Sub, PtrAdd)):
                return False
            step = current.operands[1]
            if not self.dominates(step, preheader_end) and not (
                isinstance(step, Instruction)
                and step.parent not in self.manager.loops[phi.parent].blocks
            ):
                return False
            current = current.operands[0]
            if current is phi:
                return True
        return False

    def phi_for(self, node: AddRecNode) -> Phi:
        """The phi of a recurrence: reused or new."""
        reused = self._reusable_phi(node)
        if reused is not None:
            return reused
        header = node.header
        preheader = self._preheader(header)
        latch = self._latch(header)
        start = self.expand(node.start, preheader.terminator())
        start = self.convert(start, node.type, preheader.terminator())
        step_node = node.step
        subtract = not isinstance(node.type, PointerType) and _is_negative(step_node)
        if subtract:
            assert isinstance(step_node, MulNode)
            step_node = _negate(step_node)
        step = self.expand(step_node, self._first_insertion(header))
        phi = Phi(None, node.type, [])
        phi.name = self.fresh_name("lsr.iv")
        phi._parent = header
        header.instructions.insert(0, phi)
        self.inserted.add(phi)
        self.new_phis.append(phi)
        self.phi_nodes[phi] = node
        position = self.increment_positions.get(header, latch.terminator())
        if isinstance(node.type, PointerType):
            step = self.convert(step, _integer(64), position)
            increment = self._emit(PtrAdd(None, phi, step), position, "scevgep")
        elif subtract:
            increment = self._emit(
                Sub(None, node.type, phi, step), position, "lsr.iv.next"
            )
        else:
            increment = self._emit(
                Add(None, node.type, phi, step), position, "lsr.iv.next"
            )
        operands: list[Value] = []
        for predecessor in header.predecessors():
            operands += [increment if predecessor is latch else start, predecessor]
        phi.operands = operands
        phi.__post_init__()
        return phi

    def sink_joined_increments(self) -> None:
        """After the rewrite, the joins of reused phis' increments. The
        rewrite computes sums of the phi and the step anew where uses read
        it incremented; those the branch's own increment dominates read
        that instead. If then nothing but the join reads the increments,
        all the same, they become one at the join, as InstCombine's
        `foldPHIArgBinOpIntoPHI` does: the branches' sums pay where they
        serve tests after the increment (gcc's `htab_traverse`), but where
        the rewrite tests before it, they would cost an increment per
        branch and a copy at the join (SIBsim4's `exon_cores`)."""
        for phi, join in self.reused_joins:
            if join._parent is None:
                continue
            incomings: list[Value] = []
            for incoming in join.operands[0::2]:
                if not any(incoming is known for known in incomings):
                    incomings.append(incoming)
            if not all(_same_increment(phi, incomings[0], i) for i in incomings):
                continue
            for incoming in incomings:
                self._merge_copies(phi, incoming)
            if not all(
                use.user is join for incoming in incomings for use in incoming.uses
            ):
                continue
            first = incomings[0]
            assert isinstance(first, Instruction)
            first.parent.instructions.remove(first)
            first._parent = None
            insert_before(self._first_insertion(join.parent), first)
            replace_all_uses_with(join, first)
            erase_instruction(join)
            for incoming in incomings[1:]:
                assert isinstance(incoming, Instruction)
                erase_instruction(incoming)

    def _merge_copies(self, phi: Phi, increment: Value) -> None:
        """Uses of sums of `phi` like `increment` that it dominates read it."""
        for use in list(phi.uses):
            copy = use.user
            if (
                copy is not increment
                and isinstance(copy, Instruction)
                and copy._parent is not None
                and _same_increment(phi, increment, copy)
                and self.dominates(increment, copy)
            ):
                replace_all_uses_with(copy, increment)
                erase_instruction(copy)

    def _add_rec(self, node: AddRecNode, before: Instruction) -> Value:
        phi = self.phi_for(node)
        if node.header not in self.post_increment:
            return phi
        latch = self._latch(node.header)
        increment = phi.operands[phi.operands.index(latch) - 1]
        if self.dominates(increment, before):
            return increment
        # The increment does not reach this use: increment once more here.
        step = self.expand(node.step, self._first_insertion(node.header))
        if isinstance(node.type, PointerType):
            step = self.convert(step, _integer(64), before)
            return self._emit(PtrAdd(None, phi, step), before, "scevgep")
        return self._emit(Add(None, node.type, phi, step), before, "lsr.iv.next")


def _increment_steps(phi: Phi, increment: Value, steps: list[Value]) -> None:
    """The steps the increments from `phi` to `increment` add, which
    `_plain_increment_of()` accepted."""
    if isinstance(increment, Phi):
        for incoming in increment.operands[0::2]:
            _increment_steps(phi, incoming, steps)
        return
    current = increment
    while current is not phi:
        assert isinstance(current, (Add, Sub, PtrAdd))
        steps.append(current.operands[1])
        current = current.operands[0]


def _reuse_poison(
    phi: Phi,
    latch: BasicBlock,
    increment: Value,
    described: Expression,
    assumed: dict[Value, None],
) -> list[Instruction] | None:
    """None where `phi` may be poison where an expansion of `described` is
    not, which equal descriptions do not rule out: `(%x - %x) - 1` is
    described as -1, but is poison where `%x` is. Its start must have no
    source of poison the description's start does not read, and its steps
    none that the start or step do not; values in `assumed` cannot be
    poison when the loop is entered. Otherwise the instructions whose
    flags must go for that, as for a start `zext nneg i32 %n to i64` of
    the description's `zext i32 %n to i64` (`poison_only_without_flags()`),
    in a fixed order."""
    start_inputs = poison_inputs(described.start, always=True)
    if described.base is not None:
        start_inputs[described.base] = None
    start_inputs.update(assumed)
    step_inputs = poison_inputs(described.step, always=True)
    flagged: dict[Instruction, None] = {}
    operands = phi.operands
    for index in range(0, len(operands), 2):
        if operands[index + 1] is latch:
            continue
        sources = poison_sources(operands[index], start_inputs)
        if not _flagged_only(sources, start_inputs, flagged):
            return None
    steps: list[Value] = []
    _increment_steps(phi, increment, steps)
    inputs = start_inputs | step_inputs
    for step in steps:
        if not _flagged_only(poison_sources(step, inputs), inputs, flagged):
            return None
    return list(flagged)


def _flagged_only(
    sources: dict[Value, None],
    inputs: dict[Value, None],
    flagged: dict[Instruction, None],
) -> bool:
    """Whether every source not in `inputs` is poison only through flags,
    which go into `flagged`."""
    for source in sources:
        if source in inputs:
            continue
        if not isinstance(source, Instruction) or not poison_only_without_flags(source):
            return False
        flagged[source] = None
    return True


def _drop_wrap_flags(phi: Phi, increment: Value) -> None:
    """Clear `nsw` and `nuw` on the increments from `phi` to `increment`,
    which `_plain_increment_of()` accepted: a phi reused for a recurrence
    computes it modulo its width, also where a flag would make it poison."""
    if isinstance(increment, Phi):
        for incoming in increment.operands[0::2]:
            _drop_wrap_flags(phi, incoming)
        return
    current = increment
    while current is not phi:
        assert isinstance(current, (Add, Sub, PtrAdd))
        current.flags &= ~(FLAG_NSW | FLAG_NUW)
        current = current.operands[0]


def _same_increment(phi: Phi, first: Value, other: Value) -> bool:
    """Whether `other` adds to `phi` what `first` does, in one step."""
    if not isinstance(first, (Add, Sub, PtrAdd)) or type(other) is not type(first):
        return False
    assert isinstance(other, Instruction)
    if first.operands[0] is not phi or other.operands[0] is not phi:
        return False
    step, other_step = first.operands[1], other.operands[1]
    return step is other_step


def _fold(kind: type, lhs: int, rhs: int, bits: int) -> int | None:
    unsigned = (1 << bits) - 1
    if kind is Add:
        return wrap(lhs + rhs, bits)
    if kind is Sub:
        return wrap(lhs - rhs, bits)
    if kind is Mul:
        return wrap(lhs * rhs, bits)
    if kind is Shl:
        return wrap(lhs << rhs, bits) if 0 <= rhs < bits else None
    if kind is LShr:
        return wrap((lhs & unsigned) >> rhs, bits) if 0 <= rhs < bits else None
    if kind is UDiv:
        return wrap((lhs & unsigned) // (rhs & unsigned), bits) if rhs else None
    if kind is Xor:
        return wrap(lhs ^ rhs, bits)
    return None


_COMMUTATIVE = (Add, Mul, Xor)
