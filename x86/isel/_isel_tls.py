"""Select the thread-local operations of x86/generic_ops.py.

The address matcher (`_isel_address.py`) folds most of them into the memory
operands that use them: the thread pointer into a `%fs:` segment, a local
exec or local dynamic offset into a `@TPOFF` or `@DTPOFF` displacement. What
is left to select here is the value itself. See doc/x86_isel.md.
"""

from __future__ import annotations

from ir.ir import Operation, Value
from isel import matchers as g
from isel.isel import isel_parent
from llvm_ir.thread_local import ThreadLocalMode
from mir.mioperation import MIOperationName, add_mi_operand, new_mi_operation
from mir.mistack import frame_setup
from mir.mistate import type_state
from mir.registers import RegisterUnits
from mir.symbol import SymbolName
from x86 import generic_ops as xg

from .. import isel
from ..calling_convention import CALL_CLOBBERS
from ..gen import instructions as insn
from ..gen.registers import CLS_VR128X, R_EFLAGS, R_RAX, R_RDI
from ..generic_ops import I_ThreadPointer, I_TLSDescriptor, I_TLSOffset
from ..operands import (
    ConstantAddress,
    RelocationType,
    Segment,
    add_address_op,
    add_reg_res,
    add_state_op,
    add_state_res,
)
from .isel_context import X86ISel

# Darwin's thread-local variable functions keep every register except these
# (LLVM's CSR_64_TLS_Darwin).
_TLV_CLOBBERS: RegisterUnits = (
    R_RAX.register_units
    | R_RDI.register_units
    | R_EFLAGS.register_units
    | CLS_VR128X.register_units
)

# A TLS descriptor's function keeps every register but the RAX it returns the
# offset in and the flags (the x86-64 TLSDESC ABI, LLVM's TLS_desc64).
_DESCRIPTOR_CLOBBERS: RegisterUnits = R_RAX.register_units | R_EFLAGS.register_units

# The relocation of an offset's immediate or displacement, by model.
OFFSET_RELOCATIONS = {
    ThreadLocalMode.LOCAL_EXEC: RelocationType.TPOFF,
    ThreadLocalMode.LOCAL_DYNAMIC: RelocationType.DTPOFF,
}


def _load(
    ctx: X86ISel,
    operation: Operation,
    address: ConstantAddress,
    segment: Segment | None,
) -> Value:
    """A load of memory nobody writes while the function runs: it takes the
    ARBITRARY state, as a constant pool load, and is free to move."""
    op = insn.I_MOV64rm
    load = new_mi_operation(op, isel_parent(ctx, operation))
    add_state_op(load, op.OP_state, isel.isel_arbitrary_state(ctx))
    add_address_op(load, op.OP_src, address, None, None, 0, segment)
    add_state_res(load, op.RES_state)
    return add_reg_res(load, op.RES_dst)


def select_thread_pointer(ctx: X86ISel, operation: Operation) -> Value:
    """`movq %fs:0, %r`: the thread control block starts with its own address."""
    return _load(ctx, operation, ConstantAddress(offset=0), Segment.FS)


def select_tls_offset(ctx: X86ISel, operation: Operation) -> Value:
    symbol = SymbolName(operation.props(xg.TLSSymbolProperties).symbol)
    model = operation.props(xg.TLSOffsetProperties).model
    if model is ThreadLocalMode.INITIAL_EXEC:
        # The dynamic linker writes the offset into the GOT.
        return _load(
            ctx,
            operation,
            ConstantAddress(0, RelocationType.GOTTPOFF, symbol),
            None,
        )
    op = insn.I_MOV64ri32
    mov = new_mi_operation(
        op,
        isel_parent(ctx, operation),
        op.properties_type(src=ConstantAddress(0, OFFSET_RELOCATIONS[model], symbol)),
    )
    return add_reg_res(mov, op.RES_dst)


def _add_memory(
    ctx: X86ISel,
    operation: Operation,
    register: Value,
    address: ConstantAddress,
    segment: Segment | None,
) -> Value:
    """`addq` of memory nobody writes while the function runs to `register`."""
    op = insn.I_ADD64rm
    add = new_mi_operation(op, isel_parent(ctx, operation))
    add_state_op(add, op.OP_state, isel.isel_arbitrary_state(ctx))
    isel._isel_reg_op(ctx, add, op.OP_src1, register)
    add_address_op(add, op.OP_src2, address, None, None, 0, segment)
    add_state_res(add, op.RES_state)
    result = add_reg_res(add, op.RES_dst)
    add_reg_res(add, op.RES_EFLAGS)
    return result


def select_tls_add(ctx: X86ISel, operation: Operation) -> Value | None:
    """A pointer plus a thread-local part that is a load, as llc writes these
    addresses: `addq x@GOTTPOFF(%rip), %r` for an initial exec offset
    nothing else reads, and `addq %fs:0, %r` for the thread pointer plus the
    offset a TLS descriptor call returns."""
    base, offset = g.data_inputs(operation)
    if (
        g.matches(offset, I_TLSOffset)
        and g.operation(offset).props(xg.TLSOffsetProperties).model
        is ThreadLocalMode.INITIAL_EXEC
        and len(offset.uses) == 1
    ):
        address = ConstantAddress(
            0,
            RelocationType.GOTTPOFF,
            SymbolName(g.operation(offset).props(xg.TLSSymbolProperties).symbol),
        )
        return _add_memory(ctx, operation, base, address, None)
    if (
        g.matches(base, I_ThreadPointer)
        and g.operation(base).props(xg.ThreadPointerProperties).segment
        and g.matches(offset, I_TLSDescriptor)
    ):
        return _add_memory(ctx, operation, offset, ConstantAddress(0), Segment.FS)
    return None


def _call(
    ctx: X86ISel,
    operation: Operation,
    op: MIOperationName,
    address: ConstantAddress,
    clobbers: RegisterUnits,
) -> Value:
    """A call that takes no arguments the allocator sees, its result in RAX.
    It reads the frame-ready state only, as every call needs an aligned stack:
    nothing it does is ordered against memory (doc/x86_isel.md)."""
    call = new_mi_operation(
        op, isel_parent(ctx, operation), op.properties_type(clobbers=clobbers)
    )
    spec = op.OP_sym
    add_address_op(call, spec, address, None, None, 0)
    add_mi_operand(call, type_state, frame_setup(ctx.function))
    return add_reg_res(call, op.RES_RAX)


def select_tls_address(ctx: X86ISel, operation: Operation) -> Value:
    symbol = SymbolName(operation.props(xg.TLSSymbolProperties).symbol)
    return _call(
        ctx,
        operation,
        insn.I_TLS_addr64,
        ConstantAddress(0, RelocationType.TLSGD, symbol),
        CALL_CLOBBERS,
    )


def select_tls_module_base(ctx: X86ISel, operation: Operation) -> Value:
    symbol = SymbolName(operation.props(xg.TLSSymbolProperties).symbol)
    return _call(
        ctx,
        operation,
        insn.I_TLS_base_addr64,
        ConstantAddress(0, RelocationType.TLSLD, symbol),
        CALL_CLOBBERS,
    )


def select_tls_descriptor(ctx: X86ISel, operation: Operation) -> Value:
    symbol = SymbolName(operation.props(xg.TLSSymbolProperties).symbol)
    return _call(
        ctx,
        operation,
        insn.I_TLS_desc64,
        ConstantAddress(0, RelocationType.TLSDESC, symbol),
        _DESCRIPTOR_CLOBBERS,
    )


def select_tlv_address(ctx: X86ISel, operation: Operation) -> Value:
    symbol = SymbolName(operation.props(xg.TLSSymbolProperties).symbol)
    return _call(
        ctx,
        operation,
        insn.I_TLSCall_64,
        ConstantAddress(0, RelocationType.TLVP, symbol),
        _TLV_CLOBBERS,
    )
