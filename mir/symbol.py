"""Nominal names of global symbols referenced by MIR.

SymbolName distinguishes a decoded symbol reference from arbitrary text,
SSA names and block labels. Construct it at parser and LLVM-to-MIR
boundaries. It is a typing.NewType: runtime values remain ordinary strings,
including their equality, hashing, printing and isinstance(value, str) tests.
"""

from __future__ import annotations

from typing import NewType

SymbolName = NewType("SymbolName", str)
