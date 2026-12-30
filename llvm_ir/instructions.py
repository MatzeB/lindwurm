from __future__ import annotations

from collections.abc import Iterable, Sequence
from dataclasses import dataclass, field
from enum import Enum
from typing import ClassVar

from .attributes import Attribute, AttributeGroup
from .basic_block import BasicBlock, Instruction
from .constants import ConstantAggregateZero, ConstantInt, ConstantVector, UndefValue
from .function import Function
from .metadata import Metadata
from .types import (
    ArrayType,
    FunctionType,
    IntegerType,
    PointerType,
    StructType,
    Type,
    VectorType,
    typ_i1,
    typ_token,
    typ_void,
)
from .values import Use, User, Value


class Predicate(Enum):
    EQ = 0
    NE = 1
    SLT = 2
    SGT = 3
    SLE = 4
    SGE = 5
    ULT = 6
    UGT = 7
    ULE = 8
    UGE = 9
    OEQ = 10
    ONE = 11
    OLT = 12
    OGT = 13
    OLE = 14
    OGE = 15
    ORD = 16
    UNO = 17
    UEQ = 18
    UNE = 19
    # `fcmp true` and `fcmp false`: the comparison that always or never holds.
    FCMP_TRUE = 20
    FCMP_FALSE = 21


# Unsigned relations have both integer and unordered floating-point meanings.
ICMP_PREDICATES: frozenset[Predicate] = frozenset(
    (
        Predicate.EQ,
        Predicate.NE,
        Predicate.SLT,
        Predicate.SGT,
        Predicate.SLE,
        Predicate.SGE,
        Predicate.ULT,
        Predicate.UGT,
        Predicate.ULE,
        Predicate.UGE,
    )
)
FCMP_PREDICATES: frozenset[Predicate] = frozenset(Predicate) - {
    Predicate.EQ,
    Predicate.NE,
    Predicate.SLT,
    Predicate.SGT,
    Predicate.SLE,
    Predicate.SGE,
}


# Promises an instruction makes about its operands; the result is poison where
# one does not hold. They never change a result that is not poison, so whoever
# does not want to use them may ignore them.
FLAG_NSW = 1 << 0
FLAG_NUW = 1 << 1
# The division leaves no remainder, the shift moves out no set bits.
FLAG_EXACT = 1 << 2
# The operands of an `or` have no set bit in common, so it is also an `add`.
FLAG_DISJOINT = 1 << 3
# The operand of a `zext` or `uitofp` is not negative, so it is also a `sext`
# or `sitofp`.
FLAG_NNEG = 1 << 4
# The operands of an `icmp` have the same sign, so signed and unsigned
# predicates agree.
FLAG_SAMESIGN = 1 << 5

# The fast-math flags: what an optimizer may assume about, or do to, floating
# point arithmetic.
FLAG_REASSOC = 1 << 6  # Reassociate.
FLAG_NNAN = 1 << 7  # No operand or result is a NaN.
FLAG_NINF = 1 << 8  # No operand or result is an infinity.
FLAG_NSZ = 1 << 9  # The sign of a zero does not matter.
FLAG_ARCP = 1 << 10  # Multiply by the reciprocal instead of dividing.
FLAG_CONTRACT = 1 << 11  # Fuse operations, as in a multiply-add.
FLAG_AFN = 1 << 12  # Approximate library functions.
# The operand of an `addrspacecast` is not null, so a null result need not
# be the null of the destination address space.
FLAG_NONNULL = 1 << 13
# `fast` is all of them.
FAST_MATH_FLAGS = (
    FLAG_REASSOC
    | FLAG_NNAN
    | FLAG_NINF
    | FLAG_NSZ
    | FLAG_ARCP
    | FLAG_CONTRACT
    | FLAG_AFN
)

# The keywords, in the order they are written.
FLAG_KEYWORDS = {
    FLAG_REASSOC: "reassoc",
    FLAG_NNAN: "nnan",
    FLAG_NINF: "ninf",
    FLAG_NSZ: "nsz",
    FLAG_ARCP: "arcp",
    FLAG_CONTRACT: "contract",
    FLAG_AFN: "afn",
    FLAG_NUW: "nuw",
    FLAG_NSW: "nsw",
    FLAG_EXACT: "exact",
    FLAG_DISJOINT: "disjoint",
    FLAG_NNEG: "nneg",
    FLAG_SAMESIGN: "samesign",
    FLAG_NONNULL: "nonnull",
}


class AtomicOrdering(Enum):
    """How an atomic memory access is ordered against the ones of other
    threads. The value is the keyword."""

    UNORDERED = "unordered"
    MONOTONIC = "monotonic"
    ACQUIRE = "acquire"
    RELEASE = "release"
    ACQUIRE_RELEASE = "acq_rel"
    SEQUENTIALLY_CONSISTENT = "seq_cst"


@dataclass(slots=True)
class Alloca(Instruction):
    allocated_type: Type
    # As everywhere: a power of two, or 0 if the input does not say.
    align: int
    # The argument memory of a call, allocated by the caller.
    inalloca: bool
    # Holds the error value a swifterror parameter points to.
    swifterror: bool

    def __init__(
        self,
        parent: BasicBlock | None,
        array_size: Value,
        allocated_type: Type,
        align: int,
        address_space_id: int = 0,
    ) -> None:
        Instruction.__init__(
            self,
            type=PointerType(address_space_id),
            operands=[array_size],
            parent=parent,
        )
        self.allocated_type = allocated_type
        self.align = align
        self.inalloca = False
        self.swifterror = False

    __eq__ = object.__eq__
    __hash__ = object.__hash__

    OP_num_elements: ClassVar[int] = 0


class Return(Instruction):
    def __init__(self, parent: BasicBlock | None, value: Value | None) -> None:
        if value is None:
            operands: list[Value] = []
        else:
            operands = [value]
        Instruction.__init__(self, type=typ_void, operands=operands, parent=parent)

    __eq__ = object.__eq__
    __hash__ = object.__hash__

    is_terminator: ClassVar[bool] = True

    OP_VALUE: ClassVar[int] = 0


class Unreachable(Instruction):
    """Control never gets here, typically after a call that does not return.
    Reaching it is undefined behavior, so it has no successors and needs no
    code."""

    def __init__(self, parent: BasicBlock | None) -> None:
        Instruction.__init__(self, type=typ_void, operands=(), parent=parent)

    is_terminator: ClassVar[bool] = True


class Br(Instruction):
    def __init__(self, parent: BasicBlock | None, operands: Sequence[Value]) -> None:
        assert len(operands) >= 1
        super().__init__(type=typ_void, operands=operands, parent=parent)

    is_terminator: ClassVar[bool] = True


class Switch(Instruction):
    def __init__(
        self,
        parent: BasicBlock | None,
        value: Value,
        default_dest: Value,
        cases: list[tuple[Value, Value]],
    ) -> None:
        operands = [value, default_dest]
        for case in cases:
            operands += case
        super().__init__(type=typ_void, parent=parent, operands=operands)

    OP_VALUE: ClassVar[int] = 0
    OP_DEFAULT_DEST: ClassVar[int] = 1

    is_terminator: ClassVar[bool] = True


class Phi(Instruction):
    def __init__(
        self, parent: BasicBlock | None, type: Type, operands: Sequence[Value]
    ) -> None:
        operands_len = len(operands)
        # A block without predecessors has a phi without inputs.
        assert (operands_len % 2) == 0
        Instruction.__init__(self, type=type, operands=operands, parent=parent)

    def get_operand_for(self, bb: BasicBlock) -> Value:
        operands = self.operands
        index = 0
        num_operands = len(operands)
        while index < num_operands:
            if operands[index + 1] == bb:
                return operands[index]
            index += 2
        raise ValueError("no operand matches basic block")


@dataclass(slots=True)
class ComparisonOp(Instruction):
    pred: Predicate = field(init=False, default=Predicate.EQ)

    def __init__(
        self, parent: BasicBlock | None, pred: Predicate, lhs: Value, rhs: Value
    ) -> None:
        # Vectors compare element by element.
        result_type: Type = typ_i1
        operand_type = lhs.type
        if isinstance(operand_type, VectorType):
            result_type = VectorType(
                typ_i1, operand_type.num_elements, operand_type.scalable
            )
        Instruction.__init__(self, type=result_type, operands=(lhs, rhs), parent=parent)
        self.pred = pred

    __eq__ = object.__eq__
    __hash__ = object.__hash__


@dataclass(slots=True)
class Load(Instruction):
    # Lower bound on the byte offset within the object, from preparation.
    min_object_offset: int
    align: int
    # An atomic access of a vector that is atomic per element only.
    elementwise: bool
    # The access has effects beyond memory and may not be removed or reordered.
    volatile: bool
    # Set for an atomic access: `load atomic ...`.
    ordering: AtomicOrdering | None
    # `syncscope("name")`: whom the access is atomic against, None for everyone.
    sync_scope: bytes | None

    def __init__(
        self, parent: BasicBlock | None, datatype: Type, ptr: Value, align: int
    ) -> None:
        Instruction.__init__(self, type=datatype, operands=(ptr,), parent=parent)
        self.align = align
        self.elementwise = False
        self.volatile = False
        self.ordering = None
        self.min_object_offset = 0
        self.sync_scope = None

    OP_ptr: ClassVar[int] = 0

    __eq__ = object.__eq__
    __hash__ = object.__hash__


@dataclass(slots=True)
class Store(Instruction):
    # Lower bound on the byte offset within the object, from preparation.
    min_object_offset: int
    align: int
    # The access has effects beyond memory and may not be removed or reordered.
    volatile: bool
    # Set for an atomic access: `store atomic ...`.
    ordering: AtomicOrdering | None
    # `syncscope("name")`: whom the access is atomic against, None for everyone.
    sync_scope: bytes | None

    def __init__(
        self, parent: BasicBlock | None, value: Value, ptr: Value, align: int
    ) -> None:
        Instruction.__init__(self, type=typ_void, operands=(value, ptr), parent=parent)
        self.align = align
        self.volatile = False
        self.ordering = None
        self.min_object_offset = 0
        self.sync_scope = None

    OP_value: ClassVar[int] = 0
    OP_ptr: ClassVar[int] = 1

    __eq__ = object.__eq__
    __hash__ = object.__hash__


@dataclass(slots=True)
class AtomicCmpXchg(Instruction):
    """`cmpxchg ptr %p, T %expected, T %new <ordering> <ordering>`: store
    `%new` if memory holds `%expected`. The result is `{ T, i1 }`, what was
    loaded and whether the store happened."""

    weak: bool
    volatile: bool
    success_ordering: AtomicOrdering
    failure_ordering: AtomicOrdering
    sync_scope: bytes | None
    align: int

    def __init__(
        self,
        parent: BasicBlock | None,
        ptr: Value,
        expected: Value,
        new: Value,
        success_ordering: AtomicOrdering,
        failure_ordering: AtomicOrdering,
    ) -> None:
        Instruction.__init__(
            self,
            type=StructType((expected.type, typ_i1)),
            operands=(ptr, expected, new),
            parent=parent,
        )
        self.weak = False
        self.volatile = False
        self.success_ordering = success_ordering
        self.failure_ordering = failure_ordering
        self.sync_scope = None
        self.align = 0

    OP_ptr: ClassVar[int] = 0
    OP_expected: ClassVar[int] = 1
    OP_new: ClassVar[int] = 2

    __eq__ = object.__eq__
    __hash__ = object.__hash__


# The operations of `atomicrmw`, as they are written.
ATOMIC_RMW_OPERATIONS = frozenset(
    (
        "xchg",
        "add",
        "sub",
        "and",
        "nand",
        "or",
        "xor",
        "max",
        "min",
        "umax",
        "umin",
        "fadd",
        "fsub",
        "fmax",
        "fmin",
        "fmaximum",
        "fminimum",
        "fmaximumnum",
        "fminimumnum",
        "uinc_wrap",
        "udec_wrap",
        "usub_cond",
        "usub_sat",
    )
)


@dataclass(slots=True)
class AtomicRMW(Instruction):
    """`atomicrmw <operation> ptr %p, T %value <ordering>`: replace what memory
    holds by the operation applied to it and `%value`. The result is what it
    held before."""

    operation: str
    volatile: bool
    # Atomic per element of a vector only.
    elementwise: bool
    ordering: AtomicOrdering
    sync_scope: bytes | None
    align: int

    def __init__(
        self,
        parent: BasicBlock | None,
        operation: str,
        ptr: Value,
        value: Value,
        ordering: AtomicOrdering,
    ) -> None:
        Instruction.__init__(
            self, type=value.type, operands=(ptr, value), parent=parent
        )
        self.operation = operation
        self.volatile = False
        self.elementwise = False
        self.ordering = ordering
        self.sync_scope = None
        self.align = 0

    OP_ptr: ClassVar[int] = 0
    OP_value: ClassVar[int] = 1

    __eq__ = object.__eq__
    __hash__ = object.__hash__


@dataclass(slots=True)
class Fence(Instruction):
    """`fence <ordering>`: a barrier between the atomic accesses before and
    after it."""

    ordering: AtomicOrdering
    sync_scope: bytes | None

    def __init__(self, parent: BasicBlock | None, ordering: AtomicOrdering) -> None:
        Instruction.__init__(self, type=typ_void, operands=(), parent=parent)
        self.ordering = ordering
        self.sync_scope = None

    __eq__ = object.__eq__
    __hash__ = object.__hash__


@dataclass(slots=True)
class DbgRecord(Instruction):
    """`#dbg_value(i32 %x, !var, !DIExpression(), !location)` and its like:
    debug information about the instruction that follows. The arguments are
    operands, each a `MetadataAsValue`. It computes nothing and may be ignored.
    """

    kind: str

    def __init__(
        self, parent: BasicBlock | None, kind: str, arguments: Iterable[Value]
    ) -> None:
        Instruction.__init__(self, type=typ_void, operands=arguments, parent=parent)
        self.kind = kind

    __eq__ = object.__eq__
    __hash__ = object.__hash__


class TailCallKind(Enum):
    """What a call says about being a tail call. The value is the keyword."""

    NONE = ""
    TAIL = "tail"
    MUSTTAIL = "musttail"
    NOTAIL = "notail"


@dataclass(slots=True)
class OperandBundle:
    """`"tag"(inputs...)` on a call: operands the callee does not receive, for
    whoever knows the tag. The inputs are operands of the call, behind its
    arguments; `start` and `end` say which."""

    tag: bytes
    start: int
    end: int


@dataclass(slots=True)
class InlineAsm(Value):
    """`asm "code", "constraints"` as the callee of a call."""

    asm_string: bytes
    constraints: bytes
    side_effects: bool = False
    align_stack: bool = False
    intel_dialect: bool = False
    can_unwind: bool = False

    __eq__ = object.__eq__
    __hash__ = object.__hash__


class MetadataAsValue(User):
    """A `metadata` operand, as debug and constrained floating point
    intrinsics take them.

    A value in that position, `metadata i32 %x`, is operand 0, so that it is a
    use like any other and a forward reference to it resolves. Everything else
    is `metadata`.
    """

    metadata: Metadata | None

    def __init__(
        self, type: Type, metadata: Metadata | None, value: Value | None = None
    ) -> None:
        User.__init__(self, type=type, operands=() if value is None else (value,))
        self.metadata = metadata

    @property
    def value(self) -> Value | None:
        operands = self.operands
        return operands[0] if operands else None


@dataclass(slots=True)
class CallBase(Instruction):
    function_type: FunctionType
    tail_kind: TailCallKind
    argument_attributes: tuple[tuple[Attribute, ...], ...]
    return_attributes: tuple[Attribute, ...]
    attributes: tuple[Attribute, ...]
    attribute_groups: list[AttributeGroup]
    # The number of the calling convention, see `llvm_ir.calling_convention`.
    calling_convention: int
    # How many of the operands behind the target are arguments; operand bundle
    # inputs follow them.
    num_arguments: int
    bundles: list[OperandBundle]
    # `...` at the end of the arguments: a musttail call passing on the
    # variadic arguments of its caller.
    forwards_variadic_arguments: bool

    def __init__(
        self,
        parent: BasicBlock | None,
        function_type: FunctionType,
        target: Value,
        arguments: Iterable[Value],
        tail: bool,
        argument_attributes: Iterable[tuple[Attribute, ...]] = (),
    ) -> None:
        return_type = function_type.return_type
        Instruction.__init__(
            self, type=return_type, operands=(target, *arguments), parent=parent
        )
        self.tail_kind = TailCallKind.TAIL if tail else TailCallKind.NONE
        self.function_type = function_type
        self.argument_attributes = tuple(argument_attributes)
        self.return_attributes = ()
        self.attributes = ()
        self.attribute_groups = []
        self.calling_convention = 0
        self.num_arguments = len(self.operands) - 1
        self.bundles = []
        self.forwards_variadic_arguments = False

    OP_target: ClassVar[int] = 0

    def isIntrinsic(self) -> bool:  # noqa: N802 -- Match LLVM's API.
        """Whether this directly calls a function in the intrinsic namespace."""
        target = self.operands[self.OP_target]
        return isinstance(target, Function) and target.isIntrinsic()

    @property
    def tail(self) -> bool:
        """Whether the call is marked as one that may or must be a tail call."""
        return self.tail_kind in (TailCallKind.TAIL, TailCallKind.MUSTTAIL)

    @property
    def arguments(self) -> list[Value]:
        """What the callee receives: not the target, not the bundle inputs."""
        return self.operands[1 : 1 + self.num_arguments]

    def add_bundle(self, tag: bytes, inputs: Iterable[Value]) -> None:
        operands = self.operands
        start = len(operands)
        for value in inputs:
            value.uses.append(Use(self, len(operands)))
            operands.append(value)
        self.bundles.append(OperandBundle(tag, start, len(operands)))

    __eq__ = object.__eq__
    __hash__ = object.__hash__


class Call(CallBase):
    pass


class Invoke(CallBase):
    """`invoke ... to label %normal unwind label %unwind`: a call that ends
    its block. The two destinations are the last operands."""

    is_terminator: ClassVar[bool] = True

    def set_destinations(self, normal: Value, unwind: Value) -> None:
        operands = self.operands
        for destination in (normal, unwind):
            destination.uses.append(Use(self, len(operands)))
            operands.append(destination)

    @property
    def normal_destination(self) -> Value:
        return self.operands[-2]

    @property
    def unwind_destination(self) -> Value:
        return self.operands[-1]


class CallBr(CallBase):
    """`callbr ... to label %fallthrough [label %indirect, ...]`: a call, of
    inline assembly in practice, that may branch to one of several labels. The
    destinations are the last operands, the fallthrough first."""

    # Set by `set_destinations()`.
    num_indirect_destinations: int

    is_terminator: ClassVar[bool] = True

    def set_destinations(self, fallthrough: Value, indirect: Iterable[Value]) -> None:
        operands = self.operands
        count = -1
        for destination in (fallthrough, *indirect):
            destination.uses.append(Use(self, len(operands)))
            operands.append(destination)
            count += 1
        self.num_indirect_destinations = count

    @property
    def destinations(self) -> list[Value]:
        """The fallthrough destination followed by the indirect ones."""
        return self.operands[-(self.num_indirect_destinations + 1) :]


class LandingPadClause(Enum):
    """The value is the keyword."""

    CATCH = "catch"
    FILTER = "filter"


@dataclass(slots=True)
class LandingPad(Instruction):
    """`landingpad <type> [cleanup] (catch T v | filter [N x T] v)*`: where an
    invoke unwinds to. The operands are the clause values."""

    cleanup: bool
    clauses: tuple[LandingPadClause, ...]

    def __init__(
        self,
        type: Type,
        parent: BasicBlock | None,
        cleanup: bool,
        clauses: Iterable[tuple[LandingPadClause, Value]],
    ) -> None:
        clause_list = list(clauses)
        Instruction.__init__(
            self,
            type=type,
            operands=[value for _kind, value in clause_list],
            parent=parent,
        )
        self.cleanup = cleanup
        self.clauses = tuple(kind for kind, _value in clause_list)

    __eq__ = object.__eq__
    __hash__ = object.__hash__


class Resume(Instruction):
    """`resume T %exception`: carry on unwinding out of this function."""

    def __init__(self, parent: BasicBlock | None, value: Value) -> None:
        Instruction.__init__(self, type=typ_void, operands=(value,), parent=parent)

    is_terminator: ClassVar[bool] = True


class IndirectBr(Instruction):
    """`indirectbr ptr %address, [label %a, ...]`: jump to a `blockaddress`.
    Operand 0 is the address, the rest the blocks it may name."""

    def __init__(
        self, parent: BasicBlock | None, address: Value, destinations: Iterable[Value]
    ) -> None:
        Instruction.__init__(
            self, type=typ_void, operands=(address, *destinations), parent=parent
        )

    is_terminator: ClassVar[bool] = True

    OP_address: ClassVar[int] = 0


@dataclass(slots=True)
class CatchSwitch(Instruction):
    """`catchswitch within <parent> [label %handler, ...] unwind (to caller |
    label %next)`. Operand 0 is the parent pad or `none`, then the handlers,
    then the unwind destination if there is one."""

    unwinds_to_caller: bool

    def __init__(
        self,
        parent: BasicBlock | None,
        parent_pad: Value,
        handlers: Iterable[Value],
        unwind_destination: Value | None,
    ) -> None:
        operands = [parent_pad, *handlers]
        if unwind_destination is not None:
            operands.append(unwind_destination)
        Instruction.__init__(self, type=typ_token, operands=operands, parent=parent)
        self.unwinds_to_caller = unwind_destination is None

    is_terminator: ClassVar[bool] = True

    OP_parent_pad: ClassVar[int] = 0

    @property
    def handlers(self) -> list[Value]:
        operands = self.operands
        return operands[1:] if self.unwinds_to_caller else operands[1:-1]

    __eq__ = object.__eq__
    __hash__ = object.__hash__


class FuncletPad(Instruction):
    """`catchpad` and `cleanuppad`: `within <parent> [arguments]`. Operand 0 is
    the parent pad, a catchswitch for a catchpad, or `none`."""

    def __init__(
        self, parent: BasicBlock | None, parent_pad: Value, arguments: Iterable[Value]
    ) -> None:
        Instruction.__init__(
            self, type=typ_token, operands=(parent_pad, *arguments), parent=parent
        )

    OP_parent_pad: ClassVar[int] = 0


class CatchPad(FuncletPad):
    pass


class CleanupPad(FuncletPad):
    pass


class CatchRet(Instruction):
    """`catchret from %catchpad to label %continue`"""

    def __init__(
        self, parent: BasicBlock | None, pad: Value, destination: Value
    ) -> None:
        Instruction.__init__(
            self, type=typ_void, operands=(pad, destination), parent=parent
        )

    is_terminator: ClassVar[bool] = True


class CleanupRet(Instruction):
    """`cleanupret from %cleanuppad unwind (to caller | label %next)`"""

    def __init__(
        self, parent: BasicBlock | None, pad: Value, unwind_destination: Value | None
    ) -> None:
        operands = [pad] if unwind_destination is None else [pad, unwind_destination]
        Instruction.__init__(self, type=typ_void, operands=operands, parent=parent)

    is_terminator: ClassVar[bool] = True

    @property
    def unwinds_to_caller(self) -> bool:
        return len(self.operands) == 1


@dataclass(slots=True)
class GetElementPtr(Instruction):
    source_element_type: Type
    # result_element_type: Type
    inbounds: bool
    # No unsigned-signed wrap, which `inbounds` implies, and no unsigned wrap
    # of the address computation.
    nusw: bool = False
    nuw: bool = False

    __eq__ = object.__eq__
    __hash__ = object.__hash__


class PtrAdd(Instruction):
    """Prepared, unflagged byte GEP: pointer base plus one byte offset.

    The offset has the address space's DataLayout index width. Printing uses
    `getelementptr i8`; there is no implicit scale or aggregate type traversal.
    """

    def __init__(self, parent: BasicBlock | None, base: Value, offset: Value) -> None:
        assert isinstance(base.type, PointerType)
        assert isinstance(offset.type, IntegerType)
        Instruction.__init__(self, base.type, (base, offset), parent)

    OP_base: ClassVar[int] = 0
    OP_offset: ClassVar[int] = 1


class ExtractElement(Instruction):
    """`extractelement <N x T> %vector, iM %index`: one element of a vector."""

    def __init__(self, parent: BasicBlock | None, vector: Value, index: Value) -> None:
        vector_type = vector.type
        assert isinstance(vector_type, VectorType)
        Instruction.__init__(
            self,
            type=vector_type.element_type,
            operands=(vector, index),
            parent=parent,
        )

    OP_vector: ClassVar[int] = 0
    OP_index: ClassVar[int] = 1


class InsertElement(Instruction):
    """`insertelement <N x T> %vector, T %element, iM %index`: the vector with
    one element replaced."""

    def __init__(
        self, parent: BasicBlock | None, vector: Value, element: Value, index: Value
    ) -> None:
        Instruction.__init__(
            self, type=vector.type, operands=(vector, element, index), parent=parent
        )

    OP_vector: ClassVar[int] = 0
    OP_element: ClassVar[int] = 1
    OP_index: ClassVar[int] = 2


class ShuffleVector(Instruction):
    """`shufflevector <N x T> %a, <N x T> %b, <M x i32> mask`: M elements picked
    from the concatenation of `%a` and `%b`.

    The mask is a constant and kept as the third operand, as the constant
    expression does; `mask()` decodes it.
    """

    def __init__(
        self, parent: BasicBlock | None, first: Value, second: Value, mask: Value
    ) -> None:
        first_type, mask_type = first.type, mask.type
        assert isinstance(first_type, VectorType)
        assert isinstance(mask_type, VectorType)
        result_type = VectorType(
            first_type.element_type, mask_type.num_elements, mask_type.scalable
        )
        Instruction.__init__(
            self, type=result_type, operands=(first, second, mask), parent=parent
        )

    OP_first: ClassVar[int] = 0
    OP_second: ClassVar[int] = 1
    OP_mask: ClassVar[int] = 2

    def mask(self) -> tuple[int | None, ...] | None:
        """The index each result element is taken from, None for one that is
        `poison`. None altogether for a scalable vector, whose mask can only
        be all zero or all poison and has no fixed length."""
        return shuffle_mask(self.operands[ShuffleVector.OP_mask])


def shuffle_mask(mask: Value) -> tuple[int | None, ...] | None:
    """Decode the mask operand of a shufflevector; see `ShuffleVector.mask()`.
    Raises ValueError for a value that is no valid mask."""
    mask_type = mask.type
    if not isinstance(mask_type, VectorType) or mask_type.element_type != IntegerType(
        32
    ):
        raise ValueError("shufflevector mask must be a vector of i32")
    element: int | None
    if isinstance(mask, ConstantAggregateZero):
        element = 0
    elif isinstance(mask, UndefValue):
        element = None
    elif isinstance(mask, ConstantVector) and not mask_type.scalable:
        elements: list[int | None] = []
        for operand in mask.operands:
            if isinstance(operand, ConstantInt):
                elements.append(operand.value)
            elif isinstance(operand, UndefValue):
                elements.append(None)
            else:
                raise ValueError("shufflevector mask elements must be constants")
        return tuple(elements)
    else:
        raise ValueError("shufflevector mask must be a constant")
    if mask_type.scalable:
        return None
    return (element,) * mask_type.num_elements


class Select(Instruction):
    def __init__(
        self,
        parent: BasicBlock | None,
        cond: Value,
        true_value: Value,
        false_value: Value,
    ) -> None:
        type = true_value.type
        Instruction.__init__(
            self,
            type=type,
            operands=(cond, true_value, false_value),
            parent=parent,
        )

    OP_cond: ClassVar[int] = 0
    OP_true: ClassVar[int] = 1
    OP_false: ClassVar[int] = 2


class ICmp(ComparisonOp):
    pass


class FCmp(ComparisonOp):
    pass


class UnaryInstruction(Instruction):
    def __init__(self, type: Type, parent: BasicBlock | None, value: Value) -> None:
        Instruction.__init__(self, type=type, operands=[value], parent=parent)

    OP_value: ClassVar[int] = 0


class FNeg(UnaryInstruction):
    pass


class Freeze(UnaryInstruction):
    """`freeze T %x`: `%x`, or one arbitrary but fixed value if `%x` is undef
    or poison. Every use of the result sees the same bits."""


class VAArg(UnaryInstruction):
    """`va_arg ptr %list, T`: the next variadic argument, as a `T`."""


@dataclass(slots=True)
class ExtractValue(Instruction):
    """`extractvalue {T, U} %aggregate, 1`: a member of a struct or array."""

    indices: tuple[int, ...]

    def __init__(
        self,
        type: Type,
        parent: BasicBlock | None,
        aggregate: Value,
        indices: Iterable[int],
    ) -> None:
        Instruction.__init__(self, type=type, operands=(aggregate,), parent=parent)
        self.indices = tuple(indices)

    OP_aggregate: ClassVar[int] = 0

    __eq__ = object.__eq__
    __hash__ = object.__hash__


@dataclass(slots=True)
class InsertValue(Instruction):
    """`insertvalue {T, U} %aggregate, U %member, 1`: the aggregate with one
    member replaced."""

    indices: tuple[int, ...]

    def __init__(
        self,
        parent: BasicBlock | None,
        aggregate: Value,
        member: Value,
        indices: Iterable[int],
    ) -> None:
        Instruction.__init__(
            self, type=aggregate.type, operands=(aggregate, member), parent=parent
        )
        self.indices = tuple(indices)

    OP_aggregate: ClassVar[int] = 0
    OP_member: ClassVar[int] = 1

    __eq__ = object.__eq__
    __hash__ = object.__hash__


def indexed_member_type(aggregate_type: Type, indices: Iterable[int]) -> Type | None:
    """The type `indices` lead to inside a struct or array type, None if they
    lead nowhere."""
    current = aggregate_type
    for index in indices:
        if isinstance(current, StructType):
            members = current.element_types
            if not 0 <= index < len(members):
                return None
            current = members[index]
        elif isinstance(current, ArrayType):
            if not 0 <= index < current.num_elements:
                return None
            current = current.element_type
        else:
            return None
    return current


class CastInst(UnaryInstruction):
    def __init__(
        self, type: Type, parent: BasicBlock | None, value: Value, flags: int = 0
    ) -> None:
        UnaryInstruction.__init__(self, type=type, parent=parent, value=value)
        self.flags = flags


class Trunc(CastInst):
    pass


class SExt(CastInst):
    pass


class ZExt(CastInst):
    pass


class FPTrunc(CastInst):
    pass


class FPExt(CastInst):
    pass


class UIToFP(CastInst):
    pass


class SIToFP(CastInst):
    pass


class FPToUI(CastInst):
    pass


class FPToSI(CastInst):
    pass


class IntToPtr(CastInst):
    pass


class PtrToInt(CastInst):
    pass


class PtrToAddr(CastInst):
    """Like `ptrtoint`, but only the address of the pointer, not whatever else
    its bits may hold."""


class BitCast(CastInst):
    pass


class AddrSpaceCast(CastInst):
    pass


@dataclass(slots=True)
class BinOp(Instruction):
    def __init__(
        self,
        parent: BasicBlock | None,
        type: Type,
        lhs: Value,
        rhs: Value,
    ) -> None:
        Instruction.__init__(self, type=type, operands=(lhs, rhs), parent=parent)

    __eq__ = object.__eq__
    __hash__ = object.__hash__

    OP_lhs: ClassVar[int] = 0
    OP_rhs: ClassVar[int] = 1


class Add(BinOp):
    pass


class Sub(BinOp):
    pass


class FAdd(BinOp):
    pass


class FSub(BinOp):
    pass


class Mul(BinOp):
    pass


class FMul(BinOp):
    pass


class UDiv(BinOp):
    pass


class SDiv(BinOp):
    pass


class FDiv(BinOp):
    pass


class URem(BinOp):
    pass


class SRem(BinOp):
    pass


class FRem(BinOp):
    pass


class Shl(BinOp):
    pass


class LShr(BinOp):
    pass


class AShr(BinOp):
    pass


class And(BinOp):
    pass


class Or(BinOp):
    pass


class Xor(BinOp):
    pass


# Which of the flags each instruction takes; none for the ones not listed.
ALLOWED_FLAGS: dict[type[Instruction], int] = {
    Add: FLAG_NUW | FLAG_NSW,
    Sub: FLAG_NUW | FLAG_NSW,
    Mul: FLAG_NUW | FLAG_NSW,
    Shl: FLAG_NUW | FLAG_NSW,
    Trunc: FLAG_NUW | FLAG_NSW,
    UDiv: FLAG_EXACT,
    SDiv: FLAG_EXACT,
    LShr: FLAG_EXACT,
    AShr: FLAG_EXACT,
    Or: FLAG_DISJOINT,
    ZExt: FLAG_NNEG,
    UIToFP: FLAG_NNEG | FAST_MATH_FLAGS,
    ICmp: FLAG_SAMESIGN,
    AddrSpaceCast: FLAG_NONNULL,
    FNeg: FAST_MATH_FLAGS,
    FAdd: FAST_MATH_FLAGS,
    FSub: FAST_MATH_FLAGS,
    FMul: FAST_MATH_FLAGS,
    FDiv: FAST_MATH_FLAGS,
    FRem: FAST_MATH_FLAGS,
    FCmp: FAST_MATH_FLAGS,
    SIToFP: FAST_MATH_FLAGS,
    FPTrunc: FAST_MATH_FLAGS,
    FPExt: FAST_MATH_FLAGS,
    # As far as their result is of a floating point type, see
    # `supports_fast_math_flags()`.
    Phi: FAST_MATH_FLAGS,
    Select: FAST_MATH_FLAGS,
    Call: FAST_MATH_FLAGS,
}
