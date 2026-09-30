"""Optional LLVM intrinsic expansions to ordinary library calls.

The target supplies the C ABI's integer types and chooses whether to use a
libcall. Returned calls are temporary instructions: select them explicitly with
the original intrinsic as their state anchor, then map the resulting state back
to that intrinsic. They must never enter the ordinary generic state walk.
"""

from __future__ import annotations

from ir.ir import Operation
from isel import generic as g
from isel import generic_ops
from isel.isel import ISelContext, isel_temporary_block
from isel.memops import memory_intrinsic_routine
from llvm_ir.function import Function
from llvm_ir.instructions import TailCallKind
from llvm_ir.linkage import Linkage
from llvm_ir.types import FunctionType, IntegerType, PointerType


def expand_memory_intrinsic(
    ctx: ISelContext,
    value: g.SourceValue,
    *,
    size_type: IntegerType,
    int_type: IntegerType,
) -> Operation | None:
    """Lower nonvolatile memcpy/memmove/memset in address space zero.

    Return None for inline/atomic variants, volatile accesses, other address
    spaces, or lengths wider than size_t; those require different lowering.
    The target must provide a C library implementing the named routine.
    """
    if not g.matches(value, generic_ops.I_Call):
        return None
    routine = memory_intrinsic_routine(g.operation(value), size_type.bits)
    if routine is None:
        return None
    assert g.matches(value, generic_ops.I_Call)
    arguments = g.call_arguments(value)
    length_type = g.value_type(arguments[2])
    assert isinstance(length_type, IntegerType)
    pointer_type = PointerType(0)
    if int_type.bits < 8 or size_type.bits < 1:
        raise ValueError("Invalid C integer types for memory libcall")

    block = isel_temporary_block(ctx, value)
    destination, source, length = arguments[:3]
    if routine == "memset" and int_type.bits > 8:
        source = g.emit(block, generic_ops.I_ZExt, int_type, (source,))

    if length_type.bits < size_type.bits:
        length = g.emit(block, generic_ops.I_ZExt, size_type, (length,))

    parameters = (pointer_type, g.value_type(source), size_type)
    function_type = FunctionType(pointer_type, parameters, False)
    function = Function(
        type=pointer_type,
        name=routine,
        linkage=Linkage.EXTERNAL,
        value_type=function_type,
    )
    call = g.emit(
        block,
        generic_ops.I_Call,
        function_type.return_type,
        (
            function,
            *(destination, source, length),
        ),
        function_type=function_type,
        num_arguments=len((destination, source, length)),
        tail_kind=TailCallKind.TAIL if False else TailCallKind.NONE,
        argument_attributes=(),
        return_attributes=(),
        attributes=(),
        attribute_groups=(),
        calling_convention=0,
        bundles=[],
        forwards_variadic_arguments=False,
    )

    return call
