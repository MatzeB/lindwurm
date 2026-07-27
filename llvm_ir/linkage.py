from __future__ import annotations

from enum import Enum


class Linkage(Enum):
    PRIVATE = 1
    INTERNAL = 2
    WEAK_ANY = 3
    WEAK_ODR = 4
    LINKONCE_ANY = 5
    LINKONCE_ODR = 6
    AVAILABLE_EXTERNALLY = 7
    APPENDING = 8
    COMMON = 9
    EXTERNAL_WEAK = 10
    EXTERNAL = 11
