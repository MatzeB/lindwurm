"""ELF section naming and identities for the opt-in section layout."""

from __future__ import annotations

from dataclasses import dataclass, field
from typing import TYPE_CHECKING

from analysis.block_frequency import compute_block_frequencies
from graph.loops import compute_loopinfo
from ir.ir import predecessor_blocks, successor_blocks
from llvm_analysis.branch_probability import (
    COLD_CUTOFF,
    HOT_CUTOFF,
    branch_weights,
    function_entry_count,
    profile_count_at_cutoff,
    profile_summary,
)
from llvm_ir.constants import ConstantArray, ConstantExpr, ConstantInt
from llvm_ir.function import Function
from llvm_ir.globals import Comdat, ComdatSelectionKind, GlobalValue
from llvm_ir.instructions import Call, Invoke
from llvm_ir.linkage import Linkage
from llvm_ir.metadata import MDString, MDTuple, ValueAsMetadata
from llvm_ir.module import Module
from llvm_ir.values import Value
from mir.branch_probability import mir_branch_probabilities
from mir.mifunction import MIFunction

if TYPE_CHECKING:
    from argparse import ArgumentParser


def add_section_arguments(parser: ArgumentParser) -> None:
    """Use LLVM's backend command-line spelling."""
    for name in ("function-sections", "data-sections"):
        parser.add_argument(f"-{name}", action="store_true")
    parser.add_argument(
        "-unique-section-names", choices=("true", "false"), default="true"
    )


@dataclass(slots=True, frozen=True)
class SectionOptions:
    functions: bool = False
    data: bool = False
    unique_names: bool = True
    nozero_bss: bool = False
    separate_named: bool = False

    @property
    def enabled(self) -> bool:
        return (
            self.functions
            or self.data
            or not self.unique_names
            or self.nozero_bss
            or self.separate_named
        )

    def arguments(self) -> list[str]:
        options: list[str] = []
        if self.functions:
            options.append("-function-sections")
        if self.data:
            options.append("-data-sections")
        if not self.unique_names:
            options.append("-unique-section-names=false")
        return options


def quote_elf_name(name: str) -> str:
    """Quote an assembler section or symbol when its spelling requires it."""
    if name and all(c.isascii() and (c.isalnum() or c in "._$") for c in name):
        return name
    return '"' + name.replace("\\", "\\\\").replace('"', '\\"') + '"'


def section_symbol(value: GlobalValue) -> str:
    """LLVM's ELF name with permission to use the private-label prefix."""
    if value.name.startswith("\x01"):
        return value.name[1:]
    return f".L{value.name}" if value.linkage is Linkage.PRIVATE else value.name


def retained_names(module: Module) -> frozenset[str]:
    """The symbols in llvm.used, which remain roots for linker GC."""
    used = module.symbols.get("llvm.used")
    if used is None or not used.operands:
        return frozenset()
    initializer = used.operands[0]
    if not isinstance(initializer, ConstantArray):
        return frozenset()
    names: set[str] = set()
    for operand in initializer.operands:
        value: Value = operand
        while isinstance(value, ConstantExpr) and value.operands:
            value = value.operands[0]
        if isinstance(value, GlobalValue):
            names.add(value.name)
    return frozenset(names)


@dataclass(slots=True, frozen=True)
class SectionKind:
    name: str
    flags: str
    type: str = "progbits"
    entry_size: int = 0

    def explicit(self, name: str) -> SectionKind:
        """Names with ABI meaning can override the inferred kind."""
        if name == ".bss" or name.startswith(
            (".bss.", ".gnu.linkonce.b.", ".llvm.linkonce.b.")
        ):
            return SectionKind(name, "aw", "nobits")
        if name == ".sbss" or name.startswith(
            (".sbss.", ".gnu.linkonce.sb.", ".llvm.linkonce.sb.")
        ):
            return SectionKind(name, "aw", "nobits")
        if name == ".tbss" or name.startswith(
            (".tbss.", ".gnu.linkonce.tb.", ".llvm.linkonce.tb.")
        ):
            return SectionKind(name, "awT", "nobits")
        if name == ".tdata" or name.startswith(
            (".tdata.", ".gnu.linkonce.td.", ".llvm.linkonce.td.")
        ):
            return SectionKind(name, "awT")
        for prefix in (".init_array", ".fini_array", ".preinit_array"):
            if name == prefix or name.startswith(prefix + "."):
                return SectionKind(name, self.flags, prefix[1:], self.entry_size)
        return SectionKind(
            name,
            self.flags,
            "note" if name.startswith(".note") else self.type,
            self.entry_size,
        )


@dataclass(slots=True)
class ELFSections:
    options: SectionOptions
    retained: frozenset[str]
    static_relocation: bool
    next_unique: int = 1
    named: dict[str, dict[tuple[str | None, str, str, int], int]] = field(
        default_factory=dict
    )
    separated: dict[tuple[str, str], int] = field(default_factory=dict)

    def _unique(self) -> int:
        number = self.next_unique
        self.next_unique += 1
        return number

    def directive(
        self,
        kind: SectionKind,
        *,
        comdat: Comdat | None = None,
        number: int = 0,
        retained: bool = False,
        linked_to: str | None = None,
        named: bool = False,
        separate_named: bool = False,
    ) -> str:
        flags = kind.flags
        if linked_to is not None:
            flags += "o"
        if comdat is not None:
            flags += "G"
        if retained:
            flags += "R"
        directive = f'.section\t{quote_elf_name(kind.name)},"{flags}",@{kind.type}'
        if kind.entry_size:
            directive += f",{kind.entry_size}"
        if linked_to is not None:
            directive += f",{linked_to}"
        group = None
        if comdat is not None:
            group = comdat.name
            directive += f",{quote_elf_name(group)}"
            if comdat.selection_kind is not ComdatSelectionKind.NO_DEDUPLICATE:
                directive += ",comdat"
        if named and not number:
            variants = self.named.setdefault(kind.name, {})
            key = (group, flags, kind.type, kind.entry_size)
            if key not in variants:
                # A group already distinguishes a section from other groups.
                # An ungrouped section following a group needs an ID in GNU as.
                conflict = any(
                    not number and (other[0] == group or group is None)
                    for other, number in variants.items()
                )
                variants[key] = self._unique() if conflict or separate_named else 0
            number = variants[key]
        if number:
            directive += f",unique,{number}"
        return directive

    def for_symbol(
        self,
        kind: SectionKind,
        value: GlobalValue,
        *,
        separate: bool,
        explicit: bytes | None = None,
        comdat: Comdat | None = None,
        prefix: str | None = None,
        retain: bool = True,
    ) -> str:
        retained = retain and value.name in self.retained
        if explicit is not None:
            named_kind = kind.explicit(explicit.decode("utf-8", "surrogateescape"))
            native_merge = bool(named_kind.entry_size) and named_kind.name.startswith(
                kind.name
            )
            numeric_group = comdat is None or (
                comdat.selection_kind is not ComdatSelectionKind.NO_DEDUPLICATE
            )
            separate = (
                retained or (self.options.separate_named and not native_merge)
            ) and numeric_group
            if self.options.separate_named and not native_merge and not numeric_group:
                # The assemblers require COMDAT selection for a grouped
                # section with a numeric identifier.
                named_kind = SectionKind(
                    f"{named_kind.name}.{section_symbol(value)}",
                    named_kind.flags,
                    named_kind.type,
                    named_kind.entry_size,
                )
            return self.directive(
                named_kind,
                comdat=comdat,
                number=self._unique() if separate else 0,
                retained=retained,
                named=True,
                separate_named=bool(named_kind.entry_size)
                and not native_merge
                and numeric_group,
            )
        separate |= comdat is not None or retained
        name = kind.name
        if prefix is not None:
            name += "." + prefix
        # Both assemblers require COMDAT selection for a group with an
        # explicit unique ID. A non-deduplicating group keeps symbol suffixes.
        unique_name = self.options.unique_names or (
            comdat is not None
            and comdat.selection_kind is ComdatSelectionKind.NO_DEDUPLICATE
        )
        if separate and unique_name:
            name += "." + section_symbol(value)
        elif prefix is not None:
            name += "."
        number = 0
        if separate and not unique_name:
            key = (name, value.name)
            if key not in self.separated:
                self.separated[key] = self._unique()
            number = self.separated[key]
        return self.directive(
            SectionKind(name, kind.flags, kind.type, kind.entry_size),
            comdat=comdat,
            number=number,
            retained=retained,
        )


def _recorded_section_prefix(function: Function) -> str | None:
    for key, node in function.metadata:
        if (
            key == "section_prefix"
            and isinstance(node, MDTuple)
            and len(node.operands) == 2
            and isinstance(node.operands[1], MDString)
        ):
            return node.operands[1].value.decode("utf-8", "surrogateescape")
    return None


def _sample_call_count(function: Function) -> int:
    """Sample PGO may count calls in a function with a low entry count."""
    total = 0
    for block in function:
        for instruction in block:
            if not isinstance(instruction, (Call, Invoke)):
                continue
            if (weights := branch_weights(instruction.metadata)) is not None:
                total += sum(weights)
                continue
            for key, node in instruction.metadata:
                if (
                    key == "prof"
                    and isinstance(node, MDTuple)
                    and len(node.operands) > 3
                ):
                    name, _, count = node.operands[:3]
                    if (
                        isinstance(name, MDString)
                        and name.value == b"VP"
                        and isinstance(count, ValueAsMetadata)
                        and isinstance(count.value, ConstantInt)
                    ):
                        total += count.value.value & ((1 << 64) - 1)
    return total


def _profile_section_prefix(function: Function, mir: MIFunction) -> str | None:
    flags = next(
        (
            named.operands
            for named in function.parent.named_metadata
            if named.name == "llvm.module.flags"
        ),
        (),
    )
    summary = profile_summary(flags, b"CSProfileSummary") or profile_summary(flags)
    if summary is None:
        return None
    hot = profile_count_at_cutoff(summary, HOT_CUTOFF)
    cold = profile_count_at_cutoff(summary, COLD_CUTOFF)
    entry = function_entry_count(function.metadata)
    if entry is not None and hot is not None and entry >= hot:
        return "hot"
    sample = any(
        isinstance(node, MDTuple)
        and len(node.operands) == 2
        and isinstance(name := node.operands[0], MDString)
        and name.value == b"ProfileFormat"
        and isinstance(value := node.operands[1], MDString)
        and value.value == b"SampleProfile"
        for node in summary.operands
    )
    calls = _sample_call_count(function) if sample else 0
    if sample and hot is not None and calls >= hot:
        return "hot"
    if entry is None:
        return None
    if hot is None and (cold is None or max(entry, calls) > cold):
        return None
    if entry:
        loops = compute_loopinfo(mir.entry(), predecessor_blocks, successor_blocks)
        frequencies = compute_block_frequencies(loops, mir_branch_probabilities(loops))
        maximum = entry * max(frequencies.frequencies.values(), default=1.0)
    else:
        maximum = 0
    if hot is not None and maximum >= hot:
        return "hot"
    if cold is not None and max(maximum, calls) <= cold:
        return "unlikely"
    return None


def function_section_prefix(function: Function, mir: MIFunction) -> str | None:
    """Choose the CodeGenPrepare prefix from attributes and profile hotness."""
    names = {attribute.name for attribute in function.attributes}
    names.update(
        attribute.name
        for group in function.attribute_groups
        for attribute in group.attributes
    )
    if "hot" in names:
        return "hot"
    if (profiled := _profile_section_prefix(function, mir)) is not None:
        return profiled
    if "cold" in names:
        return "unlikely"
    return _recorded_section_prefix(function)
