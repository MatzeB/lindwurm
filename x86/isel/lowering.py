"""Convenience driver for the generic MIR and x86 selection phases.

Clients needing pass hooks use cg_test's individual passes. Instruction
selection itself accepts only MIR; this driver owns the LLVM frontend.
"""

from __future__ import annotations

from isel.generic_rewrite import rewrite_generic_mir
from isel.legalize import legalize_scalar_operations, legalize_scalar_types
from isel.llvm2mir import llvm2mir
from isel.lower_memops import lower_memory_intrinsics
from isel.masked_memory import expand_masked_memory
from isel.memcmp import expand_memcmp
from isel.partial_libcalls import partially_inline_libcalls
from isel.tail_returns import duplicate_returns_for_tail_calls
from isel.unread_loads import remove_unread_loads
from isel.wide_integers import lower_wide_integers
from llvm_ir.function import Function
from mir.mifunction import MIFunction
from mir.mimodule import MIModule
from x86.isel import x86_select_instructions
from x86.isel.abi_phases import materialize_x86_abi, plan_x86_abi
from x86.isel.branch_conditions import split_x86_conditions
from x86.isel.legalize import X86_SCALAR_LEGALIZATION, X86_WIDE_INTEGERS
from x86.isel.lower_generic import lower_x86_mir, x86_fast_sqrt
from x86.isel.lower_selects import lower_x86_selects
from x86.isel.lower_switch import lower_x86_switches
from x86.isel.memops import (
    masked_memory_legality,
    memcmp_policy,
    memory_lowering_policy,
)
from x86.isel.vector_legalize import legalize_x86_vectors
from x86.policy import X86Policy
from x86.strength_reduction import x86_strength_reduce
from x86.target_info import effective_target, resolve_module_target


def lower_to_x86(
    source: Function,
    policy: X86Policy,
    *,
    parallel_loads: bool = True,
    remove_unread: bool = True,
) -> MIFunction:
    """Select `source`; `remove_unread=False` keeps unread loads, for tests
    of what selection makes of them."""
    resolve_module_target(source.parent)
    # This convenience driver keeps runtime declarations out of the LLVM input.
    module = MIModule(
        effective_target(
            source.parent.target_triple, source.parent.data_layout.specification_bytes
        ),
    )
    x86_strength_reduce(source, policy)
    function = llvm2mir(source, module=module, parallel_loads=parallel_loads)
    partially_inline_libcalls(function, x86_fast_sqrt)
    expand_memcmp(function, memcmp_policy(policy))
    duplicate_returns_for_tail_calls(function)
    lower_memory_intrinsics(
        function, memory_lowering_policy(policy), parallel_loads=parallel_loads
    )
    expand_masked_memory(function, masked_memory_legality(policy))
    legalize_x86_vectors(function, policy, parallel_loads=parallel_loads)
    if remove_unread:
        remove_unread_loads(function)
    lower_x86_switches(function, policy)
    lower_x86_mir(function, policy)
    rewrite_generic_mir(
        function,
        merge_store_bytes=8,
        combine_access_bytes=8,
        free_narrow_bits=32,
        cheap_factors=(3, 5, 9),
        fold_constant_selects=True,
        extend_loads=True,
        fold_pointer_offsets=True,
    )
    lower_wide_integers(function, X86_WIDE_INTEGERS, parallel_loads=parallel_loads)
    lower_x86_selects(function, policy)
    split_x86_conditions(function)
    plan_x86_abi(function)
    legalize_scalar_types(function, X86_SCALAR_LEGALIZATION)
    materialize_x86_abi(function)
    legalize_scalar_operations(function, X86_SCALAR_LEGALIZATION)
    return x86_select_instructions(function, policy)
