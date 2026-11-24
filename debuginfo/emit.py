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
"""

from __future__ import annotations

from collections.abc import Sequence
from dataclasses import dataclass, field
from typing import TextIO

from .die import (
    Address,
    Constant,
    Data,
    Die,
    Expression,
    Flag,
    Length,
    Reference,
    SectionOffset,
    String,
    Value,
)
from .dwarf import AT, FORM, RLE, TAG, UT
from .leb128 import sleb128, uleb128
from .target import DebugTarget

_FIXED = {"data1": 1, "data2": 2, "data4": 4, "data8": 8}
_DIRECTIVES = {1: ".byte", 2: ".short", 4: ".long", 8: ".quad"}


def _constant_form(value: Constant) -> str:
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
    abbreviations: dict[tuple[object, ...], _Abbreviation] = field(default_factory=dict)
    die_abbreviations: dict[Die, _Abbreviation] = field(default_factory=dict)
    strings: dict[bytes, str] = field(default_factory=dict)

    def form(self, attribute: int, value: Value) -> str:
        if isinstance(value, Constant):
            return _constant_form(value)
        if isinstance(value, String):
            return "strp"
        if isinstance(value, Flag):
            return "flag_present"
        if isinstance(value, Reference):
            return "ref4"
        if isinstance(value, Address):
            return "addr"
        if isinstance(value, Length):
            return "data4"
        if isinstance(value, SectionOffset):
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
        if form in ("strp", "ref4", "sec_offset"):
            return 4
        if form in ("flag_present", "implicit_const"):
            return 0
        if form == "addr":
            return self.target.address_size
        if form == "exprloc":
            assert isinstance(value, Expression)
            length = self.expression_size(value)
            return len(uleb128(length)) + length
        raise AssertionError(form)

    def expression_size(self, value: Expression) -> int:
        size = 0
        for part in value.parts:
            if isinstance(part, bytes):
                size += len(part)
            elif isinstance(part, Address):
                size += self.target.address_size
            else:
                size += part.size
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
        elif form == "strp":
            assert isinstance(value, String)
            label = self.string_label(value.value)
            self.line(self.target.section_offset(label, "debug_str"), name)
        elif form == "ref4":
            assert isinstance(value, Reference)
            assert value.die.offset >= 0, "reference to a DIE of another unit"
            self.line(f".long\t0x{value.die.offset:x}", name)
        elif form == "sec_offset":
            assert isinstance(value, SectionOffset)
            section = "debug_line" if attribute == AT["stmt_list"] else "debug_ranges"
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
                elif isinstance(part, Address):
                    self.line(self.target.address(part.symbol))
                else:
                    assert isinstance(part, Data)
                    self.line(part.directive)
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
    header = 12 if version >= 5 else 11
    for die, _ in units:
        writer.layout(die, header)

    out.write(f"{target.section('debug_abbrev')}\n")
    out.write(f"{_section_start(target, 'debug_abbrev')}:\n")
    for abbreviation in writer.abbreviations.values():
        writer.line(f".uleb128\t{abbreviation.code}", "Abbreviation Code")
        writer.line(f".uleb128\t{abbreviation.tag}", TAG.name(abbreviation.tag))
        writer.line(
            f".byte\t{int(abbreviation.children)}",
            "DW_CHILDREN_yes" if abbreviation.children else "DW_CHILDREN_no",
        )
        for attribute, form, implicit in abbreviation.attributes:
            writer.line(f".uleb128\t{attribute}", AT.name(attribute))
            writer.line(f".uleb128\t{FORM[form]}", f"DW_FORM_{form}")
            if implicit is not None:
                writer.line(f".sleb128\t{implicit}")
        writer.line(".byte\t0", "EOM(1)")
        writer.line(".byte\t0", "EOM(2)")
    writer.line(".byte\t0", "EOM(3)")

    out.write(f"{target.section('debug_info')}\n")
    for index, (die, _) in enumerate(units):
        begin = target.private_label(f"cu_begin{index}")
        start = target.private_label(f"debug_info_start{index}")
        finish = target.private_label(f"debug_info_end{index}")
        out.write(f"{begin}:\n")
        writer.line(f".long\t{finish}-{start}", "Length of Unit")
        out.write(f"{start}:\n")
        writer.line(f".short\t{version}", "DWARF version number")
        if version >= 5:
            writer.line(f".byte\t{UT['compile']}", "DWARF Unit Type")
            writer.line(f".byte\t{target.address_size}", "Address Size (in bytes)")
            writer.line(
                target.section_offset(
                    _section_start(target, "debug_abbrev"), "debug_abbrev"
                ),
                "Offset Into Abbrev. Section",
            )
        else:
            writer.line(
                target.section_offset(
                    _section_start(target, "debug_abbrev"), "debug_abbrev"
                ),
                "Offset Into Abbrev. Section",
            )
            writer.line(f".byte\t{target.address_size}", "Address Size (in bytes)")
        writer.die(die)
        out.write(f"{finish}:\n")

    if any(ranges is not None for _, ranges in units):
        if version >= 5:
            _write_rnglists(writer, units)
        else:
            _write_ranges(writer, units)

    if writer.strings:
        out.write(f"{target.section('debug_str')}\n")
        for value, label in writer.strings.items():
            out.write(f"{label}:\n")
            writer.line(
                f".asciz\t{asm_string(value)}", value.decode("utf-8", "replace")
            )


def _section_start(target: DebugTarget, section: str) -> str:
    return target.private_label(f"section_{section}")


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
