"""Stable namespaces for generic MIR's closed sets of named constants.

Physical registers have no namespace separator. Keep these spellings explicit:
renaming a Python enum class must not silently change the MIR format.
"""

from __future__ import annotations

from enum import Enum

from isel.abi_extensions import ExtensionKind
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
from x86.operands import CCODE, Segment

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
    ("x86", "cc"): (CCODE, True),
    ("x86", "segment"): (Segment, False),
}

SYMBOL_PREFIXES = {
    enum: (dialect, kind, unqualified)
    for (dialect, kind), (enum, unqualified) in SYMBOL_NAMESPACES.items()
}
UNQUALIFIED_SYMBOLS: dict[tuple[str, str], Enum] = {}
for (dialect, _kind), (enum, unqualified) in SYMBOL_NAMESPACES.items():
    if not unqualified:
        continue
    for member in enum:
        key = (dialect, member.name.lower())
        if key in UNQUALIFIED_SYMBOLS:
            raise ValueError(f"colliding unqualified MIR symbol {key!r}")
        UNQUALIFIED_SYMBOLS[key] = member
