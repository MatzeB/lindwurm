# x86 target intrinsics

This survey covers every `llvm.x86.*` declaration in the LLVM 23.1.0
`IntrinsicsX86.td` used by the flake's `tablegen` package. It uses the
elaborated records in `build/gen/x86.json`, so definitions emitted by
multiclasses, explicit LLVM name overrides, and inherited argument properties
are included. The source file's SHA-256 is
`c62fccf00f1c3c2fae7dce707794428c714e0107f57c4550793f2970f392beaa`.
The initial coverage snapshot was llparse `bb1771e3`. LLVM's SelectionDAG and
InstCombine implementations cited below are from the same pinned source.

| Coverage | Intrinsics | Meaning |
|---|---:|---|
| Handled well | 571 | Direct lowering has the relevant operand forms and no specific parity gap identified in this audit. |
| Handled but incomplete | 281 | Direct lowering exists, with a concrete feature, operand-form, or simplification gap described below. |
| Missing | 833 | A call with that LLVM 23 name has no selection or lowering route. |
| Total | 1,685 | One row per TableGen intrinsic ID. |

Coverage is for **calls to the named intrinsic**. Selecting the same machine
opcode from generic MIR, or having a generated opcode definition, does not
implement that call. For example, generic `ptest` recognition did not
accept `llvm.x86.sse41.ptestz` until it had its own selector. Likewise, `llvm.pdep`, `llvm.pext` and ordinary
`llvm.fma` are outside this inventory. The numbering and work order in
[TODO.md](../TODO.md) follow shared implementation needs. The first three
groups address reported inputs. Before selection, the reader upgrades older
`llvm.x86.bmi.{pdep,pext}.{32,64}` declarations to the generic LLVM 23 names.

## Existing implementation

- The four CRC32 forms reach `x86/isel/_isel_intrinsics.py`. They check the
  CRC32 feature and select register and folded data-memory forms. The old
  `llvm.x86.sse42.crc32.64.8` is absent from LLVM 23's inventory, where an
  IR upgrade uses `.32.8` and a zero extension.
- The fourteen SSE4.2 string comparisons reach
  `x86/isel/_isel_string_compare.py`. PCMPESTRI/M take the lengths in EAX
  and EDX; the index comes from ECX, the mask from XMM0, and each flag
  projection is a SETcc of the instruction's flags, which a branch or
  select on the projection reads directly. A flag projection uses the
  index form, or the mask form where only a mask call of the same
  operands needs one, so that placement CSE leaves one instruction for
  all of them. The second string folds a load of all 128 bits at any
  alignment. They need SSE4.2, AVX functions get the VEX forms, and LLVM
  folds none of them.
- `llvm.x86.atomic.bts`, `btr` and `btc` and their `.rm` forms are LOCK
  BTS, BTR and BTC on memory at 16 to 64 bits, the old bit a SETB of CF
  (`select_atomic_bit_test()` in x86/isel/_isel_atomics.py); a constant
  position below the width is the immediate form. The forms returning the
  bit in place are the `.rm` form shifted back before selection
  (x86/isel/atomic_rewrites.py), which also makes the single-bit RMWs that
  LLVM's X86 lowering turns into these intrinsics such calls.
- `llvm.x86.atomic.add.cc`, `sub.cc`, `and.cc`, `or.cc` and `xor.cc` are
  the LOCK forms on memory at 8 to 64 bits and SETcc of their condition
  argument, an X86::CondCode (`select_atomic_flag_test()`); an immediate
  operand stays one, and a step of one is LOCK INC or DEC where the
  condition does not read CF. x86/isel/atomic_rewrites.py makes the RMWs
  whose result only these flags decide such calls.
- AES rounds at 128, 256 and 512 bits, plus AESIMC and AESKEYGENASSIST,
  have appropriate register/memory forms, immediate handling, and feature
  checks. Existing VEX/EVEX passes can change encodings where legal. A
  512-bit round in a graph of YMM pieces becomes two YMM rounds. VAES
  round keys can still miss a separate load-and-broadcast fold.
- SSE3 and AVX LDDQU are lowered to alignment-one loads at the call's state
  by `x86/isel/memops.py`. Ordinary load legalization and address matching
  then handle them.
- BEXTR and BZHI accept register inputs at both widths. Their selectors do
  not fold the source load or explicitly check BMI/BMI2. LLVM InstCombine
  simplifies constant controls and other special inputs.
- `MOVMSK_INTRINSICS` contains all six supported XMM/YMM sign-mask calls.
  The selector emits the register form, which is the available instruction
  form. LLVM also simplifies constants and masks of uniform-sign lanes.
- `TARGET_INSTRUCTIONS` handles six XMM/YMM calls for signed and unsigned
  PMULH, and PBLENDVB. These call handlers use register operands even
  where the instruction has a memory form. PSHUFB is in `SIMD_INTRINSICS`.
  The early PSHUFB rewrite covers a particular serialized-byte
  permutation. LLVM's additional constant simplifications for these
  families are separate.
- `SIMD_INTRINSICS` (x86/isel/simd_intrinsics.py, selected in
  x86/isel/_isel_simd.py) holds 126 SSE/AVX calls of one instruction each,
  every 128-bit SSE and 256-bit AVX/AVX2 form of their families: the four
  packs, PSADBW, PSHUFB, PMADDUBSW, PMULHRSW, PAVG, PSIGN, the integer and floating-point
  horizontal additions and subtractions, the AVX2 per-lane shifts,
  VPERMILPS/PD by a variable control and VPERMD/VPERMPS (indices first,
  a load of the table folded);
  the shifts by an XMM count, and the `*i` forms by an i32, an immediate
  when constant (255 for any count from the width) and otherwise moved
  into an XMM register with MOVD, as LLVM does; BLENDVPS/PD (the mask in
  XMM0 without AVX); and PTEST and VTESTPS/PD, a SETcc of ZF, CF or
  neither, whose compare a branch or select reads as the flags. The
  binary ones fold a load of their second operand (`PACKED_MEMORY_FORMS`).
  The 256-bit calls need AVX2 for YMM pieces even where the instruction
  needs only AVX. It also holds the 17 AVX-512 forms of 512 bits of the
  families that work within 128-bit lanes (`avx512.pshuf.b.512`,
  `pmaddubs.w.512`, the packs, `psad.bw`, `pmul.hr.sw`, `pavg.{b,w}`,
  `psllv`/`psrlv` of dwords and qwords, `psrav.d` and
  `vpermilvar.{ps,pd}`), with AVX-512BW for those of bytes and words:
  their ZMM form where vector legalization gives the graph ZMM pieces,
  else their 256-bit form on the halves (`narrower`,
  `split_simd_intrinsic()`), as per-function AVX-512 in a Haswell module
  (simdjson's `icelake` kernels) can leave a graph. The permutes
  `avx512.permvar.*` (VPERMB with VBMI, VPERMW with BW) and
  `avx512.vpermi2var.*` of every type and width and
  `avx512.pmultishift.qb.512` (VBMI) work across the register: those of 512
  bits make their graph take ZMM pieces (doc/x86_vectors.md, "Graphs that
  need ZMM registers"), the narrower ones need VL. They fold a load of the
  table, the second one of two, the multishift one of the data. A permute
  of two tables is VPERMT2*, which overwrites the first one, or VPERMI2*,
  which overwrites the indices, where only those die. BF16's conversions
  `avx512bf16.cvtneps2bf16.*`, `vcvtneps2bf16{128,256}` (AVX-NE-CONVERT's
  VEX form without BF16) and `avx512bf16.cvtne2ps2bf16.*` and the products
  `avx512bf16.dpbf16ps.*` are one instruction with a folded load; the
  masked conversion of 128 bits, which Clang emits for
  `_mm_cvtneps_pbh()`, becomes the unmasked one and a select
  (x86/isel/masked_conversions.py).
  Vector legalization otherwise neither unrolls nor narrows an
  `llvm.x86.*` call, whose lanes need not line up (PSADBW). Open: LLVM's
  InstCombine folds (constant shifts and packs, demanded lanes, permutes
  of constant indices as shuffles), the shift, blend and test memory
  forms, and write masks: a select of a permute or conversion and another
  vector is mask lanes and bitwise operations, where llc masks the
  instruction itself.
- The 18 masked truncating stores of 512 bits,
  `avx512.mask.pmov{,s,us}.{qb,qw,qd,db,dw,wb}.mem.512`
  (`TRUNCATING_STORES`, x86/isel/vector.py), are one `vpmov*` to memory
  under the mask register of their integer mask (`kmovw` up to 16 lanes),
  unmasked where the mask is a constant with every lane set, as llc; they
  keep their graph on ZMM pieces. Their 128- and 256-bit forms stay open. Clang 23 still emits all of
  these as target intrinsics.
- The 16 AVX2 gathers `llvm.x86.avx2.gather.{d,q}.{d,q,ps,pd}[.256]`
  become `g.gather` before vector legalization
  (x86/isel/gather_intrinsics.py) and are selected as masked gathers are,
  as VGATHER/VPGATHER: the floating-point mask is bitcast to integer
  lanes, an all-set constant mask makes the source unread, and where the
  index has fewer lanes than the result (`gather.q.d`, `gather.q.ps`) the
  upper half is zero. That zero is an explicit unpack where the
  instruction already gives it.
- The eight AVX-512 gathers `llvm.x86.avx512.mask.gather.{d,q}p{i,d,s,q}.512`
  become `llvm.masked.gather` of `base + sext(index) * scale` under their
  `<N x i1>` mask (x86/isel/gather_intrinsics.py) and select as masked
  gathers do: one VGATHER/VPGATHER under a mask register. Those with 64-bit
  indices and 32-bit data (`qpi`, `qps`) become two VEX gathers of the
  index halves where llc uses one with a ZMM index.
- The 16 AVX and AVX2 mask moves `llvm.x86.avx{,2}.mask{load,store}.*`
  become `llvm.masked.load` and `store` (x86/isel/maskmov_intrinsics.py),
  their integer mask passed on as sign bits, a constant one as `<N x i1>`,
  and select as VMASKMOVPS/PD and VPMASKMOVD/Q, as llc.
- CVTPS2DQ at 128 and 256 bits and the F16C conversions
  `llvm.x86.vcvtps2ph.{128,256}` (with their immediate) are
  `SIMD_INTRINSICS`; the 256-bit forms fold a load. The 512-bit
  `llvm.x86.avx512.mask.cvtps2dq.512` and `mask.vcvtph2ps.512` with all
  lanes in the current rounding mode are VCVTPS2DQ/VCVTPH2PS on ZMM, or two
  YMM halves without 512-bit vectors (x86/isel/masked_conversions.py). A
  static rounding of 9 to 11 rounds with `llvm.floor`, `ceil` or `trunc`
  first; a variable mask becomes a `select` with the pass-through, which
  selects as VPMOVM2D and VPTERNLOG where llc writes under the mask
  register. That select is the gap of both.
- The other masked AVX-512 lane conversions take the same route: CVT(T)PS
  and PD to signed and unsigned DQ and QQ at 128, 256 and 512 bits,
  CVTPD2PS and CVTTPS2DQ at 512, and the approximate RCP14 and RSQRT14 of
  each width (`_masked()` in x86/isel/simd_intrinsics.py). An i8 mask of
  two or four lanes selects with its low bits. The 512-bit ones split into
  their narrower forms with an all-ones mask where the graph stays on YMM
  (x86/isel/wide_intrinsics.py); `mask.cvtps2pd.512`, which is exact,
  becomes `fpext`.
- VNNI's VPDPBUSD(S) and VPDPWSSD(S) take LLVM's byte or word inputs
  and LLVM 21's dword vectors. Selection reinterprets the multiplicands
  as register bits and keeps the second source eligible for a memory
  operand. At 128 or 256 bits, AVX-VNNI uses VEX and AVX-512VNNI with VL
  uses EVEX. Like LLVM, prefer VEX when both are available. The 512-bit
  forms use EVEX.
- Packed 512-bit MIN/MAX and common-count shifts use their native
  instruction. MIN/MAX retains second-source NaN and
  signed-zero semantics and selects the SAE encoding when requested.
- RNDSCALE, SCALEF, GETEXP, GETMANT, REDUCE, RANGE, FIXUPIMM and VCVTPS2PH of
  128, 256 and 512 bits, and selected 512-bit FP16 conversions, are the
  `MASKED_EVEX` entries of `SIMD_INTRINSICS`, each with its `EvexForms`: the
  plain instruction where the mask has all lanes, a zeroing one where zeros
  pass through, else a merging one. A rounding or suppressed exceptions (8,
  or 12 with the current mode named) keep the source in a register;
  otherwise a load of the last source folds. FIXUPIMM has its first source
  as pass-through, and zeros for `maskz`. Dword-to-byte signed saturating
  narrowing also takes a writemask.
- FPCLASS of `<N x i1>` becomes the `bitcast` of an integer before vector
  legalization (`classify_rule()` in x86/isel/masked_conversions.py), where
  Clang's `bitcast` back to a `__mmask` goes away. Selection keeps it in a
  mask register for an instruction that takes it as one. The gap to llc is
  that of all masks: a select expands it to lanes, and `and`, `not` and
  tests of two masks go through general or vector registers.
  An instruction under such an integer takes the mask register itself
  (`_classified()` in x86/isel/_isel_vectors.py) where every bit it reads is
  still the classification's: not behind `zext (trunc i16 %m to i8) to i16`,
  which clears eight of sixteen.
- `psllv.w`, `psrlv.w`, `psrav.w` and `psrav.q`, `psra.q` and `psrai.q`
  below 512 bits, `dbpsadbw`, `pmulh.w.512`, `pmulhu.w.512` and
  `vfmaddsub.p{s,d}.512` are one EVEX instruction each.
- CVTPS2DQ and VCVTPH2PS can narrow repeatedly to XMM pieces. The F16C
  XMM conversion uses only the low four words of its source, so the
  narrow call pads the other words with poison. A full-width
  RCP14/RSQRT14 stays full width when the narrower form requires VL.
  An adjacent vector compare can still be materialized in chunks.
- The SSE to AVX2 calls Clang 23 makes of immintrin.h are one instruction
  each in `SIMD_INTRINSICS`, VEX-encoded with AVX: RCP and RSQRT of PS
  (128 and 256 bits) and SS, CVT(T)PD2DQ, CVTPD2PS, CVTTPS2DQ,
  CVT(T)SS2SI and CVT(T)SD2SI of 32 and 64 bits, CVTSD2SS, MIN and MAX of
  SS and SD, ADDSUB, ROUND (packed and scalar, immediate kept), DPPS,
  DPPD, MPSADBW, PHMINPOSUW, the FMA3 VFMADDSUB213, and CMPSS/CMPSD by
  predicate, those above 7 with AVX only. COMISS, UCOMISS, COMISD and
  UCOMISD become `fcmp` of lane 0 and `zext` (x86/isel/generic_intrinsics.py),
  `eq` ordered and `neq` unordered as LLVM's lowering; selection then makes
  them UCOMISS and SETcc, which a branch reads directly. llc keeps COMISS
  for the signalling forms, which differ only in the exception.
- A sweep compiles each `_mm*` and `_mm256*` function and macro of
  immintrin.h that Clang 23 accepts for Haswell (AVX, AVX2, F16C, FMA) at
  -O2, 872 of them: all are selected. The same sweep for Zen 4's AVX-512
  F, BW, DQ and VL, operands through memory, leaves the families listed
  below ("Open AVX-512 families from the sweep").
- RDTSC, RDTSCP, RDPMC, RDPRU and RDPID use
  `x86/isel/_isel_counters.py`. Their state edges order the reads with
  surrounding effects, including when their results are discarded. EDX:EAX
  is joined as a 64-bit value, RDTSCP also exposes ECX, and RDPMC and RDPRU
  take the selector in ECX. RDPID and RDPRU require their LLVM target
  features. LLVM emits RDTSC, RDTSCP and RDPMC without feature predicates.
  XGETBV is there too, its register's number in ECX, and XSETBV with the
  instructions on fixed registers of `x86/isel/_isel_cache_state.py`; LLVM
  has no predicate for them either.
  The state edges provide compiler ordering only.
- PMADDUBSW at 128, 256 and 512 bits (`SIMD_INTRINSICS`) accepts register
  operands and folds a legal second-source load. The first source is unsigned and the second
  signed, so the operands cannot commute. The legacy SSE form requires
  a 16-byte-aligned memory operand. AVX selects VEX forms and permits
  unaligned reads. The pre-legalization rewrite follows LLVM's
  `simplifyX86pmadd` for literal integer lanes, zero and undef inputs,
  saturating the adjacent sums to signed i16. The MMX call stays open.
- PMADDWD has register/memory selection at 128 and 256 bits. It can commute
  the source operands to fold a load. The 512-bit call and LLVM's PMADDWD
  constant folds remain open.
- PCLMULQDQ and VPTERNLOG have register/memory and immediate forms at 128
  and 256 bits. Their selectors permute the immediate when they move an
  operand into the memory position. LLVM also simplifies undemanded
  PCLMUL lanes and recognizes special VPTERNLOG truth tables. At 512 bits,
  the lane-independent calls split into two 256-bit calls before vector
  legalization. The split preserves the immediate and state order, and
  VPTERNLOG needs AVX-512VL for the YMM forms.

- The 24 cache, fence, wait and vector-state calls are one instruction
  each in `x86/isel/_isel_cache_state.py`, in the state chain with the
  call's state, so that none is dropped or moves across a load, store or
  call; a PAUSE in a spin loop stays between the loads of the flag. Each
  checks the feature llc checks: none for PAUSE, MFENCE, CLFLUSH, WBINVD
  and the MXCSR accesses in 64-bit mode, SSE2 for LFENCE, SSE for SFENCE,
  SSE3 for MONITOR/MWAIT, AVX for VZEROUPPER/VZEROALL, and their own for
  the rest. CLFLUSH, CLFLUSHOPT, CLWB, CLDEMOTE, PREFETCHRST2 (`prefetchrs`)
  and LDMXCSR/STMXCSR fold their address (`call_address_operand()` of
  `isel/address_uses.py`); the MXCSR accesses take the VEX forms with AVX.
  MXCSR orders by state as for `llvm.set.rounding`; ordinary
  floating-point instructions assume the default environment. CLZERO,
  MONITOR(X) and MWAIT(X) take fixed registers, MWAITX's EBX included.
  UMWAIT and TPAUSE return CF as SETB, which a branch reads directly.
  VZEROALL defines YMM0 to YMM15. VZEROUPPER clobbers only the register
  units above XMM0 to XMM15, so a 128-bit value stays in its register
  across it; LLVM defines YMM0 to YMM15 and spills it. The inserted
  `vzeroupper` (x86/vzeroupper.py) counts both as cleaning the upper
  halves. Two of them reading one value in the same fixed register copy
  it there twice, as two shifts by one count do (TODO.md, "Register
  allocation").

- The other processor state is one instruction each in
  `x86/isel/_isel_system.py`, from one table of opcode, feature, operands
  and result: the FXSAVE and XSAVE families, the FS and GS bases,
  protection keys, PTWRITE, INVPCID, INT, `llvm.debugtrap` (`int3`, which
  returns and so ends no block), user-level model-specific
  registers, user interrupts, RTM and TSXLDTRK, the shadow stack, the flags
  register, MOVDIRI, MOVDIR64B, ENQCMD, the scalar MOVRS loads, RAO-INT and
  CMPccXADD. As in llc, protection keys and the shadow stack need no target
  feature. The shadow stack pointer, the x87 control and status words and
  the direction flag are not modeled as registers: the instructions order
  by state. `xbegin` is `mov $-1, %eax` and an XBEGIN whose abort handler is
  the next instruction. An abort restores the memory and every register but
  EAX, so both ways go on with the same values in the same places, and no
  block has to end there, as it does in LLVM. `flags.read` and
  `flags.write` push and pop, which is safe since frames leave the red zone
  unused; their `.u32` forms exist in 32-bit mode only. A restore of the
  vector state clobbers nothing, as in LLVM. URDMSR and UWRMSR take no
  immediate and PTWRITE no memory operand yet.
- A sweep of the functions of clang 23's other x86 headers (ia32intrin.h,
  xsaveintrin.h and so on), one wrapper each, leaves LWP and Key Locker.

- The scatters `avx512.mask.scatter.*.512`, `scattersiv*` and
  `scatterdiv*` (x86/isel/scatter_intrinsics.py) stay calls until
  selection, with their mask in integer lanes as compress and expand have
  it. The 128- and 256-bit gathers `gather3siv*` and `gather3div*` become
  `g.gather` of their low lanes (x86/isel/gather_intrinsics.py).
- The truncations `avx512.mask.pmov*` to registers are conversions under a
  select (x86/isel/masked_conversions.py): a result with more lanes than the
  source has zeros above them whatever the mask says, so the select takes
  the converted value there. Those to memory, `.mem.*`, are the masked
  stores of `TRUNCATING_STORES`.
- The packed compares `avx.cmp.ps.256` and its kin, which Rust's intrinsics
  call where Clang's headers write an `fcmp`, become that `fcmp`
  (x86/isel/generic_intrinsics.py).

The vector dispatch is in `x86/isel/_isel_vectors.py`. Its exact-name maps
also come from `x86/llvmtables/instruction_groups.py` and
`x86/isel/{integer_multiply,vector}.py`. Cross-check early rewrites such as
`x86/isel/byte_shuffles.py` and `x86/isel/memops.py` before declaring an ID
missing. ABI or generic MIR support for the same operation is a possible
implementation route.

### Open AVX-512 families from the sweep

The functions of immintrin.h for AVX-512 F, BW, DQ and VL that Clang 23
compiles, at -O2 for Zen 4 with their vectors through memory, still meet
these calls, most frequent first. All are rows marked Missing below,
except where noted.

- The scalar forms, `.ss` and `.sd`, of RNDSCALE, SCALEF, GETMANT, GETEXP,
  REDUCE, RANGE, FIXUPIMM and FPCLASS, whose packed ones are handled.
- The scalar `avx512.vfmadd.f32/f64` and
  `avx512.mask.{add,sub,mul,div}.{ss,sd}.round` with a rounding. The 512-bit ones are handled. A sweep finds those that
  round only when it passes an explicit rounding: the current direction, 4,
  turns into plain operations before the backend.
- `avx512.vpshufbitqmb.*`, which returns a mask, and most of AVX512-FP16.
- Scalar `mask.{min,max}.{ss,sd}.round`, `mask.cvt{ss2sd,sd2ss}.round`,
  `mask.cmp.ss/sd`, `vcomi.ss/sd`, `rcp14.ss/sd` and `rsqrt14.ss/sd`.
- Scalar conversions with a rounding or to unsigned: `vcvt{ss,sd}2{si,usi}`,
  `cvtt{ss,sd}2{si,usi}`, `cvtsi2ss`, `cvtsi2sd64`, `cvtusi2ss`,
  `cvtusi642{ss,sd}`.
- Masked conversions whose result has another lane count than the source
  (the 128-bit `cvt(t)ps2(u)qq`, `cvt(t)pd2(u)dq`, `cvtpd2ps`,
  `cvt(u)qq2ps`) and the narrower masked `vcvtps2ph` forms.
- A packed reduction for `llvm.vector.reduce.fmin/fmax`. These currently
  reduce lane by lane using the scalar minimum/maximum-number lowering.

## Design for new support

### Name, types and forms

Use the LLVM spelling in dispatch and give new selector helpers the
`isel_*` name of the operation they implement. Keep a small typed descriptor
table for families with the same constraints. Reuse the generated opcode
objects for register, memory and immediate forms. The intrinsic ID fixes
the IR signature. A VEX or EVEX encoding can be available for that same
signature without a new intrinsic ID. Check the per-function features and
legal types before selecting its encoding. Review tied operands, and
distinguish ordinary memory operands, broadcasts, and memory forms whose
alignment or fault behavior differs.

Validate immargs before constructing an instruction. Accept the defined
immediate domain, including ignored bits where the instruction semantics
permit them. Avoid silently choosing an encoding for a dynamic operand.
An intrinsic taking an ordinary scalar or vector count can offer both native
immediate and register forms. The immarg column below lists the actual
LLVM contract for each signature. A future generated signature and
argument-attribute table can serve parsing and selection together.

### State and flags

`isel/call_state.py` classifies a no-memory call as freely movable only when
the attributes also permit speculation. X86 has many `memory(none)`
intrinsics which omit that permission. LLVM can reason about the absence of
memory effects without speculating an instruction across a feature guard.
A future block-constrained, memory-independent representation could make
that distinction explicit. Until then, when a pure call absorbs a load, use
the existing load-address and state-contraction helpers. Keep the load's
width, alignment, alias safety and ordering. A masked access must preserve
inactive-lane fault suppression.

Timestamp, random, transaction and other observable operations need the
real state input and result. Two timestamp reads or random calls must remain
two operations, even with identical arguments or unused results. RDTSC
produces a timestamp from EDX:EAX. RDTSCP also exposes ECX as the auxiliary
value. The compiler's dependence edge does not add a hardware fence.
RDRAND and RDSEED return the random value plus an i32 success status derived
from CF, with the random-value width controlling the instruction.

Represent EFLAGS as an explicit machine result with the existing flag
constraints and consumers. Separate that architectural result from LLVM
return types. PCMPESTRI uses EAX and EDX for lengths, returns the index
through ECX, and defines EFLAGS. PCMPESTRM returns the mask through XMM0.
PCMPISTRI/M use implicit lengths. Each family also has the flag projections
`a` (neither CF nor ZF), `c`, `o`, `s` and `z`. As in
`LowerINTRINSIC_WO_CHAIN` in LLVM's `X86ISelLowering.cpp`, share the
normalized operands and immediate between compatible value and flag users.
An index plus flags or mask plus flags can use one instruction. An index
and a mask together require their respective forms. Bind implicit
registers and preserve the flag lifetime through scheduling and allocation.
For multi-result LLVM calls, plan how each `extractvalue` receives its own
value, including aggregate and dead-result cases.

### Folding and tests

Prefer a generic rewrite when it keeps exact semantics and exposes an
existing legalization path. Start from matching cases in LLVM's
`X86InstCombineIntrinsic.cpp` and `ConstantFolding.cpp`. SelectionDAG
combines can reveal further opportunities. Check saturation, operand
signedness, rounding and exception control, immediate ranges, lane
boundaries, and undef/poison semantics before copying a fold. Keep
features, side effects and memory faults intact. Feature-dependent folds
belong in a target opt-in.

Add an optimized LLVM `.ll` input and a `*_asm.mi` capture for the
instruction's variants. Test register and memory operands, a dependent
load that cannot be folded, immediate boundaries, and alternate legal
encodings where they exist. Use a stand-alone LLVM runtime checker for
subtle semantics, such as signed saturation, string lengths and polarity,
mask handling, or carry propagation. Feature-gate execution of optional
instructions. For nondeterministic operations, check lowering and ordering
structurally and avoid an oracle that requires particular counter values
or random bytes.

## Complete inventory

The signature is the TableGen result type followed by its argument types.
Braces denote the fields of an aggregate result, which are in IR order.
`I` is an overloaded integer, `F` an overloaded floating-point type,
`V` an overloaded vector, and `mask(V)` the matching vector of i1
lanes. Name suffixes for overloads are omitted. Immarg indices start at zero.
LLVM 23's `DecodeFixedType` in `llvm/lib/IR/Intrinsics.cpp` decodes the
TableGen MMX type as `<1 x i64>` in current textual IR. Those rows are
marked as MMX carriers because the vector spelling does not change the
machine register bank. LLVM's `AutoUpgrade.cpp` upgrades the six
`avx512.broadcastm{b,w}.*` calls to zero extension and generic splats.
Their TableGen records are included as missing direct IDs.

Memory uses LLVM's inferred `memory(...)` spelling. `unknown` denotes
the absence of a memory restriction. All rows have `nounwind`; `D`
denotes the four additional default attributes `nocallback`, `nosync`,
`nofree` and `willreturn`. Explicit TableGen side effects and commutativity
are marked separately. EFLAGS notes describe machine operand needs seen in
LLVM's instruction patterns and reviewed custom families. A blank flags
field does not establish that an instruction leaves architectural state
untouched. `IC` and `CF` identify cases in LLVM's target InstCombine and
constant-folding switches. Their individual preconditions still apply.


### Timestamp and processor identification reads

| Intrinsic | LLVM signature | Memory | Immarg | Results and properties | Coverage |
|---|---|---|---|---|---|
| `llvm.x86.rdpid` | `i32 ()` | `unknown` | — | — | Well |
| `llvm.x86.rdpmc` | `i64 (i32)` | `unknown` | — | EDX:EAX | Well |
| `llvm.x86.rdpru` | `i64 (i32)` | `unknown` | — | EDX:EAX | Well |
| `llvm.x86.rdtsc` | `i64 ()` | `unknown` | — | EDX:EAX | Well |
| `llvm.x86.rdtscp` | `{ i64, i32 } ()` | `unknown` | — | 2 results, EDX:EAX, ECX | Well |

### Packed multiply-add, multiply-high and dot products

| Intrinsic | LLVM signature | Memory | Immarg | Results and properties | Coverage |
|---|---|---|---|---|---|
| `llvm.x86.avx10.vdpphps.128` | `<4 x float> (<4 x float>, <8 x half>, <8 x half>)` | `none` | — | D | Missing |
| `llvm.x86.avx10.vdpphps.256` | `<8 x float> (<8 x float>, <16 x half>, <16 x half>)` | `none` | — | D | Missing |
| `llvm.x86.avx10.vdpphps.512` | `<16 x float> (<16 x float>, <32 x half>, <32 x half>)` | `none` | — | D | Missing |
| `llvm.x86.avx10.vpdpbssd.512` | `<16 x i32> (<16 x i32>, <64 x i8>, <64 x i8>)` | `none` | — | D | Missing |
| `llvm.x86.avx10.vpdpbssds.512` | `<16 x i32> (<16 x i32>, <64 x i8>, <64 x i8>)` | `none` | — | D | Missing |
| `llvm.x86.avx10.vpdpbsud.512` | `<16 x i32> (<16 x i32>, <64 x i8>, <64 x i8>)` | `none` | — | D | Missing |
| `llvm.x86.avx10.vpdpbsuds.512` | `<16 x i32> (<16 x i32>, <64 x i8>, <64 x i8>)` | `none` | — | D | Missing |
| `llvm.x86.avx10.vpdpbuud.512` | `<16 x i32> (<16 x i32>, <64 x i8>, <64 x i8>)` | `none` | — | D | Missing |
| `llvm.x86.avx10.vpdpbuuds.512` | `<16 x i32> (<16 x i32>, <64 x i8>, <64 x i8>)` | `none` | — | D | Missing |
| `llvm.x86.avx10.vpdpwsud.512` | `<16 x i32> (<16 x i32>, <32 x i16>, <32 x i16>)` | `none` | — | D | Missing |
| `llvm.x86.avx10.vpdpwsuds.512` | `<16 x i32> (<16 x i32>, <32 x i16>, <32 x i16>)` | `none` | — | D | Missing |
| `llvm.x86.avx10.vpdpwusd.512` | `<16 x i32> (<16 x i32>, <32 x i16>, <32 x i16>)` | `none` | — | D | Missing |
| `llvm.x86.avx10.vpdpwusds.512` | `<16 x i32> (<16 x i32>, <32 x i16>, <32 x i16>)` | `none` | — | D | Missing |
| `llvm.x86.avx10.vpdpwuud.512` | `<16 x i32> (<16 x i32>, <32 x i16>, <32 x i16>)` | `none` | — | D | Missing |
| `llvm.x86.avx10.vpdpwuuds.512` | `<16 x i32> (<16 x i32>, <32 x i16>, <32 x i16>)` | `none` | — | D | Missing |
| `llvm.x86.avx2.pmadd.ub.sw` | `<16 x i16> (<32 x i8>, <32 x i8>)` | `none` | — | D, IC | Well |
| `llvm.x86.avx2.pmadd.wd` | `<8 x i32> (<16 x i16>, <16 x i16>)` | `none` | — | D, commutative, IC | Incomplete |
| `llvm.x86.avx2.pmul.hr.sw` | `<16 x i16> (<16 x i16>, <16 x i16>)` | `none` | — | D, commutative, IC | Incomplete |
| `llvm.x86.avx2.pmulh.w` | `<16 x i16> (<16 x i16>, <16 x i16>)` | `none` | — | D, commutative, IC | Incomplete |
| `llvm.x86.avx2.pmulhu.w` | `<16 x i16> (<16 x i16>, <16 x i16>)` | `none` | — | D, commutative, IC | Incomplete |
| `llvm.x86.avx2.vpdpbssd.128` | `<4 x i32> (<4 x i32>, <16 x i8>, <16 x i8>)` | `none` | — | D | Missing |
| `llvm.x86.avx2.vpdpbssd.256` | `<8 x i32> (<8 x i32>, <32 x i8>, <32 x i8>)` | `none` | — | D | Missing |
| `llvm.x86.avx2.vpdpbssds.128` | `<4 x i32> (<4 x i32>, <16 x i8>, <16 x i8>)` | `none` | — | D | Missing |
| `llvm.x86.avx2.vpdpbssds.256` | `<8 x i32> (<8 x i32>, <32 x i8>, <32 x i8>)` | `none` | — | D | Missing |
| `llvm.x86.avx2.vpdpbsud.128` | `<4 x i32> (<4 x i32>, <16 x i8>, <16 x i8>)` | `none` | — | D | Missing |
| `llvm.x86.avx2.vpdpbsud.256` | `<8 x i32> (<8 x i32>, <32 x i8>, <32 x i8>)` | `none` | — | D | Missing |
| `llvm.x86.avx2.vpdpbsuds.128` | `<4 x i32> (<4 x i32>, <16 x i8>, <16 x i8>)` | `none` | — | D | Missing |
| `llvm.x86.avx2.vpdpbsuds.256` | `<8 x i32> (<8 x i32>, <32 x i8>, <32 x i8>)` | `none` | — | D | Missing |
| `llvm.x86.avx2.vpdpbuud.128` | `<4 x i32> (<4 x i32>, <16 x i8>, <16 x i8>)` | `none` | — | D | Missing |
| `llvm.x86.avx2.vpdpbuud.256` | `<8 x i32> (<8 x i32>, <32 x i8>, <32 x i8>)` | `none` | — | D | Missing |
| `llvm.x86.avx2.vpdpbuuds.128` | `<4 x i32> (<4 x i32>, <16 x i8>, <16 x i8>)` | `none` | — | D | Missing |
| `llvm.x86.avx2.vpdpbuuds.256` | `<8 x i32> (<8 x i32>, <32 x i8>, <32 x i8>)` | `none` | — | D | Missing |
| `llvm.x86.avx2.vpdpwsud.128` | `<4 x i32> (<4 x i32>, <8 x i16>, <8 x i16>)` | `none` | — | D | Missing |
| `llvm.x86.avx2.vpdpwsud.256` | `<8 x i32> (<8 x i32>, <16 x i16>, <16 x i16>)` | `none` | — | D | Missing |
| `llvm.x86.avx2.vpdpwsuds.128` | `<4 x i32> (<4 x i32>, <8 x i16>, <8 x i16>)` | `none` | — | D | Missing |
| `llvm.x86.avx2.vpdpwsuds.256` | `<8 x i32> (<8 x i32>, <16 x i16>, <16 x i16>)` | `none` | — | D | Missing |
| `llvm.x86.avx2.vpdpwusd.128` | `<4 x i32> (<4 x i32>, <8 x i16>, <8 x i16>)` | `none` | — | D | Missing |
| `llvm.x86.avx2.vpdpwusd.256` | `<8 x i32> (<8 x i32>, <16 x i16>, <16 x i16>)` | `none` | — | D | Missing |
| `llvm.x86.avx2.vpdpwusds.128` | `<4 x i32> (<4 x i32>, <8 x i16>, <8 x i16>)` | `none` | — | D | Missing |
| `llvm.x86.avx2.vpdpwusds.256` | `<8 x i32> (<8 x i32>, <16 x i16>, <16 x i16>)` | `none` | — | D | Missing |
| `llvm.x86.avx2.vpdpwuud.128` | `<4 x i32> (<4 x i32>, <8 x i16>, <8 x i16>)` | `none` | — | D | Missing |
| `llvm.x86.avx2.vpdpwuud.256` | `<8 x i32> (<8 x i32>, <16 x i16>, <16 x i16>)` | `none` | — | D | Missing |
| `llvm.x86.avx2.vpdpwuuds.128` | `<4 x i32> (<4 x i32>, <8 x i16>, <8 x i16>)` | `none` | — | D | Missing |
| `llvm.x86.avx2.vpdpwuuds.256` | `<8 x i32> (<8 x i32>, <16 x i16>, <16 x i16>)` | `none` | — | D | Missing |
| `llvm.x86.avx512.pmaddubs.w.512` | `<32 x i16> (<64 x i8>, <64 x i8>)` | `none` | — | D, IC | Well |
| `llvm.x86.avx512.pmaddw.d.512` | `<16 x i32> (<32 x i16>, <32 x i16>)` | `none` | — | D, commutative, IC | Missing |
| `llvm.x86.avx512.pmul.hr.sw.512` | `<32 x i16> (<32 x i16>, <32 x i16>)` | `none` | — | D, commutative, IC | Incomplete |
| `llvm.x86.avx512.pmulh.w.512` | `<32 x i16> (<32 x i16>, <32 x i16>)` | `none` | — | D, commutative, IC | Incomplete |
| `llvm.x86.avx512.pmulhu.w.512` | `<32 x i16> (<32 x i16>, <32 x i16>)` | `none` | — | D, commutative, IC | Incomplete |
| `llvm.x86.avx512.vpdpbusd.128` | `<4 x i32> (<4 x i32>, <16 x i8>, <16 x i8>)` | `none` | — | D | Incomplete |
| `llvm.x86.avx512.vpdpbusd.256` | `<8 x i32> (<8 x i32>, <32 x i8>, <32 x i8>)` | `none` | — | D | Incomplete |
| `llvm.x86.avx512.vpdpbusd.512` | `<16 x i32> (<16 x i32>, <64 x i8>, <64 x i8>)` | `none` | — | D | Incomplete |
| `llvm.x86.avx512.vpdpbusds.128` | `<4 x i32> (<4 x i32>, <16 x i8>, <16 x i8>)` | `none` | — | D | Incomplete |
| `llvm.x86.avx512.vpdpbusds.256` | `<8 x i32> (<8 x i32>, <32 x i8>, <32 x i8>)` | `none` | — | D | Incomplete |
| `llvm.x86.avx512.vpdpbusds.512` | `<16 x i32> (<16 x i32>, <64 x i8>, <64 x i8>)` | `none` | — | D | Incomplete |
| `llvm.x86.avx512.vpdpwssd.128` | `<4 x i32> (<4 x i32>, <8 x i16>, <8 x i16>)` | `none` | — | D | Incomplete |
| `llvm.x86.avx512.vpdpwssd.256` | `<8 x i32> (<8 x i32>, <16 x i16>, <16 x i16>)` | `none` | — | D | Incomplete |
| `llvm.x86.avx512.vpdpwssd.512` | `<16 x i32> (<16 x i32>, <32 x i16>, <32 x i16>)` | `none` | — | D | Incomplete |
| `llvm.x86.avx512.vpdpwssds.128` | `<4 x i32> (<4 x i32>, <8 x i16>, <8 x i16>)` | `none` | — | D | Incomplete |
| `llvm.x86.avx512.vpdpwssds.256` | `<8 x i32> (<8 x i32>, <16 x i16>, <16 x i16>)` | `none` | — | D | Incomplete |
| `llvm.x86.avx512.vpdpwssds.512` | `<16 x i32> (<16 x i32>, <32 x i16>, <32 x i16>)` | `none` | — | D | Incomplete |
| `llvm.x86.avx512.vpmadd52h.uq.128` | `<2 x i64> (<2 x i64>, <2 x i64>, <2 x i64>)` | `none` | — | D, IC | Well |
| `llvm.x86.avx512.vpmadd52h.uq.256` | `<4 x i64> (<4 x i64>, <4 x i64>, <4 x i64>)` | `none` | — | D, IC | Well |
| `llvm.x86.avx512.vpmadd52h.uq.512` | `<8 x i64> (<8 x i64>, <8 x i64>, <8 x i64>)` | `none` | — | D, IC | Well |
| `llvm.x86.avx512.vpmadd52l.uq.128` | `<2 x i64> (<2 x i64>, <2 x i64>, <2 x i64>)` | `none` | — | D, IC | Well |
| `llvm.x86.avx512.vpmadd52l.uq.256` | `<4 x i64> (<4 x i64>, <4 x i64>, <4 x i64>)` | `none` | — | D, IC | Well |
| `llvm.x86.avx512.vpmadd52l.uq.512` | `<8 x i64> (<8 x i64>, <8 x i64>, <8 x i64>)` | `none` | — | D, IC | Well |
| `llvm.x86.sse2.pmadd.wd` | `<4 x i32> (<8 x i16>, <8 x i16>)` | `none` | — | D, commutative, IC | Incomplete |
| `llvm.x86.sse2.pmulh.w` | `<8 x i16> (<8 x i16>, <8 x i16>)` | `none` | — | D, commutative, IC | Incomplete |
| `llvm.x86.sse2.pmulhu.w` | `<8 x i16> (<8 x i16>, <8 x i16>)` | `none` | — | D, commutative, IC | Incomplete |
| `llvm.x86.ssse3.pmadd.ub.sw.128` | `<8 x i16> (<16 x i8>, <16 x i8>)` | `none` | — | D, IC | Well |
| `llvm.x86.ssse3.pmul.hr.sw.128` | `<8 x i16> (<8 x i16>, <8 x i16>)` | `none` | — | D, commutative, IC | Incomplete |

### Packed string comparisons

| Intrinsic | LLVM signature | Memory | Immarg | Results and properties | Coverage |
|---|---|---|---|---|---|
| `llvm.x86.sse42.pcmpestri128` | `i32 (<16 x i8>, i32, <16 x i8>, i32, i8)` | `none` | 4 | D, defines EFLAGS | Well |
| `llvm.x86.sse42.pcmpestria128` | `i32 (<16 x i8>, i32, <16 x i8>, i32, i8)` | `none` | 4 | D, defines EFLAGS, !CF and !ZF | Well |
| `llvm.x86.sse42.pcmpestric128` | `i32 (<16 x i8>, i32, <16 x i8>, i32, i8)` | `none` | 4 | D, defines EFLAGS, CF | Well |
| `llvm.x86.sse42.pcmpestrio128` | `i32 (<16 x i8>, i32, <16 x i8>, i32, i8)` | `none` | 4 | D, defines EFLAGS, OF | Well |
| `llvm.x86.sse42.pcmpestris128` | `i32 (<16 x i8>, i32, <16 x i8>, i32, i8)` | `none` | 4 | D, defines EFLAGS, SF | Well |
| `llvm.x86.sse42.pcmpestriz128` | `i32 (<16 x i8>, i32, <16 x i8>, i32, i8)` | `none` | 4 | D, defines EFLAGS, ZF | Well |
| `llvm.x86.sse42.pcmpestrm128` | `<16 x i8> (<16 x i8>, i32, <16 x i8>, i32, i8)` | `none` | 4 | D, defines EFLAGS | Well |
| `llvm.x86.sse42.pcmpistri128` | `i32 (<16 x i8>, <16 x i8>, i8)` | `none` | 2 | D, defines EFLAGS | Well |
| `llvm.x86.sse42.pcmpistria128` | `i32 (<16 x i8>, <16 x i8>, i8)` | `none` | 2 | D, defines EFLAGS, !CF and !ZF | Well |
| `llvm.x86.sse42.pcmpistric128` | `i32 (<16 x i8>, <16 x i8>, i8)` | `none` | 2 | D, defines EFLAGS, CF | Well |
| `llvm.x86.sse42.pcmpistrio128` | `i32 (<16 x i8>, <16 x i8>, i8)` | `none` | 2 | D, defines EFLAGS, OF | Well |
| `llvm.x86.sse42.pcmpistris128` | `i32 (<16 x i8>, <16 x i8>, i8)` | `none` | 2 | D, defines EFLAGS, SF | Well |
| `llvm.x86.sse42.pcmpistriz128` | `i32 (<16 x i8>, <16 x i8>, i8)` | `none` | 2 | D, defines EFLAGS, ZF | Well |
| `llvm.x86.sse42.pcmpistrm128` | `<16 x i8> (<16 x i8>, <16 x i8>, i8)` | `none` | 2 | D, defines EFLAGS | Well |

### Carry, borrow, random and seed results

| Intrinsic | LLVM signature | Memory | Immarg | Results and properties | Coverage |
|---|---|---|---|---|---|
| `llvm.x86.addcarry.32` | `{ i8, i32 } (i8, i32, i32)` | `none` | — | D, defines EFLAGS, reads EFLAGS, 2 results, IC | Well |
| `llvm.x86.addcarry.64` | `{ i8, i64 } (i8, i64, i64)` | `none` | — | D, defines EFLAGS, reads EFLAGS, 2 results, IC | Well |
| `llvm.x86.rdrand.16` | `{ i16, i32 } ()` | `unknown` | — | defines EFLAGS, 2 results, second result from CF | Well |
| `llvm.x86.rdrand.32` | `{ i32, i32 } ()` | `unknown` | — | defines EFLAGS, 2 results, second result from CF | Well |
| `llvm.x86.rdrand.64` | `{ i64, i32 } ()` | `unknown` | — | defines EFLAGS, 2 results, second result from CF | Well |
| `llvm.x86.rdseed.16` | `{ i16, i32 } ()` | `unknown` | — | defines EFLAGS, 2 results, second result from CF | Well |
| `llvm.x86.rdseed.32` | `{ i32, i32 } ()` | `unknown` | — | defines EFLAGS, 2 results, second result from CF | Well |
| `llvm.x86.rdseed.64` | `{ i64, i32 } ()` | `unknown` | — | defines EFLAGS, 2 results, second result from CF | Well |
| `llvm.x86.subborrow.32` | `{ i8, i32 } (i8, i32, i32)` | `none` | — | D, defines EFLAGS, reads EFLAGS, 2 results | Well |
| `llvm.x86.subborrow.64` | `{ i8, i64 } (i8, i64, i64)` | `none` | — | D, defines EFLAGS, reads EFLAGS, 2 results | Well |

### Scalar bit manipulation and CRC

| Intrinsic | LLVM signature | Memory | Immarg | Results and properties | Coverage |
|---|---|---|---|---|---|
| `llvm.x86.bmi.bextr.32` | `i32 (i32, i32)` | `none` | — | D, defines EFLAGS, IC | Incomplete |
| `llvm.x86.bmi.bextr.64` | `i64 (i64, i64)` | `none` | — | D, defines EFLAGS, IC | Incomplete |
| `llvm.x86.bmi.bzhi.32` | `i32 (i32, i32)` | `none` | — | D, defines EFLAGS, IC | Incomplete |
| `llvm.x86.bmi.bzhi.64` | `i64 (i64, i64)` | `none` | — | D, defines EFLAGS, IC | Incomplete |
| `llvm.x86.sse42.crc32.32.16` | `i32 (i32, i16)` | `none` | — | D | Well |
| `llvm.x86.sse42.crc32.32.32` | `i32 (i32, i32)` | `none` | — | D | Well |
| `llvm.x86.sse42.crc32.32.8` | `i32 (i32, i8)` | `none` | — | D | Well |
| `llvm.x86.sse42.crc32.64.64` | `i64 (i64, i64)` | `none` | — | D | Well |
| `llvm.x86.tbm.bextri.u32` | `i32 (i32, i32)` | `none` | 1 | D, defines EFLAGS, IC | Missing |
| `llvm.x86.tbm.bextri.u64` | `i64 (i64, i64)` | `none` | 1 | D, defines EFLAGS, IC | Missing |

### Flag tests, scalar comparisons and explicit flags

| Intrinsic | LLVM signature | Memory | Immarg | Results and properties | Coverage |
|---|---|---|---|---|---|
| `llvm.x86.avx.ptestc.256` | `i32 (<4 x i64>, <4 x i64>)` | `none` | — | D, defines EFLAGS | Incomplete |
| `llvm.x86.avx.ptestnzc.256` | `i32 (<4 x i64>, <4 x i64>)` | `none` | — | D, defines EFLAGS | Incomplete |
| `llvm.x86.avx.ptestz.256` | `i32 (<4 x i64>, <4 x i64>)` | `none` | — | D, defines EFLAGS | Incomplete |
| `llvm.x86.avx.vtestc.pd` | `i32 (<2 x double>, <2 x double>)` | `none` | — | D, defines EFLAGS | Incomplete |
| `llvm.x86.avx.vtestc.pd.256` | `i32 (<4 x double>, <4 x double>)` | `none` | — | D, defines EFLAGS | Incomplete |
| `llvm.x86.avx.vtestc.ps` | `i32 (<4 x float>, <4 x float>)` | `none` | — | D, defines EFLAGS | Incomplete |
| `llvm.x86.avx.vtestc.ps.256` | `i32 (<8 x float>, <8 x float>)` | `none` | — | D, defines EFLAGS | Incomplete |
| `llvm.x86.avx.vtestnzc.pd` | `i32 (<2 x double>, <2 x double>)` | `none` | — | D, defines EFLAGS | Incomplete |
| `llvm.x86.avx.vtestnzc.pd.256` | `i32 (<4 x double>, <4 x double>)` | `none` | — | D, defines EFLAGS | Incomplete |
| `llvm.x86.avx.vtestnzc.ps` | `i32 (<4 x float>, <4 x float>)` | `none` | — | D, defines EFLAGS | Incomplete |
| `llvm.x86.avx.vtestnzc.ps.256` | `i32 (<8 x float>, <8 x float>)` | `none` | — | D, defines EFLAGS | Incomplete |
| `llvm.x86.avx.vtestz.pd` | `i32 (<2 x double>, <2 x double>)` | `none` | — | D, defines EFLAGS | Incomplete |
| `llvm.x86.avx.vtestz.pd.256` | `i32 (<4 x double>, <4 x double>)` | `none` | — | D, defines EFLAGS | Incomplete |
| `llvm.x86.avx.vtestz.ps` | `i32 (<4 x float>, <4 x float>)` | `none` | — | D, defines EFLAGS | Incomplete |
| `llvm.x86.avx.vtestz.ps.256` | `i32 (<8 x float>, <8 x float>)` | `none` | — | D, defines EFLAGS | Incomplete |
| `llvm.x86.avx10.vcomisbf16eq` | `i32 (<8 x bfloat>, <8 x bfloat>)` | `none` | — | D, defines EFLAGS | Missing |
| `llvm.x86.avx10.vcomisbf16ge` | `i32 (<8 x bfloat>, <8 x bfloat>)` | `none` | — | D, defines EFLAGS | Missing |
| `llvm.x86.avx10.vcomisbf16gt` | `i32 (<8 x bfloat>, <8 x bfloat>)` | `none` | — | D, defines EFLAGS | Missing |
| `llvm.x86.avx10.vcomisbf16le` | `i32 (<8 x bfloat>, <8 x bfloat>)` | `none` | — | D, defines EFLAGS | Missing |
| `llvm.x86.avx10.vcomisbf16lt` | `i32 (<8 x bfloat>, <8 x bfloat>)` | `none` | — | D, defines EFLAGS | Missing |
| `llvm.x86.avx10.vcomisbf16neq` | `i32 (<8 x bfloat>, <8 x bfloat>)` | `none` | — | D, defines EFLAGS | Missing |
| `llvm.x86.avx512.ktestc.b` | `i32 (<8 x i1>, <8 x i1>)` | `none` | — | D, defines EFLAGS | Missing |
| `llvm.x86.avx512.ktestc.d` | `i32 (<32 x i1>, <32 x i1>)` | `none` | — | D, defines EFLAGS | Missing |
| `llvm.x86.avx512.ktestc.q` | `i32 (<64 x i1>, <64 x i1>)` | `none` | — | D, defines EFLAGS | Missing |
| `llvm.x86.avx512.ktestc.w` | `i32 (<16 x i1>, <16 x i1>)` | `none` | — | D, defines EFLAGS | Missing |
| `llvm.x86.avx512.ktestz.b` | `i32 (<8 x i1>, <8 x i1>)` | `none` | — | D, defines EFLAGS | Missing |
| `llvm.x86.avx512.ktestz.d` | `i32 (<32 x i1>, <32 x i1>)` | `none` | — | D, defines EFLAGS | Missing |
| `llvm.x86.avx512.ktestz.q` | `i32 (<64 x i1>, <64 x i1>)` | `none` | — | D, defines EFLAGS | Missing |
| `llvm.x86.avx512.ktestz.w` | `i32 (<16 x i1>, <16 x i1>)` | `none` | — | D, defines EFLAGS | Missing |
| `llvm.x86.avx512.vcomi.sd` | `i32 (<2 x double>, <2 x double>, i32, i32)` | `none` | 2, 3 | D, defines EFLAGS, IC | Missing |
| `llvm.x86.avx512.vcomi.ss` | `i32 (<4 x float>, <4 x float>, i32, i32)` | `none` | 2, 3 | D, defines EFLAGS, IC | Missing |
| `llvm.x86.avx512fp16.vcomi.sh` | `i32 (<8 x half>, <8 x half>, i32, i32)` | `none` | 2, 3 | D, defines EFLAGS | Missing |
| `llvm.x86.flags.read.u32` | `i32 ()` | `unknown` | — | reads EFLAGS | Missing |
| `llvm.x86.flags.read.u64` | `i64 ()` | `unknown` | — | reads EFLAGS | Well |
| `llvm.x86.flags.write.u32` | `void (i32)` | `unknown` | — | defines EFLAGS | Missing |
| `llvm.x86.flags.write.u64` | `void (i64)` | `unknown` | — | defines EFLAGS | Well |
| `llvm.x86.sse.comieq.ss` | `i32 (<4 x float>, <4 x float>)` | `none` | — | D, defines EFLAGS, IC | Well |
| `llvm.x86.sse.comige.ss` | `i32 (<4 x float>, <4 x float>)` | `none` | — | D, defines EFLAGS, IC | Well |
| `llvm.x86.sse.comigt.ss` | `i32 (<4 x float>, <4 x float>)` | `none` | — | D, defines EFLAGS, IC | Well |
| `llvm.x86.sse.comile.ss` | `i32 (<4 x float>, <4 x float>)` | `none` | — | D, defines EFLAGS, IC | Well |
| `llvm.x86.sse.comilt.ss` | `i32 (<4 x float>, <4 x float>)` | `none` | — | D, defines EFLAGS, IC | Well |
| `llvm.x86.sse.comineq.ss` | `i32 (<4 x float>, <4 x float>)` | `none` | — | D, defines EFLAGS, IC | Well |
| `llvm.x86.sse.ucomieq.ss` | `i32 (<4 x float>, <4 x float>)` | `none` | — | D, defines EFLAGS, IC | Well |
| `llvm.x86.sse.ucomige.ss` | `i32 (<4 x float>, <4 x float>)` | `none` | — | D, defines EFLAGS, IC | Well |
| `llvm.x86.sse.ucomigt.ss` | `i32 (<4 x float>, <4 x float>)` | `none` | — | D, defines EFLAGS, IC | Well |
| `llvm.x86.sse.ucomile.ss` | `i32 (<4 x float>, <4 x float>)` | `none` | — | D, defines EFLAGS, IC | Well |
| `llvm.x86.sse.ucomilt.ss` | `i32 (<4 x float>, <4 x float>)` | `none` | — | D, defines EFLAGS, IC | Well |
| `llvm.x86.sse.ucomineq.ss` | `i32 (<4 x float>, <4 x float>)` | `none` | — | D, defines EFLAGS, IC | Well |
| `llvm.x86.sse2.comieq.sd` | `i32 (<2 x double>, <2 x double>)` | `none` | — | D, defines EFLAGS, IC | Well |
| `llvm.x86.sse2.comige.sd` | `i32 (<2 x double>, <2 x double>)` | `none` | — | D, defines EFLAGS, IC | Well |
| `llvm.x86.sse2.comigt.sd` | `i32 (<2 x double>, <2 x double>)` | `none` | — | D, defines EFLAGS, IC | Well |
| `llvm.x86.sse2.comile.sd` | `i32 (<2 x double>, <2 x double>)` | `none` | — | D, defines EFLAGS, IC | Well |
| `llvm.x86.sse2.comilt.sd` | `i32 (<2 x double>, <2 x double>)` | `none` | — | D, defines EFLAGS, IC | Well |
| `llvm.x86.sse2.comineq.sd` | `i32 (<2 x double>, <2 x double>)` | `none` | — | D, defines EFLAGS, IC | Well |
| `llvm.x86.sse2.ucomieq.sd` | `i32 (<2 x double>, <2 x double>)` | `none` | — | D, defines EFLAGS, IC | Well |
| `llvm.x86.sse2.ucomige.sd` | `i32 (<2 x double>, <2 x double>)` | `none` | — | D, defines EFLAGS, IC | Well |
| `llvm.x86.sse2.ucomigt.sd` | `i32 (<2 x double>, <2 x double>)` | `none` | — | D, defines EFLAGS, IC | Well |
| `llvm.x86.sse2.ucomile.sd` | `i32 (<2 x double>, <2 x double>)` | `none` | — | D, defines EFLAGS, IC | Well |
| `llvm.x86.sse2.ucomilt.sd` | `i32 (<2 x double>, <2 x double>)` | `none` | — | D, defines EFLAGS, IC | Well |
| `llvm.x86.sse2.ucomineq.sd` | `i32 (<2 x double>, <2 x double>)` | `none` | — | D, defines EFLAGS, IC | Well |
| `llvm.x86.sse41.ptestc` | `i32 (<2 x i64>, <2 x i64>)` | `none` | — | D, defines EFLAGS | Incomplete |
| `llvm.x86.sse41.ptestnzc` | `i32 (<2 x i64>, <2 x i64>)` | `none` | — | D, defines EFLAGS | Incomplete |
| `llvm.x86.sse41.ptestz` | `i32 (<2 x i64>, <2 x i64>)` | `none` | — | D, defines EFLAGS | Incomplete |
| `llvm.x86.testui` | `i8 ()` | `unknown` | — | defines EFLAGS | Well |
| `llvm.x86.xtest` | `i32 ()` | `unknown` | — | defines EFLAGS | Well |

### Contiguous loads, stores and mask moves

| Intrinsic | LLVM signature | Memory | Immarg | Results and properties | Coverage |
|---|---|---|---|---|---|
| `llvm.x86.avx.ldu.dq.256` | `<32 x i8> (ptr)` | `read` | — | D | Well |
| `llvm.x86.avx.maskload.pd` | `<2 x double> (ptr, <2 x i64>)` | `argmem: read` | — | D, IC | Well |
| `llvm.x86.avx.maskload.pd.256` | `<4 x double> (ptr, <4 x i64>)` | `argmem: read` | — | D, IC | Well |
| `llvm.x86.avx.maskload.ps` | `<4 x float> (ptr, <4 x i32>)` | `argmem: read` | — | D, IC | Well |
| `llvm.x86.avx.maskload.ps.256` | `<8 x float> (ptr, <8 x i32>)` | `argmem: read` | — | D, IC | Well |
| `llvm.x86.avx.maskstore.pd` | `void (ptr, <2 x i64>, <2 x double>)` | `argmem: readwrite` | — | IC | Well |
| `llvm.x86.avx.maskstore.pd.256` | `void (ptr, <4 x i64>, <4 x double>)` | `argmem: readwrite` | — | IC | Well |
| `llvm.x86.avx.maskstore.ps` | `void (ptr, <4 x i32>, <4 x float>)` | `argmem: readwrite` | — | IC | Well |
| `llvm.x86.avx.maskstore.ps.256` | `void (ptr, <8 x i32>, <8 x float>)` | `argmem: readwrite` | — | IC | Well |
| `llvm.x86.avx10.vmovrsb128` | `<16 x i8> (ptr)` | `read` | — | D | Missing |
| `llvm.x86.avx10.vmovrsb256` | `<32 x i8> (ptr)` | `read` | — | D | Missing |
| `llvm.x86.avx10.vmovrsb512` | `<64 x i8> (ptr)` | `read` | — | D | Missing |
| `llvm.x86.avx10.vmovrsd128` | `<4 x i32> (ptr)` | `read` | — | D | Missing |
| `llvm.x86.avx10.vmovrsd256` | `<8 x i32> (ptr)` | `read` | — | D | Missing |
| `llvm.x86.avx10.vmovrsd512` | `<16 x i32> (ptr)` | `read` | — | D | Missing |
| `llvm.x86.avx10.vmovrsq128` | `<2 x i64> (ptr)` | `read` | — | D | Missing |
| `llvm.x86.avx10.vmovrsq256` | `<4 x i64> (ptr)` | `read` | — | D | Missing |
| `llvm.x86.avx10.vmovrsq512` | `<8 x i64> (ptr)` | `read` | — | D | Missing |
| `llvm.x86.avx10.vmovrsw128` | `<8 x i16> (ptr)` | `read` | — | D | Missing |
| `llvm.x86.avx10.vmovrsw256` | `<16 x i16> (ptr)` | `read` | — | D | Missing |
| `llvm.x86.avx10.vmovrsw512` | `<32 x i16> (ptr)` | `read` | — | D | Missing |
| `llvm.x86.avx2.maskload.d` | `<4 x i32> (ptr, <4 x i32>)` | `argmem: read` | — | D, IC | Well |
| `llvm.x86.avx2.maskload.d.256` | `<8 x i32> (ptr, <8 x i32>)` | `argmem: read` | — | D, IC | Well |
| `llvm.x86.avx2.maskload.q` | `<2 x i64> (ptr, <2 x i64>)` | `argmem: read` | — | D, IC | Well |
| `llvm.x86.avx2.maskload.q.256` | `<4 x i64> (ptr, <4 x i64>)` | `argmem: read` | — | D, IC | Well |
| `llvm.x86.avx2.maskstore.d` | `void (ptr, <4 x i32>, <4 x i32>)` | `argmem: readwrite` | — | IC | Well |
| `llvm.x86.avx2.maskstore.d.256` | `void (ptr, <8 x i32>, <8 x i32>)` | `argmem: readwrite` | — | IC | Well |
| `llvm.x86.avx2.maskstore.q` | `void (ptr, <2 x i64>, <2 x i64>)` | `argmem: readwrite` | — | IC | Well |
| `llvm.x86.avx2.maskstore.q.256` | `void (ptr, <4 x i64>, <4 x i64>)` | `argmem: readwrite` | — | IC | Well |
| `llvm.x86.directstore32` | `void (ptr, i32)` | `unknown` | — | — | Well |
| `llvm.x86.directstore64` | `void (ptr, i64)` | `unknown` | — | — | Well |
| `llvm.x86.movdir64b` | `void (ptr, ptr)` | `unknown` | — | — | Well |
| `llvm.x86.movrsdi` | `i64 (ptr)` | `read` | — | — | Well |
| `llvm.x86.movrshi` | `i16 (ptr)` | `read` | — | — | Well |
| `llvm.x86.movrsqi` | `i8 (ptr)` | `read` | — | — | Well |
| `llvm.x86.movrssi` | `i32 (ptr)` | `read` | — | — | Well |
| `llvm.x86.sse2.maskmov.dqu` | `void (<16 x i8>, <16 x i8>, ptr)` | `unknown` | — | IC | Well |
| `llvm.x86.sse3.ldu.dq` | `<16 x i8> (ptr)` | `read` | — | D | Well |
| `llvm.x86.vbcstnebf162ps128` | `<4 x float> (ptr)` | `argmem: read` | — | D | Missing |
| `llvm.x86.vbcstnebf162ps256` | `<8 x float> (ptr)` | `argmem: read` | — | D | Missing |
| `llvm.x86.vbcstnesh2ps128` | `<4 x float> (ptr)` | `argmem: read` | — | D | Missing |
| `llvm.x86.vbcstnesh2ps256` | `<8 x float> (ptr)` | `argmem: read` | — | D | Missing |
| `llvm.x86.vcvtneebf162ps128` | `<4 x float> (ptr)` | `argmem: read` | — | D | Missing |
| `llvm.x86.vcvtneebf162ps256` | `<8 x float> (ptr)` | `argmem: read` | — | D | Missing |
| `llvm.x86.vcvtneeph2ps128` | `<4 x float> (ptr)` | `argmem: read` | — | D | Missing |
| `llvm.x86.vcvtneeph2ps256` | `<8 x float> (ptr)` | `argmem: read` | — | D | Missing |
| `llvm.x86.vcvtneobf162ps128` | `<4 x float> (ptr)` | `argmem: read` | — | D | Missing |
| `llvm.x86.vcvtneobf162ps256` | `<8 x float> (ptr)` | `argmem: read` | — | D | Missing |
| `llvm.x86.vcvtneoph2ps128` | `<4 x float> (ptr)` | `argmem: read` | — | D | Missing |
| `llvm.x86.vcvtneoph2ps256` | `<8 x float> (ptr)` | `argmem: read` | — | D | Missing |

### Indexed gather, scatter and packed memory

| Intrinsic | LLVM signature | Memory | Immarg | Results and properties | Coverage |
|---|---|---|---|---|---|
| `llvm.x86.avx2.gather.d.d` | `<4 x i32> (<4 x i32>, ptr, <4 x i32>, <4 x i32>, i8)` | `read` | 4 | D | Well |
| `llvm.x86.avx2.gather.d.d.256` | `<8 x i32> (<8 x i32>, ptr, <8 x i32>, <8 x i32>, i8)` | `read` | 4 | D | Well |
| `llvm.x86.avx2.gather.d.pd` | `<2 x double> (<2 x double>, ptr, <4 x i32>, <2 x double>, i8)` | `read` | 4 | D | Well |
| `llvm.x86.avx2.gather.d.pd.256` | `<4 x double> (<4 x double>, ptr, <4 x i32>, <4 x double>, i8)` | `read` | 4 | D | Well |
| `llvm.x86.avx2.gather.d.ps` | `<4 x float> (<4 x float>, ptr, <4 x i32>, <4 x float>, i8)` | `read` | 4 | D | Well |
| `llvm.x86.avx2.gather.d.ps.256` | `<8 x float> (<8 x float>, ptr, <8 x i32>, <8 x float>, i8)` | `read` | 4 | D | Well |
| `llvm.x86.avx2.gather.d.q` | `<2 x i64> (<2 x i64>, ptr, <4 x i32>, <2 x i64>, i8)` | `read` | 4 | D | Well |
| `llvm.x86.avx2.gather.d.q.256` | `<4 x i64> (<4 x i64>, ptr, <4 x i32>, <4 x i64>, i8)` | `read` | 4 | D | Well |
| `llvm.x86.avx2.gather.q.d` | `<4 x i32> (<4 x i32>, ptr, <2 x i64>, <4 x i32>, i8)` | `read` | 4 | D | Well |
| `llvm.x86.avx2.gather.q.d.256` | `<4 x i32> (<4 x i32>, ptr, <4 x i64>, <4 x i32>, i8)` | `read` | 4 | D | Well |
| `llvm.x86.avx2.gather.q.pd` | `<2 x double> (<2 x double>, ptr, <2 x i64>, <2 x double>, i8)` | `read` | 4 | D | Well |
| `llvm.x86.avx2.gather.q.pd.256` | `<4 x double> (<4 x double>, ptr, <4 x i64>, <4 x double>, i8)` | `read` | 4 | D | Well |
| `llvm.x86.avx2.gather.q.ps` | `<4 x float> (<4 x float>, ptr, <2 x i64>, <4 x float>, i8)` | `read` | 4 | D | Well |
| `llvm.x86.avx2.gather.q.ps.256` | `<4 x float> (<4 x float>, ptr, <4 x i64>, <4 x float>, i8)` | `read` | 4 | D | Well |
| `llvm.x86.avx2.gather.q.q` | `<2 x i64> (<2 x i64>, ptr, <2 x i64>, <2 x i64>, i8)` | `read` | 4 | D | Well |
| `llvm.x86.avx2.gather.q.q.256` | `<4 x i64> (<4 x i64>, ptr, <4 x i64>, <4 x i64>, i8)` | `read` | 4 | D | Well |
| `llvm.x86.avx512.gather.dpd.512` | `<8 x double> (<8 x double>, ptr, <8 x i32>, i8, i32)` | `read` | 4 | D | Missing |
| `llvm.x86.avx512.gather.dpi.512` | `<16 x i32> (<16 x i32>, ptr, <16 x i32>, i16, i32)` | `read` | 4 | D | Missing |
| `llvm.x86.avx512.gather.dpq.512` | `<8 x i64> (<8 x i64>, ptr, <8 x i32>, i8, i32)` | `read` | 4 | D | Missing |
| `llvm.x86.avx512.gather.dps.512` | `<16 x float> (<16 x float>, ptr, <16 x i32>, i16, i32)` | `read` | 4 | D | Missing |
| `llvm.x86.avx512.gather.qpd.512` | `<8 x double> (<8 x double>, ptr, <8 x i64>, i8, i32)` | `read` | 4 | D | Missing |
| `llvm.x86.avx512.gather.qpi.512` | `<8 x i32> (<8 x i32>, ptr, <8 x i64>, i8, i32)` | `read` | 4 | D | Missing |
| `llvm.x86.avx512.gather.qpq.512` | `<8 x i64> (<8 x i64>, ptr, <8 x i64>, i8, i32)` | `read` | 4 | D | Missing |
| `llvm.x86.avx512.gather.qps.512` | `<8 x float> (<8 x float>, ptr, <8 x i64>, i8, i32)` | `read` | 4 | D | Missing |
| `llvm.x86.avx512.gather3div2.df` | `<2 x double> (<2 x double>, ptr, <2 x i64>, i8, i32)` | `read` | 4 | D | Missing |
| `llvm.x86.avx512.gather3div2.di` | `<2 x i64> (<2 x i64>, ptr, <2 x i64>, i8, i32)` | `read` | 4 | D | Missing |
| `llvm.x86.avx512.gather3div4.df` | `<4 x double> (<4 x double>, ptr, <4 x i64>, i8, i32)` | `read` | 4 | D | Missing |
| `llvm.x86.avx512.gather3div4.di` | `<4 x i64> (<4 x i64>, ptr, <4 x i64>, i8, i32)` | `read` | 4 | D | Missing |
| `llvm.x86.avx512.gather3div4.sf` | `<4 x float> (<4 x float>, ptr, <2 x i64>, i8, i32)` | `read` | 4 | D | Missing |
| `llvm.x86.avx512.gather3div4.si` | `<4 x i32> (<4 x i32>, ptr, <2 x i64>, i8, i32)` | `read` | 4 | D | Missing |
| `llvm.x86.avx512.gather3div8.sf` | `<4 x float> (<4 x float>, ptr, <4 x i64>, i8, i32)` | `read` | 4 | D | Missing |
| `llvm.x86.avx512.gather3div8.si` | `<4 x i32> (<4 x i32>, ptr, <4 x i64>, i8, i32)` | `read` | 4 | D | Missing |
| `llvm.x86.avx512.gather3siv2.df` | `<2 x double> (<2 x double>, ptr, <4 x i32>, i8, i32)` | `read` | 4 | D | Missing |
| `llvm.x86.avx512.gather3siv2.di` | `<2 x i64> (<2 x i64>, ptr, <4 x i32>, i8, i32)` | `read` | 4 | D | Missing |
| `llvm.x86.avx512.gather3siv4.df` | `<4 x double> (<4 x double>, ptr, <4 x i32>, i8, i32)` | `read` | 4 | D | Missing |
| `llvm.x86.avx512.gather3siv4.di` | `<4 x i64> (<4 x i64>, ptr, <4 x i32>, i8, i32)` | `read` | 4 | D | Missing |
| `llvm.x86.avx512.gather3siv4.sf` | `<4 x float> (<4 x float>, ptr, <4 x i32>, i8, i32)` | `read` | 4 | D | Missing |
| `llvm.x86.avx512.gather3siv4.si` | `<4 x i32> (<4 x i32>, ptr, <4 x i32>, i8, i32)` | `read` | 4 | D | Missing |
| `llvm.x86.avx512.gather3siv8.sf` | `<8 x float> (<8 x float>, ptr, <8 x i32>, i8, i32)` | `read` | 4 | D | Missing |
| `llvm.x86.avx512.gather3siv8.si` | `<8 x i32> (<8 x i32>, ptr, <8 x i32>, i8, i32)` | `read` | 4 | D | Missing |
| `llvm.x86.avx512.mask.compress` | `V (V, V, mask(V))` | `none` | — | D, overloaded | Well |
| `llvm.x86.avx512.mask.expand` | `V (V, V, mask(V))` | `none` | — | D, overloaded | Well |
| `llvm.x86.avx512.mask.gather.dpd.512` | `<8 x double> (<8 x double>, ptr, <8 x i32>, <8 x i1>, i32)` | `read` | 4 | D | Well |
| `llvm.x86.avx512.mask.gather.dpi.512` | `<16 x i32> (<16 x i32>, ptr, <16 x i32>, <16 x i1>, i32)` | `read` | 4 | D | Well |
| `llvm.x86.avx512.mask.gather.dpq.512` | `<8 x i64> (<8 x i64>, ptr, <8 x i32>, <8 x i1>, i32)` | `read` | 4 | D | Well |
| `llvm.x86.avx512.mask.gather.dps.512` | `<16 x float> (<16 x float>, ptr, <16 x i32>, <16 x i1>, i32)` | `read` | 4 | D | Well |
| `llvm.x86.avx512.mask.gather.qpd.512` | `<8 x double> (<8 x double>, ptr, <8 x i64>, <8 x i1>, i32)` | `read` | 4 | D | Well |
| `llvm.x86.avx512.mask.gather.qpi.512` | `<8 x i32> (<8 x i32>, ptr, <8 x i64>, <8 x i1>, i32)` | `read` | 4 | D | Well |
| `llvm.x86.avx512.mask.gather.qpq.512` | `<8 x i64> (<8 x i64>, ptr, <8 x i64>, <8 x i1>, i32)` | `read` | 4 | D | Well |
| `llvm.x86.avx512.mask.gather.qps.512` | `<8 x float> (<8 x float>, ptr, <8 x i64>, <8 x i1>, i32)` | `read` | 4 | D | Well |
| `llvm.x86.avx512.mask.gather3div2.df` | `<2 x double> (<2 x double>, ptr, <2 x i64>, <2 x i1>, i32)` | `read` | 4 | D | Well |
| `llvm.x86.avx512.mask.gather3div2.di` | `<2 x i64> (<2 x i64>, ptr, <2 x i64>, <2 x i1>, i32)` | `read` | 4 | D | Well |
| `llvm.x86.avx512.mask.gather3div4.df` | `<4 x double> (<4 x double>, ptr, <4 x i64>, <4 x i1>, i32)` | `read` | 4 | D | Well |
| `llvm.x86.avx512.mask.gather3div4.di` | `<4 x i64> (<4 x i64>, ptr, <4 x i64>, <4 x i1>, i32)` | `read` | 4 | D | Well |
| `llvm.x86.avx512.mask.gather3div4.sf` | `<4 x float> (<4 x float>, ptr, <2 x i64>, <2 x i1>, i32)` | `read` | 4 | D | Well |
| `llvm.x86.avx512.mask.gather3div4.si` | `<4 x i32> (<4 x i32>, ptr, <2 x i64>, <2 x i1>, i32)` | `read` | 4 | D | Well |
| `llvm.x86.avx512.mask.gather3div8.sf` | `<4 x float> (<4 x float>, ptr, <4 x i64>, <4 x i1>, i32)` | `read` | 4 | D | Well |
| `llvm.x86.avx512.mask.gather3div8.si` | `<4 x i32> (<4 x i32>, ptr, <4 x i64>, <4 x i1>, i32)` | `read` | 4 | D | Well |
| `llvm.x86.avx512.mask.gather3siv2.df` | `<2 x double> (<2 x double>, ptr, <4 x i32>, <2 x i1>, i32)` | `read` | 4 | D | Well |
| `llvm.x86.avx512.mask.gather3siv2.di` | `<2 x i64> (<2 x i64>, ptr, <4 x i32>, <2 x i1>, i32)` | `read` | 4 | D | Well |
| `llvm.x86.avx512.mask.gather3siv4.df` | `<4 x double> (<4 x double>, ptr, <4 x i32>, <4 x i1>, i32)` | `read` | 4 | D | Well |
| `llvm.x86.avx512.mask.gather3siv4.di` | `<4 x i64> (<4 x i64>, ptr, <4 x i32>, <4 x i1>, i32)` | `read` | 4 | D | Well |
| `llvm.x86.avx512.mask.gather3siv4.sf` | `<4 x float> (<4 x float>, ptr, <4 x i32>, <4 x i1>, i32)` | `read` | 4 | D | Well |
| `llvm.x86.avx512.mask.gather3siv4.si` | `<4 x i32> (<4 x i32>, ptr, <4 x i32>, <4 x i1>, i32)` | `read` | 4 | D | Well |
| `llvm.x86.avx512.mask.gather3siv8.sf` | `<8 x float> (<8 x float>, ptr, <8 x i32>, <8 x i1>, i32)` | `read` | 4 | D | Well |
| `llvm.x86.avx512.mask.gather3siv8.si` | `<8 x i32> (<8 x i32>, ptr, <8 x i32>, <8 x i1>, i32)` | `read` | 4 | D | Well |
| `llvm.x86.avx512.mask.scatter.dpd.512` | `void (ptr, <8 x i1>, <8 x i32>, <8 x double>, i32)` | `unknown` | 4 | — | Missing |
| `llvm.x86.avx512.mask.scatter.dpi.512` | `void (ptr, <16 x i1>, <16 x i32>, <16 x i32>, i32)` | `unknown` | 4 | — | Missing |
| `llvm.x86.avx512.mask.scatter.dpq.512` | `void (ptr, <8 x i1>, <8 x i32>, <8 x i64>, i32)` | `unknown` | 4 | — | Missing |
| `llvm.x86.avx512.mask.scatter.dps.512` | `void (ptr, <16 x i1>, <16 x i32>, <16 x float>, i32)` | `unknown` | 4 | — | Missing |
| `llvm.x86.avx512.mask.scatter.qpd.512` | `void (ptr, <8 x i1>, <8 x i64>, <8 x double>, i32)` | `unknown` | 4 | — | Missing |
| `llvm.x86.avx512.mask.scatter.qpi.512` | `void (ptr, <8 x i1>, <8 x i64>, <8 x i32>, i32)` | `unknown` | 4 | — | Missing |
| `llvm.x86.avx512.mask.scatter.qpq.512` | `void (ptr, <8 x i1>, <8 x i64>, <8 x i64>, i32)` | `unknown` | 4 | — | Missing |
| `llvm.x86.avx512.mask.scatter.qps.512` | `void (ptr, <8 x i1>, <8 x i64>, <8 x float>, i32)` | `unknown` | 4 | — | Missing |
| `llvm.x86.avx512.mask.scatterdiv2.df` | `void (ptr, <2 x i1>, <2 x i64>, <2 x double>, i32)` | `unknown` | 4 | — | Well |
| `llvm.x86.avx512.mask.scatterdiv2.di` | `void (ptr, <2 x i1>, <2 x i64>, <2 x i64>, i32)` | `unknown` | 4 | — | Well |
| `llvm.x86.avx512.mask.scatterdiv4.df` | `void (ptr, <4 x i1>, <4 x i64>, <4 x double>, i32)` | `unknown` | 4 | — | Well |
| `llvm.x86.avx512.mask.scatterdiv4.di` | `void (ptr, <4 x i1>, <4 x i64>, <4 x i64>, i32)` | `unknown` | 4 | — | Well |
| `llvm.x86.avx512.mask.scatterdiv4.sf` | `void (ptr, <2 x i1>, <2 x i64>, <4 x float>, i32)` | `unknown` | 4 | — | Well |
| `llvm.x86.avx512.mask.scatterdiv4.si` | `void (ptr, <2 x i1>, <2 x i64>, <4 x i32>, i32)` | `unknown` | 4 | — | Well |
| `llvm.x86.avx512.mask.scatterdiv8.sf` | `void (ptr, <4 x i1>, <4 x i64>, <4 x float>, i32)` | `unknown` | 4 | — | Well |
| `llvm.x86.avx512.mask.scatterdiv8.si` | `void (ptr, <4 x i1>, <4 x i64>, <4 x i32>, i32)` | `unknown` | 4 | — | Well |
| `llvm.x86.avx512.mask.scattersiv2.df` | `void (ptr, <2 x i1>, <4 x i32>, <2 x double>, i32)` | `unknown` | 4 | — | Well |
| `llvm.x86.avx512.mask.scattersiv2.di` | `void (ptr, <2 x i1>, <4 x i32>, <2 x i64>, i32)` | `unknown` | 4 | — | Well |
| `llvm.x86.avx512.mask.scattersiv4.df` | `void (ptr, <4 x i1>, <4 x i32>, <4 x double>, i32)` | `unknown` | 4 | — | Well |
| `llvm.x86.avx512.mask.scattersiv4.di` | `void (ptr, <4 x i1>, <4 x i32>, <4 x i64>, i32)` | `unknown` | 4 | — | Well |
| `llvm.x86.avx512.mask.scattersiv4.sf` | `void (ptr, <4 x i1>, <4 x i32>, <4 x float>, i32)` | `unknown` | 4 | — | Well |
| `llvm.x86.avx512.mask.scattersiv4.si` | `void (ptr, <4 x i1>, <4 x i32>, <4 x i32>, i32)` | `unknown` | 4 | — | Well |
| `llvm.x86.avx512.mask.scattersiv8.sf` | `void (ptr, <8 x i1>, <8 x i32>, <8 x float>, i32)` | `unknown` | 4 | — | Well |
| `llvm.x86.avx512.mask.scattersiv8.si` | `void (ptr, <8 x i1>, <8 x i32>, <8 x i32>, i32)` | `unknown` | 4 | — | Well |
| `llvm.x86.avx512.scatter.dpd.512` | `void (ptr, i8, <8 x i32>, <8 x double>, i32)` | `unknown` | 4 | — | Missing |
| `llvm.x86.avx512.scatter.dpi.512` | `void (ptr, i16, <16 x i32>, <16 x i32>, i32)` | `unknown` | 4 | — | Missing |
| `llvm.x86.avx512.scatter.dpq.512` | `void (ptr, i8, <8 x i32>, <8 x i64>, i32)` | `unknown` | 4 | — | Missing |
| `llvm.x86.avx512.scatter.dps.512` | `void (ptr, i16, <16 x i32>, <16 x float>, i32)` | `unknown` | 4 | — | Missing |
| `llvm.x86.avx512.scatter.qpd.512` | `void (ptr, i8, <8 x i64>, <8 x double>, i32)` | `unknown` | 4 | — | Missing |
| `llvm.x86.avx512.scatter.qpi.512` | `void (ptr, i8, <8 x i64>, <8 x i32>, i32)` | `unknown` | 4 | — | Missing |
| `llvm.x86.avx512.scatter.qpq.512` | `void (ptr, i8, <8 x i64>, <8 x i64>, i32)` | `unknown` | 4 | — | Missing |
| `llvm.x86.avx512.scatter.qps.512` | `void (ptr, i8, <8 x i64>, <8 x float>, i32)` | `unknown` | 4 | — | Missing |
| `llvm.x86.avx512.scatterdiv2.df` | `void (ptr, i8, <2 x i64>, <2 x double>, i32)` | `unknown` | 4 | — | Missing |
| `llvm.x86.avx512.scatterdiv2.di` | `void (ptr, i8, <2 x i64>, <2 x i64>, i32)` | `unknown` | 4 | — | Missing |
| `llvm.x86.avx512.scatterdiv4.df` | `void (ptr, i8, <4 x i64>, <4 x double>, i32)` | `unknown` | 4 | — | Missing |
| `llvm.x86.avx512.scatterdiv4.di` | `void (ptr, i8, <4 x i64>, <4 x i64>, i32)` | `unknown` | 4 | — | Missing |
| `llvm.x86.avx512.scatterdiv4.sf` | `void (ptr, i8, <2 x i64>, <4 x float>, i32)` | `unknown` | 4 | — | Missing |
| `llvm.x86.avx512.scatterdiv4.si` | `void (ptr, i8, <2 x i64>, <4 x i32>, i32)` | `unknown` | 4 | — | Missing |
| `llvm.x86.avx512.scatterdiv8.sf` | `void (ptr, i8, <4 x i64>, <4 x float>, i32)` | `unknown` | 4 | — | Missing |
| `llvm.x86.avx512.scatterdiv8.si` | `void (ptr, i8, <4 x i64>, <4 x i32>, i32)` | `unknown` | 4 | — | Missing |
| `llvm.x86.avx512.scattersiv2.df` | `void (ptr, i8, <4 x i32>, <2 x double>, i32)` | `unknown` | 4 | — | Missing |
| `llvm.x86.avx512.scattersiv2.di` | `void (ptr, i8, <4 x i32>, <2 x i64>, i32)` | `unknown` | 4 | — | Missing |
| `llvm.x86.avx512.scattersiv4.df` | `void (ptr, i8, <4 x i32>, <4 x double>, i32)` | `unknown` | 4 | — | Missing |
| `llvm.x86.avx512.scattersiv4.di` | `void (ptr, i8, <4 x i32>, <4 x i64>, i32)` | `unknown` | 4 | — | Missing |
| `llvm.x86.avx512.scattersiv4.sf` | `void (ptr, i8, <4 x i32>, <4 x float>, i32)` | `unknown` | 4 | — | Missing |
| `llvm.x86.avx512.scattersiv4.si` | `void (ptr, i8, <4 x i32>, <4 x i32>, i32)` | `unknown` | 4 | — | Missing |
| `llvm.x86.avx512.scattersiv8.sf` | `void (ptr, i8, <8 x i32>, <8 x float>, i32)` | `unknown` | 4 | — | Missing |
| `llvm.x86.avx512.scattersiv8.si` | `void (ptr, i8, <8 x i32>, <8 x i32>, i32)` | `unknown` | 4 | — | Missing |

### Atomic memory operations

| Intrinsic | LLVM signature | Memory | Immarg | Results and properties | Coverage |
|---|---|---|---|---|---|
| `llvm.x86.aadd32` | `void (ptr, i32)` | `argmem: readwrite` | — | — | Well |
| `llvm.x86.aadd64` | `void (ptr, i64)` | `argmem: readwrite` | — | — | Well |
| `llvm.x86.aand32` | `void (ptr, i32)` | `argmem: readwrite` | — | — | Well |
| `llvm.x86.aand64` | `void (ptr, i64)` | `argmem: readwrite` | — | — | Well |
| `llvm.x86.aor32` | `void (ptr, i32)` | `argmem: readwrite` | — | — | Well |
| `llvm.x86.aor64` | `void (ptr, i64)` | `argmem: readwrite` | — | — | Well |
| `llvm.x86.atomic.add.cc` | `i8 (ptr, I, i32)` | `unknown` | 2 | defines EFLAGS, overloaded | Well |
| `llvm.x86.atomic.and.cc` | `i8 (ptr, I, i32)` | `unknown` | 2 | defines EFLAGS, overloaded | Well |
| `llvm.x86.atomic.btc` | `I (ptr, i8)` | `unknown` | 1 | defines EFLAGS, overloaded | Well |
| `llvm.x86.atomic.btc.rm` | `i8 (ptr, I)` | `unknown` | — | defines EFLAGS, overloaded | Well |
| `llvm.x86.atomic.btr` | `I (ptr, i8)` | `unknown` | 1 | defines EFLAGS, overloaded | Well |
| `llvm.x86.atomic.btr.rm` | `i8 (ptr, I)` | `unknown` | — | defines EFLAGS, overloaded | Well |
| `llvm.x86.atomic.bts` | `I (ptr, i8)` | `unknown` | 1 | defines EFLAGS, overloaded | Well |
| `llvm.x86.atomic.bts.rm` | `i8 (ptr, I)` | `unknown` | — | defines EFLAGS, overloaded | Well |
| `llvm.x86.atomic.or.cc` | `i8 (ptr, I, i32)` | `unknown` | 2 | defines EFLAGS, overloaded | Well |
| `llvm.x86.atomic.sub.cc` | `i8 (ptr, I, i32)` | `unknown` | 2 | defines EFLAGS, overloaded | Well |
| `llvm.x86.atomic.xor.cc` | `i8 (ptr, I, i32)` | `unknown` | 2 | defines EFLAGS, overloaded | Well |
| `llvm.x86.axor32` | `void (ptr, i32)` | `argmem: readwrite` | — | — | Well |
| `llvm.x86.axor64` | `void (ptr, i64)` | `argmem: readwrite` | — | — | Well |
| `llvm.x86.cmpccxadd32` | `i32 (ptr, i32, i32, i32)` | `argmem: readwrite` | 3 | defines EFLAGS | Well |
| `llvm.x86.cmpccxadd64` | `i64 (ptr, i64, i64, i32)` | `argmem: readwrite` | 3 | defines EFLAGS | Well |

### Vector shuffles, masks and ternary logic

| Intrinsic | LLVM signature | Memory | Immarg | Results and properties | Coverage |
|---|---|---|---|---|---|
| `llvm.x86.avx.blendv.pd.256` | `<4 x double> (<4 x double>, <4 x double>, <4 x double>)` | `none` | — | D, IC | Incomplete |
| `llvm.x86.avx.blendv.ps.256` | `<8 x float> (<8 x float>, <8 x float>, <8 x float>)` | `none` | — | D, IC | Incomplete |
| `llvm.x86.avx.movmsk.pd.256` | `i32 (<4 x double>)` | `none` | — | D, IC | Incomplete |
| `llvm.x86.avx.movmsk.ps.256` | `i32 (<8 x float>)` | `none` | — | D, IC | Incomplete |
| `llvm.x86.avx.vpermilvar.pd` | `<2 x double> (<2 x double>, <2 x i64>)` | `none` | — | D, IC | Incomplete |
| `llvm.x86.avx.vpermilvar.pd.256` | `<4 x double> (<4 x double>, <4 x i64>)` | `none` | — | D, IC | Incomplete |
| `llvm.x86.avx.vpermilvar.ps` | `<4 x float> (<4 x float>, <4 x i32>)` | `none` | — | D, IC | Incomplete |
| `llvm.x86.avx.vpermilvar.ps.256` | `<8 x float> (<8 x float>, <8 x i32>)` | `none` | — | D, IC | Incomplete |
| `llvm.x86.avx2.pblendvb` | `<32 x i8> (<32 x i8>, <32 x i8>, <32 x i8>)` | `none` | — | D, IC | Incomplete |
| `llvm.x86.avx2.permd` | `<8 x i32> (<8 x i32>, <8 x i32>)` | `none` | — | D, IC | Incomplete |
| `llvm.x86.avx2.permps` | `<8 x float> (<8 x float>, <8 x i32>)` | `none` | — | D, IC | Incomplete |
| `llvm.x86.avx2.pmovmskb` | `i32 (<32 x i8>)` | `none` | — | D, IC | Incomplete |
| `llvm.x86.avx2.pshuf.b` | `<32 x i8> (<32 x i8>, <32 x i8>)` | `none` | — | D, IC | Incomplete |
| `llvm.x86.avx512.broadcastmb.128` | `<2 x i64> (i8)` | `none` | — | D, LLVM upgrades | Missing |
| `llvm.x86.avx512.broadcastmb.256` | `<4 x i64> (i8)` | `none` | — | D, LLVM upgrades | Missing |
| `llvm.x86.avx512.broadcastmb.512` | `<8 x i64> (i8)` | `none` | — | D, LLVM upgrades | Missing |
| `llvm.x86.avx512.broadcastmw.128` | `<4 x i32> (i16)` | `none` | — | D, LLVM upgrades | Missing |
| `llvm.x86.avx512.broadcastmw.256` | `<8 x i32> (i16)` | `none` | — | D, LLVM upgrades | Missing |
| `llvm.x86.avx512.broadcastmw.512` | `<16 x i32> (i16)` | `none` | — | D, LLVM upgrades | Missing |
| `llvm.x86.avx512.conflict.d.128` | `<4 x i32> (<4 x i32>)` | `none` | — | D | Well |
| `llvm.x86.avx512.conflict.d.256` | `<8 x i32> (<8 x i32>)` | `none` | — | D | Well |
| `llvm.x86.avx512.conflict.d.512` | `<16 x i32> (<16 x i32>)` | `none` | — | D | Well |
| `llvm.x86.avx512.conflict.q.128` | `<2 x i64> (<2 x i64>)` | `none` | — | D | Well |
| `llvm.x86.avx512.conflict.q.256` | `<4 x i64> (<4 x i64>)` | `none` | — | D | Well |
| `llvm.x86.avx512.conflict.q.512` | `<8 x i64> (<8 x i64>)` | `none` | — | D | Well |
| `llvm.x86.avx512.kadd.b` | `<8 x i1> (<8 x i1>, <8 x i1>)` | `none` | — | D | Missing |
| `llvm.x86.avx512.kadd.d` | `<32 x i1> (<32 x i1>, <32 x i1>)` | `none` | — | D | Missing |
| `llvm.x86.avx512.kadd.q` | `<64 x i1> (<64 x i1>, <64 x i1>)` | `none` | — | D | Missing |
| `llvm.x86.avx512.kadd.w` | `<16 x i1> (<16 x i1>, <16 x i1>)` | `none` | — | D | Missing |
| `llvm.x86.avx512.mask.pmov.db.128` | `<16 x i8> (<4 x i32>, <16 x i8>, i8)` | `none` | — | D | Well |
| `llvm.x86.avx512.mask.pmov.db.256` | `<16 x i8> (<8 x i32>, <16 x i8>, i8)` | `none` | — | D | Well |
| `llvm.x86.avx512.mask.pmov.db.512` | `<16 x i8> (<16 x i32>, <16 x i8>, i16)` | `none` | — | D | Well |
| `llvm.x86.avx512.mask.pmov.db.mem.128` | `void (ptr, <4 x i32>, i8)` | `argmem: readwrite` | — | D | Well |
| `llvm.x86.avx512.mask.pmov.db.mem.256` | `void (ptr, <8 x i32>, i8)` | `argmem: readwrite` | — | D | Well |
| `llvm.x86.avx512.mask.pmov.db.mem.512` | `void (ptr, <16 x i32>, i16)` | `argmem: readwrite` | — | D | Well |
| `llvm.x86.avx512.mask.pmov.dw.128` | `<8 x i16> (<4 x i32>, <8 x i16>, i8)` | `none` | — | D | Well |
| `llvm.x86.avx512.mask.pmov.dw.256` | `<8 x i16> (<8 x i32>, <8 x i16>, i8)` | `none` | — | D | Well |
| `llvm.x86.avx512.mask.pmov.dw.512` | `<16 x i16> (<16 x i32>, <16 x i16>, i16)` | `none` | — | D | Well |
| `llvm.x86.avx512.mask.pmov.dw.mem.128` | `void (ptr, <4 x i32>, i8)` | `argmem: readwrite` | — | D | Well |
| `llvm.x86.avx512.mask.pmov.dw.mem.256` | `void (ptr, <8 x i32>, i8)` | `argmem: readwrite` | — | D | Well |
| `llvm.x86.avx512.mask.pmov.dw.mem.512` | `void (ptr, <16 x i32>, i16)` | `argmem: readwrite` | — | D | Well |
| `llvm.x86.avx512.mask.pmov.qb.128` | `<16 x i8> (<2 x i64>, <16 x i8>, i8)` | `none` | — | D | Well |
| `llvm.x86.avx512.mask.pmov.qb.256` | `<16 x i8> (<4 x i64>, <16 x i8>, i8)` | `none` | — | D | Well |
| `llvm.x86.avx512.mask.pmov.qb.512` | `<16 x i8> (<8 x i64>, <16 x i8>, i8)` | `none` | — | D | Well |
| `llvm.x86.avx512.mask.pmov.qb.mem.128` | `void (ptr, <2 x i64>, i8)` | `argmem: readwrite` | — | D | Well |
| `llvm.x86.avx512.mask.pmov.qb.mem.256` | `void (ptr, <4 x i64>, i8)` | `argmem: readwrite` | — | D | Well |
| `llvm.x86.avx512.mask.pmov.qb.mem.512` | `void (ptr, <8 x i64>, i8)` | `argmem: readwrite` | — | D | Well |
| `llvm.x86.avx512.mask.pmov.qd.128` | `<4 x i32> (<2 x i64>, <4 x i32>, i8)` | `none` | — | D | Well |
| `llvm.x86.avx512.mask.pmov.qd.mem.128` | `void (ptr, <2 x i64>, i8)` | `argmem: readwrite` | — | D | Well |
| `llvm.x86.avx512.mask.pmov.qd.mem.256` | `void (ptr, <4 x i64>, i8)` | `argmem: readwrite` | — | D | Well |
| `llvm.x86.avx512.mask.pmov.qd.mem.512` | `void (ptr, <8 x i64>, i8)` | `argmem: readwrite` | — | D | Well |
| `llvm.x86.avx512.mask.pmov.qw.128` | `<8 x i16> (<2 x i64>, <8 x i16>, i8)` | `none` | — | D | Well |
| `llvm.x86.avx512.mask.pmov.qw.256` | `<8 x i16> (<4 x i64>, <8 x i16>, i8)` | `none` | — | D | Well |
| `llvm.x86.avx512.mask.pmov.qw.512` | `<8 x i16> (<8 x i64>, <8 x i16>, i8)` | `none` | — | D | Well |
| `llvm.x86.avx512.mask.pmov.qw.mem.128` | `void (ptr, <2 x i64>, i8)` | `argmem: readwrite` | — | D | Well |
| `llvm.x86.avx512.mask.pmov.qw.mem.256` | `void (ptr, <4 x i64>, i8)` | `argmem: readwrite` | — | D | Well |
| `llvm.x86.avx512.mask.pmov.qw.mem.512` | `void (ptr, <8 x i64>, i8)` | `argmem: readwrite` | — | D | Well |
| `llvm.x86.avx512.mask.pmov.wb.128` | `<16 x i8> (<8 x i16>, <16 x i8>, i8)` | `none` | — | D | Well |
| `llvm.x86.avx512.mask.pmov.wb.mem.128` | `void (ptr, <8 x i16>, i8)` | `argmem: readwrite` | — | D | Well |
| `llvm.x86.avx512.mask.pmov.wb.mem.256` | `void (ptr, <16 x i16>, i16)` | `argmem: readwrite` | — | D | Well |
| `llvm.x86.avx512.mask.pmov.wb.mem.512` | `void (ptr, <32 x i16>, i32)` | `argmem: readwrite` | — | D | Well |
| `llvm.x86.avx512.mask.pmovs.db.128` | `<16 x i8> (<4 x i32>, <16 x i8>, i8)` | `none` | — | D | Well |
| `llvm.x86.avx512.mask.pmovs.db.256` | `<16 x i8> (<8 x i32>, <16 x i8>, i8)` | `none` | — | D | Well |
| `llvm.x86.avx512.mask.pmovs.db.512` | `<16 x i8> (<16 x i32>, <16 x i8>, i16)` | `none` | — | D | Incomplete |
| `llvm.x86.avx512.mask.pmovs.db.mem.128` | `void (ptr, <4 x i32>, i8)` | `argmem: readwrite` | — | D | Well |
| `llvm.x86.avx512.mask.pmovs.db.mem.256` | `void (ptr, <8 x i32>, i8)` | `argmem: readwrite` | — | D | Well |
| `llvm.x86.avx512.mask.pmovs.db.mem.512` | `void (ptr, <16 x i32>, i16)` | `argmem: readwrite` | — | D | Well |
| `llvm.x86.avx512.mask.pmovs.dw.128` | `<8 x i16> (<4 x i32>, <8 x i16>, i8)` | `none` | — | D | Well |
| `llvm.x86.avx512.mask.pmovs.dw.256` | `<8 x i16> (<8 x i32>, <8 x i16>, i8)` | `none` | — | D | Well |
| `llvm.x86.avx512.mask.pmovs.dw.512` | `<16 x i16> (<16 x i32>, <16 x i16>, i16)` | `none` | — | D | Well |
| `llvm.x86.avx512.mask.pmovs.dw.mem.128` | `void (ptr, <4 x i32>, i8)` | `argmem: readwrite` | — | D | Well |
| `llvm.x86.avx512.mask.pmovs.dw.mem.256` | `void (ptr, <8 x i32>, i8)` | `argmem: readwrite` | — | D | Well |
| `llvm.x86.avx512.mask.pmovs.dw.mem.512` | `void (ptr, <16 x i32>, i16)` | `argmem: readwrite` | — | D | Well |
| `llvm.x86.avx512.mask.pmovs.qb.128` | `<16 x i8> (<2 x i64>, <16 x i8>, i8)` | `none` | — | D | Well |
| `llvm.x86.avx512.mask.pmovs.qb.256` | `<16 x i8> (<4 x i64>, <16 x i8>, i8)` | `none` | — | D | Well |
| `llvm.x86.avx512.mask.pmovs.qb.512` | `<16 x i8> (<8 x i64>, <16 x i8>, i8)` | `none` | — | D | Well |
| `llvm.x86.avx512.mask.pmovs.qb.mem.128` | `void (ptr, <2 x i64>, i8)` | `argmem: readwrite` | — | D | Well |
| `llvm.x86.avx512.mask.pmovs.qb.mem.256` | `void (ptr, <4 x i64>, i8)` | `argmem: readwrite` | — | D | Well |
| `llvm.x86.avx512.mask.pmovs.qb.mem.512` | `void (ptr, <8 x i64>, i8)` | `argmem: readwrite` | — | D | Well |
| `llvm.x86.avx512.mask.pmovs.qd.128` | `<4 x i32> (<2 x i64>, <4 x i32>, i8)` | `none` | — | D | Well |
| `llvm.x86.avx512.mask.pmovs.qd.256` | `<4 x i32> (<4 x i64>, <4 x i32>, i8)` | `none` | — | D | Well |
| `llvm.x86.avx512.mask.pmovs.qd.512` | `<8 x i32> (<8 x i64>, <8 x i32>, i8)` | `none` | — | D | Well |
| `llvm.x86.avx512.mask.pmovs.qd.mem.128` | `void (ptr, <2 x i64>, i8)` | `argmem: readwrite` | — | D | Well |
| `llvm.x86.avx512.mask.pmovs.qd.mem.256` | `void (ptr, <4 x i64>, i8)` | `argmem: readwrite` | — | D | Well |
| `llvm.x86.avx512.mask.pmovs.qd.mem.512` | `void (ptr, <8 x i64>, i8)` | `argmem: readwrite` | — | D | Well |
| `llvm.x86.avx512.mask.pmovs.qw.128` | `<8 x i16> (<2 x i64>, <8 x i16>, i8)` | `none` | — | D | Well |
| `llvm.x86.avx512.mask.pmovs.qw.256` | `<8 x i16> (<4 x i64>, <8 x i16>, i8)` | `none` | — | D | Well |
| `llvm.x86.avx512.mask.pmovs.qw.512` | `<8 x i16> (<8 x i64>, <8 x i16>, i8)` | `none` | — | D | Well |
| `llvm.x86.avx512.mask.pmovs.qw.mem.128` | `void (ptr, <2 x i64>, i8)` | `argmem: readwrite` | — | D | Well |
| `llvm.x86.avx512.mask.pmovs.qw.mem.256` | `void (ptr, <4 x i64>, i8)` | `argmem: readwrite` | — | D | Well |
| `llvm.x86.avx512.mask.pmovs.qw.mem.512` | `void (ptr, <8 x i64>, i8)` | `argmem: readwrite` | — | D | Well |
| `llvm.x86.avx512.mask.pmovs.wb.128` | `<16 x i8> (<8 x i16>, <16 x i8>, i8)` | `none` | — | D | Well |
| `llvm.x86.avx512.mask.pmovs.wb.256` | `<16 x i8> (<16 x i16>, <16 x i8>, i16)` | `none` | — | D | Well |
| `llvm.x86.avx512.mask.pmovs.wb.512` | `<32 x i8> (<32 x i16>, <32 x i8>, i32)` | `none` | — | D | Well |
| `llvm.x86.avx512.mask.pmovs.wb.mem.128` | `void (ptr, <8 x i16>, i8)` | `argmem: readwrite` | — | D | Well |
| `llvm.x86.avx512.mask.pmovs.wb.mem.256` | `void (ptr, <16 x i16>, i16)` | `argmem: readwrite` | — | D | Well |
| `llvm.x86.avx512.mask.pmovs.wb.mem.512` | `void (ptr, <32 x i16>, i32)` | `argmem: readwrite` | — | D | Well |
| `llvm.x86.avx512.mask.pmovus.db.128` | `<16 x i8> (<4 x i32>, <16 x i8>, i8)` | `none` | — | D | Well |
| `llvm.x86.avx512.mask.pmovus.db.256` | `<16 x i8> (<8 x i32>, <16 x i8>, i8)` | `none` | — | D | Well |
| `llvm.x86.avx512.mask.pmovus.db.512` | `<16 x i8> (<16 x i32>, <16 x i8>, i16)` | `none` | — | D | Well |
| `llvm.x86.avx512.mask.pmovus.db.mem.128` | `void (ptr, <4 x i32>, i8)` | `argmem: readwrite` | — | D | Well |
| `llvm.x86.avx512.mask.pmovus.db.mem.256` | `void (ptr, <8 x i32>, i8)` | `argmem: readwrite` | — | D | Well |
| `llvm.x86.avx512.mask.pmovus.db.mem.512` | `void (ptr, <16 x i32>, i16)` | `argmem: readwrite` | — | D | Well |
| `llvm.x86.avx512.mask.pmovus.dw.128` | `<8 x i16> (<4 x i32>, <8 x i16>, i8)` | `none` | — | D | Well |
| `llvm.x86.avx512.mask.pmovus.dw.256` | `<8 x i16> (<8 x i32>, <8 x i16>, i8)` | `none` | — | D | Well |
| `llvm.x86.avx512.mask.pmovus.dw.512` | `<16 x i16> (<16 x i32>, <16 x i16>, i16)` | `none` | — | D | Well |
| `llvm.x86.avx512.mask.pmovus.dw.mem.128` | `void (ptr, <4 x i32>, i8)` | `argmem: readwrite` | — | D | Well |
| `llvm.x86.avx512.mask.pmovus.dw.mem.256` | `void (ptr, <8 x i32>, i8)` | `argmem: readwrite` | — | D | Well |
| `llvm.x86.avx512.mask.pmovus.dw.mem.512` | `void (ptr, <16 x i32>, i16)` | `argmem: readwrite` | — | D | Well |
| `llvm.x86.avx512.mask.pmovus.qb.128` | `<16 x i8> (<2 x i64>, <16 x i8>, i8)` | `none` | — | D | Well |
| `llvm.x86.avx512.mask.pmovus.qb.256` | `<16 x i8> (<4 x i64>, <16 x i8>, i8)` | `none` | — | D | Well |
| `llvm.x86.avx512.mask.pmovus.qb.512` | `<16 x i8> (<8 x i64>, <16 x i8>, i8)` | `none` | — | D | Well |
| `llvm.x86.avx512.mask.pmovus.qb.mem.128` | `void (ptr, <2 x i64>, i8)` | `argmem: readwrite` | — | D | Well |
| `llvm.x86.avx512.mask.pmovus.qb.mem.256` | `void (ptr, <4 x i64>, i8)` | `argmem: readwrite` | — | D | Well |
| `llvm.x86.avx512.mask.pmovus.qb.mem.512` | `void (ptr, <8 x i64>, i8)` | `argmem: readwrite` | — | D | Well |
| `llvm.x86.avx512.mask.pmovus.qd.128` | `<4 x i32> (<2 x i64>, <4 x i32>, i8)` | `none` | — | D | Well |
| `llvm.x86.avx512.mask.pmovus.qd.256` | `<4 x i32> (<4 x i64>, <4 x i32>, i8)` | `none` | — | D | Well |
| `llvm.x86.avx512.mask.pmovus.qd.512` | `<8 x i32> (<8 x i64>, <8 x i32>, i8)` | `none` | — | D | Well |
| `llvm.x86.avx512.mask.pmovus.qd.mem.128` | `void (ptr, <2 x i64>, i8)` | `argmem: readwrite` | — | D | Well |
| `llvm.x86.avx512.mask.pmovus.qd.mem.256` | `void (ptr, <4 x i64>, i8)` | `argmem: readwrite` | — | D | Well |
| `llvm.x86.avx512.mask.pmovus.qd.mem.512` | `void (ptr, <8 x i64>, i8)` | `argmem: readwrite` | — | D | Well |
| `llvm.x86.avx512.mask.pmovus.qw.128` | `<8 x i16> (<2 x i64>, <8 x i16>, i8)` | `none` | — | D | Well |
| `llvm.x86.avx512.mask.pmovus.qw.256` | `<8 x i16> (<4 x i64>, <8 x i16>, i8)` | `none` | — | D | Well |
| `llvm.x86.avx512.mask.pmovus.qw.512` | `<8 x i16> (<8 x i64>, <8 x i16>, i8)` | `none` | — | D | Well |
| `llvm.x86.avx512.mask.pmovus.qw.mem.128` | `void (ptr, <2 x i64>, i8)` | `argmem: readwrite` | — | D | Well |
| `llvm.x86.avx512.mask.pmovus.qw.mem.256` | `void (ptr, <4 x i64>, i8)` | `argmem: readwrite` | — | D | Well |
| `llvm.x86.avx512.mask.pmovus.qw.mem.512` | `void (ptr, <8 x i64>, i8)` | `argmem: readwrite` | — | D | Well |
| `llvm.x86.avx512.mask.pmovus.wb.128` | `<16 x i8> (<8 x i16>, <16 x i8>, i8)` | `none` | — | D | Well |
| `llvm.x86.avx512.mask.pmovus.wb.256` | `<16 x i8> (<16 x i16>, <16 x i8>, i16)` | `none` | — | D | Well |
| `llvm.x86.avx512.mask.pmovus.wb.512` | `<32 x i8> (<32 x i16>, <32 x i8>, i32)` | `none` | — | D | Well |
| `llvm.x86.avx512.mask.pmovus.wb.mem.128` | `void (ptr, <8 x i16>, i8)` | `argmem: readwrite` | — | D | Well |
| `llvm.x86.avx512.mask.pmovus.wb.mem.256` | `void (ptr, <16 x i16>, i16)` | `argmem: readwrite` | — | D | Well |
| `llvm.x86.avx512.mask.pmovus.wb.mem.512` | `void (ptr, <32 x i16>, i32)` | `argmem: readwrite` | — | D | Well |
| `llvm.x86.avx512.permvar.df.256` | `<4 x double> (<4 x double>, <4 x i64>)` | `none` | — | D, IC | Incomplete |
| `llvm.x86.avx512.permvar.df.512` | `<8 x double> (<8 x double>, <8 x i64>)` | `none` | — | D, IC | Incomplete |
| `llvm.x86.avx512.permvar.di.256` | `<4 x i64> (<4 x i64>, <4 x i64>)` | `none` | — | D, IC | Incomplete |
| `llvm.x86.avx512.permvar.di.512` | `<8 x i64> (<8 x i64>, <8 x i64>)` | `none` | — | D, IC | Incomplete |
| `llvm.x86.avx512.permvar.hi.128` | `<8 x i16> (<8 x i16>, <8 x i16>)` | `none` | — | D, IC | Incomplete |
| `llvm.x86.avx512.permvar.hi.256` | `<16 x i16> (<16 x i16>, <16 x i16>)` | `none` | — | D, IC | Incomplete |
| `llvm.x86.avx512.permvar.hi.512` | `<32 x i16> (<32 x i16>, <32 x i16>)` | `none` | — | D, IC | Incomplete |
| `llvm.x86.avx512.permvar.qi.128` | `<16 x i8> (<16 x i8>, <16 x i8>)` | `none` | — | D, IC | Incomplete |
| `llvm.x86.avx512.permvar.qi.256` | `<32 x i8> (<32 x i8>, <32 x i8>)` | `none` | — | D, IC | Incomplete |
| `llvm.x86.avx512.permvar.qi.512` | `<64 x i8> (<64 x i8>, <64 x i8>)` | `none` | — | D, IC | Incomplete |
| `llvm.x86.avx512.permvar.sf.512` | `<16 x float> (<16 x float>, <16 x i32>)` | `none` | — | D, IC | Incomplete |
| `llvm.x86.avx512.permvar.si.512` | `<16 x i32> (<16 x i32>, <16 x i32>)` | `none` | — | D, IC | Incomplete |
| `llvm.x86.avx512.pmultishift.qb.128` | `<16 x i8> (<16 x i8>, <16 x i8>)` | `none` | — | D | Well |
| `llvm.x86.avx512.pmultishift.qb.256` | `<32 x i8> (<32 x i8>, <32 x i8>)` | `none` | — | D | Well |
| `llvm.x86.avx512.pmultishift.qb.512` | `<64 x i8> (<64 x i8>, <64 x i8>)` | `none` | — | D | Well |
| `llvm.x86.avx512.pshuf.b.512` | `<64 x i8> (<64 x i8>, <64 x i8>)` | `none` | — | D, IC | Incomplete |
| `llvm.x86.avx512.pternlog.d.128` | `<4 x i32> (<4 x i32>, <4 x i32>, <4 x i32>, i32)` | `none` | 3 | D, IC | Incomplete |
| `llvm.x86.avx512.pternlog.d.256` | `<8 x i32> (<8 x i32>, <8 x i32>, <8 x i32>, i32)` | `none` | 3 | D, IC | Incomplete |
| `llvm.x86.avx512.pternlog.d.512` | `<16 x i32> (<16 x i32>, <16 x i32>, <16 x i32>, i32)` | `none` | 3 | D, IC | Incomplete |
| `llvm.x86.avx512.pternlog.q.128` | `<2 x i64> (<2 x i64>, <2 x i64>, <2 x i64>, i32)` | `none` | 3 | D, IC | Incomplete |
| `llvm.x86.avx512.pternlog.q.256` | `<4 x i64> (<4 x i64>, <4 x i64>, <4 x i64>, i32)` | `none` | 3 | D, IC | Incomplete |
| `llvm.x86.avx512.pternlog.q.512` | `<8 x i64> (<8 x i64>, <8 x i64>, <8 x i64>, i32)` | `none` | 3 | D, IC | Incomplete |
| `llvm.x86.avx512.vbmacor.v16hi` | `<16 x i16> (<16 x i16>, <16 x i16>, <16 x i16>)` | `none` | — | D | Missing |
| `llvm.x86.avx512.vbmacor.v32hi` | `<32 x i16> (<32 x i16>, <32 x i16>, <32 x i16>)` | `none` | — | D | Missing |
| `llvm.x86.avx512.vbmacxor.v16hi` | `<16 x i16> (<16 x i16>, <16 x i16>, <16 x i16>)` | `none` | — | D | Missing |
| `llvm.x86.avx512.vbmacxor.v32hi` | `<32 x i16> (<32 x i16>, <32 x i16>, <32 x i16>)` | `none` | — | D | Missing |
| `llvm.x86.avx512.vp2intersect.d.128` | `{ <4 x i1>, <4 x i1> } (<4 x i32>, <4 x i32>)` | `none` | — | D, 2 results | Missing |
| `llvm.x86.avx512.vp2intersect.d.256` | `{ <8 x i1>, <8 x i1> } (<8 x i32>, <8 x i32>)` | `none` | — | D, 2 results | Missing |
| `llvm.x86.avx512.vp2intersect.d.512` | `{ <16 x i1>, <16 x i1> } (<16 x i32>, <16 x i32>)` | `none` | — | D, 2 results | Missing |
| `llvm.x86.avx512.vp2intersect.q.128` | `{ <2 x i1>, <2 x i1> } (<2 x i64>, <2 x i64>)` | `none` | — | D, 2 results | Missing |
| `llvm.x86.avx512.vp2intersect.q.256` | `{ <4 x i1>, <4 x i1> } (<4 x i64>, <4 x i64>)` | `none` | — | D, 2 results | Missing |
| `llvm.x86.avx512.vp2intersect.q.512` | `{ <8 x i1>, <8 x i1> } (<8 x i64>, <8 x i64>)` | `none` | — | D, 2 results | Missing |
| `llvm.x86.avx512.vpermi2var.d.128` | `<4 x i32> (<4 x i32>, <4 x i32>, <4 x i32>)` | `none` | — | D, IC | Incomplete |
| `llvm.x86.avx512.vpermi2var.d.256` | `<8 x i32> (<8 x i32>, <8 x i32>, <8 x i32>)` | `none` | — | D, IC | Incomplete |
| `llvm.x86.avx512.vpermi2var.d.512` | `<16 x i32> (<16 x i32>, <16 x i32>, <16 x i32>)` | `none` | — | D, IC | Incomplete |
| `llvm.x86.avx512.vpermi2var.hi.128` | `<8 x i16> (<8 x i16>, <8 x i16>, <8 x i16>)` | `none` | — | D, IC | Incomplete |
| `llvm.x86.avx512.vpermi2var.hi.256` | `<16 x i16> (<16 x i16>, <16 x i16>, <16 x i16>)` | `none` | — | D, IC | Incomplete |
| `llvm.x86.avx512.vpermi2var.hi.512` | `<32 x i16> (<32 x i16>, <32 x i16>, <32 x i16>)` | `none` | — | D, IC | Incomplete |
| `llvm.x86.avx512.vpermi2var.pd.128` | `<2 x double> (<2 x double>, <2 x i64>, <2 x double>)` | `none` | — | D, IC | Incomplete |
| `llvm.x86.avx512.vpermi2var.pd.256` | `<4 x double> (<4 x double>, <4 x i64>, <4 x double>)` | `none` | — | D, IC | Incomplete |
| `llvm.x86.avx512.vpermi2var.pd.512` | `<8 x double> (<8 x double>, <8 x i64>, <8 x double>)` | `none` | — | D, IC | Incomplete |
| `llvm.x86.avx512.vpermi2var.ps.128` | `<4 x float> (<4 x float>, <4 x i32>, <4 x float>)` | `none` | — | D, IC | Incomplete |
| `llvm.x86.avx512.vpermi2var.ps.256` | `<8 x float> (<8 x float>, <8 x i32>, <8 x float>)` | `none` | — | D, IC | Incomplete |
| `llvm.x86.avx512.vpermi2var.ps.512` | `<16 x float> (<16 x float>, <16 x i32>, <16 x float>)` | `none` | — | D, IC | Incomplete |
| `llvm.x86.avx512.vpermi2var.q.128` | `<2 x i64> (<2 x i64>, <2 x i64>, <2 x i64>)` | `none` | — | D, IC | Incomplete |
| `llvm.x86.avx512.vpermi2var.q.256` | `<4 x i64> (<4 x i64>, <4 x i64>, <4 x i64>)` | `none` | — | D, IC | Incomplete |
| `llvm.x86.avx512.vpermi2var.q.512` | `<8 x i64> (<8 x i64>, <8 x i64>, <8 x i64>)` | `none` | — | D, IC | Incomplete |
| `llvm.x86.avx512.vpermi2var.qi.128` | `<16 x i8> (<16 x i8>, <16 x i8>, <16 x i8>)` | `none` | — | D, IC | Incomplete |
| `llvm.x86.avx512.vpermi2var.qi.256` | `<32 x i8> (<32 x i8>, <32 x i8>, <32 x i8>)` | `none` | — | D, IC | Incomplete |
| `llvm.x86.avx512.vpermi2var.qi.512` | `<64 x i8> (<64 x i8>, <64 x i8>, <64 x i8>)` | `none` | — | D, IC | Incomplete |
| `llvm.x86.avx512.vpermilvar.pd.512` | `<8 x double> (<8 x double>, <8 x i64>)` | `none` | — | D, IC | Incomplete |
| `llvm.x86.avx512.vpermilvar.ps.512` | `<16 x float> (<16 x float>, <16 x i32>)` | `none` | — | D, IC | Incomplete |
| `llvm.x86.avx512.vpshufbitqmb.128` | `<16 x i1> (<16 x i8>, <16 x i8>)` | `none` | — | D | Missing |
| `llvm.x86.avx512.vpshufbitqmb.256` | `<32 x i1> (<32 x i8>, <32 x i8>)` | `none` | — | D | Missing |
| `llvm.x86.avx512.vpshufbitqmb.512` | `<64 x i1> (<64 x i8>, <64 x i8>)` | `none` | — | D | Missing |
| `llvm.x86.sse.movmsk.ps` | `i32 (<4 x float>)` | `none` | — | D, IC | Incomplete |
| `llvm.x86.sse2.movmsk.pd` | `i32 (<2 x double>)` | `none` | — | D, IC | Incomplete |
| `llvm.x86.sse2.pmovmskb.128` | `i32 (<16 x i8>)` | `none` | — | D, IC | Incomplete |
| `llvm.x86.sse41.blendvpd` | `<2 x double> (<2 x double>, <2 x double>, <2 x double>)` | `none` | — | D, IC | Incomplete |
| `llvm.x86.sse41.blendvps` | `<4 x float> (<4 x float>, <4 x float>, <4 x float>)` | `none` | — | D, IC | Incomplete |
| `llvm.x86.sse41.insertps` | `<4 x float> (<4 x float>, <4 x float>, i8)` | `none` | 2 | D, IC | Missing |
| `llvm.x86.sse41.pblendvb` | `<16 x i8> (<16 x i8>, <16 x i8>, <16 x i8>)` | `none` | — | D, IC | Incomplete |
| `llvm.x86.ssse3.pshuf.b.128` | `<16 x i8> (<16 x i8>, <16 x i8>)` | `none` | — | D, IC | Incomplete |

### Packed shifts and integer lane arithmetic

| Intrinsic | LLVM signature | Memory | Immarg | Results and properties | Coverage |
|---|---|---|---|---|---|
| `llvm.x86.avx10.vmpsadbw.512` | `<32 x i16> (<64 x i8>, <64 x i8>, i8)` | `none` | 2 | D | Missing |
| `llvm.x86.avx2.mpsadbw` | `<16 x i16> (<32 x i8>, <32 x i8>, i8)` | `none` | 2 | D | Well |
| `llvm.x86.avx2.packssdw` | `<16 x i16> (<8 x i32>, <8 x i32>)` | `none` | — | D, IC | Incomplete |
| `llvm.x86.avx2.packsswb` | `<32 x i8> (<16 x i16>, <16 x i16>)` | `none` | — | D, IC | Incomplete |
| `llvm.x86.avx2.packusdw` | `<16 x i16> (<8 x i32>, <8 x i32>)` | `none` | — | D, IC | Incomplete |
| `llvm.x86.avx2.packuswb` | `<32 x i8> (<16 x i16>, <16 x i16>)` | `none` | — | D, IC | Incomplete |
| `llvm.x86.avx2.pavg.b` | `<32 x i8> (<32 x i8>, <32 x i8>)` | `none` | — | D, commutative | Well |
| `llvm.x86.avx2.pavg.w` | `<16 x i16> (<16 x i16>, <16 x i16>)` | `none` | — | D, commutative | Well |
| `llvm.x86.avx2.phadd.d` | `<8 x i32> (<8 x i32>, <8 x i32>)` | `none` | — | D | Well |
| `llvm.x86.avx2.phadd.sw` | `<16 x i16> (<16 x i16>, <16 x i16>)` | `none` | — | D | Well |
| `llvm.x86.avx2.phadd.w` | `<16 x i16> (<16 x i16>, <16 x i16>)` | `none` | — | D | Well |
| `llvm.x86.avx2.phsub.d` | `<8 x i32> (<8 x i32>, <8 x i32>)` | `none` | — | D | Well |
| `llvm.x86.avx2.phsub.sw` | `<16 x i16> (<16 x i16>, <16 x i16>)` | `none` | — | D | Well |
| `llvm.x86.avx2.phsub.w` | `<16 x i16> (<16 x i16>, <16 x i16>)` | `none` | — | D | Well |
| `llvm.x86.avx2.psad.bw` | `<4 x i64> (<32 x i8>, <32 x i8>)` | `none` | — | D, commutative | Well |
| `llvm.x86.avx2.psign.b` | `<32 x i8> (<32 x i8>, <32 x i8>)` | `none` | — | D | Well |
| `llvm.x86.avx2.psign.d` | `<8 x i32> (<8 x i32>, <8 x i32>)` | `none` | — | D | Well |
| `llvm.x86.avx2.psign.w` | `<16 x i16> (<16 x i16>, <16 x i16>)` | `none` | — | D | Well |
| `llvm.x86.avx2.psll.d` | `<8 x i32> (<8 x i32>, <4 x i32>)` | `none` | — | D, IC | Incomplete |
| `llvm.x86.avx2.psll.q` | `<4 x i64> (<4 x i64>, <2 x i64>)` | `none` | — | D, IC | Incomplete |
| `llvm.x86.avx2.psll.w` | `<16 x i16> (<16 x i16>, <8 x i16>)` | `none` | — | D, IC | Incomplete |
| `llvm.x86.avx2.pslli.d` | `<8 x i32> (<8 x i32>, i32)` | `none` | — | D, IC | Incomplete |
| `llvm.x86.avx2.pslli.q` | `<4 x i64> (<4 x i64>, i32)` | `none` | — | D, IC | Incomplete |
| `llvm.x86.avx2.pslli.w` | `<16 x i16> (<16 x i16>, i32)` | `none` | — | D, IC | Incomplete |
| `llvm.x86.avx2.psllv.d` | `<4 x i32> (<4 x i32>, <4 x i32>)` | `none` | — | D, IC | Incomplete |
| `llvm.x86.avx2.psllv.d.256` | `<8 x i32> (<8 x i32>, <8 x i32>)` | `none` | — | D, IC | Incomplete |
| `llvm.x86.avx2.psllv.q` | `<2 x i64> (<2 x i64>, <2 x i64>)` | `none` | — | D, IC | Incomplete |
| `llvm.x86.avx2.psllv.q.256` | `<4 x i64> (<4 x i64>, <4 x i64>)` | `none` | — | D, IC | Incomplete |
| `llvm.x86.avx2.psra.d` | `<8 x i32> (<8 x i32>, <4 x i32>)` | `none` | — | D, IC | Incomplete |
| `llvm.x86.avx2.psra.w` | `<16 x i16> (<16 x i16>, <8 x i16>)` | `none` | — | D, IC | Incomplete |
| `llvm.x86.avx2.psrai.d` | `<8 x i32> (<8 x i32>, i32)` | `none` | — | D, IC | Incomplete |
| `llvm.x86.avx2.psrai.w` | `<16 x i16> (<16 x i16>, i32)` | `none` | — | D, IC | Incomplete |
| `llvm.x86.avx2.psrav.d` | `<4 x i32> (<4 x i32>, <4 x i32>)` | `none` | — | D, IC | Incomplete |
| `llvm.x86.avx2.psrav.d.256` | `<8 x i32> (<8 x i32>, <8 x i32>)` | `none` | — | D, IC | Incomplete |
| `llvm.x86.avx2.psrl.d` | `<8 x i32> (<8 x i32>, <4 x i32>)` | `none` | — | D, IC | Incomplete |
| `llvm.x86.avx2.psrl.q` | `<4 x i64> (<4 x i64>, <2 x i64>)` | `none` | — | D, IC | Incomplete |
| `llvm.x86.avx2.psrl.w` | `<16 x i16> (<16 x i16>, <8 x i16>)` | `none` | — | D, IC | Incomplete |
| `llvm.x86.avx2.psrli.d` | `<8 x i32> (<8 x i32>, i32)` | `none` | — | D, IC | Incomplete |
| `llvm.x86.avx2.psrli.q` | `<4 x i64> (<4 x i64>, i32)` | `none` | — | D, IC | Incomplete |
| `llvm.x86.avx2.psrli.w` | `<16 x i16> (<16 x i16>, i32)` | `none` | — | D, IC | Incomplete |
| `llvm.x86.avx2.psrlv.d` | `<4 x i32> (<4 x i32>, <4 x i32>)` | `none` | — | D, IC | Incomplete |
| `llvm.x86.avx2.psrlv.d.256` | `<8 x i32> (<8 x i32>, <8 x i32>)` | `none` | — | D, IC | Incomplete |
| `llvm.x86.avx2.psrlv.q` | `<2 x i64> (<2 x i64>, <2 x i64>)` | `none` | — | D, IC | Incomplete |
| `llvm.x86.avx2.psrlv.q.256` | `<4 x i64> (<4 x i64>, <4 x i64>)` | `none` | — | D, IC | Incomplete |
| `llvm.x86.avx512.dbpsadbw.128` | `<8 x i16> (<16 x i8>, <16 x i8>, i32)` | `none` | 2 | D | Well |
| `llvm.x86.avx512.dbpsadbw.256` | `<16 x i16> (<32 x i8>, <32 x i8>, i32)` | `none` | 2 | D | Well |
| `llvm.x86.avx512.dbpsadbw.512` | `<32 x i16> (<64 x i8>, <64 x i8>, i32)` | `none` | 2 | D | Well |
| `llvm.x86.avx512.packssdw.512` | `<32 x i16> (<16 x i32>, <16 x i32>)` | `none` | — | D, IC | Incomplete |
| `llvm.x86.avx512.packsswb.512` | `<64 x i8> (<32 x i16>, <32 x i16>)` | `none` | — | D, IC | Incomplete |
| `llvm.x86.avx512.packusdw.512` | `<32 x i16> (<16 x i32>, <16 x i32>)` | `none` | — | D, IC | Incomplete |
| `llvm.x86.avx512.packuswb.512` | `<64 x i8> (<32 x i16>, <32 x i16>)` | `none` | — | D, IC | Incomplete |
| `llvm.x86.avx512.pavg.b.512` | `<64 x i8> (<64 x i8>, <64 x i8>)` | `none` | — | D | Well |
| `llvm.x86.avx512.pavg.w.512` | `<32 x i16> (<32 x i16>, <32 x i16>)` | `none` | — | D | Well |
| `llvm.x86.avx512.psad.bw.512` | `<8 x i64> (<64 x i8>, <64 x i8>)` | `none` | — | D, commutative | Well |
| `llvm.x86.avx512.psll.d.512` | `<16 x i32> (<16 x i32>, <4 x i32>)` | `none` | — | D, IC | Incomplete |
| `llvm.x86.avx512.psll.q.512` | `<8 x i64> (<8 x i64>, <2 x i64>)` | `none` | — | D, IC | Incomplete |
| `llvm.x86.avx512.psll.w.512` | `<32 x i16> (<32 x i16>, <8 x i16>)` | `none` | — | D, IC | Incomplete |
| `llvm.x86.avx512.pslli.d.512` | `<16 x i32> (<16 x i32>, i32)` | `none` | — | D, IC | Incomplete |
| `llvm.x86.avx512.pslli.q.512` | `<8 x i64> (<8 x i64>, i32)` | `none` | — | D, IC | Incomplete |
| `llvm.x86.avx512.pslli.w.512` | `<32 x i16> (<32 x i16>, i32)` | `none` | — | D, IC | Incomplete |
| `llvm.x86.avx512.psllv.d.512` | `<16 x i32> (<16 x i32>, <16 x i32>)` | `none` | — | D, IC | Incomplete |
| `llvm.x86.avx512.psllv.q.512` | `<8 x i64> (<8 x i64>, <8 x i64>)` | `none` | — | D, IC | Incomplete |
| `llvm.x86.avx512.psllv.w.128` | `<8 x i16> (<8 x i16>, <8 x i16>)` | `none` | — | D, IC | Incomplete |
| `llvm.x86.avx512.psllv.w.256` | `<16 x i16> (<16 x i16>, <16 x i16>)` | `none` | — | D, IC | Incomplete |
| `llvm.x86.avx512.psllv.w.512` | `<32 x i16> (<32 x i16>, <32 x i16>)` | `none` | — | D, IC | Incomplete |
| `llvm.x86.avx512.psra.d.512` | `<16 x i32> (<16 x i32>, <4 x i32>)` | `none` | — | D, IC | Incomplete |
| `llvm.x86.avx512.psra.q.128` | `<2 x i64> (<2 x i64>, <2 x i64>)` | `none` | — | D, IC | Incomplete |
| `llvm.x86.avx512.psra.q.256` | `<4 x i64> (<4 x i64>, <2 x i64>)` | `none` | — | D, IC | Incomplete |
| `llvm.x86.avx512.psra.q.512` | `<8 x i64> (<8 x i64>, <2 x i64>)` | `none` | — | D, IC | Incomplete |
| `llvm.x86.avx512.psra.w.512` | `<32 x i16> (<32 x i16>, <8 x i16>)` | `none` | — | D, IC | Incomplete |
| `llvm.x86.avx512.psrai.d.512` | `<16 x i32> (<16 x i32>, i32)` | `none` | — | D, IC | Incomplete |
| `llvm.x86.avx512.psrai.q.128` | `<2 x i64> (<2 x i64>, i32)` | `none` | — | D, IC | Incomplete |
| `llvm.x86.avx512.psrai.q.256` | `<4 x i64> (<4 x i64>, i32)` | `none` | — | D, IC | Incomplete |
| `llvm.x86.avx512.psrai.q.512` | `<8 x i64> (<8 x i64>, i32)` | `none` | — | D, IC | Incomplete |
| `llvm.x86.avx512.psrai.w.512` | `<32 x i16> (<32 x i16>, i32)` | `none` | — | D, IC | Incomplete |
| `llvm.x86.avx512.psrav.d.512` | `<16 x i32> (<16 x i32>, <16 x i32>)` | `none` | — | D, IC | Incomplete |
| `llvm.x86.avx512.psrav.q.128` | `<2 x i64> (<2 x i64>, <2 x i64>)` | `none` | — | D, IC | Incomplete |
| `llvm.x86.avx512.psrav.q.256` | `<4 x i64> (<4 x i64>, <4 x i64>)` | `none` | — | D, IC | Incomplete |
| `llvm.x86.avx512.psrav.q.512` | `<8 x i64> (<8 x i64>, <8 x i64>)` | `none` | — | D, IC | Incomplete |
| `llvm.x86.avx512.psrav.w.128` | `<8 x i16> (<8 x i16>, <8 x i16>)` | `none` | — | D, IC | Incomplete |
| `llvm.x86.avx512.psrav.w.256` | `<16 x i16> (<16 x i16>, <16 x i16>)` | `none` | — | D, IC | Incomplete |
| `llvm.x86.avx512.psrav.w.512` | `<32 x i16> (<32 x i16>, <32 x i16>)` | `none` | — | D, IC | Incomplete |
| `llvm.x86.avx512.psrl.d.512` | `<16 x i32> (<16 x i32>, <4 x i32>)` | `none` | — | D, IC | Incomplete |
| `llvm.x86.avx512.psrl.q.512` | `<8 x i64> (<8 x i64>, <2 x i64>)` | `none` | — | D, IC | Incomplete |
| `llvm.x86.avx512.psrl.w.512` | `<32 x i16> (<32 x i16>, <8 x i16>)` | `none` | — | D, IC | Incomplete |
| `llvm.x86.avx512.psrli.d.512` | `<16 x i32> (<16 x i32>, i32)` | `none` | — | D, IC | Incomplete |
| `llvm.x86.avx512.psrli.q.512` | `<8 x i64> (<8 x i64>, i32)` | `none` | — | D, IC | Incomplete |
| `llvm.x86.avx512.psrli.w.512` | `<32 x i16> (<32 x i16>, i32)` | `none` | — | D, IC | Incomplete |
| `llvm.x86.avx512.psrlv.d.512` | `<16 x i32> (<16 x i32>, <16 x i32>)` | `none` | — | D, IC | Incomplete |
| `llvm.x86.avx512.psrlv.q.512` | `<8 x i64> (<8 x i64>, <8 x i64>)` | `none` | — | D, IC | Incomplete |
| `llvm.x86.avx512.psrlv.w.128` | `<8 x i16> (<8 x i16>, <8 x i16>)` | `none` | — | D, IC | Incomplete |
| `llvm.x86.avx512.psrlv.w.256` | `<16 x i16> (<16 x i16>, <16 x i16>)` | `none` | — | D, IC | Incomplete |
| `llvm.x86.avx512.psrlv.w.512` | `<32 x i16> (<32 x i16>, <32 x i16>)` | `none` | — | D, IC | Incomplete |
| `llvm.x86.sse2.packssdw.128` | `<8 x i16> (<4 x i32>, <4 x i32>)` | `none` | — | D, IC | Incomplete |
| `llvm.x86.sse2.packsswb.128` | `<16 x i8> (<8 x i16>, <8 x i16>)` | `none` | — | D, IC | Incomplete |
| `llvm.x86.sse2.packuswb.128` | `<16 x i8> (<8 x i16>, <8 x i16>)` | `none` | — | D, IC | Incomplete |
| `llvm.x86.sse2.pavg.b` | `<16 x i8> (<16 x i8>, <16 x i8>)` | `none` | — | D, commutative | Well |
| `llvm.x86.sse2.pavg.w` | `<8 x i16> (<8 x i16>, <8 x i16>)` | `none` | — | D, commutative | Well |
| `llvm.x86.sse2.psad.bw` | `<2 x i64> (<16 x i8>, <16 x i8>)` | `none` | — | D, commutative | Well |
| `llvm.x86.sse2.psll.d` | `<4 x i32> (<4 x i32>, <4 x i32>)` | `none` | — | D, IC | Incomplete |
| `llvm.x86.sse2.psll.q` | `<2 x i64> (<2 x i64>, <2 x i64>)` | `none` | — | D, IC | Incomplete |
| `llvm.x86.sse2.psll.w` | `<8 x i16> (<8 x i16>, <8 x i16>)` | `none` | — | D, IC | Incomplete |
| `llvm.x86.sse2.pslli.d` | `<4 x i32> (<4 x i32>, i32)` | `none` | — | D, IC | Incomplete |
| `llvm.x86.sse2.pslli.q` | `<2 x i64> (<2 x i64>, i32)` | `none` | — | D, IC | Incomplete |
| `llvm.x86.sse2.pslli.w` | `<8 x i16> (<8 x i16>, i32)` | `none` | — | D, IC | Incomplete |
| `llvm.x86.sse2.psra.d` | `<4 x i32> (<4 x i32>, <4 x i32>)` | `none` | — | D, IC | Incomplete |
| `llvm.x86.sse2.psra.w` | `<8 x i16> (<8 x i16>, <8 x i16>)` | `none` | — | D, IC | Incomplete |
| `llvm.x86.sse2.psrai.d` | `<4 x i32> (<4 x i32>, i32)` | `none` | — | D, IC | Incomplete |
| `llvm.x86.sse2.psrai.w` | `<8 x i16> (<8 x i16>, i32)` | `none` | — | D, IC | Incomplete |
| `llvm.x86.sse2.psrl.d` | `<4 x i32> (<4 x i32>, <4 x i32>)` | `none` | — | D, IC | Incomplete |
| `llvm.x86.sse2.psrl.q` | `<2 x i64> (<2 x i64>, <2 x i64>)` | `none` | — | D, IC | Incomplete |
| `llvm.x86.sse2.psrl.w` | `<8 x i16> (<8 x i16>, <8 x i16>)` | `none` | — | D, IC | Incomplete |
| `llvm.x86.sse2.psrli.d` | `<4 x i32> (<4 x i32>, i32)` | `none` | — | D, IC | Incomplete |
| `llvm.x86.sse2.psrli.q` | `<2 x i64> (<2 x i64>, i32)` | `none` | — | D, IC | Incomplete |
| `llvm.x86.sse2.psrli.w` | `<8 x i16> (<8 x i16>, i32)` | `none` | — | D, IC | Incomplete |
| `llvm.x86.sse41.mpsadbw` | `<8 x i16> (<16 x i8>, <16 x i8>, i8)` | `none` | 2 | D | Well |
| `llvm.x86.sse41.packusdw` | `<8 x i16> (<4 x i32>, <4 x i32>)` | `none` | — | D, IC | Incomplete |
| `llvm.x86.sse41.phminposuw` | `<8 x i16> (<8 x i16>)` | `none` | — | D | Well |
| `llvm.x86.ssse3.phadd.d.128` | `<4 x i32> (<4 x i32>, <4 x i32>)` | `none` | — | D | Well |
| `llvm.x86.ssse3.phadd.sw.128` | `<8 x i16> (<8 x i16>, <8 x i16>)` | `none` | — | D | Well |
| `llvm.x86.ssse3.phadd.w.128` | `<8 x i16> (<8 x i16>, <8 x i16>)` | `none` | — | D | Well |
| `llvm.x86.ssse3.phsub.d.128` | `<4 x i32> (<4 x i32>, <4 x i32>)` | `none` | — | D | Well |
| `llvm.x86.ssse3.phsub.sw.128` | `<8 x i16> (<8 x i16>, <8 x i16>)` | `none` | — | D | Well |
| `llvm.x86.ssse3.phsub.w.128` | `<8 x i16> (<8 x i16>, <8 x i16>)` | `none` | — | D | Well |
| `llvm.x86.ssse3.psign.b.128` | `<16 x i8> (<16 x i8>, <16 x i8>)` | `none` | — | D | Well |
| `llvm.x86.ssse3.psign.d.128` | `<4 x i32> (<4 x i32>, <4 x i32>)` | `none` | — | D | Well |
| `llvm.x86.ssse3.psign.w.128` | `<8 x i16> (<8 x i16>, <8 x i16>)` | `none` | — | D | Well |

### AES, carryless multiply, SHA, GFNI and other cryptography

| Intrinsic | LLVM signature | Memory | Immarg | Results and properties | Coverage |
|---|---|---|---|---|---|
| `llvm.x86.aesdec128kl` | `{ i8, <2 x i64> } (<2 x i64>, ptr)` | `unknown` | — | defines EFLAGS, 2 results | Missing |
| `llvm.x86.aesdec256kl` | `{ i8, <2 x i64> } (<2 x i64>, ptr)` | `unknown` | — | defines EFLAGS, 2 results | Missing |
| `llvm.x86.aesdecwide128kl` | `{ i8, <2 x i64>, <2 x i64>, <2 x i64>, <2 x i64>, <2 x i64>, <2 x i64>, <2 x i64>, <2 x i64> } (ptr, <2 x i64>, <2 x i64>, <2 x i64>, <2 x i64>, <2 x i64>, <2 x i64>, <2 x i64>, <2 x i64>)` | `unknown` | — | defines EFLAGS, 9 results | Missing |
| `llvm.x86.aesdecwide256kl` | `{ i8, <2 x i64>, <2 x i64>, <2 x i64>, <2 x i64>, <2 x i64>, <2 x i64>, <2 x i64>, <2 x i64> } (ptr, <2 x i64>, <2 x i64>, <2 x i64>, <2 x i64>, <2 x i64>, <2 x i64>, <2 x i64>, <2 x i64>)` | `unknown` | — | defines EFLAGS, 9 results | Missing |
| `llvm.x86.aesenc128kl` | `{ i8, <2 x i64> } (<2 x i64>, ptr)` | `unknown` | — | defines EFLAGS, 2 results | Missing |
| `llvm.x86.aesenc256kl` | `{ i8, <2 x i64> } (<2 x i64>, ptr)` | `unknown` | — | defines EFLAGS, 2 results | Missing |
| `llvm.x86.aesencwide128kl` | `{ i8, <2 x i64>, <2 x i64>, <2 x i64>, <2 x i64>, <2 x i64>, <2 x i64>, <2 x i64>, <2 x i64> } (ptr, <2 x i64>, <2 x i64>, <2 x i64>, <2 x i64>, <2 x i64>, <2 x i64>, <2 x i64>, <2 x i64>)` | `unknown` | — | defines EFLAGS, 9 results | Missing |
| `llvm.x86.aesencwide256kl` | `{ i8, <2 x i64>, <2 x i64>, <2 x i64>, <2 x i64>, <2 x i64>, <2 x i64>, <2 x i64>, <2 x i64> } (ptr, <2 x i64>, <2 x i64>, <2 x i64>, <2 x i64>, <2 x i64>, <2 x i64>, <2 x i64>, <2 x i64>)` | `unknown` | — | defines EFLAGS, 9 results | Missing |
| `llvm.x86.aesni.aesdec` | `<2 x i64> (<2 x i64>, <2 x i64>)` | `none` | — | D | Well |
| `llvm.x86.aesni.aesdec.256` | `<4 x i64> (<4 x i64>, <4 x i64>)` | `none` | — | D | Well |
| `llvm.x86.aesni.aesdec.512` | `<8 x i64> (<8 x i64>, <8 x i64>)` | `none` | — | D | Well |
| `llvm.x86.aesni.aesdeclast` | `<2 x i64> (<2 x i64>, <2 x i64>)` | `none` | — | D | Well |
| `llvm.x86.aesni.aesdeclast.256` | `<4 x i64> (<4 x i64>, <4 x i64>)` | `none` | — | D | Well |
| `llvm.x86.aesni.aesdeclast.512` | `<8 x i64> (<8 x i64>, <8 x i64>)` | `none` | — | D | Well |
| `llvm.x86.aesni.aesenc` | `<2 x i64> (<2 x i64>, <2 x i64>)` | `none` | — | D | Well |
| `llvm.x86.aesni.aesenc.256` | `<4 x i64> (<4 x i64>, <4 x i64>)` | `none` | — | D | Well |
| `llvm.x86.aesni.aesenc.512` | `<8 x i64> (<8 x i64>, <8 x i64>)` | `none` | — | D | Well |
| `llvm.x86.aesni.aesenclast` | `<2 x i64> (<2 x i64>, <2 x i64>)` | `none` | — | D | Well |
| `llvm.x86.aesni.aesenclast.256` | `<4 x i64> (<4 x i64>, <4 x i64>)` | `none` | — | D | Well |
| `llvm.x86.aesni.aesenclast.512` | `<8 x i64> (<8 x i64>, <8 x i64>)` | `none` | — | D | Well |
| `llvm.x86.aesni.aesimc` | `<2 x i64> (<2 x i64>)` | `none` | — | D | Well |
| `llvm.x86.aesni.aeskeygenassist` | `<2 x i64> (<2 x i64>, i8)` | `none` | 1 | D | Well |
| `llvm.x86.encodekey128` | `{ i32, <2 x i64>, <2 x i64>, <2 x i64>, <2 x i64>, <2 x i64>, <2 x i64> } (i32, <2 x i64>)` | `unknown` | — | defines EFLAGS, 7 results | Missing |
| `llvm.x86.encodekey256` | `{ i32, <2 x i64>, <2 x i64>, <2 x i64>, <2 x i64>, <2 x i64>, <2 x i64>, <2 x i64> } (i32, <2 x i64>, <2 x i64>)` | `unknown` | — | defines EFLAGS, 8 results | Missing |
| `llvm.x86.loadiwkey` | `void (<2 x i64>, <2 x i64>, <2 x i64>, i32)` | `unknown` | — | defines EFLAGS | Missing |
| `llvm.x86.pclmulqdq` | `<2 x i64> (<2 x i64>, <2 x i64>, i8)` | `none` | 2 | D, IC | Incomplete |
| `llvm.x86.pclmulqdq.256` | `<4 x i64> (<4 x i64>, <4 x i64>, i8)` | `none` | 2 | D, IC | Incomplete |
| `llvm.x86.pclmulqdq.512` | `<8 x i64> (<8 x i64>, <8 x i64>, i8)` | `none` | 2 | D, IC | Incomplete |
| `llvm.x86.sha1msg1` | `<4 x i32> (<4 x i32>, <4 x i32>)` | `none` | — | D | Missing |
| `llvm.x86.sha1msg2` | `<4 x i32> (<4 x i32>, <4 x i32>)` | `none` | — | D | Missing |
| `llvm.x86.sha1nexte` | `<4 x i32> (<4 x i32>, <4 x i32>)` | `none` | — | D | Missing |
| `llvm.x86.sha1rnds4` | `<4 x i32> (<4 x i32>, <4 x i32>, i8)` | `none` | 2 | D | Missing |
| `llvm.x86.sha256msg1` | `<4 x i32> (<4 x i32>, <4 x i32>)` | `none` | — | D | Missing |
| `llvm.x86.sha256msg2` | `<4 x i32> (<4 x i32>, <4 x i32>)` | `none` | — | D | Missing |
| `llvm.x86.sha256rnds2` | `<4 x i32> (<4 x i32>, <4 x i32>, <4 x i32>)` | `none` | — | D | Missing |
| `llvm.x86.vgf2p8affineinvqb.128` | `<16 x i8> (<16 x i8>, <16 x i8>, i8)` | `none` | 2 | D | Well |
| `llvm.x86.vgf2p8affineinvqb.256` | `<32 x i8> (<32 x i8>, <32 x i8>, i8)` | `none` | 2 | D | Well |
| `llvm.x86.vgf2p8affineinvqb.512` | `<64 x i8> (<64 x i8>, <64 x i8>, i8)` | `none` | 2 | D | Well |
| `llvm.x86.vgf2p8affineqb.128` | `<16 x i8> (<16 x i8>, <16 x i8>, i8)` | `none` | 2 | D | Well |
| `llvm.x86.vgf2p8affineqb.256` | `<32 x i8> (<32 x i8>, <32 x i8>, i8)` | `none` | 2 | D | Well |
| `llvm.x86.vgf2p8affineqb.512` | `<64 x i8> (<64 x i8>, <64 x i8>, i8)` | `none` | 2 | D | Well |
| `llvm.x86.vgf2p8mulb.128` | `<16 x i8> (<16 x i8>, <16 x i8>)` | `none` | — | D | Well |
| `llvm.x86.vgf2p8mulb.256` | `<32 x i8> (<32 x i8>, <32 x i8>)` | `none` | — | D | Well |
| `llvm.x86.vgf2p8mulb.512` | `<64 x i8> (<64 x i8>, <64 x i8>)` | `none` | — | D | Well |
| `llvm.x86.vsha512msg1` | `<4 x i64> (<4 x i64>, <2 x i64>)` | `none` | — | D | Missing |
| `llvm.x86.vsha512msg2` | `<4 x i64> (<4 x i64>, <4 x i64>)` | `none` | — | D | Missing |
| `llvm.x86.vsha512rnds2` | `<4 x i64> (<4 x i64>, <4 x i64>, <2 x i64>)` | `none` | — | D | Missing |
| `llvm.x86.vsm3msg1` | `<4 x i32> (<4 x i32>, <4 x i32>, <4 x i32>)` | `none` | — | D | Missing |
| `llvm.x86.vsm3msg2` | `<4 x i32> (<4 x i32>, <4 x i32>, <4 x i32>)` | `none` | — | D | Missing |
| `llvm.x86.vsm3rnds2` | `<4 x i32> (<4 x i32>, <4 x i32>, <4 x i32>, i32)` | `none` | 3 | D | Missing |
| `llvm.x86.vsm4key4128` | `<4 x i32> (<4 x i32>, <4 x i32>)` | `none` | — | D | Missing |
| `llvm.x86.vsm4key4256` | `<8 x i32> (<8 x i32>, <8 x i32>)` | `none` | — | D | Missing |
| `llvm.x86.vsm4key4512` | `<16 x i32> (<16 x i32>, <16 x i32>)` | `none` | — | D | Missing |
| `llvm.x86.vsm4rnds4128` | `<4 x i32> (<4 x i32>, <4 x i32>)` | `none` | — | D | Missing |
| `llvm.x86.vsm4rnds4256` | `<8 x i32> (<8 x i32>, <8 x i32>)` | `none` | — | D | Missing |
| `llvm.x86.vsm4rnds4512` | `<16 x i32> (<16 x i32>, <16 x i32>)` | `none` | — | D | Missing |

### Floating-point comparisons, class tests and legacy min/max

| Intrinsic | LLVM signature | Memory | Immarg | Results and properties | Coverage |
|---|---|---|---|---|---|
| `llvm.x86.avx.cmp.pd.256` | `<4 x double> (<4 x double>, <4 x double>, i8)` | `none` | 2 | D | Well |
| `llvm.x86.avx.cmp.ps.256` | `<8 x float> (<8 x float>, <8 x float>, i8)` | `none` | 2 | D | Well |
| `llvm.x86.avx.max.pd.256` | `<4 x double> (<4 x double>, <4 x double>)` | `none` | — | D, IC | Well |
| `llvm.x86.avx.max.ps.256` | `<8 x float> (<8 x float>, <8 x float>)` | `none` | — | D, IC | Well |
| `llvm.x86.avx.min.pd.256` | `<4 x double> (<4 x double>, <4 x double>)` | `none` | — | D, IC | Well |
| `llvm.x86.avx.min.ps.256` | `<8 x float> (<8 x float>, <8 x float>)` | `none` | — | D, IC | Well |
| `llvm.x86.avx10.fpclass.bf16.128` | `<8 x i1> (<8 x bfloat>, i32)` | `none` | 1 | D | Missing |
| `llvm.x86.avx10.fpclass.bf16.256` | `<16 x i1> (<16 x bfloat>, i32)` | `none` | 1 | D | Missing |
| `llvm.x86.avx10.fpclass.bf16.512` | `<32 x i1> (<32 x bfloat>, i32)` | `none` | 1 | D | Missing |
| `llvm.x86.avx10.mask.vminmaxpd.round` | `<8 x double> (<8 x double>, <8 x double>, i32, <8 x double>, i8, i32)` | `none` | 2, 5 | D | Missing |
| `llvm.x86.avx10.mask.vminmaxpd128` | `<2 x double> (<2 x double>, <2 x double>, i32, <2 x double>, i8)` | `none` | 2 | D | Missing |
| `llvm.x86.avx10.mask.vminmaxpd256` | `<4 x double> (<4 x double>, <4 x double>, i32, <4 x double>, i8)` | `none` | 2 | D | Missing |
| `llvm.x86.avx10.mask.vminmaxph.round` | `<32 x half> (<32 x half>, <32 x half>, i32, <32 x half>, i32, i32)` | `none` | 2, 5 | D | Missing |
| `llvm.x86.avx10.mask.vminmaxph128` | `<8 x half> (<8 x half>, <8 x half>, i32, <8 x half>, i8)` | `none` | 2 | D | Missing |
| `llvm.x86.avx10.mask.vminmaxph256` | `<16 x half> (<16 x half>, <16 x half>, i32, <16 x half>, i16)` | `none` | 2 | D | Missing |
| `llvm.x86.avx10.mask.vminmaxps.round` | `<16 x float> (<16 x float>, <16 x float>, i32, <16 x float>, i16, i32)` | `none` | 2, 5 | D | Missing |
| `llvm.x86.avx10.mask.vminmaxps128` | `<4 x float> (<4 x float>, <4 x float>, i32, <4 x float>, i8)` | `none` | 2 | D | Missing |
| `llvm.x86.avx10.mask.vminmaxps256` | `<8 x float> (<8 x float>, <8 x float>, i32, <8 x float>, i8)` | `none` | 2 | D | Missing |
| `llvm.x86.avx10.mask.vminmaxsd.round` | `<2 x double> (<2 x double>, <2 x double>, i32, <2 x double>, i8, i32)` | `none` | 2, 5 | D | Missing |
| `llvm.x86.avx10.mask.vminmaxsh.round` | `<8 x half> (<8 x half>, <8 x half>, i32, <8 x half>, i8, i32)` | `none` | 2, 5 | D | Missing |
| `llvm.x86.avx10.mask.vminmaxss.round` | `<4 x float> (<4 x float>, <4 x float>, i32, <4 x float>, i8, i32)` | `none` | 2, 5 | D | Missing |
| `llvm.x86.avx10.vmaxbf16128` | `<8 x bfloat> (<8 x bfloat>, <8 x bfloat>)` | `none` | — | D | Missing |
| `llvm.x86.avx10.vmaxbf16256` | `<16 x bfloat> (<16 x bfloat>, <16 x bfloat>)` | `none` | — | D | Missing |
| `llvm.x86.avx10.vmaxbf16512` | `<32 x bfloat> (<32 x bfloat>, <32 x bfloat>)` | `none` | — | D | Missing |
| `llvm.x86.avx10.vminbf16128` | `<8 x bfloat> (<8 x bfloat>, <8 x bfloat>)` | `none` | — | D | Missing |
| `llvm.x86.avx10.vminbf16256` | `<16 x bfloat> (<16 x bfloat>, <16 x bfloat>)` | `none` | — | D | Missing |
| `llvm.x86.avx10.vminbf16512` | `<32 x bfloat> (<32 x bfloat>, <32 x bfloat>)` | `none` | — | D | Missing |
| `llvm.x86.avx10.vminmaxbf16128` | `<8 x bfloat> (<8 x bfloat>, <8 x bfloat>, i32)` | `none` | 2 | D | Missing |
| `llvm.x86.avx10.vminmaxbf16256` | `<16 x bfloat> (<16 x bfloat>, <16 x bfloat>, i32)` | `none` | 2 | D | Missing |
| `llvm.x86.avx10.vminmaxbf16512` | `<32 x bfloat> (<32 x bfloat>, <32 x bfloat>, i32)` | `none` | 2 | D | Missing |
| `llvm.x86.avx10.vminmaxpd128` | `<2 x double> (<2 x double>, <2 x double>, i32)` | `none` | 2 | D | Missing |
| `llvm.x86.avx10.vminmaxpd256` | `<4 x double> (<4 x double>, <4 x double>, i32)` | `none` | 2 | D | Missing |
| `llvm.x86.avx10.vminmaxph128` | `<8 x half> (<8 x half>, <8 x half>, i32)` | `none` | 2 | D | Missing |
| `llvm.x86.avx10.vminmaxph256` | `<16 x half> (<16 x half>, <16 x half>, i32)` | `none` | 2 | D | Missing |
| `llvm.x86.avx10.vminmaxps128` | `<4 x float> (<4 x float>, <4 x float>, i32)` | `none` | 2 | D | Missing |
| `llvm.x86.avx10.vminmaxps256` | `<8 x float> (<8 x float>, <8 x float>, i32)` | `none` | 2 | D | Missing |
| `llvm.x86.avx512.fpclass.pd.128` | `<2 x i1> (<2 x double>, i32)` | `none` | 1 | D | Well |
| `llvm.x86.avx512.fpclass.pd.256` | `<4 x i1> (<4 x double>, i32)` | `none` | 1 | D | Well |
| `llvm.x86.avx512.fpclass.pd.512` | `<8 x i1> (<8 x double>, i32)` | `none` | 1 | D | Well |
| `llvm.x86.avx512.fpclass.ps.128` | `<4 x i1> (<4 x float>, i32)` | `none` | 1 | D | Well |
| `llvm.x86.avx512.fpclass.ps.256` | `<8 x i1> (<8 x float>, i32)` | `none` | 1 | D | Well |
| `llvm.x86.avx512.fpclass.ps.512` | `<16 x i1> (<16 x float>, i32)` | `none` | 1 | D | Well |
| `llvm.x86.avx512.mask.cmp.pd.128` | `<2 x i1> (<2 x double>, <2 x double>, i32, <2 x i1>)` | `none` | 2 | D | Missing |
| `llvm.x86.avx512.mask.cmp.pd.256` | `<4 x i1> (<4 x double>, <4 x double>, i32, <4 x i1>)` | `none` | 2 | D | Missing |
| `llvm.x86.avx512.mask.cmp.pd.512` | `<8 x i1> (<8 x double>, <8 x double>, i32, <8 x i1>, i32)` | `none` | 2, 4 | D | Missing |
| `llvm.x86.avx512.mask.cmp.ps.128` | `<4 x i1> (<4 x float>, <4 x float>, i32, <4 x i1>)` | `none` | 2 | D | Missing |
| `llvm.x86.avx512.mask.cmp.ps.256` | `<8 x i1> (<8 x float>, <8 x float>, i32, <8 x i1>)` | `none` | 2 | D | Missing |
| `llvm.x86.avx512.mask.cmp.ps.512` | `<16 x i1> (<16 x float>, <16 x float>, i32, <16 x i1>, i32)` | `none` | 2, 4 | D | Missing |
| `llvm.x86.avx512.mask.cmp.sd` | `i8 (<2 x double>, <2 x double>, i32, i8, i32)` | `none` | 2, 4 | D, IC | Missing |
| `llvm.x86.avx512.mask.cmp.ss` | `i8 (<4 x float>, <4 x float>, i32, i8, i32)` | `none` | 2, 4 | D, IC | Missing |
| `llvm.x86.avx512.mask.fpclass.sd` | `i8 (<2 x double>, i32, i8)` | `none` | 1 | D | Missing |
| `llvm.x86.avx512.mask.fpclass.ss` | `i8 (<4 x float>, i32, i8)` | `none` | 1 | D | Missing |
| `llvm.x86.avx512.mask.max.sd.round` | `<2 x double> (<2 x double>, <2 x double>, <2 x double>, i8, i32)` | `none` | 4 | D, IC | Missing |
| `llvm.x86.avx512.mask.max.ss.round` | `<4 x float> (<4 x float>, <4 x float>, <4 x float>, i8, i32)` | `none` | 4 | D, IC | Missing |
| `llvm.x86.avx512.mask.min.sd.round` | `<2 x double> (<2 x double>, <2 x double>, <2 x double>, i8, i32)` | `none` | 4 | D, IC | Missing |
| `llvm.x86.avx512.mask.min.ss.round` | `<4 x float> (<4 x float>, <4 x float>, <4 x float>, i8, i32)` | `none` | 4 | D, IC | Missing |
| `llvm.x86.avx512.max.pd.512` | `<8 x double> (<8 x double>, <8 x double>, i32)` | `none` | 2 | D, IC | Incomplete |
| `llvm.x86.avx512.max.ps.512` | `<16 x float> (<16 x float>, <16 x float>, i32)` | `none` | 2 | D, IC | Incomplete |
| `llvm.x86.avx512.min.pd.512` | `<8 x double> (<8 x double>, <8 x double>, i32)` | `none` | 2 | D, IC | Incomplete |
| `llvm.x86.avx512.min.ps.512` | `<16 x float> (<16 x float>, <16 x float>, i32)` | `none` | 2 | D, IC | Incomplete |
| `llvm.x86.avx512fp16.fpclass.ph.128` | `<8 x i1> (<8 x half>, i32)` | `none` | 1 | D | Missing |
| `llvm.x86.avx512fp16.fpclass.ph.256` | `<16 x i1> (<16 x half>, i32)` | `none` | 1 | D | Missing |
| `llvm.x86.avx512fp16.fpclass.ph.512` | `<32 x i1> (<32 x half>, i32)` | `none` | 1 | D | Missing |
| `llvm.x86.avx512fp16.mask.cmp.ph.128` | `<8 x i1> (<8 x half>, <8 x half>, i32, <8 x i1>)` | `none` | 2 | D | Missing |
| `llvm.x86.avx512fp16.mask.cmp.ph.256` | `<16 x i1> (<16 x half>, <16 x half>, i32, <16 x i1>)` | `none` | 2 | D | Missing |
| `llvm.x86.avx512fp16.mask.cmp.ph.512` | `<32 x i1> (<32 x half>, <32 x half>, i32, <32 x i1>, i32)` | `none` | 2, 4 | D | Missing |
| `llvm.x86.avx512fp16.mask.cmp.sh` | `i8 (<8 x half>, <8 x half>, i32, i8, i32)` | `none` | 2, 4 | D | Missing |
| `llvm.x86.avx512fp16.mask.fpclass.sh` | `i8 (<8 x half>, i32, i8)` | `none` | 1 | D | Missing |
| `llvm.x86.avx512fp16.mask.max.sh.round` | `<8 x half> (<8 x half>, <8 x half>, <8 x half>, i8, i32)` | `none` | 4 | D | Incomplete |
| `llvm.x86.avx512fp16.mask.min.sh.round` | `<8 x half> (<8 x half>, <8 x half>, <8 x half>, i8, i32)` | `none` | 4 | D | Incomplete |
| `llvm.x86.avx512fp16.max.ph.128` | `<8 x half> (<8 x half>, <8 x half>)` | `none` | — | D, IC | Incomplete |
| `llvm.x86.avx512fp16.max.ph.256` | `<16 x half> (<16 x half>, <16 x half>)` | `none` | — | D, IC | Incomplete |
| `llvm.x86.avx512fp16.max.ph.512` | `<32 x half> (<32 x half>, <32 x half>, i32)` | `none` | 2 | D, IC | Incomplete |
| `llvm.x86.avx512fp16.min.ph.128` | `<8 x half> (<8 x half>, <8 x half>)` | `none` | — | D, IC | Incomplete |
| `llvm.x86.avx512fp16.min.ph.256` | `<16 x half> (<16 x half>, <16 x half>)` | `none` | — | D, IC | Incomplete |
| `llvm.x86.avx512fp16.min.ph.512` | `<32 x half> (<32 x half>, <32 x half>, i32)` | `none` | 2 | D, IC | Incomplete |
| `llvm.x86.sse.cmp.ps` | `<4 x float> (<4 x float>, <4 x float>, i8)` | `none` | 2 | D | Well |
| `llvm.x86.sse.cmp.ss` | `<4 x float> (<4 x float>, <4 x float>, i8)` | `none` | 2 | D, IC | Well |
| `llvm.x86.sse.max.ps` | `<4 x float> (<4 x float>, <4 x float>)` | `none` | — | D, IC | Well |
| `llvm.x86.sse.max.ss` | `<4 x float> (<4 x float>, <4 x float>)` | `none` | — | D, IC | Well |
| `llvm.x86.sse.min.ps` | `<4 x float> (<4 x float>, <4 x float>)` | `none` | — | D, IC | Well |
| `llvm.x86.sse.min.ss` | `<4 x float> (<4 x float>, <4 x float>)` | `none` | — | D, IC | Well |
| `llvm.x86.sse2.cmp.pd` | `<2 x double> (<2 x double>, <2 x double>, i8)` | `none` | 2 | D | Well |
| `llvm.x86.sse2.cmp.sd` | `<2 x double> (<2 x double>, <2 x double>, i8)` | `none` | 2 | D, IC | Well |
| `llvm.x86.sse2.max.pd` | `<2 x double> (<2 x double>, <2 x double>)` | `none` | — | D, IC | Well |
| `llvm.x86.sse2.max.sd` | `<2 x double> (<2 x double>, <2 x double>)` | `none` | — | D, IC | Well |
| `llvm.x86.sse2.min.pd` | `<2 x double> (<2 x double>, <2 x double>)` | `none` | — | D, IC | Well |
| `llvm.x86.sse2.min.sd` | `<2 x double> (<2 x double>, <2 x double>)` | `none` | — | D, IC | Well |

### Floating-point conversions and narrowing

| Intrinsic | LLVM signature | Memory | Immarg | Results and properties | Coverage |
|---|---|---|---|---|---|
| `llvm.x86.avx.cvt.pd2.ps.256` | `<4 x float> (<4 x double>)` | `none` | — | D | Well |
| `llvm.x86.avx.cvt.pd2dq.256` | `<4 x i32> (<4 x double>)` | `none` | — | D | Well |
| `llvm.x86.avx.cvt.ps2dq.256` | `<8 x i32> (<8 x float>)` | `none` | — | D | Well |
| `llvm.x86.avx.cvtt.pd2dq.256` | `<4 x i32> (<4 x double>)` | `none` | — | D | Well |
| `llvm.x86.avx.cvtt.ps2dq.256` | `<8 x i32> (<8 x float>)` | `none` | — | D | Well |
| `llvm.x86.avx.round.pd.256` | `<4 x double> (<4 x double>, i32)` | `none` | 1 | D | Well |
| `llvm.x86.avx.round.ps.256` | `<8 x float> (<8 x float>, i32)` | `none` | 1 | D | Well |
| `llvm.x86.avx10.mask.getexp.bf16.128` | `<8 x bfloat> (<8 x bfloat>, <8 x bfloat>, i8)` | `none` | — | D | Missing |
| `llvm.x86.avx10.mask.getexp.bf16.256` | `<16 x bfloat> (<16 x bfloat>, <16 x bfloat>, i16)` | `none` | — | D | Missing |
| `llvm.x86.avx10.mask.getexp.bf16.512` | `<32 x bfloat> (<32 x bfloat>, <32 x bfloat>, i32)` | `none` | — | D | Missing |
| `llvm.x86.avx10.mask.getmant.bf16.128` | `<8 x bfloat> (<8 x bfloat>, i32, <8 x bfloat>, i8)` | `none` | 1 | D | Missing |
| `llvm.x86.avx10.mask.getmant.bf16.256` | `<16 x bfloat> (<16 x bfloat>, i32, <16 x bfloat>, i16)` | `none` | 1 | D | Missing |
| `llvm.x86.avx10.mask.getmant.bf16.512` | `<32 x bfloat> (<32 x bfloat>, i32, <32 x bfloat>, i32)` | `none` | 1 | D | Missing |
| `llvm.x86.avx10.mask.reduce.bf16.128` | `<8 x bfloat> (<8 x bfloat>, i32, <8 x bfloat>, i8)` | `none` | 1 | D | Missing |
| `llvm.x86.avx10.mask.reduce.bf16.256` | `<16 x bfloat> (<16 x bfloat>, i32, <16 x bfloat>, i16)` | `none` | 1 | D | Missing |
| `llvm.x86.avx10.mask.reduce.bf16.512` | `<32 x bfloat> (<32 x bfloat>, i32, <32 x bfloat>, i32)` | `none` | 1 | D | Missing |
| `llvm.x86.avx10.mask.rndscale.bf16.128` | `<8 x bfloat> (<8 x bfloat>, i32, <8 x bfloat>, i8)` | `none` | 1 | D | Missing |
| `llvm.x86.avx10.mask.rndscale.bf16.256` | `<16 x bfloat> (<16 x bfloat>, i32, <16 x bfloat>, i16)` | `none` | 1 | D | Missing |
| `llvm.x86.avx10.mask.rndscale.bf16.512` | `<32 x bfloat> (<32 x bfloat>, i32, <32 x bfloat>, i32)` | `none` | 1 | D | Missing |
| `llvm.x86.avx10.mask.vcvt2ps2phx.128` | `<8 x half> (<4 x float>, <4 x float>, <8 x half>, i8)` | `none` | — | D | Missing |
| `llvm.x86.avx10.mask.vcvt2ps2phx.256` | `<16 x half> (<8 x float>, <8 x float>, <16 x half>, i16)` | `none` | — | D | Missing |
| `llvm.x86.avx10.mask.vcvt2ps2phx.512` | `<32 x half> (<16 x float>, <16 x float>, <32 x half>, i32, i32)` | `none` | 4 | D | Missing |
| `llvm.x86.avx10.mask.vcvtbiasph2bf8128` | `<16 x i8> (<16 x i8>, <8 x half>, <16 x i8>, i8)` | `none` | — | D | Missing |
| `llvm.x86.avx10.mask.vcvtbiasph2bf8256` | `<16 x i8> (<32 x i8>, <16 x half>, <16 x i8>, i16)` | `none` | — | D | Missing |
| `llvm.x86.avx10.mask.vcvtbiasph2bf8512` | `<32 x i8> (<64 x i8>, <32 x half>, <32 x i8>, i32)` | `none` | — | D | Missing |
| `llvm.x86.avx10.mask.vcvtbiasph2bf8s128` | `<16 x i8> (<16 x i8>, <8 x half>, <16 x i8>, i8)` | `none` | — | D | Missing |
| `llvm.x86.avx10.mask.vcvtbiasph2bf8s256` | `<16 x i8> (<32 x i8>, <16 x half>, <16 x i8>, i16)` | `none` | — | D | Missing |
| `llvm.x86.avx10.mask.vcvtbiasph2bf8s512` | `<32 x i8> (<64 x i8>, <32 x half>, <32 x i8>, i32)` | `none` | — | D | Missing |
| `llvm.x86.avx10.mask.vcvtbiasph2hf8128` | `<16 x i8> (<16 x i8>, <8 x half>, <16 x i8>, i8)` | `none` | — | D | Missing |
| `llvm.x86.avx10.mask.vcvtbiasph2hf8256` | `<16 x i8> (<32 x i8>, <16 x half>, <16 x i8>, i16)` | `none` | — | D | Missing |
| `llvm.x86.avx10.mask.vcvtbiasph2hf8512` | `<32 x i8> (<64 x i8>, <32 x half>, <32 x i8>, i32)` | `none` | — | D | Missing |
| `llvm.x86.avx10.mask.vcvtbiasph2hf8s128` | `<16 x i8> (<16 x i8>, <8 x half>, <16 x i8>, i8)` | `none` | — | D | Missing |
| `llvm.x86.avx10.mask.vcvtbiasph2hf8s256` | `<16 x i8> (<32 x i8>, <16 x half>, <16 x i8>, i16)` | `none` | — | D | Missing |
| `llvm.x86.avx10.mask.vcvtbiasph2hf8s512` | `<32 x i8> (<64 x i8>, <32 x half>, <32 x i8>, i32)` | `none` | — | D | Missing |
| `llvm.x86.avx10.mask.vcvthf82ph128` | `<8 x half> (<16 x i8>, <8 x half>, i8)` | `none` | — | D | Missing |
| `llvm.x86.avx10.mask.vcvthf82ph256` | `<16 x half> (<16 x i8>, <16 x half>, i16)` | `none` | — | D | Missing |
| `llvm.x86.avx10.mask.vcvthf82ph512` | `<32 x half> (<32 x i8>, <32 x half>, i32)` | `none` | — | D | Missing |
| `llvm.x86.avx10.mask.vcvtph2bf8128` | `<16 x i8> (<8 x half>, <16 x i8>, i8)` | `none` | — | D | Missing |
| `llvm.x86.avx10.mask.vcvtph2bf8256` | `<16 x i8> (<16 x half>, <16 x i8>, i16)` | `none` | — | D | Missing |
| `llvm.x86.avx10.mask.vcvtph2bf8512` | `<32 x i8> (<32 x half>, <32 x i8>, i32)` | `none` | — | D | Missing |
| `llvm.x86.avx10.mask.vcvtph2bf8s128` | `<16 x i8> (<8 x half>, <16 x i8>, i8)` | `none` | — | D | Missing |
| `llvm.x86.avx10.mask.vcvtph2bf8s256` | `<16 x i8> (<16 x half>, <16 x i8>, i16)` | `none` | — | D | Missing |
| `llvm.x86.avx10.mask.vcvtph2bf8s512` | `<32 x i8> (<32 x half>, <32 x i8>, i32)` | `none` | — | D | Missing |
| `llvm.x86.avx10.mask.vcvtph2hf8128` | `<16 x i8> (<8 x half>, <16 x i8>, i8)` | `none` | — | D | Missing |
| `llvm.x86.avx10.mask.vcvtph2hf8256` | `<16 x i8> (<16 x half>, <16 x i8>, i16)` | `none` | — | D | Missing |
| `llvm.x86.avx10.mask.vcvtph2hf8512` | `<32 x i8> (<32 x half>, <32 x i8>, i32)` | `none` | — | D | Missing |
| `llvm.x86.avx10.mask.vcvtph2hf8s128` | `<16 x i8> (<8 x half>, <16 x i8>, i8)` | `none` | — | D | Missing |
| `llvm.x86.avx10.mask.vcvtph2hf8s256` | `<16 x i8> (<16 x half>, <16 x i8>, i16)` | `none` | — | D | Missing |
| `llvm.x86.avx10.mask.vcvtph2hf8s512` | `<32 x i8> (<32 x half>, <32 x i8>, i32)` | `none` | — | D | Missing |
| `llvm.x86.avx10.mask.vcvtph2ibs128` | `<8 x i16> (<8 x half>, <8 x i16>, i8)` | `none` | — | D | Missing |
| `llvm.x86.avx10.mask.vcvtph2ibs256` | `<16 x i16> (<16 x half>, <16 x i16>, i16)` | `none` | — | D | Missing |
| `llvm.x86.avx10.mask.vcvtph2ibs512` | `<32 x i16> (<32 x half>, <32 x i16>, i32, i32)` | `none` | 3 | D | Missing |
| `llvm.x86.avx10.mask.vcvtph2iubs128` | `<8 x i16> (<8 x half>, <8 x i16>, i8)` | `none` | — | D | Missing |
| `llvm.x86.avx10.mask.vcvtph2iubs256` | `<16 x i16> (<16 x half>, <16 x i16>, i16)` | `none` | — | D | Missing |
| `llvm.x86.avx10.mask.vcvtph2iubs512` | `<32 x i16> (<32 x half>, <32 x i16>, i32, i32)` | `none` | 3 | D | Missing |
| `llvm.x86.avx10.mask.vcvtps2ibs128` | `<4 x i32> (<4 x float>, <4 x i32>, i8)` | `none` | — | D | Missing |
| `llvm.x86.avx10.mask.vcvtps2ibs256` | `<8 x i32> (<8 x float>, <8 x i32>, i8)` | `none` | — | D | Missing |
| `llvm.x86.avx10.mask.vcvtps2ibs512` | `<16 x i32> (<16 x float>, <16 x i32>, i16, i32)` | `none` | 3 | D | Missing |
| `llvm.x86.avx10.mask.vcvtps2iubs128` | `<4 x i32> (<4 x float>, <4 x i32>, i8)` | `none` | — | D | Missing |
| `llvm.x86.avx10.mask.vcvtps2iubs256` | `<8 x i32> (<8 x float>, <8 x i32>, i8)` | `none` | — | D | Missing |
| `llvm.x86.avx10.mask.vcvtps2iubs512` | `<16 x i32> (<16 x float>, <16 x i32>, i16, i32)` | `none` | 3 | D | Missing |
| `llvm.x86.avx10.mask.vcvttpd2dqs.128` | `<4 x i32> (<2 x double>, <4 x i32>, i8)` | `none` | — | D | Missing |
| `llvm.x86.avx10.mask.vcvttpd2dqs.256` | `<4 x i32> (<4 x double>, <4 x i32>, i8)` | `none` | — | D | Missing |
| `llvm.x86.avx10.mask.vcvttpd2dqs.round.512` | `<8 x i32> (<8 x double>, <8 x i32>, i8, i32)` | `none` | 3 | D | Missing |
| `llvm.x86.avx10.mask.vcvttpd2qqs.128` | `<2 x i64> (<2 x double>, <2 x i64>, i8)` | `none` | — | D | Missing |
| `llvm.x86.avx10.mask.vcvttpd2qqs.256` | `<4 x i64> (<4 x double>, <4 x i64>, i8)` | `none` | — | D | Missing |
| `llvm.x86.avx10.mask.vcvttpd2qqs.round.512` | `<8 x i64> (<8 x double>, <8 x i64>, i8, i32)` | `none` | 3 | D | Missing |
| `llvm.x86.avx10.mask.vcvttpd2udqs.128` | `<4 x i32> (<2 x double>, <4 x i32>, i8)` | `none` | — | D | Missing |
| `llvm.x86.avx10.mask.vcvttpd2udqs.256` | `<4 x i32> (<4 x double>, <4 x i32>, i8)` | `none` | — | D | Missing |
| `llvm.x86.avx10.mask.vcvttpd2udqs.round.512` | `<8 x i32> (<8 x double>, <8 x i32>, i8, i32)` | `none` | 3 | D | Missing |
| `llvm.x86.avx10.mask.vcvttpd2uqqs.128` | `<2 x i64> (<2 x double>, <2 x i64>, i8)` | `none` | — | D | Missing |
| `llvm.x86.avx10.mask.vcvttpd2uqqs.256` | `<4 x i64> (<4 x double>, <4 x i64>, i8)` | `none` | — | D | Missing |
| `llvm.x86.avx10.mask.vcvttpd2uqqs.round.512` | `<8 x i64> (<8 x double>, <8 x i64>, i8, i32)` | `none` | 3 | D | Missing |
| `llvm.x86.avx10.mask.vcvttph2ibs128` | `<8 x i16> (<8 x half>, <8 x i16>, i8)` | `none` | — | D | Missing |
| `llvm.x86.avx10.mask.vcvttph2ibs256` | `<16 x i16> (<16 x half>, <16 x i16>, i16)` | `none` | — | D | Missing |
| `llvm.x86.avx10.mask.vcvttph2ibs512` | `<32 x i16> (<32 x half>, <32 x i16>, i32, i32)` | `none` | 3 | D | Missing |
| `llvm.x86.avx10.mask.vcvttph2iubs128` | `<8 x i16> (<8 x half>, <8 x i16>, i8)` | `none` | — | D | Missing |
| `llvm.x86.avx10.mask.vcvttph2iubs256` | `<16 x i16> (<16 x half>, <16 x i16>, i16)` | `none` | — | D | Missing |
| `llvm.x86.avx10.mask.vcvttph2iubs512` | `<32 x i16> (<32 x half>, <32 x i16>, i32, i32)` | `none` | 3 | D | Missing |
| `llvm.x86.avx10.mask.vcvttps2dqs.128` | `<4 x i32> (<4 x float>, <4 x i32>, i8)` | `none` | — | D | Missing |
| `llvm.x86.avx10.mask.vcvttps2dqs.256` | `<8 x i32> (<8 x float>, <8 x i32>, i8)` | `none` | — | D | Missing |
| `llvm.x86.avx10.mask.vcvttps2dqs.round.512` | `<16 x i32> (<16 x float>, <16 x i32>, i16, i32)` | `none` | 3 | D | Missing |
| `llvm.x86.avx10.mask.vcvttps2ibs128` | `<4 x i32> (<4 x float>, <4 x i32>, i8)` | `none` | — | D | Missing |
| `llvm.x86.avx10.mask.vcvttps2ibs256` | `<8 x i32> (<8 x float>, <8 x i32>, i8)` | `none` | — | D | Missing |
| `llvm.x86.avx10.mask.vcvttps2ibs512` | `<16 x i32> (<16 x float>, <16 x i32>, i16, i32)` | `none` | 3 | D | Missing |
| `llvm.x86.avx10.mask.vcvttps2iubs128` | `<4 x i32> (<4 x float>, <4 x i32>, i8)` | `none` | — | D | Missing |
| `llvm.x86.avx10.mask.vcvttps2iubs256` | `<8 x i32> (<8 x float>, <8 x i32>, i8)` | `none` | — | D | Missing |
| `llvm.x86.avx10.mask.vcvttps2iubs512` | `<16 x i32> (<16 x float>, <16 x i32>, i16, i32)` | `none` | 3 | D | Missing |
| `llvm.x86.avx10.mask.vcvttps2qqs.128` | `<2 x i64> (<4 x float>, <2 x i64>, i8)` | `none` | — | D | Missing |
| `llvm.x86.avx10.mask.vcvttps2qqs.256` | `<4 x i64> (<4 x float>, <4 x i64>, i8)` | `none` | — | D | Missing |
| `llvm.x86.avx10.mask.vcvttps2qqs.round.512` | `<8 x i64> (<8 x float>, <8 x i64>, i8, i32)` | `none` | 3 | D | Missing |
| `llvm.x86.avx10.mask.vcvttps2udqs.128` | `<4 x i32> (<4 x float>, <4 x i32>, i8)` | `none` | — | D | Missing |
| `llvm.x86.avx10.mask.vcvttps2udqs.256` | `<8 x i32> (<8 x float>, <8 x i32>, i8)` | `none` | — | D | Missing |
| `llvm.x86.avx10.mask.vcvttps2udqs.round.512` | `<16 x i32> (<16 x float>, <16 x i32>, i16, i32)` | `none` | 3 | D | Missing |
| `llvm.x86.avx10.mask.vcvttps2uqqs.128` | `<2 x i64> (<4 x float>, <2 x i64>, i8)` | `none` | — | D | Missing |
| `llvm.x86.avx10.mask.vcvttps2uqqs.256` | `<4 x i64> (<4 x float>, <4 x i64>, i8)` | `none` | — | D | Missing |
| `llvm.x86.avx10.mask.vcvttps2uqqs.round.512` | `<8 x i64> (<8 x float>, <8 x i64>, i8, i32)` | `none` | 3 | D | Missing |
| `llvm.x86.avx10.vcvt2ph2bf8128` | `<16 x i8> (<8 x half>, <8 x half>)` | `none` | — | D | Missing |
| `llvm.x86.avx10.vcvt2ph2bf8256` | `<32 x i8> (<16 x half>, <16 x half>)` | `none` | — | D | Missing |
| `llvm.x86.avx10.vcvt2ph2bf8512` | `<64 x i8> (<32 x half>, <32 x half>)` | `none` | — | D | Missing |
| `llvm.x86.avx10.vcvt2ph2bf8s128` | `<16 x i8> (<8 x half>, <8 x half>)` | `none` | — | D | Missing |
| `llvm.x86.avx10.vcvt2ph2bf8s256` | `<32 x i8> (<16 x half>, <16 x half>)` | `none` | — | D | Missing |
| `llvm.x86.avx10.vcvt2ph2bf8s512` | `<64 x i8> (<32 x half>, <32 x half>)` | `none` | — | D | Missing |
| `llvm.x86.avx10.vcvt2ph2hf8128` | `<16 x i8> (<8 x half>, <8 x half>)` | `none` | — | D | Missing |
| `llvm.x86.avx10.vcvt2ph2hf8256` | `<32 x i8> (<16 x half>, <16 x half>)` | `none` | — | D | Missing |
| `llvm.x86.avx10.vcvt2ph2hf8512` | `<64 x i8> (<32 x half>, <32 x half>)` | `none` | — | D | Missing |
| `llvm.x86.avx10.vcvt2ph2hf8s128` | `<16 x i8> (<8 x half>, <8 x half>)` | `none` | — | D | Missing |
| `llvm.x86.avx10.vcvt2ph2hf8s256` | `<32 x i8> (<16 x half>, <16 x half>)` | `none` | — | D | Missing |
| `llvm.x86.avx10.vcvt2ph2hf8s512` | `<64 x i8> (<32 x half>, <32 x half>)` | `none` | — | D | Missing |
| `llvm.x86.avx10.vcvtbf162ibs128` | `<8 x i16> (<8 x bfloat>)` | `none` | — | D | Missing |
| `llvm.x86.avx10.vcvtbf162ibs256` | `<16 x i16> (<16 x bfloat>)` | `none` | — | D | Missing |
| `llvm.x86.avx10.vcvtbf162ibs512` | `<32 x i16> (<32 x bfloat>)` | `none` | — | D | Missing |
| `llvm.x86.avx10.vcvtbf162iubs128` | `<8 x i16> (<8 x bfloat>)` | `none` | — | D | Missing |
| `llvm.x86.avx10.vcvtbf162iubs256` | `<16 x i16> (<16 x bfloat>)` | `none` | — | D | Missing |
| `llvm.x86.avx10.vcvtbf162iubs512` | `<32 x i16> (<32 x bfloat>)` | `none` | — | D | Missing |
| `llvm.x86.avx10.vcvttbf162ibs128` | `<8 x i16> (<8 x bfloat>)` | `none` | — | D | Missing |
| `llvm.x86.avx10.vcvttbf162ibs256` | `<16 x i16> (<16 x bfloat>)` | `none` | — | D | Missing |
| `llvm.x86.avx10.vcvttbf162ibs512` | `<32 x i16> (<32 x bfloat>)` | `none` | — | D | Missing |
| `llvm.x86.avx10.vcvttbf162iubs128` | `<8 x i16> (<8 x bfloat>)` | `none` | — | D | Missing |
| `llvm.x86.avx10.vcvttbf162iubs256` | `<16 x i16> (<16 x bfloat>)` | `none` | — | D | Missing |
| `llvm.x86.avx10.vcvttbf162iubs512` | `<32 x i16> (<32 x bfloat>)` | `none` | — | D | Missing |
| `llvm.x86.avx10.vcvttsd2sis` | `i32 (<2 x double>, i32)` | `none` | 1 | D | Missing |
| `llvm.x86.avx10.vcvttsd2sis64` | `i64 (<2 x double>, i32)` | `none` | 1 | D | Missing |
| `llvm.x86.avx10.vcvttsd2usis` | `i32 (<2 x double>, i32)` | `none` | 1 | D | Missing |
| `llvm.x86.avx10.vcvttsd2usis64` | `i64 (<2 x double>, i32)` | `none` | 1 | D | Missing |
| `llvm.x86.avx10.vcvttss2sis` | `i32 (<4 x float>, i32)` | `none` | 1 | D | Missing |
| `llvm.x86.avx10.vcvttss2sis64` | `i64 (<4 x float>, i32)` | `none` | 1 | D | Missing |
| `llvm.x86.avx10.vcvttss2usis` | `i32 (<4 x float>, i32)` | `none` | 1 | D | Missing |
| `llvm.x86.avx10.vcvttss2usis64` | `i64 (<4 x float>, i32)` | `none` | 1 | D | Missing |
| `llvm.x86.avx512.cvtsi2sd64` | `<2 x double> (<2 x double>, i64, i32)` | `none` | 2 | D | Missing |
| `llvm.x86.avx512.cvtsi2ss32` | `<4 x float> (<4 x float>, i32, i32)` | `none` | 2 | D | Missing |
| `llvm.x86.avx512.cvtsi2ss64` | `<4 x float> (<4 x float>, i64, i32)` | `none` | 2 | D | Missing |
| `llvm.x86.avx512.cvttsd2si` | `i32 (<2 x double>, i32)` | `none` | 1 | D, IC, CF | Missing |
| `llvm.x86.avx512.cvttsd2si64` | `i64 (<2 x double>, i32)` | `none` | 1 | D, IC, CF | Missing |
| `llvm.x86.avx512.cvttsd2usi` | `i32 (<2 x double>, i32)` | `none` | 1 | D, IC, CF | Missing |
| `llvm.x86.avx512.cvttsd2usi64` | `i64 (<2 x double>, i32)` | `none` | 1 | D, IC, CF | Missing |
| `llvm.x86.avx512.cvttss2si` | `i32 (<4 x float>, i32)` | `none` | 1 | D, IC, CF | Missing |
| `llvm.x86.avx512.cvttss2si64` | `i64 (<4 x float>, i32)` | `none` | 1 | D, IC, CF | Missing |
| `llvm.x86.avx512.cvttss2usi` | `i32 (<4 x float>, i32)` | `none` | 1 | D, IC, CF | Missing |
| `llvm.x86.avx512.cvttss2usi64` | `i64 (<4 x float>, i32)` | `none` | 1 | D, IC, CF | Missing |
| `llvm.x86.avx512.cvtusi2ss` | `<4 x float> (<4 x float>, i32, i32)` | `none` | 2 | D | Missing |
| `llvm.x86.avx512.cvtusi642sd` | `<2 x double> (<2 x double>, i64, i32)` | `none` | 2 | D | Missing |
| `llvm.x86.avx512.cvtusi642ss` | `<4 x float> (<4 x float>, i64, i32)` | `none` | 2 | D | Missing |
| `llvm.x86.avx512.mask.cvtpd2dq.128` | `<4 x i32> (<2 x double>, <4 x i32>, i8)` | `none` | — | D | Missing |
| `llvm.x86.avx512.mask.cvtpd2dq.512` | `<8 x i32> (<8 x double>, <8 x i32>, i8, i32)` | `none` | 3 | D | Incomplete |
| `llvm.x86.avx512.mask.cvtpd2ps` | `<4 x float> (<2 x double>, <4 x float>, i8)` | `none` | — | D | Missing |
| `llvm.x86.avx512.mask.cvtpd2ps.512` | `<8 x float> (<8 x double>, <8 x float>, i8, i32)` | `none` | 3 | D | Incomplete |
| `llvm.x86.avx512.mask.cvtpd2qq.128` | `<2 x i64> (<2 x double>, <2 x i64>, i8)` | `none` | — | D | Incomplete |
| `llvm.x86.avx512.mask.cvtpd2qq.256` | `<4 x i64> (<4 x double>, <4 x i64>, i8)` | `none` | — | D | Incomplete |
| `llvm.x86.avx512.mask.cvtpd2qq.512` | `<8 x i64> (<8 x double>, <8 x i64>, i8, i32)` | `none` | 3 | D | Incomplete |
| `llvm.x86.avx512.mask.cvtpd2udq.128` | `<4 x i32> (<2 x double>, <4 x i32>, i8)` | `none` | — | D | Missing |
| `llvm.x86.avx512.mask.cvtpd2udq.256` | `<4 x i32> (<4 x double>, <4 x i32>, i8)` | `none` | — | D | Incomplete |
| `llvm.x86.avx512.mask.cvtpd2udq.512` | `<8 x i32> (<8 x double>, <8 x i32>, i8, i32)` | `none` | 3 | D | Incomplete |
| `llvm.x86.avx512.mask.cvtpd2uqq.128` | `<2 x i64> (<2 x double>, <2 x i64>, i8)` | `none` | — | D | Incomplete |
| `llvm.x86.avx512.mask.cvtpd2uqq.256` | `<4 x i64> (<4 x double>, <4 x i64>, i8)` | `none` | — | D | Incomplete |
| `llvm.x86.avx512.mask.cvtpd2uqq.512` | `<8 x i64> (<8 x double>, <8 x i64>, i8, i32)` | `none` | 3 | D | Incomplete |
| `llvm.x86.avx512.mask.cvtps2dq.128` | `<4 x i32> (<4 x float>, <4 x i32>, i8)` | `none` | — | D | Missing |
| `llvm.x86.avx512.mask.cvtps2dq.256` | `<8 x i32> (<8 x float>, <8 x i32>, i8)` | `none` | — | D | Missing |
| `llvm.x86.avx512.mask.cvtps2dq.512` | `<16 x i32> (<16 x float>, <16 x i32>, i16, i32)` | `none` | 3 | D | Incomplete |
| `llvm.x86.avx512.mask.cvtps2pd.512` | `<8 x double> (<8 x float>, <8 x double>, i8, i32)` | `none` | 3 | D | Incomplete |
| `llvm.x86.avx512.mask.cvtps2qq.128` | `<2 x i64> (<4 x float>, <2 x i64>, i8)` | `none` | — | D | Missing |
| `llvm.x86.avx512.mask.cvtps2qq.256` | `<4 x i64> (<4 x float>, <4 x i64>, i8)` | `none` | — | D | Incomplete |
| `llvm.x86.avx512.mask.cvtps2qq.512` | `<8 x i64> (<8 x float>, <8 x i64>, i8, i32)` | `none` | 3 | D | Incomplete |
| `llvm.x86.avx512.mask.cvtps2udq.128` | `<4 x i32> (<4 x float>, <4 x i32>, i8)` | `none` | — | D | Incomplete |
| `llvm.x86.avx512.mask.cvtps2udq.256` | `<8 x i32> (<8 x float>, <8 x i32>, i8)` | `none` | — | D | Incomplete |
| `llvm.x86.avx512.mask.cvtps2udq.512` | `<16 x i32> (<16 x float>, <16 x i32>, i16, i32)` | `none` | 3 | D | Incomplete |
| `llvm.x86.avx512.mask.cvtps2uqq.128` | `<2 x i64> (<4 x float>, <2 x i64>, i8)` | `none` | — | D | Missing |
| `llvm.x86.avx512.mask.cvtps2uqq.256` | `<4 x i64> (<4 x float>, <4 x i64>, i8)` | `none` | — | D | Incomplete |
| `llvm.x86.avx512.mask.cvtps2uqq.512` | `<8 x i64> (<8 x float>, <8 x i64>, i8, i32)` | `none` | 3 | D | Incomplete |
| `llvm.x86.avx512.mask.cvtqq2ps.128` | `<4 x float> (<2 x i64>, <4 x float>, i8)` | `none` | — | D | Missing |
| `llvm.x86.avx512.mask.cvtsd2ss.round` | `<4 x float> (<4 x float>, <2 x double>, <4 x float>, i8, i32)` | `none` | 4 | D | Missing |
| `llvm.x86.avx512.mask.cvtss2sd.round` | `<2 x double> (<2 x double>, <4 x float>, <2 x double>, i8, i32)` | `none` | 4 | D | Missing |
| `llvm.x86.avx512.mask.cvttpd2dq.128` | `<4 x i32> (<2 x double>, <4 x i32>, i8)` | `none` | — | D | Missing |
| `llvm.x86.avx512.mask.cvttpd2dq.512` | `<8 x i32> (<8 x double>, <8 x i32>, i8, i32)` | `none` | 3 | D | Incomplete |
| `llvm.x86.avx512.mask.cvttpd2qq.128` | `<2 x i64> (<2 x double>, <2 x i64>, i8)` | `none` | — | D | Incomplete |
| `llvm.x86.avx512.mask.cvttpd2qq.256` | `<4 x i64> (<4 x double>, <4 x i64>, i8)` | `none` | — | D | Incomplete |
| `llvm.x86.avx512.mask.cvttpd2qq.512` | `<8 x i64> (<8 x double>, <8 x i64>, i8, i32)` | `none` | 3 | D | Incomplete |
| `llvm.x86.avx512.mask.cvttpd2udq.128` | `<4 x i32> (<2 x double>, <4 x i32>, i8)` | `none` | — | D | Missing |
| `llvm.x86.avx512.mask.cvttpd2udq.256` | `<4 x i32> (<4 x double>, <4 x i32>, i8)` | `none` | — | D | Incomplete |
| `llvm.x86.avx512.mask.cvttpd2udq.512` | `<8 x i32> (<8 x double>, <8 x i32>, i8, i32)` | `none` | 3 | D | Incomplete |
| `llvm.x86.avx512.mask.cvttpd2uqq.128` | `<2 x i64> (<2 x double>, <2 x i64>, i8)` | `none` | — | D | Incomplete |
| `llvm.x86.avx512.mask.cvttpd2uqq.256` | `<4 x i64> (<4 x double>, <4 x i64>, i8)` | `none` | — | D | Incomplete |
| `llvm.x86.avx512.mask.cvttpd2uqq.512` | `<8 x i64> (<8 x double>, <8 x i64>, i8, i32)` | `none` | 3 | D | Incomplete |
| `llvm.x86.avx512.mask.cvttps2dq.512` | `<16 x i32> (<16 x float>, <16 x i32>, i16, i32)` | `none` | 3 | D | Incomplete |
| `llvm.x86.avx512.mask.cvttps2qq.128` | `<2 x i64> (<4 x float>, <2 x i64>, i8)` | `none` | — | D | Missing |
| `llvm.x86.avx512.mask.cvttps2qq.256` | `<4 x i64> (<4 x float>, <4 x i64>, i8)` | `none` | — | D | Incomplete |
| `llvm.x86.avx512.mask.cvttps2qq.512` | `<8 x i64> (<8 x float>, <8 x i64>, i8, i32)` | `none` | 3 | D | Incomplete |
| `llvm.x86.avx512.mask.cvttps2udq.128` | `<4 x i32> (<4 x float>, <4 x i32>, i8)` | `none` | — | D | Incomplete |
| `llvm.x86.avx512.mask.cvttps2udq.256` | `<8 x i32> (<8 x float>, <8 x i32>, i8)` | `none` | — | D | Incomplete |
| `llvm.x86.avx512.mask.cvttps2udq.512` | `<16 x i32> (<16 x float>, <16 x i32>, i16, i32)` | `none` | 3 | D | Incomplete |
| `llvm.x86.avx512.mask.cvttps2uqq.128` | `<2 x i64> (<4 x float>, <2 x i64>, i8)` | `none` | — | D | Missing |
| `llvm.x86.avx512.mask.cvttps2uqq.256` | `<4 x i64> (<4 x float>, <4 x i64>, i8)` | `none` | — | D | Incomplete |
| `llvm.x86.avx512.mask.cvttps2uqq.512` | `<8 x i64> (<8 x float>, <8 x i64>, i8, i32)` | `none` | 3 | D | Incomplete |
| `llvm.x86.avx512.mask.cvtuqq2ps.128` | `<4 x float> (<2 x i64>, <4 x float>, i8)` | `none` | — | D | Missing |
| `llvm.x86.avx512.mask.fixupimm.pd.128` | `<2 x double> (<2 x double>, <2 x double>, <2 x i64>, i32, i8)` | `none` | 3 | D | Well |
| `llvm.x86.avx512.mask.fixupimm.pd.256` | `<4 x double> (<4 x double>, <4 x double>, <4 x i64>, i32, i8)` | `none` | 3 | D | Well |
| `llvm.x86.avx512.mask.fixupimm.pd.512` | `<8 x double> (<8 x double>, <8 x double>, <8 x i64>, i32, i8, i32)` | `none` | 3, 5 | D | Well |
| `llvm.x86.avx512.mask.fixupimm.ps.128` | `<4 x float> (<4 x float>, <4 x float>, <4 x i32>, i32, i8)` | `none` | 3 | D | Well |
| `llvm.x86.avx512.mask.fixupimm.ps.256` | `<8 x float> (<8 x float>, <8 x float>, <8 x i32>, i32, i8)` | `none` | 3 | D | Well |
| `llvm.x86.avx512.mask.fixupimm.ps.512` | `<16 x float> (<16 x float>, <16 x float>, <16 x i32>, i32, i16, i32)` | `none` | 3, 5 | D | Well |
| `llvm.x86.avx512.mask.fixupimm.sd` | `<2 x double> (<2 x double>, <2 x double>, <2 x i64>, i32, i8, i32)` | `none` | 3, 5 | D | Missing |
| `llvm.x86.avx512.mask.fixupimm.ss` | `<4 x float> (<4 x float>, <4 x float>, <4 x i32>, i32, i8, i32)` | `none` | 3, 5 | D | Missing |
| `llvm.x86.avx512.mask.getexp.pd.128` | `<2 x double> (<2 x double>, <2 x double>, i8)` | `none` | — | D | Well |
| `llvm.x86.avx512.mask.getexp.pd.256` | `<4 x double> (<4 x double>, <4 x double>, i8)` | `none` | — | D | Well |
| `llvm.x86.avx512.mask.getexp.pd.512` | `<8 x double> (<8 x double>, <8 x double>, i8, i32)` | `none` | 3 | D | Incomplete |
| `llvm.x86.avx512.mask.getexp.ps.128` | `<4 x float> (<4 x float>, <4 x float>, i8)` | `none` | — | D | Well |
| `llvm.x86.avx512.mask.getexp.ps.256` | `<8 x float> (<8 x float>, <8 x float>, i8)` | `none` | — | D | Well |
| `llvm.x86.avx512.mask.getexp.ps.512` | `<16 x float> (<16 x float>, <16 x float>, i16, i32)` | `none` | 3 | D | Incomplete |
| `llvm.x86.avx512.mask.getexp.sd` | `<2 x double> (<2 x double>, <2 x double>, <2 x double>, i8, i32)` | `none` | 4 | D | Missing |
| `llvm.x86.avx512.mask.getexp.ss` | `<4 x float> (<4 x float>, <4 x float>, <4 x float>, i8, i32)` | `none` | 4 | D | Missing |
| `llvm.x86.avx512.mask.getmant.pd.128` | `<2 x double> (<2 x double>, i32, <2 x double>, i8)` | `none` | 1 | D | Well |
| `llvm.x86.avx512.mask.getmant.pd.256` | `<4 x double> (<4 x double>, i32, <4 x double>, i8)` | `none` | 1 | D | Well |
| `llvm.x86.avx512.mask.getmant.pd.512` | `<8 x double> (<8 x double>, i32, <8 x double>, i8, i32)` | `none` | 1, 4 | D | Incomplete |
| `llvm.x86.avx512.mask.getmant.ps.128` | `<4 x float> (<4 x float>, i32, <4 x float>, i8)` | `none` | 1 | D | Well |
| `llvm.x86.avx512.mask.getmant.ps.256` | `<8 x float> (<8 x float>, i32, <8 x float>, i8)` | `none` | 1 | D | Well |
| `llvm.x86.avx512.mask.getmant.ps.512` | `<16 x float> (<16 x float>, i32, <16 x float>, i16, i32)` | `none` | 1, 4 | D | Incomplete |
| `llvm.x86.avx512.mask.getmant.sd` | `<2 x double> (<2 x double>, <2 x double>, i32, <2 x double>, i8, i32)` | `none` | 2, 5 | D | Missing |
| `llvm.x86.avx512.mask.getmant.ss` | `<4 x float> (<4 x float>, <4 x float>, i32, <4 x float>, i8, i32)` | `none` | 2, 5 | D | Missing |
| `llvm.x86.avx512.mask.range.pd.128` | `<2 x double> (<2 x double>, <2 x double>, i32, <2 x double>, i8)` | `none` | 2 | D | Well |
| `llvm.x86.avx512.mask.range.pd.256` | `<4 x double> (<4 x double>, <4 x double>, i32, <4 x double>, i8)` | `none` | 2 | D | Well |
| `llvm.x86.avx512.mask.range.pd.512` | `<8 x double> (<8 x double>, <8 x double>, i32, <8 x double>, i8, i32)` | `none` | 2, 5 | D | Well |
| `llvm.x86.avx512.mask.range.ps.128` | `<4 x float> (<4 x float>, <4 x float>, i32, <4 x float>, i8)` | `none` | 2 | D | Well |
| `llvm.x86.avx512.mask.range.ps.256` | `<8 x float> (<8 x float>, <8 x float>, i32, <8 x float>, i8)` | `none` | 2 | D | Well |
| `llvm.x86.avx512.mask.range.ps.512` | `<16 x float> (<16 x float>, <16 x float>, i32, <16 x float>, i16, i32)` | `none` | 2, 5 | D | Well |
| `llvm.x86.avx512.mask.range.sd` | `<2 x double> (<2 x double>, <2 x double>, <2 x double>, i8, i32, i32)` | `none` | 4, 5 | D | Missing |
| `llvm.x86.avx512.mask.range.ss` | `<4 x float> (<4 x float>, <4 x float>, <4 x float>, i8, i32, i32)` | `none` | 4, 5 | D | Missing |
| `llvm.x86.avx512.mask.reduce.pd.128` | `<2 x double> (<2 x double>, i32, <2 x double>, i8)` | `none` | 1 | D | Well |
| `llvm.x86.avx512.mask.reduce.pd.256` | `<4 x double> (<4 x double>, i32, <4 x double>, i8)` | `none` | 1 | D | Well |
| `llvm.x86.avx512.mask.reduce.pd.512` | `<8 x double> (<8 x double>, i32, <8 x double>, i8, i32)` | `none` | 1, 4 | D | Well |
| `llvm.x86.avx512.mask.reduce.ps.128` | `<4 x float> (<4 x float>, i32, <4 x float>, i8)` | `none` | 1 | D | Well |
| `llvm.x86.avx512.mask.reduce.ps.256` | `<8 x float> (<8 x float>, i32, <8 x float>, i8)` | `none` | 1 | D | Well |
| `llvm.x86.avx512.mask.reduce.ps.512` | `<16 x float> (<16 x float>, i32, <16 x float>, i16, i32)` | `none` | 1, 4 | D | Well |
| `llvm.x86.avx512.mask.reduce.sd` | `<2 x double> (<2 x double>, <2 x double>, <2 x double>, i8, i32, i32)` | `none` | 4, 5 | D | Missing |
| `llvm.x86.avx512.mask.reduce.ss` | `<4 x float> (<4 x float>, <4 x float>, <4 x float>, i8, i32, i32)` | `none` | 4, 5 | D | Missing |
| `llvm.x86.avx512.mask.rndscale.pd.128` | `<2 x double> (<2 x double>, i32, <2 x double>, i8)` | `none` | 1 | D | Well |
| `llvm.x86.avx512.mask.rndscale.pd.256` | `<4 x double> (<4 x double>, i32, <4 x double>, i8)` | `none` | 1 | D | Well |
| `llvm.x86.avx512.mask.rndscale.pd.512` | `<8 x double> (<8 x double>, i32, <8 x double>, i8, i32)` | `none` | 1, 4 | D | Incomplete |
| `llvm.x86.avx512.mask.rndscale.ps.128` | `<4 x float> (<4 x float>, i32, <4 x float>, i8)` | `none` | 1 | D | Well |
| `llvm.x86.avx512.mask.rndscale.ps.256` | `<8 x float> (<8 x float>, i32, <8 x float>, i8)` | `none` | 1 | D | Well |
| `llvm.x86.avx512.mask.rndscale.ps.512` | `<16 x float> (<16 x float>, i32, <16 x float>, i16, i32)` | `none` | 1, 4 | D | Incomplete |
| `llvm.x86.avx512.mask.rndscale.sd` | `<2 x double> (<2 x double>, <2 x double>, <2 x double>, i8, i32, i32)` | `none` | 4, 5 | D | Missing |
| `llvm.x86.avx512.mask.rndscale.ss` | `<4 x float> (<4 x float>, <4 x float>, <4 x float>, i8, i32, i32)` | `none` | 4, 5 | D | Missing |
| `llvm.x86.avx512.mask.vcvtph2ps.512` | `<16 x float> (<16 x i16>, <16 x float>, i16, i32)` | `none` | 3 | D | Incomplete |
| `llvm.x86.avx512.mask.vcvtps2ph.128` | `<8 x i16> (<4 x float>, i32, <8 x i16>, i8)` | `none` | 1 | D | Well |
| `llvm.x86.avx512.mask.vcvtps2ph.256` | `<8 x i16> (<8 x float>, i32, <8 x i16>, i8)` | `none` | 1 | D | Well |
| `llvm.x86.avx512.mask.vcvtps2ph.512` | `<16 x i16> (<16 x float>, i32, <16 x i16>, i16)` | `none` | 1 | D | Incomplete |
| `llvm.x86.avx512.maskz.fixupimm.pd.128` | `<2 x double> (<2 x double>, <2 x double>, <2 x i64>, i32, i8)` | `none` | 3 | D | Well |
| `llvm.x86.avx512.maskz.fixupimm.pd.256` | `<4 x double> (<4 x double>, <4 x double>, <4 x i64>, i32, i8)` | `none` | 3 | D | Well |
| `llvm.x86.avx512.maskz.fixupimm.pd.512` | `<8 x double> (<8 x double>, <8 x double>, <8 x i64>, i32, i8, i32)` | `none` | 3, 5 | D | Well |
| `llvm.x86.avx512.maskz.fixupimm.ps.128` | `<4 x float> (<4 x float>, <4 x float>, <4 x i32>, i32, i8)` | `none` | 3 | D | Well |
| `llvm.x86.avx512.maskz.fixupimm.ps.256` | `<8 x float> (<8 x float>, <8 x float>, <8 x i32>, i32, i8)` | `none` | 3 | D | Well |
| `llvm.x86.avx512.maskz.fixupimm.ps.512` | `<16 x float> (<16 x float>, <16 x float>, <16 x i32>, i32, i16, i32)` | `none` | 3, 5 | D | Well |
| `llvm.x86.avx512.maskz.fixupimm.sd` | `<2 x double> (<2 x double>, <2 x double>, <2 x i64>, i32, i8, i32)` | `none` | 3, 5 | D | Missing |
| `llvm.x86.avx512.maskz.fixupimm.ss` | `<4 x float> (<4 x float>, <4 x float>, <4 x i32>, i32, i8, i32)` | `none` | 3, 5 | D | Missing |
| `llvm.x86.avx512.sitofp.round` | `F (I, i32)` | `none` | 1 | D, overloaded | Well |
| `llvm.x86.avx512.uitofp.round` | `F (I, i32)` | `none` | 1 | D, overloaded | Well |
| `llvm.x86.avx512.vcvtsd2si32` | `i32 (<2 x double>, i32)` | `none` | 1 | D, IC, CF | Missing |
| `llvm.x86.avx512.vcvtsd2si64` | `i64 (<2 x double>, i32)` | `none` | 1 | D, IC, CF | Missing |
| `llvm.x86.avx512.vcvtsd2usi32` | `i32 (<2 x double>, i32)` | `none` | 1 | D, IC, CF | Missing |
| `llvm.x86.avx512.vcvtsd2usi64` | `i64 (<2 x double>, i32)` | `none` | 1 | D, IC, CF | Missing |
| `llvm.x86.avx512.vcvtss2si32` | `i32 (<4 x float>, i32)` | `none` | 1 | D, IC, CF | Missing |
| `llvm.x86.avx512.vcvtss2si64` | `i64 (<4 x float>, i32)` | `none` | 1 | D, IC, CF | Missing |
| `llvm.x86.avx512.vcvtss2usi32` | `i32 (<4 x float>, i32)` | `none` | 1 | D, IC, CF | Missing |
| `llvm.x86.avx512.vcvtss2usi64` | `i64 (<4 x float>, i32)` | `none` | 1 | D, IC, CF | Missing |
| `llvm.x86.avx512bf16.cvtne2ps2bf16.128` | `<8 x bfloat> (<4 x float>, <4 x float>)` | `none` | — | D | Well |
| `llvm.x86.avx512bf16.cvtne2ps2bf16.256` | `<16 x bfloat> (<8 x float>, <8 x float>)` | `none` | — | D | Well |
| `llvm.x86.avx512bf16.cvtne2ps2bf16.512` | `<32 x bfloat> (<16 x float>, <16 x float>)` | `none` | — | D | Well |
| `llvm.x86.avx512bf16.cvtneps2bf16.256` | `<8 x bfloat> (<8 x float>)` | `none` | — | D | Well |
| `llvm.x86.avx512bf16.cvtneps2bf16.512` | `<16 x bfloat> (<16 x float>)` | `none` | — | D | Well |
| `llvm.x86.avx512bf16.mask.cvtneps2bf16.128` | `<8 x bfloat> (<4 x float>, <8 x bfloat>, <4 x i1>)` | `none` | — | D | Well |
| `llvm.x86.avx512fp16.mask.getexp.ph.128` | `<8 x half> (<8 x half>, <8 x half>, i8)` | `none` | — | D | Missing |
| `llvm.x86.avx512fp16.mask.getexp.ph.256` | `<16 x half> (<16 x half>, <16 x half>, i16)` | `none` | — | D | Missing |
| `llvm.x86.avx512fp16.mask.getexp.ph.512` | `<32 x half> (<32 x half>, <32 x half>, i32, i32)` | `none` | 3 | D | Missing |
| `llvm.x86.avx512fp16.mask.getexp.sh` | `<8 x half> (<8 x half>, <8 x half>, <8 x half>, i8, i32)` | `none` | 4 | D | Missing |
| `llvm.x86.avx512fp16.mask.getmant.ph.128` | `<8 x half> (<8 x half>, i32, <8 x half>, i8)` | `none` | 1 | D | Missing |
| `llvm.x86.avx512fp16.mask.getmant.ph.256` | `<16 x half> (<16 x half>, i32, <16 x half>, i16)` | `none` | 1 | D | Missing |
| `llvm.x86.avx512fp16.mask.getmant.ph.512` | `<32 x half> (<32 x half>, i32, <32 x half>, i32, i32)` | `none` | 1, 4 | D | Missing |
| `llvm.x86.avx512fp16.mask.getmant.sh` | `<8 x half> (<8 x half>, <8 x half>, i32, <8 x half>, i8, i32)` | `none` | 2, 5 | D | Missing |
| `llvm.x86.avx512fp16.mask.reduce.ph.128` | `<8 x half> (<8 x half>, i32, <8 x half>, i8)` | `none` | 1 | D | Missing |
| `llvm.x86.avx512fp16.mask.reduce.ph.256` | `<16 x half> (<16 x half>, i32, <16 x half>, i16)` | `none` | 1 | D | Missing |
| `llvm.x86.avx512fp16.mask.reduce.ph.512` | `<32 x half> (<32 x half>, i32, <32 x half>, i32, i32)` | `none` | 1, 4 | D | Missing |
| `llvm.x86.avx512fp16.mask.reduce.sh` | `<8 x half> (<8 x half>, <8 x half>, <8 x half>, i8, i32, i32)` | `none` | 4, 5 | D | Missing |
| `llvm.x86.avx512fp16.mask.rndscale.ph.128` | `<8 x half> (<8 x half>, i32, <8 x half>, i8)` | `none` | 1 | D | Missing |
| `llvm.x86.avx512fp16.mask.rndscale.ph.256` | `<16 x half> (<16 x half>, i32, <16 x half>, i16)` | `none` | 1 | D | Missing |
| `llvm.x86.avx512fp16.mask.rndscale.ph.512` | `<32 x half> (<32 x half>, i32, <32 x half>, i32, i32)` | `none` | 1, 4 | D | Incomplete |
| `llvm.x86.avx512fp16.mask.rndscale.sh` | `<8 x half> (<8 x half>, <8 x half>, <8 x half>, i8, i32, i32)` | `none` | 4, 5 | D | Missing |
| `llvm.x86.avx512fp16.mask.vcvtdq2ph.128` | `<8 x half> (<4 x i32>, <8 x half>, i8)` | `none` | — | D | Missing |
| `llvm.x86.avx512fp16.mask.vcvtpd2ph.128` | `<8 x half> (<2 x double>, <8 x half>, i8)` | `none` | — | D | Missing |
| `llvm.x86.avx512fp16.mask.vcvtpd2ph.256` | `<8 x half> (<4 x double>, <8 x half>, i8)` | `none` | — | D | Missing |
| `llvm.x86.avx512fp16.mask.vcvtpd2ph.512` | `<8 x half> (<8 x double>, <8 x half>, i8, i32)` | `none` | 3 | D | Missing |
| `llvm.x86.avx512fp16.mask.vcvtph2dq.128` | `<4 x i32> (<8 x half>, <4 x i32>, i8)` | `none` | — | D | Missing |
| `llvm.x86.avx512fp16.mask.vcvtph2dq.256` | `<8 x i32> (<8 x half>, <8 x i32>, i8)` | `none` | — | D | Missing |
| `llvm.x86.avx512fp16.mask.vcvtph2dq.512` | `<16 x i32> (<16 x half>, <16 x i32>, i16, i32)` | `none` | 3 | D | Missing |
| `llvm.x86.avx512fp16.mask.vcvtph2pd.128` | `<2 x double> (<8 x half>, <2 x double>, i8)` | `none` | — | D | Missing |
| `llvm.x86.avx512fp16.mask.vcvtph2pd.256` | `<4 x double> (<8 x half>, <4 x double>, i8)` | `none` | — | D | Missing |
| `llvm.x86.avx512fp16.mask.vcvtph2pd.512` | `<8 x double> (<8 x half>, <8 x double>, i8, i32)` | `none` | 3 | D | Missing |
| `llvm.x86.avx512fp16.mask.vcvtph2psx.128` | `<4 x float> (<8 x half>, <4 x float>, i8)` | `none` | — | D | Missing |
| `llvm.x86.avx512fp16.mask.vcvtph2psx.256` | `<8 x float> (<8 x half>, <8 x float>, i8)` | `none` | — | D | Missing |
| `llvm.x86.avx512fp16.mask.vcvtph2psx.512` | `<16 x float> (<16 x half>, <16 x float>, i16, i32)` | `none` | 3 | D | Incomplete |
| `llvm.x86.avx512fp16.mask.vcvtph2qq.128` | `<2 x i64> (<8 x half>, <2 x i64>, i8)` | `none` | — | D | Missing |
| `llvm.x86.avx512fp16.mask.vcvtph2qq.256` | `<4 x i64> (<8 x half>, <4 x i64>, i8)` | `none` | — | D | Missing |
| `llvm.x86.avx512fp16.mask.vcvtph2qq.512` | `<8 x i64> (<8 x half>, <8 x i64>, i8, i32)` | `none` | 3 | D | Missing |
| `llvm.x86.avx512fp16.mask.vcvtph2udq.128` | `<4 x i32> (<8 x half>, <4 x i32>, i8)` | `none` | — | D | Missing |
| `llvm.x86.avx512fp16.mask.vcvtph2udq.256` | `<8 x i32> (<8 x half>, <8 x i32>, i8)` | `none` | — | D | Missing |
| `llvm.x86.avx512fp16.mask.vcvtph2udq.512` | `<16 x i32> (<16 x half>, <16 x i32>, i16, i32)` | `none` | 3 | D | Missing |
| `llvm.x86.avx512fp16.mask.vcvtph2uqq.128` | `<2 x i64> (<8 x half>, <2 x i64>, i8)` | `none` | — | D | Missing |
| `llvm.x86.avx512fp16.mask.vcvtph2uqq.256` | `<4 x i64> (<8 x half>, <4 x i64>, i8)` | `none` | — | D | Missing |
| `llvm.x86.avx512fp16.mask.vcvtph2uqq.512` | `<8 x i64> (<8 x half>, <8 x i64>, i8, i32)` | `none` | 3 | D | Missing |
| `llvm.x86.avx512fp16.mask.vcvtph2uw.128` | `<8 x i16> (<8 x half>, <8 x i16>, i8)` | `none` | — | D | Missing |
| `llvm.x86.avx512fp16.mask.vcvtph2uw.256` | `<16 x i16> (<16 x half>, <16 x i16>, i16)` | `none` | — | D | Missing |
| `llvm.x86.avx512fp16.mask.vcvtph2uw.512` | `<32 x i16> (<32 x half>, <32 x i16>, i32, i32)` | `none` | 3 | D | Missing |
| `llvm.x86.avx512fp16.mask.vcvtph2w.128` | `<8 x i16> (<8 x half>, <8 x i16>, i8)` | `none` | — | D | Missing |
| `llvm.x86.avx512fp16.mask.vcvtph2w.256` | `<16 x i16> (<16 x half>, <16 x i16>, i16)` | `none` | — | D | Missing |
| `llvm.x86.avx512fp16.mask.vcvtph2w.512` | `<32 x i16> (<32 x half>, <32 x i16>, i32, i32)` | `none` | 3 | D | Missing |
| `llvm.x86.avx512fp16.mask.vcvtps2phx.128` | `<8 x half> (<4 x float>, <8 x half>, i8)` | `none` | — | D | Missing |
| `llvm.x86.avx512fp16.mask.vcvtps2phx.256` | `<8 x half> (<8 x float>, <8 x half>, i8)` | `none` | — | D | Missing |
| `llvm.x86.avx512fp16.mask.vcvtps2phx.512` | `<16 x half> (<16 x float>, <16 x half>, i16, i32)` | `none` | 3 | D | Incomplete |
| `llvm.x86.avx512fp16.mask.vcvtqq2ph.128` | `<8 x half> (<2 x i64>, <8 x half>, i8)` | `none` | — | D | Missing |
| `llvm.x86.avx512fp16.mask.vcvtqq2ph.256` | `<8 x half> (<4 x i64>, <8 x half>, i8)` | `none` | — | D | Missing |
| `llvm.x86.avx512fp16.mask.vcvtsd2sh.round` | `<8 x half> (<8 x half>, <2 x double>, <8 x half>, i8, i32)` | `none` | 4 | D | Missing |
| `llvm.x86.avx512fp16.mask.vcvtsh2sd.round` | `<2 x double> (<2 x double>, <8 x half>, <2 x double>, i8, i32)` | `none` | 4 | D | Missing |
| `llvm.x86.avx512fp16.mask.vcvtsh2ss.round` | `<4 x float> (<4 x float>, <8 x half>, <4 x float>, i8, i32)` | `none` | 4 | D | Missing |
| `llvm.x86.avx512fp16.mask.vcvtss2sh.round` | `<8 x half> (<8 x half>, <4 x float>, <8 x half>, i8, i32)` | `none` | 4 | D | Missing |
| `llvm.x86.avx512fp16.mask.vcvttph2dq.128` | `<4 x i32> (<8 x half>, <4 x i32>, i8)` | `none` | — | D | Missing |
| `llvm.x86.avx512fp16.mask.vcvttph2dq.256` | `<8 x i32> (<8 x half>, <8 x i32>, i8)` | `none` | — | D | Missing |
| `llvm.x86.avx512fp16.mask.vcvttph2dq.512` | `<16 x i32> (<16 x half>, <16 x i32>, i16, i32)` | `none` | 3 | D | Missing |
| `llvm.x86.avx512fp16.mask.vcvttph2qq.128` | `<2 x i64> (<8 x half>, <2 x i64>, i8)` | `none` | — | D | Missing |
| `llvm.x86.avx512fp16.mask.vcvttph2qq.256` | `<4 x i64> (<8 x half>, <4 x i64>, i8)` | `none` | — | D | Missing |
| `llvm.x86.avx512fp16.mask.vcvttph2qq.512` | `<8 x i64> (<8 x half>, <8 x i64>, i8, i32)` | `none` | 3 | D | Missing |
| `llvm.x86.avx512fp16.mask.vcvttph2udq.128` | `<4 x i32> (<8 x half>, <4 x i32>, i8)` | `none` | — | D | Missing |
| `llvm.x86.avx512fp16.mask.vcvttph2udq.256` | `<8 x i32> (<8 x half>, <8 x i32>, i8)` | `none` | — | D | Missing |
| `llvm.x86.avx512fp16.mask.vcvttph2udq.512` | `<16 x i32> (<16 x half>, <16 x i32>, i16, i32)` | `none` | 3 | D | Missing |
| `llvm.x86.avx512fp16.mask.vcvttph2uqq.128` | `<2 x i64> (<8 x half>, <2 x i64>, i8)` | `none` | — | D | Missing |
| `llvm.x86.avx512fp16.mask.vcvttph2uqq.256` | `<4 x i64> (<8 x half>, <4 x i64>, i8)` | `none` | — | D | Missing |
| `llvm.x86.avx512fp16.mask.vcvttph2uqq.512` | `<8 x i64> (<8 x half>, <8 x i64>, i8, i32)` | `none` | 3 | D | Missing |
| `llvm.x86.avx512fp16.mask.vcvttph2uw.128` | `<8 x i16> (<8 x half>, <8 x i16>, i8)` | `none` | — | D | Missing |
| `llvm.x86.avx512fp16.mask.vcvttph2uw.256` | `<16 x i16> (<16 x half>, <16 x i16>, i16)` | `none` | — | D | Missing |
| `llvm.x86.avx512fp16.mask.vcvttph2uw.512` | `<32 x i16> (<32 x half>, <32 x i16>, i32, i32)` | `none` | 3 | D | Missing |
| `llvm.x86.avx512fp16.mask.vcvttph2w.128` | `<8 x i16> (<8 x half>, <8 x i16>, i8)` | `none` | — | D | Missing |
| `llvm.x86.avx512fp16.mask.vcvttph2w.256` | `<16 x i16> (<16 x half>, <16 x i16>, i16)` | `none` | — | D | Missing |
| `llvm.x86.avx512fp16.mask.vcvttph2w.512` | `<32 x i16> (<32 x half>, <32 x i16>, i32, i32)` | `none` | 3 | D | Missing |
| `llvm.x86.avx512fp16.mask.vcvtudq2ph.128` | `<8 x half> (<4 x i32>, <8 x half>, i8)` | `none` | — | D | Missing |
| `llvm.x86.avx512fp16.mask.vcvtuqq2ph.128` | `<8 x half> (<2 x i64>, <8 x half>, i8)` | `none` | — | D | Missing |
| `llvm.x86.avx512fp16.mask.vcvtuqq2ph.256` | `<8 x half> (<4 x i64>, <8 x half>, i8)` | `none` | — | D | Missing |
| `llvm.x86.avx512fp16.vcvtsh2si32` | `i32 (<8 x half>, i32)` | `none` | 1 | D | Missing |
| `llvm.x86.avx512fp16.vcvtsh2si64` | `i64 (<8 x half>, i32)` | `none` | 1 | D | Missing |
| `llvm.x86.avx512fp16.vcvtsh2usi32` | `i32 (<8 x half>, i32)` | `none` | 1 | D | Missing |
| `llvm.x86.avx512fp16.vcvtsh2usi64` | `i64 (<8 x half>, i32)` | `none` | 1 | D | Missing |
| `llvm.x86.avx512fp16.vcvtsi2sh` | `<8 x half> (<8 x half>, i32, i32)` | `none` | 2 | D | Missing |
| `llvm.x86.avx512fp16.vcvtsi642sh` | `<8 x half> (<8 x half>, i64, i32)` | `none` | 2 | D | Missing |
| `llvm.x86.avx512fp16.vcvttsh2si32` | `i32 (<8 x half>, i32)` | `none` | 1 | D | Missing |
| `llvm.x86.avx512fp16.vcvttsh2si64` | `i64 (<8 x half>, i32)` | `none` | 1 | D | Missing |
| `llvm.x86.avx512fp16.vcvttsh2usi32` | `i32 (<8 x half>, i32)` | `none` | 1 | D | Missing |
| `llvm.x86.avx512fp16.vcvttsh2usi64` | `i64 (<8 x half>, i32)` | `none` | 1 | D | Missing |
| `llvm.x86.avx512fp16.vcvtusi2sh` | `<8 x half> (<8 x half>, i32, i32)` | `none` | 2 | D | Missing |
| `llvm.x86.avx512fp16.vcvtusi642sh` | `<8 x half> (<8 x half>, i64, i32)` | `none` | 2 | D | Missing |
| `llvm.x86.sse.cvtss2si` | `i32 (<4 x float>)` | `none` | — | D, IC, CF | Well |
| `llvm.x86.sse.cvtss2si64` | `i64 (<4 x float>)` | `none` | — | D, IC, CF | Well |
| `llvm.x86.sse.cvttss2si` | `i32 (<4 x float>)` | `none` | — | D, IC, CF | Well |
| `llvm.x86.sse.cvttss2si64` | `i64 (<4 x float>)` | `none` | — | D, IC, CF | Well |
| `llvm.x86.sse2.cvtpd2dq` | `<4 x i32> (<2 x double>)` | `none` | — | D | Well |
| `llvm.x86.sse2.cvtpd2ps` | `<4 x float> (<2 x double>)` | `none` | — | D | Well |
| `llvm.x86.sse2.cvtps2dq` | `<4 x i32> (<4 x float>)` | `none` | — | D | Well |
| `llvm.x86.sse2.cvtsd2si` | `i32 (<2 x double>)` | `none` | — | D, IC, CF | Well |
| `llvm.x86.sse2.cvtsd2si64` | `i64 (<2 x double>)` | `none` | — | D, IC, CF | Well |
| `llvm.x86.sse2.cvtsd2ss` | `<4 x float> (<4 x float>, <2 x double>)` | `none` | — | D | Well |
| `llvm.x86.sse2.cvttpd2dq` | `<4 x i32> (<2 x double>)` | `none` | — | D | Well |
| `llvm.x86.sse2.cvttps2dq` | `<4 x i32> (<4 x float>)` | `none` | — | D | Well |
| `llvm.x86.sse2.cvttsd2si` | `i32 (<2 x double>)` | `none` | — | D, IC, CF | Well |
| `llvm.x86.sse2.cvttsd2si64` | `i64 (<2 x double>)` | `none` | — | D, IC, CF | Well |
| `llvm.x86.sse41.round.pd` | `<2 x double> (<2 x double>, i32)` | `none` | 1 | D | Well |
| `llvm.x86.sse41.round.ps` | `<4 x float> (<4 x float>, i32)` | `none` | 1 | D | Well |
| `llvm.x86.sse41.round.sd` | `<2 x double> (<2 x double>, <2 x double>, i32)` | `none` | 2 | D, IC | Well |
| `llvm.x86.sse41.round.ss` | `<4 x float> (<4 x float>, <4 x float>, i32)` | `none` | 2 | D, IC | Well |
| `llvm.x86.vcvtneps2bf16128` | `<8 x bfloat> (<4 x float>)` | `none` | — | D | Well |
| `llvm.x86.vcvtneps2bf16256` | `<8 x bfloat> (<8 x float>)` | `none` | — | D | Well |
| `llvm.x86.vcvtps2ph.128` | `<8 x i16> (<4 x float>, i32)` | `none` | 1 | D | Well |
| `llvm.x86.vcvtps2ph.256` | `<8 x i16> (<8 x float>, i32)` | `none` | 1 | D | Well |

### Floating-point arithmetic, fused operations and approximations

| Intrinsic | LLVM signature | Memory | Immarg | Results and properties | Coverage |
|---|---|---|---|---|---|
| `llvm.x86.avx.addsub.pd.256` | `<4 x double> (<4 x double>, <4 x double>)` | `none` | — | D, IC | Well |
| `llvm.x86.avx.addsub.ps.256` | `<8 x float> (<8 x float>, <8 x float>)` | `none` | — | D, IC | Well |
| `llvm.x86.avx.dp.ps.256` | `<8 x float> (<8 x float>, <8 x float>, i8)` | `none` | 2 | D, commutative | Well |
| `llvm.x86.avx.hadd.pd.256` | `<4 x double> (<4 x double>, <4 x double>)` | `none` | — | D | Well |
| `llvm.x86.avx.hadd.ps.256` | `<8 x float> (<8 x float>, <8 x float>)` | `none` | — | D | Well |
| `llvm.x86.avx.hsub.pd.256` | `<4 x double> (<4 x double>, <4 x double>)` | `none` | — | D | Well |
| `llvm.x86.avx.hsub.ps.256` | `<8 x float> (<8 x float>, <8 x float>)` | `none` | — | D | Well |
| `llvm.x86.avx.rcp.ps.256` | `<8 x float> (<8 x float>)` | `none` | — | D | Well |
| `llvm.x86.avx.rsqrt.ps.256` | `<8 x float> (<8 x float>)` | `none` | — | D | Well |
| `llvm.x86.avx10.mask.rcp.bf16.128` | `<8 x bfloat> (<8 x bfloat>, <8 x bfloat>, i8)` | `none` | — | D | Missing |
| `llvm.x86.avx10.mask.rcp.bf16.256` | `<16 x bfloat> (<16 x bfloat>, <16 x bfloat>, i16)` | `none` | — | D | Missing |
| `llvm.x86.avx10.mask.rcp.bf16.512` | `<32 x bfloat> (<32 x bfloat>, <32 x bfloat>, i32)` | `none` | — | D | Missing |
| `llvm.x86.avx10.mask.rsqrt.bf16.128` | `<8 x bfloat> (<8 x bfloat>, <8 x bfloat>, i8)` | `none` | — | D | Missing |
| `llvm.x86.avx10.mask.rsqrt.bf16.256` | `<16 x bfloat> (<16 x bfloat>, <16 x bfloat>, i16)` | `none` | — | D | Missing |
| `llvm.x86.avx10.mask.rsqrt.bf16.512` | `<32 x bfloat> (<32 x bfloat>, <32 x bfloat>, i32)` | `none` | — | D | Missing |
| `llvm.x86.avx10.mask.scalef.bf16.128` | `<8 x bfloat> (<8 x bfloat>, <8 x bfloat>, <8 x bfloat>, i8)` | `none` | — | D | Missing |
| `llvm.x86.avx10.mask.scalef.bf16.256` | `<16 x bfloat> (<16 x bfloat>, <16 x bfloat>, <16 x bfloat>, i16)` | `none` | — | D | Missing |
| `llvm.x86.avx10.mask.scalef.bf16.512` | `<32 x bfloat> (<32 x bfloat>, <32 x bfloat>, <32 x bfloat>, i32)` | `none` | — | D | Missing |
| `llvm.x86.avx10.vaddbf16128` | `<8 x bfloat> (<8 x bfloat>, <8 x bfloat>)` | `none` | — | D | Missing |
| `llvm.x86.avx10.vaddbf16256` | `<16 x bfloat> (<16 x bfloat>, <16 x bfloat>)` | `none` | — | D | Missing |
| `llvm.x86.avx10.vaddbf16512` | `<32 x bfloat> (<32 x bfloat>, <32 x bfloat>)` | `none` | — | D | Missing |
| `llvm.x86.avx10.vaddpd256` | `<4 x double> (<4 x double>, <4 x double>, i32)` | `none` | 2 | D | Missing |
| `llvm.x86.avx10.vaddph256` | `<16 x half> (<16 x half>, <16 x half>, i32)` | `none` | 2 | D | Missing |
| `llvm.x86.avx10.vaddps256` | `<8 x float> (<8 x float>, <8 x float>, i32)` | `none` | 2 | D | Missing |
| `llvm.x86.avx10.vdivbf16128` | `<8 x bfloat> (<8 x bfloat>, <8 x bfloat>)` | `none` | — | D | Missing |
| `llvm.x86.avx10.vdivbf16256` | `<16 x bfloat> (<16 x bfloat>, <16 x bfloat>)` | `none` | — | D | Missing |
| `llvm.x86.avx10.vdivbf16512` | `<32 x bfloat> (<32 x bfloat>, <32 x bfloat>)` | `none` | — | D | Missing |
| `llvm.x86.avx10.vfmadd132bf16128` | `<8 x bfloat> (<8 x bfloat>, <8 x bfloat>, <8 x bfloat>)` | `none` | — | D | Missing |
| `llvm.x86.avx10.vfmadd132bf16256` | `<16 x bfloat> (<16 x bfloat>, <16 x bfloat>, <16 x bfloat>)` | `none` | — | D | Missing |
| `llvm.x86.avx10.vfmadd132bf16512` | `<32 x bfloat> (<32 x bfloat>, <32 x bfloat>, <32 x bfloat>)` | `none` | — | D | Missing |
| `llvm.x86.avx10.vfmadd213bf16128` | `<8 x bfloat> (<8 x bfloat>, <8 x bfloat>, <8 x bfloat>)` | `none` | — | D | Missing |
| `llvm.x86.avx10.vfmadd213bf16256` | `<16 x bfloat> (<16 x bfloat>, <16 x bfloat>, <16 x bfloat>)` | `none` | — | D | Missing |
| `llvm.x86.avx10.vfmadd231bf16128` | `<8 x bfloat> (<8 x bfloat>, <8 x bfloat>, <8 x bfloat>)` | `none` | — | D | Missing |
| `llvm.x86.avx10.vfmadd231bf16256` | `<16 x bfloat> (<16 x bfloat>, <16 x bfloat>, <16 x bfloat>)` | `none` | — | D | Missing |
| `llvm.x86.avx10.vfmadd231bf16512` | `<32 x bfloat> (<32 x bfloat>, <32 x bfloat>, <32 x bfloat>)` | `none` | — | D | Missing |
| `llvm.x86.avx10.vfmsub132bf16128` | `<8 x bfloat> (<8 x bfloat>, <8 x bfloat>, <8 x bfloat>)` | `none` | — | D | Missing |
| `llvm.x86.avx10.vfmsub132bf16256` | `<16 x bfloat> (<16 x bfloat>, <16 x bfloat>, <16 x bfloat>)` | `none` | — | D | Missing |
| `llvm.x86.avx10.vfmsub132bf16512` | `<32 x bfloat> (<32 x bfloat>, <32 x bfloat>, <32 x bfloat>)` | `none` | — | D | Missing |
| `llvm.x86.avx10.vfmsub213bf16128` | `<8 x bfloat> (<8 x bfloat>, <8 x bfloat>, <8 x bfloat>)` | `none` | — | D | Missing |
| `llvm.x86.avx10.vfmsub213bf16256` | `<16 x bfloat> (<16 x bfloat>, <16 x bfloat>, <16 x bfloat>)` | `none` | — | D | Missing |
| `llvm.x86.avx10.vfmsub213bf16512` | `<32 x bfloat> (<32 x bfloat>, <32 x bfloat>, <32 x bfloat>)` | `none` | — | D | Missing |
| `llvm.x86.avx10.vfmsub231bf16128` | `<8 x bfloat> (<8 x bfloat>, <8 x bfloat>, <8 x bfloat>)` | `none` | — | D | Missing |
| `llvm.x86.avx10.vfmsub231bf16256` | `<16 x bfloat> (<16 x bfloat>, <16 x bfloat>, <16 x bfloat>)` | `none` | — | D | Missing |
| `llvm.x86.avx10.vfmsub231bf16512` | `<32 x bfloat> (<32 x bfloat>, <32 x bfloat>, <32 x bfloat>)` | `none` | — | D | Missing |
| `llvm.x86.avx10.vfnmadd132bf16128` | `<8 x bfloat> (<8 x bfloat>, <8 x bfloat>, <8 x bfloat>)` | `none` | — | D | Missing |
| `llvm.x86.avx10.vfnmadd132bf16256` | `<16 x bfloat> (<16 x bfloat>, <16 x bfloat>, <16 x bfloat>)` | `none` | — | D | Missing |
| `llvm.x86.avx10.vfnmadd132bf16512` | `<32 x bfloat> (<32 x bfloat>, <32 x bfloat>, <32 x bfloat>)` | `none` | — | D | Missing |
| `llvm.x86.avx10.vfnmadd213bf16128` | `<8 x bfloat> (<8 x bfloat>, <8 x bfloat>, <8 x bfloat>)` | `none` | — | D | Missing |
| `llvm.x86.avx10.vfnmadd213bf16256` | `<16 x bfloat> (<16 x bfloat>, <16 x bfloat>, <16 x bfloat>)` | `none` | — | D | Missing |
| `llvm.x86.avx10.vfnmadd213bf16512` | `<32 x bfloat> (<32 x bfloat>, <32 x bfloat>, <32 x bfloat>)` | `none` | — | D | Missing |
| `llvm.x86.avx10.vfnmadd231bf16128` | `<8 x bfloat> (<8 x bfloat>, <8 x bfloat>, <8 x bfloat>)` | `none` | — | D | Missing |
| `llvm.x86.avx10.vfnmadd231bf16256` | `<16 x bfloat> (<16 x bfloat>, <16 x bfloat>, <16 x bfloat>)` | `none` | — | D | Missing |
| `llvm.x86.avx10.vfnmadd231bf16512` | `<32 x bfloat> (<32 x bfloat>, <32 x bfloat>, <32 x bfloat>)` | `none` | — | D | Missing |
| `llvm.x86.avx10.vfnmsub132bf16128` | `<8 x bfloat> (<8 x bfloat>, <8 x bfloat>, <8 x bfloat>)` | `none` | — | D | Missing |
| `llvm.x86.avx10.vfnmsub132bf16256` | `<16 x bfloat> (<16 x bfloat>, <16 x bfloat>, <16 x bfloat>)` | `none` | — | D | Missing |
| `llvm.x86.avx10.vfnmsub132bf16512` | `<32 x bfloat> (<32 x bfloat>, <32 x bfloat>, <32 x bfloat>)` | `none` | — | D | Missing |
| `llvm.x86.avx10.vfnmsub213bf16128` | `<8 x bfloat> (<8 x bfloat>, <8 x bfloat>, <8 x bfloat>)` | `none` | — | D | Missing |
| `llvm.x86.avx10.vfnmsub213bf16256` | `<16 x bfloat> (<16 x bfloat>, <16 x bfloat>, <16 x bfloat>)` | `none` | — | D | Missing |
| `llvm.x86.avx10.vfnmsub213bf16512` | `<32 x bfloat> (<32 x bfloat>, <32 x bfloat>, <32 x bfloat>)` | `none` | — | D | Missing |
| `llvm.x86.avx10.vfnmsub231bf16128` | `<8 x bfloat> (<8 x bfloat>, <8 x bfloat>, <8 x bfloat>)` | `none` | — | D | Missing |
| `llvm.x86.avx10.vfnmsub231bf16256` | `<16 x bfloat> (<16 x bfloat>, <16 x bfloat>, <16 x bfloat>)` | `none` | — | D | Missing |
| `llvm.x86.avx10.vfnmsub231bf16512` | `<32 x bfloat> (<32 x bfloat>, <32 x bfloat>, <32 x bfloat>)` | `none` | — | D | Missing |
| `llvm.x86.avx10.vmulbf16128` | `<8 x bfloat> (<8 x bfloat>, <8 x bfloat>)` | `none` | — | D | Missing |
| `llvm.x86.avx10.vmulbf16256` | `<16 x bfloat> (<16 x bfloat>, <16 x bfloat>)` | `none` | — | D | Missing |
| `llvm.x86.avx10.vmulbf16512` | `<32 x bfloat> (<32 x bfloat>, <32 x bfloat>)` | `none` | — | D | Missing |
| `llvm.x86.avx10.vsubbf16128` | `<8 x bfloat> (<8 x bfloat>, <8 x bfloat>)` | `none` | — | D | Missing |
| `llvm.x86.avx10.vsubbf16256` | `<16 x bfloat> (<16 x bfloat>, <16 x bfloat>)` | `none` | — | D | Missing |
| `llvm.x86.avx10.vsubbf16512` | `<32 x bfloat> (<32 x bfloat>, <32 x bfloat>)` | `none` | — | D | Missing |
| `llvm.x86.avx512.add.pd.512` | `<8 x double> (<8 x double>, <8 x double>, i32)` | `none` | 2 | D, IC | Well |
| `llvm.x86.avx512.add.ps.512` | `<16 x float> (<16 x float>, <16 x float>, i32)` | `none` | 2 | D, IC | Well |
| `llvm.x86.avx512.div.pd.512` | `<8 x double> (<8 x double>, <8 x double>, i32)` | `none` | 2 | D, IC | Well |
| `llvm.x86.avx512.div.ps.512` | `<16 x float> (<16 x float>, <16 x float>, i32)` | `none` | 2 | D, IC | Well |
| `llvm.x86.avx512.mask.add.sd.round` | `<2 x double> (<2 x double>, <2 x double>, <2 x double>, i8, i32)` | `none` | 4 | D, IC | Missing |
| `llvm.x86.avx512.mask.add.ss.round` | `<4 x float> (<4 x float>, <4 x float>, <4 x float>, i8, i32)` | `none` | 4 | D, IC | Missing |
| `llvm.x86.avx512.mask.div.sd.round` | `<2 x double> (<2 x double>, <2 x double>, <2 x double>, i8, i32)` | `none` | 4 | D, IC | Missing |
| `llvm.x86.avx512.mask.div.ss.round` | `<4 x float> (<4 x float>, <4 x float>, <4 x float>, i8, i32)` | `none` | 4 | D, IC | Missing |
| `llvm.x86.avx512.mask.mul.sd.round` | `<2 x double> (<2 x double>, <2 x double>, <2 x double>, i8, i32)` | `none` | 4 | D, IC | Missing |
| `llvm.x86.avx512.mask.mul.ss.round` | `<4 x float> (<4 x float>, <4 x float>, <4 x float>, i8, i32)` | `none` | 4 | D, IC | Missing |
| `llvm.x86.avx512.mask.scalef.pd.128` | `<2 x double> (<2 x double>, <2 x double>, <2 x double>, i8)` | `none` | — | D | Well |
| `llvm.x86.avx512.mask.scalef.pd.256` | `<4 x double> (<4 x double>, <4 x double>, <4 x double>, i8)` | `none` | — | D | Well |
| `llvm.x86.avx512.mask.scalef.pd.512` | `<8 x double> (<8 x double>, <8 x double>, <8 x double>, i8, i32)` | `none` | 4 | D | Incomplete |
| `llvm.x86.avx512.mask.scalef.ps.128` | `<4 x float> (<4 x float>, <4 x float>, <4 x float>, i8)` | `none` | — | D | Well |
| `llvm.x86.avx512.mask.scalef.ps.256` | `<8 x float> (<8 x float>, <8 x float>, <8 x float>, i8)` | `none` | — | D | Well |
| `llvm.x86.avx512.mask.scalef.ps.512` | `<16 x float> (<16 x float>, <16 x float>, <16 x float>, i16, i32)` | `none` | 4 | D | Incomplete |
| `llvm.x86.avx512.mask.scalef.sd` | `<2 x double> (<2 x double>, <2 x double>, <2 x double>, i8, i32)` | `none` | 4 | D | Missing |
| `llvm.x86.avx512.mask.scalef.ss` | `<4 x float> (<4 x float>, <4 x float>, <4 x float>, i8, i32)` | `none` | 4 | D | Missing |
| `llvm.x86.avx512.mask.sqrt.sd` | `<2 x double> (<2 x double>, <2 x double>, <2 x double>, i8, i32)` | `none` | 4 | D | Missing |
| `llvm.x86.avx512.mask.sqrt.ss` | `<4 x float> (<4 x float>, <4 x float>, <4 x float>, i8, i32)` | `none` | 4 | D | Missing |
| `llvm.x86.avx512.mask.sub.sd.round` | `<2 x double> (<2 x double>, <2 x double>, <2 x double>, i8, i32)` | `none` | 4 | D, IC | Missing |
| `llvm.x86.avx512.mask.sub.ss.round` | `<4 x float> (<4 x float>, <4 x float>, <4 x float>, i8, i32)` | `none` | 4 | D, IC | Missing |
| `llvm.x86.avx512.mul.pd.512` | `<8 x double> (<8 x double>, <8 x double>, i32)` | `none` | 2 | D, IC | Well |
| `llvm.x86.avx512.mul.ps.512` | `<16 x float> (<16 x float>, <16 x float>, i32)` | `none` | 2 | D, IC | Well |
| `llvm.x86.avx512.rcp14.pd.128` | `<2 x double> (<2 x double>, <2 x double>, i8)` | `none` | — | D | Incomplete |
| `llvm.x86.avx512.rcp14.pd.256` | `<4 x double> (<4 x double>, <4 x double>, i8)` | `none` | — | D | Incomplete |
| `llvm.x86.avx512.rcp14.pd.512` | `<8 x double> (<8 x double>, <8 x double>, i8)` | `none` | — | D | Incomplete |
| `llvm.x86.avx512.rcp14.ps.128` | `<4 x float> (<4 x float>, <4 x float>, i8)` | `none` | — | D | Incomplete |
| `llvm.x86.avx512.rcp14.ps.256` | `<8 x float> (<8 x float>, <8 x float>, i8)` | `none` | — | D | Incomplete |
| `llvm.x86.avx512.rcp14.ps.512` | `<16 x float> (<16 x float>, <16 x float>, i16)` | `none` | — | D | Incomplete |
| `llvm.x86.avx512.rcp14.sd` | `<2 x double> (<2 x double>, <2 x double>, <2 x double>, i8)` | `none` | — | D | Missing |
| `llvm.x86.avx512.rcp14.ss` | `<4 x float> (<4 x float>, <4 x float>, <4 x float>, i8)` | `none` | — | D | Missing |
| `llvm.x86.avx512.rsqrt14.pd.128` | `<2 x double> (<2 x double>, <2 x double>, i8)` | `none` | — | D | Incomplete |
| `llvm.x86.avx512.rsqrt14.pd.256` | `<4 x double> (<4 x double>, <4 x double>, i8)` | `none` | — | D | Incomplete |
| `llvm.x86.avx512.rsqrt14.pd.512` | `<8 x double> (<8 x double>, <8 x double>, i8)` | `none` | — | D | Incomplete |
| `llvm.x86.avx512.rsqrt14.ps.128` | `<4 x float> (<4 x float>, <4 x float>, i8)` | `none` | — | D | Incomplete |
| `llvm.x86.avx512.rsqrt14.ps.256` | `<8 x float> (<8 x float>, <8 x float>, i8)` | `none` | — | D | Incomplete |
| `llvm.x86.avx512.rsqrt14.ps.512` | `<16 x float> (<16 x float>, <16 x float>, i16)` | `none` | — | D | Incomplete |
| `llvm.x86.avx512.rsqrt14.sd` | `<2 x double> (<2 x double>, <2 x double>, <2 x double>, i8)` | `none` | — | D | Missing |
| `llvm.x86.avx512.rsqrt14.ss` | `<4 x float> (<4 x float>, <4 x float>, <4 x float>, i8)` | `none` | — | D | Missing |
| `llvm.x86.avx512.sqrt.pd.512` | `<8 x double> (<8 x double>, i32)` | `none` | 1 | D | Well |
| `llvm.x86.avx512.sqrt.ps.512` | `<16 x float> (<16 x float>, i32)` | `none` | 1 | D | Well |
| `llvm.x86.avx512.sub.pd.512` | `<8 x double> (<8 x double>, <8 x double>, i32)` | `none` | 2 | D, IC | Well |
| `llvm.x86.avx512.sub.ps.512` | `<16 x float> (<16 x float>, <16 x float>, i32)` | `none` | 2 | D, IC | Well |
| `llvm.x86.avx512.vfmadd.f32` | `float (float, float, float, i32)` | `none` | 3 | D | Missing |
| `llvm.x86.avx512.vfmadd.f64` | `double (double, double, double, i32)` | `none` | 3 | D | Missing |
| `llvm.x86.avx512.vfmadd.pd.512` | `<8 x double> (<8 x double>, <8 x double>, <8 x double>, i32)` | `none` | 3 | D | Well |
| `llvm.x86.avx512.vfmadd.ps.512` | `<16 x float> (<16 x float>, <16 x float>, <16 x float>, i32)` | `none` | 3 | D | Well |
| `llvm.x86.avx512.vfmaddsub.pd.512` | `<8 x double> (<8 x double>, <8 x double>, <8 x double>, i32)` | `none` | 3 | D | Well |
| `llvm.x86.avx512.vfmaddsub.ps.512` | `<16 x float> (<16 x float>, <16 x float>, <16 x float>, i32)` | `none` | 3 | D | Well |
| `llvm.x86.avx512bf16.dpbf16ps.128` | `<4 x float> (<4 x float>, <8 x bfloat>, <8 x bfloat>)` | `none` | — | D | Well |
| `llvm.x86.avx512bf16.dpbf16ps.256` | `<8 x float> (<8 x float>, <16 x bfloat>, <16 x bfloat>)` | `none` | — | D | Well |
| `llvm.x86.avx512bf16.dpbf16ps.512` | `<16 x float> (<16 x float>, <32 x bfloat>, <32 x bfloat>)` | `none` | — | D | Well |
| `llvm.x86.avx512fp16.add.ph.512` | `<32 x half> (<32 x half>, <32 x half>, i32)` | `none` | 2 | D | Well |
| `llvm.x86.avx512fp16.div.ph.512` | `<32 x half> (<32 x half>, <32 x half>, i32)` | `none` | 2 | D | Well |
| `llvm.x86.avx512fp16.mask.add.sh.round` | `<8 x half> (<8 x half>, <8 x half>, <8 x half>, i8, i32)` | `none` | 4 | D | Missing |
| `llvm.x86.avx512fp16.mask.div.sh.round` | `<8 x half> (<8 x half>, <8 x half>, <8 x half>, i8, i32)` | `none` | 4 | D | Missing |
| `llvm.x86.avx512fp16.mask.mul.sh.round` | `<8 x half> (<8 x half>, <8 x half>, <8 x half>, i8, i32)` | `none` | 4 | D | Missing |
| `llvm.x86.avx512fp16.mask.rcp.ph.128` | `<8 x half> (<8 x half>, <8 x half>, i8)` | `none` | — | D | Missing |
| `llvm.x86.avx512fp16.mask.rcp.ph.256` | `<16 x half> (<16 x half>, <16 x half>, i16)` | `none` | — | D | Missing |
| `llvm.x86.avx512fp16.mask.rcp.ph.512` | `<32 x half> (<32 x half>, <32 x half>, i32)` | `none` | — | D | Incomplete |
| `llvm.x86.avx512fp16.mask.rcp.sh` | `<8 x half> (<8 x half>, <8 x half>, <8 x half>, i8)` | `none` | — | D | Missing |
| `llvm.x86.avx512fp16.mask.rsqrt.ph.128` | `<8 x half> (<8 x half>, <8 x half>, i8)` | `none` | — | D | Missing |
| `llvm.x86.avx512fp16.mask.rsqrt.ph.256` | `<16 x half> (<16 x half>, <16 x half>, i16)` | `none` | — | D | Missing |
| `llvm.x86.avx512fp16.mask.rsqrt.ph.512` | `<32 x half> (<32 x half>, <32 x half>, i32)` | `none` | — | D | Incomplete |
| `llvm.x86.avx512fp16.mask.rsqrt.sh` | `<8 x half> (<8 x half>, <8 x half>, <8 x half>, i8)` | `none` | — | D | Missing |
| `llvm.x86.avx512fp16.mask.scalef.ph.128` | `<8 x half> (<8 x half>, <8 x half>, <8 x half>, i8)` | `none` | — | D | Missing |
| `llvm.x86.avx512fp16.mask.scalef.ph.256` | `<16 x half> (<16 x half>, <16 x half>, <16 x half>, i16)` | `none` | — | D | Missing |
| `llvm.x86.avx512fp16.mask.scalef.ph.512` | `<32 x half> (<32 x half>, <32 x half>, <32 x half>, i32, i32)` | `none` | 4 | D | Incomplete |
| `llvm.x86.avx512fp16.mask.scalef.sh` | `<8 x half> (<8 x half>, <8 x half>, <8 x half>, i8, i32)` | `none` | 4 | D | Missing |
| `llvm.x86.avx512fp16.mask.sqrt.sh` | `<8 x half> (<8 x half>, <8 x half>, <8 x half>, i8, i32)` | `none` | 4 | D | Missing |
| `llvm.x86.avx512fp16.mask.sub.sh.round` | `<8 x half> (<8 x half>, <8 x half>, <8 x half>, i8, i32)` | `none` | 4 | D | Missing |
| `llvm.x86.avx512fp16.mask.vfcmadd.cph.128` | `<4 x float> (<4 x float>, <4 x float>, <4 x float>, i8)` | `none` | — | D | Missing |
| `llvm.x86.avx512fp16.mask.vfcmadd.cph.256` | `<8 x float> (<8 x float>, <8 x float>, <8 x float>, i8)` | `none` | — | D | Missing |
| `llvm.x86.avx512fp16.mask.vfcmadd.cph.512` | `<16 x float> (<16 x float>, <16 x float>, <16 x float>, i16, i32)` | `none` | 4 | D | Missing |
| `llvm.x86.avx512fp16.mask.vfcmadd.csh` | `<4 x float> (<4 x float>, <4 x float>, <4 x float>, i8, i32)` | `none` | 4 | D | Missing |
| `llvm.x86.avx512fp16.mask.vfcmul.cph.128` | `<4 x float> (<4 x float>, <4 x float>, <4 x float>, i8)` | `none` | — | D | Missing |
| `llvm.x86.avx512fp16.mask.vfcmul.cph.256` | `<8 x float> (<8 x float>, <8 x float>, <8 x float>, i8)` | `none` | — | D | Missing |
| `llvm.x86.avx512fp16.mask.vfcmul.cph.512` | `<16 x float> (<16 x float>, <16 x float>, <16 x float>, i16, i32)` | `none` | 4 | D | Missing |
| `llvm.x86.avx512fp16.mask.vfcmul.csh` | `<4 x float> (<4 x float>, <4 x float>, <4 x float>, i8, i32)` | `none` | 4 | D | Missing |
| `llvm.x86.avx512fp16.mask.vfmadd.cph.128` | `<4 x float> (<4 x float>, <4 x float>, <4 x float>, i8)` | `none` | — | D | Missing |
| `llvm.x86.avx512fp16.mask.vfmadd.cph.256` | `<8 x float> (<8 x float>, <8 x float>, <8 x float>, i8)` | `none` | — | D | Missing |
| `llvm.x86.avx512fp16.mask.vfmadd.cph.512` | `<16 x float> (<16 x float>, <16 x float>, <16 x float>, i16, i32)` | `none` | 4 | D | Missing |
| `llvm.x86.avx512fp16.mask.vfmadd.csh` | `<4 x float> (<4 x float>, <4 x float>, <4 x float>, i8, i32)` | `none` | 4 | D | Missing |
| `llvm.x86.avx512fp16.mask.vfmul.cph.128` | `<4 x float> (<4 x float>, <4 x float>, <4 x float>, i8)` | `none` | — | D | Missing |
| `llvm.x86.avx512fp16.mask.vfmul.cph.256` | `<8 x float> (<8 x float>, <8 x float>, <8 x float>, i8)` | `none` | — | D | Missing |
| `llvm.x86.avx512fp16.mask.vfmul.cph.512` | `<16 x float> (<16 x float>, <16 x float>, <16 x float>, i16, i32)` | `none` | 4 | D | Missing |
| `llvm.x86.avx512fp16.mask.vfmul.csh` | `<4 x float> (<4 x float>, <4 x float>, <4 x float>, i8, i32)` | `none` | 4 | D | Missing |
| `llvm.x86.avx512fp16.maskz.vfcmadd.cph.128` | `<4 x float> (<4 x float>, <4 x float>, <4 x float>, i8)` | `none` | — | D | Missing |
| `llvm.x86.avx512fp16.maskz.vfcmadd.cph.256` | `<8 x float> (<8 x float>, <8 x float>, <8 x float>, i8)` | `none` | — | D | Missing |
| `llvm.x86.avx512fp16.maskz.vfcmadd.cph.512` | `<16 x float> (<16 x float>, <16 x float>, <16 x float>, i16, i32)` | `none` | 4 | D | Missing |
| `llvm.x86.avx512fp16.maskz.vfcmadd.csh` | `<4 x float> (<4 x float>, <4 x float>, <4 x float>, i8, i32)` | `none` | 4 | D | Missing |
| `llvm.x86.avx512fp16.maskz.vfmadd.cph.128` | `<4 x float> (<4 x float>, <4 x float>, <4 x float>, i8)` | `none` | — | D | Missing |
| `llvm.x86.avx512fp16.maskz.vfmadd.cph.256` | `<8 x float> (<8 x float>, <8 x float>, <8 x float>, i8)` | `none` | — | D | Missing |
| `llvm.x86.avx512fp16.maskz.vfmadd.cph.512` | `<16 x float> (<16 x float>, <16 x float>, <16 x float>, i16, i32)` | `none` | 4 | D | Missing |
| `llvm.x86.avx512fp16.maskz.vfmadd.csh` | `<4 x float> (<4 x float>, <4 x float>, <4 x float>, i8, i32)` | `none` | 4 | D | Missing |
| `llvm.x86.avx512fp16.mul.ph.512` | `<32 x half> (<32 x half>, <32 x half>, i32)` | `none` | 2 | D | Well |
| `llvm.x86.avx512fp16.sqrt.ph.512` | `<32 x half> (<32 x half>, i32)` | `none` | 1 | D | Well |
| `llvm.x86.avx512fp16.sub.ph.512` | `<32 x half> (<32 x half>, <32 x half>, i32)` | `none` | 2 | D | Well |
| `llvm.x86.avx512fp16.vfmadd.f16` | `half (half, half, half, i32)` | `none` | 3 | D | Missing |
| `llvm.x86.avx512fp16.vfmadd.ph.512` | `<32 x half> (<32 x half>, <32 x half>, <32 x half>, i32)` | `none` | 3 | D | Well |
| `llvm.x86.avx512fp16.vfmaddsub.ph.128` | `<8 x half> (<8 x half>, <8 x half>, <8 x half>)` | `none` | — | D | Missing |
| `llvm.x86.avx512fp16.vfmaddsub.ph.256` | `<16 x half> (<16 x half>, <16 x half>, <16 x half>)` | `none` | — | D | Missing |
| `llvm.x86.avx512fp16.vfmaddsub.ph.512` | `<32 x half> (<32 x half>, <32 x half>, <32 x half>, i32)` | `none` | 3 | D | Well |
| `llvm.x86.fma.vfmaddsub.pd` | `<2 x double> (<2 x double>, <2 x double>, <2 x double>)` | `none` | — | D | Well |
| `llvm.x86.fma.vfmaddsub.pd.256` | `<4 x double> (<4 x double>, <4 x double>, <4 x double>)` | `none` | — | D | Well |
| `llvm.x86.fma.vfmaddsub.ps` | `<4 x float> (<4 x float>, <4 x float>, <4 x float>)` | `none` | — | D | Well |
| `llvm.x86.fma.vfmaddsub.ps.256` | `<8 x float> (<8 x float>, <8 x float>, <8 x float>)` | `none` | — | D | Well |
| `llvm.x86.sse.rcp.ps` | `<4 x float> (<4 x float>)` | `none` | — | D | Well |
| `llvm.x86.sse.rcp.ss` | `<4 x float> (<4 x float>)` | `none` | — | D, IC | Well |
| `llvm.x86.sse.rsqrt.ps` | `<4 x float> (<4 x float>)` | `none` | — | D | Well |
| `llvm.x86.sse.rsqrt.ss` | `<4 x float> (<4 x float>)` | `none` | — | D, IC | Well |
| `llvm.x86.sse3.addsub.pd` | `<2 x double> (<2 x double>, <2 x double>)` | `none` | — | D, IC | Well |
| `llvm.x86.sse3.addsub.ps` | `<4 x float> (<4 x float>, <4 x float>)` | `none` | — | D, IC | Well |
| `llvm.x86.sse3.hadd.pd` | `<2 x double> (<2 x double>, <2 x double>)` | `none` | — | D | Well |
| `llvm.x86.sse3.hadd.ps` | `<4 x float> (<4 x float>, <4 x float>)` | `none` | — | D | Well |
| `llvm.x86.sse3.hsub.pd` | `<2 x double> (<2 x double>, <2 x double>)` | `none` | — | D | Well |
| `llvm.x86.sse3.hsub.ps` | `<4 x float> (<4 x float>, <4 x float>)` | `none` | — | D | Well |
| `llvm.x86.sse41.dppd` | `<2 x double> (<2 x double>, <2 x double>, i8)` | `none` | 2 | D, commutative | Well |
| `llvm.x86.sse41.dpps` | `<4 x float> (<4 x float>, <4 x float>, i8)` | `none` | 2 | D, commutative | Well |

### Cache, fences, waits and vector-state control

| Intrinsic | LLVM signature | Memory | Immarg | Results and properties | Coverage |
|---|---|---|---|---|---|
| `llvm.x86.avx.vzeroall` | `void ()` | `unknown` | — | side effects, defines YMM0-15 | Well |
| `llvm.x86.avx.vzeroupper` | `void ()` | `unknown` | — | side effects, clobbers above XMM0-15 | Well |
| `llvm.x86.cldemote` | `void (ptr)` | `unknown` | — | — | Well |
| `llvm.x86.clflushopt` | `void (ptr)` | `unknown` | — | — | Well |
| `llvm.x86.clwb` | `void (ptr)` | `unknown` | — | — | Well |
| `llvm.x86.clzero` | `void (ptr)` | `unknown` | — | — | Well |
| `llvm.x86.monitorx` | `void (ptr, i32, i32)` | `unknown` | — | — | Well |
| `llvm.x86.mwaitx` | `void (i32, i32, i32)` | `unknown` | — | — | Well |
| `llvm.x86.prefetchrs` | `void (ptr)` | `unknown` | — | — | Well |
| `llvm.x86.serialize` | `void ()` | `unknown` | — | — | Well |
| `llvm.x86.sse.ldmxcsr` | `void (ptr)` | `unknown` | — | side effects | Well |
| `llvm.x86.sse.sfence` | `void ()` | `unknown` | — | — | Well |
| `llvm.x86.sse.stmxcsr` | `void (ptr)` | `argmem: write` | — | side effects | Well |
| `llvm.x86.sse2.clflush` | `void (ptr)` | `unknown` | — | — | Well |
| `llvm.x86.sse2.lfence` | `void ()` | `unknown` | — | — | Well |
| `llvm.x86.sse2.mfence` | `void ()` | `unknown` | — | — | Well |
| `llvm.x86.sse2.pause` | `void ()` | `unknown` | — | — | Well |
| `llvm.x86.sse3.monitor` | `void (ptr, i32, i32)` | `unknown` | — | — | Well |
| `llvm.x86.sse3.mwait` | `void (i32, i32)` | `unknown` | — | — | Well |
| `llvm.x86.tpause` | `i8 (i32, i32, i32)` | `unknown` | — | defines EFLAGS | Well |
| `llvm.x86.umonitor` | `void (ptr)` | `unknown` | — | — | Well |
| `llvm.x86.umwait` | `i8 (i32, i32, i32)` | `unknown` | — | defines EFLAGS | Well |
| `llvm.x86.wbinvd` | `void ()` | `unknown` | — | — | Well |
| `llvm.x86.wbnoinvd` | `void ()` | `unknown` | — | — | Well |

### AMX tiles

| Intrinsic | LLVM signature | Memory | Immarg | Results and properties | Coverage |
|---|---|---|---|---|---|
| `llvm.x86.cast.tile.to.vector` | `V (x86_amx)` | `none` | — | D, overloaded | Missing |
| `llvm.x86.cast.vector.to.tile` | `x86_amx (V)` | `none` | — | D, overloaded | Missing |
| `llvm.x86.ldtilecfg` | `void (ptr)` | `unknown` | — | — | Missing |
| `llvm.x86.ldtilecfg.internal` | `void (ptr)` | `unknown` | — | — | Missing |
| `llvm.x86.sttilecfg` | `void (ptr)` | `unknown` | — | — | Missing |
| `llvm.x86.tcmmimfp16ps` | `void (i8, i8, i8)` | `unknown` | 0, 1, 2 | — | Missing |
| `llvm.x86.tcmmimfp16ps.internal` | `x86_amx (i16, i16, i16, x86_amx, x86_amx, x86_amx)` | `unknown` | — | — | Missing |
| `llvm.x86.tcmmrlfp16ps` | `void (i8, i8, i8)` | `unknown` | 0, 1, 2 | — | Missing |
| `llvm.x86.tcmmrlfp16ps.internal` | `x86_amx (i16, i16, i16, x86_amx, x86_amx, x86_amx)` | `unknown` | — | — | Missing |
| `llvm.x86.tcvtrowd2ps` | `<16 x float> (i8, i32)` | `unknown` | 0 | — | Missing |
| `llvm.x86.tcvtrowd2ps.internal` | `<16 x float> (i16, i16, x86_amx, i32)` | `unknown` | — | — | Missing |
| `llvm.x86.tcvtrowd2psi` | `<16 x float> (i8, i32)` | `unknown` | 0, 1 | — | Missing |
| `llvm.x86.tcvtrowps2bf16h` | `<32 x bfloat> (i8, i32)` | `unknown` | 0 | — | Missing |
| `llvm.x86.tcvtrowps2bf16h.internal` | `<32 x bfloat> (i16, i16, x86_amx, i32)` | `unknown` | — | — | Missing |
| `llvm.x86.tcvtrowps2bf16hi` | `<32 x bfloat> (i8, i32)` | `unknown` | 0, 1 | — | Missing |
| `llvm.x86.tcvtrowps2bf16l` | `<32 x bfloat> (i8, i32)` | `unknown` | 0 | — | Missing |
| `llvm.x86.tcvtrowps2bf16l.internal` | `<32 x bfloat> (i16, i16, x86_amx, i32)` | `unknown` | — | — | Missing |
| `llvm.x86.tcvtrowps2bf16li` | `<32 x bfloat> (i8, i32)` | `unknown` | 0, 1 | — | Missing |
| `llvm.x86.tcvtrowps2phh` | `<32 x half> (i8, i32)` | `unknown` | 0 | — | Missing |
| `llvm.x86.tcvtrowps2phh.internal` | `<32 x half> (i16, i16, x86_amx, i32)` | `unknown` | — | — | Missing |
| `llvm.x86.tcvtrowps2phhi` | `<32 x half> (i8, i32)` | `unknown` | 0, 1 | — | Missing |
| `llvm.x86.tcvtrowps2phl` | `<32 x half> (i8, i32)` | `unknown` | 0 | — | Missing |
| `llvm.x86.tcvtrowps2phl.internal` | `<32 x half> (i16, i16, x86_amx, i32)` | `unknown` | — | — | Missing |
| `llvm.x86.tcvtrowps2phli` | `<32 x half> (i8, i32)` | `unknown` | 0, 1 | — | Missing |
| `llvm.x86.tdpbf16ps` | `void (i8, i8, i8)` | `unknown` | 0, 1, 2 | — | Missing |
| `llvm.x86.tdpbf16ps.internal` | `x86_amx (i16, i16, i16, x86_amx, x86_amx, x86_amx)` | `unknown` | — | — | Missing |
| `llvm.x86.tdpbf8ps` | `void (i8, i8, i8)` | `unknown` | 0, 1, 2 | — | Missing |
| `llvm.x86.tdpbf8ps.internal` | `x86_amx (i16, i16, i16, x86_amx, x86_amx, x86_amx)` | `unknown` | — | — | Missing |
| `llvm.x86.tdpbhf8ps` | `void (i8, i8, i8)` | `unknown` | 0, 1, 2 | — | Missing |
| `llvm.x86.tdpbhf8ps.internal` | `x86_amx (i16, i16, i16, x86_amx, x86_amx, x86_amx)` | `unknown` | — | — | Missing |
| `llvm.x86.tdpbssd` | `void (i8, i8, i8)` | `unknown` | 0, 1, 2 | — | Missing |
| `llvm.x86.tdpbssd.internal` | `x86_amx (i16, i16, i16, x86_amx, x86_amx, x86_amx)` | `unknown` | — | — | Missing |
| `llvm.x86.tdpbsud` | `void (i8, i8, i8)` | `unknown` | 0, 1, 2 | — | Missing |
| `llvm.x86.tdpbsud.internal` | `x86_amx (i16, i16, i16, x86_amx, x86_amx, x86_amx)` | `unknown` | — | — | Missing |
| `llvm.x86.tdpbusd` | `void (i8, i8, i8)` | `unknown` | 0, 1, 2 | — | Missing |
| `llvm.x86.tdpbusd.internal` | `x86_amx (i16, i16, i16, x86_amx, x86_amx, x86_amx)` | `unknown` | — | — | Missing |
| `llvm.x86.tdpbuud` | `void (i8, i8, i8)` | `unknown` | 0, 1, 2 | — | Missing |
| `llvm.x86.tdpbuud.internal` | `x86_amx (i16, i16, i16, x86_amx, x86_amx, x86_amx)` | `unknown` | — | — | Missing |
| `llvm.x86.tdpfp16ps` | `void (i8, i8, i8)` | `unknown` | 0, 1, 2 | — | Missing |
| `llvm.x86.tdpfp16ps.internal` | `x86_amx (i16, i16, i16, x86_amx, x86_amx, x86_amx)` | `unknown` | — | — | Missing |
| `llvm.x86.tdphbf8ps` | `void (i8, i8, i8)` | `unknown` | 0, 1, 2 | — | Missing |
| `llvm.x86.tdphbf8ps.internal` | `x86_amx (i16, i16, i16, x86_amx, x86_amx, x86_amx)` | `unknown` | — | — | Missing |
| `llvm.x86.tdphf8ps` | `void (i8, i8, i8)` | `unknown` | 0, 1, 2 | — | Missing |
| `llvm.x86.tdphf8ps.internal` | `x86_amx (i16, i16, i16, x86_amx, x86_amx, x86_amx)` | `unknown` | — | — | Missing |
| `llvm.x86.tileloadd64` | `void (i8, ptr, i64)` | `unknown` | 0 | — | Missing |
| `llvm.x86.tileloadd64.internal` | `x86_amx (i16, i16, ptr, i64)` | `unknown` | — | — | Missing |
| `llvm.x86.tileloaddrs64` | `void (i8, ptr, i64)` | `unknown` | 0 | — | Missing |
| `llvm.x86.tileloaddrs64.internal` | `x86_amx (i16, i16, ptr, i64)` | `unknown` | — | — | Missing |
| `llvm.x86.tileloaddrst164` | `void (i8, ptr, i64)` | `unknown` | 0 | — | Missing |
| `llvm.x86.tileloaddrst164.internal` | `x86_amx (i16, i16, ptr, i64)` | `unknown` | — | — | Missing |
| `llvm.x86.tileloaddt164` | `void (i8, ptr, i64)` | `unknown` | 0 | — | Missing |
| `llvm.x86.tileloaddt164.internal` | `x86_amx (i16, i16, ptr, i64)` | `unknown` | — | — | Missing |
| `llvm.x86.tilemovrow` | `<16 x i32> (i8, i32)` | `unknown` | 0 | — | Missing |
| `llvm.x86.tilemovrow.internal` | `<16 x i32> (i16, i16, x86_amx, i32)` | `unknown` | — | — | Missing |
| `llvm.x86.tilemovrowi` | `<16 x i32> (i8, i32)` | `unknown` | 0, 1 | — | Missing |
| `llvm.x86.tilerelease` | `void ()` | `unknown` | — | — | Missing |
| `llvm.x86.tilestored64` | `void (i8, ptr, i64)` | `unknown` | 0 | — | Missing |
| `llvm.x86.tilestored64.internal` | `void (i16, i16, ptr, i64, x86_amx)` | `unknown` | — | — | Missing |
| `llvm.x86.tilezero` | `void (i8)` | `unknown` | 0 | — | Missing |
| `llvm.x86.tilezero.internal` | `x86_amx (i16, i16)` | `unknown` | — | — | Missing |

### MMX legacy register state

| Intrinsic | LLVM signature | Memory | Immarg | Results and properties | Coverage |
|---|---|---|---|---|---|
| `llvm.x86.mmx.emms` | `void ()` | `unknown` | — | — | Missing |
| `llvm.x86.mmx.maskmovq` | `void (<1 x i64>, <1 x i64>, ptr)` | `unknown` | — | MMX carrier | Missing |
| `llvm.x86.mmx.movnt.dq` | `void (ptr, <1 x i64>)` | `unknown` | — | MMX carrier | Missing |
| `llvm.x86.mmx.packssdw` | `<1 x i64> (<1 x i64>, <1 x i64>)` | `none` | — | D, MMX carrier | Missing |
| `llvm.x86.mmx.packsswb` | `<1 x i64> (<1 x i64>, <1 x i64>)` | `none` | — | D, MMX carrier | Missing |
| `llvm.x86.mmx.packuswb` | `<1 x i64> (<1 x i64>, <1 x i64>)` | `none` | — | D, MMX carrier | Missing |
| `llvm.x86.mmx.padd.b` | `<1 x i64> (<1 x i64>, <1 x i64>)` | `none` | — | D, commutative, MMX carrier | Missing |
| `llvm.x86.mmx.padd.d` | `<1 x i64> (<1 x i64>, <1 x i64>)` | `none` | — | D, commutative, MMX carrier | Missing |
| `llvm.x86.mmx.padd.q` | `<1 x i64> (<1 x i64>, <1 x i64>)` | `none` | — | D, commutative, MMX carrier | Missing |
| `llvm.x86.mmx.padd.w` | `<1 x i64> (<1 x i64>, <1 x i64>)` | `none` | — | D, commutative, MMX carrier | Missing |
| `llvm.x86.mmx.padds.b` | `<1 x i64> (<1 x i64>, <1 x i64>)` | `none` | — | D, commutative, MMX carrier | Missing |
| `llvm.x86.mmx.padds.w` | `<1 x i64> (<1 x i64>, <1 x i64>)` | `none` | — | D, commutative, MMX carrier | Missing |
| `llvm.x86.mmx.paddus.b` | `<1 x i64> (<1 x i64>, <1 x i64>)` | `none` | — | D, commutative, MMX carrier | Missing |
| `llvm.x86.mmx.paddus.w` | `<1 x i64> (<1 x i64>, <1 x i64>)` | `none` | — | D, commutative, MMX carrier | Missing |
| `llvm.x86.mmx.palignr.b` | `<1 x i64> (<1 x i64>, <1 x i64>, i8)` | `none` | 2 | D, MMX carrier | Missing |
| `llvm.x86.mmx.pand` | `<1 x i64> (<1 x i64>, <1 x i64>)` | `none` | — | D, commutative, MMX carrier | Missing |
| `llvm.x86.mmx.pandn` | `<1 x i64> (<1 x i64>, <1 x i64>)` | `none` | — | D, MMX carrier | Missing |
| `llvm.x86.mmx.pavg.b` | `<1 x i64> (<1 x i64>, <1 x i64>)` | `none` | — | D, commutative, MMX carrier | Missing |
| `llvm.x86.mmx.pavg.w` | `<1 x i64> (<1 x i64>, <1 x i64>)` | `none` | — | D, commutative, MMX carrier | Missing |
| `llvm.x86.mmx.pcmpeq.b` | `<1 x i64> (<1 x i64>, <1 x i64>)` | `none` | — | D, commutative, MMX carrier | Missing |
| `llvm.x86.mmx.pcmpeq.d` | `<1 x i64> (<1 x i64>, <1 x i64>)` | `none` | — | D, commutative, MMX carrier | Missing |
| `llvm.x86.mmx.pcmpeq.w` | `<1 x i64> (<1 x i64>, <1 x i64>)` | `none` | — | D, commutative, MMX carrier | Missing |
| `llvm.x86.mmx.pcmpgt.b` | `<1 x i64> (<1 x i64>, <1 x i64>)` | `none` | — | D, MMX carrier | Missing |
| `llvm.x86.mmx.pcmpgt.d` | `<1 x i64> (<1 x i64>, <1 x i64>)` | `none` | — | D, MMX carrier | Missing |
| `llvm.x86.mmx.pcmpgt.w` | `<1 x i64> (<1 x i64>, <1 x i64>)` | `none` | — | D, MMX carrier | Missing |
| `llvm.x86.mmx.pextr.w` | `i32 (<1 x i64>, i32)` | `none` | 1 | D, MMX carrier | Missing |
| `llvm.x86.mmx.pinsr.w` | `<1 x i64> (<1 x i64>, i32, i32)` | `none` | 2 | D, MMX carrier | Missing |
| `llvm.x86.mmx.pmadd.wd` | `<1 x i64> (<1 x i64>, <1 x i64>)` | `none` | — | D, commutative, MMX carrier | Missing |
| `llvm.x86.mmx.pmaxs.w` | `<1 x i64> (<1 x i64>, <1 x i64>)` | `none` | — | D, commutative, MMX carrier | Missing |
| `llvm.x86.mmx.pmaxu.b` | `<1 x i64> (<1 x i64>, <1 x i64>)` | `none` | — | D, commutative, MMX carrier | Missing |
| `llvm.x86.mmx.pmins.w` | `<1 x i64> (<1 x i64>, <1 x i64>)` | `none` | — | D, commutative, MMX carrier | Missing |
| `llvm.x86.mmx.pminu.b` | `<1 x i64> (<1 x i64>, <1 x i64>)` | `none` | — | D, commutative, MMX carrier | Missing |
| `llvm.x86.mmx.pmovmskb` | `i32 (<1 x i64>)` | `none` | — | D, IC, MMX carrier | Missing |
| `llvm.x86.mmx.pmulh.w` | `<1 x i64> (<1 x i64>, <1 x i64>)` | `none` | — | D, commutative, MMX carrier | Missing |
| `llvm.x86.mmx.pmulhu.w` | `<1 x i64> (<1 x i64>, <1 x i64>)` | `none` | — | D, commutative, MMX carrier | Missing |
| `llvm.x86.mmx.pmull.w` | `<1 x i64> (<1 x i64>, <1 x i64>)` | `none` | — | D, commutative, MMX carrier | Missing |
| `llvm.x86.mmx.pmulu.dq` | `<1 x i64> (<1 x i64>, <1 x i64>)` | `none` | — | D, commutative, MMX carrier | Missing |
| `llvm.x86.mmx.por` | `<1 x i64> (<1 x i64>, <1 x i64>)` | `none` | — | D, commutative, MMX carrier | Missing |
| `llvm.x86.mmx.psad.bw` | `<1 x i64> (<1 x i64>, <1 x i64>)` | `none` | — | D, commutative, MMX carrier | Missing |
| `llvm.x86.mmx.psll.d` | `<1 x i64> (<1 x i64>, <1 x i64>)` | `none` | — | D, MMX carrier | Missing |
| `llvm.x86.mmx.psll.q` | `<1 x i64> (<1 x i64>, <1 x i64>)` | `none` | — | D, MMX carrier | Missing |
| `llvm.x86.mmx.psll.w` | `<1 x i64> (<1 x i64>, <1 x i64>)` | `none` | — | D, MMX carrier | Missing |
| `llvm.x86.mmx.pslli.d` | `<1 x i64> (<1 x i64>, i32)` | `none` | — | D, MMX carrier | Missing |
| `llvm.x86.mmx.pslli.q` | `<1 x i64> (<1 x i64>, i32)` | `none` | — | D, MMX carrier | Missing |
| `llvm.x86.mmx.pslli.w` | `<1 x i64> (<1 x i64>, i32)` | `none` | — | D, MMX carrier | Missing |
| `llvm.x86.mmx.psra.d` | `<1 x i64> (<1 x i64>, <1 x i64>)` | `none` | — | D, MMX carrier | Missing |
| `llvm.x86.mmx.psra.w` | `<1 x i64> (<1 x i64>, <1 x i64>)` | `none` | — | D, MMX carrier | Missing |
| `llvm.x86.mmx.psrai.d` | `<1 x i64> (<1 x i64>, i32)` | `none` | — | D, MMX carrier | Missing |
| `llvm.x86.mmx.psrai.w` | `<1 x i64> (<1 x i64>, i32)` | `none` | — | D, MMX carrier | Missing |
| `llvm.x86.mmx.psrl.d` | `<1 x i64> (<1 x i64>, <1 x i64>)` | `none` | — | D, MMX carrier | Missing |
| `llvm.x86.mmx.psrl.q` | `<1 x i64> (<1 x i64>, <1 x i64>)` | `none` | — | D, MMX carrier | Missing |
| `llvm.x86.mmx.psrl.w` | `<1 x i64> (<1 x i64>, <1 x i64>)` | `none` | — | D, MMX carrier | Missing |
| `llvm.x86.mmx.psrli.d` | `<1 x i64> (<1 x i64>, i32)` | `none` | — | D, MMX carrier | Missing |
| `llvm.x86.mmx.psrli.q` | `<1 x i64> (<1 x i64>, i32)` | `none` | — | D, MMX carrier | Missing |
| `llvm.x86.mmx.psrli.w` | `<1 x i64> (<1 x i64>, i32)` | `none` | — | D, MMX carrier | Missing |
| `llvm.x86.mmx.psub.b` | `<1 x i64> (<1 x i64>, <1 x i64>)` | `none` | — | D, MMX carrier | Missing |
| `llvm.x86.mmx.psub.d` | `<1 x i64> (<1 x i64>, <1 x i64>)` | `none` | — | D, MMX carrier | Missing |
| `llvm.x86.mmx.psub.q` | `<1 x i64> (<1 x i64>, <1 x i64>)` | `none` | — | D, MMX carrier | Missing |
| `llvm.x86.mmx.psub.w` | `<1 x i64> (<1 x i64>, <1 x i64>)` | `none` | — | D, MMX carrier | Missing |
| `llvm.x86.mmx.psubs.b` | `<1 x i64> (<1 x i64>, <1 x i64>)` | `none` | — | D, MMX carrier | Missing |
| `llvm.x86.mmx.psubs.w` | `<1 x i64> (<1 x i64>, <1 x i64>)` | `none` | — | D, MMX carrier | Missing |
| `llvm.x86.mmx.psubus.b` | `<1 x i64> (<1 x i64>, <1 x i64>)` | `none` | — | D, MMX carrier | Missing |
| `llvm.x86.mmx.psubus.w` | `<1 x i64> (<1 x i64>, <1 x i64>)` | `none` | — | D, MMX carrier | Missing |
| `llvm.x86.mmx.punpckhbw` | `<1 x i64> (<1 x i64>, <1 x i64>)` | `none` | — | D, MMX carrier | Missing |
| `llvm.x86.mmx.punpckhdq` | `<1 x i64> (<1 x i64>, <1 x i64>)` | `none` | — | D, MMX carrier | Missing |
| `llvm.x86.mmx.punpckhwd` | `<1 x i64> (<1 x i64>, <1 x i64>)` | `none` | — | D, MMX carrier | Missing |
| `llvm.x86.mmx.punpcklbw` | `<1 x i64> (<1 x i64>, <1 x i64>)` | `none` | — | D, MMX carrier | Missing |
| `llvm.x86.mmx.punpckldq` | `<1 x i64> (<1 x i64>, <1 x i64>)` | `none` | — | D, MMX carrier | Missing |
| `llvm.x86.mmx.punpcklwd` | `<1 x i64> (<1 x i64>, <1 x i64>)` | `none` | — | D, MMX carrier | Missing |
| `llvm.x86.mmx.pxor` | `<1 x i64> (<1 x i64>, <1 x i64>)` | `none` | — | D, commutative, MMX carrier | Missing |
| `llvm.x86.sse.cvtpd2pi` | `<1 x i64> (<2 x double>)` | `none` | — | D, MMX carrier | Missing |
| `llvm.x86.sse.cvtpi2pd` | `<2 x double> (<1 x i64>)` | `none` | — | D, MMX carrier | Missing |
| `llvm.x86.sse.cvtpi2ps` | `<4 x float> (<4 x float>, <1 x i64>)` | `none` | — | D, MMX carrier | Missing |
| `llvm.x86.sse.cvtps2pi` | `<1 x i64> (<4 x float>)` | `none` | — | D, MMX carrier | Missing |
| `llvm.x86.sse.cvttpd2pi` | `<1 x i64> (<2 x double>)` | `none` | — | D, MMX carrier | Missing |
| `llvm.x86.sse.cvttps2pi` | `<1 x i64> (<4 x float>)` | `none` | — | D, MMX carrier | Missing |
| `llvm.x86.sse.pshuf.w` | `<1 x i64> (<1 x i64>, i8)` | `none` | 1 | D, MMX carrier | Missing |
| `llvm.x86.ssse3.pabs.b` | `<1 x i64> (<1 x i64>)` | `none` | — | D, MMX carrier | Missing |
| `llvm.x86.ssse3.pabs.d` | `<1 x i64> (<1 x i64>)` | `none` | — | D, MMX carrier | Missing |
| `llvm.x86.ssse3.pabs.w` | `<1 x i64> (<1 x i64>)` | `none` | — | D, MMX carrier | Missing |
| `llvm.x86.ssse3.phadd.d` | `<1 x i64> (<1 x i64>, <1 x i64>)` | `none` | — | D, MMX carrier | Missing |
| `llvm.x86.ssse3.phadd.sw` | `<1 x i64> (<1 x i64>, <1 x i64>)` | `none` | — | D, MMX carrier | Missing |
| `llvm.x86.ssse3.phadd.w` | `<1 x i64> (<1 x i64>, <1 x i64>)` | `none` | — | D, MMX carrier | Missing |
| `llvm.x86.ssse3.phsub.d` | `<1 x i64> (<1 x i64>, <1 x i64>)` | `none` | — | D, MMX carrier | Missing |
| `llvm.x86.ssse3.phsub.sw` | `<1 x i64> (<1 x i64>, <1 x i64>)` | `none` | — | D, MMX carrier | Missing |
| `llvm.x86.ssse3.phsub.w` | `<1 x i64> (<1 x i64>, <1 x i64>)` | `none` | — | D, MMX carrier | Missing |
| `llvm.x86.ssse3.pmadd.ub.sw` | `<1 x i64> (<1 x i64>, <1 x i64>)` | `none` | — | D, MMX carrier | Missing |
| `llvm.x86.ssse3.pmul.hr.sw` | `<1 x i64> (<1 x i64>, <1 x i64>)` | `none` | — | D, commutative, MMX carrier | Missing |
| `llvm.x86.ssse3.pshuf.b` | `<1 x i64> (<1 x i64>, <1 x i64>)` | `none` | — | D, MMX carrier | Missing |
| `llvm.x86.ssse3.psign.b` | `<1 x i64> (<1 x i64>, <1 x i64>)` | `none` | — | D, MMX carrier | Missing |
| `llvm.x86.ssse3.psign.d` | `<1 x i64> (<1 x i64>, <1 x i64>)` | `none` | — | D, MMX carrier | Missing |
| `llvm.x86.ssse3.psign.w` | `<1 x i64> (<1 x i64>, <1 x i64>)` | `none` | — | D, MMX carrier | Missing |

### XOP and SSE4a legacy extensions

| Intrinsic | LLVM signature | Memory | Immarg | Results and properties | Coverage |
|---|---|---|---|---|---|
| `llvm.x86.sse4a.extrq` | `<2 x i64> (<2 x i64>, <16 x i8>)` | `none` | — | D, IC | Missing |
| `llvm.x86.sse4a.extrqi` | `<2 x i64> (<2 x i64>, i8, i8)` | `none` | 1, 2 | D, IC | Missing |
| `llvm.x86.sse4a.insertq` | `<2 x i64> (<2 x i64>, <2 x i64>)` | `none` | — | D, IC | Missing |
| `llvm.x86.sse4a.insertqi` | `<2 x i64> (<2 x i64>, <2 x i64>, i8, i8)` | `none` | 2, 3 | D, IC | Missing |
| `llvm.x86.xop.vfrcz.pd` | `<2 x double> (<2 x double>)` | `none` | — | D | Missing |
| `llvm.x86.xop.vfrcz.pd.256` | `<4 x double> (<4 x double>)` | `none` | — | D | Missing |
| `llvm.x86.xop.vfrcz.ps` | `<4 x float> (<4 x float>)` | `none` | — | D | Missing |
| `llvm.x86.xop.vfrcz.ps.256` | `<8 x float> (<8 x float>)` | `none` | — | D | Missing |
| `llvm.x86.xop.vfrcz.sd` | `<2 x double> (<2 x double>)` | `none` | — | D, IC | Missing |
| `llvm.x86.xop.vfrcz.ss` | `<4 x float> (<4 x float>)` | `none` | — | D, IC | Missing |
| `llvm.x86.xop.vpermil2pd` | `<2 x double> (<2 x double>, <2 x double>, <2 x i64>, i8)` | `none` | 3 | D | Missing |
| `llvm.x86.xop.vpermil2pd.256` | `<4 x double> (<4 x double>, <4 x double>, <4 x i64>, i8)` | `none` | 3 | D | Missing |
| `llvm.x86.xop.vpermil2ps` | `<4 x float> (<4 x float>, <4 x float>, <4 x i32>, i8)` | `none` | 3 | D | Missing |
| `llvm.x86.xop.vpermil2ps.256` | `<8 x float> (<8 x float>, <8 x float>, <8 x i32>, i8)` | `none` | 3 | D | Missing |
| `llvm.x86.xop.vphaddbd` | `<4 x i32> (<16 x i8>)` | `none` | — | D | Missing |
| `llvm.x86.xop.vphaddbq` | `<2 x i64> (<16 x i8>)` | `none` | — | D | Missing |
| `llvm.x86.xop.vphaddbw` | `<8 x i16> (<16 x i8>)` | `none` | — | D | Missing |
| `llvm.x86.xop.vphadddq` | `<2 x i64> (<4 x i32>)` | `none` | — | D | Missing |
| `llvm.x86.xop.vphaddubd` | `<4 x i32> (<16 x i8>)` | `none` | — | D | Missing |
| `llvm.x86.xop.vphaddubq` | `<2 x i64> (<16 x i8>)` | `none` | — | D | Missing |
| `llvm.x86.xop.vphaddubw` | `<8 x i16> (<16 x i8>)` | `none` | — | D | Missing |
| `llvm.x86.xop.vphaddudq` | `<2 x i64> (<4 x i32>)` | `none` | — | D | Missing |
| `llvm.x86.xop.vphadduwd` | `<4 x i32> (<8 x i16>)` | `none` | — | D | Missing |
| `llvm.x86.xop.vphadduwq` | `<2 x i64> (<8 x i16>)` | `none` | — | D | Missing |
| `llvm.x86.xop.vphaddwd` | `<4 x i32> (<8 x i16>)` | `none` | — | D | Missing |
| `llvm.x86.xop.vphaddwq` | `<2 x i64> (<8 x i16>)` | `none` | — | D | Missing |
| `llvm.x86.xop.vphsubbw` | `<8 x i16> (<16 x i8>)` | `none` | — | D | Missing |
| `llvm.x86.xop.vphsubdq` | `<2 x i64> (<4 x i32>)` | `none` | — | D | Missing |
| `llvm.x86.xop.vphsubwd` | `<4 x i32> (<8 x i16>)` | `none` | — | D | Missing |
| `llvm.x86.xop.vpmacsdd` | `<4 x i32> (<4 x i32>, <4 x i32>, <4 x i32>)` | `none` | — | D, commutative | Missing |
| `llvm.x86.xop.vpmacsdqh` | `<2 x i64> (<4 x i32>, <4 x i32>, <2 x i64>)` | `none` | — | D, commutative | Missing |
| `llvm.x86.xop.vpmacsdql` | `<2 x i64> (<4 x i32>, <4 x i32>, <2 x i64>)` | `none` | — | D, commutative | Missing |
| `llvm.x86.xop.vpmacssdd` | `<4 x i32> (<4 x i32>, <4 x i32>, <4 x i32>)` | `none` | — | D, commutative | Missing |
| `llvm.x86.xop.vpmacssdqh` | `<2 x i64> (<4 x i32>, <4 x i32>, <2 x i64>)` | `none` | — | D, commutative | Missing |
| `llvm.x86.xop.vpmacssdql` | `<2 x i64> (<4 x i32>, <4 x i32>, <2 x i64>)` | `none` | — | D, commutative | Missing |
| `llvm.x86.xop.vpmacsswd` | `<4 x i32> (<8 x i16>, <8 x i16>, <4 x i32>)` | `none` | — | D, commutative | Missing |
| `llvm.x86.xop.vpmacssww` | `<8 x i16> (<8 x i16>, <8 x i16>, <8 x i16>)` | `none` | — | D, commutative | Missing |
| `llvm.x86.xop.vpmacswd` | `<4 x i32> (<8 x i16>, <8 x i16>, <4 x i32>)` | `none` | — | D, commutative | Missing |
| `llvm.x86.xop.vpmacsww` | `<8 x i16> (<8 x i16>, <8 x i16>, <8 x i16>)` | `none` | — | D, commutative | Missing |
| `llvm.x86.xop.vpmadcsswd` | `<4 x i32> (<8 x i16>, <8 x i16>, <4 x i32>)` | `none` | — | D, commutative | Missing |
| `llvm.x86.xop.vpmadcswd` | `<4 x i32> (<8 x i16>, <8 x i16>, <4 x i32>)` | `none` | — | D, commutative | Missing |
| `llvm.x86.xop.vpperm` | `<16 x i8> (<16 x i8>, <16 x i8>, <16 x i8>)` | `none` | — | D | Missing |
| `llvm.x86.xop.vpshab` | `<16 x i8> (<16 x i8>, <16 x i8>)` | `none` | — | D | Missing |
| `llvm.x86.xop.vpshad` | `<4 x i32> (<4 x i32>, <4 x i32>)` | `none` | — | D | Missing |
| `llvm.x86.xop.vpshaq` | `<2 x i64> (<2 x i64>, <2 x i64>)` | `none` | — | D | Missing |
| `llvm.x86.xop.vpshaw` | `<8 x i16> (<8 x i16>, <8 x i16>)` | `none` | — | D | Missing |
| `llvm.x86.xop.vpshlb` | `<16 x i8> (<16 x i8>, <16 x i8>)` | `none` | — | D | Missing |
| `llvm.x86.xop.vpshld` | `<4 x i32> (<4 x i32>, <4 x i32>)` | `none` | — | D | Missing |
| `llvm.x86.xop.vpshlq` | `<2 x i64> (<2 x i64>, <2 x i64>)` | `none` | — | D | Missing |
| `llvm.x86.xop.vpshlw` | `<8 x i16> (<8 x i16>, <8 x i16>)` | `none` | — | D | Missing |

### System state, transactions and platform operations

| Intrinsic | LLVM signature | Memory | Immarg | Results and properties | Coverage |
|---|---|---|---|---|---|
| `llvm.x86.clrssbsy` | `void (ptr)` | `unknown` | — | — | Well |
| `llvm.x86.clui` | `void ()` | `unknown` | — | — | Well |
| `llvm.x86.enqcmd` | `i8 (ptr, ptr)` | `unknown` | — | defines EFLAGS | Well |
| `llvm.x86.enqcmds` | `i8 (ptr, ptr)` | `unknown` | — | defines EFLAGS | Well |
| `llvm.x86.fxrstor` | `void (ptr)` | `unknown` | — | — | Well |
| `llvm.x86.fxrstor64` | `void (ptr)` | `unknown` | — | — | Well |
| `llvm.x86.fxsave` | `void (ptr)` | `unknown` | — | — | Well |
| `llvm.x86.fxsave64` | `void (ptr)` | `unknown` | — | — | Well |
| `llvm.x86.incsspd` | `void (i32)` | `unknown` | — | — | Well |
| `llvm.x86.incsspq` | `void (i64)` | `unknown` | — | — | Well |
| `llvm.x86.int` | `void (i8)` | `unknown` | 0 | — | Well |
| `llvm.x86.invpcid` | `void (i32, ptr)` | `unknown` | — | — | Well |
| `llvm.x86.llwpcb` | `void (ptr)` | `unknown` | — | — | Missing |
| `llvm.x86.lwpins32` | `i8 (i32, i32, i32)` | `unknown` | 2 | defines EFLAGS | Missing |
| `llvm.x86.lwpins64` | `i8 (i64, i32, i32)` | `unknown` | 2 | defines EFLAGS | Missing |
| `llvm.x86.lwpval32` | `void (i32, i32, i32)` | `unknown` | 2 | — | Missing |
| `llvm.x86.lwpval64` | `void (i64, i32, i32)` | `unknown` | 2 | — | Missing |
| `llvm.x86.ptwrite32` | `void (i32)` | `unknown` | — | — | Incomplete |
| `llvm.x86.ptwrite64` | `void (i64)` | `unknown` | — | — | Incomplete |
| `llvm.x86.rdfsbase.32` | `i32 ()` | `unknown` | — | — | Well |
| `llvm.x86.rdfsbase.64` | `i64 ()` | `unknown` | — | — | Well |
| `llvm.x86.rdgsbase.32` | `i32 ()` | `unknown` | — | — | Well |
| `llvm.x86.rdgsbase.64` | `i64 ()` | `unknown` | — | — | Well |
| `llvm.x86.rdpkru` | `i32 ()` | `unknown` | — | — | Well |
| `llvm.x86.rdsspd` | `i32 (i32)` | `unknown` | — | — | Well |
| `llvm.x86.rdsspq` | `i64 (i64)` | `unknown` | — | — | Well |
| `llvm.x86.rstorssp` | `void (ptr)` | `unknown` | — | — | Well |
| `llvm.x86.saveprevssp` | `void ()` | `unknown` | — | — | Well |
| `llvm.x86.seh.ehguard` | `void (ptr)` | `unknown` | — | — | Missing |
| `llvm.x86.seh.ehregnode` | `void (ptr)` | `unknown` | — | — | Missing |
| `llvm.x86.seh.lsda` | `ptr (ptr)` | `none` | — | — | Missing |
| `llvm.x86.senduipi` | `void (i64)` | `unknown` | — | — | Well |
| `llvm.x86.setssbsy` | `void ()` | `unknown` | — | — | Well |
| `llvm.x86.slwpcb` | `ptr ()` | `unknown` | — | — | Missing |
| `llvm.x86.stui` | `void ()` | `unknown` | — | — | Well |
| `llvm.x86.urdmsr` | `i64 (i64)` | `inaccessiblemem: readwrite` | — | — | Incomplete |
| `llvm.x86.uwrmsr` | `void (i64, i64)` | `inaccessiblemem: readwrite` | — | — | Incomplete |
| `llvm.x86.wrfsbase.32` | `void (i32)` | `unknown` | — | — | Well |
| `llvm.x86.wrfsbase.64` | `void (i64)` | `unknown` | — | — | Well |
| `llvm.x86.wrgsbase.32` | `void (i32)` | `unknown` | — | — | Well |
| `llvm.x86.wrgsbase.64` | `void (i64)` | `unknown` | — | — | Well |
| `llvm.x86.wrpkru` | `void (i32)` | `unknown` | — | — | Well |
| `llvm.x86.wrssd` | `void (i32, ptr)` | `unknown` | — | — | Well |
| `llvm.x86.wrssq` | `void (i64, ptr)` | `unknown` | — | — | Well |
| `llvm.x86.wrussd` | `void (i32, ptr)` | `unknown` | — | — | Well |
| `llvm.x86.wrussq` | `void (i64, ptr)` | `unknown` | — | — | Well |
| `llvm.x86.xabort` | `void (i8)` | `unknown` | 0 | — | Well |
| `llvm.x86.xbegin` | `i32 ()` | `unknown` | — | — | Well |
| `llvm.x86.xend` | `void ()` | `unknown` | — | — | Well |
| `llvm.x86.xgetbv` | `i64 (i32)` | `unknown` | — | — | Well |
| `llvm.x86.xresldtrk` | `void ()` | `unknown` | — | — | Well |
| `llvm.x86.xrstor` | `void (ptr, i32, i32)` | `unknown` | — | — | Well |
| `llvm.x86.xrstor64` | `void (ptr, i32, i32)` | `unknown` | — | — | Well |
| `llvm.x86.xrstors` | `void (ptr, i32, i32)` | `unknown` | — | — | Well |
| `llvm.x86.xrstors64` | `void (ptr, i32, i32)` | `unknown` | — | — | Well |
| `llvm.x86.xsave` | `void (ptr, i32, i32)` | `unknown` | — | — | Well |
| `llvm.x86.xsave64` | `void (ptr, i32, i32)` | `unknown` | — | — | Well |
| `llvm.x86.xsavec` | `void (ptr, i32, i32)` | `unknown` | — | — | Well |
| `llvm.x86.xsavec64` | `void (ptr, i32, i32)` | `unknown` | — | — | Well |
| `llvm.x86.xsaveopt` | `void (ptr, i32, i32)` | `unknown` | — | — | Well |
| `llvm.x86.xsaveopt64` | `void (ptr, i32, i32)` | `unknown` | — | — | Well |
| `llvm.x86.xsaves` | `void (ptr, i32, i32)` | `unknown` | — | — | Well |
| `llvm.x86.xsaves64` | `void (ptr, i32, i32)` | `unknown` | — | — | Well |
| `llvm.x86.xsetbv` | `void (i32, i32, i32)` | `unknown` | — | — | Well |
| `llvm.x86.xsusldtrk` | `void ()` | `unknown` | — | — | Well |
