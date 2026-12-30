"""What every simplification rule shares: the context, recursive queries,
and reading operands, flags and constants.

A rule gets `Term`s: MIR values, or LLVM constants a recursive query
returned for an operation that was never built. Helpers here accept both,
so rules need not care which they have. LLVM constants are not uniqued, so
`same()` compares constants by content where LLVM compares pointers.
"""

from __future__ import annotations

import re
from collections.abc import Callable, Mapping, Sequence
from dataclasses import dataclass, field
from typing import TYPE_CHECKING

from graph.dominance import DominatorTree, compute_dominator_tree
from ir.ir import (
    BLOCK,
    INVALID_VALUE,
    Block,
    Operation,
    OperationName,
    Value,
    predecessor_blocks,
    successor_blocks,
    value_block,
)
from ir.ir import Type as IRType
from isel import generic_ops as ops
from isel import matchers as g
from isel.generic_ops import (
    BuiltinCallProperties,
    FConstProperties,
    I_BuiltinCall,
    I_Constant,
    I_FConst,
    I_Global,
    I_IConst,
    I_PoisonValue,
    I_UndefValue,
    I_Xor,
    IConstProperties,
    LegalizedScalarType,
    LLVMSourceProperties,
    LLVMValueType,
)
from isel.legalize import ScalarLegalizationPolicy
from llvm_ir.constants import (
    Constant,
    ConstantAggregateZero,
    ConstantFP,
    ConstantInt,
    ConstantPointerNull,
    ConstantVector,
    PoisonValue,
    UndefValue,
)
from llvm_ir.data_layout import DataLayout
from llvm_ir.float_format import FORMATS
from llvm_ir.function import Argument, Function
from llvm_ir.instructions import Predicate
from llvm_ir.types import ArrayType, IntegerType, PointerType, StructType, VectorType
from llvm_ir.types import Type as LLVMType
from mir.arbitrary import ARBITRARY
from mir.invoke_results import invoke_result_reaches, is_invoke_result
from mir.mifunction import (
    MIFunction,
    is_abnormal_entry,
    is_landing_pad,
    operation_function,
)

if TYPE_CHECKING:
    from .conditions import AssumptionIndex

# How deep LLVM's InstructionSimplify recurses from a public entry point.
RECURSION_LIMIT = 3

type Term = Value | Constant
type Simplified = Term
type SimplifyRule = Callable[
    [SimplifyContext, Sequence[Term], LLVMType, object], Simplified | None
]


@dataclass(slots=True)
class SimplifyContext:
    layout: DataLayout
    # The function's `null_pointer_is_valid`: null may then be dereferenced.
    null_pointer_is_valid: bool
    # The rule table; `query()` dispatches through it.
    rules: Mapping[OperationName, SimplifyRule]
    # Set once scalar operations are legalized: new constants then take the
    # forms the policy gives them (I_IConst, I_FConst, ARBITRARY).
    legalization: ScalarLegalizationPolicy | None = None
    # LLVM's MaxRecurse: how many more levels of queries a rule may start.
    recurse: int = RECURSION_LIMIT
    # The block of the operation simplified, for rules that use dominating
    # conditions (LLVM's context instruction). Queries keep it; threading
    # over a PHI moves it to the incoming block.
    block: Block | None = None
    # Whether undef may be refined (LLVM's CanUseUndef); queries that must
    # not rely on undef turn it off for everything below them.
    use_undef: bool = True
    # The function simplified in, for dominance; without it, rules that need
    # dominance do not apply.
    function: MIFunction | None = None
    # The LLVM function the MIR came from, for argument attributes.
    source: Function | None = field(default=None, repr=False)
    # The operation simplified, if it exists: where in its block it is, for
    # assumptions that must come before it.
    position: Operation | None = field(default=None, repr=False)
    dominators: DominatorTree[Block] | None = field(default=None, repr=False)
    # The result-less assume calls, indexed by what they compare; this
    # context cannot rewrite them (isel/simplify/conditions.py).
    assumptions: AssumptionIndex | None = field(default=None, repr=False)


def dominator_tree(ctx: SimplifyContext) -> DominatorTree[Block] | None:
    """The dominator tree of the context's function, computed once. The
    simplifier never changes control flow, so it stays valid."""
    if ctx.dominators is None and ctx.function is not None:
        ctx.dominators = compute_dominator_tree(
            ctx.function.entry(), predecessor_blocks, successor_blocks
        )
    return ctx.dominators


@dataclass(slots=True, frozen=True)
class QueryProperties:
    """The properties of an operation a query asks about: what LLVM passes
    to simplifyBinOp, simplifyICmpInst and the like besides operands."""

    flags: int = 0
    predicate: Predicate | None = None


def query(
    ctx: SimplifyContext,
    name: OperationName,
    operands: Sequence[Term],
    typ: LLVMType,
    recurse: int,
    properties: object = None,
    *,
    block: Block | None = None,
    use_undef: bool = True,
) -> Simplified | None:
    """Simplify an operation that does not exist, unflagged unless
    `properties` (`QueryProperties`, or an existing operation) say
    otherwise, with `recurse` levels left below it (LLVM's
    simplifyBinOp, simplifyCmpInst and simplifyCastInst). `block` replaces
    the context block; `use_undef=False` forbids undef refinement below."""
    rule = ctx.rules.get(name)
    if rule is None:
        return None
    saved = ctx.recurse, ctx.block, ctx.use_undef
    ctx.recurse = recurse
    if block is not None:
        ctx.block = block
    ctx.use_undef = ctx.use_undef and use_undef
    try:
        return rule(ctx, operands, typ, properties)
    finally:
        ctx.recurse, ctx.block, ctx.use_undef = saved


def logical_type(typ: IRType) -> LLVMType | None:
    """The LLVM type of a generic MIR value type, legalized or not."""
    if isinstance(typ, LLVMValueType):
        return typ.llvm_type
    if isinstance(typ, LegalizedScalarType):
        return typ.source_type
    return None


def term_type(term: Term) -> LLVMType | None:
    return term.type if isinstance(term, Constant) else logical_type(term.type)


def constant_value(value: Value) -> Constant | None:
    """The constant a generic MIR value is, or None if it is not one."""
    operation = value.owner
    name = operation.name
    if name is I_Constant or name is I_Global:
        assert isinstance(operation, Operation)
        assert isinstance(operation.properties, LLVMSourceProperties)
        constant = operation.properties.value
        assert isinstance(constant, Constant)
        return constant
    if name is I_IConst:
        assert isinstance(operation, Operation)
        assert isinstance(operation.properties, IConstProperties)
        integer = operation.properties.value
        typ = logical_type(value.type)
        if isinstance(typ, PointerType):
            return ConstantPointerNull(type=typ) if integer == 0 else None
        if not isinstance(typ, IntegerType):
            return None
        return ConstantInt(type=typ, value=integer)
    if name is I_FConst:
        assert isinstance(operation, Operation)
        assert isinstance(operation.properties, FConstProperties)
        typ = logical_type(value.type)
        assert typ is not None
        return ConstantFP(type=typ, bits=operation.properties.bits)
    # ARBITRARY is legalized undef and poison: no use may rely on its bits.
    if name is I_PoisonValue or name is I_UndefValue or name is ARBITRARY:
        typ = logical_type(value.type)
        if typ is None:
            return None
        return PoisonValue(type=typ) if name is I_PoisonValue else UndefValue(type=typ)
    return None


def as_constant(term: Term) -> Constant | None:
    return term if isinstance(term, Constant) else constant_value(term)


def producer(term: Term, name: OperationName) -> Operation | None:
    """The `name` operation defining `term`, if one does."""
    if isinstance(term, Constant):
        return None
    owner = term.owner
    if owner.name is not name:
        return None
    assert isinstance(owner, Operation)
    return owner


def property_flags(subject: object) -> int:
    """The instruction flags (`FLAG_NUW`, ...) of an operation, or of the
    properties a query asks about."""
    if isinstance(subject, Operation) and isinstance(
        subject.properties,
        (
            ops.BinOpProperties,
            ops.CastProperties,
            ops.CompareProperties,
            ops.CallProperties,
            ops.FNegProperties,
            ops.SelectProperties,
        ),
    ):
        return subject.properties.flags
    if isinstance(subject, QueryProperties):
        return subject.flags
    return 0


def property_predicate(subject: object) -> Predicate | None:
    """The comparison predicate of an operation, or of a query."""
    if isinstance(subject, Operation) and isinstance(
        subject.properties, ops.CompareProperties
    ):
        return subject.properties.pred
    if isinstance(subject, QueryProperties):
        return subject.predicate
    return None


def scalar(typ: LLVMType) -> LLVMType:
    return typ.element_type if isinstance(typ, VectorType) else typ


def signed(value: int, bits: int) -> int:
    """`value` modulo 2**bits as the constant of an iN holds it: signed,
    except that an i1 holds 0 or 1."""
    value &= (1 << bits) - 1
    if bits > 1 and value >= 1 << (bits - 1):
        value -= 1 << bits
    return value


# An integer lane: its value modulo 2**bits, or the undef or poison it is.
type IntLane = int | UndefValue


def int_lanes(constant: Constant) -> list[IntLane] | None:
    """The lanes of an integer or fixed integer vector constant; a scalar is
    one lane. None for other constants, also for undef and poison as a
    whole."""
    typ = constant.type
    element = scalar(typ)
    if not isinstance(element, IntegerType):
        return None
    mask = (1 << element.bits) - 1
    if isinstance(constant, ConstantInt):
        return [constant.value & mask]
    if not isinstance(typ, VectorType) or typ.scalable:
        return None
    if isinstance(constant, ConstantAggregateZero):
        return [0] * typ.num_elements
    if not isinstance(constant, ConstantVector):
        return None
    lanes: list[IntLane] = []
    for lane in constant.operands:
        if isinstance(lane, UndefValue):
            lanes.append(lane)
        elif isinstance(lane, ConstantInt):
            lanes.append(lane.value & mask)
        else:
            return None
    return lanes


def int_constant(lanes: Sequence[IntLane], typ: LLVMType) -> Constant:
    """The constant of integer or integer vector type `typ` with these lanes,
    in the form LLVM's uniquing would give it."""
    element = scalar(typ)
    assert isinstance(element, IntegerType)
    if not isinstance(typ, VectorType):
        (lane,) = lanes
        if isinstance(lane, UndefValue):
            return (PoisonValue if isinstance(lane, PoisonValue) else UndefValue)(
                type=typ
            )
        return ConstantInt(type=typ, value=signed(lane, element.bits))
    if all(isinstance(lane, PoisonValue) for lane in lanes):
        return PoisonValue(type=typ)
    if all(isinstance(lane, UndefValue) for lane in lanes):
        return UndefValue(type=typ)
    if all(lane == 0 for lane in lanes):
        return ConstantAggregateZero(type=typ)
    return ConstantVector(
        typ,
        [
            lane
            if isinstance(lane, UndefValue)
            else ConstantInt(type=element, value=signed(lane, element.bits))
            for lane in lanes
        ],
    )


def null_of(typ: LLVMType) -> Constant | None:
    """Constant::getNullValue: zero, null, +0.0 or a zero aggregate."""
    if isinstance(typ, VectorType | StructType | ArrayType):
        return ConstantAggregateZero(type=typ)
    if isinstance(typ, IntegerType):
        return ConstantInt(type=typ, value=0)
    if isinstance(typ, PointerType):
        return ConstantPointerNull(type=typ)
    if typ in FORMATS:
        return ConstantFP(type=typ, bits=0)
    return None


def constant_elements(constant: Constant) -> list[Constant] | None:
    """The lanes of a fixed vector constant as constants of the element
    type; a scalar is its own single lane."""
    typ = constant.type
    if not isinstance(typ, VectorType):
        return [constant]
    if typ.scalable:
        return None
    element = typ.element_type
    if isinstance(constant, UndefValue):
        kind = PoisonValue if isinstance(constant, PoisonValue) else UndefValue
        return [kind(type=element) for _ in range(typ.num_elements)]
    if isinstance(constant, ConstantAggregateZero):
        null = null_of(element)
        return None if null is None else [null] * typ.num_elements
    if isinstance(constant, ConstantVector):
        lanes = []
        for lane in constant.operands:
            if not isinstance(lane, Constant):
                return None
            lanes.append(lane)
        return lanes
    return None


def vector_constant(elements: Sequence[Constant], typ: LLVMType) -> Constant:
    """The constant with these lanes, in the form LLVM's uniquing gives it."""
    if not isinstance(typ, VectorType):
        (element,) = elements
        return element
    if all(isinstance(element, PoisonValue) for element in elements):
        return PoisonValue(type=typ)
    if all(isinstance(element, UndefValue) for element in elements):
        return UndefValue(type=typ)
    if all(_is_null_constant(element) for element in elements):
        return ConstantAggregateZero(type=typ)
    return ConstantVector(typ, list(elements))


def _is_null_constant(constant: Constant) -> bool:
    if isinstance(constant, ConstantInt):
        return constant.value == 0
    if isinstance(constant, ConstantFP):
        return constant.bits == 0
    return isinstance(constant, ConstantPointerNull)


def splat(term: Term) -> int | None:
    """The value modulo 2**bits of every lane of an integer constant, poison
    lanes aside, as LLVM's constant matchers see it."""
    constant = as_constant(term)
    if constant is None:
        return None
    lanes = int_lanes(constant)
    if lanes is None:
        return None
    defined = {lane for lane in lanes if not isinstance(lane, PoisonValue)}
    if len(defined) != 1:
        return None
    (value,) = defined
    return value if isinstance(value, int) else None


def is_zero(term: Term) -> bool:
    return splat(term) == 0


def is_all_ones(term: Term) -> bool:
    value = splat(term)
    element = scalar(term_type(term) or IntegerType(1))
    return (
        value is not None
        and isinstance(element, IntegerType)
        and value == (1 << element.bits) - 1
    )


def is_poison(term: Term) -> bool:
    return isinstance(as_constant(term), PoisonValue)


def is_undef(term: Term) -> bool:
    """Undef or poison: both are undefined values LLVM may refine."""
    return isinstance(as_constant(term), UndefValue)


def undef(ctx: SimplifyContext, term: Term) -> bool:
    """LLVM's Q.isUndefValue: undef or poison, if undef may be refined."""
    return ctx.use_undef and is_undef(term)


def zero(typ: LLVMType) -> Constant:
    lanes = typ.num_elements if isinstance(typ, VectorType) else 1
    return int_constant([0] * lanes, typ)


def all_ones(typ: LLVMType) -> Constant:
    element = scalar(typ)
    assert isinstance(element, IntegerType)
    lanes = typ.num_elements if isinstance(typ, VectorType) else 1
    return int_constant([(1 << element.bits) - 1] * lanes, typ)


def _constant_key(constant: Constant) -> object:
    lanes = int_lanes(constant)
    if lanes is not None:
        return (
            constant.type,
            tuple(
                type(lane) if isinstance(lane, UndefValue) else lane for lane in lanes
            ),
        )
    if isinstance(constant, ConstantFP):
        return constant.type, constant.bits
    if isinstance(constant, (ConstantPointerNull, UndefValue)):
        return constant.type, type(constant)
    return constant


def same(first: Term, second: Term) -> bool:
    """Whether two terms are the same value, as LLVM's uniqued constants
    make equal constants the same."""
    if first is second:
        return True
    left, right = as_constant(first), as_constant(second)
    return (
        left is not None
        and right is not None
        and _constant_key(left) == _constant_key(right)
    )


def not_operand(term: Term, *, complete: bool = False) -> Term | None:
    """X if `term` is `xor X, AllOne`, in either operand order. Poison lanes
    may stand in for all ones unless the mask must be `complete`."""
    xor = producer(term, I_Xor)
    if xor is None:
        return None
    first, second = (operand.value for operand in xor.operands)
    for mask, other in ((second, first), (first, second)):
        if is_all_ones(mask) and (not complete or _complete(mask)):
            return other
    return None


def _complete(term: Term) -> bool:
    constant = as_constant(term)
    lanes = None if constant is None else int_lanes(constant)
    return lanes is not None and not any(isinstance(lane, UndefValue) for lane in lanes)


def phi_block(term: Term) -> Block | None:
    """The block of which `term` is a data argument fed by edges, LLVM's
    PHI; None for anything else, function arguments included, and for an
    argument a pass is still adding, which some edge does not feed yet: the
    builders ask the simplifier in the middle of a pass (build_value())."""
    if isinstance(term, Constant):
        return None
    block = term.owner
    number = term.number
    if block.name is not BLOCK or number == 0:
        return None
    assert isinstance(block, Block)
    # The unwinder and a second return supply values of their own.
    # Querying their edge placeholders would let a reader fold to undef.
    if is_landing_pad(block) or is_abnormal_entry(block):
        return None
    function = block.parent
    if not block.ins or (isinstance(function, MIFunction) and block is function.exit()):
        return None
    for edge in block.ins:
        operands = edge.operands
        if len(operands) <= number or operands[number].value is INVALID_VALUE:
            return None
    return block


def incoming(argument: Term) -> list[tuple[Block, Value]]:
    """The predecessors of a block argument and what each edge feeds it."""
    assert isinstance(argument, Value)
    block = argument.owner
    assert isinstance(block, Block)
    return [(edge.source, edge.operands[argument.number].value) for edge in block.ins]


def dominates_phi(ctx: SimplifyContext, term: Term, phi: Value) -> bool:
    """Whether the same value is available on every incoming edge of `phi`.

    Constants and function arguments are always available. Other definitions
    must strictly dominate the PHI's block. Its arguments are simultaneous,
    so a back edge reads the previous iteration even for an earlier argument.
    An invoke's result needs its normal edge to dominate (mir/invoke_results.py).
    """
    if isinstance(term, Constant) or as_constant(term) is not None:
        return True
    phi_owner = phi.owner
    assert isinstance(phi_owner, Block)
    block = value_block(term)
    if block is phi_owner:
        return False
    if isinstance(term.owner, Block) and not block.ins:
        function = phi_owner.parent
        return isinstance(function, MIFunction) and block is function.entry()
    tree = dominator_tree(ctx)
    if tree is None or not tree.is_reachable(block) or not tree.is_reachable(phi_owner):
        return False
    if is_invoke_result(term):
        # Defined on the normal edge only, not in the invoke's block.
        return invoke_result_reaches(tree, block, phi_owner)
    return tree.dominates(block, phi_owner)


def one(typ: LLVMType) -> Constant:
    lanes = typ.num_elements if isinstance(typ, VectorType) else 1
    return int_constant([1] * lanes, typ)


# Type suffixes of overloaded intrinsics: i8, v4i32, nxv2f64, p0, f16 ...
_TYPE_SUFFIX = re.compile(r"(nx)?(v\d+)?(i\d+|f\d+|bf16|p\d+|ppcf128)")


def intrinsic_base(name: str) -> str:
    """The name of an intrinsic without its type suffixes."""
    parts = name.split(".")
    while len(parts) > 2 and _TYPE_SUFFIX.fullmatch(parts[-1]):
        parts.pop()
    return ".".join(parts)


def callee(operation: Operation) -> Function | None:
    """Optional intrinsic declaration metadata; never needed to read its name."""

    if operation.name is ops.I_Call:
        target = g.payload(operation.operands[0].value)
        return target if isinstance(target, Function) else None
    if not isinstance(operation.properties, BuiltinCallProperties):
        return None
    name = operation.properties.callee_name
    function = operation_function(operation)
    data = (
        function.module.data
        if function is not None and function.module is not None
        else None
    )
    target = data.symbols.get(name) if data is not None else None
    return target if isinstance(target, Function) else None


def intrinsic(term: Term) -> tuple[str, list[Value], Function | None] | None:
    """The intrinsic base name, arguments and optional declaration metadata."""
    call = producer(term, I_BuiltinCall)
    if call is None:
        return None
    return (
        intrinsic_base(call.props(BuiltinCallProperties).callee_name),
        g.call_arguments(call),
        callee(call),
    )


def entry_argument(ctx: SimplifyContext, term: Term) -> Argument | None:
    """The LLVM argument a function argument of the MIR comes from, while
    the entry block's arguments still correspond to the LLVM function's:
    one per argument, of its type."""
    if isinstance(term, Constant) or ctx.source is None or ctx.function is None:
        return None
    entry = ctx.function.entry()
    if term.owner is not entry or term.number == 0:
        return None
    arguments = ctx.source.arguments
    if len(entry.arguments) - 1 != len(arguments):
        return None
    argument = arguments[term.number - 1]
    return argument if logical_type(term.type) == argument.type else None


def binary_operands(term: Term, name: OperationName) -> tuple[Value, Value] | None:
    """The operands of the binary `name` operation defining `term`."""
    operation = producer(term, name)
    if operation is None:
        return None
    # A division that may trap takes state after its two operands.
    operands = operation.operands
    return operands[0].value, operands[1].value
