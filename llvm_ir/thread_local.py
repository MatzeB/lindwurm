from __future__ import annotations

from enum import Enum


class ThreadLocalMode(Enum):
    GENERAL_DYNAMIC = 0
    LOCAL_DYNAMIC = 1
    INITIAL_EXEC = 2
    LOCAL_EXEC = 3
