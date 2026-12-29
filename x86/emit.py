"""Render allocated x86 MIR as ELF or Mach-O AT&T assembly.

See :doc:`../doc/x86_emit.md` for object-format selection and differences.
"""

from __future__ import annotations

import io
import re
from collections.abc import Callable, Iterable, Mapping
from dataclasses import dataclass, field
from functools import partial
from typing import TextIO, TypeVar, cast

from asm_emit.elf_sections import ELFSections, SectionKind
from asm_emit.stack_metadata import StackSizeSections
from debuginfo.builder import DebugFunction
from debuginfo.module import ModuleDebug
from ir.ir import (
    Block,
    BlockEdge,
    Operation,
    Value,
)
from ir.print import format_operation_name
from llvm_ir.function import Function
from llvm_ir.globals import ComdatSelectionKind, GlobalValue, is_local_linkage
from llvm_ir.intrinsics import function_attributes
from llvm_ir.linkage import Linkage
from llvm_ir.metadata import MDString, MDTuple
from llvm_ir.module import Module
from llvm_ir.target import ObjectFormat
from llvm_ir.visibility import Visibility
from mir.arbitrary import ARBITRARY, ARBITRARY_STATE, is_arbitrary
from mir.block_address import block_address_symbol, split_block_address_symbol
from mir.emitted_blocks import is_empty, landing_block
from mir.jump_table import MIJumpTable, jump_tables
from mir.mifunction import (
    BLOCKS_LAYOUTED,
    DYNAMIC_STACK,
    REGISTERS_ASSIGNED,
    SCHEDULED,
    MIFunction,
    block_address,
    block_alignment,
    successor_probabilities,
)
from mir.mioperation import (
    IS_CALL,
    ControlFlowShape,
    FixedRegisterOperand,
    FixedRegisterResult,
    MIOperandSpec,
    MIOperation,
    MIOperationName,
    ReadRegister,
    RegisterClassOperand,
    RegisterClassResult,
    WriteRegister,
    operand_constraints,
)
from mir.pseudo_probe import PseudoProbe, block_probes, call_probe, probe_text
from mir.registers import (
    Register,
    SubRegIndex,
    get_recursive_sub_register,
    outer_register,
)
from mir.traits import NO_CODE
from mir.verify_registers import assigned_register
from passes.version import IDENT

from . import fp80_expression, fp80_regions
from .conditional_tails import conditional_tails, names_callee
from .division import GUARDED_DIVISIONS
from .gen.instructions import (
    I_AVX2_SETALLONES,
    I_AVX512_128_SET0,
    I_AVX512_128_SETALLONES,
    I_AVX512_256_SET0,
    I_AVX512_256_SETALLONES,
    I_AVX512_512_SET0,
    I_AVX512_512_SETALLONES,
    I_AVX_SET0,
    I_KSET1W,
    I_RDFLAGS64,
    I_V_SET0,
    I_V_SETALLONES,
    I_WRFLAGS64,
    I_XBEGIN,
    I_JMP64m,
    I_MOV32r0,
    I_MULX64Hrm,
    I_MULX64Hrr,
    I_SETB_C32r,
    I_SETB_C64r,
    I_TAILJMPd64,
    I_TLS_addr64,
    I_TLS_base_addr64,
    I_TLS_desc64,
    I_TLSCall_64,
    TLS_desc64Properties,
)
from .gen.registers import (
    CLS_GR8,
    CLS_GR8_ABCD_H,
    CLS_GR8_NOREX,
    CLS_GR16,
    CLS_GR16_NOREX,
    CLS_GR32,
    CLS_GR32_NOREX,
    CLS_GR64,
    CLS_GR64_NOREX,
    CLS_VR128X,
    CLS_VR256X,
    CLS_VR512,
    X86SubReg,
)
from .inline_asm import (
    I_INLINEASM,
    I_INLINEASM_BR,
    AsmOperand,
    AsmOperandKind,
    InlineAsmError,
    InlineAsmOperandError,
    InlineAsmProperties,
    format_immediate,
    format_inline_asm,
    operand_sub_register,
)
from .instruction_length import estimated_length
from .lsda import (
    CallSite,
    LSDAPlan,
    ModuleExceptions,
    add_call_site,
    is_invoke,
    lsda_plan,
    personality_reference,
    write_lsda,
    write_module_exception_data,
)
from .naked import naked_body
from .operands import (
    CCODE,
    CCODE_ASMNAME,
    AddressOperand,
    AddressProperties,
    BranchTargetOperand,
    CallTargetOperand,
    CCodeOperand,
    ConstantAddress,
    ImmediateOperand,
    RelocationType,
    ccode_hardware,
    ccode_needs_parity,
)
from .policy import function_policy
from .setcc import I_SETCC32r
from .stack_probe import (
    I_STACK_PROBE_DYNAMIC,
    I_STACK_PROBE_FIXED,
    StackProbeProperties,
)
from .traits import LOCK_PREFIX
from .unwind import CFIDirective, CFIRows, cfi_rows


@dataclass(frozen=True, slots=True)
class _StructorSections:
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
class _AssemblyFormat:
    global_prefix: str
    private_label_prefix: str
    constant_section: str
    function_type: str
    object_type: str
    function_size: str
    object_size: str
    plt_suffix: str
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
    constructors: _StructorSections
    destructors: _StructorSections | None
    # Darwin's thread-local variables: each has a descriptor that code calls
    # through, and its image under another name. ELF has `.tdata`/`.tbss`.
    thread_local_descriptors: bool
    # Exception tables (x86/lsda.py): their section, the encoding of the
    # `.cfi_lsda` reference, and whether the personality and type infos are
    # reached through DW.ref and stubs of the module's own, as on ELF, or
    # through the GOT, which Mach-O's assembler sets up.
    lsda_section: str
    lsda_encoding: int
    eh_stubs: bool

    def private_label(self, name: str) -> str:
        """Name a temporary label omitted from the object symbol table."""
        return f"{self.private_label_prefix}{name}"

    def symbol_name(self, name: str, linkage: Linkage) -> str:
        # A leading \x01 asks for the rest of the name as it is, without the
        # format's decoration.
        if name.startswith("\x01"):
            return _quoted(name[1:])
        if linkage is Linkage.PRIVATE:
            return _quoted(self.private_label(name))
        return _quoted(f"{self.global_prefix}{name}")


_PLAIN_SYMBOL = re.compile(r"[A-Za-z_.$][A-Za-z0-9_.$]*")


def _quoted(symbol: str) -> str:
    """`symbol` as the assembler reads it: in quotes unless it is plain."""
    if _PLAIN_SYMBOL.fullmatch(symbol):
        return symbol
    escaped = symbol.replace("\\", "\\\\").replace('"', '\\"')
    return f'"{escaped}"'


_ASSEMBLY_FORMATS = {
    ObjectFormat.ELF: _AssemblyFormat(
        global_prefix="",
        private_label_prefix=".L",
        constant_section=".section\t.rodata",
        function_type=".type\t{name},@function\n",
        object_type=".type\t{name},@object\n",
        function_size=".size\t{name}, {end_label}-{name}\n",
        object_size=".size\t{name}, {size}\n",
        plt_suffix="@PLT",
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
        constructors=_StructorSections(
            '.section\t.init_array{priority},"aw",@init_array',
            '.section\t.init_array{priority},"awG",@init_array,{group},comdat',
            priorities=True,
        ),
        destructors=_StructorSections(
            '.section\t.fini_array{priority},"aw",@fini_array',
            '.section\t.fini_array{priority},"awG",@fini_array,{group},comdat',
            priorities=True,
        ),
        thread_local_descriptors=False,
        lsda_section='.section\t.gcc_except_table,"a",@progbits',
        lsda_encoding=0x1B,
        eh_stubs=True,
    ),
    ObjectFormat.MACHO: _AssemblyFormat(
        global_prefix="_",
        private_label_prefix="L",
        constant_section=".section\t__TEXT,__const",
        function_type="",
        object_type="",
        function_size="",
        object_size="",
        plt_suffix="",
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
        constructors=_StructorSections(
            ".section\t__DATA,__mod_init_func,mod_init_funcs", None, priorities=False
        ),
        destructors=None,
        thread_local_descriptors=True,
        lsda_section=".section\t__TEXT,__gcc_except_tab",
        lsda_encoding=0x10,
        eh_stubs=False,
    ),
}


def _assembly_format(object_format: ObjectFormat) -> _AssemblyFormat:
    try:
        return _ASSEMBLY_FORMATS[object_format]
    except KeyError:
        raise ValueError(
            f"x86 emission does not support {object_format.value}"
        ) from None


def x86_symbol_names(
    globals_: Iterable[GlobalValue], object_format: ObjectFormat = ObjectFormat.ELF
) -> dict[str, str]:
    format = _assembly_format(object_format)
    # Only private linkage takes the assembler's temporary label prefix, which
    # keeps the symbol out of the object file's symbol table entirely. Internal
    # linkage keeps its name and is made local by the absence of `.globl`, so
    # that a debugger or a backtrace can still name it.
    return {
        global_value.name: format.symbol_name(global_value.name, global_value.linkage)
        for global_value in globals_
    }


@dataclass(slots=True)
class _EmitContext:
    out: TextIO
    symbol_names: Mapping[str, str]
    block_labels: Mapping[Block, str]
    format: _AssemblyFormat
    # Whether the function may use VEX encodings, which pseudo instructions
    # expand to as LLVM's expandPostRAPseudo() does.
    avx: bool = False
    # Whether runtime functions are called through the GOT (RtLibUseGOT).
    rtlib_use_got: bool = False
    function_number: int = 0
    function_name: str = ""
    jump_table_numbers: dict[MIJumpTable, int] = field(default_factory=dict)
    # The `.cfi_*` directives of a function with unwind tables.
    cfi: CFIRows | None = None
    # A function with an exception table: its call sites so far, where the
    # stretch of code after the last one started and whether it holds a
    # call that may throw (x86/lsda.py).
    lsda: LSDAPlan | None = None
    call_sites: list[CallSite] = field(default_factory=list)
    gap_start: str = ""
    gap_has_call: bool = False
    # The module's functions and variables by name, for what the LLVM
    # declaration of a callee promises.
    globals: Mapping[str, GlobalValue] = field(default_factory=dict)
    labels: int = 0
    # The inline assembly so far, for `${:uid}`.
    inline_asm_count: int = 0
    fp80_plan: fp80_regions.RegionPlan = field(default_factory=fp80_regions.RegionPlan)
    fp80_bridges: dict[BlockEdge, Block] = field(default_factory=dict)
    # The tail jumps that branches make themselves (x86/conditional_tails.py).
    tail_jumps: Mapping[Block, Operation] = field(default_factory=dict)
    # Those of them that a conditional branch makes: it runs more often than
    # it jumps, so no pseudo probe may count it (doc/pseudo_probes.md).
    uncounted: frozenset[Block] = frozenset()
    # The least bytes a line run's fetch-line directive must be able to add
    # beyond the block's own alignment for a fall-through to jump over the
    # padding; 0 jumps wherever it pads, -1 drops the directive on a
    # fall-through entry (`_emit_line_run()`).
    line_run_entry_jump: int = 0
    # The function's own symbol.
    emitted_name: str = ""


def _symbol_name(ctx: _EmitContext, name: str) -> str:
    known = ctx.symbol_names.get(name)
    if known is not None:
        return known
    label = block_address_assembly_label(ctx.format, name)
    if label is not None:
        return label
    return f"{ctx.format.global_prefix}{name}"


def block_address_assembly_label(format: _AssemblyFormat, symbol: str) -> str | None:
    """The private label of a symbol from `block_address_symbol()`, where an
    indirect branch lands (mir/block_address.py); None for other symbols."""
    parts = split_block_address_symbol(symbol)
    if parts is None:
        return None
    function, label = parts
    # The length keeps `a_b` and `c` apart from `a` and `b_c`.
    return _quoted(format.private_label(f"BA{len(function)}_{function}_{label}"))


def _is_conditional(operation: Operation) -> bool:
    name = operation.name
    return (
        isinstance(name, MIOperationName)
        and name.control_flow is ControlFlowShape.CONDITIONAL
    )


def _block_label(ctx: _EmitContext, block: Block) -> str:
    return ctx.block_labels[block]


def _jump_target(ctx: _EmitContext, block: Block) -> str:
    """What a jump or a conditional branch to `block` names: the callee, where
    the block is only a tail jump."""
    jump = ctx.tail_jumps.get(block)
    if jump is None:
        return _block_label(ctx, block)
    target = I_TAILJMPd64.OP_dst
    assert isinstance(target, CallTargetOperand)
    return _call_target_op(ctx, jump, target)


def _jump_table_label(ctx: _EmitContext, index: int) -> str:
    name = ctx.function_name.removeprefix("\x01")
    return _quoted(ctx.format.private_label(f"JTI{ctx.function_number}_{index}_{name}"))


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


def symbol_directives(
    format: _AssemblyFormat,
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


def _asm_string(data: bytes, escapes: Mapping[int, str] = _ASCII_ESCAPES) -> str:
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


def x86_emit_module_footer(
    out: TextIO, object_format: ObjectFormat, module: Module | None = None
) -> None:
    """Emit frontend identities before the target's own module footer."""
    if object_format is ObjectFormat.ELF and module is not None:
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
            f'\t.ident\t"{_asm_string(value, _IDENT_ESCAPES)}"\n' for value in strings
        )
    out.write(_assembly_format(object_format).module_footer)


def x86_emit_module_preamble(
    out: TextIO, module: Module | None, *, intel: bool = False
) -> None:
    """Set generated code's dialect and emit any file-scope assembler text."""
    if intel:
        out.write("\t.att_syntax prefix\n")
    if module is None or not module.module_asm:
        return
    out.write("\t.text\n\t#APP\n")
    if intel:
        out.write("\t.intel_syntax noprefix\n")
    # LLVM uses each fragment's target_cpu/target_features for its integrated
    # assembler, with no X86 feature directives in textual output. As with
    # llc -no-integrated-as, the downstream assembler reads the fragments.
    for fragment in module.module_asm:
        out.write(fragment.decode("utf-8", "surrogateescape"))
        if not fragment.endswith(b"\n"):
            out.write("\n")
    out.write("\t#NO_APP\n")
    out.write("\t.att_syntax prefix\n" if intel else "\t.att_syntax\n")
    out.write("\t.text\n")


def _begin_function(
    out: TextIO,
    name: str,
    linkage: Linkage,
    alignment: int,
    format: _AssemblyFormat,
    visibility: Visibility = Visibility.DEFAULT,
    section: str = ".text",
) -> None:
    global_directive = symbol_directives(format, name, linkage, visibility)
    # Nothing executes the padding in front of a function, so its fill byte
    # does not matter.
    align_directive = (
        f".p2align\t{alignment.bit_length() - 1}, 0x90\n" if alignment > 1 else ""
    )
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


def _att_asmstring(asmstring: str) -> str:
    """The AT&T variant of `asmstring`, the first of each `{...|...}`, as
    LLVM's FlattenAsmStringVariants() takes it: a brace after `$` or `\\`
    opens no variants, and braces nest within them, so that a masked
    instruction's `${dst} {${mask}}` keeps its literal braces."""
    result: list[str] = []
    rest = asmstring
    while rest:
        start = next(
            (
                i
                for i, char in enumerate(rest)
                if char == "{" and (i == 0 or rest[i - 1] not in "$\\")
            ),
            None,
        )
        if start is None:
            result.append(rest)
            break
        result.append(rest[:start])
        depth, end = 1, start + 1
        while end < len(rest):
            if rest[end] == "}" and rest[end - 1] != "\\":
                depth -= 1
                if depth == 0:
                    break
            elif rest[end] == "{":
                depth += 1
            end += 1
        result.append(rest[start + 1 : end].split("|")[0])
        rest = rest[end + 1 :]
    return "".join(result)


def _att_register(register: Register) -> str:
    return f"%{register.asmname}"


def _arbitrary_register(
    operation: MIOperation, constraint: FixedRegisterOperand | RegisterClassOperand
) -> Register:
    """The register an operand reading an ARBITRARY value names: any the operand
    allows, as its bits do not matter (mir/arbitrary.py). A tied operand
    reads the result's register, which the instruction overwrites."""
    if isinstance(constraint, FixedRegisterOperand):
        return constraint.expected_register
    if constraint.tied_to is not None:
        result_type = operation.results[constraint.tied_to].type
        assert isinstance(result_type, RegisterClassResult)
        return result_type.register
    return next(iter(constraint.register_class))


def _operand_register(
    operation: MIOperation,
    operand_index: int,
    view: SubRegIndex | None = None,
) -> str:
    operands = operation.operands
    constraints = operand_constraints(operation)
    operand = operands[operand_index]
    value = operand.value
    assert isinstance(value, Value)
    value_type = value.type
    assert isinstance(value_type, (FixedRegisterResult, RegisterClassResult))
    constraint = constraints[operand_index]
    assert isinstance(constraint, (FixedRegisterOperand, RegisterClassOperand))
    if is_arbitrary(value):
        register = _arbitrary_register(operation, constraint)
    else:
        register = value_type.register
    subregister_index = constraint.subregister_index
    if subregister_index is not None:
        sub_register = get_recursive_sub_register(register, subregister_index)
        assert sub_register is not None
        register = sub_register
    if isinstance(constraint, RegisterClassOperand) and constraint.outer_class:
        register = outer_register(register, constraint.outer_class)
    if view is not None:
        sub_register = get_recursive_sub_register(register, view)
        assert sub_register is not None
        register = sub_register
    return _att_register(register)


def _named_registers(operation: MIOperation) -> list[Register]:
    """The registers the instruction names, as it names them: operands and
    results with their subregister index applied, address registers too."""
    registers: list[Register] = []
    for operand, constraint in zip(
        operation.operands, operand_constraints(operation), strict=True
    ):
        if not isinstance(constraint, (FixedRegisterOperand, RegisterClassOperand)):
            continue
        value_type = operand.value.type
        if is_arbitrary(operand.value) or not isinstance(
            value_type, (FixedRegisterResult, RegisterClassResult)
        ):
            continue
        registers.append(_selected(value_type.register, constraint.subregister_index))
    for result in operation.results:
        result_type = result.type
        if isinstance(result_type, (FixedRegisterResult, RegisterClassResult)):
            registers.append(
                _selected(result_type.register, result_type.subregister_index)
            )
    return registers


def _selected(register: Register, subregister_index: SubRegIndex | None) -> Register:
    if subregister_index is None:
        return register
    sub_register = get_recursive_sub_register(register, subregister_index)
    assert sub_register is not None
    return sub_register


_GENERAL_PURPOSE = (CLS_GR8, CLS_GR16, CLS_GR32, CLS_GR64)
_NO_REX = (CLS_GR8_NOREX, CLS_GR16_NOREX, CLS_GR32_NOREX, CLS_GR64_NOREX)


def _check_high_byte_encoding(operation: MIOperation) -> None:
    """An instruction naming AH, BH, CH or DH has no REX prefix, so none of
    its other registers may need one: R8 to R15 or SIL, DIL, BPL and SPL.
    The NOREX instructions' register classes (`x.gr64_abcd`, `x.gr64_norex`)
    ensure this; the register verifier checks those classes."""
    registers = _named_registers(operation)
    if not any(register in CLS_GR8_ABCD_H for register in registers):
        return
    for register in registers:
        if any(register in cls for cls in _GENERAL_PURPOSE) and not any(
            register in cls for cls in _NO_REX
        ):
            raise ValueError(
                f"{operation.name.name} names a high-byte register and "
                f"{register.asmname}, which needs a REX prefix"
            )


def _read_register_op(operation: MIOperation, spec: ReadRegister) -> str:
    return _operand_register(operation, spec.operand_index)


def _write_register_op(operation: MIOperation, spec: WriteRegister) -> str:
    result_index = spec.result_index
    results = operation.results
    result = results[result_index]
    result_type = result.type
    assert isinstance(result_type, (FixedRegisterResult, RegisterClassResult))
    register = result_type.register
    assert register is not None
    subregister_index = result_type.subregister_index
    if operation.name is I_SETCC32r:
        subregister_index = X86SubReg.sub_8bit
    if subregister_index is not None:
        sub_register = get_recursive_sub_register(register, subregister_index)
        assert sub_register is not None
        register = sub_register
    return _att_register(register)


# Relocations an immediate or a displacement without base register can have:
# the symbol's address, or a thread-local variable's offset.
_IMMEDIATE_RELOCATIONS = {
    RelocationType.ABSOLUTE: "",
    RelocationType.TPOFF: "@TPOFF",
    RelocationType.DTPOFF: "@DTPOFF",
}
# RIP-relative references to something the linker sets up for a symbol.
_RIP_RELOCATIONS = {
    RelocationType.RIPREL: "",
    RelocationType.GOTPCREL: "@GOTPCREL",
    RelocationType.GOTTPOFF: "@GOTTPOFF",
    RelocationType.TLSGD: "@TLSGD",
    RelocationType.TLSLD: "@TLSLD",
    RelocationType.TLVP: "@TLVP",
    RelocationType.TLSDESC: "@tlsdesc",
}


def _immediate_op(
    ctx: _EmitContext, operation: MIOperation, spec: ImmediateOperand
) -> str:
    operand_name = spec.name
    assert isinstance(operand_name, str)
    value = getattr(operation.properties, operand_name)
    if isinstance(value, ConstantAddress):
        assert not spec.rounding and value.relocation in _IMMEDIATE_RELOCATIONS
        symbol = value.symbol_or_stackaddress
        assert isinstance(symbol, str)
        result = "$" + _symbol_name(ctx, symbol)
        result += _IMMEDIATE_RELOCATIONS[value.relocation]
        if value.offset:
            result += f"{value.offset:+d}"
        return result
    assert isinstance(value, int)
    if spec.rounding:
        assert 0 <= value < 4
        return ("{rn-sae}", "{rd-sae}", "{ru-sae}", "{rz-sae}")[value]
    return f"${value}"


def _branch_target_op(
    ctx: _EmitContext, operation: MIOperation, _spec: BranchTargetOperand
) -> str:
    name = operation.name
    assert isinstance(name, MIOperationName)
    assert name.control_flow in (
        ControlFlowShape.JUMP,
        ControlFlowShape.CONDITIONAL,
        ControlFlowShape.CONDITIONAL_FIXED,
    )
    target = operation.block.outs[0].dest
    if names_callee(operation):
        return _jump_target(ctx, target)
    return _block_label(ctx, target)


def _call_target_op(
    ctx: _EmitContext, operation: MIOperation, spec: CallTargetOperand
) -> str:
    operand_name = spec.name
    assert isinstance(operand_name, str)
    value = getattr(operation.properties, operand_name)
    assert isinstance(value, ConstantAddress)
    symbol = value.symbol_or_stackaddress
    assert isinstance(symbol, str)
    result = _symbol_name(ctx, symbol)
    relocation = value.relocation
    if relocation is RelocationType.RIPREL:
        # The branch displacement is pc-relative by construction, the assembler
        # picks the relocation (or resolves the target locally).
        pass
    elif relocation is RelocationType.PLT:
        result += ctx.format.plt_suffix
    else:
        raise Exception(f"Unsupported/invalid call relocation {relocation}")
    offset = value.offset
    if offset != 0:
        result += f"{offset:+d}"
    return result


def _ccode_op(operation: MIOperation, spec: CCodeOperand) -> str:
    operand_name = spec.name
    assert isinstance(operand_name, str)
    value = getattr(operation.properties, operand_name)
    assert isinstance(value, CCODE)
    # Only a branch can test the parity flag besides (_emit_conditional()).
    assert not ccode_needs_parity(value), (
        f"{format_operation_name(operation.name)} on {value.name}"
    )
    asmname = CCODE_ASMNAME.get(ccode_hardware(value))
    assert asmname is not None
    return asmname


def _address_op(ctx: _EmitContext, operation: MIOperation, spec: AddressOperand) -> str:
    operand_name = spec.name
    assert isinstance(operand_name, str)
    address_properties = getattr(operation.properties, operand_name)
    assert isinstance(address_properties, AddressProperties)
    return _memory_text(ctx, operation, address_properties)


def _memory_text(
    ctx: _EmitContext,
    operation: MIOperation,
    address_properties: AddressProperties,
    *,
    intel: bool = False,
) -> str:
    address = address_properties.address

    result = ""
    base_reg = None
    if address is not None:
        symbol = address.symbol_or_stackaddress
        if isinstance(symbol, (str, MIJumpTable)):
            relocation = address.relocation
            if isinstance(symbol, MIJumpTable):
                assert relocation in (RelocationType.RIPREL, RelocationType.ABSOLUTE)
                result = _jump_table_label(ctx, ctx.jump_table_numbers[symbol])
            else:
                result = _symbol_name(ctx, symbol)
            if relocation in _IMMEDIATE_RELOCATIONS:
                result += _IMMEDIATE_RELOCATIONS[relocation]
            elif relocation in _RIP_RELOCATIONS:
                base_reg = "%rip"
                result += _RIP_RELOCATIONS[relocation]
            else:
                raise Exception(f"Unsupported/invalid relocation {relocation}")
        else:
            assert symbol is None and address.relocation is RelocationType.ABSOLUTE

        offset = address.offset
        if offset != 0:
            result += f"{offset:+d}" if result else f"{offset:d}"

    base = address_properties.base
    index = address_properties.index
    if intel:
        terms = []
        if base_reg is not None:
            terms.append(base_reg.removeprefix("%"))
        elif base >= 0:
            terms.append(_operand_register(operation, base).removeprefix("%"))
        if index >= 0:
            term = _operand_register(operation, index).removeprefix("%")
            if address_properties.scale:
                term += f"*{1 << address_properties.scale}"
            terms.append(term)
        if result:
            terms.append(result)
        segment = address_properties.segment
        prefix = f"{segment.value}:" if segment is not None else ""
        return prefix + "[" + (" + ".join(terms) or "0") + "]"
    if base_reg is None and base < 0 and index < 0:
        # An absolute address, such as that of a load from null, or one
        # relative to a segment base: `%fs:0`.
        result = result or "0"
    if address_properties.segment is not None:
        result = f"%{address_properties.segment.value}:{result}"
    if base_reg is None and base < 0 and index < 0:
        return result

    result += "("
    if base_reg is not None:
        assert base == -1
        result += base_reg
    elif base >= 0:
        result += _operand_register(operation, base)
    if index >= 0:
        result += f",{_operand_register(operation, index)}"
        scale = address_properties.scale
        if scale > 0:
            result += f",{1 << scale}"
    result += ")"
    return result


def _invalid_op(operation: MIOperation, spec: MIOperandSpec) -> str:
    raise Exception(f"No emit code for operand {spec} of {operation.name}")


TSpec = TypeVar("TSpec", bound=MIOperandSpec)
type OperandFunc[TSpec] = Callable[[MIOperation, TSpec], str]
OPERAND_TO_STR = {
    CCodeOperand: _ccode_op,
    ReadRegister: _read_register_op,
    WriteRegister: _write_register_op,
}


def _block_targets(operation: Operation) -> list[Block]:
    name = operation.name
    if not isinstance(name, MIOperationName) or name.control_flow not in (
        ControlFlowShape.JUMP,
        ControlFlowShape.CONDITIONAL,
        ControlFlowShape.CONDITIONAL_FIXED,
        ControlFlowShape.INVOKE,
        ControlFlowShape.ALWAYS,
        ControlFlowShape.INDIRECT,
        ControlFlowShape.ASM_GOTO,
    ):
        return []
    return [edge.dest for edge in operation.block.outs]


# vpternlogd with all ones as its truth table sets every bit.
_TERNLOG_ONES = "vpternlogd\t{$255, $dst, $dst, $dst|$dst, $dst, $dst, 255}"

# Pseudo instructions LLVM expands after allocation, which have no assembly
# string of their own; those of `_AVX_PSEUDO_ASMSTRINGS` differ with AVX.
_PSEUDO_ASMSTRINGS: dict[MIOperationName, str] = {
    I_KSET1W: "kxnorw\t$dst, $dst, $dst",
    I_MOV32r0: "xor{l}\t{$dst, $dst|$dst, $dst}",
    I_SETB_C32r: "sbb{l}\t{$dst, $dst|$dst, $dst}",
    I_SETB_C64r: "sbb{q}\t{$dst, $dst|$dst, $dst}",
    I_V_SET0: "xorps\t{$dst, $dst|$dst, $dst}",
    I_V_SETALLONES: "pcmpeqd\t{$dst, $dst|$dst, $dst}",
    # YMM zero and all ones exist only with AVX2; vxorps zeroes the register.
    I_AVX_SET0: "vxorps\t{$dst, $dst, $dst|$dst, $dst, $dst}",
    I_AVX2_SETALLONES: "vpcmpeqd\t{$dst, $dst, $dst|$dst, $dst, $dst}",
    # xmm16 to xmm31, which only EVEX instructions reach (false_dependencies.py).
    I_AVX512_128_SET0: "vpxord\t{$dst, $dst, $dst|$dst, $dst, $dst}",
    # And what allocation rematerializes there (x86/evex.py), as LLVM
    # expands them.
    I_AVX512_256_SET0: "vpxord\t{$dst, $dst, $dst|$dst, $dst, $dst}",
    I_AVX512_128_SETALLONES: _TERNLOG_ONES,
    I_AVX512_256_SETALLONES: _TERNLOG_ONES,
    # The zero and all ones of ZMM registers.
    I_AVX512_512_SET0: "vpxord\t{$dst, $dst, $dst|$dst, $dst, $dst}",
    I_AVX512_512_SETALLONES: _TERNLOG_ONES,
    # The flags register, through the stack (x86/isel/_isel_system.py).
    I_RDFLAGS64: "pushf{q}\n\tpop{q}\t$dst",
    I_WRFLAGS64: "push{q}\t$src\n\tpopf{q}",
    # An abort comes back behind XBEGIN with its status in EAX.
    I_XBEGIN: "movl\t$-1, %eax\n\txbegin\t1f\n1:",
    # When both destinations are the same, MULX retains the high half.
    # LLVM's high-only pseudo avoids allocating a dead low-half result.
    I_MULX64Hrr: "mulx{q}\t{$src, $dst, $dst|$dst, $dst, $src}",
    I_MULX64Hrm: "mulx{q}\t{$src, $dst, $dst|$dst, $dst, $src}",
    # The general dynamic sequence is padded to 16 bytes, which is what lets
    # the linker relax it into another model in place; local dynamic needs no
    # padding (System V x86-64 TLS ABI, as LLVM's X86MCInstLower).
    I_TLS_addr64: "data16\n\tleaq\t$sym, %rdi\n\tdata16\n\tdata16\n\trex64\n"
    "\tcallq\t__tls_get_addr@PLT",
    I_TLS_base_addr64: "leaq\t$sym, %rdi\n\tcallq\t__tls_get_addr@PLT",
    # Darwin: call the function in the variable's descriptor with its address.
    I_TLSCall_64: "movq\t$sym, %rdi\n\tcallq\t*(%rdi)",
    # The TLS descriptor's function, called with the descriptor's address;
    # the call names the symbol again for the linker (`$tlscall`, filled in
    # by `_emit_operation()`), which may rewrite both instructions.
    I_TLS_desc64: "leaq\t$sym, %rax\n\tcallq\t*$tlscall(%rax)",
}
# __tls_get_addr through the GOT (`-fno-plt`): the indirect call is two
# bytes longer, so general dynamic pads with one data16 prefix less.
_GOT_PSEUDO_ASMSTRINGS: dict[MIOperationName, str] = {
    I_TLS_addr64: "data16\n\tleaq\t$sym, %rdi\n\tdata16\n\trex64\n"
    "\tcallq\t*__tls_get_addr@GOTPCREL(%rip)",
    I_TLS_base_addr64: "leaq\t$sym, %rdi\n\tcallq\t*__tls_get_addr@GOTPCREL(%rip)",
}
_AVX_PSEUDO_ASMSTRINGS: dict[MIOperationName, str] = {
    I_V_SET0: "vxorps\t{$dst, $dst, $dst|$dst, $dst, $dst}",
    I_V_SETALLONES: "vpcmpeqd\t{$dst, $dst, $dst|$dst, $dst, $dst}",
}


def _emit_stack_probe(ctx: _EmitContext, operation: Operation) -> None:
    props = operation.props(StackProbeProperties)
    step = props.step
    out = ctx.out
    if operation.name is I_STACK_PROBE_FIXED:
        function = operation.block.parent
        assert isinstance(function, MIFunction)
        tail = props.size % step
        distance = props.size - tail
        out.write(f"\tleaq\t-{distance}(%rsp), %r11\n")
        rsp_cfa = (
            ctx.cfi is not None and not function_policy(function).has_frame_pointer
        )
        if rsp_cfa:
            out.write(f"\t.cfi_def_cfa %r11, {function.frame_size + 8 - tail}\n")
        out.write(
            f"1:\n\tsubq\t${step}, %rsp\n\tmovq\t$0, (%rsp)\n"
            "\tcmpq\t%r11, %rsp\n\tjne\t1b\n"
        )
        if tail:
            out.write(f"\tsubq\t${tail}, %rsp\n")
        if rsp_cfa:
            out.write(f"\t.cfi_def_cfa %rsp, {function.frame_size + 8}\n")
        return

    target = assigned_register(operation.operands[1].value)
    scratch = assigned_register(operation.results[1])
    assert target is not None and scratch is not None
    dst, tmp = _att_register(target), _att_register(scratch)
    out.write(
        f"\tcmpq\t%rsp, {dst}\n\tje\t3f\n"
        # Close any short, unprobed tail from the previous allocation.
        "\ttestb\t$0, (%rsp)\n"
        f"1:\n\tleaq\t-{step}(%rsp), {tmp}\n"
        f"\tcmpq\t{dst}, {tmp}\n\tjbe\t2f\n"
        f"\tmovq\t{tmp}, %rsp\n\tmovq\t$0, (%rsp)\n\tjmp\t1b\n"
        f"2:\n\tmovq\t{dst}, %rsp\n\tmovq\t$0, (%rsp)\n3:\n"
    )


def _emit_operation(
    ctx: _EmitContext,
    operation: Operation,
    next_block: Block | None,
) -> None:
    """Emit an operation, omitting fallthroughs and expanding branches as needed."""
    out = ctx.out
    if (
        not isinstance(operation.name, MIOperationName)
        or operation.name in (ARBITRARY, ARBITRARY_STATE)
        or operation.has_trait(NO_CODE)
    ):
        return

    operation_name = operation.name
    assert isinstance(operation_name, MIOperationName)
    shape = operation_name.control_flow

    prefix = ctx.fp80_plan.before.get(operation)
    if prefix:
        out.write("\t" + prefix + "\n")
    if operation is operation.block.terminator():
        for edge in operation.block.outs:
            if edge in ctx.fp80_bridges and ctx.cfi is not None:
                out.write("\t.cfi_remember_state\n")
    targets = [ctx.fp80_bridges.get(edge, edge.dest) for edge in operation.block.outs]
    # An unconditional jump to the block we are about to emit is a no-op.
    if shape is ControlFlowShape.JUMP and targets[0] is next_block:
        return
    # A loop's way out that is never taken is only the jump onwards.
    if shape is ControlFlowShape.ALWAYS:
        if targets[0] is not next_block:
            out.write(f"\tjmp\t{_block_label(ctx, targets[0])}\n")
        return
    if shape is ControlFlowShape.CONDITIONAL:
        condition = getattr(operation.properties, "cond", None)
        assert isinstance(condition, CCODE)
        probabilities = successor_probabilities(operation.block)
        _emit_conditional(
            ctx,
            condition,
            targets[0],
            targets[1],
            next_block,
            prefer_not_taken=probabilities is not None
            and probabilities[1] > probabilities[0],
        )
        return

    if operation_name is I_INLINEASM:
        _emit_inline_asm(ctx, operation)
        return
    if operation_name is I_INLINEASM_BR:
        _emit_inline_asm(ctx, operation)
        # Running to its end, the template continues at its default target.
        if targets[0] is not next_block:
            out.write(f"\tjmp\t{_block_label(ctx, targets[0])}\n")
        return

    if operation_name in (I_STACK_PROBE_FIXED, I_STACK_PROBE_DYNAMIC):
        _emit_stack_probe(ctx, operation)
        return

    _check_high_byte_encoding(operation)
    if shape is ControlFlowShape.JUMP and targets[0] in ctx.tail_jumps:
        # The jump is also the tail jump of the block it names.
        if targets[0] not in ctx.uncounted:
            for probe in block_probes(targets[0]):
                _emit_pseudo_probe(ctx, probe)
            if probe := call_probe(ctx.tail_jumps[targets[0]]):
                _emit_pseudo_probe(ctx, probe)
    elif (probe := call_probe(operation)) and operation.block not in ctx.uncounted:
        _emit_pseudo_probe(ctx, probe)
    invoke_begin = _begin_call_site(ctx, operation)
    out.write("\t")
    template = ctx.fp80_plan.templates.get(operation)
    if template is None:
        if isinstance(operation.properties, fp80_expression.ExpressionProperties):
            template = fp80_expression.assembly(operation.properties.program)
        else:
            template = operation_name.asmstring
            if template is None and ctx.avx:
                template = _AVX_PSEUDO_ASMSTRINGS.get(operation_name)
            if template is None and ctx.rtlib_use_got:
                template = _GOT_PSEUDO_ASMSTRINGS.get(operation_name)
            if template is None:
                template = _PSEUDO_ASMSTRINGS.get(operation_name)
    assert template is not None, f"Unlowered operation: {operation_name.name}"
    asmstring = _att_asmstring(template)
    if operation_name.has_trait(LOCK_PREFIX):
        asmstring = f"lock\t{asmstring}"

    # Build operand representations
    for operand_spec in operation_name.operands_results:
        operand_name = operand_spec.name
        if operand_name is None:
            continue
        if isinstance(operand_spec, fp80_expression.ExpressionProgramSpec):
            continue
        if isinstance(operand_spec, AddressOperand):
            operand_string = _address_op(ctx, operation, operand_spec)
        elif isinstance(operand_spec, BranchTargetOperand):
            operand_string = _branch_target_op(ctx, operation, operand_spec)
        elif isinstance(operand_spec, CallTargetOperand):
            operand_string = _call_target_op(ctx, operation, operand_spec)
        elif isinstance(operand_spec, ImmediateOperand):
            operand_string = _immediate_op(ctx, operation, operand_spec)
        else:
            operand_type = type(operand_spec)
            operand_to_str = cast(
                OperandFunc[MIOperandSpec],
                OPERAND_TO_STR.get(operand_type, _invalid_op),
            )
            operand_string = operand_to_str(operation, operand_spec)
        asmstring = asmstring.replace(f"${{{operand_name}}}", operand_string)
        asmstring = asmstring.replace(f"${operand_name}", operand_string)
    if (
        isinstance(operation.properties, fp80_expression.ExpressionProperties)
        or operation in ctx.fp80_plan.templates
    ):
        # Input registers are variadic; addresses append only state operands.
        # Descending indices avoid replacing input1 inside input10.
        for index in range(len(operation.operands) - 1, 0, -1):
            if isinstance(
                operand_constraints(operation)[index],
                (RegisterClassOperand, FixedRegisterOperand),
            ):
                asmstring = asmstring.replace(
                    f"$input{index}", _operand_register(operation, index)
                )
    if operation_name in GUARDED_DIVISIONS:
        # One modeled full-width divisor is read through both register views.
        divisor = operation_name.OP_src1
        assert isinstance(divisor, ReadRegister)
        asmstring = asmstring.replace(
            "$divisor32",
            _operand_register(operation, divisor.operand_index, X86SubReg.sub_32bit),
        )
    if operation_name is I_TLS_desc64:
        address = operation.props(TLS_desc64Properties).sym.address
        assert isinstance(address, ConstantAddress)
        symbol = address.symbol_or_stackaddress
        assert isinstance(symbol, str)
        tlscall = _symbol_name(ctx, symbol) + "@tlscall"
        asmstring = asmstring.replace("$tlscall", tlscall)

    out.write(asmstring)
    out.write("\n")
    if invoke_begin is not None:
        _end_call_site(ctx, operation, invoke_begin)

    # An invoke continues at its normal successor; nothing jumps to the
    # landing pad, the unwinder lands there.
    if shape is ControlFlowShape.INVOKE and targets[0] is not next_block:
        out.write(f"\tjmp\t{_block_label(ctx, targets[0])}\n")

    # Conditional branches encode the taken target; the other edge falls through.
    if shape is ControlFlowShape.CONDITIONAL_FIXED:
        false_target = targets[1]
        if false_target is not next_block:
            out.write(f"\tjmp\t{_block_label(ctx, false_target)}\n")


def _inline_asm_register(operation: MIOperation, entry: AsmOperand) -> Register:
    """The whole register an operand or result of `INLINEASM` is in."""
    if entry.kind in (AsmOperandKind.RESULT, AsmOperandKind.FLAG_OUTPUT):
        result_type = operation.results[entry.index].type
        assert isinstance(result_type, (FixedRegisterResult, RegisterClassResult))
        return result_type.register
    value = operation.operands[entry.index].value
    constraint = operand_constraints(operation)[entry.index]
    assert isinstance(constraint, (FixedRegisterOperand, RegisterClassOperand))
    if is_arbitrary(value):
        return _arbitrary_register(operation, constraint)
    value_type = value.type
    assert isinstance(value_type, (FixedRegisterResult, RegisterClassResult))
    return value_type.register


def _inline_asm_operand(
    ctx: _EmitContext, operation: MIOperation, number: int, modifier: str | None
) -> str:
    """`$number` of an `INLINEASM` template, with its modifier."""
    properties = operation.props(InlineAsmProperties)
    intel = properties.intel_dialect
    entries = properties.asm.entries
    if number >= len(entries):
        raise InlineAsmError(f"inline asm template refers to operand {number}")
    entry = entries[number]
    if entry.kind is AsmOperandKind.FLAG_OUTPUT:
        raise InlineAsmError(f"inline asm template refers to flag output {number}")
    if entry.kind is AsmOperandKind.LABEL:
        # The block the edge leads to, as far as emission has it.
        edge = operation.block.outs[entry.index]
        label = _block_label(ctx, ctx.fp80_bridges.get(edge, edge.dest))
        if modifier not in (None, "l"):
            raise InlineAsmError(f"inline asm modifier {modifier} of a label")
        return label
    if entry.kind is AsmOperandKind.SYMBOL:
        assert entry.symbol is not None
        text = _symbol_name(ctx, entry.symbol)
        if entry.index:
            text += f"{entry.index:+d}"
        if modifier in ("c", "P", "p"):
            return text
        if modifier == "a":
            if intel:
                return f"[rip + {text}]"
            return f"{text}(%rip)"
        if modifier is not None:
            raise InlineAsmError(f"inline asm modifier {modifier} of a symbol")
        return f"offset {text}" if intel else f"${text}"
    if entry.kind is AsmOperandKind.IMMEDIATE:
        return format_immediate(entry.index, modifier, intel=intel)
    if entry.kind is AsmOperandKind.MEMORY:
        if modifier is not None and not (
            intel and modifier in ("b", "h", "w", "k", "q")
        ):
            raise InlineAsmError(f"inline asm modifier {modifier} of memory")
        assert entry.address is not None
        return _memory_text(ctx, operation, entry.address, intel=intel)
    register = _inline_asm_register(operation, entry)
    if entry.kind is AsmOperandKind.ADDRESS:
        if modifier != "a":
            raise InlineAsmError("inline asm address operand requires modifier a")
        return f"[{register.asmname}]" if intel else f"({_att_register(register)})"
    if intel and modifier == "V":
        modifier = "q"
    if intel and modifier in ("A", "c"):
        modifier = None
    if register in CLS_GR64:
        constraint = entry.constraint(operation)
        assert constraint is not None
        # Compare with None: the index of the 16-bit part is zero.
        default = entry.spelling
        if default is None:
            default = constraint.subregister_index
        index = operand_sub_register(default, modifier)
        if index is not None:
            sub_register = get_recursive_sub_register(register, index)
            if sub_register is None:
                # `${N:h}` of a register without a high byte, as llc words it.
                function = operation.block.parent
                template = operation.props(InlineAsmProperties).template
                raise InlineAsmOperandError(
                    f"@{getattr(function, 'name', '?')}: invalid operand in "
                    f"inline asm: {template!r}"
                )
            register = sub_register
    elif modifier is not None:
        register = _vector_register_width(register, modifier)
    return register.asmname if intel else _att_register(register)


_VECTOR_WIDTHS = {"x": CLS_VR128X, "t": CLS_VR256X, "g": CLS_VR512}


def _vector_register_width(register: Register, modifier: str) -> Register:
    """The XMM (`x`), YMM (`t`) or ZMM (`g`) register of the same number as
    the vector register `register`, as LLVM's x86 printer has them."""
    width = _VECTOR_WIDTHS.get(modifier)
    for cls in _VECTOR_WIDTHS.values():
        if width is not None and register in cls:
            return width.members[cls.members.index(register)]
    raise InlineAsmError(f"inline asm modifier {modifier} of {register.asmname}")


def _emit_inline_asm(ctx: _EmitContext, operation: MIOperation) -> None:
    """The template between the markers llc writes around it."""
    properties = operation.props(InlineAsmProperties)
    ctx.inline_asm_count += 1
    out = ctx.out
    out.write("\t#APP\n")
    for line in format_inline_asm(
        properties.template,
        partial(_inline_asm_operand, ctx, operation),
        ctx.function_number * 1000 + ctx.inline_asm_count,
        intel=properties.intel_dialect,
    ):
        out.write(f"\t{line}\n")
    out.write("\t#NO_APP\n")
    # Keep every read adjacent to the opaque flags producer. Both SETcc and
    # MOVZX leave the flags intact for any other outputs from this template.
    for entry in properties.asm.entries:
        if entry.kind is not AsmOperandKind.FLAG_OUTPUT:
            continue
        assert entry.condition is not None
        register = _inline_asm_register(operation, entry)
        low = get_recursive_sub_register(register, X86SubReg.sub_8bit)
        assert low is not None
        byte = _att_register(low)
        out.write(f"\tset{CCODE_ASMNAME[entry.condition]}\t{byte}\n")
        if entry.bits > 8:
            wide = get_recursive_sub_register(register, X86SubReg.sub_32bit)
            assert wide is not None
            out.write(f"\tmovzbl\t{byte}, {_att_register(wide)}\n")


def _call_site_label(ctx: _EmitContext) -> str:
    ctx.labels += 1
    label = ctx.format.private_label(f"eh{ctx.function_number}_{ctx.labels}")
    ctx.out.write(f"{label}:\n")
    return label


def _begin_call_site(ctx: _EmitContext, operation: Operation) -> str | None:
    """Label the start of an invoke's call; note a call that may throw
    between invokes."""
    if ctx.lsda is None:
        return None
    if not is_invoke(operation):
        if operation.has_trait(IS_CALL) and not _cannot_unwind(ctx, operation):
            ctx.gap_has_call = True
        return None
    begin = _call_site_label(ctx)
    if ctx.gap_has_call:
        add_call_site(ctx.call_sites, CallSite(ctx.gap_start, begin, None, 0))
    return begin


def _cannot_unwind(ctx: _EmitContext, call: Operation) -> bool:
    """Whether `call` names a function declared `nounwind`. An indirect call,
    a runtime function without a declaration and `_Unwind_Resume`, which
    unwinds this very frame again, may all unwind."""
    for operand in cast(MIOperationName, call.name).operands_results:
        if isinstance(operand, CallTargetOperand):
            assert operand.name is not None
            target = getattr(call.properties, operand.name)
            assert isinstance(target, ConstantAddress)
            callee = ctx.globals.get(str(target.symbol_or_stackaddress))
            return isinstance(callee, Function) and any(
                not attribute.is_string and attribute.name == "nounwind"
                for attribute in function_attributes(callee)
            )
    return False


def _end_call_site(ctx: _EmitContext, operation: Operation, begin: str) -> None:
    lsda = ctx.lsda
    assert lsda is not None
    end = _call_site_label(ctx)
    pad = operation.block.outs[1].dest
    action = lsda.action.get(pad)
    add_call_site(
        ctx.call_sites,
        CallSite(
            begin,
            end,
            None if action is None else _block_label(ctx, landing_block(pad)),
            action or 0,
        ),
    )
    ctx.gap_start = end
    ctx.gap_has_call = False


def _emit_conditional(
    ctx: _EmitContext,
    condition: CCODE,
    taken: Block,
    not_taken: Block,
    next_block: Block | None,
    *,
    prefer_not_taken: bool = False,
) -> None:
    """A branch on `condition`, using whichever target comes next as the fall
    through: when that is the taken one, branch on the opposite condition to
    the other target instead. If neither target follows, branch directly to
    the more probable target and put the jump on the less probable path.
    """
    out = ctx.out
    if taken is not_taken:
        # Both edges lead to the same place, for instance after forwarding.
        if taken is not next_block:
            out.write(f"\tjmp\t{_jump_target(ctx, taken)}\n")
        return
    if taken is next_block or (not_taken is not next_block and prefer_not_taken):
        condition = CCODE(condition.value ^ CCODE.NEGATED.value)
        taken, not_taken = not_taken, taken
    hardware = CCODE_ASMNAME[ccode_hardware(condition)]
    if not ccode_needs_parity(condition):
        out.write(f"\tj{hardware}\t{_jump_target(ctx, taken)}\n")
    elif condition.value & CCODE.NEGATED.value:
        # Taken for an unordered pair as well: the rest or PF=1. Test the
        # ordinary comparison first so it can bypass the parity test.
        out.write(f"\tj{hardware}\t{_jump_target(ctx, taken)}\n")
        out.write(f"\tjp\t{_jump_target(ctx, taken)}\n")
    else:
        # Both the ordinary comparison and PF=0 must hold. A failed
        # comparison bypasses the parity test, including for nonzero row
        # guards. The fall-through target may have no label; use a local one.
        opposite = CCODE_ASMNAME[
            ccode_hardware(CCODE(condition.value ^ CCODE.NEGATED.value))
        ]
        target = "1f" if not_taken is next_block else _jump_target(ctx, not_taken)
        out.write(f"\tj{opposite}\t{target}\n")
        out.write(f"\tjnp\t{_jump_target(ctx, taken)}\n")
        if not_taken is next_block:
            out.write("1:\n")
    if not_taken is not next_block:
        out.write(f"\tjmp\t{_jump_target(ctx, not_taken)}\n")


def _emit_cfi(ctx: _EmitContext, directives: Iterable[CFIDirective]) -> None:
    for directive in directives:
        ctx.out.write(f"\t{directive.assembly()}\n")


# The fetch line a line run is kept within (`MIBlockProperties.line_run`),
# and the most lines a run may take to be kept within them.
_FETCH_LINE = 64
_LINE_RUN_LINES = 2


def _cycle_text(text: str, label: str | None) -> str:
    """`text` up to its last branch to `label`, the first block's, which
    closes the cycle: what follows, such as the jump out of the loop, does
    not run on each round."""
    if label is None:
        return text
    lines = text.splitlines(keepends=True)
    for index in range(len(lines) - 1, -1, -1):
        fields = lines[index].split()
        if len(fields) == 2 and fields[0].startswith("j") and fields[1] == label:
            return "".join(lines[: index + 1])
    return text


def _emit_line_run(
    ctx: _EmitContext, layout: list[Block], entry: int, start: int, count: int
) -> None:
    """Emit `count` blocks from `layout[start]`, a loop that block layout
    marked, behind a `.p2align` whose maximum skip pads exactly where the
    loop's estimated bytes, up to its last branch back to the first block,
    would otherwise take one more fetch line than they need: the assembler
    knows where the loop begins, layout does not.

    A run of S bytes starting at offset o of a line takes one more line than
    ceil(S / line) when o is more than line - ((S - 1) % line + 1), that is,
    when padding to the next line takes at most (S - 1) % line bytes.
    """
    out = ctx.out
    first = layout[start]
    label = ctx.block_labels.get(first)
    buffer = io.StringIO()
    ctx.out = buffer
    prefix_end = 0
    try:
        for index in range(entry, start + count):
            if index == start:
                prefix_end = buffer.tell()
            next_block = layout[index + 1] if index + 1 < len(layout) else None
            _emit_block(ctx, layout[index], next_block)
    finally:
        ctx.out = out
    text = buffer.getvalue()
    prefix, text = text[:prefix_end], text[prefix_end:]
    alignment = block_alignment(first)
    # The first block's own alignment directive comes first, unless it has none.
    head, body = "", text
    if alignment != 1:
        head, _, body = text.partition("\n")
        head += "\n"
    size = estimated_length(_cycle_text(body, label))
    if size is not None and alignment < size <= _FETCH_LINE * _LINE_RUN_LINES:
        skip = (size - 1) % _FETCH_LINE
        # Behind the block's own alignment the directive pads in multiples
        # of it, so `reach` is the most it can add.
        reach = skip - skip % alignment
        if skip:
            relocated = _align_line_run_prefix(
                prefix, block_alignment(layout[entry]), alignment, size
            )
            if relocated is not None:
                prefix = relocated
            elif ctx.line_run_entry_jump and not reach:
                # The directive could never pad: neither it nor the jump.
                pass
            elif (
                ctx.line_run_entry_jump < 0
                and start
                and alignment != 1
                and _falls_into_line_run(ctx, layout[start - 1], first)
            ):
                # A fall-through entry keeps only the row's own alignment.
                pass
            else:
                previous = layout[start - 1] if start else None
                # A row without an alignment of its own pads only where it
                # would cross a line, by at most `skip` bytes, and mostly not
                # at all: a jump would mostly go to the next instruction.
                if (
                    (previous is None or _falls_into_line_run(ctx, previous, first))
                    and alignment != 1
                    and reach >= ctx.line_run_entry_jump
                ):
                    if label is None:
                        label = ctx.format.private_label(
                            f"BB{ctx.function_number}_{start}"
                        )
                        body = f"{label}:\n{body}"
                    prefix += f"\tjmp\t{label}\n"
                head += f"\t.p2align\t{_FETCH_LINE.bit_length() - 1},,{skip}\n"
    out.write(prefix)
    out.write(head)
    out.write(body)


def _align_line_run_prefix(
    prefix: str, entry_alignment: int, row_alignment: int, size: int
) -> str | None:
    """Move the fetch-line directive before a bounded, branch-only entry."""
    if not prefix:
        return None
    head, body = "", prefix
    if entry_alignment != 1:
        head, _, body = prefix.partition("\n")
        head += "\n"
    prefix_size = estimated_length(body)
    if prefix_size is None:
        return None
    combined = prefix_size + row_alignment - 1 + size
    if (combined - 1) // _FETCH_LINE != (size - 1) // _FETCH_LINE:
        return None
    skip = (combined - 1) % _FETCH_LINE
    if skip:
        head += f"\t.p2align\t{_FETCH_LINE.bit_length() - 1},,{skip}\n"
    return head + body


def _falls_into_line_run(ctx: _EmitContext, source: Block, dest: Block) -> bool:
    name = source.terminator().name
    assert isinstance(name, MIOperationName)
    return any(
        edge.dest is dest
        and edge not in ctx.fp80_bridges
        and name.control_flow.can_fall_through(index)
        for index, edge in enumerate(source.outs)
    )


def _line_run_entries(
    ctx: _EmitContext, layout: list[Block], lengths: Mapping[Block, int]
) -> dict[int, tuple[int, int]]:
    """Map each emission start to the first block and length of its line run.
    `lengths` has the number of blocks of `layout` in the run a block starts."""
    runs = {}
    end = 0
    for start, block in enumerate(layout):
        if start < end or not (count := lengths.get(block, 0)):
            continue
        entry = start
        # Let a prefix of up to three blocks share the row's fetch lines
        # if control already branches to its entry.
        for prev in range(start - 1, max(end, start - 3, 1) - 1, -1):
            if not _falls_into_line_run(ctx, layout[prev], layout[prev + 1]):
                break
            if not _falls_into_line_run(ctx, layout[prev - 1], layout[prev]):
                entry = prev
                break
        end = min(start + count, len(layout))
        runs[entry] = start, end - start
    return runs


def _emit_block(ctx: _EmitContext, block: Block, next_block: Block | None) -> None:
    alignment = block_alignment(block)
    if alignment != 1:
        # No fill byte, as llc: the assembler then pads code with a few long
        # nops rather than up to 15 single-byte 0x90, which matters because
        # a fall-through into the block executes the padding.
        ctx.out.write(f"\t.p2align\t{alignment.bit_length() - 1}\n")
    label = ctx.block_labels.get(block)
    if label is not None:
        ctx.out.write(f"{label}:\n")
    address = block_address(block)
    if address is not None:
        ctx.out.write(f"{_block_address_label(ctx, address)}:\n")
    cfi = ctx.cfi
    if cfi is not None:
        _emit_cfi(ctx, cfi.at_top.get(block, ()))
    if (probes := block_probes(block)) and block not in ctx.uncounted:
        _emit_probed_operations(ctx, block, next_block, probes)
    else:
        _emit_operations(ctx, block, next_block)


def _emit_operations(ctx: _EmitContext, block: Block, next_block: Block | None) -> None:
    cfi = ctx.cfi
    for operation in block.operations:
        _emit_operation(ctx, operation, next_block)
        if cfi is not None:
            _emit_cfi(ctx, cfi.after.get(operation, ()))


def _emit_probed_operations(
    ctx: _EmitContext,
    block: Block,
    next_block: Block | None,
    probes: tuple[PseudoProbe, ...],
) -> None:
    """The block behind its probes, which count the runs of the instruction
    that follows them: without one they would count the next block's."""
    out = ctx.out
    ctx.out = io.StringIO()
    try:
        _emit_operations(ctx, block, next_block)
        text = ctx.out.getvalue()
    finally:
        ctx.out = out
    if _holds_instruction(text):
        for probe in probes:
            _emit_pseudo_probe(ctx, probe)
    out.write(text)


def _holds_instruction(text: str) -> bool:
    """Whether `text` has an instruction of ours. What inline assembly holds
    does not count, as for llc: it may be empty or another section's."""
    assembly = False
    for line in text.splitlines():
        line = line.strip()
        if line.startswith("#"):
            assembly = line == "#APP" or (assembly and line != "#NO_APP")
        elif line and not assembly and not line.startswith(".") and line[-1] != ":":
            return True
    return False


def _emit_pseudo_probe(ctx: _EmitContext, probe: PseudoProbe) -> None:
    ctx.out.write(f"\t.pseudoprobe\t{probe_text(probe)} {ctx.emitted_name}\n")


def _block_address_label(ctx: _EmitContext, label: str) -> str:
    symbol = block_address_symbol(ctx.function_name, label)
    result = block_address_assembly_label(ctx.format, symbol)
    assert result is not None
    return result


def _referenced_blocks(
    layout: list[Block], tail_jumps: Mapping[Block, Operation]
) -> set[Block]:
    """The blocks some branch names, which are the ones that need a label.
    Branches to one of `tail_jumps` name its callee instead."""
    referenced: set[Block] = set()
    for index, block in enumerate(layout):
        next_block = layout[index + 1] if index + 1 < len(layout) else None
        terminator = block.terminator()
        targets = _block_targets(terminator)
        if not targets:
            continue
        name = terminator.name
        assert isinstance(name, MIOperationName)
        if name.control_flow is ControlFlowShape.INDIRECT:
            referenced.update(targets)
            continue
        if names_callee(terminator):
            targets = [target for target in targets if target not in tail_jumps]
            if not targets:
                continue
        if name.control_flow in (ControlFlowShape.JUMP, ControlFlowShape.ALWAYS):
            if targets[0] is not next_block:
                referenced.add(targets[0])
            continue
        if name.control_flow is ControlFlowShape.CONDITIONAL_FIXED:
            # Branches such as JRCXZ retain their explicit taken target even
            # when it comes next: _emit_operation() cannot invert them.
            referenced.add(targets[0])
        if name.control_flow is ControlFlowShape.INVOKE:
            # The call-site table names the landing pad wherever it is.
            referenced.add(landing_block(targets[1]))
        if name.control_flow is ControlFlowShape.ASM_GOTO:
            # The template names its indirect targets wherever they are.
            referenced.update(targets[1:])
        # Every target that does not fall through also needs a label. Ordinary
        # conditionals become a plain jump when both targets coincide, see
        # _emit_conditional(); fixed conditionals retain the instruction above.
        referenced.update(target for target in targets if target is not next_block)
    return referenced


def x86_emit_exception_data(
    out: TextIO,
    module: ModuleExceptions,
    symbol_names: Mapping[str, str] | None = None,
    *,
    object_format: ObjectFormat = ObjectFormat.ELF,
) -> None:
    """What the exception tables of a module's functions refer to through
    indirections: the personality references and the type info stubs,
    once per module (x86/lsda.py)."""
    format = _assembly_format(object_format)
    if not format.eh_stubs:
        return
    names = symbol_names or {}
    write_module_exception_data(
        out,
        module,
        symbol=lambda name: names.get(name, f"{format.global_prefix}{name}"),
        private_label=format.private_label,
    )


def x86_emit_function(
    out: TextIO,
    name: str,
    function: MIFunction,
    *,
    function_number: int = 0,
    linkage: Linkage = Linkage.EXTERNAL,
    symbol_names: Mapping[str, str] | None = None,
    alignment: int = 16,
    object_format: ObjectFormat = ObjectFormat.ELF,
    visibility: Visibility = Visibility.DEFAULT,
    avx: bool = False,
    naked: bool = False,
    rtlib_use_got: bool = False,
    unwind_table: bool = False,
    module_exceptions: ModuleExceptions | None = None,
    comdat: str | None = None,
    footer: bool = True,
    fp80_stack_regions: bool = True,
    debug: ModuleDebug | None = None,
    line_run_entry_jump: int = 0,
    sections: ELFSections | None = None,
    stack_sizes: StackSizeSections | None = None,
) -> None:
    """Emit assembly using the function's laid-out block order and rewritten CFG.
    A function in the section group `comdat` (`function_comdat_group()`)
    takes its jump tables and exception table into the group, as their
    labels are in its code, which the linker may discard.
    `avx` says whether the function may use VEX encodings (`V_SET0`),
    `rtlib_use_got` whether it calls runtime functions through the GOT,
    `unwind_table` whether it has a frame description, whose rows
    `cfi_rows()` reads off the MIR (doc/x86_unwind.md), and with landing
    pads an exception table, whose indirections `module_exceptions` collects
    for the module writer (write_module_exception_data()); without one they
    follow the function. A function without instructions gets neither.
    With `debug`, the module's debug information, a function with a
    subprogram (`MIFunction.debug`) gets its entry's line-table row and is
    recorded for the debug sections (doc/debug_info.md).
    By default, include the object-format footer so standalone ELF assembly
    declares a non-executable stack. Module writers may pass `footer=False`
    and emit one footer after all functions and globals instead.
    `line_run_entry_jump` decides where a fall-through jumps over a line
    run's padding (`X86Policy.line_run_entry_jump`).

    Requires SCHEDULED, REGISTERS_ASSIGNED, and BLOCKS_LAYOUTED for ordinary
    functions. Naked functions instead contain verified generic MIR and
    have no frame or CFI.
    """
    format = _assembly_format(object_format)
    if not naked:
        assert function.has_property(SCHEDULED)
        assert function.has_property(REGISTERS_ASSIGNED)
        assert function.has_property(BLOCKS_LAYOUTED)

    if symbol_names is None:
        symbol_names = {}
    emitted_name = symbol_names.get(name, format.symbol_name(name, linkage))
    tables = list(jump_tables(function)) if not naked else []
    text_section = ".text"
    table_section = format.constant_section
    lsda_section = format.lsda_section
    group = (
        f"{_quoted(comdat)},comdat"
        if comdat is not None and format.comdat_groups
        else None
    )
    if group is not None:
        stem = name.removeprefix("\x01")
        text_section = f'.section\t{_quoted(".text." + stem)},"axG",@progbits,{group}'
        table_section = f'.section\t{_quoted(".rodata." + stem)},"aG",@progbits,{group}'
        lsda_section = (
            f'.section\t{_quoted(".gcc_except_table." + stem)},"aG",@progbits,{group}'
        )
    if sections is not None and (declaration := function.declaration) is not None:
        if declaration.comdat is not None:
            group = _quoted(declaration.comdat.name)
            if (
                declaration.comdat.selection_kind
                is not ComdatSelectionKind.NO_DEDUPLICATE
            ):
                group += ",comdat"
        text_section = sections.for_symbol(
            SectionKind(".text", "ax"),
            declaration,
            separate=sections.options.functions,
            explicit=declaration.section,
            comdat=declaration.comdat,
            prefix=function.section_prefix,
        )
        if tables:
            table_section = sections.for_symbol(
                SectionKind(".rodata", "a"),
                declaration,
                separate=sections.options.functions,
                comdat=declaration.comdat,
                retain=False,
            )
        if sections.options.functions or declaration.comdat is not None:
            suffix = "." + name if sections.options.unique_names else ""
            lsda_section = sections.directive(
                SectionKind(".gcc_except_table" + suffix, "a"),
                comdat=declaration.comdat,
                linked_to=emitted_name if sections.options.functions else None,
            )
    elif (
        naked
        and (declaration := function.declaration) is not None
        and declaration.section is not None
    ):
        section = declaration.section.decode(errors="surrogateescape")
        if object_format is not ObjectFormat.ELF:
            raise InlineAsmError("a custom section on a non-ELF naked function")
        suffix = '"ax",@progbits' if group is None else f'"axG",@progbits,{group}'
        text_section = f".section\t{_quoted(section)},{suffix}"
    _begin_function(
        out, emitted_name, linkage, alignment, format, visibility, text_section
    )
    function_begin = format.private_label(f"func_begin{function_number}")
    if naked:
        if stack_sizes is not None:
            out.write(f"{function_begin}:\n")
        out.writelines(f"\t{line}\n" for line in naked_body(function, function_number))
        end_label = format.private_label(f"func_end{function_number}")
        out.write(f"{end_label}:\n")
        out.write(format.function_size.format(name=emitted_name, end_label=end_label))
        if stack_sizes is not None:
            stack_sizes.emit(out, function, text_section, function_begin, group)
        if footer:
            x86_emit_module_footer(
                out, object_format, function.module.data if function.module else None
            )
        return
    # No address is in an empty function, so nothing can ask for its frame
    # description, which would only hide that of the function behind it
    # (doc/x86_isel.md, "Unreachable").
    unwind_table = unwind_table and not is_empty(function.blocks[:-1])
    lsda = lsda_plan(function) if unwind_table else None
    subprogram = (
        function.debug.subprogram
        if debug is not None and function.debug is not None
        else None
    )
    if (
        lsda is not None
        or subprogram is not None
        or (stack_sizes is not None and not function.has_property(DYNAMIC_STACK))
    ):
        out.write(f"{function_begin}:\n")
    if debug is not None and subprogram is not None:
        debug.begin_function(out, subprogram)
    if unwind_table:
        out.write("\t.cfi_startproc\n")
    if lsda is not None:
        personality = symbol_names.get(
            lsda.exceptions.personality,
            f"{format.global_prefix}{lsda.exceptions.personality}",
        )
        if format.eh_stubs:
            personality = personality_reference(personality)
        exception_label = format.private_label(f"exception{function_number}")
        out.write(
            f"\t.cfi_personality 155, {personality}\n"
            f"\t.cfi_lsda {format.lsda_encoding}, {exception_label}\n"
        )

    region_plan = (
        fp80_regions.plan(function) if fp80_stack_regions else fp80_regions.RegionPlan()
    )
    tails = conditional_tails(function, region_plan.drops)
    layout = tails.layout
    bridges: dict[BlockEdge, Block] = {}
    for block in layout:
        dropping = [edge for edge in block.outs if edge in region_plan.drops]
        if dropping and len(dropping) == len(block.outs):
            terminator = block.terminator()
            region_plan.before[terminator] = "fstp\t%st(0)"
        else:
            for edge in dropping:
                bridges[edge] = Block()
    referenced_blocks = _referenced_blocks(layout, tails.jumps)
    referenced_blocks.update(edge.dest for edge in bridges)
    block_labels = {
        block: format.private_label(f"BB{function_number}_{index}")
        for index, block in enumerate(layout)
        if block in referenced_blocks
    }
    block_labels.update(
        {
            bridge: format.private_label(f"x87_edge{function_number}_{index}")
            for index, bridge in enumerate(bridges.values())
        }
    )
    ctx = _EmitContext(
        out,
        symbol_names,
        block_labels,
        format,
        avx,
        rtlib_use_got,
        function_number,
        name,
        {table: index for index, (_, table) in enumerate(tables)},
        cfi_rows(function, layout) if unwind_table else None,
        lsda,
        gap_start=function_begin,
        globals=(
            function.module.data.symbols
            if function.module is not None and function.module.data is not None
            else {}
        ),
        fp80_plan=region_plan,
        fp80_bridges=bridges,
        tail_jumps=tails.jumps,
        uncounted=frozenset(
            block
            for block in tails.jumps
            if any(_is_conditional(edge.source.terminator()) for edge in block.ins)
        ),
        emitted_name=emitted_name,
        line_run_entry_jump=line_run_entry_jump,
    )
    runs = _line_run_entries(ctx, layout, tails.line_runs)
    index = 0
    while index < len(layout):
        run = runs.get(index)
        if run is not None:
            start, count = run
            _emit_line_run(ctx, layout, index, start, count)
            index = start + count
            continue
        next_block = layout[index + 1] if index + 1 < len(layout) else None
        _emit_block(ctx, layout[index], next_block)
        index += 1

    # Undo saved CFI rows in the reverse of their emission order. Edge pops
    # change neither RSP nor saved registers; the row is that of their source.
    for edge, bridge in reversed(bridges.items()):
        out.write(f"{block_labels[bridge]}:\n")
        if ctx.cfi is not None:
            out.write("\t.cfi_restore_state\n")
        out.write(f"\tfstp\t%st(0)\n\tjmp\t{block_labels[edge.dest]}\n")

    # Labels whose block went away, which nothing can jump to any more,
    # still need a definition for what refers to them, as llc gives them.
    landed = {block_address(block) for block in layout}
    for label in function.block_addresses:
        if label not in landed:
            out.write(f"{_block_address_label(ctx, label)}:\n")
    end_label = format.private_label(f"func_end{function_number}")
    out.write(f"{end_label}:\n")
    if lsda is not None and ctx.gap_has_call:
        add_call_site(ctx.call_sites, CallSite(ctx.gap_start, end_label, None, 0))
    out.write(format.function_size.format(name=emitted_name, end_label=end_label))
    if debug is not None and function.debug is not None and subprogram is not None:
        debug.add_function(
            DebugFunction(
                subprogram,
                variables=function.debug.variables,
                inlined=function.debug.inlined,
                called=function.debug.called,
                begin=function_begin,
                end=end_label,
                section=text_section,
                number=function_number,
            )
        )
    if unwind_table:
        out.write("\t.cfi_endproc\n")
    if stack_sizes is not None:
        stack_sizes.emit(out, function, text_section, function_begin, group)
    if lsda is not None:
        own_module = module_exceptions is None
        module = ModuleExceptions() if module_exceptions is None else module_exceptions
        module.personalities.add(lsda.exceptions.personality)
        write_lsda(
            out,
            lsda,
            ctx.call_sites,
            number=function_number,
            function_begin=function_begin,
            symbol=partial(_symbol_name, ctx),
            private_label=format.private_label,
            section=lsda_section,
            module=module,
            stubs=format.eh_stubs,
        )
        if own_module and format.eh_stubs:
            write_module_exception_data(
                out,
                module,
                symbol=partial(_symbol_name, ctx),
                private_label=format.private_label,
            )
    if tables:
        out.write(f"{table_section}\n")
        for index, (dispatch, table) in enumerate(tables):
            label = _jump_table_label(ctx, index)
            # A memory jump through the owned table reads full addresses.
            # The register dispatch instead adds the base to a signed offset.
            absolute = dispatch.terminator().name is I_JMP64m
            alignment = 3 if absolute else 2
            out.write(f".p2align\t{alignment}\n{label}:\n")
            for slot in table.entries:
                target = _block_label(ctx, dispatch.outs[slot].dest)
                if absolute:
                    out.write(f"\t.quad\t{target}\n")
                else:
                    out.write(f"\t.long\t{target}-{label}\n")
    if footer:
        x86_emit_module_footer(
            out, object_format, function.module.data if function.module else None
        )
