"""IR objects compare and hash by identity, subclasses included.

Every pass keeps values, blocks and opcodes in dicts and sets and compares them
with `is`. A `@dataclass` subclass with the default `eq=True` silently replaces
the identity `__eq__` with a field-wise one and sets `__hash__` to None, so each
subclass has to keep `object.__eq__` and `object.__hash__`. Checked at runtime
over the loaded class tree, as no linter can follow the inheritance.
"""

from __future__ import annotations

import gc
import importlib
import pkgutil
from pathlib import Path

import pytest

from ir.ir import OperationName, ValueProducer
from ir.ir import Value as IRValue
from llvm_ir.metadata import Metadata, NamedMetadata
from llvm_ir.values import Value as LLVMValue

ROOTS = (IRValue, LLVMValue, ValueProducer, OperationName, Metadata, NamedMetadata)
ROOT = Path(__file__).resolve().parent.parent.parent
# Scripts that run on import: the generators of x86/gen read their input then.
SKIP = ("x86.llvmtables",)


def _import_all() -> None:
    """Import every module of the project's packages, so that every subclass
    is defined by the time the class tree is walked."""
    for init in sorted(ROOT.glob("*/__init__.py")):
        package = init.parent.name
        importlib.import_module(package)
        for module in pkgutil.walk_packages([str(init.parent)], f"{package}."):
            if not module.name.startswith(SKIP):
                importlib.import_module(module.name)


def _subclasses(root: type) -> list[type]:
    found: list[type] = []
    pending = [root]
    while pending:
        cls = pending.pop()
        found.append(cls)
        pending.extend(cls.__subclasses__())
    return found


def _name(cls: type) -> str:
    return f"{cls.__module__}.{cls.__qualname__}"


_import_all()
# slots=True creates replacement classes; discard the originals before walking
# __subclasses__ so collection is identical in every test worker.
gc.collect()


@pytest.mark.parametrize(
    "cls",
    sorted(
        {cls for root in ROOTS for cls in _subclasses(root)},
        key=_name,
    ),
    ids=_name,
)
def test_compares_by_identity(cls: type) -> None:
    assert cls.__eq__ is object.__eq__
    assert cls.__hash__ is object.__hash__
    if issubclass(cls, (Metadata, NamedMetadata)):
        assert cls.__repr__ is object.__repr__
