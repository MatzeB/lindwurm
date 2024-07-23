from __future__ import annotations

from dataclasses import dataclass, field
from typing import TextIO, cast

from llvm_ir.basic_block import Instruction
from llvm_ir.constants import ConstantDataArray, ConstantInt
from llvm_ir.function import Function
from llvm_ir.globals import GlobalValue, GlobalVariable
from llvm_ir.instructions import (
    Add,
    And,
    AShr,
    Br,
    Call,
    FAdd,
    FCmp,
    FDiv,
    FMul,
    FRem,
    FSub,
    ICmp,
    Load,
    LShr,
    Mul,
    Or,
    Phi,
    Predicate,
    Return,
    SDiv,
    Shl,
    SRem,
    Store,
    Sub,
    UDiv,
    URem,
    Xor,
)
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
from llvm_ir.values import Value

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


@dataclass
class PrintContext:
    out: TextIO
    value_names: dict[int, str] = field(init=False, default_factory=dict)

    def write(self, string: str) -> None:
        self.out.write(string)


def print_value_name(out: PrintContext, value: Value) -> None:
    name = value.name
    if name is None:
        name = out.value_names.get(id(value))
        if name is None:
            name = f"v{len(out.value_names)}"
            out.value_names[id(value)] = name
    out.write(f"%{name}")


def print_constant(out: PrintContext, value: Value) -> bool:
    if isinstance(value, ConstantInt):
        out.write(str(value.value))
    elif isinstance(value, GlobalValue):
        out.write(f"@{value.name}")
    elif isinstance(value, ConstantDataArray):
        # TODO: properly print with escaping etc.
        out.write(f'c"{value.data_elements.decode()}"')
    else:
        return False
    return True


def print_value_name_or_const(out: PrintContext, value: Value) -> None:
    if not print_constant(out, value):
        print_value_name(out, value)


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
    else:
        out.write("$unknown_type")


def print_type_and_value(out: PrintContext, value: Value) -> None:
    print_type(out, value.type)
    out.write(" ")
    print_value_name_or_const(out, value)


def print_global_name(out: PrintContext, global_value: GlobalValue) -> None:
    out.write(f"@{global_value.name}")


def print_binop(
    out: PrintContext, instruction: Instruction, identifier: str
) -> None:
    print_value_name(out, instruction)
    out.write(" = ")
    out.write(identifier)
    out.write(" ")
    print_type(out, instruction.type)
    out.write(" ")
    print_value_name_or_const(out, instruction.operands[0])
    out.write(", ")
    print_value_name_or_const(out, instruction.operands[1])


def print_return(out: PrintContext, instruction: Return) -> None:
    out.write("ret ")
    if len(instruction.operands) == 0:
        out.write("void")
    else:
        value = instruction.operands[0]
        print_type_and_value(out, value)


def print_br(out: PrintContext, instruction: Br) -> None:
    out.write("br ")
    first = True
    for operand in instruction.operands:
        if first:
            first = False
        else:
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


def print_load(out: PrintContext, instruction: Load) -> None:
    print_value_name(out, instruction)
    out.write(" = load ")
    print_type(out, instruction.type)
    out.write(", ")
    print_type_and_value(out, instruction.operands[0])
    align = instruction.align
    if align > 1:
        out.write(f", align {align}")


def print_store(out: PrintContext, instruction: Store) -> None:
    out.write("store ")
    operands = instruction.operands
    print_type_and_value(out, operands[0])
    out.write(", ")
    print_type_and_value(out, operands[1])
    align = instruction.align
    if align > 1:
        out.write(f", align {align}")


def print_call(out: PrintContext, instruction: Call) -> None:
    return_type = instruction.type
    if return_type is not typ_void:
        print_value_name(out, instruction)
        out.write(" = ")
        print_type(out, return_type)
    out.write(" call ")
    print_type(out, return_type)
    out.write(" ")
    print_value_name_or_const(out, instruction.operands[0])
    out.write("(")
    sep = ""
    for operand in instruction.operands[1:]:
        out.write(sep)
        sep = ", "
        print_value_name_or_const(out, operand)
    out.write(")")


def print_instruction(out: PrintContext, instruction: Instruction) -> None:
    itype = type(instruction)
    if (identifier := BINOPS.get(itype)) is not None:
        print_binop(out, instruction, identifier)
    elif isinstance(instruction, Return):
        print_return(out, instruction)
    elif isinstance(instruction, Br):
        print_br(out, instruction)
    elif isinstance(instruction, (ICmp, FCmp)):
        print_icmp_or_fcmp(out, instruction)
    elif isinstance(instruction, Phi):
        print_phi(out, instruction)
    elif isinstance(instruction, Call):
        print_call(out, instruction)
    elif isinstance(instruction, Load):
        print_load(out, instruction)
    elif isinstance(instruction, Store):
        print_store(out, instruction)
    else:
        out.write(f"$unknown_instruction_{itype.__name__} ")
        first = True
        for operand in instruction.operands:
            if first:
                first = False
            else:
                out.write(", ")
            print_type_and_value(out, operand)


def print_function(out: PrintContext, function: Function) -> None:
    out.value_names.clear()
    out.write("define ")
    print_type(out, cast(FunctionType, function.type).return_type)
    out.write(" ")
    print_global_name(out, function)
    out.write("(")
    first = True
    for arg in function.arguments:
        if first:
            first = False
        else:
            out.write(", ")
        print_type(out, arg.type)
        out.write(" ")
        print_value_name(out, arg)
    out.write(")")

    if not function:
        out.write("\n")
        return

    out.write(" {\n")
    first = True
    for block in function:
        if first:
            first = False
        else:
            out.write("\n")
        block_name = block.name
        if block_name is not None:
            out.write(f"{block_name}:\n")
        for instruction in block:
            out.write("  ")
            print_instruction(out, instruction)
            out.write("\n")
    out.write("}\n")


def print_global_variable(out: PrintContext, variable: GlobalVariable) -> None:
    global_type = "constant" if variable.constant else "global"
    out.write(f"@{variable.name} = ")
    # TODO: linkage, ThreadLocalMode, ...
    out.write(f"{global_type} ")
    print_type(out, variable.type)
    operands = variable.operands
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
