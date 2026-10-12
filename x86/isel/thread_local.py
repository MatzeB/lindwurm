"""Expand thread-local addresses into the x86-64 access sequences.

`lower_thread_locals()` replaces every I_ThreadLocal of generic MIR by the
operations of x86/generic_ops.py that compute it in its TLS model: the
thread pointer plus an offset (local and initial exec), __tls_get_addr
(general dynamic), the module's block from __tls_get_addr plus an offset
(local dynamic), or on Darwin a call through the variable's descriptor. Run
it in lower_x86_mir(), after constant expressions are expanded and before
ABI planning. The design, and why the calls take no state, are in
doc/x86_isel.md.
"""

from __future__ import annotations

from ir.ir import Operation
from isel import generic_ops as ops
from isel import matchers as g
from isel.rewrite import emit_before, replace_pure
from llvm_ir.globals import GlobalValue
from llvm_ir.target import ObjectFormat
from llvm_ir.thread_local import ThreadLocalMode
from llvm_ir.types import IntegerType, PointerType
from mir.mifunction import MIFunction
from x86.generic_ops import (
    I_ThreadPointer,
    I_TLSAddress,
    I_TLSModuleBase,
    I_TLSOffset,
    I_TLVAddress,
)
from x86.policy import X86Policy


def tls_model(variable: GlobalValue, shared_library: bool) -> ThreadLocalMode:
    """The model to access `variable` with, as LLVM's
    TargetMachine::getTLSModel(): code for a shared library cannot know the
    offset of a variable from the thread pointer, only its offset in the
    module's block if the variable is in this module (`dso_local`); an
    executable can have the offset of its own variables as a constant and that
    of the others from the GOT. A model the IR asks for wins where it is
    more specific."""
    local = variable.dso_local
    if shared_library:
        model = (
            ThreadLocalMode.LOCAL_DYNAMIC if local else ThreadLocalMode.GENERAL_DYNAMIC
        )
    else:
        model = ThreadLocalMode.LOCAL_EXEC if local else ThreadLocalMode.INITIAL_EXEC
    declared = getattr(variable, "thread_local_mode", None)
    assert isinstance(declared, ThreadLocalMode)
    return declared if declared.value > model.value else model


def _expand(
    operation: Operation, policy: X86Policy, module_base: list[str]
) -> Operation:
    variable = g.thread_local_variable(operation.results[0])
    assert variable is not None
    typ = g.value_type(operation.results[0])
    assert isinstance(typ, PointerType)
    if typ.address_space_id != 0:
        raise ValueError(f"Thread-local @{variable.name} outside address space 0")
    symbol = variable.name
    if policy.object_format is ObjectFormat.MACHO:
        return emit_before(operation, I_TLVAddress, typ, (), symbol=symbol)
    if policy.object_format is not ObjectFormat.ELF:
        raise ValueError(f"No thread-local variables for {policy.object_format}")
    model = tls_model(variable, policy.shared_library)
    if model is ThreadLocalMode.GENERAL_DYNAMIC:
        return emit_before(operation, I_TLSAddress, typ, (), symbol=symbol)
    if model is ThreadLocalMode.LOCAL_DYNAMIC:
        # Any variable of the module names its block; using one for the whole
        # function lets CSE share the call.
        if not module_base:
            module_base.append(symbol)
        base = emit_before(operation, I_TLSModuleBase, typ, (), symbol=module_base[0])
    else:
        base = emit_before(
            operation,
            I_ThreadPointer,
            typ,
            (),
            segment=policy.thread_pointer_segment,
        )
    offset = emit_before(
        operation, I_TLSOffset, IntegerType(64), (), symbol=symbol, model=model
    )
    return emit_before(operation, ops.I_PtrAdd, typ, (base, offset))


def lower_thread_locals(function: MIFunction, policy: X86Policy) -> bool:
    """Replace each thread-local address by its access sequence."""
    changed = False
    module_base: list[str] = []
    for block in function:
        for operation in tuple(block.operations):
            if operation.name is ops.I_ThreadLocal:
                replace_pure(operation, _expand(operation, policy, module_base))
                changed = True
    return changed
