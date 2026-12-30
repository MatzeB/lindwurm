"""Plan language-specific exception tables and collect call-site ranges.

Use lsda_plan() on the final block order. During emission, add_call_site()
joins neighbouring ranges with the same pad and action. A gap containing
a call that may unwind needs an entry even when it has no landing pad.
Otherwise the personality can terminate on an exception from that call.

write_lsda() uses the target's pointer encoding for the type table.
For ELF, write_module_exception_data() writes the indirect references
once per module. Both targets have eight-byte pointers, even when the
table holds four-byte displacements to the stubs.
"""

from __future__ import annotations

from collections.abc import Callable, Iterable
from dataclasses import dataclass, field
from typing import TextIO

from ir.ir import Block
from mir.exceptions import ActionTable, FunctionExceptions, action_table
from mir.mifunction import MIFunction, get_value_name, landing_pad_actions
from mir.mioperation import ControlFlowShape, MIOperationName
from mir.notes import Notes


@dataclass(slots=True)
class LSDAPlan:
    """The parts of a function's LSDA that do not depend on addresses."""

    exceptions: FunctionExceptions
    # The landing pad blocks, in the function's block order.
    pads: list[Block]
    table: ActionTable
    # The action field of each landing pad's call sites.
    action: dict[Block, int]


@dataclass(slots=True)
class CallSite:
    """An entry of the call-site table: the range between two labels, the
    landing pad's label or None, and the action."""

    begin: str
    end: str
    pad: str | None
    action: int


@dataclass(slots=True)
class ModuleExceptions:
    """What the functions of a module refer to through indirections."""

    personalities: set[str] = field(default_factory=set)
    type_infos: set[str] = field(default_factory=set)


def lsda_plan(function: MIFunction) -> LSDAPlan | None:
    """The plan of a function with landing pads that say what they catch;
    None for one without."""
    exceptions = function.exceptions
    pads = [
        block for block in function.blocks if landing_pad_actions(block) is not None
    ]
    if exceptions is None or not pads:
        return None
    actions = [landing_pad_actions(block) for block in pads]
    table = action_table(exceptions, [a for a in actions if a is not None])
    return LSDAPlan(
        exceptions, pads, table, dict(zip(pads, table.first_actions, strict=True))
    )


def is_invoke(operation: object) -> bool:
    name = getattr(operation, "name", None)
    return (
        isinstance(name, MIOperationName)
        and name.control_flow is ControlFlowShape.INVOKE
    )


def add_call_site(call_sites: list[CallSite], site: CallSite) -> None:
    """Append `site`, or extend the entry before it where both lead to the
    same landing pad with the same action, or both to none. Between two
    entries stands only code that cannot unwind, as a call that may gets an
    entry of its own, so the code in the middle may have any entry. For
    example `invoke a() unwind %pad`, a call of a `nounwind` function and
    `invoke b() unwind %pad` take one entry."""
    if call_sites:
        last = call_sites[-1]
        if last.pad == site.pad and last.action == site.action:
            last.end = site.end
            return
    call_sites.append(site)


def exception_table_notes(function: MIFunction) -> Notes:
    """What the LSDA says, as notes (`--print-analysis`): the type table on
    the entry block, each landing pad's action on it and the landing pad of
    each invoke on the invoke. Call-site ranges are addresses; the emitted
    assembly has them."""
    notes = Notes()
    plan = lsda_plan(function)
    if plan is None:
        return notes
    infos = ", ".join(
        "null" if i is None else f"@{i}" for i in plan.exceptions.type_infos
    )
    notes.add(
        function.entry(),
        f"personality @{plan.exceptions.personality}, types [{infos}]",
    )
    if plan.table.filters:
        notes.add(function.entry(), f"filters {plan.table.filters}")
    if plan.table.records:
        records = ", ".join(f"({r.filter}, {r.next})" for r in plan.table.records)
        notes.add(function.entry(), f"actions {records}")
    for pad in plan.pads:
        notes.add(pad, f"action {plan.action[pad]}")
    for block in function.blocks:
        for operation in block.operations:
            if is_invoke(operation) and block.outs[1].dest in plan.action:
                pad = block.outs[1].dest
                notes.add(operation, f"lands at ^{get_value_name(pad)}")
    return notes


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
    # DW_EH_PE_indirect | DW_EH_PE_pcrel | DW_EH_PE_sdata4 or sdata8
    # for both the personality and the type info references.
    indirect: int
    # Mach-O type entry, with the symbol and (on arm64) a local label
    # at the displacement field. ELF uses module-local stubs instead.
    got_entry: str | None = None

    @property
    def stubs(self) -> bool:
        return self.got_entry is None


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
    format: LSDAFormat,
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
        out.write(f"\t.byte\t{format.indirect}\n")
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
    directive = {0xB: ".long", 0xC: ".quad"}[format.indirect & 0xF]
    for index, info in enumerate(reversed(infos)):
        if info is None:
            out.write(f"\t{directive}\t0\n")
            continue
        if format.got_entry is not None:
            field = private_label(f"ttref{number}_{index}")
            out.write(format.got_entry.format(symbol=symbol(info), field=field))
            continue
        module.type_infos.add(info)
        out.write(f"\t{directive}\t{stub_name(symbol(info), private_label)}-.\n")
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
