from __future__ import annotations

from dataclasses import dataclass

from .values import Constant


@dataclass(slots=True)
class GlobalValue(Constant):
    name: str

    __eq__ = object.__eq__
    __hash__ = object.__hash__


class GlobalVariable(GlobalValue):
    pass
