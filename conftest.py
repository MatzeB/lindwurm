"""Test distribution across pytest-xdist workers."""

from __future__ import annotations

import pytest

# Tests of these modules are independent and numerous: let them spread over all
# workers rather than keeping a module's tests together (`--dist=loadgroup`).
SPREAD_MODULES = frozenset({"test_mir_roundtrip.py"})


def pytest_collection_modifyitems(items: list[pytest.Item]) -> None:
    """Keep each module on one worker, which shares its module-scoped compiled
    libraries, except for the modules that spread."""
    for item in items:
        module = item.path.name
        if module not in SPREAD_MODULES:
            item.add_marker(pytest.mark.xdist_group(str(item.path)))
