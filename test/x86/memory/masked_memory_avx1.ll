; masked_memory.ll's functions with AVX but not AVX2: integer lanes take
; vmaskmovps, and 256-bit vectors go in two halves, the mask in halves of
; the compare's. masked_memory_check.ll runs them.

target datalayout = "e-m:e-p270:32:32-p271:32:32-p272:64:64-i64:64-i128:128-f80:128-n8:16:32:64-S128"
target triple = "x86_64-unknown-linux-gnu"

; The lanes below %n, as a vectorized loop's remainder reads them; the others
; take the pass-through value.
define void @load_first_v8i32(ptr %p, i32 %n, ptr %out) #0 {
  %i = insertelement <8 x i32> poison, i32 %n, i64 0
  %s = shufflevector <8 x i32> %i, <8 x i32> poison, <8 x i32> zeroinitializer
  %m = icmp ult <8 x i32> <i32 0, i32 1, i32 2, i32 3, i32 4, i32 5, i32 6, i32 7>, %s
  %v = call <8 x i32> @llvm.masked.load.v8i32.p0(ptr %p, i32 4, <8 x i1> %m, <8 x i32> <i32 -1, i32 -2, i32 -3, i32 -4, i32 -5, i32 -6, i32 -7, i32 -8>)
  store <8 x i32> %v, ptr %out, align 4
  ret void
}

define void @store_first_v8i32(ptr %p, i32 %n, ptr %in) #0 {
  %v = load <8 x i32>, ptr %in, align 4
  %i = insertelement <8 x i32> poison, i32 %n, i64 0
  %s = shufflevector <8 x i32> %i, <8 x i32> poison, <8 x i32> zeroinitializer
  %m = icmp ult <8 x i32> <i32 0, i32 1, i32 2, i32 3, i32 4, i32 5, i32 6, i32 7>, %s
  call void @llvm.masked.store.v8i32.p0(<8 x i32> %v, ptr %p, i32 4, <8 x i1> %m)
  ret void
}

; Doubles, with the mask from the values themselves.
define void @load_positive_v4f64(ptr %p, ptr %keys, ptr %out) #0 {
  %k = load <4 x double>, ptr %keys, align 8
  %m = fcmp ogt <4 x double> %k, zeroinitializer
  %v = call <4 x double> @llvm.masked.load.v4f64.p0(ptr %p, i32 8, <4 x i1> %m, <4 x double> zeroinitializer)
  store <4 x double> %v, ptr %out, align 8
  ret void
}

; A constant mask, as Stanford/Queens stores its first rows: no branches.
define void @store_inner_v8i32(ptr %p) #0 {
  call void @llvm.masked.store.v8i32.p0(<8 x i32> <i32 poison, i32 1, i32 1, i32 1, i32 1, i32 1, i32 1, i32 poison>, ptr %p, i32 4, <8 x i1> <i1 false, i1 true, i1 true, i1 true, i1 true, i1 true, i1 true, i1 false>)
  ret void
}

; All lanes: the vector load.
define void @load_all_v4i32(ptr %p, ptr %out) #0 {
  %v = call <4 x i32> @llvm.masked.load.v4i32.p0(ptr %p, i32 4, <4 x i1> <i1 true, i1 true, i1 true, i1 true>, <4 x i32> poison)
  store <4 x i32> %v, ptr %out, align 4
  ret void
}

declare <8 x i32> @llvm.masked.load.v8i32.p0(ptr, i32, <8 x i1>, <8 x i32>)
declare void @llvm.masked.store.v8i32.p0(<8 x i32>, ptr, i32, <8 x i1>)
declare <4 x double> @llvm.masked.load.v4f64.p0(ptr, i32, <4 x i1>, <4 x double>)
declare <4 x i32> @llvm.masked.load.v4i32.p0(ptr, i32, <4 x i1>, <4 x i32>)

attributes #0 = { "target-cpu"="x86-64" "target-features"="+avx,+sse2" }
