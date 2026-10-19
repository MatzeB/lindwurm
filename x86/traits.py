from __future__ import annotations

from ir.ir import Trait

MAY_LOAD = Trait("may_load")
MAY_STORE = Trait("may_store")
HAS_SIDEEFFECTS = Trait("has_sideeffects")
# LLVM's LOCK encoding prefix, which its printer writes in front of the
# mnemonic and the asm string leaves out (`lock cmpxchg`, `lock xadd`).
LOCK_PREFIX = Trait("lock_prefix")
