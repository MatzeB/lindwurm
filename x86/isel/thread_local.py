"""Expand thread-local addresses into the x86-64 access sequences.

`thread_local_rule()` makes the rewrite rule that replaces every I_ThreadLocal
of generic MIR by the operations of x86/generic_ops.py that compute it in its
TLS model: the thread pointer plus an offset (local and initial exec),
__tls_get_addr (general dynamic), the module's block from __tls_get_addr
plus an offset (local dynamic), with TLS descriptors the thread pointer plus
the offset a descriptor call returns (general and local dynamic), or on
Darwin a call through the variable's descriptor. lower_x86_mir() runs it
among the lowering rules, which also expand the constant expressions that
may hold such addresses, before ABI planning. The design, and why the calls
take no state, are in doc/x86_isel.md.
"""

from __future__ import annotations

from functools import partial

from ir.ir import Operation, Value
from isel import generic_ops as ops
from isel import matchers as g
from isel.generic_build import build_value
from isel.generic_ext_ops import I_PtrAdd
from isel.generic_ops import BinOpProperties
from isel.rewrite import RewriteContext, RewriteRule
from isel.rewrite_utils import replace_pure
from llvm_ir.globals import GlobalValue
from llvm_ir.target import ObjectFormat
from llvm_ir.thread_local import ThreadLocalMode
from llvm_ir.types import IntegerType, PointerType
from mir.mioperation import MIOperationProperties
from x86.generic_ops import (
    I_ThreadPointer,
    I_TLSAddress,
    I_TLSDescriptor,
    I_TLSModuleBase,
    I_TLSOffset,
    I_TLVAddress,
    ThreadPointerProperties,
    TLSOffsetProperties,
    TLSSymbolProperties,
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


# The symbol whose TLS descriptor gives the offset of the module's block, which
# the linker defines (local dynamic with TLS descriptors).
TLS_MODULE_BASE = "_TLS_MODULE_BASE_"


def _thread_pointer(operation: Operation, policy: X86Policy) -> Value:
    typ = g.value_type(operation.results[0])
    return build_value(
        operation.block,
        I_ThreadPointer,
        typ,
        (),
        ThreadPointerProperties(segment=policy.thread_pointer_segment),
    )


def _expand(operation: Operation, policy: X86Policy, module_base: list[str]) -> Value:
    variable = g.thread_local_variable(operation.results[0])
    assert variable is not None
    typ = g.value_type(operation.results[0])
    assert isinstance(typ, PointerType)
    if typ.address_space_id != 0:
        raise ValueError(f"Thread-local @{variable.name} outside address space 0")
    symbol = variable.name
    if policy.object_format is ObjectFormat.MACHO:
        return build_value(
            operation.block,
            I_TLVAddress,
            typ,
            (),
            TLSSymbolProperties(symbol=symbol),
        )
    if policy.object_format is not ObjectFormat.ELF:
        raise ValueError(f"No thread-local variables for {policy.object_format}")
    model = tls_model(variable, policy.shared_library)
    if model is ThreadLocalMode.GENERAL_DYNAMIC:
        if policy.tls_descriptors:
            # The descriptor call returns the offset from the thread pointer.
            base = _thread_pointer(operation, policy)
            offset = build_value(
                operation.block,
                I_TLSDescriptor,
                IntegerType(64),
                (),
                TLSSymbolProperties(symbol=symbol),
            )
            return build_value(
                operation.block,
                I_PtrAdd,
                typ,
                (base, offset),
                MIOperationProperties(),
            )
        return build_value(
            operation.block,
            I_TLSAddress,
            typ,
            (),
            TLSSymbolProperties(symbol=symbol),
        )
    descriptor = model is ThreadLocalMode.LOCAL_DYNAMIC and policy.tls_descriptors
    if model is ThreadLocalMode.LOCAL_DYNAMIC and not descriptor:
        # Any variable of the module names its block; using one for the whole
        # function lets CSE share the call.
        if not module_base:
            module_base.append(symbol)
        base = build_value(
            operation.block,
            I_TLSModuleBase,
            typ,
            (),
            TLSSymbolProperties(symbol=module_base[0]),
        )
    else:
        base = _thread_pointer(operation, policy)
    i64 = IntegerType(64)
    offset = build_value(
        operation.block,
        I_TLSOffset,
        i64,
        (),
        TLSOffsetProperties(symbol=symbol, model=model),
    )
    if descriptor:
        # The offset of the module's block plus that of the variable in it:
        # the address matcher opens one term at a time and needs each step to
        # fit an address, which (thread pointer + block) + offset would not
        # with an index; the call is one value CSE shares among variables.
        block = build_value(
            operation.block,
            I_TLSDescriptor,
            i64,
            (),
            TLSSymbolProperties(symbol=TLS_MODULE_BASE),
        )
        offset = build_value(
            operation.block,
            ops.I_Add,
            i64,
            (block, offset),
            BinOpProperties(),
        )
    return build_value(
        operation.block,
        I_PtrAdd,
        typ,
        (base, offset),
        MIOperationProperties(),
    )


def _lower_thread_local(
    _ctx: RewriteContext,
    operation: Operation,
    policy: X86Policy,
    module_base: list[str],
) -> bool:
    replace_pure(operation, _expand(operation, policy, module_base))
    return True


# Newer versions of LLVM name the type of the pointer, older ones do not.
_THREAD_POINTER_INTRINSICS = ("llvm.thread.pointer", "llvm.thread.pointer.p0")


def _lower_thread_pointer(
    _ctx: RewriteContext, operation: Operation, policy: X86Policy
) -> bool:
    if policy.object_format is not ObjectFormat.ELF:
        raise ValueError(f"No thread pointer for {policy.object_format}")
    replace_pure(operation, _thread_pointer(operation, policy))
    return True


def thread_pointer_rule(policy: X86Policy) -> RewriteRule[RewriteContext]:
    """The rule making `llvm.thread.pointer` the thread pointer that the
    access sequences start from, which addresses fold into `%fs:` alike."""
    return RewriteRule(
        partial(_lower_thread_pointer, policy=policy),
        callees=_THREAD_POINTER_INTRINSICS,
    )


def thread_local_rule(policy: X86Policy) -> RewriteRule[RewriteContext]:
    """The rule replacing each thread-local address by its access sequence,
    for one function: it keeps the symbol that names the function's
    local-dynamic module base."""
    return RewriteRule(
        partial(_lower_thread_local, policy=policy, module_base=[]),
        operations=(ops.I_ThreadLocal,),
    )
