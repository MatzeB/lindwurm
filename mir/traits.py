from __future__ import annotations

from ir.ir import Trait

# Unscheduled operations. We currently keep these at the beginning of a block's
# instruction list as a storage convention, not as a scheduled position; code
# placement leaves them in their block.
UNSCHEDULED = Trait("unscheduled")

# A dependency-only operation: ordered normally, but no emitted instruction,
# clobbers, or execution cost. Unlike UNSCHEDULED it has a real place in the
# dependency graph. Used by StateJoin, and by COMMITTED_ARBITRARY, whose
# register result holds whatever its register does (mir/arbitrary.py).
NO_CODE = Trait("no_code")

# Two such operations with the same operands and properties may produce
# different results, and so may two executions of one: CSE does not merge
# them, and nothing copies or rematerializes them. COMMITTED_ARBITRARY.
DISTINCT = Trait("distinct")

# LLVM's isReMaterializable: the instruction may be executed again instead
# of keeping its result, as long as its operands are still available.
REMATERIALIZABLE = Trait("rematerializable")
# LLVM's isAsCheapAsAMove: computing the result is no dearer than copying it,
# so recomputing it where a copy would go is free (`xor` zeroing, `mov $imm`).
AS_CHEAP_AS_MOVE = Trait("as_cheap_as_move")

# The operation has to be the first of its block, wherever a pass puts the
# others: the landing pad of an unwind destination, which selection takes
# from there (TODO.md, "Rewrite builders").
LEADS_BLOCK = Trait("leads_block")
