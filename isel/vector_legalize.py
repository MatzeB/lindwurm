"""Legalize fixed vectors in unscheduled generic MIR using a target policy.

Run before scalar type/operation legalization and ABI materialization. The
policy says what each vector type becomes (`type_action()`) and which
operations go lane by lane (`operation_action()`). Legal packed operations
stay intact; values wider than the target's vectors split into its pieces,
lane-wise operations on them working on chunks of lanes that fit one piece
of every operand; operations the policy rejects go lane by lane, and their
neighbors with them where that is cheaper than converting between lanes and
vectors (`_decide()`; doc/vector_legalization.md, doc/isel.md, "Vector
legalization"). Block arguments and edges carry the pieces or lanes through
loops. Loads keep their incoming state and join piece outputs; stores and
potentially trapping lane operations remain serial. The LLVM graph is
retained only as provenance and is never modified.

Function-level layout queries require an owning MIR module.
"""

from __future__ import annotations

import re
from collections.abc import Set as AbstractSet
from dataclasses import dataclass, field
from enum import Enum, auto
from math import gcd

from analysis.block_frequency import compute_block_frequencies
from graph.loops import Loop, compute_loopinfo
from graph.min_cut import INFINITE, second_side
from ir.ir import (
    INVALID_BLOCK,
    Block,
    BlockEdgeOperand,
    Operation,
    OpOperand,
    Value,
    predecessor_blocks,
    successor_blocks,
)
from ir.mutate import (
    invalidate_operation,
    remove_block_argument,
    remove_operands,
    replace_uses_with,
)
from isel import generic_ops as ops
from isel import matchers as g
from isel.calls import build_call, build_call_properties
from isel.gather import splat_constant
from isel.generic_build import (
    build_constant,
    build_iconst,
    build_poison,
    build_value,
    build_values,
    function_of,
)
from isel.generic_ext_ops import (
    I_FMA,
    I_Gather,
    I_PtrAdd,
    I_Scatter,
    I_SExtInReg,
    I_ZExtInReg,
    ScatterProperties,
)
from isel.generic_ops import (
    BinOpProperties,
    BuiltinCallProperties,
    CastProperties,
    CompareProperties,
    GetElementPtrProperties,
    LLVMValueType,
    LoadProperties,
    MemoryAccessProperties,
    SelectProperties,
    StoreProperties,
    piece_properties,
)
from isel.generic_print import type_text
from isel.masked_memory import MaskedKind, masked_kind, masked_parts, masked_signature
from isel.rewrite_utils import replace_pure
from llvm_ir.constants import (
    BINARY_OPCODES,
    CAST_OPCODES,
    Constant,
    ConstantAggregateZero,
    ConstantExpr,
    ConstantExprOpcode,
    ConstantFP,
    ConstantInt,
    ConstantPointerNull,
    ConstantVector,
    GetElementPtrConstantExpr,
    PoisonValue,
    UndefValue,
)
from llvm_ir.data_layout import DataLayout
from llvm_ir.float_format import float_type_bits
from llvm_ir.gep import signed_index
from llvm_ir.instructions import Predicate
from llvm_ir.types import (
    ArrayType,
    FunctionType,
    IntegerType,
    PointerType,
    StructType,
    Type,
    VectorType,
    is_floating_point_type,
    typ_bfloat,
    typ_double,
    typ_float,
    typ_half,
    typ_void,
)
from llvm_ir.values import Value as LLVMValue
from mir.arbitrary import is_arbitrary
from mir.branch_probability import mir_branch_probabilities
from mir.mifunction import MIFunction
from mir.mioperation import MIOperationName, MIOperationProperties
from mir.mistate import (
    input_state,
    join_states,
    optional_input_state,
    state_result,
    type_state,
)
from passes.refusal import RefusedInputError

from .rewrite_utils import declare_function
from .vector_saturation import (
    expand_saturating_arithmetic,
    form_saturating_arithmetic,
    saturating_kind,
)

_CONSTANTS = {
    ops.I_Constant,
    ops.I_IConst,
    ops.I_FConst,
    ops.I_UndefValue,
    ops.I_PoisonValue,
}
_LANEWISE = {
    ops.I_Add,
    ops.I_Sub,
    ops.I_Mul,
    ops.I_UDiv,
    ops.I_SDiv,
    ops.I_URem,
    ops.I_SRem,
    ops.I_And,
    ops.I_Or,
    ops.I_Xor,
    ops.I_Shl,
    ops.I_LShr,
    ops.I_AShr,
    ops.I_FAdd,
    ops.I_FSub,
    ops.I_FMul,
    ops.I_FDiv,
    ops.I_FRem,
    ops.I_FNeg,
    I_FMA,
    ops.I_Freeze,
    ops.I_ICmp,
    ops.I_FCmp,
    ops.I_Select,
    ops.I_Trunc,
    ops.I_ZExt,
    ops.I_SExt,
    ops.I_FPTrunc,
    ops.I_FPExt,
    ops.I_FPToSI,
    ops.I_FPToUI,
    ops.I_SIToFP,
    ops.I_UIToFP,
    ops.I_PtrToInt,
    ops.I_IntToPtr,
    ops.I_PtrToAddr,
    ops.I_AddrSpaceCast,
    ops.I_BitCast,
}
# Intrinsics that apply to each lane on its own (LangRef's "element-wise"):
# a vector call is the scalar intrinsic of each lane.
_ELEMENTWISE = frozenset(
    (
        "abs",
        "acos",
        "arithmetic.fence",
        "asin",
        "atan",
        "atan2",
        "bitreverse",
        "bswap",
        "canonicalize",
        "ceil",
        "copysign",
        "cos",
        "cosh",
        "ctlz",
        "ctpop",
        "cttz",
        "exp",
        "exp10",
        "exp2",
        "fabs",
        "floor",
        "fma",
        "fmuladd",
        "fptosi.sat",
        "fptoui.sat",
        "fshl",
        "fshr",
        "is.fpclass",
        "ldexp",
        "llrint",
        "llround",
        "log",
        "log10",
        "log2",
        "lrint",
        "lround",
        "maximum",
        "maximumnum",
        "maxnum",
        "minimum",
        "minimumnum",
        "minnum",
        "nearbyint",
        "pow",
        "powi",
        "rint",
        "round",
        "roundeven",
        "sadd.sat",
        "sin",
        "sinh",
        "smax",
        "smin",
        "sqrt",
        "sshl.sat",
        "ssub.sat",
        "tan",
        "tanh",
        "trunc",
        "uadd.sat",
        "umax",
        "umin",
        "ushl.sat",
        "usub.sat",
    )
)
# Reductions whose step is the scalar intrinsic of the same name.
_MINMAX_REDUCTIONS = frozenset(("smax", "smin", "umax", "umin"))
_REDUCTIONS = {
    "add": ops.I_Add,
    "mul": ops.I_Mul,
    "and": ops.I_And,
    "or": ops.I_Or,
    "xor": ops.I_Xor,
}


class TypeAction(Enum):
    """What a vector type becomes (doc/vector_legalization.md)."""

    LEGAL = auto()
    """The value stays whole."""
    SPLIT = auto()
    """The value becomes the policy's pieces (`pieces()`)."""
    WIDEN = auto()
    """The value becomes the policy's pieces, which hold more lanes than
    it has: the lanes after its own are padding nobody reads."""
    SCALARIZE = auto()
    """The value becomes its lanes."""


class OperationAction(Enum):
    """What an operation on vectors becomes (doc/vector_legalization.md)."""

    LEGAL = auto()
    """Selection has a form for it, on pieces where its values split."""
    UNROLL = auto()
    """It goes lane by lane."""
    EXPAND = auto()
    """It becomes other vector operations, which are then legalized
    themselves (`expand_vector_operations()`): a reduction a shuffle tree
    of halves, an integer min/max a compare and a select, an integer abs
    a shift, an xor and a subtraction."""
    STACK = auto()
    """`extractelement` or `insertelement` at a variable index: the vector
    goes through a stack slot, the lane at the index clamped to the lanes
    (`_stack_extract()`, `_stack_insert()`)."""


class VectorLegalizationPolicy:
    """Target choices, separate from the scalar carrier/operation policy."""

    __slots__ = ()

    @property
    def bridges(self) -> AbstractSet[Operation]:
        """The operations between graphs that the target cut apart
        (isel/vector_cuts.py): they stay as they are and join nothing."""
        return frozenset()

    def type_action(self, typ: VectorType, layout: DataLayout) -> TypeAction:
        """What vector type `typ` becomes, whatever the operations around."""
        raise NotImplementedError

    def operation_action(
        self, operation: Operation, layout: DataLayout
    ) -> OperationAction:
        """What `operation` becomes, its types being legal or split."""
        raise NotImplementedError

    def pieces(self, typ: VectorType, layout: DataLayout) -> tuple[Type, ...]:
        """The legal pieces of a type whose action is `SPLIT` or `WIDEN`, in
        lane order, or the type itself for a legal one. The pieces of a
        widened type hold more lanes than it has, in the last piece."""
        raise NotImplementedError

    def narrow_lanes(self, operation: Operation, layout: DataLayout) -> int | None:
        """The lanes `operation` works on at once where it has no form for
        whole pieces of its values: chunks of that many lanes taken out of
        its pieces and put back together, as LLVM's x86 lowering splits a
        256-bit operation without an AVX2 form into halves. None where it
        has."""
        return None

    def interleave_lanes(self, typ: VectorType) -> int:
        """The lanes of a piece of type `typ` within which an interleave of
        two such pieces works: all of them, or, where the target's
        interleaves work on each part of a register by itself (x86's
        `vpunpck*` on the 128-bit halves of a YMM register), a part's.
        Transpose trees interleave within parts first, then join the parts
        (`_transpose()`)."""
        return typ.num_elements

    def stride_trees(self) -> bool:
        """Whether a piece of a stride-4 shuffle, the fields of four pieces
        interleaved or one field taken out of them, becomes a tree of
        shuffles of two pieces that take their even or odd lanes or
        interleave their halves (`_stride_tree()`), which the target
        selects as single instructions, rather than lanes folded in one
        source at a time."""
        return False

    def memory_piece(self, size: int) -> Type | None:
        """The scalar type of `size` bytes (8, 4 or 2) as which lanes of a
        widened piece that no legal vector covers are loaded and stored,
        put into their place in the piece through a bitcast, as LLVM's
        `FindMemType()` chooses; None to take them lane by lane."""
        return None

    def target_intrinsic(self, name: str) -> bool:
        """Whether `name` is one of the target's own intrinsics, which
        selection takes as they are: never unrolled, and only on legal
        types."""
        return False

    def lane_costs(self, typ: VectorType) -> tuple[int, int]:
        """What putting one lane of `typ` into a vector costs, and taking
        one out, against one for an operation on a lane or a piece."""
        return 2, 2

    def carried_lanes(self, element: Type) -> int:
        """How many lanes of type `element` the vector arguments of a loop's
        header may take apart: those stay in registers through the loop,
        as many as there are of their kind, while the loop needs some for
        the rest of its values."""
        return 8

    def native_saturation(self, kind: str, typ: VectorType) -> bool:
        """Whether the target has an instruction for `llvm.{kind}.sat` on
        the lanes of `typ`, `kind` one of `uadd`, `usub`, `sadd` and `ssub`
        (isel/vector_saturation.py)."""
        return False

    def native_minmax(self, kind: str, typ: VectorType) -> bool:
        """Whether the target has an instruction for the lane-wise integer
        min/max `llvm.{kind}` on the lanes of `typ`."""
        return False

    def for_component(
        self, component: list[Operation], arguments: list[Value], layout: DataLayout
    ) -> VectorLegalizationPolicy:
        """The policy for one connected vector graph: this one, or one with
        other pieces where every operation of the graph has a form for them
        (wider registers that only some operations can use)."""
        return self


def _inputs(operation: Operation) -> list[Value]:
    inputs = g.data_inputs(operation)
    return inputs[:2] if operation.name is ops.I_ShuffleVector else inputs


def rejects(
    policy: VectorLegalizationPolicy, operation: Operation, layout: DataLayout
) -> bool:
    """Whether `operation` goes lane by lane: the policy unrolls it, or one
    of its vector values has a type that is scalarized. Constants take the
    form their users need."""
    if operation.name in _CONSTANTS:
        return False
    if policy.operation_action(operation, layout) is OperationAction.UNROLL:
        return True
    for value in (*operation.results, *_inputs(operation)):
        if value.type is type_state:
            continue
        typ = g.value_type(value)
        if isinstance(typ, VectorType):
            if typ.scalable:
                raise ValueError("Cannot legalize scalable vectors")
            if policy.type_action(typ, layout) is TypeAction.SCALARIZE:
                return True
    return False


def _index(value: Value) -> int:
    index = g.int_constant(value)
    if index is None:
        raise ValueError("Vector indices must be constant")
    typ = g.value_type(value)
    assert isinstance(typ, IntegerType)
    return index & ((1 << typ.bits) - 1)


def lane_intrinsic(name: str) -> str | None:
    """The scalar intrinsic one lane of the element-wise vector intrinsic
    `name` calls: each vector type in its name becomes its element type, as
    `llvm.fmuladd.v4f64` becomes `llvm.fmuladd.f64`. None for any other."""
    for stem in _ELEMENTWISE:
        prefix = f"llvm.{stem}."
        if not name.startswith(prefix):
            continue
        suffixes = name.removeprefix(prefix).split(".")
        lanes = [re.fullmatch(r"v\d+(.+)", suffix) for suffix in suffixes]
        if not any(lanes):
            return None
        return prefix + ".".join(
            match.group(1) if match else suffix
            for match, suffix in zip(lanes, suffixes, strict=True)
        )
    return None


@dataclass(slots=True)
class LoopFacts:
    """How often each block runs, in whole multiples of the entry, the
    loops' headers and the loop each block is a direct member of: computed
    for a function the first time `_decide()` needs them."""

    weights: dict[Block, int] = field(default_factory=dict)
    headers: set[Block] = field(default_factory=set)
    loop_of: dict[Block, Loop[Block]] = field(default_factory=dict, repr=False)


@dataclass(slots=True)
class Context:
    function: MIFunction = field(repr=False)
    policy: VectorLegalizationPolicy
    layout: DataLayout
    parallel_loads: bool
    # Operations that go lane by lane, and block arguments that become
    # their lanes (`_decide()`); everything else keeps its vectors or
    # their pieces.
    unrolled: set[Operation] = field(default_factory=set, repr=False)
    lane_arguments: set[Value] = field(default_factory=set, repr=False)
    # Parts of a value in its own form, by (value, number, lanes): lanes
    # where `_lanes()` holds, pieces otherwise; constants take both.
    cache: dict[tuple[Value, int, bool], Value] = field(
        default_factory=dict, repr=False
    )
    # Lane operations at a variable index that go through a stack slot,
    # and the parts an insert among them loads back.
    stacked: set[Operation] = field(default_factory=set, repr=False)
    stack_parts: dict[Operation, list[Value]] = field(default_factory=dict, repr=False)
    # Lanes put together into a vector for a reader of pieces, by (value,
    # first lane, lanes).
    built: dict[tuple[Value, int, int], Value] = field(default_factory=dict, repr=False)
    # Chunks of lanes taken out of a piece for a reader, by (value, first
    # lane, lanes, reader), and the chunks and lanes of a narrowed load, by
    # (value, first lane, type, load) (`_narrowed_load()`).
    chunks: dict[tuple[Value, int, int | Type, Operation], Value] = field(
        default_factory=dict, repr=False
    )
    states: dict[Operation, list[Value]] = field(default_factory=dict, repr=False)
    # Loads whose chunks extensions load on their own (`_narrowed_load()`).
    narrowed: list[Operation] = field(default_factory=list, repr=False)
    # How often blocks run and which head loops, shared by the function's
    # graphs (`_block_weight()`).
    loops: LoopFacts = field(default_factory=lambda: LoopFacts(), repr=False)


def _piece_types(ctx: Context, typ: VectorType) -> tuple[Type, ...]:
    if typ.scalable:
        raise ValueError("Cannot legalize scalable vectors")
    return ctx.policy.pieces(typ, ctx.layout)


def _part_types(ctx: Context, typ: VectorType, lanes: bool) -> tuple[Type, ...]:
    if lanes:
        return (typ.element_type,) * typ.num_elements
    return _piece_types(ctx, typ)


def _lanes(ctx: Context, value: Value) -> bool:
    """Whether `value` is made as its lanes: a result of an unrolled
    operation or a block argument that becomes lanes."""
    owner = value.owner
    if isinstance(owner, Operation):
        return owner in ctx.unrolled
    return value in ctx.lane_arguments


def _split_type(ctx: Context, value: Value) -> bool:
    """Whether `value` has a vector type the policy splits into pieces."""
    if value.type is type_state:
        return False
    typ = g.value_type(value)
    if not isinstance(typ, VectorType):
        return False
    if typ.scalable:
        raise ValueError("Cannot legalize scalable vectors")
    return ctx.policy.type_action(typ, ctx.layout) in (
        TypeAction.SPLIT,
        TypeAction.WIDEN,
    )


def _split(ctx: Context, value: Value) -> bool:
    """Whether `value` is made in parts: lanes or pieces."""
    if value.type is type_state or not isinstance(g.value_type(value), VectorType):
        return False
    return _lanes(ctx, value) or _split_type(ctx, value)


def _mask_compare(operation: Operation) -> bool:
    """A vector compare: its mask's users make its chunks (`_subvector()`)."""
    if operation.name not in (ops.I_ICmp, ops.I_FCmp):
        return False
    typ = g.value_type(operation.results[0])
    return isinstance(typ, VectorType)


def illegal_vector_result(
    operation: Operation, policy: VectorLegalizationPolicy, layout: DataLayout
) -> bool:
    """Check lane-wise computations, independent of the component's cost choice.

    Constants, ABI operations and shuffles bridging components do not belong
    to _LANEWISE. Mask compares leave their pieces to their users.
    """
    if operation.name not in _LANEWISE or _mask_compare(operation):
        return False
    typ = g.value_type(operation.results[0])
    return isinstance(typ, VectorType) and (
        typ.scalable or policy.type_action(typ, layout) is not TypeAction.LEGAL
    )


def _affected(ctx: Context, operation: Operation) -> bool:
    """Whether `operation` is rewritten: it goes lane by lane, touches a
    vector that splits, or extracts a lane that is made on its own. One
    that only reads a vector made as lanes reads it put together
    (`_reassemble()`)."""
    if operation in ctx.unrolled or operation in ctx.stacked:
        return True
    if operation.name in _CONSTANTS or _mask_compare(operation):
        return False
    if ctx.policy.narrow_lanes(operation, ctx.layout) is not None:
        return True
    if operation.name is ops.I_ExtractElement and _lanes(
        ctx, g.data_inputs(operation)[0]
    ):
        return True
    return any(
        _split_type(ctx, v)
        for v in (
            *[r for r in operation.results if r.type is not type_state],
            *_inputs(operation),
        )
    )


def _problem(ctx: Context, operation: Operation, lanes: bool) -> str | None:
    """Why `operation` cannot be rewritten lane by lane (`lanes`) or on the
    pieces of its vectors; None where it can."""
    name = operation.name
    if name in (ops.I_Load, ops.I_Store):
        # A volatile access splits as llc's does: each piece volatile, each
        # byte accessed once, in order (`_parallel_load()`).
        if operation.props(MemoryAccessProperties).ordering is not None or (
            operation.name is ops.I_Load
            and operation.props(ops.LoadProperties).elementwise
        ):
            return "Cannot split atomic vector memory"
        # Packed lanes became integer accesses (`_packed_memory()`).
    elif name in (ops.I_ExtractElement, ops.I_InsertElement):
        if g.int_constant(g.data_inputs(operation)[-1]) is None:
            if operation not in ctx.stacked:
                return "Vector indices must be constant"
            typ = g.value_type(g.data_inputs(operation)[0])
            assert isinstance(typ, VectorType)
            element = typ.element_type
            if isinstance(element, IntegerType) and element.bits % 8:
                return "Cannot index lanes narrower than a byte at a variable index"
    elif name is ops.I_ShuffleVector:
        assert g.vector_mask(operation.results[0]) is not None
    elif (
        (lanes and name in _LANEWISE | {ops.I_GetElementPtr})
        or (not lanes and _piece_rewritable(ctx, operation))
        or name is I_Scatter
    ):
        pass
    elif lanes and name is I_Gather:
        # Its lanes are the expansion's (`rewrite_masked_memory()`).
        return "Cannot unroll a gather"
    elif lanes and name is ops.I_BuiltinCall:
        target = operation.props(BuiltinCallProperties).callee_name
        args = g.call_arguments(operation)
        if target.startswith("llvm.vector.reduce."):
            kind = target.split(".")[3]
            supported = kind in _REDUCTIONS or kind in _MINMAX_REDUCTIONS
            if not supported or len(args) != 1:
                return f"Cannot scalarize vector reduction {target}"
        elif lane_intrinsic(target) is not None:
            typ = g.value_type(operation.results[0])
            if (
                not isinstance(typ, VectorType)
                or g.call_properties(operation).function_type.variable_arguments
                or any(
                    isinstance(t := g.value_type(arg), VectorType)
                    and t.num_elements != typ.num_elements
                    for arg in args
                )
            ):
                return f"Invalid element-wise vector intrinsic {target}"
        else:
            return f"Cannot scalarize vector call {target}"
    else:
        return f"Cannot legalize vector operation {name.name}"
    return None


def _constant(anchor: Operation, constant: Constant) -> Value:
    return build_constant(function_of(anchor), constant)


def _integer(anchor: Operation, value: int, bits: int = 32) -> Value:
    return _constant(anchor, ConstantInt(IntegerType(bits), signed_index(value, bits)))


def _piece_state(ctx: Context, anchor: Operation) -> Value | None:
    """The state a piece of `anchor` reads: the one the piece before it
    wrote, in the chain of `anchor`'s pieces, or `anchor`'s own for the
    first. The pieces of what reads the arbitrary state, an unordered call
    or a division that cannot trap, all read it: chained, all but the first
    would seem ordered, never to be removed or moved."""
    state = optional_input_state(anchor)
    if state is not None and not is_arbitrary(state) and ctx.states.get(anchor):
        return ctx.states[anchor][-1]
    return state


def _record_split_state(ctx: Context, anchor: Operation, outgoing: Value) -> None:
    """Track a stateful piece for the next piece and the final state join."""
    ctx.states.setdefault(anchor, []).append(outgoing)


def _address(ctx: Context, anchor: Operation, base: Value, offset: int) -> Value:
    if offset == 0:
        return base
    typ = g.value_type(base)
    assert isinstance(typ, PointerType)
    index = _integer(anchor, offset, ctx.layout.index_size_bits(typ.address_space_id))
    return build_value(
        anchor.block, I_PtrAdd, typ, [base, index], MIOperationProperties()
    )


def _alignment(ctx: Context, operation: Operation, offset: int) -> int:
    align = operation.props(MemoryAccessProperties).align
    if not align:
        typ = (
            g.value_type(operation.results[0])
            if operation.name is ops.I_Load
            else g.value_type(operation.operands[0].value)
        )
        align = ctx.layout.abi_alignment(typ)
    assert isinstance(align, int) and align > 0
    return gcd(align, offset)


def _parallel_load(ctx: Context, operation: Operation) -> bool:
    """Whether the pieces of load `operation` take its incoming state each,
    rather than forming a chain: not for a volatile one."""
    return ctx.parallel_loads and not (
        operation.name is ops.I_Load
        and operation.props(MemoryAccessProperties).volatile
    )


def _load_state(ctx: Context, operation: Operation) -> Value | None:
    previous = ctx.states.get(operation)
    if previous and not _parallel_load(ctx, operation):
        return previous[-1]
    return optional_input_state(operation)


def _get_piece(ctx: Context, value: Value, number: int) -> Value:
    """Piece `number` of `value` for an operation on pieces: its own piece,
    or, for a value made as lanes, its lanes put together."""
    typ = g.value_type(value)
    if not isinstance(typ, VectorType):
        return value
    if not _lanes(ctx, value):
        return _piece(ctx, value, number, False)
    parts = _piece_types(ctx, typ)
    if not 0 <= number < len(parts):
        return _constant(_anchor(value), PoisonValue(typ.element_type))
    start = sum(t.num_elements for t in parts[:number] if isinstance(t, VectorType))
    part = parts[number]
    count = part.num_elements if isinstance(part, VectorType) else 1
    return _reassemble(ctx, value, start, count)


def _get_lane(ctx: Context, anchor: Operation, value: Value, number: int) -> Value:
    """Lane `number` of `value` for an operation that goes lane by lane, in
    front of `anchor`: the lane itself where the value is made as lanes or
    is a constant, else taken out of its piece."""
    typ = g.value_type(value)
    if not isinstance(typ, VectorType):
        return value
    owner = value.owner
    if _lanes(ctx, value) or (
        isinstance(owner, Operation) and owner.name in _CONSTANTS
    ):
        return _piece(ctx, value, number, True)
    if not 0 <= number < typ.num_elements:
        return _constant(anchor, PoisonValue(typ.element_type))
    return _extract(ctx, anchor, value, number)


def _anchor(value: Value) -> Operation:
    """Where to put what is made from `value` for all of its readers: in
    front of the operation that defines it, or of its block's first."""
    owner = value.owner
    if isinstance(owner, Operation):
        return owner
    assert isinstance(owner, Block)
    return owner.operations[0]


def _reassemble(ctx: Context, value: Value, start: int, count: int) -> Value:
    """Lanes `start` to `start + count` of `value`, which is made as lanes,
    put together into a vector with `insertelement`."""
    key = (value, start, count)
    if key in ctx.built:
        return ctx.built[key]
    typ = g.value_type(value)
    assert isinstance(typ, VectorType)
    anchor = _anchor(value)
    part = VectorType(typ.element_type, count)
    result = _constant(anchor, PoisonValue(part))
    for number in range(count):
        lane = _piece(ctx, value, start + number, True)
        result = build_value(
            anchor.block,
            ops.I_InsertElement,
            part,
            [result, lane, _integer(anchor, number)],
            MIOperationProperties(),
        )
    ctx.built[key] = result
    return result


def _piece(ctx: Context, value: Value, number: int, lanes: bool) -> Value:
    """Part `number` of `value`: a lane where `lanes` holds, else a piece.
    It is made from the operation that defines `value`, in front of it."""
    typ = g.value_type(value)
    if not isinstance(typ, VectorType) or (not lanes and not _split(ctx, value)):
        assert number == 0
        return value
    key = (value, number, lanes)
    if key in ctx.cache:
        return ctx.cache[key]
    assert isinstance(value.owner, Operation), (
        "Block argument pieces must be precreated"
    )
    anchor = value.owner
    parts = _part_types(ctx, typ, lanes)
    if not 0 <= number < len(parts):
        assert lanes
        return _constant(anchor, PoisonValue(typ.element_type))
    part_type = parts[number]
    offset = sum(ctx.layout.store_size(t) for t in parts[:number])
    start = (
        number
        if lanes
        else sum(t.num_elements for t in parts[:number] if isinstance(t, VectorType))
    )
    source = g.payload(value)
    inputs = g.data_inputs(anchor)
    name = anchor.name
    assert isinstance(name, MIOperationName)
    if anchor in ctx.stacked:
        result = _stack_insert(ctx, anchor, lanes)[number]
    elif isinstance(source, ConstantAggregateZero):
        result = _constant(anchor, _zero(part_type))
    elif isinstance(source, (ConstantVector, ConstantExpr)):
        if lanes:
            result = _constant(anchor, constant_lane(source, number))
        else:
            assert isinstance(part_type, VectorType)
            result = _constant(
                anchor,
                ConstantVector(
                    part_type,
                    [
                        constant_lane(source, start + n)
                        for n in range(part_type.num_elements)
                    ],
                ),
            )
    elif name in (ops.I_UndefValue, ops.I_PoisonValue):
        result = _constant(
            anchor,
            (PoisonValue if name is ops.I_PoisonValue else UndefValue)(part_type),
        )
    elif not lanes and masked_kind(anchor) is MaskedKind.LOAD:
        loaded = _masked_part(ctx, anchor, number, part_type, offset)
        assert loaded is not None
        result = loaded
    elif name is ops.I_Load:
        result = _load_part(
            ctx,
            anchor,
            inputs[0],
            offset,
            part_type,
            typ.num_elements - start,
            None,
            _alignment(ctx, anchor, 0),
        )
    elif lanes and name is ops.I_InsertElement:
        index = _index(inputs[2])
        result = (
            _constant(anchor, PoisonValue(part_type))
            if index >= typ.num_elements
            else inputs[1]
            if number == index
            else _get_lane(ctx, anchor, inputs[0], number)
        )
    elif lanes and name is ops.I_ShuffleVector:
        mask = g.vector_mask(anchor.results[0])
        assert mask is not None
        index = mask[number]
        source_type = g.value_type(inputs[0])
        assert isinstance(source_type, VectorType)
        result = (
            _constant(anchor, PoisonValue(part_type))
            if index is None
            else _get_lane(
                ctx,
                anchor,
                inputs[index // source_type.num_elements],
                index % source_type.num_elements,
            )
        )
    elif lanes and name is ops.I_GetElementPtr:
        uniform = [not isinstance(g.value_type(v), VectorType) for v in inputs]
        scaled = (
            None
            if len(inputs) < 2 or uniform[1]
            else _scaled_lanes(ctx, anchor, inputs[1])
        )
        result = _gep(
            ctx,
            anchor,
            [
                _get_lane(
                    ctx,
                    anchor,
                    scaled if position == 1 and scaled is not None else v,
                    number,
                )
                for position, v in enumerate(inputs)
            ],
            part_type,
            uniform,
            scaled_first=scaled is not None,
        )
    elif (
        lanes
        and name is ops.I_BuiltinCall
        and (
            lane_name := lane_intrinsic(anchor.props(BuiltinCallProperties).callee_name)
        )
    ):
        result = _lane_call(ctx, anchor, lane_name, part_type, number)
    elif lanes and name is ops.I_BitCast and _regroups(inputs[0], typ):
        result = _bitcast_lane(ctx, anchor, inputs[0], typ, number)
    elif not lanes and name is ops.I_ShuffleVector:
        assert isinstance(part_type, VectorType)
        result = _shuffle(ctx, anchor, range(start, start + part_type.num_elements))
    elif not lanes and name is ops.I_InsertElement:
        assert isinstance(part_type, VectorType)
        index = _index(inputs[2])
        source_piece = _get_piece(ctx, inputs[0], number)
        result = (
            build_value(
                anchor.block,
                name,
                part_type,
                [source_piece, inputs[1], _integer(anchor, index - start)],
                piece_properties(name, anchor),
            )
            if start <= index < start + part_type.num_elements
            else source_piece
        )
    elif not lanes and name is ops.I_BitCast and _regroups(inputs[0], typ):
        result = build_value(
            anchor.block,
            name,
            part_type,
            [_get_piece(ctx, inputs[0], number)],
            piece_properties(name, anchor),
        )
    elif not lanes and (
        name in _LANEWISE
        or name is I_Gather
        or (
            name is ops.I_BuiltinCall
            and lane_intrinsic(anchor.props(BuiltinCallProperties).callee_name)
            is not None
        )
    ):
        assert isinstance(part_type, VectorType)
        result = _chunked(ctx, anchor, start, part_type)
    elif lanes and name in _LANEWISE:
        if any(
            isinstance(t := g.value_type(v), VectorType)
            and t.num_elements != typ.num_elements
            for v in inputs
        ):
            raise ValueError("Cannot scalarize a vector cast that changes lane count")
        state = _piece_state(ctx, anchor)
        operands = [_get_lane(ctx, anchor, v, number) for v in inputs]
        properties = piece_properties(name, anchor)
        if state is None:
            result = build_value(anchor.block, name, part_type, operands, properties)
        else:
            result, outgoing = build_values(
                anchor.block,
                name,
                (part_type, type_state),
                (*operands, state),
                properties,
            )
            _record_split_state(ctx, anchor, outgoing)
    else:
        raise ValueError(f"Cannot legalize vector source {name.name}")
    ctx.cache[key] = result
    return result


def _zero(typ: Type) -> Constant:
    """The zero of `typ`, as `zeroinitializer` is of a scalar."""
    if isinstance(typ, VectorType):
        return ConstantAggregateZero(typ)
    if isinstance(typ, PointerType):
        return ConstantPointerNull(typ)
    if typ in (typ_float, typ_double, typ_half, typ_bfloat):
        return ConstantFP(typ, bits=0)
    assert isinstance(typ, IntegerType)
    return ConstantInt(typ, 0)


def constant_lane(constant: Constant, number: int) -> Constant:
    """Lane `number` of vector constant `constant`. A constant expression's
    lane is the expression of its operands' lanes, a scalar operand standing
    for all lanes: the lane of a GEP of a vector of indices is the GEP of
    that lane's index. A lane past the last, padding of a widened piece, is
    the last lane again, which keeps a splat a splat."""
    typ = constant.type
    assert isinstance(typ, VectorType)
    number = min(number, typ.num_elements - 1)
    element = typ.element_type
    if isinstance(constant, ConstantVector):
        lane = constant.operands[number]
        assert isinstance(lane, Constant)
        return lane
    if isinstance(constant, ConstantAggregateZero):
        return _zero(element)
    if isinstance(constant, UndefValue):
        return type(constant)(element)
    if isinstance(constant, ConstantExpr) and (
        constant.opcode in CAST_OPCODES | BINARY_OPCODES
        or constant.opcode is ConstantExprOpcode.GETELEMENTPTR
    ):
        operands: list[LLVMValue] = []
        for operand in constant.operands:
            assert isinstance(operand, Constant)
            operand_type = operand.type
            if isinstance(operand_type, VectorType):
                if operand_type.num_elements != typ.num_elements:
                    raise ValueError("Cannot take apart a cast that changes lanes")
                operand = constant_lane(operand, number)
            operands.append(operand)
        if isinstance(constant, GetElementPtrConstantExpr):
            return GetElementPtrConstantExpr(
                type=element,
                operands=operands,
                opcode=constant.opcode,
                nuw=constant.nuw,
                nsw=constant.nsw,
                source_element_type=constant.source_element_type,
                inbounds=constant.inbounds,
                nusw=constant.nusw,
                in_range=constant.in_range,
            )
        return ConstantExpr(
            type=element,
            operands=operands,
            opcode=constant.opcode,
            nuw=constant.nuw,
            nsw=constant.nsw,
        )
    raise ValueError(f"Cannot take apart vector constant {type(constant).__name__}")


def _lanes_of(typ: Type) -> int:
    return typ.num_elements if isinstance(typ, VectorType) else 1


def _shuffle_of(
    anchor: Operation,
    a: Value,
    b: Value,
    indices: list[int | None],
) -> Value:
    """A shuffle of `a` and `b` (of one type) by `indices`, None undefined."""
    typ = g.value_type(a)
    assert isinstance(typ, VectorType)
    index_type = IntegerType(32)
    mask = ConstantVector(
        VectorType(index_type, len(indices)),
        [
            UndefValue(index_type) if i is None else ConstantInt(index_type, i)
            for i in indices
        ],
    )
    return build_value(
        anchor.block,
        ops.I_ShuffleVector,
        VectorType(typ.element_type, len(indices)),
        [a, b, _constant(anchor, mask)],
        MIOperationProperties(),
    )


def _sub_parts(
    ctx: Context, element: Type, lanes: int, part_type: VectorType
) -> list[tuple[int, Type | None]]:
    """The lane counts `lanes` lanes of a widened piece of type `part_type`
    are loaded or stored in, so as to touch no byte past them: the widest
    legal vectors that fit, then, where the policy says so, the widest
    integers of 8, 4 or 2 bytes (with the integer type), single lanes for
    the rest."""
    counts: list[tuple[int, Type | None]] = []
    size = ctx.layout.store_size(element)
    bits = ctx.layout.size_in_bits(part_type)
    whole_bytes = (
        isinstance(element, IntegerType) or is_floating_point_type(element)
    ) and 8 * size == ctx.layout.size_in_bits(element)
    first = 0
    while lanes:
        count = 1 << (lanes.bit_length() - 1)
        while (
            count > 1
            and ctx.policy.type_action(VectorType(element, count), ctx.layout)
            is not TypeAction.LEGAL
        ):
            count //= 2
        carrier = None
        if count == 1 and whole_bytes:
            for width in (8, 4, 2):
                chunk = width // size if width % size == 0 else 0
                if (
                    (chunk > 1 or (chunk == 1 and isinstance(element, IntegerType)))
                    and chunk <= lanes
                    and (first * size) % width == 0
                    and bits % (8 * width) == 0
                    and (scalar := ctx.policy.memory_piece(width)) is not None
                ):
                    count, carrier = chunk, scalar
                    break
        counts.append((count, carrier))
        first += count
        lanes -= count
    return counts


def _carrier_vector(ctx: Context, part_type: VectorType, carrier: Type) -> VectorType:
    """`part_type` as a vector of `carrier` lanes."""
    lanes = ctx.layout.size_in_bits(part_type) // ctx.layout.size_in_bits(carrier)
    return VectorType(carrier, lanes)


def _load_part(
    ctx: Context,
    anchor: Operation,
    base: Value,
    offset: int,
    part_type: Type,
    lanes: int,
    state: Value | None,
    align: int,
) -> Value:
    """A part of type `part_type` loaded from `base` plus `offset`, `base`
    aligned to `align`: whole, or for a widened piece with padding after its
    first `lanes` lanes only those, put together (LLVM's
    `GenWidenVectorLoads()`). The loads take `state`, by default the load's
    (`_load_state()`)."""
    if not isinstance(part_type, VectorType) or lanes >= part_type.num_elements:
        address = _address(ctx, anchor, base, offset)
        piece_state = _load_state(ctx, anchor) if state is None else state
        operands = (address,)
        properties = piece_properties(ops.I_Load, anchor, align=gcd(align, offset))
        if piece_state is None:
            piece = build_value(
                anchor.block, ops.I_Load, part_type, operands, properties
            )
        else:
            piece, outgoing = build_values(
                anchor.block,
                ops.I_Load,
                (part_type, type_state),
                (*operands, piece_state),
                properties,
            )
            _record_split_state(ctx, anchor, outgoing)
        return piece
    element = part_type.element_type
    size = ctx.layout.store_size(element)
    width = part_type.num_elements
    result: Value | None = None
    first = 0
    for count, carrier in _sub_parts(ctx, element, lanes, part_type):
        typ = carrier or (element if count == 1 else VectorType(element, count))
        at = offset + first * size
        address = _address(ctx, anchor, base, at)
        piece_state = _load_state(ctx, anchor) if state is None else state
        operands = (address,)
        properties = piece_properties(ops.I_Load, anchor, align=gcd(align, at))
        if piece_state is None:
            loaded = build_value(anchor.block, ops.I_Load, typ, operands, properties)
        else:
            loaded, outgoing = build_values(
                anchor.block,
                ops.I_Load,
                (typ, type_state),
                (*operands, piece_state),
                properties,
            )
            _record_split_state(ctx, anchor, outgoing)
        if carrier is not None:
            carriers = _carrier_vector(ctx, part_type, carrier)
            whole = (
                _constant(anchor, PoisonValue(carriers))
                if result is None
                else build_value(
                    anchor.block, ops.I_BitCast, carriers, [result], CastProperties()
                )
            )
            whole = build_value(
                anchor.block,
                ops.I_InsertElement,
                carriers,
                [
                    whole,
                    loaded,
                    _integer(anchor, first * size // ctx.layout.store_size(carrier)),
                ],
                MIOperationProperties(),
            )
            result = build_value(
                anchor.block, ops.I_BitCast, part_type, [whole], CastProperties()
            )
        elif count == 1:
            if result is None:
                result = _constant(anchor, PoisonValue(part_type))
            result = build_value(
                anchor.block,
                ops.I_InsertElement,
                part_type,
                [result, loaded, _integer(anchor, first)],
                MIOperationProperties(),
            )
        else:
            # Twice the lanes at a time: no target widens a part of a small
            # register to a large one at once.
            wide = loaded
            while (now := _lanes_of(g.value_type(wide))) < width:
                wide = _shuffle_of(
                    anchor,
                    wide,
                    _constant(anchor, PoisonValue(g.value_type(wide))),
                    [*range(count), *[None] * (min(2 * now, width) - count)],
                )
            result = (
                wide
                if result is None
                else _shuffle_of(
                    anchor,
                    result,
                    wide,
                    [
                        *range(first),
                        *range(width, width + count),
                        *[None] * (width - first - count),
                    ],
                )
            )
        first += count
    assert result is not None
    return result


def _store_part(
    ctx: Context,
    anchor: Operation,
    part: Value,
    base: Value,
    offset: int,
    lanes: int,
    state: Value,
    align: int,
) -> Value:
    """Store `part` to `base` plus `offset`, `base` aligned to `align`:
    whole, or for a widened piece with padding after its first `lanes`
    lanes only those (LLVM's `GenWidenVectorStores()`). The state after."""
    part_type = g.value_type(part)
    accesses: list[tuple[Value, int]] = []
    if not isinstance(part_type, VectorType) or lanes >= part_type.num_elements:
        accesses.append((part, 0))
    else:
        element = part_type.element_type
        first = 0
        size = ctx.layout.store_size(element)
        for count, carrier in _sub_parts(ctx, element, lanes, part_type):
            if carrier is not None:
                carriers = _carrier_vector(ctx, part_type, carrier)
                whole = build_value(
                    anchor.block, ops.I_BitCast, carriers, [part], CastProperties()
                )
                value = build_value(
                    anchor.block,
                    ops.I_ExtractElement,
                    carrier,
                    [
                        whole,
                        _integer(
                            anchor, first * size // ctx.layout.store_size(carrier)
                        ),
                    ],
                    MIOperationProperties(),
                )
            elif count == 1:
                value = build_value(
                    anchor.block,
                    ops.I_ExtractElement,
                    element,
                    [part, _integer(anchor, first)],
                    MIOperationProperties(),
                )
            else:
                poison = _constant(anchor, PoisonValue(part_type))
                value = _shuffle_of(
                    anchor, part, poison, list(range(first, first + count))
                )
            accesses.append((value, first * size))
            first += count
    for value, at in accesses:
        (state,) = build_values(
            anchor.block,
            ops.I_Store,
            (type_state,),
            (value, _address(ctx, anchor, base, offset + at), state),
            piece_properties(ops.I_Store, anchor, align=gcd(align, offset + at)),
        )
        _record_split_state(ctx, anchor, state)
    return state


def _masked_part(
    ctx: Context, anchor: Operation, number: int, part_type: Type, offset: int
) -> Value | None:
    """Piece `number` of masked load or store `anchor`, `offset` bytes into
    its memory: the same call on the pieces of its data and mask, after the
    pieces before it in the state chain. The loaded piece, None for a
    store. The target keeps only vectors whose pieces are whole."""
    stored, pointer, align, mask, passthru, _ = masked_parts(anchor)
    assert isinstance(part_type, VectorType)
    mask_piece = _get_piece(ctx, mask, number)
    name, function_type = masked_signature(anchor, part_type, g.value_type(mask_piece))
    callee = declare_function(function_of(anchor), name, function_type)
    address = _address(ctx, anchor, pointer, offset)
    arguments = (
        [_get_piece(ctx, stored, number), address] if stored is not None else [address]
    )
    if align is not None:
        arguments.append(_integer(anchor, gcd(align, offset) if offset else align))
    arguments.append(mask_piece)
    if passthru is not None:
        arguments.append(_get_piece(ctx, passthru, number))
    state = _piece_state(ctx, anchor)
    operands = [_constant(anchor, callee), *arguments]
    if state is not None:
        operands.append(state)
    call = build_call(
        anchor.block,
        typ_void if stored is not None else part_type,
        operands,
        build_call_properties(
            ops.I_BuiltinCall,
            {"num_arguments": len(arguments), "function_type": function_type},
        ),
    )
    if state is not None:
        outgoing = call.add_result(type_state)
        _record_split_state(ctx, anchor, outgoing)
    return None if stored is not None else call.results[0]


def _regroups(source: Value, typ: VectorType) -> bool:
    """Whether a bitcast of `source` to `typ` puts other bits in a lane than
    the source lane of the same number: lane counts differ, or the source
    is a scalar."""
    source_type = g.value_type(source)
    return (
        not isinstance(source_type, VectorType)
        or source_type.num_elements != typ.num_elements
    )


def chunk_lanes(
    policy: VectorLegalizationPolicy, layout: DataLayout, types: list[VectorType]
) -> int:
    """The lanes a lane-wise operation on vectors of `types` handles at once
    when split: the most that never cross a piece of any of them. Pieces
    hold a power of two lanes, the last one maybe fewer, so the smallest
    first piece divides the others."""
    return min(policy.pieces(typ, layout)[0].num_elements for typ in types)  # ty: ignore[unresolved-attribute]


def _vector_inputs(operation: Operation) -> list[Value]:
    inputs = (
        g.call_arguments(operation)
        if operation.name is ops.I_BuiltinCall
        else g.data_inputs(operation)
    )
    return [v for v in inputs if isinstance(g.value_type(v), VectorType)]


def _subvector(
    ctx: Context, anchor: Operation, value: Value, start: int, lanes: int
) -> Value:
    """Lanes `start` to `start + lanes` of `value`, which lie in one of its
    pieces: that piece, or a shuffle that moves them to the bottom; for a
    value made as lanes, those lanes put together."""
    typ = g.value_type(value)
    assert isinstance(typ, VectorType)
    part = VectorType(typ.element_type, lanes)
    source = g.payload(value)
    if isinstance(source, ConstantAggregateZero):
        return _constant(anchor, ConstantAggregateZero(part))
    if isinstance(source, (UndefValue, PoisonValue)):
        return _constant(anchor, type(source)(part))
    if isinstance(source, (ConstantVector, ConstantExpr)):
        return _constant(
            anchor,
            ConstantVector(
                part, [constant_lane(source, start + n) for n in range(lanes)]
            ),
        )
    if _lanes(ctx, value):
        return _reassemble(ctx, value, start, lanes)
    owner = value.owner
    if _narrowable_load(value) and start + lanes <= typ.num_elements:
        # A load that only extensions widen loads each chunk they take on
        # its own, as LLVM narrows a load feeding an extension: one
        # `pmovsx`/`pmovzx` from memory each instead of a vector load and
        # a shift per chunk. A chunk that reaches past the vector's end,
        # into the padding of its widened reader, takes the widened load's
        # piece instead, which reads none of the bytes beyond.
        return _narrowed_load(ctx, value, start, part)
    if isinstance(owner, Operation) and _mask_compare(owner):
        # A compare's mask, made chunk by chunk where its extension reads it.
        key = (value, -1 - start * 1024 - lanes, False)
        if key not in ctx.cache:
            name = owner.name
            assert isinstance(name, MIOperationName)
            a, b = g.data_inputs(owner)
            ctx.cache[key] = build_value(
                anchor.block,
                name,
                part,
                [
                    _subvector(ctx, anchor, a, start, lanes),
                    _subvector(ctx, anchor, b, start, lanes),
                ],
                piece_properties(
                    name, anchor, pred=owner.props(CompareProperties).pred
                ),
            )
        return ctx.cache[key]
    piece, index = _lane(ctx, anchor, value, start)
    piece_type = g.value_type(piece)
    assert isinstance(piece_type, VectorType)
    # A chunk may reach past the short last piece of a split vector into
    # lanes that no piece holds: those beyond the vector's end, which the
    # chunk's widened reader leaves undefined.
    available = min(lanes, piece_type.num_elements - index)
    assert available == lanes or start + available >= typ.num_elements, (
        "chunk crosses a piece"
    )
    if index == 0 and lanes == piece_type.num_elements:
        return piece
    key = (value, start, lanes, anchor)
    if key in ctx.chunks:
        return ctx.chunks[key]
    mask: list[Constant] = [
        ConstantInt(IntegerType(32), index + i) for i in range(available)
    ]
    mask += [UndefValue(IntegerType(32))] * (lanes - available)
    chunk = build_value(
        anchor.block,
        ops.I_ShuffleVector,
        part,
        [
            piece,
            _constant(anchor, PoisonValue(piece_type)),
            _constant(anchor, ConstantVector(VectorType(IntegerType(32), lanes), mask)),
        ],
        MIOperationProperties(),
    )
    ctx.chunks[key] = chunk
    return chunk


def _concat(anchor: Operation, parts: list[Value]) -> Value:
    """`parts`, all of one type, one after the other in a vector."""
    while len(parts) > 1:
        joined = []
        for a, b in zip(parts[::2], parts[1::2], strict=True):
            typ = g.value_type(a)
            assert isinstance(typ, VectorType) and g.value_type(b) == typ
            lanes = 2 * typ.num_elements
            mask = [ConstantInt(IntegerType(32), i) for i in range(lanes)]
            joined.append(
                build_value(
                    anchor.block,
                    ops.I_ShuffleVector,
                    VectorType(typ.element_type, lanes),
                    [
                        a,
                        b,
                        _constant(
                            anchor,
                            ConstantVector(VectorType(IntegerType(32), lanes), mask),
                        ),
                    ],
                    MIOperationProperties(),
                )
            )
        parts = joined
    return parts[0]


def _chunked(
    ctx: Context, anchor: Operation, start: int, part_type: VectorType
) -> Value:
    """The piece of lane-wise `anchor` from lane `start`: the operation on
    chunks of lanes that lie within one piece of every vector operand, put
    together where the piece has more lanes than a chunk."""
    result_type = g.value_type(anchor.results[0])
    assert isinstance(result_type, VectorType)
    vectors = _vector_inputs(anchor)
    lanes = min(
        part_type.num_elements,
        chunk_lanes(
            ctx.policy,
            ctx.layout,
            [
                result_type,
                # A compare's mask takes the chunks of its reader, made for
                # it (`_subvector()`): its own lanes may be fewer than a
                # padded piece of the reader's.
                *(
                    t
                    for v in vectors
                    if isinstance(t := g.value_type(v), VectorType)
                    and t.element_type != IntegerType(1)
                ),
            ],
        ),
        ctx.policy.narrow_lanes(anchor, ctx.layout) or part_type.num_elements,
    )
    assert part_type.num_elements % lanes == 0
    name = anchor.name
    assert isinstance(name, MIOperationName)
    is_call = name is ops.I_BuiltinCall
    inputs = g.call_arguments(anchor) if is_call else g.data_inputs(anchor)
    if (
        not is_call
        and anchor.name is not I_Gather
        and _narrow_chunk(ctx, vectors, lanes)
    ):
        extended = _extend_in_register(ctx, anchor, start, part_type, lanes)
        if extended is not None:
            return extended
        return _chunk_by_lanes(ctx, anchor, start, part_type, inputs)
    chunks = []
    for first in range(start, start + part_type.num_elements, lanes):
        operands = [
            _subvector(ctx, anchor, v, first, lanes)
            if isinstance(g.value_type(v), VectorType)
            else v
            for v in inputs
        ]
        chunk_type = VectorType(result_type.element_type, lanes)
        if is_call:
            callee = re.sub(
                r"\.v\d+",
                f".v{lanes}",
                anchor.props(BuiltinCallProperties).callee_name,
            )
            chunks.append(
                _scalar_call(ctx, anchor, callee, chunk_type, operands, lanewise=True)
            )
            continue
        if name is I_Gather:
            # Each chunk reads from the gather's state, as the pieces of a
            # split load do.
            state = _load_state(ctx, anchor)
        else:
            state = _piece_state(ctx, anchor)
        properties = piece_properties(name, anchor)
        if state is None:
            piece = build_value(anchor.block, name, chunk_type, operands, properties)
        else:
            piece, outgoing = build_values(
                anchor.block,
                name,
                (chunk_type, type_state),
                (*operands, state),
                properties,
            )
            _record_split_state(ctx, anchor, outgoing)
        chunks.append(piece)
    return _concat(anchor, chunks)


def _narrow_chunk(ctx: Context, vectors: list[Value], lanes: int) -> bool:
    """Whether a chunk of `lanes` lanes would leave a vector operand fewer
    than 32 bits, less than any vector register selection takes: the
    single-lane last piece of a `<5 x i32>` extended from `<5 x i16>`.
    Masks of `i1` lanes do not count."""
    return any(
        isinstance(t := g.value_type(v), VectorType)
        # A compare's mask is made for its users (`_subvector()`).
        and t.element_type != IntegerType(1)
        and ctx.layout.size_in_bits(t.element_type) * lanes < 32
        for v in vectors
    )


def _extend_in_register(
    ctx: Context, anchor: Operation, start: int, part_type: VectorType, lanes: int
) -> Value | None:
    """The piece of extension `anchor` from lane `start` where a chunk of
    `lanes` lanes of its source would be narrower than a register: each
    chunk extended from the low lanes of a source chunk of 32 bits or more
    (`zext_in_reg`, `sext_in_reg`), as LLVM's type legalization makes
    `*_EXTEND_VECTOR_INREG` of it, the source chunk's lanes past the
    vector's end the padding of its piece. None where the source is a load
    that only extensions read, whose lanes load on their own extended
    (`_chunk_by_lanes()`), or where such a chunk would cross a source
    piece."""
    if anchor.name not in (ops.I_ZExt, ops.I_SExt):
        return None
    (source,) = g.data_inputs(anchor)
    source_type = g.value_type(source)
    result_type = g.value_type(anchor.results[0])
    assert isinstance(source_type, VectorType) and isinstance(result_type, VectorType)
    if _narrowable_load(source) or _lanes(ctx, source):
        return None
    bits = ctx.layout.size_in_bits(source_type.element_type)
    source_lanes = lanes
    while source_lanes * bits < 32:
        source_lanes *= 2
    name = I_ZExtInReg if anchor.name is ops.I_ZExt else I_SExtInReg
    chunk_type = VectorType(result_type.element_type, lanes)
    firsts = range(start, start + part_type.num_elements, lanes)
    for first in firsts:
        piece, index = _lane(ctx, anchor, source, first)
        piece_type = g.value_type(piece)
        assert isinstance(piece_type, VectorType)
        if index + source_lanes > piece_type.num_elements:
            return None
    chunks = [
        build_value(
            anchor.block,
            name,
            chunk_type,
            [_subvector(ctx, anchor, source, first, source_lanes)],
            CastProperties(),
        )
        for first in firsts
    ]
    return _concat(anchor, chunks)


def _chunk_by_lanes(
    ctx: Context,
    anchor: Operation,
    start: int,
    part_type: VectorType,
    inputs: list[Value],
) -> Value:
    """The piece of lane-wise `anchor` from lane `start`, computed lane by
    lane where its chunks would be too narrow (`_narrow_chunk()`): each
    lane of the vector operands taken out, the operation on the scalars,
    the results put into the piece."""
    name = anchor.name
    assert isinstance(name, MIOperationName)
    result_type = g.value_type(anchor.results[0])
    assert isinstance(result_type, VectorType)
    result = _constant(anchor, PoisonValue(part_type))
    for number in range(part_type.num_elements):
        lane = start + number
        if lane >= result_type.num_elements:
            break  # Padding of a widened piece.
        operands = [
            _operand_lane(ctx, anchor, v, lane)
            if isinstance(g.value_type(v), VectorType)
            else v
            for v in inputs
        ]
        state = _piece_state(ctx, anchor)
        properties = piece_properties(name, anchor)
        if state is None:
            scalar = build_value(
                anchor.block,
                name,
                result_type.element_type,
                operands,
                properties,
            )
        else:
            scalar, outgoing = build_values(
                anchor.block,
                name,
                (result_type.element_type, type_state),
                (*operands, state),
                properties,
            )
            _record_split_state(ctx, anchor, outgoing)
        result = build_value(
            anchor.block,
            ops.I_InsertElement,
            part_type,
            [result, scalar, _integer(anchor, number)],
            MIOperationProperties(),
        )
    return result


def _operand_lane(ctx: Context, anchor: Operation, value: Value, number: int) -> Value:
    """Lane `number` of an operand of a lane-wise operation: of a load that
    only extensions read, loaded on its own, as `_subvector()` loads its
    chunks, and otherwise taken out of its piece (`_extract()`)."""
    typ = g.value_type(value)
    assert isinstance(typ, VectorType)
    if _narrowable_load(value):
        return _narrowed_load(ctx, value, number, typ.element_type)
    return _extract(ctx, anchor, value, number)


def _narrowable_load(value: Value) -> bool:
    """Whether `value` is a plain load that only extensions read, which
    their chunks and lanes load on their own (`_narrowed_load()`)."""
    owner = value.owner
    return (
        isinstance(owner, Operation)
        and owner.name is ops.I_Load
        and not owner.props(MemoryAccessProperties).volatile
        and owner.props(MemoryAccessProperties).ordering is None
        and _only_extended(value)
    )


def _narrowed_load(ctx: Context, value: Value, start: int, typ: Type) -> Value:
    """The lanes of load `value` from lane `start` on as `typ`, a vector of
    those lanes or one lane's element, loaded on their own at their offset,
    once per function; `_finish_narrowed()` removes the original load once
    nothing reads it. Never past the vector's last lane."""
    owner = value.owner
    assert isinstance(owner, Operation)
    vector = g.value_type(value)
    assert isinstance(vector, VectorType)
    lanes = typ.num_elements if isinstance(typ, VectorType) else 1
    assert start + lanes <= vector.num_elements, "narrowed load past its end"
    if owner not in ctx.narrowed:
        ctx.narrowed.append(owner)
    key = (value, start, typ, owner)
    if key not in ctx.chunks:
        offset = start * ctx.layout.store_size(vector.element_type)
        address = _address(ctx, owner, g.data_inputs(owner)[0], offset)
        piece_state = _load_state(ctx, owner)
        operands = (address,)
        properties = piece_properties(
            ops.I_Load, owner, align=_alignment(ctx, owner, offset)
        )
        if piece_state is None:
            piece = build_value(owner.block, ops.I_Load, typ, operands, properties)
        else:
            piece, outgoing = build_values(
                owner.block,
                ops.I_Load,
                (typ, type_state),
                (*operands, piece_state),
                properties,
            )
            _record_split_state(ctx, owner, outgoing)
        ctx.chunks[key] = piece
    return ctx.chunks[key]


def _bits(ctx: Context, typ: Type) -> int:
    if isinstance(typ, (IntegerType, PointerType)) or typ in (
        typ_float,
        typ_double,
        typ_half,
        typ_bfloat,
    ):
        return ctx.layout.size_in_bits(typ)
    raise ValueError(f"Cannot scalarize a bitcast of {typ} lanes")


def _as_integer(anchor: Operation, value: Value, typ: IntegerType) -> Value:
    if g.value_type(value) == typ:
        return value
    name = (
        ops.I_PtrToInt
        if isinstance(g.value_type(value), PointerType)
        else ops.I_BitCast
    )
    return build_value(anchor.block, name, typ, [value], piece_properties(name, anchor))


def _bitcast_lane(
    ctx: Context, anchor: Operation, source: Value, typ: VectorType, number: int
) -> Value:
    """Lane `number` of a bitcast to `typ` that regroups bits: the source's
    lanes, a scalar source one lane, as integers, little endian; the result
    lane is the part of one wider source lane, shifted down and truncated,
    or several narrower ones, extended, shifted up and or-ed together."""
    if not ctx.layout.little_endian:
        raise ValueError("Cannot scalarize a big-endian vector bitcast")
    source_type = g.value_type(source)
    element = (
        source_type.element_type if isinstance(source_type, VectorType) else source_type
    )
    source_bits = _bits(ctx, element)
    lane_bits = _bits(ctx, typ.element_type)
    lane_type = IntegerType(lane_bits)
    first = number * lane_bits
    if lane_bits <= source_bits:
        if source_bits % lane_bits:
            raise ValueError("Cannot scalarize a bitcast of unaligned lanes")
        part = _as_integer(
            anchor,
            _get_lane(ctx, anchor, source, first // source_bits),
            IntegerType(source_bits),
        )
        if first % source_bits:
            part = build_value(
                anchor.block,
                ops.I_LShr,
                IntegerType(source_bits),
                [part, _integer(anchor, first % source_bits, source_bits)],
                piece_properties(ops.I_LShr, anchor),
            )
        if lane_bits < source_bits:
            part = build_value(
                anchor.block,
                ops.I_Trunc,
                lane_type,
                [part],
                piece_properties(ops.I_Trunc, anchor),
            )
        result = part
    else:
        if lane_bits % source_bits:
            raise ValueError("Cannot scalarize a bitcast of unaligned lanes")
        result = _integer(anchor, 0, lane_bits)
        for index in range(lane_bits // source_bits):
            part = _as_integer(
                anchor,
                _get_lane(ctx, anchor, source, first // source_bits + index),
                IntegerType(source_bits),
            )
            part = build_value(
                anchor.block,
                ops.I_ZExt,
                lane_type,
                [part],
                piece_properties(ops.I_ZExt, anchor),
            )
            if index:
                part = build_value(
                    anchor.block,
                    ops.I_Shl,
                    lane_type,
                    [part, _integer(anchor, index * source_bits, lane_bits)],
                    piece_properties(ops.I_Shl, anchor),
                )
            result = build_value(
                anchor.block,
                ops.I_Or,
                lane_type,
                [result, part],
                piece_properties(ops.I_Or, anchor),
            )
    if typ.element_type == lane_type:
        return result
    name = (
        ops.I_IntToPtr if isinstance(typ.element_type, PointerType) else ops.I_BitCast
    )
    return build_value(
        anchor.block, name, typ.element_type, [result], piece_properties(name, anchor)
    )


def _lane_call(
    ctx: Context, anchor: Operation, name: str, typ: Type, number: int
) -> Value:
    """Lane `number` of an element-wise intrinsic call: the scalar intrinsic
    `name` on that lane of each vector argument, other arguments as they
    are. The call keeps its attributes; a state it threads goes through the
    lanes in turn."""
    arguments = [_get_lane(ctx, anchor, v, number) for v in g.call_arguments(anchor)]
    return _scalar_call(ctx, anchor, name, typ, arguments, lanewise=True)


def _scalar_call(
    ctx: Context,
    anchor: Operation,
    name: str,
    typ: Type,
    arguments: list[Value],
    *,
    lanewise: bool = False,
) -> Value:
    """A call of scalar intrinsic `name` in place of vector call `anchor`,
    in its state chain. It keeps the call's attributes; those of its
    arguments only where it takes the same ones, `lanewise`."""
    attributes: dict[str, object] = {"num_arguments": len(arguments)}
    if not lanewise:
        attributes["argument_attributes"] = ()
    function_type = FunctionType(typ, tuple(g.value_type(v) for v in arguments), False)
    callee = declare_function(function_of(anchor), name, function_type)
    state = _piece_state(ctx, anchor)
    operands = [_constant(anchor, callee), *arguments]
    if state is not None:
        operands.append(state)
    built = build_call(
        anchor.block,
        typ,
        operands,
        build_call_properties(
            ops.I_BuiltinCall, {**attributes, "function_type": function_type}
        ),
    )
    piece = built.results[0]
    if state is not None:
        outgoing = built.add_result(type_state)
        _record_split_state(ctx, anchor, outgoing)
    return piece


def _scaled_lanes(ctx: Context, anchor: Operation, index: Value) -> Value | None:
    """The first index of vector GEP `anchor` already multiplied by its
    stride, where a vector form of the GEP built that product (a gather's
    byte offsets, isel/gather.py), in the GEP's block: a lane of it is
    then the lane's offset as it is, with no scalar multiply. Gram-Schmidt
    stores the lanes of the column it gathered: the stores read the
    gather's offsets instead of multiplying each index by the row's 9600
    bytes again."""
    source = anchor.props(GetElementPtrProperties).source_element_type
    assert isinstance(source, Type)
    stride = ctx.layout.alloc_size(source)
    index_type = g.value_type(index)
    if (
        stride == 1
        or not isinstance(index_type, VectorType)
        or not isinstance(index_type.element_type, IntegerType)
        or index_type.element_type.bits != ctx.layout.index_size_bits(0)
    ):
        return None
    for use in index.uses:
        if not isinstance(use, OpOperand):
            continue
        reader = use.owner
        if (
            reader.name is not ops.I_Mul
            or reader.block is not anchor.block
            or g.value_type(reader.results[0]) != index_type
        ):
            continue
        other = [v for v in g.data_inputs(reader) if v is not index]
        if len(other) == 1 and splat_constant(other[0]) == stride:
            return reader.results[0]
    return None


def _gep(
    ctx: Context,
    anchor: Operation,
    inputs: list[Value],
    typ: Type,
    uniform: list[bool] | None = None,
    *,
    scaled_first: bool = False,
) -> Value:
    """One lane of a vector GEP from the lanes of its operands. The scalar
    operands, the same in every lane (`uniform`), are added first: their
    sum is then one value that every lane shares, outside the loop where
    they are invariant, and each lane adds its own part to it in its
    address mode (Polybench's column walks: the column's offset, then
    each row's)."""
    assert isinstance(typ, PointerType)
    base = inputs[0]
    current = anchor.props(GetElementPtrProperties).source_element_type
    assert isinstance(current, Type)
    ctx.layout.alloc_size(current)
    bits = ctx.layout.index_size_bits(typ.address_space_id)
    index_type = IntegerType(bits)
    # The terms of the lane's own operands, added after the shared ones.
    lanes: list[Value] = []
    for position, index in enumerate(inputs[1:]):
        if position == 0:
            stride = ctx.layout.alloc_size(current)
        elif isinstance(current, StructType):
            field = g.int_constant(index)
            assert field is not None and g.value_type(index) == IntegerType(32)
            assert 0 <= field < len(current.element_types)
            base = _address(
                ctx,
                anchor,
                base,
                ctx.layout.struct_layout(current).field_offsets[field],
            )
            current = current.element_types[field]
            continue
        elif isinstance(current, (ArrayType, VectorType)):
            container = current
            current = current.element_type
            stride = (
                ctx.layout.store_size(current)
                if isinstance(container, VectorType)
                else ctx.layout.alloc_size(current)
            )
            if (
                isinstance(container, VectorType)
                and isinstance(current, IntegerType)
                and current.bits % 8
            ):
                raise ValueError("GEP vector element is not byte-addressable")
        else:
            raise ValueError("GEP index descends into a non-aggregate type")
        source_type = g.value_type(index)
        assert isinstance(source_type, IntegerType)
        if source_type.bits != bits:
            name = ops.I_SExt if source_type.bits < bits else ops.I_Trunc
            index = build_value(
                anchor.block, name, index_type, [index], CastProperties()
            )
        if stride != 1 and not (position == 0 and scaled_first):
            index = build_value(
                anchor.block,
                ops.I_Mul,
                index_type,
                [index, _integer(anchor, stride, bits)],
                BinOpProperties(),
            )
        if uniform is not None and not uniform[position + 1]:
            lanes.append(index)
            continue
        base = build_value(
            anchor.block, I_PtrAdd, typ, [base, index], MIOperationProperties()
        )
    for index in lanes:
        base = build_value(
            anchor.block, I_PtrAdd, typ, [base, index], MIOperationProperties()
        )
    return base


def _lane(
    ctx: Context, anchor: Operation, value: Value, number: int
) -> tuple[Value, int]:
    typ = g.value_type(value)
    assert isinstance(typ, VectorType)
    parts = _piece_types(ctx, typ)
    if not 0 <= number < sum(_lanes_of(t) for t in parts):
        return _constant(anchor, PoisonValue(parts[0])), 0
    for index, part_type in enumerate(parts):
        assert isinstance(part_type, VectorType)
        if number < part_type.num_elements:
            return _get_piece(ctx, value, index), number
        number -= part_type.num_elements
    raise AssertionError("Invalid vector lane")


def _only_extended(value: Value) -> bool:
    """Whether every use of `value` is an integer extension of it."""
    return bool(value.uses) and all(
        isinstance(use, OpOperand) and use.owner.name in (ops.I_SExt, ops.I_ZExt)
        for use in value.uses
    )


def _only_extracted(value: Value) -> bool:
    """Whether every use of `value` extracts a constant lane."""
    return bool(value.uses) and all(
        isinstance(use, OpOperand)
        and use.owner.name is ops.I_ExtractElement
        and use.number == 0
        and g.int_constant(g.data_inputs(use.owner)[1]) is not None
        for use in value.uses
    )


def _extract(ctx: Context, anchor: Operation, value: Value, number: int) -> Value:
    """Lane `number` of `value`, which is made as pieces, taken out of the
    piece that holds it in front of `anchor`."""
    owner = value.owner
    if (
        _split_type(ctx, value)
        and isinstance(owner, Operation)
        and owner.name is ops.I_Load
        and _only_extracted(value)
    ):
        # A split load whose lanes are only extracted loads them one by one,
        # as unrolling would: one access each instead of a vector load and a
        # shift and move per lane.
        typ = g.value_type(value)
        assert isinstance(typ, VectorType)
        if not 0 <= number < typ.num_elements:
            return _constant(anchor, PoisonValue(typ.element_type))
        key = (value, -1 - number, True)
        if key not in ctx.cache:
            offset = number * ctx.layout.store_size(typ.element_type)
            address = _address(ctx, owner, g.data_inputs(owner)[0], offset)
            piece_state = _load_state(ctx, owner)
            operands = (address,)
            properties = piece_properties(
                ops.I_Load, owner, align=_alignment(ctx, owner, offset)
            )
            if piece_state is None:
                piece = build_value(
                    owner.block, ops.I_Load, typ.element_type, operands, properties
                )
            else:
                piece, outgoing = build_values(
                    owner.block,
                    ops.I_Load,
                    (typ.element_type, type_state),
                    (*operands, piece_state),
                    properties,
                )
                _record_split_state(ctx, owner, outgoing)
            ctx.cache[key] = piece
        return ctx.cache[key]
    piece, index = _lane(ctx, anchor, value, number)
    typ = g.value_type(piece)
    assert isinstance(typ, VectorType)
    return build_value(
        anchor.block,
        ops.I_ExtractElement,
        typ.element_type,
        [piece, _integer(anchor, index)],
        MIOperationProperties(),
    )


def _shuffle(ctx: Context, anchor: Operation, lanes: range | None = None) -> Value:
    """Result lanes `lanes` (all of them by default) of shuffle `anchor`,
    from the pieces of its inputs; where the policy narrows the shuffle
    (`narrow_lanes()`), chunk by chunk from chunks of its inputs, the
    result chunks put together."""
    mask = g.vector_mask(anchor.results[0])
    assert mask is not None
    inputs = g.data_inputs(anchor)
    source_type = g.value_type(inputs[0])
    assert isinstance(source_type, VectorType)
    full_type = g.value_type(anchor.results[0])
    assert isinstance(full_type, VectorType)
    if lanes is None:
        lanes = range(full_type.num_elements)
    narrow = ctx.policy.narrow_lanes(anchor, ctx.layout)
    if narrow is not None and len(lanes) > narrow:
        return _concat(
            anchor,
            [
                _shuffle(ctx, anchor, range(first, first + narrow))
                for first in range(lanes.start, lanes.stop, narrow)
            ],
        )
    # Lanes past the result's own are padding of a widened piece.
    mask = tuple(mask[i] if i < len(mask) else None for i in lanes)
    selected = [
        None
        if i is None
        else _narrow_lane(
            ctx,
            anchor,
            inputs[i // source_type.num_elements],
            i % source_type.num_elements,
            narrow,
        )
        for i in mask
    ]
    sources = list(dict.fromkeys(item[0] for item in selected if item is not None))
    typ = VectorType(full_type.element_type, len(lanes))
    widened = _widen_sources(anchor, sources, typ)
    if widened is not None:
        selected = [
            None if item is None else (widened[item[0]], item[1]) for item in selected
        ]
        sources = list(dict.fromkeys(widened.values()))
    if 1 <= len(sources) <= 2 and all(
        g.value_type(v) == g.value_type(sources[0]) for v in sources
    ):
        a, b = sources[0], sources[-1]
        at = g.value_type(a)
        assert isinstance(at, VectorType)
        indices = [
            UndefValue(IntegerType(32))
            if item is None
            else ConstantInt(
                IntegerType(32),
                item[1] + (at.num_elements if item[0] is not a else 0),
            )
            for item in selected
        ]
        new_mask = _constant(
            anchor,
            ConstantVector(VectorType(IntegerType(32), len(indices)), indices),
        )
        return build_value(
            anchor.block,
            ops.I_ShuffleVector,
            typ,
            [a, b, new_mask],
            MIOperationProperties(),
        )
    transposed = _transpose(ctx, anchor, selected, typ)
    if transposed is not None:
        return transposed
    if ctx.policy.stride_trees() and narrow is None:
        tree = _stride_tree(ctx, anchor, mask, lanes.start, typ)
        if tree is not None:
            return tree
    if sources and all(g.value_type(v) == typ for v in sources):
        # More sources of the result's own type: fold them in one at a time,
        # each shuffle keeping what the previous ones placed.
        return _fold_sources(anchor, selected, sources, typ)
    result = _constant(anchor, PoisonValue(typ))
    for number, item in enumerate(selected):
        if item is None:
            continue
        element = _extract(ctx, anchor, *item)
        result = build_value(
            anchor.block,
            ops.I_InsertElement,
            typ,
            [result, element, _integer(anchor, number)],
            MIOperationProperties(),
        )
    return result


def _widen_sources(
    anchor: Operation, sources: list[Value], typ: VectorType
) -> dict[Value, Value] | None:
    """Sources of a shuffle's piece that differ only in their lane counts,
    the short last piece of a widened vector among whole ones, each as a
    vector of the most lanes among them and `typ`, lanes past its own
    undefined: a shuffle within its register, so that one shuffle of two
    sources, or a fold of more, takes them, rather than lane by lane. None
    where they differ in more or already agree, and for a piece of two
    lanes, which lane by lane takes as few instructions."""
    types = [g.value_type(v) for v in sources]
    if (
        len(sources) < 2
        or typ.num_elements < 4
        or not all(
            isinstance(t, VectorType) and t.element_type == typ.element_type
            for t in types
        )
    ):
        return None
    lanes = max(typ.num_elements, *(t.num_elements for t in types))  # ty: ignore[unresolved-attribute]
    if all(t.num_elements == lanes for t in types):  # ty: ignore[unresolved-attribute]
        return None
    wide = VectorType(typ.element_type, lanes)
    index = IntegerType(32)
    widened: dict[Value, Value] = {}
    for value, t in zip(sources, types, strict=True):
        assert isinstance(t, VectorType)
        if t.num_elements == lanes:
            widened[value] = value
            continue
        mask = [
            ConstantInt(index, i) if i < t.num_elements else UndefValue(index)
            for i in range(lanes)
        ]
        widened[value] = build_value(
            anchor.block,
            ops.I_ShuffleVector,
            wide,
            [
                value,
                _constant(anchor, PoisonValue(t)),
                _constant(anchor, ConstantVector(VectorType(index, lanes), mask)),
            ],
            MIOperationProperties(),
        )
    return widened


def _narrow_lane(
    ctx: Context, anchor: Operation, value: Value, number: int, narrow: int | None
) -> tuple[Value, int]:
    """The piece of `value` that holds lane `number` and the lane's index in
    it (`_lane()`), or with `narrow` lanes at a time the chunk of that many
    lanes that holds it."""
    if narrow is None:
        return _lane(ctx, anchor, value, number)
    typ = g.value_type(value)
    assert isinstance(typ, VectorType)
    first = number - number % narrow
    return _subvector(ctx, anchor, value, first, min(narrow, typ.num_elements)), (
        number - first
    )


def _transpose(
    ctx: Context,
    anchor: Operation,
    selected: list[tuple[Value, int] | None],
    typ: VectorType,
) -> Value | None:
    """A shuffle that takes lane k of a different source for each of its
    lanes, as a column of a transpose: a tree of interleaves, each of the
    low or high halves of two values, units of one lane first, then of two
    and so on (`punpckl`/`punpckh` of words or dwords, then of the wider
    units), as LLVM lowers the strided shuffles of a transpose. The sources
    are vectors of one type with as many lanes as the result or a multiple
    of that, and the tree works at their width; with more, the result is
    the unit of the last level that holds the column. Where the target's
    interleaves work within parts of a register (`interleave_lanes()`), the
    levels below a part interleave within each part, so that each part of
    a value holds a column of its own, and the levels above join parts.
    The columns of one transpose share the interleaves of each level, so
    its shuffles take a few instructions per result rather than several
    per lane. None for any other shuffle."""
    lanes = typ.num_elements
    if lanes < 2 or lanes & (lanes - 1) or len(selected) != lanes:
        return None
    items = [item for item in selected if item is not None]
    values = [value for value, _ in items]
    positions = {position for _, position in items}
    if len(items) != lanes or len(set(values)) != lanes or len(positions) != 1:
        return None
    source = g.value_type(values[0])
    if (
        not isinstance(source, VectorType)
        or source.element_type != typ.element_type
        or any(g.value_type(value) != source for value in values)
        or source.num_elements % lanes
        or source.num_elements & (source.num_elements - 1)
    ):
        return None
    width = source.num_elements
    part = min(width, ctx.policy.interleave_lanes(source))
    element = source.element_type
    # A unit of several lanes is one integer lane of its width where one
    # fits, so that selection sees the interleave of dwords or qwords.
    bits = (
        _bits(ctx, element)
        if isinstance(element, IntegerType) or element in (typ_float, typ_double)
        else None
    )
    # The first lane of the unit that holds the column, in every value.
    (position,) = positions
    index_type = IntegerType(32)
    unit = 1
    while len(values) > 1:
        # Within parts while the units are smaller than a part, then across
        # them.
        span = part if unit < part else width
        half = span // unit // 2
        base = position - position % span
        local = position % span // unit
        high = local >= half
        level = source
        if unit > 1 and bits is not None and bits * unit <= 64:
            level = VectorType(IntegerType(bits * unit), width // unit)
        step = 1 if level is not source else unit
        count = width // unit * step
        indices: list[Constant] = []
        for start in range(0, width // unit, span // unit):
            for q in range(span // unit):
                first = (start + q // 2 + (half if high else 0)) * step
                indices.extend(
                    ConstantInt(index_type, first + t + (count if q % 2 else 0))
                    for t in range(step)
                )
        mask = ConstantVector(VectorType(index_type, count), indices)
        values = [
            build_value(
                anchor.block,
                ops.I_ShuffleVector,
                level,
                [
                    _recast(anchor, values[i], level),
                    _recast(anchor, values[i + 1], level),
                    _constant(anchor, mask),
                ],
                MIOperationProperties(),
            )
            for i in range(0, len(values), 2)
        ]
        # Unit `local` of a half is unit `local % half` of twice the lanes.
        position = base + local % half * 2 * unit
        unit *= 2
    values[0] = _recast(anchor, values[0], source)
    if width == lanes:
        return values[0]
    mask = ConstantVector(
        VectorType(index_type, lanes),
        [ConstantInt(index_type, position + t) for t in range(lanes)],
    )
    return build_value(
        anchor.block,
        ops.I_ShuffleVector,
        typ,
        [values[0], _constant(anchor, PoisonValue(source)), _constant(anchor, mask)],
        MIOperationProperties(),
    )


_STRIDE = 4


def _stride_tree(
    ctx: Context,
    anchor: Operation,
    mask: tuple[int | None, ...],
    start: int,
    typ: VectorType,
) -> Value | None:
    """A piece of a stride-4 shuffle from pieces of the result's type as a
    tree of shuffles of two: of one field of four pieces, the even or odd
    lanes of pairs and then of their results (UZP), as LLVM's
    `InterleavedAccess` takes a field apart; of four fields interleaved,
    the low or high halves of pairs interleaved and then of their results
    (ZIP). `mask` holds the piece's lanes of the shuffle's inputs, poison
    lanes matching any, the piece starting at lane `start` of the result;
    each level's shuffles are the same for all the pieces that need them.
    Three shuffles instead of one insert per lane: only for pieces of more
    than three lanes. None for other shuffles."""
    lanes = typ.num_elements
    defined = [(t, k) for t, k in enumerate(mask) if k is not None]
    if lanes <= _STRIDE - 1 or len(defined) < _STRIDE:
        return None
    t0, k0 = defined[0]
    base = k0 - _STRIDE * t0
    if all(k == base + _STRIDE * t for t, k in defined) and base >= 0:
        # One field: the window of four pieces that holds its lanes.
        first = base // lanes
        offset = base - first * lanes
        pieces = _stride_pieces(ctx, anchor, range(first, first + _STRIDE), typ)
        if offset >= _STRIDE or pieces is None:
            return None
        values = pieces
        level = 0
        while len(values) > 1:
            part = offset >> level & 1
            values = [
                _pair(
                    anchor,
                    typ,
                    values[i],
                    values[i + 1],
                    [2 * t + part for t in range(lanes)],
                )
                for i in range(0, len(values), 2)
            ]
            level += 1
        return values[0]
    # Four fields: lane t is element (start + t) // 4 of field (start + t) % 4,
    # each field beginning at a piece.
    if start % _STRIDE:
        return None
    fields: dict[int, int] = {}
    for t, k in defined:
        field, element = (start + t) % _STRIDE, (start + t) // _STRIDE
        if fields.setdefault(field, k - element) != k - element:
            return None
    if any(begin % lanes for begin in fields.values()):
        return None
    element = start // _STRIDE
    present = {
        field: _stride_pieces(ctx, anchor, range(n, n + 1), typ)
        for field, begin in fields.items()
        for n in ((begin + element) // lanes,)
    }
    if any(piece is None for piece in present.values()):
        return None
    any_piece = next(iter(present.values()))
    assert any_piece is not None
    sources = [(present.get(field) or any_piece)[0] for field in range(_STRIDE)]
    local = element % lanes
    # The outer level interleaves the even and the odd fields, each of
    # those the halves of its two fields that hold the piece's elements.
    inner = local - local % (lanes // 2)
    low, high = inner // (lanes // 2), (local - inner) // (lanes // _STRIDE)
    zip_low = _zip_indices(lanes, low)
    even = _pair(anchor, typ, sources[0], sources[2], zip_low)
    odd = _pair(anchor, typ, sources[1], sources[3], zip_low)
    return _pair(anchor, typ, even, odd, _zip_indices(lanes, high))


def _zip_indices(lanes: int, half: int) -> list[int]:
    """The mask of two pieces of `lanes` lanes that interleaves their low
    (`half` 0) or high halves."""
    return [(i % 2) * lanes + i // 2 + half * lanes // 2 for i in range(lanes)]


def _stride_pieces(
    ctx: Context, anchor: Operation, numbers: range, typ: VectorType
) -> list[Value] | None:
    """Pieces `numbers` of the concatenated inputs of shuffle `anchor`, or
    None where one is not a whole piece of type `typ`."""
    inputs = g.data_inputs(anchor)
    source_type = g.value_type(inputs[0])
    assert isinstance(source_type, VectorType)
    count = source_type.num_elements
    lanes = typ.num_elements
    pieces: list[Value] = []
    for number in numbers:
        first = number * lanes
        if first + lanes > 2 * count or first % count + lanes > count:
            return None
        piece, index = _lane(ctx, anchor, inputs[first // count], first % count)
        if index or g.value_type(piece) != typ:
            return None
        pieces.append(piece)
    return pieces


def _pair(
    anchor: Operation, typ: VectorType, a: Value, b: Value, indices: list[int]
) -> Value:
    """A shuffle of two pieces of type `typ`."""
    index_type = IntegerType(32)
    mask = ConstantVector(
        VectorType(index_type, len(indices)),
        [ConstantInt(index_type, i) for i in indices],
    )
    return build_value(
        anchor.block,
        ops.I_ShuffleVector,
        typ,
        [a, b, _constant(anchor, mask)],
        MIOperationProperties(),
    )


def _recast(anchor: Operation, value: Value, typ: VectorType) -> Value:
    """`value` bitcast to `typ`, unless it has that type."""
    if g.value_type(value) == typ:
        return value
    return build_value(
        anchor.block,
        ops.I_BitCast,
        typ,
        [value],
        piece_properties(ops.I_BitCast, anchor),
    )


def _fold_sources(
    anchor: Operation,
    selected: list[tuple[Value, int] | None],
    sources: list[Value],
    typ: VectorType,
) -> Value:
    """A shuffle from more than two sources of type `typ`, as shuffles of
    two: the lanes of the first two sources, then of each further one
    together with those placed so far."""
    lanes = typ.num_elements
    index_type = IntegerType(32)

    def mask(indices: list[int | None]) -> Value:
        return _constant(
            anchor,
            ConstantVector(
                VectorType(index_type, lanes),
                [
                    UndefValue(index_type) if i is None else ConstantInt(index_type, i)
                    for i in indices
                ],
            ),
        )

    first, second = sources[0], sources[1]
    indices: list[int | None] = []
    for item in selected:
        if item is None or item[0] not in (first, second):
            indices.append(None)
        else:
            indices.append(item[1] + (lanes if item[0] is second else 0))
    result = build_value(
        anchor.block,
        ops.I_ShuffleVector,
        typ,
        [first, second, mask(indices)],
        MIOperationProperties(),
    )
    placed = {first, second}
    for source in sources[2:]:
        indices = []
        for number, item in enumerate(selected):
            if item is None:
                indices.append(None)
            elif item[0] is source:
                indices.append(lanes + item[1])
            elif item[0] in placed:
                indices.append(number)
            else:
                indices.append(None)
        result = build_value(
            anchor.block,
            ops.I_ShuffleVector,
            typ,
            [result, source, mask(indices)],
            MIOperationProperties(),
        )
        placed.add(source)
    return result


def _scatter_parts(ctx: Context, operation: Operation, lanes: bool) -> None:
    base, index, stored = g.data_inputs(operation)
    index_type, data_type = g.value_type(index), g.value_type(stored)
    assert isinstance(index_type, VectorType) and isinstance(data_type, VectorType)
    props = operation.props(ScatterProperties)
    count = 1 if lanes else chunk_lanes(ctx.policy, ctx.layout, [index_type, data_type])
    state = input_state(operation)
    for first in range(0, data_type.num_elements, count):
        mask = (props.mask >> first) & ((1 << count) - 1)
        if not mask:
            continue
        if lanes:
            offset = _get_lane(ctx, operation, index, first)
            if props.scale != 1:
                offset = build_value(
                    operation.block,
                    ops.I_Mul,
                    IntegerType(64),
                    (offset, _integer(operation, props.scale, 64)),
                    BinOpProperties(),
                )
            pointer = build_value(
                operation.block,
                I_PtrAdd,
                g.value_type(base),
                (base, offset),
                MIOperationProperties(),
            )
            (state,) = build_values(
                operation.block,
                ops.I_Store,
                (type_state,),
                (_get_lane(ctx, operation, stored, first), pointer, state),
                StoreProperties(align=props.align),
            )
        else:
            (state,) = build_values(
                operation.block,
                I_Scatter,
                (type_state,),
                (
                    base,
                    _subvector(ctx, operation, index, first, count),
                    _subvector(ctx, operation, stored, first, count),
                    state,
                ),
                ScatterProperties(scale=props.scale, align=props.align, mask=mask),
            )
        _record_split_state(ctx, operation, state)


def _rewrite(ctx: Context, operation: Operation) -> None:
    name = operation.name
    inputs = g.data_inputs(operation)
    lanes = operation in ctx.unrolled
    result: Value
    if name is I_Scatter:
        _scatter_parts(ctx, operation, lanes)
        return
    if masked_kind(operation) is MaskedKind.STORE:
        assert not lanes
        *_, vector_type = masked_parts(operation)
        offset = 0
        for n, part_type in enumerate(_part_types(ctx, vector_type, False)):
            _masked_part(ctx, operation, n, part_type, offset)
            offset += ctx.layout.store_size(part_type)
        return
    if name is ops.I_Store:
        vector, ptr = inputs
        vector_type = g.value_type(vector)
        assert isinstance(vector_type, VectorType)
        state = optional_input_state(operation)
        assert state is not None
        offset = 0
        start = 0
        for n, part_type in enumerate(_part_types(ctx, vector_type, lanes)):
            part = (
                _get_lane(ctx, operation, vector, n)
                if lanes
                else _get_piece(ctx, vector, n)
            )
            state = _store_part(
                ctx,
                operation,
                part,
                ptr,
                offset,
                vector_type.num_elements - start,
                state,
                _alignment(ctx, operation, 0),
            )
            offset += ctx.layout.store_size(part_type)
            start += _lanes_of(part_type)
        return
    typ = g.value_type(operation.results[0])
    if name is ops.I_ExtractElement and operation in ctx.stacked:
        result = _stack_extract(ctx, operation, lanes)
    elif name is ops.I_ExtractElement:
        result = _get_lane(ctx, operation, inputs[0], _index(inputs[1]))
    elif isinstance(typ, VectorType) and _split(ctx, operation.results[0]):
        # Users take the parts they need. Unrolled operations, and those in
        # the state chain other than loads, make them all, so that each
        # part keeps its turn.
        if lanes or (
            optional_input_state(operation) is not None and name is not ops.I_Load
        ):
            for n in range(len(_part_types(ctx, typ, lanes))):
                _piece(ctx, operation.results[0], n, lanes)
        return
    elif operation in ctx.stacked:
        # An insert whose result stays whole.
        result = _stack_insert(ctx, operation, False)[0]
    elif not lanes and name is ops.I_ShuffleVector:
        result = _shuffle(ctx, operation)
    elif isinstance(typ, VectorType):
        # A result of one piece from split operands.
        assert not lanes
        result = _chunked(ctx, operation, 0, typ)
    elif name is ops.I_BuiltinCall and not lanes:
        result = _reduce_pieces(ctx, operation)
    elif name is ops.I_BuiltinCall:
        vector = g.call_arguments(operation)[0]
        vector_type = g.value_type(vector)
        assert isinstance(vector_type, VectorType)
        kind = operation.props(BuiltinCallProperties).callee_name.split(".")[3]
        result = _get_lane(ctx, operation, vector, 0)
        for n in range(1, vector_type.num_elements):
            lane = _get_lane(ctx, operation, vector, n)
            if kind in _MINMAX_REDUCTIONS:
                assert isinstance(typ, IntegerType)
                result = _scalar_call(
                    ctx, operation, f"llvm.{kind}.i{typ.bits}", typ, [result, lane]
                )
            else:
                result = build_value(
                    operation.block,
                    _REDUCTIONS[kind],
                    typ,
                    [result, lane],
                    piece_properties(_REDUCTIONS[kind], operation),
                )
    elif name is ops.I_BitCast:
        result = _scalarized_bitcast(ctx, operation, inputs[0], typ)
    else:
        raise ValueError(f"Cannot legalize vector user {name.name}")
    replace_uses_with(operation.results[0], result)


def _scalarized_bitcast(
    ctx: Context, operation: Operation, vector: Value, typ: Type
) -> Value:
    """A vector bitcast to the integer `typ`, lane by lane: each lane, a
    floating-point one through an integer of its width, zero-extended,
    shifted to its place (lane 0 lowest, little-endian) and or-ed in.
    Full LTO leaves `bitcast <12 x double> to i768` that a shift and a
    truncation then take two lanes from (n-body). A floating-point `typ`
    is that integer of its width, bitcast (`bitcast <2 x i16> to float`
    where the target splits `<2 x i16>`)."""
    vt = g.value_type(vector)
    if is_floating_point_type(typ):
        bits = _scalarized_bitcast(
            ctx, operation, vector, IntegerType(float_type_bits(typ))
        )
        return build_value(
            operation.block,
            ops.I_BitCast,
            typ,
            [bits],
            piece_properties(ops.I_BitCast, operation),
        )
    if not (
        ctx.layout.little_endian
        and isinstance(vt, VectorType)
        and isinstance(typ, IntegerType)
    ):
        raise ValueError("Cannot scalarize this vector-to-scalar bitcast")
    element = vt.element_type
    if isinstance(element, IntegerType):
        width = element.bits
    elif is_floating_point_type(element):
        width = float_type_bits(element)
    else:
        raise ValueError("Cannot scalarize this vector-to-scalar bitcast")
    lane_type = IntegerType(width)
    result = _integer(operation, 0, typ.bits)
    for n in range(vt.num_elements):
        part = _get_lane(ctx, operation, vector, n)
        if not isinstance(element, IntegerType):
            part = build_value(
                operation.block,
                ops.I_BitCast,
                lane_type,
                [part],
                piece_properties(ops.I_BitCast, operation),
            )
        if width != typ.bits:
            part = build_value(
                operation.block,
                ops.I_ZExt,
                typ,
                [part],
                piece_properties(ops.I_ZExt, operation),
            )
        if n:
            part = build_value(
                operation.block,
                ops.I_Shl,
                typ,
                [part, _integer(operation, n * width, typ.bits)],
                piece_properties(ops.I_Shl, operation),
            )
        result = build_value(
            operation.block,
            ops.I_Or,
            typ,
            [result, part],
            piece_properties(ops.I_Or, operation),
        )
    return result


def _stack_slot(ctx: Context, typ: VectorType) -> tuple[Value, int]:
    """A new stack slot for a vector of `typ` in the entry block, and its
    alignment: the vector's, at most the stack's."""
    align = ctx.layout.abi_alignment(typ)
    if ctx.layout.stack_alignment is not None:
        align = min(align, ctx.layout.stack_alignment)
    anchor = ctx.function.entry().operations[0]
    slot = build_value(
        anchor.block,
        ops.I_Alloca,
        PointerType(ctx.layout.alloca_address_space),
        [_integer(anchor, 1)],
        ops.AllocaProperties(allocated_type=typ, align=align),
    )
    return slot, align


def _stack_store(
    ctx: Context, operation: Operation, lanes: bool
) -> tuple[Value, int, Value, Value]:
    """Store the vector `operation` indexes into a new stack slot, part by
    part in the form `lanes` gives, in front of `operation`: the slot, its
    alignment, the address of the lane at the index, clamped to the lanes as
    LLVM's `clampDynamicVectorIndex()` does, and the state after the stores.
    The slot is the operation's alone, so the accesses go in a chain of
    their own from the block's state."""
    inputs = g.data_inputs(operation)
    vector, index = inputs[0], inputs[-1]
    typ = g.value_type(vector)
    assert isinstance(typ, VectorType)
    slot, align = _stack_slot(ctx, typ)
    state = operation.block.arguments[0]
    assert state.type is type_state
    offset = start = 0
    for n, part_type in enumerate(_part_types(ctx, typ, lanes)):
        part = (
            _get_lane(ctx, operation, vector, n)
            if lanes
            else _get_piece(ctx, vector, n)
        )
        # The slot holds a whole padded piece: no need to leave its padding
        # out.
        whole = offset + ctx.layout.store_size(part_type) <= ctx.layout.alloc_size(typ)
        state = _store_part(
            ctx,
            operation,
            part,
            slot,
            offset,
            _lanes_of(part_type) if whole else typ.num_elements - start,
            state,
            align,
        )
        offset += ctx.layout.store_size(part_type)
        start += _lanes_of(part_type)
    index_type = g.value_type(index)
    assert isinstance(index_type, IntegerType)
    last = _integer(operation, typ.num_elements - 1, index_type.bits)
    if typ.num_elements & (typ.num_elements - 1) == 0:
        index = build_value(
            operation.block, ops.I_And, index_type, [index, last], BinOpProperties()
        )
    else:
        below = build_value(
            operation.block,
            ops.I_ICmp,
            IntegerType(1),
            [index, last],
            CompareProperties(pred=Predicate.ULT),
        )
        index = build_value(
            operation.block,
            ops.I_Select,
            index_type,
            [below, index, last],
            SelectProperties(),
        )
    bits = ctx.layout.index_size_bits(ctx.layout.alloca_address_space)
    if index_type.bits != bits:
        name = ops.I_ZExt if index_type.bits < bits else ops.I_Trunc
        index = build_value(
            operation.block, name, IntegerType(bits), [index], CastProperties()
        )
    size = ctx.layout.store_size(typ.element_type)
    if size != 1:
        index = build_value(
            operation.block,
            ops.I_Mul,
            IntegerType(bits),
            [index, _integer(operation, size, bits)],
            BinOpProperties(),
        )
    address = build_value(
        operation.block,
        I_PtrAdd,
        g.value_type(slot),
        [slot, index],
        MIOperationProperties(),
    )
    return slot, align, address, state


def _stack_extract(ctx: Context, operation: Operation, lanes: bool) -> Value:
    """An `extractelement` at a variable index: the vector stored to a stack
    slot, the lane loaded from it (LLVM's
    `ExpandExtractFromVectorThroughStack()`)."""
    _, align, address, state = _stack_store(ctx, operation, lanes)
    typ = g.value_type(operation.results[0])
    piece, outgoing = build_values(
        operation.block,
        ops.I_Load,
        (typ, type_state),
        (address, state),
        LoadProperties(align=gcd(align, ctx.layout.store_size(typ))),
    )
    _record_split_state(ctx, operation, outgoing)
    return piece


def _stack_insert(ctx: Context, operation: Operation, lanes: bool) -> list[Value]:
    """The parts of an `insertelement` at a variable index: the vector
    stored to a stack slot, the lane stored over it, and the vector loaded
    back in the form `lanes` gives (LLVM's
    `ExpandInsertToVectorThroughStack()`)."""
    if operation in ctx.stack_parts:
        return ctx.stack_parts[operation]
    slot, align, address, state = _stack_store(ctx, operation, lanes)
    lane = g.data_inputs(operation)[1]
    (state,) = build_values(
        operation.block,
        ops.I_Store,
        (type_state,),
        (lane, address, state),
        StoreProperties(align=gcd(align, ctx.layout.store_size(g.value_type(lane)))),
    )
    _record_split_state(ctx, operation, state)
    typ = g.value_type(operation.results[0])
    assert isinstance(typ, VectorType)
    parts: list[Value] = []
    offset = start = 0
    for part_type in _part_types(ctx, typ, lanes):
        whole = offset + ctx.layout.store_size(part_type) <= ctx.layout.alloc_size(typ)
        parts.append(
            _load_part(
                ctx,
                operation,
                slot,
                offset,
                part_type,
                _lanes_of(part_type) if whole else typ.num_elements - start,
                state,
                align,
            )
        )
        offset += ctx.layout.store_size(part_type)
        start += _lanes_of(part_type)
    ctx.stack_parts[operation] = parts
    return parts


def _identity(kind: str, bits: int) -> int:
    """The value reduction `kind` of `bits`-bit lanes leaves unchanged, as a
    signed `ConstantInt` value."""
    if kind in ("add", "or", "xor", "umax"):
        return 0
    if kind in ("and", "umin"):
        return -1
    if kind == "mul":
        return 1
    if kind == "smax":
        return -(1 << (bits - 1))
    assert kind == "smin"
    return (1 << (bits - 1)) - 1


def _reduce_pieces(ctx: Context, operation: Operation) -> Value:
    """A reduction of a split vector: its pieces combined lane by lane with
    the reduction's operation, then the reduction of what is left, which the
    target reduces in one register."""
    vector = g.call_arguments(operation)[0]
    vector_type = g.value_type(vector)
    assert isinstance(vector_type, VectorType)
    name = operation.props(BuiltinCallProperties).callee_name
    kind = name.split(".")[3]
    typ = g.value_type(operation.results[0])
    parts = _piece_types(ctx, vector_type)
    pieces = [_get_piece(ctx, vector, n) for n in range(len(parts))]
    # The padding of a widened vector must not change the result: fill it
    # with the reduction's identity, as LLVM's WidenVecOp_VECREDUCE does.
    padding = sum(_lanes_of(t) for t in parts) - vector_type.num_elements
    if padding:
        last = g.value_type(pieces[-1])
        assert isinstance(last, VectorType)
        element = last.element_type
        assert isinstance(element, IntegerType)
        width = last.num_elements
        neutral = _constant(
            operation,
            ConstantVector(
                last, [ConstantInt(element, _identity(kind, element.bits))] * width
            ),
        )
        pieces[-1] = _shuffle_of(
            operation,
            pieces[-1],
            neutral,
            [i if i < width - padding else width + i for i in range(width)],
        )
    first_type = g.value_type(pieces[0])
    whole = [p for p in pieces if g.value_type(p) == first_type]
    rest = [p for p in pieces if g.value_type(p) != first_type]
    combined = whole[0]
    for piece in whole[1:]:
        if kind in _MINMAX_REDUCTIONS:
            assert isinstance(first_type, VectorType)
            combined = _scalar_call(
                ctx,
                operation,
                f"llvm.{kind}.v{first_type.num_elements}i{first_type.element_type.bits}",  # ty: ignore[unresolved-attribute]
                first_type,
                [combined, piece],
                lanewise=True,
            )
        else:
            combined = build_value(
                operation.block,
                _REDUCTIONS[kind],
                first_type,
                [combined, piece],
                piece_properties(_REDUCTIONS[kind], operation),
            )
    result = None
    for piece in [combined, *rest]:
        piece_type = g.value_type(piece)
        assert isinstance(piece_type, VectorType)
        reduced = _scalar_call(
            ctx,
            operation,
            re.sub(r"\.v\d+", f".v{piece_type.num_elements}", name),
            typ,
            [piece],
            lanewise=True,
        )
        if result is None:
            result = reduced
        elif kind in _MINMAX_REDUCTIONS:
            assert isinstance(typ, IntegerType)
            result = _scalar_call(
                ctx, operation, f"llvm.{kind}.i{typ.bits}", typ, [result, reduced]
            )
        else:
            result = build_value(
                operation.block,
                _REDUCTIONS[kind],
                typ,
                [result, reduced],
                piece_properties(_REDUCTIONS[kind], operation),
            )
    assert result is not None
    return result


def _run(ctx: Context, component: list[Operation], arguments: list[Value]) -> bool:
    affected = [op for op in component if _affected(ctx, op)]
    arguments = [arg for arg in arguments if _split(ctx, arg)]
    if not affected and not arguments:
        return False
    for argument in arguments:
        if argument.owner in (ctx.function.entry(), ctx.function.blocks[-1]):
            raise ValueError("Vector ABI values cannot be scalarized or split")
    for operation in affected:
        problem = _problem(ctx, operation, operation in ctx.unrolled)
        if problem is not None:
            raise ValueError(problem)
    # Publish all block argument parts before following any loop backedge.
    for argument in arguments:
        assert isinstance(argument.owner, Block)
        typ = g.value_type(argument)
        assert isinstance(typ, VectorType)
        lanes = argument in ctx.lane_arguments
        for n, part_type in enumerate(_part_types(ctx, typ, lanes)):
            ctx.cache[argument, n, lanes] = argument.owner.add_argument(
                LLVMValueType(part_type)
            )
    for argument in arguments:
        typ = g.value_type(argument)
        assert isinstance(typ, VectorType)
        assert isinstance(argument.owner, Block)
        lanes = argument in ctx.lane_arguments
        for edge in argument.owner.ins:
            old = edge.operands[argument.number].value
            for n in range(len(_part_types(ctx, typ, lanes))):
                edge.add_operand(
                    _get_lane(ctx, edge.source.operations[-1], old, n)
                    if lanes
                    else _get_piece(ctx, old, n)
                )
    for operation in affected:
        _rewrite(ctx, operation)
    _reassemble_for_others(ctx, affected, arguments)
    for operation in affected:
        states = [r for r in operation.results if r.type is type_state]
        if states:
            assert len(states) == 1
            outputs = ctx.states.get(operation, ())
            parallel = _parallel_load(ctx, operation) and operation.name in (
                ops.I_Load,
                I_Gather,
            )
            replacement = join_states(
                operation.block,
                outputs if parallel else outputs[-1:],
                fallback=optional_input_state(operation),
            )
            replace_uses_with(states[0], replacement)
    # Disconnect the old graph before removing vector arguments and cycles,
    # with the compares whose chunks their extensions made.
    for operation in affected:
        remove_operands(operation, 0, len(operation.operands))
    compares = [
        op
        for op in component
        if op not in ctx.unrolled
        and _mask_compare(op)
        and not any(r.uses for r in op.results)
        and any(_split(ctx, v) for v in g.data_inputs(op))
    ]
    for operation in compares:
        remove_operands(operation, 0, len(operation.operands))
        invalidate_operation(operation)
    for argument in arguments:
        remove_block_argument(argument)
    assert all(not argument.uses for argument in arguments)
    for operation in affected:
        invalidate_operation(operation)
    _finish_narrowed(ctx, set(affected))
    return True


def _finish_narrowed(ctx: Context, rewritten: set[Operation]) -> None:
    """Order what came after a whole load whose chunks were loaded on their
    own after those loads too, and drop the load once nothing reads it. A
    split load is rewritten, and its state replaced, like any other."""
    for load in ctx.narrowed:
        if load in rewritten:
            continue
        chunks = ctx.states.get(load, [])
        state = state_result(load)
        uses = list(state.uses)
        if load.results[0].uses:
            replacement = join_states(load.block, [state, *chunks])
        else:
            replacement = join_states(
                load.block, chunks, fallback=optional_input_state(load)
            )
        for use in uses:
            use.set(replacement)
        if not load.results[0].uses:
            remove_operands(load, 0, len(load.operands))
            invalidate_operation(load)
    ctx.narrowed.clear()


def _check_target_intrinsics(ctx: Context, component: list[Operation]) -> None:
    """Target intrinsics stay as they are, on legal vector types only: as in
    LLVM, there is no rule to take one apart, and their signatures use only
    types that are legal where the features they need are."""
    for operation in component:
        if operation.name is not ops.I_BuiltinCall:
            continue
        name = operation.props(BuiltinCallProperties).callee_name
        if not ctx.policy.target_intrinsic(name):
            continue
        for value in (*operation.results, *g.call_arguments(operation)):
            typ = g.value_type(value) if value.type is not type_state else None
            if not isinstance(typ, VectorType):
                continue
            if typ.scalable or (
                ctx.policy.type_action(typ, ctx.layout) is not TypeAction.LEGAL
            ):
                raise ValueError(
                    f"Target intrinsic {name} takes illegal type {type_text(typ)}"
                )


def _reassemble_for_others(
    ctx: Context, affected: list[Operation], arguments: list[Value]
) -> None:
    """Give the readers that are not rewritten, operations and edges to
    arguments that stay whole, the vectors made as lanes put together."""
    rewritten = set(affected)
    replaced = set(arguments)
    values = [
        *(r for op in affected if op in ctx.unrolled for r in op.results),
        *(a for a in arguments if a in ctx.lane_arguments),
    ]
    for value in values:
        if (
            value.type is type_state
            or not isinstance(g.value_type(value), VectorType)
            or _split_type(ctx, value)
        ):
            continue
        for use in list(value.uses):
            if isinstance(use, OpOperand):
                if use.owner in rewritten:
                    continue
            else:
                assert isinstance(use, BlockEdgeOperand)
                if use.owner.dest.arguments[use.number] in replaced:
                    continue
            use.set(_get_piece(ctx, value, 0))


def _must_unroll(ctx: Context, operation: Operation) -> bool:
    """Whether `operation` has to go lane by lane: the policy unrolls it,
    or it touches a value that splits and has no form for pieces."""
    if rejects(ctx.policy, operation, ctx.layout):
        return True
    return any(
        _split_type(ctx, v)
        for v in (
            *[r for r in operation.results if r.type is not type_state],
            *_inputs(operation),
        )
    ) and (
        # A compare's extensions make its pieces (`_subvector()`).
        not _mask_compare(operation) and _problem(ctx, operation, False) is not None
    )


def _lane_count(operation: Operation) -> int:
    return max(
        (
            t.num_elements
            for v in (*operation.results, *_inputs(operation))
            if v.type is not type_state and isinstance(t := g.value_type(v), VectorType)
        ),
        default=1,
    )


def _piece_count(ctx: Context, operation: Operation) -> int:
    return max(
        (
            len(_piece_types(ctx, t))
            for v in (*operation.results, *_inputs(operation))
            if _split_type(ctx, v) and isinstance(t := g.value_type(v), VectorType)
        ),
        default=1,
    )


def _constant_extract(operation: Operation) -> bool:
    return (
        operation.name is ops.I_ExtractElement
        and g.int_constant(g.data_inputs(operation)[1]) is not None
    )


def _lanes_read(user: Operation, lanes: int) -> int:
    """How many lanes `user` reads of a vector of `lanes` lanes."""
    return 1 if _constant_extract(user) else lanes


def _unrolled_cost(ctx: Context, operation: Operation) -> int:
    """What `operation` costs lane by lane: one operation per lane, but for
    shuffles and inserts, which only pass lanes on, and loads, which load
    the lanes their readers take."""
    if _problem(ctx, operation, True) is not None:
        return INFINITE
    lanes = _lane_count(operation)
    if operation in ctx.stacked:
        return 2 * lanes + 1
    if operation.name in (ops.I_ShuffleVector, ops.I_InsertElement):
        return 0
    if operation.name is ops.I_Load:
        read = sum(
            _lanes_read(use.owner, lanes) if isinstance(use, OpOperand) else lanes
            for use in operation.results[0].uses
        )
        return min(lanes, read)
    return lanes


def _decide(ctx: Context, component: list[Operation], arguments: list[Value]) -> None:
    """Which operations of a graph go lane by lane, and which block
    arguments become lanes (doc/vector_legalization.md, "Unrolling").

    Those the policy unrolls, and those that touch a split value but have
    no form for pieces, must. The others go lane by lane where that is
    cheaper than the inserts and extracts between the forms, as LLVM's DAG
    combiner scalarizes what is only built from lanes and taken apart again:
    a partition of least cost (graph/min_cut.py) with one operation per
    piece or per lane, and the policy's `lane_costs()` for each conversion.
    Constant-index extracts take the form of what they read; target
    intrinsics and other operations without lanes stay whole. Costs count
    as often as their blocks run (`_block_weight()`), and a loop header
    keeps its vector arguments whole where taking them apart would carry
    more lanes than the policy allows (`_crowded_headers()`). A graph with
    nothing to unroll keeps its vectors and pieces."""
    if not any(_must_unroll(ctx, op) for op in component):
        return
    nodes: list[Operation | Value] = [
        op for op in component if not _constant_extract(op)
    ]
    nodes.extend(arguments)
    number: dict[Operation | Value, int] = {node: n for n, node in enumerate(nodes)}
    abi = (ctx.function.entry(), ctx.function.blocks[-1])
    costs: list[tuple[int, int]] = []
    for node in nodes:
        if isinstance(node, Operation):
            if _must_unroll(ctx, node):
                packed = INFINITE
            elif node in ctx.stacked:
                packed = 2 * _piece_count(ctx, node) + 1
            else:
                packed = _piece_count(ctx, node)
            weight = _block_weight(ctx, node.block)
            costs.append(
                (
                    _weighted(packed, weight),
                    _weighted(_unrolled_cost(ctx, node), weight),
                )
            )
        else:
            typ = g.value_type(node)
            assert isinstance(typ, VectorType)
            if (
                node.owner not in abi
                and ctx.policy.type_action(typ, ctx.layout) is TypeAction.SCALARIZE
            ):
                costs.append((INFINITE, 0))
            else:
                costs.append((0, INFINITE if node.owner in abi else 0))
    pairs: list[tuple[int, int, int]] = []
    for n, node in enumerate(nodes):
        # A conversion runs where the reader is: an operation's block, or
        # for a block argument, the end of each block that passes it. An
        # argument of a loop's exit taken apart into lanes would take them
        # apart on every round.
        if isinstance(node, Operation):
            reads = [(value, node.block) for value in _inputs(node)]
        else:
            assert isinstance(node.owner, Block)
            reads = [
                (edge.operands[node.number].value, edge.source)
                for edge in node.owner.ins
            ]
        for value, at in reads:
            typ = g.value_type(value)
            if value.type is type_state or not isinstance(typ, VectorType):
                continue
            producer = value.owner if isinstance(value.owner, Operation) else value
            other = number.get(producer)
            if other is None:
                continue
            if typ.element_type == IntegerType(1):
                insert = extract = INFINITE
            else:
                insert, extract = ctx.policy.lane_costs(typ)
                insert *= typ.num_elements
                extract *= typ.num_elements
            # Read whole from lanes: an insert per lane; read as lanes from
            # a whole vector: an extract per lane.
            weight = _block_weight(ctx, at)
            pairs.append((n, other, _weighted(insert, weight)))
            pairs.append((other, n, _weighted(extract, weight)))
    # A constant-index extract takes one lane out where what it reads stays
    # whole.
    for op in component:
        if _constant_extract(op):
            value = g.data_inputs(op)[0]
            typ = g.value_type(value)
            assert isinstance(typ, VectorType)
            producer = value.owner if isinstance(value.owner, Operation) else value
            other = number.get(producer)
            if other is not None:
                packed, unrolled = costs[other]
                extract = _weighted(
                    ctx.policy.lane_costs(typ)[1], _block_weight(ctx, op.block)
                )
                costs[other] = (min(INFINITE, packed + extract), unrolled)
    lanes = second_side(costs, pairs)
    crowded = _crowded_headers(ctx, nodes, lanes)
    if crowded:
        # Weighted by frequency, lanes that a loop's operations take
        # without a conversion every round win easily; more of them than
        # registers would be spilled every round instead
        # (Adobe-C++/simple_types_constant_folding's sixteen sums). Such
        # loops keep their arguments whole when the type has a packed form.
        for n in crowded:
            if costs[n][0] < INFINITE:
                costs[n] = (costs[n][0], INFINITE)
        lanes = second_side(costs, pairs)
    # An operation that can go neither way goes lane by lane, where
    # `_run()` reports why it cannot.
    lanes.update(n for n, cost in enumerate(costs) if cost[0] >= INFINITE)
    for n in lanes:
        node = nodes[n]
        if isinstance(node, Operation):
            ctx.unrolled.add(node)
        else:
            ctx.lane_arguments.add(node)


def _loop_facts(ctx: Context) -> LoopFacts:
    facts = ctx.loops
    if not facts.weights:
        function = ctx.function
        loops = compute_loopinfo(function.entry(), predecessor_blocks, successor_blocks)
        frequencies = compute_block_frequencies(loops, mir_branch_probabilities(loops))
        for block in function.blocks:
            facts.weights[block] = max(1, round(frequencies.bounded_weight(block)))
            loop = loops.node2loop.get(block)
            if loop is None:
                continue
            facts.loop_of[block] = loop
            if loop.depth and loop.members[0] is block:
                facts.headers.add(block)
    return facts


def _block_weight(ctx: Context, block: Block) -> int:
    """How often `block` runs, as a whole multiple of the entry, at least
    one: the static estimate of mir/branch_probability.py, which takes a
    loop to run some rounds."""
    return _loop_facts(ctx).weights.get(block, 1)


def _crowded_headers(
    ctx: Context, nodes: list[Operation | Value], lanes: set[int]
) -> list[int]:
    """The arguments of loop headers among `lanes` whose lanes of one kind
    exceed what the policy lets a loop carry apart (`carried_lanes()`). A
    counter (`_counts_by_constant()`) counts as one lane, whatever it has."""
    facts = _loop_facts(ctx)
    groups: dict[tuple[Block, bool], list[tuple[int, int, Type]]] = {}
    for n in lanes:
        node = nodes[n]
        if isinstance(node, Operation) or node.owner not in facts.headers:
            continue
        typ = g.value_type(node)
        assert isinstance(typ, VectorType) and isinstance(node.owner, Block)
        carried = 1 if _counts_by_constant(facts, node) else typ.num_elements
        key = (node.owner, is_floating_point_type(typ.element_type))
        groups.setdefault(key, []).append((n, carried, typ.element_type))
    crowded: list[int] = []
    for members in groups.values():
        element = members[0][2]
        if sum(carried for _, carried, _ in members) > ctx.policy.carried_lanes(
            element
        ):
            crowded.extend(n for n, _, _ in members)
    return crowded


def _counts_by_constant(facts: LoopFacts, argument: Value) -> bool:
    """Whether a loop header's argument is a counter: every edge from inside
    its loop passes the argument plus a constant.

    Lane by lane those are counters that step by constants. Where they
    start from constants too, each is another one plus a constant, which
    folds into the addresses that read it, and one register carries them;
    else each costs an addition a round, in a register or in its slot.
    Kept whole, every reader that goes lane by lane, the addresses of a
    scatter for one, takes all the lanes out of the vector on every
    round."""
    header = argument.owner
    assert isinstance(header, Block)
    loop = facts.loop_of[header]
    counts = False
    for edge in header.ins:
        inside: Loop[Block] | None = facts.loop_of.get(edge.source)
        while inside is not None and inside is not loop:
            inside = inside.parent
        if inside is None:
            continue
        value = edge.operands[argument.number].value
        if not g.matches(value, ops.I_Add):
            return False
        assert isinstance(value.owner, Operation)
        left, right = (operand.value for operand in value.owner.operands)
        if not (
            (left is argument and g.matches(right, ops.I_Constant))
            or (right is argument and g.matches(left, ops.I_Constant))
        ):
            return False
        counts = True
    return counts


def _weighted(cost: int, weight: int) -> int:
    return min(INFINITE, cost * weight)


def expand_vector_operations(
    function: MIFunction, policy: VectorLegalizationPolicy
) -> bool:
    """Replace the operations the policy expands by other vector operations;
    whether there were any. Reductions go first, as their trees are made of
    the min/max that the second walk may expand, along with abs. `legalize_vectors()`
    starts with this; a target whose masks become integer lanes before
    (isel/vector_masks.py) calls it first, so that the compares and selects
    of expanded min/max do as well. Memory of lanes that are no whole bytes
    becomes an integer access (`_packed_memory()`), whatever the policy."""
    layout = function.data_layout
    changed = False
    for block in function:
        for operation in list(block.operations):
            changed |= _packed_memory(operation)
    changed |= form_saturating_arithmetic(function, policy)
    for block in function:
        for operation in list(block.operations):
            if (
                operation.name is ops.I_BuiltinCall
                and operation.props(BuiltinCallProperties).callee_name.startswith(
                    "llvm.vector.reduce."
                )
                and policy.operation_action(operation, layout) is OperationAction.EXPAND
            ):
                replace_pure(operation, _shuffle_reduction(operation, policy, layout))
                changed = True
    # Before min/max: the expansions and the narrowing above may make them.
    for block in function:
        for operation in list(block.operations):
            if (
                saturating_kind(operation) is not None
                and policy.operation_action(operation, layout) is OperationAction.EXPAND
            ):
                replace_pure(operation, expand_saturating_arithmetic(operation, policy))
                changed = True
    for block in function:
        for operation in list(block.operations):
            if (
                operation.name is ops.I_BuiltinCall
                and operation.props(BuiltinCallProperties).callee_name.split(".")[1:2]
                in (["smin"], ["smax"], ["umin"], ["umax"])
                and isinstance(g.value_type(operation.results[0]), VectorType)
                and policy.operation_action(operation, layout) is OperationAction.EXPAND
            ):
                replace_pure(operation, _compare_select_minmax(operation))
                changed = True
            elif (
                operation.name is ops.I_BuiltinCall
                and operation.props(BuiltinCallProperties).callee_name.startswith(
                    "llvm.abs."
                )
                and isinstance(g.value_type(operation.results[0]), VectorType)
                and policy.operation_action(operation, layout) is OperationAction.EXPAND
            ):
                replace_pure(operation, _shift_abs(operation))
                changed = True
    return changed


def _packed_memory(operation: Operation) -> bool:
    """Load or store a vector of lanes that are no whole bytes, `<4 x i2>`,
    as the integer of its bits, which a bitcast takes apart or puts
    together: the data layout packs such lanes, lane 0 in the low bits on a
    little-endian target, and pads the vector only to a whole byte, as
    LLVM's `scalarizeVectorLoad()` and `scalarizeVectorStore()` do through
    an integer. The access keeps its attributes and its state; whether it
    happened. Element-wise accesses stay as they are."""
    if operation.name is ops.I_Load:
        value = operation.results[0]
    elif operation.name is ops.I_Store:
        value = operation.operands[0].value
    else:
        return False
    typ = g.value_type(value)
    if (
        not isinstance(typ, VectorType)
        or not isinstance(typ.element_type, IntegerType)
        or typ.element_type.bits % 8 == 0
        or (
            operation.name is ops.I_Load
            and operation.props(ops.LoadProperties).elementwise
        )
    ):
        return False
    integer = IntegerType(typ.element_type.bits * typ.num_elements)
    if operation.name is ops.I_Store:
        packed = build_value(
            operation.block,
            ops.I_BitCast,
            integer,
            (value,),
            CastProperties(),
        )
        operation.operands[0].set(packed)
        return True
    uses = list(value.uses)
    value.type = LLVMValueType(integer)
    vector = build_value(
        operation.block,
        ops.I_BitCast,
        typ,
        (value,),
        CastProperties(),
    )
    for use in uses:
        use.set(vector)
    return True


def _shift_abs(operation: Operation) -> Value:
    """Integer abs of vector `x` as `(x ^ s) - s`, s the sign of each lane
    in every bit (`x >> (bits - 1)`, arithmetic), as LLVM's `expandABS()`
    has it where no min/max does. The input is frozen, as the three uses
    must see the same choice of an undefined lane. A minimum lane stays
    itself, which is right whether or not it is poison."""
    block = operation.block
    typ = g.value_type(operation.results[0])
    assert isinstance(typ, VectorType) and isinstance(typ.element_type, IntegerType)
    argument = g.call_arguments(operation)[0]
    x = (
        argument
        if g.matches(argument, ops.I_Constant)
        else build_value(
            block,
            ops.I_Freeze,
            typ,
            (argument,),
            MIOperationProperties(),
        )
    )
    bits = typ.element_type.bits
    count = ConstantVector(
        typ, [ConstantInt(typ.element_type, bits - 1)] * typ.num_elements
    )
    sign = build_value(
        block,
        ops.I_AShr,
        typ,
        (x, build_constant(function_of(operation), count)),
        BinOpProperties(),
    )
    flipped = build_value(
        block,
        ops.I_Xor,
        typ,
        (x, sign),
        BinOpProperties(),
    )
    return build_value(
        block,
        ops.I_Sub,
        typ,
        (flipped, sign),
        BinOpProperties(),
    )


_MINMAX_PREDICATES = {
    "smin": Predicate.SLT,
    "smax": Predicate.SGT,
    "umin": Predicate.ULT,
    "umax": Predicate.UGT,
}


def _compare_select_minmax(operation: Operation) -> Value:
    """Integer min/max of vectors `a` and `b` as `select(a < b, a, b)` and
    the like, as LLVM's `expandIntMINMAX()` does where neither the
    operation nor a cheaper equivalent is legal. Non-constant inputs are
    frozen, so that the compare and the select see the same choice of an
    undefined lane, as in the scalar expansion (`expand_minmax()`)."""
    block = operation.block
    kind = operation.props(BuiltinCallProperties).callee_name.split(".")[1]
    typ = g.value_type(operation.results[0])
    assert isinstance(typ, VectorType)
    inputs: list[Value] = []
    for argument in g.call_arguments(operation):
        if g.matches(argument, ops.I_Constant):
            inputs.append(argument)
        else:
            inputs.append(
                build_value(
                    block,
                    ops.I_Freeze,
                    typ,
                    (argument,),
                    MIOperationProperties(),
                )
            )
    a, b = inputs
    condition = build_value(
        block,
        ops.I_ICmp,
        VectorType(IntegerType(1), typ.num_elements),
        (a, b),
        CompareProperties(pred=_MINMAX_PREDICATES[kind]),
    )
    return build_value(
        block,
        ops.I_Select,
        typ,
        (condition, a, b),
        SelectProperties(),
    )


def _shuffle_reduction(
    operation: Operation, policy: VectorLegalizationPolicy, layout: DataLayout
) -> Value:
    """An integer reduction of a power of two lanes as a tree of halves, as
    LLVM's `getShuffleReduction()` builds it: the upper half shuffled onto
    the lower one and combined with the reduction's operation, until lane 0
    holds the result. A vector type that the policy splits is first taken
    apart into its halves, which the operation combines, as LLVM's type
    legalization splits the reduction (`SplitVecOp_VECREDUCE()`); the
    vectors of a legal type keep their width."""
    block = operation.block
    function = function_of(block)
    kind = operation.props(BuiltinCallProperties).callee_name.split(".")[3]
    (vector,) = g.call_arguments(operation)
    typ = g.value_type(vector)
    assert isinstance(typ, VectorType)
    lanes = typ.num_elements
    assert lanes > 1 and lanes & (lanes - 1) == 0
    index_type = IntegerType(32)
    value = vector
    width = lanes
    while width > 1:
        width //= 2
        if width == lanes // 2 and policy.type_action(typ, layout) is TypeAction.SPLIT:
            half = VectorType(typ.element_type, width)
            lower, upper = (
                build_value(
                    block,
                    ops.I_ShuffleVector,
                    half,
                    (
                        value,
                        build_poison(function, typ),
                        build_constant(function, _lane_range(start, width)),
                    ),
                    MIOperationProperties(),
                )
                for start in (0, width)
            )
            value, typ, lanes = lower, half, width
        else:
            mask = ConstantVector(
                VectorType(index_type, lanes),
                [
                    ConstantInt(index_type, width + i)
                    if i < width
                    else UndefValue(index_type)
                    for i in range(lanes)
                ],
            )
            upper = build_value(
                block,
                ops.I_ShuffleVector,
                typ,
                (
                    value,
                    build_poison(function, typ),
                    build_constant(function, mask),
                ),
                MIOperationProperties(),
            )
        if kind in _MINMAX_REDUCTIONS:
            assert isinstance(typ.element_type, IntegerType)
            signature = FunctionType(typ, (typ, typ), False)
            target = declare_function(
                function,
                f"llvm.{kind}.v{lanes}i{typ.element_type.bits}",
                signature,
            )
            value = build_call(
                block,
                typ,
                (
                    build_constant(function, target),
                    value,
                    upper,
                ),
                build_call_properties(
                    ops.I_BuiltinCall,
                    {
                        "function_type": signature,
                        "num_arguments": 2,
                        "argument_attributes": ((), ()),
                    },
                ),
            ).results[0]
        else:
            value = build_value(
                block,
                _REDUCTIONS[kind],
                typ,
                (value, upper),
                BinOpProperties(),
            )
    return build_value(
        block,
        ops.I_ExtractElement,
        typ.element_type,
        (value, build_iconst(function, IntegerType(64), 0)),
        MIOperationProperties(),
    )


def _lane_range(start: int, lanes: int) -> ConstantVector:
    """The shuffle mask of `lanes` lanes from lane `start` on."""
    index_type = IntegerType(32)
    return ConstantVector(
        VectorType(index_type, lanes),
        [ConstantInt(index_type, start + i) for i in range(lanes)],
    )


def shared_vector(value: Value) -> bool:
    """Whether `value` is a vector that joins the operations of a graph:
    constants are not, each user takes its own pieces of them."""
    return (
        value.type is not type_state
        and isinstance(g.value_type(value), VectorType)
        and not (isinstance(value.owner, Operation) and value.owner.name in _CONSTANTS)
    )


def vector_components(
    function: MIFunction, bridges: AbstractSet[Operation] = frozenset()
) -> list[tuple[list[Operation], list[Value]]]:
    """The connected vector graphs `legalize_vectors()` decides on, their
    operations and block arguments, without the `bridges` between them
    (isel/vector_cuts.py): operations joined by the
    vector values they define or read, block arguments by the values their
    edges pass. Constants join nothing, each user takes its own pieces of
    them. Each graph is legalized on its own: the unrolling decision
    (`_decide()`) and the policy's choice of pieces (`for_component()`)
    are made per graph."""
    parent: dict[object, object] = {}

    def find(node: object) -> object:
        root = node
        while parent.get(root, root) is not root:
            root = parent[root]
        while parent.get(node, node) is not root:
            parent[node], node = root, parent[node]
        return root

    def union(a: object, b: object) -> None:
        ra, rb = find(a), find(b)
        if ra is not rb:
            parent[ra] = rb

    operations: list[Operation] = []
    arguments: list[Value] = []
    for block in function:
        for argument in block.arguments:
            if shared_vector(argument):
                arguments.append(argument)
                parent.setdefault(argument, argument)
                for edge in block.ins:
                    passed = edge.operands[argument.number].value
                    if shared_vector(passed):
                        union(argument, passed)
        for op in block:
            if op.name in _CONSTANTS or op in bridges:
                continue
            values = [
                v
                for v in (*op.results, *_inputs(op))
                if v.type is not type_state and isinstance(g.value_type(v), VectorType)
            ]
            if not values:
                continue
            operations.append(op)
            parent.setdefault(op, op)
            for v in values:
                if shared_vector(v):
                    union(op, v)
    groups: dict[object, tuple[list[Operation], list[Value]]] = {}
    for op in operations:
        groups.setdefault(find(op), ([], []))[0].append(op)
    for argument in arguments:
        groups.setdefault(find(argument), ([], []))[1].append(argument)
    return list(groups.values())


def legalize_vectors(
    function: MIFunction,
    policy: VectorLegalizationPolicy,
    *,
    parallel_loads: bool = True,
) -> bool:
    """Apply target vector choices before generic scalar legalization:
    vectors split into the policy's pieces, operations the policy rejects
    go lane by lane, and so do their neighbors where that is cheaper
    (`_decide()`). What can go neither way, such as a call of an intrinsic
    with no lane-wise form, is refused with its name
    (`RefusedInputError`)."""
    try:
        return _legalize_vectors(function, policy, parallel_loads)
    except ValueError as error:
        raise RefusedInputError(f"@{function.name}: {error}") from error


def _legalize_vectors(
    function: MIFunction, policy: VectorLegalizationPolicy, parallel_loads: bool
) -> bool:
    layout = function.data_layout
    changed = expand_vector_operations(function, policy)
    operations = [op for block in function for op in block]
    loops = LoopFacts()
    for component, arguments in vector_components(function, policy.bridges):
        chosen = policy.for_component(component, arguments, layout)
        ctx = Context(function, chosen, layout, parallel_loads, loops=loops)
        ctx.stacked = {
            op
            for op in component
            if op.name in (ops.I_ExtractElement, ops.I_InsertElement)
            and chosen.operation_action(op, layout) is OperationAction.STACK
        }
        _check_target_intrinsics(ctx, component)
        _decide(ctx, component, arguments)
        changed |= _run(ctx, component, arguments)
    for operation in operations:
        if (
            operation.block is not INVALID_BLOCK
            and operation.name in _CONSTANTS
            and not any(r.uses for r in operation.results)
        ):
            invalidate_operation(operation)
    return changed


# What splitting into the policy's pieces can rewrite; anything else a split
# value reaches goes lane by lane (`_must_unroll()`).
_PIECE_OPERATIONS = frozenset(
    (
        ops.I_Load,
        ops.I_Store,
        ops.I_ExtractElement,
        ops.I_InsertElement,
        ops.I_ShuffleVector,
        ops.I_BitCast,
        I_Gather,
        I_Scatter,
        *(_LANEWISE - {ops.I_ICmp, ops.I_FCmp, ops.I_Select}),
    )
)


def _piece_rewritable(ctx: Context, op: Operation) -> bool:
    if op.name is ops.I_BuiltinCall and masked_kind(op) in (
        MaskedKind.LOAD,
        MaskedKind.STORE,
    ):
        # Pieces of the target's sizes, which it keeps (`_masked_part()`).
        return True
    if op.name is ops.I_BuiltinCall:
        name = op.props(BuiltinCallProperties).callee_name
        if name.startswith("llvm.vector.reduce."):
            return name.split(".")[3] in (*_REDUCTIONS, *_MINMAX_REDUCTIONS)
        return lane_intrinsic(name) is not None
    if op.name is ops.I_BitCast:
        source, result = g.value_type(op.operands[0].value), g.value_type(op.results[0])
        if not (isinstance(source, VectorType) and isinstance(result, VectorType)):
            return False
        if source.num_elements == result.num_elements:
            return True
        # Pieces of the same bytes cast one to one.
        return [ctx.layout.store_size(t) for t in _piece_types(ctx, source)] == [
            ctx.layout.store_size(t) for t in _piece_types(ctx, result)
        ]
    return op.name in _PIECE_OPERATIONS
