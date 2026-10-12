"""Stable namespaces for generic MIR's closed sets of named constants.

Physical registers have no namespace separator. Keep these spellings explicit:
renaming a Python enum class must not silently change the MIR format.
"""

from __future__ import annotations

from llvm_ir.dll_storage_class import DLLStorageClass
from llvm_ir.instructions import (
    AtomicOrdering,
    LandingPadClause,
    Predicate,
    TailCallKind,
)
from llvm_ir.linkage import Linkage
from llvm_ir.thread_local import ThreadLocalMode
from llvm_ir.unnamed_addr import UnnamedAddr
from llvm_ir.visibility import Visibility

SYMBOL_NAMESPACES = {
    "P": Predicate,
    "AtomicOrdering": AtomicOrdering,
    "TailCall": TailCallKind,
    "LandingPad": LandingPadClause,
    "Linkage": Linkage,
    "Visibility": Visibility,
    "DLLStorage": DLLStorageClass,
    "UnnamedAddr": UnnamedAddr,
    "TLS": ThreadLocalMode,
}

SYMBOL_PREFIXES = {enum: prefix for prefix, enum in SYMBOL_NAMESPACES.items()}
