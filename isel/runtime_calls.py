"""Calls of runtime library functions that stand for operations.

build_runtime_call() calls a helper as an operation would read its
arguments; reads_no_order() says whether an operation needs no order, so
that its call may read the arbitrary state. lower_i128_division() turns
an i128 `sdiv`, `udiv`, `srem` or `urem` into `__divti3` and its
siblings, as LLVM's targets without a 128-bit divide do; the call keeps
the division's state.

The floating-point helpers, for the operations a target does not select:
libm_intrinsic() says which intrinsic of `LIBM_FUNCTIONS` (or `fma`) an
operation is, and lower_libm_call() calls the C library's function of
that name (`sinf` for float, `sinl` for x86_fp80), keeping the
intrinsic's state. lower_runtime_function() calls those of
`RUNTIME_FUNCTIONS`, intrinsics called by another name or with other
arguments: `ldexp`, `fmaxl` and `fminl` and the `powi` helpers of
compiler-rt and libgcc. lower_frem() calls `fmod` for a scalar `frem`,
lower_i128_conversion() `__floattidf` and its siblings for a conversion
between i128 and a float. Both are pure: their calls read the ARBITRARY
state, as LLVM's libcalls from the entry chain, since `fmod` at most sets
`errno`, which LLVM does not order either.

Each lowering replaces the operation and returns the call, or None when
it does not apply, so that a target can finish the call (split its
boundary values) where it builds calls after its boundaries.
"""

from __future__ import annotations

from ir.ir import Block, Operation, OperationName, Value
from isel import generic_ops as ops
from isel import matchers as g
from isel.call_state import UNORDERED_ATTRIBUTES
from isel.calls import build_call, build_call_properties, callee_name
from isel.generic_build import build_constant, function_of
from isel.rewrite_utils import declare_function, replace_call, replace_pure
from llvm_ir.instructions import TailCallKind
from llvm_ir.types import (
    FunctionType,
    IntegerType,
    Type,
    typ_double,
    typ_float,
    typ_half,
    typ_x86_fp80,
)
from mir.arbitrary import arbitrary_state, is_arbitrary
from mir.mifunction import MIFunction
from mir.mistate import optional_input_state, type_state

I128_DIVISION: dict[OperationName, str] = {
    ops.I_SDiv: "__divti3",
    ops.I_UDiv: "__udivti3",
    ops.I_SRem: "__modti3",
    ops.I_URem: "__umodti3",
}


def reads_no_order(operation: Operation) -> bool:
    """Whether `operation` reads no state or the arbitrary one."""
    state = optional_input_state(operation)
    return state is None or is_arbitrary(state)


def build_runtime_call(
    block: Block,
    name: str,
    typ: Type,
    arguments: tuple[Value | Operation, ...],
    *,
    unordered: bool = False,
) -> Operation:
    """A call of the runtime function `name`; `unordered` when it stands for
    an operation with nothing to order, and so reads the arbitrary state."""
    function_type = FunctionType(
        typ, tuple(g.value_type(g.result_value(v)) for v in arguments), False
    )
    target = declare_function(function_of(block), name, function_type)
    return build_call(
        block,
        typ,
        (
            build_constant(function_of(block), target),
            *(g.result_value(value) for value in arguments),
        ),
        build_call_properties(
            ops.I_Call,
            {
                "function_type": function_type,
                "num_arguments": len(arguments),
                "tail_kind": TailCallKind.NONE,
                "runtime_call": True,
                "argument_attributes": (),
                "return_attributes": (),
                "attributes": UNORDERED_ATTRIBUTES if unordered else (),
                "calling_convention": 0,
                "bundles": [],
                "forwards_variadic_arguments": False,
            },
        ),
    )


def lower_i128_division(operation: Operation) -> Operation | None:
    """An i128 division or remainder as a call of its runtime helper: the
    call, or None for another width."""
    if g.value_type(operation.results[0]) != IntegerType(128):
        return None
    call = build_runtime_call(
        operation.block,
        I128_DIVISION[operation.name],
        IntegerType(128),
        tuple(g.data_inputs(operation)),
        unordered=reads_no_order(operation),
    )
    replace_call(operation, call)
    return call


LIBM_FUNCTIONS = frozenset(
    (
        "acos",
        "asin",
        "atan",
        "atan2",
        "ceil",
        "cos",
        "cosh",
        "exp",
        "exp10",
        "exp2",
        "floor",
        "log",
        "log10",
        "log2",
        "nearbyint",
        "pow",
        "rint",
        "round",
        "roundeven",
        "sin",
        "sinh",
        "tan",
        "tanh",
        "trunc",
    )
)
_LIBM_TYPES = {"f32": typ_float, "f64": typ_double, "f80": typ_x86_fp80}


def libm_intrinsic(operation: Operation) -> tuple[str, Type] | None:
    """The function and type of a scalar `llvm.<function>.<type>` of
    `LIBM_FUNCTIONS` or `llvm.fma` of float, double or x86_fp80, or None.
    Raise ValueError for one whose signature does not match its name."""
    if g.call_properties(operation).bundles:
        return None
    name = callee_name(operation)
    parts = name.split(".")
    if len(parts) != 3:
        return None
    if (parts[1] not in LIBM_FUNCTIONS and parts[1] != "fma") or parts[
        2
    ] not in _LIBM_TYPES:
        return None
    typ = _LIBM_TYPES[parts[2]]
    arguments = g.call_arguments(operation)
    if (
        g.call_properties(operation).function_type.return_type is not typ
        or len(arguments)
        != (3 if parts[1] == "fma" else 2 if parts[1] in ("atan2", "pow") else 1)
        or any(g.value_type(arg) is not typ for arg in arguments)
    ):
        raise ValueError(f"Invalid floating-point intrinsic {name}")
    return parts[1], typ


def lower_libm_call(operation: Operation, function: str, typ: Type) -> Operation:
    """The intrinsic of `libm_intrinsic()` as a call of the C library."""
    call = build_runtime_call(
        operation.block,
        function + ("f" if typ is typ_float else "l" if typ is typ_x86_fp80 else ""),
        typ,
        tuple(g.call_arguments(operation)),
        # It keeps the state of the intrinsic it stands for.
        unordered=reads_no_order(operation),
    )
    replace_call(operation, call)
    return call


# Intrinsics called by another name or with other arguments than those of
# `LIBM_FUNCTIONS`.
RUNTIME_FUNCTIONS: dict[str, tuple[str, tuple[Type, ...]]] = {
    "llvm.ldexp.f32.i32": ("ldexpf", (typ_float, IntegerType(32))),
    "llvm.ldexp.f64.i32": ("ldexp", (typ_double, IntegerType(32))),
    "llvm.ldexp.f80.i32": ("ldexpl", (typ_x86_fp80, IntegerType(32))),
    "llvm.powi.f32.i32": ("__powisf2", (typ_float, IntegerType(32))),
    "llvm.powi.f64.i32": ("__powidf2", (typ_double, IntegerType(32))),
    "llvm.powi.f80.i32": ("__powixf2", (typ_x86_fp80, IntegerType(32))),
    "llvm.maxnum.f80": ("fmaxl", (typ_x86_fp80, typ_x86_fp80)),
    "llvm.minnum.f80": ("fminl", (typ_x86_fp80, typ_x86_fp80)),
}


def lower_runtime_function(operation: Operation) -> Operation | None:
    """A call of `RUNTIME_FUNCTIONS`, whose result has the type of the
    first argument, or None for an intrinsic with operand bundles. Raise
    ValueError for one whose signature does not match its name."""
    if g.call_properties(operation).bundles:
        return None
    name = callee_name(operation)
    function, types = RUNTIME_FUNCTIONS[name]
    arguments = tuple(g.call_arguments(operation))
    if tuple(map(g.value_type, arguments)) != types:
        raise ValueError(f"Invalid floating-point intrinsic {name}")
    call = build_runtime_call(
        operation.block,
        function,
        types[0],
        arguments,
        unordered=reads_no_order(operation),
    )
    replace_call(operation, call)
    return call


def _pure_runtime_call(
    function: MIFunction, operation: Operation, name: str, typ: Type
) -> Operation:
    """Replace the pure `operation` by a call of `name` on its operands that
    reads and writes the ARBITRARY state."""
    call = build_runtime_call(
        operation.block,
        name,
        typ,
        tuple(g.data_inputs(operation)),
        unordered=True,
    )
    call.add_operand(arbitrary_state(function))
    call.add_result(type_state)
    replace_pure(operation, call)
    return call


def lower_frem(function: MIFunction, operation: Operation) -> Operation | None:
    """A scalar `frem` of float, double or x86_fp80 as a call of `fmodf`,
    `fmod` or `fmodl`, which compute the same remainder, truncated toward
    zero with the sign of the dividend; None for another type. Vector
    legalization has unrolled vector `frem` into these."""
    typ = g.value_type(operation.results[0])
    if typ not in (typ_float, typ_double, typ_x86_fp80):
        return None
    name = "fmod" if typ is typ_double else "fmodl" if typ is typ_x86_fp80 else "fmodf"
    return _pure_runtime_call(function, operation, name, typ)


I128_CONVERSIONS = (ops.I_SIToFP, ops.I_UIToFP, ops.I_FPToSI, ops.I_FPToUI)
_CONVERSION_SUFFIXES = {
    typ_half: "hf",
    typ_float: "sf",
    typ_double: "df",
    typ_x86_fp80: "xf",
}


def lower_i128_conversion(
    function: MIFunction, operation: Operation
) -> Operation | None:
    """A conversion between i128 and half, float, double or x86_fp80 as a
    call of its compiler runtime helper, `__floattidf` and its siblings;
    None for other types."""
    name = operation.name
    typ = g.value_type(operation.results[0])
    (source,) = g.data_inputs(operation)
    to_float = name in (ops.I_SIToFP, ops.I_UIToFP)
    source_type = g.value_type(source)
    float_type = typ if to_float else source_type
    suffix = _CONVERSION_SUFFIXES.get(float_type)
    if (source_type if to_float else typ) != IntegerType(128) or suffix is None:
        return None
    if to_float:
        prefix = "float" if name is ops.I_SIToFP else "floatun"
        helper = f"__{prefix}ti{suffix}"
    else:
        prefix = "fix" if name is ops.I_FPToSI else "fixuns"
        helper = f"__{prefix}{suffix}ti"
    return _pure_runtime_call(function, operation, helper, typ)
