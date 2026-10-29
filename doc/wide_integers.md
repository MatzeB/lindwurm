# Wide integer legalization

`isel/wide_integers.py:lower_wide_integers()` runs after target expression
expansion and generic rewriting, before select lowering and ABI planning.
In particular, GEP preparation must first truncate wide indices to the pointer
index width, while constant wide indices still retain their constant payloads.
It expands every computation on an integer wider than 64 bits, up to
`MAX_WIDE_BITS` (4096), into i64 *limbs*. The pass leaves scalar type and
operation legalization to choose each limb's carrier and instruction width.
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
and expands its incoming edge values in the same order. Extractions of joins
fold after rewriting all producers, so the unscheduled order need not put a
producer before its consumer. Extracting limbs from an ABI or block boundary
masks the bits above the width: incoming upper bits are unspecified.

Nothing simplifies the limbs after the pass, so it folds as it emits: an
operation with a zero or all-ones constant limb, which the bits above a width
and extensions make common, becomes its other operand or the constant, and
limb constants left unused are removed.

## Computations

- Bitwise operations, selects and freezes operate on each limb. Constants
  split by their bit patterns. Undef and poison may choose zero limbs.
- Addition and subtraction run a carry chain: each limb's carry or borrow
  comes from an unsigned comparison of its operands and, past the first, of
  adding the incoming carry; the carry is added to the next limb. The limbs
  above the width compute nothing the result keeps.
- Multiplication computes, for two limbs, the low product and its unsigned
  high half (`g.umul_high`), then adds the low halves of the two cross
  products to the high result. The high-by-high product falls outside the
  result. Wider multiplication is rejected (Remaining work).
- Equality xors the limbs and ors the differences together, in a chain,
  then compares that with zero once, as LLVM does for every expanded width;
  the halves give LLVM a tree of the same operations. Two limbs used to
  compare each and combine the results, which took more instructions.
- Ordered comparisons decide from the top limb down: a limb decides unless
  it is equal to the other side's, the lowest with the predicate's own
  equality, and only the top limb compares signed. Limbs above the one with
  the top bit decide nothing and are left out.
- Shifts by a constant move whole limbs and take the bits the rest of the
  count carries over from the neighboring limb, as LLVM's
  `ExpandShiftByConstant`; an arithmetic shift brings in copies of the sign.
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

## Vector bitcasts

`lower_wide_integer_bitcasts()` runs before vector legalization. It bridges
i128 and a fixed vector of the same size through `<2 x i64>`: integer words
become the two lanes, or lane extraction supplies the words of a join. Lane
zero carries the low word on little-endian targets. The remaining bitcast
between vectors can keep its packed representation even when lane counts
differ; it must not be checked as a lane-wise conversion to narrower chunks.

A bitcast between a wider integer and a vector never reaches this pass:
vector legalization scalarizes it into extensions, constant shifts and ors
of the lanes, or the reverse, and the constant shifts become moves of limbs.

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
alignment, the original integer type's ABI alignment applies. State passes
serially through every piece before reaching the original users, including
unused volatile loads. Atomic accesses remain explicitly rejected rather than
becoming independently atomic pieces.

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
- multiplication of more than two limbs, division and remainder, which
  `lower_x86_mir` turns into runtime calls for i128 only, and every other
  operation without an expansion above.

## Remaining work

The x86 expression expansion pass lowers i128 division/remainder and
conversions to and from float/double to compiler runtime calls before this
pass. Their logical i128 arguments and results use the ordinary pair ABI;
see [x86 runtime lowering](x86_isel.md#wide-integers).

Ranked by how likely code needs them; TODO.md item 3 tracks them:

1. Multiplication of more than two limbs: schoolbook below a limit, a
   runtime routine above it, as LLVM's `ExpandIntRes_MUL` and libcalls.
2. Wide switches, which `lower_x86_switches` rejects before this pass runs.
3. Division and remainder beyond i128, which LLVM expands into a loop
   (`ExpandLargeDivRem`); runtime helpers for i65..i127.
4. Bit counts, byte swaps and bit reversal, funnel shifts and rotates,
   overflow and saturating intrinsics on wide integers.
5. The packed-vector form of wide equality, explicit carry operations for the
   carry chains, and a shared full-product node for multiplication.
6. Conversions involving floating-point formats other than float/double;
   aggregate members containing wide integers need recursive boundary
   flattening. Target ABI details are in
   [the x86 selection document](x86_isel.md#wide-integers).
