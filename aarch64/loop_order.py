"""The AArch64 hooks of scheduler/loop_order.py: latencies of
aarch64/latency.py, memory by the instruction lists, compare and branch
kept together.

`aarch64_order_loop_bodies(function)` orders the bodies of innermost
one-block loops after block layout and branch tails, as the last change
before emission. With the registers fixed it changes neither instructions
nor stack accesses, only their order. An operation with a state operand
reads memory; it writes memory unless it is a plain load (`UNORDERED_LOADS`,
the stack loads), so atomics, acquiring loads, barriers and stores order
everything around them. A flag-setting compare stays in front of the B.cc
it feeds, which Neoverse fuses.
"""

from __future__ import annotations

from ir.ir import Operation
from mir.mifunction import MIFunction
from mir.mistate import StateType
from scheduler.loop_order import LoopOrderTarget, order_loop_bodies

from .gen import instructions as i
from .instruction_lists import STACK_LOADS, UNORDERED_LOADS
from .latency import instruction_latency

_PLAIN_LOADS = frozenset((*UNORDERED_LOADS, *STACK_LOADS))


def _reads_memory(operation: Operation) -> bool:
    return any(
        isinstance(operand.value.type, StateType) for operand in operation.operands
    )


def _writes_memory(operation: Operation) -> bool:
    return operation.name not in _PLAIN_LOADS and _reads_memory(operation)


def _compare_branch(_producer: Operation, branch: Operation) -> bool:
    return branch.name is i.I_Bcc


_TARGET = LoopOrderTarget(
    latency=instruction_latency,
    reads_memory=_reads_memory,
    writes_memory=_writes_memory,
    should_schedule_adjacent=_compare_branch,
)


def aarch64_order_loop_bodies(function: MIFunction) -> int:
    return order_loop_bodies(function, _TARGET)
