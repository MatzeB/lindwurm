"""The x86 hooks of scheduler/loop_order.py: latencies of x86/latency.py,
the memory traits of the instruction tables and macro fusion.

`x86_order_loop_bodies(function, policy)` orders the bodies of innermost
one-block loops where `policy.loop_latency_order` asks for it (by default
when tuning for Zen 5), after layout
and before x86/false_dependencies.py, which then sees the final order. For
example, the loads of perlin's gradient lookups move up beside each other
and the fade polynomial, which waits only for the coordinate, comes first.
"""

from __future__ import annotations

from ir.ir import Operation
from mir.mifunction import MIFunction
from scheduler.loop_order import LoopOrderTarget, order_loop_bodies

from .latency import instruction_latency
from .macro_fusion import X86MacroFusion
from .policy import X86Policy, function_policy
from .traits import HAS_SIDEEFFECTS, MAY_LOAD, MAY_STORE


def _reads_memory(operation: Operation) -> bool:
    return operation.has_trait(MAY_LOAD)


def _writes_memory(operation: Operation) -> bool:
    return operation.has_trait(MAY_STORE) or operation.has_trait(HAS_SIDEEFFECTS)


def x86_order_loop_bodies(function: MIFunction, policy: X86Policy | None = None) -> int:
    if policy is None:
        policy = function_policy(function)
    if not policy.loop_latency_order:
        return 0
    fusion = X86MacroFusion(policy.features)
    target = LoopOrderTarget(
        latency=instruction_latency,
        reads_memory=_reads_memory,
        writes_memory=_writes_memory,
        should_schedule_adjacent=fusion.should_schedule_adjacent
        if fusion.enabled
        else None,
    )
    return order_loop_bodies(function, target)
