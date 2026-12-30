"""Build ordinary generic MIR libc calls before ABI planning/legalization.

The caller inserts state and replaces the original intrinsic. Calls and any
argument extensions are ordinary operations in the input function.
"""

from __future__ import annotations

from ir.ir import Operation
from isel import generic_ops
from isel import matchers as g
from isel.calls import build_call, build_call_properties
from isel.generic_build import build_constant, build_value, function_of
from isel.generic_ops import CastProperties
from isel.lower_memops import memory_intrinsic_routine
from llvm_ir.instructions import TailCallKind
from llvm_ir.types import FunctionType, IntegerType, PointerType
from mir.pseudo_probe import call_probe, set_call_probe

from .rewrite_utils import declare_function


def expand_memory_intrinsic(
    value: Operation,
    *,
    size_type: IntegerType,
    int_type: IntegerType,
    allow_volatile: bool = False,
) -> Operation | None:
    """Lower nonvolatile memcpy/memmove/memset in address space zero, and
    volatile ones with `allow_volatile`, as LLVM calls the library for a
    volatile one it does not expand.

    Return None for inline/atomic variants, volatile accesses without
    `allow_volatile`, other address spaces, or lengths wider than size_t;
    those require different lowering.
    The target must provide a C library implementing the named routine.
    """
    block = value.block
    if value.name is not generic_ops.I_BuiltinCall:
        return None
    routine = memory_intrinsic_routine(
        value, size_type.bits, allow_volatile=allow_volatile
    )
    if routine is None:
        return None
    arguments = g.call_arguments(value)
    length_type = g.value_type(arguments[2])
    assert isinstance(length_type, IntegerType)
    pointer_type = PointerType(0)
    if int_type.bits < 8 or size_type.bits < 1:
        raise ValueError("Invalid C integer types for memory libcall")

    destination, source, length = arguments[:3]
    if routine == "memset" and int_type.bits > 8:
        source = build_value(
            block,
            generic_ops.I_ZExt,
            int_type,
            (source,),
            CastProperties(),
        )

    if length_type.bits < size_type.bits:
        length = build_value(
            block,
            generic_ops.I_ZExt,
            size_type,
            (length,),
            CastProperties(),
        )

    parameters = (pointer_type, g.value_type(source), size_type)
    function_type = FunctionType(pointer_type, parameters, False)
    function = declare_function(
        function_of(value), routine, function_type, pointer_type
    )
    tail_kind = (
        TailCallKind.NOTAIL
        if g.call_properties(value).tail_kind is TailCallKind.NOTAIL
        else TailCallKind.NONE
    )
    call = build_call(
        block,
        function_type.return_type,
        (
            build_constant(function_of(value), function),
            destination,
            source,
            length,
        ),
        build_call_properties(
            generic_ops.I_Call,
            {
                "function_type": function_type,
                "num_arguments": 3,
                "tail_kind": tail_kind,
                "runtime_call": True,
                "argument_attributes": (),
                "return_attributes": (),
                "attributes": (),
                "calling_convention": 0,
                "bundles": [],
                "forwards_variadic_arguments": False,
            },
        ),
    )
    # The middle end may have made the intrinsic of a library call.
    set_call_probe(call, call_probe(value))
    return call
