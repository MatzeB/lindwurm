from __future__ import annotations

from dataclasses import dataclass

from .values import Constant


@dataclass(slots=True)
class GlobalValue(Constant):
    name: str


class GlobalVariable(GlobalValue):
    pass
