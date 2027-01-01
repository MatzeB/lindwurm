"""Place selected operations after critical edge splitting.

Only listed register calculations participate in placement CSE.
Share pool reads after scheduling, when the calls between them are known.
Keep flags local to their consumer.
"""

from __future__ import annotations

from collections.abc import Hashable
from dataclasses import dataclass
from typing import cast

from ir.ir import Operation
from ir_transform.cse import StructuralCSE, replace_operation_with
from ir_transform.placement import place_operations
from llvm_ir.globals import GlobalVariable
from mir import analyses
from mir.arbitrary import is_arbitrary
from mir.mifunction import MIFunction
from mir.mioperation import MI_CLOBBERS, RegisterClassResult, clobbered_register_units
from passes.analysis import AnalysisManager
from passes.run import managed_pass

from .gen import registers as r
from .gen.instructions import I_LDRDui, I_LDRQui, I_LDRSui
from .instruction_lists import DIVISIONS, PURE
from .moves import MOVimm, move_immediate_length
from .operands import Displacement, MemoryProperties, PageReference


@dataclass(slots=True)
class _IntegerCSE(StructuralCSE):
    def key(self, operation: Operation) -> Hashable | None:
        if operation.name not in PURE or len(operation.results) != 1:
            return None
        result = operation.results[0].type
        if not isinstance(result, RegisterClassResult):
            return None
        key = super().key(operation)
        if key is None:
            return None
        return key, result.register_class, result.subregister_index


def _long_latency(op: Operation) -> bool:
    return op.name in DIVISIONS


@managed_pass
def aarch64_place_operations(
    function: MIFunction, *, am: AnalysisManager[MIFunction] | None = None
) -> None:
    analyses.preserve_flow(am)
    place_operations(
        function,
        frozenset({r.R_NZCV}),
        _IntegerCSE(),
        merge_arguments=True,
        long_latency=_long_latency,
        constant_cost=_constant_cost,
        am=am,
    )


def _constant_cost(operation: Operation) -> int:
    """A wide integer takes two to four instructions, anything else one."""
    if operation.name in MOVimm:
        return move_immediate_length(operation)
    return 1


def share_aarch64_literals(function: MIFunction) -> None:
    """Share a pool read in one scheduled block up to the next FP clobber.

    Placement can share the ADRP but cannot tell which readers of the
    load will run before a call. Stop at FP clobbers, including inline
    assembly, but let calls preserving the FP bank pass. Only read private
    pool entries with no ordering or live state result.
    """
    if not function.constant_pool:
        return
    names = {
        entry.name
        for entry in function.constant_pool
        if isinstance(entry, GlobalVariable)
    }
    for block in function:
        loads: dict[Hashable, Operation] = {}
        for op in list(block):
            if op.has_trait(MI_CLOBBERS) and clobbered_register_units(op) & r.FP_UNITS:
                loads.clear()
            elif op.name in (I_LDRQui, I_LDRDui, I_LDRSui):
                ref = cast(Displacement, op.properties).offset
                if (
                    isinstance(ref, PageReference)
                    and ref.private
                    and ref.symbol in names
                    and not op.props(MemoryProperties).volatile
                    and is_arbitrary(op.operands[-1].value)
                    and not op.results[1].uses
                ):
                    key = op.name, op.operands[0].value, ref
                    previous = loads.setdefault(key, op)
                    if previous is not op:
                        replace_operation_with(op, previous)
