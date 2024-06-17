from __future__ import annotations

from dataclasses import dataclass
from typing import Any


@dataclass(frozen=True, slots=True)
class Token:
    value: Any = None

    def __eq__(self, other: object) -> bool:
        if not isinstance(other, Token):
            return NotImplemented
        return self.__class__ is other.__class__ and self.value == other.value

    def __hash__(self) -> int:
        return hash(self.__class__) ^ hash(self.value)


class SimpleToken(Token):
    def __init__(self, name: str) -> None:
        super().__init__(value=name)

    def __repr__(self) -> str:
        return str(self.value)


def make_token(name: str) -> SimpleToken:
    token_type: type[SimpleToken] = type(name, (SimpleToken,), {})
    token = token_type(name=name)
    return token


lparen = make_token("(")
rparen = make_token(")")
star = make_token("*")
comma = make_token(",")
colon = make_token(":")
less = make_token("<")
equal = make_token("=")
greater = make_token(">")
lbracket = make_token("[")
rbracket = make_token("]")
lcurly = make_token("{")
bar = make_token("|")
rcurly = make_token("}")

eos = make_token("end of stream")
error = make_token("error")


class IntegerLiteral(Token):
    def __init__(self, value: int) -> None:
        super().__init__(value=value)

    def __repr__(self) -> str:
        return str(self.value)


class Symbol(Token):
    def __init__(self, name: str) -> None:
        super().__init__(value=name)

    def __repr__(self) -> str:
        return f"@{self.value}"


class Label(Token):
    def __init__(self, name: str) -> None:
        super().__init__(value=name)

    def __repr__(self) -> str:
        return f"label %{self.value}"


class ValueName(Token):
    def __init__(self, name: str) -> None:
        super().__init__(value=name)

    def __repr__(self) -> str:
        return f"%{self.value}"


class INumber(Token):
    def __init__(self, bits: int) -> None:
        super().__init__(value=bits)

    def __repr__(self) -> str:
        return f"i{self.value:d}"
