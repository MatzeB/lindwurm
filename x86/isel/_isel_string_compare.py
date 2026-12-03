"""Select SSE4.2's packed string comparisons, for x86/isel/_isel_intrinsics.py.

The fourteen LLVM intrinsics are two families of seven:

- `llvm.x86.sse42.pcmpestr*128(a, la, b, lb, imm)` compare `a` and `b` with
  explicit lengths, which PCMPESTRI/M read from EAX and EDX.
- `llvm.x86.sse42.pcmpistr*128(a, b, imm)` end each string at its first zero
  element (PCMPISTRI/M).

In each family `i128` returns the index, which the instruction leaves in
ECX, and `m128` the mask, which it leaves in XMM0. The other five return
one condition of the flags as an i32 0 or 1: `ia128` neither CF nor ZF
(`seta`), `ic128` CF, `io128` OF, `is128` SF and `iz128` ZF. `imm`, an
immarg, selects the element type, the aggregation, the polarity and the
index or mask form; every value of its byte is defined.

A flag projection uses the index form, whose ECX nobody reads, as LLVM's
`X86DAGToDAGISel` does when the mask is not needed, unless the function
calls the mask intrinsic with the same operands and not the index one: then
it uses the mask form. Equal instructions are then one for placement CSE
(`ir_transform/cse.py`), and the flags reach their SETcc readers through
the usual flag repair. An index and a mask need both instructions. A
branch or select on a projection compared with zero tests the flags
themselves (`_select_icmp_flags()` in x86/isel/__init__.py).

The second string can be a memory operand: a load of all 128 bits that only
the call reads, with any alignment, since these instructions take
unaligned memory in SSE form too. AVX functions get the VEX forms. The
intrinsics need SSE4.2, and LLVM folds none of them.
"""

from __future__ import annotations

import re

from ir.ir import Operation, OpOperand, Value
from isel import matchers as g
from isel.generic_ops import (
    BuiltinCallProperties,
    I_BuiltinCall,
    MemoryAccessProperties,
)
from isel.isel import isel_map_state, isel_parent
from llvm_ir.types import IntegerType, VectorType
from mir.mioperation import MIOperationName, new_mi_operation
from x86 import isel
from x86.gen.features import X86Feature
from x86.gen.instructions import (
    I_PCMPESTRIrmi,
    I_PCMPESTRIrri,
    I_PCMPESTRMrmi,
    I_PCMPESTRMrri,
    I_PCMPISTRIrmi,
    I_PCMPISTRIrri,
    I_PCMPISTRMrmi,
    I_PCMPISTRMrri,
    I_VPCMPESTRIrmi,
    I_VPCMPESTRIrri,
    I_VPCMPESTRMrmi,
    I_VPCMPESTRMrri,
    I_VPCMPISTRIrmi,
    I_VPCMPISTRIrri,
    I_VPCMPISTRMrmi,
    I_VPCMPISTRMrri,
)
from x86.isel.isel_context import X86ISel
from x86.operands import CCODE, add_reg_res, add_state_res

_NAME = re.compile(r"llvm\.x86\.sse42\.pcmp([ei])str(i|m|i[acosz])128")

# The condition each flag projection tests.
_CONDITIONS = {
    "a": CCODE.ABOVE,
    "c": CCODE.BELOW,
    "o": CCODE.OVERFLOW,
    "s": CCODE.SIGN,
    "z": CCODE.EQUAL,
}

# The instruction by (explicit lengths, mask form, memory operand, VEX).
_FORMS: dict[tuple[bool, bool, bool, bool], MIOperationName] = {
    (True, False, False, False): I_PCMPESTRIrri,
    (True, False, True, False): I_PCMPESTRIrmi,
    (True, True, False, False): I_PCMPESTRMrri,
    (True, True, True, False): I_PCMPESTRMrmi,
    (False, False, False, False): I_PCMPISTRIrri,
    (False, False, True, False): I_PCMPISTRIrmi,
    (False, True, False, False): I_PCMPISTRMrri,
    (False, True, True, False): I_PCMPISTRMrmi,
    (True, False, False, True): I_VPCMPESTRIrri,
    (True, False, True, True): I_VPCMPESTRIrmi,
    (True, True, False, True): I_VPCMPESTRMrri,
    (True, True, True, True): I_VPCMPESTRMrmi,
    (False, False, False, True): I_VPCMPISTRIrri,
    (False, False, True, True): I_VPCMPISTRIrmi,
    (False, True, False, True): I_VPCMPISTRMrri,
    (False, True, True, True): I_VPCMPISTRMrmi,
}


def is_string_compare(name: str) -> bool:
    """Whether `name` is one of the fourteen packed string comparisons."""
    return _NAME.fullmatch(name) is not None


def _check_signature(call: Operation, name: str, explicit: bool, mask: bool) -> int:
    """The immediate of a well-formed call, or a ValueError."""
    arguments = g.call_arguments(call)
    function_type = g.call_properties(call).function_type
    vector = VectorType(IntegerType(8), 16)
    i32 = IntegerType(32)
    expected = [vector, i32, vector, i32] if explicit else [vector, vector]
    types = [g.value_type(argument) for argument in arguments]
    result = vector if mask else i32
    if (
        len(arguments) != len(expected) + 1
        or types[:-1] != expected
        or types[-1] != IntegerType(8)
        or function_type.return_type != result
    ):
        raise ValueError(f"Invalid string comparison intrinsic {name}")
    immediate = g.int_constant(arguments[-1])
    if immediate is None:
        raise ValueError(f"{name} requires a constant immediate")
    return immediate & 0xFF


def _calls_with_operands(call: Operation, name: str) -> bool:
    """Whether the function calls `name` with the operands of `call`, and
    reads its result."""
    arguments = g.call_arguments(call)
    for use in arguments[0].uses:
        if not isinstance(use, OpOperand):
            continue
        other = use.owner
        if (
            other.name is I_BuiltinCall
            and other.props(BuiltinCallProperties).callee_name == name
            and g.result_value(other).uses
            and all(
                mine is theirs
                for mine, theirs in zip(arguments, g.call_arguments(other), strict=True)
            )
        ):
            return True
    return False


def _uses_mask_form(call: Operation, family: str, result: str) -> bool:
    """Whether the instruction for `call` is the mask form: for the mask,
    and for flags the mask call of the same operands also needs."""
    if result == "m":
        return True
    if result == "i":
        return False
    prefix = f"llvm.x86.sse42.pcmp{family}str"
    return _calls_with_operands(call, f"{prefix}m128") and not _calls_with_operands(
        call, f"{prefix}i128"
    )


def isel_pcmpstr(ctx: X86ISel, call: Operation, name: str) -> Value:
    """The index, mask or flag condition of a `llvm.x86.sse42.pcmp[ei]str*128`
    call."""
    match = _NAME.fullmatch(name)
    if match is None:
        raise ValueError(f"Invalid string comparison intrinsic {name}")
    family, result = match.groups()
    explicit = family == "e"
    mask = _uses_mask_form(call, family, result)
    immediate = _check_signature(call, name, explicit, result == "m")
    if X86Feature.FeatureSSE42 not in ctx.policy.features:
        raise ValueError(f"{name} requires the sse4.2 target feature")
    vex = X86Feature.FeatureAVX in ctx.policy.features
    arguments = g.call_arguments(call)
    if explicit:
        first, first_length, second, second_length, _ = arguments
    else:
        first, second, _ = arguments
    block = isel_parent(ctx, call)
    # LLVM's x86 intrinsics are not `speculatable`, so the call is in the
    # state chain; the comparison has no effects, so it moves to the state
    # of the load it folds, and the call passes its own state on.
    load_match = isel._match_load_address_operand(ctx, second, hoist_consumer=call)
    if load_match is not None:
        bits = load_match[0].props(MemoryAccessProperties).memory_bits
        if bits not in (None, 128):
            load_match = None
    op = _FORMS[explicit, mask, load_match is not None, vex]
    properties = (
        op.properties_type(src5=immediate)
        if explicit
        else op.properties_type(src3=immediate)
    )
    operation = new_mi_operation(op, block, properties)
    if load_match is not None:
        load = load_match[0]
        isel._isel_state_op(ctx, operation, op.OP_state, isel._state_input(ctx, load))
    if explicit:
        isel._isel_reg_op(ctx, operation, op.OP_EAX, first_length)
        isel._isel_reg_op(ctx, operation, op.OP_EDX, second_length)
    isel._isel_reg_op(ctx, operation, op.OP_src1, first)
    second_spec = op.OP_src3 if explicit else op.OP_src2
    if load_match is not None:
        isel._isel_address_op(ctx, operation, second_spec, load_match[1])
        isel_map_state(ctx, load, add_state_res(operation, op.RES_state))
    else:
        isel._isel_reg_op(ctx, operation, second_spec, second)
    value = add_reg_res(operation, op.RES_XMM0 if mask else op.RES_ECX)
    flags = add_reg_res(operation, op.RES_EFLAGS)
    if result in ("i", "m"):
        return value
    return isel._setcc(ctx, block, flags, _CONDITIONS[result[1]])
