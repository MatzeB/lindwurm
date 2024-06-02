from __future__ import annotations

from dataclasses import dataclass
from typing import TYPE_CHECKING

if TYPE_CHECKING:
    from .function import Function
    from .globals import GlobalVariable


@dataclass(slots=True)
class Module:
    module_id: str
    source_filename: str = ""
    target_triple: str = ""
    globals: list[GlobalVariable]
    functions: list[Function]
    # data_layout: DataLayout
