"""The language-specific data area of x86 functions (doc/x86_unwind.md).

Write the plan and call-site ranges from asm_emit/lsda.py, followed by
the module's type info stubs and personality references.

Encodings are those of position-independent code, as LLVM's for x86-64.
On ELF the personality is reached through `DW.ref.<personality>`, a hidden
weak pointer in a comdat section, and the type infos through private stubs
holding their addresses, both pc-relative; the module writer emits those
once (`ModuleExceptions`, `write_module_exception_data()`). On Mach-O the
assembler makes the personality's GOT entry, and the type infos are
`@GOTPCREL+4` references, in `__TEXT,__gcc_except_tab`.
"""

from __future__ import annotations

from collections.abc import Callable, Iterable
from dataclasses import dataclass
from typing import TextIO

from asm_emit.lsda import CallSite, LSDAPlan, ModuleExceptions
from llvm_ir.target import ObjectFormat

# DW_EH_PE_indirect | DW_EH_PE_pcrel | DW_EH_PE_sdata4.
_INDIRECT_PCREL_SDATA4 = 0x9B
# DW_EH_PE_pcrel | DW_EH_PE_sdata4.
_PCREL_SDATA4 = 0x1B
_OMIT = 0xFF
_ULEB128 = 0x01


@dataclass(frozen=True, slots=True)
class LSDAFormat:
    """Where an object format keeps exception tables and how they are
    reached."""

    # The section of the tables.
    section: str
    # The encoding of the `.cfi_lsda` reference.
    encoding: int
    # Whether the personality and type infos are reached through DW.ref and
    # stubs of the module's own, as on ELF, or through the GOT, which
    # Mach-O's assembler sets up.
    stubs: bool


LSDA_FORMATS = {
    ObjectFormat.ELF: LSDAFormat(
        '.section\t.gcc_except_table,"a",@progbits', encoding=0x1B, stubs=True
    ),
    ObjectFormat.MACHO: LSDAFormat(
        ".section\t__TEXT,__gcc_except_tab", encoding=0x10, stubs=False
    ),
}


def stub_name(type_info: str, private_label: Callable[[str], str]) -> str:
    return private_label(f"{type_info}.DW.stub")


def personality_reference(personality: str) -> str:
    return f"DW.ref.{personality}"


def write_lsda(
    out: TextIO,
    plan: LSDAPlan,
    call_sites: Iterable[CallSite],
    *,
    number: int,
    function_begin: str,
    symbol: Callable[[str], str],
    private_label: Callable[[str], str],
    section: str,
    module: ModuleExceptions,
    stubs: bool = True,
) -> None:
    """The LSDA `.Lexception<number>` of a function whose code starts at the
    label `function_begin`."""
    table = plan.table
    infos = plan.exceptions.type_infos
    has_types = bool(infos or table.filters)
    label = private_label(f"exception{number}")
    ttbase = private_label(f"ttbase{number}")
    ttbase_reference = private_label(f"ttbaseref{number}")
    cst_begin = private_label(f"cst_begin{number}")
    cst_end = private_label(f"cst_end{number}")
    out.write(f"{section}\n\t.p2align\t2, 0x0\n")
    out.write(f"GCC_except_table{number}:\n{label}:\n")
    out.write(f"\t.byte\t{_OMIT}\n")
    if has_types:
        out.write(f"\t.byte\t{_INDIRECT_PCREL_SDATA4}\n")
        out.write(f"\t.uleb128 {ttbase}-{ttbase_reference}\n{ttbase_reference}:\n")
    else:
        out.write(f"\t.byte\t{_OMIT}\n")
    out.write(f"\t.byte\t{_ULEB128}\n\t.uleb128 {cst_end}-{cst_begin}\n")
    out.write(f"{cst_begin}:\n")
    for site in call_sites:
        out.write(f"\t.uleb128 {site.begin}-{function_begin}\n")
        out.write(f"\t.uleb128 {site.end}-{site.begin}\n")
        if site.pad is None:
            out.write("\t.byte\t0\n")
        else:
            out.write(f"\t.uleb128 {site.pad}-{function_begin}\n")
        out.write(f"\t.uleb128 {site.action}\n")
    out.write(f"{cst_end}:\n")
    out.writelines(
        f"\t.sleb128 {record.filter}\n\t.sleb128 {record.next}\n"
        for record in table.records
    )
    if not has_types:
        return
    out.write("\t.p2align\t2, 0x0\n")
    for info in reversed(infos):
        if info is None:
            out.write("\t.long\t0\n")
            continue
        if not stubs:
            out.write(f"\t.long\t{symbol(info)}@GOTPCREL+4\n")
            continue
        module.type_infos.add(info)
        out.write(f"\t.long\t{stub_name(symbol(info), private_label)}-.\n")
    out.write(f"{ttbase}:\n")
    out.writelines(f"\t.uleb128 {type_id}\n" for type_id in table.filters)


def write_module_exception_data(
    out: TextIO,
    module: ModuleExceptions,
    *,
    symbol: Callable[[str], str],
    private_label: Callable[[str], str],
) -> None:
    """The type info stubs and the personality references of a module."""
    if module.type_infos:
        out.write(".data\n\t.p2align\t3, 0x0\n")
        for info in sorted(module.type_infos):
            name = symbol(info)
            out.write(f"{stub_name(name, private_label)}:\n\t.quad\t{name}\n")
    for personality in sorted(module.personalities):
        name = symbol(personality)
        reference = personality_reference(name)
        out.write(f".hidden\t{reference}\n.weak\t{reference}\n")
        out.write(f'.section\t.data.{reference},"awG",@progbits,{reference},comdat\n')
        out.write(f"\t.p2align\t3, 0x0\n.type\t{reference},@object\n")
        out.write(f".size\t{reference}, 8\n{reference}:\n\t.quad\t{name}\n")
