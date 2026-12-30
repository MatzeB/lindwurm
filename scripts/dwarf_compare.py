#!/usr/bin/env python3
"""Compare our DWARF with llc's, and check that debug info does not change
our code (doc/debug_info.md, "Differential check against llc").

    nice -n 19 python scripts/dwarf_compare.py --llvm-bin DIR [--debugify]
        [--split-dwarf] FILE.ll...

DIR holds the pinned LLVM's `llc`, `opt`, `clang` and `llvm-dwarfdump`
(`nix build .#bench-llvm23`). For each input, with `--debugify` after
`opt -passes=debugify` gave it debug info:

1. **Code**: our assembly of the input and of the input without its debug
   info (`cg_test.py --strip-debug-info`, of opt's output for
   `--debugify`, since opt's printing alone may change what we compile)
   must be the same once `.file`, `.loc`, the function begin labels and
   the debug sections are left out; so must our assembly of `opt
   --strip-debug`'s output, which shares no code with our stripping.
2. **Acceptance**: GNU as and LLVM's assembler take our output, and
   `llvm-dwarfdump --verify` and our verifier (debuginfo/verify.py) find no
   error in the object.
3. **llc**: the DIE trees of our object and of llc's (`-O3
   -relocation-model=pic`) are reduced to what milestone 1 writes, then
   compared: llc's DIEs and attributes of later milestones go (locations
   of parameters, frame bases, call sites, local variables but not static
   ones, labels and inlined subroutines; what a lexical block declares
   counts as its function's), as do the unit's code range, which the
   subprograms' cover, and the string offset and address table bases.
   Types only those removed DIEs used go from both sides. The unit's
   children compare as a set, all other children in order, attributes as a
   set.

With `--split-dwarf` both compilers write split DWARF under one `.dwo`
name (`--split-dwarf-file`, llc's `-split-dwarf-file`); step 2 also has
LLVM's assembler move the `.dwo` sections into a `.dwo` file, which must
verify and have no relocations, and step 3 compares the skeletons and the
full units, each assembled into one object.

The last line counts inputs that compared equal, differed, or failed a
step; `-v` prints each difference.
"""

from __future__ import annotations

import argparse
import difflib
import re
import shutil
import subprocess
import sys
import tempfile
from collections import Counter
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent.parent))

from debuginfo.dump import UnitContext, format_value, unit_context
from debuginfo.dwarf import AT, OP, TAG
from debuginfo.reader import DIE, DwarfError, ElfObject, read_object, read_units
from debuginfo.verify import code_lines, verify_units
from passes.version import IDENT

ROOT = Path(__file__).resolve().parent.parent
TIMEOUT = 600
# An address in a section without a symbol, or at an assembler-local one
# (a private string, whose symbol llc's mergeable section keeps).
_SECTION_ADDRESS = re.compile(r"\.L[\w.$]+(\+\d+)?|\.[\w.]+\+0x[0-9a-f]+")

# What llc writes that milestone 1 does not, by tag and by attribute.
_LATER_TAGS = frozenset(
    TAG[name]
    for name in (
        "lexical_block",
        "inlined_subroutine",
        "call_site",
        "call_site_parameter",
        "GNU_call_site",
        "GNU_call_site_parameter",
        "label",
    )
)
# The first operation of a location that is an address: a static variable
# of a function, which is not a local variable.
_ADDRESS_OPERATIONS = frozenset((OP["addr"], OP["addrx"], OP["GNU_addr_index"]))
_LATER_ATTRIBUTES = frozenset(
    AT[name]
    for name in (
        "frame_base",
        "call_all_calls",
        "call_all_tail_calls",
        "GNU_all_call_sites",
        "GNU_all_tail_call_sites",
        "GNU_pubnames",
        "str_offsets_base",
        "addr_base",
        "loclists_base",
        "rnglists_base",
        "APPLE_optimized",
        "low_pc",
        "high_pc",
        "ranges",
    )
)
# Attributes kept on a subprogram although _LATER_ATTRIBUTES lists them.
_CODE_RANGE = frozenset(AT[name] for name in ("low_pc", "high_pc"))
_TYPE_TAGS = frozenset(
    TAG[name]
    for name in (
        "array_type",
        "class_type",
        "enumeration_type",
        "pointer_type",
        "reference_type",
        "rvalue_reference_type",
        "structure_type",
        "subroutine_type",
        "template_alias",
        "typedef",
        "union_type",
        "ptr_to_member_type",
        "base_type",
        "const_type",
        "volatile_type",
        "restrict_type",
        "atomic_type",
        "unspecified_type",
    )
)


def _errors(result: subprocess.CompletedProcess[str]) -> list[str]:
    """The lines of a failed tool's messages worth showing, without the
    warnings the Nix compiler wrapper adds."""
    lines = [
        line
        for line in result.stderr.splitlines()
        if line.strip() and "argument unused during compilation" not in line
    ]
    return lines[:3]


def _run(command: list[str]) -> subprocess.CompletedProcess[str]:
    return subprocess.run(
        command,
        capture_output=True,
        text=True,
        timeout=TIMEOUT,
        check=False,
    )


class _Tree:
    """One object's units, reduced for comparison."""

    def __init__(self, obj: ElfObject, ours: bool) -> None:
        self.obj = obj
        self.units = read_units(obj)
        self.ours = ours

    def canonical(self) -> list[str]:
        result = []
        for unit in self.units:
            ctx = unit_context(self.obj, unit)
            keep = self._reachable(unit.die, ctx)
            children = sorted(
                self._text(child, ctx, keep, 1)
                for child in unit.die.children
                if child in keep
            )
            result.append(self._header(unit.die, ctx) + "".join(children))
        return result

    def _dropped(self, die: DIE) -> bool:
        if die.tag in _LATER_TAGS:
            return True
        parent = die.parent
        # Local variables come with milestone 3, the static ones are here.
        return (
            die.tag == TAG["variable"]
            and parent is not None
            and parent.tag in (TAG["subprogram"], TAG["lexical_block"])
            and not _is_static(die)
        )

    def _references(self, die: DIE) -> list[int]:
        return [
            attribute.value
            for attribute in die.attributes
            if isinstance(attribute.value, int)
            and attribute.form in (0x11, 0x12, 0x13, 0x14, 0x15)
            and attribute.name != AT["sibling"]
        ]

    def _reachable(self, root: DIE, ctx: UnitContext) -> set[DIE]:
        """The DIEs that stay: those not dropped, with types only when a
        DIE that stays refers to them (enumerations always stay)."""
        keep: set[DIE] = set()
        work: list[DIE] = []
        self._roots(root, keep, work)
        while work:
            die = work.pop()
            # A DIE's parents and children stay with it.
            parent = die.parent
            while parent is not None and parent is not root:
                self._visit(parent, keep, work)
                parent = parent.parent
            if die.tag != TAG["namespace"]:
                for child in die.children:
                    self._visit(child, keep, work)
            referring = [die]
            origin = die.get(AT["abstract_origin"])
            if origin is not None and isinstance(origin.value, int):
                target = ctx.unit.dies.get(origin.value)
                if target is not None:
                    referring.append(target)
            for source in referring:
                for offset in self._references(source):
                    target = ctx.unit.dies.get(offset)
                    if target is not None:
                        self._visit(target, keep, work)
        return keep

    def _visit(self, die: DIE, keep: set[DIE], work: list[DIE]) -> None:
        if die in keep or self._dropped(die):
            return
        keep.add(die)
        work.append(die)

    def _roots(self, die: DIE, keep: set[DIE], work: list[DIE]) -> None:
        for child in die.children:
            if self._dropped(child):
                continue
            if child.tag in _TYPE_TAGS and child.tag != TAG["enumeration_type"]:
                continue
            if child.tag == TAG["namespace"]:
                self._roots(child, keep, work)
                continue
            # Declarations of called functions come with call sites.
            if child.tag == TAG["subprogram"] and child.get(AT["declaration"]):
                continue
            self._visit(child, keep, work)

    def _header(self, die: DIE, ctx: UnitContext) -> str:
        return self._attributes(die, ctx, set(), 0)

    def _attributes(
        self, die: DIE, ctx: UnitContext, keep: set[DIE], depth: int
    ) -> str:
        pairs = []
        dies = [die]
        origin = die.get(AT["abstract_origin"])
        if origin is not None and isinstance(origin.value, int):
            target = ctx.unit.dies.get(origin.value)
            if target is not None:
                dies.append(target)
        seen: set[int] = set()
        for source in dies:
            for index, attribute in enumerate(source.attributes):
                name = attribute.name
                if name in seen or name in (AT["abstract_origin"], AT["inline"]):
                    continue
                if name in _LATER_ATTRIBUTES and not (
                    die.tag == TAG["subprogram"] and name in _CODE_RANGE
                ):
                    continue
                if name == AT["location"] and die.tag == TAG["formal_parameter"]:
                    continue
                if name == AT["const_value"] and die.tag == TAG["formal_parameter"]:
                    continue
                seen.add(name)
                value = format_value(source, index, ctx)
                if name == AT["producer"] and self.ours:
                    # We name ourselves after the front end, which llc keeps.
                    value = value.replace(f" ({IDENT})", "")
                if name == AT["high_pc"]:
                    # The function's end, or llc's empty function where we
                    # write a trap: code, not debug info.
                    low = die.get(AT["low_pc"])
                    own = (
                        format_value(die, die.attributes.index(low), ctx)
                        if low is not None
                        else None
                    )
                    if value in (f"end of {own}", "low_pc + 0"):
                        value = "<end of the function>"
                # Encodings and data placement are not what is compared.
                value = value.replace("DW_OP_addrx ", "DW_OP_addr ")
                value = _SECTION_ADDRESS.sub("<unnamed data>", value)
                pairs.append(f"{AT.name(name)}={value}")
        pairs.sort()
        indent = "  " * depth
        return f"{indent}{TAG.name(die.tag)} " + " ".join(pairs) + "\n"

    def _text(self, die: DIE, ctx: UnitContext, keep: set[DIE], depth: int) -> str:
        return self._attributes(die, ctx, keep, depth) + self._children(
            die, ctx, keep, depth + 1
        )

    def _children(self, die: DIE, ctx: UnitContext, keep: set[DIE], depth: int) -> str:
        """The children's text; lexical blocks come with milestone 4, and
        what is declared in one counts as its function's."""
        text = ""
        for child in die.children:
            if child in keep:
                text += self._text(child, ctx, keep, depth)
            elif child.tag == TAG["lexical_block"]:
                text += self._children(child, ctx, keep, depth)
        return text


def _is_static(variable: DIE) -> bool:
    location = variable.get(AT["location"])
    value = location.value if location is not None else None
    return isinstance(value, bytes) and bool(value) and value[0] in _ADDRESS_OPERATIONS


def _label(text: str) -> str:
    first = text.splitlines()[0].strip()
    return first if len(first) < 160 else first[:157] + "..."


def compare(ours: ElfObject, theirs: ElfObject) -> list[str]:
    """The differences between the reduced trees, as lines."""
    mine = _Tree(ours, True).canonical()
    llc = _Tree(theirs, False).canonical()
    if len(mine) != len(llc):
        return [f"{len(mine)} units, llc {len(llc)}"]
    differences = []
    for unit_mine, unit_llc in zip(mine, llc, strict=True):
        header_mine, *children_mine = _split_children(unit_mine)
        header_llc, *children_llc = _split_children(unit_llc)
        if header_mine != header_llc:
            differences.append(
                f"unit: {header_mine.strip()} | llc: {header_llc.strip()}"
            )
        counts = Counter(children_mine)
        counts.subtract(Counter(children_llc))
        only_llc = {_label(text): text for text, count in counts.items() if count < 0}
        for text, count in counts.items():
            if count <= 0:
                continue
            label = _label(text)
            other = only_llc.pop(label, None)
            if other is None:
                differences.append(f"only ours: {label}")
                continue
            differences.append(f"differs: {label}")
            differences.extend(
                difflib.unified_diff(
                    other.splitlines(),
                    text.splitlines(),
                    "llc",
                    "ours",
                    lineterm="",
                    n=0,
                )
            )
        differences.extend(f"only llc:  {label}" for label in only_llc)
    return differences


def _split_children(text: str) -> list[str]:
    """The unit's own line, then each top-level child's subtree."""
    lines = text.splitlines(keepends=True)
    parts = [lines[0]]
    for line in lines[1:]:
        if line.startswith("  ") and not line.startswith("    "):
            parts.append(line)
        else:
            parts[-1] += line
    return parts


def check(path: Path, args: argparse.Namespace, work: Path) -> tuple[str, list[str]]:
    """The input's outcome ("same", "differs" or the failed step) and the
    details."""
    llvm = args.llvm_bin
    source = path
    if args.debugify:
        source = work / "debugified.ll"
        result = _run(
            [str(llvm / "opt"), "-S", "-passes=debugify", str(path), "-o", str(source)]
        )
        if result.returncode != 0:
            return "opt failed", [
                result.stderr.strip().splitlines()[-1:][0]
                if result.stderr.strip()
                else ""
            ]
    ours = work / "ours.s"
    split = [f"--split-dwarf-file={_DWO_NAME}"] if args.split_dwarf else []
    result = _run(
        [sys.executable, str(ROOT / "cg_test.py"), str(source), *split, "-o", str(ours)]
    )
    if result.returncode != 0:
        return "llpc failed", result.stderr.strip().splitlines()[-1:]
    stripped = work / "stripped.s"
    command = [
        sys.executable,
        str(ROOT / "cg_test.py"),
        str(source),
        "--strip-debug-info",
        "-o",
        str(stripped),
    ]
    result = _run(command)
    if result.returncode != 0:
        return "llpc failed without debug info", result.stderr.strip().splitlines()[-1:]
    if code_lines(ours.read_text()) != code_lines(stripped.read_text()):
        diff = list(
            difflib.unified_diff(
                code_lines(stripped.read_text()),
                code_lines(ours.read_text()),
                "without debug info",
                "with debug info",
                lineterm="",
                n=1,
            )
        )
        return "code changed", diff[:40]
    # Our stripping shares its code with the pipeline's, so a debug use it
    # leaves behind changes both alike: opt's stripping is the second witness.
    opt_stripped = work / "opt_stripped.ll"
    result = _run(
        [
            str(llvm / "opt"),
            "-S",
            "--strip-debug",
            str(source),
            "-o",
            str(opt_stripped),
        ]
    )
    if result.returncode != 0:
        return "opt --strip-debug failed", result.stderr.strip().splitlines()[-1:]
    reference = work / "opt_stripped.s"
    result = _run(
        [
            sys.executable,
            str(ROOT / "cg_test.py"),
            str(opt_stripped),
            "-o",
            str(reference),
        ]
    )
    if result.returncode != 0:
        return (
            "llpc failed on opt's stripped input",
            result.stderr.strip().splitlines()[-1:],
        )
    if code_lines(ours.read_text()) != code_lines(reference.read_text()):
        diff = list(
            difflib.unified_diff(
                code_lines(reference.read_text()),
                code_lines(ours.read_text()),
                "opt --strip-debug",
                "with debug info",
                lineterm="",
                n=1,
            )
        )
        return "code changed against opt's stripping", diff[:40]
    # opt has normalized the input header even for handwritten IR.
    header = re.search(
        rb'^target triple = "([^"]+)"', opt_stripped.read_bytes(), re.MULTILINE
    )
    triple = header[1].decode() if header else "x86_64-unknown-linux-gnu"
    arm = triple.startswith(("aarch64-", "arm64-"))
    mc = [str(llvm / "llvm-mc"), "-filetype=obj", f"-triple={triple}"]
    if arm:
        mc.append("-mattr=+v9a")
    assemble = mc if arm else [str(llvm / "clang"), "-c", "-x", "assembler"]
    macho = ".subsections_via_symbols" in ours.read_text()
    if macho and not arm:
        # Mach-O output has no debug info yet; its code was checked.
        return "same code (Mach-O, no DWARF yet)", []
    gas = shutil.which("as")
    if gas is not None and not arm:
        result = _run([gas, "--64", "-o", str(work / "gas.o"), str(ours)])
        if result.returncode != 0:
            return "GNU as failed", _errors(result)
        try:
            gas_obj = read_object((work / "gas.o").read_bytes())
            errors = verify_units(gas_obj, read_units(gas_obj))
        except DwarfError as error:
            errors = [str(error)]
        if errors:
            return "verifier (GNU as)", errors[:10]
    our_object = work / "ours.o"
    result = _run([*assemble, str(ours), "-o", str(our_object)])
    if result.returncode != 0:
        return "LLVM assembler failed", _errors(result)
    result = _run([str(llvm / "llvm-dwarfdump"), "--verify", str(our_object)])
    if result.returncode != 0:
        errors = [line for line in result.stdout.splitlines() if "error" in line]
        return "llvm-dwarfdump --verify", errors[:10]
    if args.split_dwarf:
        failure = _check_dwo_file(llvm, ours, work, mc)
        if failure is not None:
            return failure
    llc_assembly = work / "llc.s"
    result = _run(
        [
            str(llvm / "llc"),
            "-O3",
            "-relocation-model=pic",
            *(f"-split-dwarf-file={_DWO_NAME}" for _ in split),
            # One address per function, as ours: llc shares one base
            # address among the functions of a section by default.
            *("-minimize-addr-in-v5=Disabled" for _ in split),
            str(source),
            "-o",
            str(llc_assembly),
        ]
    )
    if result.returncode != 0:
        return "same (llc failed)", []
    llc_object = work / "llc.o"
    result = _run(
        [
            *assemble,
            str(llc_assembly),
            "-o",
            str(llc_object),
        ]
    )
    if result.returncode != 0:
        return "same (llc's assembly failed)", []
    try:
        if macho:
            return _compare_macho(llvm, our_object, llc_object)
        mine = read_object(our_object.read_bytes())
        verify = verify_units(mine, read_units(mine))
        if verify:
            return "verifier", verify[:10]
        differences = compare(mine, read_object(llc_object.read_bytes()))
    except DwarfError as error:
        return "reader failed", [str(error)]
    return ("differs", differences) if differences else ("same", [])


def _macho_entries(llvm: Path, obj: Path) -> list[str]:
    """Compare the named types, members, subprograms and global variables
    without needing a second object reader. Ignore addresses and DIE order."""
    result = _run([str(llvm / "llvm-dwarfdump"), "--debug-info", str(obj)])
    if result.returncode:
        raise DwarfError(result.stderr)
    entries = []
    for die in re.split(r"(?m)^0x[0-9a-f]+: ", result.stdout)[1:]:
        tag = die.split()[0]
        if not tag.endswith("_type") and tag not in (
            "DW_TAG_member",
            "DW_TAG_enumerator",
            "DW_TAG_typedef",
            "DW_TAG_subprogram",
            "DW_TAG_compile_unit",
            "DW_TAG_variable",
        ):
            continue
        if tag == "DW_TAG_variable" and len(die) - len(die.lstrip()) > 2:
            continue
        fields = re.findall(
            r"DW_AT_(name|type|byte_size|encoding|data_member_location|const_value)\s+\((.*)\)",
            die,
        )
        if not any(key == "name" for key, _ in fields):
            continue
        attrs = []
        for key, value in fields:
            if key == "type":
                value = re.sub(r"^0x[0-9a-f]+ *", "", value)
            attrs.append(f"{key}={value}")
        entries.append(tag + " " + " ".join(sorted(attrs)))
    return sorted(entries)


def _compare_macho(llvm: Path, ours: Path, reference: Path) -> tuple[str, list[str]]:
    mine = _macho_entries(llvm, ours)
    theirs = _macho_entries(llvm, reference)
    if mine == theirs:
        return "same", []
    return "differs", list(
        difflib.unified_diff(theirs, mine, "llc", "ours", lineterm="")
    )[:40]


_DWO_NAME = "out.dwo"


def _check_dwo_file(
    llvm: Path, assembly: Path, work: Path, mc: list[str]
) -> tuple[str, list[str]] | None:
    """Have LLVM's assembler write the `.dwo` file as clang's
    `-gsplit-dwarf` does: both files must verify, the object must keep no
    full unit and the `.dwo` file must have no relocations."""
    obj, dwo = work / "split.o", work / "split.dwo"
    result = _run(
        [
            *mc,
            f"-split-dwarf-file={dwo}",
            str(assembly),
            "-o",
            str(obj),
        ]
    )
    if result.returncode != 0:
        return "llvm-mc --split-dwarf-file failed", _errors(result)
    for path in (obj, dwo):
        result = _run([str(llvm / "llvm-dwarfdump"), "--verify", str(path)])
        if result.returncode != 0:
            errors = [line for line in result.stdout.splitlines() if "error" in line]
            return f"llvm-dwarfdump --verify ({path.suffix})", errors[:10]
    try:
        skeleton = read_object(obj.read_bytes())
        split = read_object(dwo.read_bytes())
    except DwarfError as error:
        return "reader failed (.dwo)", [str(error)]
    if any(name.endswith(".dwo") for name in skeleton.sections):
        return ".dwo sections left in the object", []
    if split.relocated:
        return ".dwo file has relocations", sorted(split.relocated)
    return None


def main() -> None:
    parser = argparse.ArgumentParser(description=__doc__.split("\n\n")[0])
    parser.add_argument("inputs", nargs="+", type=Path)
    parser.add_argument("--llvm-bin", type=Path, required=True)
    parser.add_argument("--debugify", action="store_true")
    parser.add_argument("--split-dwarf", action="store_true")
    parser.add_argument("-v", "--verbose", action="store_true")
    args = parser.parse_args()
    outcomes: Counter[str] = Counter()
    for path in args.inputs:
        with tempfile.TemporaryDirectory() as directory:
            try:
                outcome, details = check(path, args, Path(directory))
            except subprocess.TimeoutExpired:
                outcome, details = "timeout", []
        outcomes[outcome] += 1
        print(f"{path}: {outcome}", flush=True)
        if args.verbose or outcome not in ("same", "differs"):
            for line in details:
                print(f"    {line}", flush=True)
        elif outcome == "differs":
            for line in details[:8]:
                print(f"    {line}", flush=True)
    print(
        ", ".join(f"{count} {outcome}" for outcome, count in sorted(outcomes.items()))
    )


if __name__ == "__main__":
    main()
