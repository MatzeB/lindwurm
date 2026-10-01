"""Choose x86 switch strategies and materialize their CFG before legalization."""

from __future__ import annotations

from dataclasses import replace

from isel import generic_ops
from isel import matchers as g
from isel.lower_switch import lower_switches
from isel.switch import SwitchLoweringPolicy
from llvm_ir.data_layout import DataLayout
from llvm_ir.types import IntegerType
from mir.mifunction import MIFunction
from x86.policy import X86Policy

POLICY = SwitchLoweringPolicy(
    allow_jump_tables=True,
    allow_value_tables=False,
    bit_test_cost=0.0,
    jump_table_cost=2.0,
)


def lower_x86_switches(
    function: MIFunction, layout: DataLayout, policy: X86Policy
) -> bool:
    for block in function:
        for operation in block:
            if operation.name is not generic_ops.I_Switch:
                continue
            typ = g.value_type(operation.operands[0].value)
            if not isinstance(typ, IntegerType) or not 1 <= typ.bits <= 64:
                raise ValueError(
                    "X86 switch selectors require integer widths 1 through 64"
                )
    return lower_switches(
        function,
        layout,
        replace(
            POLICY,
            allow_jump_tables=policy.jump_tables,
            min_table_density=policy.jump_table_density,
        ),
    )
