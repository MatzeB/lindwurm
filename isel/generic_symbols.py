"""Stable namespaces for generic MIR's closed sets of named constants.

Physical registers have no namespace separator. Keep these spellings explicit:
renaming a Python enum class must not silently change the MIR format. A
target's own constants come with its dialect (mir/target_dialect.py).
"""

from __future__ import annotations

from isel.extensions import ExtensionKind
from llvm_ir.dll_storage_class import DLLStorageClass
from llvm_ir.instructions import (
    AtomicOrdering,
    Predicate,
    TailCallKind,
)
from llvm_ir.linkage import Linkage
from llvm_ir.thread_local import ThreadLocalMode
from llvm_ir.unnamed_addr import UnnamedAddr
from llvm_ir.visibility import Visibility
from mir.target_dialect import unqualified_symbols

SYMBOL_NAMESPACES = {
    ("generic", "predicate"): (Predicate, True),
    ("generic", "ordering"): (AtomicOrdering, False),
    ("generic", "extension"): (ExtensionKind, False),
    ("generic", "tail_call"): (TailCallKind, False),
    ("generic", "linkage"): (Linkage, False),
    ("generic", "visibility"): (Visibility, False),
    ("generic", "dll_storage"): (DLLStorageClass, False),
    ("generic", "unnamed_addr"): (UnnamedAddr, False),
    ("generic", "tls"): (ThreadLocalMode, False),
}

SYMBOL_PREFIXES = {
    enum: (dialect, kind, unqualified)
    for (dialect, kind), (enum, unqualified) in SYMBOL_NAMESPACES.items()
}
GENERIC_UNQUALIFIED_SYMBOLS = unqualified_symbols(
    "generic", {kind: entry for (_, kind), entry in SYMBOL_NAMESPACES.items()}
)
