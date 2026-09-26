from __future__ import annotations

from ir.ir import Trait

# Unscheduled operations. We currently keep these at the beginning of a block's
# instruction list as a storage convention, not as a scheduled position.
UNSCHEDULED = Trait("unscheduled")

# An operation without inputs whose result does not depend on where it is and
# costs nothing to have: code placement leaves it where instruction selection
# put it, the function's start block, rather than sinking it towards its
# uses. IMPLICIT_DEF, which also creates no liveness (mir/implicit_def.py).
CONSTANT = Trait("constant")
