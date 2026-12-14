"""Select the cache, fence, wait and vector-state intrinsics, for
x86/isel/_isel_intrinsics.py.

Each is one instruction in the state chain, with the call's state as its
input and its own as the call's result, so that it is neither dropped nor
moved across another load, store or call. None of them is a hardware
fence beyond what the instruction itself is. For example
`call void @llvm.x86.sse2.pause()` between two loads is

    %s1 = PAUSE %s0

and the second load reads `%s1`. The forms and feature checks are llc's:

- `sse2.pause`, `sse2.mfence` and `wbinvd` need no feature in 64-bit mode;
  `sse2.lfence` needs SSE2, `sse.sfence` SSE, `serialize` and `wbnoinvd`
  their own.
- `sse2.clflush`, `clflushopt`, `clwb`, `cldemote` and `prefetchrs`
  (PREFETCHRST2, with MOVRS) take the pointer as a folded address; the last
  four need their features. `clzero` takes it in RAX, with CLZERO.
- `sse.ldmxcsr` and `sse.stmxcsr` are LDMXCSR and STMXCSR, the VEX forms
  with AVX, on the folded address. MXCSR is not modeled as a register: the
  two order by state, like the stores they are, as `llvm.set.rounding`'s
  do (x86/isel/_isel_rounding.py), and the ordinary floating-point
  instructions assume the default environment.
- `avx.vzeroupper` and `avx.vzeroall` need AVX. VZEROUPPER clobbers the
  register units above XMM0 to XMM15: a 128-bit value stays in its
  register across it, where LLVM, which defines YMM0 to YMM15, spills it,
  and a wider one does not. VZEROALL has YMM0 to YMM15 as results. The
  upper halves are clean after either one (x86/vzeroupper.py).
- `sse3.monitor` and `sse3.mwait` (SSE3), `monitorx` and `mwaitx` (MWAITX)
  take their operands in RAX, ECX and EDX, and ECX, EAX and, for MWAITX,
  EBX.
- `xsetbv` writes EDX:EAX to the extended control register ECX names, as llc
  without asking for a feature; its counterpart XGETBV is with the counters
  (x86/isel/_isel_counters.py).
- `umonitor`, `umwait` and `tpause` (WAITPKG): UMONITOR takes the address
  in a register; UMWAIT and TPAUSE take the control in a register, the
  deadline in EDX:EAX, and return CF, whether the wait ended by the
  operating system's time limit, as SETB.
"""

from __future__ import annotations

from functools import reduce
from operator import or_

from ir.ir import Operation, Value
from isel import matchers as g
from isel.isel import isel_map_state, isel_map_value, isel_parent
from mir.mioperation import MIOperationName, new_mi_operation

from .. import isel
from ..gen.features import X86Feature
from ..gen.instructions import (
    I_CLDEMOTE,
    I_CLFLUSH,
    I_CLFLUSHOPT,
    I_CLWB,
    I_LDMXCSR,
    I_LFENCE,
    I_MFENCE,
    I_PAUSE,
    I_PREFETCHRST2,
    I_SERIALIZE,
    I_SFENCE,
    I_STMXCSR,
    I_TPAUSE,
    I_UMONITOR64,
    I_UMWAIT,
    I_VLDMXCSR,
    I_VSTMXCSR,
    I_VZEROALL,
    I_VZEROUPPER_INTRINSIC,
    I_WBINVD,
    I_WBNOINVD,
    I_XSETBV,
    I_CLZERO64r,
    I_MONITOR64rrr,
    I_MONITORX64rrr,
    I_MWAITrr,
    I_MWAITXrrr,
)
from ..gen.registers import CLS_VR128, CLS_VR256, CLS_VR512
from ..operands import CCODE, add_reg_res, add_state_res
from ._isel_address import match_address
from .isel_context import X86ISel

# The feature each needs, None where 64-bit mode always has it, and its
# name in the message of a function without it.
_Feature = tuple[X86Feature, str] | None

# Instructions without operands.
_PLAIN: dict[str, tuple[MIOperationName, _Feature]] = {
    "llvm.x86.sse2.pause": (I_PAUSE, None),
    "llvm.x86.sse2.lfence": (I_LFENCE, (X86Feature.FeatureSSE2, "sse2")),
    "llvm.x86.sse2.mfence": (I_MFENCE, None),
    "llvm.x86.sse.sfence": (I_SFENCE, (X86Feature.FeatureSSE1, "sse")),
    "llvm.x86.serialize": (I_SERIALIZE, (X86Feature.FeatureSERIALIZE, "serialize")),
    "llvm.x86.wbinvd": (I_WBINVD, None),
    "llvm.x86.wbnoinvd": (I_WBNOINVD, (X86Feature.FeatureWBNOINVD, "wbnoinvd")),
    "llvm.x86.avx.vzeroupper": (I_VZEROUPPER_INTRINSIC, (X86Feature.FeatureAVX, "avx")),
    "llvm.x86.avx.vzeroall": (I_VZEROALL, (X86Feature.FeatureAVX, "avx")),
}

# Instructions on the address the call's pointer gives.
_ADDRESS: dict[str, tuple[MIOperationName, _Feature]] = {
    "llvm.x86.sse2.clflush": (I_CLFLUSH, None),
    "llvm.x86.clflushopt": (I_CLFLUSHOPT, (X86Feature.FeatureCLFLUSHOPT, "clflushopt")),
    "llvm.x86.clwb": (I_CLWB, (X86Feature.FeatureCLWB, "clwb")),
    "llvm.x86.cldemote": (I_CLDEMOTE, (X86Feature.FeatureCLDEMOTE, "cldemote")),
    "llvm.x86.prefetchrs": (I_PREFETCHRST2, (X86Feature.FeatureMOVRS, "movrs")),
    "llvm.x86.sse.ldmxcsr": (I_LDMXCSR, None),
    "llvm.x86.sse.stmxcsr": (I_STMXCSR, None),
}
_VEX_FORMS = {I_LDMXCSR: I_VLDMXCSR, I_STMXCSR: I_VSTMXCSR}

_SSE3 = (X86Feature.FeatureSSE3, "sse3")
_MWAITX = (X86Feature.FeatureMWAITX, "mwaitx")
_WAITPKG = (X86Feature.FeatureWAITPKG, "waitpkg")

# Instructions on fixed registers: their operands in order, each with the
# number of the call argument it takes.
_FIXED: dict[str, tuple[MIOperationName, _Feature, tuple[tuple[str, int], ...]]] = {
    "llvm.x86.clzero": (
        I_CLZERO64r,
        (X86Feature.FeatureCLZERO, "clzero"),
        (("RAX", 0),),
    ),
    "llvm.x86.sse3.monitor": (
        I_MONITOR64rrr,
        _SSE3,
        (("RAX", 0), ("ECX", 1), ("EDX", 2)),
    ),
    "llvm.x86.sse3.mwait": (I_MWAITrr, _SSE3, (("ECX", 0), ("EAX", 1))),
    "llvm.x86.monitorx": (
        I_MONITORX64rrr,
        _MWAITX,
        (("RAX", 0), ("ECX", 1), ("EDX", 2)),
    ),
    "llvm.x86.mwaitx": (I_MWAITXrrr, _MWAITX, (("ECX", 0), ("EAX", 1), ("EBX", 2))),
    # The arguments are the register's number, then the value's high and low
    # halves.
    "llvm.x86.xsetbv": (I_XSETBV, None, (("EDX", 1), ("EAX", 2), ("ECX", 0))),
    "llvm.x86.umonitor": (I_UMONITOR64, _WAITPKG, (("src", 0),)),
    # The arguments are the control, then the deadline's high and low halves.
    "llvm.x86.umwait": (I_UMWAIT, _WAITPKG, (("EAX", 2), ("EDX", 1), ("src", 0))),
    "llvm.x86.tpause": (I_TPAUSE, _WAITPKG, (("EAX", 2), ("EDX", 1), ("src", 0))),
}


# What VZEROUPPER zeroes: the bits of YMM0 to YMM15, and of ZMM0 to ZMM15,
# above their XMM registers.
_UPPER_HALVES = reduce(
    or_,
    (
        (wide.register_units | full.register_units) & ~xmm.register_units
        for xmm, wide, full in zip(
            CLS_VR128.members[:16],
            CLS_VR256.members[:16],
            CLS_VR512.members[:16],
            strict=True,
        )
    ),
)


def is_cache_state_intrinsic(name: str) -> bool:
    return name in _PLAIN or name in _ADDRESS or name in _FIXED


def _check_feature(ctx: X86ISel, name: str, feature: _Feature) -> None:
    if feature is not None and feature[0] not in ctx.policy.features:
        raise ValueError(f"{name} requires the {feature[1]} target feature")


def isel_cache_state(
    ctx: X86ISel, call: Operation, name: str
) -> tuple[Value, Value | None]:
    """The state after the call `name`, and its value, the SETB of
    UMWAIT and TPAUSE."""
    block = isel_parent(ctx, call)
    arguments = g.call_arguments(call)
    if (plain := _PLAIN.get(name)) is not None:
        opcode, feature = plain
        _check_feature(ctx, name, feature)
        if opcode is I_VZEROUPPER_INTRINSIC:
            properties = I_VZEROUPPER_INTRINSIC.properties_type(clobbers=_UPPER_HALVES)
            operation = new_mi_operation(opcode, block, properties)
        else:
            operation = new_mi_operation(opcode, block)
        isel._isel_state_op(
            ctx, operation, opcode.OP_state, isel._state_input(ctx, call)
        )
    elif (on_address := _ADDRESS.get(name)) is not None:
        opcode, feature = on_address
        _check_feature(ctx, name, feature)
        if X86Feature.FeatureAVX in ctx.policy.features:
            opcode = _VEX_FORMS.get(opcode, opcode)
        operation = new_mi_operation(opcode, block)
        isel._isel_state_op(
            ctx, operation, opcode.OP_state, isel._state_input(ctx, call)
        )
        address = match_address(
            arguments[0], ctx.data_layout, protected=ctx.protected_addresses
        )
        spec = opcode.OP_dst if opcode in (I_STMXCSR, I_VSTMXCSR) else opcode.OP_src
        isel._isel_address_op(ctx, operation, spec, address)
    else:
        opcode, feature, operands = _FIXED[name]
        _check_feature(ctx, name, feature)
        operation = new_mi_operation(opcode, block)
        isel._isel_state_op(
            ctx, operation, opcode.OP_state, isel._state_input(ctx, call)
        )
        for operand, number in operands:
            spec = getattr(opcode, f"OP_{operand}")
            isel._isel_reg_op(ctx, operation, spec, arguments[number])
    state = add_state_res(operation, opcode.RES_state)
    isel_map_state(ctx, call, state)
    if opcode is I_VZEROALL:
        for number in range(16):
            add_reg_res(operation, getattr(opcode, f"RES_YMM{number}"))
    if opcode not in (I_UMWAIT, I_TPAUSE):
        return state, None
    flags = add_reg_res(operation, opcode.RES_EFLAGS)
    value = isel._setcc(ctx, block, flags, CCODE.BELOW)
    isel_map_value(ctx, call, value)
    return state, value
