from __future__ import annotations

from dataclasses import dataclass
from typing import Any


@dataclass(frozen=True, slots=True)
class Token:
    value: Any = None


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

dotdotdot = make_token("...")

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
        return f"{self.value}:"


class LabelID(Token):
    def __init__(self, label_id: int) -> None:
        super().__init__(value=label_id)

    def __repr__(self) -> str:
        return f"{self.value}:"


class ValueName(Token):
    def __init__(self, name: str) -> None:
        super().__init__(value=name)

    def __repr__(self) -> str:
        return f"%{self.value}"


class ValueID(Token):
    def __init__(self, var_id: int) -> None:
        super().__init__(value=var_id)

    def __repr__(self) -> str:
        return f"%{self.value}"


class INumber(Token):
    def __init__(self, bits: int) -> None:
        super().__init__(value=bits)

    def __repr__(self) -> str:
        return f"i{self.value:d}"


class StringLiteral(Token):
    def __init__(self, value: bytes) -> None:
        super().__init__(value=value)

    def __repr__(self) -> str:
        value = self.value
        escaped1 = bytearray()
        for c in value:
            if c < 20 or c >= 128:
                escaped1 += f"\\{c:02X}".encode("ascii")
            elif c == "92":
                escaped1 += b"\\\\"
            elif c == 34:
                escaped1 += b"\\22"
            else:
                escaped1.append(c)

        return f'"{escaped1.decode()}"'
