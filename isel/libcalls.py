"""Optional LLVM intrinsic expansions to ordinary library calls.

The target supplies the C ABI's integer types and chooses whether to use a
libcall. Returned calls are temporary instructions: select them explicitly with
the original intrinsic as their state anchor, then map the resulting state back
to that intrinsic. They must never enter the ordinary LLVM state-chain walk.
"""

from __future__ import annotations

from isel.isel import ISelContext, isel_temporary_block
from isel.memops import memory_intrinsic_routine
from isel.mir_patterns import Call, Value, ZExt
from llvm_ir.function import Function
from llvm_ir.linkage import Linkage
from llvm_ir.types import FunctionType, IntegerType, PointerType


def expand_memory_intrinsic(
    ctx: ISelContext,
    value: Value,
    *,
    size_type: IntegerType,
    int_type: IntegerType,
) -> Call | None:
    """Lower nonvolatile memcpy/memmove/memset in address space zero.

    Return None for inline/atomic variants, volatile accesses, other address
    spaces, or lengths wider than size_t; those require different lowering.
    The target must provide a C library implementing the named routine.
    """
    if not isinstance(value, Call):
        return None
    routine = memory_intrinsic_routine(value, size_type.bits)
    if routine is None:
        return None
    assert isinstance(value, Call)
    arguments = value.arguments
    length_type = arguments[2].type
    assert isinstance(length_type, IntegerType)
    pointer_type = PointerType(0)
    if int_type.bits < 8 or size_type.bits < 1:
        raise ValueError("Invalid C integer types for memory libcall")

    block = isel_temporary_block(ctx, value)
    destination, source, length = arguments[:3]
    if routine == "memset" and int_type.bits > 8:
        source = ZExt(int_type, block, source)
        block.append(source)
    if length_type.bits < size_type.bits:
        length = ZExt(size_type, block, length)
        block.append(length)
    parameters = (pointer_type, source.type, size_type)
    function_type = FunctionType(pointer_type, parameters, False)
    function = Function(
        type=pointer_type,
        name=routine,
        linkage=Linkage.EXTERNAL,
        value_type=function_type,
    )
    call = Call(block, function_type, function, (destination, source, length), False)
    block.append(call)
    return call
