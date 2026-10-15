; With AVX2, a graph keeps YMM registers where an operation without a
; 256-bit form works on 128-bit halves, or goes lane by lane anyway, and
; that costs less than 128-bit pieces throughout (doc/vector_legalization.md,
; step 9).

target datalayout = "e-m:e-p270:32:32-p271:32:32-p272:64:64-i64:64-i128:128-f80:128-n8:16:32:64-S128"
target triple = "x86_64-unknown-linux-gnu"

; The reversal crosses the halves: it works on them, taken out of the YMM
; register and put back together; the arithmetic around it stays 256 bits.
define void @reverse_inside(ptr %a, ptr %b, ptr %out) #0 {
  %x = load <8 x i32>, ptr %a, align 4
  %y = load <8 x i32>, ptr %b, align 4
  %m = mul <8 x i32> %x, %y
  %n = add <8 x i32> %m, %x
  %r = shufflevector <8 x i32> %n, <8 x i32> poison, <8 x i32> <i32 7, i32 6, i32 5, i32 4, i32 3, i32 2, i32 1, i32 0>
  %s = sub <8 x i32> %r, %y
  %t = xor <8 x i32> %s, %m
  store <8 x i32> %t, ptr %out, align 4
  ret void
}

; A vector GEP goes lane by lane whatever the pieces; the doubles it does
; not touch stay in a YMM register.
define void @addresses_and_sums(ptr %base, ptr %index, ptr %a, ptr %out, ptr %pointers) #0 {
  %i = load <4 x i64>, ptr %index, align 8
  %p = getelementptr double, ptr %base, <4 x i64> %i
  store <4 x ptr> %p, ptr %pointers, align 8
  %x = load <4 x double>, ptr %a, align 8
  %f = sitofp <4 x i64> %i to <4 x double>
  %s = fadd <4 x double> %x, %f
  %t = fmul <4 x double> %s, %x
  store <4 x double> %t, ptr %out, align 8
  ret void
}

attributes #0 = { "target-cpu"="haswell" }
