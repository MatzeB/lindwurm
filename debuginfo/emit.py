"""DIE trees to the assembler directives of the debug sections.

`write_units()` encodes the compile units: it picks a form for every
attribute value (die.py), shares abbreviations between DIEs with the same
tag, children flag and (attribute, form) list, computes every DIE's offset
so that a `DW_FORM_ref4` is a plain number, and writes `.debug_abbrev`,
`.debug_info`, `.debug_str` and the range lists, all through the target's
directives (target.py):

    write_units(out, [(unit_die, ranges)], version=5, target=target,
                line_label=".Lline_table_start0")

`ranges` is None for a unit whose `DW_AT_low_pc`/`DW_AT_high_pc` the
builder set, or the (begin, end) label pairs of its `DW_AT_ranges`.

`write_split_units()` writes split DWARF into the same assembly: each
`SplitUnit`'s skeleton into the sections above, with the address table
`.debug_addr` and version 5 string offsets in `.debug_str_offsets`, and its
full unit into `.debug_info.dwo`, `.debug_abbrev.dwo`,
`.debug_str.dwo` and `.debug_str_offsets.dwo`, where strings and addresses
are indexes and nothing needs a relocation (doc/debug_info.md, "Split
DWARF"):

    write_split_units(out, [SplitUnit(skeleton, unit, ranges)], version=5,
                      target=target)
"""

from __future__ import annotations

import hashlib
from collections.abc import Sequence
from dataclasses import dataclass, field
from io import StringIO
from typing import TextIO

from .die import (
    Address,
    AddressOperation,
    Block,
    Constant,
    ConstantOperation,
    Die,
    Expression,
    Flag,
    Length,
    Reference,
    SectionOffset,
    String,
    Value,
)
from .dwarf import AT, FORM, OP, RLE, TAG, UT
from .leb128 import sleb128, uleb128
from .target import DebugTarget

_FIXED = {"data1": 1, "data2": 2, "data4": 4, "data8": 8}
_DIRECTIVES = {1: ".byte", 2: ".short", 4: ".long", 8: ".quad"}


def _constant_form(value: Constant) -> str:
    # Assemblers reject or cut off wider LEB128 operands.
    if not -(1 << 63) <= value.value < (1 << 63 if value.form == "sdata" else 1 << 64):
        raise ValueError(f"debug info constant wider than 64 bits: {value}")
    if value.form is not None:
        return value.form
    if value.value < 0:
        return "sdata"
    for form, size in _FIXED.items():
        if value.value < 1 << (8 * size):
            return form
    return "udata"


def asm_string(data: bytes) -> str:
    """`data` as the quoted operand of `.asciz`."""
    out = ['"']
    for byte in data:
        if byte in (0x22, 0x5C):
            out.append("\\" + chr(byte))
        elif 0x20 <= byte < 0x7F:
            out.append(chr(byte))
        else:
            out.append(f"\\{byte:03o}")
    out.append('"')
    return "".join(out)


@dataclass(slots=True)
class _Abbreviation:
    code: int
    tag: int
    children: bool
    # (attribute, form, implicit constant or None)
    attributes: tuple[tuple[int, str, int | None], ...]


@dataclass(slots=True)
class _Writer:
    out: TextIO
    target: DebugTarget
    version: int
    # Writes the split unit: strings and addresses as indexes.
    split: bool = False
    # Version 5 skeletons also index strings, in a relocatable contribution.
    skeleton_string_indexes: bool = False
    abbreviations: dict[tuple[object, ...], _Abbreviation] = field(default_factory=dict)
    die_abbreviations: dict[Die, _Abbreviation] = field(default_factory=dict)
    # Labels in `.debug_str` and indexes in the current offsets contribution.
    strings: dict[bytes, str] = field(default_factory=dict)
    indexed_strings: dict[bytes, int] = field(default_factory=dict)
    # The `.debug_addr` entries (address directives) and their indexes,
    # shared with the skeleton's writer.
    addresses: dict[str, int] = field(default_factory=dict)

    def string_index(self, value: bytes) -> int:
        return self.indexed_strings.setdefault(value, len(self.indexed_strings))

    def address_index(self, directive: str) -> int:
        return self.addresses.setdefault(directive, len(self.addresses))

    def form(self, attribute: int, value: Value) -> str:
        if isinstance(value, Constant):
            return _constant_form(value)
        if isinstance(value, Block):
            assert len(value.value) < 1 << 8
            return "block1"
        if isinstance(value, String):
            if not (self.split or self.skeleton_string_indexes):
                return "strp"
            if self.version < 5:
                return "GNU_str_index"
            index = self.string_index(value.value)
            return (
                "strx1" if index < 1 << 8 else "strx2" if index < 1 << 16 else "strx4"
            )
        if isinstance(value, Flag):
            return "flag_present"
        if isinstance(value, Reference):
            return "ref4"
        if isinstance(value, Address):
            if not self.split:
                return "addr"
            return "addrx" if self.version >= 5 else "GNU_addr_index"
        if isinstance(value, Length):
            return "data4"
        if isinstance(value, SectionOffset):
            # A split unit's sections take no relocations.
            assert not self.split, AT.name(attribute)
            return "sec_offset"
        if isinstance(value, Expression):
            return "exprloc"
        raise AssertionError(value)

    def size(self, form: str, value: Value) -> int:
        if form in _FIXED:
            return _FIXED[form]
        if form == "udata":
            assert isinstance(value, Constant)
            return len(uleb128(value.value))
        if form == "sdata":
            assert isinstance(value, Constant)
            return len(sleb128(value.value))
        if form == "block1":
            assert isinstance(value, Block)
            return 1 + len(value.value)
        if form in ("strp", "ref4", "sec_offset", "strx4"):
            return 4
        if form == "strx1":
            return 1
        if form == "strx2":
            return 2
        if form == "GNU_str_index":
            assert isinstance(value, String)
            return len(uleb128(self.string_index(value.value)))
        if form in ("addrx", "GNU_addr_index"):
            assert isinstance(value, Address)
            return len(uleb128(self.address_index(self.target.address(value.symbol))))
        if form in ("flag_present", "implicit_const"):
            return 0
        if form == "addr":
            return self.target.address_size
        if form == "exprloc":
            assert isinstance(value, Expression)
            length = self.expression_size(value)
            return len(uleb128(length)) + length
        raise AssertionError(form)

    def operation(self, part: AddressOperation | ConstantOperation) -> tuple[int, str]:
        """The opcode of an operation whose operand the assembler fills in,
        and the `.debug_addr` entry or operand directive."""
        if isinstance(part, AddressOperation):
            directive = self.target.address(part.symbol)
            if not self.split:
                return OP["addr"], directive
            return OP["addrx"] if self.version >= 5 else OP["GNU_addr_index"], directive
        if not self.split:
            assert self.target.address_size == 8
            return OP["const8u"], part.directive
        return OP["GNU_const_index"], part.directive

    def expression_size(self, value: Expression) -> int:
        size = 0
        for part in value.parts:
            if isinstance(part, bytes):
                size += len(part)
                continue
            _, directive = self.operation(part)
            if self.split:
                size += 1 + len(uleb128(self.address_index(directive)))
            else:
                size += 1 + self.target.address_size
        return size

    def abbreviation(self, die: Die) -> _Abbreviation:
        attributes: list[tuple[int, str, int | None]] = []
        for attribute, value in die.attributes:
            form = self.form(attribute, value)
            implicit = None
            if form == "implicit_const":
                assert isinstance(value, Constant)
                implicit = value.value
            attributes.append((attribute, form, implicit))
        key = (die.tag, bool(die.children), *attributes)
        abbreviation = self.abbreviations.get(key)
        if abbreviation is None:
            abbreviation = _Abbreviation(
                len(self.abbreviations) + 1,
                die.tag,
                bool(die.children),
                tuple(attributes),
            )
            self.abbreviations[key] = abbreviation
        return abbreviation

    def layout(self, die: Die, offset: int) -> int:
        """Set the offsets of `die` and its children from `offset`; the
        offset after them."""
        abbreviation = self.abbreviation(die)
        self.die_abbreviations[die] = abbreviation
        die.offset = offset
        offset += len(uleb128(abbreviation.code))
        for (_, form, _), (_, value) in zip(
            abbreviation.attributes, die.attributes, strict=True
        ):
            offset += self.size(form, value)
        if die.children:
            for child in die.children:
                offset = self.layout(child, offset)
            offset += 1
        return offset

    def string_label(self, value: bytes) -> str:
        label = self.strings.get(value)
        if label is None:
            label = self.target.private_label(f"info_string{len(self.strings)}")
            self.strings[value] = label
        return label

    def line(self, directive: str, comment: str = "") -> None:
        if comment:
            self.out.write(f"\t{directive}\t{self.target.comment} {comment}\n")
        else:
            self.out.write(f"\t{directive}\n")

    def value(self, attribute: int, form: str, value: Value) -> None:
        name = AT.name(attribute)
        if form in _FIXED:
            if isinstance(value, Length):
                self.line(f".long\t{value.end}-{value.begin}", name)
            else:
                assert isinstance(value, Constant)
                number = value.value % (1 << (8 * _FIXED[form]))
                self.line(f"{_DIRECTIVES[_FIXED[form]]}\t{number}", name)
        elif form == "udata":
            assert isinstance(value, Constant)
            self.line(f".uleb128\t{value.value}", name)
        elif form == "sdata":
            assert isinstance(value, Constant)
            self.line(f".sleb128\t{value.value}", name)
        elif form == "block1":
            assert isinstance(value, Block)
            self.line(f".byte\t{len(value.value)}", name)
            for byte in value.value:
                self.line(f".byte\t{byte}")
        elif form == "strp":
            assert isinstance(value, String)
            label = self.string_label(value.value)
            self.line(self.target.section_offset(label, "debug_str"), name)
        elif form in ("strx1", "strx2", "strx4"):
            assert isinstance(value, String)
            size = _FIXED[f"data{form[-1]}"]
            index = self.string_index(value.value)
            self.line(f"{_DIRECTIVES[size]}\t{index}", name)
        elif form == "GNU_str_index":
            assert isinstance(value, String)
            self.line(f".uleb128\t{self.string_index(value.value)}", name)
        elif form in ("addrx", "GNU_addr_index"):
            assert isinstance(value, Address)
            index = self.address_index(self.target.address(value.symbol))
            self.line(f".uleb128\t{index}", name)
        elif form == "ref4":
            assert isinstance(value, Reference)
            assert value.die.offset >= 0, "reference to a DIE of another unit"
            self.line(f".long\t0x{value.die.offset:x}", name)
        elif form == "sec_offset":
            assert isinstance(value, SectionOffset)
            section = _OFFSET_SECTIONS.get(attribute, "debug_ranges")
            if attribute == AT["ranges"] and self.version >= 5:
                section = "debug_rnglists"
            self.line(self.target.section_offset(value.label, section), name)
        elif form == "addr":
            assert isinstance(value, Address)
            self.line(self.target.address(value.symbol), name)
        elif form == "exprloc":
            assert isinstance(value, Expression)
            self.line(f".uleb128\t{self.expression_size(value)}", name)
            for part in value.parts:
                if isinstance(part, bytes):
                    for byte in part:
                        self.line(f".byte\t{byte}")
                    continue
                opcode, directive = self.operation(part)
                self.line(f".byte\t{opcode}", OP.name(opcode))
                if self.split:
                    self.line(f".uleb128\t{self.address_index(directive)}")
                else:
                    self.line(directive)
        elif form not in ("flag_present", "implicit_const"):
            raise AssertionError(form)

    def die(self, die: Die) -> None:
        abbreviation = self.die_abbreviations[die]
        self.line(
            f".uleb128\t{abbreviation.code}",
            f"Abbrev [{abbreviation.code}] 0x{die.offset:x} {TAG.name(die.tag)}",
        )
        for (attribute, form, _), (_, value) in zip(
            abbreviation.attributes, die.attributes, strict=True
        ):
            self.value(attribute, form, value)
        if die.children:
            for child in die.children:
                self.die(child)
            self.line(".byte\t0", "End Of Children Mark")

    def abbreviation_table(self, section: str) -> None:
        self.out.write(f"{self.target.section(section)}\n")
        self.out.write(f"{_section_start(self.target, section)}:\n")
        for abbreviation in self.abbreviations.values():
            self.line(f".uleb128\t{abbreviation.code}", "Abbreviation Code")
            self.line(f".uleb128\t{abbreviation.tag}", TAG.name(abbreviation.tag))
            self.line(
                f".byte\t{int(abbreviation.children)}",
                "DW_CHILDREN_yes" if abbreviation.children else "DW_CHILDREN_no",
            )
            for attribute, form, implicit in abbreviation.attributes:
                self.line(f".uleb128\t{attribute}", AT.name(attribute))
                self.line(f".uleb128\t{FORM[form]}", f"DW_FORM_{form}")
                if implicit is not None:
                    self.line(f".sleb128\t{implicit}")
            self.line(".byte\t0", "EOM(1)")
            self.line(".byte\t0", "EOM(2)")
        self.line(".byte\t0", "EOM(3)")

    def unit(self, index: int, die: Die, unit_type: str, dwo_id: int | None) -> None:
        """A unit's header and DIEs, in `.debug_info` or, split,
        `.debug_info.dwo`; `dwo_id` goes into a version 5 header."""
        target = self.target
        prefix = "debug_info_dwo" if self.split else "debug_info"
        begin = target.private_label(f"{'cu_dwo' if self.split else 'cu'}_begin{index}")
        start = target.private_label(f"{prefix}_start{index}")
        finish = target.private_label(f"{prefix}_end{index}")
        if self.split:
            # One abbreviation table at the start of a section that takes
            # no relocations.
            abbreviations = ".long\t0"
        else:
            abbreviations = target.section_offset(
                _section_start(target, "debug_abbrev"), "debug_abbrev"
            )
        self.out.write(f"{begin}:\n")
        self.line(f".long\t{finish}-{start}", "Length of Unit")
        self.out.write(f"{start}:\n")
        self.line(f".short\t{self.version}", "DWARF version number")
        if self.version >= 5:
            self.line(f".byte\t{UT[unit_type]}", "DWARF Unit Type")
            self.line(f".byte\t{target.address_size}", "Address Size (in bytes)")
            self.line(abbreviations, "Offset Into Abbrev. Section")
            if dwo_id is not None:
                self.line(f".quad\t{dwo_id}", "DWO ID")
        else:
            self.line(abbreviations, "Offset Into Abbrev. Section")
            self.line(f".byte\t{target.address_size}", "Address Size (in bytes)")
        self.die(die)
        self.out.write(f"{finish}:\n")

    def string_table(self) -> None:
        if not self.strings:
            return
        self.out.write(f"{self.target.section('debug_str')}\n")
        for value, label in self.strings.items():
            self.out.write(f"{label}:\n")
            self.line(
                f".asciz\t{asm_string(value)}", value.decode("utf-8", "surrogateescape")
            )


# The debug section a `DW_FORM_sec_offset` attribute points into, where
# it is not the range lists.
_OFFSET_SECTIONS = {
    AT["stmt_list"]: "debug_line",
    AT["str_offsets_base"]: "debug_str_offsets",
    AT["addr_base"]: "debug_addr",
    AT["GNU_addr_base"]: "debug_addr",
}


def _header_size(version: int, dwo_id: bool) -> int:
    if version < 5:
        return 11
    return 20 if dwo_id else 12


def write_units(
    out: TextIO,
    units: Sequence[tuple[Die, list[tuple[str, str]] | None]],
    *,
    version: int,
    target: DebugTarget,
) -> None:
    """Write the debug sections of `units`. A unit's `DW_AT_ranges` value
    must be the `SectionOffset` of the label `ranges_label(index)`."""
    writer = _Writer(out, target, version)
    for die, _ in units:
        writer.layout(die, _header_size(version, False))
    writer.abbreviation_table("debug_abbrev")
    out.write(f"{target.section('debug_info')}\n")
    for index, (die, _) in enumerate(units):
        writer.unit(index, die, "compile", None)
    _write_ranges_of(writer, units)
    writer.string_table()


@dataclass(slots=True)
class SplitUnit:
    """A unit of split DWARF: the skeleton stays in the object and says
    where the code is (line table, ranges) and where the rest is
    (`DW_AT_dwo_name`); `unit` is the full unit for the `.dwo` file. The
    writer adds the DWO ID and the table bases."""

    skeleton: Die
    unit: Die
    ranges: list[tuple[str, str]] | None


def dwo_id(die: Die) -> int:
    """The DWO ID of a split unit: a hash of its DIEs, as LLVM's is, so
    that a skeleton and its full unit match and units differ."""
    parts: list[str] = []
    _die_text(die, parts)
    digest = hashlib.md5("".join(parts).encode(), usedforsecurity=False).digest()
    return int.from_bytes(digest[:8], "little")


def _die_text(die: Die, parts: list[str]) -> None:
    parts.append(f"<{die.tag}")
    for attribute, value in die.attributes:
        text = f"ref {value.die.tag}" if isinstance(value, Reference) else repr(value)
        parts.append(f" {attribute}={text}")
    for child in die.children:
        _die_text(child, parts)
    parts.append(">")


def write_split_units(
    out: TextIO,
    units: Sequence[SplitUnit],
    *,
    version: int,
    target: DebugTarget,
) -> None:
    """Write the skeletons of `units` with the address table and their
    full units into the `.dwo` sections, all into `out`. A skeleton's
    `DW_AT_ranges` value must be the `SectionOffset` of the label
    `ranges_label(index)`."""
    ids = [dwo_id(unit.unit) for unit in units]
    addr_base = target.private_label("addr_table_base0")
    dwo_name = AT["dwo_name"] if version >= 5 else AT["GNU_dwo_name"]
    for unit, number in zip(units, ids, strict=True):
        if version < 5:
            for die in (unit.skeleton, unit.unit):
                _add_after(die, dwo_name, AT["GNU_dwo_id"], Constant(number, "data8"))
        base = AT["addr_base"] if version >= 5 else AT["GNU_addr_base"]
        unit.skeleton.add(base, SectionOffset(addr_base))

    split = _Writer(StringIO(), target, version, split=True)
    for unit in units:
        split.layout(unit.unit, _header_size(version, True))
    skeleton = _Writer(out, target, version, skeleton_string_indexes=version >= 5)
    string_offsets: list[tuple[str, dict[bytes, int]]] = []
    for index, unit in enumerate(units):
        if version >= 5:
            base = target.private_label(f"str_offsets_base{index}")
            _add_after(
                unit.skeleton,
                AT["stmt_list"],
                AT["str_offsets_base"],
                SectionOffset(base),
            )
            skeleton.indexed_strings = {}
            string_offsets.append((base, skeleton.indexed_strings))
        skeleton.layout(unit.skeleton, _header_size(version, True))
    skeleton.abbreviation_table("debug_abbrev")
    out.write(f"{target.section('debug_info')}\n")
    for index, (unit, number) in enumerate(zip(units, ids, strict=True)):
        if version >= 5:
            skeleton.indexed_strings = string_offsets[index][1]
        skeleton.unit(index, unit.skeleton, "skeleton", number)
    _write_ranges_of(skeleton, [(unit.skeleton, unit.ranges) for unit in units])
    if string_offsets:
        out.write(f"{target.section('debug_str_offsets')}\n")
        for base, strings in string_offsets:
            _write_string_offsets_header(skeleton, len(strings))
            out.write(f"{base}:\n")
            for value in strings:
                label = skeleton.string_label(value)
                skeleton.line(target.section_offset(label, "debug_str"))
    skeleton.string_table()

    split.out = out
    _write_string_offsets(split)
    split.abbreviation_table("debug_abbrev.dwo")
    out.write(f"{target.section('debug_info.dwo')}\n")
    for index, (unit, number) in enumerate(zip(units, ids, strict=True)):
        split.unit(index, unit.unit, "split_compile", number)
    _write_address_table(split, addr_base)


def _add_after(die: Die, anchor: int, attribute: int, value: Value) -> None:
    for position, (name, _) in enumerate(die.attributes):
        if name == anchor:
            die.attributes.insert(position + 1, (attribute, value))
            return
    die.attributes.insert(0, (attribute, value))


def _write_string_offsets_header(writer: _Writer, count: int) -> None:
    writer.line(f".long\t{4 + 4 * count}", "Length of String Offsets Set")
    writer.line(".short\t5", "Version")
    writer.line(".short\t0", "Padding")


def _write_string_offsets(writer: _Writer) -> None:
    """`.debug_str.dwo` and its offsets by index, plain numbers in the
    `.dwo` file. Version 5's offsets have a header, which a split unit's
    implicit `DW_AT_str_offsets_base` skips."""
    target = writer.target
    strings = list(writer.indexed_strings)
    writer.out.write(f"{target.section('debug_str_offsets.dwo')}\n")
    if writer.version >= 5:
        _write_string_offsets_header(writer, len(strings))
    offset = 0
    for value in strings:
        writer.line(f".long\t{offset}")
        offset += len(value) + 1
    writer.out.write(f"{target.section('debug_str.dwo')}\n")
    for value in strings:
        writer.line(
            f".asciz\t{asm_string(value)}", value.decode("utf-8", "surrogateescape")
        )


def _write_address_table(writer: _Writer, base: str) -> None:
    """`.debug_addr`, in the object: the split units' addresses, which the
    linker relocates. Version 4 (the GNU extension) has no header."""
    target = writer.target
    writer.out.write(f"{target.section('debug_addr')}\n")
    if writer.version >= 5:
        start = target.private_label("debug_addr_start0")
        end = target.private_label("debug_addr_end0")
        writer.line(f".long\t{end}-{start}", "Length of contribution")
        writer.out.write(f"{start}:\n")
        writer.line(".short\t5", "DWARF version number")
        writer.line(f".byte\t{target.address_size}", "Address size")
        writer.line(".byte\t0", "Segment selector size")
        writer.out.write(f"{base}:\n")
        for directive in writer.addresses:
            writer.line(directive)
        writer.out.write(f"{end}:\n")
    else:
        writer.out.write(f"{base}:\n")
        for directive in writer.addresses:
            writer.line(directive)


def _write_ranges_of(
    writer: _Writer, units: Sequence[tuple[Die, list[tuple[str, str]] | None]]
) -> None:
    if any(ranges is not None for _, ranges in units):
        if writer.version >= 5:
            _write_rnglists(writer, units)
        else:
            _write_ranges(writer, units)


def _section_start(target: DebugTarget, section: str) -> str:
    return target.private_label(f"section_{section.replace('.', '_')}")


def ranges_label(target: DebugTarget, index: int) -> str:
    return target.private_label(f"debug_ranges{index}")


def _write_ranges(
    writer: _Writer, units: Sequence[tuple[Die, list[tuple[str, str]] | None]]
) -> None:
    target = writer.target
    writer.out.write(f"{target.section('debug_ranges')}\n")
    for index, (_, ranges) in enumerate(units):
        if ranges is None:
            continue
        writer.out.write(f"{ranges_label(target, index)}:\n")
        for begin, end in ranges:
            writer.line(target.address(begin))
            writer.line(target.address(end))
        writer.line(target.address("0"))
        writer.line(target.address("0"))


def _write_rnglists(
    writer: _Writer, units: Sequence[tuple[Die, list[tuple[str, str]] | None]]
) -> None:
    target = writer.target
    start = target.private_label("debug_list_header_start0")
    end = target.private_label("debug_list_header_end0")
    writer.out.write(f"{target.section('debug_rnglists')}\n")
    writer.line(f".long\t{end}-{start}", "Length")
    writer.out.write(f"{start}:\n")
    writer.line(".short\t5", "Version")
    writer.line(f".byte\t{target.address_size}", "Address size")
    writer.line(".byte\t0", "Segment selector size")
    writer.line(".long\t0", "Offset entry count")
    for index, (_, ranges) in enumerate(units):
        if ranges is None:
            continue
        writer.out.write(f"{ranges_label(target, index)}:\n")
        for begin, finish in ranges:
            writer.line(f".byte\t{RLE['start_end']}", "DW_RLE_start_end")
            writer.line(target.address(begin))
            writer.line(target.address(finish))
        writer.line(f".byte\t{RLE['end_of_list']}", "DW_RLE_end_of_list")
    writer.out.write(f"{end}:\n")
