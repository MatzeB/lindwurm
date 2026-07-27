from __future__ import annotations

import re
from collections.abc import Callable, Iterable
from enum import Enum
from typing import TextIO, TypeVar, cast

from graph.postorder import postorder
from ir.ir import Block, BlockOperand, Operation, Value, successor_blocks
from llvm_ir.constants import ConstantDataSequential, ConstantInt
from llvm_ir.globals import GlobalValue, GlobalVariable
from llvm_ir.linkage import Linkage
from mir.mifunction import REGISTERS_ASSIGNED, SCHEDULED, MIFunction
from mir.mioperation import (
    FixedRegisterOperand,
    FixedRegisterResult,
    MIOperandSpec,
    MIOperation,
    MIOperationName,
    ReadRegister,
    RegisterClassOperand,
    RegisterClassResult,
    WriteRegister,
    is_mi_operation,
    operand_constraints,
)
from mir.mistack import StackObject
from target.registers import Register, get_recursive_sub_register

from .encoding import (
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
)
from .instructions import I_JCC_1, I_JMP_1, I_RET64


class Platform(Enum):
    MACOS = "macos"
    LINUX = "linux"


def _block_label(block: Block) -> str:
    return f"LBB_{block.name}"


def _begin_function(out: TextIO, name: str, platform: Platform) -> None:
    if platform is Platform.MACOS:
        out.write(
            f"""\
.section\t__TEXT,__text,regular,pure_instructions
.build_version macos, 13, 0\tsdk_version 14, 2
.globl\t{name}
.p2align\t4, 0x90
{name}:
"""
        )
    else:
        out.write(
            f"""\
.text
.globl\t{name}
.p2align\t4, 0x90
.type\t{name},@function
{name}:
"""
        )


_ASCII_ESCAPES = {
    ord("\\"): "\\\\",
    ord('"'): '\\"',
    ord("\n"): "\\n",
    ord("\t"): "\\t",
    ord("\r"): "\\r",
}


def _asm_string(data: bytes) -> str:
    out = []
    for byte in data:
        escape = _ASCII_ESCAPES.get(byte)
        if escape is not None:
            out.append(escape)
        elif 0x20 <= byte < 0x7F:
            out.append(chr(byte))
        else:
            out.append(f"\\{byte:03o}")
    return "".join(out)


def _emit_global(
    out: TextIO, global_variable: GlobalVariable, platform: Platform
) -> None:
    operands = global_variable.operands
    if not operands:
        # Declared elsewhere, nothing to define.
        return

    if global_variable.constant:
        section = (
            ".section\t__TEXT,__const"
            if platform is Platform.MACOS
            else ".section\t.rodata"
        )
    else:
        section = ".data"
    out.write(f"{section}\n")

    name = global_variable.name
    alignment = global_variable.alignment
    if alignment > 1:
        out.write(f".p2align\t{alignment.bit_length() - 1}\n")
    if global_variable.linkage not in (Linkage.PRIVATE, Linkage.INTERNAL):
        out.write(f".globl\t{name}\n")
    out.write(f"{name}:\n")

    initializer = operands[0]
    total_size = global_variable.type.size_bytes()
    if isinstance(initializer, ConstantDataSequential):
        # A zeroinitializer parses as an empty byte string, so the type decides
        # how much space the object actually takes.
        data = initializer.data_elements
        if data:
            out.write(f'\t.ascii\t"{_asm_string(data)}"\n')
        written = len(data)
    elif isinstance(initializer, ConstantInt):
        size = initializer.type.size_bytes()
        directive = {1: ".byte", 2: ".short", 4: ".long", 8: ".quad"}.get(size)
        if size is None or directive is None:
            raise Exception(f"No directive for {size} byte integer {name}")
        out.write(f"\t{directive}\t{initializer.value}\n")
        written = size
    else:
        raise Exception(
            f"Cannot emit initializer {type(initializer).__name__} of {name}"
        )

    if total_size is not None and total_size > written:
        out.write(f"\t.zero\t{total_size - written}\n")


def x86_emit_globals(
    out: TextIO, globals_: Iterable[GlobalValue], platform: Platform
) -> None:
    for global_value in globals_:
        if isinstance(global_value, GlobalVariable):
            _emit_global(out, global_value, platform)

    if platform is Platform.LINUX:
        # Without this the linker assumes we want an executable stack.
        out.write('.section\t.note.GNU-stack,"",@progbits\n')


ASSEMBLER_VARIANTS = re.compile(r"{(?P<variants>[^}]*)}")


def _pick_att(match: re.Match[str]) -> str:
    variants_str = match.group("variants")
    variants = variants_str.split("|")
    return variants[0]


def _att_asmstring(asmstring: str) -> str:
    return ASSEMBLER_VARIANTS.sub(_pick_att, asmstring)


def _att_register(register: Register) -> str:
    return f"%{register.asmname}"


def _operand_register(operation: MIOperation, operand_index: int) -> str:
    operands = operation.operands
    constraints = operand_constraints(operation)
    operand = operands[operand_index]
    value = operand.value
    assert isinstance(value, Value)
    value_type = value.type
    assert isinstance(value_type, (FixedRegisterResult, RegisterClassResult))
    register = value_type.register
    assert register is not None
    constraint = constraints[operand_index]
    assert isinstance(constraint, (FixedRegisterOperand, RegisterClassOperand))
    subregister_index = constraint.subregister_index
    if subregister_index is not None:
        sub_register = get_recursive_sub_register(register, subregister_index)
        assert sub_register is not None
        register = sub_register
    return _att_register(register)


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
    if subregister_index is not None:
        sub_register = get_recursive_sub_register(register, subregister_index)
        assert sub_register is not None
        register = sub_register
    return _att_register(register)


def _immediate_op(operation: MIOperation, spec: ImmediateOperand) -> str:
    operand_name = spec.name
    assert isinstance(operand_name, str)
    value = getattr(operation.properties, operand_name)
    assert isinstance(value, int)
    return f"${value}"


def _branch_target_op(operation: MIOperation, spec: BranchTargetOperand) -> str:
    operands = operation.operands
    operand = operands[spec.operand_index]
    assert isinstance(operand, BlockOperand)
    block = operand.value
    assert block is not None
    return f"LBB_{block.name}"


def _call_target_op(operation: MIOperation, spec: CallTargetOperand) -> str:
    operand_name = spec.name
    assert isinstance(operand_name, str)
    value = getattr(operation.properties, operand_name)
    assert isinstance(value, ConstantAddress)
    symbol = value.symbol_or_stackaddress
    result = f"{symbol}"
    offset = value.offset
    if offset != 0:
        result += f"{offset:+d}"
    return result


def _ccode_op(operation: MIOperation, spec: CCodeOperand) -> str:
    operand_name = spec.name
    assert isinstance(operand_name, str)
    value = getattr(operation.properties, operand_name)
    assert isinstance(value, CCODE)
    asmname = CCODE_ASMNAME.get(value)
    assert asmname is not None
    return asmname


def _address_op(operation: MIOperation, spec: AddressOperand) -> str:
    operand_name = spec.name
    assert isinstance(operand_name, str)
    address_properties = getattr(operation.properties, operand_name)
    assert isinstance(address_properties, AddressProperties)
    address = address_properties.address

    result = ""
    base_reg = None
    if address is not None:
        symbol = address.symbol_or_stackaddress
        if isinstance(symbol, str):
            assert isinstance(symbol, str)
            relocation = address.relocation
            result = symbol
            if relocation is RelocationType.ABSOLUTE:
                pass
            elif relocation is RelocationType.RIPREL:
                base_reg = "%rip"
            elif relocation is RelocationType.GOTPCREL:
                base_reg = "%rip"
                result += "@GOTPCREL"
            else:
                raise Exception(f"Unsupported/invalid relocation {relocation}")
        elif isinstance(symbol, StackObject):
            base_reg = "%rsp"
            # Offset should alreay be transfered

        offset = address.offset
        if offset != 0:
            result += f"{offset:+d}" if result else f"{offset:d}"

    base = address_properties.base
    index = address_properties.index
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
    AddressOperand: _address_op,
    BranchTargetOperand: _branch_target_op,
    CCodeOperand: _ccode_op,
    CallTargetOperand: _call_target_op,
    ImmediateOperand: _immediate_op,
    ReadRegister: _read_register_op,
    WriteRegister: _write_register_op,
}


def _block_targets(operation: Operation) -> list[Block]:
    targets: list[Block] = []
    for operand in operation.operands:
        if isinstance(operand, BlockOperand):
            value = operand.value
            assert isinstance(value, Block)
            targets.append(value)
    return targets


def _emit_operation(
    out: TextIO, operation: Operation, frame_size: int, next_block: Block | None
) -> None:
    if not is_mi_operation(operation):
        return

    if operation.name is I_RET64 and frame_size != 0:
        out.write(f"\taddq\t${frame_size}, %rsp\n")

    # An unconditional jump to the block we are about to emit is a no-op.
    if operation.name is I_JMP_1 and _block_targets(operation)[0] is next_block:
        return

    out.write("\t")
    operation_name = operation.name
    assert isinstance(operation_name, MIOperationName)
    asmstring = _att_asmstring(operation_name.asmstring)

    # Build operand representations
    for operand_spec in operation_name.operands_results:
        operand_name = operand_spec.name
        if operand_name is None:
            continue
        operand_type = type(operand_spec)
        operand_to_str = cast(
            OperandFunc[MIOperandSpec],
            OPERAND_TO_STR.get(operand_type, _invalid_op),
        )
        operand_string = operand_to_str(operation, operand_spec)
        asmstring = asmstring.replace(f"${operand_name}", operand_string)

    out.write(asmstring)
    out.write("\n")

    # JCC_1 only encodes the taken target; the other one has to fall through.
    if operation.name is I_JCC_1:
        false_target = _block_targets(operation)[1]
        if false_target is not next_block:
            out.write(f"\tjmp\t{_block_label(false_target)}\n")


def _emit_block(
    out: TextIO, block: Block, frame_size: int, next_block: Block | None
) -> None:
    out.write(f"{_block_label(block)}:\n")
    for operation in block.operations:
        _emit_operation(out, operation, frame_size, next_block)


def _fallthrough_successor(block: Block, exit_block: Block) -> Block | None:
    """The successor that would like to sit right behind `block`."""
    terminator = block.terminator()
    targets = _block_targets(terminator)
    if not targets:
        return None
    # For a conditional branch that is the not-taken target, since only the
    # taken one gets encoded.
    successor = targets[1] if terminator.name is I_JCC_1 else targets[0]
    return None if successor is exit_block else successor


def _layout_blocks(function: MIFunction) -> list[Block]:
    """Order blocks into fall-through chains, entry first."""
    exit_block = function.exit()
    order = postorder((function.entry(),), successor_blocks)
    order.reverse()

    placed: list[Block] = []
    seen: set[int] = {id(exit_block)}
    for start in order:
        block: Block | None = start
        while block is not None and id(block) not in seen:
            seen.add(id(block))
            placed.append(block)
            block = _fallthrough_successor(block, exit_block)
    return placed


def x86_emit_function(
    out: TextIO,
    name: str,
    function: MIFunction,
    platform: Platform = Platform.MACOS,
) -> None:
    assert function.has_property(SCHEDULED)
    assert function.has_property(REGISTERS_ASSIGNED)

    _begin_function(out, name, platform)

    frame_size = function.frame_size
    if frame_size != 0:
        out.write(f"\tsubq\t${frame_size}, %rsp\n")

    layout = _layout_blocks(function)
    for index, block in enumerate(layout):
        next_block = layout[index + 1] if index + 1 < len(layout) else None
        _emit_block(out, block, frame_size, next_block)
