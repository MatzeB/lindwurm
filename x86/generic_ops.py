"""x86 preparation operations with explicit generic MIR operands.

These retain scalar floating-point types until selection. FloatNeg/FloatAbs
carry their bit mask as operand 1, as does FloatSign, which keeps only the
sign bit; FloatOr joins the bits of its two operands, which a copysign puts
together. FPToUI64 carries its 2**63 threshold in operand 1. All are pure;
their constants pass through ordinary legalization.

The thread-local operations are what x86/isel/thread_local.py expands a
thread-local address into. They take no operands and are pure, the calls
among them included; their attributes name the variable (`symbol`) and the
model. See doc/x86_isel.md.
"""

from __future__ import annotations

from ir.ir import OperationName

I_FloatNeg = OperationName("I_X86FloatNeg", namespace="x86", text_name="float_neg")
I_FloatAbs = OperationName("I_X86FloatAbs", namespace="x86", text_name="float_abs")
I_FloatSign = OperationName("I_X86FloatSign", namespace="x86", text_name="float_sign")
I_FloatOr = OperationName("I_X86FloatOr", namespace="x86", text_name="float_or")
I_FPToUI64 = OperationName("I_X86FPToUI64", namespace="x86", text_name="fptoui64")

# The thread pointer, read from %fs:0; `segment` says that addressing may
# use the %fs segment instead.
I_ThreadPointer = OperationName(
    "I_X86ThreadPointer", namespace="x86", text_name="thread_pointer"
)
# A variable's offset (i64): from the thread pointer as an immediate (local
# exec) or loaded from the GOT (initial exec), or from its module's block
# (local dynamic).
I_TLSOffset = OperationName("I_X86TLSOffset", namespace="x86", text_name="tls_offset")
# __tls_get_addr for the variable (general dynamic) or for the base of the
# module's block (local dynamic).
I_TLSAddress = OperationName(
    "I_X86TLSAddress", namespace="x86", text_name="tls_address"
)
I_TLSModuleBase = OperationName(
    "I_X86TLSModuleBase", namespace="x86", text_name="tls_module_base"
)
# The offset of a variable, or with `_TLS_MODULE_BASE_` of the module's block,
# from the thread pointer (i64): a call through its TLS descriptor (general
# and local dynamic with `-mtls-dialect=gnu2`).
I_TLSDescriptor = OperationName(
    "I_X86TLSDescriptor", namespace="x86", text_name="tls_descriptor"
)
# Darwin: a call through the variable's descriptor.
I_TLVAddress = OperationName(
    "I_X86TLVAddress", namespace="x86", text_name="tlv_address"
)
