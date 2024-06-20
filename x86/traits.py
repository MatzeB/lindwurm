from __future__ import annotations

from isel.mlir import Trait

MAY_LOAD = Trait("may_load")
MAY_STORE = Trait("may_store")
HAS_SIDEEFFECTS = Trait("has_sideeffects")
