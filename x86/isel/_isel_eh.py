"""Select `invoke` and `landingpad` for x86/isel/__init__.py, and the struct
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
it with the same fixed register. The x86 edge-splitting pass gives every normal
invoke edge its own block before allocation, including single-predecessor
successors. Phi copies and result spills then have a place after the call's
clobbers. The result serves every use the normal edge dominates, not only phis.

A struct value selects to one value per member (`ISelContext.aggregate_parts`):
the landing pad's `{ptr, i32}`, phis of it, what `insertvalue` builds,
constant structs, and the results of calls and invokes that return one in
several registers (`x86/calling_convention.py`); `extractvalue` picks a member. `resume`
is lowered earlier to `_Unwind_Resume` and unreachable by lower_x86_mir.
The same mapping carries i128 values as low/high i64 words: explicit generic
integer joins/extracts, arguments, call results, returns and CFG edge values.

Nothing here emits unwind information yet; see TODO.md.
"""

from __future__ import annotations

from ir.ir import INVALID_BLOCK, Block, Operation, Value
from isel import generic_ops
from isel import matchers as g
from isel.isel import isel_block, isel_map_value
from isel.legalize import legalize_type
from llvm_ir.globals import GlobalValue
from llvm_ir.instructions import LandingPadClause as LLVMClause
from llvm_ir.types import ArrayType, IntegerType, PointerType, StructType
from llvm_ir.types import Type as LLVMType
from mir.exceptions import (
    ClauseKind,
    FunctionExceptions,
    LandingPadActions,
    LandingPadClause,
)
from mir.mifunction import (
    MIFunction,
    get_value_name,
    set_landing_pad,
    set_value_name,
)
from mir.mioperation import FixedRegisterResult, RegisterClassResult, new_mi_operation
from mir.mistate import type_state

from .. import isel
from ..gen import instructions as insn
from ..gen.registers import CLS_GR64, R_RAX, R_RDX, R_ST0, R_ST1
from . import _isel_atomics
from .isel_context import X86ISel
from .legalize import X86_SCALAR_LEGALIZATION
from .lower_generic import (
    clause_type_infos,
    exception_type_ids,
    landing_pad_clauses,
)


def scalar_parts(source_type: LLVMType) -> tuple[LLVMType, ...] | None:
    """Scalar types of a struct, array or i65..i128 value selected into multiple
    values."""
    if isinstance(source_type, IntegerType) and 64 < source_type.bits <= 128:
        return (IntegerType(64), IntegerType(64))
    if isinstance(source_type, ArrayType):
        return (source_type.element_type,) * source_type.num_elements
    if not isinstance(source_type, StructType):
        return None
    return source_type.contained_types


def _undef_value(ctx: X86ISel, source_type: LLVMType) -> Value:
    typ = legalize_type(source_type, X86_SCALAR_LEGALIZATION, ctx.data_layout)
    return isel.isel_undef_value(ctx, isel._register_class_for_type(typ))


def aggregate_parts(ctx: X86ISel, source_value: Value) -> tuple[Value, ...]:
    """Selected scalar members of a struct, or the low/high words of i65..i128."""
    known = ctx.aggregate_parts.get(source_value)
    if known is not None:
        return known
    members = scalar_parts(g.value_type(source_value))
    if members is None:
        raise Exception(f"Not a struct of scalars: {g.value_type(source_value)}")
    if g.matches(source_value, generic_ops.I_LandingPad):
        parent = g.value_block(source_value)
        assert parent is not INVALID_BLOCK
        parts = landing_block_arguments(ctx, parent)
    elif isinstance(source_value.owner, Block):
        parent = g.value_block(source_value)
        assert parent is not INVALID_BLOCK
        isel._add_block_arguments(ctx, parent)
        parts = ctx.aggregate_parts[source_value]
    elif g.is_undef_or_poison(source_value):
        parts = tuple(_undef_value(ctx, member) for member in members)
    elif g.matches(source_value, generic_ops.I_Call):
        # An intrinsic returning a struct, such as `umul.with.overflow`.
        isel._isel_call(ctx, g.operation(source_value))
        parts = ctx.aggregate_parts[source_value]
    elif g.matches(source_value, generic_ops.I_AtomicCmpXchg):
        _isel_atomics.select_cmpxchg(ctx, g.operation(source_value))
        parts = ctx.aggregate_parts[source_value]
    elif g.matches(source_value, generic_ops.I_Invoke):
        select_invoke(ctx, g.operation(source_value))
        parts = ctx.aggregate_parts[source_value]
    elif g.matches(source_value, generic_ops.I_JoinIntegers):
        selected = []
        for operand in g.data_inputs(g.operation(source_value)):
            value = isel._isel_value_now(ctx, operand)
            assert value is not None
            selected.append(value)
        parts = tuple(selected)
    elif g.matches(source_value, generic_ops.I_InsertValue):
        aggregate, member = g.data_inputs(g.operation(source_value))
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
    ctx: X86ISel, block: Block, llvm_phi: Value
) -> list[Value]:
    """The block arguments a phi selects to: one per scalar part."""
    members = scalar_parts(g.value_type(llvm_phi))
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
        if scalar_parts(g.value_type(phi)) is None:
            values.append(value)
        else:
            values.extend(aggregate_parts(ctx, value))
    return values


def landing_block_arguments(ctx: X86ISel, source_block: Block) -> tuple[Value, ...]:
    """The arguments of the IR's landing block that stand for its landingpad
    value, behind those of its phis: the exception pointer and the selector,
    passed on by the landing pads of the invokes that unwind to it."""
    landing_pad = source_block.operations[0]
    if landing_pad.name is not generic_ops.I_LandingPad:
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


def _symbol(type_info: object) -> str | None:
    if type_info is None:
        return None
    if not isinstance(type_info, GlobalValue):
        raise Exception(f"a landing pad clause names {type_info!r}")
    return type_info.name


def landing_pad_actions(landing_pad: Operation) -> LandingPadActions:
    """What a generic `landing_pad` catches, for the exception table."""
    clauses = tuple(
        LandingPadClause(
            ClauseKind.CATCH if kind is LLVMClause.CATCH else ClauseKind.FILTER,
            tuple(_symbol(info) for info in clause_type_infos(value)),
        )
        for kind, value in landing_pad_clauses(landing_pad)
    )
    return LandingPadActions(bool(g.attr(landing_pad, "cleanup")), clauses)


def function_exceptions(function: MIFunction) -> FunctionExceptions | None:
    """The personality and type infos of a generic function with landing
    pads, numbered as `llvm.eh.typeid.for` was (exception_type_ids()); None
    without a personality to name."""
    if not any(
        operation.name is generic_ops.I_LandingPad
        for block in function
        for operation in block.operations
    ):
        return None
    personality = function.personality
    if not isinstance(personality, GlobalValue):
        return None
    ids = exception_type_ids(function)
    infos = sorted(ids, key=ids.__getitem__)
    return FunctionExceptions(personality.name, tuple(_symbol(i) for i in infos))


def select_invoke(ctx: X86ISel, llvm_invoke: Operation) -> Value:
    """The call as terminator, its normal edge and its landing pad."""
    known = ctx.state_map.get(llvm_invoke)
    if known is not None:
        assert isinstance(known, Value)
        return known
    source_block = g.value_block(llvm_invoke)
    assert source_block is not INVALID_BLOCK
    block = isel_block(ctx, source_block)
    normal = g.value_block(llvm_invoke).outs[0].dest
    unwind = g.value_block(llvm_invoke).outs[1].dest
    assert isinstance(normal, Block) and isinstance(unwind, Block)

    state, result = isel._isel_call(ctx, llvm_invoke, invoke=True)
    assert isinstance(state, Value)
    # A struct result is one value per member, which `_isel_call` has put
    # into `aggregate_parts` already; they stand for it on the normal edge.
    struct = scalar_parts(g.attr(llvm_invoke, "function_type").return_type) is not None
    results = (
        ctx.aggregate_parts[g.result_value(llvm_invoke)]
        if struct
        else ()
        if result is None
        else (result,)
    )

    x87 = any(
        isinstance(part.type, FixedRegisterResult)
        and part.type.register in (R_ST0, R_ST1)
        for part in results
    )
    if x87:
        # Drain ST0/ST1 on the normal continuation, never after the invoke
        # terminator or on the exception edge, where no result exists.
        continuation = Block(parent=ctx.function)
        set_value_name(continuation, f"{get_value_name(normal)}.fp80.result")
        ctx.function.blocks.insert(-1, continuation)
        incoming_state = continuation.add_argument(type_state)
        arguments = []
        for part in results:
            assert isinstance(part.type, FixedRegisterResult)
            arguments.append(
                continuation.add_argument(FixedRegisterResult(part.type.register))
            )
        edge = block.add_successor(continuation)
        edge.add_operand(state)
        for part in results:
            edge.add_operand(part)
        return_type = g.attr(llvm_invoke, "function_type").return_type
        types = scalar_parts(return_type) or (return_type,)
        bridged_state, converted = isel._isel_fp80.bridge_abi(
            ctx,
            llvm_invoke,
            arguments,
            types,
            [
                part.type.register
                for part in results
                if isinstance(part.type, FixedRegisterResult)
            ],
            incoming_state,
            returning=False,
            block=continuation,
        )
        if struct:
            ctx.aggregate_parts[g.result_value(llvm_invoke)] = converted
        else:
            isel_map_value(ctx, llvm_invoke, converted[0])
        values = tuple(
            converted[0] if value is g.result_value(llvm_invoke) else value
            for value in edge_values(ctx, source_block, normal)
        )
        isel._isel_jumptarget(
            ctx,
            source_block,
            normal,
            source=continuation,
            state=bridged_state,
            values=values,
        )
        new_mi_operation(insn.I_JMP_1, continuation)
    else:
        # Substitute scalar results on the normal edge. Void invokes have only
        # state, and edge_values has already expanded aggregate results.
        values: list[Value] = []
        for value in edge_values(ctx, source_block, normal):
            if result is not None and value is g.result_value(llvm_invoke):
                value = result
            values.append(value)
        if results:
            predecessors = [edge.source for edge in normal.ins]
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
        isel._isel_jumptarget(
            ctx, source_block, normal, state=state, values=tuple(values)
        )
    # The landing pad: the unwinder sets RAX and RDX, then on to the IR's block.
    pad = Block(parent=ctx.function)
    set_value_name(pad, f"{get_value_name(unwind)}.pad")
    ctx.function.blocks.insert(-1, pad)
    set_landing_pad(pad, landing_pad_actions(unwind.operations[0]))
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
