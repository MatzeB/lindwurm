#!/usr/bin/env python3
from __future__ import annotations

import sys
from typing import TextIO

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
from ir.instruction import Instruction, Return
from ir.linkage import Linkage
from ir.types import (
    FunctionType,
    IntegerType,
    PointerType,
    Type,
    make_basic_type,
    typ_double,
    typ_float,
    typ_void,
)
from ir.values import IntegerConstant, Value
from scanner import Scanner
from tokens import (
    IntegerLiteral,
    INumber,
    Symbol,
    Token,
    ValueName,
    comma,
    eos,
    error,
    lcurly,
    lparen,
    rcurly,
    rparen,
)

BASIC_TYPES = {
    id_float: typ_float,
    id_double: typ_double,
    id_void: typ_void,
    id_ptr: PointerType(address_space_id=0),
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

invalid_type = make_basic_type("invalid type")
invalid_symbol = "invalid symbol"
invalid_value = Value(type=invalid_type)


class Parser:
    _scanne: Scanner
    _t: Token
    _errors: list[str]
    _values: dict[str, Value]

    def __init__(self, scanner: Scanner) -> None:
        self._scanner = scanner
        self._t = error
        self._errors = []
        self._values = {}

    def begin(self) -> None:
        self._next()

    def _error(self, message: str) -> None:
        sys.stderr.write(f"{message}\n")
        self._errors.append(message)

    def _next(self) -> None:
        self._t = self._scanner.scan()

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

    def _maybe_eat(self, token: Token) -> Token | None:
        t = self._t
        if t is token:
            self._next()
            return t
        return None

    def _maybe_eat_cls(self, cls: type[Token]) -> Token | None:
        t = self._t
        if t.__class__ is cls:
            self._next()
            return t
        return None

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
        if ir_type is not None:
            self._next()
        elif t.__class__ is INumber:
            ir_type = IntegerType(bits=t.value)
            self._next()
        else:
            self._error(f"Expected type, got {t}")
            return invalid_type

        # TODO type modifiers?
        return ir_type

    def _parse_symbol(self) -> str:
        t = self._expect_cls(Symbol)
        if t is None:
            return invalid_symbol
        return str(t.value)

    def _maybe_parse_value_name(self) -> str | None:
        if (t := self._maybe_eat_cls(ValueName)) is not None:
            return str(t.value)
        return None

    def _parse_formal_arguments(self) -> list[Argument]:
        if self._expect(lparen) is None:
            return []
        if self._maybe_eat(rparen) is not None:
            return []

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

            if self._maybe_eat(rparen) is not None:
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
        function = Function(type=function_type, name=name, arguments=arguments)
        for argument in arguments:
            argument.parent = function
        return function

    def _parse_value(self) -> Value:
        value_type = self._parse_type()
        t = self._t
        cls = t.__class__
        if cls is IntegerLiteral:
            self._next()
            return IntegerConstant(type=value_type, value=t.value)
        self._error(f"Expected value, got {t}")
        self._next()
        return invalid_value

    def _parse_ret(self) -> Return:
        self._eat(id_ret)
        if self._maybe_eat(id_void) is None:
            value: Value | None = self._parse_value()
        else:
            value = None
        return Return(value=value)

    def _parse_instruction(self) -> Instruction | None:
        t = self._t
        if t is id_ret:
            return self._parse_ret()
        self._error(f"Expected instruction, got {t}")
        self._next()
        return None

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

        basic_blocks: list[BasicBlock] = []
        current_block = None

        while True:
            instruction = self._parse_instruction()
            if instruction is None:
                if self._t is eos:
                    break
                continue
            if current_block is None:
                current_block = BasicBlock()
                basic_blocks.append(current_block)
            current_block.append(instruction)
            if self._maybe_eat(rcurly) is not None:
                break

        return basic_blocks

    def _parse_define(self) -> Function:
        self._eat(id_define)

        function = self._parse_function_header(define=True)
        basic_blocks = self._parse_function_body(function.arguments)
        function.basic_blocks = basic_blocks
        return function

    def parse(self) -> list[Function]:
        functions: list[Function] = []
        while True:
            t = self._t
            if t is id_define:
                function = self._parse_define()
                functions.append(function)
            elif t is eos:
                break
        return functions


def _main() -> None:
    argv = sys.argv
    if len(argv) == 2:
        inp: TextIO = open(argv[1], encoding="utf-8")  # noqa: SIM115
    else:
        inp = sys.stdin

    scanner = Scanner(inp)
    scanner.begin()
    parser = Parser(scanner)
    parser.begin()
    functions = parser.parse()
    print(functions)


if __name__ == "__main__":
    _main()
