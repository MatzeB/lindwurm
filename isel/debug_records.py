"""Debug records before the transfer: what they say, taken off the code.

A debug record (`#dbg_value(i32 %x, !var, ...)`) or `llvm.dbg.*` call
refers to values, and our LLVM IR counts that as a use, which passes read
as a reason to keep or not to fold a value. Debug information must not
change code (doc/debug_info.md), so the pipeline's first stage takes what
the writer needs, the subprogram, the variables the records name and the
subprograms inlined and called, and erases the records before strength
reduction sees them:

    debug = detach_debug_records(llvm_function)   # FunctionDebug or None
"""

from __future__ import annotations

from debuginfo.metadata import DI, is_definition, scope_subprogram, subprogram_of
from llvm_ir.function import Function
from llvm_ir.instructions import CallBase
from llvm_ir.metadata import MDNode, MDSpecializedNode
from llvm_ir.metadata_kinds import MD_DBG
from llvm_ir.transform import drop_debug_instructions, is_debug_instruction
from mir.mifunction import FunctionDebug


def function_debug(llvm_function: Function) -> FunctionDebug | None:
    """What the function's code says for debug information; None without a
    subprogram. Declarations of called functions count only where the
    subprogram promises a description of all its calls, as with llc."""
    subprogram = subprogram_of(llvm_function)
    if subprogram is None:
        return None
    describes_calls = "DIFlagAllCallsDescribed" in DI(subprogram).words("flags")
    variables: dict[MDNode, None] = {}
    inlined: dict[MDNode, None] = {}
    called: dict[MDNode, None] = {}
    locations: set[MDNode] = set()
    scopes: dict[MDNode, MDNode | None] = {}
    for block in llvm_function.basic_blocks:
        for instruction in block:
            if is_debug_instruction(instruction):
                for operand in instruction.operands:
                    metadata = getattr(operand, "metadata", None)
                    if (
                        isinstance(metadata, MDSpecializedNode)
                        and metadata.kind == "DILocalVariable"
                    ):
                        variables.setdefault(metadata, None)
                continue
            for kind, node in instruction.metadata or ():
                if kind == MD_DBG and isinstance(node, MDNode):
                    _add_inlined(node, inlined, locations, scopes)
            if describes_calls and isinstance(instruction, CallBase):
                target = instruction.operands[CallBase.OP_target]
                if isinstance(target, Function):
                    callee = subprogram_of(target)
                    if callee is not None and not is_definition(callee):
                        called.setdefault(callee, None)
    return FunctionDebug(
        subprogram,
        variables=tuple(variables),
        inlined=tuple(inlined),
        called=tuple(called),
    )


def _add_inlined(
    location: MDNode | None,
    inlined: dict[MDNode, None],
    locations: set[MDNode],
    scopes: dict[MDNode, MDNode | None],
) -> None:
    """Add the subprograms that the chain of `inlinedAt` from `location`
    names. `locations` are the ones seen, `scopes` the subprograms of the
    scopes seen."""
    while location is not None and location not in locations:
        locations.add(location)
        view = DI(location)
        caller = view.node("inlinedAt")
        scope = view.node("scope")
        if caller is None or scope is None:
            return
        if scope not in scopes:
            scopes[scope] = scope_subprogram(scope)
        subprogram = scopes[scope]
        if subprogram is not None:
            inlined.setdefault(subprogram, None)
        location = caller


def detach_debug_records(llvm_function: Function) -> FunctionDebug | None:
    """`function_debug()`, then erase the debug instructions."""
    debug = function_debug(llvm_function)
    drop_debug_instructions(llvm_function)
    return debug
