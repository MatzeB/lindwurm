; Masked loads and stores of 512 bits with AVX2, as the loop vectorizer
; writes them for AVX-512 CPUs (TSVC s271 built for znver4): vector
; legalization splits them into two vmaskmovpd of 256 bits each rather
; than a branch per lane. masked_memory_wide_check.ll runs them.
target datalayout = "e-m:e-p270:32:32-p271:32:32-p272:64:64-i64:64-i128:128-f80:128-n8:16:32:64-S128"
target triple = "x86_64-unknown-linux-gnu"

; a[i] += b[i] where b[i] > 0.
define void @add_where_positive_v8f64(ptr %a, ptr %b) #0 {
  %k = load <8 x double>, ptr %b, align 8
  %m = fcmp ogt <8 x double> %k, zeroinitializer
  %v = call <8 x double> @llvm.masked.load.v8f64.p0(ptr %a, i32 8, <8 x i1> %m, <8 x double> poison)
  %r = fadd <8 x double> %v, %k
  call void @llvm.masked.store.v8f64.p0(<8 x double> %r, ptr %a, i32 8, <8 x i1> %m)
  ret void
}

declare <8 x double> @llvm.masked.load.v8f64.p0(ptr, i32, <8 x i1>, <8 x double>)
declare void @llvm.masked.store.v8f64.p0(<8 x double>, ptr, i32, <8 x i1>)

attributes #0 = { nounwind "target-cpu"="x86-64-v3" }
