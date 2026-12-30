"""Read the DWARF of an ELF relocatable object: for tests, the dumper and
the verifier (doc/debug_info.md, "Testing").

`read_object()` reads the sections, symbols and `RELA` relocations of an
x86-64 or AArch64 ELF object and applies the relocations of the debug sections, so
that offsets into other debug sections become plain numbers and addresses
keep the section and offset they point to. `read_units()` parses
`.debug_info` with `.debug_abbrev`, `.debug_str` (and, as llc writes them,
`.debug_str_offsets`, `.debug_addr`), and `read_line_files()` the file
table of `.debug_line`. With split DWARF in the same object (GNU as, or
LLVM's assembler without a `.dwo` file) it also reads the full units of
`.debug_info.dwo` and links each to its skeleton by DWO ID:

    obj = read_object(Path("a.o").read_bytes())
    units = read_units(obj)
    units[0].die.tag          # 0x11, DW_TAG_compile_unit
    units[1].skeleton         # a split unit's skeleton, units[0]

Nothing here depends on an external tool.
"""

from __future__ import annotations

import importlib
import re
import struct
import zlib
from dataclasses import dataclass, field

from .dwarf import AT, FORM, UT

SHT_SYMTAB = 2
SHT_RELA = 4
EM_X86_64 = 62
EM_AARCH64 = 183
R_AARCH64_ABS64 = 257
R_AARCH64_ABS32 = 258
R_X86_64_64 = 1
R_X86_64_32 = 10
R_X86_64_DTPOFF64 = 17
R_X86_64_DTPOFF32 = 21


SHF_COMPRESSED = 0x800
ELFCOMPRESS_ZLIB = 1
ELFCOMPRESS_ZSTD = 2


class DwarfError(ValueError):
    """Input the reader cannot make sense of."""


def _decompress(contents: bytes, name: str) -> bytes:
    """A compressed section's contents (GNU as compresses debug sections
    by default): an `Elf64_Chdr`, then zlib or zstd data."""
    kind, _, size, _ = struct.unpack_from("<IIQQ", contents, 0)
    payload = contents[24:]
    if kind == ELFCOMPRESS_ZLIB:
        result = zlib.decompress(payload)
    elif kind == ELFCOMPRESS_ZSTD:
        try:
            zstd = importlib.import_module("compression.zstd")
        except ImportError:
            raise DwarfError(
                f"{name} is zstd-compressed, which needs Python 3.14"
            ) from None
        result = zstd.decompress(payload)
    else:
        raise DwarfError(f"{name} has unknown compression {kind}")
    if len(result) != size:
        raise DwarfError(f"{name} decompresses to {len(result)} bytes, not {size}")
    return result


@dataclass(slots=True)
class Symbol:
    name: str
    value: int
    size: int
    section: str | None
    kind: int


@dataclass(slots=True, frozen=True)
class Target:
    """What a relocated address points to: a section and an offset in it,
    and for TLS offsets the symbol; for a symbol of another object no
    section, the symbol and an offset from it."""

    section: str
    offset: int
    tls: str | None = None
    external: str | None = None


@dataclass(slots=True)
class ElfObject:
    sections: dict[str, bytes] = field(default_factory=dict)
    symbols: list[Symbol] = field(default_factory=list)
    # Per section, the relocated places that point into code or data.
    targets: dict[str, dict[int, Target]] = field(default_factory=dict)
    # The debug sections that have relocations at all.
    relocated: set[str] = field(default_factory=set)

    def describe(self, target: Target) -> str:
        """`f`, `f+4` or `.text+0x10` for an address."""
        if target.tls is not None:
            return f"{target.tls}@dtpoff"
        if target.external is not None:
            offset = f"{target.offset:+d}" if target.offset else ""
            return f"{target.external}{offset}"
        candidates = [
            symbol
            for symbol in self.symbols
            if symbol.section == target.section
            and symbol.name
            and symbol.kind != 3
            and symbol.value <= target.offset < symbol.value + max(symbol.size, 1)
        ]
        best = max(candidates, key=lambda symbol: symbol.value, default=None)
        if best is None:
            return f"{target.section}+0x{target.offset:x}"
        delta = target.offset - best.value
        return best.name if delta == 0 else f"{best.name}+{delta}"

    def function_end(self, target: Target) -> str | None:
        """The function whose end `target` is, if any."""
        for symbol in self.symbols:
            if (
                symbol.section == target.section
                and symbol.kind == 2
                and symbol.size
                and symbol.value + symbol.size == target.offset
            ):
                return symbol.name
        return None


def read_object(data: bytes) -> ElfObject:
    if data[:4] != b"\x7fELF" or data[4] != 2 or data[5] != 1:
        raise DwarfError("not a little-endian ELF64 object")
    (machine,) = struct.unpack_from("<H", data, 0x12)
    if machine == EM_AARCH64:
        abs64, abs32 = R_AARCH64_ABS64, R_AARCH64_ABS32
    elif machine == EM_X86_64:
        abs64, abs32 = R_X86_64_64, R_X86_64_32
    else:
        raise DwarfError(f"unsupported ELF machine {machine}")
    (shoff,) = struct.unpack_from("<Q", data, 0x28)
    shentsize, shnum, shstrndx = struct.unpack_from("<HHH", data, 0x3A)
    headers = []
    for index in range(shnum):
        fields = struct.unpack_from("<IIQQQQIIQQ", data, shoff + index * shentsize)
        headers.append(fields)
    names_offset = headers[shstrndx][4]

    def name_at(table_offset: int, offset: int) -> str:
        end = data.index(b"\0", table_offset + offset)
        return data[table_offset + offset : end].decode("utf-8", "surrogateescape")

    # Comdat sections share a name, such as `.data`: those after the first
    # are told apart by their index.
    section_names: list[str] = []
    for index, header in enumerate(headers):
        name = name_at(names_offset, header[0])
        section_names.append(f"{name}#{index}" if name in section_names else name)
    obj = ElfObject()
    raw: dict[str, bytearray] = {}
    for name, header in zip(section_names, headers, strict=True):
        if header[1] == 8:  # SHT_NOBITS
            raw[name] = bytearray(header[5])
        elif header[2] & SHF_COMPRESSED:
            raw[name] = bytearray(
                _decompress(data[header[4] : header[4] + header[5]], name)
            )
        else:
            raw[name] = bytearray(data[header[4] : header[4] + header[5]])
    symbols: list[Symbol] = []
    for header in headers:
        if header[1] != SHT_SYMTAB:
            continue
        strings_offset = headers[header[6]][4]
        for offset in range(header[4], header[4] + header[5], header[9] or 24):
            name, info, _, shndx, value, size = struct.unpack_from(
                "<IBBHQQ", data, offset
            )
            section = section_names[shndx] if 0 < shndx < len(section_names) else None
            kind = info & 0xF
            symbol_name = name_at(strings_offset, name) if name else ""
            if kind == 3 and section is not None:  # STT_SECTION
                symbol_name = section
            symbols.append(Symbol(symbol_name, value, size, section, kind))
    # Mapping symbols mark code/data transitions, not the object at that
    # address. Keep the complete list for RELA symbol indices below.
    obj.symbols = symbols
    if machine == EM_AARCH64:
        obj.symbols = [
            s
            for s in symbols
            if not (s.kind == 0 and re.fullmatch(r"\$[xd](?:\.[0-9]+)?", s.name))
        ]
    for header in headers:
        if header[1] != SHT_RELA:
            continue
        target_section = section_names[header[7]]
        if not target_section.startswith(".debug"):
            continue
        contents = raw[target_section]
        if header[5]:
            obj.relocated.add(target_section)
        places = obj.targets.setdefault(target_section, {})
        for offset in range(header[4], header[4] + header[5], header[9] or 24):
            place, info, addend = struct.unpack_from("<QQq", data, offset)
            symbol = symbols[info >> 32]
            kind = info & 0xFFFFFFFF
            value = symbol.value + addend
            if kind == abs64:
                struct.pack_into("<Q", contents, place, value % (1 << 64))
            elif kind == abs32:
                struct.pack_into("<I", contents, place, value % (1 << 32))
            elif machine == EM_X86_64 and kind == R_X86_64_DTPOFF64:
                struct.pack_into("<Q", contents, place, 0)
                places[place] = Target(symbol.section or "", value, tls=symbol.name)
                continue
            elif machine == EM_X86_64 and kind == R_X86_64_DTPOFF32:
                struct.pack_into("<I", contents, place, 0)
                places[place] = Target(symbol.section or "", value, tls=symbol.name)
                continue
            else:
                raise DwarfError(
                    f"unexpected relocation type {kind} in {target_section}"
                )
            if symbol.section is None:
                places[place] = Target("", addend, external=symbol.name)
            elif not symbol.section.startswith(".debug"):
                places[place] = Target(symbol.section, value)
    obj.sections = {name: bytes(contents) for name, contents in raw.items()}
    return obj


class Cursor:
    __slots__ = ("data", "position")

    def __init__(self, data: bytes, position: int = 0) -> None:
        self.data = data
        self.position = position

    def fixed(self, size: int) -> int:
        if self.position + size > len(self.data):
            raise DwarfError("read past the end of a section")
        value = int.from_bytes(
            self.data[self.position : self.position + size], "little"
        )
        self.position += size
        return value

    def signed(self, size: int) -> int:
        value = self.fixed(size)
        return value - (1 << (8 * size)) if value >= 1 << (8 * size - 1) else value

    def uleb(self) -> int:
        result = shift = 0
        while True:
            byte = self.fixed(1)
            result |= (byte & 0x7F) << shift
            shift += 7
            if not byte & 0x80:
                return result

    def sleb(self) -> int:
        result = shift = 0
        while True:
            byte = self.fixed(1)
            result |= (byte & 0x7F) << shift
            shift += 7
            if not byte & 0x80:
                if byte & 0x40:
                    result -= 1 << shift
                return result

    def cstring(self) -> bytes:
        end = self.data.find(b"\0", self.position)
        if end < 0:
            raise DwarfError("unterminated string")
        value = self.data[self.position : end]
        self.position = end + 1
        return value

    def take(self, size: int) -> bytes:
        if self.position + size > len(self.data):
            raise DwarfError("read past the end of a section")
        value = self.data[self.position : self.position + size]
        self.position += size
        return value


@dataclass(slots=True)
class Abbreviation:
    code: int
    tag: int
    children: bool
    attributes: list[tuple[int, int, int | None]]


@dataclass(slots=True)
class Attribute:
    name: int
    form: int
    # An integer, bytes (a string, a block), or a Target for an address.
    value: int | bytes | Target
    # Where the value is in .debug_info, for relocated addresses.
    offset: int = 0


@dataclass(slots=True, eq=False, repr=False)
class DIE:
    offset: int
    tag: int
    attributes: list[Attribute] = field(default_factory=list)
    children: list[DIE] = field(default_factory=list)
    parent: DIE | None = None
    has_children: bool = False

    def __repr__(self) -> str:
        return f"DIE(0x{self.offset:x}, tag=0x{self.tag:x})"

    def get(self, name: int) -> Attribute | None:
        for attribute in self.attributes:
            if attribute.name == name:
                return attribute
        return None


@dataclass(slots=True, eq=False)
class Unit:
    offset: int
    length: int
    version: int
    unit_type: int
    address_size: int
    abbrev_offset: int
    die: DIE
    dies: dict[int, DIE] = field(default_factory=dict)
    # Where the unit's DIEs end, and the structural problems found reading.
    end: int = 0
    problems: list[str] = field(default_factory=list)
    # Split DWARF: a full unit of `.debug_info.dwo`, the DWO ID of it or
    # of a skeleton, and a full unit's skeleton.
    split: bool = False
    dwo_id: int | None = None
    skeleton: Unit | None = field(default=None, repr=False)


def read_abbreviations(data: bytes, offset: int) -> dict[int, Abbreviation]:
    cursor = Cursor(data, offset)
    table: dict[int, Abbreviation] = {}
    while True:
        code = cursor.uleb()
        if code == 0:
            return table
        tag = cursor.uleb()
        children = cursor.fixed(1) != 0
        attributes: list[tuple[int, int, int | None]] = []
        while True:
            name = cursor.uleb()
            form = cursor.uleb()
            if name == 0 and form == 0:
                break
            implicit = cursor.sleb() if form == FORM["implicit_const"] else None
            attributes.append((name, form, implicit))
        if code in table:
            raise DwarfError(f"abbreviation code {code} defined twice")
        table[code] = Abbreviation(code, tag, children, attributes)


def _form_value(
    cursor: Cursor, form: int, unit: Unit, implicit: int | None
) -> int | bytes:
    size = unit.address_size
    if form == FORM["addr"]:
        return cursor.fixed(size)
    if form in (
        FORM["data1"],
        FORM["ref1"],
        FORM["flag"],
        FORM["strx1"],
        FORM["addrx1"],
    ):
        return cursor.fixed(1)
    if form in (FORM["data2"], FORM["ref2"], FORM["strx2"], FORM["addrx2"]):
        return cursor.fixed(2)
    if form in (FORM["strx3"], FORM["addrx3"]):
        return cursor.fixed(3)
    if form in (
        FORM["data4"],
        FORM["ref4"],
        FORM["strp"],
        FORM["sec_offset"],
        FORM["line_strp"],
        FORM["strx4"],
        FORM["addrx4"],
        FORM["ref_sup4"],
        FORM["strp_sup"],
    ):
        return cursor.fixed(4)
    if form in (FORM["data8"], FORM["ref8"], FORM["ref_sig8"], FORM["ref_sup8"]):
        return cursor.fixed(8)
    if form == FORM["data16"]:
        return cursor.take(16)
    if form == FORM["ref_addr"]:
        return cursor.fixed(4 if unit.version >= 3 else size)
    if form == FORM["sdata"]:
        return cursor.sleb()
    if form in (
        FORM["udata"],
        FORM["ref_udata"],
        FORM["strx"],
        FORM["addrx"],
        FORM["GNU_str_index"],
        FORM["GNU_addr_index"],
        FORM["loclistx"],
        FORM["rnglistx"],
    ):
        return cursor.uleb()
    if form == FORM["string"]:
        return cursor.cstring()
    if form in (FORM["block"], FORM["exprloc"]):
        return cursor.take(cursor.uleb())
    if form == FORM["block1"]:
        return cursor.take(cursor.fixed(1))
    if form == FORM["block2"]:
        return cursor.take(cursor.fixed(2))
    if form == FORM["block4"]:
        return cursor.take(cursor.fixed(4))
    if form == FORM["flag_present"]:
        return 1
    if form == FORM["implicit_const"]:
        assert implicit is not None
        return implicit
    if form == FORM["indirect"]:
        return _form_value(cursor, cursor.uleb(), unit, None)
    raise DwarfError(f"unknown form 0x{form:x}")


def read_units(obj: ElfObject) -> list[Unit]:
    """The units of `.debug_info`, then those of `.debug_info.dwo`, each
    linked to the skeleton with its DWO ID."""
    units = _read_units(obj, ".debug_info", ".debug_abbrev", split=False)
    split = _read_units(obj, ".debug_info.dwo", ".debug_abbrev.dwo", split=True)
    skeletons = {unit.dwo_id: unit for unit in units if unit.dwo_id is not None}
    for unit in split:
        unit.skeleton = skeletons.get(unit.dwo_id)
    return units + split


def _read_units(
    obj: ElfObject, section: str, abbrev_section: str, *, split: bool
) -> list[Unit]:
    info = obj.sections.get(section, b"")
    abbrev = obj.sections.get(abbrev_section, b"")
    targets = obj.targets.get(section, {})
    units: list[Unit] = []
    offset = 0
    while offset < len(info):
        cursor = Cursor(info, offset)
        length = cursor.fixed(4)
        if length >= 0xFFFFFFF0:
            raise DwarfError("64-bit DWARF is not supported")
        end = offset + 4 + length
        version = cursor.fixed(2)
        dwo_id = None
        if version >= 5:
            unit_type = cursor.fixed(1)
            address_size = cursor.fixed(1)
            abbrev_offset = cursor.fixed(4)
            if unit_type in (UT["skeleton"], UT["split_compile"]):
                dwo_id = cursor.fixed(8)
        else:
            unit_type = 1
            abbrev_offset = cursor.fixed(4)
            address_size = cursor.fixed(1)
        if version not in (2, 3, 4, 5):
            raise DwarfError(f"unit at 0x{offset:x} has version {version}")
        abbreviations = read_abbreviations(abbrev, abbrev_offset)
        unit = Unit(
            offset, length, version, unit_type, address_size, abbrev_offset, DIE(0, 0)
        )
        unit.split = split
        unit.dwo_id = dwo_id
        stack: list[DIE] = []
        root: DIE | None = None
        while cursor.position < end:
            die_offset = cursor.position - offset
            code = cursor.uleb()
            if code == 0:
                if not stack:
                    unit.problems.append(
                        f"0x{die_offset:x}: null entry outside any children list"
                    )
                    continue
                stack.pop()
                if not stack:
                    break
                continue
            abbreviation = abbreviations.get(code)
            if abbreviation is None:
                raise DwarfError(
                    f"0x{offset + die_offset:x}: unknown abbreviation {code}"
                )
            die = DIE(die_offset, abbreviation.tag, has_children=abbreviation.children)
            for name, form, implicit in abbreviation.attributes:
                place = cursor.position
                value: int | bytes | Target = _form_value(cursor, form, unit, implicit)
                if place in targets:
                    value = targets[place]
                die.attributes.append(Attribute(name, form, value, place))
            unit.dies[die_offset] = die
            if stack:
                die.parent = stack[-1]
                stack[-1].children.append(die)
            elif root is None:
                root = die
            else:
                unit.problems.append(f"0x{die_offset:x}: a second top-level DIE")
            if abbreviation.children:
                stack.append(die)
            elif not stack:
                break
        if stack:
            unit.problems.append("children list without its terminating null entry")
        unit.end = cursor.position
        if unit.end != end:
            unit.problems.append(
                f"the unit's length says it ends at 0x{end:x}, "
                f"its DIEs at 0x{unit.end:x}"
            )
        if root is None:
            raise DwarfError(f"unit at 0x{offset:x} has no DIE")
        unit.die = root
        if unit.dwo_id is None:
            # Version 4's GNU extension has it as an attribute.
            attribute = root.get(AT["GNU_dwo_id"])
            if attribute is not None and isinstance(attribute.value, int):
                unit.dwo_id = attribute.value
        units.append(unit)
        offset = end
    return units


def unit_base(unit: Unit, name: int) -> int | None:
    attribute = unit.die.get(name)
    if attribute is None or not isinstance(attribute.value, int):
        return None
    return attribute.value


@dataclass(slots=True)
class LineFile:
    name: bytes
    directory: bytes
    md5: bool


def read_line_files(obj: ElfObject, offset: int) -> list[LineFile | None]:
    """The file table of the line program at `offset`, indexed as
    `DW_AT_decl_file` indexes it: from 0 in version 5, from 1 before (entry
    0 is None then)."""
    data = obj.sections.get(".debug_line", b"")
    if offset >= len(data):
        raise DwarfError(f"no line table at 0x{offset:x}")
    cursor = Cursor(data, offset)
    cursor.fixed(4)
    version = cursor.fixed(2)
    if version >= 5:
        address_size = cursor.fixed(1)
        cursor.fixed(1)
        del address_size
    cursor.fixed(4)  # header length
    cursor.fixed(1)  # minimum instruction length
    if version >= 4:
        cursor.fixed(1)
    cursor.fixed(1)
    cursor.fixed(1)
    cursor.fixed(1)
    opcode_base = cursor.fixed(1)
    for _ in range(opcode_base - 1):
        cursor.fixed(1)
    line_str = obj.sections.get(".debug_line_str", b"")
    strings = obj.sections.get(".debug_str", b"")
    if version < 5:
        directories = [b""]
        while (directory := cursor.cstring()) != b"":
            directories.append(directory)
        files: list[LineFile | None] = [None]
        while (name := cursor.cstring()) != b"":
            index = cursor.uleb()
            cursor.uleb()
            cursor.uleb()
            files.append(
                LineFile(
                    name, directories[index] if index < len(directories) else b"", False
                )
            )
        return files

    def entries() -> list[dict[int, int | bytes]]:
        formats = [(cursor.uleb(), cursor.uleb()) for _ in range(cursor.fixed(1))]
        result = []
        for _ in range(cursor.uleb()):
            entry: dict[int, int | bytes] = {}
            for content, form in formats:
                if form == FORM["line_strp"]:
                    entry[content] = Cursor(line_str, cursor.fixed(4)).cstring()
                elif form == FORM["strp"]:
                    entry[content] = Cursor(strings, cursor.fixed(4)).cstring()
                elif form == FORM["string"]:
                    entry[content] = cursor.cstring()
                elif form == FORM["udata"]:
                    entry[content] = cursor.uleb()
                elif form == FORM["data16"]:
                    entry[content] = cursor.take(16)
                elif form in (
                    FORM["data1"],
                    FORM["data2"],
                    FORM["data4"],
                    FORM["data8"],
                ):
                    size = {FORM["data1"]: 1, FORM["data2"]: 2, FORM["data4"]: 4}.get(
                        form, 8
                    )
                    entry[content] = cursor.fixed(size)
                elif form == FORM["block"]:
                    entry[content] = cursor.take(cursor.uleb())
                else:
                    raise DwarfError(f"line table form 0x{form:x}")
            result.append(entry)
        return result

    directories5 = [entry.get(1, b"") for entry in entries()]
    files5: list[LineFile | None] = []
    for entry in entries():
        name = entry.get(1, b"")
        index = entry.get(2, 0)
        assert isinstance(name, bytes) and isinstance(index, int)
        directory = directories5[index] if index < len(directories5) else b""
        assert isinstance(directory, bytes)
        files5.append(LineFile(name, directory, 5 in entry))
    return files5
