"""Dominance-aware CSE for generic MIR constants and optional local selects.

Run before early lowering decisions need to compare SSA operands. Scalar
constants compare by type and exact representation, globals and thread-local
addresses by symbol identity.
A target that duplicates conditions at flag readers can also share
identical selects in one block before those readers are split.
Other operations are deliberately excluded: generic instruction properties
still contain LLVM provenance and cannot use structural CSE as-is. The shared
function CSE walker supplies dominance and dependency ordering; no definitions
are moved. See doc/cse.md.
"""

from __future__ import annotations

from collections.abc import Hashable
from dataclasses import dataclass

from ir.ir import Operation
from ir_transform.cse import StructuralCSE, cse_function
from isel import generic_ops as ops
from isel import matchers as g
from llvm_ir.constants import ConstantPointerNull
from mir.mifunction import MIFunction


@dataclass(slots=True)
class ConstantCSE(StructuralCSE):
    local_selects: bool = False

    def key(self, operation: Operation) -> Hashable | None:
        if self.local_selects and operation.name is ops.I_Select:
            props = operation.props(ops.SelectProperties)
            return (
                operation.name,
                operation.block,
                operation.results[0].type,
                tuple(operand.value for operand in operation.operands),
                props.flags,
                props.probabilities,
                props.unpredictable,
                props.profiled,
            )
        if operation.name not in (
            ops.I_Constant,
            ops.I_IConst,
            ops.I_FConst,
            ops.I_Global,
            ops.I_ThreadLocal,
        ):
            return None
        (value,) = operation.results
        # Keep the complete MIR type, including any legalized carrier width.
        # Native integer constants describe the carrier's actual bits, so do
        # not normalize them modulo the narrower logical source type.
        integer = g.int_constant(value)
        floating = g.float_constant_bits(value)
        if integer is not None:
            return operation.name, value.type, integer
        if floating is not None:
            return operation.name, value.type, floating
        payload = g.payload(value)
        if isinstance(payload, ConstantPointerNull):
            return operation.name, value.type, ConstantPointerNull
        if operation.name is ops.I_Global:
            return operation.name, value.type, payload
        if operation.name is ops.I_ThreadLocal:
            return operation.name, value.type, g.thread_local_variable(value)
        return None


def cse_constants(function: MIFunction, *, local_selects: bool = False) -> None:
    """Share dominating constants and globals, optionally also local selects."""
    cse_function(function, ConstantCSE(local_selects=local_selects))
