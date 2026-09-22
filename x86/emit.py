from __future__ import annotations

import re
from collections.abc import Callable, Iterable, Mapping
from dataclasses import dataclass
from math import fsum
from typing import TextIO, TypeVar, cast

from analysis.block_frequency import (
    compute_block_frequencies,
    compute_branch_probabilities,
)
from analysis.function_cost import BlockCost, FunctionCost
from graph.loops import compute_loopinfo
from ir.ir import (
    Block,
    Operation,
    Value,
    predecessor_blocks,
    successor_blocks,
)
from llvm_ir.constants import (
    ConstantAggregateZero,
    ConstantDataSequential,
    ConstantInt,
)
from llvm_ir.globals import GlobalValue, GlobalVariable, is_local_linkage
from llvm_ir.linkage import Linkage
from mir.block_layout import layout_blocks
from mir.mifunction import REGISTERS_ASSIGNED, SCHEDULED, MIFunction
from mir.mioperation import (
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
    is_mi_operation,
    operand_constraints,
)
from mir.mistack import StackObject
from target.registers import Register, get_recursive_sub_register

from .cost import X86CostModel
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
from .instructions import (
    I_JMP_1,
    I_ADD64ri32,
    I_SUB64ri32,
)


def _private_symbol(name: str) -> str:
    return f".L{name}"


def x86_symbol_names(globals_: Iterable[GlobalValue]) -> dict[str, str]:
    # Only private linkage takes the assembler's temporary label prefix, which
    # keeps the symbol out of the object file's symbol table entirely. Internal
    # linkage keeps its name and is made local by the absence of `.globl`, so
    # that a debugger or a backtrace can still name it.
    return {
        global_value.name: (
            _private_symbol(global_value.name)
            if global_value.linkage is Linkage.PRIVATE
            else global_value.name
        )
        for global_value in globals_
    }


@dataclass(slots=True)
class _EmitContext:
    out: TextIO
    symbol_names: Mapping[str, str]
    block_labels: Mapping[Block, str]
    # Blocks that emit nothing but a jump, each to where the jump ends up.
    forward: Mapping[Block, Block]
    cost_model: X86CostModel | None = None


def _symbol_name(ctx: _EmitContext, name: str) -> str:
    return ctx.symbol_names.get(name, name)


def _block_label(ctx: _EmitContext, block: Block) -> str:
    return ctx.block_labels[ctx.forward.get(block, block)]


def _begin_function(out: TextIO, name: str, linkage: Linkage) -> None:
    global_directive = "" if is_local_linkage(linkage) else f".globl\t{name}\n"
    out.write(
        f"""\
.text
{global_directive}\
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
    out: TextIO,
    global_variable: GlobalVariable,
    symbol_names: Mapping[str, str],
) -> None:
    operands = global_variable.operands
    if not operands:
        # Declared elsewhere, nothing to define.
        return

    if global_variable.constant:
        section = ".section\t.rodata"
    else:
        section = ".data"
    out.write(f"{section}\n")

    name = symbol_names.get(global_variable.name, global_variable.name)
    alignment = global_variable.alignment
    if alignment > 1:
        out.write(f".p2align\t{alignment.bit_length() - 1}\n")
    if not is_local_linkage(global_variable.linkage):
        out.write(f".globl\t{name}\n")
    out.write(f".type\t{name},@object\n")
    out.write(f"{name}:\n")

    initializer = operands[0]
    total_size = global_variable.value_type.size_bytes()
    if isinstance(initializer, ConstantAggregateZero):
        # The type decides how much space the object takes, see below.
        written = 0
    elif isinstance(initializer, ConstantDataSequential):
        data = initializer.data_elements
        if data:
            if data.endswith(b"\0"):
                out.write(f'\t.asciz\t"{_asm_string(data[:-1])}"\n')
            else:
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
    size = total_size if total_size is not None else f".-{name}"
    out.write(f".size\t{name}, {size}\n")


def x86_emit_globals(
    out: TextIO,
    globals_: Iterable[GlobalValue],
    symbol_names: Mapping[str, str] | None = None,
) -> None:
    global_values = list(globals_)
    if symbol_names is None:
        symbol_names = x86_symbol_names(global_values)
    for global_value in global_values:
        if isinstance(global_value, GlobalVariable):
            _emit_global(out, global_value, symbol_names)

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


def _immediate_op(
    ctx: _EmitContext, operation: MIOperation, spec: ImmediateOperand
) -> str:
    operand_name = spec.name
    assert isinstance(operand_name, str)
    value = getattr(operation.properties, operand_name)
    if isinstance(value, ConstantAddress):
        assert spec.symbolic and value.relocation is RelocationType.ABSOLUTE
        symbol = value.symbol_or_stackaddress
        assert isinstance(symbol, str)
        result = "$" + _symbol_name(ctx, symbol)
        if value.offset:
            result += f"{value.offset:+d}"
        return result
    assert isinstance(value, int)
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
    return _block_label(ctx, operation.block.outs[0].dest)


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
        result += "@PLT"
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
    asmname = CCODE_ASMNAME.get(value)
    assert asmname is not None
    return asmname


def _address_op(ctx: _EmitContext, operation: MIOperation, spec: AddressOperand) -> str:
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
            relocation = address.relocation
            result = _symbol_name(ctx, symbol)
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
    ):
        return []
    return [edge.dest for edge in operation.block.outs]


def _emit_operation(
    ctx: _EmitContext,
    operation: Operation,
    frame_size: int,
    next_block: Block | None,
) -> float:
    """Emit an operation and return the static cost of its actual expansion."""
    out = ctx.out
    if not is_mi_operation(operation):
        return 0.0

    operation_name = operation.name
    assert isinstance(operation_name, MIOperationName)
    shape = operation_name.control_flow
    cost = 0.0
    cost_model = ctx.cost_model

    # Every way out of the function leaves with the caller's stack pointer.
    if shape is ControlFlowShape.EXIT and frame_size != 0:
        out.write(f"\taddq\t${frame_size}, %rsp\n")
        if cost_model is not None:
            cost += cost_model.opcode_cost(I_ADD64ri32)

    targets = [ctx.forward.get(target, target) for target in _block_targets(operation)]
    # An unconditional jump to the block we are about to emit is a no-op.
    if shape is ControlFlowShape.JUMP and targets[0] is next_block:
        return cost
    if shape is ControlFlowShape.CONDITIONAL:
        condition = getattr(operation.properties, "cond", None)
        assert isinstance(condition, CCODE)
        return cost + _emit_conditional(
            ctx, operation, condition, targets[0], targets[1], next_block
        )

    out.write("\t")
    asmstring = _att_asmstring(operation_name.asmstring)

    # Build operand representations
    for operand_spec in operation_name.operands_results:
        operand_name = operand_spec.name
        if operand_name is None:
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
        asmstring = asmstring.replace(f"${operand_name}", operand_string)

    out.write(asmstring)
    out.write("\n")
    if cost_model is not None:
        cost += cost_model(operation)

    # Conditional branches encode the taken target; the other edge falls through.
    if shape is ControlFlowShape.CONDITIONAL_FIXED:
        false_target = targets[1]
        if false_target is not next_block:
            out.write(f"\tjmp\t{_block_label(ctx, false_target)}\n")
            if cost_model is not None:
                cost += cost_model.opcode_cost(I_JMP_1)
    return cost


def _emit_conditional(
    ctx: _EmitContext,
    operation: Operation,
    condition: CCODE,
    taken: Block,
    not_taken: Block,
    next_block: Block | None,
) -> float:
    """A branch on `condition`, using whichever target comes next as the fall
    through: when that is the taken one, branch on the opposite condition to
    the other target instead."""
    out = ctx.out
    cost_model = ctx.cost_model
    cost = 0.0
    if taken is not_taken:
        # Both edges lead to the same place, for instance after forwarding.
        if taken is not next_block:
            out.write(f"\tjmp\t{_block_label(ctx, taken)}\n")
            if cost_model is not None:
                cost += cost_model.opcode_cost(I_JMP_1)
        return cost
    if taken is next_block:
        condition = CCODE(condition.value ^ CCODE.NEGATED.value)
        taken, not_taken = not_taken, taken
    out.write(f"\tj{CCODE_ASMNAME[condition]}\t{_block_label(ctx, taken)}\n")
    if cost_model is not None:
        cost += cost_model(operation)
    if not_taken is not next_block:
        out.write(f"\tjmp\t{_block_label(ctx, not_taken)}\n")
        if cost_model is not None:
            cost += cost_model.opcode_cost(I_JMP_1)
    return cost


def _emit_block(
    ctx: _EmitContext, block: Block, frame_size: int, next_block: Block | None
) -> float:
    label = ctx.block_labels.get(block)
    if label is not None:
        ctx.out.write(f"{label}:\n")
    return fsum(
        _emit_operation(ctx, operation, frame_size, next_block)
        for operation in block.operations
    )


def _referenced_blocks(
    layout: list[Block], forward: Mapping[Block, Block]
) -> set[Block]:
    """The blocks some branch names, which are the ones that need a label."""
    referenced: set[Block] = set()
    for index, block in enumerate(layout):
        next_block = layout[index + 1] if index + 1 < len(layout) else None
        terminator = block.terminator()
        targets = [forward.get(t, t) for t in _block_targets(terminator)]
        if not targets:
            continue
        name = terminator.name
        assert isinstance(name, MIOperationName)
        if name.control_flow is ControlFlowShape.JUMP:
            if targets[0] is not next_block:
                referenced.add(targets[0])
            continue
        if name.control_flow is ControlFlowShape.CONDITIONAL_FIXED:
            # Branches such as JRCXZ retain their explicit taken target even
            # when it comes next: _emit_operation() cannot invert them.
            referenced.add(targets[0])
        # Every target that does not fall through also needs a label. Ordinary
        # conditionals become a plain jump when both targets coincide, see
        # _emit_conditional(); fixed conditionals retain the instruction above.
        referenced.update(target for target in targets if target is not next_block)
    return referenced


def x86_emit_function(
    out: TextIO,
    name: str,
    function: MIFunction,
    *,
    function_number: int = 0,
    linkage: Linkage = Linkage.EXTERNAL,
    symbol_names: Mapping[str, str] | None = None,
    cost_model: X86CostModel | None = None,
) -> FunctionCost | None:
    """Emit assembly, optionally returning its frequency-weighted cost.

    Count only emitted blocks/instructions, including stack adjustments and
    branch expansions. The prologue runs once at entry; each epilogue carries
    its return or tail-call block's frequency. Labels, directives, and implicit
    alignment padding have no instruction cost. No analysis runs unless a
    cost model is supplied.
    """
    assert function.has_property(SCHEDULED)
    assert function.has_property(REGISTERS_ASSIGNED)

    if symbol_names is None:
        symbol_names = {}
    emitted_name = symbol_names.get(name, name)
    _begin_function(out, emitted_name, linkage)

    frame_size = function.frame_size
    prologue_cost = 0.0
    if frame_size != 0:
        out.write(f"\tsubq\t${frame_size}, %rsp\n")
        if cost_model is not None:
            prologue_cost = cost_model.opcode_cost(I_SUB64ri32)

    block_layout = layout_blocks(function)
    layout = block_layout.order
    forward = block_layout.forward
    referenced_blocks = _referenced_blocks(layout, forward)
    block_labels = {
        block: f".LBB{function_number}_{index}"
        for index, block in enumerate(layout)
        if block in referenced_blocks
    }
    ctx = _EmitContext(out, symbol_names, block_labels, forward, cost_model)
    static_costs: dict[Block, float] = {}
    for index, block in enumerate(layout):
        next_block = layout[index + 1] if index + 1 < len(layout) else None
        static_costs[block] = _emit_block(ctx, block, frame_size, next_block)

    end_label = f".Lfunc_end{function_number}"
    out.write(f"{end_label}:\n")
    out.write(f".size\t{emitted_name}, {end_label}-{emitted_name}\n")

    if cost_model is None:
        return None
    static_costs[function.entry()] += prologue_cost
    loops = compute_loopinfo(function.entry(), predecessor_blocks, successor_blocks)
    probabilities = compute_branch_probabilities(loops, successor_blocks)
    frequencies = compute_block_frequencies(loops, probabilities)
    return FunctionCost(
        {
            block: BlockCost(
                static=cost,
                frequency=frequencies.frequency(block),
                weight=frequencies.bounded_weight(block),
            )
            for block, cost in static_costs.items()
        }
    )
