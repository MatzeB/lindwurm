# Intrinsic expansion before instruction selection

Helpers construct ordinary generic MIR before legalization and ABI planning.
`x86/isel/lower_generic.py` chooses the target expansions and iterates to a fixed
point. Replacements belong to the input function's real blocks, with explicit
state dependencies. See `isel.md` for the phase contract.

## Implemented

| Helper | x86 use |
|---|---|
| `expand_minmax()` | Scalar signed/unsigned min/max, `i1` through `i64`; scalar legalization handles widths before comparison/select selection. |
| `expand_integer_intrinsic()` | Scalar `llvm.ctpop` without POPCNT, and with it at the odd widths, which count at the next byte width; and the four saturating additions and subtractions at any width up to 64 bits: wrap, then select the bound on overflow, as LLVM's `expandAddSubSat()`. |
| `expand_is_fpclass()` | Scalar `llvm.is.fpclass` of every format but `x86_fp80`, which has `expand_is_fpclass_f80()`: integer tests of the bit pattern, as LLVM's `expandIS_FPCLASS()`. |
| `expand_infinity_compare()` | `fcmp oeq`/`une`/`ueq`/`one` of `fabs(x)` with +infinity, `float` or `double` (C's `isinf()`, `isfinite()`): an integer comparison of x's bits without the sign with infinity's, as LLVM's SimplifySetCC() makes it an IS_FPCLASS test. It spares the floating-point comparison its parity test and `fabs` its constant; a branch on it alone is a `cmp`, which the branch split can separate from other parts. x86 matches its `I_FloatAbs` as the `fabs`. |
| `expand_float_minmax()` | Scalar `float`/`double` `llvm.maxnum`/`minnum`, `llvm.maximum`/`minimum` and `llvm.maximumnum`/`minimumnum` through `float_minmax()`: compares and selects as LLVM's `expandFMINNUM_FMAXNUM()` and `expandFMINIMUM_FMAXIMUM()`, the AND or OR of the bits of equal operands ordering the zeros, which x86 keeps in XMM registers as ANDPS or ORPS (`_float_logic()` of x86/isel/lower_generic.py). `isel/atomic_expand.py` uses it for the floating-point `atomicrmw` minimums and maximums, isel/vector_intrinsics.py for vectors of them and their reductions, which stay whole. The call's fast-math flags and what `fp_class()` knows of the operands drop the steps for NaNs and for the order of the zeros: with `nnan` and `nsz`, or a constant that is neither NaN nor zero, one compare and select remain, which selection makes MAXPS or MINPD (`minmax_operands()` of x86/isel/fp_minmax.py), as LLVM's X86 lowering of FMAXNUM with `nnan`. Without `nnan`, a NaN gives what it gives without the flags. |
| `expand_saturating_conversion()` | Scalar `llvm.fptosi.sat`/`fptoui.sat` up to 128 bits: a conversion, and selects of the bounds and of zero for NaN. |
| `expand_byte_funnel_shift()` | `llvm.fshl.i8`/`fshr.i8` of two values, which have no instruction. |
| `expand_three_way_compare()` | Scalar `llvm.scmp`/`llvm.ucmp`: `zext(a > b) - zext(a < b)` in the result type, as LLVM's `expandCMP()`. The unsigned form selects to `seta; sbb $0`. |
| `expand_shift_saturating()` | Scalar `llvm.ushl.sat`/`llvm.sshl.sat`: the shift, and the bound where shifting back does not give the first operand, as LLVM's `expandShlSat()`; wider integers go on to wide integer lowering. `R_EXPAND_SHIFT_SATURATING` on x86; AArch64 takes it in `lower_aarch64_intrinsics`. |
| `expand_abs_difference()` | `abs(sub nsw a, b)` before width legalization; ordinary SUB/CMOV matching and MIR CSE handle the expanded differences. |
| `expand_fmuladd()` | Separate multiply/add when FMA is disabled. The existing FMA feature gate keeps native fused selection. |
| `expand_memory_intrinsic()` | Nonvolatile memcpy/memmove/memset calls with explicit C ABI integer types. ABI planning sees the replacement call; its explicit state retains the original position. |

The pure helpers live in `isel/expand.py`, library-call construction in
`isel/libcalls.py`. Expanding min/max freezes reused nonconstant inputs; otherwise
an undefined input could differ between the comparison and selected value.
Unmatched patterns allocate no replacement. Replaced operations are erased with
normal SSA helpers; selection needs no scratch blocks or cleanup protocol.
Constant-expression children are also exposed before legalization. Libm and
unwind resume become ordinary calls in `x86/isel/lower_generic.py`.

## Candidate scan

This is a first screening against our current scalar x86 selector, not a promise
that every algebraic expansion will produce the best instruction sequence.
Candidates should keep a dedicated target path whenever it offers different or
better machine instructions.

| Family | Assessment for this backend |
|---|---|
| `expect`, `expect.with.probability` | Good next helpers: forward the value; retain hints for branch layout when we have a consumer. |
| `assume` | Drop at codegen after analyses consume it; requires deliberate handling of operand bundles. |
| `is.constant` | Fold known manifest constants; distinguish relocatable symbol addresses. |
| `ptrmask` | Promising for x86's integral, full-width pointers; a generic helper must account for pointer index width and provenance. |
| Unsigned saturating add/sub | Plausible arithmetic/comparison/select expressions, but first check whether flag reuse matches direct carry/borrow-based selection. |
| Signed saturation, `*.with.overflow` | Scalar: x86 selects the arithmetic and `seto`/`setb`. Vector: `isel/vector_intrinsics.py` expands them to vector arithmetic and compares, or the scalar intrinsic per lane for products of wide lanes. |
| `bswap`, `ctpop`, `ctlz`, `cttz`, `fshl`, `fshr` | Prefer target patterns (already used for funnel shifts). Bitwise expansions could obscure native instructions and feature-dependent choices. |
| `bitreverse` | Potential software fallback; investigate byte-swap and vector opportunities before choosing a generic expansion. |
| `fabs`, `copysign` | Keep sign manipulation in the floating-point register bank; naive integer bitcasts would add register-bank transfers here. |
| Floating min/max | Requires a separate design for NaNs and signed zero; do not reuse integer min/max expansion. |
| `fma`, constrained FP | Never substitute ordinary multiply/add for required fused rounding or constrained exception behavior. x86 selects FMA3's `vfmadd` where the function has it and calls `fma()`/`fmaf()`/`fmal()` otherwise. |
| Transcendental math | Implemented scalar libm lowering; broader runtime/FP policies remain target choices. |

The semantic screening follows LLVM's language reference:
[min/max](https://llvm.org/docs/LangRef.html#llvm-smin-intrinsic),
[fmuladd](https://llvm.org/docs/LangRef.html#llvm-fmuladd-intrinsic),
[expect](https://llvm.org/docs/LangRef.html#llvm-expect-intrinsic),
[assume](https://llvm.org/docs/LangRef.html#llvm-assume-intrinsic),
[is.constant](https://llvm.org/docs/LangRef.html#llvm-is-constant-intrinsic),
[ptrmask](https://llvm.org/docs/LangRef.html#llvm-ptrmask-intrinsic), and
[saturation](https://llvm.org/docs/LangRef.html#saturation-arithmetic-intrinsics).

## Math intrinsics of whole types

`isel/math_intrinsics.py` has the rules for the floating-point intrinsics
that cannot wait for the lowering of their type. They run with the library
calls, first of all rewrites after the transfer: later `fp128` is two
integer lanes, `half` its bits and a vector its lanes.

- **`llvm.powi` with a constant exponent** is multiplied out, for a vector
  in whole vectors, by the binary digits of the exponent. LLVM
  (`ExpandPowI()`) asks for no fast-math flag: the products are those that
  the runtime's `__powidf2` computes, in its order, so the result is the
  same. Only a function optimized for size keeps the call, unless the
  exponent's digits plus its ones stay below LLVM's limit. LLVM makes that
  test on the unsigned exponent, which a negative one never passes; we test
  the magnitude. Products of `fp128` are calls, so more than two of them are
  not worth it.
- **`llvm.sincos`, `llvm.modf`, `llvm.frexp`** return structures, which
  neither the promotion of `half` nor vector legalization takes apart. The
  rule does both: one scalar intrinsic for each lane, computed in `float`
  for `half`. The target makes each one a call that writes into a frame slot
  (`call_float_pair()`). That call writes memory, so it cannot read the
  arbitrary state as `sin` does: it starts from the state of its block, and
  no state after it waits for it.
- **`llvm.canonicalize`** is a product with one. The simplifier would drop
  it, so the one is hidden in an `llvm.arithmetic.fence`.
- **`llvm.arithmetic.fence`** stays an intrinsic, which no pattern looks
  through, until selection forwards its operand: nothing after that regroups
  floating-point arithmetic. A pass that does will need a machine operation
  for it, as LLVM's `ARITH_FENCE`.

A call of an intrinsic in the very function it would call, `llvm.atan` in a
C library's `atan()`, calls itself, as with LLVM: such a library is compiled
so that Clang does not make the intrinsic.

## Memory-call boundary

The helper accepts only ordinary address-space-zero memory intrinsics whose
length fits the target's `size_t`. It widens the byte argument of memset to C
`int`, widens shorter lengths, and constructs the proper pointer return type.
The intrinsic has no value result, so the caller discards that pointer.

Volatile and atomic variants require different lowering;
[`memcpy.inline`](https://llvm.org/docs/LangRef.html#llvm-memcpy-inline-intrinsic)
forbids external calls. None of these are silently converted to libc calls.
Choosing inline copies, thresholds, library availability and calling convention
remains target policy. The helpers do not introduce library declarations into
the user's module or copy intrinsic-only attributes onto the library call.

## LLVM 21 intrinsic forms

The reader upgrades the x86 PDEP/PEXT names to the generic intrinsics.
The lifetime markers and masked memory lowering accept both the original
immediate-size/alignment arguments and the newer signatures.
Half-promotion expands `llvm.convert.from.fp16` and `llvm.convert.to.fp16`
into casts of the i16 encoding, as LLVM's AutoUpgrade does. The fixed-vector
legalizer lowers the signed-immediate `llvm.vector.splice` and the newer
left/right spellings with constant offsets to shuffles.
