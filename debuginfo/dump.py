"""Print the DIE trees of an object in a stable, normalized text form, and
check them (doc/debug_info.md, "Testing").

The form leaves out what changes with unrelated edits: offsets, forms and
abbreviation numbers. References print as the tag and name of what they
point to, following unnamed types (`-> DW_TAG_pointer_type ->
DW_TAG_const_type -> DW_TAG_base_type "char"`); addresses print as symbol
and offset (`norm`, `.text+0x10`), a high_pc as the end of the function
it closes; `DW_AT_decl_file` as the file's name in the line table:

    DW_TAG_compile_unit
      DW_AT_name "t.c"
      DW_TAG_subprogram
        DW_AT_low_pc norm
        DW_AT_high_pc end of norm
        DW_AT_name "norm"

`dump_units()` gives the lines; `verify.dump_object()` dumps an object
file's bytes and adds the verifier's errors.
"""

from __future__ import annotations

from dataclasses import dataclass

from .dwarf import ACCESS, AT, ATE, CC, FORM, INL, LANG, OP, TAG, VIRTUALITY, Constants
from .leb128 import uleb128
from .reader import (
    DIE,
    Cursor,
    DwarfError,
    ElfObject,
    LineFile,
    Target,
    Unit,
    read_line_files,
    unit_base,
)

_ENUMERATED: dict[int, Constants] = {
    AT["language"]: LANG,
    AT["encoding"]: ATE,
    AT["accessibility"]: ACCESS,
    AT["virtuality"]: VIRTUALITY,
    AT["calling_convention"]: CC,
    AT["inline"]: INL,
}
_STRING_FORMS = frozenset(
    FORM[name]
    for name in (
        "string",
        "strp",
        "line_strp",
        "strx",
        "strx1",
        "strx2",
        "strx3",
        "strx4",
        "GNU_str_index",
    )
)
_ADDRX_FORMS = frozenset(
    FORM[name]
    for name in ("addrx", "addrx1", "addrx2", "addrx3", "addrx4", "GNU_addr_index")
)
_REFERENCE_FORMS = frozenset(
    FORM[name] for name in ("ref1", "ref2", "ref4", "ref8", "ref_udata")
)
_BLOCK_PREFIX = {FORM["block1"]: 1, FORM["block2"]: 2, FORM["block4"]: 4}
_BASES = frozenset(
    AT[name]
    for name in (
        "str_offsets_base",
        "addr_base",
        "loclists_base",
        "rnglists_base",
        "GNU_addr_base",
        "GNU_ranges_base",
    )
)


@dataclass(slots=True)
class UnitContext:
    """What reading a unit's values needs: the object, the unit, its line
    table's files. A split unit reads strings from the `.dwo` sections, and
    addresses and the line table through its skeleton."""

    obj: ElfObject
    unit: Unit
    files: list[LineFile | None] | None

    def string(self, form: int, value: object) -> bytes:
        if isinstance(value, bytes):
            return value
        assert isinstance(value, int)
        if form == FORM["strp"]:
            return Cursor(self.obj.sections.get(".debug_str", b""), value).cstring()
        if form == FORM["line_strp"]:
            return Cursor(
                self.obj.sections.get(".debug_line_str", b""), value
            ).cstring()
        if self.unit.split:
            # The offsets of a split unit start after version 5's header.
            base = 8 if self.unit.version >= 5 else 0
            suffix = ".dwo"
        else:
            base = unit_base(self.unit, AT["str_offsets_base"]) or 8
            suffix = ""
        offsets = self.obj.sections.get(f".debug_str_offsets{suffix}", b"")
        offset = Cursor(offsets, base + 4 * value).fixed(4)
        strings = self.obj.sections.get(f".debug_str{suffix}", b"")
        return Cursor(strings, offset).cstring()

    def address(self, form: int, value: object) -> Target | int:
        if isinstance(value, Target):
            return value
        assert isinstance(value, int)
        if form in _ADDRX_FORMS:
            owner = self.unit.skeleton or self.unit
            base = unit_base(owner, AT["addr_base"])
            if base is None:
                base = unit_base(owner, AT["GNU_addr_base"])
            if base is None:
                base = 8 if owner.version >= 5 else 0
            place = base + self.unit.address_size * value
            target = self.obj.targets.get(".debug_addr", {}).get(place)
            if target is not None:
                return target
            return Cursor(self.obj.sections.get(".debug_addr", b""), place).fixed(
                self.unit.address_size
            )
        return value

    def describe_address(self, value: Target | int) -> str:
        if isinstance(value, Target):
            return self.obj.describe(value)
        return f"0x{value:x}"


def file_path(entry: LineFile) -> bytes:
    """A line table file's path: its name in its directory, which
    assemblers split differently."""
    if entry.name.startswith(b"/") or not entry.directory:
        return entry.name
    return entry.directory.rstrip(b"/") + b"/" + entry.name


def _quote(data: bytes) -> str:
    text = data.decode("utf-8", "backslashreplace")
    return '"' + text.replace("\\", "\\\\").replace('"', '\\"') + '"'


def _name(die: DIE, ctx: UnitContext) -> bytes | None:
    attribute = die.get(AT["name"])
    if attribute is None or attribute.form not in _STRING_FORMS:
        return None
    return ctx.string(attribute.form, attribute.value)


def describe_reference(die: DIE | None, ctx: UnitContext, depth: int = 0) -> str:
    if die is None:
        return "<invalid reference>"
    text = TAG.name(die.tag)
    name = _name(die, ctx)
    if name is not None:
        return f"{text} {_quote(name)}"
    if depth >= 6:
        return text
    referenced = die.get(AT["type"])
    if referenced is not None and referenced.form in _REFERENCE_FORMS:
        assert isinstance(referenced.value, int)
        target = ctx.unit.dies.get(referenced.value)
        return f"{text} -> {describe_reference(target, ctx, depth + 1)}"
    return text


def decode_expression(block: bytes, start: int, ctx: UnitContext) -> str:
    """The operations of a DWARF expression whose bytes start at offset
    `start` of the unit's `.debug_info` section."""
    cursor = Cursor(block)
    parts: list[str] = []
    section = ".debug_info.dwo" if ctx.unit.split else ".debug_info"
    targets = ctx.obj.targets.get(section, {})
    while cursor.position < len(block):
        opcode = cursor.fixed(1)
        if OP["reg0"] <= opcode < OP["reg0"] + 32:
            parts.append(f"DW_OP_reg{opcode - OP['reg0']}")
            continue
        if OP["breg0"] <= opcode < OP["breg0"] + 32:
            parts.append(f"DW_OP_breg{opcode - OP['breg0']} {cursor.sleb()}")
            continue
        if OP["lit0"] <= opcode < OP["lit0"] + 32:
            parts.append(f"DW_OP_lit{opcode - OP['lit0']}")
            continue
        name = OP.name(opcode)
        if opcode == OP["addr"]:
            place = start + cursor.position
            value = cursor.fixed(ctx.unit.address_size)
            target = targets.get(place)
            parts.append(f"{name} {ctx.describe_address(target or value)}")
        elif opcode in (OP["const8u"], OP["const4u"]):
            place = start + cursor.position
            value = cursor.fixed(8 if opcode == OP["const8u"] else 4)
            target = targets.get(place)
            parts.append(f"{name} {ctx.describe_address(target) if target else value}")
        elif opcode in (OP["const1u"], OP["const1s"]):
            parts.append(f"{name} {cursor.fixed(1)}")
        elif opcode in (OP["const2u"], OP["const2s"]):
            parts.append(f"{name} {cursor.fixed(2)}")
        elif opcode in (OP["plus_uconst"], OP["constu"], OP["regx"], OP["piece"]):
            parts.append(f"{name} {cursor.uleb()}")
        elif opcode in (OP["consts"], OP["fbreg"]):
            parts.append(f"{name} {cursor.sleb()}")
        elif opcode in (
            OP["addrx"],
            OP["constx"],
            OP["GNU_addr_index"],
            OP["GNU_const_index"],
        ):
            index = cursor.uleb()
            parts.append(
                f"{name} {ctx.describe_address(ctx.address(FORM['addrx'], index))}"
            )
        elif opcode == OP["entry_value"]:
            size = cursor.uleb()
            inner = cursor.take(size)
            parts.append(f"{name}({decode_expression(inner, -(1 << 40), ctx)})")
        elif opcode == OP["deref_size"]:
            parts.append(f"{name} {cursor.fixed(1)}")
        elif opcode == OP["bit_piece"]:
            parts.append(f"{name} {cursor.uleb()} {cursor.uleb()}")
        elif opcode == OP["implicit_value"]:
            size = cursor.uleb()
            parts.append(f"{name} {cursor.take(size).hex()}")
        else:
            parts.append(name)
    return ", ".join(parts)


def _low_pc(die: DIE, ctx: UnitContext) -> Target | int | None:
    attribute = die.get(AT["low_pc"])
    if attribute is None:
        return None
    return ctx.address(attribute.form, attribute.value)


def format_value(die: DIE, index: int, ctx: UnitContext) -> str:
    attribute = die.attributes[index]
    name, form, value = attribute.name, attribute.form, attribute.value
    if name in _BASES:
        return "<base>"
    if name == AT["GNU_dwo_id"]:
        # A hash of the unit, which changes with anything in it.
        return "<dwo id>"
    if form in _STRING_FORMS:
        return _quote(ctx.string(form, value))
    if form == FORM["flag_present"] or (form == FORM["flag"] and value):
        return "true"
    if form == FORM["flag"]:
        return "false"
    if form in _REFERENCE_FORMS:
        assert isinstance(value, int)
        return "-> " + describe_reference(ctx.unit.dies.get(value), ctx)
    if form == FORM["addr"] or form in _ADDRX_FORMS:
        return ctx.describe_address(ctx.address(form, value))
    if name == AT["high_pc"] and isinstance(value, int):
        low = _low_pc(die, ctx)
        if isinstance(low, Target) and value:
            end = Target(low.section, low.offset + value)
            function = ctx.obj.function_end(end)
            if function is not None:
                return f"end of {function}"
            return f"{ctx.obj.describe(low)} + {value}"
        return f"low_pc + {value}"
    if name == AT["stmt_list"]:
        return "<line table>"
    if name == AT["ranges"]:
        return _ranges(attribute.form, value, ctx)
    if name == AT["const_value"] and isinstance(value, bytes):
        return f"<{value.hex(' ')}>"
    if form in _BLOCK_PREFIX or form in (FORM["exprloc"], FORM["block"]):
        assert isinstance(value, bytes)
        prefix = _BLOCK_PREFIX.get(form) or len(uleb128(len(value)))
        return "(" + decode_expression(value, attribute.offset + prefix, ctx) + ")"
    if name in (AT["location"], AT["frame_base"]) and form in (
        FORM["sec_offset"],
        FORM["loclistx"],
    ):
        return "<location list>"
    if name in (AT["decl_file"], AT["call_file"]) and isinstance(value, int):
        files = ctx.files
        if files is not None and 0 <= value < len(files) and files[value] is not None:
            entry = files[value]
            assert entry is not None
            return _quote(file_path(entry))
        return f"<file {value}>"
    if name in _ENUMERATED and isinstance(value, int):
        return _ENUMERATED[name].name(value)
    if isinstance(value, Target):
        return ctx.describe_address(value)
    if isinstance(value, bytes):
        return value.hex()
    return str(value)


def _ranges(form: int, value: object, ctx: UnitContext) -> str:
    assert isinstance(value, int)
    unit = ctx.unit
    size = unit.address_size
    pieces: list[str] = []
    if unit.version < 5:
        section, targets = ".debug_ranges", ctx.obj.targets.get(".debug_ranges", {})
        data = ctx.obj.sections.get(section, b"")
        cursor = Cursor(data, value)
        while True:
            place = cursor.position
            begin = cursor.fixed(size)
            end = cursor.fixed(size)
            if begin == 0 and end == 0 and place not in targets:
                break
            pieces.append(_range(targets.get(place), targets.get(place + size), ctx))
        return "[" + ", ".join(pieces) + "]"
    if form == FORM["rnglistx"]:
        return f"<range list {value}>"
    data = ctx.obj.sections.get(".debug_rnglists", b"")
    targets = ctx.obj.targets.get(".debug_rnglists", {})
    cursor = Cursor(data, value)
    while True:
        kind = cursor.fixed(1)
        if kind == 0:
            break
        if kind == 6:  # start_end
            place = cursor.position
            cursor.fixed(size)
            cursor.fixed(size)
            pieces.append(_range(targets.get(place), targets.get(place + size), ctx))
        elif kind == 7:  # start_length
            place = cursor.position
            cursor.fixed(size)
            length = cursor.uleb()
            begin = targets.get(place)
            end = Target(begin.section, begin.offset + length) if begin else None
            pieces.append(_range(begin, end, ctx))
        else:
            return f"<range list with entry kind {kind}>"
    return "[" + ", ".join(pieces) + "]"


def _range(begin: Target | None, end: Target | None, ctx: UnitContext) -> str:
    if begin is None or end is None:
        return "<unrelocated range>"
    function = ctx.obj.function_end(end)
    closing = f"end of {function}" if function else ctx.obj.describe(end)
    return f"{ctx.obj.describe(begin)} to {closing}"


def unit_context(obj: ElfObject, unit: Unit) -> UnitContext:
    files = None
    # A split unit's DW_AT_decl_file indexes its skeleton's line table.
    statement = (unit.skeleton or unit).die.get(AT["stmt_list"])
    if statement is not None and isinstance(statement.value, int):
        try:
            files = read_line_files(obj, statement.value)
        except DwarfError:
            files = None
    return UnitContext(obj, unit, files)


def dump_die(die: DIE, ctx: UnitContext, depth: int, lines: list[str]) -> None:
    indent = "  " * depth
    lines.append(f"{indent}{TAG.name(die.tag)}")
    for index, attribute in enumerate(die.attributes):
        lines.append(
            f"{indent}  {AT.name(attribute.name)} {format_value(die, index, ctx)}"
        )
    for child in die.children:
        dump_die(child, ctx, depth + 1, lines)


def dump_units(obj: ElfObject, units: list[Unit]) -> list[str]:
    lines: list[str] = []
    for unit in units:
        ctx = unit_context(obj, unit)
        kind = "unit"
        if unit.split:
            kind = (
                "split unit" if unit.skeleton is not None else "split unit, no skeleton"
            )
        elif unit.dwo_id is not None:
            kind = "skeleton unit"
        lines.append(f"{kind} DWARF {unit.version}, {unit.address_size}-byte addresses")
        if ctx.files is not None:
            names = ", ".join(
                _quote(file_path(entry)) + (" md5" if entry.md5 else "")
                for entry in ctx.files
                if entry is not None
            )
            lines.append(f"line table files: {names}")
        dump_die(unit.die, ctx, 0, lines)
    return lines
