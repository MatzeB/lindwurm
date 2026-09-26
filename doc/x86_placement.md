# x86 code placement

The x86 adapter supplies the unspillable-register set, CSE policy, and
property-copy hook for generic [demand placement](placement.md). Splitting is
disabled by default because joins can hide rematerialization information.
`x86_place_operations(function, demand_placement=True)` or
`cg_test.py --demand-placement` enables it. `--no-demand-placement` explicitly
keeps the default single-definition sinking.

`x86/placement.py` copies scalar instruction properties and the mutable
`AddressProperties` and `ConstantAddress` records. Symbols and stack objects
retain their identity. Each address copy has its own operand indices, so later
operand remapping cannot modify a sibling instruction. Unknown property kinds
decline duplication before the IR changes. Operand constraints and result
types are copied by the generic pass.

The generic eligibility checks exclude live fixed-register results, including
flags, and operations that thread state. Dead flags outputs may be copied
along with an ordinary register result; the scheduler continues to order flags
definitions and uses. Existing flag-rematerialization recovery is unchanged.
