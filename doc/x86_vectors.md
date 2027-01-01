# Fixed vectors on x86-64

## Plan and first implementation

Start with baseline SSE2 and the existing XMM register class. This gives real
packed arithmetic without changing register allocation, copies, spills, or stack
alignment. Keep width legalization separate from instruction selection so AVX
can later change the legal widths without changing LLVM vector semantics.

Selection checks the resolved per-function target policy before legalizing any
vector operation. SSE and SSE2 must both be enabled: even float-only vector
code may use SSE2 for constants and shuffles. Missing features cause a diagnostic,
including when calling the selector directly. The generic 64-bit target defaults
to the x86-64 ISA baseline; explicit CPU choices and ordered feature overrides
can remove it. `tune-cpu` does not grant ISA features. Higher extensions are not
needed by this implementation. Tests exercise the whole subset with SSE3,
SSSE3, SSE4, AVX and FMA disabled, plus CPU selection, attribute groups, feature
implications and explicit disabling/re-enabling of SSE2.

The initial benchmark targets are n-body (packed double arithmetic, square root,
constant insertion and shuffles), spectral-norm (wide constant stores), and
salsa20 (wide integer constant stores). Native clang sometimes produces odd
widths such as `<14 x double>` for SLP loads: supporting just 128-bit LLVM types
would miss these even though the useful computations fit XMM registers.

| Stage | Work | Status |
| --- | --- | --- |
| 1 | Fixed XMM values, memory, constants, arithmetic, lane operations, phis | Implemented below |
| 1 | Split wide ordinary loads and constant stores used by these benchmarks | Implemented below |
| 2 | General splitting of wide arithmetic, phis, intrinsics, and bitcasts | 128-bit pieces, below |
| 2 | Integer casts, reductions, shifts, multiplication and constant division | Implemented below |
| 2 | Comparisons, masks, selects and remaining conversions | Packed masks, below; byte and word lanes convert through dwords, qword lanes scalar |
| 3 | Vector arguments/results under the SysV ABI, including stack arguments | Planned |
| 3 | 128-bit AVX forms of the supported SSE2 operations | Implemented |
| 3 | SSE3/SSSE3/SSE4 selection and shuffle costing | Planned |
| 4 | Vector GEPs, masked memory and gathers; wider registers and their ABI | Scalar GEPs and all-active gathers; AVX masked loads and stores; YMM for lane-wise graphs; other cases planned |

Matrix's native IR needs vector pointers, masked gathers and reductions.
Linpack additionally needs wide arithmetic and casts. These are separate steps;
they are not supported by the initial memory splitting pass.
Spectral-norm now passes vector selection but still requires dynamic stack
allocation. N-body and salsa20 are in the default benchmark set. N-body also
requires the numeric aggregate global emission described in `x86_emit.md`.

## Lane by lane in generic MIR

`x86/isel/vector_legalize.py:X86VectorLegalization` supplies the policy for
`isel/vector_legalize.py`. The separate MIR pass runs after LLVM-to-MIR transfer
and before generic rewrites, scalar legalization and ABI materialization.
Vectors of `x86_fp80` take scalar lanes. Memory accesses use the packed
10-byte element stride even though a standalone x86-64 `x86_fp80` alloca
reserves 16 bytes. Scalarization can create new `llvm.is.fpclass.f80` calls.
Generic x86 lowering repeats the scalar expansion before splitting the
80-bit integer representation.

It replaces the earlier LLVM transformations in `isel/scalarize.py` and
`x86/isel/vector.py`.

The policy unrolls masks that only expanded masked
memory reads lane by lane and those of unsupported operations, vector GEPs,
shift count patterns without a packed form, integer
division/remainder of qword lanes, by a variable divisor or by different
constants per lane, and conversions with qword integer lanes. Conversions
with byte or word lanes go through dwords first (`_convert_through_dwords()`
in x86/isel/vector_legalize.py, as LLVM promotes them): `sitofp` of the
sign extension, `uitofp` as `sitofp` of the zero extension, `fptosi` and
`fptoui` as `fptosi` to dwords and a truncation.
Products of bytes and qwords, or of dwords without SSE4.1, unroll too.
Other products and power-of-two integer min/max reductions with a packed
step expand to a shuffle tree, which starts by combining the halves of a
type that splits, as LLVM's type legalization splits a reduction; other
min/max reductions unroll.
Integer add/and/or/xor reductions stay packed. Wider vectors of packed
operations split into 128-bit pieces (below). Each such operation goes lane
by lane on its own, its neighbors with it where that is cheaper than
converting between lanes and vectors (doc/vector_legalization.md,
"Unrolling"); `lane_costs()` prices the conversions: an insert is one
instruction where `_cheap_insert()` says so and a mask, a shift and an or
otherwise, an extract one `pextrw`, one `pextrb/d/q` with SSE4.1, else a
shuffle and a move, or for a byte a `pextrw` and, for an odd one, a shift.

Element-wise intrinsics (`lane_intrinsic()` in `isel/vector_legalize.py`,
LangRef's "element-wise" ones such as `fmuladd`, `sqrt`, the integer
min/max, `abs` or the saturating arithmetic) become one call
of the scalar intrinsic per lane: each vector type in the name becomes its
element type, `llvm.fmuladd.v4f64` four calls of `llvm.fmuladd.f64`, and a
scalar operand such as `abs`'s poison flag goes to every lane. Scalar
lowering after the pass then handles them as it would the source's own
scalar calls: `fmuladd` as `vfmadd` or `mulsd`/`addsd`, min/max as `cmp`
and `cmov`. The policy keeps floating `sqrt`, `fabs`, `fmuladd`, with
SSE4.1 the floating roundings `floor`, `ceil`, `trunc`, `rint`,
`nearbyint` and `roundeven` (`roundps`/`roundpd`; `round` expands into a
truncation first, doc/x86_isel.md), integer `bitreverse` with GFNI or
SSSE3, integer `ctpop`, `ctlz` and `cttz` ("Bit counts"), integer `abs`
of byte, word and dword lanes with SSSE3 (`pabsb`/`pabsw`/`pabsd`, which
map the minimum to itself whatever the poison flag says; `abs_opcode()` in
x86/isel/integer_minmax.py), qword `abs` with AVX-512 and VL (`vpabsq`),
and supported integer min/max packed. Dword `abs` without SSSE3 and qword
`abs` otherwise expand to `(x ^ s) - s`, s the sign in every bit
(`expands_abs()`): `psrad`, `pxor` and `psubd` for dwords, as LLVM's
SSE2 sequence; for qwords the sign is that of the high dwords
(`pshufd` and `psrad`), and with SSE4.1 selection instead blends `0 - x`
and `x` on the sign bit of x (`psubq` from zero and `blendvpd`,
`_blended_abs()`), as LLVM's `LowerABS()` does, in YMM registers with
AVX2. The legacy `blendvpd` reads its mask from a copy of x in XMM0: the
allocator cannot give one value both XMM0 and the tied operand. Byte and
word `abs` without SSSE3 still unroll. Byte and word `sadd.sat`, `ssub.sat`, `uadd.sat`
and `usub.sat` also stay packed: SSE2's `padds*`, `psubs*`, `paddus*` and
`psubus*`, or their VEX/AVX2 forms. The shared opcode lookup in
`x86/isel/integer_saturation.py` keeps legality and selection in step.
Whole-register loads fold under the normal alignment and state-chain rules;
only addition may commute its operands to expose a load. Dword lanes, and
qword lanes with SSE4.2, become other vector operations before legalization
(`expands_saturation()`; doc/vector_legalization.md, "Saturating
arithmetic"): `pmaxud`/`pminud` with SSE4.1, sign-flipped `pcmpgtd`
otherwise, `pcmpgtq` for qwords, then `pand`, `por` or a blend. Qwords
without SSE4.2 unroll. Compare/select and min/max spellings of byte and word
saturation become `psubus` and `paddus`, and a truncated `usub.sat` of
extended words or bytes narrows to `psubusw` or `psubusb`, its subtrahend
clamped by a `umin` whose truncation to words is one `packusdw` with SSE4.1
(`_unsigned_pack_source()`). Odd lane counts widen and oversized vectors
split before selecting these operations.
SSE2 has signed word and unsigned byte min/max; SSE4.1 adds signed bytes,
unsigned words, and signed/unsigned dwords. AVX2 uses the corresponding
YMM forms; without it, wide integer operations split into XMM pieces.
Native YMM conversion admission excludes scalar-only lane types before
asking for a hardware lane width. For example, `<4 x i128>` truncated to
`<4 x i64>` scalarizes its wide input even though the result fits a YMM
register; scalar type legalization then handles each i128 lane.
Without its own instruction, a min/max becomes a
compare and a select before the masks become integer lanes, as LLVM's
`expandIntMINMAX()` (`expands_minmax()` in x86/isel/integer_minmax.py):
`pcmpgt` and a blend for every lane width on SSE2, unsigned lanes with
their sign bits flipped first, qwords with SSE4.2's `pcmpgtq`. The blend is
one variable blend with SSE4.1 (below) and `pand`/`pandn`/`por` before. Qwords without
SSE4.2 stay scalar. Scalar min/max expansion leaves supported vector calls
intact for selection. Other element-wise calls unroll.
The rewrites that run later read such calls through their MIR attributes
rather than the LLVM call they came from (`_rewrite_abs()`). With FMA, a
lane's `llvm.fmuladd` uses scalar `vfmadd`, and a retained vector uses its
packed form. Signed factors and addends select `vfnmadd`, `vfmsub` or
`vfnmsub`; propagation through products and splats retains rounding points
(see `doc/x86_isel.md`). Without FMA, selection uses `mulsd`/`addsd` or
`mulpd`/`addpd` (`test/x86/vector/vector_fmuladd_features.ll`).
`llvm.fma` scalarizes to lanes of `llvm.fma` too, but scalar `llvm.fma`, which
needs a single rounding, has no lowering yet: selection rejects it rather
than expanding it like `llvm.fmuladd`.

The generic pass owns lane expansion, cyclic block arguments, byte offsets and
state wiring; see [isel.md](isel.md#vector-legalization). It preserves current
MIR operands and leaves the LLVM graph unchanged. Scalar legalization consumes
the resulting operations and supplies integer/pointer carriers afterward.

With AVX, masked loads and stores of 32- or 64-bit lanes stay calls where
they fill a power of two of XMM registers, at least one
(`masked_memory_legality()` in `x86/isel/memops.py`); the others are
expanded before this pass (`doc/isel.md`, "Masked memory intrinsics"). The
mask pass gives a kept call its mask as integer lanes of the data's width,
and this pass splits a call wider than its pieces into calls of their
width, each a piece further on: one of 512 bits, which the loop vectorizer
writes for AVX-512 CPUs, into two of 256 bits, as LLVM's type legalization
splits it, and one of 256 bits into two of 128 where the graph keeps to
XMM registers. Selection makes them `vmaskmovps`/`vmaskmovpd`, or
`vpmaskmovd`/`vpmaskmovq` for integer lanes with AVX2, which leave the
memory of inactive lanes alone, fault on none of it and load zeros there;
a pass-through other than zero or poison is blended in with
`vblendvps`/`vblendvpd`. A call whose mask stays `<N x i1>`, because every
reader of what it loads goes lane by lane, expands after the mask pass
(`lower_masked_memory_masks()`).

With AVX-512BW and VL, byte and word accesses can also use an XMM or YMM
masked `vmovdqu8` or `vmovdqu16`, using the same opmask construction and
zeroing, merging, or store forms as ZMM pieces. A short access uses the
low half of the XMM, and its unused mask bits are cleared before the
instruction so it cannot access memory beyond the vector's lanes.
Targets without the required features continue to expand these shapes.

An access of an odd number of lanes is legal widened to the next power of
two with the added lanes masked off (doc/isel.md, "Masked memory
intrinsics"). A variable mask takes that wherever the widened access is
legal, AVX2's `vpmaskmovd` of four lanes for a `<3 x i32>` included, as
its lanes would each need a branch. A constant mask takes it only with
AVX-512, where one `kmov` of an immediate makes the mask register, and
only where a 128-bit chunk holds two active lanes or more; otherwise each
masked piece would read one lane, which a scalar load does with less.
Nor does a constant mask whose active lanes complete, with other loads,
a contiguous byte tiling of at most 32 bytes (`MaskedAccess.byte_tiling`):
expanded, those lanes become one plain load in the loaded-bytes combine
(doc/isel.md), as a word assembled from bytes that the SLP vectorizer
reads with every eighth byte masked in does.
Without AVX-512 a constant mask keeps its scalar lanes. A strided read of
words, `<13 x i16>` under every fourth lane read by a shuffle of four, so
becomes one YMM `vmovdqu16 {z}` and, as the shuffle of at most 128 bits
from 256 keeps its graph in YMM pieces, one `vpermw` whose low half is
the result (`narrowing_permute()` in x86/isel/vector.py): with AVX-512VL
`vpermw`/`vpermt2w` with BW and `vpermb` with VBMI cross the halves in one
instruction, where taking the halves apart costs two more. Dword and qword
lanes keep their halves, whose shuffles are as cheap.

Lanes at a variable index go through a stack
slot (doc/vector_legalization.md, step 4). Vector ABI splitting,
volatile/atomic or packed-bit memory, inactive gathers and other vector
intrinsics are rejected.

A bitcast that changes the lane count, or casts a scalar to a vector, puts
each scalar lane together from the bits of the source lanes it covers
(`_bitcast_lane()`): a part of one wider lane, shifted down and truncated,
or several narrower lanes, extended, shifted up and or-ed, little endian;
floating-point and pointer lanes go through integers of their width.
Packed lowering of such bitcasts that change the lane count needs more
legalization, and so does selecting native mask operations.

## AVX encodings

When `X86Policy.features` includes AVX, `x86/vex.py` replaces the supported
SSE instructions with their 128-bit VEX forms at the end of selection.
Arithmetic then has an independent destination before scheduling and register
allocation, avoiding copies to preserve a destructive instruction's first
source. The conversion preserves operand and result identities for matching
forms, copies immediate/address properties, and removes both sides of the
legacy register tie. Scalar arithmetic, comparisons, conversions, bitcasts,
loads/stores and the supported SSE2 packed operations, the logical
`pand`/`pandn`/`por`/`pxor` and `psadbw` included, use this path. AVX2 is
not required for these 128-bit packed integer forms.

Scalar integer-to-FP conversion needs an explicit XMM input for unused upper
lanes in VEX form. An ARBITRARY value supplies those lanes without a live
range or a zero definition. The late false-dependency pass chooses a physical
source with good clearance, inserting a zero only where needed and safe
(`doc/false_dependencies.md`). Scalar square root and FP precision conversion use
their floating input for the passthrough lanes, adding no separate dependency.
These rewrites apply only to scalar forms whose upper lanes LLVM cannot read;
vector conversions retain their own lane semantics.

Allocation still uses target-independent hooks for moves. Its final x86
adapter converts newly inserted XMM copies and spill/reload operations to VEX
as well. Both stages use the same per-function feature policy. Disabling AVX
retains SSE; scalar FMA uses the shared policy too, including CPU features and
transitive feature disabling. The instruction generator gives VEX memory
forms the same state operands as SSE, and omits MXCSR operands for the ordinary
unconstrained FP operations supported here.

These 128-bit forms add no YMM values; 256-bit vectors are the next
section's subject.
`test/x86/vector/avx_fp.ll` and `test/x86/vector/cg.avx_fp.t` cover both FP precisions, memory,
comparisons, signed conversions, bit-preserving operations, values surviving a
call, CPU-implied FMA, and explicit AVX disabling. The same test runs the
existing vector conversion, bitcast, integer and pointer execution checks
with AVX enabled and AVX2 disabled.

## xmm16 to xmm31

AVX-512 has 32 vector registers, but VEX instructions reach only the first
16; xmm16 to xmm31 (ymm16 to ymm31) need EVEX encodings. LLVM selects EVEX
forms on AVX-512 targets and lets X86CompressEVEX re-encode as VEX each
instruction whose registers are all below 16. `x86/evex.py` comes to the
same from the other side, in four steps:

- `EVEX_FORMS`, generated with the instructions
  (`x86/llvmtables/make_instruction_defs.py:evex_pairs()`), pairs each VEX
  instruction with its EVEX form where LLVM has one of the same opcode,
  form, constraints, assembly and operands, these in the extending classes
  (`x.vr128x` for `x.vr128` and the scalar classes, `x.vr256x` for
  `x.vr256`), unmasked and without broadcast or embedded rounding, and
  lists the predicates the EVEX form needs (`HasVLX`, `HasBWI`, `HasDQI`).
  The generator gives the EVEX form the implicit registers and memory
  effects the model gives the VEX one, so that the two exchange in place.
- Right before register allocation, `widen_evex_classes()` gives the
  operands and results of every instruction whose EVEX form the subtarget
  has the extending classes, keeping its VEX opcode; the passes before,
  which match opcodes and classes, see nothing new. It needs AVX-512F and
  VL, which every AVX-512 CPU but Knights Landing has, so that the
  allocator's copies, spills and reloads of such values have 128- and
  256-bit EVEX moves. Block arguments, which no instruction limits, get the
  extending classes too, and so do the results of the zero and all-ones
  pseudos. `_narrow_to_use_classes()` (x86/regalloc.py) then narrows a value
  that an instruction without EVEX form reads back to xmm0 to xmm15, a tied
  operand with its result. A read of a part counts too, as VPINSRQ's of the
  low half of a YMM register: constrain_operand_classes() would otherwise
  copy a value that lives beyond its block for each such reader
  (test/x86/regalloc/evex_partial_reader_asm.mi). Edges pass the narrow class back, to a fixed
  point: a value is as narrow as the argument it feeds. The other way an
  argument is wider than a value it receives, such as a call's result in
  xmm0 or a zero that a VEX instruction reads too, since the edge makes a
  new value for the argument's register: its copies and reloads have EVEX
  forms, and so do most constants (`wider_result()`). Only a constant that
  must be recreated and has none keeps the argument in xmm0 to xmm15
  (`recreated_low()`). Only vector arguments that were widened take part
  (test/x86/regalloc/evex_arguments_asm.mi).
- Right after allocation, `admit_extended_registers()` gives the classes
  of their EVEX forms to the instructions the allocator made itself and
  put in xmm16 to xmm31 outside their classes. A copy, reload or
  rematerialization takes its class from the value it stands in for, which
  may be narrowed to xmm0 to xmm15, but its register from where it goes:
  a value read by an instruction without EVEX form and also by a tied
  operand of one with it is copied into the tied result's register, which
  may be ymm16 (oourafft's `cft1st`). The copies, reloads and spills have
  EVEX forms; the zero and all-ones pseudos, which have none, become
  AVX-512's (`vpxord`, `vpternlogd`). Without this the instruction stays
  in its class and fails verification. Each path has a function in
  `test/x86/regalloc/evex_moves.ll`, whose `evex_moves_asm.mi` holds the
  assembly and whose `cg.evex_moves.t` compares the results with the same
  functions compiled without AVX-512 on AVX-512 CPUs.
- Last of all, `x86_use_evex_forms()` gives an instruction that allocation
  put in xmm16 to xmm31 its EVEX opcode, counting the source a conversion's
  undefined upper lanes were fixed to (doc/false_dependencies.md). An
  instruction without a pair there, such as `vpmullq`, is EVEX already and
  stays as it is. The assembly is the same:
  `vaddss %xmm17, %xmm1, %xmm2` is what the assembler encodes as EVEX.
  False dependencies are broken with `vpxord` there (AVX512_128_SET0),
  which needs only VL where an EVEX `vxorps` would need DQ.

On Zen 5 `vmovsd`, `vmovss` and `vmovddup` from memory take two cycles more
latency in the EVEX form than in the VEX form. The integer moves do not, and
mixing them with floating-point arithmetic costs nothing there, so with its
tuning (`integer_scalar_evex_loads`) these loads into xmm16 to xmm31 are
`vmovq`, `vmovd` and `vpbroadcastq`. Other CPUs keep the floating-point
forms: an integer load in front of floating-point arithmetic can cost a
cycle there.

Calls clobber xmm16 to xmm31 in every x86-64 convention, and the clobber
masks of calls and of Darwin's thread-local calls say so; the allocator
counts all 32 registers in its XMM pressure bank on such targets. What is
left: instructions whose EVEX form has another name, such as `vpxor`
(`vpxord`), keep their values below 16; and one such reader keeps the whole
group of connected arguments there, where a copy in front of a reader
behind the loop would let the loop use all 32.

The allocator takes xmm0 to xmm15 first, which VEX encodes in fewer
bytes, but for values that may be in xmm16 to xmm31 too only while more
than four of them are free (`_cheaper_registers()` in x86/regalloc.py,
`RegAllocContext.cheaper_registers`). Taking them to the last left
nothing below 16 for a value only a VEX instruction reads, and the
allocator spilled one around it: libquantum's `quantum_swaptheleads`
stores and reloads a vector around each `vextracti128`
(test/x86/regalloc/evex_reserve.ll). Taking the upper registers first
everywhere avoids that as well, but every instruction that names one
costs an EVEX prefix, in functions that never run short of registers too;
the reserve changes few functions besides those that do
(doc/benchmark_log.md). Moving a value up when a VEX instruction needs its
register, rather than spilling it, costs a copy there and back, where the
reserve costs nothing.
`test/x86/regalloc/evex_registers_asm.mi` holds the assembly and
`cg.evex_registers.t` runs it on AVX-512 CPUs, with a callee that
overwrites the upper registers.

## Representation and selected operations

`x86/isel/_isel_vectors.py` selects fixed vectors with 8/16/32/64-bit integer lanes,
float/double lanes, or default-address-space pointers, and a total width of
32, 64, or 128 bits. Pointer lanes have the target's 64-bit representation;
other address spaces remain unsupported. Lane zero is in
the least significant bits of one x.vr128 value. Unused upper bits of short
vectors are unspecified. Existing XMM copies and 16-byte spills preserve all
lanes, including across calls. Phis use ordinary MIR block arguments.

A vector constant with addresses in its lanes is built lane by lane:
`_lower_constant()` in x86/isel/lower_generic.py calls `build_lanes()` of
isel/vector_constants.py, which loads the lanes that are numbers from the
constant pool as one vector and inserts the others, each the scalar constant
or constant expression of its lane. Scalar address selection supplies the
relocation and the arithmetic. A splat is one insertion and a shuffle, which
selection broadcasts. That covers a `ConstantVector` of symbols or of
expressions on them, and a GEP constant expression with a vector result, whose
lanes are the scalar GEPs of each lane's operands (`constant_lane()`). A
vector of pointers that are all numbers is the integer vector. What becomes
of other expressions on vectors: doc/vector_legalization.md, "Constants that
hold addresses". The insertions stand in the entry block, so placement keeps
them out of the loops that read the vector.
7zip's Alloc.c has `<4 x ptr>` ones as incoming values of a phi, which stay
whole in a YMM register. Each lane costs an address computation and an
insert; a constant-pool vector with relocations would be one load.

Implemented operations:

- The high halves of products of sign- or zero-extended words in dword
  lanes become PMULHW or PMULHUW, their low halves PMULLW, for whole XMM
  vectors and YMM ones with AVX2 (`word_high_product_rule()`).
- A dword product whose factors are signed words, the high word and the
  bit below it of one of them zero, is one PMADDWD (`_word_factors()`), as
  LLVM's `combineMulToPMADDWD()` takes it: its high words multiply to
  zero. Not on CPUs tuned `slow-pmaddwd`, nor in ZMM registers without
  BW. Added to another dword vector, where only the add reads it, it is
  one VPDPWSSD with AVX-512 VNNI (and VL below 512 bits) or AVX-VNNI
  (`_word_product_sum()`), on CPUs tuned `fast-dpwssd` only: elsewhere
  LLVM's machine combiner takes it apart again where its tied
  accumulator lengthens a chain. The known bits that prove the factors
  words do not see through products yet (`known_bits()`), so a product of
  a product stays PMULLD.
- Adjacent signed word products added into dword lanes become PMADDWD
  (VPMADDWD for AVX2 YMM vectors). `integer_multiply.py` matches an add of
  two multiplies of sign-extended even/odd shuffles before legalization
  loses their common source vectors, as LLVM's `matchPMADDWD_2` does.
  Commuted products and adds are accepted; zero extensions and mismatched
  shuffles are not. The sum wraps modulo i32, including four -32768 inputs.
  Covered pure nodes are removed so single-use loads can fold, subject to
  the usual state ordering and SSE alignment rules. Shared intermediates
  remain available for other users. Currently only whole XMM and AVX2 YMM
  shapes match; wider and short shapes keep ordinary legalization.
- Qword multiplies whose factors fit signed dwords use PMULDQ with
  SSE4.1, or PMULUDQ when both fit unsigned dwords, as LLVM's
  `combineMulToPMULDQ()` decides: more than 32 sign bits in both factors,
  or zero high dwords in both. Known bits establish these bounds
  (`sign_bits()` and `zero_bits()` in x86/isel/integer_multiply.py, after
  LLVM's `ComputeNumSignBits()` and `computeKnownBits()`): constants,
  extensions, shifts by constants, masks, other logic and sums, a few
  operations deep. The factors' low dwords then hold their whole values,
  so this removes cross-product arithmetic without changing their meaning.
  A power-of-two constant factor stays a shift. Other factors are
  AVX-512DQ's VPMULLQ where the CPU has it with VL, as LLVM selects it
  wherever it is legal, reading a whole-register load or constant from
  memory; LLVM's IFMA alternative on CPUs with a slow VPMULLQ
  (`TuningSlowPMULLQ`) is not done. Without it, factors without a proven
  common dword interpretation retain modulo-i64 multiplication; the bounds
  do not follow broadcasts of scalars yet, whose bits LLVM's analysis
  reads. Native dword multiplication tries its memory form before
  returning the PMULLD register form; short vectors cannot read a whole
  register from memory, and legacy SSE memory operands require alignment.
- Scalar loads inserted into vectors fold into PINSRB/W/D, INSERTPS or
  MOVLPD/MOVHPD memory forms where available. An integer load building an
  otherwise undefined vector uses MOVD/MOVQ directly, with a shift for a
  higher lane. These read exactly the scalar width; byte/word loads into
  undef retain their narrow scalar loads instead of overreading with MOVD.
  Shared or volatile reads and reads separated by an intervening effect
  retain ordinary selection. Folded reads keep their original state edge;
  AVX functions use VEX forms, including the scalar memory moves.
  A lane-0 dword/qword register insert into otherwise zero or unspecified
  constant lanes uses MOVD/MOVQ, which clears the high lanes. A byte uses
  zero extension and MOVD where PINSRB is unavailable; otherwise narrow
  register inserts retain one-instruction PINSRB/W. Zero-vector dword/qword
  memory builds also use MOVD/MOVQ directly; narrow memory inserts keep
  their exact-width PINSR forms.
- A permutation of the low or high four words of an XMM register uses
  PSHUFLW/PSHUFHW when every defined lane of the other half is unchanged.
  Short results may ignore the unused high lanes. Mixed-input shuffles,
  cross-half word choices and changes to both halves retain the general
  shuffle path. AVX functions use the VEX immediate forms. Scalar-built
  word patterns can therefore avoid both a zero vector and a constant-pool
  byte-shuffle mask, reducing constants kept live across calls. For a
  single-use lane-0 word insert, a following shuffle reads the scalar by
  MOVD and selects its known-zero word 2 for zero lanes. Word 1 may contain
  unspecified high scalar bits, so selecting word 2 avoids an explicit
  zero extension. Shared inserts, defined nonzero source lanes and scalar
  repetitions in the upper half retain ordinary selection.
- Exact-size unaligned loads/stores; 128-bit accesses use MOVUPS, shorter
  accesses use MOVSS/MOVSD. Atomic vector accesses are rejected.
- Constant vectors, splats and zero/undef/poison constants. Zero is `xorps`
  of a register with itself (`V_SET0`), all ones `pcmpeqd` (`V_SETALLONES`);
  every other 128-bit constant is a load from the function's constant pool,
  a private 16-byte aligned entry (`vector_pool_entry()`), as llc has it.
  Undefined lanes choose zero; `freeze` forwards this stable materialization.
- Packed floating add/subtract/multiply/divide, bitwise fneg/fabs, sqrt, the
  roundings with SSE4.1 (`roundps`/`roundpd` with the immediate of the
  scalar `roundsd`, doc/x86_isel.md), and `llvm.fmuladd`. With FMA, the
  latter selects the signed product/addend form, using `vfmadd213ps/pd`
  when no operand negation is absorbed. The allocator can use `231` to tie
  a dying addend. Without FMA it uses separate multiply/add, which the
  intrinsic's contract allows; `llvm.fma` is not treated as fmuladd.
  The same allocation choices cover YMM forms and folded loads: memory
  `132`/`231` forms retie the dying factor or addend, and memory `213`
  forms can swap their register factors. Both-live inputs retain the
  required copy (see `doc/x86_isel.md`).
- Funnel shifts (`llvm.fshl`/`llvm.fshr`) as LLVM's x86 lowering selects
  them (`funnel_shift_form()` in x86/isel/vector_shifts.py): a rotate of
  dword or qword lanes, both data inputs the same, is AVX-512F's VPROL or
  VPROR with an immediate where every lane has the same constant count,
  VPROLV or VPRORV with each lane's count otherwise, given VL; other
  funnels with such a constant count, of word, dword or qword lanes, are
  two shifts by an immediate and an OR with SSE2, a count that is a
  multiple of the width one input. The rest go lane by lane. A rotate's
  lane counts from a load fold into its memory form, and so do constant
  counts from the pool (`fold_constant_loads()` in x86/mutate.py), as
  llc's do. EVEX forms such as VPROLVQ's have their 256-bit memory form
  under `Z256` rather than with a `Y`; the generated `RELOAD_VECTOR_FORMS`
  records that relation (`x86/llvmtables/instruction_groups.py`).
- Packed integer add/subtract, and/or/xor, and 16-bit multiply. Bytes
  multiply as words: each half unpacked, PMULLW, the low bytes masked and
  packed back with PACKUSWB, as LLVM does. Low-32-bit
  multiplication is PMULLD with SSE4.1; without it PMULUDQ separately for
  even and odd lanes, then shuffles interleaving their low dwords.
  Low-64-bit multiplication adds the low-low product to the two cross
  products shifted left by 32. Neither needs SSE4.1.
- Dword products by a constant `2^a +- 1` or its negation are a shift and
  an add or subtract (`_multiply_by_shifts()`): one instruction more than
  PMULLD, but a latency of two cycles instead of ten (and two uops) on
  Intel's cores and three on Zen 5. `2^a +- 2^b` takes a third
  instruction, so only CPUs tuned `slow-pmulld` or with fast immediate
  vector shifts (Skylake-SP and later) do that, and SSE2, which has no
  PMULLD. LLVM decides the same, except that it negates `x * 3` for -3,
  which here is `x - (x << 2)`. A product that is one PMADDWD stays one.
- Independent constant logical word shifts on AVX2 use word products.
  A left shift keeps the low product with a power of two; a right shift
  takes the unsigned high product. The right-shift zero lanes take the
  original words through a blend. AVX-512BW with a legal register width
  uses the native per-word shift instead. Splat counts still use the
  ordinary packed shift.
- Integer truncation, zero extension, and sign extension between supported
  vector shapes. A word-to-byte truncation uses a low-byte shuffle with
  SSSE3 (joining the two shuffled halves of a YMM source), or a native
  narrowing move with AVX-512BW and VL. A signed or unsigned pack takes
  precedence where the lane bits make it exact. Other truncations first
  sign-extend each lane's retained low bits to make signed packs exact.
  Qword-to-dword truncation gathers the
  low halves with PSHUFD. Lanes whose top half and one more bit already copy
  the sign (`num_sign_bits()` of the source, isel/generic_analysis/known_bits.py),
  as compare masks narrowed to the width of the data they select do, pack
  without the shifts, as LLVM's truncateVectorWithPACKSS packs them; so do
  qwords of a YMM register that fit in a word, `vextracti128` and one
  `vpackssdw` of the dwords instead of `vpshufd`, `vextracti128` and
  `vpunpcklqdq`. Lanes whose top half is zero, by their known bits or by
  a `trunc nuw` to the narrow width, pack unsigned without the shifts
  (`packuswb`, with SSE4.1 `packusdw`), as LLVM's
  truncateVectorWithPACKUS packs them: dwords shifted right by 24 and
  truncated to bytes are `psrld`, `packssdw`, `packuswb`
  (`_top_bits()`). Extensions unpack with zero or replicated sign
  bits, or with SSE4.1 are one PMOVSX/PMOVZX to any wider lane. Where the
  lanes are a load only the extension reads, PMOVSX/PMOVZX reads them from
  memory (`_extend_load()`), as LLVM folds it; the memory operand is as wide
  as the lanes and needs no alignment. Vector legalization gives such a
  load's chunks loads of their own (doc/vector_legalization.md, step 9,
  "Loads that extensions narrow").
  With AVX-512VL (and BW for words) every truncation of an XMM or YMM
  register is one `vpmov*` instead (`_truncates_natively()`), as LLVM's
  `LowerTRUNCATE()` takes it, unless a saturating pack matches: dwords
  shifted right by 4 and truncated to bytes are `vpsrld` and `vpmovdb`.
  The qwords of an XMM register stay one `pshufd`.
- A signed i32 clamp to `[-32768, 32767]` followed by i16 truncation
  becomes PACKSSDW, in either clamp order and with commuted splat bounds.
  A tighter clamp keeps its min/max but needs no truncation shifts before
  packing; wider or nonuniform bounds retain ordinary truncation. The
  AVX2 pack works in each 128-bit half, so VPERMQ joins qwords 0 and 2
  before reading the narrowed XMM result. Concatenating two narrowed YMM
  chunks instead uses one two-input pack and one permutation, keeping the
  result in a YMM register and avoiding separate XMM halves and inserts.
  Two narrowed XMM pieces put together are likewise one pack of both
  sources instead of a pack of each and `punpcklqdq`, for such clamps and
  for lanes whose sign bits make the pack exact (`_packed_truncation()`).
  SSE2-only exact clamps may stay packed without SSE4.1 min/max when their
  single-use chain is entirely covered by the pack and has a power-of-two
  lane count of at least two; escaping intermediates and other shapes
  retain scalar legalization.
  Pure vector min/max calls shed their conservative state chain before
  selection, allowing the covered comparisons to disappear.
- Shifts by a constant splat count: left/logical-right for 16/32/64-bit lanes,
  arithmetic-right for 16/32-bit lanes. Bytes shift as words, the bits that
  cross into a byte masked off; an arithmetic shift of bytes shifts
  logically and moves the sign down with `(x ^ m) - m`, m the shifted sign
  bit, as LLVM does, and so does an arithmetic shift of qwords, which has
  no SSE2 PSRAQ; by 63, the sign in every bit, it is `pshufd` of the high
  dwords and `psrad` by 31, and AVX-512 with VL has `vpsraq`. Different
  constant counts use the variable forms below;
  two logical qword lanes without a native form shift separately and join
  with SHUFPD.
- Runtime shifts use SSE2's shared low-qword XMM count for splats of word,
  dword and logical qword counts. MOVD clears high count bits; word scalars
  are zero-extended first. A bounded walk through inserts and shuffles
  recognizes splats after splitting and concatenating legal pieces, allowing
  poison shuffle lanes while requiring every defined lane to use the same
  scalar. AVX2 uses VPSLLV/VPSRLV for dword and qword lanes and VPSRAVD for
  arithmetic dwords with independent counts. AVX-512VL adds arithmetic
  qword counts and, with BW, independent word counts. These operate on legal
  XMM/YMM pieces; wider vectors split. Ordinary single-use count loads fold
  into the AVX2 memory form, while volatile or shared loads remain explicit.
  Other byte and independent count patterns still unroll.
- Integer add/xor/and/or reductions halve the lane count using byte shifts and
  packed operations, then extract the low scalar. Add wraps at the lane width.
- Division and remainder of byte, word and dword lanes by one nonzero
  constant in every lane are LLVM's multiply-high sequences (`BuildUDIV`,
  `BuildSDIV`), with the magic numbers of `isel/magic_division.py`. Words
  take the high half with `pmulhuw`/`pmulhw`. Dwords multiply the even lanes
  with `pmuludq`, the odd ones after a `pshufd` moves them down, and put the
  high dwords together with two `pshufd` and a `punpckldq`, or with SSE4.1 a
  `psrlq` and a `pblendw`; a signed high half is `pmuldq` with SSE4.1 and
  otherwise the unsigned one minus the other factor where a factor is
  negative. Bytes widen to words, zero or sign-extended by unpacking, where
  the whole product of `pmullw` fits and its high byte is the high half; the
  quotients pack back with `packuswb`/`packsswb`. The round-down magic
  numbers of unsigned division multiply `x + 1`, saturating: `paddusw` for
  words, a compare with all ones for dwords, and bytes have room in their
  words. A remainder is `x - q * d`, the product two shifts and an add or
  subtract where `d` is `2^a +- 2^b`, as `pmulld` is slow and SSE2 has none.
  Powers of two are shifts, signed ones rounding a negative dividend up
  first, bytes by the byte shifts above. `1` and `-1` are the dividend and
  its negation. No trapping divide is emitted, so selection forwards the
  original state chain. Unsigned constant division in full ZMM qwords
  synthesizes the high half from four `vpmuludq` products. It propagates
  the low product's carry before combining the cross products so neither
  sum loses a carry. A round-down plan saturates with unsigned minimum
  and an add. Qword remainder additionally needs the DQ low-product
  instruction. Signed qword division, narrower qword pieces, and
  nonuniform divisors still fall back to scalar lanes.
- Constant-index insert/extract and fixed shuffles. Contiguous lanes of one
  source shift down with PSRLDQ; the others take the cheapest plan of
  `plan_shuffle()`, the same planner as for YMM and ZMM registers ("Shuffle
  plans" below). SSE2 has no plan for bytes and words of two sources, which
  ANDPS, ANDNPS and ORPS blend under a constant mask where every lane stays
  in place (`_in_place_logic()`), and shifts and masks else. Before
  legalization, a chain of shuffles whose lanes all come from constants or
  one scalar becomes such a blend of a splat with a constant
  (isel/shuffle_chains.py). With SSSE3, a chain of at least two operations
  on a 128-bit integer vector that each move whole bytes or clear them,
  `lshr`/`shl` by multiples of 8, `and` with 0x00/0xff bytes and
  one-source shuffles, becomes one PSHUFB of the chain's source
  (x86/isel/byte_shuffles.py), as LLVM's shuffle combine reads such shifts
  and masks as shuffles with zeroing (`getFauxShuffleMask()`). SLP-vectorized
  AES T-table rounds pick byte k of each state word in a rotated lane order
  for their gathers, `vpsrld`, `vpand` and `vpshufd` each.
  The same rule takes the outer OR of byte columns assembled into wider
  integer lanes. It traces each result byte back to one `<16 x i8>`
  source with `byte_columns()` in isel/loaded_bytes.py. This works for
  arguments too. PSHUFB can select one byte several times and set mask
  bit 7 to clear a byte. An inner OR waits for its parent so that a
  partial shuffle cannot hide the whole reconstruction. The rule leaves
  shared intermediates alone and requires SSSE3.
  With SSSE3 any
  other shuffle is a PSHUFB of each source with a constant that picks its
  bytes and zeroes the rest, or-ed together. Without it the fallback uses byte shifts, masks and ORs per lane,
  complete for the supported widths but expensive for byte/word
  permutations. A shuffle of split vectors drawing a piece from more than two
  pieces folds them in one at a time with two-source shuffles. An insert into undef or poison,
  the first half of a splat, needs no mask or blend: every other lane is
  undefined, so lane zero is the scalar's register as it is, and another lane
  the scalar shifted there or, for qwords, duplicated.
  On SSE2, a single-use chain of byte inserts in one block is collected
  into its final lane values. Adjacent bytes become a scalar word: clear
  the low byte's upper bits, shift the high byte by eight and OR them.
  `pinsrw` then replaces that word while preserving every other lane;
  an initial undefined vector can start with `movd`. Only the word's low
  bits are read, so the high byte's unused bits need no extension. Repeated
  inserts take their last value, unpaired bytes retain ordinary inserts,
  and scalar loads keep their original widths. Prolangs-C's gnugo uses this
  path on SSE2 before packed byte-to-dword conversions. SSE4.1 keeps `pinsrb`.
  `byte_pairs.mi` checks selection; `cg.byte_pairs.t` checks every byte pair,
  preserved lanes, shared intermediates, and short-store canaries.
- Equal-size vector-to-vector bitcasts, plus 32/64-bit scalar/vector bitcasts.
  Integer scalars cross between GPRs and XMM registers with MOVD/MOVQ; floating
  scalars already occupy the low XMM bits and are forwarded. Lane order, signed
  zero, and NaN payloads are preserved. Scalar i128 remains unsupported.
- Pointer-vector loads/stores, phis, constant lane insert/extract, and shuffles
  use the same qword representation as integer vectors. Pointer constants use
  ordinary scalar address selection before packing, preserving relocations.
- Integer-to-float conversions accept i32 lanes and float/double results whose
  source and destination vectors fit one XMM. Signed and `uitofp nneg` use
  CVTDQ2PS/CVTDQ2PD. Full-range unsigned-to-double adds an exact 2^32 correction
  to the signed result for lanes with the top bit set. Unsigned-to-float splits
  each integer into two 16-bit halves, converts both exactly, scales the high
  half by 2^16, and adds. Only that final addition rounds; converting the whole
  signed integer and then correcting it could round twice.
- Float-to-i32 conversions truncate toward zero. Signed conversion uses
  CVTTPS2DQ/CVTTPD2DQ. Unsigned conversion uses scalar signed-i64 conversions
  for each lane, then packs the low dwords, since every valid u32 result fits
  i64. Masking before packing keeps poison lanes from changing valid neighbors.
- Float-to-double extension and double-to-float truncation use CVTPS2PD and
  CVTPD2PS for matching lane counts whose source and destination fit one XMM.
  These ordinary conversions share the backend's default floating-point
  environment assumptions: dynamic rounding and constrained intrinsics remain
  unsupported. Integer lane widths other than i32 are not converted here:
  legalization makes byte and word lanes dwords first, and qword lanes go
  lane by lane.

Dynamic lane indices, floating-point reductions, scalable vectors, and vector
ABI arguments/results remain unsupported. The fallback below handles vector
comparisons/selects and mask computations that packed selection cannot select.
Unsupported operations still receive diagnostics.

Late combining shrinks remaining YMM and ZMM reads of repeated constant
pool entries. A standalone load can broadcast a repeated dword, qword or
128-bit tile. Dword broadcasts also cover byte and word splats without
selecting the narrower broadcast instructions. An operation that reads a
pool entry repeating a dword or qword reads it as an embedded broadcast
where it has one (below); other folded memory operands retain their
full-width read, and the pool drops entries that no longer have any
readers.

### Embedded broadcasts

With AVX-512 an instruction can read one 32- or 64-bit element from memory
and repeat it in every lane, `vaddps (%rdi){1to4}, %xmm1, %xmm0`: packed
floating-point arithmetic, minimum and maximum, multiply-adds in all their
forms, integer addition, subtraction, logic, minimum, maximum, `vpmulld`
and `vpmullq`, and the compares into a mask register. Below 512 bits it
needs VL. `broadcast_form()` of x86/embedded_broadcasts.py gives such a
form for the memory form of an instruction, the one the allocator's reload
folds use (`RELOAD_FOLDS`): its EVEX form with `b` after the operand kinds,
and of the element's width for a bitwise operation, whose VEX form names
none. Two folds share it:

- **Broadcasts from memory.** After placement, a `vbroadcastss`,
  `vbroadcastsd`, `vmovddup` or `vpbroadcastd`/`vpbroadcastq` from memory
  (selection makes those of a scalar read that splats alone read) folds
  into its only reader in its block, at the operand the reload folds name,
  or the other one where the reader commutes: not the first operand of a
  subtraction, division, minimum or maximum, whose order decides the
  result, NaNs and signed zeros included. The reader takes the load's
  place in the state chain, as a load folded at selection does, unless
  what else it reads depends on the load; so a store between the read and
  its reader stays after both. A broadcast that several instructions read
  stays in its register, and so does one that placement hoisted out of the
  loop of its reader: one register for the loop rather than a read in each
  iteration, as llc keeps it. A volatile read is not broadcast at all.
- **Repeated constants.** Late combining gives an instruction that reads a
  pool entry the embedded broadcast of its period, of 64 bits for a
  repeated dword where only that exists, when the form has the same
  operands; after allocation its registers are those of the old one.

The floating-point broadcast forms read the rounding mode of MXCSR in
LLVM's records; as for the other forms selection makes, the default
environment is assumed and that read is left out of the generated
instructions (x86/llvmtables/make_instruction_defs.py). Masked forms are
not made.

For constant-store merging, x86 supplies a 16-byte zero vector width
and, with AVX2, a 32-byte repeated tile width. The latter uses one
constant register for several stores of the same pattern. See
[Combining loads and stores](load_store_combining.md#runs-of-constant-stores)
for the state-chain and alias checks. Widening can still change the
latency of a subsequent scalar reload on CPUs with a fast path for
exact-width forwarding.

## Wide vectors

The vector MIR pass splits vectors wider than 128 bits into 128-bit pieces
and a final 32/64-bit piece when needed (`X86VectorLegalization.pieces()`);
a tail of another width is padded to the next of those widths, the vector
widened (doc/vector_legalization.md, step 7). Clang targeting AVX2 writes
256- and 512-bit vectors that selection cannot hold in one XMM register,
and without splitting each of them went lane by lane.

A lane-wise operation on split values works on chunks of lanes that fit one
piece of every vector operand: `add <8 x i32>` is two `paddd`, `sext <16 x
i8>` to `<16 x i32>` four extensions of four bytes each, `trunc <16 x i32>`
to `<16 x i16>` two pairs of truncated halves. The policy judges such an
operation at its chunk shapes, which must be legal vectors that selection
has a packed form for. Shuffles take a chunk out of a larger piece (a byte
shift, `psrldq`, the lanes above it unspecified) and put chunk results
together (`punpcklqdq` of two 64-bit halves, `punpckldq` of two 32-bit
ones). Shuffles and inserts of split vectors rewrite piece by piece; a
bitcast does where the pieces of both types cover the same bytes. Integer
add/and/or/xor reductions combine the pieces lane by lane and reduce one
register. A split load whose lanes are only extracted loads each lane by
itself, which is cheaper than a vector load and a shift and move per lane.
Building a split vector of byte or dword lanes lane by lane, an insert into
anything but poison, stays scalar on SSE2: each lane would cost a mask, a
shift and an or. Qword lanes insert with `shufpd`, word lanes with
`pinsrw`, and with SSE4.1 all integer lanes with `pinsrb/d/q` and floats
with `insertps`, one instruction each; an insert into poison, the start of
a splat, is one move. Lanes come out with `pextrw`, and with SSE4.1
`pextrb/d/q`; without it a byte is the `pextrw` of its word, shifted
right by 8 for an odd byte (`_extract_byte_of_word()`), as LLVM's
LowerEXTRACT_VECTOR_ELT takes it. An integer extension or truncation by a factor of four or
more whose chunks would be narrower than 32 bits becomes a chain of casts
by two (`_step_casts()`): `trunc <8 x i64>` to `<8 x i8>` goes through
`i32` and `i16`. An extension of a padded vector does so too on SSE2,
whose chunks then share each unpack; with SSE4.1 one `pmovsx`/`pmovzx`
per chunk extends the low lanes of its source chunk at once, also where
that chunk would be narrower than a register (`zext_in_reg`,
`sext_in_reg`, selected as the extensions they are). A load's lanes still
load one by one extended there. A `pmovsx`/`pmovzx` takes its source
from memory only where the load covers what the instruction reads, the
register's lanes at the source width: `pmovzxwd` into an XMM register
reads eight bytes, so the four of a `<2 x i16>` load stay a `movd` of
their own, as in LLVM, rather than a read past the vector.

Before these casts split a wide vector, scalar byte serialization is recovered
by `_serialized_scalar_bytes()`, implementing combinespec's
`combine.vector.serialize-scalar-bytes`: a splat of an integer word, shifted by each
consecutive byte position and truncated to byte lanes, becomes a bitcast of
the word. Native order follows the function's DataLayout: increasing byte
positions on little endian, decreasing positions on big endian. Reversing
native order adds a scalar `bswap`. The value normalization handles both
layouts before selection; x86 machine selection still requires little endian.
The `R_SERIALIZED_SCALAR_BYTES` rule is registered through `rewrites_of()`
in the x86 vector-legalization scan, but its normalization/backend contract
needs no target feature or profitability policy.

The fixed vector must contain exactly two, four or eight bytes covering
the scalar word. Every shuffle lane must select that same inserted scalar;
the inserted lane need not be zero, and either shuffle source may supply it.
Undefined shuffle lanes or counts, repeated bytes, incomplete sequences,
other permutations, arithmetic shifts and scalable vectors retain the
original path. Existing freezes stay at their definitions. New casts and
byte swaps drop source shift/truncation flags; other readers retain the
original splat and wide shifts with their own flags. The rule replaces
only the pure byte value. Consuming stores keep their width, alignment and
state position; scalar store retyping is a separate memory rewrite.

Load pieces are created on demand and shared among users. No retained piece
reads outside the original access; an unused piece can be discarded. Wide
stores cover the original byte range exactly. Piece alignment follows the
original alignment (or its data-layout default) and byte offset.

All pieces preserve the existing MIR state dependencies. Load outputs are
joined, or chained when parallel loads are disabled. Stores always remain
serial, and the last store supplies the replacement state. Volatile/atomic
splitting is rejected; supported narrow volatile accesses retain one access.

The pass memoizes `(value, piece)` results. Shuffle fallback is linear in the
number of output lanes. Insertion into Python operation lists can still be
quadratic for very large blocks; batching replacement lists is a possible
later improvement.

## YMM registers

With AVX2 a graph takes 256-bit pieces in YMM registers where all of its
operations allow it (`X86VectorLegalization.for_component()`, through the
generic `VectorLegalizationPolicy.for_component()` hook, which picks the
policy of each connected graph). The rule rests on how AVX2 defines most of
its 256-bit instructions: as two copies of the 128-bit one, each working on
its half of the register. A selection that keeps every lane in its 128-bit
half therefore means the same with the 256-bit forms of its instructions,
whatever shuffles, unpacks and packs it does inside a half: the byte
multiply's unpacks and `packuswb`, the division sequences' `pshufd`, the
compares and blends of masks. `_ymm_operation()` lists the operations whose
selection is of that kind: lane-wise arithmetic, logic and shifts, constant
division, loads and stores, mask compares and their extensions, bitcasts
between vectors and the casts between qword and pointer lanes (selection
forwards both `ptrtoint` and `inttoptr` of vectors), conversions between `i32` and `float` lanes (`vcvtdq2ps`,
`vcvttps2dq`), the native lane-wise intrinsics, and splats of a scalar
(an insert into lane 0 of an undefined vector, shuffled into all lanes;
lane 0 after an insert into another lane is an ordinary 256-bit shuffle),
which are one `vpbroadcast`/`vbroadcastss`/`vbroadcastsd`, from memory where
the scalar is loaded, and splats of a lane of a vector of at most 128 bits
(`lane_splat()`): the same from the XMM register, or from the lane's bytes
in memory where the vector is a load only the splat reads; another lane
than 0 moves down by `vpshufd`, or `vpsrldq` for bytes and words, first,
and qword lane 1 is one `vpermq`/`vpermpd $0x55` of the XMM register read
as YMM, as in LLVM. Integer add/and/or/xor reductions fold the upper half
onto the lower one with `vextracti128` and one 128-bit instruction and go
on as for 128 bits. That instruction reads the lower half where it is: an
operand of class `x.vr256` with the `sub_xmm` subregister index, the XMM
register inside the YMM one, as a 32-bit instruction reads a 64-bit register
(`_low_half()`). Every vector of the graph must be a whole number of 256-bit
pieces.

Selection works on such an operation with `X86ISel.ymm` set, from the
operation's own types (`is_ymm_operation()`): `_unary()`, `_binary()` and
the other instruction makers take `ymm_form()` of what they would emit for
128 bits, its VEX name with a `Y` before the operand kinds; constants that
are the same in each half repeat their 128 bits, and per-lane ones (a
constant vector, shift counts per lane) take all 256 (`constant_bits()`,
32-byte pool entries). Results come out in the `x.vr256` class of those
forms. YMM registers share their low register unit with the XMM register
inside, so allocation, pressure and clobbers need nothing new; what moves a
whole register does: copies are `vmovaps` of YMM registers, spill slots
hold 32 bytes, read and written by `vmovups` (16-byte aligned, as the frame
is), and the pool and loads and stores have 256-bit forms.

Vectors of at most 128 bits may share a graph with 256-bit ones: they stay
in XMM registers, and their operations are selected as without YMM. What
connects the two are conversions between a vector of at most 128 bits and
one of 256 (`_ymm_conversion()`): extensions read an XMM register
(`vpmovzx`, `vpmovsx`, `vcvtps2pd`, `vcvtdq2pd`), and the narrowing ones
write one: `vcvtpd2ps` and `vcvttpd2dq` directly, a truncation by a first
halving in each half of the YMM register (`pshufd` of the low dwords, or a
shift up and an arithmetic shift down for a signed pack, neither where the
lanes have the sign bits a pack needs), then `vextracti128` and the 128-bit
`punpcklqdq` or pack that joins the halves (`_halve_ymm()`), the rest as for 128 bits. Wider vectors convert in pieces
of 256 bits, which piece mode puts together from or takes apart into halves:
`vextracti128` takes a half out, and two halves join by `vinserti128`
(`_ymm_shuffle()`). An extension that widens four or eight times takes
quarters or eighths of a 256-bit source: `vpsrldq` of the low half read in
place, or of the upper half after `vextracti128`, then one
`vpmovsx`/`vpmovzx` to a YMM register (`_quarter()`), as LLVM's
`vextracti128` and `vpshufd`. A source that is a load loads each of them on
its own instead. So GSM's words multiplied as longs stay in YMM registers.
Truncations of qword lanes to dwords are a shuffle of the low dwords before
legalization (`truncation_shuffle_rule()`), as in LLVM's
`combineVectorTruncation()`: the even lanes of `<16 x i32>` for
`<8 x i64>`, `vshufps` and `vpermq` (below), which are cheaper than a
`vpmovqd` per half and a join. Not those of one YMM register with
AVX-512VL, one `vpmovqd`. A graph that takes ZMM pieces selects the
shuffle of the even lanes as `vpmovqd` of the ZMM register
(`zmm_truncation()`).
Before that, arithmetic with a constant whose result is only truncated
takes the truncated operands (`R_NARROW_TRUNCATED_ARITHMETIC`), as LLVM's
DAG combiner narrows binary operations under a truncation: the sums of an
unrolled loop's steps and a qword induction variable truncate the variable
once and add dwords.
Squares whose results are only truncated use the same rule: one truncated
operand supplies both factors, avoiding the cross-products of a qword
multiply when only dword results are needed. All result users must truncate
to the same type, and the narrowed arithmetic drops the original overflow
flags because they need not hold at the smaller width.

Two 128-bit values join as one `vinserti128 $1` of the upper one into the
YMM register around the lower one, an operand of `x.vr128<in x.vr256>`, as
LLVM's INSERT_SUBREG into an undefined register. `x86_combine` drops a
`vinserti128 $1` that puts back the upper half `vextracti128 $1` took out of
the same register.
Selection takes the lower half out with `vextracti128 $0` and puts one in
with `vinserti128 $0` into a zeroed register; `x86_combine` removes both, as
LLVM's EXTRACT_SUBREG and SUBREG_TO_REG need no instruction
(`_combine_low_half()` in x86/combine.py). An instruction that reads a
whole XMM register, untied, reads the copy's source in place instead, an
operand of `x.vr256<sub_xmm>`. The low quarter of a ZMM register
(`vextracti32x4 $0`) is read the same way: from zmm0 to zmm15 by a VEX
instruction, from all 32 by one with an EVEX form (x86/evex.py). A VEX instruction zeroes the upper half of
the YMM register its XMM result is in, so the value it inserts into zeros
becomes the 256-bit value itself, its result of class `x.vr256` written
through `sub_xmm`, and the instructions that read it whole read that
subregister. Such a value has a clean upper half for `vzeroupper`. CSE
compares the register classes of results too (x86/cse.py): the same
instruction with a result of `x.vr128` is no replacement for it.

Such a read stays with its value through allocation. Swapping two operands
(`CommutationInfo.commute()`) swaps their classes and subregister indices
too, so the scalar FMAs that read a broadcast's low element keep reading the
XMM register inside it whichever factor goes first. A swap or a reload fold
can put the read on a tied operand; the tied result then starts from a copy
of that XMM register, a 128-bit `vmovaps` reading `x.vr256<sub_xmm>`: the
allocator asks `make_copy()` for a copy in the tied result's class, and x86
copies a YMM value for a class of XMM registers so (`_copy_low_half()`). A
value only in memory is reloaded whole first, and a zero is copied rather
than recreated, since `vxorps` of the YMM value would write a YMM register.

An insert of a float or double into lane 0 of a 256-bit vector is one
`vblendps $1`/`vblendpd $1` (`_blend_lane_zero()`), as in LLVM, which puts
the scalar into an undefined YMM register with INSERT_SUBREG: the blend
reads the scalar's XMM register as the YMM register around it, an operand of
`x.vr128<in x.vr256>` (doc/mir_syntax.md). Neither a reload nor the scalar's
load folds into that operand, whose memory form would read 32 bytes. TSVC
s116 puts the scalar carried from the last iteration into its shifted vector
so. A dword or qword integer goes into an XMM register by `vmovd`/`vmovq`,
from memory where it is a load only the insert reads, and `vpblendd $1` or
`$3` takes its dwords, as LLVM does. Inserts into other lanes, and of bytes
and words, still build the half in an XMM register and put it back with
`vinserti128`.

The choice between YMM and 128-bit pieces estimates each shuffle by what
it builds rather than by its widest operand (`_shuffle_cost()`): its plans
(below), and narrowed, the plans of its 128-bit chunks (`_chunk_plans()`),
one instruction per 256-bit source piece its mask reads and one per 256-bit
result piece put together. A splat of one lane of a wide vector, which the SLP vectorizer
makes for GSM's products, reads a single piece of it.

An extract takes the lane out of the 128-bit half that holds it
(`vextracti128`, then as for 128 bits). A store of a lane that only the
store reads goes to memory from the half that holds it
(`select_lane_store()`), rather than shifted down first and stored with
`vmovss`, `vmovsd` or a general register: qword lane 1 is `vmovhps`, as
llc's `vmovhpd`; with SSE4.1 any other lane but the first is `extractps
$k` for a float and `pextrb`, `pextrw` or `pextrd $k` for an integer, as
llc stores them (TSVC `s128`, test/x86/vector/lane_stores.ll). The first
lane of the half is a plain store for a float and `vmovlps` or `vmovd` to
memory for a qword or dword, not through a general register. A chain of
inserts, each read only by the next, builds each half it sets in an XMM register as for 128 bits,
from that half of the chain's first vector or from nothing, and puts it in
place with `vinserti128` (`_insert_ymm()`).

Splitting makes the first vector of such a chain a 128-bit piece widened to
256 bits, its upper half undefined: `shufflevector %x, poison, <0, 1, 2, 3>`
of a `<2 x i64>`, or a shuffle of undefined pieces in the upper half
(`_widened()`). Inserts into its upper half build that half from nothing,
lane 0 by `vmovd`/`vmovq`, and one `vinserti128 $1` puts it above the
128-bit vector, which it reads as the YMM register around it
(`_insert_widened()`). Taken as a 256-bit vector, the widening alone would
cost a zeroed register and a `vinserti128` of it, and the insert a
`vextracti128` of that zero half and a `vpinsrq` into it. A splat of a lane
of the lower half of such a vector broadcasts it from the 128-bit vector
(`vpbroadcastq %xmm`), with no 256-bit value made. ecbdes's `des_encrypt`
builds the table indices of each round so; llc makes the same insert as
`vmovq`, `vpbroadcastq` and `vpblendd`.

### Shuffle plans

A shuffle of XMM, YMM or ZMM registers is selected by a plan:
`plan_shuffle()` (x86/isel/shuffle_plan.py) takes the mask, the lane width
and the features and returns the cheapest of the candidates it knows, as
LLVM's `lowerShuffle()` and its functions per type choose one. An
instruction counts two and a vector from the constant pool one
(`price()`), so one step with a table of indices is cheaper than two steps
and dearer than one. The steps are the same for every register width, less
what a width or the target lacks:

- one instruction within each 128 bits, by an immediate or none: the
  unpacks of every lane width, `vpshufd`, `vshufps`, `vshufpd`,
  `vpshuflw`/`vpshufhw`, `vpalignr`, `vpblendw`, `vpblendd`, and
  `insertps` in XMM registers;
- within each 128 bits by a constant: `vpermilps`, `vpshufb` of one input,
  or one of each input with the bytes of the other zeroed (index bit 7) and
  `vpor`; lanes of two inputs in place by `vpternlogq` with a mask, or
  `vpblendvb` without AVX-512VL;
- across them: `vperm2i128` of two YMM registers, `vshufi64x2` of ZMM
  registers, `vpermq` by an immediate, `valignd`/`valignq`, a splat of lane
  0, and by a vector of indices `vpermd`, with AVX-512 `vpermb` to `vpermq`
  of one input and `vpermt2b` to `vpermt2q` of two (bytes need VBMI, words
  BW, and XMM and YMM registers VL).

Where one step does not do it or takes a constant of indices, compositions
of steps compete:

- the input halves each result half reads put together by `vperm2i128`,
  then a step within the halves (a lane carried over from the vector
  before, TSVC s254: `vperm2f128 $0x21` and `vshufpd $5`), and the same
  with `vshufi64x2` in ZMM registers (bytes reversed without VBMI);
- a step within the halves that leaves every qword of the result in some
  qword, then `vpermq` (the even lanes of two vectors, s128: `vshufpd $0`,
  `vpermpd $0xd8`, where LLVM takes three instructions), or `vpermt2q`;
- each input shuffled and the two blended, which takes any shuffle of 32-
  or 64-bit lanes, or the inputs blended and the result shuffled;
- two `vshufps`, or `vshufps` and `vpshufd`, for dwords;
- a rotation of bytes over a ZMM register, `valignq` by whole 128-bit lanes
  and `vpalignr`;
- any bytes without VBMI: the words that hold the even and the odd ones put
  in place by `vpermw` or `vpermt2w`, and a `vpshufb` of each.

Each mask is tried at the coarsest lanes it moves together first: bytes that
move as dwords take the plans of dwords, which have more steps without a
constant.

A vector shuffle of the whole pieces of YMM or ZMM registers has a plan per
result piece. One that reads more than two pieces is the two-input shuffles
that generic legalization makes of it (`_fold_sources()`): the lanes of the
first two pieces, then each further piece into the lanes placed so far.
`_shuffle_plans()` plans each (`_fold_steps()`), so TSVC s351's interleave
of five vectors stays in YMM registers, and its gathers with it, four lanes
each from a YMM register of qword indices. For YMM registers a piece must
define lanes in its upper half (a reduction tree's steps, which leave it
undefined, only need the lower half, which 128-bit pieces give), and the
plans must be cheaper than the same shuffle on 128-bit halves
(`_halves_price()`), which wins for the interleave of two whole vectors.

Selection emits a plan step by step, each once (`_PlanEmitter`), in the
floating-point domain for float lanes (`vunpcklps`, `vblendps`,
`vpermpd`). The last operand of an instruction comes from memory where it
is a load that nothing else reads, of the whole register, and aligned for
SSE (`_foldable_load()`); blends, `vperm2i128`, `vpternlogq` and `vpermt2*`
swap their inputs for that. A step that reads one register twice
(`vpunpckldq` of a register with itself) has no such operand and becomes a
`vpshufd` of the memory (`dword_permutation()`): folding one of two reads
would load twice. `insertps` never folds, as its memory form reads one
dword and not a lane of the vector.

`test/unit/test_shuffle_plan.py` runs plans for every width and feature set
on labelled bytes against their masks; `cg.ymm_shuffle.t` and
`cg.shuffle_steps.t` run the selected code.

SSE2 alone has no plan for bytes or words that mix two inputs. Lanes that
stay in place are masked and or-ed together (`_in_place_logic()`), others
shifted and masked one by one.

No shuffle of YMM or ZMM registers is refused. One without a plan or another
form is taken by `_shuffle_by_bytes()`: for each 128 bits of the result, a
`vpshufb` of each 128 bits of the inputs that hold lanes of it, or-ed
together. Legalization works on halves before it comes to that, so this is
for shapes it did not foresee (shuffle_by_bytes_asm.mi).

### The choice between YMM and XMM pieces

Lane-wise operations and other shuffles without a 256-bit form work on
the 128-bit halves of their YMM values (`narrow_lanes()`): `vextracti128`
takes them out, `vinserti128` puts the results together. What counts
is the width of the pieces, with the padding of a widened one: a
`<14 x i16>` is a YMM register too (odd_shuffles.ll). Operations that
go lane by lane do not hold a graph back either. A graph takes YMM
registers where that is cheaper by an estimate of the instructions
(`_cost()`): one per piece, a shuffle its plan's or, without one, what
`_shuffle_cost()` counts, a narrowed operation one per half and one per
256-bit vector it takes apart or puts together; the `movmsk` of both halves
of a 256-bit mask, which `R_JOIN_MOVMSK_PAIRS` makes one, counts once.
A lane extracted at a constant index counts one, and the 128-bit chunk
holding it one more, once per vector, where selection takes that chunk
out (`_extract_cost()`): the upper half of a YMM piece
(`vextracti128 $1`) and a quarter of a ZMM one above the first
(`vextracti32x4`); the low 128 bits are read in place. Lanes taken in
different blocks, such as those of predicated stores, each take their chunk
out again, which the estimate leaves out: counted per block, the extracts
outweigh the gathers and compares that narrower pieces repeat. Counting pieces
alone made extracting every lane of a `<8 x i64>` from one ZMM register
look cheaper than from two YMM ones, although it takes three chunk
extracts to their two.
Lane inserts and extracts at a variable index go through a stack slot,
whatever the width of the pieces stored there. Other reductions and
conversions over a factor of two from a 256-bit vector keep a graph on
128-bit pieces.

YMM registers share their units with the XMM registers inside, so a value
in either takes the register from the other: evicting the one value on any
unit of a register frees it, whether that value holds the whole register,
the XMM part of a YMM one or the YMM register around an XMM one
(`_register_occupant()` in regalloc/state.py).

### Consecutive memory windows

The generic `R_LOAD_WINDOW` rule runs after vector legalization. Where a
loaded scalar and a shifted vector load form a contiguous packed window,
it can replace the reconstruction by a load if intervening explicit state
effects leave the scalar's bytes unchanged (doc/isel.md, "Consecutive
windows from loaded lanes"). Selection can then use that window as the
memory source of packed arithmetic. A scalar that no longer feeds the
window may also become single-use and fold into its other arithmetic user.
The first window of a loop can still need its register shuffle when its
prefix is a loop-carried value: the rule makes no memory assumption about
that argument. XMM/YMM availability comes from the original load's already
legalized type. Repeated reads of covered bytes are a memory-versus-shuffle
tradeoff; the transformation does not predict cycle counts.

### Stored recurrence operands

Generic store-to-load forwarding can expose a previously computed operand
of an unrolled scalar or vector recurrence. The proof follows explicit
ordinary memory histories and checks byte-address equality, including
seeded equal-step row pointers (doc/isel.md, "Forwarding values through
explicit memory states"). Selection then uses its existing FMA form
choice: a forwarded addend is a register operand, leaving a factor eligible
for the memory form. It does not reassociate arithmetic, change FMA signs
or rounding, or introduce an allocator policy.

### vzeroupper

Legacy SSE code that runs while upper halves of YMM registers are dirty pays
for it, with a state transition on older cores and a false dependency on
the upper halves on newer ones. As LLVM's VZeroUpperInserter, a late pass,
`x86_insert_vzeroupper()` in x86/vzeroupper.py, puts `vzeroupper` in front
of each call, return and tail call that some path reaches dirty
(`_dirty_points()`): the function starts clean, unless it has a YMM
argument, an instruction that writes a YMM register dirties (but the zero
idiom; an EVEX instruction writes the class of all 32, `x.vr256x`), and a call, which returns clean, or a `vzeroupper` cleans. A call,
return or tail call that passes a vector of 256 bits in a YMM register
(the calling convention does with AVX) gets none, as LLVM leaves an
instruction that uses a YMM register alone; after a call that returns one
the state is dirty. It runs after register allocation, frame lowering and
return duplication, and before block layout, which keeps the edge blocks
that receive one. The `VZEROUPPER` it inserts goes without the YMM results
that LLVM's instruction description lists: it keeps the low halves, and
nothing else of 256 bits is live across a call or a return, so it changes
no value the MIR describes.

With AVX, a vector of 17 to 32 bytes passes and returns in a YMM register
(x86/calling_convention.py). A graph of vectors with such a value at a
boundary, an argument or result of the function or of a call, takes YMM
pieces whatever they cost (`_touches_wide_abi_vector()`), so that the value
stays whole; that needs AVX2, without which the graph splits and
legalization rejects the boundary.

Dirtiness is a may property, but the instruction runs whenever its call
does. A call in a loop that writes no YMM register is reached dirty on the
first iteration at most, yet runs `vzeroupper` on every one: salsa20's
`main` stores its initial state with YMM stores and then calls the scalar
hash in a loop. Such calls are demands for the [demand placement
helper](demand_placement.md) (`_loop_entry_sites()`):

- A call reached dirty belongs to the outermost loop around it that writes
  no YMM register. The loop around that one, which does write one, or the
  function is the scope; the helper's index covers one iteration of a loop
  scope (`DemandPlacementIndex.build(..., scope)`: the scope's blocks from
  its header, without back edges and exits), so a loop nested in one that
  writes, such as enc-md5's block loop inside its message loop, is handled
  as well. A scope with entries other than its header is skipped.
- The calls of one such loop form one query. Their hull is that loop, and
  the sites are the ends of the blocks that enter it, which critical edge
  splitting provides; the helper declines a plan otherwise.
- The helper models no invalidation, and none is needed: nothing in the
  hull writes a YMM register, so a `vzeroupper` on every entry edge leaves
  the calls clean on all iterations.
- Legality: `vzeroupper` zeroes the upper half of every register, so no
  value of a YMM register class may be live at a site (`_site()`, from the
  liveness after allocation). XMM values keep their contents.
- Cost: the sites' estimated block frequencies must be lower than the
  calls', so no site goes where the calls would have run less often.
- The dirty analysis then runs again with the accepted sites as cleaners.
  A site reached clean is dropped, and a call still reached dirty, through
  a path the sites do not cover, keeps its own `vzeroupper`.

Acyclic joins also admit cleanup from the dirty side (`_join_entry_sites()`).
A second forward analysis tracks both may-clean and may-dirty facts, so a
predecessor must be uniformly clean or uniformly dirty. The join must have
both kinds, each dirty predecessor must lead only to that join, and neither
the join nor its dirty predecessors may belong to a loop. No YMM write,
cleaning call or planned cleanup may intervene before the original demand.
Each dirty predecessor gets a site only if allocated YMM liveness permits
all of them and their summed frequency is lower than the original demand's.
The ordinary dirty analysis then reruns with those sites, retaining any
cleanup still needed by another path. This can duplicate cleanup statically
while avoiding it on the clean path.

This cost compares cleanup frequency; it does not predict block layout's
extra jumps or alignment changes when an otherwise empty edge block gains
an instruction. Focused instruction-count ledgers therefore include those
effects. Joins with mixed incoming facts, cyclic dirty paths and sites with
live upper halves remain unchanged. In particular, fhourstones' recursive
`ab` needs a more general cut between YMM writes and calls inside loops;
this bounded acyclic rule does not solve that placement problem.

## ZMM registers

With AVX-512 a graph takes 512-bit pieces in ZMM registers where the CPU
uses them and every operation on vectors of 512 bits or more has a ZMM
form (`_component_policy()` in x86/isel/vector_legalize.py, after
`_ymm_policy()` has chosen between YMM and XMM pieces). AVX-512F supplies
ZMM registers. LLVM 23 accepts `evex512` in IR as a legacy feature name.
Following LLVM's `useAVX512Regs()`, `zmm_registers()` allows ZMM pieces
when the target lacks VL, the tuning allows 512-bit vectors, or the
function requires a `min-legal-vector-width` above 256, which one without
the attribute does. With VL and a narrower requirement, tuning or
`prefer-vector-width` can prefer YMM registers (doc/x86_attributes.md).
The graph's vectors of 256 bits stay in YMM registers under the rules of
the section before; ZMM pieces must be cheaper by `_cost()` than what that
chose, which they are wherever a 512-bit vector would otherwise be two
pieces.

The graph checks each instruction's additional features. Packed byte
and word arithmetic and word permutations require BW. Packed qword
multiplication and moving dword or qword mask bits to or from vector
lanes require DQ. Mask copies and spills currently use BW's KMOVQ, so
graphs that need mask registers keep narrower pieces without BW.
Bitwise vector logic can use the integer spelling with AVX-512F.

Unlike AVX2's 256-bit instructions, the AVX-512 forms selection takes work
on the whole register, lane by lane, so `_zmm_operation()` lists what has
one: lane-wise arithmetic and logic of floating-point lanes and of integer
lanes of any width (the products of words, dwords and qwords: `vpmullw`,
`vpmulld`, `vpmullq`), shifts of word, dword and qword lanes, loads and
stores, bitcasts between vectors, the floating-point intrinsics `sqrt`,
`fabs`, `fma` and `fmuladd`, integer min/max, `abs` and byte/word
saturating arithmetic, integer add/and/or/xor reductions, the conversions
between dword and floating-point lanes and between floats and doubles,
integer extensions from a vector of at most 256 bits (`vpmovsx`/`vpmovzx`,
from memory where the source is a load only they read; on Zen 5 one to four
or eight times the lane width from an XMM register in two steps, the first
into a YMM register, `widen_through_ymm`: there the 512-bit `vpmovzxbd` of
an XMM register holds back a loop whose loads miss the cache, which the
512-bit extension of a YMM register does not, though both are as quick on
their own) and truncations to one, compares whose masks are extended to their lanes, lane extracts and
inserts (at a constant index from the 128 bits that hold the lane,
`vextracti32x4`, at a variable one through a stack slot), masked loads
and stores, the 512-bit `pmaddwd` (below) and the sign bits of a mask
(below), a splat of a scalar (an insert into
lane 0 of an undefined vector that only splats read: `vpbroadcastd %ebp,
%zmm0` from a general register, `vbroadcastsd` from an XMM register or
memory), a scalar put into lane 0 of zeros, the shuffles that join two
256-bit vectors or take one apart, those that keep the low 128 or 256 bits
and take zeros for the rest (`vmovdqa` of the XMM or YMM register, which
zeroes the ZMM register above it, `zmm_zero_upper()`), those of whole ZMM
registers that have a plan (`_shuffle_plans()`, "Shuffle plans"), which
is all of dwords and qwords and with BW all of bytes and words, those that
keep every second, fourth or eighth lane
of one vector from the first, a truncation of wider lanes (`vpmovqd`,
`zmm_truncation()`), those that repeat the first 8 to 128 bits of a
vector of at most 128 bits in every unit of that width, the rest
undefined (`vpbroadcastd`, from memory where the load is just those
bits, `vshufi64x2 $0` for 128 bits, `zmm_unit_broadcast()`; openzl
decodes with a dword at the bottom of every 128-bit lane), those that
repeat any one lane of a vector of at most 256 bits
(`zmm_lane_splat()`: `vbroadcastss` after a `vpshufd`, or of the lane in
memory; a loaded pair of scale and bias is such a vector), the masked
truncating stores of 512 bits (`llvm.x86.avx512.mask.pmov{,s,us}.*.mem.512`,
`TRUNCATING_STORES`: `vpmovdb %zmm0, (%rdi) {%k1}`, unmasked under a
constant mask of every lane, the mask's `kmov` straight from the
general register), the
divisions of word and dword lanes by one constant (the multiply-high
sequences, with one `vpermt2d` for SSE4.1's `psrlq` and `pblendw` and
`vpminud` and an add for the saturating increment's compare, which would
make a mask register), unsigned qword division by one constant, gathers
with full-width data and supported indices, and the 512-bit `pclmulqdq`
and `pternlog` intrinsics. Unsupported operations on a 512-bit vector keep
the graph on smaller pieces.

Selection works on such an operation with `X86ISel.zmm` set, from the
widest vector it reads or makes (`is_zmm_operation()`): `zmm_form()` takes
the EVEX name of what it would emit for 128 bits, a `V` in front and a `Z`
before the operand kinds (`VADDPDZrr`, `VFMADD231PDZm`, `VPMOVSXWDZrm`),
`Z` for `Z128` in an EVEX one (`VPTERNLOGDZrri`), and AVX-512's names of
integer logic (`VPANDQZrr`). Constants repeat their 128 bits four times or
take all 512 (64-byte pool entries), zero is `vpxord` and all ones
`vpternlogd $255`. The forms that are not lane-wise in the 128-bit
selection have their own: a truncation is one `vpmov*` (`vpmovdw`,
`vpmovqb`, ...), and a clamp of dwords to the signed word range and a
truncation one `vpmovsdw` (`_truncate_zmm()`), where the packs of 128 and
256 bits would work in 128-bit parts; a reduction folds the upper 256 bits
onto the lower ones (`vextracti64x4`) and goes on as for 256 bits; two
256-bit vectors join by `vinserti64x4 $1` of the upper one into the ZMM
register around the lower one (`x.vr256x<in x.vr512>`); a scalar in lane 0
of zeros is the VEX move of it into an XMM register, `vmovd` or a blend
with a zeroed register, which zeroes the rest of the ZMM register: selection
puts it into zeros with `vinserti32x4 $0` and `x86_combine` makes the XMM
result the 512-bit value itself, of class `x.vr512_0_15` written through
`sub_xmm`, as it does for YMM registers.

The generated tables have the EVEX forms of 512 bits with the memory
operands `i512mem` and `f512mem`; no VEX form has ZMM registers, so each
takes the implicit registers and memory effects of its 256-bit EVEX
sibling, and with them the model of the VEX instruction: no MXCSR, the
state of loads (`model_zmm_like_ymm()` in
x86/llvmtables/make_instruction_defs.py). Their values are of class
`x.vr512`, all 32 ZMM registers: a copy is `vmovaps` of ZMM registers, a
spill slot holds 64 bytes, written and read by `vmovups` at the frame's
16-byte alignment (x86/mutate.py). A ZMM register shares its units with the
YMM and XMM registers inside, so a call, which clobbers the XMM registers,
clobbers the value. A ZMM value dirties the upper halves of the YMM
registers as a YMM value does, and `vzeroupper` goes in front of calls and
returns after one (x86/vzeroupper.py).

### Word products

PMADDWD multiplies adjacent signed words and adds each pair into a dword.
`word_product_rule()` (x86/isel/integer_multiply.py) makes it of the even
and odd products a vectorized dot product of words has, before vector
legalization splits them: the intrinsic of the widest form the target has
(`_widest_pmadd()`), the 512-bit one where ZMM pieces may be used, and
wider products in pieces of that form, their operands taken apart and the
results joined by shuffles, as LLVM's `matchPMADDWD_2()` splits them.
Whether the graph takes ZMM pieces is only known when vector legalization
decides it, and a target intrinsic must have legal types: so before it
does, `narrow_target_intrinsics()` splits a PMADDWD wider than the pieces
its graph takes into those of their width, and the choice of the pieces
counts a PMADDWD of ZMM registers as one YMM graphs can split. A graph
with a target intrinsic of 512 bits that may take ZMM pieces takes them
whatever they cost, one with one of 256 bits YMM pieces, so that only a
graph that cannot narrows its intrinsics (but see "Graphs that need wide
registers"). PAQ8p's `Mixer::p` so takes
`vpmaddwd` of ZMM registers on Zen 4, and two of YMM registers where the
CPU prefers them.

### Graphs that need wide registers

Some graphs cannot do with narrow pieces (`_needed_bits()`): those with a
vector as an argument or result of the function or of a call that lives in
one YMM or ZMM register, and those with a target intrinsic that needs its
whole vector (`_intrinsic_needs()`), because it moves lanes across the
register, as `vpermt2ps` and `vcompressps` do, or because the target has no
form of half the width. A new target intrinsic needs the width of its widest
vector unless `_intrinsic_needs()` says that it splits. So an intrinsic the
target supports never meets pieces it has no form for, whatever surrounds
it; what surrounds it has to fit instead:

- An operation without a form at that width works on chunks where it can
  (`narrow_lanes()`), of 256 bits where it has a YMM form, else of 128 bits,
  which `vextracti64x4` and `vextracti32x4` take out of the register and
  their insertions put together, as LLVM's lowering splits such an
  operation. A shuffle without a ZMM form works on 128-bit chunks, since it
  moves lanes between halves.
- The others, and those that would go lane by lane at this width but not at
  a narrower one, leave the graph (`cut_misfits()`): they become graphs of
  their own, with the operations that they alone connect to it, and choose
  their pieces freely. doc/vector_legalization.md, "Cutting a graph", has
  the method.

Without such a need, one operation that has no ZMM form still keeps its
graph to YMM pieces.

With AVX and no AVX2, YMM registers have floating-point operations and
moves only (`_avx_operation()`). A graph takes YMM pieces there only for a
target intrinsic or a vector at a function boundary, and its integer
operations are cut off into XMM pieces, `vextractf128` and `vinsertf128`
between them.

The width LLVM requires is unlimited for a function without the
`min-legal-vector-width` attribute, which Clang always writes: its
512-bit vectors are legal even where the tuning prefers 256 bits.

### Mask registers

A compare of 512-bit vectors is one AVX-512 instruction into a mask
register, `k0` to `k7`, a bit per lane: `vcmpps`/`vcmppd` with the
predicate as immediate, which has every predicate, and `vpcmp`/`vpcmpu`
for integer lanes (`compare_into_mask()`), with the second operand from
memory where it is a load only the compare reads, or the first one with
the predicate swapped. Masks stay what mask lowering makes of them
(isel/vector_masks.py), integer lanes of the compare's width, so that a
graph that takes no ZMM pieces gets what it got before; selection makes
the mask register where its readers take it:

- the sign bits of a mask of 512 bits, `bitcast <8 x i1> to i8` and what
  the reductions and `cttz.elts` make of it, are one intrinsic of the
  whole mask where ZMM registers may be used
  (`X86MaskTarget.whole_movmsk()`, `MASK_BITS`): `kmov` of the compare's
  mask register to a general register, or `vpmov*2m` of other lanes into
  one. A graph that does not take ZMM pieces takes it apart into the
  `movmsk` of each 128-bit chunk first (`narrow_target_intrinsics()`), as
  mask lowering would have made it;
- a test of those bits against zero is `kortest` of the mask register
  (`zero_test_flags()`), so TSVC s332's search compares, tests and
  branches in three instructions, as llc;
- a blend under a mask that lives in a mask register (next section), of
  data of as many lanes in any register, is `vpblendm*` with it as write
  mask (`_masked_blend()`), and data kept under one, `m & x`, a
  zero-masking move (`_masked_lanes()`);
- a masked load or store of 512 bits, of 32- or 64-bit lanes, which
  `masked_memory_legality()` keeps, is `vmovups`/`vmovupd` under the mask
  register as write mask (`_masked_memory_zmm()`), which, like
  `vmaskmov*`, leaves the memory of inactive lanes alone and does not
  fault on it: a load zeroes those lanes, or merges into its pass-through
  where that is neither zero nor undefined, without the blend `vmaskmov*`
  needs; TSVC s253 so takes llc's loop; a constant mask comes through a
  general register (`movabs`, `kmovq`);
- a masked load of more than 64 bytes under a constant mask that only
  shuffles of its active lanes read, as the loop vectorizer reads one
  field of interleaved records (folly's F14VectorMap iteration), is
  gathered on a CPU with VBMI before the masked loads are expanded
  (x86/isel/masked_byte_gather.py): a `<64 x i8>` masked load of each 64
  bytes that hold an active lane, `vmovdqu8` under the mask register, and
  two-source shuffles of those, pair by pair (`vpermt2b`), as LLVM's
  lowering makes it; a graph that does not take ZMM pieces expands those
  loads again (`narrow_target_intrinsics()`);
- a mask that is the bits of an integer, `bitcast i64 to <64 x i1>` as
  intrinsics code makes an `__mmask64` one, is one intrinsic of the integer
  (`X86MaskTarget.from_bits()`, `MASK_LANES`): `kmov` of the integer into
  a mask register, which a reader that takes the mask register reads
  directly, `vpmovm2*` of it for one that takes lanes. Its vector has 512
  bits where ZMM registers may be used, 128 or 256 with VL, and the lanes
  the widest that a reader of the group takes: a mask of eight lanes is
  `<8 x i64>` for qwords and `<8 x i32>` for dwords, so that it does not
  ask a graph of YMM registers for ZMM ones. Without DQ there is no
  `vpmovm2d`/`vpmovm2q`, and the lanes are bytes or words. A graph whose
  pieces are narrower expands it as LLVM does without mask registers
  (`_narrow_mask_lanes()`): the integer's bytes spread over the lanes, each
  lane's bit tested by `and` and `pcmpeqb`. A reader that takes the mask
  register of those lanes at another width, or of their first ones as clang
  makes an `__mmask8` of four lanes, takes the `kmov` too
  (`_same_mask_lanes()`). A mask of an integer's bits whose lanes are only
  extracted stays `<N x i1>`: bit tests of the integer;
- compress and expand (x86/isel/compress_expand.py), the register forms
  `llvm.x86.avx512.mask.{compress,expand}` and `llvm.masked.expandload`
  and `llvm.masked.compressstore`, read their mask in a mask register, as
  `vpcompress*`/`vpexpand*` or `vcompressp*`/`vexpandp*` with it as write
  mask: mask lowering gives them the mask at the data's lane width
  (`X86MaskTarget.mask_argument()`, also for a constant mask), and vector
  legalization keeps them on pieces of their own width, which they cannot
  be split into: bytes and words need VBMI2, and 128 and 256 bits VL. A
  mask that stays `<N x i1>`, as one that a function returns, is extended
  for them lane by lane (`extend_mask_arguments()`), and a graph with a
  vector of 512 bits among them takes ZMM pieces whatever else it holds.
  `require_compress_expand()` refuses the calls without an instruction,
  among them 512 bits in a function that prefers 256 and whose
  `min-legal-vector-width` does not ask for more: LLVM stops there too.
  Zen 4 runs the compressing stores from microcode, so they compress into a
  register there and store under a second mask of as many low bits as the
  first has set, `pext` of it by itself (`compress_through_register`);
- other readers of the mask's lanes take them from the mask register with
  `vpmovm2*`.

Each compare makes its mask register once, in its own block
(`X86ISel.mask_registers`): a test of any lane in a loop and the search
for the first lane after it share it. Mask registers are of the classes
`x.vk1` to `x.vk64`, by lanes; copies are `kmovq`, a spill slot holds 8
bytes (x86/mutate.py), and calls clobber them all (`CALL_CLOBBERS`).

### Groups of masks in mask registers

Whether a mask is selected as lanes or into a mask register is decided for
all masks connected with it at once (x86/isel/mask_groups.py), those it is
made of and those made of it by lane-wise casts and by the logic of masks:
a mask computed both ways would cost more than either. In mask registers

- a compare of vectors of any width writes one directly, whatever its
  predicate, and a cast to another lane width is the same register;
- logic of masks is `kand`, `kor`, `kxor` and `knot`, and `kandn` for an
  `and` with a complement (`mask_group_register()`);
- a blend and an `and` with data read the register as write mask; any other
  reader takes the lanes with one `vpmovm2*`.

The group goes there where that takes fewer instructions (`_saves()`). What
it saves are the `vpmovm2*` of the compares of 512 bits, the extensions and
truncations of masks, and the second instruction of a compare that has no
packed form. What it costs are constant masks, which come through a general
register, the lanes for other readers, an `and` that would read its data
from memory, and logic, which `vpternlog` takes two operations at a time
as lanes. A complement that is not part of a blend or of an `and` of masks
counts too: groups with long logic are shorter in mask registers, but
slower where that makes one chain of `k` instructions. A single compare of
lanes as wide as the data thus stays a packed compare and a variable blend.
A group with a member that has no such form, as a shuffle of masks, a block
argument or a load, stays lanes, and so does one of more than seven
compares, as many as there are registers that can be write masks. The forms need BW, DQ and VL; a CPU without all of them
keeps masks as lanes between their readers.

### Bit tests into mask registers

A compare of integer lanes with zero into a mask register is `vptestnm` for
equal and `vptestm` for not equal (`_tested_for_zero()` in
`x86/isel/_isel_vectors.py`). They test the bits two vectors have in common,
so they take the operands of an `and` that only the compare reads, and need
no register of zeros. Any other vector is tested against itself, but for a
load, which `vpcmp` reads from memory. Only a vector of zeros makes such a
test: `(x & 12) == 12` stays an `and` and a compare.

These and `vpcmp` read their second operand from memory, a spilled value or
a constant of their block among them, and a constant that repeats 32 or 64
bits as `{1toN}` (`x86/constant_broadcasts.py`).

## Gathers

`isel/gather.py` forms the generic gather, vector legalization splits it,
and `x86/isel/_isel_gather.py` selects it. Gathers on other CPUs are
expanded lane by lane. The AVX2 gather intrinsics
(`llvm.x86.avx2.gather.*`) are the generic gather of their base, index,
sign-bit mask and scale from the start (x86/isel/gather_intrinsics.py),
whatever the tuning.

### When a gather is kept

LLVM's x86 target keeps `llvm.masked.gather` where `isLegalMaskedGather()`
allows it. That is with AVX-512, or with AVX2 on a CPU that has fast
gathers (`TuningFastGather`: Skylake and later, Alder Lake, Raptor Lake),
unless its tuning prefers to avoid them (`TuningPreferNoGather`). The
AVX-512 case does not require `TuningFastGather`, as LLVM's `supportsGather()`
explicitly admits it.
Unlike LLVM's EVEX selection, our AVX-512 exception requires at least a
full XMM register of data. This keeps a vector table lookup in vector
registers instead of extracting its indices and repacking its results,
including where the next lookup depends on vector arithmetic. Less than
an XMM of data still needs fast-gather tuning.
The lanes must be float, double, i32, i64 or pointers, and there must be more than
one; we also require a power of two of them. ScalarizeMaskedMemIntrin
expands every other gather, as we do. The target answers this through the
legality hook of `rewrite_masked_memory()` (`MaskedAccess`, x86's
`_legal_gather()` in `x86/isel/memops.py`), with these rules.

The gather selector uses AVX2 forms and vector masks for narrow pieces
and EVEX forms and opmasks for full-width pieces. Zen prefers narrower
pieces when a gather component consumes an entire wide vector through
scalar lane stores, as when scalar lowering expands a scatter. The
narrower schedule can begin processing and storing one half while the
other gather is in flight. Packed consumers still use the normal width
cost, and a required wide intrinsic keeps its width. This test considers
extracts from packed data vectors. Extracts from masks or scalarized
lane types do not count as stores of a wide vector.

### The generic form

A gather is kept as the generic operation `g.gather [align=A, scale=S]
%base, %index, %mask, %passthru, %state`, which gives `%value, %state`. It
corresponds to LLVM's `MGATHER` node: lane `i` loads from `base +
sext(index[i]) * S`. `%base` is a scalar pointer, or null for none.
`%index` is a vector of i32 or i64 lanes. `rewrite_masked_memory()` forms it
from a kept call by taking the pointer vector apart through its chain of
GEPs, as SelectionDAGBuilder's `getUniformBase()` and CodeGenPrepare's
splitting of GEPs do, but for any number of indices. Constant-expression
vector GEPs participate in the same decomposition: scalar symbols and
lane offsets become the gather base and index without materializing a
vector of absolute row addresses.

- Scalar parts become the base: the base pointer, scalar and splat
  indices, struct offsets. A GEP of a GEP of the pointer vector, such as
  loop_unroll's `gep i8, <8 x ptr> %p, i64 4`, adds to them.
- A single vector index whose stride is 1, 2, 4 or 8 becomes `%index`
  itself, and its stride the scale. Where the index is `sext <N x i32>`,
  the dword vector is used instead: the dword forms carry eight lanes in
  one YMM register (`vpgatherdd`), where qword indices need two.
  The same applies to `zext nneg <N x i32>`: negative source lanes are
  poison, so sign extension agrees with zero extension on defined lanes.
  Known sign bits also permit truncating a wider index when sign extension
  of its low dword reproduces the original value. This covers masked byte
  indices without an explicit `nneg` promise. An unrestricted unsigned
  i32 index must remain a qword: its bit 31 is data, not a sign bit.
  Choose the width while forming `g.gather`, before vector legalization
  fixes the register pieces. The selector picks its gather form from that
  index type; narrowing after splitting would retain the unnecessary
  extensions and could miss the wider dword-index chunks.
  A difference of two zero-extended integers narrower than i32 also fits
  a signed dword index. Its extensions and subtraction stay in i32;
  arbitrary unsigned i32 differences still require qword indices.
  When the final index is known to fit a signed dword, one-use additions
  and ANDs with constants can follow the truncation. Unrolled gathers
  can share the truncation of the induction value and step it in dwords.
- Other vector indices are summed as i64 byte offsets, with scale 1.
  Polybench's column walks are like this: lu's `[2000 x double]` rows give
  `%v * 16000`.
- A pointer vector that is no GEP of a scalar base gets no base. Its
  pointers become integers and serve as the index.

A gather under a variable mask stays a call until the mask pass has given
the mask the lane width of the data, as it does for masked loads and
stores (`isel/vector_masks.py`, `set_masked_mask()`).
`lower_masked_memory_masks()` then forms the gather with that mask, whose
sign bits say which lanes load, or expands it where the mask stayed
`<N x i1>` because its other readers go lane by lane.
When a full-width gather of dwords reads two joined halves of a qword
comparison, selection joins their opmasks with `kunpckbw`. The halves
stay in mask registers across the change of lane width. If another masked
memory operation uses the same vector mask, selection shares its packed
opmask. Allocation can copy it for the gather's destructive operand.

### Legalization

A gather works lane by lane on `%index`, `%mask`, `%passthru` and its
result, and treats `%base` as a scalar. A split gather becomes gathers on
the chunks of lanes that fit one legal piece of every operand
(`chunk_lanes()`). Each chunk reads from the call's state, as the pieces of
a split load do, and their states are joined. With YMM pieces, a
`<8 x i32>` result with an `<8 x i64>` index makes chunks of four lanes:
an XMM result from a YMM index (`vpgatherqd`, as llc does in
loop_unroll). A gather is never unrolled: unrolling it would take the lane
expansion that `rewrite_masked_memory()` owns. For the YMM choice, a 256-bit
gather is worth its register.

### Selection

The form follows from the element and index width:

| Data | i32 index | i64 index |
|---|---|---|
| double | `vgatherdpd` (2 lanes from XMM, 4 from XMM into YMM) | `vgatherqpd` XMM, YMM |
| float | `vgatherdps` XMM, YMM | `vgatherqps` (2 or 4 lanes into XMM) |
| i32 | `vpgatherdd` XMM, YMM | `vpgatherqd` (2 or 4 lanes into XMM) |
| i64 | `vpgatherdq` | `vpgatherqq` |

A full ZMM of dword data with dword indices, or qword data with dword or
qword indices, uses the EVEX gather with an opmask, and so does, with VL, a
YMM of dword data with a ZMM of qword indices, in a graph that needs ZMM
registers for something else; otherwise that is two gathers of four lanes
(`gather_wide_index()`). The destination stays
tied to its pass-through and early-clobbers the index, including aliases
between ZMM and the lower register holding dword indices. The opmask is
tied to its writeback, so any other use keeps its own copy. Constant masks
clear the inactive lanes explicitly. The AVX-512 floating forms use the
same address and mask model. The target needs BW for mask copies and
spills and DQ to pack an arbitrary data mask.


- **Operands.** The destination is tied to the pass-through operand. The
  mask is tied to a second result, since the instruction clears it as
  lanes complete. The instruction faults unless destination, mask and
  index have three registers, and LLVM marks both results early-clobber.
  So do the generated instructions (`WriteRegister.early_clobber`,
  x86/llvmtables/make_instruction_defs.py): the allocator keeps such a
  result out of the register of every operand but its tied one and gives
  the tied operand a copy where another operand reads the same value
  (doc/mir_verify.md), also where the value is in no register and has to
  be restored or made again first. The tie alone does not do that. Selection copies
  an input that is the same generic value as the index, but two of the
  three can become one value behind its back: the zeros of an unused
  pass-through are the zeros of the index of a broadcast address, by
  selection's sharing of constants or by CSE.
- **Pass-through.** Where the pass-through is poison or undef, or the mask
  is all ones, it is a zeroing idiom (`vpxor`), as LLVM does, so that the
  destination does not depend on the register's previous value. Otherwise
  the pass-through value starts the destination, and the lanes the mask
  turns off keep it: no blend.
- **Mask.** A mask of all ones is a `vpcmpeqd` for each gather, because
  each gather clears its own. The lanes of the register a form ignores,
  the upper half of `vgatherqps`' XMM mask, are set too, so that a mask of
  all ones stays the idiom. Another constant mask is a pool constant with
  the sign bit of each active lane set. A variable mask is the register as
  it is, copied by register allocation where it lives on; for a gather of
  two dword lanes from the four a dword-index form loads, `vmovq` first
  clears the mask's other two lanes.
- **Address.** The address is a VSIB one: a base register, the index
  register, the scale and a displacement (`XMMIndexAddress`,
  `YMMIndexAddress` in `x86/operands.py`). VSIB has no RIP-relative form,
  so the address of a global base takes a `lea`, which placement hoists. An
  add of a splat constant to the index becomes the displacement: always for
  i64 lanes, and for i32 lanes only where the add does not wrap (`nsw`),
  since the hardware sign-extends the lane first.

`test/x86/vector/gather.ll` has a function for each form;
`gather_masked_memory.mi` shows how they are formed, `gather_asm.mi`
their assembly, and `cg.gather.t` runs them against llc's results.

### Address arithmetic around gathers

About half of what Polybench executes beyond llc is per-lane address
arithmetic. Generic rewrites before selection take care of it, whether
the gather is kept or expanded:

- `(x + c1) * c2` becomes `x * c2 + c1 * c2` (`_distribute_multiply()` in
  `isel/generic_rewrite.py`, as in LLVM's DAG combiner). lu's four gathers
  of `%v`, `%v + 4`, ... then share one multiplication, and their
  constants become displacements: `64000(,%ymm7)` in llc's code.
- `(x + c1) + c2` becomes `x + (c1 + c2)` (`_combine_constant_adds()`).
  Its scalar counterpart for a repeated variable step, `(y + m*s) + n*s`
  to `y + (m+n)*s`, is `_combine_repeated_adds()`
  (doc/strength_reduction.md, "Relation to the rest of the backend").
- When a gather is expanded, vector legalization unrolls the vector
  induction variable into one loop-carried argument per lane.
  `_merge_offset_arguments()` replaces lanes that always differ from the
  first lane by a constant with `first + k`, as LLVM's IndVarSimplify
  folds congruent induction variables. The loop then carries one counter,
  and the lanes' addresses become displacements from one multiplication.

## Masks

`isel/vector_masks.py` runs before the legalization above and gives each
`<N x i1>` mask the integer lanes packed compares make: all ones where the
compare holds, zeros where not, as wide as the compare's operands (`<8 x
i32>` compares make `<8 x i32>` masks). Masks joined by mask operations form
a group; a group is rewritten where everything that makes or reads one of
its masks has an integer form, as LLVM promotes masks to the compare's
result type:

- The compare stays and is read only by a `sext` to its own width, which
  selection takes as the compare itself (`select_mask()`): `pcmpeqb/w/d/q`
  and `pcmpgtb/w/d/q`, operands swapped for less than and the result
  inverted for the negated predicates (`pxor` with all ones from `pcmpeqd`
  of a register with itself). Equality commutes to put a foldable load on
  the memory side; signed order folds only its legal source after operand
  swapping. The folder uses the source-vector width, since the logical
  result's i1 lanes do not describe the memory access. Short vectors cannot
  read a whole XMM register. Single-use, state, volatile/atomic and alignment
  checks are the ordinary packed-load checks. Legacy SSE memory compares
  require alignment; with AVX their VEX memory forms allow unaligned reads.
  Unsigned order is signed order where both operands have the same sign: the
  compare carries `samesign`, or the sign bits are known to be clear, also
  as the result of `llvm.fabs`. Otherwise bytes, and with SSE4.1 words and
  doublewords, compare through the minimum: `x <= y` is `x == min(x, y)`,
  `x >= y` is `x == max(x, y)`, and a strict compare with a constant is one
  of these with the next constant, or plain equality below 1 and above the
  greatest value but one (`_compare_by_minimum()`). What is left flips the
  sign bit of each lane of both operands first, a constant operand at
  compile time. Comparing
  qwords needs SSE4.1 for equality and SSE4.2 for order; without them the
  group stays `<N x i1>` and its compares go lane by lane. Floating-point compares are `cmpps` and
  `cmppd` with the eight SSE predicates, operands swapped for the other
  orders, `ueq` and `one` from two compares.
- `and`/`or`/`xor` of masks are the same on the integer masks; a `select`
  of masks and a `select` of data are blends `(m & a) | (~m & b)`, `andps`,
  `andnps` and `orps`, simpler where an operand is all zeros or all ones; a
  mask of another width first changes width with integer `sext`/`trunc`,
  which keep lanes all ones or zeros. Floating-point data blends as
  integers of its width. A select under a constant mask takes the operand
  where all lanes agree.
- `zext` of a mask is `m & 1`, `sext` the mask; an `extractelement` the lane
  truncated to `i1`; a `trunc` to a mask `0 - (x & 1)`.
- A `bitcast` of a mask to `iN` and the `or`, `and` and `xor` reductions read
  the lanes' sign bits: `movmskps` for 32-bit lanes, `movmskpd` for 64,
  `pmovmskb` for bytes and for 16-bit lanes truncated to bytes, on each
  128-bit chunk, put together with shifts and ors, each pair of chunks in
  32 bits first. Where the pair's vector stays whole in a YMM register,
  `R_JOIN_MOVMSK_PAIRS` makes it one `vmovmskps`/`vmovmskpd`/`vpmovmskb`
  of that register after legalization, as LLVM's `combineBitcastvXi1()`
  does with AVX; the masks are made before legalization decides between
  YMM registers and halves. `or` tests for any bit,
  `and` for all, `xor` takes the parity of the count. An `or` or `and`
  reduction of a mask wider than a register first combines its chunks with
  `por`/`pand` and takes the sign bits once.

Masks that are only extracted lane by lane, as masked loads and stores
expanded into branches read theirs, stay `<N x i1>`: a scalar compare per
lane is cheaper than a packed one and a shift and move per lane, unless
another mask of their graph becomes integer lanes. Masks whose every reader
is a select or extension feeding only operations that unroll stay `<N x i1>`
too (`_lane_bound_masks()`): a select per lane beats an integer blend per
lane. A shared mask with a packed reader still promotes: a first-set-lane
reader must not scalarize the compare and bitcast used to test for a match
in a hot search loop (`cttz_shared_mask.mi`). `cttz.elts` itself reads the
mask's bits like such a bitcast, so the `movmsk` of a search loop's test
serves its count as well (`first_match_loop_asm.mi`).
Each group is decided on its own (doc/vector_legalization.md, step 8).
This analysis also queries scalar readers of extracted lanes, including
void calls such as `llvm.assume`. Call legality uses the declared return
type to recognize vector min/max intrinsics; a call can have no data result,
or no results at all, so inspecting its first MIR result is not sufficient.
With SSE4.1 selection makes a blend one variable blend, whose mask goes in
XMM0, and with AVX its VEX form, where it sees that the mask's lanes are all
ones or all zeros (`is_mask()`: compares, their logic, integer casts and
shuffles, constants of such lanes). As LLVM selects VSELECT, dword lanes
take `blendvps`, qword lanes `blendvpd` and narrower ones `pblendvb`; they
read only each lane's or byte's sign bit. The masks of split
vectors are split as their compares' operands are.

## What still goes lane by lane

Vector legalization takes no graph apart as a whole any more
(doc/vector_legalization.md); an operation goes lane by lane where the
policy says so, or where its neighbors do and converting would cost more.
What the policy unrolls is in the operation table below; the reasons are
selection's, which has no packed form for them yet.

An inventory of the IR clang writes for the benchmark set with
`-march=native` (doc/benchmark_log.md, 2026-10-11, has the counts) found
what took the old scalar fallback, in this order of weight: wide lane-wise
arithmetic, conversions, shuffles and splats of 256- and 512-bit vectors,
split into pieces now; `<N x i1>` masks, packed compares and blends now
(above); runtime shifts now kept packed where the ISA has a form (above),
with other count patterns and vector GEPs still unrolled; and
division of vectors by constants, packed multiply-high sequences for one
divisor in all lanes now.

Some vector intrinsics expand into other vector operations before any of
this, as LLVM expands them before type legalization
(`isel/vector_intrinsics.py`): floating-point `llvm.vector.reduce.fadd`
and `fmul`, which take a start value, with `reassoc` by adding the upper half
of the vector to the lower until one lane is left, and the start value last
unless it is neutral (-0.0, or +0.0 with `nsz`, and 1.0 for a product);
without, into one `extractelement` and step per lane in lane order, as
ExpandReductions' ordered reduction does; and `llvm.experimental.cttz.elts`, the
vectorizer's search for the first lane of a compare that holds
(Stanford/Puzzle, TSVC's Searching), into `llvm.cttz` of the mask's bits:
the mask bitcast to one bit per lane, zero-extended to 32 bits with the bit
above the lanes set, unless a zero mask is poison, then counted with
`tzcnt` or `bsf`. The bitcast takes the sign bits with `movmsk` as above,
which the loop's test for any matching lane shares, and the compare and its
mask stay packed. LLVM expands it as SelectionDAGBuilder does, a select of
the lanes' numbers counted down from the number of lanes under the mask, an
unsigned maximum reduction and a subtraction, which we keep only for masks
of more than 32 lanes other than 64: after the loop, LLVM's x86 code packs
the compare down to bytes and takes the maximum with a `cmov` per lane.

Beyond these, quality work on what is packed: SSSE3 `pshufb` and the
unpack/pack idioms for shuffles, SSE4.1 `pmovsx`/`pmovzx` for extensions,
and building a vector from lanes by word pairs and `pinsrw` on SSE2, as
LLVM's `LowerBUILD_VECTOR` does, where an operation next to an unrolled one
reads its lanes put together.

## Type and operation actions

The tables x86 gives vector legalization (doc/vector_legalization.md). They
follow LLVM's X86ISelLowering where it applies to what selection does.

Types, by width and element:

| Type | Action |
| --- | --- |
| 128 bits of `i8`/`i16`/`i32`/`i64`/`float`/`double`/`ptr` | legal (XMM) |
| 32 and 64 bits of such lanes (`<2 x float>`, `<8 x i8>`) | legal, in the low lanes of an XMM register; LLVM widens them to 128 bits, which is what selection does in effect |
| 256 bits with AVX2 | YMM pieces where the graph is cheaper so, shuffles of two pieces per result piece by a plan of cross-half permutes and steps within the halves (`plan_shuffle()`), the columns of a transpose as interleaves within the halves and `vperm2i128` across them (`_column_lanes()`, `interleave_lanes()`), operations without a 256-bit form on halves (`narrow_lanes()`); LLVM makes them legal with AVX and splits integer operations into halves without AVX2, which can follow |
| 512 bits with AVX-512 where the CPU uses ZMM registers (`zmm_registers()`) | ZMM pieces, shuffles by the same plans, where every operation on them has a ZMM form (`_zmm_operation()`) and the graph is cheaper so; LLVM makes them legal there |
| wider, or 256 and 512 bits without those features | split into the widest legal pieces |
| a tail of another width, an odd lane count (`<3 x float>`, `<6 x i8>`) | widened to the next legal width |
| under 32 bits (`<2 x i8>`, `<2 x i16>`) | widened to 32 bits |
| `<N x i1>` | promoted to the lane width of the compare that makes it, by the mask pass |
| lanes of another integer width (`i24`) | lane by lane, scalar legalization promoting each; LLVM promotes the vector |
| lanes over 64 bits | scalarized |

Operations on legal types are legal where selection has a packed form
(`X86VectorLegalization.operation_action()`). The others:

| Operation | Now | Next |
| --- | --- | --- |
| target intrinsics (`llvm.x86.*`) | legal; an error on an illegal type; `pshufb`, `pmulhuw`, `pmulhw` and `pblendvb`, AVX2's of 256 bits too, are one instruction (`TARGET_INSTRUCTIONS`), and so are the packs, PSADBW, horizontal sums, shifts by an XMM or i32 count, variable permutes, `blendvps`/`blendvpd` and PTEST/VTEST of 128 and 256 bits (`SIMD_INTRINSICS`, x86/isel/simd_intrinsics.py), never unrolled or narrowed, as well as `pclmulqdq` (`CARRYLESS_MULTIPLY`), `pternlog` (`TERNARY_LOGIC`) and AES-NI with VAES (`AES_INSTRUCTIONS`) of 128 and 256 bits, and of 512 bits in a graph of ZMM pieces, which such a call asks for; the 512-bit PCLMUL and ternary logic calls split before vector legalization where the target keeps to YMM registers, and in `narrow_target_intrinsics()` for a graph that takes narrower pieces (x86/isel/wide_intrinsics.py); `lddqu` becomes a load first (x86/isel/memops.py); a YMM form keeps their graph in YMM pieces; a PMADDWD wider than its graph's pieces is split into theirs first (`narrow_target_intrinsics()`) | others split the same way |
| element-wise intrinsics but `sqrt`, `fabs`, `fmuladd`, the SSE4.1 roundings, SSSE3 integer `abs`, supported integer min/max and byte/word saturating arithmetic | unroll; dword saturating arithmetic, and qword with SSE4.2, expanded | qword saturation without SSE4.2 through dword compares; `abs` of qwords and without SSSE3 as sign mask, `pxor`, `psub` |
| reductions | add/and/or/xor packed; power-of-two products and integer min/max with a packed step as a shuffle tree; the rest unroll | other lane widths and reduction shapes |
| shifts by variable or differing counts (no AVX2) | unroll | shifts by each splat count, blended, as LLVM |
| division by a variable or by differing constants | unroll | per-lane magic numbers |
| conversions to or from integer lanes other than `i32` | byte and word lanes through `i32`; qword lanes unroll | qwords as LLVM's sequences without AVX-512 |
| qword compares without SSE4.1 (equality) or SSE4.2 (order) | unroll | dword compares and shuffles, as LLVM does |
| vector GEPs | unroll | vector `ptr_add` and `mul` |
| `extractelement`/`insertelement` at a variable index | through a stack slot | with SSE4.1 an insert of float/double lanes as a select of a splat, as LLVM |
| masked loads and stores | with AVX, legal on a power of two of whole XMM registers of 32- or 64-bit lanes (`vmaskmov*`), split into the pieces' width; with VBMI in ZMM pieces, wide byte loads under a constant mask that shuffles read gathered by `vmovdqu8` and `vpermt2b`; the rest expanded before legalization | short ones widened, as LLVM does |
| gathers | when native gathers are profitable, kept as `g.gather` and split into supported widths, including full ZMM forms; otherwise expanded before legalization (`rewrite_masked_memory()`) | |
| scatters | AVX-512 constant masks with qword indices | variable masks and narrower indices |

### Scatters

Legal constant-mask scatters with several active lanes become `g.scatter`
with a scalar base, a packed qword index, the stored vector and a state
operand. They share gather's address decomposition and use a bitset in the
operation's properties. Vector legalization splits matching lanes of the
data and index, shifts the mask for each piece, and chains the stores from
low to high lanes. A graph that must scalarize makes stores in that same
order.

Selection uses `vpscatterqd` or `vpscatterqq` on targets with AVX-512F, BW
and VL. The vector index is part of a VSIB address. The hardware clears the
mask, so the opcode ties the mask input to its write-back result. Repeated
and overlapping addresses retain the store order required by LLVM. BW is
needed for the allocator's mask copies and spills.

The scatter intrinsics of immintrin.h take a variable mask, dword or qword
indices and dword or qword lanes (x86/isel/scatter_intrinsics.py). They stay
calls through legalization, since `g.scatter` has constant masks only.

Zen tuning scalarizes these scatters. Measurements on Zen 4 and Zen 5
favor explicit lane extracts and stores in the hot loops where we tested
both. LLVM admits native scatter on both CPUs and its vector cost uses a
common AVX-512 overhead plus a per-lane store cost. Other tunings keep
native scatter where the existing feature and operand checks allow it.
Masked contiguous loads and stores have their own legality policy.

## Validation and future quality work

Execution tests exercise arithmetic, bit-preserving lane operations, short and
wide memory accesses, loop phis and XMM values surviving calls. The benchmark
runner checks the real native-optimized LLVM inputs against their reference
outputs; measurements belong in `doc/benchmark_log.md`.

Packed floating add, subtract, multiply and divide, integer add, subtract and
16-bit multiply, and the bitwise operations read a loaded 128-bit second
operand from memory, taking a loaded first one there where they commute
(`PACKED_MEMORY_FORMS`); a packed multiply-add reads a loaded
addend or multiplicand, as the scalar one does. Only a whole 16-byte vector
folds, and without AVX only an access aligned to 16, since SSE memory operands
fault otherwise; the VEX forms of AVX functions take any alignment.

With SSE3, a splat of lane 0 of 64-bit lanes is `movddup`, which unlike
`shufpd` is not tied to an input that may live on. Scalar loads with
lane-zero splat users are selected together with those users
(`select_splat_load()` in `_isel_vectors.py`). The widest supported splat
determines the memory instruction: `movddup` for XMM doubles, AVX
`vbroadcastss` for short/XMM floats, and `vbroadcastss` or `vbroadcastsd`
for YMM values. Integers take `vpbroadcastb` to `vpbroadcastq` with AVX2,
and with AVX alone the floating-point forms of 32 and 64 bits, `vmovddup`
for an XMM qword; bytes and words need AVX2, and SSE keeps `movd`/`movq`
and a shuffle, as llc does. An integer's scalar users need a general
register, so an integer load broadcasts only where splats are all that
read it. A short vector may leave the unused register lanes filled
with the same scalar; its memory stores still use only the LLVM width.

The broadcast reads exactly the original scalar bytes and retains the
load's input and output state. This handles loads selected first through
an intervening store or call, as well as shared scalar/splat readers.
The load dominates its uses, so a successor-block narrow splat can use
the same value. Widening to YMM requires a splat in the load's own block.
A wide splat used only on another path stays at that use; otherwise a
cold vector path can force low-half extracts in hot narrow paths.
The selector maps each splat to the vector result and scalar users to
its low XMM half. Existing low-half combines let untied consumers read
that half in place; scalar users observe only their original low lane.
The matched splats need no additional memory access, and aliasing writes
remain after the original read. Atomic/volatile loads and unsupported feature
sets retain their ordinary selection paths. Lane splats of whole vector
loads retain their existing matching rules.

`load_splats.ll` and its selection/emission MIR captures cover shared
widths, successor blocks, intervening writes/calls, feature gates and
volatile fallbacks. The LLVM runtime checker compares lane bits and
uses a protected page to check scalar read widths.

A pool constant that placement leaves next to its only reader is that
reader's memory operand (doc/x86_placement.md, "Constants folded into their
reader"). Next quality improvements are shuffles across the halves of YMM
registers and preserving rematerialization information across vector
construction.

## References

- [LLVM LangRef](https://llvm.org/docs/LangRef.html): vector layout, lane
  operations, poison/freeze, volatile memory, and fmuladd versus fma.
- [LLVM code generator design](https://llvm.org/docs/CodeGenerator.html): type
  legalization and operation legalization as distinct concerns.
- [Intel instruction reference](https://cdrdv2-public.intel.com/774492/325383-sdm-vol-2abcd.pdf):
  SSE2 move, shuffle, packed arithmetic and logical instruction semantics.

## Bit reversal

With GFNI or SSSE3, `llvm.bitreverse` stays packed through legalization,
including AVX2 YMM pieces. GFNI applies the byte-wise affine matrix
`0x8040201008040201` with zero immediate. SSSE3 instead masks and shifts
nibbles, looks them up in two PSHUFB tables, and ORs the results. The low
nibble's table produces the high output nibble, and vice versa. Word shifts
must mask the high indices to remove bits carried from the neighboring byte.

Lanes wider than a byte first reverse their bytes with PSHUFB. GFNI can be
selected without SSSE3; that combination uses SSE2 shifts and masks for byte
swaps. Scalars move through the low XMM bits and use the ordinary scalar
byte swap for widths above eight bits. Without either feature, legalization
continues to scalarize vector calls, using the baseline shift/mask expansion.
This follows LLVM's `LowerBITREVERSE`; XOP's VPPERM path is not implemented.

## Bit counts

Vector `llvm.ctpop`, `ctlz` and `cttz` of 8- to 64-bit lanes stay packed
through legalization on every x86-64, in YMM pieces with AVX2, and select
as LLVM's `LowerVectorCTPOP` and `LowerVectorCTLZ` do (`bit_count()` in
x86/isel/_isel_vectors.py). The count of each byte comes first: with SSSE3
two PSHUFB lookups of the nibbles, masked out of each byte by a word shift
and an `and`, added; with SSE2 alone the sums of bit pairs
(`x - ((x >> 1) & 0x55)`), of nibbles and of bytes. Wider lanes then add up
their bytes: a word adds its high byte by `psllw $8`, `paddb`, `psrlw $8`;
a quadword is one PSADBW with zero, the sum of absolute differences; dwords
are unpacked with zero into quadwords, summed, and packed back with
`packuswb`.

`cttz` counts `~x & (x - 1)`, the bits below the lowest set one, with
`pandn`. `ctlz` with SSSE3 looks up the leading zeros of each nibble, the
low nibble's counted only where the high one is zero; its lookup indexes by
the whole byte, since a byte with its top bit set looks up zero and has a
high nibble that is not zero. Each doubling of the lane width then adds the
low half's count where the high half is zero (`pcmpeq` at the half's width,
shifted down). Without SSSE3, `ctlz` copies the highest set bit into every
bit below by shifts and `or`, bytes masking what a word shift brings in, and
counts the zeros. A zero lane comes out as the width, so whether zero is
poison does not matter. AVX-512's VPOPCNT (VPOPCNTDQ, BITALG) and VPLZCNT
(CD) are not used yet.

## Zero tests

Whether all bits of a vector are zero is one `ptest` with SSE4.1, which
sets ZF when the `and` of its two operands is zero (`vptest` of a YMM
register with AVX). Code asks it in several shapes, and
`x86/isel/zero_tests.py` rewrites each, first in `legalize_x86_vectors()`,
into one: `icmp eq/ne (llvm.vector.reduce.or X), 0` with X an integer
vector of a multiple of 128 bits. Selection takes that comparison as
`ptest X, X` (`zero_test_flags()`), and as `ptest A, B` where X is an
`and` nothing else reads, as `test` takes the `and` of scalars; branches,
selects and `setcc` read the flags like any comparison's. The shapes, as
clang emits them and 403.gcc has them:

- The or of all lanes, by `llvm.vector.reduce.or` or by shuffles that or
  the upper half of the lanes onto the lower half until lane 0 holds them
  all, compared with zero. `bitmap_operation` asks so whether a bitmap
  word, a `<2 x i64>`, is empty.
- The vector bitcast to one wide integer, `i128` or `i256`, compared with
  zero; or two such bitcasts compared with each other, which is the test of
  their `xor`.
- The lanes of a compare of two vectors reduced to whether any lane differs
  or all are equal: the or and and reductions of the mask (again as call
  or as shuffles), or the mask bitcast to `iN` compared with zero (none
  differs) or all ones (all equal). Any lane of `icmp ne A, B` set is
  `A ^ B` not zero, all of `icmp eq A, B` set is `A ^ B` zero, and A alone
  where B is zero: `bitmap_operation`'s test whether the new word differs
  from the old becomes `pxor` and `ptest` instead of `pcmpeqq`, an
  inversion and a `movmskpd`. Whether any lane is equal or all differ needs
  each lane's result; that keeps the mask and its `movmsk`.
- Any other mask made of compares by `or`, `and`, `xor`, `select` and
  `freeze`, as vectorized loops accumulate one across iterations (403.gcc's
  `dependence.c`, `reload.c`, `rtlanal.c`), reduced to whether any lane is
  set or none is. Mask lowering gives a mask the integer lanes of its
  compare, each all ones or zero, so whether any is set is whether those
  lanes are nonzero: X is the mask sign-extended to them, which costs
  nothing. A `select` of two masks with zero becomes their `and`, which the
  `ptest` takes as two operands. Whether all lanes are set would need the
  carry flag of `ptest` against all ones; that keeps the mask.

A mask bitcast to an integer that something else reads as well, as a
search reads `cttz` of the bits that its loop tests against zero, stays a
mask: the test is then one compare of the bits it has anyway, where a
`ptest` would compute what the mask computes a second time. LLVM leaves
such a test alike, as its combines take a compare of a mask's only use.

The bits of an `icmp ne` mask that nothing else reads are the inverted
bits of `icmp eq` (`R_INVERTED_MASK_BITS` in x86/isel/vector_legalize.py,
after the zero tests): `pcmpeq` and `movmsk`, then a `not` of the bits in
a general register, instead of an inversion of the whole vector against
all ones before the `movmsk`, since x86 has no lane-wise `pcmpne` without
AVX-512's mask registers, which selection does not use yet. An equality
test of the bits with a constant becomes one of the `eq` bits with the
inverted constant, so a loop that searches for the first lane that
differs compares the bits with all ones and inverts them only where it
counts them, as llc's code without mask registers does with `xorl
$0xFFFF`. Folly's whitespace scan (`find_first_not_of` with a `pshufb`
lookup) is such a loop.

A reduction that legalization splits, of a 256-bit vector without AVX or a
wider one, ors its pieces first and tests the last. Before the masks become
integer lanes the compare and the shuffles are gone, so the mask lowering
never sees them.

Without SSE4.1 only the bitcasts change: a vector bitcast to one integer
compared with zero, or two compared with each other, becomes the `and` of
byte equality masks compared with all ones, `pcmpeqb` and `pmovmskb`, as
LLVM selects it there. An `or` of `xor`s, as an expanded `bcmp` has it
(doc/isel.md, "Comparing memory"), is the `and` of the pairs' masks, a
`pcmpeqb` each, so the `xor`s go. Otherwise the two words of the vector
would each be moved to a general register and tested. The reductions and
the masks keep their lane-wise code, as good as the mask would be.

LLVM matches these shapes in the DAG, in X86ISelLowering's
`MatchVectorAllEqualTest()` (reductions and mask bitcasts) and
`combineVectorSizedSetCCEquality()` (wide integer compares), and tests
masks with `ptest` or `vtestps` against their sign bits where we test the
whole lanes. Not yet: `ptest` with a memory operand, and the carry flag,
which would test an `or` of inverted compares (`icmp ne` lowers to
`pcmpeq` and an inversion) as the `and` of the compares against all ones
without the inversions.

Packed unsigned dword conversions use native `vcvtudq2ps/pd` and
`vcvttps/pd2udq` with AVX-512F in ZMM pieces and with VL in XMM or YMM
pieces. Signed or `nneg` inputs retain signed conversions. Without a native
form, unsigned integer-to-float keeps its exact high/low decomposition,
and float-to-unsigned keeps the scalar-i64 conversion and lane repacking.
Out-of-range float-to-integer lanes remain poison and cannot contaminate
neighboring valid lanes. Conversions involving doubles split according to
the wider side's width, so their integer side can occupy only half an XMM.

### Ternary Boolean expressions

With AVX-512F, instruction selection can fold two vector AND, OR or XOR
operations to one `vpternlogd` in ZMM registers. VL enables the XMM and
YMM forms. A truth table
computed for the chosen operand order handles all nine operator pairs,
independent of the LLVM lane width. Wider vectors use the existing vector
legalization and do not require projecting the expression into a ZMM value.

The intermediate must have one use and be in the consumer block so that
both original operations disappear without sinking invariant work into loops.

The intrinsics `llvm.x86.avx512.pternlog.{d,q}.{128,256,512}`, used by
Folly's AVX-512 CRC code, are VPTERNLOGD/Q with their truth table as the
immediate, with AVX-512F and with VL for the shorter forms
(`_ternary_logic_intrinsic()`). A load of the third operand is the memory
operand; one of the second or first takes that place with the table
permuted (`_permuted_table()`), keeping tied the operand llc ties. Vector
legalization splits the 512-bit forms when the graph uses narrower pieces
and VL supplies the shorter instructions. Without VL, which libaegis's
AVX-512 code for `-march=haswell` lacks, it expands them instead into the
AND, OR and XOR of their truth table (`expand_ternary_logic()` in
x86/isel/wide_intrinsics.py): a Shannon expansion on the first operand,
whose two halves of the table, when equal, complementary or constant,
need one operation or none; otherwise `low ^ (a & (high ^ low))`. No
table takes more than eight operations, `a ^ b ^ c` two, a bitwise select
three. Transfer
groups supported, register-only 512-bit PCLMUL and ternary-logic calls with
neighboring reads in the same block, so their state edges do not prevent
folding a later single-use load. Stores and other ordered effects still
close the group (see [State DAG](state_dag.md)).

At least one of its inputs must be local, preserving placement opportunities.
A nonconstant leaf must have no use outside the folded expression and becomes
the tied destination, and must also be defined in the consumer block. Otherwise the existing two-instruction form remains:
a copy to preserve a live input could consume the expected instruction saving.
Existing variable-mask blends and complement-to-ANDN selection take precedence.
A legal whole-register load can remain the memory operand; short vectors and
volatile reads retain exact standalone accesses. Existing load/state and
cycle checks govern folding. No register-allocation or scheduling policy
changes are required.

In-place shuffles of short vectors can use the same XMM blend as a full
128-bit vector: only the defined low lanes participate. The mask still
uses the source lane count, and the unused high register bits do not become
LLVM result lanes. Byte shuffles and the SSE2 bitwise fallback remain for
targets without a profitable single-instruction blend.

Extracting float lane 1 from an XMM uses SSE3 `movshdup`: only the low
scalar lane is observed, so its other duplicated lanes are unspecified.
Extraction from a YMM first chooses the appropriate XMM half. Integer
extracts, SSE2-only targets and multi-lane contiguous slices retain their
existing forms; a two-lane slice must not duplicate its second lane.

A vector comparison/select expansion can use packed `minps/minpd` or
`maxps/maxpd` when the selected arms are exactly its compared operands.
The scalar and packed matchers share operand-order rules: ordered strict
and unordered inclusive comparisons select one arm for both equal and
unordered inputs, just as x86 chooses its second source in both cases.
Ordered inclusive or unordered strict predicates retain compare/blend forms
because their NaN and signed-zero choices differ. No fast-math assumption
or floating-point reassociation is needed.

### Sharing paired shuffles and lane reads

`R_SHARED_YMM_INTERLEAVES` is opted into by `rewrites_of()` for AVX2.
It recognizes complementary, fully defined low/high interleaves of the same
ordered pair of 256-bit vectors in one block. Rather than optimizing each
output separately, it exposes two common within-128-bit-lane unpacks and
then concatenates their low or high halves. The existing YMM planner and
selector recognize those four ordinary shuffles; placement shares their
producers. Element widths of 8, 16, 32 and 64 bits use the same construction.
A single output, reversed operands, undefined mask entries and cross-block
pairs retain the independent plans. This is a joint shuffle-cost decision,
not a new instruction or an allocator policy.

`R_SHARED_PACKED_SIGNED_EXTRACTS` handles paired signed lane reads from a
`<2 x i32>` value on little-endian x86-64. When each extraction has only its
`sext i64` user and both extensions are in one block, it transfers the packed
word once, sign-extends its low dword and arithmetic-shifts its high dword.
The original vector remains available to other users. The whole-word bitcast
uses `freeze(vector)`: poison in one lane must not contaminate a defined
other lane through a scalar bitcast. This refinement costs no machine code.
Zero extensions, unpaired reads and multiply used lane extractions retain
the ordinary extraction plan.

These named target rules document their exact matching conditions in
`x86/isel/shuffle_rewrites.py` and `packed_extracts.py` for forwarding to
combinespec. They do not claim an existing combinespec family.

### Masked pointers and low subregisters

Keep pointer vectors on scalar paths. Restricting native handling to
variable-mask stores of computed lanes reduced instructions in JPEG
but lost time even on the clean encodes. The comparison is recorded
under 90474aa99 in the benchmark log.

Reading the low quarter of a ZMM in place needs allocation to respect
the narrower register set. Folding the extract on its own introduced
a full-width copy in ary2. Keep charging the extract until both changes
can be made together.
