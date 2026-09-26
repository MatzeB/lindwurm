from __future__ import annotations

from ir.ir import Trait

# Unscheduled operations. We currently keep these at the beginning of a block's
# instruction list as a storage convention, not as a scheduled position; code
# placement leaves them in their block.
UNSCHEDULED = Trait("unscheduled")
