"""Lower physical operands, compute liveness, and wire SSA block arguments."""

from __future__ import annotations

from dataclasses import dataclass, field

from ir.ir import Block, Operation, OpOperand, Value
from ir.mutate import remove_block_argument, replace_uses_with
from mir.mifunction import REGISTERS_ASSIGNED, SCHEDULED, MIFunction, set_value_name
from mir.mioperation import (
    MI_CLOBBERS,
    AntiDependencyState,
    FixedRegisterOperand,
    FixedRegisterResult,
    OperandConstraintType,
    ReadRegister,
    ReadState,
    RegisterClassOperand,
    RegisterClassResult,
    WriteRegister,
    WriteState,
    add_mi_block_operand,
    add_mi_operand,
    operand_constraints,
    remap_mi_operands,
)
from mir.mistate import type_state
from mir.verify import MIVerifyContext, check_function
from target.registers import Register, RegisterClass
from x86.cconv import GR_CALLEE_SAVED, GR_PARAMETER_REGS
from x86.encoding import (
    AddressOperand,
    AddressProperties,
    CCodeOperand,
    ImmediateOperand,
)
from x86.instructions import I_JMP_1, I_RET64, I_CALL64pcrel32, I_TAILJMPd64
from x86.registers import (
    CLS_GR64,
    R_EFLAGS,
    R_R8,
    R_R9,
    R_R10,
    R_R11,
    R_RAX,
    R_RCX,
    R_RDI,
    R_RDX,
    R_RSI,
    R_RSP,
    X86SubReg,
)

from .matcher import Instruction
from .operands import Address, AssemblyError, register_view
from .parser import AssemblyBlock, AssemblyFunction

type Variable = Register | None  # None is the memory/side-effect state.

# Baseline SysV integer calls; vector/x87 registers remain outside the importer.
CALL_WRITES = (R_RAX, R_RCX, R_RDX, R_RSI, R_RDI, R_R8, R_R9, R_R10, R_R11, R_EFLAGS)
CALL_CLOBBERS = 0
for _register in CALL_WRITES:
    CALL_CLOBBERS |= _register.register_units


@dataclass(slots=True)
class BlockInfo:
    block: Block
    successors: list[int]
    uses: list[tuple[OpOperand, Variable]] = field(default_factory=list)
    definitions: dict[Variable, Value] = field(default_factory=dict)
    live_in: set[Variable] = field(default_factory=set)
    arguments: dict[Variable, Value] = field(default_factory=dict)

    def read(
        self,
        operation: Operation,
        reg: Register | None,
        register_class: RegisterClass | None = None,
    ) -> OpOperand:
        constraint: OperandConstraintType
        if reg is None:
            variable = None
            constraint = type_state
        else:
            variable, subregister = register_view(reg)
            constraint = FixedRegisterOperand(variable, subregister)
            if register_class is not None:
                constraint = RegisterClassOperand(
                    CLS_GR64 if variable in CLS_GR64 else register_class
                )
                constraint.subregister_index = subregister
        operand = add_mi_operand(operation, constraint)
        value = self.definitions.get(variable)
        if value is not None:
            operand.set(value)
        else:
            self.uses.append((operand, variable))
        return operand


def _lower_call(info: BlockInfo, instruction: Instruction) -> None:
    """Conservatively describe a call without inventing a source signature.

    All six integer argument registers may be read; RAX includes the variadic
    vector-count input in AL. The memory state covers stack arguments and callee
    effects. Caller-clobbered registers get fresh definitions for the bits the
    call leaves behind, including ABI-undefined contents, so subsequent uses can
    never accidentally refer to pre-call values. These are not promises that a
    callee returns ten meaningful results. This snapshot is for already allocated
    scalar assembly, not for inferring signatures or rerunning allocation.

    A tail call consumes restored callee-saved registers and transfers control
    without creating a local return edge. Its epilogue is already in the input.
    """
    opcode = instruction.opcode
    tail = opcode is I_TAILJMPd64
    properties = (
        opcode.properties_type(dst=instruction.bindings["dst"])
        if tail
        else opcode.properties_type(
            dst=instruction.bindings["dst"], clobbers=CALL_CLOBBERS
        )
    )
    operation = Operation(opcode, info.block, properties)
    info.block.operations.append(operation)
    info.read(operation, None)
    registers = (R_RSP, *GR_PARAMETER_REGS, R_RAX)
    if tail:
        registers = (*registers, *GR_CALLEE_SAVED)
    for register in dict.fromkeys(registers):
        info.read(operation, register)
    info.definitions[None] = operation.add_result(type_state)
    if not tail:
        for register in CALL_WRITES:
            result = operation.add_result(FixedRegisterResult(register))
            set_value_name(result, register.asmname)
            info.definitions[register] = result


def _lower(info: BlockInfo, instruction: Instruction) -> None:
    opcode = instruction.opcode
    if opcode is I_CALL64pcrel32 or opcode is I_TAILJMPd64:
        _lower_call(info, instruction)
        return
    if opcode.has_trait(MI_CLOBBERS) or opcode.name.startswith("CALL"):
        raise AssemblyError("only direct scalar SysV calls are supported")
    properties = opcode.properties_type(
        **{
            spec.name: instruction.bindings[spec.name]
            for spec in opcode.operands_results
            if isinstance(spec, (ImmediateOperand, CCodeOperand))
            and spec.name is not None
        }
    )
    operation = Operation(opcode, block=info.block, properties=properties)
    info.block.operations.append(operation)
    for spec in opcode.operands_results:
        if isinstance(spec, (ReadState, ReadRegister)):
            if spec.operand_index != len(operation.operands):
                raise AssemblyError(f"unsupported operand layout in {opcode.name}")
            if isinstance(spec, ReadRegister):
                cls = (
                    spec.constraint
                    if isinstance(spec.constraint, RegisterClass)
                    else None
                )
                info.read(operation, instruction.register_for(spec), cls)
            else:
                info.read(operation, None)
        elif isinstance(spec, AddressOperand):
            assert spec.name is not None
            value = instruction.bindings.get(spec.name or "")
            if not isinstance(value, Address):
                raise AssemblyError("missing address")
            props = AddressProperties(address=value.constant, scale=value.scale)
            if value.base is not None:
                props.base = info.read(operation, value.base).number
            if value.index is not None:
                props.index = info.read(operation, value.index).number
            setattr(properties, spec.name, props)
    # Read every operand before publishing any definitions (two-address ops).
    for spec in opcode.operands_results:
        if isinstance(spec, (WriteState, AntiDependencyState)):
            assert spec.result_index == len(operation.results)
            info.definitions[None] = operation.add_result(type_state)
        elif isinstance(spec, WriteRegister):
            assert spec.result_index == len(operation.results)
            reg = instruction.register_for(spec)
            full, subregister = register_view(reg)
            if subregister is not None and subregister is not X86SubReg.sub_32bit:
                raise AssemblyError(
                    f"partial register write to %{reg.asmname} needs a merge"
                )
            if isinstance(spec.constraint, RegisterClass):
                result_constraint = RegisterClassResult(
                    CLS_GR64 if full in CLS_GR64 else spec.constraint,
                    tied_to=spec.tied_to,
                )
                result_constraint._register = full
                result_constraint.subregister_index = subregister
                result = operation.add_result(result_constraint)
                if spec.tied_to is not None:
                    operand_constraint = operand_constraints(operation)[spec.tied_to]
                    assert isinstance(operand_constraint, RegisterClassOperand)
                    operand_constraint.tied_to = result.number
            else:
                result = operation.add_result(FixedRegisterResult(full, subregister))
            set_value_name(result, reg.asmname)
            info.definitions[full] = result


def _variable_order(variable: Variable) -> str:
    return "" if variable is None else variable.name


def _simplify_arguments(function: MIFunction) -> None:
    # Removing one trivial phi can make another trivial, including on backedges.
    changed = True
    while changed:
        changed = False
        for block in function.blocks[1:-1]:
            for argument in list(block.arguments[1:]):
                incoming = {
                    edge.owner.operands[edge.number + 1 + argument.index].value
                    for edge in block.uses
                }
                incoming.discard(argument)
                if len(incoming) != 1:
                    continue
                value = next(iter(incoming))
                assert isinstance(value, Value)
                replace_uses_with(argument, value)
                remove_block_argument(block, argument.index, remapped=remap_mi_operands)
                changed = True


def build_ssa(
    assembly: AssemblyFunction, return_registers: tuple[Register, ...]
) -> MIFunction:
    source_blocks = assembly.blocks
    # A branch to the function label needs a real phi block after the ABI entry.
    if any(0 in block.successors for block in source_blocks):
        source_blocks = [
            AssemblyBlock(instructions=[Instruction(I_JMP_1, {})], successors=[1])
        ] + [
            AssemblyBlock(
                block.labels, block.instructions, [s + 1 for s in block.successors]
            )
            for block in source_blocks
        ]
    function = MIFunction(container=None)
    function.name = assembly.name
    infos = []
    for index, source in enumerate(source_blocks):
        block = Block(parent=function)
        block.name = f"bb{index}"
        function.blocks.append(block)
        successors = list(source.successors)
        if source.instructions[-1].opcode is I_RET64:
            successors.append(len(source_blocks))
        info = BlockInfo(block, successors)
        infos.append(info)
        for instruction in source.instructions:
            try:
                _lower(info, instruction)
            except AssemblyError as error:
                raise AssemblyError(f"line {instruction.line}: {error}") from error
    exit_block = Block(parent=function)
    exit_block.name = "exit"
    function.blocks.append(exit_block)
    outputs = list(
        dict.fromkeys(
            register_view(reg)[0] for reg in (*return_registers, *GR_CALLEE_SAVED)
        )
    )
    exit_info = BlockInfo(exit_block, [], live_in={None, *outputs})
    infos.append(exit_info)

    # Pruned SSA: only registers live at the start of a block get arguments.
    # Fixed point handles loops without relying on layout or traversal order.
    for info in infos:
        info.live_in.update(variable for _, variable in info.uses)
        info.live_in.add(None)
    changed = True
    while changed:
        changed = False
        for info in reversed(infos):
            live = set(info.live_in)
            for successor in info.successors:
                live.update(infos[successor].live_in.difference(info.definitions))
            if live != info.live_in:
                info.live_in = live
                changed = True
    for info in infos:
        variables = (
            [None, *outputs]
            if info is exit_info
            else sorted(info.live_in, key=_variable_order)
        )
        for variable in variables:
            argument = info.block.add_argument(
                type_state if variable is None else FixedRegisterResult(variable)
            )
            set_value_name(argument, "state" if variable is None else variable.asmname)
            info.arguments[variable] = argument
        for operand, variable in info.uses:
            operand.set(info.arguments[variable])
    for info in infos:
        if not info.successors:
            continue
        terminator = info.block.terminator()
        for successor in info.successors:
            target = infos[successor]
            add_mi_block_operand(terminator, target.block)
            for variable in target.arguments:
                value = info.definitions.get(variable, info.arguments.get(variable))
                assert value is not None
                constraint = (
                    type_state if variable is None else FixedRegisterOperand(variable)
                )
                add_mi_operand(terminator, constraint, value)
    _simplify_arguments(function)
    function.add_property(SCHEDULED)
    function.add_property(REGISTERS_ASSIGNED)
    context = MIVerifyContext()
    check_function(context, function)
    if context.errors:
        raise AssemblyError(
            "invalid imported MIR: " + "; ".join(map(str, context.errors))
        )
    return function
