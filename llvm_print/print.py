from __future__ import annotations

from dataclasses import dataclass, field
from typing import TextIO, cast

from llvm_ir.attributes import Attribute
from llvm_ir.basic_block import BasicBlock, Instruction
from llvm_ir.constants import (
    ConstantDataArray,
    ConstantInt,
    ConstantPointerNull,
)
from llvm_ir.dll_storage_class import DLLStorageClass
from llvm_ir.function import Function
from llvm_ir.globals import GlobalValue, GlobalVariable
from llvm_ir.instructions import (
    FLAG_NSW,
    FLAG_NUW,
    Add,
    AddrSpaceCast,
    Alloca,
    And,
    AShr,
    BinOp,
    BitCast,
    Br,
    Call,
    FAdd,
    FCmp,
    FDiv,
    FMul,
    FPExt,
    FPToSI,
    FPToUI,
    FPTrunc,
    FRem,
    FSub,
    GetElementPtr,
    ICmp,
    IntToPtr,
    Load,
    LShr,
    Mul,
    Or,
    Phi,
    Predicate,
    PtrToInt,
    Return,
    SDiv,
    Select,
    SExt,
    Shl,
    SIToFP,
    SRem,
    Store,
    Sub,
    Switch,
    Trunc,
    UDiv,
    UIToFP,
    UnaryInstruction,
    URem,
    Xor,
    ZExt,
)
from llvm_ir.linkage import Linkage
from llvm_ir.module import Module
from llvm_ir.types import (
    ArrayType,
    FunctionType,
    IntegerType,
    PointerType,
    Type,
    typ_double,
    typ_float,
    typ_label,
    typ_void,
)
from llvm_ir.unnamed_addr import UnnamedAddr
from llvm_ir.values import Value
from llvm_ir.visibility import Visibility

SIMPLE_TYPES = {
    typ_void: "void",
    typ_label: "label",
    typ_float: "float",
    typ_double: "double",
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


@dataclass
class PrintContext:
    out: TextIO
    value_names: dict[int, str] = field(init=False, default_factory=dict)

    def write(self, string: str) -> None:
        self.out.write(string)


def get_value_name(out: PrintContext, value: Value) -> str:
    name = value.name
    if name is None:
        name = out.value_names.get(id(value))
        if name is None:
            name = f"v{len(out.value_names)}"
            out.value_names[id(value)] = name
    return name


def print_value_name(out: PrintContext, value: Value) -> None:
    name = get_value_name(out, value)
    out.write(f"%{name}")


def print_block_label(out: PrintContext, block: BasicBlock) -> None:
    name = get_value_name(out, block)
    out.write(f"{name}:\n")


def print_constant(out: PrintContext, value: Value) -> bool:
    if isinstance(value, ConstantInt):
        out.write(str(value.value))
    elif isinstance(value, ConstantPointerNull):
        out.write("null")
    elif isinstance(value, GlobalValue):
        out.write(f"@{value.name}")
    elif isinstance(value, ConstantDataArray):
        out.write('c"')
        for byte in value.data_elements:
            if 0x20 <= byte < 0x7F and byte not in (ord('"'), ord("\\")):
                out.write(chr(byte))
            else:
                out.write(f"\\{byte:02X}")
        out.write('"')
    else:
        return False
    return True


def print_value_name_or_const(out: PrintContext, value: Value) -> None:
    if not print_constant(out, value):
        print_value_name(out, value)


def print_function_type(out: PrintContext, function_type: FunctionType) -> None:
    print_type(out, function_type.return_type)
    out.write("(")
    sep = ""
    for parameter_type in function_type.parameter_types:
        out.write(sep)
        sep = ", "
        print_type(out, parameter_type)
    if function_type.variable_arguments:
        out.write(sep)
        out.write("...")
    out.write(")")


def print_type(out: PrintContext, type: Type) -> None:
    if (identifier := SIMPLE_TYPES.get(type)) is not None:
        out.write(identifier)
    elif isinstance(type, IntegerType):
        out.write(f"i{type.bits}")
    elif isinstance(type, PointerType):
        out.write("ptr")
    elif isinstance(type, ArrayType):
        out.write(f"[{type.num_elements} x ")
        print_type(out, type.element_type)
        out.write("]")
    elif isinstance(type, FunctionType):
        print_function_type(out, type)
    else:
        out.write("$unknown_type")


def print_type_and_value(out: PrintContext, value: Value) -> None:
    print_type(out, value.type)
    out.write(" ")
    print_value_name_or_const(out, value)


def print_attribute(out: PrintContext, attribute: Attribute) -> None:
    out.write(attribute.name)
    argument = attribute.argument
    if argument is not None:
        out.write("(")
        if isinstance(argument, Type):
            print_type(out, argument)
        else:
            out.write(str(argument))
        out.write(")")


def print_attributes(out: PrintContext, attributes: tuple[Attribute, ...]) -> None:
    for index, attribute in enumerate(attributes):
        if index:
            out.write(" ")
        print_attribute(out, attribute)


def print_global_name(out: PrintContext, global_value: GlobalValue) -> None:
    out.write(f"@{global_value.name}")


def print_alloca(out: PrintContext, instruction: Alloca) -> None:
    print_value_name(out, instruction)
    out.write(" = alloca ")
    print_type(out, instruction.allocated_type)
    size = instruction.operands[Alloca.OP_num_elements]
    if not isinstance(size, ConstantInt) or size.value != 1:
        out.write(", ")
        print_value_name_or_const(out, size)
    align = instruction.align
    if align != 1:
        out.write(f", align {align}")


def print_binop(out: PrintContext, instruction: BinOp, identifier: str) -> None:
    print_value_name(out, instruction)
    out.write(" = ")
    out.write(identifier)
    out.write(" ")
    flags = instruction.flags
    if (flags & FLAG_NUW) != 0:
        out.write("nuw ")
    if (flags & FLAG_NSW) != 0:
        out.write("nsw ")
    print_type(out, instruction.type)
    out.write(" ")
    print_value_name_or_const(out, instruction.operands[0])
    out.write(", ")
    print_value_name_or_const(out, instruction.operands[1])


def print_br(out: PrintContext, instruction: Br) -> None:
    out.write("br ")
    first = True
    for operand in instruction.operands:
        if first:
            first = False
        else:
            out.write(", ")
        print_type_and_value(out, operand)


def print_call(out: PrintContext, instruction: Call) -> None:
    return_type = instruction.type
    if return_type is not typ_void:
        print_value_name(out, instruction)
        out.write(" = ")
    if instruction.tail:
        out.write("tail ")
    out.write("call ")
    # TODO: when can we print the short form of just return_type?
    print_type(out, instruction.function_type)
    out.write(" ")
    print_value_name_or_const(out, instruction.operands[0])
    out.write("(")
    sep = ""
    for index, operand in enumerate(instruction.operands[1:]):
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
    out.write(")")


def print_cast(out: PrintContext, instruction: Instruction, name: str) -> None:
    print_value_name(out, instruction)
    out.write(f" = {name} ")
    print_type_and_value(out, instruction.operands[UnaryInstruction.OP_value])
    out.write(" to ")
    print_type(out, instruction.type)


def print_getelementptr(out: PrintContext, instruction: GetElementPtr) -> None:
    print_value_name(out, instruction)
    out.write(" = getelementptr ")
    if instruction.inbounds:
        out.write("inbounds ")
    print_type(out, instruction.source_element_type)
    operands = instruction.operands
    for operand in operands:
        out.write(", ")
        print_type_and_value(out, operand)


def print_icmp_or_fcmp(out: PrintContext, instruction: ICmp | FCmp) -> None:
    print_value_name(out, instruction)
    out.write(" = ")
    out.write("icmp " if isinstance(instruction, ICmp) else "fcmp ")
    out.write(PREDICATES.get(instruction.pred, "$unknown_predicate"))
    out.write(" ")
    print_type_and_value(out, instruction.operands[0])
    out.write(", ")
    print_value_name_or_const(out, instruction.operands[1])


def print_load(out: PrintContext, instruction: Load) -> None:
    print_value_name(out, instruction)
    out.write(" = load ")
    print_type(out, instruction.type)
    out.write(", ")
    print_type_and_value(out, instruction.operands[0])
    align = instruction.align
    if align > 1:
        out.write(f", align {align}")


def print_phi(out: PrintContext, instruction: Phi) -> None:
    print_value_name(out, instruction)
    out.write(" = phi ")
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


def print_return(out: PrintContext, instruction: Return) -> None:
    out.write("ret ")
    if len(instruction.operands) == 0:
        out.write("void")
    else:
        value = instruction.operands[0]
        print_type_and_value(out, value)


def print_select(out: PrintContext, instruction: Select) -> None:
    print_value_name(out, instruction)
    out.write(" = select ")
    operands = instruction.operands
    print_type_and_value(out, operands[Select.OP_cond])
    out.write(", ")
    print_type_and_value(out, operands[Select.OP_true])
    out.write(", ")
    print_type_and_value(out, operands[Select.OP_false])


def print_store(out: PrintContext, instruction: Store) -> None:
    out.write("store ")
    operands = instruction.operands
    print_type_and_value(out, operands[0])
    out.write(", ")
    print_type_and_value(out, operands[1])
    align = instruction.align
    if align > 1:
        out.write(f", align {align}")


def print_switch(out: PrintContext, instruction: Switch) -> None:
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


def print_instruction(out: PrintContext, instruction: Instruction) -> None:
    itype = type(instruction)
    if (identifier := BINOPS.get(itype)) is not None:
        print_binop(out, cast(BinOp, instruction), identifier)
    elif isinstance(instruction, Return):
        print_return(out, instruction)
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
    elif isinstance(instruction, Load):
        print_load(out, instruction)
    elif isinstance(instruction, Select):
        print_select(out, instruction)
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


def print_linkage(out: PrintContext, linkage: Linkage) -> None:
    # External linkage is the default and stays unwritten.
    if linkage is not Linkage.EXTERNAL:
        out.write(f"{LINKAGES[linkage]} ")


def print_dso_local(out: PrintContext, global_value: GlobalValue) -> None:
    # No point in writing what linkage and visibility already imply.
    if global_value.dso_local and not global_value.implicit_dso_local():
        out.write("dso_local ")


def print_visibility(out: PrintContext, visibility: Visibility) -> None:
    if visibility is not Visibility.DEFAULT:
        out.write(f"{VISIBILITIES[visibility]} ")


def print_dll_storage_class(
    out: PrintContext, dll_storage_class: DLLStorageClass
) -> None:
    if dll_storage_class is not DLLStorageClass.DEFAULT:
        out.write(f"{DLL_STORAGE_CLASSES[dll_storage_class]} ")


def print_function(out: PrintContext, function: Function) -> None:
    is_declaration = not function.basic_blocks
    function_type = cast(FunctionType, function.value_type)

    out.value_names.clear()
    out.write("define " if not is_declaration else "declare ")
    print_linkage(out, function.linkage)
    print_dso_local(out, function)
    print_visibility(out, function.visibility)
    print_dll_storage_class(out, function.dll_storage_class)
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

    if is_declaration:
        out.write("\n")
        return

    out.write(" {\n")
    first = True
    for block in function:
        if first:
            first = False
        else:
            out.write("\n")
        print_block_label(out, block)

        for instruction in block:
            out.write("  ")
            print_instruction(out, instruction)
            out.write("\n")
    out.write("}\n")


def print_global_variable(out: PrintContext, variable: GlobalVariable) -> None:
    global_type = "constant" if variable.constant else "global"
    out.write(f"@{variable.name} = ")
    # TODO: ThreadLocalMode, ...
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
    if variable.unnamed_addr is UnnamedAddr.GLOBAL:
        out.write("unnamed_addr ")
    elif variable.unnamed_addr is UnnamedAddr.LOCAL:
        out.write("local_unnamed_addr ")

    out.write(f"{global_type} ")
    print_type(out, variable.value_type)
    if operands:
        out.write(" ")
        print_constant(out, operands[0])
    alignment = variable.alignment
    if variable.alignment != 1:
        out.write(f", align {alignment}")
    out.write("\n")


def print_module(out: PrintContext, module: Module) -> None:
    for global_value in module.globals:
        if isinstance(global_value, Function):
            print_function(out, global_value)
        elif isinstance(global_value, GlobalVariable):
            print_global_variable(out, global_value)
        else:
            out.write(f"$unknown_global_value_{global_value.__class__}")
