from __future__ import annotations

from dataclasses import dataclass

from .values import User


class Constant(User):
    pass


class ConstantData(Constant):
    pass


@dataclass(slots=True)
class ConstantInt(ConstantData):
    value: int

    __eq__ = object.__eq__
    __hash__ = object.__hash__


@dataclass(slots=True)
class ConstantPointerNull(ConstantData):
    """The null pointer. Its type is all there is to it."""

    __eq__ = object.__eq__
    __hash__ = object.__hash__


@dataclass(slots=True)
class ConstantDataSequential(ConstantData):
    data_elements: bytes


class ConstantDataArray(ConstantDataSequential):
    pass
