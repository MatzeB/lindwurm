"""Lower resume and llvm.eh.typeid.for on generic MIR with landing pads.

Resume extracts the exception pointer from the pad result and passes it
to the unwinder. Type IDs depend on the same landing pad order used
to build the exception table.
"""

from __future__ import annotations

from ir.ir import Operation
from ir.mutate import invalidate_operation
from isel import matchers as g
from isel.generic_build import build, build_iconst, build_value
from isel.generic_ops import I_ExtractValue, I_Resume, I_Unreachable, IndicesProperties
from isel.rewrite import RewriteContext, RewriteRule
from isel.rewrite_utils import replace_pure
from isel.runtime_calls import build_runtime_call
from llvm_ir.constants import ConstantPointerNull
from llvm_ir.globals import GlobalValue
from llvm_ir.types import IntegerType, PointerType, typ_void
from mir.exceptions import FunctionExceptions, exception_type_ids
from mir.mifunction import MIFunction, landing_pads
from mir.mioperation import MIOperationProperties
from mir.mistate import input_state, type_state


def _lower_resume(_ctx: RewriteContext, operation: Operation) -> bool:
    block = operation.block
    exception = build_value(
        block,
        I_ExtractValue,
        PointerType(0),
        (operation.operands[0].value,),
        IndicesProperties(indices=(0,)),
    )
    call = build_runtime_call(block, "_Unwind_Resume", typ_void, (exception,))
    call.add_operand(input_state(operation))
    state = call.add_result(type_state)
    # Build a fresh terminator rather than retaining parsed Resume operand
    # constraints after replacing its exception/state operands by one state.
    build(block, I_Unreachable, (state,), MIOperationProperties())
    invalidate_operation(operation)
    return True


R_LOWER_RESUME = RewriteRule(_lower_resume, operations=(I_Resume,))


def _lower_type_id(ctx: RewriteContext, operation: Operation) -> bool:
    """`llvm.eh.typeid.for` is the constant type ID of its type info, the
    selector value a landing pad compares the unwinder's against
    (`exception_type_ids()` in mir/exceptions.py)."""
    function = ctx.function
    (argument,) = g.call_arguments(operation)
    payload = g.payload(argument)
    if isinstance(payload, ConstantPointerNull):
        type_info = None
    elif isinstance(payload, GlobalValue):
        type_info = payload.name
    else:
        raise ValueError(f"llvm.eh.typeid.for of {type(payload).__name__}")
    ids = exception_type_ids(landing_pads(function))
    # A type info no landing pad names gets the next number, as in LLVM.
    number = ids.get(type_info, len(ids) + 1)
    replace_pure(operation, build_iconst(function, IntegerType(32), number))
    return True


# The historical startswith check, including the unsuffixed name.
R_LOWER_TYPE_ID = RewriteRule(_lower_type_id, callee_prefixes=("llvm.eh.typeid.for",))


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
