from __future__ import annotations

from enum import Enum


class DLLStorageClass(Enum):
    DEFAULT = 0
    DLLIMPORT = 1  # Imported from a DLL
    DLLEXPORT = 2  # Accessible from a DLL
