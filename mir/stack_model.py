"""Completeness guarantees and SSA types for symbolic stack contents.

Contents values describe stored bytes, not memory ordering or frame readiness.
The model is independent of address escape. See doc/stack_coloring.md.
"""

from __future__ import annotations

from dataclasses import dataclass, field
from enum import Enum
from typing import TYPE_CHECKING

from ir.ir import Type

if TYPE_CHECKING:
    from .mistack import StackObject


class StackModel(Enum):
    OPAQUE = "opaque"
    DIRECT_ACCESSES = "direct"
    CONTENTS_SSA = "ssa"


@dataclass(slots=True, eq=False)
class StackContentsType(Type):
    stack_object: StackObject = field(repr=False)
