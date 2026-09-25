"""Optional LLVM intrinsic expansions to ordinary library calls.

The target supplies the C ABI's integer types and chooses whether to use a
libcall. Returned calls are temporary instructions: select them explicitly with
the original intrinsic as their state anchor, then map the resulting state back
to that intrinsic. They must never enter the ordinary LLVM state-chain walk.
"""

from __future__ import annotations

from isel.isel import ISelContext, isel_temporary_block
from llvm_ir.constants import ConstantInt
from llvm_ir.function import Function
from llvm_ir.instructions import Call, ZExt
from llvm_ir.linkage import Linkage
from llvm_ir.types import FunctionType, IntegerType, PointerType, typ_void
from llvm_ir.values import Value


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
    name = value.operands[Call.OP_target].name or ""
    parts = name.split(".")
    if len(parts) < 3 or parts[0] != "llvm":
        return None
    routine = parts[1]
    if routine not in ("memcpy", "memmove", "memset"):
        return None
    pointer_suffix = "p0" if routine == "memset" else "p0.p0"
    prefix = f"llvm.{routine}.{pointer_suffix}.i"
    if not name.startswith(prefix) or not name[len(prefix) :].isdigit():
        return None
    length_type = IntegerType(int(name[len(prefix) :]))
    pointer_type = PointerType(0)
    arguments = value.arguments
    expected = [
        pointer_type,
        IntegerType(8) if routine == "memset" else pointer_type,
        length_type,
        IntegerType(1),
    ]
    if (
        value.type is not typ_void
        or [argument.type for argument in arguments] != expected
        or value.function_type.variable_arguments
        or not isinstance(arguments[-1], ConstantInt)
    ):
        raise ValueError(f"Invalid memory intrinsic {name}")
    if (
        arguments[-1].value != 0
        or length_type.bits > size_type.bits
        or value.bundles
        or value.calling_convention != 0
    ):
        return None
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
