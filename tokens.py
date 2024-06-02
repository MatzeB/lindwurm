from dataclasses import dataclass
from typing import Any


@dataclass(frozen=True, slots=True)
class Token:
    value: Any = None

    def __eq__(self, other):
        if not isinstance(other, Token):
            return NotImplemented
        return self.__class__ is other.__class__ and self.value == other.value

    def __hash__(self):
        return hash(self.__class__) ^ hash(self.value)


class SimpleToken(Token):
    def __init__(self, name: str):
        super().__init__(value=name)

    def __repr__(self):
        return self.value


def make_token(name: str):
    token_type = type(name, (SimpleToken,), {})
    token = token_type(name=name)
    return token


lcurly = make_token("{")
rcurly = make_token("}")
lparen = make_token("(")
rparen = make_token(")")
lbracket = make_token("[")
rbracket = make_token("]")

eos = make_token("end of stream")
error = make_token("error")


class IntegerLiteral(Token):
    def __init__(self, value: int):
        super().__init__(value=value)

    def __repr__(self):
        return str(self.value)


class Symbol(Token):
    def __init__(self, name: str):
        super().__init__(value=name)

    def __repr__(self):
        return f"@{self.value}"


class IntType(Token):
    def __init__(self, bits: int):
        super().__init__(value=bits)

    def __repr__(self):
        return f"i{self.value:d}"
