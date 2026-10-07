from __future__ import annotations

from ir.ir import Trait

# Unscheduled operations. We currently keep these at the beginning of a block's
# instruction list as a storage convention, not as a scheduled position; code
# placement leaves them in their block.
UNSCHEDULED = Trait("unscheduled")

# A dependency-only operation: ordered normally, but no emitted instruction,
# register effects, or execution cost. Unlike UNSCHEDULED it has a real place
# in the dependency graph. Currently used by StateJoin.
NO_CODE = Trait("no_code")

# LLVM's isReMaterializable: the instruction may be executed again instead
# of keeping its result, as long as its operands are still available.
REMATERIALIZABLE = Trait("rematerializable")
# LLVM's isAsCheapAsAMove: computing the result is no dearer than copying it,
# so recomputing it where a copy would go is free (`xor` zeroing, `mov $imm`).
AS_CHEAP_AS_MOVE = Trait("as_cheap_as_move")
