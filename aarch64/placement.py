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

from .gen import registers as r
from .instruction_lists import DIVISIONS, PURE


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
        am=am,
    )
