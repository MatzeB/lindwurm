"""Transfer LLVM SSA into unscheduled MIR with generic operations.

This phase copies blocks, values, operations, and phi inputs without selecting
machine instructions. A leading state argument on every block and planned
state dependencies preserve LLVM's observable order for later selection and
scheduling. Optional policies detach provably independent loads and calls.
The original LLVM value is retained as operation properties for flags,
predicates, attributes, and other details that later lowering must interpret.
Lifetime intrinsic signatures are checked before state policies can make
their calls unobservable to later passes.
"""

from __future__ import annotations

from dataclasses import dataclass, field
from io import StringIO
from typing import TextIO

from ir.ir import Block, Operation, OperationName, Type, Value
from ir.print import PrintContext
from llvm_ir import instructions as llvm_instructions
from llvm_ir.attributes import Attribute, AttributeGroup
from llvm_ir.basic_block import BasicBlock, Instruction
from llvm_ir.constants import (
    Constant,
    ConstantExpr,
    ConstantExprOpcode,
    ConstantInt,
    GetElementPtrConstantExpr,
    PoisonValue,
    PtrAddConstantExpr,
    UndefValue,
)
from llvm_ir.data_layout import DataLayout, LayoutError
from llvm_ir.function import Function
from llvm_ir.gep import decompose_gep, signed_index
from llvm_ir.globals import GlobalValue, GlobalVariable
from llvm_ir.instructions import (
    FLAG_KEYWORDS,
    Alloca,
    CallBase,
    ComparisonOp,
    InlineAsm,
    Load,
    MetadataAsValue,
    Phi,
    Predicate,
    Return,
)
from llvm_ir.types import FunctionType, IntegerType, PointerType, typ_void
from llvm_ir.types import Type as LLVMType
from llvm_ir.values import Value as LLVMValue
from llvm_print.print import print_context as llvm_print_context
from llvm_print.print import print_type as llvm_print_type
from mir.arbitrary import ARBITRARY, ArbitraryProperties
from mir.mifunction import MIFunction, set_value_name
from mir.mioperation import RegisterValueType
from mir.mistate import type_state
from mir.print import print_context as mir_print_context
from mir.print import print_type as mir_print_type
from mir.state_join import join_states

from . import generic_ops as ops
from .abi_extensions import ABIExtension
from .state import (
    StateJoinRef,
    StatePlan,
    StateRef,
    compute_state_plan,
    is_parallel_load,
    llvm_instruction_needs_state,
)

LLVM_TO_GENERIC: dict[type[LLVMValue], OperationName] = {
    llvm_instructions.Alloca: ops.I_Alloca,
    llvm_instructions.Return: ops.I_Return,
    llvm_instructions.Unreachable: ops.I_Unreachable,
    llvm_instructions.Br: ops.I_Br,
    llvm_instructions.Switch: ops.I_Switch,
    llvm_instructions.Load: ops.I_Load,
    llvm_instructions.Store: ops.I_Store,
    llvm_instructions.AtomicCmpXchg: ops.I_AtomicCmpXchg,
    llvm_instructions.AtomicRMW: ops.I_AtomicRMW,
    llvm_instructions.Fence: ops.I_Fence,
    llvm_instructions.DbgRecord: ops.I_DbgRecord,
    llvm_instructions.Call: ops.I_Call,
    llvm_instructions.Invoke: ops.I_Invoke,
    llvm_instructions.CallBr: ops.I_CallBr,
    llvm_instructions.LandingPad: ops.I_LandingPad,
    llvm_instructions.Resume: ops.I_Resume,
    llvm_instructions.IndirectBr: ops.I_IndirectBr,
    llvm_instructions.CatchSwitch: ops.I_CatchSwitch,
    llvm_instructions.CatchPad: ops.I_CatchPad,
    llvm_instructions.CleanupPad: ops.I_CleanupPad,
    llvm_instructions.CatchRet: ops.I_CatchRet,
    llvm_instructions.CleanupRet: ops.I_CleanupRet,
    llvm_instructions.GetElementPtr: ops.I_GetElementPtr,
    llvm_instructions.PtrAdd: ops.I_PtrAdd,
    llvm_instructions.ExtractElement: ops.I_ExtractElement,
    llvm_instructions.InsertElement: ops.I_InsertElement,
    llvm_instructions.ShuffleVector: ops.I_ShuffleVector,
    llvm_instructions.Select: ops.I_Select,
    llvm_instructions.ICmp: ops.I_ICmp,
    llvm_instructions.FCmp: ops.I_FCmp,
    llvm_instructions.FNeg: ops.I_FNeg,
    llvm_instructions.Freeze: ops.I_Freeze,
    llvm_instructions.VAArg: ops.I_VAArg,
    llvm_instructions.ExtractValue: ops.I_ExtractValue,
    llvm_instructions.InsertValue: ops.I_InsertValue,
    llvm_instructions.Trunc: ops.I_Trunc,
    llvm_instructions.SExt: ops.I_SExt,
    llvm_instructions.ZExt: ops.I_ZExt,
    llvm_instructions.FPTrunc: ops.I_FPTrunc,
    llvm_instructions.FPExt: ops.I_FPExt,
    llvm_instructions.UIToFP: ops.I_UIToFP,
    llvm_instructions.SIToFP: ops.I_SIToFP,
    llvm_instructions.FPToUI: ops.I_FPToUI,
    llvm_instructions.FPToSI: ops.I_FPToSI,
    llvm_instructions.IntToPtr: ops.I_IntToPtr,
    llvm_instructions.PtrToInt: ops.I_PtrToInt,
    llvm_instructions.PtrToAddr: ops.I_PtrToAddr,
    llvm_instructions.BitCast: ops.I_BitCast,
    llvm_instructions.AddrSpaceCast: ops.I_AddrSpaceCast,
    llvm_instructions.Add: ops.I_Add,
    llvm_instructions.Sub: ops.I_Sub,
    llvm_instructions.FAdd: ops.I_FAdd,
    llvm_instructions.FSub: ops.I_FSub,
    llvm_instructions.Mul: ops.I_Mul,
    llvm_instructions.FMul: ops.I_FMul,
    llvm_instructions.UDiv: ops.I_UDiv,
    llvm_instructions.SDiv: ops.I_SDiv,
    llvm_instructions.FDiv: ops.I_FDiv,
    llvm_instructions.URem: ops.I_URem,
    llvm_instructions.SRem: ops.I_SRem,
    llvm_instructions.FRem: ops.I_FRem,
    llvm_instructions.Shl: ops.I_Shl,
    llvm_instructions.LShr: ops.I_LShr,
    llvm_instructions.AShr: ops.I_AShr,
    llvm_instructions.And: ops.I_And,
    llvm_instructions.Or: ops.I_Or,
    llvm_instructions.Xor: ops.I_Xor,
    UndefValue: ops.I_UndefValue,
    PoisonValue: ops.I_PoisonValue,
    Constant: ops.I_Constant,
    GlobalValue: ops.I_Global,
    llvm_instructions.InlineAsm: ops.I_InlineAsm,
    llvm_instructions.MetadataAsValue: ops.I_MetadataAsValue,
}


@dataclass(slots=True, frozen=True)
class LLVMValueType(RegisterValueType):
    """A logical type, optionally constrained to an ABI register."""

    llvm_type: LLVMType
    abi_extension: ABIExtension | None = field(
        default=None, kw_only=True, compare=False
    )


@dataclass(slots=True, frozen=True)
class LegalizedScalarType(RegisterValueType):
    """An integer register carrier retaining its logical integer/pointer type.

    Integer carriers define the low source-width bits; other bits may be
    unspecified. Pointer address spaces remain part of source_type, with
    pointer and index widths determined independently by the data layout.
    """

    source_type: IntegerType | PointerType
    carrier_bits: int
    abi_extension: ABIExtension | None = field(
        default=None, kw_only=True, compare=False
    )


@dataclass(slots=True)
class LLVMSource:
    """Information not represented by MIR's SSA operands and CFG edges."""

    value: LLVMValue = field(repr=False)


@dataclass(slots=True)
class GeneratedSource:
    """A generic rewrite result with the original LLVM location and flags."""

    origin: LLVMValue = field(repr=False)
    flags: int = 0
    predicate: Predicate | None = None
    operation_bits: int | None = None
    memory_bits: int | None = None


def constant_operation_name(value: Constant) -> OperationName:
    if isinstance(value, PoisonValue):
        return ops.I_PoisonValue
    if isinstance(value, UndefValue):
        return ops.I_UndefValue
    return ops.I_Global if isinstance(value, GlobalValue) else ops.I_Constant


def _operation_name(value: LLVMValue) -> OperationName:
    if isinstance(value, Constant):
        return constant_operation_name(value)
    name = LLVM_TO_GENERIC.get(type(value))
    if name is None:
        raise NotImplementedError(f"LLVM-to-MIR transfer of {type(value).__name__}")
    return name


def _effectful(instruction: Instruction) -> bool:
    return isinstance(instruction, Alloca) or llvm_instruction_needs_state(instruction)


def _constant_global_address(
    pointer: LLVMValue, layout: DataLayout, depth: int = 0
) -> tuple[GlobalVariable, int] | None:
    if depth >= 8:
        return None
    if isinstance(pointer, GlobalVariable):
        return pointer, 0
    if isinstance(
        pointer, (llvm_instructions.GetElementPtr, GetElementPtrConstantExpr)
    ):
        try:
            offset = decompose_gep(pointer, layout)
        except LayoutError:
            return None
        if offset.terms:
            return None
        base = _constant_global_address(pointer.operands[0], layout, depth + 1)
        return (base[0], base[1] + offset.constant) if base is not None else None
    if isinstance(pointer, (llvm_instructions.PtrAdd, PtrAddConstantExpr)):
        offset = pointer.operands[1]
        if not isinstance(offset, ConstantInt) or not isinstance(
            offset.type, IntegerType
        ):
            return None
        base = _constant_global_address(pointer.operands[0], layout, depth + 1)
        if base is None:
            return None
        index_bits = layout.index_size_bits(0)
        return base[0], base[1] + signed_index(
            offset.value, min(offset.type.bits, index_bits)
        )
    if isinstance(pointer, llvm_instructions.BitCast):
        return _constant_global_address(pointer.operands[0], layout, depth + 1)
    if (
        isinstance(pointer, ConstantExpr)
        and pointer.opcode is ConstantExprOpcode.BITCAST
    ):
        return _constant_global_address(pointer.operands[0], layout, depth + 1)
    return None


def _constant_global_load(instruction: Instruction, layout: DataLayout) -> bool:
    if not is_parallel_load(instruction):
        return False
    assert isinstance(instruction, Load)
    address = _constant_global_address(instruction.operands[Load.OP_ptr], layout)
    if address is None:
        return False
    global_value, offset = address
    if (
        not global_value.constant
        or not global_value.has_local_linkage()
        or global_value.initializer is None
        or global_value.externally_initialized
        or global_value.thread_local_mode is not None
    ):
        return False
    try:
        size = layout.store_size(instruction.type)
        available = layout.alloc_size(global_value.value_type)
        required_align = instruction.align or layout.abi_alignment(instruction.type)
        base_align = global_value.alignment or layout.abi_alignment(
            global_value.value_type
        )
    except LayoutError:
        return False
    return (
        offset >= 0
        and offset + size <= available
        and base_align >= required_align
        and offset % required_align == 0
    )


def _attribute_names(
    attributes: tuple[Attribute, ...], groups: list[AttributeGroup]
) -> set[tuple[str, object]]:
    return {
        (attribute.name, attribute.argument)
        for attribute in (
            *attributes,
            *(attribute for group in groups for attribute in group.attributes),
        )
        if not attribute.is_string
    }


def _state_free_call(instruction: Instruction) -> bool:
    if not isinstance(instruction, llvm_instructions.Call) or instruction.bundles:
        return False
    target = instruction.operands[CallBase.OP_target]
    if not isinstance(target, Function):
        return False
    attrs = _attribute_names(target.attributes, target.attribute_groups)
    attrs |= _attribute_names(instruction.attributes, instruction.attribute_groups)
    return (
        ("speculatable", None) in attrs
        and ("willreturn", None) in attrs
        and ("nounwind", None) in attrs
        and (("memory", "none") in attrs or ("readnone", None) in attrs)
    )


def _parallel_read_call(instruction: Instruction) -> bool:
    if not isinstance(instruction, llvm_instructions.Call) or instruction.bundles:
        return False
    target = instruction.operands[CallBase.OP_target]
    if not isinstance(target, Function):
        return False
    attrs = _attribute_names(target.attributes, target.attribute_groups)
    attrs |= _attribute_names(instruction.attributes, instruction.attribute_groups)
    return (
        ("speculatable", None) in attrs
        and ("willreturn", None) in attrs
        and ("nounwind", None) in attrs
        and ("nosync", None) in attrs
        and (("memory", "read") in attrs or ("readonly", None) in attrs)
    )


def _validate_lifetime_intrinsic(instruction: Instruction) -> None:
    if not isinstance(instruction, CallBase):
        return
    target = instruction.operands[CallBase.OP_target]
    if not isinstance(target, Function):
        return
    name = target.name
    stems = ("llvm.lifetime.start", "llvm.lifetime.end")
    if not name.startswith(stems):
        return
    arguments = instruction.arguments
    if (
        instruction.type is not typ_void
        or instruction.function_type.variable_arguments
        or len(arguments) not in (1, 2)
    ):
        raise ValueError(f"Invalid lifetime intrinsic {name}")
    pointer_type = arguments[-1].type
    if not isinstance(pointer_type, PointerType):
        raise ValueError(f"Invalid lifetime pointer in {name}")
    if name not in stems and name not in (
        f"{stem}.p{pointer_type.address_space_id}" for stem in stems
    ):
        raise ValueError(f"Invalid lifetime intrinsic {name}")
    if len(arguments) == 2:
        # The older signature carries an immediate i64 byte count.
        size = arguments[0]
        if not isinstance(size, ConstantInt) or size.type != IntegerType(64):
            raise ValueError(f"Invalid lifetime size in {name}")


def _no_code_intrinsic(instruction: Instruction) -> bool:
    if (
        not isinstance(instruction, llvm_instructions.Call)
        or instruction.type is not typ_void
        or instruction.bundles
    ):
        return False
    target = instruction.operands[CallBase.OP_target]
    if not isinstance(target, Function):
        return False
    name = target.name
    return name in (
        "llvm.assume",
        "llvm.lifetime.start",
        "llvm.lifetime.end",
    ) or name.startswith(("llvm.dbg.", "llvm.lifetime.start.p", "llvm.lifetime.end.p"))


def _fixed_entry_alloca(instruction: Instruction, entry: BasicBlock) -> bool:
    if (
        not isinstance(instruction, Alloca)
        or instruction.parent is not entry
        or instruction.inalloca
        or instruction.swifterror
        or not isinstance(instruction.type, PointerType)
        or instruction.type.address_space_id != 0
    ):
        return False
    count = instruction.operands[Alloca.OP_num_elements]
    return isinstance(count, ConstantInt) and count.value >= 0


def _safe_division(instruction: Instruction) -> bool:
    if not isinstance(
        instruction,
        (
            llvm_instructions.UDiv,
            llvm_instructions.URem,
            llvm_instructions.SDiv,
            llvm_instructions.SRem,
        ),
    ) or not isinstance(instruction.type, IntegerType):
        return False
    divisor = instruction.operands[llvm_instructions.BinOp.OP_rhs]
    width = instruction.type.bits
    if isinstance(divisor, ConstantInt):
        bits = divisor.value & ((1 << width) - 1)
        if bits == 0:
            return False
        if isinstance(instruction, (llvm_instructions.UDiv, llvm_instructions.URem)):
            return True
        if bits != (1 << width) - 1:
            return True
        dividend = instruction.operands[llvm_instructions.BinOp.OP_lhs]
        return isinstance(dividend, ConstantInt) and (
            dividend.value & ((1 << width) - 1)
        ) != 1 << (width - 1)
    # An OR with a nonzero constant bit mask cannot produce zero, regardless
    # of the other input. Keep signed division ordered: it could still see -1.
    if isinstance(
        instruction, (llvm_instructions.UDiv, llvm_instructions.URem)
    ) and isinstance(divisor, llvm_instructions.Or):
        return any(
            isinstance(operand, ConstantInt) and operand.value != 0
            for operand in divisor.operands
        )
    return False


@dataclass(slots=True)
class _Transfer:
    llvm_function: Function
    function: MIFunction
    blocks: dict[BasicBlock, Block]
    values: dict[LLVMValue, Value]
    operations: dict[Instruction, Operation]
    state_out: dict[BasicBlock, Value]
    plan: StatePlan
    joins: dict[StateJoinRef, Value]
    arbitrary_state: Value | None

    def state(self, reference: StateRef) -> Value:
        if isinstance(reference, BasicBlock):
            return self.blocks[reference].arguments[0]
        if isinstance(reference, StateJoinRef):
            known = self.joins.get(reference)
            if known is None:
                known = join_states(
                    self.blocks[reference.block],
                    (self.state(item) for item in reference.inputs),
                )
                self.joins[reference] = known
            return known
        return self.operations[reference].results[-1]

    def value(self, source: LLVMValue) -> Value:
        known = self.values.get(source)
        if known is not None:
            return known
        if isinstance(source, BasicBlock):
            raise ValueError("block labels are CFG edges, not SSA values")
        if not isinstance(source, (Constant, InlineAsm, MetadataAsValue)):
            raise ValueError(f"No MIR value for {type(source).__name__}")
        entry = self.function.entry()
        operation = Operation(
            _operation_name(source),
            entry,
            None if isinstance(source, UndefValue) else LLVMSource(source),
        )
        entry.operations.insert(0, operation)
        result = operation.add_result(LLVMValueType(source.type))
        self.values[source] = result
        if source.name:
            set_value_name(result, source.name)
        if not isinstance(source, Constant):
            for operand in getattr(source, "operands", ()):
                if not isinstance(operand, BasicBlock):
                    operation.add_operand(self.value(operand))
        return result


def _phi_input(phi: Phi, source: BasicBlock, occurrence: int) -> LLVMValue:
    matches = [
        phi.operands[index]
        for index in range(0, len(phi.operands), 2)
        if phi.operands[index + 1] is source
    ]
    if len(matches) == 1:
        return matches[0]
    if occurrence >= len(matches):
        # Some parsed test inputs contain a dead, malformed phi with no input
        # on a real predecessor.  An unspecified incoming value is undefined.
        if phi.uses:
            raise ValueError("Missing incoming value for live phi")
        return UndefValue(type=phi.type)
    return matches[occurrence]


def llvm2mir(
    llvm_function: Function,
    *,
    parallel_loads: bool = True,
    constant_load_state: bool = True,
    pure_call_state: bool = True,
    safe_div_state: bool = True,
    fixed_alloca_state: bool = True,
    no_code_intrinsic_state: bool = True,
    parallel_read_calls: bool = True,
) -> MIFunction:
    """Copy a defined LLVM function into unscheduled MIR with planned state."""
    if not llvm_function.basic_blocks:
        raise ValueError("Cannot transfer a function declaration")
    for block in llvm_function.basic_blocks:
        for instruction in block:
            _validate_lifetime_intrinsic(instruction)
    layout = (
        llvm_function.parent.get_data_layout() if constant_load_state else DataLayout()
    )
    plan = compute_state_plan(
        llvm_function,
        parallel_loads=parallel_loads,
        independent=lambda instruction: (
            (constant_load_state and _constant_global_load(instruction, layout))
            or (pure_call_state and _state_free_call(instruction))
            or (safe_div_state and _safe_division(instruction))
        ),
        transparent=lambda instruction: (
            (
                fixed_alloca_state
                and _fixed_entry_alloca(instruction, llvm_function.basic_blocks[0])
            )
            or (no_code_intrinsic_state and _no_code_intrinsic(instruction))
        ),
        parallel_read=lambda instruction: (
            parallel_read_calls and _parallel_read_call(instruction)
        ),
        extra_ordered=lambda instruction: isinstance(instruction, Alloca),
    )
    function = MIFunction(None)
    function.name = llvm_function.name
    blocks: dict[BasicBlock, Block] = {}
    for index, source in enumerate(llvm_function.basic_blocks):
        block = Block(parent=function)
        block.name = source.name or ("entry" if index == 0 else f"bb{index}")
        function.blocks.append(block)
        blocks[source] = block
    exit_block = Block(parent=function)
    exit_block.name = (
        "exit" if all(b.name != "exit" for b in blocks.values()) else "abi_exit"
    )
    function.blocks.append(exit_block)

    values: dict[LLVMValue, Value] = {}
    operations: dict[Instruction, Operation] = {}
    transfer = _Transfer(
        llvm_function, function, blocks, values, operations, {}, plan, {}, None
    )
    for source in llvm_function.basic_blocks:
        block = blocks[source]
        state = block.add_argument(type_state)
        if source is llvm_function.basic_blocks[0]:
            set_value_name(state, "state")
        for instruction in source:
            if not isinstance(instruction, Phi):
                continue
            argument = block.add_argument(LLVMValueType(instruction.type))
            values[instruction] = argument
            if instruction.name:
                set_value_name(argument, instruction.name)
    entry = function.entry()
    for source in llvm_function.arguments:
        argument = entry.add_argument(LLVMValueType(source.type))
        values[source] = argument
        if any(a.name == "noundef" and not a.is_string for a in source.attributes):
            function.defined_values.add(argument)
        if source.name:
            set_value_name(argument, source.name)
    exit_block.add_argument(type_state)
    function_type = llvm_function.value_type
    assert isinstance(function_type, FunctionType)
    if function_type.return_type is not typ_void:
        exit_block.add_argument(LLVMValueType(function_type.return_type))

    if plan.independent:
        arbitrary = Operation(ARBITRARY, entry, ArbitraryProperties())
        entry.operations.append(arbitrary)
        transfer.arbitrary_state = arbitrary.add_result(type_state)

    # Make all definitions first so forward references and loops can be wired.
    for source in llvm_function.basic_blocks:
        block = blocks[source]
        for instruction in source:
            if isinstance(instruction, Phi):
                continue
            operation = Operation(
                _operation_name(instruction), block, LLVMSource(instruction)
            )
            block.operations.append(operation)
            operations[instruction] = operation
            if instruction.type is not typ_void:
                result = operation.add_result(LLVMValueType(instruction.type))
                values[instruction] = result
                if instruction.name:
                    set_value_name(result, instruction.name)
            if (
                _effectful(instruction)
                and instruction not in plan.transparent
                and not (
                    instruction in plan.independent and _safe_division(instruction)
                )
            ):
                operation.add_result(type_state)

    # Copy data dependencies, then resolve planned state references. The list
    # order is only storage order: SCHEDULED is deliberately absent.
    for source in llvm_function.basic_blocks:
        for instruction in source:
            if isinstance(instruction, Phi):
                continue
            operation = operations[instruction]
            # Returns carry their data on the ABI exit edge only.
            for operand in (
                () if isinstance(instruction, Return) else instruction.operands
            ):
                if not isinstance(operand, BasicBlock):
                    operation.add_operand(transfer.value(operand))
            if _effectful(instruction) and instruction not in plan.transparent:
                if instruction in plan.independent:
                    assert transfer.arbitrary_state is not None
                    operation.add_operand(transfer.arbitrary_state)
                else:
                    operation.add_operand(transfer.state(plan.inputs[instruction]))
            elif (
                instruction.is_terminator
                and not any(
                    isinstance(operand, BasicBlock) for operand in instruction.operands
                )
                and not isinstance(instruction, Return)
            ):
                # Edge-less exits must keep all preceding effects live.
                operation.add_operand(transfer.state(plan.inputs[instruction]))
        terminator = source.terminator()
        transfer.state_out[source] = (
            operations[terminator].results[-1]
            if _effectful(terminator)
            else transfer.state(plan.ends[source])
        )

    for source in llvm_function.basic_blocks:
        block = blocks[source]
        terminator = source.terminator()
        destinations = [
            operand
            for operand in terminator.operands
            if isinstance(operand, BasicBlock)
        ]
        if isinstance(terminator, Return):
            values_on_edge = [transfer.state_out[source]]
            if terminator.operands:
                values_on_edge.append(transfer.value(terminator.operands[0]))
            block.add_successor(exit_block, values_on_edge)
        occurrences: dict[BasicBlock, int] = {}
        for destination in destinations:
            occurrence = occurrences.get(destination, 0)
            occurrences[destination] = occurrence + 1
            edge_values = [transfer.state_out[source]]
            for phi in destination:
                if isinstance(phi, Phi):
                    edge_values.append(
                        transfer.value(_phi_input(phi, source, occurrence))
                    )
            block.add_successor(blocks[destination], edge_values)
    return function


def print_type(out: PrintContext, value_type: Type) -> None:
    if isinstance(value_type, LLVMValueType):
        formatted = StringIO()
        llvm_print_type(llvm_print_context(formatted), value_type.llvm_type)
        out.write(f":{formatted.getvalue()}")
    elif isinstance(value_type, LegalizedScalarType):
        out.write(f":i{value_type.carrier_bits}")
        source_type = value_type.source_type
        if not (
            isinstance(source_type, IntegerType)
            and source_type.bits == value_type.carrier_bits
        ):
            formatted = StringIO()
            llvm_print_type(llvm_print_context(formatted), source_type)
            out.write(f"<{formatted.getvalue()}>")
    else:
        mir_print_type(out, value_type)
    if isinstance(value_type, (LLVMValueType, LegalizedScalarType)):
        details = []
        if (constraint := value_type.register_constraint) is not None:
            details.append(f"%{constraint.register.name}")
        if (extension := value_type.abi_extension) is not None:
            details.append(f"{extension.kind.value}ext={extension.extent_bits}")
        if details:
            out.write(f"[{','.join(details)}]")


def print_attributes(out: PrintContext, operation: Operation) -> None:
    source = operation.properties
    if isinstance(source, ops.FloatConstant):
        out.write(f" [bits=0x{source.bits:x}]")
        return
    if isinstance(source, ops.IntConstant):
        out.write(f" [{source.value}]")
        return
    if isinstance(source, GeneratedSource):
        details = []
        if source.operation_bits is not None:
            details.append(f"op{source.operation_bits}")
        if source.memory_bits is not None:
            details.append(f"mem{source.memory_bits}")
        if source.predicate is not None:
            details.append(source.predicate.name.lower())
        details.extend(
            keyword for flag, keyword in FLAG_KEYWORDS.items() if source.flags & flag
        )
        if details:
            out.write(f" [{' '.join(details)}]")
        return
    if not isinstance(source, LLVMSource):
        return
    value = source.value
    if isinstance(value, GlobalValue):
        out.write(f" [@{value.name}]")
    elif isinstance(value, (Constant, InlineAsm)):
        out.write(f" [{value!s}]")
    elif isinstance(value, Instruction):
        details = []
        if isinstance(value, ComparisonOp):
            details.append(value.pred.name.lower())
        details.extend(
            keyword for flag, keyword in FLAG_KEYWORDS.items() if value.flags & flag
        )
        if details:
            out.write(f" [{' '.join(details)}]")


def print_context(out: TextIO) -> PrintContext:
    context = mir_print_context(out)
    context.print_type = print_type
    context.print_attributes = print_attributes
    return context
