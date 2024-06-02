from __future__ import annotations

from identifiers import (
    id_appending,
    id_available_externally,
    id_common,
    id_define,
    id_double,
    id_extern_weak,
    id_external,
    id_float,
    id_internal,
    id_linkonce,
    id_linkonce_odr,
    id_private,
    id_ptr,
    id_ret,
    id_void,
    id_weak,
    id_weak_odr,
)
from ir.basic_block import BasicBlock
from ir.function import Argument, Function
from ir.instruction import Instruction
from ir.linkage import Linkage
from ir.module import Module
from ir.types import (
    FunctionType,
    PointerType,
    Type,
    make_basic_type,
    typ_double,
    typ_float,
    typ_void,
)
from scanner import Scanner
from tokens import (
    Symbol,
    Token,
    ValueName,
    comma,
    eos,
    error,
    lbrace,
    lcurly,
    rbrace,
    rcurly,
)

BASIC_TYPES = {
    id_float: typ_float,
    id_double: typ_double,
    id_void: typ_void,
    id_ptr: PointerType(),
}

LINKAGE_KINDS = {
    id_private: Linkage.PRIVATE,
    id_internal: Linkage.INTERNAL,
    id_weak: Linkage.WEAK_ANY,
    id_weak_odr: Linkage.WEAK_ODR,
    id_linkonce: Linkage.LINKONCE,
    id_linkonce_odr: Linkage.LINKONCE_ODR,
    id_available_externally: Linkage.AVAILABLE_EXTERNALLY,
    id_appending: Linkage.APPENDING,
    id_common: Linkage.COMMON,
    id_extern_weak: Linkage.EXTERNAL_WEAK,
    id_external: Linkage.EXTERNAL,
}

typ_invalid = make_basic_type("invalid type")
symbol_invalid = "invalid symbol"


class Parser:
    def __init__(self, scanner: Scanner, module: Module) -> None:
        self._scanner = scanner
        self._t = None
        self._module = module
        self._error = None
        self._values = {}

    def _error(self, message: str) -> None:
        if self._error is None:
            self._error = []
        self._error.append(message)

    def _next(self) -> None:
        self._t = self._scanner.next()

    def _eat(self, token: Token) -> None:
        assert self._t is token
        self._next()

    def _eat_cls(self, cls: type[Token]) -> None:
        assert self._t.__class__ is cls
        self._next()

    def _expect(self, token: Token) -> Token | None:
        t = self._t
        if t is not token:
            self._error(f"Expected {token}, got {t}")
            return None
        result = t
        self._next()
        return result

    def _expect_cls(self, cls: type[Token]) -> Token | None:
        t = self._t
        if t.__class__ is not cls:
            self._error(f"Expected {cls.__name__}, got {t}")
            return None
        result = t
        self._next()
        return result

    def _maybe_eat(self, token: Token) -> bool:
        if self._t is token:
            self._next()
            return True
        return False

    def _maybe_eat_cls(self, cls: type[Token]) -> bool:
        if self._t.__class__ is cls:
            self._next()
            return True
        return False

    def _error_on_eos(self) -> bool:
        if self._t is eos:
            self._error("Unexpected end of stream")
            return True
        return False

    def _maybe_parse_linkage(self) -> Linkage | None:
        if linkage := LINKAGE_KINDS.get(self._t):
            self._next()
            return linkage
        return None

    def _parse_type(self) -> Type:
        t = self._t
        ir_type = BASIC_TYPES.get(t)
        if ir_type is None:
            self._error(f"Expected type, got {t}")
            return typ_invalid

        self._next()
        # TODO type modifiers?
        return ir_type

    def _parse_symbol(self) -> str:
        t = self._expect_cls(Symbol)
        if t is None:
            return symbol_invalid
        return t.value

    def _maybe_parse_value_name(self) -> str | None:
        if (t := self._maybe_eat_cls(ValueName)) is not None:
            return t.value
        return None

    def _parse_formal_arguments(self) -> list[Argument]:
        if self._expect(lbrace) is None:
            return None
        if self._maybe_eat(rbrace):
            return None

        arguments: list[Argument] = []
        number = 0
        while True:
            if self._error_on_eos():
                break
            argument_type = self._parse_type()
            # TODO parse extra attributes
            name = self._maybe_parse_value_name()

            argument = Argument(type=argument_type, number=number)
            argument.name = name
            number += 1
            arguments.append(argument)

            if self._maybe_eat(rbrace):
                break
            self._expect(comma)
        return arguments

    def _parse_function_header(self, define: bool) -> Function:
        # TODO incomplete
        linkage = self._maybe_parse_linkage()
        if linkage is None:
            linkage = Linkage.EXTERNAL
        return_type = self._parse_type()

        name = self._parse_symbol()
        arguments = self._parse_formal_arguments()

        argument_types = [argument.type for argument in arguments]
        function_type = FunctionType(
            return_type,
            parameter_types=argument_types,
            variable_arguments=False,
        )
        function = Function(function_type, name, arguments)
        for argument in arguments:
            argument.parent = function
        return function

    def _parse_instruction(self) -> Instruction:
        t = self._t
        if t is id_ret:
            pass

    def _parse_function_body(
        self, arguments: list[Argument]
    ) -> list[BasicBlock]:
        if not self._expect(lcurly):
            return []

        assert len(self._values) == 0
        for argument in arguments:
            name = argument.name
            if name is not None:
                self._values[name] = argument

        while True:
            if self._maybe_eat(rcurly):
                break

    def _parse_define(self) -> Function:
        self._eat(id_define)

        function = self._parse_function_header()
        self._parse_function_body(function)
        return function

    def parse(self) -> list[Function]:
        functions: list[Function] = []
        while True:
            t = self._t
            if t is id_define:
                function = self._parse_define(self)
                functions.append(function)
            elif t is eos:
                break
            elif t is error:
                assert self._error
                break
        return functions
