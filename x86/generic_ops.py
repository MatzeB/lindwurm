"""x86 preparation operations with explicit generic MIR operands.

These retain scalar floating-point types until selection. FloatNeg/FloatAbs
carry their bit mask as operand 1, as does FloatSign, which keeps only the
sign bit; FloatOr joins the bits of its two operands, which a copysign puts
together, and FloatAnd keeps the bits both have. FPToUI64 carries its 2**63
threshold in operand 1. All are pure; their constants pass through ordinary
legalization. FP80LowBits and
FP80HighBits expose the low 64 bits and zero-extended high 16 bits of the
XMM carrier. FP80FromBits builds that carrier from two integer limbs.

CmpXchgPair is the compare-exchange of 128 bits as two i64 halves, low
first: `(ptr, expected low, expected high, new low, new high, state) ->
({old low, old high, success}, state)`, CMPXCHG16B, with the properties of
`cmpxchg` (x86/isel/atomic_pairs.py).

The thread-local operations are what x86/isel/thread_local.py expands a
thread-local address into. They take no operands and are pure, the calls
among them included; their attributes name the variable (`symbol`) and the
model. See doc/x86_isel.md.
"""

from __future__ import annotations

from collections.abc import Iterable
from dataclasses import dataclass

from ir.ir import OperationName
from isel.generic_ops import AtomicCmpXchgProperties
from llvm_ir.thread_local import ThreadLocalMode
from mir.mioperation import (
    MIOperationName,
    MIOperationProperties,
    ReadState,
    WriteState,
)
from mir.symbol import SymbolName


@dataclass(slots=True)
class ThreadPointerProperties(MIOperationProperties):
    """Whether addresses can fold the thread pointer into the FS segment."""

    segment: bool = False


@dataclass(slots=True)
class TLSSymbolProperties(MIOperationProperties):
    """The TLS variable, descriptor, or module-base symbol to reference."""

    symbol: str

    def symbol_references(self, _kind: OperationName) -> Iterable[SymbolName]:
        yield SymbolName(self.symbol)


@dataclass(slots=True)
class TLSOffsetProperties(TLSSymbolProperties):
    """The source LLVM TLS access model that determines the offset relocation."""

    model: ThreadLocalMode


def _name(
    name: str, spelling: str, properties_type: type = MIOperationProperties
) -> MIOperationName:
    # Semantic preparation operations have no fixed machine operand specs.
    return MIOperationName(
        name, None, properties_type, [], namespace="x86", text_name=spelling
    )


I_FloatNeg = _name("I_X86FloatNeg", "float_neg")
I_FloatAbs = _name("I_X86FloatAbs", "float_abs")
I_FloatSign = _name("I_X86FloatSign", "float_sign")
I_FloatOr = _name("I_X86FloatOr", "float_or")
I_FloatAnd = _name("I_X86FloatAnd", "float_and")
I_FPToUI64 = _name("I_X86FPToUI64", "fptoui64")
I_FP80LowBits = _name("I_X86FP80LowBits", "fp80_low_bits")
I_FP80HighBits = _name("I_X86FP80HighBits", "fp80_high_bits")
I_FP80FromBits = _name("I_X86FP80FromBits", "fp80_from_bits")
I_CmpXchgPair = MIOperationName(
    "I_X86CmpXchgPair",
    None,
    AtomicCmpXchgProperties,
    [ReadState(None, 5), WriteState(None, 1)],
    namespace="x86",
    text_name="cmpxchg_pair",
)

# The thread pointer, read from %fs:0; segment permits folding the FS base.
I_ThreadPointer = _name("I_X86ThreadPointer", "thread_pointer", ThreadPointerProperties)
I_TLSOffset = _name("I_X86TLSOffset", "tls_offset", TLSOffsetProperties)
I_TLSAddress = _name("I_X86TLSAddress", "tls_address", TLSSymbolProperties)
I_TLSModuleBase = _name("I_X86TLSModuleBase", "tls_module_base", TLSSymbolProperties)
I_TLSDescriptor = _name("I_X86TLSDescriptor", "tls_descriptor", TLSSymbolProperties)
I_TLVAddress = _name("I_X86TLVAddress", "tlv_address", TLSSymbolProperties)
