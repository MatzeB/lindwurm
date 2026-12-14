# x86 flags and condition codes

How the x86 backend names what it tests in EFLAGS: the condition codes
(`CCODE` in `x86/operands.py`), the two ways of turning one into another,
and the floating-point conditions, some of which no single instruction can
test. Where flags come from is in `doc/x86_isel.md` (comparisons, flag
reuse), how comparisons share them in `doc/x86_cse.md`, and how their
lifetimes are kept apart in `doc/scheduling.md`.

## Equality through a selected bit

For an equality comparison between a word and `(x >> n) & 1`, register
`bt` defines CF and `sbb $0, word` subtracts that bit. Its ZF then tests
equality even when the word is neither zero nor one. Selection models the
CF input, destructive register operand and new EFLAGS result separately;
no consumer reads ZF directly from BT.

When a later flag clobber separates the SBB from an equality consumer,
`recompute_flags()` may emit TEST of the subtraction result. The result
then stays live as an ordinary SSA value. This recovers ZF/SF only; carry
and overflow users reject that recovery. Shared conditions, intervening
calls and independent carry-producing arithmetic remain subject to normal
scheduler repair and register verification. The bit-extraction runtime
oracle and assembly captures cover these overlapping lifetimes.

## Flags of a compare-exchange

`lock cmpxchg` compares the expected value in RAX with memory and leaves
what memory held in RAX either way, so its flags are those of `cmp
expected, old`. A branch on the success of a `cmpxchg` reads ZF of the
exchange directly. Where something clobbers the flags before it, a
comparison, a call, the store of another condition, or the branch is in
another block, `recompute_flags()` puts that `cmp` in front of the
reader: the exchange cannot be repeated, and the comparison gives every
flag, not only ZF. It keeps the expected value live to the reader;
across a call that is one more callee-saved register or slot than a
SETcc of the success would take.

## Flags of a locked test

LOCK BTS, BTR and BTC leave the old bit in CF, and the LOCK forms of
`add` and the others tested for their result set the flags of one
condition; their readers test that condition or its negation alone. A
locked instruction cannot be repeated, nor can its flags be recomputed
from a result, as it has none. Where a clobber (a call, another
comparison) separates a reader from it, or the reader is in another block,
the flags are set again from a byte `v`, 0 or 1, that a SETcc of the
condition holds, by an instruction after which the condition holds again
exactly where `v` is 1:

| SETcc | From `v` | From `v` zero-extended | Flags |
|---|---|---|---|
| `setb` | | `bt $0, v` | CF = v |
| `setae` | `cmp $1, v` | `cmp $1, v` | CF = !v |
| `sete` | `cmp $1, v` | `cmp $1, v` | ZF = v |
| `setne` | `test v, v` | `test v, v` | ZF = !v |
| `sets` | `cmp $-127, v` | `cmp $-(2^31 - 1), v` | SF = v: `1 + 127` is negative, `0 + 127` is not |
| `setns` | `cmp $1, v` | `cmp $1, v` | SF = !v |
| `seto` | `cmp $-127, v` | | OF = v, as for `sets` |
| `seta` | `test v, v` | | CF = 0, ZF = !v |
| `setg` | `test v, v` | | SF = OF = 0, ZF = !v |
| `setge` | `cmp $1, v` | | `0 - 1` is negative without overflow: SF != OF = !v |
| `setnp` | `test v, v` | | one set bit has odd parity: PF = !v |

Where a SETcc of a select or of a stored condition reads the flags before
the clobber, `recompute_flags()` uses its byte (`_flag_of_setcc()`).
Otherwise the scheduler's preparation hook keeps the flags in a byte
(`_capture_flags()`): a SETcc of the condition pair's row above right
after the locked instruction, and the comparison of its byte, which all
readers then read and which the scheduler moves or repeats like any
comparison. llc does the same, though it tests every byte with `test` and
rewrites the readers' conditions to `ne` or `e`:

```
lock  decl (%rdi)
setne %bl
callq f@PLT
testb %bl, %bl
je    .LBB0_2
```

Readers before the clobber keep the comparison right after the SETcc
until allocation; `reuse_surviving_comparisons()` then drops it where the
SETcc's own flags survive to them, as they do there. Readers that test
conditions of two pairs, such as `e` and `s`, are not kept in one byte;
selection does not give them a locked instruction's flags.

The last link of a carry chain is treated alike (`_needs_capture()`). The
carry out of `llvm.usub.with.overflow.i128` is CF of an `sbb` that reads the
flags of the `sub` before it: repeating it would take the whole chain again.
The scheduler normally places the chain behind what clobbers its flags, but
cannot where a link reads memory a store in between may change:

```
subq  (%rdx), %rdi
sbbq  8(%rdx), %rsi
setae %dl
movq  %r8, (%rcx)
shrq  $32, %r9
cmpb  $1, %dl
setb  (%rax)
```

The first `sub` or `add` of a chain can be repeated, or be replaced by a
comparison. Where it reads memory, its load is split off first
(`_UNFOLD_ARITHMETIC`), so that nothing is loaded twice.

The last link's readers test one condition pair too: a comparison of wide
integers for two conditions goes limb by limb, without a chain.

## Flags live into an exit block

The scheduler keeps the flags of a comparison live into a block whose only
predecessor defines them, where nothing in between writes flags
(doc/scheduling.md, "Flags across an edge"). The exit of a compare and
branch reads them there instead of repeating the comparison:

```
cmpb  %al, (%rdx,%r10)
je    .LBB2_2
seta  %al            # the flags of the cmpb above
```

The passes after scheduling keep these lifetimes intact:

- **Allocation.** EFLAGS is an ordinary fixed register to the allocator. A
  block with one predecessor starts from its predecessor's assignment, so the
  edge needs no transfer, and the allocator gives the value a block argument
  in EFLAGS that the edge feeds. What it inserts, also in front of the
  predecessor's branch for its other edge, are copies, exchanges, spills and
  reloads, none of which writes flags; constants it rematerializes become
  `mov $imm`, never the `xor` that `MOV32r0` emits. `--check-regalloc`
  follows the value like any other, and the MIR verifier's register lifetime
  check, after allocation, sees a write of EFLAGS anywhere along it.
- **Edge moves.** `hoist_edge_moves()` puts a move in front of a branch only
  if it writes no register the branch reads, EFLAGS included.
- **Shrink-wrapping.** A frame set up at the top of a block flags live into,
  or torn down in front of a jump to one, moves the stack pointer with `lea`
  instead of `sub` or `add`, as LLVM's `emitSPUpdate` does where EFLAGS is
  live (`flags_live_into()` in `x86/frame.py`). Late combine turns the `lea`
  of one slot into a `push` or `pop`, as it does with `sub` and `add`.
- **Late rewrites.** SETCC widening puts its `xor` in front of a flags
  definition in the same block. False-dependency breaking puts its GPR `xor`
  only in front of `popcnt`, `lzcnt` and `tzcnt`, which write flags
  themselves; its `xorps` leaves them alone. Late combine asks a
  liveness query that follows flags into successors before it writes them.
- **Tail duplication and layout.** A block is copied only into predecessors
  that end in a jump, where the copy follows the definition with nothing in
  between, and layout forwards only empty blocks.

`test/x86/schedule/flags_across_edge.mi` covers which lifetimes the
scheduler keeps; `test/x86/conditions/flags_across_edge.ll`, its runtime
checker and assembly capture cover byte and word orders, a write in between,
and frames set up in the exit and elsewhere.

## Surviving comparisons across an edge

The scheduler rematerializes the other cross-block flags so allocation need
not spill EFLAGS. After allocation and late SETCC fixup, `reuse_surviving_comparisons()`
in `x86/flags.py` removes a repeated register CMP/TEST of any width when its
exact flags still survive. A bounded backward walk follows only unique predecessors and
stops at joins, cycles, EFLAGS block arguments and any flags definition or
clobber. This covers a search loop's CMP/JB followed by CMP/JNE on its exit.

Both comparisons must have the same opcode, immediate, SSA inputs and operand
views. Equal physical registers alone do not establish equal values. Memory
comparisons and floating-point comparisons stay outside this rewrite: memory
may have changed, and floating-point comparisons can have environment effects.
No operation moves and no condition changes; all consumers use the surviving
definition. The rewrite runs before late combining builds its liveness cache,
so later arithmetic rewrites respect the extended flags lifetime on the exit
path. Other successors need not preserve those flags.

`test/x86/conditions/surviving_flags.mi` covers reuse and rejection boundaries;
the assembly capture and LLVM runtime checker exercise signed and unsigned
searches, equality on exit, boundary values and volatile loads.

## Widening condition results

Selection initially represents a widened boolean as `SETCCr` followed by
`MOVZX32rr8`. `x86/setcc.py` replaces this with `MOV32r0` before the local
flags definition and `SETCC32r` afterward, at two points.

`widen_setcc()` runs after scheduling and before allocation, as LLVM's
`X86FixupSetCC` does: it puts the zero right in front of the flags
producer, where EFLAGS is dead because flag lifetimes do not overlap after
scheduling, and allocation then finds a register free across the
comparison. Earlier, placement's CSE and hoisting would share the zeros,
and every tied `SETCC32r` would need a copy; the scheduler, for its part,
could put the zero between a comparison it cannot recompute and its user.
It leaves a pair whose producer reads or writes a fixed register other
than EFLAGS (`mul`, `div`), or whose result goes to a fixed register (a
return value): there the compared value and the result usually share a
register, so the zero would land elsewhere and need a copy. It also leaves
a result read in another block: allocation tends to pick its register for
the users there rather than for the zero. Since the allocator recomputes a
zero rather than copying it (doc/regalloc.md), such a mismatch costs a
`movl $0` instead of a `mov`, but taking these pairs still gains nothing.

`fixup_setcc()`, called at the start of late combining, rewrites the pairs
left after allocation where a register turns out free.
The zero emits `xor reg32, reg32`; the tied pseudo reads that zero, consumes
the comparison flags, defines a full zero-extended result, and emits a write
to the destination's low byte. Stores and other users can read the full result
directly. The zero's dead EFLAGS result is still modeled and verified.

The late rewrite requires a single byte-result use, a flags definition in the same
block, and a producer that does not read EFLAGS. In particular, inserting a
zero immediately before ADC/SBB would destroy their carry input. It first
tries the already allocated destination, rejecting any intervening read,
write or clobber of that register. If that register is unavailable, a result
whose uses are local and untied may move to a spare register. That register
must satisfy every use's constraint, remain untouched throughout the region,
and be dead after its last use. Register liveness includes outgoing edges.
Reserved registers and the frame pointer are never borrowed. Otherwise the
original SETCC/MOVZX pair remains, without introducing spills or edge copies.
Renaming also declines a coalesced whole-register copy that late combining
would remove, since changing its source register would retain an extra move.

The extension may also lie in the block after the SETCC's, when that block
has no other predecessor and the extension reads the low byte of the
register the SETCC wrote. Placement sinks the extension of a condition only
a back edge reads into that edge's block: a loop that steps a pointer back
by a comparison, as libpng's expansion of 1-bit rows does. The SETCC alone
then writes the low byte of a register whose previous value, often the
loop's last load, it has to wait for, and that chains every iteration to the
one before. The zero goes in front of the flags definition into the
extension's register, which nothing from the flags definition to the end of
the block, the successor's arguments, or its operations before the
extension may touch. No renaming is tried there.

LLVM's `X86FixupSetCC.cpp` performs a related rewrite before allocation using
`INSERT_SUBREG` into a zeroed x.gr32 value. It also requires a local flags
definition that does not read EFLAGS, and avoids an extra register-class copy;
it finds the extension through the use list, in any block. Our late version uses actual register availability and has a narrower local
renaming scope. LLVM's APX zero-upper form is not enabled here.
`SETCC_CARRY` is a separate LLVM operation producing zero or all ones from CF,
usually for signed-extension or mask idioms; it is not a zero-extension of a
zero-or-one boolean.

This runs after scheduling and allocation, so no later scheduler can move
the zero into the live comparison-flags interval. The false-dependency pass
handles scalar SSE partial updates only; it does not insert another zero
around SETCC32r. The tied input represents a real dependence on zeroed upper
bits, not an unmodeled partial-register hazard.

## Condition codes

A `CCODE` is the four-bit condition of `jcc`, `setcc` and `cmovcc`; the low
bit negates. Every flag user carries one in a `cond` property.

Two operations change a condition, and they are easy to confuse:

- **Negation** (`negate_ccode()`, the low bit toggled) is the opposite
  outcome on the same flags: `jb` becomes `jae`. It is exact for any flags,
  whatever set them. The emitter negates a branch whose taken target comes
  next; commuting a `cmov`'s inputs negates its condition.
- **Inversion** (`CCODE_INVERTED`, `invert_ccode()`) is the same outcome for
  the comparison with its operands swapped: `a < b` is `b > a`. It depends
  on what set the flags. After an integer `cmp`, `below` inverts to `above`;
  the sign, overflow and parity flags have no counterpart. CSE inverts the
  users of a comparison it merges with one of swapped operands
  (`invert_ccode_uses()`), and only when `can_invert_ccode_uses()` agrees.

## Floating-point comparisons

`ucomiss` and `ucomisd` set three flags:

| a ? b | ZF | PF | CF |
|---|---|---|---|
| greater | 0 | 0 | 0 |
| less | 0 | 0 | 1 |
| equal | 1 | 0 | 0 |
| unordered | 1 | 1 | 1 |

The integer names fit only half-way. `below` (CF=1) after `ucomis` is "less
or unordered", `above` (CF=0 and ZF=0) "ordered greater". Inverting `above`
with the integer table would give `below`, which lets an unordered pair
through that `above` kept out. So the backend follows libfirm
(`x86_condition_code_t` in `ir/be/ia32/x86_node.h`): conditions on the
flags of `ucomis` are codes of their own, marked `FLOAT` (0x10), which keep
the low four bits of the hardware condition and invert among themselves.

| relation | code | test |
|---|---|---|
| ordered greater | `FLOAT_ABOVE` | `a` |
| ordered greater or equal | `FLOAT_ABOVE_EQUAL` | `ae` |
| unordered or less | `FLOAT_UNORDERED_BELOW` | `b` |
| unordered, less or equal | `FLOAT_UNORDERED_BELOW_EQUAL` | `be` |
| unordered or equal | `FLOAT_UNORDERED_EQUAL` | `e` |
| ordered, not equal | `FLOAT_ORDERED_NOT_EQUAL` | `ne` |
| unordered | `FLOAT_UNORDERED` | `p` |
| ordered | `FLOAT_ORDERED` | `np` |
| ordered equal | `FLOAT_EQUAL` | `np` and `e` |
| ordered less | `FLOAT_BELOW` | `np` and `b` |
| ordered, less or equal | `FLOAT_BELOW_EQUAL` | `np` and `be` |
| unordered or not equal | `FLOAT_NOT_EQUAL` | `p` or `ne` |
| unordered, greater or equal | `FLOAT_UNORDERED_ABOVE_EQUAL` | `p` or `ae` |
| unordered or greater | `FLOAT_UNORDERED_ABOVE` | `p` or `a` |

The last six also have to look at the parity flag, which no instruction
tests together with another: they carry `FLOAT_PARITY` (0x20), and
`ccode_needs_parity()` says so. The three without the negation bit need
PF=0 and their other test, the three with it PF=1 or theirs. The fourteen codes are closed under negation
and inversion, so a flag user can be flipped either way whatever it tests.
libfirm's own table reuses the integer codes for four of the relations;
here those four are `FLOAT` codes as well, so that inversion never has to
know what set the flags.

Instruction selection (`_FCMP_CONDITIONS` in `x86/isel/__init__.py`) swaps the
operands of `olt`, `ole`, `ugt` and `uge`, as LLVM does: `a < b` is
`ucomis` of `b, a` tested for ordered greater. Every predicate but `oeq` and
`une` is then a single test.

## Two tests

A condition that needs the parity flag becomes two instructions, where its
user is expanded:

- A **branch** stays one `JCC_1` in the MIR, since a terminator names its
  edges once, and the emitter (`_emit_conditional()`) writes two jumps, as
  libfirm's `emit_ia32_Jcc` does. Test the ordinary comparison before parity
  so a decisive ordered comparison skips the second jump. For an "or"
  condition both go to the taken target: `jne T; jp T`. For an "and" one,
  a failed comparison goes to the other target, then ordered operands take
  the branch: `jne F; jnp T`. Where `F` comes next and may have no label,
  this is `jne 1f; jnp T; 1:`. Thus a nonzero diagonal in a row guard skips
  the parity test while NaNs still follow the predicate's unordered result.
- A **byte** (`_setcc()`) is two `setcc` combined with `and` or `or`,
  selected as such, so that register allocation sees the second register.
- A **`select`** (`_isel_select()`) is two `cmov`: the first on the other
  flags, the second on `p`, moving in the false value for an "and"
  condition and the true one for an "or" condition. libfirm does not
  if-convert floating-point comparisons at all.

Since only a branch takes a two-test condition as it is,
`can_invert_ccode_uses()` refuses an inversion that would give one to a
`setcc` or `cmov`: `ucomis` with swapped operands would turn their single
test of an ordered greater into ordered less, which needs two.

## What is left

- CSE shares flags between `cmp` and `sub` only. Two `ucomis` of swapped
  operands could share theirs now that every user can be inverted.
- `ucomis` does not take its second operand from memory; llc folds the load
  (`ucomisd (%rsi,%r9,8), %xmm1` in heapsort).
- The byte of `oeq` zero-extends both `setcc` results before combining
  them; llc combines the bytes and extends once.
- Block layout (`scheduler/block_layout.py`) and `X86CostModel` count a
  branch as one instruction, less its fall-through; the `jp` in front of a
  two-test branch is in neither (TODO.md, "Comparisons: what is left").
