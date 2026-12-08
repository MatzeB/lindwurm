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
several registers (`x86/calling_convention.py`); `extractvalue` picks a member. `resume`
is lowered earlier to `_Unwind_Resume` and unreachable by lower_x86_mir.
The same mapping carries i128 values as low/high i64 words: explicit generic
integer joins/extracts, arguments, call results, returns and CFG edge values.

Nothing here emits unwind information yet; see TODO.md.
"""

from __future__ import annotations

from collections.abc import Sequence
from dataclasses import replace

from ir.ir import INVALID_BLOCK, Block, Operation, Value
from isel import generic_ops
from isel import matchers as g
from isel.generic_ext_ops import I_JoinIntegers
from isel.isel import (
    isel_block,
    isel_enqueue_terminator,
    isel_map_state,
    isel_map_value,
)
from isel.legalize import legalize_type
from llvm_ir.globals import GlobalValue
from llvm_ir.types import ArrayType, IntegerType, PointerType, StructType
from llvm_ir.types import Type as LLVMType
from mir.exceptions import FunctionExceptions, exception_type_ids
from mir.mifunction import MIFunction, landing_pads
from mir.mioperation import FixedRegisterResult, RegisterClassResult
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
    if isinstance(source_type, ArrayType):
        return (source_type.element_type,) * source_type.num_elements
    if not isinstance(source_type, StructType):
        return None
    return source_type.contained_types


def abi_parts(source_type: LLVMType) -> tuple[LLVMType, ...] | None:
    """The parts a value passes as at a call or return: those of
    scalar_parts(), but for an integer wider than 128 bits the i64 parts of
    its store size, as the calling convention assigns them
    (`aggregate_members()`), not the limbs of its promoted width."""
    if isinstance(source_type, IntegerType) and source_type.bits > 128:
        return aggregate_members(source_type)
    return scalar_parts(source_type)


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
    elif g.matches(source_value, generic_ops.I_Freeze):
        # As with a scalar freeze, each selected register already has
        # concrete bits. Cache the parts so every extraction sees the same
        # values, including any member made arbitrary.
        (operand,) = g.data_inputs(g.operation(source_value))
        parts = aggregate_parts(ctx, operand)
    elif g.matches(source_value, I_JoinIntegers):
        selected = []
        for operand in g.data_inputs(g.operation(source_value)):
            value = isel._isel_value_now(ctx, operand)
            assert value is not None
            selected.append(value)
        parts = tuple(selected)
    elif g.matches(source_value, generic_ops.I_InsertValue):
        aggregate, member = g.data_inputs(g.operation(source_value))
        (index,) = (
            g.operation(source_value).props(generic_ops.IndicesProperties).indices
        )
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
    indices = source_value.props(generic_ops.IndicesProperties).indices
    if len(indices) != 1:
        raise Exception("extractvalue of a nested struct")
    return aggregate_parts(ctx, aggregate)[indices[0]]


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
    """The result a second return of a returns-twice call arrives with: in
    RAX, where the jump puts it (doc/returns_twice.md)."""
    for value in source_block.arguments[1:]:
        typ = g.value_type(value)
        if not isinstance(typ, (IntegerType, PointerType)) or (
            isinstance(typ, IntegerType) and typ.bits > 64
        ):
            raise ValueError(f"A returns-twice call returning {typ}")
        isel_map_value(ctx, value, block.add_argument(FixedRegisterResult(R_RAX)))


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
    struct = (
        scalar_parts(g.call_properties(llvm_invoke).function_type.return_type)
        is not None
    )
    results = (
        ctx.aggregate_parts[g.result_value(llvm_invoke)]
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
    if is_dispatch(unwind):
        # The abnormal edge of a call that may jump back passes its state
        # alone (doc/returns_twice.md).
        isel._isel_jumptarget(ctx, source_block, unwind, state=state, values=())
        isel_enqueue_terminator(ctx, unwind.terminator())
        return state
    # The landing pad: the unwinder sets its arguments, and the call passes
    # them nothing.
    isel._isel_jumptarget(
        ctx,
        source_block,
        unwind,
        state=state,
        values=tuple(_undef_value(ctx, PointerType(0), block) for _ in range(2)),
    )
    # The pad follows its invoke: its jump on to the IR's landing block is
    # selected here, in front of whatever else is waiting.
    terminator = unwind.terminator()
    if terminator not in ctx.state_map:
        if terminator.name is generic_ops.I_Br and len(unwind.outs) == 1:
            isel._isel_br(ctx, terminator)
            isel_map_state(ctx, terminator, None)
        else:
            isel_enqueue_terminator(ctx, terminator)
    return state
