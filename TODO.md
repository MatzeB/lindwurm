# TODO

Cost comparison against the asm2mir baseline (`/tmp/asm2mir-costs.csv` vs.
`cg_test.py --regalloc-cost`, 2026-09-11): equal on 67 functions, worse on 10,
better on none. Two distinct causes, tracked below.

## Two-address arithmetic costs a copy: prefer LEA, then undo it

Seven of the losses are one instruction each, all the same shape: `add_two`
emits `mov %rdi, %rax; addl %esi, %eax` where `leal (%rdi,%rsi), %eax` does it
in one. The tied operand of `ADD32rr`/`ADD32ri`/`SUB32ri` forces the input
into the output register, and when the input lives on -- or arrives in the
wrong register, as an argument does -- the allocator has to copy.

Plan, in three parts that only pay off together:

1. **Prefer the three-address LEA form** wherever the pattern allows it.
   DONE for 32-bit `add r, r`, `add r, imm` and `sub r, imm` (as a negative
   displacement): `x86/lea.py` rewrites ADD32rr/ADD32ri/SUB32ri whose EFLAGS
   result is dead into LEA64_32r. It runs after scheduling rather than in
   isel for two reasons: CSE may merge a `sub x, C` with an `icmp x, C`, whose
   live flags have to stay a SUB, and the scheduler keeps a flag-defining add
   close to its (dead) flags anchor, which a LEA formed earlier would lose --
   it got hoisted across calls and cost callee-saved registers. Still open:
   the `add r, r<<k` shape (index with scale) and LEA formation for 64-bit
   adds, which instruction selection now supports.

2. **Allocation hints the result towards the input register.** DONE:
   `_assign_results()` prefers a register an operand of the operation just
   died in, after a fixed-register wish and subject to the clobber veto. That
   keeps `x = x + 1` in one register across a loop, as the tie used to force,
   and leaves such LEAs in the shape step 3 can rewrite.

3. **Post-regalloc peephole rewrites LEA back** when input and output ended up
   in the same register: `lea imm(%r), %r` -> `add $imm, %r` / `sub`, `lea
   (%r,%s), %r` -> `add %s, %r`, `lea (,%r,2), %r` -> `add %r, %r` or `shl`.
   The rewrite is only legal where EFLAGS is dead at that point, which needs a
   liveness check on the fixed EFLAGS register (the scheduler's non-overlap
   guarantee helps: any EFLAGS definition is consumed before the next one).
   Runs after `x86_allocate_registers` and before frame layout so the cost
   report sees it.

Expected effect: the seven one-instruction losses disappear, and functions
where the tie forced a copy today get shorter without any spill-side change.

## Spilling under real pressure

`spill` (867 vs 49) and `spill_branch` (1173 vs 496) are the allocation gap
proper: the baseline keeps the loops in registers where we evict. Things to
look at with `-d regalloc.regalloc` and `-d regalloc.flow`:

- Which values are evicted and whether the doomed-victim rule and the
  callee-saved preference (`clobbered_lifetime`) pick the same victims a
  frequency-aware choice would. Both loops are hot; the cost model weights
  a store inside them heavily.
- `_emit_deferred_spills()` still places stores at the definition or the one
  eviction point; with block frequencies now available (`analysis/`), the
  cheapest dominating block should be chosen instead (see the TODO in its
  docstring).
- Whether rematerialisation could cover more of the pressure: constants and
  address computations that we spill today.

## Smaller items

- The register allocator freed a last-use operand's register before the
  operation's other operands were resolved, so a reload for a later operand
  could land in it (found by the register verifier once LEA read two dying
  values). Fixed by deferring the frees; the same pattern may still lurk in
  `_pin_fixed_and_tied()`, whose copies free registers mid-operation.
- `_pin_fixed_and_tied()` asserts when a fixed operand's register holds a
  value the same operation also reads through another operand. The flow
  analysis now records such conflicts so placement avoids them, but the
  allocator should be able to copy the value out rather than assert.
- `alloca` and complex `gep` inputs do not compile; both are on the asm2mir
  side of the comparison and missing from ours.
