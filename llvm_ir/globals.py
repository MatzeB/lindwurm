from __future__ import annotations

from dataclasses import dataclass, field
from typing import ClassVar

from .constants import Constant
from .linkage import Linkage
from .thread_local import ThreadLocalMode
from .types import Type
from .values import Value


@dataclass(slots=True)
class GlobalValue(Constant):
    name: str
    linkage: Linkage

    __eq__ = object.__eq__
    __hash__ = object.__hash__


@dataclass(slots=True)
class GlobalObject(GlobalValue):
    alignment: int = field(init=False, default=1)


@dataclass(slots=True)
class GlobalVariable(GlobalObject):
    thread_local_mode: ThreadLocalMode | None
    constant: bool

    def __init__(
        self,
        type: Type,
        name: str,
        linkage: Linkage,
        thread_local_mode: ThreadLocalMode | None,
        constant: bool,
        initializer: Value | None,
    ) -> None:
        operands = [initializer] if initializer is not None else []
        GlobalObject.__init__(
            self, type=type, operands=operands, name=name, linkage=linkage
        )
        self.thread_local_mode = thread_local_mode
        self.constant = constant

    OP_initializer: ClassVar[int] = 0

    __eq__ = object.__eq__
    __hash__ = object.__hash__
