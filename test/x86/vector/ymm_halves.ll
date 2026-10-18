; The low half of a YMM register read in place, and an XMM result serving as
; the low half of a YMM value (`_combine_low_half()` in x86/combine.py).
target datalayout = "e-m:e-p270:32:32-p271:32:32-p272:64:64-i64:64-i128:128-f80:128-n8:16:32:64-S128"
target triple = "x86_64-unknown-linux-gnu"

; A shuffle of words without a plan works on the halves: each half taken
; out, shuffled, and the two put together again.
define void @words(ptr %p, ptr %q) #0 {
  %a = load <16 x i16>, ptr %p, align 2
  %s = shufflevector <16 x i16> %a, <16 x i16> poison, <16 x i32> <i32 1, i32 0, i32 3, i32 2, i32 5, i32 4, i32 7, i32 6, i32 9, i32 8, i32 11, i32 10, i32 13, i32 12, i32 15, i32 14>
  %t = add <16 x i16> %s, %a
  %u = mul <16 x i16> %t, %a
  %v = xor <16 x i16> %u, %s
  %w = sub <16 x i16> %v, %t
  store <16 x i16> %w, ptr %q, align 2
  ret void
}

; Lane 1 of the lower half: no copy of that half.
define double @lane(ptr %p) #0 {
  %a = load <4 x double>, ptr %p, align 8
  %b = fadd <4 x double> %a, %a
  %e = extractelement <4 x double> %b, i64 1
  ret double %e
}

attributes #0 = { nounwind "target-cpu"="x86-64-v3" }
