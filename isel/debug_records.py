"""Debug records before the transfer: what they say, taken off the code.

A debug record (`#dbg_value(i32 %x, !var, ...)`) or `llvm.dbg.*` call
refers to values, and our LLVM IR counts that as a use, which passes read
as a reason to keep or not to fold a value. Debug information must not
change code (doc/debug_info.md), so the pipeline's first stage takes what
milestone 1 needs, the subprogram and the variables the records name, and
erases the records before strength reduction sees them:

    debug = detach_debug_records(llvm_function)   # FunctionDebug or None
"""

from __future__ import annotations

from debuginfo.metadata import subprogram_of
from llvm_ir.function import Function
from llvm_ir.metadata import MDNode, MDSpecializedNode
from llvm_ir.transform import drop_debug_instructions, is_debug_instruction
from mir.mifunction import FunctionDebug


def function_debug(llvm_function: Function) -> FunctionDebug | None:
    """The function's subprogram and the local variables its debug
    instructions name, in first-use order; None without a subprogram."""
    subprogram = subprogram_of(llvm_function)
    if subprogram is None:
        return None
    variables: dict[MDNode, None] = {}
    for block in llvm_function.basic_blocks:
        for instruction in block:
            if not is_debug_instruction(instruction):
                continue
            for operand in instruction.operands:
                metadata = getattr(operand, "metadata", None)
                if (
                    isinstance(metadata, MDSpecializedNode)
                    and metadata.kind == "DILocalVariable"
                ):
                    variables.setdefault(metadata, None)
    return FunctionDebug(subprogram, tuple(variables))


def detach_debug_records(llvm_function: Function) -> FunctionDebug | None:
    """`function_debug()`, then erase the debug instructions."""
    debug = function_debug(llvm_function)
    drop_debug_instructions(llvm_function)
    return debug
