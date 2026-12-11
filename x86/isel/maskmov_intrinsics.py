"""Rewrite the AVX and AVX2 masked move intrinsics as `llvm.masked.*`.

`llvm.x86.avx.maskload.ps.256(ptr, <8 x i32> mask)` loads lane `i` of a
`<8 x float>` where lane `i` of `mask` has its sign bit set and gives zero
elsewhere, without touching the memory of the other lanes:
`llvm.masked.load(ptr, mask, zeroinitializer)` with the integer mask that
the masked calls read after the mask pass. A constant mask becomes the
`<N x i1>` of its sign bits instead, which the masked memory rewrite turns
into plain or per-lane accesses. The stores,
`llvm.x86.avx.maskstore.ps.256(ptr, mask, data)`, are `llvm.masked.store`
of `data` under the same mask. The name gives the data lanes (`ps`, `pd`
of AVX, `d`, `q` of AVX2) and `.256` a YMM register. The masked memory
rewrite (isel/masked_memory.py) then keeps them for `vmaskmov*` and
`vpmaskmov*`, the instructions LLVM's x86 lowering selects for these
intrinsics.
"""

from __future__ import annotations

import re
from functools import partial

from ir.ir import Operation, Value
from ir.mutate import invalidate_operation, replace_uses_with
from isel import matchers as g
from isel.calls import build_call, build_call_properties
from isel.generic_build import build_constant, function_of
from isel.generic_ops import (
    BuiltinCallProperties,
    I_BuiltinCall,
    I_Constant,
)
from isel.rewrite import RewriteContext, RewriteRule
from isel.rewrite_utils import declare_function
from llvm_ir.constants import ConstantAggregateZero, ConstantInt, ConstantVector
from llvm_ir.types import (
    FunctionType,
    IntegerType,
    PointerType,
    Type,
    VectorType,
    typ_double,
    typ_float,
    typ_void,
)
from mir.mistate import optional_input_state, state_result, type_state
from x86.gen.features import X86Feature
from x86.policy import X86Policy

_NAME = re.compile(r"llvm\.x86\.(avx2?)\.mask(load|store)\.(ps|pd|d|q)(\.256)?")
_DATA: dict[str, tuple[Type, int, str]] = {
    "ps": (typ_float, 32, "f32"),
    "pd": (typ_double, 64, "f64"),
    "d": (IntegerType(32), 32, "i32"),
    "q": (IntegerType(64), 64, "i64"),
}
_I1 = IntegerType(1)


def maskmov_intrinsic_rule(policy: X86Policy) -> RewriteRule[RewriteContext]:
    return RewriteRule(
        partial(_rewrite, policy),
        callee_prefixes=(
            "llvm.x86.avx.maskload.",
            "llvm.x86.avx.maskstore.",
            "llvm.x86.avx2.maskload.",
            "llvm.x86.avx2.maskstore.",
        ),
    )


def _lane_mask(call: Operation, mask: Value, lanes: int) -> Value:
    """A constant `mask`'s sign bits as `<lanes x i1>`, for the masked
    memory rewrite to load or store plainly or lane by lane; any other mask
    as it is, integer lanes of the data's width as the masked calls read
    once the mask pass has run (`set_masked_mask()`)."""
    payload = g.payload(mask) if g.matches(mask, I_Constant) else None
    if not isinstance(payload, (ConstantVector, ConstantAggregateZero)):
        return mask
    signs = (
        [False] * lanes
        if isinstance(payload, ConstantAggregateZero)
        else [
            isinstance(lane, ConstantInt) and lane.value < 0
            for lane in payload.operands
        ]
    )
    return build_constant(
        function_of(call),
        ConstantVector(
            VectorType(_I1, lanes),
            [ConstantInt(_I1, -1 if sign else 0) for sign in signs],
        ),
    )


def _rewrite(policy: X86Policy, _ctx: RewriteContext, call: Operation) -> bool:
    name = call.props(BuiltinCallProperties).callee_name
    match = _NAME.fullmatch(name)
    if match is None:
        raise ValueError(f"Unknown masked move intrinsic {name}")
    family, kind, letters, wide = match.groups()
    element, bits, mangled = _DATA[letters]
    if (family == "avx") != (letters in ("ps", "pd")):
        raise ValueError(f"Unknown masked move intrinsic {name}")
    feature = X86Feature.FeatureAVX2 if family == "avx2" else X86Feature.FeatureAVX
    if feature not in policy.features:
        raise ValueError(f"{name} requires the {family} target feature")
    lanes = (256 if wide else 128) // bits
    data = VectorType(element, lanes)
    mask_type = VectorType(IntegerType(bits), lanes)
    load = kind == "load"
    function_type = g.call_properties(call).function_type
    arguments = g.call_arguments(call)
    expected = (
        (PointerType(0), mask_type) if load else (PointerType(0), mask_type, data)
    )
    if (
        function_type.return_type != (data if load else typ_void)
        or function_type.variable_arguments
        or tuple(g.value_type(argument) for argument in arguments) != expected
    ):
        raise ValueError(f"Invalid signature for {name}")
    function = function_of(call)
    pointer, mask = arguments[:2]
    lane_mask = _lane_mask(call, mask, lanes)
    lane_type = g.value_type(lane_mask)
    vector = f"v{lanes}{mangled}"
    if load:
        masked_name = f"llvm.masked.load.{vector}.p0"
        masked_type = FunctionType(data, (PointerType(0), lane_type, data), False)
        masked_arguments = [
            pointer,
            lane_mask,
            build_constant(function, ConstantAggregateZero(data)),
        ]
    else:
        masked_name = f"llvm.masked.store.{vector}.p0"
        masked_type = FunctionType(typ_void, (data, PointerType(0), lane_type), False)
        masked_arguments = [arguments[2], pointer, lane_mask]
    callee = declare_function(function, masked_name, masked_type)
    state = optional_input_state(call)
    operands = [build_constant(function, callee), *masked_arguments]
    if state is not None:
        operands.append(state)
    replacement = build_call(
        call.block,
        data if load else typ_void,
        operands,
        build_call_properties(
            I_BuiltinCall,
            {"num_arguments": len(masked_arguments), "function_type": masked_type},
        ),
    )
    if state is not None:
        replace_uses_with(state_result(call), replacement.add_result(type_state))
    if load:
        replace_uses_with(call.results[0], replacement.results[0])
    invalidate_operation(call)
    return True
