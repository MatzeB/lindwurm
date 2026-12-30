"""Structural checks of the DWARF the reader read (doc/debug_info.md, "The
verifier"):

- each unit's length matches its DIEs, children lists are terminated (the
  reader notes what it finds);
- the forms are valid for the unit's version;
- every reference lands on a DIE of its unit, `DW_AT_type` on a type and
  `DW_AT_specification` on a declaration;
- strings start inside `.debug_str` at the start of a string;
- `DW_AT_decl_file` indexes the unit's line table;
- each subprogram's range lies in its section and in its unit's range, and
  no two subprograms overlap;
- split DWARF: each full unit of `.debug_info.dwo` has a skeleton with its
  DWO ID, and no `.dwo` section has relocations.

    errors = verify_units(obj, units)   # [] when all hold
    text = dump_object(Path("a.o").read_bytes())   # the dump, then errors
"""

from __future__ import annotations

from itertools import pairwise

from .dump import UnitContext, dump_units, format_value, unit_context
from .dwarf import AT, FORM, TAG
from .reader import (
    DIE,
    Cursor,
    DwarfError,
    ElfObject,
    Target,
    Unit,
    read_object,
    read_units,
)

# Forms that version 5 introduced.
_VERSION_5_FORMS = frozenset(
    FORM[name]
    for name in (
        "strx",
        "addrx",
        "ref_sup4",
        "strp_sup",
        "data16",
        "line_strp",
        "implicit_const",
        "loclistx",
        "rnglistx",
        "ref_sup8",
        "strx1",
        "strx2",
        "strx3",
        "strx4",
        "addrx1",
        "addrx2",
        "addrx3",
        "addrx4",
    )
)
_REFERENCES = frozenset(
    FORM[name] for name in ("ref1", "ref2", "ref4", "ref8", "ref_udata")
)
_TYPES = frozenset(
    TAG[name]
    for name in (
        "array_type",
        "class_type",
        "enumeration_type",
        "pointer_type",
        "reference_type",
        "string_type",
        "structure_type",
        "subroutine_type",
        "typedef",
        "union_type",
        "ptr_to_member_type",
        "set_type",
        "subrange_type",
        "base_type",
        "const_type",
        "file_type",
        "packed_type",
        "volatile_type",
        "restrict_type",
        "interface_type",
        "unspecified_type",
        "shared_type",
        "rvalue_reference_type",
        "template_alias",
        "coarray_type",
        "dynamic_type",
        "atomic_type",
        "immutable_type",
        "LLVM_ptrauth_type",
    )
)


def _walk(die: DIE) -> list[DIE]:
    result = [die]
    for child in die.children:
        result.extend(_walk(child))
    return result


def _code_range(die: DIE, ctx: UnitContext) -> tuple[Target, int] | None:
    low = die.get(AT["low_pc"])
    high = die.get(AT["high_pc"])
    if low is None or high is None:
        return None
    begin = ctx.address(low.form, low.value)
    if not isinstance(begin, Target):
        return None
    if high.form == FORM["addr"]:
        if not isinstance(high.value, Target) or high.value.section != begin.section:
            return None
        return begin, high.value.offset - begin.offset
    assert isinstance(high.value, int)
    return begin, high.value


def verify_units(obj: ElfObject, units: list[Unit]) -> list[str]:
    errors: list[str] = [
        f"{section} has relocations"
        for section in sorted(obj.relocated)
        if section.endswith(".dwo")
    ]
    strings = obj.sections.get(".debug_str", b"")
    for unit in units:
        where = f"{'split ' if unit.split else ''}unit at 0x{unit.offset:x}"
        errors.extend(f"{where}: {problem}" for problem in unit.problems)
        tops = [TAG["compile_unit"], TAG["partial_unit"]]
        if unit.dwo_id is not None and not unit.split and unit.version >= 5:
            tops = [TAG["skeleton_unit"]]
        if unit.die.tag not in tops:
            errors.append(f"{where}: its top DIE is {TAG.name(unit.die.tag)}")
        if unit.split and unit.skeleton is None:
            errors.append(f"{where}: no skeleton unit has its DWO ID")
        ctx = unit_context(obj, unit)
        dies = _walk(unit.die)
        subprogram_ranges: list[tuple[Target, int, DIE]] = []
        for die in dies:
            name = f"{where}, DIE 0x{die.offset:x} {TAG.name(die.tag)}"
            if die.has_children and not die.children:
                # An empty children list is valid but wasteful; llc avoids it.
                errors.append(f"{name}: has an empty children list")
            for index, attribute in enumerate(die.attributes):
                label = f"{name} {AT.name(attribute.name)}"
                if unit.version < 5 and attribute.form in _VERSION_5_FORMS:
                    errors.append(f"{label}: {FORM.name(attribute.form)} needs DWARF 5")
                if attribute.form in _REFERENCES:
                    assert isinstance(attribute.value, int)
                    target = unit.dies.get(attribute.value)
                    if target is None:
                        errors.append(
                            f"{label}: refers to 0x{attribute.value:x}, which is no DIE"
                        )
                        continue
                    if attribute.name in (AT["type"], AT["containing_type"]) and (
                        target.tag not in _TYPES
                    ):
                        errors.append(f"{label}: refers to a {TAG.name(target.tag)}")
                    if attribute.name == AT["specification"] and (
                        target.get(AT["declaration"]) is None
                    ):
                        errors.append(
                            f"{label}: refers to a DIE that is no declaration"
                        )
                elif attribute.form == FORM["strp"]:
                    assert isinstance(attribute.value, int)
                    offset = attribute.value
                    if offset >= len(strings) or (offset and strings[offset - 1] != 0):
                        errors.append(
                            f"{label}: 0x{offset:x} is no string in .debug_str"
                        )
                elif attribute.name == AT["decl_file"]:
                    if ctx.files is None:
                        errors.append(f"{label}: the unit has no line table")
                    elif format_value(die, index, ctx).startswith("<file"):
                        errors.append(
                            f"{label}: no file {attribute.value} in the line table"
                        )
            if die.tag == TAG["subprogram"]:
                code = _code_range(die, ctx)
                if code is not None:
                    begin, length = code
                    size = len(obj.sections.get(begin.section, b""))
                    if begin.offset + length > size:
                        errors.append(f"{name}: its range ends beyond {begin.section}")
                    subprogram_ranges.append((begin, length, die))
        # A split unit's code is in its skeleton's range.
        owner = unit.skeleton or unit
        unit_range = _code_range(owner.die, unit_context(obj, owner))
        spans = _unit_spans(obj, owner, unit_range)
        for begin, length, die in subprogram_ranges:
            if spans is not None and not any(
                section == begin.section
                and low <= begin.offset
                and begin.offset + length <= high
                for section, low, high in spans
            ):
                errors.append(
                    f"{where}, DIE 0x{die.offset:x}: its range is outside the unit's"
                )
        ordered = sorted(
            subprogram_ranges, key=lambda item: (item[0].section, item[0].offset)
        )
        for (first, length, die), (second, _, other) in pairwise(ordered):
            if (
                first.section == second.section
                and first.offset + length > second.offset
            ):
                errors.append(
                    f"{where}: the ranges of DIEs 0x{die.offset:x} and "
                    f"0x{other.offset:x} overlap"
                )
    return errors


def _unit_spans(
    obj: ElfObject, unit: Unit, unit_range: tuple[Target, int] | None
) -> list[tuple[str, int, int]] | None:
    """The unit's code as (section, begin, end), None when it says none."""
    if unit_range is not None:
        begin, length = unit_range
        return [(begin.section, begin.offset, begin.offset + length)]
    ranges = unit.die.get(AT["ranges"])
    if ranges is None or not isinstance(ranges.value, int):
        return None
    size = unit.address_size
    spans: list[tuple[str, int, int]] = []
    if unit.version < 5:
        targets = obj.targets.get(".debug_ranges", {})
        cursor = Cursor(obj.sections.get(".debug_ranges", b""), ranges.value)
        while True:
            place = cursor.position
            cursor.fixed(size)
            cursor.fixed(size)
            begin, end = targets.get(place), targets.get(place + size)
            if begin is None or end is None:
                return spans
            spans.append((begin.section, begin.offset, end.offset))
    if ranges.form != FORM["sec_offset"]:
        return None
    targets = obj.targets.get(".debug_rnglists", {})
    cursor = Cursor(obj.sections.get(".debug_rnglists", b""), ranges.value)
    while (kind := cursor.fixed(1)) != 0:
        place = cursor.position
        if kind == 6:
            cursor.fixed(size)
            cursor.fixed(size)
            begin, end = targets.get(place), targets.get(place + size)
            if begin is not None and end is not None:
                spans.append((begin.section, begin.offset, end.offset))
        elif kind == 7:
            cursor.fixed(size)
            length = cursor.uleb()
            begin = targets.get(place)
            if begin is not None:
                spans.append((begin.section, begin.offset, begin.offset + length))
        else:
            return None
    return spans


def dump_object(data: bytes) -> str:
    """The dump of the object file `data` (dump.py), then the verifier's
    errors, each line `error: ...`."""
    try:
        obj = read_object(data)
        units = read_units(obj)
    except DwarfError as error:
        return f"error: {error}\n"
    lines = dump_units(obj, units)
    lines.extend(f"error: {problem}" for problem in verify_units(obj, units))
    return "".join(f"{line}\n" for line in lines)


def code_lines(assembly: str) -> list[str]:
    """The lines of `assembly` that debug information must not change:
    all but `.file`, `.loc`, the function begin labels and the debug
    sections, which the module writer puts last (doc/debug_info.md, "Debug
    info must not change code")."""
    lines = []
    for line in assembly.splitlines():
        if line.startswith((".section\t.debug_", ".section\t__DWARF,")):
            break
        if line.startswith(("\t.file\t", "\t.loc\t")):
            continue
        if line.startswith(
            (".Lfunc_begin", "Lfunc_begin", "Lfunc_end")
        ) and line.endswith(":"):
            continue
        lines.append(line)
    return lines
