from __future__ import annotations

from dataclasses import dataclass
from enum import IntEnum
from io import StringIO
from pathlib import Path

import pytest

from ir.ir import INVALID_VALUE, TERMINATOR, Block, Operation, Value
from mir.mifunction import REGISTERS_ASSIGNED, MIFunction, set_value_name
from mir.mioperation import (
    IS_CALL,
    MI_CLOBBERS,
    ControlFlowShape,
    FixedRegisterOperand,
    FixedRegisterResult,
    MIOperandSpec,
    MIOperationName,
    MIOperationProperties,
    ReadRegister,
    RegisterClassOperand,
    RegisterClassResult,
    add_mi_operand,
    mioperation_name,
    operand_constraints,
)
from mir.registers import Register, RegisterClass
from mir.verify import MIVerifyContext, check_function
from test.mir.fixtures import parse_mir_fragment
from x86.dialect import X86_DIALECT


class Part(IntEnum):
    LOW = 1
    HIGH = 2


LOW = Register("low", 1, "low", {})
HIGH = Register("high", 2, "high", {})
PAIR = Register("pair", 3, "pair", {Part.LOW: LOW, Part.HIGH: HIGH})
ALIAS = Register("alias", 3, "alias", {})
OTHER = Register("other", 4, "other", {})
CLS = RegisterClass("general", 7, True, 8, 64, (PAIR, ALIAS, LOW, HIGH, OTHER))


@dataclass(slots=True)
class ClobberProperties(MIOperationProperties):
    clobbers: int = 0


def _function(*names: str) -> MIFunction:
    function = MIFunction(container=None)
    function.add_property(REGISTERS_ASSIGNED)
    for name in (*names, "exit"):
        block = Block(parent=function)
        set_value_name(block, name)
        function.blocks.append(block)
    return function


def _op(block: Block, name: str = "op", *specs: MIOperandSpec) -> Operation:
    opcode = mioperation_name(name, "", MIOperationProperties, ())
    opcode.operands_results.extend(specs)
    operation = Operation(opcode, block, MIOperationProperties())
    block.operations.append(operation)
    return operation


def _class_result(
    register: Register | None, part: Part | None = None
) -> RegisterClassResult:
    result = RegisterClassResult(CLS)
    result._register = register
    result.subregister_index = part
    return result


def _define(block: Block, register: Register = PAIR, *, fixed: bool = False) -> Value:
    constraint = FixedRegisterResult(register) if fixed else _class_result(register)
    return _op(block, "define").add_result(constraint)


def _use(block: Block, *values: Value) -> Operation:
    sources = (ReadRegister(f"src{i}", i, CLS) for i in range(len(values)))
    operation = _op(block, "use", *sources)
    for value in values:
        add_mi_operand(operation, RegisterClassOperand(CLS), value)
    return operation


def _jump(block: Block, *edges: tuple[Block, tuple[Value, ...]]) -> None:
    function = block.parent
    assert isinstance(function, MIFunction)
    if len(edges) == 2:
        shape = ControlFlowShape.CONDITIONAL
    elif edges[0][0] is function.exit():
        shape = ControlFlowShape.EXIT
    else:
        shape = ControlFlowShape.JUMP
    opcode = mioperation_name(
        "jump", "", MIOperationProperties, (TERMINATOR,), control_flow=shape
    )
    block.operations.append(Operation(opcode, block, MIOperationProperties()))
    for successor, values in edges:
        block.add_successor(successor, values)


def _clobber(
    block: Block, units: int = ALIAS.register_units, *, call: bool = False
) -> Operation:
    traits = (MI_CLOBBERS, IS_CALL) if call else (MI_CLOBBERS,)
    opcode = mioperation_name(
        "call" if call else "clobber", "", ClobberProperties, traits
    )
    operation = Operation(opcode, block, ClobberProperties(units))
    block.operations.append(operation)
    return operation


def _errors(function: MIFunction) -> str:
    for block in function.blocks[:-1]:
        if not block.operations or not block.operations[-1].has_trait(TERMINATOR):
            _jump(block, (function.exit(), ()))
    ctx = MIVerifyContext(dialect=X86_DIALECT)
    check_function(ctx, function)
    return "\n".join(ctx.errors)


@pytest.mark.parametrize("fixed", [False, True])
@pytest.mark.parametrize("second_register", [PAIR, ALIAS, LOW], ids=lambda r: r.name)
def test_rejects_overlapping_live_values(
    fixed: bool, second_register: Register
) -> None:
    function = _function("entry")
    block = function.entry()
    first = _define(block, fixed=fixed)
    second = _define(block, second_register)
    _use(block, first, second)
    assert "Register overlap" in _errors(function)


def test_disjoint_register_units_and_repeated_uses_are_legal() -> None:
    function = _function("entry")
    first = _define(function.entry(), LOW)
    second = _define(function.entry(), HIGH)
    _use(function.entry(), first, second, first)
    assert not _errors(function)


@pytest.mark.parametrize("edge", [False, True])
def test_rejects_unset_operand(edge: bool) -> None:
    function = _function("entry")
    block = function.entry()
    value = _define(block)
    if edge:
        function.exit().add_argument(FixedRegisterResult(PAIR))
        _jump(block, (function.exit(), (value,)))
        operand = block.outs[0].operands[0]
    else:
        operand = _use(block, value).operands[0]
    operand.clear()
    assert operand.value is INVALID_VALUE
    assert "operand value not assigned or invalid" in _errors(function)


@pytest.mark.parametrize("uses", [3, 12])
def test_rejects_operand_missing_from_use_list(uses: int) -> None:
    # Twelve uses are past the length up to which the verifier scans a use
    # list instead of indexing it.
    function = _function("entry")
    block = function.entry()
    value = _define(block, LOW)
    users = [_use(block, value) for _ in range(uses)]
    assert not _errors(function)
    value.uses.remove(users[-1].operands[0])
    ctx = MIVerifyContext(dialect=X86_DIALECT)
    check_function(ctx, function)
    assert "operand missing in use list" in "\n".join(ctx.errors)
    assert ctx.use_sets is None


def test_subregister_selector_does_not_split_a_base_allocation() -> None:
    function = _function("entry")
    first = _op(function.entry()).add_result(_class_result(PAIR, Part.LOW))
    second = _define(function.entry(), HIGH)
    _use(function.entry(), first, second)
    assert "Register overlap" in _errors(function)


def test_dead_result_is_still_a_write() -> None:
    function = _function("entry")
    live = _define(function.entry())
    _define(function.entry(), ALIAS, fixed=True)
    _use(function.entry(), live)
    assert "Register overlap at outputs" in _errors(function)


def test_overlapping_dead_results_of_one_instruction_are_rejected() -> None:
    function = _function("entry")
    operation = _op(function.entry())
    operation.add_result(_class_result(PAIR))
    operation.add_result(FixedRegisterResult(ALIAS))
    assert "Register overlap at outputs" in _errors(function)


@pytest.mark.parametrize("used_later", [False, True])
def test_dying_input_can_share_output_register(used_later: bool) -> None:
    function = _function("entry")
    value = _define(function.entry())
    operation = _use(function.entry(), value)
    output = operation.add_result(_class_result(PAIR))
    _use(function.entry(), output)
    if used_later:
        _use(function.entry(), value)
    errors = _errors(function)
    assert ("Register overlap at outputs" in errors) == used_later
    if not used_later:
        assert not errors


def test_clobber_checks_aliases_of_crossing_values() -> None:
    function = _function("entry")
    value = _define(function.entry())
    _clobber(function.entry())
    _use(function.entry(), value)
    assert "Clobber overwrites live value" in _errors(function)


def test_clobber_can_consume_old_value_and_produce_new_value() -> None:
    function = _function("entry")
    value = _define(function.entry())
    call = _clobber(function.entry())
    add_mi_operand(call, FixedRegisterOperand(PAIR), value)
    result = call.add_result(FixedRegisterResult(PAIR))
    _use(function.entry(), result)
    assert not _errors(function)


@pytest.mark.parametrize("call", [False, True])
def test_only_a_call_reads_class_operands_in_its_clobbers(call: bool) -> None:
    # Inline assembly may write a clobber before it reads its operands.
    function = _function("entry")
    value = _define(function.entry())
    operation = _clobber(function.entry(), call=call)
    opcode = operation.name
    assert isinstance(opcode, MIOperationName)
    opcode.operands_results.append(ReadRegister("src", 0, CLS))
    add_mi_operand(operation, RegisterClassOperand(CLS), value)
    errors = _errors(function)
    assert ("Operand 0" in errors and "which the operation clobbers" in errors) != call


@pytest.mark.parametrize("call", [False, True])
def test_only_a_call_returns_class_results_in_its_clobbers(call: bool) -> None:
    function = _function("entry")
    operation = _clobber(function.entry(), call=call)
    result = operation.add_result(_class_result(PAIR))
    _use(function.entry(), result)
    errors = _errors(function)
    assert ("which the operation clobbers" in errors) != call


@pytest.mark.parametrize("closed", [False, True])
def test_live_through_empty_blocks_and_cycles(closed: bool) -> None:
    function = _function("entry", "crossing", "use")
    entry, crossing, use, exit_block = function.blocks
    value = _define(entry)
    _jump(entry, (crossing, ()))
    _clobber(crossing)
    _jump(crossing, (use, ()))
    _use(use, value)
    _jump(use, (crossing if closed else exit_block, ()))
    assert "Block ^crossing: Operation clobber: Clobber overwrites" in _errors(function)


def test_unreachable_blocks_are_rejected() -> None:
    # Every block but the exit is reachable from the entry (mir/unreachable.py).
    function = _function("entry", "unreachable")
    value = _define(function.blocks[1])
    _clobber(function.blocks[1])
    _use(function.blocks[1], value)
    assert "Block ^unreachable: Not reachable from the entry" in _errors(function)


def test_block_arguments_are_definitions_not_live_through_values() -> None:
    function = _function("entry", "loop", "done")
    entry, loop, done, _ = function.blocks
    value = _define(entry)
    argument = loop.add_argument(_class_result(PAIR))
    _jump(entry, (loop, (value,)))
    operation = _use(loop, argument)
    result = operation.add_result(_class_result(PAIR))
    _jump(loop, (loop, (result,)), (done, ()))
    assert not _errors(function)


def test_distinct_live_arguments_cannot_share_a_register() -> None:
    function = _function("entry", "body")
    value = _define(function.entry())
    body = function.blocks[1]
    first = body.add_argument(_class_result(PAIR))
    second = body.add_argument(_class_result(PAIR))
    _jump(function.entry(), (body, (value, value)))
    _use(body, first, second)
    assert "Register overlap at block entry" in _errors(function)


@pytest.mark.parametrize("part", [Part.LOW, Part.HIGH])
def test_edge_uses_argument_subregister_constraint(part: Part) -> None:
    function = _function("entry", "body")
    value = _define(function.entry())
    body = function.blocks[1]
    argument = body.add_argument(_class_result(PAIR, part))
    _jump(function.entry(), (body, (value,)))
    _use(body, argument)
    assert not _errors(function)


@pytest.mark.parametrize("part", [Part.LOW, Part.HIGH])
def test_ties_compare_selected_registers(part: Part) -> None:
    function = _function("entry")
    value = _define(function.entry())
    operation = _use(function.entry(), value)
    operand = operand_constraints(operation)[0]
    assert isinstance(operand, RegisterClassOperand)
    operand.subregister_index = part
    operand.tied_to = 0
    result = _class_result(LOW)
    result.tied_to = 0
    operation.add_result(result)
    errors = _errors(function)
    if part is Part.LOW:
        assert not errors
    else:
        assert "Registers on tied operands do not match" in errors


def test_unassigned_tied_result_reports_an_error_without_asserting() -> None:
    function = _function("entry")
    value = _define(function.entry())
    operation = _use(function.entry(), value)
    result = _class_result(None)
    result.tied_to = 0
    operation.add_result(result)
    assert "No register assigned" in _errors(function)


@pytest.mark.parametrize("tie", [-1, 99])
def test_bad_tie_indices_are_diagnostics(tie: int) -> None:
    function = _function("entry")
    value = _define(function.entry())
    operation = _use(function.entry(), value)
    operand = operand_constraints(operation)[0]
    assert isinstance(operand, RegisterClassOperand)
    operand.tied_to = tie
    result = _class_result(OTHER)
    result.tied_to = tie
    operation.add_result(result)
    assert "tied_to" in _errors(function)


def test_preallocation_graph_does_not_require_disjoint_assignments() -> None:
    function = _function("entry")
    function.properties.remove(REGISTERS_ASSIGNED)
    first = _define(function.entry(), fixed=True)
    second = _define(function.entry(), fixed=True)
    _use(function.entry(), first, second)
    assert not _errors(function)


def test_preallocation_fixed_input_can_need_a_copy_into_a_superregister() -> None:
    function = _function("entry")
    function.properties.remove(REGISTERS_ASSIGNED)
    value = _define(function.entry(), LOW, fixed=True)
    operation = _use(function.entry(), value)
    operand_constraints(operation)[0] = FixedRegisterOperand(PAIR, Part.LOW)
    assert not _errors(function)


def test_invalid_clobber_mask_is_a_diagnostic() -> None:
    function = _function("entry")
    _clobber(function.entry(), -1)
    assert "Clobbers must be a nonnegative" in _errors(function)


def test_fixed_operand_must_match_the_assignment() -> None:
    function = _function("entry")
    value = _define(function.entry(), OTHER)
    operation = _use(function.entry(), value)
    operand_constraints(operation)[0] = FixedRegisterOperand(PAIR)
    assert "expected value in register" in _errors(function)


def test_result_assignment_must_belong_to_its_class() -> None:
    function = _function("entry")
    foreign = Register("foreign", 8, "foreign", {})
    _define(function.entry(), foreign)
    assert "not a member of x.general" in _errors(function)


def test_external_register_definition_is_not_silently_ignored() -> None:
    function = _function("entry")
    other_function = _function("other_entry")
    value = _define(other_function.entry())
    _use(function.entry(), value)
    assert "Register value is not defined in this function" in _errors(function)


def test_external_register_definition_on_an_edge_is_not_silently_ignored() -> None:
    function = _function("entry", "dest")
    other_function = _function("other_entry")
    value = _define(other_function.entry())
    function.blocks[1].add_argument(_class_result(PAIR))
    _jump(function.entry(), (function.blocks[1], (value,)))
    assert (
        "Block ^entry: Out-edge 0: BlockEdge operand 0: "
        "Register value is not defined in this function"
    ) in _errors(function)


def test_result_cannot_be_tied_to_an_edge_operand() -> None:
    function = _function("entry")
    _jump(function.entry(), (function.exit(), ()))
    result = _class_result(PAIR)
    result.tied_to = 0
    function.entry().terminator().add_result(result)
    assert "Result tied_to index is out of range" in _errors(function)


def test_extra_terminator_constraints_are_a_diagnostic() -> None:
    function = _function("entry")
    _jump(function.entry(), (function.exit(), ()))
    operand_constraints(function.entry().terminator()).append(None)
    assert "Number of constraints does not match" in _errors(function)


def _early_result(operation: Operation, register: Register) -> Value:
    result = _class_result(register)
    result.early_clobber = True
    return operation.add_result(result)


@pytest.mark.parametrize(
    ("output_register", "rejected"),
    [(PAIR, True), (LOW, True), (ALIAS, True), (OTHER, False)],
    ids=lambda value: getattr(value, "name", str(value)),
)
def test_early_clobber_result_must_not_share_a_dying_input(
    output_register: Register, rejected: bool
) -> None:
    """Written before the inputs are read: where an ordinary result may take
    the register of an input that dies, an early-clobber one may not, nor any
    register with a unit in common."""
    function = _function("entry")
    value = _define(function.entry())
    operation = _use(function.entry(), value)
    output = _early_result(operation, output_register)
    _use(function.entry(), output)
    errors = _errors(function)
    assert ("Early-clobber result" in errors) == rejected
    if not rejected:
        assert not errors


@pytest.mark.parametrize("same_value", [False, True])
def test_early_clobber_result_may_share_only_its_tied_input(same_value: bool) -> None:
    """`+&r`: the input tied to the result is in its register by definition;
    another input must still be elsewhere, even one of the same value, which
    the tied input then reads from a copy."""
    function = _function("entry")
    tied = _define(function.entry(), LOW)
    other = tied if same_value else _define(function.entry(), HIGH)
    operation = _use(function.entry(), tied, other)
    output = _early_result(operation, LOW)
    constraint = output.type
    assert isinstance(constraint, RegisterClassResult)
    constraint.tied_to = 0
    tied_operand = operand_constraints(operation)[0]
    assert isinstance(tied_operand, RegisterClassOperand)
    tied_operand.tied_to = output.number
    _use(function.entry(), output)
    errors = _errors(function)
    assert ("Early-clobber result" in errors) == same_value
    if not same_value:
        assert not errors


@pytest.mark.parametrize(
    "opcode", ["DIV64r_GUARDED", "IDIV64r_GUARDED", "DIV64r_FAST32"]
)
def test_guarded_divide_cannot_read_its_divisor_in_rdx(opcode: str) -> None:
    fixture = Path(__file__).parents[1] / "x86/arith/early_clobber_divisor.mi"
    text = fixture.read_text().replace("x.DIV64r_GUARDED", f"x.{opcode}")
    (overlap,) = parse_mir_fragment(StringIO(text))
    (separate,) = parse_mir_fragment(
        StringIO(text.replace("%divisor:x.rdx", "%divisor:x.rcx"))
    )
    assert "Early-clobber result" in _errors(overlap)
    assert not _errors(separate)
    remainder = separate.entry().operations[0].results[2].type
    assert isinstance(remainder, FixedRegisterResult)
    remainder.early_clobber = False
    assert "it must be early_clobber" in _errors(separate)
