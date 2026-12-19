"""Print LLVM IR using a context created by print_context(output, module).

The factory snapshots module numbering and default address spaces; recreate
the context after changing those. Omit the module for standalone types or
constants. Printing a function prepares its local value numbers in the context.

The str() helpers create a fresh context per call and are intended for occasional
debugging use. Performance-sensitive callers should create and reuse a context
through print_context() and call the print_* functions directly.
"""

from __future__ import annotations

from collections.abc import Collection, Iterable
from dataclasses import dataclass, field
from io import StringIO
from typing import TextIO, cast

from llvm_ir.attributes import Attribute, AttributeGroup
from llvm_ir.basic_block import BasicBlock, Instruction
from llvm_ir.calling_convention import CALLING_CONVENTION_NAMES, RISCV_VLS_LENGTHS
from llvm_ir.calling_convention import C as CALLING_CONVENTION_C
from llvm_ir.constants import (
    BINARY_OPCODES,
    CAST_OPCODES,
    BlockAddress,
    BlockLabel,
    Constant,
    ConstantAggregateZero,
    ConstantArray,
    ConstantByte,
    ConstantDataArray,
    ConstantExpr,
    ConstantFP,
    ConstantInt,
    ConstantPointerNull,
    ConstantPtrAuth,
    ConstantSplat,
    ConstantStruct,
    ConstantTargetNone,
    ConstantTokenNone,
    ConstantVector,
    DSOLocalEquivalent,
    GetElementPtrConstantExpr,
    NoCFIValue,
    PoisonValue,
    PtrAddConstantExpr,
    UndefValue,
)
from llvm_ir.dll_storage_class import DLLStorageClass
from llvm_ir.float_format import format_float_literal
from llvm_ir.function import Function
from llvm_ir.globals import (
    Comdat,
    GlobalAlias,
    GlobalIFunc,
    GlobalObject,
    GlobalValue,
    GlobalVariable,
)
from llvm_ir.identity import identity_key
from llvm_ir.instructions import (
    FAST_MATH_FLAGS,
    FLAG_KEYWORDS,
    Add,
    AddrSpaceCast,
    Alloca,
    And,
    AShr,
    AtomicCmpXchg,
    AtomicOrdering,
    AtomicRMW,
    BinOp,
    BitCast,
    Br,
    Call,
    CallBase,
    CallBr,
    CastInst,
    CatchPad,
    CatchRet,
    CatchSwitch,
    CleanupRet,
    DbgRecord,
    ExtractElement,
    ExtractValue,
    FAdd,
    FCmp,
    FDiv,
    Fence,
    FMul,
    FNeg,
    FPExt,
    FPToSI,
    FPToUI,
    FPTrunc,
    Freeze,
    FRem,
    FSub,
    FuncletPad,
    GetElementPtr,
    ICmp,
    IndirectBr,
    InlineAsm,
    InsertElement,
    InsertValue,
    IntToPtr,
    Invoke,
    LandingPad,
    Load,
    LShr,
    MetadataAsValue,
    Mul,
    Or,
    Phi,
    Predicate,
    PtrAdd,
    PtrToAddr,
    PtrToInt,
    Resume,
    Return,
    SDiv,
    Select,
    SExt,
    Shl,
    ShuffleVector,
    SIToFP,
    SRem,
    Store,
    Sub,
    Switch,
    TailCallKind,
    Trunc,
    UDiv,
    UIToFP,
    UnaryInstruction,
    Unreachable,
    URem,
    VAArg,
    Xor,
    ZExt,
)
from llvm_ir.linkage import Linkage
from llvm_ir.metadata import (
    MDFieldString,
    MDInteger,
    MDKeyword,
    MDNode,
    MDSpecializedNode,
    MDString,
    MDTuple,
    Metadata,
    ValueAsMetadata,
)
from llvm_ir.metadata_kinds import FIXED_METADATA_KIND_NAMES, MD_DBG, MetadataKinds
from llvm_ir.module import DefaultAddressSpaces, Module, default_address_spaces
from llvm_ir.names import format_name as format_name
from llvm_ir.names import format_string as format_string
from llvm_ir.thread_local import ThreadLocalMode
from llvm_ir.transform import BlockLabelCache
from llvm_ir.types import (
    ArrayType,
    ByteType,
    FunctionType,
    IdentifiedStructType,
    IntegerType,
    PointerType,
    StructType,
    TargetExtType,
    Type,
    VectorType,
    typ_bfloat,
    typ_double,
    typ_float,
    typ_fp128,
    typ_half,
    typ_label,
    typ_metadata,
    typ_ppc_fp128,
    typ_token,
    typ_void,
    typ_x86_amx,
    typ_x86_fp80,
)
from llvm_ir.unnamed_addr import UnnamedAddr
from llvm_ir.values import Value
from llvm_ir.visibility import Visibility

type ConstantType = InlineAsm | MetadataAsValue | Constant

SIMPLE_TYPES = {
    typ_void: "void",
    typ_label: "label",
    typ_metadata: "metadata",
    typ_token: "token",
    typ_x86_amx: "x86_amx",
    typ_half: "half",
    typ_bfloat: "bfloat",
    typ_float: "float",
    typ_double: "double",
    typ_x86_fp80: "x86_fp80",
    typ_fp128: "fp128",
    typ_ppc_fp128: "ppc_fp128",
}

THREAD_LOCAL_MODES = {
    ThreadLocalMode.GENERAL_DYNAMIC: "thread_local",
    ThreadLocalMode.LOCAL_DYNAMIC: "thread_local(localdynamic)",
    ThreadLocalMode.INITIAL_EXEC: "thread_local(initialexec)",
    ThreadLocalMode.LOCAL_EXEC: "thread_local(localexec)",
}

BINOPS: dict[type[Instruction], str] = {
    Add: "add",
    And: "and",
    AShr: "ashr",
    FAdd: "fadd",
    FDiv: "fdiv",
    FMul: "fmul",
    FRem: "frem",
    FSub: "fsub",
    LShr: "lshr",
    Mul: "mul",
    Or: "or",
    SDiv: "sdiv",
    Shl: "shl",
    SRem: "srem",
    Sub: "sub",
    UDiv: "udiv",
    URem: "urem",
    Xor: "xor",
}

CASTS: dict[type[Instruction], str] = {
    AddrSpaceCast: "addrspacecast",
    BitCast: "bitcast",
    FPExt: "fpext",
    FPToSI: "fptosi",
    FPToUI: "fptoui",
    FPTrunc: "fptrunc",
    IntToPtr: "inttoptr",
    PtrToInt: "ptrtoint",
    PtrToAddr: "ptrtoaddr",
    SExt: "sext",
    SIToFP: "sitofp",
    Trunc: "trunc",
    UIToFP: "uitofp",
    ZExt: "zext",
}

PREDICATES = {
    Predicate.EQ: "eq",
    Predicate.NE: "ne",
    Predicate.SLT: "slt",
    Predicate.SGT: "sgt",
    Predicate.SLE: "sle",
    Predicate.SGE: "sge",
    Predicate.ULT: "ult",
    Predicate.UGT: "ugt",
    Predicate.ULE: "ule",
    Predicate.UGE: "uge",
    Predicate.OEQ: "oeq",
    Predicate.ONE: "one",
    Predicate.OLT: "olt",
    Predicate.OGT: "ogt",
    Predicate.OLE: "ole",
    Predicate.OGE: "oge",
    Predicate.ORD: "ord",
    Predicate.UNO: "uno",
    Predicate.UEQ: "ueq",
    Predicate.UNE: "une",
    Predicate.FCMP_TRUE: "true",
    Predicate.FCMP_FALSE: "false",
}


LINKAGES = {
    Linkage.PRIVATE: "private",
    Linkage.INTERNAL: "internal",
    Linkage.WEAK_ANY: "weak",
    Linkage.WEAK_ODR: "weak_odr",
    Linkage.LINKONCE_ANY: "linkonce",
    Linkage.LINKONCE_ODR: "linkonce_odr",
    Linkage.AVAILABLE_EXTERNALLY: "available_externally",
    Linkage.APPENDING: "appending",
    Linkage.COMMON: "common",
    Linkage.EXTERNAL_WEAK: "extern_weak",
    Linkage.EXTERNAL: "external",
}

VISIBILITIES = {
    Visibility.DEFAULT: "default",
    Visibility.HIDDEN: "hidden",
    Visibility.PROTECTED: "protected",
}

DLL_STORAGE_CLASSES = {
    DLLStorageClass.DEFAULT: "default",
    DLLStorageClass.DLLIMPORT: "dllimport",
    DLLStorageClass.DLLEXPORT: "dllexport",
}


@dataclass(slots=True)
class _PrintContext:
    """Printer state; callers should construct it through print_context()."""

    out: TextIO
    # The numbers of the unnamed values.
    value_numbers: dict[Value, int] = field(init=False, default_factory=dict)
    # The numbers of the unnamed globals and struct types.
    global_numbers: dict[GlobalValue, int] = field(init=False, default_factory=dict)
    type_numbers: dict[Type, int] = field(init=False, default_factory=dict)
    # From the datalayout of that module. Its program address space is what a
    # function or call need not say; everything else is in 0 if it says nothing.
    address_spaces: DefaultAddressSpaces = field(
        init=False, default_factory=DefaultAddressSpaces
    )
    # The block numbering of the functions a `blockaddress` names.
    block_labels: BlockLabelCache = field(
        init=False, default_factory=BlockLabelCache, repr=False
    )
    # Whether a `blockaddress` names its block by position, as MIR's data
    # does, which prints functions without their blocks
    # (`block_address_labels()`).
    block_positions: bool = False

    metadata_kinds: MetadataKinds | None = None

    def metadata_kind_name(self, kind: int) -> str:
        if self.metadata_kinds is not None:
            return self.metadata_kinds.name(kind)
        return FIXED_METADATA_KIND_NAMES[kind]

    def write(self, string: str) -> None:
        self.out.write(string)


def print_context(out: TextIO, module: Module | None = None) -> _PrintContext:
    """Create a context for printing a module or objects belonging to it.

    Module numbering and address spaces are initialized here, before any
    printing. Create a new context if the module's numbering or layout changes.
    Omit the module when printing standalone types or constants.
    """
    ctx = _PrintContext(out)
    if module is not None:
        ctx.metadata_kinds = module.metadata_kinds
        ctx.address_spaces = default_address_spaces(module.data_layout)
        for global_value in module.globals:
            if not global_value.name:
                ctx.global_numbers[global_value] = len(ctx.global_numbers)
        for struct_type in module.struct_types:
            if struct_type.name is None:
                ctx.type_numbers[struct_type] = len(ctx.type_numbers)
    return ctx


def number_function_values(out: _PrintContext, function: Function) -> None:
    """Number the unnamed values of `function` the way the assembler does:
    arguments, blocks and non-void instructions, in the order they appear."""
    numbers = out.value_numbers
    numbers.clear()
    for argument in function.arguments:
        if argument.name is None:
            numbers[argument] = len(numbers)
    for basic_block in function:
        if basic_block.name is None:
            numbers[basic_block] = len(numbers)
        for instruction in basic_block:
            if instruction.name is None and instruction.type is not typ_void:
                numbers[instruction] = len(numbers)


def block_name_in(
    function: Function, basic_block: BasicBlock, cache: BlockLabelCache | None = None
) -> str:
    """The name of a block as seen from outside its function: its own, or the
    number it has among the unnamed values of that function. Numbering a
    function takes the whole function: a caller asking for many blocks
    passes a `cache`."""
    if basic_block.name is not None:
        return format_name(basic_block.name)
    label = (cache or BlockLabelCache()).label(function, basic_block)
    return "<unnamed>" if label is None else label


def module_asm_prefix(module: Module, index: int) -> str:
    """`module asm `, with the entry's options where it has them."""
    options = module.module_asm_options.get(index)
    if not options:
        return "module asm "
    text = ", ".join(f"{key}: {format_string(value)}" for key, value in options)
    return f"module asm({text}) "


def block_address_label(
    constant: BlockAddress, cache: BlockLabelCache | None = None
) -> str:
    """The block a `blockaddress` names, as it is written behind `%`; see
    `block_name_in()` for `cache`."""
    function, basic_block = constant.operands
    if isinstance(basic_block, BlockLabel):
        return basic_block.label
    assert isinstance(function, Function) and isinstance(basic_block, BasicBlock)
    return block_name_in(function, basic_block, cache)


def get_value_name(out: _PrintContext, value: Value) -> str:
    """The name of a local value as it is written behind `%`, or in front of
    the `:` of a label."""
    name = value.name
    if name is not None:
        return format_name(name)
    numbers = out.value_numbers
    number = numbers.get(value)
    if number is None:
        # Not part of a numbered function: printed on its own.
        number = len(numbers)
        numbers[value] = number
    return str(number)


def print_value_name(out: _PrintContext, value: Value) -> None:
    out.write(f"%{get_value_name(out, value)}")


def print_basic_block_label(out: _PrintContext, basic_block: BasicBlock) -> None:
    name = get_value_name(out, basic_block)
    out.write(f"{name}:\n")


def print_constant_operands(out: _PrintContext, operands: list[Value]) -> None:
    for index, operand in enumerate(operands):
        if index:
            out.write(", ")
        print_type_and_value(out, operand)


def print_constant_expr(out: _PrintContext, value: ConstantExpr) -> None:
    opcode = value.opcode
    out.write(opcode.value)
    if isinstance(value, PtrAddConstantExpr):
        out.write(" (i8, ")
    elif isinstance(value, GetElementPtrConstantExpr):
        if value.inbounds:
            out.write(" inbounds")
        elif value.nusw:
            out.write(" nusw")
        if value.nuw:
            out.write(" nuw")
        if value.in_range is not None:
            start, end = value.in_range
            out.write(f" inrange({start}, {end})")
        out.write(" (")
        assert value.source_element_type is not None
        print_type(out, value.source_element_type)
        out.write(", ")
    else:
        if value.nuw:
            out.write(" nuw")
        if value.nsw:
            out.write(" nsw")
        out.write(" (")
    print_constant_operands(out, value.operands)
    if opcode in CAST_OPCODES:
        out.write(" to ")
        print_type(out, value.type)
    else:
        assert (
            opcode in BINARY_OPCODES
            or isinstance(value, GetElementPtrConstantExpr)
            or len(value.operands) in (2, 3)
        )
    out.write(")")


def print_inline_asm(out: _PrintContext, value: InlineAsm) -> None:
    out.write("asm ")
    for is_set, keyword in (
        (value.side_effects, "sideeffect"),
        (value.align_stack, "alignstack"),
        (value.intel_dialect, "inteldialect"),
        (value.can_unwind, "unwind"),
    ):
        if is_set:
            out.write(f"{keyword} ")
    out.write(f"{format_string(value.asm_string)}, {format_string(value.constraints)}")


def print_constant(out: _PrintContext, value: Value) -> None:
    if isinstance(value, MetadataAsValue):
        # The type `metadata` has been written; this is what it wraps.
        wrapped = value.value
        if wrapped is not None:
            print_type_and_value(out, wrapped)
        else:
            print_metadata(out, value.metadata)
    elif isinstance(value, InlineAsm):
        print_inline_asm(out, value)
    elif isinstance(value, ConstantInt):
        if value.type == IntegerType(1):
            out.write("true" if value.value else "false")
        else:
            out.write(str(value.value))
    elif isinstance(value, ConstantByte):
        out.write(str(value.value))
    elif isinstance(value, ConstantFP):
        out.write(format_float_literal(value.type, value.bits))
    elif isinstance(value, ConstantPointerNull):
        out.write("null")
    elif isinstance(value, GlobalValue):
        print_global_name(out, value)
    elif isinstance(value, (ConstantAggregateZero, ConstantTargetNone)):
        out.write("zeroinitializer")
    elif isinstance(value, ConstantTokenNone):
        out.write("none")
    elif isinstance(value, PoisonValue):
        out.write("poison")
    elif isinstance(value, UndefValue):
        out.write("undef")
    elif isinstance(value, ConstantDataArray):
        out.write("c")
        out.write(format_string(value.data_elements))
    elif isinstance(value, ConstantArray):
        out.write("[")
        print_constant_operands(out, value.operands)
        out.write("]")
    elif isinstance(value, ConstantVector):
        out.write("<")
        print_constant_operands(out, value.operands)
        out.write(">")
    elif isinstance(value, ConstantStruct):
        value_type = value.type
        assert isinstance(value_type, StructType)
        opening, closing = ("<{", "}>") if value_type.packed else ("{", "}")
        out.write(opening)
        if value.operands:
            out.write(" ")
            print_constant_operands(out, value.operands)
            out.write(" ")
        out.write(closing)
    elif isinstance(value, ConstantSplat):
        out.write("splat (")
        print_constant_operands(out, value.operands)
        out.write(")")
    elif isinstance(value, ConstantExpr):
        print_constant_expr(out, value)
    elif isinstance(value, BlockAddress):
        function, basic_block = value.operands
        out.write("blockaddress(")
        if not isinstance(function, Function) or not isinstance(
            basic_block, (BasicBlock, BlockLabel)
        ):
            out.write("$INVALID VALUES$")
        else:
            print_constant(out, function)
            out.write(", ")
            if out.block_positions and isinstance(basic_block, BasicBlock):
                label = out.block_labels.address_label(function, basic_block)
            else:
                label = block_address_label(value, out.block_labels)
            out.write(f"%{label}")
        out.write(")")
    elif isinstance(value, (DSOLocalEquivalent, NoCFIValue)):
        keyword = "no_cfi" if isinstance(value, NoCFIValue) else "dso_local_equivalent"
        out.write(f"{keyword} ")
        print_constant(out, value.operands[0])
    elif isinstance(value, ConstantPtrAuth):
        operands = list(value.operands)
        # Trailing operands at their default stay unwritten.
        while len(operands) > 2:
            last = operands[-1]
            is_default = isinstance(last, ConstantPointerNull) or (
                isinstance(last, ConstantInt) and last.value == 0
            )
            if not is_default:
                break
            operands.pop()
        out.write("ptrauth (")
        print_constant_operands(out, operands)
        out.write(")")
    else:
        raise TypeError(f"Not a constant, or missing printer: {type(value).__name__}")


def print_value_name_or_const(out: _PrintContext, value: Value) -> None:
    if isinstance(value, InlineAsm | MetadataAsValue | Constant):
        print_constant(out, value)
    else:
        print_value_name(out, value)


def print_function_type(out: _PrintContext, function_type: FunctionType) -> None:
    print_type(out, function_type.return_type)
    out.write(" (")
    sep = ""
    for parameter_type in function_type.parameter_types:
        out.write(sep)
        sep = ", "
        print_type(out, parameter_type)
    if function_type.variable_arguments:
        out.write(sep)
        out.write("...")
    out.write(")")


def print_struct_type_name(out: _PrintContext, type: IdentifiedStructType) -> None:
    name = type.name
    if name is not None:
        out.write(f"%{format_name(name)}")
        return
    number = out.type_numbers.get(type)
    out.write(f"%{number}" if number is not None else "%<unnamed>")


def print_struct_body(out: _PrintContext, type: StructType) -> None:
    opening, closing = ("<{", "}>") if type.packed else ("{", "}")
    out.write(opening)
    for index, element_type in enumerate(type.element_types):
        out.write(", " if index else " ")
        print_type(out, element_type)
    if type.element_types:
        out.write(" ")
    out.write(closing)


def print_type(out: _PrintContext, type: Type) -> None:
    if (identifier := SIMPLE_TYPES.get(type)) is not None:
        out.write(identifier)
    elif isinstance(type, IntegerType):
        out.write(f"i{type.bits}")
    elif isinstance(type, ByteType):
        out.write(f"b{type.bits}")
    elif isinstance(type, PointerType):
        out.write("ptr")
        if type.address_space_id:
            out.write(f" addrspace({type.address_space_id})")
    elif isinstance(type, ArrayType):
        out.write(f"[{type.num_elements} x ")
        print_type(out, type.element_type)
        out.write("]")
    elif isinstance(type, VectorType):
        out.write("<vscale x " if type.scalable else "<")
        out.write(f"{type.num_elements} x ")
        print_type(out, type.element_type)
        out.write(">")
    elif isinstance(type, IdentifiedStructType):
        print_struct_type_name(out, type)
    elif isinstance(type, StructType):
        print_struct_body(out, type)
    elif isinstance(type, TargetExtType):
        name = format_string(type.name.encode("utf-8", errors="surrogateescape"))
        out.write(f"target({name}")
        for type_parameter in type.type_parameters:
            out.write(", ")
            print_type(out, type_parameter)
        for int_parameter in type.int_parameters:
            out.write(f", {int_parameter}")
        out.write(")")
    elif isinstance(type, FunctionType):
        print_function_type(out, type)
    else:
        out.write("$unknown_type")


def print_type_and_value(out: _PrintContext, value: Value) -> None:
    print_type(out, value.type)
    out.write(" ")
    print_value_name_or_const(out, value)


def print_attribute(
    out: _PrintContext, attribute: Attribute, in_group: bool = False
) -> None:
    argument = attribute.argument
    if attribute.is_string:
        out.write(format_string(attribute.name.encode(errors="surrogateescape")))
        if isinstance(argument, str):
            out.write("=")
            out.write(format_string(argument.encode(errors="surrogateescape")))
        return
    out.write(attribute.name)
    if attribute.name == "align" and not in_group and isinstance(argument, int):
        out.write(f" {argument}")
    elif in_group and isinstance(argument, int):
        out.write(f"={argument}")
    elif argument is not None:
        out.write("(")
        if isinstance(argument, Type):
            print_type(out, argument)
        else:
            out.write(str(argument))
        out.write(")")


def print_attributes(out: _PrintContext, attributes: tuple[Attribute, ...]) -> None:
    for index, attribute in enumerate(attributes):
        if index:
            out.write(" ")
        print_attribute(out, attribute)


def print_global_name(out: _PrintContext, global_value: GlobalValue) -> None:
    name = global_value.name
    if name:
        out.write(f"@{format_name(name)}")
        return
    number = out.global_numbers.get(global_value)
    out.write(f"@{number}" if number is not None else "@<unnamed>")


def print_alloca(out: _PrintContext, instruction: Alloca) -> None:
    print_value_name(out, instruction)
    out.write(" = alloca ")
    if instruction.inalloca:
        out.write("inalloca ")
    if instruction.swifterror:
        out.write("swifterror ")
    print_type(out, instruction.allocated_type)
    size = instruction.operands[Alloca.OP_num_elements]
    # `i32 1` is what no count means; an `i64 1` is a count of its own.
    is_default = (
        isinstance(size, ConstantInt)
        and size.value == 1
        and size.type == IntegerType(32)
    )
    if not is_default:
        out.write(", ")
        print_type_and_value(out, size)
    align = instruction.align
    if align:
        out.write(f", align {align}")
    pointer_type = instruction.type
    assert isinstance(pointer_type, PointerType)
    if pointer_type.address_space_id:
        out.write(f", addrspace({pointer_type.address_space_id})")


def print_atomic_properties(
    out: _PrintContext, sync_scope: bytes | None, *orderings: AtomicOrdering
) -> None:
    if sync_scope is not None:
        out.write(f" syncscope({format_string(sync_scope)})")
    for ordering in orderings:
        out.write(f" {ordering.value}")


def print_cmpxchg(out: _PrintContext, instruction: AtomicCmpXchg) -> None:
    print_value_name(out, instruction)
    out.write(" = cmpxchg ")
    if instruction.weak:
        out.write("weak ")
    if instruction.volatile:
        out.write("volatile ")
    print_constant_operands(out, instruction.operands)
    print_atomic_properties(
        out,
        instruction.sync_scope,
        instruction.success_ordering,
        instruction.failure_ordering,
    )
    if instruction.align:
        out.write(f", align {instruction.align}")


def print_atomicrmw(out: _PrintContext, instruction: AtomicRMW) -> None:
    print_value_name(out, instruction)
    out.write(" = atomicrmw ")
    if instruction.volatile:
        out.write("volatile ")
    if instruction.elementwise:
        out.write("elementwise ")
    out.write(f"{instruction.operation} ")
    print_constant_operands(out, instruction.operands)
    print_atomic_properties(out, instruction.sync_scope, instruction.ordering)
    if instruction.align:
        out.write(f", align {instruction.align}")


def print_instruction_flags(out: _PrintContext, flags: int) -> None:
    if flags & FAST_MATH_FLAGS == FAST_MATH_FLAGS:
        out.write("fast ")
        flags &= ~FAST_MATH_FLAGS
    for flag, keyword in FLAG_KEYWORDS.items():
        if flags & flag:
            out.write(f"{keyword} ")


def print_binop(out: _PrintContext, instruction: BinOp, identifier: str) -> None:
    print_value_name(out, instruction)
    out.write(" = ")
    out.write(identifier)
    out.write(" ")
    print_instruction_flags(out, instruction.flags)
    print_type(out, instruction.type)
    out.write(" ")
    print_value_name_or_const(out, instruction.operands[0])
    out.write(", ")
    print_value_name_or_const(out, instruction.operands[1])


def print_br(out: _PrintContext, instruction: Br) -> None:
    out.write("br ")
    first = True
    for operand in instruction.operands:
        if first:
            first = False
        else:
            out.write(", ")
        print_type_and_value(out, operand)


def print_call(out: _PrintContext, instruction: Call) -> None:
    return_type = instruction.type
    if return_type is not typ_void:
        print_value_name(out, instruction)
        out.write(" = ")
    if instruction.tail_kind is not TailCallKind.NONE:
        out.write(f"{instruction.tail_kind.value} ")
    out.write("call ")
    print_instruction_flags(out, instruction.flags)
    print_call_site(out, instruction)


def print_call_site(out: _PrintContext, instruction: CallBase) -> None:
    """A call from its calling convention on: what `call` and `invoke` share."""
    print_calling_convention(out, instruction.calling_convention)
    print_attributes(out, instruction.return_attributes)
    if instruction.return_attributes:
        out.write(" ")
    target = instruction.operands[CallBase.OP_target]
    target_type = target.type
    if (
        isinstance(target_type, PointerType)
        and target_type.address_space_id != out.address_spaces.program
    ):
        out.write(f"addrspace({target_type.address_space_id}) ")
    # The argument types follow from the arguments, except for a variadic
    # callee, which needs its whole type written out.
    function_type = instruction.function_type
    if function_type.variable_arguments:
        print_type(out, function_type)
    else:
        print_type(out, function_type.return_type)
    out.write(" ")
    print_value_name_or_const(out, target)
    out.write("(")
    sep = ""
    for index, operand in enumerate(instruction.arguments):
        out.write(sep)
        sep = ", "
        print_type(out, operand.type)
        out.write(" ")
        argument_attributes = instruction.argument_attributes
        if index < len(argument_attributes):
            attributes = argument_attributes[index]
            print_attributes(out, attributes)
            if attributes:
                out.write(" ")
        print_value_name_or_const(out, operand)
    if instruction.forwards_variadic_arguments:
        out.write(f"{sep}...")
    out.write(")")

    if instruction.attributes:
        out.write(" ")
        print_attributes(out, instruction.attributes)
    for group in instruction.attribute_groups:
        _print_group_reference(out, group)
    if instruction.bundles:
        out.write(" [ ")
        for index, bundle in enumerate(instruction.bundles):
            if index:
                out.write(", ")
            out.write(f"{format_string(bundle.tag)}(")
            print_constant_operands(
                out, instruction.operands[bundle.start : bundle.end]
            )
            out.write(")")
        out.write(" ]")


def print_label_list(out: _PrintContext, labels: list[Value]) -> None:
    out.write("[")
    print_constant_operands(out, labels)
    out.write("]")


def print_unwind_destination(out: _PrintContext, destination: Value | None) -> None:
    out.write(" unwind ")
    if destination is None:
        out.write("to caller")
    else:
        print_type_and_value(out, destination)


CONTROL_TRANSFER_INSTRUCTIONS = (
    Invoke,
    CallBr,
    LandingPad,
    Resume,
    IndirectBr,
    CatchSwitch,
    FuncletPad,
    CatchRet,
    CleanupRet,
)


def print_control_transfer(out: _PrintContext, instruction: Instruction) -> None:
    """invoke, callbr, indirectbr and everything that deals with unwinding."""
    if instruction.type is not typ_void:
        print_value_name(out, instruction)
        out.write(" = ")
    operands = instruction.operands
    if isinstance(instruction, Invoke):
        out.write("invoke ")
        print_call_site(out, instruction)
        out.write("\n          to ")
        print_type_and_value(out, instruction.normal_destination)
        out.write(" unwind ")
        print_type_and_value(out, instruction.unwind_destination)
    elif isinstance(instruction, CallBr):
        out.write("callbr ")
        print_call_site(out, instruction)
        fallthrough, *indirect = instruction.destinations
        out.write("\n          to ")
        print_type_and_value(out, fallthrough)
        out.write(" ")
        print_label_list(out, indirect)
    elif isinstance(instruction, LandingPad):
        out.write("landingpad ")
        print_type(out, instruction.type)
        if instruction.cleanup:
            out.write("\n          cleanup")
        for kind, value in zip(instruction.clauses, operands, strict=True):
            out.write(f"\n          {kind.value} ")
            print_type_and_value(out, value)
    elif isinstance(instruction, Resume):
        out.write("resume ")
        print_type_and_value(out, operands[0])
    elif isinstance(instruction, IndirectBr):
        out.write("indirectbr ")
        print_type_and_value(out, operands[IndirectBr.OP_address])
        out.write(", ")
        print_label_list(out, operands[1:])
    elif isinstance(instruction, CatchSwitch):
        out.write("catchswitch within ")
        print_value_name_or_const(out, operands[CatchSwitch.OP_parent_pad])
        out.write(" ")
        print_label_list(out, instruction.handlers)
        print_unwind_destination(
            out, None if instruction.unwinds_to_caller else operands[-1]
        )
    elif isinstance(instruction, FuncletPad):
        keyword = "catchpad" if isinstance(instruction, CatchPad) else "cleanuppad"
        out.write(f"{keyword} within ")
        print_value_name_or_const(out, operands[FuncletPad.OP_parent_pad])
        out.write(" [")
        print_constant_operands(out, operands[1:])
        out.write("]")
    elif isinstance(instruction, CatchRet):
        out.write("catchret from ")
        print_value_name_or_const(out, operands[0])
        out.write(" to ")
        print_type_and_value(out, operands[1])
    else:
        assert isinstance(instruction, CleanupRet)
        out.write("cleanupret from ")
        print_value_name_or_const(out, operands[0])
        print_unwind_destination(
            out, None if instruction.unwinds_to_caller else operands[1]
        )


def print_cast(out: _PrintContext, instruction: Instruction, name: str) -> None:
    print_value_name(out, instruction)
    out.write(f" = {name} ")
    if isinstance(instruction, CastInst):
        print_instruction_flags(out, instruction.flags)
    print_type_and_value(out, instruction.operands[UnaryInstruction.OP_value])
    out.write(" to ")
    print_type(out, instruction.type)


VECTOR_OPERATIONS: dict[type[Instruction], str] = {
    ExtractElement: "extractelement",
    InsertElement: "insertelement",
    ShuffleVector: "shufflevector",
}


def print_vector_operation(
    out: _PrintContext, instruction: Instruction, name: str
) -> None:
    print_value_name(out, instruction)
    out.write(f" = {name} ")
    for index, operand in enumerate(instruction.operands):
        if index:
            out.write(", ")
        print_type_and_value(out, operand)


def print_aggregate_operation(
    out: _PrintContext, instruction: ExtractValue | InsertValue
) -> None:
    print_value_name(out, instruction)
    keyword = "extractvalue" if isinstance(instruction, ExtractValue) else "insertvalue"
    out.write(f" = {keyword} ")
    print_constant_operands(out, instruction.operands)
    for index in instruction.indices:
        out.write(f", {index}")


def print_fneg(out: _PrintContext, instruction: FNeg) -> None:
    print_value_name(out, instruction)
    out.write(" = fneg ")
    print_instruction_flags(out, instruction.flags)
    print_type_and_value(out, instruction.operands[UnaryInstruction.OP_value])


def print_getelementptr(out: _PrintContext, instruction: GetElementPtr) -> None:
    print_value_name(out, instruction)
    out.write(" = getelementptr ")
    # `inbounds` says `nusw` as well.
    if instruction.inbounds:
        out.write("inbounds ")
    elif instruction.nusw:
        out.write("nusw ")
    if instruction.nuw:
        out.write("nuw ")
    print_type(out, instruction.source_element_type)
    operands = instruction.operands
    for operand in operands:
        out.write(", ")
        print_type_and_value(out, operand)


def print_icmp_or_fcmp(out: _PrintContext, instruction: ICmp | FCmp) -> None:
    print_value_name(out, instruction)
    out.write(" = ")
    out.write("icmp " if isinstance(instruction, ICmp) else "fcmp ")
    print_instruction_flags(out, instruction.flags)
    out.write(PREDICATES.get(instruction.pred, "$unknown_predicate"))
    out.write(" ")
    print_type_and_value(out, instruction.operands[0])
    out.write(", ")
    print_value_name_or_const(out, instruction.operands[1])


def print_load(out: _PrintContext, instruction: Load) -> None:
    print_value_name(out, instruction)
    out.write(" = load ")
    if instruction.ordering is not None:
        out.write("atomic ")
    if instruction.volatile:
        out.write("volatile ")
    if instruction.elementwise:
        out.write("elementwise ")
    print_type(out, instruction.type)
    out.write(", ")
    print_type_and_value(out, instruction.operands[0])
    if instruction.ordering is not None:
        print_atomic_properties(out, instruction.sync_scope, instruction.ordering)
    align = instruction.align
    if align:
        out.write(f", align {align}")


def print_phi(out: _PrintContext, instruction: Phi) -> None:
    print_value_name(out, instruction)
    out.write(" = phi ")
    print_instruction_flags(out, instruction.flags)
    print_type(out, instruction.type)
    out.write(" ")
    operands = instruction.operands
    for idx in range(0, len(operands), 2):
        if idx > 0:
            out.write(", ")
        out.write("[")
        print_value_name_or_const(out, operands[idx])
        out.write(", ")
        print_value_name_or_const(out, operands[idx + 1])
        out.write("]")


def print_return(out: _PrintContext, instruction: Return) -> None:
    out.write("ret ")
    if len(instruction.operands) == 0:
        out.write("void")
    else:
        value = instruction.operands[0]
        print_type_and_value(out, value)


def print_select(out: _PrintContext, instruction: Select) -> None:
    print_value_name(out, instruction)
    out.write(" = select ")
    print_instruction_flags(out, instruction.flags)
    operands = instruction.operands
    print_type_and_value(out, operands[Select.OP_cond])
    out.write(", ")
    print_type_and_value(out, operands[Select.OP_true])
    out.write(", ")
    print_type_and_value(out, operands[Select.OP_false])


def print_store(out: _PrintContext, instruction: Store) -> None:
    out.write("store ")
    if instruction.ordering is not None:
        out.write("atomic ")
    if instruction.volatile:
        out.write("volatile ")
    operands = instruction.operands
    print_type_and_value(out, operands[0])
    out.write(", ")
    print_type_and_value(out, operands[1])
    if instruction.ordering is not None:
        print_atomic_properties(out, instruction.sync_scope, instruction.ordering)
    align = instruction.align
    if align:
        out.write(f", align {align}")


def print_switch(out: _PrintContext, instruction: Switch) -> None:
    out.write("switch ")
    operands = instruction.operands
    print_type_and_value(out, operands[Switch.OP_VALUE])
    out.write(", ")
    print_type_and_value(out, operands[Switch.OP_DEFAULT_DEST])
    out.write(" [\n")
    for i in range(2, len(operands), 2):
        out.write("    ")
        print_type_and_value(out, operands[i])
        out.write(", ")
        print_type_and_value(out, operands[i + 1])
        out.write("\n")
    out.write("  ]")


def print_instruction(out: _PrintContext, instruction: Instruction) -> None:
    itype = type(instruction)
    if (identifier := BINOPS.get(itype)) is not None:
        print_binop(out, cast(BinOp, instruction), identifier)
    elif isinstance(instruction, Return):
        print_return(out, instruction)
    elif isinstance(instruction, Unreachable):
        out.write("unreachable")
    elif isinstance(instruction, Br):
        print_br(out, instruction)
    elif isinstance(instruction, (ICmp, FCmp)):
        print_icmp_or_fcmp(out, instruction)
    elif isinstance(instruction, Phi):
        print_phi(out, instruction)
    elif isinstance(instruction, Alloca):
        print_alloca(out, instruction)
    elif isinstance(instruction, Call):
        print_call(out, instruction)
    elif isinstance(instruction, GetElementPtr):
        print_getelementptr(out, instruction)
    elif isinstance(instruction, PtrAdd):
        print_value_name(out, instruction)
        out.write(" = getelementptr i8, ")
        print_constant_operands(out, instruction.operands)
    elif isinstance(instruction, Load):
        print_load(out, instruction)
    elif isinstance(instruction, Select):
        print_select(out, instruction)
    elif isinstance(instruction, DbgRecord):
        out.write(f"#{instruction.kind}(")
        for index, argument in enumerate(instruction.operands):
            if index:
                out.write(", ")
            print_constant(out, argument)
        out.write(")")
    elif isinstance(instruction, CONTROL_TRANSFER_INSTRUCTIONS):
        print_control_transfer(out, instruction)
    elif isinstance(instruction, AtomicCmpXchg):
        print_cmpxchg(out, instruction)
    elif isinstance(instruction, AtomicRMW):
        print_atomicrmw(out, instruction)
    elif isinstance(instruction, Fence):
        out.write("fence")
        print_atomic_properties(out, instruction.sync_scope, instruction.ordering)
    elif isinstance(instruction, FNeg):
        print_fneg(out, instruction)
    elif isinstance(instruction, Freeze):
        print_value_name(out, instruction)
        out.write(" = freeze ")
        print_type_and_value(out, instruction.operands[UnaryInstruction.OP_value])
    elif isinstance(instruction, VAArg):
        print_value_name(out, instruction)
        out.write(" = va_arg ")
        print_type_and_value(out, instruction.operands[UnaryInstruction.OP_value])
        out.write(", ")
        print_type(out, instruction.type)
    elif isinstance(instruction, (ExtractValue, InsertValue)):
        print_aggregate_operation(out, instruction)
    elif (vector_operation := VECTOR_OPERATIONS.get(itype)) is not None:
        print_vector_operation(out, instruction, vector_operation)
    elif isinstance(instruction, Store):
        print_store(out, instruction)
    elif isinstance(instruction, Switch):
        print_switch(out, instruction)
    elif (cast_name := CASTS.get(itype)) is not None:
        print_cast(out, instruction, cast_name)
    else:
        out.write(f"$unknown_instruction_{itype.__name__} ")
        first = True
        for operand in instruction.operands:
            if first:
                first = False
            else:
                out.write(", ")
            print_type_and_value(out, operand)

    for kind, metadata in instruction.metadata:
        out.write(f", !{format_metadata_name(out.metadata_kind_name(kind))} ")
        print_metadata(out, metadata)


def print_linkage(out: _PrintContext, linkage: Linkage) -> None:
    # External linkage is the default and stays unwritten.
    if linkage is not Linkage.EXTERNAL:
        out.write(f"{LINKAGES[linkage]} ")


def print_dso_local(out: _PrintContext, global_value: GlobalValue) -> None:
    # No point in writing what linkage and visibility already imply.
    if global_value.dso_local and not global_value.implicit_dso_local():
        out.write("dso_local ")


def print_visibility(out: _PrintContext, visibility: Visibility) -> None:
    if visibility is not Visibility.DEFAULT:
        out.write(f"{VISIBILITIES[visibility]} ")


def print_calling_convention(out: _PrintContext, calling_convention: int) -> None:
    if calling_convention == CALLING_CONVENTION_C:
        return
    keyword = CALLING_CONVENTION_NAMES.get(calling_convention)
    if (length := RISCV_VLS_LENGTHS.get(calling_convention)) is not None:
        keyword = f"riscv_vls_cc({length})"
    out.write(f"{keyword} " if keyword else f"cc {calling_convention} ")


def print_dll_storage_class(
    out: _PrintContext, dll_storage_class: DLLStorageClass
) -> None:
    if dll_storage_class is not DLLStorageClass.DEFAULT:
        out.write(f"{DLL_STORAGE_CLASSES[dll_storage_class]} ")


def print_basic_block(out: _PrintContext, basic_block: BasicBlock) -> None:
    print_basic_block_label(out, basic_block)

    for instruction in basic_block:
        out.write("  ")
        print_instruction(out, instruction)
        out.write("\n")


def print_function(
    out: _PrintContext, function: Function, *, symbol_only: bool = False
) -> None:
    """Print `function`. With `symbol_only`, print only what a reference to
    it needs, as a declaration has it: no metadata, and for a definition no
    prefix, prologue and personality either. Its attributes stay, as
    callers read them."""
    is_declaration = not function.basic_blocks or symbol_only
    definition = bool(function.basic_blocks)
    function_type = cast(FunctionType, function.value_type)

    number_function_values(out, function)
    out.write("define " if not is_declaration else "declare ")
    if is_declaration and not symbol_only:
        # A declaration has its attachments in front.
        for kind, metadata in function.metadata:
            out.write(f"!{format_metadata_name(out.metadata_kind_name(kind))} ")
            print_metadata(out, metadata)
            out.write(" ")
    print_linkage(out, function.linkage)
    print_dso_local(out, function)
    print_visibility(out, function.visibility)
    print_dll_storage_class(out, function.dll_storage_class)
    print_calling_convention(out, function.calling_convention)
    print_attributes(out, function.return_attributes)
    if function.return_attributes:
        out.write(" ")
    print_type(out, function_type.return_type)
    out.write(" ")
    print_global_name(out, function)
    out.write("(")
    arguments = function.arguments
    parameter_types = tuple(function_type.parameter_types)
    for index, parameter_type in enumerate(parameter_types):
        if index:
            out.write(", ")
        print_type(out, parameter_type)
        if index < len(arguments):
            argument = arguments[index]
            if argument.attributes:
                out.write(" ")
            print_attributes(out, argument.attributes)
            if not is_declaration:
                out.write(" ")
                print_value_name(out, argument)
    if function_type.variable_arguments:
        if parameter_types:
            out.write(", ")
        out.write("...")
    out.write(")")
    if function.unnamed_addr is UnnamedAddr.GLOBAL:
        out.write(" unnamed_addr")
    elif function.unnamed_addr is UnnamedAddr.LOCAL:
        out.write(" local_unnamed_addr")

    function_pointer_type = function.type
    assert isinstance(function_pointer_type, PointerType)
    if function_pointer_type.address_space_id != out.address_spaces.program:
        out.write(f" addrspace({function_pointer_type.address_space_id})")
    if function.attributes:
        out.write(" ")
        print_attributes(out, function.attributes)
    for group in function.attribute_groups:
        _print_group_reference(out, group)
    if function.section is not None:
        out.write(f" section {format_string(function.section)}")
    if function.partition is not None:
        out.write(f" partition {format_string(function.partition)}")
    comdat = function.comdat
    if comdat is not None:
        out.write(" comdat")
        if comdat.name != function.name:
            out.write("(")
            print_comdat_name(out, comdat)
            out.write(")")
    if function.alignment:
        out.write(f" align {function.alignment}")
    if function.preferred_alignment:
        out.write(f" prefalign({function.preferred_alignment})")
    if function.gc is not None:
        out.write(f" gc {format_string(function.gc)}")
    for keyword, constant in (
        ("prefix", function.prefix_data),
        ("prologue", function.prologue_data),
        ("personality", function.personality),
    ):
        if constant is not None and not (symbol_only and definition):
            out.write(f" {keyword} ")
            print_type_and_value(out, constant)

    if is_declaration:
        out.write("\n")
        return
    for kind, metadata in function.metadata:
        out.write(f" !{format_metadata_name(out.metadata_kind_name(kind))} ")
        print_metadata(out, metadata)

    out.write(" {\n")
    first = True
    for basic_block in function:
        if first:
            first = False
        else:
            out.write("\n")
        print_basic_block(out, basic_block)
    out.write("}\n")


def print_unnamed_addr(out: _PrintContext, global_value: GlobalValue) -> None:
    if global_value.unnamed_addr is UnnamedAddr.GLOBAL:
        out.write("unnamed_addr ")
    elif global_value.unnamed_addr is UnnamedAddr.LOCAL:
        out.write("local_unnamed_addr ")


def print_comdat_name(out: _PrintContext, comdat: Comdat) -> None:
    out.write(f"${format_name(comdat.name)}")


def print_metadata_node_or_reference(out: _PrintContext, node: MDNode) -> None:
    if node.number is not None:
        out.write(f"!{node.number}")
    else:
        print_metadata_node(out, node)


def print_metadata(out: _PrintContext, metadata: Metadata | None) -> None:
    if metadata is None:
        out.write("null")
    elif isinstance(metadata, MDString):
        out.write("!")
        out.write(format_string(metadata.value))
    elif isinstance(metadata, MDFieldString):
        out.write(format_string(metadata.value))
    elif isinstance(metadata, MDInteger):
        out.write(str(metadata.value))
    elif isinstance(metadata, MDKeyword):
        out.write(" | ".join(metadata.words))
    elif isinstance(metadata, ValueAsMetadata):
        print_type_and_value(out, metadata.value)
    elif isinstance(metadata, MDNode):
        print_metadata_node_or_reference(out, metadata)
    else:
        out.write("$unknown_metadata")


def print_metadata_node(out: _PrintContext, node: MDNode) -> None:
    """The node written out, whether or not it has a number."""
    if node.distinct:
        out.write("distinct ")
    if isinstance(node, MDTuple):
        out.write("{" if node.bare else "!{")
        for index, operand in enumerate(node.operands):
            if index:
                out.write(", ")
            print_metadata(out, operand)
        out.write("}")
    elif isinstance(node, MDSpecializedNode):
        out.write(f"!{node.kind}(")
        for index, (field_name, value) in enumerate(node.fields):
            if index:
                out.write(", ")
            if field_name is not None:
                out.write(f"{field_name}: ")
            print_metadata(out, value)
        out.write(")")
    else:
        out.write("$unknown_metadata_node")


def print_global_object_metadata(
    out: _PrintContext,
    global_object: GlobalObject,
    kinds: Collection[int] | None = None,
) -> None:
    """The attachments of `global_object`, those of `kinds` if given."""
    for kind, node in global_object.metadata:
        assert isinstance(node, MDNode)
        if kinds is not None and kind not in kinds:
            continue
        out.write(f", !{format_metadata_name(out.metadata_kind_name(kind))} ")
        print_metadata_node_or_reference(out, node)


def format_metadata_name(name: str) -> str:
    """A metadata name escapes what it cannot hold instead of quoting."""
    chars: list[str] = []
    for byte in name.encode("utf-8", errors="surrogateescape"):
        char = chr(byte)
        # A digit in front would read as a node number.
        plain = char.isalnum() and (chars or not char.isdigit())
        if char.isascii() and (plain or char in "-$._"):
            chars.append(char)
        else:
            chars.append(f"\\{byte:02X}")
    return "".join(chars)


def print_global_variable(
    out: _PrintContext,
    variable: GlobalVariable,
    *,
    attachments: bool | Collection[int] = True,
) -> None:
    """Print `variable`, with its metadata attachments, none, or those of
    the kinds `attachments` names."""
    global_type = "constant" if variable.constant else "global"
    print_global_name(out, variable)
    out.write(" = ")
    linkage = variable.linkage
    operands = variable.operands
    # Without an initializer external linkage has to be spelled out, otherwise
    # this would read as a definition.
    if not operands and linkage is Linkage.EXTERNAL:
        out.write("external ")
    print_linkage(out, linkage)
    print_dso_local(out, variable)
    print_visibility(out, variable.visibility)
    print_dll_storage_class(out, variable.dll_storage_class)
    if variable.thread_local_mode is not None:
        out.write(f"{THREAD_LOCAL_MODES[variable.thread_local_mode]} ")
    print_unnamed_addr(out, variable)
    variable_type = variable.type
    assert isinstance(variable_type, PointerType)
    if variable_type.address_space_id:
        out.write(f"addrspace({variable_type.address_space_id}) ")
    if variable.externally_initialized:
        out.write("externally_initialized ")

    out.write(f"{global_type} ")
    print_type(out, variable.value_type)
    if operands:
        out.write(" ")
        print_constant(out, operands[0])
    if variable.section is not None:
        out.write(f", section {format_string(variable.section)}")
    if variable.partition is not None:
        out.write(f", partition {format_string(variable.partition)}")
    if variable.code_model is not None:
        out.write(f', code_model "{variable.code_model}"')
    comdat = variable.comdat
    if comdat is not None:
        out.write(", comdat")
        if comdat.name != variable.name:
            out.write("(")
            print_comdat_name(out, comdat)
            out.write(")")
    for sanitizer_flag in variable.sanitizer_flags:
        out.write(f", {sanitizer_flag.value}")
    alignment = variable.alignment
    if variable.alignment:
        out.write(f", align {alignment}")
    if attachments is True:
        print_global_object_metadata(out, variable)
    elif attachments:
        print_global_object_metadata(out, variable, attachments)
    for group in variable.attribute_groups:
        _print_group_reference(out, group)
    if variable.attributes:
        out.write(" ")
        print_attributes(out, variable.attributes)
    out.write("\n")


def print_alias_or_ifunc(
    out: _PrintContext,
    global_value: GlobalAlias | GlobalIFunc,
    *,
    attachments: bool = True,
) -> None:
    print_global_name(out, global_value)
    out.write(" = ")
    print_linkage(out, global_value.linkage)
    print_dso_local(out, global_value)
    print_visibility(out, global_value.visibility)
    print_dll_storage_class(out, global_value.dll_storage_class)
    if isinstance(global_value, GlobalAlias) and global_value.thread_local_mode:
        out.write(f"{THREAD_LOCAL_MODES[global_value.thread_local_mode]} ")
    print_unnamed_addr(out, global_value)
    out.write("alias " if isinstance(global_value, GlobalAlias) else "ifunc ")
    print_type(out, global_value.value_type)
    out.write(", ")
    target = global_value.operands[0]
    if isinstance(target, ConstantExpr):
        # Written without its type, which the expression implies.
        print_constant(out, target)
    else:
        print_type_and_value(out, target)
    if global_value.partition is not None:
        out.write(f", partition {format_string(global_value.partition)}")
    if isinstance(global_value, GlobalIFunc) and attachments:
        print_global_object_metadata(out, global_value)
    out.write("\n")


def _print_group_reference(out: _PrintContext, group: AttributeGroup) -> None:
    """` #N`, unless the group has no attributes: LLVM reads a reference to
    a group never defined as one without any, and prints none."""
    if group.attributes:
        out.write(f" #{group.number}")


def _group_number(group: AttributeGroup) -> int:
    return group.number


def print_attribute_group(out: _PrintContext, group: AttributeGroup) -> None:
    out.write(f"attributes #{group.number} = {{")
    for attribute in group.attributes:
        out.write(" ")
        print_attribute(out, attribute, in_group=True)
    out.write(" }\n")


def print_module(out: _PrintContext, module: Module) -> None:
    """Print a module using a context created by print_context(stream, module)."""
    if module.source_filename:
        out.write(f"source_filename = {format_string(module.source_filename)}\n")
    if module.data_layout.specification:
        specification = format_string(module.data_layout.specification_bytes)
        out.write(f"target datalayout = {specification}\n")
    if module.target_triple:
        out.write(f"target triple = {format_string(module.target_triple)}\n")
    for index, asm in enumerate(module.module_asm):
        out.write(f"{module_asm_prefix(module, index)}{format_string(asm)}\n")
    for struct_type in module.struct_types:
        print_struct_type_name(out, struct_type)
        out.write(" = type ")
        if struct_type.opaque:
            out.write("opaque")
        else:
            print_struct_body(out, struct_type)
        out.write("\n")
    for comdat in module.comdats.values():
        assert comdat.selection_kind is not None
        print_comdat_name(out, comdat)
        out.write(f" = comdat {comdat.selection_kind.value}\n")

    for global_value in module.globals:
        if isinstance(global_value, Function):
            print_function(out, global_value)
        elif isinstance(global_value, GlobalVariable):
            print_global_variable(out, global_value)
        elif isinstance(global_value, (GlobalAlias, GlobalIFunc)):
            print_alias_or_ifunc(out, global_value)
        else:
            out.write(f"$unknown_global_value_{global_value.__class__}")

    for group in module.attribute_groups.values():
        # One that was only referenced has nothing to define, and a definition
        # without attributes is not valid.
        if group.attributes:
            print_attribute_group(out, group)
    for named in module.named_metadata:
        out.write(f"!{format_metadata_name(named.name)} = !{{")
        for index, node in enumerate(named.operands):
            if index:
                out.write(", ")
            print_metadata_node_or_reference(out, node)
        out.write("}\n")
    for number, node in sorted(module.metadata_nodes.items()):
        out.write(f"!{number} = ")
        print_metadata_node(out, node)
        out.write("\n")


def data_closure(roots: Iterable[GlobalValue]) -> set[GlobalValue]:
    """`roots` and every global their data refers to: the initializers of
    variables, the targets of aliases and ifuncs, and what a declaration
    names (its personality, prefix and prologue). A definition is taken as
    its symbol (print_function(symbol_only=True)), so nothing in its body or
    attached to it counts."""
    result: set[GlobalValue] = set()
    worklist = list(roots)
    constants: list[Value] = []
    while worklist:
        global_value = worklist.pop()
        if global_value in result:
            continue
        result.add(global_value)
        if not (isinstance(global_value, Function) and global_value.basic_blocks):
            constants.extend(global_value.operands)
        while constants:
            constant = constants.pop()
            if isinstance(constant, GlobalValue):
                worklist.append(constant)
            elif isinstance(constant, Constant):
                constants.extend(constant.operands)
    return result


def _with_metadata_globals(
    module: Module,
    globals_: Collection[GlobalValue],
    metadata: Collection[MDNode],
    first: bool,
) -> Collection[GlobalValue]:
    """`globals_` and the globals that the debug metadata of a part names,
    such as a template parameter's `ptr @x`, with what their data needs:
    the metadata is printed with them, and reading it back needs them."""
    roots: list[Metadata | None] = list(metadata)
    if first:
        # The first part also prints the module flags, whose `CG Profile`
        # names functions.
        for named in module.named_metadata:
            if named.name == "llvm.dbg.cu" or named.name in _MODULE_DATA_METADATA:
                roots.extend(named.operands)
    result = set(globals_)
    attached: set[GlobalValue] = set()
    seen: set[Metadata] = set()
    while True:
        for global_value in result - attached:
            attached.add(global_value)
            if isinstance(global_value, GlobalVariable):
                roots.extend(n for kind, n in global_value.metadata if kind == MD_DBG)
        named = _metadata_globals(roots, seen)
        roots.clear()
        added = data_closure(named) - result
        if not added:
            return result
        result |= added


def _metadata_globals(
    roots: Iterable[Metadata | None], seen: set[Metadata]
) -> list[GlobalValue]:
    """The globals that `roots` and what they reach name as values, not
    looking into `seen` again."""
    found: list[GlobalValue] = []
    worklist = list(roots)
    while worklist:
        metadata = worklist.pop()
        if metadata is None or metadata in seen:
            continue
        seen.add(metadata)
        if isinstance(metadata, ValueAsMetadata):
            # Through constant expressions, as a cast of a function.
            values = [metadata.value]
            while values:
                value = values.pop()
                if isinstance(value, GlobalValue):
                    found.append(value)
                elif isinstance(value, Constant):
                    values.extend(value.operands)
        elif isinstance(metadata, MDTuple):
            worklist.extend(metadata.operands)
        elif isinstance(metadata, MDSpecializedNode):
            worklist.extend(field for _, field in metadata.fields)
    return found


def _reached_nodes(roots: Iterable[Metadata | None]) -> list[MDNode]:
    """The numbered nodes that `roots` reach, by number."""
    nodes: dict[MDNode, None] = {}
    seen: set[Metadata] = set()
    worklist = list(roots)
    while worklist:
        metadata = worklist.pop()
        if not isinstance(metadata, MDNode) or metadata in seen:
            continue
        seen.add(metadata)
        if metadata.number is not None:
            nodes[metadata] = None
        if isinstance(metadata, MDTuple):
            worklist.extend(metadata.operands)
        elif isinstance(metadata, MDSpecializedNode):
            worklist.extend(field for _, field in metadata.fields)
    return sorted(nodes, key=lambda node: node.number or 0)


_MODULE_DATA_METADATA = frozenset(
    ("llvm.module.flags", "llvm.ident", "llvm.pseudo_probe_desc")
)


@dataclass(slots=True)
class DataPrinter:
    """Prints the data of `module` in parts: each holds what its globals need
    that no earlier part held, and the parts read back as one module (doc/
    mir_self_contained.md).

    The first part has module asm, the identified struct types and the
    module flags, identities and pseudo probe descriptors. Every part has
    the comdats and attribute groups its globals use and those globals in
    module order: functions as the symbols
    of print_function(symbol_only=True), the others without metadata
    attachments, which nothing reads from data. The target lines are the
    caller's to write.
    """

    module: Module
    printed: set[GlobalValue] = field(init=False, default_factory=set)
    # Comdats and groups compare by value, so they are kept by identity.
    printed_comdats: set[object] = field(init=False, default_factory=set)
    printed_groups: set[object] = field(init=False, default_factory=set)
    started: bool = field(init=False, default=False)
    global_numbers: dict[GlobalValue, int] = field(init=False, default_factory=dict)
    printed_nodes: set[MDNode] = field(init=False, default_factory=set)

    def print(
        self,
        out: TextIO,
        globals_: Collection[GlobalValue],
        metadata: Collection[MDNode] = (),
    ) -> None:
        """Print the part for `globals_`, with the debug metadata they,
        `metadata` (the functions' debug nodes) and `!llvm.dbg.cu` reach
        that no earlier part printed (doc/debug_info.md)."""
        module = self.module
        ctx = _PrintContext(out, metadata_kinds=module.metadata_kinds)
        ctx.block_positions = True
        ctx.address_spaces = default_address_spaces(module.data_layout)
        ctx.global_numbers = self.global_numbers
        for struct_type in module.struct_types:
            if struct_type.name is None:
                ctx.type_numbers[struct_type] = len(ctx.type_numbers)
        globals_ = _with_metadata_globals(
            module, globals_, metadata, first=not self.started
        )
        selected = [
            g for g in module.globals if g in globals_ and g not in self.printed
        ]
        self.printed.update(selected)
        for global_value in selected:
            if not global_value.name:
                self.global_numbers[global_value] = len(self.global_numbers)
        first = not self.started
        self.started = True
        if first:
            out.writelines(
                f"{module_asm_prefix(module, index)}{format_string(asm)}\n"
                for index, asm in enumerate(module.module_asm)
            )
            for struct_type in module.struct_types:
                print_struct_type_name(ctx, struct_type)
                out.write(" = type ")
                if struct_type.opaque:
                    out.write("opaque")
                else:
                    print_struct_body(ctx, struct_type)
                out.write("\n")
        comdats = {
            identity_key(g.comdat)
            for g in selected
            if isinstance(g, GlobalObject) and g.comdat
        }
        for comdat in module.comdats.values():
            key = identity_key(comdat)
            if key in comdats and key not in self.printed_comdats:
                self.printed_comdats.add(key)
                assert comdat.selection_kind is not None
                print_comdat_name(ctx, comdat)
                out.write(f" = comdat {comdat.selection_kind.value}\n")
        groups: set[object] = set()
        for global_value in selected:
            if isinstance(global_value, Function):
                print_function(ctx, global_value, symbol_only=True)
                groups.update(map(identity_key, global_value.attribute_groups))
            elif isinstance(global_value, GlobalVariable):
                print_global_variable(ctx, global_value, attachments=(MD_DBG,))
                groups.update(map(identity_key, global_value.attribute_groups))
            elif isinstance(global_value, (GlobalAlias, GlobalIFunc)):
                print_alias_or_ifunc(ctx, global_value, attachments=False)
        # By number: read back, the groups come in the order the data block
        # refers to them.
        for group in sorted(module.attribute_groups.values(), key=_group_number):
            key = identity_key(group)
            if key in groups and key not in self.printed_groups and group.attributes:
                self.printed_groups.add(key)
                print_attribute_group(ctx, group)
        roots: list[Metadata | None] = list(metadata)
        roots.extend(
            node
            for global_value in selected
            if isinstance(global_value, GlobalVariable)
            for kind, node in global_value.metadata
            if kind == MD_DBG
        )
        if first:
            for named in module.named_metadata:
                if named.name == "llvm.dbg.cu":
                    roots.extend(named.operands)
                    out.write(f"!{format_metadata_name(named.name)} = !{{")
                    for index, node in enumerate(named.operands):
                        if index:
                            out.write(", ")
                        print_metadata_node_or_reference(ctx, node)
                    out.write("}\n")
        for node in _reached_nodes(roots):
            if node in self.printed_nodes:
                continue
            self.printed_nodes.add(node)
            out.write(f"!{node.number} = ")
            print_metadata_node(ctx, node)
            out.write("\n")
        if not first:
            return
        for named in module.named_metadata:
            if named.name not in _MODULE_DATA_METADATA:
                continue
            out.write(f"!{format_metadata_name(named.name)} = !{{")
            for index, node in enumerate(named.operands):
                if index:
                    out.write(", ")
                print_metadata_node_or_reference(ctx, node)
            out.write("}\n")
        for node in _reached_nodes(
            node
            for named in module.named_metadata
            if named.name in _MODULE_DATA_METADATA
            for node in named.operands
        ):
            if node in self.printed_nodes:
                continue
            self.printed_nodes.add(node)
            out.write(f"!{node.number} = ")
            print_metadata_node(ctx, node)
            out.write("\n")


def print_module_data(
    out: TextIO, module: Module, globals_: Collection[GlobalValue]
) -> None:
    """Print the part of `module` that `globals_` make up, as a module of its
    own would hold it: DataPrinter's first and only part."""
    DataPrinter(module).print(out, globals_)


def _function_context(function: Function, out: TextIO) -> _PrintContext:
    ctx = print_context(out, function._parent)
    number_function_values(ctx, function)
    return ctx


def _basic_block_context(basic_block: BasicBlock, out: TextIO) -> _PrintContext:
    parent: Function | None = basic_block._parent
    if parent is None:
        return _PrintContext(out)
    return _function_context(parent, out)


def _instruction_context(instruction: Instruction, out: TextIO) -> _PrintContext:
    parent: BasicBlock | None = instruction._parent
    if parent is None:
        return _PrintContext(out)
    return _basic_block_context(parent, out)


def _module_str(self: Module) -> str:
    s = StringIO()
    ctx = print_context(s, self)
    print_module(ctx, self)
    return s.getvalue()


def _function_str(self: Function) -> str:
    s = StringIO()
    ctx = _function_context(self, s)
    print_function(ctx, self)
    return s.getvalue()


def _basic_block_str(self: BasicBlock) -> str:
    s = StringIO()
    ctx = _basic_block_context(self, s)
    print_basic_block(ctx, self)
    return s.getvalue()


def _instruction_str(self: Instruction) -> str:
    s = StringIO()
    ctx = _instruction_context(self, s)
    print_instruction(ctx, self)
    return s.getvalue()


def _constant_str(self: ConstantType) -> str:
    s = StringIO()
    ctx = _PrintContext(s)
    print_constant(ctx, self)
    return s.getvalue()


def setup_dunder_str() -> None:
    """Enable LLVM syntax for str(); repr() remains the short dataclass repr.

    Each conversion prepares a fresh context from the object's parents, so
    numbering does not depend on earlier printing or survive IR mutations.
    """
    # ty treats these inherited methods as bound when assigning to the class.
    Module.__str__ = _module_str  # ty: ignore[invalid-assignment]
    Function.__str__ = _function_str  # ty: ignore[invalid-assignment]
    BasicBlock.__str__ = _basic_block_str  # ty: ignore[invalid-assignment]
    Instruction.__str__ = _instruction_str  # ty: ignore[invalid-assignment]
    InlineAsm.__str__ = _constant_str  # ty: ignore[invalid-assignment]
    MetadataAsValue.__str__ = _constant_str  # ty: ignore[invalid-assignment]
    Constant.__str__ = _constant_str  # ty: ignore[invalid-assignment]
