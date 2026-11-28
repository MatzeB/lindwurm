"""Saturating integer arithmetic on vectors before vector legalization.

`form_saturating_arithmetic()` rewrites what computes a saturating sum or
difference in other ways into `llvm.usub.sat` and `llvm.uadd.sat` where the
target has an instruction for the lanes (`native_saturation()`), as LLVM's
DAG combines do, and narrows a saturating difference whose result is only
truncated to the type of its zero-extended minuend.
`expand_saturating_arithmetic()` replaces a saturating operation the policy
expands by vector operations, as LLVM's `expandAddSubSat()` and x86's
`LowerADDSAT_SUBSAT()` do. Both are called from `expand_vector_operations()`
in isel/vector_legalize.py, before masks become integer lanes; the design is
in doc/vector_legalization.md, "Saturating arithmetic".
"""

from __future__ import annotations

from typing import TYPE_CHECKING

from ir.ir import Block, Operation, OpOperand, Value
from isel import generic_ops as ops
from isel import matchers as g
from isel.calls import build_call, build_call_properties
from isel.generic_build import (
    build_constant,
    build_splat,
    build_value,
    function_of,
)
from isel.generic_ops import (
    BinOpProperties,
    BuiltinCallProperties,
    CastProperties,
    CompareProperties,
    SelectProperties,
)
from isel.rewrite_utils import declare_function, replace_pure
from llvm_ir.constants import (
    ConstantAggregateZero,
    ConstantInt,
    ConstantVector,
)
from llvm_ir.instructions import Predicate
from llvm_ir.types import FunctionType, IntegerType, VectorType
from mir.mifunction import MIFunction
from mir.mioperation import MIOperationProperties

if TYPE_CHECKING:
    from isel.vector_legalize import VectorLegalizationPolicy

SATURATING_KINDS = ("uadd", "usub", "sadd", "ssub")

# The orders of `a` and `b` in a compare that holds where `a - b` does not
# wrap below zero, and where it does.
_NO_BORROW = (
    (Predicate.UGT, False),
    (Predicate.UGE, False),
    (Predicate.ULT, True),
    (Predicate.ULE, True),
)
_BORROW = (
    (Predicate.ULT, False),
    (Predicate.ULE, False),
    (Predicate.UGT, True),
    (Predicate.UGE, True),
)


def saturating_kind(operation: Operation) -> str | None:
    """`uadd`, `usub`, `sadd` or `ssub` for a call of the saturating
    intrinsic of that kind on integer vectors, else None."""
    if operation.name is not ops.I_BuiltinCall or not operation.results:
        return None
    typ = g.call_properties(operation).function_type.return_type
    if not isinstance(typ, VectorType) or not isinstance(typ.element_type, IntegerType):
        return None
    name = operation.props(BuiltinCallProperties).callee_name
    kind = name.removeprefix("llvm.").split(".")[0]
    if kind not in SATURATING_KINDS or name != _intrinsic_name(f"{kind}.sat", typ):
        return None
    return kind


def _intrinsic_name(stem: str, typ: VectorType) -> str:
    bits = typ.element_type.bits  # ty: ignore[unresolved-attribute]
    return f"llvm.{stem}.v{typ.num_elements}i{bits}"


def _lane_constant(value: Value) -> int | None:
    """The integer every lane of a constant vector holds."""
    if not g.matches(value, ops.I_Constant):
        return None
    payload = g.payload(value)
    if isinstance(payload, ConstantAggregateZero):
        return 0
    if isinstance(payload, ConstantVector):
        lanes = {
            c.value if isinstance(c, ConstantInt) else None for c in payload.operands
        }
        if len(lanes) == 1 and None not in lanes:
            return lanes.pop()
    return None


def _splat(function: MIFunction, typ: VectorType, value: int) -> Value:
    """`value`, as the signed value of the lane width, in every lane."""
    element = typ.element_type
    assert isinstance(element, IntegerType)
    value &= (1 << element.bits) - 1
    if value >= 1 << (element.bits - 1):
        value -= 1 << element.bits
    return build_splat(function, typ, value)


def _call(
    block: Block,
    stem: str,
    typ: VectorType,
    arguments: list[Value],
) -> Operation:
    """A call of the lane-wise intrinsic `llvm.{stem}` on `typ`, without
    state, as the other expansions make them."""
    function_type = FunctionType(typ, (typ,) * len(arguments), False)
    callee = declare_function(
        function_of(block), _intrinsic_name(stem, typ), function_type
    )
    return build_call(
        block,
        typ,
        (
            build_constant(function_of(block), callee),
            *arguments,
        ),
        build_call_properties(
            ops.I_BuiltinCall,
            {
                "function_type": function_type,
                "num_arguments": len(arguments),
                "argument_attributes": ((),) * len(arguments),
            },
        ),
    )


def _operation(value: Value, *names: object) -> Operation | None:
    owner = value.owner
    if isinstance(owner, Operation) and owner.name in names:
        return owner
    return None


def _compare(value: Value) -> tuple[Predicate, Value, Value] | None:
    compare = _operation(value, ops.I_ICmp)
    if compare is None:
        return None
    lhs, rhs = g.data_inputs(compare)
    return compare.props(CompareProperties).pred, lhs, rhs


def _is_compare(
    value: Value, a: Value, b: Value, forms: tuple[tuple[Predicate, bool], ...]
) -> bool:
    """Whether `value` is a compare of `a` and `b` in one of `forms`, each a
    predicate and whether it compares `b` with `a`."""
    compare = _compare(value)
    if compare is None:
        return False
    predicate, lhs, rhs = compare
    return any(
        predicate is form and (lhs, rhs) == ((b, a) if swapped else (a, b))
        for form, swapped in forms
    )


def _saturating_select(operation: Operation) -> tuple[str, Value, Value] | None:
    """The kind and operands of the saturating operation a select computes:
    `a >u b ? a - b : 0` and the like is `usub.sat(a, b)`, `a >u a + b ? -1
    : a + b` is `uadd.sat(a, b)`, as LLVM's x86 `combineSelect()` matches
    them."""
    condition, yes, no = g.data_inputs(operation)
    for difference, zero, forms in ((yes, no, _NO_BORROW), (no, yes, _BORROW)):
        sub = _operation(difference, ops.I_Sub)
        if sub is not None and _lane_constant(zero) == 0:
            a, b = g.data_inputs(sub)
            if _is_compare(condition, a, b, forms):
                return "usub", a, b
    for ones, total, wrapped in ((yes, no, True), (no, yes, False)):
        add = _operation(total, ops.I_Add)
        if add is None or _lane_constant(ones) != -1:
            continue
        compare = _compare(condition)
        if compare is None:
            continue
        predicate, lhs, rhs = compare
        # The sum wrapped where it is below either operand.
        a, b = g.data_inputs(add)
        overflow = (predicate is Predicate.UGT and rhs is total and lhs in (a, b)) or (
            predicate is Predicate.ULT and lhs is total and rhs in (a, b)
        )
        no_overflow = (
            predicate is Predicate.ULE and rhs is total and lhs in (a, b)
        ) or (predicate is Predicate.UGE and lhs is total and rhs in (a, b))
        if overflow if wrapped else no_overflow:
            return "uadd", a, b
    return None


def _saturating_difference(operation: Operation) -> tuple[str, Value, Value] | None:
    """`umax(a, b) - b` and `a - umin(a, b)`, `usub.sat(a, b)`, as LLVM's
    DAG combiner folds them (`foldSubToUSubSat()`)."""
    lhs, rhs = g.data_inputs(operation)
    typ = g.value_type(operation.results[0])
    assert isinstance(typ, VectorType)
    maximum = _operation(lhs, ops.I_BuiltinCall)
    if (
        maximum is not None
        and maximum.props(BuiltinCallProperties).callee_name
        == _intrinsic_name("umax", typ)
        and rhs in g.call_arguments(maximum)
    ):
        x, y = g.call_arguments(maximum)
        return "usub", x if y is rhs else y, rhs
    minimum = _operation(rhs, ops.I_BuiltinCall)
    if (
        minimum is not None
        and minimum.props(BuiltinCallProperties).callee_name
        == _intrinsic_name("umin", typ)
        and lhs in g.call_arguments(minimum)
    ):
        x, y = g.call_arguments(minimum)
        return "usub", lhs, x if y is lhs else y
    return None


def _form(operation: Operation, policy: VectorLegalizationPolicy) -> bool:
    if operation.name not in (ops.I_Select, ops.I_Sub):
        return False
    typ = g.value_type(operation.results[0])
    if not isinstance(typ, VectorType) or not isinstance(typ.element_type, IntegerType):
        return False
    if operation.name is ops.I_Select:
        found = _saturating_select(operation)
    elif operation.name is ops.I_Sub:
        found = _saturating_difference(operation)
    else:
        return False
    if found is None:
        return False
    kind, a, b = found
    if not policy.native_saturation(kind, typ):
        return False
    replace_pure(operation, _call(operation.block, f"{kind}.sat", typ, [a, b]))
    return True


def _narrow(operation: Operation, policy: VectorLegalizationPolicy) -> bool:
    """`usub.sat(zext x, y)` that only truncations to the type of `x` read
    as `usub.sat(x, trunc(umin(y, m)))`, `m` the largest value of that type:
    the difference is below it, and so the minuend in the narrow type is
    exact, and a subtrahend from `m` up leaves nothing in either. A `y`
    extended from that type needs no bound; a constant is bounded here."""
    if saturating_kind(operation) != "usub":
        return False
    result = operation.results[0]
    users = [use.owner for use in result.uses if isinstance(use, OpOperand)]
    if (
        not users
        or len(users) != len(result.uses)
        or any(user.name is not ops.I_Trunc for user in users)
    ):
        return False
    typ = g.value_type(users[0].results[0])
    wide = g.value_type(result)
    assert isinstance(wide, VectorType)
    if not isinstance(typ, VectorType) or any(
        g.value_type(user.results[0]) != typ for user in users
    ):
        return False
    x, y = g.call_arguments(operation)
    extension = _operation(x, ops.I_ZExt)
    if (
        extension is None
        or g.value_type(extension.operands[0].value) != typ
        or not policy.native_saturation("usub", typ)
        or policy.native_saturation("usub", wide)
    ):
        return False
    narrow = extension.operands[0].value
    bits = typ.element_type.bits  # ty: ignore[unresolved-attribute]
    limit = (1 << bits) - 1
    source = _operation(y, ops.I_ZExt)
    constant = _lane_constant(y)
    # A constant bound is made for each user, a value read by all of them.
    bound: Value | None = None
    lanes: int | None = None
    if source is not None and g.value_type(source.operands[0].value) == typ:
        bound = source.operands[0].value
    elif constant is not None:
        wide_bits = wide.element_type.bits  # ty: ignore[unresolved-attribute]
        lanes = min(constant & ((1 << wide_bits) - 1), limit)
    else:
        limits = _splat(function_of(operation), wide, limit)
        clamped = _call(operation.block, "umin", wide, [y, limits])
        bound = build_value(
            operation.block,
            ops.I_Trunc,
            typ,
            (clamped.results[0],),
            CastProperties(flags=0),
            simplify=False,
        )
    for user in users:
        if lanes is not None:
            bound = _splat(function_of(user), typ, lanes)
        assert bound is not None
        narrowed = _call(user.block, "usub.sat", typ, [narrow, bound])
        replace_pure(user, narrowed)
    # Only its state is still read; it passes the state on.
    replace_pure(operation, narrowed)
    return True


def form_saturating_arithmetic(
    function: MIFunction, policy: VectorLegalizationPolicy
) -> bool:
    """Form the saturating operations the target has from their other
    spellings, and narrow truncated saturating differences; whether anything
    changed."""
    changed = False
    for block in function:
        for operation in list(block.operations):
            changed |= _form(operation, policy) or _narrow(operation, policy)
    return changed


def expand_saturating_arithmetic(
    operation: Operation, policy: VectorLegalizationPolicy
) -> Value:
    """A saturating sum or difference of vectors without an instruction of
    its own in other vector operations, as LLVM's `expandAddSubSat()`:

    - `usub.sat(a, b)` is `umax(a, b) - b` where the target has `umax`,
      else `a >u b ? a - b : 0`, which masks make an `and`;
    - `uadd.sat(a, b)` is `umin(a, ~b) + b` where it has `umin`, else
      `a >u a + b ? -1 : a + b`, an `or`;
    - `sadd.sat(a, b)` and `ssub.sat(a, b)` compute the wrapping result `s`
      and take `(s >> (bits - 1)) ^ min` where it overflowed: where `s <
      a` differs from `b < 0` (`b > 0` for a difference).

    Non-constant operands are frozen: compares and arithmetic must see the
    same choice of an undefined lane."""
    block = operation.block
    function = function_of(block)
    kind = saturating_kind(operation)
    assert kind is not None
    typ = g.value_type(operation.results[0])
    assert isinstance(typ, VectorType) and isinstance(typ.element_type, IntegerType)
    bits = typ.element_type.bits
    mask = VectorType(IntegerType(1), typ.num_elements)
    a, b = (
        argument
        if g.matches(argument, ops.I_Constant)
        else build_value(
            block,
            ops.I_Freeze,
            typ,
            (argument,),
            MIOperationProperties(),
            simplify=False,
        )
        for argument in g.call_arguments(operation)
    )
    if kind == "usub":
        if policy.native_minmax("umax", typ):
            maximum = _call(block, "umax", typ, [a, b])
            return build_value(
                block,
                ops.I_Sub,
                typ,
                (maximum.results[0], b),
                BinOpProperties(),
                simplify=False,
            )
        difference = build_value(
            block,
            ops.I_Sub,
            typ,
            (a, b),
            BinOpProperties(),
            simplify=False,
        )
        borrow = build_value(
            block,
            ops.I_ICmp,
            mask,
            (a, b),
            CompareProperties(pred=Predicate.UGT),
            simplify=False,
        )
        return build_value(
            block,
            ops.I_Select,
            typ,
            (borrow, difference, _splat(function, typ, 0)),
            SelectProperties(),
            simplify=False,
        )
    if kind == "uadd":
        if policy.native_minmax("umin", typ):
            constant = _lane_constant(b)
            inverse = (
                _splat(function, typ, ~constant)
                if constant is not None
                else build_value(
                    block,
                    ops.I_Xor,
                    typ,
                    (b, _splat(function, typ, -1)),
                    BinOpProperties(),
                    simplify=False,
                )
            )
            minimum = _call(block, "umin", typ, [a, inverse])
            return build_value(
                block,
                ops.I_Add,
                typ,
                (minimum.results[0], b),
                BinOpProperties(),
                simplify=False,
            )
        total = build_value(
            block,
            ops.I_Add,
            typ,
            (a, b),
            BinOpProperties(),
            simplify=False,
        )
        carry = build_value(
            block,
            ops.I_ICmp,
            mask,
            (a, total),
            CompareProperties(pred=Predicate.UGT),
            simplify=False,
        )
        return build_value(
            block,
            ops.I_Select,
            typ,
            (carry, _splat(function, typ, -1), total),
            SelectProperties(),
            simplify=False,
        )
    add = kind == "sadd"
    result = build_value(
        block,
        ops.I_Add if add else ops.I_Sub,
        typ,
        (a, b),
        BinOpProperties(),
        simplify=False,
    )
    below = build_value(
        block,
        ops.I_ICmp,
        mask,
        (result, a),
        CompareProperties(pred=Predicate.SLT),
        simplify=False,
    )
    side = build_value(
        block,
        ops.I_ICmp,
        mask,
        (b, _splat(function, typ, 0)),
        CompareProperties(pred=Predicate.SLT if add else Predicate.SGT),
        simplify=False,
    )
    overflow = build_value(
        block, ops.I_Xor, mask, (below, side), BinOpProperties(), simplify=False
    )
    sign = build_value(
        block,
        ops.I_AShr,
        typ,
        (result, _splat(function, typ, bits - 1)),
        BinOpProperties(),
        simplify=False,
    )
    bound = build_value(
        block,
        ops.I_Xor,
        typ,
        (sign, _splat(function, typ, 1 << (bits - 1))),
        BinOpProperties(),
        simplify=False,
    )
    return build_value(
        block,
        ops.I_Select,
        typ,
        (overflow, bound, result),
        SelectProperties(),
        simplify=False,
    )
