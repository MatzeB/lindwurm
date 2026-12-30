"""Emit the global variables of a module as assembler data.

`emit_globals()` writes every defined global variable with its
initializer, in the data layout of the module: each constant takes exactly
the allocation size of its type, struct fields sit at their offsets with the
padding between them written as zeros, and an object is followed by zeros up
to the size of its type.

- Integers and floating-point constants are their little-endian bytes, the
  latter from the encoding the parser keeps (`ConstantFP.bits`); `x86_fp80`
  is ten bytes, padded to its allocation size.
- A pointer is the address of a global or function, or of an offset into
  one (`getelementptr` constant expressions with constant indices), written
  as `sym+offset` for the assembler and linker to relocate.
- `zeroinitializer`, `null`, `undef` and `poison` are zeros.

Where the data goes: writable data in `.data`, or `.bss` when all of it is
zero; read-only data in the constant section, or, when it holds addresses,
which a position-independent executable relocates at load time, in
`.data.rel.ro`. `common` symbols are `.comm`. Linkage and visibility take
the same directives as functions (`symbol_directives()`).

`llvm.global_ctors` and `llvm.global_dtors` become `.init_array` and
`.fini_array` entries, which the C runtime runs before and after `main`,
one with a comdat key in a section of the key's group, or left out where
another object defines the key (`_emit_structors()`); `llvm.used`,
`llvm.compiler.used` and the `llvm.metadata` section have no storage.
On targets with native Mach-O sections, `llvm.used` keeps symbols
alive through linker dead stripping.

Thread-local variables hold the initial image of each thread's copy: in
`.tdata`, or `.tbss` when all zeros (ELF); on Mach-O the image goes to
`__thread_data` or `__thread_bss` under the name `<symbol>$tlv$init`, and
the symbol itself names the descriptor in `__thread_vars` that code calls
through (`_emit_thread_local()`).

An alias is a symbol set to its aliasee, `name = target+offset`, with the
linkage and visibility directives of a definition, and `.type @function`
where the aliasee is a function (`_emit_alias()`); C++ compilers make the
complete-object constructors and destructors aliases of the base-object
ones.

A symbol only declared here gets what the assembler cannot know of it, as
llc's doFinalization() writes it: its visibility where hidden or protected,
and for `extern_weak` that the reference may stay unresolved, so that the
program can test its address for null (`_declaration_directives()`).

A `blockaddress` is the private label of the block an indirect branch
lands in (mir/block_address.py).

A vector of addresses, as a vector `getelementptr` makes, is written lane
by lane.

Not supported: constant expressions other than address offsets and
differences.
"""

from __future__ import annotations

from collections.abc import Collection, Iterable, Mapping
from dataclasses import dataclass
from enum import IntEnum
from operator import itemgetter
from typing import TextIO, cast

from isel.pseudo_probes import PROBE_DESCRIPTORS
from isel.vector_legalize import constant_lane
from llvm_ir.constants import (
    CAST_OPCODES,
    BlockAddress,
    ConstantAggregateZero,
    ConstantArray,
    ConstantByte,
    ConstantDataSequential,
    ConstantExpr,
    ConstantExprOpcode,
    ConstantFP,
    ConstantInt,
    ConstantPointerNull,
    ConstantStruct,
    ConstantVector,
    DSOLocalEquivalent,
    GetElementPtrConstantExpr,
    NoCFIValue,
    PtrAddConstantExpr,
    UndefValue,
)
from llvm_ir.data_layout import DataLayout
from llvm_ir.function import Function
from llvm_ir.gep import decompose_gep, signed_index
from llvm_ir.globals import (
    ComdatSelectionKind,
    GlobalAlias,
    GlobalIFunc,
    GlobalValue,
    GlobalVariable,
)
from llvm_ir.linkage import Linkage
from llvm_ir.metadata import MDString, MDTuple, ValueAsMetadata
from llvm_ir.module import Module
from llvm_ir.target import ObjectFormat
from llvm_ir.transform import BlockLabelCache
from llvm_ir.types import ArrayType, IntegerType, StructType, Type, VectorType
from llvm_ir.unnamed_addr import UnnamedAddr
from llvm_ir.values import Value
from llvm_ir.visibility import Visibility
from mir.block_address import constant_block_address_symbol
from passes.refusal import RefusedInputError

from .elf_sections import ELFSections, SectionKind
from .format import (
    AssemblyFormat,
    StructorSections,
    asm_string,
    block_address_assembly_label,
    emit_module_footer,
    global_symbol_names,
    quoted,
    retained_symbols,
    symbol_directives,
)
from .macho import macho_section

# Constants that are all zero whatever their type.
_ZEROS = (ConstantAggregateZero, ConstantPointerNull, UndefValue)

# Names LLVM gives globals that are instructions to itself, not data.
_LLVM_ONLY = frozenset(("llvm.used", "llvm.compiler.used"))


class _DataWriter:
    """Writes constants as directives, keeping count of the bytes, and runs
    of zeros as one `.zero`."""

    def __init__(
        self,
        out: TextIO,
        layout: DataLayout,
        symbol_names: Mapping[str, str],
        format: AssemblyFormat,
        block_labels: BlockLabelCache | None = None,
    ) -> None:
        self.out = out
        self.layout = layout
        self.symbol_names = symbol_names
        self.format = format
        # The block numbering of the functions `blockaddress` constants name,
        # shared by the globals of one emission.
        self.block_labels = BlockLabelCache() if block_labels is None else block_labels
        self.written = 0
        self._zeros = 0

    def zeros(self, count: int) -> None:
        assert count >= 0
        self._zeros += count
        self.written += count

    def _flush(self) -> None:
        if self._zeros:
            self.out.write(f"\t.zero\t{self._zeros}\n")
            self._zeros = 0

    def directive(self, text: str, size: int) -> None:
        self._flush()
        self.out.write(f"\t{text}\n")
        self.written += size

    def finish(self) -> None:
        self._flush()

    def integer(self, value: int, size: int) -> None:
        """`size` little-endian bytes of `value`, in the widest directives."""
        value &= (1 << (8 * size)) - 1
        if value == 0:
            self.zeros(size)
            return
        directive = self.format.syntax.data_directives.get(size)
        if directive is not None:
            self.directive(f"{directive}\t{value}", size)
            return
        offset = 0
        for chunk in (8, 4, 2, 1):
            while size - offset >= chunk:
                self.integer(value >> (8 * offset) & ((1 << (8 * chunk)) - 1), chunk)
                offset += chunk

    def constant(self, constant: Value, type: Type) -> None:
        """`constant`, taking exactly the allocation size of `type`."""
        layout = self.layout
        size = layout.alloc_size(type)
        start = self.written
        if isinstance(constant, _ZEROS):
            self.zeros(size)
        elif isinstance(constant, ConstantDataSequential):
            data = constant.data_elements
            if not data.strip(b"\0"):
                self.zeros(len(data))
            elif data.endswith(b"\0") and b"\0" not in data[:-1]:
                self.directive(f'.asciz\t"{asm_string(data[:-1])}"', len(data))
            else:
                self.directive(f'.ascii\t"{asm_string(data)}"', len(data))
        elif isinstance(type, ArrayType):
            assert isinstance(constant, ConstantArray)
            for element in constant.operands:
                self.constant(element, type.element_type)
        elif isinstance(type, StructType):
            assert isinstance(constant, ConstantStruct)
            struct = layout.struct_layout(type)
            for field, offset, field_type in zip(
                constant.operands, struct.field_offsets, type.element_types, strict=True
            ):
                self.zeros(start + offset - self.written)
                self.constant(field, field_type)
        elif isinstance(type, VectorType):
            # Elements are packed at their bit width, without the padding the
            # allocation size would add: `<9 x i1>` takes two bytes.
            elements = self._elements(constant, type)
            width = layout.size_in_bits(type.element_type)
            if width == 8 * layout.store_size(type.element_type):
                for element in elements:
                    self.scalar(element, type.element_type)
            else:
                bits = 0
                for index, element in enumerate(elements):
                    if element.symbolic:
                        raise ValueError(
                            f"No relocation for an address in {width} bits"
                        )
                    bits |= (element.offset & ((1 << width) - 1)) << (index * width)
                self.integer(bits, layout.store_size(type))
        else:
            self.scalar(self._evaluate(constant), type)
        # Padding up to the allocation size: an x86_fp80's six bytes, a
        # struct's tail.
        self.zeros(start + size - self.written)

    def scalar(self, value: _Relocatable, type: Type) -> None:
        """An integer, floating-point or pointer value, in its store size."""
        size = self.layout.store_size(type)
        if value.plus is None and value.minus is None:
            # The bits above an odd width are zero: what loads it relies on it.
            bits = type.bits if isinstance(type, IntegerType) else 8 * size
            self.integer(value.offset & ((1 << bits) - 1), size)
            return
        directive = self.format.syntax.data_directives.get(size)
        if directive is None or size < 4:
            raise ValueError(f"No relocation for an address in {size} bytes")
        self.directive(f"{directive}\t{value}", size)

    def _evaluate(self, constant: Value) -> _Relocatable:
        """What an integer, floating-point or pointer constant comes to: a
        number, or an address and an offset, or a difference of addresses,
        which the assembler and linker work out."""
        if isinstance(constant, _ZEROS):
            return _Relocatable()
        if isinstance(constant, (ConstantInt, ConstantByte)):
            return _Relocatable(offset=constant.value)
        if isinstance(constant, ConstantFP):
            return _Relocatable(offset=constant.bits)
        if isinstance(constant, GlobalValue):
            return _Relocatable(plus=self._symbol(constant))
        if isinstance(constant, (DSOLocalEquivalent, NoCFIValue)):
            return self._evaluate(constant.operands[0])
        if isinstance(constant, GetElementPtrConstantExpr):
            gep = decompose_gep(constant, self.layout)
            if gep.terms:
                raise ValueError("getelementptr with variable indices in data")
            return self._evaluate(constant.operands[0]).add(gep.constant)
        if isinstance(constant, PtrAddConstantExpr):
            base, amount = constant.operands
            assert isinstance(amount, ConstantInt)
            assert isinstance(amount.type, IntegerType)
            offset = signed_index(amount.value, amount.type.bits)
            return self._evaluate(base).add(offset)
        if isinstance(constant, ConstantExpr):
            return self._evaluate_expression(constant)
        if isinstance(constant, BlockAddress):
            symbol = constant_block_address_symbol(constant, self.block_labels)
            label = block_address_assembly_label(self.format, symbol)
            assert label is not None
            return _Relocatable(plus=label)
        raise ValueError(f"Cannot emit initializer {type(constant).__name__}")

    def _evaluate_expression(self, expression: ConstantExpr) -> _Relocatable:
        opcode = expression.opcode
        operands = expression.operands
        if opcode is ConstantExprOpcode.TRUNC:
            value = self._evaluate(operands[0])
            if value.plus is None and value.minus is None:
                bits = self.layout.store_size(expression.type) * 8
                return _Relocatable(offset=value.offset & ((1 << bits) - 1))
            # The narrower relocation checks that the address fits.
            return value
        if opcode in CAST_OPCODES:
            return self._evaluate(operands[0])
        if opcode is ConstantExprOpcode.ADD:
            return self._evaluate(operands[0]).combine(self._evaluate(operands[1]), 1)
        if opcode is ConstantExprOpcode.SUB:
            return self._evaluate(operands[0]).combine(self._evaluate(operands[1]), -1)
        if opcode is ConstantExprOpcode.XOR:
            left, right = self._evaluate(operands[0]), self._evaluate(operands[1])
            if left.symbolic or right.symbolic:
                raise ValueError("xor of an address is not relocatable")
            return _Relocatable(offset=left.offset ^ right.offset)
        if opcode is ConstantExprOpcode.EXTRACTELEMENT:
            vector, index = operands
            vector_type = vector.type
            assert isinstance(vector_type, VectorType)
            assert isinstance(index, ConstantInt)
            return self._elements(vector, vector_type)[index.value]
        raise ValueError(f"Cannot emit a {opcode.value} expression")

    def _elements(self, constant: Value, type: VectorType) -> list[_Relocatable]:
        """The elements of a vector constant."""
        if isinstance(constant, _ZEROS):
            return [_Relocatable()] * type.num_elements
        if isinstance(constant, ConstantVector):
            return [self._evaluate(element) for element in constant.operands]
        if isinstance(constant, ConstantExpr):
            opcode = constant.opcode
            operands = constant.operands
            if opcode is ConstantExprOpcode.INSERTELEMENT:
                vector, element, index = operands
                assert isinstance(index, ConstantInt)
                elements = list(self._elements(vector, type))
                elements[index.value] = self._evaluate(element)
                return elements
            if opcode is ConstantExprOpcode.SHUFFLEVECTOR:
                first, second, mask = operands
                first_type = first.type
                assert isinstance(first_type, VectorType)
                inputs = self._elements(first, first_type) + self._elements(
                    second, first_type
                )
                mask_type = mask.type
                assert isinstance(mask_type, VectorType)
                picks = self._elements(mask, mask_type)
                return [
                    _Relocatable()
                    if isinstance(mask, UndefValue) or pick.offset < 0
                    else inputs[pick.offset]
                    for pick in picks
                ]
            if opcode in CAST_OPCODES:
                operand_type = constant.operands[0].type
                if isinstance(operand_type, VectorType):
                    return self._elements(constant.operands[0], operand_type)
            if isinstance(constant, GetElementPtrConstantExpr):
                # Lane by lane: the GEP of each lane's base and indices.
                return [
                    self._evaluate(constant_lane(constant, number))
                    for number in range(type.num_elements)
                ]
        raise ValueError(f"Cannot emit vector {constant.__class__.__name__}")

    def _symbol(self, global_value: GlobalValue) -> str:
        name = global_value.name
        return self.symbol_names.get(
            name, self.format.symbol_name(name, global_value.linkage)
        )


@dataclass(slots=True, frozen=True)
class _Relocatable:
    """`plus - minus + offset`, what a relocation can express."""

    plus: str | None = None
    minus: str | None = None
    offset: int = 0

    @property
    def symbolic(self) -> bool:
        return self.plus is not None or self.minus is not None

    def add(self, offset: int) -> _Relocatable:
        return _Relocatable(self.plus, self.minus, self.offset + offset)

    def combine(self, other: _Relocatable, sign: int) -> _Relocatable:
        """`self + other` or, with `sign` -1, `self - other`."""
        plus = [self.plus, other.plus if sign > 0 else other.minus]
        minus = [self.minus, other.minus if sign > 0 else other.plus]
        plus_symbols = [symbol for symbol in plus if symbol is not None]
        minus_symbols = [symbol for symbol in minus if symbol is not None]
        # a - a cancels out.
        for symbol in list(plus_symbols):
            if symbol in minus_symbols:
                plus_symbols.remove(symbol)
                minus_symbols.remove(symbol)
        if len(plus_symbols) > 1 or len(minus_symbols) > 1:
            raise ValueError("more than one address in a relocation")
        return _Relocatable(
            plus_symbols[0] if plus_symbols else None,
            minus_symbols[0] if minus_symbols else None,
            self.offset + sign * other.offset,
        )

    def __str__(self) -> str:
        text = self.plus or "0"
        if self.minus is not None:
            text += f"-{self.minus}"
        if self.offset > 0:
            text += f"+{self.offset}"
        elif self.offset < 0:
            text += f"{self.offset}"
        return text


def _holds_addresses(constant: Value) -> bool:
    if isinstance(
        constant,
        (
            GlobalValue,
            DSOLocalEquivalent,
            GetElementPtrConstantExpr,
            PtrAddConstantExpr,
            BlockAddress,
        ),
    ):
        return True
    if isinstance(constant, (ConstantArray, ConstantStruct, ConstantVector)):
        return any(_holds_addresses(operand) for operand in constant.operands)
    return False


def _all_zero(constant: Value) -> bool:
    if isinstance(constant, _ZEROS):
        return True
    if isinstance(constant, ConstantInt):
        return constant.value == 0
    if isinstance(constant, ConstantFP):
        return constant.bits == 0
    if isinstance(constant, ConstantDataSequential):
        return not constant.data_elements.strip(b"\0")
    if isinstance(constant, (ConstantArray, ConstantStruct, ConstantVector)):
        return all(_all_zero(operand) for operand in constant.operands)
    return False


def _alignment(global_variable: GlobalVariable, layout: DataLayout) -> int:
    return global_variable.alignment or layout.abi_alignment(global_variable.value_type)


def _partitioned_alignment(value: GlobalVariable, layout: DataLayout) -> int:
    """ELF's preferred alignment, also part of a string section's name."""
    alignment = layout.abi_alignment(value.value_type)
    if value.alignment:
        return value.alignment if value.section else max(alignment, value.alignment)
    return max(alignment, 16) if layout.alloc_size(value.value_type) > 16 else alignment


def _structor_key(key: Value) -> GlobalValue | None:
    """The global an entry of `llvm.global_ctors` or `llvm.global_dtors` is
    keyed to, under pointer casts, as LLVM's stripPointerCasts() finds it;
    None for `null` or another constant."""
    while isinstance(key, ConstantExpr) and key.opcode in (
        ConstantExprOpcode.BITCAST,
        ConstantExprOpcode.ADDRSPACECAST,
    ):
        key = key.operands[0]
    return key if isinstance(key, GlobalValue) else None


def _declaration_for_linker(key: GlobalValue, declared: Collection[Function]) -> bool:
    """LLVM's isDeclarationForLinker(): `key` is only declared here, or is
    an `available_externally` copy that served optimization only; another
    object defines it. `declared` holds the functions only declared."""
    if key.linkage is Linkage.AVAILABLE_EXTERNALLY:
        return True
    if isinstance(key, GlobalVariable):
        return not key.operands
    return isinstance(key, Function) and key in declared


def _emit_structors(
    out: TextIO,
    global_variable: GlobalVariable,
    writer: _DataWriter,
    format: AssemblyFormat,
    declared: Collection[Function],
    use_ctors: bool,
) -> None:
    """`llvm.global_ctors` and `llvm.global_dtors`: an array of `{ priority,
    function, key }`, written as LLVM's emitXXStructorList() does.

    The entries go in the order of their priorities, and a `null` function
    ends the list. An entry whose key, the third field, is a global is
    there for that global, usually the initializer of a variable in a
    comdat: if another object defines the key, it is left out, since the
    object that defines it runs it; else it goes to a section in the group
    of the key's symbol, so that the linker drops it with the copy of the
    key it drops, where the format has groups. On ELF an entry of
    priority 101 keyed to `x` is

        .section .init_array.101,"awG",@init_array,x,comdat
        .p2align 3
        .quad    init_x
    """
    initializer = global_variable.operands[0]
    if not isinstance(initializer, ConstantArray):
        return
    constructors = global_variable.name == "llvm.global_ctors"
    sections = format.constructors if constructors else format.destructors
    if use_ctors:
        name = ".ctors" if constructors else ".dtors"
        sections = StructorSections(
            f'.section\t{name}{{priority}},"aw",@progbits',
            f'.section\t{name}{{priority}},"awG",@progbits,{{group}},comdat',
            priorities=True,
            legacy=True,
        )
    entries: list[tuple[int, Value, GlobalValue | None]] = []
    for entry in initializer.operands:
        assert isinstance(entry, ConstantStruct)
        priority, function, key = entry.operands
        if isinstance(function, ConstantPointerNull):
            break
        if not isinstance(priority, ConstantInt):
            continue
        # The unsigned value, at most 65535, the default.
        value = priority.value if 0 <= priority.value <= 65535 else 65535
        entries.append((value, function, _structor_key(key)))
    entries.sort(key=itemgetter(0))
    current = None
    for priority_value, function, key_global in (
        reversed(entries) if use_ctors else entries
    ):
        group = None
        if key_global is not None:
            if _declaration_for_linker(key_global, declared):
                continue
            group = writer._symbol(key_global)
        if sections is None:
            raise ValueError(f"{global_variable.name} has no section in this format")
        section = sections.section(priority_value, group)
        if section != current:
            out.write(f"{section}\n.p2align\t3\n")
            current = section
        out.write(
            f"\t{format.syntax.data_directives[8]}\t{writer._evaluate(function)}\n"
        )


# The ELF sections of each kind of data: name, flags and type, for naming
# them again with a comdat group.
_ELF_SECTIONS = {
    "constant": (".rodata", "a", "progbits"),
    "relro": (".data.rel.ro", "aw", "progbits"),
    "bss": (".bss", "aw", "nobits"),
    "data": (".data", "aw", "progbits"),
}


def _section(global_variable: GlobalVariable, format: AssemblyFormat) -> str:
    """The section directive for a global: its own `section` if it names
    one, else by kind; in the global's comdat group where the format has
    them."""
    initializer = global_variable.operands[0]
    if global_variable.constant:
        # LLVM's Static rule assumes link-time resolution. A non-PIE can
        # still need dynamic relocations for shared-library symbols that
        # cannot be copy-relocated. Keep the patches together in RELRO to
        # avoid text relocations and scattered copy-on-write faults.
        kind = "relro" if _holds_addresses(initializer) else "constant"
    elif _all_zero(initializer) and format.bss_section is not None:
        kind = "bss"
    else:
        kind = "data"
    comdat = global_variable.comdat
    group = (
        comdat.name
        if comdat is not None
        and format.comdat_groups
        and comdat.selection_kind is not ComdatSelectionKind.NO_DEDUPLICATE
        else None
    )
    explicit = global_variable.section
    if explicit is not None:
        if format.syntax.macho_sections:
            return macho_section(explicit)
        name = explicit.decode(errors="surrogateescape")
        if not format.comdat_groups:
            return f".section\t{name}"
        flags, type = ("a", "progbits") if kind == "constant" else ("aw", "progbits")
    elif (
        format.syntax.macho_sections
        and kind == "constant"
        and global_variable.linkage
        in (Linkage.EXTERNAL, Linkage.INTERNAL, Linkage.PRIVATE)
        and global_variable.unnamed_addr is UnnamedAddr.GLOBAL
        and global_variable.alignment < 32
        and _string_entry_size(initializer) == 1
    ):
        return ".section\t__TEXT,__cstring,cstring_literals"
    elif group is not None:
        name, flags, type = _ELF_SECTIONS[kind]
    else:
        return {
            "constant": format.constant_section,
            "relro": format.relro_section,
            "bss": format.bss_section or format.data_section,
            "data": format.data_section,
        }[kind]
    if group is None:
        return f'.section\t{name},"{flags}",@{type}'
    return f'.section\t{name},"{flags}G",@{type},{quoted(group)},comdat'


def _string_entry_size(value: Value) -> int:
    type = value.type
    if not isinstance(type, ArrayType) or type.num_elements == 0:
        return 0
    element = type.element_type
    if not isinstance(element, IntegerType) or element.bits not in (8, 16, 32):
        return 0
    width = element.bits // 8
    if isinstance(value, ConstantDataSequential):
        if (
            value.data_elements.endswith(b"\0")
            and b"\0" not in value.data_elements[:-1]
        ):
            return width
    elif isinstance(value, ConstantAggregateZero):
        if type.num_elements == 1:
            return width
    elif isinstance(value, ConstantArray):
        elements = value.operands
        if (
            all(isinstance(item, ConstantInt) and item.value for item in elements[:-1])
            and isinstance(last := elements[-1], ConstantInt)
            and last.value == 0
        ):
            return width
    return 0


def _partitioned_data_kind(
    value: GlobalVariable, layout: DataLayout, nozero_bss: bool
) -> SectionKind:
    initializer = value.operands[0]
    if value.thread_local_mode is not None:
        if not nozero_bss and _suitable_for_bss(value):
            return SectionKind(".tbss", "awT", "nobits")
        return SectionKind(".tdata", "awT")
    if not value.constant:
        if not nozero_bss and value.section is None and _all_zero(initializer):
            return SectionKind(".bss", "aw", "nobits")
        return SectionKind(".data", "aw")
    # An address still needs relocation even when statically linked, so it
    # cannot be in an SHF_MERGE section.
    relocation = _relocation_kind(initializer)
    # As in _section(), keep potentially dynamic relocations in RELRO
    # regardless of the code's relocation model.
    if relocation is _Relocation.DYNAMIC:
        return SectionKind(".data.rel.ro", "aw")
    if relocation is _Relocation.NONE and value.unnamed_addr is UnnamedAddr.GLOBAL:
        if width := _string_entry_size(initializer):
            align = _partitioned_alignment(value, layout)
            return SectionKind(f".rodata.str{width}.{align}", "aMS", entry_size=width)
        size = layout.alloc_size(value.value_type)
        if size in (4, 8, 16, 32):
            return SectionKind(f".rodata.cst{size}", "aM", entry_size=size)
    return SectionKind(".rodata", "a")


class _Relocation(IntEnum):
    NONE = 0
    LOCAL = 1
    DYNAMIC = 2


def _pointer_integer_base(value: Value) -> Value | None:
    if not isinstance(value, ConstantExpr) or value.opcode not in (
        ConstantExprOpcode.PTRTOINT,
        ConstantExprOpcode.PTRTOADDR,
    ):
        return None
    base = value.operands[0]
    while isinstance(base, GetElementPtrConstantExpr) and base.inbounds:
        base = base.operands[0]
    return base


def _relocation_kind(value: Value) -> _Relocation:
    if isinstance(value, (GlobalValue, BlockAddress)):
        return _Relocation.DYNAMIC
    if isinstance(value, ConstantExpr) and value.opcode is ConstantExprOpcode.SUB:
        lhs, rhs = map(_pointer_integer_base, value.operands)
        if (
            isinstance(lhs, BlockAddress)
            and isinstance(rhs, BlockAddress)
            and lhs.operands[0] is rhs.operands[0]
        ):
            return _Relocation.NONE
        if (
            isinstance(rhs, GlobalValue)
            and rhs.dso_local
            and (
                isinstance(lhs, DSOLocalEquivalent)
                or (isinstance(lhs, GlobalValue) and lhs.dso_local)
            )
        ):
            return _Relocation.LOCAL
    if isinstance(
        value,
        (
            ConstantExpr,
            ConstantArray,
            ConstantStruct,
            ConstantVector,
            DSOLocalEquivalent,
            NoCFIValue,
        ),
    ):
        return max(
            (_relocation_kind(operand) for operand in value.operands),
            default=_Relocation.NONE,
        )
    return _Relocation.NONE


def _partitioned_data_section(
    sections: ELFSections,
    value: GlobalVariable,
    layout: DataLayout,
    pool_function: Function | None,
) -> str:
    kind = _partitioned_data_kind(value, layout, sections.options.nozero_bss)
    explicit = value.section
    if explicit is None:
        attribute = {
            ".bss": "bss-section",
            ".data": "data-section",
            ".data.rel.ro": "relro-section",
        }.get(kind.name, "rodata-section" if kind.name.startswith(".rodata") else "")
        if attribute:
            attributes = (
                *value.attributes,
                *(
                    item
                    for group in value.attribute_groups
                    for item in group.attributes
                ),
            )
            for item in attributes:
                if item.name == attribute and isinstance(item.argument, str):
                    explicit = item.argument.encode("utf-8", "surrogateescape")
                    break
    if pool_function is not None:
        # Mergeable pool entries have no address identity. A non-mergeable
        # pool for a removable function follows its jump table's section.
        if not kind.entry_size and (sections.options.functions or pool_function.comdat):
            return sections.for_symbol(
                kind,
                pool_function,
                separate=True,
                comdat=pool_function.comdat,
                retain=False,
            )
        return sections.directive(kind)
    return sections.for_symbol(
        kind,
        value,
        separate=sections.options.data and not kind.entry_size,
        explicit=explicit,
        comdat=value.comdat,
    )


def _suitable_for_bss(global_variable: GlobalVariable) -> bool:
    """Whether the variable's image is all zeros and can be left out of the
    object, as LLVM's isSuitableForBSS(): not for a constant or one with a
    section of its own."""
    return (
        not global_variable.constant
        and global_variable.section is None
        and _all_zero(global_variable.operands[0])
    )


def _elf_thread_local_section(global_variable: GlobalVariable) -> str:
    bss = _suitable_for_bss(global_variable)
    type = "nobits" if bss else "progbits"
    explicit = global_variable.section
    name = (
        explicit.decode(errors="surrogateescape")
        if explicit is not None
        else ".tbss"
        if bss
        else ".tdata"
    )
    comdat = global_variable.comdat
    if comdat is None or comdat.selection_kind is ComdatSelectionKind.NO_DEDUPLICATE:
        return f'.section\t{name},"awT",@{type}'
    return f'.section\t{name},"awTG",@{type},{quoted(comdat.name)},comdat'


def _unique_explicit_sections(
    globals_: Iterable[GlobalValue], format: AssemblyFormat
) -> dict[str, int]:
    """Give conflicting ELF section declarations separate assembler identities."""
    sections: dict[str, dict[str, str]] = {}
    for value in globals_:
        if (
            not isinstance(value, GlobalVariable)
            or not value.operands
            or value.section is None
            or value.section == b"llvm.metadata"
            or value.name in _LLVM_ONLY
            or value.linkage
            in (Linkage.APPENDING, Linkage.COMMON, Linkage.AVAILABLE_EXTERNALLY)
        ):
            continue
        section = (
            _elf_thread_local_section(value)
            if value.thread_local_mode is not None
            else _section(value, format)
        )
        name, _, attributes = section.partition(',"')
        flags, _, remainder = attributes.partition('",')
        kind = remainder.partition(",")[0]
        sections.setdefault(name, {})[section] = f"{flags},{kind}"
    unique: dict[str, int] = {}
    for declarations in sections.values():
        if len(set(declarations.values())) > 1:
            for section in declarations:
                unique[section] = len(unique) + 1
    return unique


def _write_section(out: TextIO, section: str, unique: Mapping[str, int]) -> None:
    number = unique.get(section)
    suffix = f",unique,{number}" if number is not None else ""
    out.write(f"{section}{suffix}\n")


def _emit_thread_local(
    out: TextIO,
    global_variable: GlobalVariable,
    symbol: str,
    writer: _DataWriter,
    format: AssemblyFormat,
    layout: DataLayout,
    unique_sections: Mapping[str, int],
    sections: ELFSections | None,
) -> None:
    """A thread-local variable's initial image, and on Mach-O its descriptor.

    A common one is a weak definition, as LLVM emits it: there are no common
    thread-local symbols. Mach-O code calls the function in the descriptor,
    `__tlv_bootstrap` until the runtime has set the variable up for a thread,
    with the descriptor's address (`_x@TLVP`); its third word points at the
    image."""
    initializer = global_variable.operands[0]
    value_type = global_variable.value_type
    size = layout.alloc_size(value_type)
    alignment = (
        _alignment(global_variable, layout)
        if sections is None
        else _partitioned_alignment(global_variable, layout)
    )
    linkage = global_variable.linkage
    if linkage is Linkage.COMMON:
        linkage = Linkage.WEAK_ANY
    directives = symbol_directives(format, symbol, linkage, global_variable.visibility)
    if not format.thread_local_descriptors:
        section = (
            _elf_thread_local_section(global_variable)
            if sections is None
            else _partitioned_data_section(sections, global_variable, layout, None)
        )
        _write_section(out, section, unique_sections)
        if alignment > 1:
            out.write(f".p2align\t{alignment.bit_length() - 1}\n")
        out.write(directives)
        out.write(format.object_type.format(name=symbol))
        out.write(f"{symbol}:\n")
        writer.constant(initializer, value_type)
        writer.finish()
        assert writer.written == size
        out.write(format.object_size.format(name=symbol, size=size))
        return
    if global_variable.section is not None and not format.syntax.macho_sections:
        raise ValueError(f"Thread-local {global_variable.name} with a section")
    image = symbol[:-1] + '$tlv$init"' if symbol.endswith('"') else symbol + "$tlv$init"
    if _suitable_for_bss(global_variable):
        out.write(f".tbss\t{image}, {size}, {alignment.bit_length() - 1}\n")
    else:
        if global_variable.section is not None:
            out.write(macho_section(global_variable.section) + "\n")
        else:
            out.write(".section\t__DATA,__thread_data,thread_local_regular\n")
        if alignment > 1:
            out.write(f".p2align\t{alignment.bit_length() - 1}\n")
        out.write(f"{image}:\n")
        writer.constant(initializer, value_type)
        writer.finish()
        assert writer.written == size
    out.write(".section\t__DATA,__thread_vars,thread_local_variables\n")
    out.write(".p2align\t3\n")
    out.write(directives)
    out.write(f"{symbol}:\n")
    quad = format.syntax.data_directives[8]
    out.write(f"\t{quad}\t{format.global_prefix}_tlv_bootstrap\n")
    out.write(f"\t{quad}\t0\n")
    out.write(f"\t{quad}\t{image}\n")


def _emit_global(
    out: TextIO,
    global_variable: GlobalVariable,
    symbol_names: Mapping[str, str],
    format: AssemblyFormat,
    layout: DataLayout,
    block_labels: BlockLabelCache,
    declared: Collection[Function],
    unique_sections: Mapping[str, int],
    sections: ELFSections | None,
    pool_function: Function | None,
    use_ctors: bool,
) -> None:
    name = global_variable.name
    linkage = global_variable.linkage
    if name in _LLVM_ONLY or global_variable.section == b"llvm.metadata":
        return
    writer = _DataWriter(out, layout, symbol_names, format, block_labels)
    if linkage is Linkage.APPENDING:
        if name == "llvm.global_dtors" and format.syntax.macho_sections:
            raise RefusedInputError("unsupported llvm.global_dtors on Mach-O")
        if name in ("llvm.global_ctors", "llvm.global_dtors"):
            _emit_structors(out, global_variable, writer, format, declared, use_ctors)
            return
        raise ValueError(f"Cannot emit appending global {name}")
    symbol = symbol_names.get(name, format.symbol_name(name, linkage))
    operands = global_variable.operands
    if not operands:
        out.write(_declaration_directives(format, symbol, global_variable))
        return
    if linkage is Linkage.AVAILABLE_EXTERNALLY:
        # Another object defines it; this copy only served optimization.
        return
    if global_variable.thread_local_mode is not None:
        _emit_thread_local(
            out,
            global_variable,
            symbol,
            writer,
            format,
            layout,
            unique_sections,
            sections,
        )
        return

    initializer = operands[0]
    value_type = global_variable.value_type
    size = layout.alloc_size(value_type)
    alignment = (
        _alignment(global_variable, layout)
        if sections is None
        else _partitioned_alignment(global_variable, layout)
    )
    if linkage is Linkage.COMMON:
        if format.global_prefix:
            out.write(f".comm\t{symbol},{size},{alignment.bit_length() - 1}\n")
        else:
            out.write(f".comm\t{symbol},{size},{alignment}\n")
        return

    if (
        format.syntax.macho_sections
        and linkage in (Linkage.EXTERNAL, Linkage.INTERNAL, Linkage.PRIVATE)
        and _suitable_for_bss(global_variable)
    ):
        bss = "__common" if linkage is Linkage.EXTERNAL else "__bss"
        out.write(
            symbol_directives(format, symbol, linkage, global_variable.visibility)
        )
        exponent = alignment.bit_length() - 1
        out.write(f".zerofill __DATA,{bss},{symbol},{max(1, size)},{exponent}\n")
        return
    section = (
        _section(global_variable, format)
        if sections is None
        else _partitioned_data_section(sections, global_variable, layout, pool_function)
    )
    _write_section(out, section, unique_sections)
    if alignment > 1:
        out.write(f".p2align\t{alignment.bit_length() - 1}\n")
    out.write(symbol_directives(format, symbol, linkage, global_variable.visibility))
    out.write(format.object_type.format(name=symbol))
    out.write(f"{symbol}:\n")
    writer.constant(initializer, value_type)
    writer.finish()
    assert writer.written == size
    out.write(format.object_size.format(name=symbol, size=size))


def _declaration_directives(
    format: AssemblyFormat, symbol: str, declaration: GlobalValue
) -> str:
    """The visibility and weak reference of a symbol defined elsewhere."""
    directives = ""
    if declaration.visibility is Visibility.HIDDEN and not format.syntax.macho_sections:
        directives += format.hidden.format(name=symbol)
    elif (
        declaration.visibility is Visibility.PROTECTED and format.protected is not None
    ):
        directives += format.protected.format(name=symbol)
    if declaration.linkage is Linkage.EXTERNAL_WEAK:
        directives += format.weak_reference.format(name=symbol)
    return directives


def _aliased_object(constant: Value) -> Value:
    """The global value under the casts and offsets of an aliasee."""
    while isinstance(
        constant,
        (
            ConstantExpr,
            GetElementPtrConstantExpr,
            PtrAddConstantExpr,
            DSOLocalEquivalent,
            NoCFIValue,
        ),
    ):
        constant = constant.operands[0]
    if isinstance(constant, GlobalAlias):
        aliasee = constant.operands[GlobalAlias.OP_aliasee]
        assert isinstance(aliasee, Value)
        return _aliased_object(aliasee)
    return constant


def _emit_alias(
    out: TextIO,
    alias: GlobalAlias,
    symbol_names: Mapping[str, str],
    format: AssemblyFormat,
    layout: DataLayout,
    block_labels: BlockLabelCache,
) -> None:
    """`name = aliasee`, which the assembler resolves to the aliasee's
    section and value, as llc writes it."""
    symbol = symbol_names.get(alias.name, format.symbol_name(alias.name, alias.linkage))
    aliasee = alias.operands[GlobalAlias.OP_aliasee]
    assert isinstance(aliasee, Value)
    target = _DataWriter(out, layout, symbol_names, format, block_labels)._evaluate(
        aliasee
    )
    if target.minus is not None:
        raise ValueError(f"Cannot emit alias {alias.name} of a difference")
    out.write(
        symbol_directives(format, symbol, alias.linkage, alias.visibility, alias=True)
    )
    if isinstance(_aliased_object(aliasee), Function):
        out.write(format.function_type.format(name=symbol))
    if target.offset and format.alt_entry is not None:
        out.write(format.alt_entry.format(name=symbol))
    out.write(f"{symbol} = {target}\n")


def _emit_ifunc(
    out: TextIO,
    ifunc: GlobalIFunc,
    symbol_names: Mapping[str, str],
    format: AssemblyFormat,
) -> None:
    """A symbol of type `@gnu_indirect_function` set to its resolver, which
    the dynamic loader calls for the address, as llc writes it for ELF."""
    if not format.function_type:
        raise ValueError(f"ifunc {ifunc.name} needs ELF")
    symbol = symbol_names.get(ifunc.name, format.symbol_name(ifunc.name, ifunc.linkage))
    resolver = ifunc.operands[GlobalIFunc.OP_resolver]
    if not isinstance(resolver, Function):
        raise ValueError(f"ifunc {ifunc.name} needs a function as its resolver")
    target = symbol_names.get(
        resolver.name, format.symbol_name(resolver.name, resolver.linkage)
    )
    out.write(symbol_directives(format, symbol, ifunc.linkage, ifunc.visibility))
    out.write(f".type\t{symbol},@gnu_indirect_function\n")
    out.write(f"{symbol} = {target}\n")


def probe_descriptors(module: Module, sections: ELFSections | None) -> list[str]:
    """llc's `emitPseudoProbeDescMetadata()`: the GUID, the hash of the
    control flow the probes were placed in, and the name of each function in
    `!llvm.pseudo_probe_desc`. With function sections each is in a group named
    after the function and, as since LLVM 23, the hash: the linker keeps one
    of equal descriptors, and all of those that differ."""
    separate = sections is not None and sections.options.functions
    lines = []
    section = None
    for named in module.named_metadata:
        if named.name != PROBE_DESCRIPTORS:
            continue
        for node in named.operands:
            assert isinstance(node, MDTuple)
            guid, control_flow_hash, name = node.operands
            assert isinstance(name, MDString)
            group = '"",@progbits'
            if separate:
                symbol = name.value.decode("utf-8", "surrogateescape")
                checksum = _metadata_integer(control_flow_hash) & (1 << 64) - 1
                signature = quoted(f".pseudo_probe_desc_{symbol}.{checksum:x}")
                group = f'"G",@progbits,{signature},comdat'
            if group != section:
                section = group
                lines.append(f"\t.section\t.pseudo_probe_desc,{group}\n")
            lines.append(f"\t.quad\t{_metadata_integer(guid)}\n")
            lines.append(f"\t.quad\t{_metadata_integer(control_flow_hash)}\n")
            lines.append(_length_directive(len(name.value)))
            if len(name.value) == 1:  # as llc writes any string of one byte
                lines.append(f"\t.byte\t{name.value[0]}\n")
            else:
                lines.append(f'\t.ascii\t"{asm_string(name.value)}"\n')
    return lines


def _length_directive(length: int) -> str:
    """A ULEB128 number the way llc spells one."""
    if length < 0x80:
        return f"\t.byte\t{length}\n"
    encoding = bytearray()
    while length >= 0x80:
        encoding.append(length & 0x7F | 0x80)
        length >>= 7
    encoding.append(length)
    return f'\t.ascii\t"{asm_string(bytes(encoding))}"\n'


def _metadata_integer(node: object) -> int:
    assert isinstance(node, ValueAsMetadata)
    assert isinstance(node.value, ConstantInt)
    return node.value.value


def call_graph_profile(
    module: Module, symbol_names: Mapping[str, str], format: AssemblyFormat
) -> list[str]:
    """llc's `emitCGProfileMetadata()`: a `.cg_profile caller, callee, count`
    line per edge of the `CG Profile` module flag, from which the assembler
    builds `.llvm.call-graph-profile` and the linker orders functions. An
    endpoint is read through pointer casts; an edge whose endpoint is null
    (a function deleted after the profile was taken) or has no symbol is
    left out. Counts are unsigned."""
    lines = []
    for edge in _call_graph_edges(module):
        if len(edge.operands) != 3:
            raise ValueError("CG Profile: an edge without caller, callee and count")
        caller = _profile_symbol(edge.operands[0], symbol_names, format)
        callee = _profile_symbol(edge.operands[1], symbol_names, format)
        count = edge.operands[2]
        if not (
            isinstance(count, ValueAsMetadata) and isinstance(count.value, ConstantInt)
        ):
            raise ValueError("CG Profile: a count that is not an integer")
        if caller is None or callee is None:
            continue
        bits = cast(IntegerType, count.value.type).bits
        lines.append(
            f"\t.cg_profile {caller}, {callee}, {count.value.value % (1 << bits)}\n"
        )
    return lines


def _call_graph_edges(module: Module) -> list[MDTuple]:
    """The edges of the module's `CG Profile` flag, none without one."""
    for named in module.named_metadata:
        if named.name != "llvm.module.flags":
            continue
        for node in named.operands:
            if (
                isinstance(node, MDTuple)
                and len(node.operands) == 3
                and isinstance(key := node.operands[1], MDString)
                and key.value == b"CG Profile"
            ):
                edges = node.operands[2]
                if not isinstance(edges, MDTuple) or not all(
                    isinstance(edge, MDTuple) for edge in edges.operands
                ):
                    raise ValueError("CG Profile: edges that are not nodes")
                return cast(list[MDTuple], edges.operands)
    return []


def _profile_symbol(
    operand: object, symbol_names: Mapping[str, str], format: AssemblyFormat
) -> str | None:
    """The symbol of a profile edge's endpoint, None for null or a function
    without a name (llc's `GetSym` with `stripPointerCasts()`)."""
    if operand is None:
        return None
    if not isinstance(operand, ValueAsMetadata):
        raise ValueError("CG Profile: an endpoint that is not a value")
    value = operand.value
    while isinstance(value, ConstantExpr) and (
        value.opcode in (ConstantExprOpcode.BITCAST, ConstantExprOpcode.ADDRSPACECAST)
        or (
            isinstance(value, GetElementPtrConstantExpr)
            and all(
                isinstance(index, ConstantInt) and index.value == 0
                for index in value.operands[1:]
            )
        )
    ):
        value = value.operands[0]
    if not isinstance(value, Function) or not value.name:
        return None
    return symbol_names.get(value.name) or format.symbol_name(value.name, value.linkage)


def emit_globals(
    out: TextIO,
    globals_: Iterable[GlobalValue],
    symbol_names: Mapping[str, str] | None = None,
    *,
    format: AssemblyFormat,
    data_layout: DataLayout,
    footer: bool = True,
    module: Module | None = None,
    declarations: Iterable[Function] = (),
    sections: ELFSections | None = None,
    pool_function: Function | None = None,
    use_ctors: bool = False,
) -> None:
    """Write `globals_` out, and the directives `declarations`, functions
    only declared here, need; `footer` ends the module, which writing a
    function's constant pool must not."""
    layout = data_layout
    global_values = list(globals_)
    if symbol_names is None:
        symbol_names = global_symbol_names(global_values, format)
    block_labels = BlockLabelCache()
    declared = list(declarations)
    declared_set = set(declared)
    unique = (
        _unique_explicit_sections(global_values, format)
        if sections is None and format.object_format is ObjectFormat.ELF
        else {}
    )
    for global_value in global_values:
        if isinstance(global_value, GlobalVariable):
            _emit_global(
                out,
                global_value,
                symbol_names,
                format,
                layout,
                block_labels,
                declared_set,
                unique,
                sections,
                pool_function,
                use_ctors,
            )
    # After every definition, as llc does: an alias names one.
    for global_value in global_values:
        if isinstance(global_value, GlobalAlias):
            _emit_alias(out, global_value, symbol_names, format, layout, block_labels)
        elif isinstance(global_value, GlobalIFunc):
            _emit_ifunc(out, global_value, symbol_names, format)
    for function in declared:
        if function.name.startswith("llvm."):
            continue
        symbol = symbol_names.get(
            function.name, format.symbol_name(function.name, function.linkage)
        )
        out.write(_declaration_directives(format, symbol, function))

    if footer:
        if module is not None and format.syntax.macho_sections:
            for value in retained_symbols(module):
                symbol = format.symbol_name(value.name, value.linkage)
                out.write(f".no_dead_strip\t{symbol}\n")
        if module is not None and format.object_format is ObjectFormat.ELF:
            out.writelines(probe_descriptors(module, sections))
            out.writelines(call_graph_profile(module, symbol_names, format))
        emit_module_footer(out, format, module)
