"""Place selected integer operations after critical edge splitting.

Only listed register calculations participate in CSE. Keep flag definitions
and their consumers separate so that NZCV still has one local reader.
"""

from __future__ import annotations

from collections.abc import Hashable
from dataclasses import dataclass

from ir.ir import Operation
from ir_transform.cse import StructuralCSE
from ir_transform.placement import place_operations
from mir import analyses
from mir.mifunction import MIFunction
from mir.mioperation import RegisterClassResult
from passes.analysis import AnalysisManager
from passes.run import managed_pass

from .gen import instructions as i
from .gen import registers as r
from .moves import MOVaddr, MOVi32imm, MOVi64imm

_DIVISIONS = (i.I_SDIVWr, i.I_SDIVXr, i.I_UDIVWr, i.I_UDIVXr)

# No loads (even invariant ones), stores, calls, or implicit flag traffic.
_PURE = frozenset(
    (
        i.I_ADRP,
        MOVaddr,
        MOVi32imm,
        MOVi64imm,
        i.I_ADDWrs,
        i.I_ADDXrs,
        i.I_ADDWrx,
        i.I_ADDXrx,
        i.I_ADDWri,
        i.I_ADDXri,
        i.I_SUBWrs,
        i.I_SUBXrs,
        i.I_SUBWrx,
        i.I_SUBXrx,
        i.I_SUBWri,
        i.I_SUBXri,
        i.I_ANDWrs,
        i.I_ANDXrs,
        i.I_ANDWri,
        i.I_ANDXri,
        i.I_ORRWrs,
        i.I_ORRXrs,
        i.I_ORRWri,
        i.I_ORRXri,
        i.I_EORWrs,
        i.I_EORXrs,
        i.I_EORWri,
        i.I_EORXri,
        i.I_ORNWrs,
        i.I_ORNXrs,
        i.I_BICWrs,
        i.I_BICXrs,
        i.I_EONWrs,
        i.I_EONXrs,
        i.I_UBFMWri,
        i.I_UBFMXri,
        i.I_SBFMWri,
        i.I_SBFMXri,
        i.I_EXTRWrri,
        i.I_EXTRXrri,
        i.I_LSLVWr,
        i.I_LSLVXr,
        i.I_LSRVWr,
        i.I_LSRVXr,
        i.I_ASRVWr,
        i.I_ASRVXr,
        i.I_RORVWr,
        i.I_RORVXr,
        i.I_RBITWr,
        i.I_RBITXr,
        i.I_CLZWr,
        i.I_CLZXr,
        i.I_REV16Wr,
        i.I_REVWr,
        i.I_REVXr,
        i.I_MADDWrrr,
        i.I_MADDXrrr,
        i.I_MSUBWrrr,
        i.I_MSUBXrrr,
        i.I_UMULHrr,
        i.I_SMULHrr,
        i.I_UMADDLrrr,
        i.I_SMADDLrrr,
        *_DIVISIONS,
        i.I_MOVNWi,
        i.I_MOVNXi,
        i.I_MOVZWi,
        i.I_MOVZXi,
        i.I_MOVKWi,
        i.I_MOVKXi,
    )
)


@dataclass(slots=True)
class _IntegerCSE(StructuralCSE):
    def key(self, operation: Operation) -> Hashable | None:
        if operation.name not in _PURE or len(operation.results) != 1:
            return None
        result = operation.results[0].type
        if not isinstance(result, RegisterClassResult):
            return None
        key = super().key(operation)
        if key is None:
            return None
        return key, result.register_class, result.subregister_index


def _long_latency(op: Operation) -> bool:
    return op.name in _DIVISIONS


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
        am=am,
    )
