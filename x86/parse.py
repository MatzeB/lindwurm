from __future__ import annotations

from dataclasses import Field, fields
from typing import Any, TextIO

from ir.ir import Operation, OperationName, Type
from isel import generic_parse
from isel.generic_symbols import SYMBOL_NAMESPACES
from mir.arbitrary import ARBITRARY
from mir.mifunction import MIFunction
from mir.mioperation import (
    FixedRegisterOperand,
    FixedRegisterResult,
    MIOperationName,
    MIOperationProperties,
    RegisterClassOperand,
    RegisterClassResult,
    WriteRegister,
    operand_constraints,
)
from mir.mistack import FRAME_SETUP
from mir.mistate import ANY_STATE_OP, type_state
from mir.parse import ParseContext, Parser, parse_file
from mir.scan import (
    AT,
    COLON,
    COMMA,
    LPAREN,
    PERCENT,
    PIPE,
    RPAREN,
    Number,
    OperandIndex,
)
from mir.state_join import STATE_JOIN
from target.registers import Register, RegisterClass

from . import generic_ops
from .fp80 import OPCODES as FP80_OPCODES
from .gen import instructions, registers
from .gen.registers import X86SubReg
from .operands import (
    CCODE,
    AddressProperties,
    ConstantAddress,
    RelocationType,
    Segment,
)
from .policy import DEFAULT_POLICY, decide_frame_pointer
from .setcc import I_SETCC32r


def _operation_names() -> dict[str, OperationName]:
    """Every opcode, by the name the printer writes.

    Nothing registers the `I_*` globals anywhere, and roughly half of them are
    `None` stubs for instructions this backend does not model, so the table is
    built by scanning the module. Generic MIR operations such as `AnyState`,
    `FrameSetup`, and `StateJoin` have to be added by hand.
    """
    result: dict[str, OperationName] = {
        ANY_STATE_OP.name: ANY_STATE_OP,
        FRAME_SETUP.name: FRAME_SETUP,
        STATE_JOIN.name: STATE_JOIN,
        ARBITRARY.name: ARBITRARY,
        I_SETCC32r.name: I_SETCC32r,
    }
    for value in vars(instructions).values():
        if isinstance(value, MIOperationName):
            result[value.name] = value
    result.update((opcode.name, opcode) for opcode in FP80_OPCODES)
    result.update(generic_parse.OPERATIONS)
    result.update(
        (op.name, op)
        for op in vars(generic_ops).values()
        if isinstance(op, OperationName)
    )
    return result


def _registers_by_name() -> dict[str, Register]:
    return {
        value.name: value
        for value in vars(registers).values()
        if isinstance(value, Register)
    }


def _register_classes_by_name() -> dict[str, RegisterClass]:
    return {
        value.name: value
        for value in vars(registers).values()
        if isinstance(value, RegisterClass)
    }


def _classes_for_registers() -> dict[str, RegisterClass]:
    """A class to give a result that prints only the register it was assigned.

    After allocation `print_type` writes the register, not the class it was
    picked from, so the class has to be guessed on the way back. The widest
    class holding the register recovers the original in practice -- `GR64` for
    every general purpose register -- and the verifier only asks that the
    register is a member.
    """
    result: dict[str, RegisterClass] = {}
    for register_class in _REGISTER_CLASSES.values():
        for register in register_class.members:
            best = result.get(register.name)
            if best is None or (len(register_class.members), register_class.name) > (
                len(best.members),
                best.name,
            ):
                result[register.name] = register_class
    return result


_OPERATIONS = _operation_names()
_REGISTERS = _registers_by_name()
_REGISTER_CLASSES = _register_classes_by_name()
_CLASS_FOR_REGISTER = _classes_for_registers()


def lookup_operation_name(name: str) -> OperationName | None:
    return _OPERATIONS.get(name)


def _parse_subregister_index(parse: Parser) -> X86SubReg | None:
    if not parse.maybe(AT):
        return None
    name = parse.expect_name("a subregister index")
    subregister_index = X86SubReg.__members__.get(name)
    if subregister_index is None:
        raise parse.fail(f"unknown subregister index '{name}'")
    return subregister_index


def parse_constraint(parse: Parser, for_result: bool) -> Type | None:
    """The `print_type` / `print_operand_constraint` hooks, read backwards."""
    if (generic_type := generic_parse.parse_value_type(parse)) is not None:
        if not for_result:
            raise parse.fail("operand annotations must be machine constraints")
        return generic_type
    if parse.maybe_name("state"):
        return type_state

    if parse.maybe(PERCENT):
        name = parse.expect_name("a register")
        register = _REGISTERS.get(name)
        if register is None:
            raise parse.fail(f"unknown register '{name}'")
        subregister_index = _parse_subregister_index(parse)
        if for_result:
            return FixedRegisterResult(register, subregister_index)
        return FixedRegisterOperand(register, subregister_index)

    name = parse.expect_name("a register class")
    register_class = _REGISTER_CLASSES.get(name)
    register = None
    if register_class is None:
        # No `%`, and not a class: an allocated result printing its register.
        register = _REGISTERS.get(name)
        if register is None:
            raise parse.fail(f"unknown register class '{name}'")
        if not for_result:
            raise parse.fail(f"operand constrained to bare register '{name}'")
        register_class = _CLASS_FOR_REGISTER[name]

    subregister_index = _parse_subregister_index(parse)
    if for_result:
        result = RegisterClassResult(register_class)
        result._register = register
        result.subregister_index = subregister_index
        return result
    operand = RegisterClassOperand(register_class)
    operand.subregister_index = subregister_index
    return operand


def _parse_constant_address(parse: Parser) -> ConstantAddress:
    """`bar@PLT`, `arr@RIPREL+28`, a slot name, or a bare offset."""
    if isinstance(parse.token, Number):
        return ConstantAddress(offset=parse.expect_number("an address"))

    symbol = parse.expect_name("a symbol or slot name")
    table = None
    if symbol == "jt" and parse.maybe(LPAREN):
        table = parse.expect_number("a jump-table ID")
        parse.expect(RPAREN)
    relocation = RelocationType.ABSOLUTE
    if parse.maybe(AT):
        name = parse.expect_name("a relocation")
        found = RelocationType.__members__.get(name)
        if found is None:
            raise parse.fail(f"unknown relocation '{name}'")
        relocation = found

    offset = 0
    if isinstance(parse.token, Number):
        offset = parse.expect_number("an offset")

    address = ConstantAddress(offset, relocation, symbol)
    if table is not None:

        def resolve_table() -> None:
            if table not in parse.jump_tables:
                raise parse.fail(f"unknown jump table {table}")
            address.symbol_or_stackaddress = parse.jump_tables[table]

        parse.defer(resolve_table)
    if table is None and relocation is RelocationType.ABSOLUTE:
        # A slot prints as a bare name, because the name already says it is
        # one -- so does a symbol that needs no relocation. Which it was is
        # only decided by whether the frame section declares it, and that
        # comes after the blocks.
        parse.defer(lambda: _resolve_stack_reference(parse, address, symbol))
    return address


def _resolve_stack_reference(
    parse: Parser, address: ConstantAddress, name: str
) -> None:
    stack_object = parse.stack_object_named(name)
    if stack_object is None:
        return
    address.symbol_or_stackaddress = stack_object
    address.relocation = RelocationType.STACK_ADDRESS


def _parse_address(parse: Parser) -> AddressProperties:
    """`12345(#1,#2,4)` -- the constant part, then base, index and scale,
    with a segment in front: `%fs:x@TPOFF`."""
    segment = None
    if parse.maybe(PERCENT):
        name = parse.expect_name("a segment register")
        try:
            segment = Segment(name)
        except ValueError:
            raise parse.fail(f"unknown segment '{name}'") from None
        parse.expect(COLON)
    address = None
    if parse.token is not LPAREN:
        address = _parse_constant_address(parse)

    base = -1
    index = -1
    scale = 0
    if parse.maybe(LPAREN):
        token = parse.token
        if isinstance(token, OperandIndex):
            base = token.index
            parse.advance()
        if parse.maybe(COMMA):
            token = parse.token
            if not isinstance(token, OperandIndex):
                raise parse.fail(f"expected an index operand, got '{token.text}'")
            index = token.index
            parse.advance()
            if parse.maybe(COMMA):
                multiplier = parse.expect_number("an address scale")
                if multiplier <= 0 or multiplier & (multiplier - 1):
                    raise parse.fail(
                        f"address scale {multiplier} is not a power of two"
                    )
                scale = multiplier.bit_length() - 1
        parse.expect(RPAREN)

    return AddressProperties(address, base, index, scale, segment)


def _parse_property(parse: Parser, field: Field[Any]) -> Any:
    """One properties field, the exact inverse of `x86/print.py:_property_str`."""
    match field.type:
        case "RegisterUnits" | "int":
            return parse.expect_number(f"a value for '{field.name}'")
        case "AddressProperties":
            return _parse_address(parse)
        case "ConstantAddress":
            return _parse_constant_address(parse)
        case "int | ConstantAddress":
            if isinstance(parse.token, Number):
                return parse.expect_number(f"a value for '{field.name}'")
            return _parse_constant_address(parse)
        case "RegisterClass | None":
            name = parse.expect_name("a register class")
            if name == "state":
                return None
            register_class = _REGISTER_CLASSES.get(name)
            if register_class is None:
                raise parse.fail(f"unknown register class '{name}'")
            return register_class
        case "CCODE":
            code = parse.parse_symbol()
            if not isinstance(code, CCODE):
                raise parse.fail("expected a %CC condition code")
            return code
        case _:
            raise parse.fail(f"no parser for property type '{field.type}'")


def parse_properties(parse: Parser, name: OperationName) -> Any:
    """The `print_attributes` hook read backwards, including its `|`."""
    if not isinstance(name, MIOperationName):
        return generic_parse.parse_properties(parse, name)

    # `MIOperationName.properties_type` is declared as a bare `type`; every
    # opcode's is in fact a properties dataclass, which is what makes the
    # fields readable at all.
    properties_type = name.properties_type
    assert issubclass(properties_type, MIOperationProperties)
    printed = [
        field
        for field in fields(properties_type)
        if field.name != "operand_constraints"
    ]
    if not printed:
        return properties_type()

    values: dict[str, Any] = {}
    for position, field in enumerate(printed):
        if position != 0:
            parse.expect(COMMA)
        values[field.name] = _parse_property(parse, field)

    # An `AddressProperties` field is `init=False`, so it cannot go through the
    # constructor and has to be assigned afterwards.
    properties = properties_type(
        **{field.name: values[field.name] for field in printed if field.init}
    )
    for field in printed:
        if not field.init:
            setattr(properties, field.name, values[field.name])

    parse.maybe(PIPE)
    return properties


def finish_operation(parse: Parser, operation: Operation) -> None:
    """Re-tie the operands the opcode says are tied.

    `tied_to` is not printed, but it is not lost either: it comes from the
    opcode's own `WriteRegister` spec, which is where `add_reg_res_direct()`
    takes it from when isel builds the operation in the first place.
    """
    name = operation.name
    if not isinstance(name, MIOperationName):
        return
    constraints = operand_constraints(operation)
    results = operation.results
    for spec in name.operands_results:
        if not isinstance(spec, WriteRegister) or spec.tied_to is None:
            continue
        if spec.result_index >= len(results) or spec.tied_to >= len(constraints):
            raise parse.fail(f"{name.name}: too few operands for its tied result")
        result_constraint = results[spec.result_index].type
        operand_constraint = constraints[spec.tied_to]
        if (
            isinstance(operand_constraint, FixedRegisterOperand)
            and isinstance(result_constraint, FixedRegisterResult)
            and operand_constraint.expected_register is result_constraint.register
        ):
            # Both in one register, as RSP in a dynamic alloca's `sub`: the
            # tie holds by itself.
            continue
        if not isinstance(operand_constraint, RegisterClassOperand) or not isinstance(
            result_constraint, RegisterClassResult
        ):
            raise parse.fail(f"{name.name}: a tied operand needs a register class")
        operand_constraint.tied_to = spec.result_index
        result_constraint.tied_to = spec.tied_to


def parse_context() -> ParseContext:
    return ParseContext(
        lookup_operation_name=lookup_operation_name,
        parse_constraint=parse_constraint,
        parse_properties=parse_properties,
        finish_operation=finish_operation,
        lookup_register=_REGISTERS.get,
        symbol_namespaces={**SYMBOL_NAMESPACES, "CC": CCODE},
    )


def parse_mir(fp: TextIO) -> list[MIFunction]:
    """Every function in a MIR dump. Raises `ParseError` on bad input."""
    functions = parse_file(parse_context(), fp)
    # Legacy dumps have no context and use the baseline target policy.
    for function in functions:
        if function.capture_metadata:
            # Keep the ordinary parser independent of instruction selection.
            from .mir_context import restore_context  # noqa: PLC0415

            restore_context(function)
        else:
            function.policy = decide_frame_pointer(function, DEFAULT_POLICY)
    return functions
