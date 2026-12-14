"""The DIE tree the builder makes and the writer encodes.

A `Die` is a tag, its attributes in order, and its children. An attribute
value says what it is, not how it is encoded; the writer picks the form:

    unit = Die(TAG["compile_unit"])
    unit.add(AT["name"], String(b"a.c"))
    int_type = unit.child(TAG["base_type"])
    int_type.add(AT["byte_size"], Constant(4))
    variable.add(AT["type"], Reference(int_type))

- `Constant`: an integer, data1 to data8 by size, or `udata`/`sdata` when
  the attribute asks for one (`form`); at most 64 bits wide;
- `Block`: bytes (`block1`), such as an integer of more than 64 bits;
- `String`: bytes in `.debug_str`;
- `Flag`: present;
- `Reference`: another DIE of the same unit (`ref4`);
- `Address`: an assembly expression of a code or data address (`addr`);
- `Length`: the difference of two labels, as `high_pc` (`data4`);
- `SectionOffset`: a label in another debug section (`sec_offset`);
- `Expression`: a DWARF expression, bytes and operations on addresses
  (`exprloc`).

With split DWARF the writer turns strings and addresses into indexes of
`.debug_str_offsets.dwo` and `.debug_addr` (emit.py); the tree is the same.
"""

from __future__ import annotations

from dataclasses import dataclass, field


@dataclass(slots=True, frozen=True)
class Constant:
    value: int
    # A form name from dwarf.FORM ("udata", "sdata", "data1", ...) when the
    # attribute needs that one; None picks the smallest fixed size.
    form: str | None = None


@dataclass(slots=True, frozen=True)
class Block:
    """At most 255 bytes, an integer's in the target's byte order."""

    value: bytes


@dataclass(slots=True, frozen=True)
class String:
    value: bytes


@dataclass(slots=True, frozen=True)
class Flag:
    pass


@dataclass(slots=True, frozen=True)
class Address:
    """The address of `symbol`, an assembly expression such as `f` or
    `.Lfunc_begin0`."""

    symbol: str


@dataclass(slots=True, frozen=True)
class Length:
    """`end - begin`, two labels of one section."""

    end: str
    begin: str


@dataclass(slots=True, frozen=True)
class SectionOffset:
    """The offset of `label` in its debug section."""

    label: str


@dataclass(slots=True, frozen=True)
class Expression:
    """A DWARF expression: bytes, and the operations whose operand the
    assembler fills in."""

    parts: tuple[bytes | AddressOperation | ConstantOperation, ...]


@dataclass(slots=True, frozen=True)
class AddressOperation:
    """`DW_OP_addr symbol`; with split DWARF `DW_OP_addrx`
    (`DW_OP_GNU_addr_index` in version 4) of its `.debug_addr` entry."""

    symbol: str


@dataclass(slots=True, frozen=True)
class ConstantOperation:
    """`DW_OP_const8u` of an address-sized value the assembler fills in,
    such as `.quad x@DTPOFF` (`directive`); with split DWARF
    `DW_OP_GNU_const_index` of its `.debug_addr` entry, as llc writes."""

    directive: str


@dataclass(slots=True, eq=False)
class Reference:
    die: Die


Value = (
    Constant
    | Block
    | String
    | Flag
    | Address
    | Length
    | SectionOffset
    | Expression
    | Reference
)


@dataclass(slots=True, eq=False, repr=False)
class Die:
    tag: int
    attributes: list[tuple[int, Value]] = field(default_factory=list)
    children: list[Die] = field(default_factory=list)
    parent: Die | None = None
    # The offset from the unit's start, which the writer sets.
    offset: int = -1

    def __repr__(self) -> str:
        return f"Die(tag=0x{self.tag:x}, {len(self.attributes)} attributes)"

    def add(self, attribute: int, value: Value) -> None:
        self.attributes.append((attribute, value))

    def child(self, tag: int) -> Die:
        die = Die(tag, parent=self)
        self.children.append(die)
        return die

    def get(self, attribute: int) -> Value | None:
        for name, value in self.attributes:
            if name == attribute:
                return value
        return None
