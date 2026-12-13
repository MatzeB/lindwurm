"""Choose x86 switch strategies and materialize their CFG before legalization."""

from __future__ import annotations

from dataclasses import replace

from isel.lower_switch import lower_switches
from isel.switch import SwitchLoweringPolicy
from mir.mifunction import MIFunction
from x86.policy import X86Policy

POLICY = SwitchLoweringPolicy(
    allow_jump_tables=True,
    allow_value_tables=False,
    bit_test_cost=0.0,
    jump_table_cost=2.0,
)


def lower_x86_switches(function: MIFunction, policy: X86Policy) -> bool:
    return lower_switches(
        function,
        replace(
            POLICY,
            allow_jump_tables=policy.jump_tables,
            min_table_density=policy.jump_table_density,
        ),
    )
