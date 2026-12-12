"""Rewrite x86 target intrinsics that generic MIR expresses exactly into it.

`llvm.x86.sse.comilt.ss(a, b)` and the other COMISS/UCOMISS and
COMISD/UCOMISD intrinsics compare lane 0 of their operands and give the
result as an i32:

    %r = call i32 @llvm.x86.sse.comilt.ss(<4 x float> %a, <4 x float> %b)
    ->
    %x = extractelement <4 x float> %a, i64 0
    %y = extractelement <4 x float> %b, i64 0
    %c = fcmp olt float %x, %y
    %r = zext i1 %c to i32

as LLVM's x86 lowering gives them: `eq` is ordered (ZF set, PF clear),
`neq` unordered (ZF clear or PF set), `lt`, `le`, `gt` and `ge` ordered.
COMI and UCOMI differ only in the exception a quiet NaN raises, which the
default floating-point environment does not observe. Selection then makes
the `ucomiss` and SETcc of any scalar `fcmp`.
"""

from __future__ import annotations

import re
from functools import partial

from ir.ir import Block, Operation, Value
from isel import matchers as g
from isel.generic_build import build_iconst, build_value, function_of
from isel.generic_ops import (
    BuiltinCallProperties,
    CastProperties,
    CompareProperties,
    I_ExtractElement,
    I_FCmp,
    I_ZExt,
)
from isel.rewrite import RewriteContext, RewriteRule
from isel.rewrite_utils import replace_pure
from llvm_ir.instructions import Predicate
from llvm_ir.types import (
    IntegerType,
    Type,
    VectorType,
    typ_double,
    typ_float,
)
from mir.mioperation import MIOperationProperties
from x86.gen.features import X86Feature
from x86.policy import X86Policy

_COMPARE = re.compile(r"llvm\.x86\.sse2?\.u?comi(eq|lt|le|gt|ge|neq)\.(ss|sd)")
_PREDICATES = {
    "eq": Predicate.OEQ,
    "neq": Predicate.UNE,
    "lt": Predicate.OLT,
    "le": Predicate.OLE,
    "gt": Predicate.OGT,
    "ge": Predicate.OGE,
}
_I32 = IntegerType(32)
_I64 = IntegerType(64)


def generic_intrinsic_rule(policy: X86Policy) -> RewriteRule[RewriteContext]:
    return RewriteRule(
        partial(_rewrite, policy),
        callee_prefixes=(
            "llvm.x86.sse.comi",
            "llvm.x86.sse.ucomi",
            "llvm.x86.sse2.comi",
            "llvm.x86.sse2.ucomi",
        ),
    )


def _rewrite(policy: X86Policy, _ctx: RewriteContext, call: Operation) -> bool:
    name = call.props(BuiltinCallProperties).callee_name
    function_type = g.call_properties(call).function_type
    arguments = g.call_arguments(call)
    types = tuple(g.value_type(argument) for argument in arguments)
    match = _COMPARE.fullmatch(name)
    if match is None:
        raise ValueError(f"Unknown intrinsic {name}")
    kind, precision = match.groups()
    element = typ_float if precision == "ss" else typ_double
    vector = VectorType(element, 4 if precision == "ss" else 2)
    if function_type.return_type != _I32 or types != (vector, vector):
        raise ValueError(f"Invalid signature for {name}")
    _check_feature(policy, name, precision == "sd")
    first, second = arguments
    replace_pure(call, _compare(call.block, element, first, second, _PREDICATES[kind]))
    return True


def _check_feature(policy: X86Policy, name: str, sse2: bool) -> None:
    feature = X86Feature.FeatureSSE2 if sse2 else X86Feature.FeatureSSE1
    if feature not in policy.features:
        raise ValueError(
            f"{name} requires the {'sse2' if sse2 else 'sse'} target feature"
        )


def _compare(
    block: Block, element: Type, a: Value, b: Value, predicate: Predicate
) -> Value:
    function = function_of(block)
    zero = build_iconst(function, _I64, 0)
    x, y = (
        build_value(
            block, I_ExtractElement, element, (v, zero), MIOperationProperties()
        )
        for v in (a, b)
    )
    compare = build_value(
        block, I_FCmp, IntegerType(1), (x, y), CompareProperties(pred=predicate)
    )
    return build_value(block, I_ZExt, _I32, (compare,), CastProperties())
