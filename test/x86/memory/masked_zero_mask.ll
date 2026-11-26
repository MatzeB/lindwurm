; Masked accesses under a mask of all zeros, `zeroinitializer` or a splat of
; `false`, or an undefined one: no lane is accessed, so a load or gather is
; its pass-through and a store or scatter goes away, whether or not the
; target has the masked instruction (`@*_avx2`, which AVX2 would otherwise
; keep as vpmaskmovd).
target triple = "x86_64-unknown-linux-gnu"
target datalayout = "e-m:e-p270:32:32-p271:32:32-p272:64:64-i64:64-i128:128-f80:128-n8:16:32:64-S128"

define <4 x i32> @load_zero(ptr %p, <4 x i32> %passthru) {
  %v = call <4 x i32> @llvm.masked.load.v4i32.p0(ptr %p, <4 x i1> zeroinitializer, <4 x i32> %passthru)
  ret <4 x i32> %v
}

define <4 x i32> @load_false_splat(ptr %p, <4 x i32> %passthru) {
  %v = call <4 x i32> @llvm.masked.load.v4i32.p0(ptr %p, <4 x i1> splat (i1 false), <4 x i32> %passthru)
  ret <4 x i32> %v
}

define void @store_zero(ptr %p, <4 x i32> %v) {
  call void @llvm.masked.store.v4i32.p0(<4 x i32> %v, ptr %p, <4 x i1> zeroinitializer)
  ret void
}

; Vectors wider than 128 bits come through memory: the calling convention
; passes none.
define <4 x i32> @gather_zero(ptr %pointers, <4 x i32> %passthru) {
  %p = load <4 x ptr>, ptr %pointers
  %v = call <4 x i32> @llvm.masked.gather.v4i32.v4p0(<4 x ptr> %p, <4 x i1> zeroinitializer, <4 x i32> %passthru)
  ret <4 x i32> %v
}

define void @scatter_zero(<4 x i32> %v, ptr %pointers) {
  %p = load <4 x ptr>, ptr %pointers
  call void @llvm.masked.scatter.v4i32.v4p0(<4 x i32> %v, <4 x ptr> %p, <4 x i1> zeroinitializer)
  ret void
}

define <4 x i32> @load_poison(ptr %p, <4 x i32> %passthru) {
  %v = call <4 x i32> @llvm.masked.load.v4i32.p0(ptr %p, <4 x i1> poison, <4 x i32> %passthru)
  ret <4 x i32> %v
}

define void @store_undef(ptr %p, <4 x i32> %v) {
  call void @llvm.masked.store.v4i32.p0(<4 x i32> %v, ptr %p, <4 x i1> undef)
  ret void
}

define void @load_zero_avx2(ptr %p, ptr %io) #0 {
  %passthru = load <8 x i32>, ptr %io
  %v = call <8 x i32> @llvm.masked.load.v8i32.p0(ptr %p, <8 x i1> zeroinitializer, <8 x i32> %passthru)
  store <8 x i32> %v, ptr %io
  ret void
}

define void @store_zero_avx2(ptr %p, ptr %in) #0 {
  %v = load <8 x i32>, ptr %in
  call void @llvm.masked.store.v8i32.p0(<8 x i32> %v, ptr %p, <8 x i1> splat (i1 false))
  ret void
}

define void @gather_zero_avx2(ptr %pointers, ptr %io) #0 {
  %p = load <8 x ptr>, ptr %pointers
  %passthru = load <8 x i32>, ptr %io
  %v = call <8 x i32> @llvm.masked.gather.v8i32.v8p0(<8 x ptr> %p, <8 x i1> zeroinitializer, <8 x i32> %passthru)
  store <8 x i32> %v, ptr %io
  ret void
}

define void @store_poison_avx2(ptr %p, ptr %in) #0 {
  %v = load <8 x i32>, ptr %in
  call void @llvm.masked.store.v8i32.p0(<8 x i32> %v, ptr %p, <8 x i1> poison)
  ret void
}

declare <4 x i32> @llvm.masked.load.v4i32.p0(ptr, <4 x i1>, <4 x i32>)
declare void @llvm.masked.store.v4i32.p0(<4 x i32>, ptr, <4 x i1>)
declare <4 x i32> @llvm.masked.gather.v4i32.v4p0(<4 x ptr>, <4 x i1>, <4 x i32>)
declare void @llvm.masked.scatter.v4i32.v4p0(<4 x i32>, <4 x ptr>, <4 x i1>)
declare <8 x i32> @llvm.masked.load.v8i32.p0(ptr, <8 x i1>, <8 x i32>)
declare void @llvm.masked.store.v8i32.p0(<8 x i32>, ptr, <8 x i1>)
declare <8 x i32> @llvm.masked.gather.v8i32.v8p0(<8 x ptr>, <8 x i1>, <8 x i32>)

attributes #0 = { "target-features"="+avx,+avx2,+fast-gather" }
