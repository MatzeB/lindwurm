"""Select ordered x86 reads of counters and of the extended control registers
(XGETBV), including their fixed-register results."""

from __future__ import annotations

from ir.ir import Operation, Value
from isel import matchers as g
from isel.isel import isel_map_state, isel_map_value, isel_parent
from mir.mioperation import MIOperationName, new_mi_operation

from .. import isel
from ..gen.features import X86Feature
from ..gen.instructions import (
    I_RDPID64,
    I_RDPMC,
    I_RDPRU,
    I_RDTSC,
    I_RDTSCP,
    I_XGETBV,
    I_OR64rr,
    I_SHL64ri,
)
from ..operands import add_reg_op, add_reg_res, add_state_res
from .isel_context import X86ISel


def _read_counter(
    ctx: X86ISel, call: Operation, opcode: MIOperationName
) -> tuple[Value, Value | None]:
    block = isel_parent(ctx, call)
    read = new_mi_operation(opcode, block)
    isel._isel_state_op(ctx, read, opcode.OP_state, isel._state_input(ctx, call))
    if opcode in (I_RDPMC, I_RDPRU, I_XGETBV):
        (counter,) = g.call_arguments(call)
        isel._isel_reg_op(ctx, read, opcode.OP_ECX, counter)
    state = add_state_res(read, opcode.RES_state)
    isel_map_state(ctx, call, state)

    # All these reads write EDX:EAX and therefore clear the high 32 bits
    # of the corresponding physical registers.
    aux = None
    if opcode is I_XGETBV:
        high = add_reg_res(read, opcode.RES_EDX)
        low = add_reg_res(read, opcode.RES_EAX)
    elif opcode is I_RDPRU:
        low = add_reg_res(read, opcode.RES_EAX)
        high = add_reg_res(read, opcode.RES_EDX)
    else:
        low = add_reg_res(read, opcode.RES_RAX)
        if opcode is I_RDTSCP:
            aux = add_reg_res(read, opcode.RES_RCX)
        high = add_reg_res(read, opcode.RES_RDX)
    shift = new_mi_operation(I_SHL64ri, block, I_SHL64ri.properties_type(src2=32))
    add_reg_op(shift, I_SHL64ri.OP_src1, high)
    shifted = add_reg_res(shift, I_SHL64ri.RES_dst)
    add_reg_res(shift, I_SHL64ri.RES_EFLAGS)
    join = new_mi_operation(I_OR64rr, block)
    add_reg_op(join, I_OR64rr.OP_src1, low)
    add_reg_op(join, I_OR64rr.OP_src2, shifted)
    result = add_reg_res(join, I_OR64rr.RES_dst)
    add_reg_res(join, I_OR64rr.RES_EFLAGS)
    if aux is not None:
        ctx.aggregate_parts[g.result_value(call)] = (result, aux)
        return state, None
    isel_map_value(ctx, call, result)
    return state, result


def isel_x86_rdtsc(ctx: X86ISel, call: Operation) -> tuple[Value, Value | None]:
    return _read_counter(ctx, call, I_RDTSC)


def isel_x86_rdtscp(ctx: X86ISel, call: Operation) -> tuple[Value, Value | None]:
    return _read_counter(ctx, call, I_RDTSCP)


def isel_x86_rdpmc(ctx: X86ISel, call: Operation) -> tuple[Value, Value | None]:
    return _read_counter(ctx, call, I_RDPMC)


def isel_x86_rdpru(ctx: X86ISel, call: Operation) -> tuple[Value, Value | None]:
    if X86Feature.FeatureRDPRU not in ctx.policy.features:
        raise ValueError("llvm.x86.rdpru requires the rdpru target feature")
    return _read_counter(ctx, call, I_RDPRU)


def isel_x86_xgetbv(ctx: X86ISel, call: Operation) -> tuple[Value, Value | None]:
    """As llc, without asking for the xsave target feature."""
    return _read_counter(ctx, call, I_XGETBV)


def isel_x86_rdpid(ctx: X86ISel, call: Operation) -> tuple[Value, Value]:
    if X86Feature.FeatureRDPID not in ctx.policy.features:
        raise ValueError("llvm.x86.rdpid requires the rdpid target feature")
    read = new_mi_operation(I_RDPID64, isel_parent(ctx, call))
    isel._isel_state_op(ctx, read, I_RDPID64.OP_state, isel._state_input(ctx, call))
    state = add_state_res(read, I_RDPID64.RES_state)
    # RDPID names a 64-bit destination in 64-bit mode. The IR reads its low
    # 32 bits through the usual GR32 operand constraints.
    value = add_reg_res(read, I_RDPID64.RES_dst)
    isel_map_state(ctx, call, state)
    isel_map_value(ctx, call, value)
    return state, value


COUNTER_INTRINSICS = {
    "llvm.x86.rdtsc": isel_x86_rdtsc,
    "llvm.x86.rdtscp": isel_x86_rdtscp,
    "llvm.x86.rdpmc": isel_x86_rdpmc,
    "llvm.x86.rdpru": isel_x86_rdpru,
    "llvm.x86.rdpid": isel_x86_rdpid,
    "llvm.x86.xgetbv": isel_x86_xgetbv,
}
