"""Read generic and integer AArch64 MIR using the file's dialect aliases."""

from __future__ import annotations

from typing import TextIO

from ir.ir import TERMINATOR, Block, Operation, OperationName, Type
from isel import generic_parse
from mir.arbitrary import ARBITRARY, ARBITRARY_STATE, ArbitraryProperties
from mir.infinite_loops import LOOP_INFINITE
from mir.mifunction import set_successor_probabilities
from mir.mimodule import MIModule
from mir.mioperation import (
    FixedRegisterOperand,
    FixedRegisterResult,
    MIOperationName,
    RegisterClassOperand,
    RegisterClassResult,
    WriteRegister,
    operand_constraints,
)
from mir.mistack import FRAME_SETUP
from mir.mistate import STATE_JOIN, type_state
from mir.registers import Register, RegisterClass
from mir.returns_twice import ABNORMAL_DISPATCH
from mir.symbol import SymbolName
from mir_parse.parse import ParseContext, Parser, parse_file
from mir_parse.scan import (
    AT,
    COMMA,
    GREATER,
    LBRACKET,
    LESS,
    LPAREN,
    RBRACKET,
    RPAREN,
    QuotedName,
)

from .calls import (
    BL,
    BL_INVOKE,
    BLR,
    BLR_INVOKE,
    BRK,
    READ_FPCR,
    TRAP,
    UNREACHABLE,
    CallProperties,
    TCRETURNdi,
    TCRETURNri,
)
from .dialect import AARCH64_DIALECT
from .gen import instructions, registers
from .inline_asm import (
    INLINEASM,
    INLINEASM_BR,
    AsmProperties,
    Bindings,
    parse_binding,
    restore_ties,
)
from .instruction_lists import (
    FP_SLOT_BYTES,
    GUARD_LENGTHS,
    INLINE_ASM,
    STACK_ACCESSES,
    STACK_LOADS,
    STACK_STORES,
    TLS_LENGTHS,
)
from .isel.jump_tables import JUMP_TABLE_DESTS, JumpTableDestProperties
from .moves import MOVaddr, MOVi32imm, MOVi64imm
from .operands import (
    ImmediateOperand,
    LogicalImmediateOperand,
    LowOperand,
    MemoryProperties,
    PageOperand,
    PageReference,
    ShiftOperand,
)
from .stack import (
    LIFETIME_END,
    LIFETIME_START,
    READ_FP,
    READ_LR,
    READ_SP,
    STACK_ADDRESS,
    WRITE_SP,
    StackProperties,
)

_REGISTERS = {
    v.name.lower(): v for v in vars(registers).values() if isinstance(v, Register)
}
_CLASSES = {
    v.name.lower(): v for v in vars(registers).values() if isinstance(v, RegisterClass)
}
_OPERATIONS = {
    v.name: v for v in vars(instructions).values() if isinstance(v, MIOperationName)
}


def parse_constraint(parse: Parser, for_result: bool) -> Type:
    generic = generic_parse.parse_value_type(parse)
    if generic is not None:
        if not for_result:
            raise parse.fail("operand annotations must be machine constraints")
        return generic
    if parse.maybe_name("state"):
        return type_state
    spelling = parse.expect_name("a register or register class")
    alias, _, member = spelling.partition(".")
    if parse.dialect_imports.get(alias) != AARCH64_DIALECT.name:
        raise parse.fail(f"expected an imported AArch64 dialect in '{spelling}'")
    sub = None
    early_clobber = False
    # `<sub_32>`, then for a result `<early_clobber>`, as the printer
    # writes them.
    while parse.maybe(LESS):
        name = parse.expect_name("a subregister index")
        if for_result and name == "early_clobber" and not early_clobber:
            early_clobber = True
        elif sub is None and not early_clobber:
            sub = registers.AArch64SubReg.__members__.get(name)
            if sub is None:
                raise parse.fail(f"unknown subregister index '{name}'")
        else:
            raise parse.fail(f"unexpected '{name}' in a register constraint")
        parse.expect(GREATER)
    reg = _REGISTERS.get(member)
    if reg is not None:
        if for_result:
            return FixedRegisterResult(reg, sub, early_clobber=early_clobber)
        return FixedRegisterOperand(reg, sub)
    cls = _CLASSES.get(member)
    if cls is None:
        raise parse.fail(f"unknown AArch64 register or class '{spelling}'")
    if not for_result:
        operand = RegisterClassOperand(cls)
        operand.subregister_index = sub
        return operand
    result = RegisterClassResult(cls, early_clobber=early_clobber)
    result.subregister_index = sub
    if parse.maybe(LBRACKET):
        assigned = parse.parse_register(sigil=False)
        if assigned not in cls:
            raise parse.fail(f"register '{assigned.name}' is not in class '{spelling}'")
        result._register = assigned
        parse.expect(RBRACKET)
    return result


def _resolve_slot(
    parse: Parser, props: StackProperties, key: str, name: OperationName
) -> None:
    slot = parse.stack_object_named(key)
    width = FP_SLOT_BYTES.get(name)
    sizes = (width,) if width else (1, 2, 4, 8)
    if slot is None or (name in STACK_ACCESSES and slot.size_bytes not in sizes):
        raise parse.fail(f"invalid stack slot {key}")
    props.slot = slot


def parse_properties(parse: Parser, name: OperationName, block: Block) -> object:
    if name is ARBITRARY and parse.maybe(LBRACKET):
        cls = parse_constraint(parse, False)
        if not isinstance(cls, RegisterClassOperand):
            raise parse.fail("expected a register class for g.arbitrary")
        parse.expect(RBRACKET)
        return ArbitraryProperties(cls.register_class)
    if name.namespace != AARCH64_DIALECT.name:
        return generic_parse.parse_properties(parse, name, block)
    assert isinstance(name, MIOperationName)
    if name in INLINE_ASM:
        parse.expect(LBRACKET)
        template = parse.expect_name("the inline asm template")
        parse.expect(COMMA)
        units = parse.expect_number("the clobbered register units")
        entries = []
        while parse.maybe(COMMA):
            if name is INLINEASM_BR and not isinstance(parse.token, QuotedName):
                set_successor_probabilities(block, *parse.probabilities_property())
                break
            try:
                entries.append(
                    parse_binding(parse.expect_name("an inline asm operand"))
                )
            except ValueError as e:
                raise parse.fail(str(e)) from e
        parse.expect(RBRACKET)
        return AsmProperties(template, Bindings(tuple(entries)), units)
    if name in (BL, BL_INVOKE, TCRETURNdi):
        parse.expect(LBRACKET)
        private = parse.maybe_name("private")
        parse.expect(AT)
        symbol = SymbolName(parse.expect_name("a function symbol"))
        if name is BL_INVOKE and parse.maybe(COMMA):
            set_successor_probabilities(block, *parse.probabilities_property())
        parse.expect(RBRACKET)
        return CallProperties(symbol, private)
    if name.properties_type is StackProperties:
        parse.expect(LBRACKET)
        key = parse.expect_name("stack slot")
        props = StackProperties()
        if name is STACK_ADDRESS and parse.maybe(COMMA):
            props.displacement = parse.expect_number("a displacement")
        parse.expect(RBRACKET)
        parse.defer(
            lambda: _resolve_slot(
                parse,
                props,
                key,
                name,
            )
        )
        return props
    if name.properties_type is JumpTableDestProperties:
        return _jump_table_dest(parse)
    values: dict[str, int | PageReference] = {}
    for spec in name.operands_results:
        if isinstance(
            spec, (ImmediateOperand, LogicalImmediateOperand, ShiftOperand, PageOperand)
        ):
            assert spec.name is not None
            parse.expect(COMMA if values else LBRACKET)
            if isinstance(spec, (PageOperand, LowOperand)):
                got = parse.maybe_name("got")
                private = not got and parse.maybe_name("private")
                if got or private or parse.token is AT or isinstance(spec, PageOperand):
                    if got and name not in (instructions.I_ADRP, instructions.I_LDRXui):
                        raise parse.fail(f"{name.name}: expected a direct page offset")
                    parse.expect(AT)
                    symbol = SymbolName(parse.expect_name("a symbol"))
                    addend = 0
                    if parse.maybe_name("plus"):
                        addend = parse.expect_number("page addend")
                        if got or name in TLS_LENGTHS or not 0 < addend < 1 << 20:
                            raise parse.fail(f"{name.name}: invalid page addend")
                    values[spec.name] = PageReference(symbol, got, private, addend)
                    continue
            value = parse.expect_number(spec.name)
            if not spec.accepts(value):
                raise parse.fail(f"{name.name}: invalid {spec.name} {value}")
            if (
                spec.name == "shift"
                and value
                and isinstance(values.get("imm"), PageReference)
            ):
                raise parse.fail(f"{name.name}: cannot shift a page offset")
            values[spec.name] = value
    if name.has_trait(TERMINATOR) and (
        parse.maybe(COMMA) if values else parse.maybe(LBRACKET)
    ):
        set_successor_probabilities(block, *parse.probabilities_property())
        parse.expect(RBRACKET)
        return name.properties_type(**values)
    if values:
        if issubclass(name.properties_type, MemoryProperties):
            while parse.maybe(COMMA):
                if parse.maybe_name("align") and "align" not in values:
                    n = parse.expect_number("alignment")
                    if n <= 0 or n & (n - 1):
                        raise parse.fail("expected a power-of-two alignment")
                    values["align"] = n
                elif parse.maybe_name("volatile") and "volatile" not in values:
                    values["volatile"] = True
                else:
                    raise parse.fail("expected alignment or volatile")
        parse.expect(RBRACKET)
    return name.properties_type(**values)


def _jump_table_dest(parse: Parser) -> JumpTableDestProperties:
    """`[jt(N)]`, the table resolved once the function's `jump_tables` is
    read."""
    parse.expect(LBRACKET)
    if parse.expect_name("jt") != "jt":
        raise parse.fail("expected jt(N)")
    parse.expect(LPAREN)
    number = parse.expect_number("a jump-table ID")
    parse.expect(RPAREN)
    parse.expect(RBRACKET)
    props = JumpTableDestProperties()
    parse.defer(lambda: _resolve_table(parse, props, number))
    return props


def _resolve_table(parse: Parser, props: JumpTableDestProperties, number: int) -> None:
    if number not in parse.jump_tables:
        raise parse.fail(f"unknown jump table {number}")
    props.table.table = parse.jump_tables[number]


def finish_operation(parse: Parser, op: Operation) -> None:
    """Recover ties such as MOVK's from the opcode, in both directions."""
    name = op.name
    if name.namespace != AARCH64_DIALECT.name:
        generic_parse.finish_operation(parse, op)
        return
    assert isinstance(name, MIOperationName)
    if name in INLINE_ASM:
        try:
            restore_ties(op)
        except ValueError as e:
            raise parse.fail(str(e)) from e
        return
    for spec in name.operands_results:
        if not isinstance(spec, WriteRegister) or spec.tied_to is None:
            continue
        constraints = operand_constraints(op)
        if spec.tied_to >= len(constraints) or spec.result_index >= len(op.results):
            raise parse.fail(f"{name.name}: missing tied operand or result")
        src = constraints[spec.tied_to]
        dst = op.results[spec.result_index].type
        if (
            isinstance(src, FixedRegisterOperand)
            and isinstance(dst, FixedRegisterResult)
            and src.expected_register is dst.register
        ):
            # A write-back result is the base itself.
            dst.tied_to = spec.tied_to
            continue
        if not isinstance(src, RegisterClassOperand) or not isinstance(
            dst, RegisterClassResult
        ):
            raise parse.fail(f"{name.name}: a tied operand needs a register class")
        src.tied_to = spec.result_index
        dst.tied_to = spec.tied_to


def parse_context() -> ParseContext:
    return ParseContext(
        dialect=AARCH64_DIALECT,
        dialect_operations={
            "generic": {
                **generic_parse.OPERATIONS,
                STATE_JOIN.name: STATE_JOIN,
                ABNORMAL_DISPATCH.name: ABNORMAL_DISPATCH,
                LOOP_INFINITE.name: LOOP_INFINITE,
                FRAME_SETUP.name: FRAME_SETUP,
                ARBITRARY.name: ARBITRARY,
                ARBITRARY_STATE.name: ARBITRARY_STATE,
            },
            "aarch64": {
                **_OPERATIONS,
                **{name.name: name for name in GUARD_LENGTHS},
                **{name.name: name for name in TLS_LENGTHS},
                INLINEASM.name: INLINEASM,
                INLINEASM_BR.name: INLINEASM_BR,
                BL.name: BL,
                BL_INVOKE.name: BL_INVOKE,
                BLR_INVOKE.name: BLR_INVOKE,
                UNREACHABLE.name: UNREACHABLE,
                TRAP.name: TRAP,
                BRK.name: BRK,
                READ_FPCR.name: READ_FPCR,
                BLR.name: BLR,
                TCRETURNdi.name: TCRETURNdi,
                TCRETURNri.name: TCRETURNri,
                **{name.name: name for name in (*STACK_LOADS, *STACK_STORES)},
                MOVaddr.name: MOVaddr,
                MOVi32imm.name: MOVi32imm,
                MOVi64imm.name: MOVi64imm,
                READ_FP.name: READ_FP,
                READ_LR.name: READ_LR,
                READ_SP.name: READ_SP,
                WRITE_SP.name: WRITE_SP,
                STACK_ADDRESS.name: STACK_ADDRESS,
                LIFETIME_START.name: LIFETIME_START,
                LIFETIME_END.name: LIFETIME_END,
                **{name.name: name for name in JUMP_TABLE_DESTS},
            },
        },
        parse_constraint=parse_constraint,
        lookup_register=_REGISTERS.get,
        parse_properties=parse_properties,
        finish_operation=finish_operation,
        parse_data=generic_parse.parse_data,
        parse_llvm=generic_parse.parse_llvm,
    )


def parse_mir(fp: TextIO) -> MIModule:
    return parse_file(parse_context(), fp)
