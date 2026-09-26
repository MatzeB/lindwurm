from __future__ import annotations

from ir.ir import Trait

# Unscheduled operations. We currently keep these at the beginning of a block's
# instruction list as a storage convention, not as a scheduled position; code
# placement leaves them in their block. The exception comes after register
# allocation: the copy of an IMPLICIT_DEF made for each reader sits right in
# front of it (mir/implicit_def.py).
UNSCHEDULED = Trait("unscheduled")
