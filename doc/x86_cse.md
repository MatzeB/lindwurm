# x86 CSE policy

`X86CSE` (`x86/cse.py`) is the CSE policy of the x86 backend, and
`recompute_flags()` its hook for the scheduler. The generic algorithm is in
`doc/cse.md`; `cg_test.py` passes `X86CSE()` to code placement and
`recompute_flags` to `schedule_function()`.

## Comparisons share the flags of subtractions

`cmp a, b` sets the flags `sub a, b` does and only drops the difference.
Instruction selection emits every comparison as a `cmp` (`doc/x86_isel.md`);
the policy lets it take the flags of a `sub` of the same operands instead:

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

Every other operation is compared structurally.

The address matcher cooperates: `sub_has_comparison()` keeps a `sub` that a
comparison of the same operands sits next to, rather than turning it into an
address computation, so that there is a `sub` to share with.

## Recomputing flags

EFLAGS cannot cross a block boundary. Where sinking leaves a flag user in
another block than the instruction that set its flags, `recompute_flags()`
rebuilds them in front of the user:

- for a `sub`, a `cmp` of the same operands, without the difference and the
  register it would tie up;
- for the other instructions in `FLAG_PRODUCERS`, whose flags describe their
  result (see flag reuse in `doc/x86_isel.md`), a `test` of the result: all
  the same flags after `and`, `or` and `xor`, just ZF and SF after arithmetic,
  which is all a reused flag is read for there. This also covers an `add`
  that reads memory, which cannot be repeated.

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

- The old combine also merged `mov C; sub C, x` with `cmp x, C`, which gave
  `abs` a `neg` + `cmovl`; `test/cg.abs.t` has a `test` more since. A rule of
  its own, here or in combine.
- A LEA and an `add` of the same operands compute the same value. Flag reuse
  sidesteps the need to merge them today, but a rule that keeps the `add`
  would cover duplicates coming from different LLVM instructions.

## Tests

- `test/unit/test_x86_cse.py`: the `sub`/`cmp` rules, and flags recomputed
  with `cmp` and with `test` in the scheduler.
- `test/isel_lea.t`, `test/isel.address_modes.t`, `test/cg.lea.t` and the
  swapped pair in `test/cg.isel_compare.t` show the sharing in MIR and
  assembly.
