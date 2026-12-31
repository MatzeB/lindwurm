# Generic MIR simplification

`isel/generic_simplify.py` is an instruction simplifier for generic MIR in
the sense of LLVM's InstructionSimplify: it finds operations whose result is
already available, as a constant or as an existing SSA value, and never
creates new operations. Rewrites that build operations belong to combining
(`isel/generic_rewrite.py`). The rules come from the specifications in
combinespec's `doc/combine/`, which are extracted from InstructionSimplify;
each rule function names the rule families it implements.

## Interface

```python
simplify(ctx, name, operands, result_type, properties, block=None)
    -> Value | Constant | None
```

The simplifier works on an operation that is about to be built, not on a
built one: it takes the operation name, the operands in the order the
operation would take them (state operands included), the MIR type of the
single data result, and the properties the operation would carry. The
result is

- an existing `Value` that the caller uses instead of building the
  operation,
- an LLVM `Constant` of the result's logical type, which the caller
  materializes with `materialize_constant()` (see below), or
- `None`: nothing simplified, build the operation.

`block` is where the operation goes. Rules that use dominating conditions
(`sub.dominating-equality`) need it and do not apply without it.

Places that construct generic operations can therefore ask first and skip
building an operation that would only be replaced again. `simplify_generic_mir()` applies the rules to every operation with
one data result in place until nothing changes; it leaves what became dead
for dead code removal. Its `constants` argument says which constant
results a caller can materialize; an operation that simplifies to another
constant stays. One with two, such as a link of a carry chain
(`g.add_carry`), it leaves alone. An operation may also thread state -- a division
that may trap does -- in which case its state result is replaced by its
state input: a rule only replaces such an operation where its effect may go,
as LLVM may delete a division whose trap would be undefined.

`SimplifyContext` carries what rules need beyond the operation: the data
layout, which constant folding needs for sizes, pointer widths and
endianness; whether the function has `null_pointer_is_valid`
(`null_pointer_is_valid()` reads it from the LLVM function), which a rule
must not assume away; the rule table; once scalar operations are legalized
the `ScalarLegalizationPolicy` that did it; the function, for its
dominator tree, which is computed once on first use (the simplifier never
changes control flow); the LLVM function it came from, for argument
attributes (`nonnull`, `dereferenceable`, `byval`, `range`); the operation
being simplified if it exists, whose position decides whether an
assumption in its block precedes it; and the state of the current query
(recursion budget, block, whether undef may be refined).
`simplify_context()` makes one with `SIMPLIFY_RULES`.

### Which assumptions a comparison looks at

`implied_by_assumption()` tries the assumptions in function order and
returns what the first one implies. A function can hold thousands of them
(Folly's SharedMutexTest initializer has 2210, mostly `icmp ult %len, 16`
from string bounds) and thousands of comparisons, so trying each assumption
for each comparison made the simplification of that function quadratic.
`AssumptionIndex` files each assumption under the values it compares and
gives a comparison only the candidates, still in function order, so the
first that implies something is the same one.

The filing follows what isImpliedCondition can conclude. Two comparisons
imply each other only through compared values that are the same, or that
`_is_true_predicate()` relates through the operands of an `add`, `or`,
`and`, `lshr`, `udiv` or min/max intrinsic that defines one of them. A
premise's comparisons are reached through `and` and its select spelling.
Constants are left out of the keys: `x <u 16` and `y <u 16` share only the
constant, which tells nothing of `y`. Constants alone can relate both pairs
of compared values only where the premise compares two constants or one of
its compared values is such an operation with a constant operand; those
assumptions are tried for every comparison.

The keys are read from MIR the pass changes. The pass reports each value
it replaces (`assumption_replaced()`), and an assumption whose keys were
read through it is filed again from the current MIR.

## Modules

`isel/generic_simplify.py` holds the rule table, the entry points,
materialization and the function pass. The rules live in `isel/simplify/`,
one module per combinespec specification -- `casts.py`, `add_sub.py`,
`bitops.py`, `bitshifts.py`, `mul_div_mod.py`, `icmp.py`, `select.py`, `phi.py`,
`get_element_pointer.py`, `load.py`, `insert_extract_value.py`,
`integer_builtins.py`, `fp_arithmetic.py`, `fcmp.py`, `vectors.py` -- next
to what
they share: `context.py` (the context, `query()`,
reading operands, flags, constants and PHIs), `binary.py` (folding integer
constants, commuting constants to the right, LLVM's
simplifyAssociativeBinOp, expandCommutativeBinOp, isKnownNegation,
threadBinOpOverSelect, threadBinOpOverPHI and simplifyWithOpsReplaced, which
refines or, for select arms, only makes the folds that do not),
`predicates.py` (comparison
predicate algebra), `constant_range.py` (LLVM's ConstantRange and
computeConstantRange, with range metadata and attributes),
`value_tracking.py` (isKnownNonZero, isKnownNonEqual, underlying objects,
object sizes, isKnownToBeAPowerOfTwo), `poison.py` (impliesPoison,
canCreatePoison, isGuaranteedNotToBePoison for constants and `noundef`
arguments), `conditions.py` (isImpliedCondition,
dominating branch conditions and `llvm.assume`), `floating.py` (APFloat
arithmetic, floating constant folding and matchers, a computeKnownFPClass)
and the shared known-bit queries in `isel/generic_analysis/known_bits.py`.
`calls.py` is the `I_Call` rule: it hands intrinsic
calls to the module of their specification.
Intrinsic calls are `I_Call`s of an `I_Global` function; `intrinsic()`
gives the name without type suffixes and the data arguments. The submodules reach the
table only through the context, so they need not import
`generic_simplify`.

## Constants

Generic MIR spells some constants differently in different phases.
LLVM-to-MIR transfer defines integers as `I_IConst`, floating-point values as
`I_FConst`, `I_UndefValue` and `I_PoisonValue` without a payload, and other
constants as `I_Constant` with an LLVM payload. `legalize_scalar_types` then
gives integers and pointers carrier types (`LegalizedScalarType`), and
`legalize_scalar_operations` rewrites the definitions: null pointers become
`I_IConst`, undef and poison on carriers `ARBITRARY`, and x86 loads floats
other than +0.0 from the constant pool.

Rules do not care: they read operands through `constant_value()`, which
returns an LLVM constant for every one of these forms (`ARBITRARY` reads as
undef, an `I_IConst` of a pointer type as null), and they return LLVM
constants. Only materialization depends on the phase. `materialize_constant()`
defines the constant at the start of the entry block, as LLVM-to-MIR
transfer does (placement moves it later), with the planned result type, so
legalized results get their carrier. Without a legalization policy in the
context that is the transfer's form. With one, the new definition goes
through the policy's rules (`legalize_operation()`), so it takes exactly
the form, including target overrides, that legalization gives every other
constant.

A separate result type that says "create this constant" is not needed: the
LLVM `Constant` already is one, as it can never be confused with an MIR
`Value`. Such a type would be worth it if rules had to describe constants
that LLVM constants cannot, or if allocating LLVM constants on hot paths
turned out to cost too much.

## Rule table

`SIMPLIFY_RULES` maps an `OperationName` to the function simplifying it.
An operation name without an entry is never simplified; dispatch is one
dictionary lookup, so asking costs little for operations without rules.

A rule knows the operand layout of its operation kind and reads operands by
position rather than filtering them: a cast takes its source as operand 0
and no state, so a cast rule reads `operands[0]`, and of a matched inner
cast `operands[0]` too. Helpers such as `matchers.data_inputs()` have to
test every operand for being state and are avoided in rules.

The casts other than bitcast share `_simplify_cast()`, which takes the
operation name; the table holds one small function per cast that passes it.
Flags come from `property_flags()`, which reads them from the operation
being simplified or a matched one through typed property records, or from the
`QueryProperties` of an operation a query asks about.

### Order: constant folding first

A rule tries constant folding before its other patterns. Folding gives the
most precise answer -- a constant is better than any value -- and the other
patterns may otherwise return an operand that is itself a constant where a
fold of the whole operation was possible. When folding fails (an operand is
not a constant, or the fold is not implemented for it), the rule goes on
with the patterns that return existing values.

### Recursive queries and terms

Many rules ask whether a simpler operation that does not exist would
simplify: `(X + Y) - Z` is `X + (Y - Z)` if `Y - Z` simplifies to some V and
`X + V` simplifies too. `query(ctx, name, operands, typ, recurse)` runs the
rule for `name` on operands that are not attached to any operation, without
flags unless it is given `QueryProperties` (flags, a predicate), as LLVM's
simplifyBinOp and simplifyCmpInst do. As in LLVM a public entry point allows
three levels (`RECURSION_LIMIT`); a rule reads what is left from
`ctx.recurse` and passes one less down. Queries keep the context block, as
LLVM keeps its context instruction, except that threading over a PHI asks
with the incoming block. Dominating equality (LLVM's simplifyByDomEq) only
applies with the full budget, at the top level. A query can forbid undef
refinement below it (`use_undef=False`, LLVM's getWithoutUndef), as
distribution does; rules ask `undef(ctx, term)` rather than looking at the
constant themselves.

A query may return a constant, which then becomes an operand of the next
query, so rules see `Term`s: MIR values or LLVM constants. The helpers of
`context.py` take both -- `as_constant()`, `term_type()`, `producer()` for
the operation of a given opcode defining a term, `binary_operands()`,
`not_operand()`, `splat()`, `is_zero()` -- and `same()` compares terms the
way LLVM compares pointers: identical values, or constants with the same
contents, because our constants are not uniqued.

### PHIs and threading

A PHI is a block argument fed by edges (`phi_block()`, `incoming()`); the
arguments of the entry block are the function's and dominate everything.
Arguments supplied by the unwinder or by a second return have placeholder
edge operands. Exclude them in `phi_block()` so that a query about their
readers cannot turn a real comparison into undef.
`thread_over_select()` and `thread_over_phi()` are LLVM's threading of a
binary operation over a select or PHI operand: the operation on every arm or
incoming value is queried, and a common result, or the select itself if
nothing changed, is returned. A PHI can only be threaded over with an
operand that dominates it (`dominates_phi()`, LLVM's valueDominatesPHI).
Constants and function arguments are available on every incoming edge.
Other definitions must strictly dominate the PHI's block. All its arguments
take their inputs simultaneously. If a back edge passes `%a` to `%b`, the
new `%b` holds the previous iteration's `%a`, even when `%a` appears first
in the argument list. The same rule applies when simplifying a PHI after
ignoring poison or undef inputs. An invoke's result needs its normal edge
to dominate, so a PHI that joins it with undef from the landing pad's path
keeps the undef there (`mir/invoke_results.py`).

### Known bits and sign bits

`known_bits()` (`isel/generic_analysis/known_bits.py`) is a small computeKnownBits: constants,
`and`, `or`, `xor`, `add`, `sub` (by LLVM's carry computation), extensions,
truncation, shifts (with an unknown amount, what every possible amount
agrees on), selects and PHIs, to depth 6. `num_sign_bits()` is
ComputeNumSignBits for constants, extensions, truncation, shifts by a
constant, bitwise operations, selects and PHIs, and otherwise what the
known bits show. PHI inputs receive the last query level; another PHI consumes
that level rather than resetting it, so mutually carried values terminate
conservatively. Both grow as rules need more.

Both look at how a value is computed. `isel/generic_analysis/demanded_bits.py` is the other
direction, which bits a value's users read (a narrow SimplifyDemandedBits),
for rewrites that may change what a value computes as long as its users
cannot tell. InstSimplify never does that, so no rule here asks for it;
the simplifier only shares its `signed_low_bits()`.

### PHIs in progress

`is_known_nonzero()` and `is_known_power_of_two()` ask about every value an
operand may hold, and a PHI has the property if each of its incoming values
has it. Through PHIs that feed each other around a loop, that recursion
would never end; LLVM stops at its depth limit. Here each query carries the
PHIs whose question is in progress on the way to the current value, and
such a PHI counts as having the property. That is sound for these
properties: every value a PHI of the cycle holds came in from outside the
cycle, which the query checks without the assumption, or from an earlier
value of the cycle, which has the property by induction over the execution;
an operation in between keeps it only where its own rule says so for every
value of its operands. A PHI leaves the set when its question is answered,
so a later visit, as from the other operand of an `or` after one was found
possibly zero, asks again rather than assume. For powers of two the set
records `or_zero`: a PHI in question as a power of two counts for a query
that allows zero, not the other way round. This folds more than LLVM
(`test/simplify/simplify.nonzero_phis.ll`). Known bits and sign bits keep
their conservative end (above): assuming a value there would need a
fixpoint.

### Types

A rule sees the logical LLVM type of the result (`logical_type()`: the
`llvm_type` of an `LLVMValueType`, the `source_type` of a
`LegalizedScalarType`) and compares operand types logically. It may return
a value only of that type. `simplify()` additionally rejects a returned
value whose MIR type differs from the planned result type -- after scalar
legalization a different carrier, or a missing register constraint -- so a
replacement always has the root's exact type.

The extension a carrier declares (doc/mir_verify.md, "Extensions") is not
part of that comparison, so `simplify()` asks for it separately: a
replacement has to hold every extension the planned result declares. To the
rules, `and i32 %x, 15` of an `i32<i4>` is `%x`, as no bit of the i4 goes;
the mask is there for the 28 bits above, which a store of the byte reads.
Source widths also decide what a constant means, so legalization gives an
operation's integer operands one width: it extends both operands of a
comparison or neither (`_legalize_compare()`).


## Implemented rules

### casts.md

All of it:

| Family | Rule |
|---|---|
| `cast.constant` | Folds a cast of a constant. A bitcast keeps the bits of an integer, floating-point or fixed vector constant; see below. Other casts fold as LLVM's `ConstantFoldCastInstruction`: poison stays poison; undef becomes zero for `zext`, `sext`, `uitofp` and `sitofp`, whose result is bounded, and stays undef otherwise; a null value (zero, +0.0, null pointer, `zeroinitializer`) becomes the null of the result, except through `addrspacecast`; vectors fold lane by lane. Integer casts wrap and extend; `[us]itofp` round to nearest even; `fpto[us]i` round toward zero and give poison out of range or for infinity and NaN; `fpext`/`fptrunc` convert exactly or round to nearest even, and keep a NaN's payload at its distance from the quiet bit while quieting it. |
| `cast.identity` | `bitcast`, `zext`, `sext`, `trunc X : T to T` is `X`; the equal-width extensions are not LLVM IR, but MIR may build them. |
| `cast.cancel` | `cast2 (cast1 X : T to U) to T` is `X` for the pairs in the table of `_CANCELLING`: bitcast/bitcast, zext or sext/trunc, fpext/fptrunc, addrspacecast/addrspacecast, ptrtoint/inttoptr if the integer is at least as wide as the pointer, inttoptr/ptrtoint if the pointer is at least as wide as the integer, inttoptr/ptrtoaddr if its address (index) width is. |
| `ext.trunc.nowrap` | `zext (trunc nuw X)` and `sext (trunc nsw X)` back to X's type are `X`. |
| `ext.trunc.known` | The same without the flag when known bits show it would hold: X's bits above the narrow width known zero for `zext`, more sign bits than the width loses for `sext`. Beyond InstSimplify: LLVM's DAG removes the mask such a `zext` becomes through known bits (strength reduction's `zext (trunc (lshr X, 3))`). |
| `ptrtoaddr.ptradd.roundtrip` | `ptrtoaddr (ptradd P, (sub X, (ptrtoint or ptrtoaddr P)))` to the index type is `X`; the ptradd is an `I_PtrAdd` or a GEP over `i8` with one index. |
| `addrspacecast.nonnull.null` | `addrspacecast nonnull` of null in address space 0 is poison, unless the function has `null_pointer_is_valid`. |

A bitcast lays vector lanes out like memory: lane 0 is lowest on little
endian and highest on big endian, including `i1` lanes. A zero vector
result is `zeroinitializer`. Undefined lanes fold as in LLVM's constant
folder: lane by lane where result lanes have the same width or are
narrower; where lanes merge, all poison gives poison, all undefined undef,
and otherwise undefined lanes read as zero, as they do for a scalar result.

Not folded: pointer constants other than null, constant expressions, byte
types, `ppc_fp128`, scalable vectors, and bitcast vectors with undefined
lanes whose widths do not divide each other. Unlike LLVM, a constant cast
never becomes a constant expression -- LLVM folds `addrspacecast` of null
to `addrspacecast (ptr null to ptr addrspace(1))` -- because x86 selection
does not take constant expressions in code.

### add_sub.md

All of it, in the order of LLVM 23's simplifyAddInst and simplifySubInst:

| Family | Rule |
|---|---|
| `add_sub.constant` | Folds `add` and `sub` of integer constants lane by lane; poison propagates, undef gives undef (`binary.fold_int_binary()`). |
| `add_sub.basic` | Poison or undef operand, `X + 0`, `X - 0`, `X - X`. A constant `add` operand is commuted to the right first. |
| `add.negation` | `X + (0 - X)` and `(A - B) + (B - A)` are 0. |
| `add.cancel` | `X + (Y - X)` is Y, in either operand order. |
| `add.complement` | `X + ~X` is all ones. |
| `add.signmask` | `add nsw/nuw (xor X, SignMask), SignMask` is X. |
| `add.nuw-ones` | `add nuw X, AllOne` is all ones. |
| `sub.negation` | `sub nuw 0, X` is 0; `0 - X` is X if only its sign bit may be set, 0 with `nsw`. |
| `add_sub.boolean` | An `i1` `add` or `sub` is what the XOR of its operands simplifies to. |
| `add.reassociate` | LLVM's simplifyAssociativeBinOp (`binary.simplify_associative()`). |
| `sub.reassociate` | `(X + Y) - Z`, `X - (Y + Z)` and `Z - (X - Y)` regrouped if both queries simplify. |
| `sub.trunc` | `trunc X - trunc Y` is the truncation of `X - Y` if both simplify. |
| `sub.pointer-difference` | `ptrtoint P0 - ptrtoint P1` (or `ptrtoaddr`) of pointers at constant offsets from one base is the difference of the offsets. The offsets are stripped through GEPs with constant (or splat) indices, also of pointer vectors, ptradds and pointer casts. |
| `sub.dominating-equality` | `X - Y` is 0 in a block whose only predecessor branches there on `X == Y` (or away on `X != Y`). |
| `sub.masked-xor` | `sub nuw C, (xor X, C)` is X for a low-bit mask C. |

### bitshifts.md

All of it, in the order of LLVM 23's simplifyShift, simplifyRightShift and
the three shift entry points:

| Family | Rule |
|---|---|
| `shift.constant` | Lane by lane; an amount of at least the width or undef gives poison, an undef value 0. |
| `shift.basic` | A poison value, a zero value, a zero amount. |
| `shift.sext-bool` | Shifting by a sign-extended `i1` is shifting by 0. |
| `shift.poison-amount` | LLVM's isPoisonShift: an undefined amount, one of at least the width, or a vector of such lanes. |
| `shift.select-thread`, `shift.phi-thread` | Threading over a select or PHI operand. |
| `shift.known-amount` | An amount known to be at least the width gives poison; one whose valid bits are all known zero gives the value. |
| `shl.nsw-poison` | `shl nsw` whose known result bits conflict with the value's known sign. |
| `shift.undef-value` | `undef` shifted is 0, or undef with nowrap or exact flags. |
| `shift.right-self` | `X >> X` is 0. |
| `shift.exact-odd` | An exact right shift of a value with its low bit set is the value. |
| `shift.reverse` | `(X >> A) << A` with an exact inner shift, `(shl nuw X, A) >>u A`, `(shl nsw X, A) >>s A`. |
| `shl.nuw-negative` | `shl nuw C, A` of a negative constant is C. |
| `shl.maximum-nowrap` | `shl nuw nsw X, W - 1` is 0. |
| `lshr.extract-field` | `((shl nuw X, C) \| Y) >> C` is X if Y fits in C bits. |
| `ashr.allones` | `-1 >>s A` and `(-1 << A) >>s A` are all ones. |
| `ashr.signbits` | An arithmetic shift of a value that is all sign bits is the value. |

### bitops.md

All of it (the floating comparison families with fcmp.md), in the order
of LLVM 23's simplifyAndInst,
simplifyOrInst and simplifyXorInst: constant folding, the basic identities,
the logic tables, power-of-two masks (isKnownToBeAPowerOfTwo), shifted
masks, field extraction, rotated ones, funnel shifts, masked adds,
add/sub complements, the multiplication overflow check, equality
substitution (simplifyWithOpReplaced, without undef refinement), pairs of
comparisons (simplifyAndOrOfCmps: unsigned range checks, constant regions,
ctpop, add bounds, through equal casts only constant results),
reassociation, distribution, select absorption, threading, Boolean
implication and dominating equality.

### select.md

All of it, in the order of LLVM 23's simplifySelectInst: constant folding
(lane by lane for vector conditions), constant and undef conditions, the
Boolean and logical and/or tables, identical arms, poison and undef arms,
partially defined vector constants, min/max (also through select-style
shuffles), limits, bit tests (decomposeBitTest: masks, sign checks,
power-of-two bounds, truncations), funnel, rotate and abs guards,
equivalence substitution (refining for the true arm, non-refining for the
false one, also through or/and equality with zero/all ones, and for
pointers only where canReplacePointersIfEqual allows), the floating-point
equivalences and `nsz`, dominating conditions and identical loop PHIs.
Two equivalence examples need constant folding of intrinsic calls
(integer_builtins.md) and one the GEP rules (get_element_pointer.md).

### phi.md

All of it, after LLVM 23's simplifyPHINode: `simplify_phi()` takes a PHI,
a data argument of a block with predecessors (not the exit block, whose
arguments are the function's results, nor a landing pad), and finds the
common incoming value ignoring the PHI itself, poison and undef; with
poison or undef inputs it must dominate the PHI, and with undef not be
poison (isGuaranteedNotToBePoison: also `freeze` and operations that
cannot create poison of such operands). `simplify_generic_mir()` replaces
a simplified PHI and removes it with its edge operands.

### get_element_pointer.md

All of it, after LLVM 23's simplifyGEPInst, for `I_GetElementPtr` and
`I_PtrAdd` (a GEP over `i8`): no or zero indices, poison and undef,
zero-size elements, pointer differences, cancelled base addresses and
constant folding. Constant results may be constant expressions, as LLVM's:
`inttoptr (C)` for offsets from null or integers and a byte GEP of a
global with the flags its range allows; x86 selection takes both. Unlike
LLVM, the scaled pointer-difference folds (`ashr` and `sdiv` by the element
size) require the byte difference to be a multiple of the size, which
get_element_pointer.md records LLVM as not checking: it must be the offset
of a byte GEP of the base whose known bits or few possible values show it.
The cancelled base-address folds keep LLVM's behaviour, whose provenance
Alive2 disputes as it does for the pointer round trip of casts.md.

### load.md

All of it, after LLVM 23's simplifyLoadInst: non-volatile loads (atomic
ones too, as LLVM) from a constant global with a definitive initializer,
through a constant pointer (ConstantFoldLoadFromConstPtr), a uniform
initializer whatever the offset, or a constant offset stripped through
GEPs, ptradds and the invariant-group intrinsics. The initializer is read
as LLVM's ConstantFoldLoadFromConst does: an element of the loaded type
exactly at the offset, poison out of bounds, a uniform value, or its bytes
in the layout's byte order, with undefined and zero bytes reading as zero
and other types loaded as integers and bitcast. A load threads state; its
state result becomes its state input.

### insert_extract_value.md

All of it, after LLVM 23's simplifyInsertValueInst and
simplifyExtractValueInst: constant folding of struct and array constants
(fields of zero, undef and poison aggregates are such values; results take
LLVM's uniqued forms), inserting poison, or undef into what is not poison,
inserting an extracted field back, extracting through chains of insertions
of other fields, and the multiply-by-one overflow tuple.

### mul_div_mod.md

All of it, after LLVM 23's simplifyMulInst, simplifyDiv, simplifyRem,
simplifyDivRem and isDivZero: constant folding (a zero or undefined divisor
and signed overflow give poison), `mul.basic`, `mul.exact-div`,
`mul.boolean` (an `i1` multiplication is AND), reassociation and
distribution over `add`, the division and remainder identities, unit and
known-zero divisors, cancelled multiplications, small dividends (comparisons
asked of the `icmp` rules, LLVM's isICmpTrue), exact divisions, remainders
of shifted and multiplied values, the signed negation patterns, dominating
equality and threading. A signed remainder by -1 also folds to zero, so
its users can simplify before selection. The unsigned all-ones divisor
is a unit only at width one. `mul.negation` is a proposal LLVM does not
implement; its examples are marked missing.

### integer_builtins.md

All of it, after LLVM 23's simplifyCall for the integer intrinsics, as the
`I_Call` rule; calls of other functions are left alone. Constant folding
comes first (ConstantFoldCall): bit counts, byte and bit reversal, `abs`,
min/max, saturating arithmetic, `pdep`/`pext`, funnel shifts, `smul.fix`,
three-way comparisons and the overflow tuples, lane by lane for fixed
vectors. Undef lanes do not fold; a zero `ctlz`/`cttz` or the minimum of
`abs` with the poison flag set give poison lanes. Struct results take the
uniqued forms of insert_extract_value.md. Then a poison argument of an
intrinsic LLVM marks as propagating poison gives poison -- `pdep` is not
one, so a zero mask still gives zero. Then simplifyUnaryIntrinsic (inverse
pairs, `ctpop` of a power of two or of a value of at most the lowest bit),
simplifyBinaryIntrinsic (nested `abs`, `cttz` of `1 << x`, `ctlz` of
shifts of a negative constant, min/max saturation points, nested
constants, shared operands and known order -- asked of the `icmp` rules
without undef -- the three-way comparisons, overflow tuples of undef or
equal operands, saturating identities, the `pdep`/`pext` identities) and
the funnel-shift and fixed-point cases of simplifyIntrinsic.

`can_create_poison()` knows the intrinsics that are defined on every input
that is not poison, and those whose poison argument (`ctlz`, `cttz`,
`abs`) is clear. Without `consider_flags` that argument is left out, as
LLVM's simplifyWithOpsReplaced does for intrinsics: `x == -1 ? 1 :
abs(x, true)` is `abs(x, true)`.

### fp_arithmetic.md

All of it, after LLVM 23's simplifyFNegInst, simplifyFAddInst,
simplifyFSubInst, simplifyFMulInst, simplifyFDivInst and simplifyFRemInst,
their simplifyFPOp, and the `fma`, `fmuladd` and constrained cases of
simplifyIntrinsic. `floating.py` computes as APFloat does, on exact
rationals rounded to nearest even by `llvm_ir.float_format`: the first NaN
operand quieted, a canonical positive NaN for invalid operations, a
negative zero sum only of two negative zeros, `frem` truncating the
quotient. The constant folder's lane rules come first: identities (`-0.0`
for `fadd`, `1.0` for `fmul`, and on the right `+0.0` for `fsub`, `1.0`
for `fdiv`) return the other operand even if undef, then poison, then undef
with a defined operand is a NaN. The constant matchers skip poison lanes
and reject undef lanes; `m_FPOne` wants a fully specified splat.

An `FPEnvironment` holds the rounding and exception behaviour: the default
for instructions, the metadata strings of a constrained call. Outside the
default environment only simplifyFPOp and, where SNaNs may be ignored, the
zero identities of `fadd` and `fsub` apply. A replaced constrained call
with strict exceptions stays for its effects (`calls.keeps_operation()`);
only its result is replaced.

`fp_class()` is computeKnownFPClass for what the rules ask -- whether a
value may be NaN, infinite or a negative zero, and its sign bit -- from
constants, `fneg`, `fabs`, integer conversions (finite where the integer
range fits the exponent range), `fpext`, `select` and the `nnan`/`ninf`
flags of the operation and of the query.

### fcmp.md

All of it, after LLVM 23's simplifyFCmpInst, as `I_FCmp` rule: constant
folding (an undef lane is a NaN, poison stays), the trivial predicates,
poison, undef, self comparisons, ord/uno of operands known never or always
NaN, dominating conditions, class tests against a scalar or splat constant,
NaN, negative and zero bounds, numeric min/max against a bound, and
threading over selects and PHIs -- `icmp.thread_over_select()` and
`thread_over_phi()` take the comparison opcode. Floating predicates use
LLVM's encoding as sets of the outcomes equal, greater, less and unordered
(`predicates.FP_MASK`); inverting is the complement and implication between
comparisons of the same operands is inclusion (isImpliedCondFCmps, without
its constant ranges).

`floating.fp_class()` tracks LLVM's ten FP classes (KnownFPClass), from
constants, `nofpclass` arguments, `fneg`, `fabs`, `copysign`, integer
conversions, `fpext`, `select` and the nnan/ninf flags. A class test is
fcmpToClassTest without looking through `fabs`, as InstSimplify calls it,
for comparisons with zero, an infinity or NaN in the IEEE denormal mode.

The floating comparisons of bitops.md are `fcmp.and_or_of_fcmps()`,
simplifyAndOrOfFCmps: the NaN tests against +0.0 (also of `fabs`), and the
constant regions. LLVM's exact regions (makeExactFCmpRegion, which has none
for `one`/`une` of a number) are compared at the points where comparisons
with the two constants can differ: the constants, their neighbouring
encodings, the infinities and NaN.

### vectors.md

All of it, after LLVM 23's simplifyInsertElementInst,
simplifyExtractElementInst and simplifyShuffleVectorInst with their
constant folding, getSplatValue, isSplatValue, findScalarElement and
foldIdentityShuffles, and the vector intrinsic cases of simplifyIntrinsic
(reverse, vp.reverse, subvector extract and insert, splice, interleave,
active lane masks, which `calls.py` hands to `vectors.simplify_vector_call()`).
A shuffle mask is the constant third operand; poison and undef lanes are
-1. A scalable vector's `num_elements` is its minimum lane count, its lane
count bounded by the function's `vscale_range`.

Three of LLVM's folds lose defined lanes and are narrowed here (the
examples are KNOWN in `simplify_test.py`):

- An undef index is out of range, and the result poison, only if its type
  holds a value past the last lane; an `i1` index of two lanes does not.
  Without a `vscale_range` a scalable vector is taken to have fewer than
  2**32 lanes.
- A shuffle of a splat with an undef second operand is the splat only if
  that operand is poison or the splat is not (also as a broadcast of a
  scalar that is not poison, through a mask without poison lanes).
- `vector.insert` of `vector.extract X, 0` into undef is X only if the
  subvector covers X or X is not poison: the other lanes are undef.

## Checking against combinespec

`simplify_test.py` prints the simplified generic MIR of the functions in a
`.ll` file by default; `test/simplify/simplify.bitcast.t` uses that mode. Checking against
combinespec is a separate mode that has to be asked for:

```bash
uv run python simplify_test.py --combinespec            # all examples
uv run python simplify_test.py --combinespec --spec casts  # doc/combine/casts.md
uv run python simplify_test.py --combinespec ~/dev/combinespec/examples/cast.*.ll
```

The checkout is `--combinespec-dir`, `$COMBINESPEC` or `~/dev/combinespec`.
Each example pairs an input `f` with the expected `f.simplified`. Both are
transferred to generic MIR and the input is simplified. Both sides then
share equal constants (`cse_constants`; the parser does not unique them),
lose their dead code, removed until nothing more goes -- including what LLVM
deletes when unused although our
state threading keeps it: divisions, non-volatile loads, calls of
allocation functions and of intrinsics without effects (the examples
declare intrinsics without the attributes LLVM gives them), `ARBITRARY`
states and state joins of a single state -- and
all value names (and the record of used names) but
those of function arguments and block labels, and order their constant definitions in the entry block
by content; a pair passes if both print alike. Only pairs whose input contains an
operation with a rule are checked unless `--all` is given, so the run
reports how far the implemented rules get without the noise of rules not
written yet. Such a pair can still fail on a rule of another operation
(`icmp.uitofp-sign.ll` contains bitcasts but needs icmp rules).
A mismatch of a pair marked `instsimplify-missing`, a fold LLVM does not
do either, is reported as MISSING instead of FAIL. A pair where we differ
from LLVM on purpose is listed in `KNOWN_DIFFERENCES` of `simplify_test.py`
with the reason and reported as KNOWN. Modules our parser rejects report
ERROR. A function's `null_pointer_is_valid` comes from its LLVM attributes.

## In the pipeline

Most simplification should happen where operations are built; a pass over
the whole function is the safety net for what in-place rewrites
(`set_operand()`, `replace_uses_with()`) leave behind, and for folds that
need context built later: known bits through operations made by lowering,
dominating conditions.

The transfer from LLVM IR creates every operation before it fills in
operands and properties, so it cannot ask while building one.
`simplify_transferred()` runs when the MIR is complete, in place of that:
one sweep over the reachable blocks in reverse postorder, the PHIs of a
block and then its operations in LLVM's order, so each operation sees
its operands simplified already, except over a back edge; no fixpoint.
Constants take the transfer's forms, constant expressions and aggregates
included, which lowering expands. What became unused goes; unread loads
stay for `remove_unread_loads`. `llvm2mir()` does this with
`simplify=True`, which the pipeline and `lower_to_x86()` pass; by default
the MIR keeps the LLVM function's shape, as the tests that build their
inputs with the transfer need, and as `simplify_test.py` needs to test
the rules themselves.

The builders of `isel/generic_build.py` ask before they build:
`build_value()` hands the operation it is about to build, without operands
in its block yet, to the function's `ConstructionSimplifier`, made on first
use from the function's layout and attributes and kept in
`MIFunction.simplification`, and returns what that finds instead of
building. Callers use `build_values()` for explicit results including state,
`build()` for an operation to which they can add results, and
`build_call()` for callee-first calls.
The simplifier's context has no function: dominance, assumptions and
argument attributes need a CFG that the building passes change, and are the
late pass's. It answers with existing values and with integer constants,
which it defines as `build_iconst()` does in the form every phase shares;
other constants (floating point, undef, vectors, pointers) take forms that
depend on how far legalization got and are left to the late pass. Being
derived from the function, the simplifier is the same whether the MIR came
from the transfer or was read back from text mid-pipeline. `build()`, which
returns an operation without results, does not ask. Callers that want a
simplified result use `build_value()`. Callers that need the operation
itself or want to preserve its form can add results explicitly.

`simplify_legalized_mir()` is the late pass. It runs on
legalized generic MIR right before instruction selection, after
guarded-load sinking, and then removes what became dead
(`mir/dead_code.py`).

- The context carries the scalar legalization policy, so a new constant
  takes the form legalization gives every other constant, and the LLVM
  declaration of the function for argument attributes.
  `entry_argument()` maps an entry block argument to its LLVM argument
  only while the arguments still correspond, one per argument of the same
  logical type, as ABI materialization may change them.
- Only constants selection takes are materialized
  (`_selectable_constant()`): lowering has expanded constant expressions,
  aggregates and vectors of pointers by then, and the GEP rules may
  return constant expressions.
- A load from the function's constant pool is left alone: it is
  legalization's form of a floating-point or vector constant, and
  materializing the constant it folds to would build the load again.
- Dead code removal takes the loads that order nothing by themselves and
  that simplification left unread, as `remove_unread_loads` does earlier;
  `lower_to_x86(remove_unread=False)`, for tests of what selection makes
  of unread loads, keeps them in both places.
- The pass simplifies all of the function, so what it changes says where
  operations were built or rewritten without asking first.

## What is left

- The folds the combinespec examples mark `instsimplify-missing`, which
  LLVM does not make either.
- The `build()` calls whose callers use only the result, beyond vector
  legalization's: expansions (`isel/expand.py`), lowering
  (`x86/isel/lower_generic.py`) and the vector intrinsics build through
  `build()` and keep the operation, so what they build only meets the late
  pass.
- An `llvm.assume` in the block of the operation applies only where it
  comes first in the operation list, which before scheduling has no
  order: `icmp.assume.ll`'s examples do not fold.

### Common-base pointer joins

The target option `fold_pointer_offsets` lets generic rewriting merge
constant offsets rather than several live pointers to the same base. For
example, a join of `base + 48` and `base + 72`, read only as memory
addresses, becomes `base + phi(48, 72)`. The common base must dominate the
join; this is an identity of pointer additions along each incoming edge.
Loads and stores retain their states and access widths.

The rule runs after GEP expansion. It requires 64-bit default-space
pointers and indices, one common base, signed-32-bit constant offsets,
and only address uses (constant-offset descendants included). An escaping
pointer, a variable-offset incoming address, or a different base keeps
the original pointer join. The option is disabled by default; targets
with two address registers may enable it. The bounded address-use walk
is shared with instruction selection in `isel/address_uses.py`.

## Disjoint OR facts

The generic rewrite records `disjoint` on integer OR when the shared bounded
known-bits query proves that every bit is zero in at least one operand.
This proves that the operands cannot carry into one another if a target
chooses addition. It preserves the OR operation, its other properties and
its users; an existing promise needs no further work. Unknown or possibly
overlapping bits leave the flags unchanged. The proof applies to the common
known bits of fixed integer vector lanes as well as scalars.

This target-neutral fact is not a preference for arithmetic on every target.
X86 already selects a disjoint OR through its ADD/LEA path, retaining its
boolean and specialized forms where applicable. Selection and address
matching consume the same flag rather than repeating the proof.
`disjoint_or_known_bits.mi` checks the annotation; its selection capture and
runtime checker protect scaled fields, unknown/overlapping inputs and
wrapping integer results.
