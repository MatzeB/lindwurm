"""Whether a piece of MIR is certainly right, asked before it is checked.

Almost everything the verifier sees is right, and most of what checking it
costs is the preparation for saying what is wrong and where. So
`mir/verify.py` asks here first: `True` from `operation_holds()`,
`uses_hold()` or `lifetimes_hold()` means that the checks of the same thing
there, in `ir/verify.py` and in `mir/verify_registers.py` would report
nothing. `False` means only that they have to look, and they alone report.

A check added there needs its question here, or an answer of `False` for
what it is about. For instance, an operand in a register class holds once
allocated if

- its links and its place in the use list are right,
- the register of its value is a member of the class and has the operand's
  subregister, which is looked up by the pair,
- a tie names a result in the same register.

What an opcode's specs ask of its operands is worked out once per opcode
(`_OpcodeQuestions`). doc/mir_verify.md, "Asking first", has the reasons, and
how the two are kept in step.
"""

from __future__ import annotations

from collections.abc import Callable, Sequence
from dataclasses import dataclass
from functools import cache
from typing import TYPE_CHECKING, cast

from graph.dominance import DominatorTree
from ir.ir import (
    BLOCK,
    INVALID_VALUE,
    TERMINATOR,
    Block,
    BlockEdge,
    BlockEdgeOperand,
    Operation,
    OperationName,
    OpOperand,
    Type,
    Value,
)
from ir.verify import VerifyContext, in_uses
from isel.generic_ops import I_Invoke
from isel.generic_type_verify import check_edge_type
from isel.generic_verify import check_generic_properties, has_field_checks
from mir.registers import (
    Register,
    RegisterClass,
    SubRegIndex,
    get_recursive_sub_register,
    outer_register,
)

from .arbitrary import is_arbitrary
from .lookup import LookupTable
from .mifunction import (
    FRAME_LAYOUTED,
    FRAME_LOWERED,
    MIFunction,
    is_landing_pad,
)
from .mioperation import (
    MI_CLOBBERS,
    MI_OPERATION,
    AntiDependencyState,
    ClobberProperties,
    ControlFlowShape,
    FixedRegisterOperand,
    FixedRegisterResult,
    MIOperationName,
    MIOperationProperties,
    ReadRegister,
    ReadState,
    ReferencesOperands,
    RegisterClassOperand,
    RegisterClassResult,
    RegisterValueType,
    VerifyOperandReferences,
    WriteRegister,
    WriteState,
)
from .mistack import ReferencesFrame
from .mistate import STATE_JOIN, StateType
from .returns_twice import is_dispatch
from .stack_model import StackContentsType, StackModel

if TYPE_CHECKING:
    from .verify import MIVerifyContext

# What a type is to the checks, in place of one isinstance() after another.
_OTHER, _STATE, _CONTENTS, _VALUE, _FIXED, _CLASS, _READS_FIXED, _READS_CLASS = range(8)
_KIND_CLASSES: tuple[tuple[type, int], ...] = (
    (StateType, _STATE),
    (StackContentsType, _CONTENTS),
    (RegisterValueType, _VALUE),
    (FixedRegisterResult, _FIXED),
    (RegisterClassResult, _CLASS),
    (FixedRegisterOperand, _READS_FIXED),
    (RegisterClassOperand, _READS_CLASS),
)


def _type_kind(cls: type) -> int:
    return next((kind for base, kind in _KIND_CLASSES if issubclass(cls, base)), _OTHER)


_KINDS = LookupTable(_type_kind)


# Facts about registers and classes never change.


@cache
def _has_subregister(register: Register, index: SubRegIndex | None) -> bool:
    return index is None or get_recursive_sub_register(register, index) is not None


@cache
def _holds(
    register: Register,
    register_class: RegisterClass,
    index: SubRegIndex | None,
    outer: RegisterClass | None,
) -> bool:
    """Whether an operand or result of the class can be in the register."""
    units = register.register_units
    return (
        register in register_class.members
        and _has_subregister(register, index)
        and (
            outer is None
            or any(member.register_units & units == units for member in outer)
        )
    )


@cache
def share_members(first: RegisterClass, second: RegisterClass) -> bool:
    """Whether two register classes have a register in common."""
    return not set(first.members).isdisjoint(second.members)


@cache
def fixed_register_feeds(register: Register, register_class: RegisterClass) -> bool:
    """Whether a value in `register` can feed an operand of the class, being
    a member or a part of one."""
    return register in register_class.members or any(
        register in member.sub_registers.values() for member in register_class.members
    )


# What a property field's value refers to, by its type.
_OPERANDS, _FRAME, _VERIFY_REFERENCES = 1, 2, 4


def _type_references(cls: type) -> int:
    operands = _OPERANDS if issubclass(cls, ReferencesOperands) else 0
    frame = _FRAME if issubclass(cls, ReferencesFrame) else 0
    checked = _VERIFY_REFERENCES if issubclass(cls, VerifyOperandReferences) else 0
    return operands | frame | checked


_REFERENCES = LookupTable(_type_references)


@dataclass(slots=True, frozen=True)
class _OpcodeQuestions:
    """What the specs of an opcode ask, in the order of use."""

    terminator: bool
    clobbers: bool
    machine: bool
    # Indices of operands and results that are states, and index and units
    # of those in registers.
    read_states: tuple[int, ...]
    reads: tuple[tuple[int, int, ReadRegister], ...]
    written_states: tuple[int, ...]
    writes: tuple[tuple[int, int, WriteRegister], ...]
    # The operands above as bits.
    described: int
    # Property fields, which may refer to operands or the frame.
    fields: tuple[str, ...]


def _questions(name: OperationName) -> _OpcodeQuestions:
    specs = name.operands_results if isinstance(name, MIOperationName) else []
    read_states = tuple(s.operand_index for s in specs if isinstance(s, ReadState))
    reads = tuple(
        (s.operand_index, s.constraint.register_units, s)
        for s in specs
        if isinstance(s, ReadRegister)
    )
    described = 0
    for index in (*read_states, *(index for index, _, _ in reads)):
        described |= 1 << index
    return _OpcodeQuestions(
        terminator=name.has_trait(TERMINATOR),
        clobbers=name.has_trait(MI_CLOBBERS),
        machine=name.has_trait(MI_OPERATION),
        read_states=read_states,
        reads=reads,
        written_states=tuple(
            s.result_index
            for s in specs
            if isinstance(s, (WriteState, AntiDependencyState))
        ),
        writes=tuple(
            (s.result_index, s.constraint.register_units, s)
            for s in specs
            if isinstance(s, WriteRegister)
        ),
        described=described,
        fields=tuple(s.name for s in specs if s.name is not None),
    )


_QUESTIONS = LookupTable(_questions)


def _value_register(value: Value) -> Register | None:
    typ = value.type
    kind = _KINDS[type(typ)]
    if kind == _CLASS:
        return cast(RegisterClassResult, typ)._register
    if kind == _FIXED:
        return cast(FixedRegisterResult, typ).register
    return None


def encoded_register(
    constraint: Type | None, register: Register | None
) -> Register | None:
    """Apply the operand view used by the instruction's spelling."""
    if register is None or not isinstance(
        constraint,
        (
            FixedRegisterOperand,
            FixedRegisterResult,
            RegisterClassOperand,
            RegisterClassResult,
        ),
    ):
        return None
    if constraint.subregister_index is not None:
        register = get_recursive_sub_register(register, constraint.subregister_index)
    if (
        register is not None
        and isinstance(constraint, RegisterClassOperand)
        and constraint.outer_class
    ):
        register = outer_register(register, constraint.outer_class)
    return register


def admits_register(expected: Register | RegisterClass, register: Register) -> bool:
    return (
        register is expected if isinstance(expected, Register) else register in expected
    )


def encoded_input(
    operation: Operation, index: int, constraint: Type | None
) -> Register | None:
    if isinstance(constraint, FixedRegisterOperand):
        return constraint.expected_register
    if index >= len(operation.operands):
        return None
    value = operation.operands[index].value
    if isinstance(constraint, RegisterClassOperand) and is_arbitrary(value):
        if constraint.tied_to is not None and constraint.tied_to < len(
            operation.results
        ):
            return _value_register(operation.results[constraint.tied_to])
        return next(iter(constraint.register_class), None)
    return _value_register(value)


def _encoding_holds(
    constraint: Type | None,
    register: Register | None,
    expected: Register | RegisterClass,
) -> bool:
    register = encoded_register(constraint, register)
    return register is None or admits_register(expected, register)


def _constraint_units(constraint: Type | None) -> int:
    """The units of the registers a constraint names, 0 for any other."""
    kind = _KINDS[type(constraint)]
    if kind in (_CLASS, _READS_CLASS):
        return cast(
            RegisterClassResult | RegisterClassOperand, constraint
        ).register_class.register_units
    if kind == _READS_FIXED:
        return cast(FixedRegisterOperand, constraint).expected_register.register_units
    if kind == _FIXED:
        return cast(FixedRegisterResult, constraint).register.register_units
    return 0


def _operand_holds(
    ctx: MIVerifyContext,
    operation: Operation,
    constraint: Type | None,
    kind: int,
    value: Value,
) -> bool:
    """The constraint of an operand, other than a state's, and its tie."""
    assigned = ctx.registers_assigned
    if kind == _READS_CLASS:
        read = cast(RegisterClassOperand, constraint)
        register_class = read.register_class
        value_type = value.type
        value_kind = _KINDS[type(value_type)]
        register: Register | None = None
        if value_kind == _CLASS:
            result = cast(RegisterClassResult, value_type)
            register = result._register
            if result.register_class is not register_class and not share_members(
                result.register_class, register_class
            ):
                return False
        elif value_kind == _FIXED:
            register = cast(FixedRegisterResult, value_type).register
            if not fixed_register_feeds(register, register_class):
                return False
        elif value_kind != _VALUE or assigned:
            return False
        if assigned and (
            register is None
            or not _holds(
                register, register_class, read.subregister_index, read.outer_class
            )
        ):
            return False
        tied_to = read.tied_to
        if tied_to is None:
            return True
        results = operation.results
        if not 0 <= tied_to < len(results):
            return False
        partner = results[tied_to].type
        if _KINDS[type(partner)] != _CLASS:
            return False
        tied = cast(RegisterClassResult, partner)
        return not assigned or (
            tied._register is register
            and tied.subregister_index is read.subregister_index
        )
    if kind == _READS_FIXED:
        fixed = cast(FixedRegisterOperand, constraint)
        expected = fixed.expected_register
        if expected.register_units & ctx.unavailable or not _has_subregister(
            expected, fixed.subregister_index
        ):
            return False
        if assigned:
            return _value_register(value) is expected
        return _KINDS[type(value.type)] in (_CLASS, _FIXED, _VALUE)
    if kind == _CONTENTS:
        value_type = value.type
        return (
            _KINDS[type(value_type)] == _CONTENTS
            and cast(StackContentsType, value_type).stack_object
            is cast(StackContentsType, constraint).stack_object
        )
    return True


def _result_holds(
    ctx: MIVerifyContext,
    operation: Operation | None,
    typ: Type | None,
    kind: int,
    constraints: Sequence[Type | None],
) -> bool:
    """The register of a result, and its tie; `operation` is None for a
    block argument, which has none."""
    if kind == _VALUE:
        pinned = cast(RegisterValueType, typ).register_constraint
        return pinned is None or (
            not pinned.register.register_units & ctx.unavailable
            and _has_subregister(pinned.register, pinned.subregister_index)
        )
    if kind == _FIXED:
        fixed = cast(FixedRegisterResult, typ)
        return not fixed.register.register_units & ctx.unavailable and (
            _has_subregister(fixed.register, fixed.subregister_index)
        )
    if kind == _CLASS:
        result = cast(RegisterClassResult, typ)
        register = result._register
        if register is None:
            if ctx.registers_assigned:
                return False
        elif register.register_units & ctx.unavailable or not _holds(
            register, result.register_class, result.subregister_index, None
        ):
            return False
        tied_to = result.tied_to
        if tied_to is None:
            return True
        if operation is None or not 0 <= tied_to < len(constraints):
            return False
        partner = constraints[tied_to]
        if _KINDS[type(partner)] != _READS_CLASS:
            return False
        return not ctx.registers_assigned or (
            _value_register(operation.operands[tied_to].value) is register
            and cast(RegisterClassOperand, partner).subregister_index
            is result.subregister_index
        )
    if kind == _CONTENTS:
        model = cast(StackContentsType, typ).stack_object.model
        return model is StackModel.CONTENTS_SSA
    return True


def _properties_hold(ctx: VerifyContext, operation: Operation) -> bool:
    properties = operation.properties
    name = operation.name
    if isinstance(name, MIOperationName) and (
        type(properties) is not name.properties_type
    ):
        return False
    if not has_field_checks(type(properties)):
        return True
    # These checks say nothing in passing; what they report is said again by
    # the one who asks, at its place among the other errors.
    errors = ctx.errors
    before = len(errors)
    if check_generic_properties(ctx, operation) and len(errors) == before:
        return True
    del errors[before:]
    return False


def _frame_references_hold(function: MIFunction, value: ReferencesFrame) -> bool:
    for slot in value.frame_objects():
        if slot is None or function.has_property(FRAME_LOWERED):
            return False
        if function.has_property(FRAME_LAYOUTED) and (
            slot.offset is None
            or slot.offset < 0
            or (
                slot.incoming_offset is None
                and slot.offset + slot.size_bytes > function.frame_size
            )
        ):
            return False
    return True


def _operation_holds(
    ctx: MIVerifyContext,
    function: MIFunction,
    block: Block,
    operation: Operation,
    is_last: bool,
) -> bool:
    name = operation.name
    questions = _QUESTIONS[name]
    if (
        operation.block is not block
        or questions.terminator is not is_last
        or name is BLOCK
        or name is STATE_JOIN
        or not _properties_hold(ctx, operation)
    ):
        return False
    properties = operation.properties
    machine = questions.machine
    constraints: Sequence[Type | None] = (
        properties.operand_constraints
        if isinstance(properties, MIOperationProperties)
        else ()
    )
    operands = operation.operands
    results = operation.results
    constrained = bool(constraints) or machine
    if constrained and len(constraints) != len(operands):
        return False

    index = 0
    for result in results:
        if (
            type(result) is not Value
            or result.owner is not operation
            or result.number != index
        ):
            return False
        for use in result.uses:
            if use.value is not result:
                return False
        typ = result.type
        kind = _KINDS[type(typ)]
        if (
            kind != _STATE
            and kind != _OTHER
            and not _result_holds(ctx, operation, typ, kind, constraints)
        ):
            return False
        index += 1

    index = 0
    in_class = 0
    for operand in operands:
        if (
            type(operand) is not OpOperand
            or operand.owner is not operation
            or operand.number != index
        ):
            return False
        value = operand.value
        if (
            type(value) is not Value
            or value is INVALID_VALUE
            or not in_uses(ctx, operand, value)
        ):
            return False
        if constrained:
            constraint = constraints[index]
            kind = _KINDS[type(constraint)]
            if kind == _STATE:
                if _KINDS[type(value.type)] != _STATE:
                    return False
            elif kind != _OTHER:
                if kind == _READS_CLASS:
                    in_class |= 1 << index
                if not _operand_holds(ctx, operation, constraint, kind, value):
                    return False
        index += 1

    if questions.clobbers:
        clobbers = getattr(properties, "clobbers", None)
        if not isinstance(clobbers, int) or clobbers < 0:
            return False

    described = questions.described
    count = len(operands)
    for field in questions.fields:
        value = getattr(properties, field, None)
        references = _REFERENCES[type(value)]
        if not references:
            continue
        if references & _FRAME and not _frame_references_hold(
            function, cast(ReferencesFrame, value)
        ):
            return False
        if (
            references & _VERIFY_REFERENCES
            and next(
                iter(cast(VerifyOperandReferences, value).verify_references(operation)),
                None,
            )
            is not None
        ):
            return False
        if references & _OPERANDS:
            referring = cast(ReferencesOperands, value)
            for at in referring.operand_indices():
                if at >= count:
                    return False
            if machine:
                for at, register_class in referring.operand_classes():
                    if at < 0:
                        continue
                    if at >= count or not (
                        _constraint_units(constraints[at])
                        & register_class.register_units
                    ):
                        return False
                    if (
                        ctx.final_register_classes
                        and not references & _VERIFY_REFERENCES
                        and not _encoding_holds(
                            constraints[at],
                            encoded_input(operation, at, constraints[at]),
                            register_class,
                        )
                    ):
                        return False
                    described |= 1 << at
    if not machine:
        # The caller checks the state and the types of a generic opcode.
        return True

    if in_class & ~described:
        return False
    for at in questions.read_states:
        if at >= count or _KINDS[type(constraints[at])] != _STATE:
            return False
    for at, units, spec in questions.reads:
        if at >= count or not _constraint_units(constraints[at]) & units:
            return False
        if ctx.final_register_classes and not _encoding_holds(
            constraints[at],
            encoded_input(operation, at, constraints[at]),
            spec.constraint,
        ):
            return False
    count = len(results)
    for at in questions.written_states:
        if at >= count or _KINDS[type(results[at].type)] != _STATE:
            return False
    for at, units, spec in questions.writes:
        if at >= count:
            if spec.omissible:
                continue
            return False
        written = results[at].type
        if not _constraint_units(written) & units or (
            spec.early_clobber
            and not cast(
                FixedRegisterResult | RegisterClassResult, written
            ).early_clobber
        ):
            return False
        if ctx.final_register_classes and not _encoding_holds(
            written, _value_register(results[at]), spec.constraint
        ):
            return False
    return True


def operation_holds(
    ctx: MIVerifyContext,
    function: MIFunction,
    block: Block,
    operation: Operation,
    is_last: bool,
) -> bool:
    """Whether the checks of `operation` would report nothing, apart from
    the state and the types of a generic opcode."""
    try:
        return _operation_holds(ctx, function, block, operation, is_last)
    except Exception:  # damaged IR; the checks say what is wrong, or raise
        return False


def says_nothing[C: VerifyContext, T](
    check: Callable[[C, T], None], ctx: C, item: T
) -> bool:
    """Whether `check` of `item` finds it right. What it reports otherwise is
    taken back, for the caller to run it again where it says so."""
    errors = ctx.errors
    before = len(errors)
    try:
        check(ctx, item)
    except Exception:  # damaged IR
        del errors[before:]
        return False
    if len(errors) == before:
        return True
    del errors[before:]
    return False


@dataclass(slots=True, frozen=True)
class FunctionLinks:
    """What the checks of a block need to know of the other blocks."""

    # The edges that are in the right list of each end exactly once; none if
    # any edge of the function is not, or a block is not one by its opcode.
    edges: set[BlockEdge]
    # The blocks a branch may lead to: not the exit block, a landing pad or
    # the dispatch block of abnormal edges.
    targets: set[Block]


def function_links(function: MIFunction) -> FunctionLinks:
    """In one walk over the edges, which for a switch with n destinations
    saves looking through a list of n edges for each of them."""
    blocks = function.blocks
    outgoing: set[BlockEdge] = set()
    incoming: set[BlockEdge] = set()
    count = 0
    for block in blocks:
        for edge in block.outs:
            if type(edge) is BlockEdge and edge.source is block:
                outgoing.add(edge)
            count += 1
        for edge in block.ins:
            if type(edge) is BlockEdge and edge.dest is block:
                incoming.add(edge)
            count += 1
    exit_block = function.exit()
    return FunctionLinks(
        edges=outgoing
        if outgoing == incoming
        and count == 2 * len(outgoing)
        and all(block.name is BLOCK for block in blocks)
        else set(),
        targets={
            block
            for block in blocks
            if block is not exit_block
            and not is_landing_pad(block)
            and not is_dispatch(block)
        },
    )


def _edge_value_holds(
    ctx: MIVerifyContext, argument: Value, kind: int, value: Value
) -> bool:
    """Whether an edge may pass `value` to `argument`."""
    argument_type = argument.type
    value_type = value.type
    value_kind = _KINDS[type(value_type)]
    if kind == _STATE:
        return value_kind == _STATE
    if kind in (_CLASS, _FIXED):
        register = _value_register(value)
        if ctx.registers_assigned:
            return register is not None and register is _value_register(argument)
        if kind == _FIXED and value_kind == _FIXED:
            return True
        return bool(_constraint_units(argument_type) & _constraint_units(value_type))
    if kind == _VALUE:
        if cast(RegisterValueType, argument_type).register_constraint is not None:
            return False
        if (
            argument_type is value_type
            and getattr(argument_type, "extension", None) is None
        ):
            return True
        before = len(ctx.errors)
        check_edge_type(ctx, argument, value)
        if len(ctx.errors) == before:
            return True
        del ctx.errors[before:]
        return False
    return (
        kind == _CONTENTS
        and value_kind == _CONTENTS
        and cast(StackContentsType, argument_type).stack_object
        is cast(StackContentsType, value_type).stack_object
    )


def _edges_hold(
    ctx: MIVerifyContext, links: FunctionLinks, block: Block, is_end: bool
) -> bool:
    known = links.edges
    outs = block.outs
    if is_end and outs:
        return False
    parent = block.parent
    for edge in outs:
        if edge not in known or edge.dest.parent is not parent:
            return False
    arguments = block.arguments
    kinds: list[int] = []
    index = 0
    for argument in arguments:
        if (
            type(argument) is not Value
            or argument is INVALID_VALUE
            or argument.owner is not block
            or argument.number != index
        ):
            return False
        typ = argument.type
        kind = _KINDS[type(typ)]
        if kind != _STATE and (
            kind == _OTHER or not _result_holds(ctx, None, typ, kind, ())
        ):
            return False
        kinds.append(kind)
        index += 1
    for edge in block.ins:
        if edge not in known or edge.source.parent is not parent:
            return False
        operands = edge.operands
        if len(operands) != index:
            return False
        number = 0
        for operand in operands:
            if (
                type(operand) is not BlockEdgeOperand
                or operand.owner is not edge
                or operand.number != number
            ):
                return False
            value = operand.value
            if (
                type(value) is not Value
                or value is INVALID_VALUE
                or not in_uses(ctx, operand, value)
                or not (
                    _edge_value_holds(ctx, arguments[number], kinds[number], value)
                    # Nothing is transferred, so nothing is compared.
                    or (kinds[number] != _CONTENTS and is_arbitrary(value))
                )
            ):
                return False
            number += 1
    return True


def edges_hold(
    ctx: MIVerifyContext, links: FunctionLinks, block: Block, is_end: bool
) -> bool:
    """Whether the checks of the edges of `block` and of its arguments would
    report nothing."""
    try:
        return _edges_hold(ctx, links, block, is_end)
    except Exception:  # damaged IR
        return False


_BRANCHES = {
    ControlFlowShape.JUMP: 1,
    ControlFlowShape.CONDITIONAL: 2,
    ControlFlowShape.CONDITIONAL_FIXED: 2,
    ControlFlowShape.NORETURN: 0,
}


def branch_holds(links: FunctionLinks, block: Block, terminator: Operation) -> bool:
    """Whether an ordinary branch has as many edges as it needs, all to where
    a branch may lead. Every other terminator is left to the check."""
    name = terminator.name
    if not isinstance(name, MIOperationName):
        return False
    outs = block.outs
    return _BRANCHES.get(name.control_flow) == len(outs) and all(
        edge.dest in links.targets for edge in outs
    )


def _is_invoke(operation: Operation) -> bool:
    name = operation.name
    return name is I_Invoke or (
        isinstance(name, MIOperationName)
        and name.control_flow is ControlFlowShape.INVOKE
    )


def uses_hold(tree: DominatorTree[Block], block: Block, scheduled: bool) -> bool:
    """Whether the definition of everything read in `block`, which the entry
    reaches, and on its edges dominates the read. The results of an invoke
    read elsewhere, which only its normal edge has, are left to the check."""
    nodes = tree.nodes
    here = nodes[block].pre
    operations = block.operations
    dominating: set[Block] = {block}
    positions = (
        {operation: index for index, operation in enumerate(operations)}
        if scheduled
        else {}
    )
    for position, operation in enumerate(operations):
        for operand in operation.operands:
            owner = operand.value.owner
            if isinstance(owner, Operation):
                definition = owner.block
                if definition is block:
                    if scheduled and positions.get(owner, position) >= position:
                        return False
                    continue
                if _is_invoke(owner):
                    return False
            else:
                definition = cast(Block, owner)
            if definition not in dominating:
                node = nodes.get(definition)
                if node is None or not node.pre <= here <= node.last:
                    return False
                dominating.add(definition)
    for edge in block.outs:
        for operand in edge.operands:
            owner = operand.value.owner
            if isinstance(owner, Operation):
                if _is_invoke(owner):
                    return False
                definition = owner.block
                if scheduled and definition is block and owner not in positions:
                    return False
            else:
                definition = cast(Block, owner)
            if definition not in dominating:
                node = nodes.get(definition)
                if node is None or not node.pre <= here <= node.last:
                    return False
                dominating.add(definition)
    return True


def lifetimes_hold(
    block: Block, live_out: set[Value], registers: dict[Value, Register]
) -> bool:
    """Whether no two values in `block` are live in one register at once, and
    no clobber meets a live one. While that holds, the units of the live
    values are disjoint, and their union says whether another one fits. An
    early clobber is left to the check."""
    live = set(live_out)
    occupied = 0
    for value in live:
        units = registers[value].register_units
        if occupied & units:
            return False
        occupied |= units
    for operation in reversed(block.operations):
        written = 0
        for result in operation.results:
            register = registers.get(result)
            if register is None:
                continue
            typ = cast(FixedRegisterResult | RegisterClassResult, result.type)
            if typ.early_clobber:
                return False
            units = register.register_units
            if result in live:
                live.remove(result)
            elif occupied & units:
                return False
            else:
                occupied |= units
            written |= units
        occupied &= ~written
        if (
            occupied
            and operation.has_trait(MI_CLOBBERS)
            and cast(ClobberProperties, operation.properties).clobbers & occupied
        ):
            return False
        for operand in operation.operands:
            value = operand.value
            if value in live:
                continue
            register = registers.get(value)
            if register is not None:
                units = register.register_units
                if occupied & units:
                    return False
                occupied |= units
                live.add(value)
    return True
