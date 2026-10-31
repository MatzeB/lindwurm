from __future__ import annotations

from collections.abc import Callable
from dataclasses import dataclass

from graph.dominance import compute_dominator_tree
from ir.ir import (
    INVALID_VALUE,
    TERMINATOR,
    Block,
    BlockEdgeOperand,
    Operation,
    OpOperand,
    Type,
    Value,
    predecessor_blocks,
    successor_blocks,
    value_block,
)
from ir.verify import (
    VerifyContext,
    check_block_argument,
    check_block_in_edge,
    check_block_out_edge,
    check_block_structure,
    check_op_operand,
    check_op_result,
    check_operation_structure,
    context_block,
    context_block_edge_operand,
    context_op_operand,
    context_operation,
    context_result,
    context_str,
    describe_operation,
)
from isel.generic_ops import (
    ATOMIC_ACCESS_OPERATIONS,
    BINOP_ALLOWED_FLAGS,
    BRANCH_OPERATIONS,
    COMPARE_ALLOWED_FLAGS,
    COMPARE_OPERATIONS,
    COMPARE_PREDICATES,
    FNEG_ALLOWED_FLAGS,
    INDICES_OPERATIONS,
    MEMORY_OPERATIONS,
    SELECT_ALLOWED_FLAGS,
    AllocaProperties,
    AtomicAccessProperties,
    AtomicCmpXchgProperties,
    AtomicRMWProperties,
    BinOpProperties,
    BranchProperties,
    CatchSwitchProperties,
    CompareProperties,
    FenceProperties,
    FNegProperties,
    GatherProperties,
    GetElementPtrProperties,
    I_Alloca,
    I_AtomicCmpXchg,
    I_AtomicRMW,
    I_CatchSwitch,
    I_ExtractInteger,
    I_Fence,
    I_FNeg,
    I_Gather,
    I_GetElementPtr,
    I_LandingPad,
    I_Select,
    IndicesProperties,
    LandingPadProperties,
    MemoryAccessProperties,
    SelectProperties,
)
from llvm_ir.basic_block import BasicBlock, Instruction
from llvm_ir.constants import ConstantFP, ConstantInt, UndefValue
from llvm_ir.function import Argument
from llvm_ir.instructions import (
    ATOMIC_RMW_OPERATIONS,
    AtomicOrdering,
    LandingPadClause,
    Predicate,
)
from llvm_ir.types import Type as LLVMType
from mir.protocols import implements
from mir.register import (
    Register,
    RegisterClass,
    SubRegIndex,
    get_recursive_sub_register,
)

from .arbitrary import ARBITRARY, is_arbitrary
from .block_address import is_block_address_branch
from .jump_table import JUMP_TABLE_DISPATCH, jump_table_users, jump_tables
from .mifunction import (
    FRAME_LAYOUTED,
    FRAME_LOWERED,
    REGISTERS_ASSIGNED,
    SCHEDULED,
    MIBlockProperties,
    MIFunction,
    block_address,
    get_value_name,
    is_landing_pad,
)
from .mioperation import (
    MI_CLOBBERS,
    AntiDependencyState,
    ControlFlowShape,
    FixedRegisterOperand,
    FixedRegisterResult,
    MIOperation,
    MIOperationName,
    ReadRegister,
    ReadState,
    ReferencesOperands,
    RegisterClassOperand,
    RegisterClassResult,
    RegisterValueType,
    WriteRegister,
    WriteState,
    is_mi_operation,
    operand_constraints,
)
from .mistack import FRAME_SETUP, ReferencesFrame
from .mistate import StateType
from .stack_model import StackContentsType, StackModel
from .state_join import STATE_JOIN
from .traits import UNSCHEDULED
from .verify_registers import assigned_register, check_register_lifetimes


def describe_mi_block(block: Block) -> str:
    return f"^{get_value_name(block)}"


@dataclass(slots=True)
class MIVerifyContext(VerifyContext):
    """Verify context carrying the one thing MIR checks need to know.

    Before register allocation a RegisterClassResult legitimately has no
    register yet, so most of the register checks only apply afterwards.
    """

    registers_assigned: bool = False
    block_name: Callable[[Block], str] = describe_mi_block


def get_assigned_register(ctx: MIVerifyContext, value: Value) -> Register | None:
    if not ctx.registers_assigned:
        return None
    return assigned_register(value)


def _selected_register(
    register: Register | None, subregister_index: SubRegIndex | None
) -> Register | None:
    if register is None or subregister_index is None:
        return register
    return get_recursive_sub_register(register, subregister_index)


def _check_subregister(
    ctx: MIVerifyContext,
    register: Register,
    subregister_index: SubRegIndex | None,
) -> None:
    if subregister_index is None:
        return
    subregister = get_recursive_sub_register(register, subregister_index)
    if subregister is None:
        subreg_name = subregister_index.name
        ctx.error(f"No subregister {subreg_name} for {register.name}")


def _check_register_class(
    ctx: MIVerifyContext, register: Register, register_class: RegisterClass
) -> None:
    if register not in register_class.members:
        class_name = f"x.{register_class.name.lower()}"
        ctx.error(f"Register {register.name} not a member of {class_name}")


def _check_result_constraint(ctx: MIVerifyContext, constraint: Type | None) -> None:
    if isinstance(constraint, RegisterValueType):
        constraint = constraint.register_constraint
    if isinstance(constraint, StackContentsType):
        if constraint.stack_object.model is not StackModel.CONTENTS_SSA:
            ctx.error("Stack contents value requires contents-SSA object model")
        return
    register: Register | None
    if isinstance(constraint, FixedRegisterResult):
        register = constraint.register
        _check_subregister(ctx, register, constraint.subregister_index)
        return
    if isinstance(constraint, RegisterClassResult):
        register = constraint._register
        if register is None:
            if ctx.registers_assigned:
                ctx.error("No register assigned")
            return
        _check_subregister(ctx, register, constraint.subregister_index)
        _check_register_class(ctx, register, constraint.register_class)
        return


def _check_register_value(ctx: MIVerifyContext, value: Value) -> Register | None:
    value_type = value.type
    if isinstance(value_type, RegisterValueType):
        if ctx.registers_assigned:
            ctx.error("Generic register value remains after register allocation")
        constraint = value_type.register_constraint
        return constraint.register if constraint is not None else None
    if isinstance(value_type, FixedRegisterResult):
        return value_type.register
    if isinstance(value_type, RegisterClassResult):
        if (
            value_type._register is None
            and ctx.registers_assigned
            and not is_arbitrary(value)
        ):
            # An ARBITRARY value has none: emission reads any register the
            # operand allows (mir/arbitrary.py).
            ctx.error("No register assigned to operand value")
        return value_type._register
    ctx.error("value is not a register value")
    return None


def _check_value_fits_class(
    ctx: MIVerifyContext, value: Value, register_class: RegisterClass
) -> None:
    """The value an operand of `register_class` reads must be in a register
    sharing units with that class: no flags value feeds a GR64 operand. Units
    rather than members, so that a value of a subregister class passes."""
    value_type = value.type
    if isinstance(value_type, FixedRegisterResult):
        if not value_type.register.register_units & register_class.register_units:
            ctx.error(
                f"value in {value_type.register.name} read by an operand of "
                f"x.{register_class.name.lower()}"
            )
    elif isinstance(value_type, RegisterClassResult):
        value_class = value_type.register_class
        if not value_class.register_units & register_class.register_units:
            ctx.error(
                f"value of x.{value_class.name.lower()} read by an operand of "
                f"x.{register_class.name.lower()}"
            )


def _check_operand_constraint(
    ctx: MIVerifyContext, constraint: Type | None, value: Value
) -> None:
    register: Register | None
    if isinstance(constraint, StackContentsType):
        if (
            not isinstance(value.type, StackContentsType)
            or value.type.stack_object is not constraint.stack_object
        ):
            ctx.error("Stack contents operand must refer to the same stack object")
        return
    if isinstance(constraint, StateType):
        if not isinstance(value.type, StateType):
            ctx.error("Expected state value for state operand")
        return
    if isinstance(constraint, FixedRegisterOperand):
        expected_register = constraint.expected_register
        _check_subregister(ctx, expected_register, constraint.subregister_index)

        register = _check_register_value(ctx, value)
        selected = _selected_register(register, constraint.subregister_index)
        expected = _selected_register(expected_register, constraint.subregister_index)
        if register is not None and ctx.registers_assigned and selected is not expected:
            ctx.error(f"expected value in register {expected}, got {selected}")
        if register is not None and ctx.registers_assigned:
            _check_subregister(ctx, register, constraint.subregister_index)
        return
    if isinstance(constraint, RegisterClassOperand):
        register = _check_register_value(ctx, value)
        _check_value_fits_class(ctx, value, constraint.register_class)
        # TODO: check that every register in class supports
        # subregister_index?
        if register is not None and ctx.registers_assigned:
            _check_register_class(ctx, register, constraint.register_class)
            _check_subregister(ctx, register, constraint.subregister_index)
            outer = constraint.outer_class
            if outer is not None and not any(
                member.register_units & register.register_units
                == register.register_units
                for member in outer
            ):
                ctx.error(
                    f"No register of x.{outer.name.lower()} around {register.name}"
                )
        return


def _check_tie(
    ctx: MIVerifyContext,
    operand_value: Value,
    operand_constraint: RegisterClassOperand,
    result_constraint: RegisterClassResult,
) -> None:
    if not ctx.registers_assigned:
        return
    operand_register = _selected_register(
        get_assigned_register(ctx, operand_value), operand_constraint.subregister_index
    )
    if operand_register is None:
        return
    result_register = _selected_register(
        result_constraint._register, result_constraint.subregister_index
    )
    if result_register is not None and operand_register is not result_register:
        ctx.error(
            "Registers on tied operands do not match: "
            f"{operand_register}, {result_register}"
        )


def _check_operand_tie(
    ctx: MIVerifyContext,
    operation: Operation,
    operand: OpOperand,
    constraint: Type | None,
) -> None:
    if not isinstance(constraint, RegisterClassOperand):
        return
    tied_to = constraint.tied_to
    if tied_to is None:
        return
    results = operation.results
    if not 0 <= tied_to < len(results):
        ctx.error("Operand tied_to index is out of range")
        return
    result_constraint = results[tied_to].type
    if not isinstance(result_constraint, RegisterClassResult):
        ctx.error("tied_to partner must have RegisterClassResult constraint")
        return
    _check_tie(ctx, operand.value, constraint, result_constraint)


def _check_op_operand(
    ctx: MIVerifyContext,
    operation: MIOperation,
    operand: OpOperand,
    constraint: Type | None,
) -> None:
    """The register checks of an operand whose links `check_op_operand()`
    has checked, and reported if invalid."""
    value = operand.value
    if value is INVALID_VALUE or not isinstance(value, Value):
        return
    with context_op_operand(ctx, operand):
        _check_operand_constraint(ctx, constraint, value)
        _check_operand_tie(ctx, operation, operand, constraint)


def _check_result_tie(
    ctx: MIVerifyContext,
    operation: MIOperation,
    constraint: Type | None,
) -> None:
    if not isinstance(constraint, RegisterClassResult):
        return
    tied_to = constraint.tied_to
    if tied_to is None:
        return
    operands = operation.operands
    if not 0 <= tied_to < len(operands):
        ctx.error("Result tied_to index is out of range")
        return
    operand = operands[tied_to]
    if not isinstance(operand, OpOperand):
        ctx.error("tied_to partner must be a register operand")
        return
    operand_value = operand.value
    if operand_value is INVALID_VALUE or not isinstance(operand_value, Value):
        return
    constraints = operand_constraints(operation)
    partner = constraints[tied_to] if tied_to < len(constraints) else None
    if not isinstance(partner, RegisterClassOperand):
        ctx.error("tied_to partner must have RegisterClassOperand constraint")
        return
    _check_tie(ctx, operand_value, partner, constraint)


def _check_result(ctx: MIVerifyContext, operation: MIOperation, result: Value) -> None:
    with context_result(ctx, result):
        constraint = result.type
        for use in result.uses:
            if use.value is not result:
                ctx.error("Operand in use has wrong value")
        if (
            operation.name is ARBITRARY
            and isinstance(constraint, RegisterClassResult)
            and constraint._register is None
        ):
            # Never live, so no register (mir/arbitrary.py).
            return
        _check_result_constraint(ctx, constraint)
        _check_result_tie(ctx, operation, constraint)


def _check_block_edge_operand(
    ctx: MIVerifyContext,
    argument: Value,
    operand: BlockEdgeOperand,
) -> None:
    argument_constraint = argument.type
    if isinstance(argument_constraint, RegisterValueType):
        argument_constraint = argument_constraint.register_constraint
    # Whether the calling convention pinned the register or the allocator picked
    # it, an incoming operand has to be in it, so both kinds of argument are
    # checked. Before allocation neither end has a register and every comparison
    # below is skipped.
    argument_register = _selected_register(
        get_assigned_register(ctx, argument),
        argument_constraint.subregister_index
        if isinstance(argument_constraint, (FixedRegisterResult, RegisterClassResult))
        else None,
    )

    with context_block_edge_operand(ctx, operand):
        operand_value = operand.value
        if operand_value is INVALID_VALUE or not isinstance(operand_value, Value):
            return
        if isinstance(argument_constraint, StackContentsType):
            _check_operand_constraint(ctx, argument_constraint, operand_value)
            return
        if is_arbitrary(operand_value):
            # Nothing is transferred: the argument takes what its register
            # holds, so there is no register to compare.
            return
        if isinstance(argument_constraint, StateType):
            if not isinstance(operand_value.type, StateType):
                ctx.error("Expected state value to match block argument")
            return
        if isinstance(argument_constraint, (RegisterClassResult, FixedRegisterResult)):
            register = _check_register_value(ctx, operand_value)
            operand_register = _selected_register(
                register, argument_constraint.subregister_index
            )
            if (
                ctx.registers_assigned
                and operand_register is not None
                and argument_register is not None
                and operand_register is not argument_register
            ):
                ctx.error(
                    "Register does not match block argument: "
                    f"{operand_register}, expected {argument_register}"
                )


def _check_referenced_operands(
    ctx: MIVerifyContext, function: MIFunction, operation: MIOperation
) -> None:
    """Operand indices a properties value holds must still point somewhere."""
    name = operation.name
    if not isinstance(name, MIOperationName):
        return
    operands = operation.operands
    num_operands = len(operands)
    properties = operation.properties
    for spec in name.operands_results:
        if spec.name is None:
            continue
        value = getattr(properties, spec.name, None)
        if implements(value, ReferencesFrame):
            for slot in value.frame_objects():
                if function.has_property(FRAME_LOWERED):
                    ctx.error(
                        f"{spec.name}: lowered frame still has a symbolic frame address"
                    )
                elif slot is None:
                    ctx.error(f"{spec.name}: frame address has no stack object")
                elif function.has_property(FRAME_LAYOUTED):
                    if slot.offset is None or slot.offset < 0:
                        ctx.error(
                            f"{spec.name}: stack object has no valid frame offset"
                        )
                    elif (
                        slot.incoming_offset is None
                        and slot.offset + slot.size_bytes > function.frame_size
                    ):
                        ctx.error(f"{spec.name}: stack object lies outside the frame")
        if not implements(value, ReferencesOperands):
            continue
        for index in value.operand_indices():
            if index < 0:
                continue
            if index >= num_operands:
                ctx.error(
                    f"{spec.name} refers to operand {index}, "
                    f"operation has {num_operands}"
                )


def _check_register_constraint(
    ctx: MIVerifyContext,
    what: str,
    constraint: Type | None,
    expected: Register | RegisterClass,
) -> None:
    """`constraint`, of an operand or a result, names registers sharing units
    with `expected`."""
    if isinstance(constraint, (FixedRegisterOperand, FixedRegisterResult)):
        register = (
            constraint.expected_register
            if isinstance(constraint, FixedRegisterOperand)
            else constraint.register
        )
        units = register.register_units
    elif isinstance(constraint, (RegisterClassOperand, RegisterClassResult)):
        units = constraint.register_class.register_units
    else:
        ctx.error(f"{what} must be a register")
        return
    if not units & expected.register_units:
        ctx.error(f"{what} must be in {expected.name.lower()}")


def _check_operand_specs(ctx: MIVerifyContext, operation: MIOperation) -> None:
    """Each operand the opcode describes, and each result it describes that
    the operation has, has a constraint of the kind described: a state, or
    registers sharing units with its register or class. So do the base and
    index of an address, which its properties name. Any other operand, such
    as a call argument, is in a fixed register, a state or stack contents.
    Parsed MIR spells the constraints itself; this keeps it from giving an
    opcode operands or results it does not have."""
    name = operation.name
    assert isinstance(name, MIOperationName)
    constraints = operand_constraints(operation)
    results = operation.results
    described: set[int] = set()
    for spec in name.operands_results:
        if isinstance(spec, (ReadState, ReadRegister)):
            index = spec.operand_index
            what = f"operand {index} ({spec.name})"
            described.add(index)
            if index >= len(constraints):
                ctx.error(f"missing {what}")
            elif isinstance(spec, ReadState):
                if not isinstance(constraints[index], StateType):
                    ctx.error(f"{what} must be a state")
            else:
                _check_register_constraint(
                    ctx, what, constraints[index], spec.constraint
                )
        elif isinstance(spec, (WriteState, AntiDependencyState, WriteRegister)):
            index = spec.result_index
            what = f"result {index} ({spec.name})"
            if index >= len(results):
                # A pass may leave out what it knows changes nothing the
                # MIR describes: VZEROUPPER goes without its YMM results.
                continue
            if isinstance(spec, WriteRegister):
                _check_register_constraint(
                    ctx, what, results[index].type, spec.constraint
                )
            elif not isinstance(results[index].type, StateType):
                ctx.error(f"{what} must be a state")
        elif spec.name is not None:
            value = getattr(operation.properties, spec.name, None)
            if not implements(value, ReferencesOperands):
                continue
            for index, register_class in value.operand_classes():
                if not 0 <= index < len(constraints):
                    continue  # _check_referenced_operands() reports it
                described.add(index)
                _check_register_constraint(
                    ctx,
                    f"operand {index} ({spec.name} address)",
                    constraints[index],
                    register_class,
                )
    for index, constraint in enumerate(constraints):
        if index not in described and isinstance(constraint, RegisterClassOperand):
            ctx.error(
                f"operand {index} is none the opcode describes, so it must be "
                "in a fixed register"
            )


# The parts of an LLVM function, which MIR never refers to: it keeps copies
# of what it needs (doc/mir_self_contained.md).
_LLVM_FUNCTION_PARTS = (Instruction, BasicBlock, Argument)
# Constants that MIR defines by an opcode of their own, never as a payload:
# an integer by g.iconst, a floating-point value by g.fconst, undef and
# poison by g.undef and g.poison.
_NATIVE_CONSTANTS = (ConstantInt, ConstantFP, UndefValue)


def _check_no_llvm_function_parts(ctx: MIVerifyContext, properties: object) -> None:
    """Payloads are constants, globals of the module's data or inline asm,
    and attributes are values; neither is an instruction, a block or an
    argument of an LLVM function, along any chain of properties."""
    while properties is not None:
        found = [getattr(properties, "value", None)]
        attributes = getattr(properties, "attributes", None)
        if isinstance(attributes, dict):
            found.extend(attributes.values())
        for value in found:
            if isinstance(value, _LLVM_FUNCTION_PARTS):
                ctx.error(f"MIR refers to part of an LLVM function: {type(value)}")
                return
        properties = getattr(properties, "source", None)


def _check_atomic_access(
    ctx: MIVerifyContext, properties: AtomicAccessProperties
) -> None:
    if type(properties.align) is not int or properties.align < 0:
        ctx.error("Atomic alignment must be a nonnegative integer")
    if type(properties.volatile) is not bool:
        ctx.error("Atomic volatility must be boolean")
    if properties.sync_scope is not None and not isinstance(
        properties.sync_scope, bytes
    ):
        ctx.error("Atomic synchronization scope must be bytes")


def _check_operation(
    ctx: MIVerifyContext, block: Block, operation: Operation, is_last: bool
) -> None:
    with context_operation(ctx, operation):
        check_operation_structure(ctx, block, operation, is_last)

        properties = operation.properties
        _check_no_llvm_function_parts(ctx, properties)
        payload = getattr(properties, "value", None)
        if isinstance(payload, _NATIVE_CONSTANTS):
            ctx.error(
                f"{type(payload).__name__} payload: integer, floating-point, "
                "undef and poison constants have their own opcodes"
            )
        name = operation.name
        if isinstance(name, MIOperationName) and not isinstance(
            properties, name.properties_type
        ):
            ctx.error(
                f"Wrong properties type: got {type(properties)} "
                f"expected {name.properties_type}"
            )
            return

        if name is I_Gather:
            properties = operation.props(GatherProperties)
            if type(properties.align) is not int or properties.align < 0:
                ctx.error("Gather alignment must be a nonnegative integer")
            if type(properties.scale) is not int or properties.scale not in (
                1,
                2,
                4,
                8,
            ):
                ctx.error("Gather scale must be 1, 2, 4 or 8")

        if name in ATOMIC_ACCESS_OPERATIONS:
            _check_atomic_access(ctx, operation.props(AtomicAccessProperties))

        if name is I_AtomicCmpXchg:
            properties = operation.props(AtomicCmpXchgProperties)
            if not isinstance(
                properties.success_ordering, AtomicOrdering
            ) or not isinstance(properties.failure_ordering, AtomicOrdering):
                ctx.error(
                    "Compare-exchange orderings must be LLVM AtomicOrdering values"
                )
            if type(properties.weak) is not bool:
                ctx.error("Compare-exchange weak marker must be boolean")

        if name is I_AtomicRMW:
            properties = operation.props(AtomicRMWProperties)
            if (
                not isinstance(properties.operation, str)
                or properties.operation not in ATOMIC_RMW_OPERATIONS
            ):
                ctx.error("Atomic RMW operation must be an LLVM atomicrmw name")
            if not isinstance(properties.ordering, AtomicOrdering):
                ctx.error("Atomic RMW ordering must be an LLVM AtomicOrdering")
            if type(properties.elementwise) is not bool:
                ctx.error("Atomic elementwise marker must be boolean")

        if name is I_Fence:
            properties = operation.props(FenceProperties)
            if not isinstance(properties.ordering, AtomicOrdering):
                ctx.error("Fence ordering must be an LLVM AtomicOrdering")
            if properties.sync_scope is not None and not isinstance(
                properties.sync_scope, bytes
            ):
                ctx.error("Fence synchronization scope must be bytes")

        if name is I_Select:
            properties = operation.props(SelectProperties)
            if (
                type(properties.flags) is not int
                or properties.flags & ~SELECT_ALLOWED_FLAGS
            ):
                ctx.error("Select flags do not apply to this opcode")
            if type(properties.unpredictable) is not bool:
                ctx.error("Select unpredictable hint must be boolean")
            probabilities = properties.probabilities
            if probabilities is not None:
                if (
                    not isinstance(probabilities, tuple)
                    or len(probabilities) != 2
                    or any(
                        type(p) is not int or not 0 <= p <= 1 << 31
                        for p in probabilities
                    )
                ):
                    ctx.error(
                        "Select probabilities must be two integer numerators "
                        "in [0, 2^31]"
                    )
                elif abs(sum(probabilities) - (1 << 31)) > 2:
                    ctx.error("Select probabilities do not sum to 1")

        if name is I_FNeg:
            properties = operation.props(FNegProperties)
            if (
                type(properties.flags) is not int
                or properties.flags & ~FNEG_ALLOWED_FLAGS
            ):
                ctx.error("Floating negation flags do not apply to this opcode")

        if (
            name in BRANCH_OPERATIONS
            and type(operation.props(BranchProperties).unpredictable) is not bool
        ):
            ctx.error("Branch unpredictable hint must be boolean")

        if name in INDICES_OPERATIONS:
            indices = operation.props(IndicesProperties).indices
            if (
                not isinstance(indices, tuple)
                or not indices
                or any(type(index) is not int or index < 0 for index in indices)
            ):
                ctx.error("Indices must be a nonempty tuple of nonnegative integers")
            elif name is I_ExtractInteger and len(indices) != 1:
                ctx.error("Integer extraction requires exactly one limb index")

        if name is I_LandingPad:
            properties = operation.props(LandingPadProperties)
            if type(properties.cleanup) is not bool:
                ctx.error("Landing pad cleanup marker must be boolean")
            if not isinstance(properties.clauses, tuple) or any(
                not isinstance(clause, LandingPadClause)
                for clause in properties.clauses
            ):
                ctx.error(
                    "Landing pad clauses must be a tuple of LLVM "
                    "LandingPadClause values"
                )
            elif len(properties.clauses) != sum(
                not isinstance(operand.value.type, StateType)
                for operand in operation.operands
            ):
                ctx.error("Landing pad requires one clause kind per clause operand")

        if (
            name is I_CatchSwitch
            and type(operation.props(CatchSwitchProperties).unwinds_to_caller)
            is not bool
        ):
            ctx.error("Catch switch unwind marker must be boolean")

        if name is I_GetElementPtr:
            properties = operation.props(GetElementPtrProperties)
            if not isinstance(properties.source_element_type, LLVMType):
                ctx.error("GEP source element type must be an LLVM type")
            if any(
                type(flag) is not bool
                for flag in (properties.inbounds, properties.nusw, properties.nuw)
            ):
                ctx.error("GEP wrap promises must be boolean")

        if name is I_Alloca:
            properties = operation.props(AllocaProperties)
            if not isinstance(properties.allocated_type, LLVMType):
                ctx.error("Alloca allocated type must be an LLVM type")
            if type(properties.align) is not int or properties.align < 0:
                ctx.error("Alloca alignment must be a nonnegative integer")
            if any(
                type(flag) is not bool
                for flag in (
                    properties.inalloca,
                    properties.swifterror,
                    properties.dynamic_size_lowered,
                )
            ):
                ctx.error("Alloca promises and lowering state must be boolean")

        if name in MEMORY_OPERATIONS:
            properties = operation.props(MemoryAccessProperties)
            if type(properties.align) is not int or properties.align < 0:
                ctx.error("Memory alignment must be a nonnegative integer")
            if type(properties.volatile) is not bool:
                ctx.error("Memory volatility must be boolean")
            if properties.ordering is not None and not isinstance(
                properties.ordering, AtomicOrdering
            ):
                ctx.error("Memory ordering must be an LLVM AtomicOrdering")
            if properties.sync_scope is not None and not isinstance(
                properties.sync_scope, bytes
            ):
                ctx.error("Memory synchronization scope must be bytes")
            width = properties.memory_bits
            if width is not None and (type(width) is not int or width <= 0):
                ctx.error("Memory access width must be a positive integer")

        if name in COMPARE_OPERATIONS:
            properties = operation.props(CompareProperties)
            if (
                not isinstance(properties.pred, Predicate)
                or properties.pred not in COMPARE_PREDICATES[name]
            ):
                ctx.error("Comparison predicate does not apply to this opcode")
            if (
                type(properties.flags) is not int
                or properties.flags & ~COMPARE_ALLOWED_FLAGS[name]
            ):
                ctx.error("Comparison flags do not apply to this opcode")
            width = properties.operation_bits
            if width is not None and (type(width) is not int or width <= 0):
                ctx.error("Comparison width must be a positive integer")

        if name in BINOP_ALLOWED_FLAGS:
            properties = operation.props(BinOpProperties)
            allowed_flags = BINOP_ALLOWED_FLAGS[name]
            if type(properties.flags) is not int or properties.flags & ~allowed_flags:
                ctx.error("Binary operation flags do not apply to this opcode")
            width = properties.operation_bits
            if width is not None and (type(width) is not int or width <= 0):
                ctx.error("Binary operation width must be a positive integer")

        constraints = operand_constraints(operation)
        num_constraints = len(constraints)

        if name is STATE_JOIN:
            if not operation.operands:
                ctx.error("g.state_join requires at least one state input")
            if any(not isinstance(constraint, StateType) for constraint in constraints):
                ctx.error("g.state_join requires state operand constraints")
            if len(operation.results) != 1 or not isinstance(
                operation.results[0].type, StateType
            ):
                ctx.error("g.state_join requires exactly one state result")

        for index, result in enumerate(operation.results):
            check_op_result(ctx, operation, result, index)
            _check_result(ctx, operation, result)

        operands = operation.operands
        num_operands = len(operands)
        if (
            is_mi_operation(operation) or constraints
        ) and num_constraints != num_operands:
            ctx.error("Number of constraints does not match number of operands")
        if operation.has_trait(MI_CLOBBERS):
            clobbers = getattr(properties, "clobbers", None)
            if not isinstance(clobbers, int) or clobbers < 0:
                ctx.error("Clobbers must be a nonnegative register-unit bitset")
        for index in range(num_operands):
            operand = operands[index]
            check_op_operand(ctx, operation, operand, index)
            constraint = constraints[index] if index < num_constraints else None
            _check_op_operand(ctx, operation, operand, constraint)
        if is_mi_operation(operation):
            _check_operand_specs(ctx, operation)

        function = block.parent
        assert isinstance(function, MIFunction)
        _check_referenced_operands(ctx, function, operation)


EDGE_COUNTS = {
    ControlFlowShape.JUMP: 1,
    ControlFlowShape.CONDITIONAL: 2,
    ControlFlowShape.CONDITIONAL_FIXED: 2,
    ControlFlowShape.EXIT: 1,
    ControlFlowShape.NORETURN: 0,
    ControlFlowShape.INVOKE: 2,
    ControlFlowShape.ALWAYS: 2,
}


def _check_control_flow(
    ctx: MIVerifyContext,
    function: MIFunction,
    block: Block,
    terminator: Operation,
) -> None:
    name = terminator.name
    if not isinstance(name, MIOperationName):
        return
    shape = name.control_flow
    if shape is ControlFlowShape.NONE:
        return
    expected = EDGE_COUNTS.get(shape)
    with context_operation(ctx, terminator):
        if shape is ControlFlowShape.INDIRECT and not block.outs:
            ctx.error("INDIRECT requires at least one outgoing edge")
        elif expected is not None and len(block.outs) != expected:
            ctx.error(
                f"{shape.name} requires {expected} outgoing edges, "
                f"got {len(block.outs)}"
            )
            return
        exit_block = function.exit()
        if shape is ControlFlowShape.EXIT:
            if block.outs[0].dest is not exit_block:
                ctx.error("EXIT edge must target the function's exit block")
            return
        # The exit block stands for the ABI boundary and is never laid out, so a
        # branch has nothing there to jump to.
        if any(edge.dest is exit_block for edge in block.outs):
            ctx.error(f"{shape.name} edge must not target the function's exit block")
        landing_pads = [is_landing_pad(edge.dest) for edge in block.outs]
        if shape is ControlFlowShape.INVOKE:
            if landing_pads != [False, True]:
                ctx.error("INVOKE needs a normal successor, then a landing pad")
        elif any(landing_pads):
            ctx.error(f"{shape.name} edge must not target a landing pad")
        if shape is ControlFlowShape.ALWAYS:
            _check_never_taken(ctx, block.outs[1].dest)


def _check_never_taken(ctx: MIVerifyContext, block: Block) -> None:
    """What the never-taken edge of an ALWAYS terminator leads to: a block of
    its own, holding nothing but a trap, a terminator without edges, such as
    a generic `unreachable` or x86's TRAP_KEEP, which keeps values alive and
    does nothing else (doc/infinite_loops.md). Nothing may move there, as it
    never runs."""
    if len(block.ins) != 1:
        ctx.error("the never-taken ALWAYS edge must be its target's only edge in")
    operations = [
        operation
        for operation in block.operations
        if not operation.has_trait(UNSCHEDULED)
    ]
    if len(operations) != 1 or block.outs or not operations[0].has_trait(TERMINATOR):
        ctx.error(
            "the never-taken ALWAYS edge must lead to a block holding a trap "
            "and nothing else"
        )


def _check_successor_probabilities(ctx: MIVerifyContext, block: Block) -> None:
    """CFG edits preserve outgoing slots or update their probabilities.
    Rounding permits one numerator of error per edge in their sum."""
    properties = block.properties
    probabilities = (
        properties.successor_probabilities
        if isinstance(properties, MIBlockProperties)
        else None
    )
    if probabilities is None:
        return
    if len(probabilities) != len(block.outs) or len(probabilities) < 2:
        ctx.error(
            f"{len(probabilities)} successor probabilities for "
            f"{len(block.outs)} outgoing edges"
        )
    elif abs(sum(probabilities) - (1 << 31)) > len(probabilities):
        ctx.error("Successor probabilities do not sum to 1")


def _check_landing_pad(ctx: MIVerifyContext, block: Block) -> None:
    """The unwinder lands here from the invoke ending the only predecessor,
    with the fixed-register arguments already in their registers: the edge
    feeds exactly those ARBITRARY values. Other arguments are ordinary ones,
    such as a value the allocator keeps in a callee-saved register across the
    call."""
    if len(block.ins) != 1:
        ctx.error("A landing pad has exactly one predecessor, its invoke")
        return
    edge = block.ins[0]
    for argument, operand in zip(block.arguments, edge.operands, strict=False):
        fixed = isinstance(argument.type, FixedRegisterResult)
        if fixed != is_arbitrary(operand.value):
            ctx.error(
                "A landing pad's fixed-register arguments, and only those, are "
                "set by the unwinder"
            )


def _check_block(
    ctx: MIVerifyContext, function: MIFunction, block: Block, is_end: bool
) -> None:
    with context_block(ctx, block):
        if block.properties is not None and not isinstance(
            block.properties, MIBlockProperties
        ):
            ctx.error(
                f"Wrong block properties type: got {type(block.properties)} "
                f"expected {MIBlockProperties} or None"
            )
        for index, edge in enumerate(block.ins):
            check_block_in_edge(ctx, block, edge, index)
        for index, edge in enumerate(block.outs):
            check_block_out_edge(ctx, block, edge, index)
        if is_end and block.outs:
            ctx.error("Exit block must have no outgoing edges")
        for index, argument in enumerate(block.arguments):
            check_block_argument(ctx, block, index, argument)
            _check_result_constraint(ctx, argument.type)

            for edge in block.ins:
                edge_operands = edge.operands
                if not (0 <= index < len(edge_operands)):
                    continue
                operand = edge_operands[index]
                _check_block_edge_operand(ctx, argument, operand)

        if is_landing_pad(block):
            _check_landing_pad(ctx, block)
        _check_successor_probabilities(ctx, block)
        if not check_block_structure(ctx, function, block, is_end):
            return

        operations = block.operations
        last = operations[-1]
        _check_control_flow(ctx, function, block, last)
        for operation in operations:
            _check_operation(ctx, block, operation, is_last=operation is last)


def _check_block_addresses(ctx: MIVerifyContext, function: MIFunction) -> None:
    """A `blockaddress` label lands in one block, which one indirect branch
    at most enters (mir/block_address.py)."""
    labels: set[str] = set()
    for block in function.blocks:
        label = block_address(block)
        if label is None:
            continue
        with context_block(ctx, block):
            if label in labels:
                ctx.error(f"blockaddress label {label} lands in several blocks")
            labels.add(label)
            if label not in function.block_addresses:
                ctx.error(f"blockaddress label {label} is not in block_addresses")
            if sum(is_block_address_branch(edge.source) for edge in block.ins) > 1:
                ctx.error(f"Several indirect branches land on label {label}")


def _check_register_definitions(
    ctx: MIVerifyContext, block: Block, definitions: set[Value]
) -> None:
    """Register values used by `block` must be defined in its function."""

    def is_undefined(value: Value) -> bool:
        return (
            isinstance(value, Value)
            and isinstance(
                value.type,
                (
                    FixedRegisterResult,
                    RegisterClassResult,
                    RegisterValueType,
                    StackContentsType,
                ),
            )
            and value not in definitions
        )

    message = "Register value is not defined in this function"
    with context_block(ctx, block):
        for operation in block.operations:
            for operand in operation.operands:
                if isinstance(operand, OpOperand) and is_undefined(operand.value):
                    with (
                        context_operation(ctx, operation),
                        context_op_operand(ctx, operand),
                    ):
                        ctx.error(message)
        for index, edge in enumerate(block.outs):
            for edge_operand in edge.operands:
                if is_undefined(edge_operand.value):
                    with (
                        context_str(ctx, f"Out-edge {index}"),
                        context_block_edge_operand(ctx, edge_operand),
                    ):
                        ctx.error(message)


def _is_invoke_result(value: object) -> bool:
    """A register result of an invoke: only the normal edge has it."""
    if not isinstance(value, Value) or isinstance(value.type, StateType):
        return False
    name = value.owner.name
    return (
        isinstance(name, MIOperationName)
        and name.control_flow is ControlFlowShape.INVOKE
    )


def _check_dominance(ctx: MIVerifyContext, function: MIFunction) -> None:
    """Every use has to be dominated by its definition.

    Across blocks that is a matter of the dominator tree. Within a block it is
    one of order, which means something only once the function is scheduled. A
    use on an edge sits at the end of the edge's source. Blocks the entry does
    not reach are left out: nothing dominates code that never runs.
    """
    tree = compute_dominator_tree(
        function.entry(), predecessor_blocks, successor_blocks
    )
    scheduled = function.has_property(SCHEDULED)

    def check(value: object, block: Block, position: int) -> None:
        if not isinstance(value, Value):
            return
        definition_block = value_block(value)
        if (
            _is_invoke_result(value)
            and definition_block is not block
            and not tree.dominates(definition_block.outs[0].dest, block)
        ):
            ctx.error("An invoke's results exist only on its normal edge")
        if not tree.is_reachable(definition_block):
            ctx.error(
                f"defined in unreachable block {ctx.block_name(definition_block)}"
            )
        elif definition_block is not block:
            if not tree.dominates(definition_block, block):
                ctx.error(
                    f"defined in block {ctx.block_name(definition_block)}, which does "
                    "not dominate the use"
                )
        elif (
            scheduled
            and isinstance(value.owner, Operation)
            and positions[value.owner] >= position
        ):
            ctx.error(f"used before {describe_operation(value.owner)} defines it")

    for block in function.blocks:
        if not tree.is_reachable(block):
            continue
        positions = {op: index for index, op in enumerate(block.operations)}
        with context_block(ctx, block):
            for position, operation in enumerate(block.operations):
                with context_operation(ctx, operation):
                    for operand in operation.operands:
                        with context_op_operand(ctx, operand):
                            check(operand.value, block, position)
            for index, edge in enumerate(block.outs):
                for edge_operand in edge.operands:
                    with context_block_edge_operand(ctx, edge_operand):
                        value = edge_operand.value
                        check(value, block, len(block.operations))
                        if index != 0 and _is_invoke_result(value):
                            ctx.error(
                                "An invoke's results exist only on its normal edge"
                            )


def check_function(ctx: MIVerifyContext, function: MIFunction) -> None:
    ctx.registers_assigned = function.has_property(REGISTERS_ASSIGNED)
    if not function.blocks:
        ctx.error("Function has no blocks")
        return
    initial_errors = len(ctx.errors)
    if function.has_property(FRAME_LAYOUTED) and function.frame_size < 0:
        ctx.error("Laid-out frame has a negative size")
    if function.has_property(FRAME_LOWERED):
        for required in (SCHEDULED, REGISTERS_ASSIGNED, FRAME_LAYOUTED):
            if not function.has_property(required):
                ctx.error(f"FRAME_LOWERED requires {required.name}")
    setups = [
        op
        for block in function.blocks
        for op in block.operations
        if op.name is FRAME_SETUP
    ]
    if len(setups) > 1:
        ctx.error("Function has multiple g.frame_setup operations")
    if function.has_property(FRAME_LOWERED) and setups:
        ctx.error("Lowered frame still contains g.frame_setup")
    if function.frame_size and not setups and not function.has_property(FRAME_LOWERED):
        ctx.error("Nonempty frame requires g.frame_setup")
    for setup in setups:
        with context_operation(ctx, setup):
            if (
                len(setup.operands) != 1
                or len(setup.results) != 1
                or not isinstance(setup.results[0].type, StateType)
            ):
                ctx.error(
                    "g.frame_setup requires one state operand and one state result"
                )
            else:
                source = setup.operands[0].value
                if not isinstance(source, Value) or not isinstance(
                    source.type, StateType
                ):
                    ctx.error("g.frame_setup requires a state operand")
    exit_block = function.exit()
    blocks = set(function.blocks)
    tables = list(jump_tables(function))
    owned_tables = {table for _, table in tables}
    if len(owned_tables) != len(tables):
        ctx.error("Jump table is owned by multiple blocks")
    for table, users in jump_table_users(function).items():
        if table not in owned_tables:
            for user in users:
                with context_operation(ctx, user):
                    ctx.error("Referenced jump table is not owned by this function")
    for index, (dispatch, table) in enumerate(tables):
        with context_block(ctx, dispatch):
            if not dispatch.operations or not (
                (name := dispatch.terminator().name).has_trait(JUMP_TABLE_DISPATCH)
                or (
                    isinstance(name, MIOperationName)
                    and name.control_flow is ControlFlowShape.INDIRECT
                )
            ):
                ctx.error(f"Jump table {index} requires an INDIRECT terminator")
            if not table.entries or any(
                slot < 0 or slot >= len(dispatch.outs) for slot in table.entries
            ):
                ctx.error(f"Jump table {index} has empty or invalid successor slots")
            elif set(table.entries) != set(range(len(dispatch.outs))):
                ctx.error(f"Jump table {index} does not cover every successor")
    _check_block_addresses(ctx, function)
    definitions: set[Value] = {
        argument for block in function.blocks for argument in block.arguments
    }
    definitions.update(
        result
        for block in function.blocks
        for operation in block.operations
        for result in operation.results
    )
    # Nothing changes the function during the walk: index long use lists.
    ctx.use_sets = {}
    try:
        for block in function.blocks:
            _check_block(ctx, function, block, is_end=block is exit_block)
            for edge in block.outs:
                if edge.dest not in blocks:
                    with context_block(ctx, block):
                        ctx.error("Successor is outside the function")
            if ctx.registers_assigned:
                _check_register_definitions(ctx, block, definitions)
    finally:
        ctx.use_sets = None
    if len(ctx.errors) == initial_errors:
        # Only what is well formed has a dominator tree worth asking.
        _check_dominance(ctx, function)
    if ctx.registers_assigned and len(ctx.errors) == initial_errors:
        check_register_lifetimes(ctx, function)
