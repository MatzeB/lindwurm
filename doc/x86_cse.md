# x86 CSE policy

`X86CSE` (`x86/cse.py`) is the CSE policy of the x86 backend, and
`recompute_flags()` in `x86/flags.py` provides cheaper flag computations to
the scheduler. The generic algorithm is in
`doc/cse.md`; the adapters in `x86/passes.py` pass `X86CSE()` to code placement and
both `recompute_flags` and `x86_prepare_flag_rematerialization` to
`schedule_function()`.

## Comparisons share the flags of subtractions

`cmp a, b` sets the flags `sub a, b` does and only drops the difference.
Instruction selection chooses final CMP/TEST forms or reuses existing flags
(`doc/x86_isel.md`). A comparison selected as CMP can take the flags of a
`sub` of the same operands instead:

- `cmp` and `sub` in register or immediate form share a key of width and
  operands, with the two registers of the register form taken as a set, so
  that `cmp b, a` finds `sub a, b` too.
- Two subtractions merge when their operands are in the same order. In the
  opposite order they compute different values, and both stay.
- A subtraction absorbs a comparison, whichever of the two was seen first:
  only a `sub` has both results. Where the `cmp` came first, the `sub` takes
  its place, which it may only do from the same block.
- Two comparisons merge.
- Operands in the opposite order are fine as long as every flag user tests a
  condition with a counterpart for swapped operands, which it then gets
  (`invert_ccode_uses()`: `a < b` becomes `b > a`). The sign flag alone has
  no such counterpart, so `can_invert_ccode_uses()` declines then.

## Commutative instructions

An instruction of `COMMUTATIVE` (`x86/instruction_lists.py`) computes the
same with its two operands swapped, so its key takes them as a set, as the
`cmp`/`sub` key does: `imul b, a` finds `imul a, b`. The set holds
`NATURALLY_COMMUTATIVE`, the tied two-address forms allocation may swap
(`add`, `and`, `or`, `xor`, `test`, `imul` in register form, scalar
`adds`/`muls`, and packed SSE integer addition, multiplication, equality,
minimum, maximum and logic and floating-point addition and
multiplication), and their VEX forms at 128 and 256 bits, which have no tie
and are therefore no business of allocation. Floating-point minimum and
maximum stay out: of a NaN or two zeros they return the second operand.

Each operand enters the set with the part of its value it reads (register
class, subregister, outer class), since a swap carries the view along
(`_swap_views()` in `regalloc/regalloc.py`); the tie stays with the
position and is left out. Two such instructions merge as structurally equal
ones do and need no fixup: the flags of `add`, `and`, `or`, `xor`, `test`
and `imul` do not depend on the order, and which operand is tied to the
result is for allocation to choose, which commutes these anyway. Of two NaN
operands, floating-point addition and multiplication return the first;
LLVM leaves that unspecified.

The case behind it: strength reduction expands `(-1 - a - b) * c` for a
loop's start while the program computes `c * (~a - b)` itself. Once both
complements are `not`, selection gives the same `not` and `sub`, which
structural CSE shares, but the two `imul`s had their operands the other
way round.

Every other operation is compared structurally.

The address matcher cooperates: `sub_has_comparison()` keeps a `sub` that a
comparison of the same operands sits next to, rather than turning it into an
address computation, so that there is a `sub` to share with.

An already selected LEA can also hide that difference, for example when
address matching collects `x + (-24)` while a live `CMP x, 24` was selected
separately. Before placement, `x86.combine._combine_compared_lea()` exposes a
SUB for a displacement-only LEA with a live, same-width immediate comparison
of the same input in the same block. CSE then shares the SUB's flags through
the existing rule; the combine does not redirect flag users itself. The
scheduler retains responsibility for ordering and rematerializing shared flags.

The match accepts an unscaled base or index, requires a literal displacement,
and checks the immediate with 32-bit wrapping for a 32-bit result or 32-bit
sign extension for a 64-bit comparison. Symbolic addresses, scaled indexes,
two-register addresses, other widths or operands, and unused comparisons do
not trigger it. Unpaired LEAs remain untied and flag-free; this is not a
general early conversion of LEA into SUB.

## Recomputing flags

The scheduler repairs EFLAGS lifetimes across blocks and local clobbers.
When movement cannot satisfy a consumer group, `recompute_flags()` can
rebuild the required flags at the restoration point:

- for a `sub`, a `cmp` of the same operands, without the difference and the
  register it would tie up;
- for the other instructions in `FLAG_PRODUCERS`, whose flags describe their
  result (see flag reuse in `doc/x86_isel.md`), a `test` of the result: all
  the same flags after `and`, `or` and `xor`, just ZF and SF after arithmetic,
  which is all a reused flag is read for there. This also covers an `add`
  that reads memory, which cannot be repeated, and the byte `and`/`or`
  of booleans, which would otherwise be repeated with a copy of the
  operand its destination is tied to;
- for an `add` whose flags are read for the carry alone, by `adc`, `sbb` or
  a below or above-or-equal condition, a `cmp` of the sum with the first
  operand (`_carry_of_sum()`): the sum is below it exactly when the addition
  carried, which is how selection reads a carry compared from a sum off the
  `add` (`_add_carry_flags()`). A memory operand is not read again, an
  immediate stays one. Two carries of sums that are both stored before
  either carry is need it.

If no rule applies, `x86_prepare_flag_rematerialization()` can split a
memory CMP/TEST into an exact-width load at its original state-chain position
and a pure register comparison. The scheduler may move or copy that
comparison without repeating the memory read. Flag consumers requiring overflow,
or a carry from anything but an `add`, cannot substitute TEST; the scheduler falls back
to another valid repair or reports unsupported recovery.

## History

Instruction selection used to begin every 32 and 64-bit comparison as a `sub`,
so that the old block-local CSE would merge it with a real `sub` of the same
operands, and combine turned the flag-only ones into `cmp` or `test`
afterwards. Selecting the final instruction directly and teaching CSE that
`cmp` and `sub` share flags replaced that. libfirm pairs them inside its
instruction selector instead (`find_parallel_sub()` in `ia32_transform.c`),
searching the users of a comparison's left operand for a `Sub` in a
dominating or dominated block; here placement's hoisting brings the pair into
one block, and a CSE rule is enough.

## Ideas

- A memory operand form commutes only by unfolding, which CSE does not do.
  The EVEX forms (512 bits, masks) are not in `COMMUTATIVE` yet.
- The old combine also merged `mov C; sub C, x` with `cmp x, C`, which gave
  `abs` a `neg` + `cmovl`; `test/x86/conditions/abs_asm.mi` has a `test` more since. A rule of
  its own, here or in combine.
- A LEA and an `add` of the same operands compute the same value. Flag reuse
  sidesteps the need to merge them today, but a rule that keeps the `add`
  would cover duplicates coming from different LLVM instructions.

## Tests

- `test/unit/test_x86_cse.py`: the `sub`/`cmp` rules, and flags recomputed
  with `cmp` and with `test` in the scheduler.
- `test/x86/arith/carry_idiom_asm.mi` (`stored_carries`, run by
  `cg.carry_idiom.t`): a carry recomputed as `cmp` of a sum.
- `test/x86/schedule/byte_logic_flags_schedule.mi`: the flags of a byte
  `and` recomputed in a successor with `testb`.
- `test/unit/test_flag_rematerialization.py`: local conflicts, memory
  unfolding, shared flag copies and arithmetic condition restrictions.
- `test/x86/address/combine_compared_lea.mi`: exposes compared differences
  before placement and retains unpaired or incompatible address computations.
  `combine_compared_lea_placement.mi` checks sharing after placement, and
  `compared_lea_asm.mi` reduced 32-/64-bit assembly that consumes the
  subtraction's borrow flags without a CMP.
- `test/x86/loops/placement_commuted.mi`: commuted `imul`, `add` (from a
  dominating block), `and` with its flags, `adds`, packed SSE, VEX and YMM
  forms; `sub` and `vminps` keep their order, and other subregisters of the
  same values do not merge.
- `test/x86/address/cse_sub_flags.mi` and
  `test/x86/loops/placement_sub_swapped.mi` show the sharing in placement, for
  either instruction order, both widths and swapped operands;
  `test/x86/address/lea.mi` and `isel_lea.mi` that selection keeps those
  subtractions a SUB, and `test/x86/address/lea_asm.mi` the assembly.

### Surviving memory comparison flags

Before SETCC pre-zeroing, late combining can share identical integer
immediate memory CMPs within one block. These forms fold ordinary reads.
Both comparisons must have the same address, immediate, operand views and
input state, and the second output state must be unused. A bounded search
stops at memory writes, side effects and EFLAGS definitions; ordinary reads
may intervene. Sharing before SETCC repair lets pre-zeroing respect the
longer flag lifetime rather than inserting a flag clobber between the CMPs.
