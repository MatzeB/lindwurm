"""What assembly says around a target's instructions, by object format.

`AssemblyFormat` holds the spelling of ELF and Mach-O for sections, symbol
types and sizes, linkage and visibility, constructors and the module
footer (`ASSEMBLY_FORMATS`), and with `TargetSyntax` the few spellings a
target has of its own (data directives, the prefix of private globals,
the code fill). The routines here write what every target writes alike
for a format: symbol names, the header of a function's code, the
directives of a definition's linkage, strings, the footer. See
doc/asm_emit.md.
"""

from __future__ import annotations

import re
from collections.abc import Iterable, Iterator, Mapping
from dataclasses import dataclass, replace
from typing import TextIO

from llvm_ir.constants import ConstantArray, ConstantExpr
from llvm_ir.function import Function
from llvm_ir.globals import ComdatSelectionKind, GlobalValue, is_local_linkage
from llvm_ir.linkage import Linkage
from llvm_ir.metadata import MDString, MDTuple
from llvm_ir.module import Module
from llvm_ir.target import ObjectFormat
from llvm_ir.values import Value
from llvm_ir.visibility import Visibility
from mir.block_address import split_block_address_symbol
from passes.version import IDENT


@dataclass(frozen=True, slots=True)
class StructorSections:
    """The sections of the functions `llvm.global_ctors` or
    `llvm.global_dtors` lists, which the C runtime calls before or after
    `main`, as LLVM's getStaticCtorSection() and getStaticDtorSection()
    choose them. `{priority}` in a directive is the suffix of a priority
    other than the default 65535, such as `.101`, and empty for the default.
    For example the ELF constructor of priority 101 keyed to `x` is in

        .section .init_array.101,"awG",@init_array,x,comdat"""

    # An entry without a key, or every entry where `grouped` is None.
    directive: str
    # An entry with a key: in the section group `{group}`, the key's symbol,
    # so that the linker drops it with the copy of the key it drops. None
    # where the format has no section groups.
    grouped: str | None
    # Whether an entry of a priority other than the default goes to a
    # section of its own, which the linker orders by priority. Without, all
    # go to one section, in the order of their priorities.
    priorities: bool
    legacy: bool = False

    def section(self, priority: int, group: str | None) -> str:
        """The directive for an entry of `priority`, keyed to the symbol
        `group` if it is not None."""
        suffix = ""
        if self.priorities and priority != 65535:
            suffix = f".{65535 - priority:05d}" if self.legacy else f".{priority}"
        if group is None or self.grouped is None:
            return self.directive.format(priority=suffix)
        return self.grouped.format(priority=suffix, group=group)


@dataclass(frozen=True, slots=True)
class TargetSyntax:
    """What a target spells its own way in an object format's assembly."""

    # The directive of an integer of 1, 2, 4 and 8 bytes.
    data_directives: Mapping[int, str]
    # The prefix of private globals where it is not that of temporary
    # labels: arm64 Mach-O names them `l...`, which ld64 needs for its
    # relocations, and keeps `L...` for block labels.
    private_global_prefix: str | None = None
    # The byte a function's alignment padding is filled with, or None for
    # the assembler's choice.
    code_fill: str | None = None
    # Native Mach-O section types and zero-fill allocations.
    macho_sections: bool = False


# What GNU as and LLVM's assembler read for every target.
GENERIC_SYNTAX = TargetSyntax({1: ".byte", 2: ".short", 4: ".long", 8: ".quad"})


@dataclass(frozen=True, slots=True)
class AssemblyFormat:
    """How assembly for one object format spells what is not code."""

    object_format: ObjectFormat
    global_prefix: str
    private_label_prefix: str
    constant_section: str
    function_type: str
    object_type: str
    function_size: str
    object_size: str
    module_footer: str
    # Read-only data holding addresses, which a position-independent
    # executable relocates at load time, so it cannot sit in `.rodata`.
    relro_section: str
    data_section: str
    # Zero-initialized writable data, or None to write the zeros to
    # `data_section`.
    bss_section: str | None
    # A definition another object's may replace (linkonce, weak), and a
    # reference that may stay unresolved (extern_weak).
    weak_definition: str
    weak_reference: str
    hidden: str
    protected: str | None
    # Marks a symbol inside another one's atom, such as an alias of an
    # offset into an object, so that Mach-O's linker does not split there.
    alt_entry: str | None
    # ELF's section groups, which let the linker keep one of the copies of
    # a comdat that several objects define. Mach-O relies on weak definitions.
    comdat_groups: bool
    # Where global constructors and destructors go; None where the format
    # has no destructors.
    constructors: StructorSections
    destructors: StructorSections | None
    # Darwin's thread-local variables: each has a descriptor that code calls
    # through, and its image under another name. ELF has `.tdata`/`.tbss`.
    thread_local_descriptors: bool
    # The target's own spelling; a target replaces it (`with_syntax()`).
    syntax: TargetSyntax = GENERIC_SYNTAX

    def with_syntax(self, syntax: TargetSyntax) -> AssemblyFormat:
        """This format as a target with `syntax` writes it."""
        return replace(self, syntax=syntax)

    def private_label(self, name: str) -> str:
        """Name a temporary label omitted from the object symbol table."""
        return f"{self.private_label_prefix}{name}"

    def symbol_name(self, name: str, linkage: Linkage) -> str:
        # A leading \x01 asks for the rest of the name as it is, without the
        # format's decoration.
        if name.startswith("\x01"):
            return quoted(name[1:])
        if linkage is Linkage.PRIVATE:
            prefix = self.syntax.private_global_prefix
            if prefix is None:
                prefix = self.private_label_prefix
            return quoted(f"{prefix}{name}")
        return quoted(f"{self.global_prefix}{name}")


_PLAIN_SYMBOL = re.compile(r"[A-Za-z_.$][A-Za-z0-9_.$]*")


def quoted(symbol: str) -> str:
    """`symbol` as the assembler reads it: in quotes unless it is plain."""
    if _PLAIN_SYMBOL.fullmatch(symbol):
        return symbol
    escaped = symbol.replace("\\", "\\\\").replace('"', '\\"')
    return f'"{escaped}"'


ASSEMBLY_FORMATS = {
    ObjectFormat.ELF: AssemblyFormat(
        object_format=ObjectFormat.ELF,
        global_prefix="",
        private_label_prefix=".L",
        constant_section=".section\t.rodata",
        function_type=".type\t{name},@function\n",
        object_type=".type\t{name},@object\n",
        function_size=".size\t{name}, {end_label}-{name}\n",
        object_size=".size\t{name}, {size}\n",
        # `.ident` names this code generator in `.comment`, which the linker
        # concatenates, so a binary only partly compiled by it shows it too.
        module_footer=f'.ident\t"{IDENT}"\n.section\t.note.GNU-stack,"",@progbits\n',
        relro_section='.section\t.data.rel.ro,"aw",@progbits',
        data_section=".data",
        bss_section=".bss",
        weak_definition=".weak\t{name}\n",
        weak_reference=".weak\t{name}\n",
        hidden=".hidden\t{name}\n",
        protected=".protected\t{name}\n",
        alt_entry=None,
        comdat_groups=True,
        constructors=StructorSections(
            '.section\t.init_array{priority},"aw",@init_array',
            '.section\t.init_array{priority},"awG",@init_array,{group},comdat',
            priorities=True,
        ),
        destructors=StructorSections(
            '.section\t.fini_array{priority},"aw",@fini_array',
            '.section\t.fini_array{priority},"awG",@fini_array,{group},comdat',
            priorities=True,
        ),
        thread_local_descriptors=False,
    ),
    ObjectFormat.MACHO: AssemblyFormat(
        object_format=ObjectFormat.MACHO,
        global_prefix="_",
        private_label_prefix="L",
        constant_section=".section\t__TEXT,__const",
        function_type="",
        object_type="",
        function_size="",
        object_size="",
        # No `.ident`: Mach-O has no `.comment`, and LLVM's assembler drops it.
        module_footer=".subsections_via_symbols\n",
        relro_section=".section\t__DATA,__const",
        data_section=".data",
        bss_section=None,
        weak_definition=".globl\t{name}\n.weak_definition\t{name}\n",
        weak_reference=".weak_reference\t{name}\n",
        hidden=".private_extern\t{name}\n",
        protected=None,
        alt_entry=".alt_entry\t{name}\n",
        comdat_groups=False,
        constructors=StructorSections(
            ".section\t__DATA,__mod_init_func,mod_init_funcs", None, priorities=False
        ),
        destructors=None,
        thread_local_descriptors=True,
    ),
}


ELF = ASSEMBLY_FORMATS[ObjectFormat.ELF]
MACHO = ASSEMBLY_FORMATS[ObjectFormat.MACHO]


def retained_symbols(module: Module) -> Iterator[GlobalValue]:
    """The symbols in llvm.used in initializer order, including functions."""
    used = module.symbols.get("llvm.used")
    if used is None or not used.operands:
        return
    initializer = used.operands[0]
    if not isinstance(initializer, ConstantArray):
        return
    for operand in initializer.operands:
        value: Value = operand
        while isinstance(value, ConstantExpr) and value.operands:
            value = value.operands[0]
        if isinstance(value, GlobalValue):
            yield value


def global_symbol_names(
    globals_: Iterable[GlobalValue], format: AssemblyFormat = ELF
) -> dict[str, str]:
    """The assembly symbol of each of `globals_` by LLVM name."""
    # Only private linkage takes the assembler's temporary label prefix, which
    # keeps the symbol out of the object file's symbol table entirely. Internal
    # linkage keeps its name and is made local by the absence of `.globl`, so
    # that a debugger or a backtrace can still name it.
    return {
        global_value.name: format.symbol_name(global_value.name, global_value.linkage)
        for global_value in globals_
    }


def block_address_assembly_label(format: AssemblyFormat, symbol: str) -> str | None:
    """The private label of a symbol from `block_address_symbol()`, where an
    indirect branch lands (mir/block_address.py); None for other symbols."""
    parts = split_block_address_symbol(symbol)
    if parts is None:
        return None
    function, label = parts
    # The length keeps `a_b` and `c` apart from `a` and `b_c`.
    return quoted(format.private_label(f"BA{len(function)}_{function}_{label}"))


# Linkages whose definition another object's may replace at link time.
_WEAK_LINKAGES = frozenset(
    (Linkage.WEAK_ANY, Linkage.WEAK_ODR, Linkage.LINKONCE_ANY, Linkage.LINKONCE_ODR)
)


def function_comdat_group(function: Function) -> str | None:
    """The section group a function's code goes into: its comdat's, unless
    that one asks for no deduplication, which only names it."""
    comdat = function.comdat
    if comdat is None or comdat.selection_kind is ComdatSelectionKind.NO_DEDUPLICATE:
        return None
    return comdat.name


def comdat_sections(name: str, group: str) -> tuple[str, str, str]:
    """ELF code, jump tables and LSDA for a function in the same section
    group. The group includes the quoted key and the comdat marker."""
    stem = name.removeprefix("\x01")
    text_section = f'.section\t{quoted(".text." + stem)},"axG",@progbits,{group}'
    table_section = f'.section\t{quoted(".rodata." + stem)},"aG",@progbits,{group}'
    lsda_section = (
        f'.section\t{quoted(".gcc_except_table." + stem)},"aG",@progbits,{group}'
    )
    return text_section, table_section, lsda_section


def symbol_directives(
    format: AssemblyFormat,
    name: str,
    linkage: Linkage,
    visibility: Visibility = Visibility.DEFAULT,
    *,
    alias: bool = False,
) -> str:
    """How a definition's symbol is visible: global, weak or local, and to
    whom outside its object. A weak `alias` takes the weak reference
    directive, as llc's emitGlobalAlias() writes it: Mach-O has no weak
    definition of a symbol assigned an expression."""
    if is_local_linkage(linkage):
        return ""
    if linkage in _WEAK_LINKAGES:
        weak = format.weak_reference if alias else format.weak_definition
        directives = weak.format(name=name)
    else:
        directives = f".globl\t{name}\n"
    if visibility is Visibility.HIDDEN:
        directives += format.hidden.format(name=name)
    elif visibility is Visibility.PROTECTED and format.protected is not None:
        directives += format.protected.format(name=name)
    return directives


def function_alignment(declaration: Function, default: int) -> int:
    """The alignment a function is emitted with: its preferred alignment,
    `prefalign(N)`, or else the target's `default` (the policy's, 1 when
    optimizing for size), raised to its minimum `align N`.

    As llc emits for an assembler other than its own, `.p2align` of that
    value: llc's integrated assembler takes the minimum, and pads to the
    preferred one only as far as the function's size calls for
    (`.prefalign`, which neither GNU as nor older clang know).
    """
    preferred = declaration.preferred_alignment or default
    return max(preferred, declaration.alignment, 1)


_ASCII_ESCAPES = {
    ord("\\"): "\\\\",
    ord('"'): '\\"',
    ord("\n"): "\\n",
    ord("\t"): "\\t",
    ord("\r"): "\\r",
}

_IDENT_ESCAPES = {**_ASCII_ESCAPES, 8: "\\b", 12: "\\f"}


def asm_string(data: bytes, escapes: Mapping[int, str] = _ASCII_ESCAPES) -> str:
    out = []
    for byte in data:
        escape = escapes.get(byte)
        if escape is not None:
            out.append(escape)
        elif 0x20 <= byte < 0x7F:
            out.append(chr(byte))
        else:
            out.append(f"\\{byte:03o}")
    return "".join(out)


def emit_module_footer(
    out: TextIO, format: AssemblyFormat, module: Module | None = None
) -> None:
    """Emit frontend identities before the format's own module footer."""
    if format.object_format is ObjectFormat.ELF and module is not None:
        strings = dict.fromkeys(
            node.operands[0].value
            for named in module.named_metadata
            if named.name == "llvm.ident"
            for node in named.operands
            if isinstance(node, MDTuple)
            and len(node.operands) == 1
            and isinstance(node.operands[0], MDString)
        )
        out.writelines(
            f'\t.ident\t"{asm_string(value, _IDENT_ESCAPES)}"\n' for value in strings
        )
    out.write(format.module_footer)


def begin_function(
    out: TextIO,
    name: str,
    linkage: Linkage,
    alignment: int,
    format: AssemblyFormat,
    visibility: Visibility = Visibility.DEFAULT,
    section: str = ".text",
) -> None:
    """Start the code of a function: its section, how its symbol is
    visible, its alignment, padded with the target's code fill, its type
    and its label."""
    global_directive = symbol_directives(format, name, linkage, visibility)
    # Nothing executes the padding in front of a function, so its fill byte
    # does not matter.
    align_directive = ""
    if alignment > 1:
        fill = format.syntax.code_fill
        padding = "" if fill is None else f", {fill}"
        align_directive = f".p2align\t{alignment.bit_length() - 1}{padding}\n"
    type_directive = format.function_type.format(name=name)
    out.write(
        f"""\
{section}
{global_directive}\
{align_directive}\
{type_directive}\
{name}:
"""
    )
