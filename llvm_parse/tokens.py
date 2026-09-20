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

exclaim = make_token("!")

dotdotdot = make_token("...")

eos = make_token("end of stream")
error = make_token("error")


class IntegerLiteral(Token):
    def __init__(self, value: int) -> None:
        super().__init__(value=value)

    def __repr__(self) -> str:
        return str(self.value)


class FloatLiteral(Token):
    """A floating point literal whose value depends on the type it is read
    as: decimal, C style hexadecimal, `inf`, `qnan` or `nan(0x...)`."""

    def __init__(self, text: str) -> None:
        super().__init__(value=text)

    def __repr__(self) -> str:
        return str(self.value)


class HexDoubleLiteral(Token):
    """`0x` and the 64 bits of a double, which is how `half`, `bfloat`, `float`
    and `double` constants are all spelled."""

    def __init__(self, bits: int) -> None:
        super().__init__(value=bits)

    def __repr__(self) -> str:
        return f"0x{self.value:016X}"


class FloatBitsLiteral(Token):
    """The bits of a floating point value in its own format: `0xK`, `0xL`,
    `0xM`, `0xH`, `0xR` or `f0x`. The value is `(prefix, bits, number of bits)`.
    """

    def __init__(self, prefix: str, bits: int, num_bits: int) -> None:
        super().__init__(value=(prefix, bits, num_bits))

    def __repr__(self) -> str:
        prefix, bits, num_bits = self.value
        if prefix in ("0xL", "0xM"):
            # These spell the low 64 bits first.
            return f"{prefix}{bits & ((1 << 64) - 1):016X}{bits >> 64:016X}"
        return f"{prefix}{bits:0{num_bits // 4}X}"


class Identifier(Token):
    """A word that is no keyword. Only metadata has a use for these."""

    def __init__(self, name: str) -> None:
        super().__init__(value=name)

    def __repr__(self) -> str:
        return str(self.value)


class Symbol(Token):
    def __init__(self, name: str) -> None:
        super().__init__(value=name)

    def __repr__(self) -> str:
        return f"@{self.value}"


class SymbolID(Token):
    def __init__(self, symbol_id: int) -> None:
        super().__init__(value=symbol_id)

    def __repr__(self) -> str:
        return f"@{self.value}"


class ComdatName(Token):
    def __init__(self, name: str) -> None:
        super().__init__(value=name)

    def __repr__(self) -> str:
        return f"${self.value}"


class AttrGroupID(Token):
    def __init__(self, group_id: int) -> None:
        super().__init__(value=group_id)

    def __repr__(self) -> str:
        return f"#{self.value}"


class DbgRecordName(Token):
    """`#dbg_value` and its like: a debug record in a function body."""

    def __init__(self, name: str) -> None:
        super().__init__(value=name)

    def __repr__(self) -> str:
        return f"#{self.value}"


class SummaryID(Token):
    """`^0`: an entry of the ThinLTO module summary."""

    def __init__(self, summary_id: int) -> None:
        super().__init__(value=summary_id)

    def __repr__(self) -> str:
        return f"^{self.value}"


class MetadataName(Token):
    def __init__(self, name: str) -> None:
        super().__init__(value=name)

    def __repr__(self) -> str:
        return f"!{self.value}"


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


class BNumber(Token):
    def __init__(self, bits: int) -> None:
        super().__init__(value=bits)

    def __repr__(self) -> str:
        return f"b{self.value:d}"


class StringLiteral(Token):
    def __init__(self, value: bytes) -> None:
        super().__init__(value=value)

    def __repr__(self) -> str:
        value = self.value
        escaped1 = bytearray()
        for c in value:
            if c < 20 or c >= 128:
                escaped1 += f"\\{c:02X}".encode("ascii")
            elif c == 92:
                escaped1 += b"\\\\"
            elif c == 34:
                escaped1 += b"\\22"
            else:
                escaped1.append(c)

        return f'"{escaped1.decode()}"'
