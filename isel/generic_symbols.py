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
from x86.operands import CCODE, Segment

SYMBOL_NAMESPACES = {
    ("generic", "predicate"): Predicate,
    ("generic", "ordering"): AtomicOrdering,
    ("generic", "tail_call"): TailCallKind,
    ("generic", "landing_pad"): LandingPadClause,
    ("generic", "linkage"): Linkage,
    ("generic", "visibility"): Visibility,
    ("generic", "dll_storage"): DLLStorageClass,
    ("generic", "unnamed_addr"): UnnamedAddr,
    ("generic", "tls"): ThreadLocalMode,
    ("x86", "cc"): CCODE,
    ("x86", "segment"): Segment,
}

SYMBOL_PREFIXES = {enum: prefix for prefix, enum in SYMBOL_NAMESPACES.items()}
