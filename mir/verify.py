"""Verify MIR: the walk over a function, with the machine checks.

A light check walks the CFG without descending into ordinary instructions.
Full checks also audit the analysis cache, check every operation and
enforce the generic legalization phase while it is known.
`ir/verify.py` checks structure only (links,
numbering, use lists, terminator placement) and knows nothing about
machines. This module owns the walk and interleaves the MIR checks (register
constraints, ties, state types) with the generic ones. It also checks that
every definition dominates its uses, and once the function is scheduled
that it comes before them within a block. Generic operations take the
state their opcode declares (`_check_generic_state()`), and their types
agree as isel/generic_type_verify.py says; scheduled and unallocated, the
values of unspillable registers (`MIVerifyContext.unspillable`) must not
overlap. doc/mir_verify.md has the rules and says which apply when.

A verifier message names an opcode with `describe_operation()` and a block
with `ctx.block_name(block)`. Other MIR diagnostics use
`get_value_name(block)`; the generic `describe_block()` identifies a block
by its region position without importing MIR naming.
"""

from __future__ import annotations

from collections.abc import Callable
from dataclasses import dataclass, is_dataclass

from graph.dominance import DominatorTree
from ir.ir import (
    INVALID_VALUE,
    TERMINATOR,
    Block,
    BlockEdgeOperand,
    Operation,
    OpOperand,
    Type,
    Value,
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
from isel import generic_ops as ops
from isel import matchers as g
from isel.aggregates import splits_argument, splits_operation
from isel.generic_type_verify import (
    check_edge_type,
    check_generic_branch,
    check_generic_types,
)
from isel.generic_verify import check_generic_properties
from isel.legalize import ScalarLegalizationPolicy, required_carrier
from isel.phases import GenericPhase
from isel.vector_legalize import VectorLegalizationPolicy, illegal_vector_result
from isel.wide_integers import wide_bitcast_integer, wide_computation
from llvm_ir.identity import IdentityKey, identity_key
from mir.protocols import implements
from mir.registers import (
    Register,
    RegisterClass,
    RegisterUnits,
    SubRegIndex,
    get_recursive_sub_register,
)
from mir.target_dialect import TargetDialect
from passes.analysis import AnalysisManager

from .analyses import dominators
from .arbitrary import ARBITRARY, is_arbitrary, is_arbitrary_instance
from .block_address import is_block_address_branch
from .invoke_results import invoke_result_reaches, is_invoke_result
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
    is_abnormal_entry,
    is_landing_pad,
)
from .mioperation import (
    MI_CLOBBERS,
    AntiDependencyState,
    ControlFlowShape,
    FixedRegisterOperand,
    FixedRegisterResult,
    MIOperandSpec,
    MIOperation,
    MIOperationName,
    ReadRegister,
    ReadState,
    ReferencesOperands,
    RegisterClassOperand,
    RegisterClassResult,
    RegisterValueType,
    TrailingState,
    VerifyOperandReferences,
    WriteRegister,
    WriteState,
    clobbered_register_units,
    is_mi_operation,
    operand_constraints,
)
from .mistack import FRAME_SETUP, ReferencesFrame
from .mistate import STATE_JOIN, StateType
from .pseudo_probe import ProbeKind, block_probes, call_probe, probe_text
from .returns_twice import is_dispatch
from .stack_model import StackContentsType, StackModel
from .traits import UNSCHEDULED
from .unreachable import unreachable_blocks
from .verify_quick import (
    FunctionLinks,
    admits_register,
    branch_holds,
    edges_hold,
    encoded_input,
    encoded_register,
    fixed_register_feeds,
    function_links,
    operation_holds,
    says_nothing,
    share_members,
    uses_hold,
)
from .verify_registers import assigned_register, check_register_lifetimes


def describe_mi_block(block: Block) -> str:
    return f"^{get_value_name(block)}"


@dataclass(slots=True)
class MIVerifyContext(VerifyContext):
    """Target policies for generic MIR and constraints for selected MIR.

    Before register allocation a RegisterClassResult legitimately has no
    register yet, so most of the register checks only apply afterwards.
    """

    scalar_policy: ScalarLegalizationPolicy | None = None
    vector_policy: VectorLegalizationPolicy | None = None
    registers_assigned: bool = False
    # Final encodings use the opcode's classes, after the target has
    # resolved any forms that allow wider allocation classes.
    final_register_classes: bool = False
    block_name: Callable[[Block], str] = describe_mi_block
    # The registers whose values can be neither copied nor spilled, as the
    # scheduler is given them (x86's flags). Once scheduled, the values of
    # one such register cannot overlap; an empty set skips that check.
    unspillable: frozenset[Register] = frozenset()
    # The units of the registers the function's target does not have, as its
    # tables may list more than its features give it. No value may be in one;
    # a clobber mask may name them.
    unavailable: RegisterUnits = 0
    # How the target spells its register classes in messages; without one
    # they go by their bare names.
    dialect: TargetDialect | None = None

    def class_name(self, register_class: RegisterClass) -> str:
        dialect = self.dialect
        if dialect is None:
            return register_class.name.lower()
        return dialect.register_class(register_class)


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


def _check_available(ctx: MIVerifyContext, register: Register) -> None:
    if register.register_units & ctx.unavailable:
        ctx.error(f"The target does not have register {register.name}")


def _check_register_class(
    ctx: MIVerifyContext, register: Register, register_class: RegisterClass
) -> None:
    if register not in register_class.members:
        class_name = ctx.class_name(register_class)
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
        _check_available(ctx, register)
        _check_subregister(ctx, register, constraint.subregister_index)
        return
    if isinstance(constraint, RegisterClassResult):
        register = constraint._register
        if register is None:
            if ctx.registers_assigned:
                ctx.error("No register assigned")
            return
        _check_available(ctx, register)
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
    of that class, as after allocation, where the operand reads the value's
    register itself (a subregister index then selects from it). So the
    value's class and the operand's have a register in common, or a fixed
    register is a member: a flags value feeds no GR64 operand, and a
    `vr256<sub_xmm>` value no `vr128` operand, though their units overlap,
    which no copy could mend. A fixed register may also be part of a
    member, as EDI of RDI for a `gr64<sub_32bit>` operand."""
    value_type = value.type
    if isinstance(value_type, FixedRegisterResult):
        register = value_type.register
        if not fixed_register_feeds(register, register_class):
            ctx.error(
                f"value in {value_type.register.name} read by an operand of "
                f"{ctx.class_name(register_class)}"
            )
    elif isinstance(value_type, RegisterClassResult):
        value_class = value_type.register_class
        if not share_members(value_class, register_class):
            ctx.error(
                f"value of {ctx.class_name(value_class)} read by an operand of "
                f"{ctx.class_name(register_class)}"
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
        _check_available(ctx, expected_register)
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
                    f"No register of {ctx.class_name(outer)} around {register.name}"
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
    if not isinstance(constraint, (FixedRegisterResult, RegisterClassResult)):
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
    if isinstance(constraint, FixedRegisterResult):
        if not (
            constraint.early_clobber
            and isinstance(partner, FixedRegisterOperand)
            and partner.expected_register is constraint.register
            and partner.subregister_index == constraint.subregister_index
        ):
            ctx.error("Fixed early-clobber tie requires the same register operand")
        return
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
            and is_arbitrary(result)
            and isinstance(constraint, RegisterClassResult)
            and constraint._register is None
        ):
            # Uncommitted: never live, so no register (mir/arbitrary.py).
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
        if isinstance(argument.type, RegisterValueType):
            check_edge_type(ctx, argument, operand_value)
        if isinstance(argument_constraint, StateType):
            if not isinstance(operand_value.type, StateType):
                ctx.error("Expected state value to match block argument")
            return
        if isinstance(argument_constraint, (RegisterClassResult, FixedRegisterResult)):
            if not ctx.registers_assigned:
                _check_edge_bank(ctx, argument_constraint, operand_value)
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


def _units(typ: Type) -> int | None:
    if isinstance(typ, FixedRegisterResult):
        return typ.register.register_units
    if isinstance(typ, RegisterClassResult):
        return typ.register_class.register_units
    return None


def _check_edge_bank(
    ctx: MIVerifyContext,
    argument: RegisterClassResult | FixedRegisterResult,
    value: Value,
) -> None:
    """Before allocation an edge may pass a value in another register of
    the argument's kind, for the allocator copies it: a value of a class
    sharing units with the argument's, or one fixed register to another.
    A value of another bank, a vector to an integer argument, no copy
    puts there."""
    value_type = value.type
    if isinstance(argument, FixedRegisterResult) and isinstance(
        value_type, FixedRegisterResult
    ):
        return
    units = _units(value_type)
    expected = _units(argument)
    if units is not None and expected is not None and not units & expected:
        ctx.error(
            f"A value in {_register_name(ctx, value_type)} cannot be copied to a "
            f"block argument in {_register_name(ctx, argument)}"
        )


def _register_name(ctx: MIVerifyContext, typ: Type) -> str:
    if isinstance(typ, FixedRegisterResult):
        return typ.register.name
    assert isinstance(typ, RegisterClassResult)
    return ctx.class_name(typ.register_class)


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
        if implements(value, VerifyOperandReferences):
            for error in value.verify_references(operation):
                ctx.error(error)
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


def _check_encoded_register(
    ctx: MIVerifyContext,
    what: str,
    constraint: Type | None,
    register: Register | None,
    expected: Register | RegisterClass,
) -> None:
    register = encoded_register(constraint, register)
    if register is not None and not admits_register(expected, register):
        ctx.error(
            f"{what} uses ${register.name}, which is not in the final opcode "
            f"class {expected.name.lower()}"
        )


def _spec_name(spec: MIOperandSpec) -> str:
    """The name of what a spec describes: its own, or that of the state or
    the fixed register it stands for."""
    if spec.name is not None:
        return spec.name
    if isinstance(spec, (ReadRegister, WriteRegister)):
        return spec.constraint.name
    return "state"


def _check_operand_specs(ctx: MIVerifyContext, operation: MIOperation) -> None:
    """Each operand the opcode describes, and each result it describes that
    the operation has, has a constraint of the kind described: a state, or
    registers sharing units with its register or class, and a result the
    opcode writes early is marked so. So do the base and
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
            what = f"operand {index} ({_spec_name(spec)})"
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
                if ctx.final_register_classes:
                    _check_encoded_register(
                        ctx,
                        what,
                        constraints[index],
                        encoded_input(operation, index, constraints[index]),
                        spec.constraint,
                    )
        elif isinstance(spec, (WriteState, AntiDependencyState, WriteRegister)):
            index = spec.result_index
            what = f"result {index} ({_spec_name(spec)})"
            if index >= len(results):
                # Only what the opcode marks may be left out, as VZEROUPPER
                # goes without its YMM results. Without a written register
                # the allocator would keep a value there across, and a
                # state orders what comes after.
                if not (isinstance(spec, WriteRegister) and spec.omissible):
                    ctx.error(f"missing {what}")
                continue
            if isinstance(spec, WriteRegister):
                written = results[index].type
                _check_register_constraint(ctx, what, written, spec.constraint)
                if ctx.final_register_classes:
                    _check_encoded_register(
                        ctx,
                        what,
                        written,
                        assigned_register(results[index]),
                        spec.constraint,
                    )
                if spec.early_clobber and not (
                    isinstance(written, (FixedRegisterResult, RegisterClassResult))
                    and written.early_clobber
                ):
                    # Without the mark nothing keeps the result out of the
                    # registers of the operands (mir/verify_registers.py).
                    ctx.error(
                        f"{what} is written before the operands are read: "
                        "it must be early_clobber"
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
                if ctx.final_register_classes and not implements(
                    value, VerifyOperandReferences
                ):
                    _check_encoded_register(
                        ctx,
                        f"operand {index} ({spec.name} address)",
                        constraints[index],
                        encoded_input(operation, index, constraints[index]),
                        register_class,
                    )
    for index, constraint in enumerate(constraints):
        if index not in described and isinstance(constraint, RegisterClassOperand):
            ctx.error(
                f"operand {index} is none the opcode describes, so it must be "
                "in a fixed register"
            )


def _check_generic_state(
    ctx: MIVerifyContext, operation: Operation, name: MIOperationName
) -> None:
    """The state a generic opcode declares, and no other: fixed slots
    (ReadState, WriteState), a trailing state (TrailingState), or none."""
    operands = operation.operands
    results = operation.results
    read = [
        index
        for index, operand in enumerate(operands)
        if isinstance(operand.value.type, StateType)
    ]
    written = [
        index
        for index, result in enumerate(results)
        if isinstance(result.type, StateType)
    ]
    reads = writes = False
    for spec in name.operands_results:
        if isinstance(spec, ReadState):
            reads = True
            if len(operands) != spec.operand_index + 1 or read != [spec.operand_index]:
                ctx.error(
                    f"Expected exactly one state operand, at index {spec.operand_index}"
                )
        elif isinstance(spec, WriteState):
            writes = True
            if len(results) != spec.result_index + 1 or written != [spec.result_index]:
                ctx.error(
                    f"Expected exactly one state result, at index {spec.result_index}"
                )
        elif isinstance(spec, TrailingState):
            reads = writes = True
            _check_trailing_state(ctx, operation, spec, read, written)
    if not reads and read:
        ctx.error("The opcode reads no state")
    if not writes and written:
        ctx.error("The opcode writes no state")


def _check_trailing_state(
    ctx: MIVerifyContext,
    operation: Operation,
    spec: TrailingState,
    read: list[int],
    written: list[int],
) -> None:
    """A state last among the operands and, if the opcode writes one, the
    results; with `optional` none at all. Reading the arbitrary state
    orders nothing, so the operation then need not write one. Where the
    opcode says which operations have nothing to order (`unordered`), only
    those may go without a state or read the arbitrary one."""
    unordered = spec.unordered
    if not read:
        if spec.optional or (unordered is not None and unordered(operation)):
            if written:
                ctx.error("A state result needs a state operand")
        elif unordered is not None:
            ctx.error("Its attributes leave the call ordered: expected a state operand")
        else:
            ctx.error("Expected a state operand, the last")
        return
    if read != [len(operation.operands) - 1]:
        ctx.error("Expected exactly one state operand, the last")
    arbitrary = is_arbitrary(operation.operands[read[-1]].value)
    if arbitrary and unordered is not None and not unordered(operation):
        ctx.error("Its attributes leave the call ordered: it reads the arbitrary state")
    last_result = [len(operation.results) - 1]
    if not spec.writes:
        if written:
            ctx.error("The opcode writes no state")
    elif written != last_result and (written or not arbitrary):
        ctx.error("Expected exactly one state result, the last")


def _check_generic_operation(ctx: MIVerifyContext, operation: Operation) -> None:
    if isinstance(operation.name, MIOperationName):
        _check_generic_state(ctx, operation, operation.name)
        check_generic_types(ctx, operation)


def _check_operation(
    ctx: MIVerifyContext, block: Block, operation: Operation, is_last: bool
) -> None:
    function = block.parent
    if (
        isinstance(function, MIFunction)
        and operation_holds(ctx, function, block, operation, is_last)
        and (
            is_mi_operation(operation)
            or says_nothing(_check_generic_operation, ctx, operation)
        )
    ):
        return
    with context_operation(ctx, operation):
        name = operation.name
        check_operation_structure(ctx, block, operation, is_last)

        properties = operation.properties
        if not check_generic_properties(ctx, operation):
            return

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
            probe = call_probe(operation)
            if probe is not None and probe.kind is ProbeKind.BLOCK:
                ctx.error(f"Pseudo probe {probe_text(probe)} is not a call's")
        for index in range(num_operands):
            operand = operands[index]
            check_op_operand(ctx, operation, operand, index)
            constraint = constraints[index] if index < num_constraints else None
            _check_op_operand(ctx, operation, operand, constraint)
        if is_mi_operation(operation):
            _check_operand_specs(ctx, operation)
        elif isinstance(name, MIOperationName):
            _check_generic_state(ctx, operation, name)
            check_generic_types(ctx, operation)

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
        if not is_mi_operation(terminator):
            with context_operation(ctx, terminator):
                check_generic_branch(ctx, terminator)
        return
    expected = EDGE_COUNTS.get(shape)
    with context_operation(ctx, terminator):
        if (
            shape in (ControlFlowShape.INDIRECT, ControlFlowShape.ASM_GOTO)
            and not block.outs
        ):
            ctx.error(f"{shape.name} requires at least one outgoing edge")
        elif shape is ControlFlowShape.DISPATCH:
            _check_dispatch(ctx, block)
            return
        elif (
            expected is not None
            and len(block.outs) != expected
            # An invoke that may jump back has its abnormal edge last.
            and not (
                shape is ControlFlowShape.INVOKE
                and len(block.outs) == 3
                and is_dispatch(block.outs[2].dest)
            )
        ):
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
        dispatches = [is_dispatch(edge.dest) for edge in block.outs]
        if shape is ControlFlowShape.INVOKE:
            # A normal successor, then a landing pad, the dispatch block of
            # abnormal edges or both, in this order (doc/returns_twice.md).
            kinds = [
                "pad" if pad else "dispatch" if dispatch else "normal"
                for pad, dispatch in zip(landing_pads, dispatches, strict=True)
            ]
            if kinds not in (
                ["normal", "pad"],
                ["normal", "dispatch"],
                ["normal", "pad", "dispatch"],
            ):
                ctx.error("INVOKE needs a normal successor, then a landing pad")
        elif any(dispatches):
            ctx.error(f"{shape.name} edge must not target the dispatch block")
        elif any(landing_pads):
            ctx.error(f"{shape.name} edge must not target a landing pad")
        if shape is ControlFlowShape.ALWAYS:
            _check_never_taken(ctx, block.outs[1].dest)


def _check_dispatch(ctx: MIVerifyContext, block: Block) -> None:
    """The dispatch block of abnormal edges: entered only by the abnormal
    edges of invokes, leaving only to arrivals, both sides abnormal_entry
    (doc/returns_twice.md)."""
    if not is_abnormal_entry(block):
        ctx.error("The dispatch block must be abnormal_entry")
    if not block.outs:
        ctx.error("DISPATCH requires at least one outgoing edge")
    for edge in block.ins:
        outs = edge.source.outs
        if len(outs) not in (2, 3) or outs[-1] is not edge:
            ctx.error("The dispatch block is entered by the last edge of invokes")
    for edge in block.outs:
        if not is_abnormal_entry(edge.dest) or is_dispatch(edge.dest):
            ctx.error("A DISPATCH edge must lead to an abnormal_entry arrival")
    # Emission leaves the block out: an ARBITRARY there is an edge's, which
    # transfers nothing.
    if any(
        not operation.has_trait(TERMINATOR)
        and not operation.has_trait(UNSCHEDULED)
        and operation.name is not ARBITRARY
        for operation in block.operations
    ):
        ctx.error("The dispatch block holds code, which is never emitted")


def _check_never_taken(ctx: MIVerifyContext, block: Block) -> None:
    """What the never-taken edge of an ALWAYS terminator leads to: a block of
    its own, holding nothing but a trap, a terminator without edges, such as
    a generic `unreachable` or x86's UNREACHABLE_KEEP, which keeps values alive and
    does nothing else (doc/infinite_loops.md). Nothing may move there, as it
    never runs."""
    if len(block.ins) != 1:
        ctx.error("the never-taken ALWAYS edge must be its target's only edge in")
    # An ARBITRARY there is the trap's own read (mir/arbitrary.py).
    operations = [
        operation
        for operation in block.operations
        if not operation.has_trait(UNSCHEDULED) and operation.name is not ARBITRARY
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
        if isinstance(properties, MIBlockProperties) and (
            properties.profiled_probabilities
        ):
            ctx.error("Profiled mark without successor probabilities")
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
    on the second of that block's two edges, with its arguments set: after
    instruction selection those of a fixed register, before it every one but
    the state, the exception value. The edge feeds exactly those ARBITRARY
    values. Other arguments are ordinary ones, such as a value the allocator
    keeps in a callee-saved register across the call."""
    if len(block.ins) != 1:
        ctx.error("A landing pad has exactly one predecessor, its invoke")
        return
    edge = block.ins[0]
    outs = edge.source.outs
    if len(outs) not in (2, 3) or outs[1] is not edge:
        ctx.error("A landing pad is entered by the second edge of its invoke")
    for argument, operand in zip(block.arguments, edge.operands, strict=False):
        if isinstance(argument.type, RegisterValueType):
            # Not selected yet: the value need not stand next to the invoke.
            if not is_arbitrary_instance(operand.value):
                ctx.error("A landing pad's exception value is set by the unwinder")
            continue
        fixed = isinstance(argument.type, FixedRegisterResult)
        if fixed != is_arbitrary(operand.value):
            ctx.error(
                "A landing pad's fixed-register arguments, and only those, are "
                "set by the unwinder"
            )


def _check_block_edges(ctx: MIVerifyContext, block: Block, is_end: bool) -> None:
    """The edges of a block, its arguments, and what the edges pass them."""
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


def _check_block(
    ctx: MIVerifyContext,
    function: MIFunction,
    links: FunctionLinks,
    block: Block,
    is_end: bool,
    full: bool,
) -> None:
    with context_block(ctx, block):
        if block.properties is not None and not isinstance(
            block.properties, MIBlockProperties
        ):
            ctx.error(
                f"Wrong block properties type: got {type(block.properties)} "
                f"expected {MIBlockProperties} or None"
            )
        if not full:
            # The index also proves both endpoint links and multiplicity.
            for edge in block.outs:
                if edge not in links.edges:
                    ctx.error("Inconsistent incoming and outgoing edges")
                    break
                if len(edge.operands) != len(edge.dest.arguments):
                    ctx.error("Edge operand count differs from destination arity")
            if any(edge not in links.edges for edge in block.ins):
                ctx.error("Inconsistent incoming and outgoing edges")
            if is_end and block.outs:
                ctx.error("End block has outgoing edges")
        elif not edges_hold(ctx, links, block, is_end):
            _check_block_edges(ctx, block, is_end)

        if full and is_landing_pad(block):
            _check_landing_pad(ctx, block)
        _check_successor_probabilities(ctx, block)
        if not check_block_structure(
            ctx, function, block, is_end, check_duplicates=full
        ):
            return

        operations = block.operations
        last = operations[-1]
        if not full:
            check_operation_structure(ctx, block, last, True)
            if not is_end and not last.has_trait(TERMINATOR):
                return
        if not branch_holds(links, block, last):
            _check_control_flow(ctx, function, block, last)
        if not full:
            return
        for operation in operations:
            _check_operation(ctx, block, operation, is_last=operation is last)


def _check_block_addresses(ctx: MIVerifyContext, function: MIFunction) -> None:
    """Labels are unique, with a single indirect source before allocation.

    Allocated tail copies may share landing labels: their edges retain the
    same assigned argument registers, checked with all other edge operands.
    """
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
            if (
                not ctx.registers_assigned
                and sum(is_block_address_branch(edge.source) for edge in block.ins) > 1
            ):
                ctx.error(f"Several indirect branches land on label {label}")


def _check_pseudo_probes(ctx: MIVerifyContext, function: MIFunction) -> None:
    """Blocks have the probes of blocks and calls those of calls."""
    for block in function.blocks:
        probes = block_probes(block)
        with context_block(ctx, block):
            if probes and block is function.exit():
                ctx.error("The exit block has no code a pseudo probe could count")
            for probe in probes:
                if probe.kind is not ProbeKind.BLOCK:
                    ctx.error(f"Pseudo probe {probe_text(probe)} is not a block's")
                if not probe.index:
                    ctx.error("Pseudo probes are numbered from 1")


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


def _check_dominance(
    ctx: MIVerifyContext, function: MIFunction, tree: DominatorTree[Block]
) -> None:
    """Every use has to be dominated by its definition.

    Across blocks that is a matter of the dominator tree. Within a block it is
    one of order, which means something only once the function is scheduled. A
    use on an edge sits at the end of the edge's source. Blocks the entry does
    not reach are left out: nothing dominates code that never runs.
    """
    scheduled = function.has_property(SCHEDULED)

    def check(value: object, block: Block, position: int) -> None:
        if not isinstance(value, Value):
            return
        definition_block = value_block(value)
        if (
            is_invoke_result(value)
            and definition_block is not block
            and not invoke_result_reaches(tree, definition_block, block)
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
        if uses_hold(tree, block, scheduled):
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
                        if (
                            index != 0
                            and is_invoke_result(value)
                            and value_block(value) is block
                        ):
                            ctx.error(
                                "An invoke's results exist only on its normal edge"
                            )


def _unspillable_units(ctx: MIVerifyContext, value: Value) -> int:
    typ = value.type
    if isinstance(typ, FixedRegisterResult) and typ.register in ctx.unspillable:
        return typ.register.register_units
    return 0


def _check_unspillable_lifetimes(ctx: MIVerifyContext, function: MIFunction) -> None:
    """Scheduled and not yet allocated, a value of an unspillable register
    lives from its definition to its last use with nothing in between
    writing that register: no other value of it, no clobber. No copy can
    save it, so the allocator could only fail, or worse, emit the
    overwritten flags. Liveness is solved for these values only."""
    defined: dict[Block, list[Value]] = {}
    used_in: dict[Block, set[Value]] = {}
    for block in function.blocks:
        for argument in block.arguments:
            if _unspillable_units(ctx, argument):
                defined.setdefault(block, []).append(argument)
        for operation in block.operations:
            for result in operation.results:
                if _unspillable_units(ctx, result):
                    defined.setdefault(block, []).append(result)
    if not defined:
        return
    values = {value for found in defined.values() for value in found}
    # The values each block reads that it does not define first, and the
    # blocks to which they are live in, solved backwards.
    live_in: dict[Block, set[Value]] = {}
    for block in function.blocks:
        reads: set[Value] = set()
        for edge in block.outs:
            reads.update(op.value for op in edge.operands if op.value in values)
        for operation in reversed(block.operations):
            reads.difference_update(operation.results)
            reads.update(op.value for op in operation.operands if op.value in values)
        reads.difference_update(block.arguments)
        used_in[block] = reads
        live_in[block] = set(reads)
    pending = [block for block in function.blocks if live_in[block]]
    while pending:
        block = pending.pop()
        for edge in block.ins:
            source = edge.source
            # Defined in the source, they start there.
            incoming = live_in[block] - set(defined.get(source, ()))
            if not incoming <= live_in[source]:
                live_in[source] |= incoming
                pending.append(source)
    for block in function.blocks:
        live: set[Value] = set()
        for edge in block.outs:
            live |= live_in[edge.dest]
            live.update(op.value for op in edge.operands if op.value in values)
        if not live and block not in defined:
            continue
        with context_block(ctx, block):
            for operation in reversed(block.operations):
                written = (
                    clobbered_register_units(operation)
                    if operation.has_trait(MI_CLOBBERS)
                    or any(_unspillable_units(ctx, r) for r in operation.results)
                    else 0
                )
                if written:
                    for value in live:
                        if value.owner is operation:
                            continue
                        if written & _unspillable_units(ctx, value):
                            with context_operation(ctx, operation):
                                ctx.error(
                                    f"Overwrites %{get_value_name(value)}, which "
                                    "cannot be copied and is still read"
                                )
                live.difference_update(operation.results)
                live.update(op.value for op in operation.operands if op.value in values)


def _cycle_from(root: Operation, finished: set[Operation]) -> list[Operation]:
    """The operations of a dependency cycle reached from `root` by following
    operands to the operations that define them, each reading the next and
    the last reading the first; empty if there is none. Block arguments end
    the walk: what reaches one comes over an edge, at most from the previous
    round of a loop. Every operation the walk finishes goes into
    `finished`."""
    path = [root]
    on_path = {root: 0}
    pending = [iter(root.operands)]
    while pending:
        for operand in pending[-1]:
            owner = operand.value.owner
            if not isinstance(owner, Operation) or owner in finished:
                continue
            start = on_path.get(owner)
            if start is not None:
                return path[start:]
            on_path[owner] = len(path)
            path.append(owner)
            pending.append(iter(owner.operands))
            break
        else:
            pending.pop()
            done = path.pop()
            del on_path[done]
            finished.add(done)
    return []


def _check_cycles(ctx: MIVerifyContext, function: MIFunction) -> None:
    """No operation may depend on itself through its operands, by data or
    by state. Once scheduled, definition before use says so; before, the
    order of a block means nothing and only this check finds a cycle, which
    the scheduler would meet as a block it cannot order."""
    finished: set[Operation] = set()
    for block in function.blocks:
        for root in block.operations:
            if root in finished:
                continue
            cycle = _cycle_from(root, finished)
            if not cycle:
                continue
            finished.update(cycle)
            with context_block(ctx, cycle[0].block), context_operation(ctx, cycle[0]):
                reads = " reads ".join(_describe_definition(op) for op in cycle)
                ctx.error(
                    f"Dependency cycle: {reads} reads {_describe_definition(cycle[0])}"
                )


def _describe_definition(operation: Operation) -> str:
    """An operation and the values it defines, to tell apart those of one
    opcode."""
    results = ", ".join(f"%{get_value_name(value)}" for value in operation.results)
    name = describe_operation(operation)
    return f"{name} ({results})" if results else name


def _check_carrier(
    ctx: MIVerifyContext, function: MIFunction, block: Block, value: Value
) -> None:
    typ = value.type
    if not isinstance(typ, ops.LLVMValueType) or ctx.scalar_policy is None:
        return
    carrier = required_carrier(typ, ctx.scalar_policy, function.data_layout)
    if carrier is None:
        return
    where = (
        f"argument {value.number}"
        if isinstance(value.owner, Block)
        else describe_operation(value.owner)
    )
    ctx.error(
        f"{ctx.block_name(block)} {where} in phase SCALAR_CARRIERS: "
        f"expected {carrier.carrier_bits}-bit carrier after "
        f"{GenericPhase.SCALAR_CARRIERS.stage(function)}"
    )


def check_generic_phase(ctx: MIVerifyContext, function: MIFunction) -> None:
    """Check all guarantees reached so far, in one walk over definitions."""
    phase = function.generic_phase
    if phase is None or phase is GenericPhase.TRANSFERRED:
        return
    layout = function.data_layout
    vectors = phase.includes(GenericPhase.VECTOR_PIECES)
    wide = phase.includes(GenericPhase.WIDE_INTEGERS_LOWERED)
    scalars = phase.includes(GenericPhase.SCALAR_CARRIERS)
    split = GenericPhase.AGGREGATES_SPLIT.stage(function)
    pieces = GenericPhase.VECTOR_PIECES.stage(function)
    lowered = GenericPhase.WIDE_INTEGERS_LOWERED.stage(function)
    for block in function:
        for arg in block.arguments:
            if scalars:
                _check_carrier(ctx, function, block, arg)
            if splits_argument(function, arg):
                ctx.error(
                    f"{ctx.block_name(block)} argument {arg.number} in phase "
                    f"{phase.name}: aggregate after {split}"
                )
        for op in block:
            problem = None
            if splits_operation(op):
                problem = f"aggregate after {split}"
            elif (
                vectors
                and op.name is ops.I_BitCast
                and wide_bitcast_integer(
                    g.value_type(op.operands[0].value), g.value_type(op.results[0])
                )
                is not None
            ):
                problem = f"wide vector bitcast after {pieces}"
            elif (
                vectors
                and ctx.vector_policy is not None
                and illegal_vector_result(op, ctx.vector_policy, layout)
            ):
                problem = f"illegal vector piece after {pieces}"
            elif wide and wide_computation(op):
                problem = f"wide integer computation after {lowered}"
            if problem:
                ctx.error(
                    f"{ctx.block_name(block)} {describe_operation(op)} "
                    f"in phase {phase.name}: {problem}"
                )
            if scalars:
                for result in op.results:
                    _check_carrier(ctx, function, block, result)


def check_function(
    ctx: MIVerifyContext,
    function: MIFunction,
    *,
    full: bool = True,
    am: AnalysisManager[MIFunction] | None = None,
) -> None:
    """Light checks the CFG. Full checks operations, cached analyses and SSA."""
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
    exit_block = function.exit()
    blocks = set(function.blocks)
    if len(blocks) != len(function.blocks):
        ctx.error("Function lists a block more than once")
    if full:
        _check_function_records(ctx, function)
        _check_property_owners(ctx, function)
    # Only asked for once registers are assigned.
    definitions: set[Value] = set()
    if full and ctx.registers_assigned:
        for block in function.blocks:
            definitions.update(block.arguments)
            for operation in block.operations:
                definitions.update(operation.results)
    # Nothing changes the function during the walk: index long use lists.
    links = function_links(function)
    ctx.use_sets = {}
    try:
        for block in function.blocks:
            _check_block(
                ctx, function, links, block, is_end=block is exit_block, full=full
            )
            for edge in block.outs:
                if edge.dest not in blocks:
                    with context_block(ctx, block):
                        ctx.error("Successor is outside the function")
            if full and ctx.registers_assigned:
                _check_register_definitions(ctx, block, definitions)
    finally:
        ctx.use_sets = None
    if len(ctx.errors) == initial_errors:
        for block in unreachable_blocks(function):
            with context_block(ctx, block):
                ctx.error("Not reachable from the entry (mir/unreachable.py)")
    if not full or len(ctx.errors) != initial_errors:
        return
    check_generic_phase(ctx, function)
    fresh = AnalysisManager(function)
    if am is not None and (difference := am.audit(fresh)):
        ctx.error(f"{function.name}: {difference}")
        return
    tree = fresh.get_cached_analysis(dominators)
    if tree is None:
        tree = (am or fresh).get_analysis(dominators)
    _check_dominance(ctx, function, tree)
    if not function.has_property(SCHEDULED) and len(ctx.errors) == initial_errors:
        _check_cycles(ctx, function)
    if (
        ctx.unspillable
        and not ctx.registers_assigned
        and function.has_property(SCHEDULED)
        and len(ctx.errors) == initial_errors
    ):
        _check_unspillable_lifetimes(ctx, function)
    if ctx.registers_assigned and len(ctx.errors) == initial_errors:
        check_register_lifetimes(ctx, function)


def _check_property_owners(ctx: MIVerifyContext, function: MIFunction) -> None:
    """Each operation owns its properties object: a pass that changes the
    properties of one in place must not change another's. Frozen records
    cannot change and may be shared."""
    owners: dict[IdentityKey[object], Operation] = {}
    for block in function.blocks:
        for operation in block.operations:
            properties = operation.properties
            if properties is None or (
                is_dataclass(properties)
                and type(properties).__dataclass_params__.frozen  # ty: ignore[unresolved-attribute]
            ):
                continue
            owner = owners.setdefault(identity_key(properties), operation)
            if owner is not operation:
                with context_block(ctx, block):
                    ctx.error(
                        f"{describe_operation(operation)} shares its properties "
                        f"object with {describe_operation(owner)} in "
                        f"{ctx.block_name(owner.block)}"
                    )


def _check_function_records(ctx: MIVerifyContext, function: MIFunction) -> None:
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
    _check_pseudo_probes(ctx, function)
