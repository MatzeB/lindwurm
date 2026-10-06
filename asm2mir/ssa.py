"""Lower physical operands and wire registers with the shared SSA builder.

Local lowering records reads before a register's first write and final block
values. Lazy construction resolves those reads across the completed CFG;
state and ABI exit arguments remain explicit. See asm2mir/README.md.
"""

from __future__ import annotations

from dataclasses import dataclass, field

from ir.ir import Block, Operation, OpOperand, Value
from ir.ssa_construction import (
    SSAConstruct,
    ssa_read,
    ssa_seal_predecessors,
    ssa_values,
    ssa_write,
)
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
    add_mi_operand,
    operand_constraints,
)
from mir.mistate import type_state
from mir.verify import MIVerifyContext, check_function
from target.registers import Register, RegisterClass
from x86.cconv import GR_CALLEE_SAVED, GR_PARAMETER_REGS
from x86.gen.instructions import I_JMP_1, I_RET64, I_CALL64pcrel32, I_TAILJMPd64
from x86.gen.registers import (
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
from x86.operands import (
    AddressOperand,
    AddressProperties,
    CCodeOperand,
    ImmediateOperand,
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

    A tail call carries its results and restored callee-saved registers on an
    ABI exit edge. Its epilogue is already in the input.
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
    for register in dict.fromkeys(registers):
        info.read(operation, register)
    info.definitions[None] = operation.add_result(type_state)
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
        set_value_name(block, f"bb{index}")
        function.blocks.append(block)
        successors = list(source.successors)
        if source.instructions[-1].opcode in (I_RET64, I_TAILJMPd64):
            successors.append(len(source_blocks))
        info = BlockInfo(block, successors)
        infos.append(info)
        for instruction in source.instructions:
            try:
                _lower(info, instruction)
            except AssemblyError as error:
                raise AssemblyError(f"line {instruction.line}: {error}") from error
    exit_block = Block(parent=function)
    set_value_name(exit_block, "exit")
    function.blocks.append(exit_block)
    outputs = list(
        dict.fromkeys(
            register_view(reg)[0] for reg in (*return_registers, *GR_CALLEE_SAVED)
        )
    )
    # State arguments and ABI outputs are part of the MIR boundary, even
    # when all incoming values agree. Keep them outside trivial-phi removal.
    for block in function.blocks:
        block.add_argument(type_state)
    for register in outputs:
        exit_block.add_argument(FixedRegisterResult(register))

    construct = SSAConstruct()
    indices: dict[Register, int] = {}

    def variable_index(register: Register) -> int:
        return indices.setdefault(register, len(indices))

    def read_register(block: Block, register: Register) -> Value:
        return ssa_read(
            ssa_values(construct, block),
            variable_index(register),
            FixedRegisterResult(register),
        )

    for info in infos:
        # These reads precede the block's first definition. Attach them before
        # publishing final writes; later sealing may replace their arguments.
        for operand, variable in info.uses:
            operand.set(
                info.block.arguments[0]
                if variable is None
                else read_register(info.block, variable)
            )
        values = ssa_values(construct, info.block)
        for variable, value in info.definitions.items():
            if variable is not None:
                ssa_write(values, variable_index(variable), value)

    for info in infos:
        state = info.definitions.get(None, info.block.arguments[0])
        for successor in info.successors:
            target = function.blocks[successor]
            edge = info.block.add_successor(target, [state])
            if target is exit_block:
                for register in outputs:
                    edge.add_operand(read_register(info.block, register))

    # All edges and predecessor writes are now final. Sealing discovers
    # transitive live-ins and simplifies register arguments, including loops.
    for info in infos:
        ssa_seal_predecessors(ssa_values(construct, info.block))
    for block in function.blocks:
        for argument in block.arguments:
            constraint = argument.type
            name = (
                constraint.register.asmname
                if isinstance(constraint, FixedRegisterResult)
                else "state"
            )
            set_value_name(argument, name)
    function.add_property(SCHEDULED)
    function.add_property(REGISTERS_ASSIGNED)
    context = MIVerifyContext()
    check_function(context, function)
    if context.errors:
        raise AssemblyError(
            "invalid imported MIR: " + "; ".join(map(str, context.errors))
        )
    return function
