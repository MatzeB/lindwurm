"""Select `invoke` and landing pads for x86/isel/__init__.py, and the struct
values they pass around.

An invoke becomes the call as terminator with the INVOKE shape
(`I_CALL64pcrel32_INVOKE` and friends, which the instruction generator copies
from the calls): `outs[0]` goes to the normal destination, `outs[1]` to its
landing pad, a block of its own that LLVM-to-MIR transfer made
(isel/llvm2mir.py). The unwinder lands there with the exception pointer in
RAX and the selector in RDX: the block's arguments with those fixed
registers, the two members of the pad's exception value, fed by ARBITRARY
values on the edge, which transfer nothing. The pad jumps on to the IR's
landing block, which may be shared by several invokes, and which takes the
exception value and its phi inputs as any block takes its arguments. Each
invoke having its own landing pad also gives each call-site entry of the
exception table its own label, and keeps the unwind edge from being critical.

The invoke's result exists only on the normal edge. Where the normal
destination has no other predecessor, the result goes through an argument of
it with the same fixed register. The x86 edge-splitting pass gives every normal
invoke edge its own block before allocation, including single-predecessor
successors. Phi copies and result spills then have a place after the call's
clobbers. The result serves every use the normal edge dominates, not only phis.

A struct value selects to one value per member (`ISelContext.aggregate_parts`):
the exception value's `{ptr, i32}`, phis of it, what `insertvalue` builds,
constant structs, and the results of calls and invokes that return one in
several registers (`x86/calling_convention.py`); `extractvalue` picks a member. A member
that is a struct or array has its scalars there one after the other. `resume`
is lowered earlier to `_Unwind_Resume` and unreachable by lower_x86_mir.
The same mapping carries i128 values as low/high i64 words: explicit generic
integer joins/extracts, arguments, call results, returns and CFG edge values.

For unwind tables and landing pad dispatch see doc/x86_unwind.md.
"""

from __future__ import annotations

from collections.abc import Sequence
from dataclasses import replace

from ir.ir import INVALID_BLOCK, Block, BlockEdge, Operation, OpOperand, Value
from isel import generic_ops
from isel import matchers as g
from isel.aggregates import aggregate_leaves
from isel.generic_ext_ops import I_JoinIntegers
from isel.isel import (
    isel_block,
    isel_enqueue_terminator,
    isel_map_state,
    isel_map_value,
)
from isel.legalize import legalize_type
from isel.returns_twice import arrival_call
from llvm_ir.globals import GlobalValue
from llvm_ir.types import ArrayType, IntegerType, PointerType, StructType, typ_void
from llvm_ir.types import Type as LLVMType
from mir.exceptions import FunctionExceptions, exception_type_ids
from mir.mifunction import MIFunction, is_abnormal_entry, landing_pads
from mir.mioperation import FixedRegisterResult, RegisterClassResult
from mir.mistack import StackObject
from mir.mistate import StateType
from mir.returns_twice import is_dispatch

from .. import isel
from ..calling_convention import aggregate_members
from ..gen.registers import R_RAX, R_RDX
from ..generic_ops import I_CmpXchgPair
from . import _isel_atomics
from .isel_context import X86ISel
from .legalize import X86_SCALAR_LEGALIZATION


def scalar_parts(source_type: LLVMType) -> tuple[LLVMType, ...] | None:
    """Scalar types of a struct, array or wide integer value selected into
    multiple values: the i64 limbs of isel/wide_integers.py for an integer."""
    if isinstance(source_type, IntegerType) and source_type.bits > 64:
        limbs = max(128, 1 << (source_type.bits - 1).bit_length()) // 64
        return (IntegerType(64),) * limbs
    if not isinstance(source_type, (ArrayType, StructType)):
        return None
    return tuple(
        part
        for leaf in aggregate_leaves(source_type)
        for part in scalar_parts(leaf) or (leaf,)
    )


def _part_count(source_type: LLVMType) -> int:
    parts = scalar_parts(source_type)
    return 1 if parts is None else len(parts)


def _member_parts(source_type: LLVMType, indices: Sequence[int]) -> slice:
    """Where the parts of the member at `indices` are among scalar_parts()
    of a struct, array or wide integer."""
    start = 0
    for index in indices:
        if isinstance(source_type, StructType):
            members = source_type.contained_types
            start += sum(map(_part_count, members[:index]))
            source_type = members[index]
        elif isinstance(source_type, ArrayType):
            source_type = source_type.element_type
            start += index * _part_count(source_type)
        else:  # A limb of a wide integer.
            return slice(start + index, start + index + 1)
    return slice(start, start + _part_count(source_type))


def abi_parts(source_type: LLVMType) -> tuple[LLVMType, ...] | None:
    """The parts a value passes as at a call or return: those of
    scalar_parts(), but for an integer wider than 128 bits the i64 parts of
    its store size, as the calling convention assigns them
    (`aggregate_members()`), not the limbs of its promoted width."""
    if isinstance(source_type, IntegerType) and source_type.bits > 128:
        return aggregate_members(source_type)
    return scalar_parts(source_type)


def call_result_type(call: Operation) -> LLVMType:
    """The type of what `call` gives, which `legalize_boundary_values()` may
    have made another than that of its function type."""
    returned = g.call_properties(call).function_type.return_type
    return returned if returned is typ_void else g.value_type(g.result_value(call))


def from_abi_parts(
    ctx: X86ISel, source_type: LLVMType, parts: Sequence[Value], block: Block
) -> tuple[Value, ...]:
    """The limbs of a value that arrived as its abi_parts(): the limbs its
    promoted width adds beyond its store size are undefined, as the bits
    above any width are."""
    members = scalar_parts(source_type)
    assert members is not None and len(parts) <= len(members)
    return tuple(parts) + tuple(
        _undef_value(ctx, member, block) for member in members[len(parts) :]
    )


def _undef_value(ctx: X86ISel, source_type: LLVMType, block: Block) -> Value:
    typ = legalize_type(source_type, X86_SCALAR_LEGALIZATION, ctx.data_layout)
    return isel.isel_undef_value(isel._register_class_for_type(typ), block)


def aggregate_parts(ctx: X86ISel, source_value: Value) -> tuple[Value, ...]:
    """Selected scalar members of a struct, or the low/high words of i65..i128."""
    known = ctx.aggregate_parts.get(source_value)
    if known is not None:
        return known
    members = scalar_parts(g.value_type(source_value))
    if members is None:
        raise Exception(f"Not a struct of scalars: {g.value_type(source_value)}")
    if isinstance(source_value.owner, Block):
        parent = g.value_block(source_value)
        assert parent is not INVALID_BLOCK
        isel._add_block_arguments(ctx, parent)
        parts = ctx.aggregate_parts[source_value]
    elif g.is_undef_or_poison(source_value):
        owner = g.operation(source_value)
        block = isel.isel_block(ctx, owner.block)
        parts = tuple(_undef_value(ctx, member, block) for member in members)
    elif g.matches(source_value, *generic_ops.NONTERMINATING_CALLS):
        # A call returning a struct, including `umul.with.overflow`.
        isel._isel_call(ctx, g.operation(source_value))
        parts = ctx.aggregate_parts[source_value]
    elif g.matches(source_value, generic_ops.I_AtomicCmpXchg):
        _isel_atomics.select_cmpxchg(ctx, g.operation(source_value))
        parts = ctx.aggregate_parts[source_value]
    elif g.matches(source_value, I_CmpXchgPair):
        _isel_atomics.select_cmpxchg_pair(ctx, g.operation(source_value))
        parts = ctx.aggregate_parts[source_value]
    elif g.matches(source_value, generic_ops.I_Invoke):
        select_invoke(ctx, g.operation(source_value))
        parts = ctx.aggregate_parts[source_value]
    elif g.matches(source_value, generic_ops.I_InlineAsmCallBr):
        isel._isel_inline_asm.select_asm_goto(ctx, g.operation(source_value))
        parts = ctx.aggregate_parts[source_value]
    elif g.matches(source_value, I_JoinIntegers):
        selected = []
        for operand in g.data_inputs(g.operation(source_value)):
            value = isel._isel_value_now(ctx, operand)
            assert value is not None
            selected.append(value)
        parts = tuple(selected)
    elif g.matches(source_value, generic_ops.I_InsertValue):
        aggregate, member = g.data_inputs(g.operation(source_value))
        indices = g.operation(source_value).props(generic_ops.IndicesProperties).indices
        replaced = list(aggregate_parts(ctx, aggregate))
        if scalar_parts(g.value_type(member)) is not None:
            inserted = aggregate_parts(ctx, member)
        else:
            value = isel._isel_value_now(ctx, member)
            assert value is not None
            inserted = (value,)
        replaced[_member_parts(g.value_type(aggregate), indices)] = inserted
        parts = tuple(replaced)
    elif g.matches(source_value, generic_ops.I_ExtractValue):
        # A member that has several parts itself.
        parts = _extracted_parts(ctx, g.operation(source_value))
    else:
        raise Exception(
            f"No ISEL pattern for struct value {type(source_value).__name__}"
        )
    ctx.aggregate_parts[source_value] = parts
    return parts


def _extracted_parts(ctx: X86ISel, extract: Operation) -> tuple[Value, ...]:
    (aggregate,) = g.data_inputs(extract)
    indices = extract.props(generic_ops.IndicesProperties).indices
    return aggregate_parts(ctx, aggregate)[
        _member_parts(g.value_type(aggregate), indices)
    ]


def extract_value(ctx: X86ISel, source_value: Operation) -> Value:
    (part,) = _extracted_parts(ctx, source_value)
    return part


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


def edge_operand_values(ctx: X86ISel, edge: BlockEdge) -> tuple[Value, ...]:
    """What `edge` itself passes to the phis of its destination, a struct
    member by member: edges of one source into one block, as a jump
    table's, may pass different values."""
    values: list[Value] = []
    for phi, operand in zip(edge.dest.arguments[1:], edge.operands[1:], strict=True):
        value = operand.value
        if scalar_parts(g.value_type(phi)) is None:
            values.append(value)
        else:
            values.extend(aggregate_parts(ctx, value))
    return tuple(values)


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


def landing_pad_arguments(ctx: X86ISel, source_block: Block, block: Block) -> None:
    """The arguments the unwinder sets where it lands: the exception pointer
    in RAX and the selector in RDX, the two members of the pad's exception
    value if that is still read."""
    parts = (
        block.add_argument(FixedRegisterResult(R_RAX)),
        block.add_argument(FixedRegisterResult(R_RDX)),
    )
    values = source_block.arguments[1:]
    assert len(values) <= 1, "a landing pad has its state and exception value"
    for value in values:
        ctx.aggregate_parts[value] = parts


def arrival_arguments(ctx: X86ISel, source_block: Block, block: Block) -> None:
    """The arguments of an arrival or receiver of abnormal edges: first the
    result a second return of a returns-twice call arrives with, in the
    registers it returns in, where the jump puts it, one argument for each;
    then those of SSA repair, as a phi's (doc/returns_twice.md)."""
    arguments = source_block.arguments[1:]
    result = arrival_result(source_block)
    if result is not None:
        call = arrival_call(source_block)
        assert call is not None
        convention = isel._call_convention(ctx, call)
        return_type = g.call_properties(call).function_type.return_type
        if convention.return_pointer or any(
            register in (isel._isel_fp80.R_ST0, isel._isel_fp80.R_ST1)
            for register in convention.return_values
        ):
            raise ValueError(f"A returns-twice call returning {return_type}")
        registers = [
            block.add_argument(FixedRegisterResult(register))
            for register in convention.return_values
        ]
        if scalar_parts(return_type) is None:
            (register,) = registers
            isel_map_value(ctx, result, register)
        else:
            ctx.aggregate_parts[result] = from_abi_parts(
                ctx, return_type, registers, block
            )
        arguments = arguments[1:]
    for argument in arguments:
        parameter_block_arguments(ctx, block, argument)


def arrival_result(source_block: Block) -> Value | None:
    """The argument of an arrival that takes its call's result, if any."""
    call = arrival_call(source_block)
    if call is None or len(source_block.arguments) < 2:
        return None
    # It comes first, unless nothing reads it and it is gone.
    argument = source_block.arguments[1]
    incoming = g.incoming_value(argument, call.block)
    return argument if incoming.owner is call else None


def arrival_edge_values(
    ctx: X86ISel, source_block: Block, source_dest: Block, result: Sequence[Value]
) -> tuple[Value, ...]:
    """What an edge into the arrival or receiver `source_dest` passes:
    `result` for the result of its call, then what it passes to its other
    arguments, a struct member by member."""
    values = list(result)
    skip = 2 if arrival_result(source_dest) is not None else 1
    for phi in source_dest.arguments[skip:]:
        value = g.incoming_value(phi, source_block)
        if scalar_parts(g.value_type(phi)) is None:
            values.append(value)
        else:
            values.extend(aggregate_parts(ctx, value))
    return tuple(values)


def arrival_parts(source_block: Block) -> tuple[LLVMType, ...]:
    """The types of the registers the result arrives in at the arrival
    `source_block`, as `arrival_arguments()` makes them."""
    call = arrival_call(source_block)
    if call is None or arrival_result(source_block) is None:
        return ()
    return_type = g.call_properties(call).function_type.return_type
    return abi_parts(return_type) or (return_type,)


def function_exceptions(function: MIFunction) -> FunctionExceptions | None:
    """The personality and type infos of a generic function with landing
    pads, numbered as `llvm.eh.typeid.for` was (exception_type_ids()); None
    without a personality to name."""
    pads = landing_pads(function)
    if not pads:
        return None
    personality = function.personality
    if not isinstance(personality, GlobalValue):
        return None
    ids = exception_type_ids(pads)
    return FunctionExceptions(personality.name, tuple(sorted(ids, key=ids.__getitem__)))


def _load_invoke_result(
    ctx: X86ISel, llvm_invoke: Operation, normal: Block, slot: StackObject | Value
) -> None:
    """Load the result `llvm_invoke` returned in the frame slot `slot` at
    the start of its normal destination, which only its normal edge enters
    and which takes the result as nothing but that; the loads come first
    in the destination's state (`isel.substitute_states()`)."""
    if len(normal.ins) != 1 or any(
        operand.value is g.result_value(llvm_invoke)
        for operand in g.value_block(llvm_invoke).outs[0].operands
    ):
        raise ValueError(
            "An invoke returning in memory whose normal destination has "
            "other predecessors"
        )
    state = isel._add_block_arguments(ctx, normal)
    block = isel_block(ctx, normal)
    parts, after = isel.load_memory_result(ctx, llvm_invoke, slot, state, block)
    loads = {part.owner for part in parts}
    (first,) = (
        use for use in state.uses if isinstance(use, OpOperand) and use.owner in loads
    )
    ctx.state_substitutes.append((state, first, after))
    return_type = call_result_type(llvm_invoke)
    if scalar_parts(return_type) is not None:
        ctx.aggregate_parts[g.result_value(llvm_invoke)] = from_abi_parts(
            ctx, return_type, parts, block
        )
    else:
        (part,) = parts
        isel_map_value(ctx, llvm_invoke, part)


def select_invoke(ctx: X86ISel, llvm_invoke: Operation) -> Value:
    """The call as terminator, its normal edge, its landing pad and its
    abnormal edge, as it has them."""
    known = ctx.state_map.get(llvm_invoke)
    if known is not None:
        assert isinstance(known, Value)
        return known
    source_block = g.value_block(llvm_invoke)
    assert source_block is not INVALID_BLOCK
    block = isel_block(ctx, source_block)
    normal = g.value_block(llvm_invoke).outs[0].dest
    assert isinstance(normal, Block)

    state, result = isel._isel_call(ctx, llvm_invoke, invoke=True)
    assert isinstance(state, Value)
    if is_abnormal_entry(normal):
        # The arrival of a returns-twice call takes its result as it
        # returns, in its registers (`arrival_arguments()`).
        call = state.owner
        assert isinstance(call, Operation)
        # Unless its result is read nowhere, and the argument gone.
        registers = (
            tuple(
                value for value in call.results if not isinstance(value.type, StateType)
            )
            if arrival_result(normal) is not None
            else ()
        )
        values = arrival_edge_values(ctx, source_block, normal, registers)
        isel._isel_jumptarget(ctx, source_block, normal, state=state, values=values)
        _invoke_side_edges(ctx, llvm_invoke, source_block, block, state)
        return state
    slot = ctx.invoke_result_slots.get(llvm_invoke)
    if slot is not None:
        _load_invoke_result(ctx, llvm_invoke, normal, slot)
    # A struct result is one value per member, which `_isel_call` has put
    # into `aggregate_parts` already; they stand for it on the normal edge.
    struct = scalar_parts(call_result_type(llvm_invoke)) is not None
    results = (
        ()
        if slot is not None
        else ctx.aggregate_parts[g.result_value(llvm_invoke)]
        if struct
        else ()
        if result is None
        else (result,)
    )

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
                assert isinstance(part_type, (FixedRegisterResult, RegisterClassResult))
                arguments.append(
                    isel_block(ctx, normal).add_argument(replace(part_type))
                )
            values.extend(results)
            if struct:
                ctx.aggregate_parts[g.result_value(llvm_invoke)] = tuple(arguments)
            else:
                isel_map_value(ctx, llvm_invoke, arguments[0])
        elif result is not None:
            isel_map_value(ctx, llvm_invoke, result)
    isel._isel_jumptarget(ctx, source_block, normal, state=state, values=tuple(values))
    _invoke_side_edges(ctx, llvm_invoke, source_block, block, state)
    return state


def _invoke_side_edges(
    ctx: X86ISel,
    llvm_invoke: Operation,
    source_block: Block,
    block: Block,
    state: Value,
) -> None:
    """The edges of an invoke behind its normal one: to its landing pad, to
    the dispatch block of abnormal edges, or both, in this order."""
    unwind = None
    abnormal = None
    for edge in g.value_block(llvm_invoke).outs[1:]:
        if is_dispatch(edge.dest):
            abnormal = edge.dest
        else:
            unwind = edge.dest
    if unwind is not None:
        # The landing pad: the unwinder sets its arguments, and the call
        # passes them nothing.
        isel._isel_jumptarget(
            ctx,
            source_block,
            unwind,
            state=state,
            values=tuple(_undef_value(ctx, PointerType(0), block) for _ in range(2)),
        )
        # The pad follows its invoke: its jump on to the IR's landing block
        # is selected here, in front of whatever else is waiting.
        terminator = unwind.terminator()
        if terminator not in ctx.state_map:
            if terminator.name is generic_ops.I_Br and len(unwind.outs) == 1:
                isel._isel_br(ctx, terminator)
                isel_map_state(ctx, terminator, None)
            else:
                isel_enqueue_terminator(ctx, terminator)
    if abnormal is not None:
        # The abnormal edge of a call that may jump back passes its state
        # alone (doc/returns_twice.md).
        isel._isel_jumptarget(ctx, source_block, abnormal, state=state, values=())
        isel_enqueue_terminator(ctx, abnormal.terminator())
