; uitofp i64 to double without AVX-512: the halves go into the mantissas
; of 2**52 and 2**84 (punpckldq with their exponent words), those are
; subtracted exactly, and one addition rounds (u64_to_double_check.ll).
target triple = "x86_64-unknown-linux-gnu"
target datalayout = "e-m:e-i64:64-f80:128-n8:16:32:64-S128"

define double @u64_to_double(i64 %x) {
  %r = uitofp i64 %x to double
  ret double %r
}

define double @u64_to_double_avx(i64 %x) #0 {
  %r = uitofp i64 %x to double
  ret double %r
}

attributes #0 = { "target-cpu"="x86-64-v3" }
