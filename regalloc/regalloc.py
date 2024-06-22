from __future__ import annotations

from abc import ABC, abstractmethod
from typing import TypeAlias

from isel.mlir import Operation, Value

from .liveness import LivenessInfo

InsertionPoint: TypeAlias = Operation


class RegAllocInterface(ABC):
    @abstractmethod
    def spill(self, before: InsertionPoint, value: Value) -> None:
        ...


def allocate(ctx: RegAllocInterface, liveness: LivenessInfo) -> None:
    print(ctx)
    print(liveness)
