"""`ModuleDebug`: the debug information of one module while it is emitted.

The module writer makes one for a module with compile units, lets each
function's emission write its line-table row, records the emitted
functions, and asks for the debug sections at the end (doc/debug_info.md):

    debug = ModuleDebug.create(module, target)   # None without debug info
    # split DWARF: a skeleton unit here, the rest in `.dwo` sections
    debug = ModuleDebug.create(module, target, split_dwarf_file=b"a.dwo")
    debug.begin_function(out, subprogram)        # .file, .loc at the entry
    debug.add_function(DebugFunction(...))
    debug.finish(out)                            # .debug_* sections

It owns the file table: the assembler builds `.debug_line` from the
`.file` directives written here, and `DW_AT_decl_file` indexes it.
"""

from __future__ import annotations

from collections.abc import Iterable
from typing import TextIO

from llvm_ir.globals import GlobalObject, GlobalVariable
from llvm_ir.metadata import MDNode, MDSpecializedNode, MDTuple, Metadata
from llvm_ir.metadata_kinds import MD_DBG
from llvm_ir.module import Module
from llvm_ir.transform import is_debug_instruction
from passes.version import IDENT

from .builder import DebugFunction, UnitBuilder, expression_operations, is_constant
from .die import Address, Constant, Die, Length, SectionOffset, String
from .dwarf import AT, FORM, LNCT, TAG
from .emit import SplitUnit, asm_string, ranges_label, write_split_units, write_units
from .metadata import DI, debug_units, dwarf_version, is_kind
from .target import DebugTarget


class UnsupportedDebugInfoError(ValueError):
    """Debug information the writer does not support, such as DWARF 3."""


class ModuleDebug:
    def __init__(
        self,
        module: Module,
        target: DebugTarget,
        units: list[MDNode],
        split_dwarf_file: bytes | None = None,
    ) -> None:
        self.module = module
        self.target = target
        # The `.dwo` file's name as the skeleton records it; None writes
        # no split DWARF.
        self.split_dwarf_file = split_dwarf_file
        self.version = dwarf_version(module)
        if self.version not in (4, 5):
            raise UnsupportedDebugInfoError(
                f"DWARF version {self.version} is not supported, only 4 and 5"
            )
        self.units = units
        # By the file's path: two DIFiles may name one file, an absolute
        # name with and without a directory, which LLVM's assembler takes
        # as one.
        self.files: dict[bytes, int] = {}
        self.pending: list[str] = []
        # Every file of the table: (index, directory, name, checksum).
        self.entries: list[tuple[int, bytes, bytes, str | None]] = []
        self.functions: list[DebugFunction] = []
        self.rows = 0
        self.has_line_table = False
        # Directives are streamed before their first .loc. Decide the
        # whole table's checksum format before writing any of them.
        files_have_md5 = True
        for file in _debug_files(module):
            if _md5(file) is None:
                files_have_md5 = False
        self.md5 = (
            bool(units)
            and self.version >= 5
            and all(_md5(DI(unit).node("file")) is not None for unit in units)
            and files_have_md5
        )

    @classmethod
    def create(
        cls,
        module: Module,
        target: DebugTarget,
        split_dwarf_file: bytes | None = None,
    ) -> ModuleDebug | None:
        units = [
            unit
            for unit in debug_units(module)
            if DI(unit).keyword("emissionKind") not in (None, "NoDebug")
        ]
        return cls(module, target, units, split_dwarf_file) if units else None

    # ------------------------------------------------------------ files

    def file_index(self, file: MDNode | None) -> int | None:
        """The line table's index of `file`, written as a `.file` directive
        before the next row or the debug sections."""
        if file is None or not is_kind(file, "DIFile"):
            return None
        if not self.files and self.version >= 5:
            self._add_file(self._unit_file(), 0)
        view = DI(file)
        key = _path(view.string("directory"), view.string("filename"))
        index = self.files.get(key)
        if index is None:
            index = len(self.files) + (1 if self.version < 5 else 0)
            self._add_file(file, index)
        return index

    def _unit_file(self) -> MDNode | None:
        return DI(self.units[0]).node("file")

    def _add_file(self, file: MDNode | None, index: int) -> None:
        view = DI(file) if file is not None else None
        directory = view.string("directory") if view else b""
        filename = view.string("filename") if view else b""
        self.files[_path(directory, filename)] = index
        checksum = _md5(file) if self.md5 else None
        self.entries.append((index, directory, filename, checksum))
        if self.version >= 5:
            directive = f".file\t{index} {asm_string(directory)} {asm_string(filename)}"
            if checksum is not None:
                directive += f" md5 0x{checksum}"
        else:
            # GNU as takes a directory and checksums only in DWARF 5 mode,
            # which `.file 0` turns on.
            directive = f".file\t{index} {asm_string(_path(directory, filename))}"
        self.pending.append(directive)

    def _flush(self, out: TextIO) -> None:
        out.writelines(f"\t{directive}\n" for directive in self.pending)
        self.pending.clear()

    # ------------------------------------------------------------ functions

    def begin_function(self, out: TextIO, subprogram: MDNode) -> None:
        """The line-table row of a function's entry: its subprogram's file
        and scope line, as llc writes before the first instruction."""
        unit = DI(subprogram).node("unit")
        if unit is not None and unit not in self.units:
            return
        view = DI(subprogram)
        index = self.file_index(view.node("file"))
        if index is None:
            return
        self._flush(out)
        out.write(f"\t.loc\t{index} {view.integer('scopeLine')} 0\n")
        self.rows += 1

    def add_function(self, function: DebugFunction) -> None:
        self.functions.append(function)

    # ------------------------------------------------------------ module

    def finish(self, out: TextIO) -> None:
        """Write the remaining `.file` directives and the debug sections."""
        units = [
            u
            for u in self.units
            if DI(u).keyword("emissionKind") != "DebugDirectivesOnly"
        ]
        builders: list[tuple[UnitBuilder, list[DebugFunction]]] = []
        locations = _global_locations(self.module.globals)
        for unit in units:
            view = DI(unit)
            functions = [
                function
                for function in self.functions
                if DI(function.subprogram).node("unit") is unit
                or (len(units) == 1 and DI(function.subprogram).node("unit") is None)
            ]
            # As llc, a unit with neither code nor entities of its own is
            # left out.
            if not functions and not any(
                view.operands(name)
                for name in ("enums", "retainedTypes", "globals", "imports", "macros")
            ):
                continue
            builder = UnitBuilder(
                unit, self.version, self.file_index, self.target, functions
            )
            for node in view.nodes("enums"):
                builder.type_die(node)
            for node in view.nodes("retainedTypes"):
                if is_kind(node, "DISubprogram"):
                    builder.subprogram_die(node)
                else:
                    builder.type_die(node)
            for function in functions:
                builder.add_function(function)
            if not builder.minimal:
                for expression in view.nodes("globals"):
                    _add_global(builder, expression, locations)
                for node in view.nodes("imports"):
                    builder.imported_die(node)
                # An import can make a subprogram with entities of its own.
                for node in builder.local_entities:
                    if is_kind(node, "DIImportedEntity"):
                        builder.imported_die(node)
                    else:
                        _add_global(builder, node, locations)
                builder.finish()
            builders.append((builder, functions))
        line_label = self.target.private_label("line_table_start0")
        explicit = not self.rows and bool(self.entries)
        if not explicit:
            self._flush(out)
        out.write(f"{self.target.section('debug_line')}\n{line_label}:\n")
        if explicit:
            # Without a `.loc` neither assembler writes GNU as's table, so
            # the file table is written here, with no rows.
            self.pending.clear()
            self._write_line_table(out)
        self.has_line_table = bool(self.rows) or explicit
        if not builders:
            return
        if self.split_dwarf_file is not None:
            split = []
            for index, (builder, functions) in enumerate(builders):
                tag = TAG["skeleton_unit" if self.version >= 5 else "compile_unit"]
                skeleton = Die(tag)
                ranges = self._unit_attributes(
                    builder, functions, index, line_label, skeleton
                )
                split.append(SplitUnit(skeleton, builder.die, ranges))
            write_split_units(out, split, version=self.version, target=self.target)
            return
        encoded = []
        for index, (builder, functions) in enumerate(builders):
            ranges = self._unit_attributes(builder, functions, index, line_label)
            encoded.append((builder.die, ranges))
        write_units(out, encoded, version=self.version, target=self.target)

    def _write_line_table(self, out: TextIO) -> None:
        """A line table of the file table only, for a module without code:
        version 5 (directories and files with path forms, and checksums)
        or 4."""
        target = self.target
        begin = target.private_label("line_table_begin0")
        header = target.private_label("line_table_header0")
        prologue = target.private_label("line_table_prologue0")
        end = target.private_label("line_table_end0")
        lines = [f"\t.long\t{end}-{begin}\n", f"{begin}:\n"]
        lines.append(f"\t.short\t{self.version}\n")
        if self.version >= 5:
            lines.append(f"\t.byte\t{target.address_size}\n\t.byte\t0\n")
        lines.append(f"\t.long\t{prologue}-{header}\n{header}:\n")
        # Instruction length, ops per instruction (4 and up), default
        # is_stmt, line base, line range, opcode base and its lengths.
        lines.append("\t.byte\t1\n\t.byte\t1\n\t.byte\t1\n\t.byte\t-5\n\t.byte\t14\n")
        lines.append("\t.byte\t13\n")
        lines.extend(
            f"\t.byte\t{length}\n" for length in (0, 1, 1, 1, 1, 0, 0, 0, 1, 0, 0, 1)
        )
        entries = sorted(self.entries)
        if self.version >= 5:
            directories = list(
                dict.fromkeys(directory for _, directory, _, _ in entries)
            )
            # One format: DW_LNCT_path as DW_FORM_string.
            lines.append(f"\t.byte\t1\n\t.uleb128\t{LNCT['path']}\n")
            lines.append(f"\t.uleb128\t{FORM['string']}\n")
            lines.append(f"\t.uleb128\t{len(directories)}\n")
            lines.extend(f"\t.asciz\t{asm_string(d)}\n" for d in directories)
            checksums = all(checksum for *_, checksum in entries)
            formats = [
                (LNCT["path"], FORM["string"]),
                (LNCT["directory_index"], FORM["udata"]),
            ]
            if checksums:
                formats.append((LNCT["MD5"], FORM["data16"]))
            lines.append(f"\t.byte\t{len(formats)}\n")
            for content, form in formats:
                lines.append(f"\t.uleb128\t{content}\n\t.uleb128\t{form}\n")
            lines.append(f"\t.uleb128\t{len(entries)}\n")
            for _, directory, name, checksum in entries:
                lines.append(f"\t.asciz\t{asm_string(name)}\n")
                lines.append(f"\t.uleb128\t{directories.index(directory)}\n")
                if checksums:
                    assert checksum is not None
                    digest = bytes.fromhex(checksum)
                    lines.append("\t.byte\t" + ", ".join(map(str, digest)) + "\n")
        else:
            lines.append("\t.byte\t0\n")
            for _, directory, name, _ in entries:
                lines.append(f"\t.asciz\t{asm_string(_path(directory, name))}\n")
                lines.append("\t.uleb128\t0\n\t.uleb128\t0\n\t.uleb128\t0\n")
            lines.append("\t.byte\t0\n")
        lines.append(f"{prologue}:\n{end}:\n")
        out.writelines(lines)

    def _unit_attributes(
        self,
        builder: UnitBuilder,
        functions: list[DebugFunction],
        index: int,
        line_label: str,
        skeleton: Die | None = None,
    ) -> list[tuple[str, str]] | None:
        """Add the unit's attributes, those that say where its code and
        line table are to `skeleton` if there is one, as llc does: the
        full unit gets no line table, comp_dir or ranges."""
        die = builder.die
        view = DI(builder.unit)
        file = view.node("file")
        file_view = DI(file) if file is not None else None
        die.add(AT["producer"], String(_producer(view.string("producer"))))
        if builder.language:
            die.add(AT["language"], Constant(builder.language, "data2"))
        if file_view is not None and file_view.string("filename"):
            die.add(AT["name"], String(file_view.string("filename")))
        dwo_name = AT["dwo_name"] if self.version >= 5 else AT["GNU_dwo_name"]
        if skeleton is not None:
            assert self.split_dwarf_file is not None
            die.add(dwo_name, String(self.split_dwarf_file))
            die = skeleton
        if self.has_line_table:
            die.add(AT["stmt_list"], SectionOffset(line_label))
        if file_view is not None and file_view.string("directory"):
            die.add(AT["comp_dir"], String(file_view.string("directory")))
        if skeleton is not None:
            assert self.split_dwarf_file is not None
            die.add(dwo_name, String(self.split_dwarf_file))
        if not functions:
            return None
        positions = [function.number for function in functions]
        contiguous = positions == list(
            range(positions[0], positions[0] + len(positions))
        )
        if contiguous and len({function.section for function in functions}) == 1:
            die.add(AT["low_pc"], Address(functions[0].begin))
            die.add(AT["high_pc"], Length(functions[-1].end, functions[0].begin))
            return None
        die.add(AT["low_pc"], Address("0"))
        die.add(AT["ranges"], SectionOffset(ranges_label(self.target, index)))
        # A function that follows the last one in its section extends its
        # range, as llc's addRange() does.
        ranges: list[tuple[str, str]] = []
        previous: tuple[int, str] | None = None
        for position, function in zip(positions, functions, strict=True):
            if previous == (position - 1, function.section):
                ranges[-1] = (ranges[-1][0], function.end)
            else:
                ranges.append((function.begin, function.end))
            previous = (position, function.section)
        return ranges


def _producer(frontend: bytes) -> bytes:
    """The unit's producer: the front end's, which debuggers parse to work
    around a compiler's known quirks, followed by this code generator."""
    ident = IDENT.encode()
    return frontend + b" (" + ident + b")" if frontend else ident


def _path(directory: bytes, filename: bytes) -> bytes:
    if not directory or filename.startswith(b"/"):
        return filename
    return directory.rstrip(b"/") + b"/" + filename


def _debug_roots(module: Module) -> Iterable[Metadata]:
    yield from module.metadata_nodes.values()
    for named in module.named_metadata:
        yield from named.operands
    for global_ in module.globals:
        if isinstance(global_, GlobalObject):
            for name, node in global_.metadata:
                if name == MD_DBG:
                    yield node
    # The writer also uses parameters named by debug records, which may
    # spell a variable's metadata inline rather than by number.
    for function in module.functions:
        if not any(name == MD_DBG for name, _ in function.metadata):
            continue
        for block in function:
            for instruction in block:
                if is_debug_instruction(instruction):
                    for operand in instruction.operands:
                        node = getattr(operand, "metadata", None)
                        if isinstance(node, MDNode) and node.number is None:
                            yield node


def _debug_files(module: Module) -> Iterable[MDSpecializedNode]:
    for root in _debug_roots(module):
        pending = [root]
        while pending:
            node = pending.pop()
            if isinstance(node, MDSpecializedNode):
                if node.kind == "DIFile":
                    yield node
                    continue
                children = (value for _, value in node.fields)
            elif isinstance(node, MDTuple):
                children = iter(node.operands)
            else:
                continue
            # Every numbered child is visited as a root, including cycles.
            pending.extend(
                child
                for child in children
                if isinstance(child, MDNode) and child.number is None
            )


_CHECKSUM_LENGTH = {"CSK_MD5": 32, "CSK_SHA1": 40, "CSK_SHA256": 64}


def _md5(file: MDNode | None) -> str | None:
    """Validate a DIFile checksum and return it if it can be emitted as MD5."""
    if file is None:
        return None
    view = DI(file)
    if "checksumkind" not in view.fields and "checksum" not in view.fields:
        return None
    kind = view.keyword("checksumkind")
    checksum = view.string("checksum")
    if len(checksum) != _CHECKSUM_LENGTH.get(kind or "", -1) or any(
        byte not in b"0123456789abcdefABCDEF" for byte in checksum
    ):
        raise UnsupportedDebugInfoError("invalid checksum")
    return checksum.decode("ascii") if kind == "CSK_MD5" else None


def _add_global(
    builder: UnitBuilder,
    expression: MDNode,
    locations: dict[MDNode, list[tuple[GlobalVariable | None, MDNode | None]]],
) -> None:
    """The variable of a `DIGlobalVariableExpression` that the unit or a
    function lists, where the module's globals hold it."""
    variable = DI(expression).node("var")
    if variable is None:
        return
    found = locations.get(variable, [])
    own = DI(expression).node("expr")
    if not found or _is_constant_expression(own):
        found = [*found, (None, own)]
    builder.global_die(variable, found)


def _is_constant_expression(expression: MDNode | None) -> bool:
    operations = expression_operations(expression)
    return operations is not None and is_constant(operations)


def _global_locations(
    globals_: Iterable[object],
) -> dict[MDNode, list[tuple[GlobalVariable | None, MDNode | None]]]:
    """For each `DIGlobalVariable`, the globals that carry it as `!dbg`
    with their expressions."""
    result: dict[MDNode, list[tuple[GlobalVariable | None, MDNode | None]]] = {}
    for global_value in globals_:
        if not isinstance(global_value, GlobalVariable):
            continue
        for kind, node in global_value.metadata:
            if (
                kind != MD_DBG
                or not isinstance(node, MDNode)
                or not is_kind(node, "DIGlobalVariableExpression")
            ):
                continue
            variable = DI(node).node("var")
            if variable is not None:
                result.setdefault(variable, []).append(
                    (global_value, DI(node).node("expr"))
                )
    return result
