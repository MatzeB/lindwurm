"""Select `invoke`, `landingpad` and `resume` for x86/isel.py, and the struct
values they pass around.

An invoke becomes the call as terminator with the INVOKE shape
(`x86/invoke.py`): `outs[0]` goes to the normal destination, `outs[1]` to a
landing-pad block of its own. The unwinder lands there with the exception
pointer in RAX and the selector in RDX: the block's arguments with those fixed
registers, fed by IMPLICIT_DEFs on the edge, which transfer nothing. The block
jumps on to the IR's landing block, which may be shared by several invokes,
with the two values and the phi inputs for the invoke's edge. Each invoke
having its own landing pad also gives each call-site entry of the exception
table its own label, and keeps the unwind edge from being critical.

The invoke's result exists only on the normal edge. Where the normal
destination has no other predecessor, the result goes through an argument of
it with the same fixed register, which the allocator can spill like any
argument; a result defined by the last operation of a block could not be.
Otherwise the result can only feed phis for this edge, and critical edge
splitting gives the edge a block of its own.

A struct value selects to one value per member (`ISelContext.aggregate_parts`):
the landing pad's `{ptr, i32}`, phis of it, and what `insertvalue` builds;
`extractvalue` picks a member. `resume` calls `_Unwind_Resume` with the
exception pointer and does not return.

Nothing here emits unwind information yet; see TODO.md.
"""

from __future__ import annotations

from ir.ir import Block, Value
from isel.isel import (
    ISelContext,
    isel_block,
    isel_map_value,
    isel_temporary_block,
    isel_unique_name,
    new_mi_operation,
)
from llvm_ir.basic_block import BasicBlock as LLVMBlock
from llvm_ir.constants import UndefValue as LLVMUndefValue
from llvm_ir.function import Function as LLVMFunction
from llvm_ir.instructions import Call as LLVMCall
from llvm_ir.instructions import ExtractValue as LLVMExtractValue
from llvm_ir.instructions import InsertValue as LLVMInsertValue
from llvm_ir.instructions import Invoke as LLVMInvoke
from llvm_ir.instructions import LandingPad as LLVMLandingPad
from llvm_ir.instructions import Phi as LLVMPhi
from llvm_ir.instructions import Resume as LLVMResume
from llvm_ir.linkage import Linkage
from llvm_ir.types import FunctionType, PointerType, StructType, typ_void
from llvm_ir.types import Type as LLVMType
from llvm_ir.values import Value as LLVMValue
from mir.implicit_def import IMPLICIT_DEF, ImplicitDefProperties
from mir.mifunction import set_landing_pad
from mir.mioperation import FixedRegisterResult, RegisterClassResult
from mir.mistate import type_state

from . import isel
from .gen import instructions as insn
from .gen.registers import CLS_GR64, R_RAX, R_RDX


def struct_members(llvm_type: LLVMType) -> tuple[LLVMType, ...] | None:
    """The member types of a struct that selects to one value per member."""
    if not isinstance(llvm_type, StructType):
        return None
    return llvm_type.contained_types


def _implicit_def(ctx: ISelContext, llvm_type: LLVMType) -> Value:
    register_class = isel._register_class_for_type(llvm_type)
    operation = new_mi_operation(
        IMPLICIT_DEF, ctx.entry, ImplicitDefProperties(register_class)
    )
    return isel.add_reg_res_direct(operation, RegisterClassResult(register_class))


def aggregate_parts(ctx: ISelContext, llvm_value: LLVMValue) -> tuple[Value, ...]:
    """The values the members of the struct `llvm_value` select to."""
    known = ctx.aggregate_parts.get(llvm_value)
    if known is not None:
        return known
    members = struct_members(llvm_value.type)
    if members is None:
        raise Exception(f"Not a struct of scalars: {llvm_value.type}")
    if isinstance(llvm_value, LLVMLandingPad):
        parent = llvm_value.parent
        assert parent is not None
        parts = landing_block_arguments(ctx, parent)
    elif isinstance(llvm_value, LLVMPhi):
        parent = llvm_value.parent
        assert parent is not None
        isel._add_block_arguments(ctx, parent)
        parts = ctx.aggregate_parts[llvm_value]
    elif isinstance(llvm_value, LLVMUndefValue):
        parts = tuple(_implicit_def(ctx, member) for member in members)
    elif isinstance(llvm_value, LLVMInsertValue):
        aggregate, member = llvm_value.operands
        (index,) = llvm_value.indices
        replaced = list(aggregate_parts(ctx, aggregate))
        value = isel._isel_value_now(ctx, member)
        assert value is not None
        replaced[index] = value
        parts = tuple(replaced)
    else:
        raise Exception(f"No ISEL pattern for struct value {type(llvm_value).__name__}")
    ctx.aggregate_parts[llvm_value] = parts
    return parts


def extract_value(ctx: ISelContext, llvm_value: LLVMExtractValue) -> Value:
    (aggregate,) = llvm_value.operands
    if len(llvm_value.indices) != 1:
        raise Exception("extractvalue of a nested struct")
    return aggregate_parts(ctx, aggregate)[llvm_value.indices[0]]


def phi_block_arguments(
    ctx: ISelContext, block: Block, llvm_phi: LLVMPhi
) -> list[Value]:
    """The block arguments a phi selects to: one per member of a struct."""
    members = struct_members(llvm_phi.type)
    if members is None:
        register_class = isel._register_class_for_type(llvm_phi.type)
        argument = block.add_argument(RegisterClassResult(register_class))
        isel_map_value(ctx, llvm_phi, argument)
        return [argument]
    parts = tuple(
        block.add_argument(RegisterClassResult(isel._register_class_for_type(member)))
        for member in members
    )
    ctx.aggregate_parts[llvm_phi] = parts
    return list(parts)


def edge_values(
    ctx: ISelContext, llvm_block: LLVMBlock, llvm_dest: LLVMBlock
) -> list[LLVMValue | Value]:
    """What the edge from `llvm_block` passes to the phis of `llvm_dest`, a
    struct member by member."""
    values: list[LLVMValue | Value] = []
    for phi in llvm_dest.instructions:
        if not isinstance(phi, LLVMPhi):
            break
        value = phi.get_operand_for(llvm_block)
        if struct_members(phi.type) is None:
            values.append(value)
        else:
            values.extend(aggregate_parts(ctx, value))
    return values


def landing_block_arguments(
    ctx: ISelContext, llvm_block: LLVMBlock
) -> tuple[Value, ...]:
    """The arguments of the IR's landing block that stand for its landingpad
    value, behind those of its phis: the exception pointer and the selector,
    passed on by the landing pads of the invokes that unwind to it."""
    landing_pad = next(
        instruction
        for instruction in llvm_block.instructions
        if not isinstance(instruction, LLVMPhi)
    )
    if not isinstance(landing_pad, LLVMLandingPad):
        raise Exception("An unwind destination starts with a landingpad")
    known = ctx.aggregate_parts.get(landing_pad)
    if known is not None:
        return known
    isel._add_block_arguments(ctx, llvm_block)
    block = isel_block(ctx, llvm_block)
    parts = (
        block.add_argument(RegisterClassResult(CLS_GR64)),
        block.add_argument(RegisterClassResult(CLS_GR64)),
    )
    ctx.aggregate_parts[landing_pad] = parts
    return parts


def select_invoke(ctx: ISelContext, llvm_invoke: LLVMInvoke) -> Value:
    """The call as terminator, its normal edge and its landing pad."""
    known = ctx.state_map.get(llvm_invoke)
    if known is not None:
        assert isinstance(known, Value)
        return known
    llvm_block = llvm_invoke.parent
    assert llvm_block is not None
    block = isel_block(ctx, llvm_block)
    normal = llvm_invoke.normal_destination
    unwind = llvm_invoke.unwind_destination
    assert isinstance(normal, LLVMBlock) and isinstance(unwind, LLVMBlock)

    state, result = isel._isel_call(ctx, llvm_invoke, invoke=True)
    assert isinstance(state, Value)

    # The normal edge, with the result where the destination can have it.
    values: list[LLVMValue | Value] = []
    for value in edge_values(ctx, llvm_block, normal):
        if value is llvm_invoke:
            assert result is not None
            value = result
        values.append(value)
    if result is not None:
        predecessors = (
            normal.predecessors()
            if ctx.predecessor_map is None
            else ctx.predecessor_map[normal]
        )
        if len(set(predecessors)) == 1:
            isel._add_block_arguments(ctx, normal)
            result_type = result.type
            assert isinstance(result_type, FixedRegisterResult)
            argument = isel_block(ctx, normal).add_argument(
                FixedRegisterResult(result_type.register)
            )
            isel_map_value(ctx, llvm_invoke, argument)
            values.append(result)
        else:
            isel_map_value(ctx, llvm_invoke, result)
    isel._isel_jumptarget(ctx, llvm_block, normal, state=state, values=tuple(values))

    # The landing pad: the unwinder sets RAX and RDX, then on to the IR's block.
    pad = Block(parent=ctx.function)
    pad.name = isel_unique_name(ctx, prefix=f"{unwind.name or ''}.pad")
    ctx.function.blocks.insert(-1, pad)
    set_landing_pad(pad)
    pad_state = pad.add_argument(type_state)
    exception = pad.add_argument(FixedRegisterResult(R_RAX))
    selector = pad.add_argument(FixedRegisterResult(R_RDX))
    edge = block.add_successor(pad)
    edge.add_operand(state)
    for _register in (R_RAX, R_RDX):
        edge.add_operand(_implicit_def(ctx, PointerType(0)))
    landing_block_arguments(ctx, unwind)
    values = [*edge_values(ctx, llvm_block, unwind), exception, selector]
    isel._isel_jumptarget(
        ctx, llvm_block, unwind, source=pad, state=pad_state, values=tuple(values)
    )
    new_mi_operation(insn.I_JMP_1, pad)
    return state


def select_resume(ctx: ISelContext, llvm_resume: LLVMResume) -> Value:
    """`_Unwind_Resume(exception)`, which does not return."""
    (aggregate,) = llvm_resume.operands
    block = isel_temporary_block(ctx, llvm_resume)
    exception = LLVMExtractValue(PointerType(0), block, aggregate, (0,))
    block.append(exception)
    function_type = FunctionType(typ_void, (PointerType(0),), False)
    function = LLVMFunction(
        type=PointerType(0),
        name="_Unwind_Resume",
        linkage=Linkage.EXTERNAL,
        value_type=function_type,
    )
    call = LLVMCall(block, function_type, function, (exception,), False)
    block.append(call)
    state, _result = isel._isel_call(ctx, call, state_anchor=llvm_resume)
    assert isinstance(state, Value)
    llvm_block = llvm_resume.parent
    assert llvm_block is not None
    operation = new_mi_operation(insn.I_TRAP, isel_block(ctx, llvm_block))
    isel.add_state_op(operation, insn.I_TRAP.OP_state, state)
    return isel.add_state_res(operation, insn.I_TRAP.RES_state)
