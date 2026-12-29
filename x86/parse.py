from __future__ import annotations

from collections.abc import Iterator, Mapping
from dataclasses import Field, dataclass, fields, replace
from typing import Any, TextIO, cast

from ir.ir import TERMINATOR, Block, Operation, OperationName, Type
from ir.print import format_operation_name
from isel import generic_parse
from mir.arbitrary import ARBITRARY, ARBITRARY_STATE
from mir.infinite_loops import LOOP_INFINITE
from mir.mifunction import set_successor_probabilities
from mir.mimodule import MIModule
from mir.mioperation import (
    MI_OPERATION,
    FixedRegisterOperand,
    FixedRegisterResult,
    MIOperationName,
    MIOperationProperties,
    RegisterClassOperand,
    RegisterClassResult,
    WriteRegister,
    operand_constraints,
)
from mir.mistack import FRAME_SETUP, StackObject
from mir.mistate import STATE_JOIN, type_state
from mir.pseudo_probe import ProbedProperties
from mir.registers import Register, RegisterClass
from mir.returns_twice import ABNORMAL_DISPATCH
from mir.symbol import SymbolName
from mir_parse.parse import ParseContext, Parser, parse_file
from mir_parse.scan import (
    AT,
    COLON,
    COMMA,
    DOLLAR,
    EQUAL,
    GREATER,
    LBRACKET,
    LESS,
    LPAREN,
    PERCENT,
    PIPE,
    RBRACKET,
    RPAREN,
    Name,
    Number,
    OperandIndex,
    QuotedName,
)
from x86.lifetime import LIFETIME_CONTENTS, LIFETIME_MARKERS

from . import fp80_call, fp80_expression, generic_ops
from .dialect import X86_DIALECT
from .division import GUARDED_DIVISIONS
from .fp80 import OPCODES as FP80_OPCODES
from .fp80_expression import OPCODES as FP80_EXPRESSION_OPCODES
from .fp80_expression import ExpressionProgram
from .gen import instructions, registers
from .gen.registers import X86SubReg
from .inline_asm import (
    I_INLINEASM,
    I_INLINEASM_BR,
    INLINE_ASM,
    AsmOperand,
    AsmOperandKind,
    AsmOperands,
    InlineAsmProperties,
    parse_asm_operand,
    uses_gpr,
)
from .operands import (
    CCODE,
    AddressProperties,
    ConstantAddress,
    EVEXXMMIndexAddress,
    EVEXYMMIndexAddress,
    NoRexAddress,
    RelocationType,
    Segment,
    XMMIndexAddress,
    YMMIndexAddress,
    ZMMIndexAddress,
    select_hints,
)
from .setcc import I_SETCC32r
from .stack_probe import I_STACK_PROBE_DYNAMIC, I_STACK_PROBE_FIXED
from .trap import (
    I_TRAP_KEEP,
    I_UNREACHABLE,
    I_UNREACHABLE_KEEP,
    KEEPING,
    TrapProperties,
)


@dataclass(slots=True)
class _X86Operations(Mapping[str, OperationName]):
    data: dict[str, OperationName]

    def __getitem__(self, key: str) -> OperationName:
        operation = (
            self.data.get(key)
            or fp80_call.lookup(key)
            or fp80_expression.lookup_direct_input(key, self.data)
        )
        if operation is None:
            raise KeyError(key)
        return operation

    def __iter__(self) -> Iterator[str]:
        return iter(self.data)

    def __len__(self) -> int:
        return len(self.data)


def _operation_names() -> dict[str, OperationName]:
    """Every opcode, by the name the printer writes.

    Nothing registers the `I_*` globals anywhere, and roughly half of them are
    `None` stubs for instructions this backend does not model, so the table is
    built by scanning the module. Generic MIR operations such as `FrameSetup`,
    `StateJoin` and `ARBITRARY` have to be added by hand.
    """
    result: dict[str, OperationName] = {
        FRAME_SETUP.name: FRAME_SETUP,
        STATE_JOIN.name: STATE_JOIN,
        ARBITRARY.name: ARBITRARY,
        ARBITRARY_STATE.name: ARBITRARY_STATE,
        I_TRAP_KEEP.name: I_TRAP_KEEP,
        I_UNREACHABLE.name: I_UNREACHABLE,
        I_UNREACHABLE_KEEP.name: I_UNREACHABLE_KEEP,
        I_INLINEASM.name: I_INLINEASM,
        I_INLINEASM_BR.name: I_INLINEASM_BR,
        LOOP_INFINITE.name: LOOP_INFINITE,
        ABNORMAL_DISPATCH.name: ABNORMAL_DISPATCH,
        I_SETCC32r.name: I_SETCC32r,
        I_STACK_PROBE_DYNAMIC.name: I_STACK_PROBE_DYNAMIC,
        I_STACK_PROBE_FIXED.name: I_STACK_PROBE_FIXED,
    }
    result.update((opcode.name, opcode) for opcode in GUARDED_DIVISIONS)
    for value in vars(instructions).values():
        if isinstance(value, MIOperationName):
            result[value.name] = value
    result.update((opcode.name, opcode) for opcode in FP80_OPCODES)
    result.update((opcode.name, opcode) for opcode in FP80_EXPRESSION_OPCODES.values())
    result.update(
        (opcode.name, opcode) for opcode in (*LIFETIME_MARKERS, LIFETIME_CONTENTS)
    )
    result.update(generic_parse.OPERATIONS)
    result.update(
        (op.name, op)
        for op in vars(generic_ops).values()
        if isinstance(op, OperationName)
    )
    return result


def _registers_by_name() -> dict[str, Register]:
    return {
        value.name.lower(): value
        for value in vars(registers).values()
        if isinstance(value, Register)
    }


def _register_classes_by_name() -> dict[str, RegisterClass]:
    result = {
        X86_DIALECT.register_class(value): value
        for value in vars(registers).values()
        if isinstance(value, RegisterClass)
    }
    if len(result) != sum(
        isinstance(value, RegisterClass) for value in vars(registers).values()
    ):
        raise ValueError("x86 register-class text names are not injective")
    return result


_OPERATIONS = _operation_names()
_DIALECT_OPERATIONS: dict[str, Mapping[str, OperationName]] = {
    dialect: {
        operation.text_name or operation.name: operation
        for operation in _OPERATIONS.values()
        if operation.namespace == dialect
    }
    for dialect in ("generic", "x86")
}
_DIALECT_OPERATIONS["x86"] = _X86Operations(dict(_DIALECT_OPERATIONS["x86"]))
_REGISTERS = _registers_by_name()
_REGISTER_CLASSES = _register_classes_by_name()


def lookup_operation_name(name: str) -> OperationName | None:
    return _OPERATIONS.get(name)


def lookup_register(name: str) -> Register | None:
    return _REGISTERS.get(name)


def _names_register(parse: Parser, spelling: str) -> bool:
    """Whether `spelling` names an x86 register, `x.rdi`, by the canonical
    alias or the one the file imports x86 with; parse_register() says what
    is wrong with the first if x86 is not imported."""
    alias, separator, name = spelling.partition(".")
    return (
        bool(separator)
        and (alias == X86_DIALECT.alias or parse.dialect_imports.get(alias) == "x86")
        and lookup_register(name) is not None
    )


def lookup_register_class(parse: Parser, name: str) -> RegisterClass | None:
    alias, separator, member = name.partition(".")
    if not separator or parse.dialect_imports.get(alias) != "x86":
        return None
    return _REGISTER_CLASSES.get(f"x.{member}")


def _parse_subregister_index(parse: Parser) -> X86SubReg | None:
    if not parse.maybe(LESS):
        if parse.token is COLON:
            raise parse.fail(
                "subregister indices use '<sub_32bit>' after the constraint"
            )
        return None
    return _parse_subregister_name(parse)


def _parse_subregister_name(parse: Parser) -> X86SubReg:
    name = parse.expect_name("a subregister index")
    subregister_index = X86SubReg.__members__.get(name)
    if subregister_index is None:
        raise parse.fail(f"unknown subregister index '{name}'")
    parse.expect(GREATER)
    return subregister_index


def parse_constraint(parse: Parser, for_result: bool) -> Type | None:
    """The `print_type` / `print_operand_constraint` hooks, read backwards."""
    if (generic_type := generic_parse.parse_value_type(parse)) is not None:
        if not for_result:
            raise parse.fail("operand annotations must be machine constraints")
        return generic_type
    if parse.maybe_name("state"):
        return type_state

    if parse.token is PERCENT:
        raise parse.fail("physical registers use '$', not '%'")
    if parse.token is DOLLAR:
        register = parse.parse_register(type_position=True)
        raise parse.fail(
            f"register type constraints omit '$'; use 'x.{register.name.lower()}'"
        )
    if isinstance(parse.token, Name) and _names_register(parse, parse.token.text):
        register = parse.parse_register(sigil=False)
        if for_result and parse.maybe(LESS):
            if parse.maybe_name("early_clobber"):
                parse.expect(GREATER)
                return FixedRegisterResult(register, early_clobber=True)
            subregister_index = _parse_subregister_name(parse)
            early_clobber = parse.maybe(LESS)
            if early_clobber:
                if not parse.maybe_name("early_clobber"):
                    raise parse.fail(
                        "expected 'early_clobber' after the subregister index"
                    )
                parse.expect(GREATER)
            return FixedRegisterResult(register, subregister_index, early_clobber)
        subregister_index = _parse_subregister_index(parse)
        if for_result:
            return FixedRegisterResult(register, subregister_index)
        return FixedRegisterOperand(register, subregister_index)

    name = parse.expect_name("a register class")
    register_class = lookup_register_class(parse, name)
    if register_class is None:
        old_classes = {
            value.name
            for value in vars(registers).values()
            if isinstance(value, RegisterClass)
        }
        if name in old_classes:
            raise parse.fail(f"old register class '{name}'; use 'x.{name.lower()}'")
        raise parse.fail(
            f"unknown register class '{name}'; use a qualified name such as 'x.gr64'"
        )
    subregister_index = None
    outer_class = None
    early_clobber = False
    if parse.maybe(LESS):
        if for_result and parse.maybe_name("early_clobber"):
            early_clobber = True
            parse.expect(GREATER)
        elif not for_result and parse.maybe_name("in"):
            # `x.vr128<in x.vr256>`: the register of that class around it.
            outer = parse.expect_name("a register class")
            outer_class = lookup_register_class(parse, outer)
            if outer_class is None:
                raise parse.fail(f"unknown register class '{outer}'")
            parse.expect(GREATER)
        else:
            subregister_index = _parse_subregister_name(parse)
    elif parse.token is COLON:
        raise parse.fail("subregister indices use '<sub_32bit>' after the constraint")
    if for_result and not early_clobber and parse.maybe(LESS):
        # `x.gr64<sub_32bit><early_clobber>`
        if not parse.maybe_name("early_clobber"):
            raise parse.fail("expected 'early_clobber' after the subregister index")
        parse.expect(GREATER)
        early_clobber = True
    register = None
    if parse.maybe(LBRACKET):
        if not for_result:
            raise parse.fail("only results may have an assigned register")
        if parse.token is DOLLAR:
            register = parse.parse_register(type_position=True)
            raise parse.fail(
                f"register type constraints omit '$'; use 'x.{register.name.lower()}'"
            )
        register = parse.parse_register(sigil=False)
        if register is None or register not in register_class.members:
            raise parse.fail(f"register '{register}' is not in class '{name}'")
        parse.expect(RBRACKET)

    if for_result:
        result = RegisterClassResult(register_class, early_clobber=early_clobber)
        result._register = register
        result.subregister_index = subregister_index
        return result
    operand = RegisterClassOperand(register_class)
    operand.subregister_index = subregister_index
    operand.outer_class = outer_class
    return operand


def _parse_constant_address(parse: Parser) -> ConstantAddress:
    """`@bar@PLT`, `@arr@RIPREL +28`, a slot name, or a bare offset."""
    if isinstance(parse.token, Number):
        return ConstantAddress(offset=parse.expect_number("an address"))

    global_symbol = parse.maybe(AT)
    symbol = parse.expect_name("a symbol or slot name")
    table = None
    if not global_symbol and symbol == "jt" and parse.maybe(LPAREN):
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

    address = ConstantAddress(offset, relocation, SymbolName(symbol))
    if table is not None:

        def resolve_table() -> None:
            if table not in parse.jump_tables:
                raise parse.fail(f"unknown jump table {table}")
            address.symbol_or_stackaddress = parse.jump_tables[table]

        parse.defer(resolve_table)
    if table is None and not global_symbol:
        # Bare names refer exclusively to frame slots, resolved after the body.
        parse.defer(lambda: _resolve_stack_reference(parse, address, symbol))
    return address


def _resolve_stack_reference(
    parse: Parser, address: ConstantAddress, name: str
) -> None:
    stack_object = parse.stack_object_named(name)
    if stack_object is None:
        raise parse.fail(f"unknown stack slot '{name}'; globals require @")
    address.symbol_or_stackaddress = stack_object
    address.relocation = RelocationType.STACK_ADDRESS


def _parse_address(
    parse: Parser, kind: type[AddressProperties] = AddressProperties
) -> AddressProperties:
    """`12345(#1,#2,4)` -- the constant part, then base, index and scale,
    with a segment in front: `$x.segment.fs:@x@TPOFF`."""
    segment = None
    if parse.token is DOLLAR:
        value = parse.parse_symbol()
        if not isinstance(value, Segment):
            raise parse.fail("expected an x86 segment constant such as '$x.segment.fs'")
        segment = value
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

    return kind(address, base, index, scale, segment)


def _parse_property(parse: Parser, field: Field[Any]) -> Any:
    """One properties field, the exact inverse of `x86/print.py:_property_str`."""
    match field.type:
        case "ExpressionProgram":
            if not isinstance(parse.token, QuotedName):
                raise parse.fail(f"expected a quoted value for '{field.name}'")
            return ExpressionProgram(parse.expect_name(f"a value for '{field.name}'"))
        case "RegisterUnits" | "int":
            return parse.expect_number(f"a value for '{field.name}'")
        case "AddressProperties":
            return _parse_address(parse)
        case "NoRexAddress":
            return _parse_address(parse, NoRexAddress)
        case "EVEXXMMIndexAddress":
            return _parse_address(parse, EVEXXMMIndexAddress)
        case "EVEXYMMIndexAddress":
            return _parse_address(parse, EVEXYMMIndexAddress)
        case "ZMMIndexAddress":
            return _parse_address(parse, ZMMIndexAddress)
        case "XMMIndexAddress":
            return _parse_address(parse, XMMIndexAddress)
        case "YMMIndexAddress":
            return _parse_address(parse, YMMIndexAddress)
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
            register_class = lookup_register_class(parse, name)
            if register_class is None:
                old_classes = {
                    value.name
                    for value in vars(registers).values()
                    if isinstance(value, RegisterClass)
                }
                if name in old_classes:
                    raise parse.fail(
                        f"old register class '{name}'; use 'x.{name.lower()}'"
                    )
                raise parse.fail(f"unknown register class '{name}'")
            return register_class
        case "CCODE":
            code = parse.parse_symbol()
            if not isinstance(code, CCODE):
                raise parse.fail("expected an x86 condition code such as '$x.sign'")
            return code
        case _:
            raise parse.fail(f"no parser for property type '{field.type}'")


def _parse_probabilities(parse: Parser) -> tuple[tuple[int, ...], bool]:
    """`probabilities=(...)`, then optionally `, profiled=true`."""
    if not parse.maybe_name("probabilities"):
        raise parse.fail("expected 'probabilities=(...)' after the properties")
    parse.expect(EQUAL)
    probabilities = parse.successor_probabilities()
    profiled = False
    if parse.maybe(COMMA):
        if not parse.maybe_name("profiled"):
            raise parse.fail("expected 'profiled=true' after the probabilities")
        parse.expect(EQUAL)
        if not parse.maybe_name("true"):
            raise parse.fail("expected 'profiled=true' after the probabilities")
        profiled = True
    return probabilities, profiled


def _parse_successor_probabilities(
    parse: Parser, name: OperationName, block: Block
) -> None:
    if not name.has_trait(TERMINATOR):
        raise parse.fail("successor probabilities require a terminator")
    set_successor_probabilities(block, *_parse_probabilities(parse))


def _parse_select_hints(parse: Parser, properties: object) -> None:
    """A conditional move's select hints, `x86/print.py:format_select_hints()`
    read back: `probabilities=(...)` and optionally `profiled=true`, then
    optionally `unpredictable=true`."""
    hints = select_hints(properties)
    assert hints is not None
    if not parse.maybe_name("unpredictable"):
        if not parse.maybe_name("probabilities"):
            raise parse.fail(
                "expected 'probabilities=(...)' or 'unpredictable=true' after "
                "the properties"
            )
        parse.expect(EQUAL)
        probabilities = parse.successor_probabilities()
        if len(probabilities) != 2:
            raise parse.fail("a conditional move's probabilities are two")
        hints.probabilities = probabilities
        if not parse.maybe(COMMA):
            return
        if parse.maybe_name("profiled"):
            _parse_true(parse, "profiled")
            hints.profiled = True
            if not parse.maybe(COMMA):
                return
        if not parse.maybe_name("unpredictable"):
            raise parse.fail("expected 'profiled=true' or 'unpredictable=true'")
    _parse_true(parse, "unpredictable")
    hints.unpredictable = True


def _parse_call_probe(parse: Parser, properties: object) -> bool:
    """`pseudo_probe="..."` if it is next, behind a call's other fields."""
    if not parse.maybe_name("pseudo_probe"):
        return False
    if not hasattr(properties, "pseudo_probe"):
        raise parse.fail("only a call or a jump to a function has a pseudo probe")
    parse.expect(EQUAL)
    cast(ProbedProperties, properties).pseudo_probe = parse.pseudo_probe()
    return True


def _parse_true(parse: Parser, name: str) -> None:
    """`=true` after the hint `name`."""
    parse.expect(EQUAL)
    if not parse.maybe_name("true"):
        raise parse.fail(f"expected '{name}=true'")


def _parse_trap(parse: Parser) -> TrapProperties:
    """`[1: stack, 3: stack.1]`: the operand each folded slot stands for and
    the slot, or nothing before folding (x86/trap.py)."""
    properties = TrapProperties()
    if not parse.maybe(LBRACKET):
        return properties
    folded: list[int] = []
    names: list[str] = []
    while True:
        folded.append(parse.expect_number("the folded operand's position"))
        parse.expect(COLON)
        names.append(parse.expect_name("a stack slot"))
        if not parse.maybe(COMMA):
            break
    parse.expect(RBRACKET)
    properties.folded = tuple(folded)
    parse.defer(lambda: _resolve_trap_slots(parse, properties, names))
    return properties


def _resolve_trap_slots(
    parse: Parser, properties: TrapProperties, names: list[str]
) -> None:
    slots: list[StackObject] = []
    for name in names:
        slot = parse.stack_object_named(name)
        if slot is None:
            raise parse.fail(f"unknown stack slot '{name}'")
        slots.append(slot)
    properties.slots = tuple(slots)


def _parse_inline_asm(
    parse: Parser, name: OperationName, block: Block
) -> InlineAsmProperties:
    """`["fnstcw $0", ("m1:16"), ties=(2: 1), 0x...]` (x86/inline_asm.py),
    with `, probabilities=(...)` behind for `INLINEASM_BR`."""
    parse.expect(LBRACKET)
    if not isinstance(parse.token, QuotedName):
        raise parse.fail("expected the inline asm template in quotes")
    template = parse.expect_name("the inline asm template")
    parse.expect(COMMA)
    parse.expect(LPAREN)
    entries: list[AsmOperand] = []
    while not parse.maybe(RPAREN):
        if not isinstance(parse.token, QuotedName):
            raise parse.fail("expected an inline asm operand in quotes")
        try:
            text = parse.expect_name("an asm operand")
            if text.startswith("m:"):
                bits, _, frame = text[2:].partition(":")
                entries.append(
                    AsmOperand(
                        AsmOperandKind.MEMORY,
                        int(frame) if frame else -1,
                        int(bits),
                        address=_parse_address(parse),
                    )
                )
            else:
                entries.append(parse_asm_operand(text))
        except ValueError as error:
            raise parse.fail(str(error)) from error
        if not parse.maybe(COMMA):
            parse.expect(RPAREN)
            break
    parse.expect(COMMA)
    ties: list[tuple[int, int]] = []
    if parse.maybe_name("ties"):
        parse.expect(EQUAL)
        parse.expect(LPAREN)
        while not parse.maybe(RPAREN):
            operand = parse.expect_number("a tied operand")
            parse.expect(COLON)
            ties.append((operand, parse.expect_number("its result")))
            if not parse.maybe(COMMA):
                parse.expect(RPAREN)
                break
        parse.expect(COMMA)
    intel_dialect = parse.maybe_name("intel")
    if intel_dialect:
        parse.expect(COMMA)
    clobbers = parse.expect_number("the clobbered register units")
    if parse.maybe(COMMA):
        _parse_successor_probabilities(parse, name, block)
    parse.expect(RBRACKET)
    return InlineAsmProperties(
        template=template,
        asm=AsmOperands(tuple(entries), tuple(ties)),
        clobbers=clobbers,
        intel_dialect=intel_dialect,
    )


def parse_properties(parse: Parser, name: OperationName, block: Block) -> Any:
    """The `print_attributes` hook read backwards: `[value, ...]` in field
    order, for an opcode with properties."""
    if not name.has_trait(MI_OPERATION):
        return generic_parse.parse_properties(parse, name, block)
    assert isinstance(name, MIOperationName)
    if name in KEEPING:
        return _parse_trap(parse)
    if name in INLINE_ASM:
        return _parse_inline_asm(parse, name, block)

    # `MIOperationName.properties_type` is declared as a bare `type`; every
    # opcode's is in fact a properties dataclass, which is what makes the
    # fields readable at all.
    properties_type = name.properties_type
    assert issubclass(properties_type, MIOperationProperties)
    printed = [
        field
        for field in fields(properties_type)
        if field.name != "operand_constraints"
        and not field.metadata.get("hint")
        and not field.metadata.get("probe")
    ]
    if not printed:
        properties = properties_type()
        if parse.maybe(LBRACKET):
            if not _parse_call_probe(parse, properties) or parse.maybe(COMMA):
                _parse_successor_probabilities(parse, name, block)
            parse.expect(RBRACKET)
        return properties

    if not parse.maybe(LBRACKET):
        raise parse.fail(
            f"expected '[' before the properties of {format_operation_name(name)}; "
            "x86 properties are written '[value, ...]' ahead of the operands, "
            "without '|'"
        )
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
    if parse.maybe(COMMA):
        if select_hints(properties) is not None:
            _parse_select_hints(parse, properties)
        elif not _parse_call_probe(parse, properties) or parse.maybe(COMMA):
            _parse_successor_probabilities(parse, name, block)

    parse.expect(RBRACKET)
    if parse.token is PIPE:
        raise parse.fail("no '|' after x86 properties; they end with ']'")
    return properties


def finish_operation(parse: Parser, operation: Operation) -> None:
    """Re-tie the operands the opcode says are tied, and mark the results
    it writes early.

    `tied_to` is not printed, but it is not lost either: it comes from the
    opcode's own `WriteRegister` spec, which is where `add_reg_res_direct()`
    takes it from when isel builds the operation in the first place. So does
    an early clobber the opcode has, whether the text says it or not.
    """
    name = operation.name
    if not name.has_trait(MI_OPERATION):
        generic_parse.finish_operation(parse, operation)
        return
    assert isinstance(name, MIOperationName)
    constraints = operand_constraints(operation)
    results = operation.results
    if name in INLINE_ASM:
        _finish_inline_asm(parse, operation)
        return
    for spec in name.operands_results:
        if not isinstance(spec, WriteRegister):
            continue
        if spec.early_clobber and spec.result_index < len(results):
            early = results[spec.result_index].type
            if isinstance(early, (FixedRegisterResult, RegisterClassResult)):
                early.early_clobber = True
        if spec.tied_to is None:
            continue
        if spec.result_index >= len(results) or spec.tied_to >= len(constraints):
            raise parse.fail(
                f"{format_operation_name(name)}: too few operands for its tied result"
            )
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
            raise parse.fail(
                f"{format_operation_name(name)}: a tied operand needs a register class"
            )
        operand_constraint.tied_to = spec.result_index
        result_constraint.tied_to = spec.tied_to


def _finish_inline_asm(parse: Parser, operation: Operation) -> None:
    """Re-tie the ties the properties list, and give each register operand
    of the template the class its constraint has, for the verifier."""
    properties = operation.properties
    assert isinstance(properties, InlineAsmProperties)
    constraints = operand_constraints(operation)
    for operand, result in properties.asm.ties:
        if operand >= len(constraints) or result >= len(operation.results):
            raise parse.fail("INLINEASM ties a missing operand or result")
        operand_constraint = constraints[operand]
        result_constraint = operation.results[result].type
        if (
            isinstance(operand_constraint, FixedRegisterOperand)
            and isinstance(result_constraint, FixedRegisterResult)
            and result_constraint.early_clobber
            and operand_constraint.expected_register is result_constraint.register
        ):
            result_constraint.tied_to = operand
            continue
        if not isinstance(operand_constraint, RegisterClassOperand) or not isinstance(
            result_constraint, RegisterClassResult
        ):
            raise parse.fail("INLINEASM: a tied operand needs a register class")
        operand_constraint.tied_to = result
        result_constraint.tied_to = operand
    entries = []
    for entry in properties.asm.entries:
        if entry.kind in (AsmOperandKind.OPERAND, AsmOperandKind.RESULT):
            binding = entry.constraint(operation)
            if isinstance(binding, RegisterClassOperand):
                entry = replace(entry, register_class=binding.register_class)
            if (
                entry.spelling is not None
                and binding is not None
                and (
                    not uses_gpr(binding)
                    or binding.subregister_index
                    in (entry.spelling, X86SubReg.sub_8bit_hi)
                )
            ):
                entry = replace(entry, spelling=None)
        entries.append(entry)
    properties.asm.entries = tuple(entries)


def parse_context() -> ParseContext:
    return ParseContext(
        lookup_operation_name=lookup_operation_name,
        parse_constraint=parse_constraint,
        parse_properties=parse_properties,
        parse_data=generic_parse.parse_data,
        parse_llvm=generic_parse.parse_llvm,
        finish_operation=finish_operation,
        lookup_register=lookup_register,
        dialect=X86_DIALECT,
        dialect_operations=_DIALECT_OPERATIONS,
    )


def parse_mir(fp: TextIO) -> MIModule:
    """The module of a MIR file. Raises `ParseError` on bad input."""
    module = parse_file(parse_context(), fp)
    for function in module.functions:
        # Keep the ordinary parser independent of instruction selection.
        from .parsed_mir import complete_parsed_function  # noqa: PLC0415

        complete_parsed_function(function)
    return module
