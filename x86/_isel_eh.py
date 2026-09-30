"""Select `invoke`, `landingpad` and `resume` for x86/isel.py, and the struct
values they pass around.

An invoke becomes the call as terminator with the INVOKE shape
(`I_CALL64pcrel32_INVOKE` and friends, which the instruction generator copies
from the calls): `outs[0]` goes to the normal destination, `outs[1]` to a
landing-pad block of its own. The unwinder lands there with the exception
pointer in RAX and the selector in RDX: the block's arguments with those fixed
registers, fed by ARBITRARY values on the edge, which transfer nothing. The block
jumps on to the IR's landing block, which may be shared by several invokes,
with the two values and the phi inputs for the invoke's edge. Each invoke
having its own landing pad also gives each call-site entry of the exception
table its own label, and keeps the unwind edge from being critical.

The invoke's result exists only on the normal edge. Where the normal
destination has no other predecessor, the result goes through an argument of
it with the same fixed register. Otherwise critical edge splitting gives the
edge a block of its own, and the result serves every use the normal edge
dominates, not only phis; the allocator puts its spill, which has no room
behind the call, at the top of that block.

A struct value selects to one value per member (`ISelContext.aggregate_parts`):
the landing pad's `{ptr, i32}`, phis of it, what `insertvalue` builds,
constant structs, and the results of calls and invokes that return one in
several registers (`x86/cconv.py`); `extractvalue` picks a member. `resume`
calls `_Unwind_Resume` with the exception pointer and does not return.

Nothing here emits unwind information yet; see TODO.md.
"""

from __future__ import annotations

from ir.ir import Block, BlockArgument, Operation, Value
from isel import generic as g
from isel import generic_ops
from isel.isel import isel_block, isel_map_value, isel_temporary_block, isel_unique_name
from isel.legalize import legalize_type
from llvm_ir.constants import Constant as LLVMConstant
from llvm_ir.constants import ConstantAggregateZero as LLVMConstantAggregateZero
from llvm_ir.constants import ConstantFP as LLVMConstantFP
from llvm_ir.constants import ConstantInt as LLVMConstantInt
from llvm_ir.constants import ConstantPointerNull as LLVMConstantPointerNull
from llvm_ir.constants import ConstantStruct as LLVMConstantStruct
from llvm_ir.function import Function as LLVMFunction
from llvm_ir.instructions import TailCallKind
from llvm_ir.linkage import Linkage
from llvm_ir.types import FunctionType, IntegerType, PointerType, StructType, typ_void
from llvm_ir.types import Type as LLVMType
from mir.mifunction import set_landing_pad
from mir.mioperation import FixedRegisterResult, RegisterClassResult, new_mi_operation
from mir.mistate import type_state

from . import isel
from .gen import instructions as insn
from .gen.registers import CLS_GR64, R_RAX, R_RDX
from .isel_context import X86ISel
from .legalize import X86_SCALAR_LEGALIZATION
from .operands import add_state_op, add_state_res


def struct_members(source_type: LLVMType) -> tuple[LLVMType, ...] | None:
    """The member types of a struct that selects to one value per member."""
    if not isinstance(source_type, StructType):
        return None
    return source_type.contained_types


def _undef_value(ctx: X86ISel, source_type: LLVMType) -> Value:
    typ = legalize_type(source_type, X86_SCALAR_LEGALIZATION, ctx.data_layout)
    return isel.isel_undef_value(ctx, isel._register_class_for_type(typ))


def _constant_members(
    constant: LLVMConstantStruct | LLVMConstantAggregateZero,
    members: tuple[LLVMType, ...],
) -> list[LLVMConstant]:
    """The members of a constant struct, those of `zeroinitializer` zeros."""
    if isinstance(constant, LLVMConstantStruct):
        elements: list[LLVMConstant] = []
        for element in constant.operands:
            assert isinstance(element, LLVMConstant)
            elements.append(element)
        return elements
    zeros: list[LLVMConstant] = []
    for member in members:
        if isinstance(member, IntegerType):
            zeros.append(LLVMConstantInt(type=member, value=0))
        elif isinstance(member, PointerType):
            zeros.append(LLVMConstantPointerNull(type=member))
        else:
            zeros.append(LLVMConstantFP(type=member, bits=0))
    return zeros


def _constant_part(ctx: X86ISel, constant: LLVMConstant) -> Value:
    value = isel._isel_value_now(ctx, constant)
    if value is None:
        raise Exception(f"Cannot select the struct member {constant}")
    return value


def aggregate_parts(ctx: X86ISel, source_value: Value) -> tuple[Value, ...]:
    """The values the members of the struct `llvm_value` select to."""
    known = ctx.aggregate_parts.get(source_value)
    if known is not None:
        return known
    members = struct_members(g.value_type(source_value))
    if members is None:
        raise Exception(f"Not a struct of scalars: {g.value_type(source_value)}")
    if g.matches(source_value, generic_ops.I_LandingPad):
        parent = g.value_block(source_value)
        assert parent is not None
        parts = landing_block_arguments(ctx, parent)
    elif isinstance(source_value, BlockArgument):
        parent = g.value_block(source_value)
        assert parent is not None
        isel._add_block_arguments(ctx, parent)
        parts = ctx.aggregate_parts[source_value]
    elif g.is_undef_or_poison(source_value):
        parts = tuple(_undef_value(ctx, member) for member in members)
    elif g.matches(source_value, generic_ops.I_Call):
        # An intrinsic returning a struct, such as `umul.with.overflow`.
        isel._isel_call(ctx, g.operation(source_value))
        parts = ctx.aggregate_parts[source_value]
    elif g.matches(source_value, generic_ops.I_Invoke):
        select_invoke(ctx, g.operation(source_value))
        parts = ctx.aggregate_parts[source_value]
    elif isinstance(
        constant := g.payload(source_value),
        (LLVMConstantStruct, LLVMConstantAggregateZero),
    ):
        parts = tuple(
            _constant_part(ctx, part) for part in _constant_members(constant, members)
        )
    elif g.matches(source_value, generic_ops.I_InsertValue):
        aggregate, member = g.data_inputs(source_value)
        (index,) = g.attr(source_value, "indices")
        replaced = list(aggregate_parts(ctx, aggregate))
        value = isel._isel_value_now(ctx, member)
        assert value is not None
        replaced[index] = value
        parts = tuple(replaced)
    else:
        raise Exception(
            f"No ISEL pattern for struct value {type(source_value).__name__}"
        )
    ctx.aggregate_parts[source_value] = parts
    return parts


def extract_value(ctx: X86ISel, source_value: Operation) -> Value:
    (aggregate,) = g.data_inputs(source_value)
    if len(g.attr(source_value, "indices")) != 1:
        raise Exception("extractvalue of a nested struct")
    return aggregate_parts(ctx, aggregate)[g.attr(source_value, "indices")[0]]


def parameter_block_arguments(
    ctx: X86ISel, block: Block, llvm_phi: BlockArgument
) -> list[Value]:
    """The block arguments a phi selects to: one per member of a struct."""
    members = struct_members(g.value_type(llvm_phi))
    if members is None:
        register_class = isel._register_class_for_type(llvm_phi.type)
        argument = block.add_argument(RegisterClassResult(register_class))
        isel_map_value(ctx, llvm_phi, argument)
        return [argument]
    parts = tuple(
        block.add_argument(
            RegisterClassResult(
                isel._register_class_for_type(
                    legalize_type(member, X86_SCALAR_LEGALIZATION, ctx.data_layout)
                )
            )
        )
        for member in members
    )
    ctx.aggregate_parts[g.result_value(llvm_phi)] = parts
    return list(parts)


def edge_values(ctx: X86ISel, source_block: Block, source_dest: Block) -> list[Value]:
    """What the edge from `llvm_block` passes to the phis of `llvm_dest`, a
    struct member by member."""
    values: list[Value] = []
    for phi in source_dest.arguments[1:]:
        value = g.incoming_value(phi, source_block)
        if struct_members(g.value_type(phi)) is None:
            values.append(value)
        else:
            values.extend(aggregate_parts(ctx, value))
    return values


def landing_block_arguments(ctx: X86ISel, source_block: Block) -> tuple[Value, ...]:
    """The arguments of the IR's landing block that stand for its landingpad
    value, behind those of its phis: the exception pointer and the selector,
    passed on by the landing pads of the invokes that unwind to it."""
    landing_pad = next(
        instruction
        for instruction in source_block.operations
        if not isinstance(instruction, BlockArgument)
    )
    if not g.matches(landing_pad, generic_ops.I_LandingPad):
        raise Exception("An unwind destination starts with a landingpad")
    known = ctx.aggregate_parts.get(g.result_value(landing_pad))
    if known is not None:
        return known
    isel._add_block_arguments(ctx, source_block)
    block = isel_block(ctx, source_block)
    parts = (
        block.add_argument(RegisterClassResult(CLS_GR64)),
        block.add_argument(RegisterClassResult(CLS_GR64)),
    )
    ctx.aggregate_parts[g.result_value(landing_pad)] = parts
    return parts


def select_invoke(ctx: X86ISel, llvm_invoke: Operation) -> Value:
    """The call as terminator, its normal edge and its landing pad."""
    known = ctx.state_map.get(g.operation(llvm_invoke))
    if known is not None:
        assert isinstance(known, Value)
        return known
    source_block = g.value_block(llvm_invoke)
    assert source_block is not None
    block = isel_block(ctx, source_block)
    normal = g.value_block(llvm_invoke).outs[0].dest
    unwind = g.value_block(llvm_invoke).outs[1].dest
    assert isinstance(normal, Block) and isinstance(unwind, Block)

    state, result = isel._isel_call(ctx, llvm_invoke, invoke=True)
    assert isinstance(state, Value)
    # A struct result is one value per member, which `_isel_call` has put
    # into `aggregate_parts` already; they stand for it on the normal edge.
    struct = struct_members(g.value_type(llvm_invoke)) is not None
    results = (
        ctx.aggregate_parts[g.result_value(llvm_invoke)]
        if struct
        else ()
        if result is None
        else (result,)
    )

    # The normal edge, with the result where the destination can have it.
    values: list[Value] = []
    for value in edge_values(ctx, source_block, normal):
        if value is g.result_value(llvm_invoke):
            assert result is not None
            value = result
        values.append(value)
    if results:
        predecessors = (
            [edge.source for edge in normal.ins]
            if ctx.predecessor_map is None
            else ctx.predecessor_map[normal]
        )
        if len(set(predecessors)) == 1:
            isel._add_block_arguments(ctx, normal)
            arguments: list[Value] = []
            for part in results:
                part_type = part.type
                assert isinstance(part_type, FixedRegisterResult)
                arguments.append(
                    isel_block(ctx, normal).add_argument(
                        FixedRegisterResult(part_type.register)
                    )
                )
            values.extend(results)
            if struct:
                ctx.aggregate_parts[g.result_value(llvm_invoke)] = tuple(arguments)
            else:
                isel_map_value(ctx, llvm_invoke, arguments[0])
        elif result is not None:
            isel_map_value(ctx, llvm_invoke, result)
    isel._isel_jumptarget(ctx, source_block, normal, state=state, values=tuple(values))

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
        edge.add_operand(_undef_value(ctx, PointerType(0)))
    landing_block_arguments(ctx, unwind)
    values = [*edge_values(ctx, source_block, unwind), exception, selector]
    isel._isel_jumptarget(
        ctx, source_block, unwind, source=pad, state=pad_state, values=tuple(values)
    )
    new_mi_operation(insn.I_JMP_1, pad)
    return state


def select_resume(ctx: X86ISel, llvm_resume: Operation) -> Value:
    """`_Unwind_Resume(exception)`, which does not return."""
    (aggregate,) = g.data_inputs(llvm_resume)
    block = isel_temporary_block(ctx, llvm_resume)
    exception = g.emit(
        block, generic_ops.I_ExtractValue, PointerType(0), (aggregate,), indices=(0,)
    )

    function_type = FunctionType(typ_void, (PointerType(0),), False)
    function = LLVMFunction(
        type=PointerType(0),
        name="_Unwind_Resume",
        linkage=Linkage.EXTERNAL,
        value_type=function_type,
    )
    call = g.emit(
        block,
        generic_ops.I_Call,
        function_type.return_type,
        (
            function,
            *(exception,),
        ),
        function_type=function_type,
        num_arguments=len((exception,)),
        tail_kind=TailCallKind.TAIL if False else TailCallKind.NONE,
        argument_attributes=(),
        return_attributes=(),
        attributes=(),
        attribute_groups=(),
        calling_convention=0,
        bundles=[],
        forwards_variadic_arguments=False,
    )

    state, _result = isel._isel_call(ctx, call, state_anchor=llvm_resume)
    assert isinstance(state, Value)
    source_block = g.value_block(llvm_resume)
    assert source_block is not None
    operation = new_mi_operation(insn.I_TRAP, isel_block(ctx, source_block))
    add_state_op(operation, insn.I_TRAP.OP_state, state)
    return add_state_res(operation, insn.I_TRAP.RES_state)
