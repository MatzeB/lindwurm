# Wide integer legalization

`isel/wide_integers.py:lower_wide_integers()` runs after target expression
expansion and generic rewriting, before select lowering and ABI planning.
In particular, GEP preparation must first truncate wide indices to the pointer
index width, while constant wide indices still retain their constant payloads.
It expands every computation on an integer wider than 64 bits, up to
`MAX_WIDE_BITS` (4096), into i64 *limbs*. The pass leaves scalar type and
operation legalization to choose each limb's carrier and instruction width.
It builds limb and carry results with generic MIR types. The original LLVM
types still determine the expansion widths and memory layout.
Target selection must support the explicit limbs that remain at control-flow
and call boundaries.

## Limbs, as LLVM's LegalizeTypes

LLVM legalizes an integer type wider than its registers in two steps: a
width that is not a power of two is *promoted* to the next one, and a power
of two is *expanded* into halves until they are legal: `i96` becomes `i128`,
two i64; `i256` becomes two `i128`, four i64; `i257` becomes `i512`, eight
i64. The pass follows that scheme. A width of 65 to 128 bits takes two limbs,
of 129 to 256 four, of 257 to 512 eight, low first. The bits above the width,
in the limb with the top bit and in every limb the promotion added, are zero:
they are the promoted value's extension state, kept as a zero extension and
turned into a sign extension where an operation needs one (signed
comparisons, arithmetic right shifts, sign extensions). The two-word scheme
that came before, for i65..i128, was this scheme for two limbs, and its
expansions are unchanged except where noted below.

Expanding by halves gives LLVM the same limbs as a flat list; what the halves
add is the shape of the expansions, which matters only for the variable
shifts (below), where the pass follows it. Elsewhere it works on the flat
list: a carry chain, a comparison chain, one operation per limb.

`g.join_integers` produces a logical wide integer value from its limbs.
`g.extract_integer [indices=(i)] value` takes limb `i`. These are
representation operations, with no machine instruction of their own. Keeping
the logical type at boundaries preserves calling-convention classification
and allows block arguments, including loop backedges, to use the existing
SSA graph. Selection gives each such argument one machine argument per limb
and expands its incoming edge values in the same order (x86). A target
whose selection takes no wide value across an edge sets
`WideIntegerPolicy.limb_arguments` (AArch64): the pass then gives each block
argument it may split, the condition `split_aggregates()` uses for
structs, one argument per limb, whose readers take their join, and each
edge passes the limbs of its value, the bits above the width zero. Extractions of joins
fold after rewriting all producers, so the unscheduled order need not put a
producer before its consumer. Extracting limbs from an ABI or block boundary
masks the bits above the width: incoming upper bits are unspecified.

Nothing simplifies the limbs after the pass, so it folds as it emits: an
operation with a zero or all-ones constant limb, which the bits above a width
and extensions make common, becomes its other operand or the constant. What
it made and nothing reads goes at the end: limb constants, and the joins and
masks of limbs whose readers took the limbs themselves. A load that such a
join still read would have two readers and could not fold into the other.

## Computations

- Bitwise operations, selects and freezes operate on each limb. Constants
  split by their bit patterns. Undef and poison may choose zero limbs.
- Addition and subtraction run a carry chain up to the limb with the top
  bit; the limbs above it would compute nothing the result keeps. By
  default each limb's carry or borrow comes from an unsigned comparison of
  its operands and, past the first, of adding the incoming carry, and the
  carry is added to the next limb. A target that has carry instructions
  says so in its `WideIntegerPolicy` (`carry_operations`), and the chain is
  one carry operation per limb instead (Carry chains, below).
- Multiplication computes, for two limbs, the low product and its unsigned
  high half (`g.umul_high`), then adds the low halves of the two cross
  products to the high result. The high-by-high product falls outside the
  result. A cross product with a zero limb, as of a zero-extended factor,
  folds away, and x86 takes the low product from the `mul` that computes
  the high half, so `zext(a) * zext(b)` is one `mul`. Wider products accumulate
  the low and high partial products in schoolbook rows. The final
  carry and partial products above the result width are discarded. A
  target that selects the signed high half says so (`signed_high`): a
  product of two factors whose high limbs only copy their low limbs'
  signs, as of `sext(a) * sext(b)`, is then the low product and
  `g.smul_high`, AArch64's MUL and SMULH.
- Equality xors the limbs and ors the differences together, in a chain,
  then compares that with zero once, as LLVM does for every expanded width;
  the halves give LLVM a tree of the same operations. Two limbs used to
  compare each and combine the results, which took more instructions.
- The i128 bit intrinsics split into scalar calls before x86's generic
  rewrite stage finishes, so the target's normal i64 lowering applies.
  Leading and trailing zero counts test the high and low limb respectively,
  select its count when nonzero, and otherwise add 64 to the count of the
  other limb. The second count keeps the original zero-is-poison flag.
  Byte swap and bit reverse apply the same operation to each limb and
  exchange the two results.
- Population count, of any width, adds the counts of the limbs.
- Saturating addition and subtraction, of any width, select each limb of the
  bound where the carry chain overflowed. Unsigned ones overflow where the
  chain carries or borrows out, or the sum sets a bit above the width in its
  last limb; signed ones by the signs of the operands and the result. Where a
  signed one overflowed, its sign is the wrong one, and gives the bound. The
  expansion uses the target's carry operations, so a target opts in by
  registering it.
- Funnel shifts by a constant, of any width, are two shifts and an `or`. By a
  variable count they follow LegalizeTypes: with both inputs side by side, the
  bits of the count from 64 up choose the run of limbs the result comes from,
  halving what is left for each, and every pair of neighboring limbs takes an
  i64 funnel shift by the count's low six bits. A width between powers of two
  moves its second input to the top of the promoted width first. The count
  modulo such a width comes from the limbs' remainders, each times its power
  of 2^64 modulo the width, in i64 arithmetic; LLVM calls `__umodti3`, and has
  no expansion above 128 bits (`count_in_width()` in `isel/expand.py`).
- Integer min/max intrinsics reach the pass as the comparison and select
  they expand to before it (`expand_minmax()` in `isel/expand.py`), so
  they take any width.
- Ordered comparisons decide from the top limb down: a limb decides unless
  it is equal to the other side's, the lowest with the predicate's own
  equality, and only the top limb compares signed. Limbs above the one with
  the top bit decide nothing and are left out. A target with carry
  operations gets `g.wide_compare` instead, LLVM's `SETCCCARRY` chain: the
  low limbs compared, each limb above subtracted with the borrow, and the
  last borrow, or for a signed predicate the sign against the overflow, is
  the result. `a > b` is `b < a` and `a <= b` is `b >= a`, so the operation
  takes ULT, UGE, SLT and SGE alone. An operand composed of words, `zext hi
  << 64 | zext lo` as jemalloc's eset compares its summaries, is already a
  join of those words here, and the chain reads them directly.
  When a two-limb unsigned comparison only increments a counter in its
  block, a target with carry operations can compare the low limbs, subtract
  the high limbs with the borrow, then feed that borrow to the counter.
  Exchanging the operands changes the comparison's direction. Subtracting
  the borrow and minus one gives the complement of the strict comparison.
- Shifts by a constant move whole limbs and take the bits the rest of the
  count carries over from the neighboring limb, as LLVM's
  `ExpandShiftByConstant`; an arithmetic shift brings in copies of the sign.
  A limb of a right shift leaves the carried bits out where they lie above
  the low bits its readers tell apart (`demanded_low_bits()`): the test of
  one lane of a packed mask, `trunc i1 (lshr i256 %mask, 191)`, is a shift
  of one limb, where the pair would be selected as a double shift.
- Shifts by a variable count expand by halves, as LLVM's
  `ExpandShiftWithUnknownAmountBit`: whether the count reaches the low half
  selects between the halves shifted by the rest of the count, each shift of
  a half expanded the same way, down to single limbs. A shift of n limbs
  takes on the order of n log n operations. Every generated scalar shift
  masks its count below 64. A separate zero-count select suppresses the
  cross-limb contribution at zero; no shift by 64 introduces poison into an
  otherwise defined operation. Counts outside the original width may produce
  any result.
- Integer extension appends limbs of zeros or of the sign; truncation keeps
  the low limbs, or the low limb for a result of at most 64 bits. Pointer
  conversions use the low pointer-sized limb.

Arithmetic flags that can only introduce poison are dropped. The result is
still correct for every defined source execution; flags on an original wide
operation must not be copied onto its limb operations.

## Carry chains

`g.add_carry %a, %b, %c` computes `a + b + c` and `g.sub_borrow %a, %b, %c`
`a - b - c`, of equal-width integers and an i1 carry or borrow `c`; the
second result is the i1 carry or borrow out. They are LLVM's `UADDO_CARRY`
and `USUBO_CARRY`, which LegalizeTypes expands an addition into where the
target has them. The pass emits them on i64 limbs only, and only where the
policy allows, since a target has to select them; others keep the
comparisons, which every target selects. A chain starts with a carry of
constant false. Before it starts, while no carry can come in, a zero limb
of either operand of an addition, or of the subtrahend, leaves the other
operand's limb as it is, which an extension or a constant makes common: `x
+ zext(y)` is one link on the low limbs, then links adding zero, and `x +
2^64` starts the chain at the second limb.

x86 selects a link as `adc` or `sbb`, or `add` or `sub` where the carry in
is the constant false, with a register, memory or 32-bit immediate operand
(`x86/isel/_isel_carry.py`). The carry passes in CF where the next link in
the same block is its only reader, as LLVM's x86 backend does it: the link
reads the EFLAGS the one before defined. Any other carry is a value: `setb`
makes it 0 or 1, and `bt $0` of such a value puts it back into CF for a
link it comes from elsewhere, another block or another reader. The pass
makes no such carries; they keep the operations usable by themselves.

`g.wide_compare` is `cmp` on the low limbs and `sbb` on each above, whose
differences nothing reads, then one condition of the last flags: `b`, `ae`,
`l` or `ge`. A limb of the second operand that a load only the comparison
reads is a memory operand, of `cmp` on either side; an immediate of 32 bits
is one of either instruction. The flags of `sbb` cannot be set again by
repeating it, so x86 reads them directly only where the comparison's one
user is a branch or select in its block; any other user reads a `setcc`
byte, from which flag repair sets them again (`x86/flags.py`).

Clang's scalar x86 add-carry and subtract-borrow intrinsics also lower
to these operations, using i32 or i64. The original aggregate has a
byte carry first and the word second. Extracted fields go directly to
their readers, so converting a carry out to a byte and testing that byte
for nonzero simplifies back to the carry out. A separate byte input
uses an eight-bit add of 255 to set CF for any nonzero value. Selection
materializes the carry when an intervening call or a dependent operand
computation could require clobbering CF.

The walk that decides whether a carry can stay in the flags is shared
(`isel/carry_chain.py`); AArch64 selects links as ADDS, ADCS, SUBS and SBCS
on it (doc/aarch64_isel.md, "Integer intrinsics").

Selection walks back from the next link's other inputs and standing
state, looking for a path to the producer or a call that might have to
run between the links. It budgets 64 local values. On exhaustion it
computes dependency depths once for the source block and retries.
A shallower operation cannot depend on the producer, so the walk skips
its whole input graph, unless it can reach a call. Depth comes from the
operand DAG in definition order. Selection inserts instructions into a
separate function, leaving those depths valid. If the bounded search
still runs out, the carry travels in a register.

A chain of flags that each link reads and defines again constrains the
scheduler: nothing may clobber the flags between two links, and they cannot
be recomputed without the flags they read. The scheduler reaches each chain
from its end, where a link puts the one before right in front of it, and
makes readers of the links' sums wait for the whole chain
([flag chains](scheduling.md#the-algorithm)). Placement keeps the links in
their block: an operation reading EFLAGS is pinned there.

## Vector bitcasts

`lower_wide_integer_bitcasts()` runs before vector legalization. It bridges
a supported power-of-two integer width and a fixed vector of the same size
through one i64 lane per word. Integer words become lanes, or lane
extraction supplies the words of a join. Lane
zero carries the low word on little-endian targets. The remaining bitcast
between vectors can keep its packed representation even when lane counts
differ; it must not be checked as a lane-wise conversion to narrower chunks.

Other widths use the vector legalizer's scalar expansion where supported.

Vector legalization handles unusual lane shapes, including `<1 x i128>` and
`<128 x i1>`, through its existing regrouping and scalarization rules. Floating
lanes are bit patterns, so NaN payloads and signed zeros survive unchanged.
Direct and nested constant-expression bitcasts at this boundary are exposed
by the same preparation. Big-endian layout is rejected explicitly.

## Memory

On little-endian targets, loads and stores access exactly the type's store
size, rounded up to whole bytes, never the promoted width. They access the
whole low eight-byte limbs first, then split the remaining bytes into the
largest power-of-two pieces that fit. For example, i81 uses eight, two and
one bytes; i96 uses eight and four; i257 four eight-byte limbs and one byte.
Allocation padding is never accessed.

Loads zero-extend and assemble the pieces of a partial limb, mask unused bits
in the final byte, and give the limbs the promotion adds zero. Stores shift
and truncate the partial limb for each piece. Each access keeps the original
volatile flag and the alignment justified at its byte offset; absent explicit
alignment, the original integer type's ABI alignment applies. The pieces of
a store, and of a volatile load, pass state serially, in order, before it
reaches the original users, also for an unused volatile load. Those of other
loads read in parallel from the load's input state, as llvm2mir's loads do,
and a state join follows them (with `parallel_loads`, which cg_test's
`--serial-state` turns off): a load can fold into its sole reader, as the
operand of an `adc` or a `xor`, only where no load of another state lies
between them. Atomic accesses remain explicitly rejected rather than
becoming independently atomic pieces: a target that has atomics of two
limbs lowers them before (x86: CMPXCHG16B, x86/isel/atomic_pairs.py).

Clang expands a `memcmp` or `bcmp` of 32 bytes with AVX, and of 64 with
AVX-512, into loads of an i256 or i512 compared for equality, and ClamAV's
`cli_scanpe` and its RTF parser compare overlapping i256 loads xor-ed with
constants (and a zero-extended byte) against zero. These are ordinary limb
computations now. LLVM's x86 backend turns such a comparison into `vpxor`
and `vptest` (`combineVectorSizedSetCCEquality()`), which takes fewer
instructions than the limbs.

## Calls and returns

The pass leaves calls and returns to the target, which passes the limbs as
its calling convention says. On x86-64 that is what llc does with an
integer type that no register holds, since clang lowers `_BitInt` to memory
itself and only such IR reaches the backend: an argument passes as the i64
parts of its store size, not of the promoted width (`i160` three, `i257`
five), each assigned like an i64 argument, so that one may straddle R9 and
the stack, in consecutive eight-byte slots; a result of up to three parts
returns in RAX, RDX and RCX, a wider one through a pointer the caller passes
first and the callee returns in RAX, to a slot of the type's alloc size. The
callee stores whole limbs there, which the alloc size always holds, and the
caller loads them; the bits above the width are masked as at any boundary.
`aggregate_members()` in `x86/calling_convention.py` splits the type, and
selection maps the parts to the limbs (`abi_parts()` in
`x86/isel/_isel_eh.py`), the limbs beyond the store size undefined.
i65..i128 keep LLVM's own rules for two parts.

## Limits

The pass rejects, with a message naming the operation and the width:

- integers wider than `MAX_WIDE_BITS`, 4096 bits or 64 limbs. Bitwise
  operations, memory, extensions and comparisons grow linearly with the
  limbs and variable shifts with n log n, but beyond that a single operation
  would expand into thousands; LLVM allows widths up to 2^23 bits;
- intrinsics with integers of more than two limbs; an invoke whose result
  goes to memory, as for a struct that does;
- division and remainder, which `lower_x86_mir` turns into runtime
  calls for i128 only, and every other operation without an expansion
  above.

## Remaining work

The x86 expression expansion pass lowers i128 division/remainder and
conversions to and from float/double to compiler runtime calls before this
pass. Their logical i128 arguments and results use the ordinary pair ABI;
see [x86 runtime lowering](x86_isel.md#wide-integers).

The remaining cases, ordered by expected use, are also tracked under
[wide integers](../TODO.md#wide-integers).

1. Large products currently use schoolbook expansion. A runtime routine
   could bound code size at the largest widths.
2. Switch selectors through i128 use the existing compare and branch
   plans, with the comparisons lowered in limbs by this pass. Indexed
   plans and selectors wider than i128 remain open.
3. Division and remainder beyond i128, which LLVM expands into a loop
   (`ExpandLargeDivRem`); runtime helpers for i65..i127.
4. Leading and trailing zero counts above i128, byte swaps and bit reversal
   at wide widths other than i128, saturating shifts. Overflow intrinsics
   above i128 or with whole aggregate uses above i64. For directly extracted overflow results at i65 through
   i127, x86 extends both operands to i128. Overflow is either overflow
   of that carrier or a result that fails to round-trip through the
   original width. The same rule uses an i64 carrier for multiplication
   at i33 through i63.
5. The packed-vector form of wide equality. The counter use of a two-limb
   comparison could become a `g.wide_compare` whose flags feed `adc`. The carry
   chains could also skip
   masking the top limbs of their operands, which only reach the bits above
   the width that the result masks.
6. Conversions involving floating-point formats other than float/double;
   aggregate members containing wide integers need recursive boundary
   flattening. Target ABI details are in
   [the x86 selection document](x86_isel.md#wide-integers).
