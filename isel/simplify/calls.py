"""Calls: the rules of intrinsic calls, by the specification they are in.

`simplify_call()` is the `I_BuiltinCall` rule. It reads the intrinsic a call
calls and its data arguments, and leaves calls of other functions alone.
`keeps_operation()` says whether a simplified call must stay for its
effects, as wouldInstructionBeTriviallyDead does.
"""

from __future__ import annotations

from collections.abc import Sequence

from ir.ir import Operation
from isel.call_properties import builtin_name
from isel.generic_ops import I_BuiltinCall, I_Global, LLVMSourceProperties
from llvm_ir.constants import Constant
from llvm_ir.function import Function
from llvm_ir.types import Type as LLVMType
from mir.mistate import type_state

from .context import (
    Simplified,
    SimplifyContext,
    Term,
    intrinsic,
    intrinsic_base,
    producer,
    property_flags,
)
from .fp_arithmetic import FP_INTRINSICS, constrained_environment, simplify_fp_call
from .integer_builtins import simplify_integer_call
from .vectors import VECTOR_INTRINSICS, simplify_vector_call


def called_intrinsic(term: Term) -> str | None:
    """The base name of the intrinsic a call's callee operand names."""
    target = producer(term, I_Global)
    if target is None:
        return None
    source = target.properties
    if not isinstance(source, LLVMSourceProperties) or not isinstance(
        source.value, Function
    ):
        return None
    name = source.value.name
    return intrinsic_base(name) if name.startswith("llvm.") else None


def simplify_call(
    ctx: SimplifyContext,
    operands: Sequence[Term],
    typ: LLVMType,
    properties: object,
) -> Simplified | None:
    if typ is None:
        return None

    name = intrinsic_base(builtin_name(properties))
    arguments = [
        operand
        for operand in operands
        if isinstance(operand, Constant) or operand.type is not type_state
    ]
    if name in FP_INTRINSICS:
        flags = property_flags(properties)
        return simplify_fp_call(ctx, name, arguments, typ, flags)
    if name in VECTOR_INTRINSICS:
        return simplify_vector_call(ctx, name, arguments, typ)
    return simplify_integer_call(ctx, name, arguments, typ)


def keeps_operation(operation: Operation) -> bool:
    """Whether a call is kept when its result is replaced: a constrained
    call with strict exceptions."""
    if operation.name is not I_BuiltinCall or not operation.results:
        return False
    found = intrinsic(operation.results[0])
    if found is None or not found[0].startswith("llvm.experimental.constrained."):
        return False
    env = constrained_environment(found[1])
    return env is None or env.exceptions == "strict"
