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

from dataclasses import replace

from ir.ir import Block, Operation, Value
from isel import generic_ops
from isel import matchers as g
from isel.isel import isel_map_state, isel_parent
from llvm_ir.types import VectorType
from mir.mioperation import MIOperationName, ReadRegister, new_mi_operation

from .. import isel
from ..gen import instructions as ins
from ..gen.features import X86Feature
from ..operands import ImmediateOperand, add_reg_op, add_reg_res, add_state_res
from ._isel_vectors import (
    _binary,
    _fold_binary_load,
    _foldable_load,
    _integer_mask,
    _unary,
    vector_form,
)
from .isel_context import X86ISel
from .masked_conversions import canonical_conversion
from .simd_intrinsics import (
    MASKED_EVEX_FORMS,
    SIMD_INTRINSICS,
    SimdIntrinsic,
    SimdKind,
)

# The intrinsics that AVX-NE-CONVERT has a VEX form of.
_VEX_FORMS = {
    "llvm.x86.vcvtneps2bf16128": ins.I_VCVTNEPS2BF16rr,
    "llvm.x86.vcvtneps2bf16256": ins.I_VCVTNEPS2BF16Yrr,
}


def _check(ctx: X86ISel, call: Operation, name: str) -> SimdIntrinsic:
    intrinsic = SIMD_INTRINSICS[name]
    if name in _VEX_FORMS and intrinsic.feature not in ctx.policy.features:
        intrinsic = replace(
            intrinsic, op=_VEX_FORMS[name], feature=X86Feature.FeatureAVXNECONVERT
        )
    if (
        intrinsic.vnni_vex is not None
        and X86Feature.FeatureAVXVNNI in ctx.policy.features
    ):
        intrinsic = replace(
            intrinsic, op=intrinsic.vnni_vex, feature=X86Feature.FeatureAVXVNNI
        )
    if intrinsic.feature not in ctx.policy.features:
        raise ValueError(f"{name} requires the {intrinsic.spelling} target feature")
    function_type = g.call_properties(call).function_type
    arguments = tuple(g.value_type(argument) for argument in g.call_arguments(call))
    # At the register boundary the LLVM 21 dword spelling is a bitcast to
    # the byte/word spelling. No lane operation or register move is needed.
    if (
        function_type.return_type != intrinsic.result
        or function_type.variable_arguments
        or (
            arguments != intrinsic.arguments
            and (
                not intrinsic.legacy_arguments
                or arguments != intrinsic.legacy_arguments
            )
        )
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
    if kind is SimdKind.MASKED_EVEX:
        return _masked_evex(ctx, call, intrinsic, tuple(arguments))
    if kind is SimdKind.BINARY_SAE:
        a, b, control = arguments
        mode = g.int_constant(control)
        if mode == 4:
            return _direct(ctx, call, op, (a, b))
        if mode != 8:
            raise ValueError(f"{name} needs rounding control 4 or 8")
        op = _BINARY_SAE[op]
        operation = new_mi_operation(op, block)
        isel._isel_reg_op(ctx, operation, op.OP_src1, a)
        isel._isel_reg_op(ctx, operation, op.OP_src2, b)
        return add_reg_res(operation, op.RES_dst)
    if kind is SimdKind.DIRECT:
        return _direct(ctx, call, op, tuple(arguments))
    if kind is SimdKind.TWO_TABLES:
        first, indices, second = arguments
        if len(g.data_uses(first)) > 1 and len(g.data_uses(indices)) == 1:
            # Only the indices die here: overwrite them.
            op = _OVERWRITE_INDICES[op]
            return _direct(ctx, call, op, (indices, first, second))
        return _direct(ctx, call, op, (first, indices, second))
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
    if intrinsic.bits == 512 and kind in (SimdKind.SHIFT, SimdKind.SHIFT_IMMEDIATE):
        a, count = arguments
        if kind is SimdKind.SHIFT_IMMEDIATE:
            constant = g.int_constant(count)
            if constant is not None:
                op = _ZMM_IMMEDIATE_SHIFTS[op]
                operation = new_mi_operation(
                    op, block, op.properties_type(src2=min(constant & 0xFFFFFFFF, 255))
                )
                isel._isel_reg_op(ctx, operation, op.OP_src1, a)
                return add_reg_res(operation, op.RES_dst)
            count = isel._register_move(ctx, block, ins.I_MOVDI2PDIrr, count)
        return _direct(ctx, call, op, (a, count))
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


def _masked_evex(
    ctx: X86ISel,
    call: Operation,
    intrinsic: SimdIntrinsic,
    arguments: tuple[Value, ...],
) -> Value:
    """Select a merging or unmasked EVEX instruction and its optional SAE."""
    block = isel_parent(ctx, call)
    forms = MASKED_EVEX_FORMS[intrinsic.op]
    source, *tail = arguments
    immediate = None
    other = None
    second = getattr(forms.plain, "OP_src2", None)
    if isinstance(second, ReadRegister):
        other, source = source, tail.pop(0)
    elif isinstance(second, ImmediateOperand):
        value = g.int_constant(tail.pop(0))
        if value is None:
            raise ValueError("Expected a constant AVX-512 immediate")
        immediate = value & 0xFF
    passthrough, mask, *control = tail
    mode = g.int_constant(control[0]) if control else 4
    if mode not in (4, 8, 9, 10, 11):
        raise ValueError("Invalid AVX-512 rounding control")
    assert isinstance(intrinsic.result, VectorType)
    lanes = intrinsic.result.num_elements
    bits = g.int_constant(mask)
    masked = bits is None or bits & ((1 << lanes) - 1) != (1 << lanes) - 1
    if mode != 4:
        op = forms.sae_merge if masked else forms.sae
        memory = None
    else:
        op = forms.merge if masked else forms.plain
        memory = forms.merge_memory if masked else forms.memory
    if op is None or (mode not in (4, 8) and not hasattr(op, "OP_rc")):
        raise ValueError("AVX-512 instruction has no requested rounding form")
    match = _foldable_load(ctx, source, hoist_consumer=call) if memory else None
    if match is not None:
        assert memory is not None
        op = memory
    if hasattr(op, "OP_rc"):
        properties = op.properties_type(rc=mode & 3)
    else:
        properties = None if immediate is None else op.properties_type(src2=immediate)
    operation = new_mi_operation(op, block, properties)
    if match is not None:
        load, address = match
        isel._isel_state_op(ctx, operation, op.OP_state, isel._state_input(ctx, load))
    if masked:
        isel._isel_reg_op(ctx, operation, op.OP_src0, passthrough)
        add_reg_op(operation, op.OP_mask, _integer_mask(ctx, block, mask, lanes))
    if other is not None:
        isel._isel_reg_op(ctx, operation, op.OP_src1, other)
        spec = op.OP_src2
    else:
        spec = op.OP_src if hasattr(op, "OP_src") else op.OP_src1
    if match is None:
        isel._isel_reg_op(ctx, operation, spec, source)
    else:
        isel._isel_address_op(ctx, operation, spec, address)
        isel_map_state(ctx, load, add_state_res(operation, op.RES_state))
    return add_reg_res(operation, op.RES_dst)


def _direct(
    ctx: X86ISel, call: Operation, op: MIOperationName, sources: tuple[Value, ...]
) -> Value:
    """`op` of the `sources` in this order, the first of three the one it
    overwrites. A load of the last that only `call` reads, maybe as other
    lanes (`bfloat` ones load as their bits), is the memory operand."""
    block = isel_parent(ctx, call)
    last = sources[-1]
    while (
        g.matches(last, generic_ops.I_BitCast)
        and len(last.uses) == 1
        and last not in ctx.value_map
    ):
        (last,) = g.data_inputs(g.operation(last))
    match = (
        _foldable_load(
            ctx, last, hoist_consumer=call, hoist_inputs=(*sources[:-1], last)
        )
        if op in _DIRECT_MEMORY
        else None
    )
    if match is not None:
        op = _DIRECT_MEMORY[op]
    operation = new_mi_operation(op, block)
    specs = (op.OP_src1, op.OP_src2, *((op.OP_src3,) if len(sources) == 3 else ()))
    if match is None:
        for spec, value in zip(specs, sources, strict=True):
            if g.is_selected(value, ctx.function):
                add_reg_op(operation, spec, value)
            else:
                isel._isel_reg_op(ctx, operation, spec, value)
        return add_reg_res(operation, op.RES_dst)
    load, address = match
    isel._isel_state_op(ctx, operation, op.OP_state, isel._state_input(ctx, load))
    for spec, value in zip(specs[:-1], sources[:-1], strict=True):
        isel._isel_reg_op(ctx, operation, spec, value)
    isel._isel_address_op(ctx, operation, specs[-1], address)
    isel_map_state(ctx, load, add_state_res(operation, op.RES_state))
    return add_reg_res(operation, op.RES_dst)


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


def _memory_form(op: MIOperationName) -> MIOperationName | None:
    """The form of the conversion `op` that reads its source from memory:
    `rr` becomes `rm`, `r` becomes `m`. VCVTPH2PS reads only the half of
    the source register it converts, which the load of a whole one holds."""
    name = op.name.rsplit(".", 1)[-1]
    if name.endswith("_Int"):
        return None
    memory = name[:-2] + "rm" if name.endswith("rr") else name[:-1] + "m"
    return getattr(ins, f"I_{memory}", None)


def _memory_forms(kind: SimdKind) -> dict[MIOperationName, MIOperationName]:
    return {
        intrinsic.op: memory
        for intrinsic in SIMD_INTRINSICS.values()
        if intrinsic.kind is kind and (memory := _memory_form(intrinsic.op)) is not None
    }


_CONVERT_MEMORY = _memory_forms(SimdKind.CONVERT) | {
    op: memory for op in _VEX_FORMS.values() if (memory := _memory_form(op)) is not None
}
_PERMUTE_MEMORY = _memory_forms(SimdKind.PERMUTE)
# VPERMI2* for VPERMT2*.
_OVERWRITE_INDICES: dict[MIOperationName, MIOperationName] = {
    op: getattr(ins, f"I_{op.name.rsplit('.', 1)[-1].replace('VPERMT2', 'VPERMI2')}")
    for op in _memory_forms(SimdKind.TWO_TABLES)
}
_DIRECT_MEMORY = {
    **_memory_forms(SimdKind.DIRECT),
    **{
        op: memory
        for intrinsic in SIMD_INTRINSICS.values()
        if (op := intrinsic.vnni_vex) is not None
        and (memory := _memory_form(op)) is not None
    },
    **_memory_forms(SimdKind.BINARY_SAE),
    **_memory_forms(SimdKind.SHIFT),
    **{
        op: memory
        for op in (*_OVERWRITE_INDICES, *_OVERWRITE_INDICES.values())
        if (memory := _memory_form(op)) is not None
    },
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

_BINARY_SAE = {
    ins.I_VMAXPSZrr: ins.I_VMAXPSZrrb,
    ins.I_VMAXPDZrr: ins.I_VMAXPDZrrb,
    ins.I_VMINPSZrr: ins.I_VMINPSZrrb,
    ins.I_VMINPDZrr: ins.I_VMINPDZrrb,
    ins.I_VMAXPHZrr: ins.I_VMAXPHZrrb,
    ins.I_VMINPHZrr: ins.I_VMINPHZrrb,
}

_ZMM_IMMEDIATE_SHIFTS = {
    ins.I_VPSLLWZrr: ins.I_VPSLLWZri,
    ins.I_VPSLLDZrr: ins.I_VPSLLDZri,
    ins.I_VPSLLQZrr: ins.I_VPSLLQZri,
    ins.I_VPSRLWZrr: ins.I_VPSRLWZri,
    ins.I_VPSRLDZrr: ins.I_VPSRLDZri,
    ins.I_VPSRLQZrr: ins.I_VPSRLQZri,
    ins.I_VPSRAWZrr: ins.I_VPSRAWZri,
    ins.I_VPSRADZrr: ins.I_VPSRADZri,
    ins.I_VPSRAQZrr: ins.I_VPSRAQZri,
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
