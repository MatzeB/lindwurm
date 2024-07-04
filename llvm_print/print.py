from __future__ import annotations

from dataclasses import dataclass, field
from typing import TextIO, cast

from llvm_ir.basic_block import Instruction
from llvm_ir.function import Function
from llvm_ir.globals import GlobalValue
from llvm_ir.instructions import (
    Add,
    And,
    AShr,
    Br,
    FAdd,
    FCmp,
    FDiv,
    FMul,
    FRem,
    FSub,
    ICmp,
    LShr,
    Mul,
    Or,
    Phi,
    Predicate,
    Return,
    SDiv,
    Shl,
    SRem,
    Sub,
    UDiv,
    URem,
    Xor,
)
from llvm_ir.types import (
    FunctionType,
    IntegerType,
    PointerType,
    Type,
    typ_double,
    typ_float,
    typ_label,
    typ_void,
)
from llvm_ir.values import IntegerConstant, Value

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


def print_value_name_or_const(out: PrintContext, value: Value) -> None:
    if isinstance(value, IntegerConstant):
        out.write(str(value.value))
    else:
        print_value_name(out, value)


def print_type(out: PrintContext, type: Type) -> None:
    if (identifier := SIMPLE_TYPES.get(type)) is not None:
        out.write(identifier)
    elif isinstance(type, IntegerType):
        out.write(f"i{type.bits}")
    elif isinstance(type, PointerType):
        out.write("ptr")
    else:
        out.write("$unknown_type")


def print_type_and_value(out: PrintContext, value: Value) -> None:
    print_type(out, value.type)
    out.write(" ")
    print_value_name_or_const(out, value)


def print_global_name(out: PrintContext, global_value: GlobalValue) -> None:
    out.write(f"@{global_value.name}")


def print_instruction(out: PrintContext, instruction: Instruction) -> None:
    itype = type(instruction)
    if (identifier := BINOPS.get(itype)) is not None:
        print_value_name(out, instruction)
        out.write(" = ")
        out.write(identifier)
        out.write(" ")
        print_type(out, instruction.type)
        out.write(" ")
        print_value_name_or_const(out, instruction.operands[0])
        out.write(", ")
        print_value_name_or_const(out, instruction.operands[1])
    elif isinstance(instruction, Return):
        out.write("ret ")
        if len(instruction.operands) == 0:
            out.write("void")
        else:
            value = instruction.operands[0]
            print_type_and_value(out, value)
    elif isinstance(instruction, Br):
        out.write("br ")
        first = True
        for operand in instruction.operands:
            if first:
                first = False
            else:
                out.write(", ")
            print_type_and_value(out, operand)
    elif isinstance(instruction, (ICmp, FCmp)):
        print_value_name(out, instruction)
        out.write(" = ")
        out.write("icmp " if isinstance(instruction, ICmp) else "fcmp ")
        out.write(PREDICATES.get(instruction.pred, "$unknown_predicate"))
        out.write(" ")
        print_type_and_value(out, instruction.operands[0])
        out.write(", ")
        print_value_name_or_const(out, instruction.operands[1])
    elif isinstance(instruction, Phi):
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
    out.write(") {\n")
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
