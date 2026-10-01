# x86 flags and condition codes

How the x86 backend names what it tests in EFLAGS: the condition codes
(`CCODE` in `x86/operands.py`), the two ways of turning one into another,
and the floating-point conditions, some of which no single instruction can
test. Where flags come from is in `doc/x86_isel.md` (comparisons, flag
reuse), how comparisons share them in `doc/x86_cse.md`, and how their
lifetimes are kept apart in `doc/scheduling.md`.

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
  libfirm's `emit_ia32_Jcc` does. For an "or" condition both go to the
  taken target: `jp T; jne T`. For an "and" one, an unordered pair goes to
  the other target: `jp F; je T`, and where `F` comes next and may have no
  label, `jp 1f; je T; 1:`.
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
