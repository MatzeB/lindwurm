"""Select the SSE and AVX target intrinsics of `SIMD_INTRINSICS`
(x86/isel/simd_intrinsics.py), one instruction each, for x86/isel/__init__.py.

`llvm.x86.avx2.packuswb(a, b)` is `vpackuswb b, a, dst`: the 128-bit
instruction of the table, or its YMM form for an intrinsic of 256 bits. A
load of the second operand that only the call reads is the memory operand
where the instruction has one (`PACKED_MEMORY_FORMS`). An i32 shift count
that is not a constant moves into an XMM register (`movd`), as in LLVM;
PTEST and VTESTPS/PD give the condition of their flags as an i32, whose
compare a branch or select reads as those flags (`_setcc_source()`).
"""

from __future__ import annotations

from ir.ir import Block, Operation, Value
from isel import matchers as g
from isel.isel import isel_map_state, isel_parent
from mir.mioperation import MIOperationName, new_mi_operation

from .. import isel
from ..gen import instructions as ins
from ..gen.features import X86Feature
from ..operands import add_reg_res, add_state_res
from ._isel_vectors import (
    _binary,
    _fold_binary_load,
    _foldable_load,
    _unary,
    vector_form,
)
from .isel_context import X86ISel
from .masked_conversions import canonical_conversion
from .simd_intrinsics import SIMD_INTRINSICS, SimdIntrinsic, SimdKind


def _check(ctx: X86ISel, call: Operation, name: str) -> SimdIntrinsic:
    intrinsic = SIMD_INTRINSICS[name]
    if intrinsic.feature not in ctx.policy.features:
        raise ValueError(f"{name} requires the {intrinsic.spelling} target feature")
    function_type = g.call_properties(call).function_type
    arguments = g.call_arguments(call)
    if (
        function_type.return_type != intrinsic.result
        or function_type.variable_arguments
        or tuple(g.value_type(argument) for argument in arguments)
        != intrinsic.arguments
    ):
        raise ValueError(f"Invalid signature for {name}")
    return intrinsic


def select_simd_intrinsic(ctx: X86ISel, call: Operation, name: str) -> Value:
    """The instruction of the `SIMD_INTRINSICS` entry `name` for `call`."""
    intrinsic = _check(ctx, call, name)
    arguments = g.call_arguments(call)
    block = isel_parent(ctx, call)
    op = intrinsic.op
    kind = intrinsic.kind
    if kind is SimdKind.CONVERT_IMMEDIATE:
        source, immediate = arguments
        value = g.int_constant(immediate)
        if value is None:
            raise ValueError(f"{name} needs a constant rounding control")
        operation = new_mi_operation(op, block, op.properties_type(src2=value & 0xFF))
        isel._isel_reg_op(ctx, operation, op.OP_src1, source)
        return add_reg_res(operation, op.RES_dst)
    if kind is SimdKind.CONVERT:
        # The masked AVX-512 form converts all lanes in the current
        # rounding mode (x86/isel/masked_conversions.py).
        source = arguments[0]
        if len(arguments) > 1 and not canonical_conversion(call):
            raise ValueError(f"{name} must convert all lanes in the current mode")
        match = (
            _foldable_load(ctx, source, hoist_consumer=call)
            if op in _CONVERT_MEMORY
            else None
        )
        if match is None:
            return isel._register_move(ctx, block, op, source)
        load, address = match
        op = _CONVERT_MEMORY[op]
        operation = new_mi_operation(op, block)
        isel._isel_state_op(ctx, operation, op.OP_state, isel._state_input(ctx, load))
        isel._isel_address_op(ctx, operation, op.OP_src, address)
        isel_map_state(ctx, load, add_state_res(operation, op.RES_state))
        return add_reg_res(operation, op.RES_dst)
    if kind is SimdKind.TERNARY:
        # The 213 form: the first operand times the second, with the third.
        operation = new_mi_operation(op, block)
        for spec, value in zip(
            (op.OP_src1, op.OP_src2, op.OP_src3), arguments, strict=True
        ):
            isel._isel_reg_op(ctx, operation, spec, value)
        return add_reg_res(operation, op.RES_dst)
    if kind is SimdKind.SCALAR_UNARY:
        (a,) = arguments
        return _binary(ctx, block, op, a, a)
    if kind is SimdKind.BINARY_IMMEDIATE:
        a, b, immediate = arguments
        value = g.int_constant(immediate)
        if value is None:
            raise ValueError(f"{name} needs a constant immediate")
        if op is ins.I_CMPSSrri_Int or op is ins.I_CMPSDrri_Int:
            return _compare_scalar(ctx, block, name, op, a, b, value & 0xFF)
        return _binary(ctx, block, op, a, b, value & 0xFF)
    if kind is SimdKind.BINARY:
        a, b = arguments
        folded = _fold_binary_load(ctx, call, op, a, b, commutative=False, hoist=True)
        return folded if folded is not None else _binary(ctx, block, op, a, b)
    if kind is SimdKind.PERMUTE:
        # The indices come first: `vpermd table, indices, dst`. A load of
        # the table that only the call reads is the memory operand.
        a, indices = arguments
        match = _foldable_load(ctx, a, hoist_consumer=call)
        if match is not None:
            load, address = match
            op = _PERMUTE_MEMORY[op]
            operation = new_mi_operation(op, block)
            isel._isel_state_op(
                ctx, operation, op.OP_state, isel._state_input(ctx, load)
            )
            isel._isel_reg_op(ctx, operation, op.OP_src1, indices)
            isel._isel_address_op(ctx, operation, op.OP_src2, address)
            isel_map_state(ctx, load, add_state_res(operation, op.RES_state))
            return add_reg_res(operation, op.RES_dst)
        operation = new_mi_operation(op, block)
        isel._isel_reg_op(ctx, operation, op.OP_src1, indices)
        isel._isel_reg_op(ctx, operation, op.OP_src2, a)
        return add_reg_res(operation, op.RES_dst)
    if kind is SimdKind.SHIFT:
        a, count = arguments
        return _binary(ctx, block, op, a, count)
    if kind is SimdKind.SHIFT_IMMEDIATE:
        a, count = arguments
        constant = g.int_constant(count)
        if constant is not None:
            # Counts from the width on shift all bits out, or give the
            # sign, as the immediate does from the width to 255.
            immediate = min(constant & 0xFFFFFFFF, 255)
            return _unary(ctx, block, _IMMEDIATE_FORMS[op], a, immediate)
        moved = isel._register_move(ctx, block, ins.I_MOVDI2PDIrr, count)
        return _binary(ctx, block, op, a, moved)
    if kind is SimdKind.BLEND:
        return blend(ctx, call, op, *arguments)
    assert kind is SimdKind.TEST and intrinsic.condition is not None
    a, b = arguments
    op = vector_form(ctx, op)
    operation = new_mi_operation(op, block)
    isel._isel_reg_op(ctx, operation, op.OP_src1, a)
    isel._isel_reg_op(ctx, operation, op.OP_src2, b)
    flags = add_reg_res(operation, op.RES_EFLAGS)
    return isel._setcc(ctx, block, flags, intrinsic.condition)


def _compare_scalar(
    ctx: X86ISel,
    block: Block,
    name: str,
    op: MIOperationName,
    a: Value,
    b: Value,
    predicate: int,
) -> Value:
    """CMPSS/CMPSD of lane 0 by `predicate`: the eight of SSE, the 32 of
    the VEX forms with AVX."""
    if predicate > 7:
        if X86Feature.FeatureAVX not in ctx.policy.features:
            raise ValueError(f"{name} needs AVX for predicate {predicate}")
        op = ins.I_VCMPSSrri_Int if op is ins.I_CMPSSrri_Int else ins.I_VCMPSDrri_Int
    if predicate > 31:
        raise ValueError(f"{name} takes a predicate below 32")
    operation = new_mi_operation(op, block, op.properties_type(cc=predicate))
    for spec, value in ((op.OP_src1, a), (op.OP_src2, b)):
        isel._isel_reg_op(ctx, operation, spec, value)
    return add_reg_res(operation, op.RES_dst)


_PERMUTE_MEMORY = {
    ins.I_VPERMDYrr: ins.I_VPERMDYrm,
    ins.I_VPERMPSYrr: ins.I_VPERMPSYrm,
    ins.I_VPERMBZrr: ins.I_VPERMBZrm,
    ins.I_VPERMWZrr: ins.I_VPERMWZrm,
    ins.I_VPERMDZrr: ins.I_VPERMDZrm,
    ins.I_VPERMPSZrr: ins.I_VPERMPSZrm,
    ins.I_VPERMQZrr: ins.I_VPERMQZrm,
    ins.I_VPERMPDZrr: ins.I_VPERMPDZrm,
}


def _memory_form(op: MIOperationName) -> MIOperationName | None:
    """The form of the conversion `op` that reads its source from memory:
    `rr` becomes `rm`, `r` becomes `m`. VCVTPH2PS reads only the half of
    the source register it converts, which the load of a whole one holds."""
    name = op.name.rsplit(".", 1)[-1]
    if name.endswith("_Int"):
        return None
    memory = name[:-2] + "rm" if name.endswith("rr") else name[:-1] + "m"
    return getattr(ins, f"I_{memory}", None)


_CONVERT_MEMORY = {
    intrinsic.op: memory
    for intrinsic in SIMD_INTRINSICS.values()
    if intrinsic.kind is SimdKind.CONVERT
    and (memory := _memory_form(intrinsic.op)) is not None
}


def blend(
    ctx: X86ISel, call: Operation, op: MIOperationName, a: Value, b: Value, mask: Value
) -> Value:
    """`b` where `mask`'s lane has its sign bit set, `a` elsewhere: the VEX
    form with AVX, the legacy one `op` with the mask in XMM0."""
    block = isel_parent(ctx, call)
    if X86Feature.FeatureAVX in ctx.policy.features:
        op = vector_form(ctx, _VEX_BLENDS[op])
        operation = new_mi_operation(op, block)
        for spec, value in ((op.OP_src1, a), (op.OP_src2, b), (op.OP_src3, mask)):
            isel._isel_reg_op(ctx, operation, spec, value)
        return add_reg_res(operation, op.RES_dst)
    operation = new_mi_operation(op, block)
    for spec, value in ((op.OP_XMM0, mask), (op.OP_src1, a), (op.OP_src2, b)):
        isel._isel_reg_op(ctx, operation, spec, value)
    return add_reg_res(operation, op.RES_dst)


_VEX_BLENDS = {
    ins.I_BLENDVPSrr0: ins.I_VBLENDVPSrrr,
    ins.I_BLENDVPDrr0: ins.I_VBLENDVPDrrr,
}

# The forms of the shifts by an XMM count that take an immediate count.
_IMMEDIATE_FORMS = {
    op: getattr(ins, f"I_{op.name.removesuffix('rr')}ri")
    for op in (
        ins.I_PSLLWrr,
        ins.I_PSLLDrr,
        ins.I_PSLLQrr,
        ins.I_PSRLWrr,
        ins.I_PSRLDrr,
        ins.I_PSRLQrr,
        ins.I_PSRAWrr,
        ins.I_PSRADrr,
    )
}
