; Vectors of 17 to 32 bytes as arguments and results with AVX: one YMM
; register each, the floating-point register in turn, as llc passes them;
; vectors of up to 16 bytes past the eighth register in 16-byte stack
; slots. ymm_abi_check.ll calls these and defines the ext_* functions they
; call; cg.ymm_abi.t links either side built by llpc with the other built
; by llc too.
target datalayout = "e-m:e-p270:32:32-p271:32:32-p272:64:64-i64:64-i128:128-f80:128-n8:16:32:64-S128"
target triple = "x86_64-unknown-linux-gnu"

declare <4 x i64> @ext_sum(<4 x i64>, <4 x i64>) #0
declare double @ext_mixed(i64, <8 x float>, double, i32, <4 x float>) #0
declare <2 x i64> @ext_stack(<2 x i64>, <2 x i64>, <2 x i64>, <2 x i64>, <2 x i64>, <2 x i64>, <2 x i64>, <2 x i64>, <2 x i64>, <2 x i64>) #0

; a + 2b, each in its YMM register, the result in YMM0.
define <4 x i64> @sum(<4 x i64> %a, <4 x i64> %b) #0 {
  %t = add <4 x i64> %b, %b
  %r = add <4 x i64> %a, %t
  ret <4 x i64> %r
}

; Vectors among integer and floating-point arguments: i in RDI, v in YMM0,
; d in XMM1, j in ESI, w in XMM2. The sum of v's top lane, d, i, j and w's
; lane 2.
define double @mixed(i64 %i, <8 x float> %v, double %d, i32 %j, <4 x float> %w) #0 {
  %e = extractelement <8 x float> %v, i32 7
  %f = fpext float %e to double
  %g = fadd double %f, %d
  %k = sitofp i64 %i to double
  %h = fadd double %g, %k
  %l = sitofp i32 %j to double
  %m = fadd double %h, %l
  %n = extractelement <4 x float> %w, i32 2
  %o = fpext float %n to double
  %p = fadd double %m, %o
  ret double %p
}

; Ten vectors of 16 bytes: the ninth and tenth on the stack. a8 - a9 + a0.
define <2 x i64> @stack(<2 x i64> %a0, <2 x i64> %a1, <2 x i64> %a2, <2 x i64> %a3, <2 x i64> %a4, <2 x i64> %a5, <2 x i64> %a6, <2 x i64> %a7, <2 x i64> %a8, <2 x i64> %a9) #0 {
  %d = sub <2 x i64> %a8, %a9
  %r = add <2 x i64> %d, %a0
  ret <2 x i64> %r
}

; Bytes and words: the byte vector's lanes shuffled by the word vector's
; low bytes (lane i takes lane 31 - i), plus the words reinterpreted.
define <32 x i8> @bytes(<32 x i8> %a, <16 x i16> %w) #0 {
  %r = shufflevector <32 x i8> %a, <32 x i8> poison, <32 x i32> <i32 31, i32 30, i32 29, i32 28, i32 27, i32 26, i32 25, i32 24, i32 23, i32 22, i32 21, i32 20, i32 19, i32 18, i32 17, i32 16, i32 15, i32 14, i32 13, i32 12, i32 11, i32 10, i32 9, i32 8, i32 7, i32 6, i32 5, i32 4, i32 3, i32 2, i32 1, i32 0>
  %b = bitcast <16 x i16> %w to <32 x i8>
  %s = add <32 x i8> %r, %b
  ret <32 x i8> %s
}

; Calls of the other side's functions with vectors in YMM registers, the
; results stored.
define void @call_sum(ptr %out, ptr %a, ptr %b) #0 {
  %x = load <4 x i64>, ptr %a, align 1
  %y = load <4 x i64>, ptr %b, align 1
  %r = call <4 x i64> @ext_sum(<4 x i64> %x, <4 x i64> %y)
  ; A value of 256 bits live across the call.
  %s = add <4 x i64> %r, %x
  store <4 x i64> %s, ptr %out, align 1
  ret void
}

define double @call_mixed(ptr %v, ptr %w) #0 {
  %x = load <8 x float>, ptr %v, align 1
  %y = load <4 x float>, ptr %w, align 1
  %r = call double @ext_mixed(i64 -5, <8 x float> %x, double 0.25, i32 1000, <4 x float> %y)
  ret double %r
}

define void @call_stack(ptr %out, ptr %a) #0 {
  %x = load <2 x i64>, ptr %a, align 1
  %y = add <2 x i64> %x, <i64 1, i64 2>
  %z = add <2 x i64> %x, <i64 100, i64 200>
  %r = call <2 x i64> @ext_stack(<2 x i64> %x, <2 x i64> %x, <2 x i64> %x, <2 x i64> %x, <2 x i64> %x, <2 x i64> %x, <2 x i64> %x, <2 x i64> %x, <2 x i64> %y, <2 x i64> %z)
  store <2 x i64> %r, ptr %out, align 1
  ret void
}

; A tail call passing its YMM arguments on, swapped.
define <4 x i64> @forward(<4 x i64> %a, <4 x i64> %b) #0 {
  %r = tail call <4 x i64> @ext_sum(<4 x i64> %b, <4 x i64> %a)
  ret <4 x i64> %r
}

attributes #0 = { "target-features"="+avx2" }
