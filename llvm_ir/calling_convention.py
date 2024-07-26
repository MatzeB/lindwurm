from __future__ import annotations

from enum import Enum


class CallingConv(Enum):
    C = 0
    FAST = 8
    COLD = 9
    PRESERVE_MOST = 14
    PRESERVE_ALL = 15
    PRESERVE_NONE = 21
