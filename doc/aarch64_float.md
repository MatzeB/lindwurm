# AArch64 float and double values

Scalar `float` and `double` live in the S and D views of the V registers,
as FPR32 and FPR64 values. Selection keeps them in those classes; no GPR
container or subregister index is involved, unlike W values in X
registers ("Registers and operands" in doc/aarch64_isel.md has the bank).
Bfloat signatures are refused with the type in the message, and so is every float operation in a function
whose policy has no FP registers (`fp-armv8` missing or
`noimplicitfloat`, `AArch64Policy.fp_registers`). The selection helpers
are in `aarch64/isel/floats.py`, the ABI in `aarch64/isel/boundary.py`
and `aarch64/isel/leaf.py`.

## Arguments and results

AAPCS64 counts V0 to V7 apart from X0 to X7. A float or double, also a
leaf of a struct, takes the next V register as S or D. A homogeneous
array of floats or doubles is one block: consecutive V registers if all
fit, otherwise the whole block goes to the stack and closes the V
registers to later arguments, as LLVM allocates a block
(functionArgumentNeedsConsecutiveRegisters, finishStackBlock). LLVM sees
only the IR type: a struct of four floats is four separate leaves, and
Clang already turns an HFA into an array where the C ABI wants a block.

On the stack a single float takes an eight-byte slot on Linux and four
bytes at natural alignment on Darwin; a double takes eight bytes. The
parts of a block are packed by their size, from the data layout
alignment of its array element, at most 16 and on Linux at least 8, as
llc's MemAlign (CC_AArch64_Custom_Block); an `alignstack` replaces that
alignment.

A vector that fills a D or Q register, of integer lanes of 8 to 64 bits,
float, double or address lanes, takes the next V register as D or Q,
counted with the floats; a homogeneous array of them, as Clang makes of
`float32x4x2_t` or of an HVA struct, is a block as above. On the stack a
D vector takes eight bytes at eight, a Q vector sixteen at sixteen, on
both systems; a block of vectors starts as any block. A
`<1 x double>`, which selection scalarizes, passes as its double, as in
llc; a `<1 x float>` is widened (below), so it takes eight bytes on the
stack. Only the low halves of V8 to V15 survive a call, so a Q vector kept
over one is spilled: the call clobbers the register unit of the high
half.

A vector that fills no register is broken down as LLVM's type
legalization would (`vector_breakdown()` in `aarch64/isel/boundary.py`),
each part then passed as above. A power-of-two count of integer lanes is
promoted to the narrowest lane width that fills D or Q (`<4 x i8>` as
`<4 x i16>`, `<2 x i16>` and `<2 x i8>` as `<2 x i32>`): the sender
extends with zeros, the receiver truncates. A count that widens to D or Q
(`<3 x float>`, `<6 x i8>`, `<1 x i32>`) takes that register, the extra
lanes undefined. A wider vector is halved until it fits, each half a part
of its own, so `<8 x float>` takes two Q registers, or Q7 and a stack slot.
The rest go lane by lane: `<3 x i8>` in three general registers, each
lane as an i32 (four bytes on Darwin's stack), `<3 x double>` in three D
registers, `<3 x i64>` as three one-lane D vectors; address lanes pass
as their integers, so `<1 x ptr>` takes a D register and `<6 x ptr>`
six. In an array, a broken-down vector's parts form one block, aligned
by the vector type: `[2 x <3 x double>]` at 16.

Results use V0 to V7 in the same order, counted apart from X0 to X7; a
result needs memory through X8 only when either bank runs out
(`returns_in_memory()`). A call's results and a block argument fed by a
call result take their register from the same assignment
(`call_result_registers()`).

Unnamed arguments of a variadic call follow the same rules on Linux, so
a double for `printf` goes in a V register, and a vector, a block or an
i128 is placed as a named one. Darwin puts every unnamed argument on the
stack: a scalar in an eight-byte slot, a D vector in eight bytes, a Q
vector and an i128 in sixteen at sixteen, and a block from eight bytes,
its parts packed by their size whatever its type
(CC_AArch64_Custom_Stack_Block), so a `[2 x <4 x float>]` may start at
56. A call whose unnamed arguments are split keeps their LLVM types in
`CallProperties.variadic_types`, as the parts no longer show them.

A Linux variadic definition saves all eight Q registers when it calls
`va_start` (doc/aarch64_isel.md, "Integer stack arguments"). The offset
of the first unnamed V register in `va_list` skips the named ones, so
the save itself does not depend on the signature. Clang expands `va_arg`
for Linux in IR, reading these areas with ordinary loads. The `va_arg`
instruction, on Darwin and on Linux, reads the stack area as llc does:
of a double its eight-byte slot into D, of a half or float that double
rounded with FCVT, since C passes them as doubles. Clang emits it on
Darwin for D and Q vectors and i128 too: `split_aarch64_boundaries()`
expands such a `va_arg` into loads of the cursor and the parts (a D part
eight bytes, a Q part or an i128 sixteen after aligning the cursor to
sixteen), as llc reads them, and a promoted or split vector likewise
part by part. llc fails on a `va_arg` of a widened or lane by lane
vector or an aggregate, which Clang expands itself; those are refused.

## Memory

Loads and stores of S and D use the four addressing forms of the integer
transfers (`FLOAT_LOADS` and `FLOAT_STORES` in
aarch64/instruction_lists.py), with pre- and post-indexed forms and LDP
and STP of two S or two D registers, which the pairing pass joins as it
joins integer ones (doc/aarch64_pairs.md). A store of +0.0 writes WZR or
XZR, as llc's does. Atomic float accesses are refused.

## Constants

llc's rule (isFPImmLegal) decides how a constant is made:

- +0.0 is MOVI D for a double and an FMOV from WZR for a float.
- The 256 values of the FMOV immediate (+-(16 + f) / 16 * 2^e for f in
  0..15 and e in -3..4) are one FMOV.
- A float is otherwise at most two moves into W and an FMOV.
- A double that takes at most two integer moves (`materialize()` of
  aarch64/constants.py) is those moves and an FMOV from X.
- Any other double is a load from the function's constant pool.

Scalar legalization turns the last kind into a load of a pool entry
(`float_immediate()`, isel/pool_entries.py). The entry is emitted after
the function if the final code still reads it, as on x86.

An undefined float or double, `undef` or `poison`, becomes `ARBITRARY`
during scalar legalization (`R_FLOAT_UNDEFINED`), as an undefined integer
does through its carrier type, and selection makes it a zero like one.

## Bit casts

A bitcast between a float or double and an integer of its size is one
FMOV between the register banks.

## Compares and selects

An `fcmp` of floats or doubles is FCMP, against `#0.0` where one side is
+0.0 (with the predicate swapped where it is the left one; -0.0 is no
immediate). Each predicate then reads one condition, as in llc's table:
EQ, NE, GT, GE, HI and PL, MI and LS for the ordered less-than forms (false
when unordered), LT and LE for the unordered ones, VC for `ord`, VS for
`uno`. llc tests `one` and `ueq` with two conditions, two branches or two
selects. Here FCCMP of the same operands follows when they are ordered
(VC), and sets Z when they are not: NE then means ordered and unequal, EQ
equal or unordered, so that every reader, a branch, CSET, CSEL or FCSEL,
takes one condition at the same instruction count. `fcmp true` and `false`
are constants.

The readers are those of integer compares (aarch64/isel/conditions.py): a
branch or a select compares again for itself, and a boolean is CSET, which
needs no masking. Ands and ors of compares become chains of FCCMP and CCMP,
float and integer leaves mixed, as llc's conjunctions; `one` and `ueq` stay
outside a chain, as there. `condition_flags()` gives any boolean as flags
and a condition, for selects that other selectors make.

A select of floats or doubles is FCSEL on the flags of its condition,
made as for an integer select.

## Arithmetic

Each operation is one instruction, as in llc: FADD, FSUB, FMUL, FDIV,
FNEG, and FABS and FSQRT for `llvm.fabs` and `llvm.sqrt`. The FP
instructions read FPCR, which the generated definitions leave out as x86
leaves out MXCSR: nothing selected changes the rounding mode, and strictfp
is refused.

`llvm.get.rounding` reads FPCR with MRS (the `read_fpcr` pseudo, which
threads state, so that it stays behind a call such as `fesetround`) and
maps its rounding mode to FLT_ROUNDS as llc does: bits 22 and 23 plus one,
modulo four, by an ADD of `1 << 22` and a UBFX. `llvm.set.rounding` is
refused.

A negation of a product that only it reads is FNMUL, which negates the
rounded product just as `fneg` does, without any flag.

Fused multiply-adds come from the shared rules (isel/contraction.py,
isel/fma_negation.py), applied before type legalization:
`llvm.fma` and `llvm.fmuladd` become `I_FMA`, negated operands become its
signs, a negation of its result with `nsz` goes into it, and a sum of a
product where both carry `contract` fuses. Selection takes the signs:
FMADD (`c + a * b`), FMSUB (`c - a * b`), FNMADD (`-c - a * b`) and
FNMSUB (`-c + a * b`). Like llc, every contractable sum fuses, also one
a loop carries, where a fused operation lengthens the chain: without a
latency model, the contraction rule gets no latencies.

A product that another live operation reads stays, as in llc, which fuses
a product of several readers only on CPUs with aggressive fusion, Neoverse
V2 not among them. Readers that nothing needs go before the rules run
(`lower_aarch64_intrinsics()`), as llc's DAG drops them.

## Conversions

Each conversion is one instruction, as llc selects it: FCVT between float
and double, SCVTF and UCVTF from a W or X register, FCVTZS and FCVTZU into
one. An integer narrower than its register is sign- or zero-extended
first. A conversion to an unsigned integer narrower than its register is
FCVTZS, as in llc: every value of the narrow unsigned range is in the
signed range of the register, anything outside is poison, so the result
needs no masking either.

`llvm.fptosi.sat` and `llvm.fptoui.sat` saturate in the instruction for 32
and 64 bits, NaN to zero. A narrower result clamps with CMP and CSEL
against the maximum, and for a signed one against the minimum; an
unsigned clamp leaves the high bits clear. llc computes the clamp of an
`i1` with a shifted ANDS or CSINC instead, one instruction shorter.

Integers wider than 64 bits and `half` stay refused: their conversions
are library calls, which come with that step.

## Math intrinsics and library calls

The roundings are one instruction each, as llc selects them: FRINTM for
`floor`, FRINTP `ceil`, FRINTZ `trunc`, FRINTA `round`, FRINTX `rint`,
FRINTI `nearbyint` and FRINTN `roundeven`. `minnum` and `maxnum` are
FMINNM and FMAXNM, `minimum` and `maximum` FMIN and FMAX, which give the
results LLVM defines for NaN and signed zeros. `lround` and `llround`
are FCVTAS, which rounds half away from zero; `lrint` and `llrint` round
in the current mode with FRINTX and convert with FCVTZS.

The other math intrinsics of libm's functions call the C library (`sin`,
`sinf`), `frem` calls `fmod` or `fmodf`, `llvm.ldexp` calls `ldexp` (llc
uses SVE's FSCALE where it may; here there is no SVE), `llvm.powi` the
runtime's `__powisf2` or `__powidf2`, and conversions between i128 and a
float `__floattidf` and its siblings. isel/runtime_calls.py builds these
calls for both targets; they are made in `lower_aarch64_intrinsics()`,
after the boundaries were split, and split their own i128 values
(`split_aarch64_call()`). A call in return position becomes a tail call
where llc keeps a frame for the i128 conversions.

`llvm.modf`, `llvm.frexp` and `llvm.sincos` of float and double call
`modf`, `frexp` and `sincos` and their float siblings, as x86 does
(`lower_float_pair()` of isel/math_intrinsics.py): what the function writes
through a pointer it writes into a slot of its own, which is loaded after
the call. Each `extractvalue` of the pair reads its value, as no aggregate
value is selected. llc passes the address a `modf` result is stored to
straight to the call and needs neither slot nor load; those of `half` and
of vectors, which llc computes in float and lane by lane, are refused.

## Copysign

`llvm.copysign` is selected as llc selects it, in the Q registers whose
low lanes hold the values (`low_lane()` of aarch64/isel/vectors.py, a
copy only where allocation separates them): a mask of all bits but the
sign, MVNI for half and float, an all-ones MOVI negated as doubles for
double, and BIF, which inserts the bits of the sign's register where the
mask is clear. Where the magnitude is a constant or read again and the
sign is not, BIT inserts the magnitude into the sign's register instead.

## Class tests

`llvm.is.fpclass` of half, float and double is one FCMP where its mask is
a compare, as in llc: NaN is unordered with itself, not NaN ordered, zero
equal to 0.0 (no function here flushes denormals: the attributes that ask
for it are refused), one infinity equal to it. Finite and not finite are
one unsigned compare of the magnitude, the bits without the sign, with
those of infinity. Other masks take the integer tests of
`float_class_test()` (isel/expand.py), shared with x86.

## Half

With FP16, which both default CPUs have (Neoverse V2, Apple A14), `half`
is a float value of 16 bits in an H register, the low lanes of V like S
and D, and selection takes the H form of each instruction it takes for
float and double: FADD to FSQRT, FMADD and its relatives, FRINT, FMINNM
and the rest, FCMP, FCCMP and FCSEL, SCVTF to FCVTAS, FCVT to and from S
and D. A constant is FMOV of its immediate or of a W register; a store of
one stores its bits from W. Arguments and results take H registers and
stack slots by the rules of float, `va_arg` rounds the double
of its slot. Math functions without an instruction compute in float and
round back, `sinf` for `llvm.sin.f16`, `fmodf` for `frem` and
`__powisf2` and `ldexpf`; a conversion from i128 calls `__floattihf`.
The allocator copies H with FMOV and spills it to two bytes. All as llc
does it.

Without FP16 a function with a `half` value is refused, until arithmetic
in float, as llc promotes it there, is added.

## fp128

`fp128`, Linux's `long double`, has no instructions: as on x86, before
the boundaries are split, `lower_fp128()` of isel/quad.py makes each value
the `<2 x i64>` of its bits and everything that computes with it a call of
the runtime library, `__addtf3`, `__lttf2`, `__extenddftf2`, `__fixtfti`
and their siblings (`lower_aarch64_fp128()`). libm's functions end in `l`,
`fmodl`, `sqrtl`, `modfl`, as llc calls them on Linux and macOS, where x86
calls `fmodf128`. The bits are a 128-bit vector in a Q register, at a
boundary by the rules of such a vector: in Q0 to Q7, then in a 16-byte
stack slot; a pair of them returns in Q0 and Q1. Negation, `fabs` and
`copysign` change the sign bit. `va_arg` of `fp128` is refused, as llc
cannot select it (Clang expands `va_arg` itself).

## What is left

- fp128: llc folds a sum with a constant into both arms of a select of
  constants and loads one, where we select with BSL and call `__addtf3`;
  it passes the caller's pointer for the integral part of a `modf` where
  we pass a slot and copy; and a runtime call in return position after
  another call is a tail call there, not here (`takes_pair` in
  test/aarch64/quad_asm.mi).

- Across a call in a loop, the allocator keeps constants that the loop reads
  in registers the call leaves alone, D8 to D15, and stores carried sums
  instead, where llc rebuilds the constants with an FMOV each and keeps the
  sums (`sums_call` in test/aarch64/float_pressure_asm.mi).
- `llvm.is.fpclass` tests finite or not with an AND and a compare of the
  magnitude, where llc extracts the exponent with UBFX and compares it
  with an immediate, one instruction less.
- copysign of a value that is read again copies it into another register
  for its Q view, where llc reads the register as it is (`cboth` in
  test/aarch64/float_copysign_asm.mi).
- llc calls `sincos` once for a `sin` and a `cos` of the same value.
- Without FP16, `half` is refused; llc computes it in float there.
- Vectors of `i1`, `half` or other odd-width lanes are refused: selection
  has no loads, stores or truncations of them.
- A one-lane or widened vector at a boundary goes through a lane copy
  (DUP, UMOV) where llc reads the register as it is.

## NEON float transfers

Two floats use D, four floats or two doubles use Q. A one-lane double
uses D. Loads, stores, block arguments, constants and shuffles use the
same bit patterns and register classes as integer vectors. Bitcasts to
and from a scalar double in D need no transfer.

Lane zero is the S or D view of the same V register. Model extraction
and insertion into an undefined vector as FMOV with a subregister read
or result. When allocation puts both in the same register, branch planning
and emission count no instruction. Otherwise a scalar FMOV suffices
because the remaining lanes of a widened result are undefined. An insert
that preserves other lanes uses INS with the destination tied to its old
value. A broadcast reads the lane directly with DUP.

## NEON arithmetic

Select FADD, FSUB, FMUL, FDIV, FNEG, FABS and FSQRT on two or four
floats or two doubles. Use the scalar contraction rules on vector IR
before selection. For a fused operation the first machine input is
the accumulator, tied to the destination of FMLA or FMLS. Allocation
copies it if it must survive. Negate a negative addend separately.

A broadcast on either factor of FMUL, FMLA or FMLS can instead select
one lane of a D or Q register. Only that factor uses the source width.
The accumulator, other factor and result keep the operation's width.
A scalar broadcast uses lane zero of the register holding the scalar.

## Wider vectors

The fixed-vector legalizer splits a wide product, sum or fused operation
on the same boundaries as its inputs. FP operations use Q pieces and a
D tail for two floats. Pad incomplete pieces with undefined lanes in the
register only. A fused operation keeps its product and addend signs and
fast-math flags on each piece.

After a split the contraction rules run again. An extra reader may use
only one lane of a product, so the other pieces can now fuse. An ordered
floating reduction expands before splitting. Start with the explicit
initial value and accumulate in lane order, including across register
boundaries. Only a reduction that allows reassociation can use the
shared halving tree.

## Vector conversions

SCVTF, UCVTF, FCVTZS and FCVTZU convert equal-width S or D lanes.
For matching integer widths the saturating intrinsics use the same
instructions, including their zero result for NaNs. FCVTL widens two
floats and FCVTN narrows two doubles. Extend a 32-bit integer before
converting it to double. For a non-saturating double to i32 conversion,
narrow the i64 result with XTN. Every defined result fits. Keep i64 to
float scalar so that a double intermediate cannot round twice.

## Vector comparisons and selects

A vector comparison produces an integer mask with the width of the FP
lanes. FCMEQ, FCMGT and FCMGE give ordered predicates. Reverse the
operands for less-than and complement the opposite ordered predicate
for the unordered relations. Combine the two strict greater-than masks
for ordered inequality. Making one comparison inclusive also accepts
equal operands, giving the ordered test. Both comparisons still reject
NaNs. Integer mask readers and blends then work as for ICmp.

For a scalar test of two vector arms, take NZCV and the condition from
the same reader as a scalar select. FCSEL copies the selected D bit for
bit. For Q, CSINV makes a word of all zeros or ones. DUP broadcasts
that word and BSL selects all 128 bits.

Extend i8 and i16 to i32 in stages before converting to float or double.
For ordinary FP to i8 or i16, convert to i32 then narrow in stages. The
splitter can use SSHLL or USHLL and XTN on whole registers. Saturating
conversions between different widths use the scalar rules per lane.
Narrowing a saturated result by truncation would wrap at the smaller
width.

A wide comparison mask of four, eight or sixteen lanes fits in Q after
truncating each lane to 32, 16 or 8 bits respectively. Every bit in a
lane agrees, so both bit packing and any/all can use that narrower mask.

For ORD or UNO with two identical inputs, FCMEQ of the input with
itself tests whether the lane is a number. The same holds when the
other input is a constant with no NaNs. Reverse the true and false
arms of an unordered comparison before lowering it if every use is
a select condition. Other readers, including a bitcast of the mask,
still need the original polarity.

## Vector math

Float and double lanes use the scalar choice of rounding mode for FRINT
and the same distinction between FMINNM/FMAXNM and FMIN/FMAX for NaNs.
For copysign, BIT or BIF selects the sign bit of each lane. Reductions of
two lanes use the pairwise instruction and four floats use the horizontal
one. Other widths combine the actual lanes with scalar min/max before
padding can add a spurious extremum. Half vectors remain unsupported.

Before vector legalization, the intrinsics stage expands vector math
that requires a library call. Each lane goes through the same scalar
intrinsic or frem rewrite as a scalar input, including argument splitting.
The exponent of powi is shared, while ldexp takes one exponent per lane.
