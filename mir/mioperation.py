from __future__ import annotations

from collections.abc import Callable, Iterable, Sequence
from copy import copy
from dataclasses import dataclass, field, fields
from enum import Enum, auto
from typing import TYPE_CHECKING, Protocol, runtime_checkable

from ir.ir import (
    INVALID_VALUE,
    TERMINATOR,
    Block,
    Operation,
    OperationName,
    OpOperand,
    Trait,
    Type,
    Value,
)
from ir.mutate import remove_operands
from ir.print import format_operation_name
from mir.protocols import implements

from .stack_model import StackContentsType

if TYPE_CHECKING:
    # Annotations only: mir/mistate.py and mir/registers.py import this
    # module.
    from .mistate import StateType
    from .registers import Register, RegisterClass, RegisterUnits, SubRegIndex

type MIOperation = Operation


@dataclass(slots=True)
class FixedRegisterOperand(Type):
    expected_register: Register
    subregister_index: SubRegIndex | None = None


@dataclass(slots=True)
class FixedRegisterResult(Type):
    register: Register
    subregister_index: SubRegIndex | None = None
    early_clobber: bool = False
    tied_to: int | None = None


@dataclass(slots=True, frozen=True, kw_only=True)
class RegisterValueType(Type):
    """A semantic register value type with an optional boundary constraint.

    Generic MIR retains its semantic type until instruction selection. A fixed
    location constrains the definition (or an incoming edge for block arguments),
    without requiring a copy operation or changing that semantic type.
    """

    register_constraint: FixedRegisterResult | None = field(default=None, compare=False)


@dataclass(slots=True)
class RegisterClassOperand(Type):
    subregister_index: SubRegIndex | None = field(init=False, default=None)
    register_class: RegisterClass
    tied_to: int | None = None
    # The instruction reads the register of this class that contains the
    # value's register (`x.vr128<in x.vr256>`: the YMM register around an
    # XMM value); the bits outside the value's register are undefined.
    outer_class: RegisterClass | None = field(init=False, default=None)


@dataclass(slots=True)
class RegisterClassResult(Type):
    """A result in a register of `register_class`.

    With a `subregister_index` the value is only those bits. The model gives
    the other bits of the allocated register no meaning. Some operations are
    known to clear them (x86 32-bit writes zero the upper half), which is
    deduced from the operation, not recorded here, and does not hold in
    general (8- and 16-bit writes keep them in hardware). An instruction that
    preserves them has no model yet; see `x86/setcc.py` (`SETCC32r`) for the
    workaround and doc/mir_syntax.md.
    """

    _register: Register | None = field(init=False, default=None)
    subregister_index: SubRegIndex | None = field(init=False, default=None)
    register_class: RegisterClass
    tied_to: int | None = None
    # Written before the operation has read its operands, as an inline
    # assembly output `=&r`: its register shares no unit with any register
    # operand of the operation but the one tied to it (mir/verify_registers.py).
    early_clobber: bool = False

    @property
    def register(self) -> Register:
        register = self._register
        assert register is not None
        return register


def stand_in_type(value: Value, register_class: RegisterClass) -> RegisterClassResult:
    """The type of a value in `register_class` that holds `value`, such as a
    block argument the allocator adds for it: of the same bits, if `value`
    is only a subregister."""
    result = RegisterClassResult(register_class)
    constraint = value.type
    if isinstance(constraint, (RegisterClassResult, FixedRegisterResult)):
        result.subregister_index = constraint.subregister_index
    return result


type OperandConstraintType = (
    FixedRegisterOperand | RegisterClassOperand | StateType | StackContentsType
)
type ResultConstraintType = (
    FixedRegisterResult | RegisterClassResult | StateType | StackContentsType
)

# Machine operand specifications and constraints, rather than semantic
# generic operands; not every MIOperationName carries this trait.
MI_OPERATION = Trait("MI_OPERATION")
# The operation overwrites the registers of its properties' `clobbers` mask
# (clobbered_register_units()): calls, and inline assembly. Allocation,
# scheduling, placement and the verifiers care about that. Clobbering and
# calling are two traits: test whichever property the code depends on.
MI_CLOBBERS = Trait("MI_CLOBBERS")
# The operation calls other code: what a caller has to be for, beyond the
# registers the call clobbers, such as an aligned stack, a return address
# below the stack pointer, clean upper YMM halves, an unwinder that may stop
# there. Inline assembly clobbers registers without being a call.
IS_CALL = Trait("IS_CALL")


@dataclass(slots=True, frozen=True)
class MIOperandSpec:
    name: str | None


@dataclass(slots=True, frozen=True)
class ReadState(MIOperandSpec):
    operand_index: int


@dataclass(slots=True, frozen=True)
class WriteState(MIOperandSpec):
    result_index: int


@dataclass(slots=True, frozen=True)
class TrailingState(MIOperandSpec):
    """The state of an opcode whose operand list varies, such as a call:
    its last operand and, if it `writes`, its last result. With `optional`
    an operation may have no state at all, as a call LLVM's attributes make
    pure or an entry alloca of fixed size. One that reads the arbitrary
    state (mir/arbitrary.py) orders against nothing and need not write a
    state, as a division that cannot trap. Generic MIR only: a machine
    instruction describes its state with ReadState and WriteState."""

    writes: bool = True
    optional: bool = False
    # Whether an operation of the opcode has nothing to order, which lets
    # it go without a state or read the arbitrary one, and nothing else
    # may: a call by its attributes (isel/call_state.py). Without it, only
    # `optional` permits no state, and an arbitrary read is not checked.
    unordered: Callable[[Operation], bool] | None = field(default=None, compare=False)


@dataclass(slots=True, frozen=True)
class AntiDependencyState(MIOperandSpec):
    result_index: int


@dataclass(slots=True, frozen=True)
class ReadRegister(MIOperandSpec):
    operand_index: int
    constraint: Register | RegisterClass


@dataclass(slots=True, frozen=True)
class WriteRegister(MIOperandSpec):
    result_index: int
    constraint: Register | RegisterClass
    tied_to: int | None = None
    # The instruction writes the result before it has read its operands.
    early_clobber: bool = False
    # An operation may leave the result out, where what it writes changes
    # nothing the MIR describes (OMITTED_RESULTS of the x86 generator);
    # the verifier requires every other result the opcode declares.
    omissible: bool = False


class ControlFlowShape(Enum):
    """How an opcode uses its block's ordered `outs` edges."""

    NONE = auto()
    """An ordinary, nonterminating instruction."""
    JUMP = auto()
    """One edge: `outs[0]` is the jump destination."""
    INDIRECT = auto()
    """One or more explicit possible successors, with no fallthrough edge.
    A jump table maps its entries to these outgoing slots."""
    CONDITIONAL = auto()
    """Two edges: `outs[0]` is taken, `outs[1]` is not taken. Emission can
    invert the condition to make either edge fall through, or replace the
    branch with a jump when both targets coincide."""
    CONDITIONAL_FIXED = auto()
    """Two edges with the same ordering as CONDITIONAL, but emission must
    preserve the instruction and its taken target. Only `outs[1]` can fall
    through; the instruction may have effects beyond choosing an edge."""
    EXIT = auto()
    """One edge: `outs[0]` carries values to the function's ABI exit."""
    NORETURN = auto()
    """No edges: control does not continue after the instruction, as after a
    trap. Nothing is live behind it; one that keeps the callee-saved values
    alive reads them as operands (x86's UNREACHABLE_KEEP). Not every block
    therefore reaches the exit block: anything walking the CFG backwards has
    to start from every block without successors, as `compute_liveness()`
    does."""
    ALWAYS = auto()
    """Two edges: control always continues on `outs[0]`; `outs[1]` is never
    taken. It gives an infinite loop an end, where a trap keeps values that
    must stay recoverable while the loop runs (LOOP_INFINITE in
    mir/infinite_loops.py, doc/infinite_loops.md). Only `outs[0]` can fall
    through, and emission writes nothing but the jump to it."""
    DISPATCH = auto()
    """Edges no instruction takes: the dispatch block of the abnormal edges
    of a function with returns-twice calls leads to each place a second
    return arrives (mir/returns_twice.py, doc/returns_twice.md). Its
    in-edges come from calls that may jump back; emission leaves the block
    out, and no edge of it ever holds code."""
    INVOKE = auto()
    """Two edges from a call that may throw: `outs[0]` continues when it
    returns, `outs[1]` is where the unwinder lands when it throws, a
    landing-pad block (`MIBlockProperties.landing_pad`). A call that may
    jump back to a returns-twice call has its abnormal edge into the
    dispatch block (mir/returns_twice.py) as `outs[1]`, or as a third edge
    behind its landing pad. Only `outs[0]` can fall through; nothing ever
    jumps to the others. The call's register results
    exist on `outs[0]` only, and as all edge copies go in front of the
    terminator, they happen before the call, which is right for both."""

    ASM_GOTO = auto()
    """Inline assembly that may jump (`callbr`, `asm goto`): `outs[0]` is
    where it continues when it runs to its end, the others are the labels
    its text may jump to, by the destination of their edge where the text
    is written out. Its register results exist on every edge. Only
    `outs[0]` can fall through; every other destination needs its label.
    Edge copies go behind it, in blocks of their own where they are not
    the same for all edges, as for a conditional branch."""

    def can_fall_through(self, index: int) -> bool:
        """Whether an adjacent successor can be entered without a transfer."""
        return (
            self in (ControlFlowShape.JUMP, ControlFlowShape.CONDITIONAL)
            or (self is ControlFlowShape.CONDITIONAL_FIXED and index == 1)
            or (
                self
                in (
                    ControlFlowShape.INVOKE,
                    ControlFlowShape.ALWAYS,
                    ControlFlowShape.ASM_GOTO,
                )
                and index == 0
            )
        )


@dataclass(slots=False, frozen=True)
class MIOperationName(OperationName):
    # None marks a pseudo instruction that must be lowered, rewritten or
    # removed before emission (or handled explicitly by the target emitter).
    asmstring: str | None
    # A MIOperationProperties subclass with an opcode-specific constructor.
    properties_type: type
    operands_results: list[MIOperandSpec]
    control_flow: ControlFlowShape = ControlFlowShape.NONE

    def __post_init__(self) -> None:
        if not issubclass(self.properties_type, MIOperationProperties):
            raise TypeError(
                f"{self.name}: properties_type must derive from "
                f"MIOperationProperties, got {self.properties_type}"
            )

    def __repr__(self) -> str:
        return self.name

    # Overloading __getattr__ to suppress typechecker complaints when accessing
    # OP_xxx and RES_xxx.
    def __getattr__(self, name: str) -> MIOperandSpec:
        raise AttributeError(name)

    __eq__ = object.__eq__
    __hash__ = object.__hash__


def mioperation_name(
    name: str,
    asmstring: str | None,
    properties_type: type,
    traits: tuple[Trait, ...],
    *,
    control_flow: ControlFlowShape = ControlFlowShape.NONE,
    namespace: str | None = None,
    text_name: str | None = None,
    **kwargs: MIOperandSpec,
) -> MIOperationName:
    operands_results: list[MIOperandSpec] = []
    for key, value in kwargs.items():
        if not key.startswith(("OP_", "RES_")):
            raise ValueError(f"Expecte OP_ or RES_ value, got {key}")
        operands_results.append(value)
    opname = MIOperationName(
        name=name,
        asmstring=asmstring,
        properties_type=properties_type,
        operands_results=operands_results,
        control_flow=control_flow,
        namespace=namespace,
        text_name=text_name,
    )
    opname.traits.add(MI_OPERATION)
    opname.traits.update(traits)
    assert opname.has_trait(TERMINATOR) == (
        control_flow is not ControlFlowShape.NONE
    ), f"{name}: `control_flow` must be set for terminators"
    for key, value in kwargs.items():
        opname.__dict__[key] = value
    return opname


@dataclass(slots=True, unsafe_hash=True)
class MIOperationProperties:
    operand_constraints: list[OperandConstraintType | None] = field(
        init=False, default_factory=list, hash=False
    )


def is_mi_operation(operation: Operation) -> bool:
    return operation.name.has_trait(MI_OPERATION)


def operand_constraints(
    operation: Operation,
) -> list[OperandConstraintType | None]:
    properties = operation.properties
    if isinstance(properties, MIOperationProperties):
        return properties.operand_constraints
    assert not is_mi_operation(operation)
    return []


type CloneProperties = Callable[[Operation], MIOperationProperties | None]
"""A target's copy of an operation's properties for a copy of the operation,
which shares nothing with the original that a pass changes in place, such as
an address; None where the operation is not to be copied."""


def clone_scalar_properties(operation: Operation) -> MIOperationProperties | None:
    """Copy scalar properties; targets supply a hook for richer properties.

    Returning None declines duplication. The hook must not mutate the original;
    the caller replaces operand_constraints with independent copies afterwards.
    """
    properties = operation.properties
    if not isinstance(properties, MIOperationProperties):
        return None
    if any(
        field.name != "operand_constraints"
        and not isinstance(
            getattr(properties, field.name), (int, float, str, bool, Enum, type(None))
        )
        for field in fields(properties)
    ):
        return None
    return copy(properties)


class ClobberProperties(Protocol):
    """The explicit clobber mask of an operation with MI_CLOBBERS."""

    clobbers: RegisterUnits


def clobbered_register_units(operation: MIOperation) -> RegisterUnits:
    """Physical register units overwritten by an operation."""
    result = 0
    for op_result in operation.results:
        result_type = op_result.type
        if isinstance(result_type, FixedRegisterResult):
            result |= result_type.register.register_units
    clobbers = getattr(operation.properties, "clobbers", 0)
    assert isinstance(clobbers, int)
    result |= clobbers
    return result


def add_mi_operand(
    operation: MIOperation,
    constraint: OperandConstraintType,
    value: Value = INVALID_VALUE,
) -> OpOperand:
    """Add an operand together with its constraint.

    Every MIR instruction operand has an entry in `operand_constraints()`.
    Add and remove operands with this and `remove_mi_operands()`, never with
    the raw `ir/` equivalents, or the two lists drift apart. A generic pass
    in `ir/` that reshuffles operands takes an `OperandsRemapped` hook for
    this reason; `remap_mi_operands()` is the MIR one. Edge operands take
    their constraints from the destination's block arguments and need none
    of this.
    """
    operands = operation.operands
    constraints = operand_constraints(operation)
    assert len(operands) == len(constraints)
    constraints.append(constraint)
    return operation.add_operand(value)


@runtime_checkable
class ReferencesOperands(Protocol):
    """A properties value that stores operand indices, like an addressing mode.

    Implement this and `remap_mi_operands()` keeps those indices correct when
    the operand list changes, and the verifier checks they still point
    somewhere, rather than every dialect needing its own handling of both.
    """

    def operand_indices(self) -> Iterable[int]:
        """The indices referred to; negative means "no operand"."""

    def operand_classes(self) -> Iterable[tuple[int, RegisterClass]]:
        """The register class each referred operand reads, for the verifier."""

    def remap_operands(self, mapping: Sequence[int | None]) -> None: ...


@runtime_checkable
class VerifyOperandReferences(Protocol):
    """A referenced property that checks its bindings to an operation."""

    def verify_references(self, operation: MIOperation) -> Iterable[str]: ...


def remapped_operand_index(mapping: Sequence[int | None], index: int) -> int:
    """Follow one stored operand index; negative means "no operand"."""
    if index < 0:
        return index
    new_index = mapping[index]
    assert new_index is not None, "an operand referenced by properties was removed"
    return new_index


def remap_mi_operands(operation: MIOperation, mapping: Sequence[int | None]) -> None:
    """Follow a change to the operand list, rebuilding the parallel constraints.

    An operand index that comes from the operation's *definition* cannot move:
    `MIOperandSpec.operand_index` sits on the `MIOperationName` shared by every
    instance of that opcode, and emission uses it to find the operand. There is
    nothing to fix up per operation, so this asserts instead.
    """
    name = operation.name
    if isinstance(name, MIOperationName):
        properties = operation.properties
        for spec in name.operands_results:
            index = getattr(spec, "operand_index", None)
            if index is not None and index < len(mapping):
                assert mapping[index] == index, (
                    f"{format_operation_name(name)}: operand {index} is fixed by the "
                    "operation definition and cannot be moved or removed"
                )
            if spec.name is None:
                continue
            value = getattr(properties, spec.name, None)
            if implements(value, ReferencesOperands):
                value.remap_operands(mapping)

    constraints = operand_constraints(operation)
    if not constraints:
        return
    remapped: list[OperandConstraintType | None] = [
        None for new_index in mapping if new_index is not None
    ]
    for old_index, new_index in enumerate(mapping):
        if new_index is not None:
            remapped[new_index] = constraints[old_index]
    constraints[:] = remapped
    for result in operation.results:
        constraint = result.type
        if (
            isinstance(constraint, FixedRegisterResult)
            and constraint.tied_to is not None
        ):
            constraint.tied_to = remapped_operand_index(mapping, constraint.tied_to)


def remove_mi_operands(operation: MIOperation, start: int, count: int) -> None:
    """Drop operands together with their constraints."""
    remove_operands(operation, start, count, remap_mi_operands)
    assert len(operation.operands) == len(operand_constraints(operation))


def new_mi_operation(
    name: MIOperationName,
    block: Block,
    properties: MIOperationProperties | None = None,
) -> MIOperation:
    """A new `name` in `block`: in front of the block's terminator, or last
    if it is one or the block has none yet, as while selecting it."""
    if properties is None:
        properties = name.properties_type()
    operation: MIOperation = Operation(name=name, block=block, properties=properties)
    operations = block.operations
    if (
        name.has_trait(TERMINATOR)
        or not operations
        or not operations[-1].has_trait(TERMINATOR)
    ):
        operations.append(operation)
    else:
        operations.insert(-1, operation)

    return operation
