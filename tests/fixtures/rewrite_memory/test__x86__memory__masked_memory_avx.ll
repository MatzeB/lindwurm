; masked_memory.ll's functions with AVX2: masked loads and stores of whole
; XMM or YMM registers stay vpmaskmovd and vmaskmovpd, a pass-through other
; than zero blends in, a constant mask comes from the constant pool and a
; mask of all ones is the plain access. masked_memory_check.ll runs them.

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

; Float lanes under a poison pass-through: the load alone.
define void @load_negative_v8f32(ptr %p, ptr %keys, ptr %out) #0 {
  %k = load <8 x float>, ptr %keys, align 4
  %m = fcmp olt <8 x float> %k, zeroinitializer
  %v = call <8 x float> @llvm.masked.load.v8f32.p0(ptr %p, i32 4, <8 x i1> %m, <8 x float> poison)
  store <8 x float> %v, ptr %out, align 4
  ret void
}

; Qword lanes: vpmaskmovq.
define void @store_greater_v4i64(ptr %p, ptr %values, ptr %keys) #0 {
  %v = load <4 x i64>, ptr %values, align 8
  %k = load <4 x i64>, ptr %keys, align 8
  %m = icmp sgt <4 x i64> %k, %v
  call void @llvm.masked.store.v4i64.p0(<4 x i64> %v, ptr %p, i32 8, <4 x i1> %m)
  ret void
}

; Every reader of the loaded vector goes lane by lane, a division by
; different divisors, so its mask stays <4 x i1> (_lane_bound_masks()) and
; the load expands after all, a branch per lane.
define void @load_divided_v4i32(ptr %p, ptr %divisors, ptr %out) #0 {
  %d = load <4 x i32>, ptr %divisors, align 4
  %m = icmp ne <4 x i32> %d, zeroinitializer
  %v = call <4 x i32> @llvm.masked.load.v4i32.p0(ptr %p, i32 4, <4 x i1> %m, <4 x i32> zeroinitializer)
  %r = udiv <4 x i32> %v, %d
  store <4 x i32> %r, ptr %out, align 4
  ret void
}

declare <8 x float> @llvm.masked.load.v8f32.p0(ptr, i32, <8 x i1>, <8 x float>)
declare void @llvm.masked.store.v4i64.p0(<4 x i64>, ptr, i32, <4 x i1>)
declare <8 x i32> @llvm.masked.load.v8i32.p0(ptr, i32, <8 x i1>, <8 x i32>)
declare void @llvm.masked.store.v8i32.p0(<8 x i32>, ptr, i32, <8 x i1>)
declare <4 x double> @llvm.masked.load.v4f64.p0(ptr, i32, <4 x i1>, <4 x double>)
declare <4 x i32> @llvm.masked.load.v4i32.p0(ptr, i32, <4 x i1>, <4 x i32>)

attributes #0 = { "target-cpu"="x86-64" "target-features"="+avx,+avx2,+sse2" }
