"""Convenience driver for the generic MIR and x86 selection phases.

Clients needing pass hooks use cg_test's individual passes. Instruction
selection itself accepts only MIR; this driver owns the LLVM frontend.
"""

from __future__ import annotations

from isel.generic_rewrite import rewrite_generic_mir
from isel.legalize import legalize_integer_operations, legalize_scalar_types
from isel.llvm2mir import llvm2mir
from llvm_ir.data_layout import DataLayout
from llvm_ir.function import Function
from mir.mifunction import MIFunction
from x86.abi_phases import materialize_x86_abi, plan_x86_abi
from x86.isel import x86_select_instructions
from x86.legalize import X86_SCALAR_LEGALIZATION
from x86.policy import X86Policy
from x86.vector_legalize import legalize_x86_vectors


def lower_to_x86(
    source: Function, policy: X86Policy, *, parallel_loads: bool = True
) -> MIFunction:
    function = llvm2mir(source, parallel_loads=parallel_loads)
    layout = DataLayout(
        source.parent.data_layout
        or b"e-m:e-p:64:64-i64:64-i128:128-f80:128-n8:16:32:64-S128"
    )
    legalize_x86_vectors(function, layout, policy, parallel_loads=parallel_loads)
    rewrite_generic_mir(function, layout)
    plan_x86_abi(function, source)
    legalize_scalar_types(function, X86_SCALAR_LEGALIZATION, layout)
    materialize_x86_abi(function)
    legalize_integer_operations(function, X86_SCALAR_LEGALIZATION)
    return x86_select_instructions(function, policy)
