"""Calls of runtime library functions that stand for operations.

build_runtime_call() calls a helper as an operation would read its
arguments; reads_no_order() says whether an operation needs no order, so
that its call may read the arbitrary state. lower_i128_division() turns
an i128 `sdiv`, `udiv`, `srem` or `urem` into `__divti3` and its
siblings, as LLVM's targets without a 128-bit divide do; the call keeps
the division's state.
"""

from __future__ import annotations

from ir.ir import Block, Operation, OperationName, Value
from isel import generic_ops as ops
from isel import matchers as g
from isel.call_state import UNORDERED_ATTRIBUTES
from isel.calls import build_call, build_call_properties
from isel.generic_build import build_constant, function_of
from isel.rewrite_utils import declare_function, replace_call
from llvm_ir.instructions import TailCallKind
from llvm_ir.types import FunctionType, IntegerType, Type
from mir.arbitrary import is_arbitrary
from mir.mistate import optional_input_state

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
