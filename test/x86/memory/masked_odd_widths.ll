; Masked loads and stores of an odd number of lanes. With AVX-512 they
; widen to the next power of two, the added lanes masked off; haswell keeps
; the scalar lanes of a constant mask and widens a variable one.
target triple = "x86_64-unknown-linux-gnu"
target datalayout = "e-m:e-p270:32:32-p271:32:32-p272:64:64-i64:64-i128:128-f80:128-n8:16:32:64-S128"

; A strided read of four words, as a motion search reads its samples.
define void @words(ptr %p, ptr %out) #0 {
  %v = call <13 x i16> @llvm.masked.load.v13i16.p0(ptr align 2 %p, <13 x i1> <i1 true, i1 false, i1 false, i1 false, i1 true, i1 false, i1 false, i1 false, i1 true, i1 false, i1 false, i1 false, i1 true>, <13 x i16> poison)
  %s = shufflevector <13 x i16> %v, <13 x i16> poison, <4 x i32> <i32 0, i32 4, i32 12, i32 8>
  store <4 x i16> %s, ptr %out, align 2
  ret void
}

define void @words_whole(ptr %p, ptr %out) #0 {
  %v = call <13 x i16> @llvm.masked.load.v13i16.p0(ptr align 2 %p, <13 x i1> <i1 true, i1 false, i1 false, i1 false, i1 true, i1 false, i1 false, i1 false, i1 true, i1 false, i1 false, i1 false, i1 true>, <13 x i16> splat (i16 -1))
  store <13 x i16> %v, ptr %out, align 2
  ret void
}

define void @words_store(ptr %src, ptr %p) #0 {
  %x = load <13 x i16>, ptr %src, align 2
  call void @llvm.masked.store.v13i16.p0(<13 x i16> %x, ptr align 2 %p, <13 x i1> <i1 true, i1 false, i1 false, i1 false, i1 true, i1 false, i1 false, i1 false, i1 true, i1 false, i1 false, i1 false, i1 true>)
  ret void
}

define void @words_variable(ptr %p, ptr %m, ptr %out) #0 {
  %bytes = load <13 x i8>, ptr %m, align 1
  %mask = icmp ne <13 x i8> %bytes, zeroinitializer
  %v = call <13 x i16> @llvm.masked.load.v13i16.p0(ptr align 2 %p, <13 x i1> %mask, <13 x i16> zeroinitializer)
  store <13 x i16> %v, ptr %out, align 2
  ret void
}

; A mask of an integer's bits: the widened one its zero extension.
define void @words_bits(ptr %p, i64 %m, ptr %out) #0 {
  %t = trunc i64 %m to i13
  %mask = bitcast i13 %t to <13 x i1>
  %v = call <13 x i16> @llvm.masked.load.v13i16.p0(ptr align 2 %p, <13 x i1> %mask, <13 x i16> zeroinitializer)
  store <13 x i16> %v, ptr %out, align 2
  ret void
}

define void @words_bits_store(ptr %src, ptr %p, i64 %m) #0 {
  %t = trunc i64 %m to i13
  %mask = bitcast i13 %t to <13 x i1>
  %x = load <13 x i16>, ptr %src, align 2
  call void @llvm.masked.store.v13i16.p0(<13 x i16> %x, ptr align 2 %p, <13 x i1> %mask)
  ret void
}

define void @floats(ptr %p, ptr %out) #0 {
  %v = call <5 x float> @llvm.masked.load.v5f32.p0(ptr align 4 %p, <5 x i1> <i1 true, i1 false, i1 true, i1 false, i1 true>, <5 x float> splat (float 5.000000e-01))
  store <5 x float> %v, ptr %out, align 4
  ret void
}

define void @bytes(ptr %p, ptr %out) #0 {
  %v = call <7 x i8> @llvm.masked.load.v7i8.p0(ptr align 1 %p, <7 x i1> <i1 true, i1 false, i1 false, i1 false, i1 false, i1 false, i1 true>, <7 x i8> zeroinitializer)
  store <7 x i8> %v, ptr %out, align 1
  ret void
}

define void @qwords_store(ptr %src, ptr %p) #0 {
  %x = load <3 x i64>, ptr %src, align 8
  call void @llvm.masked.store.v3i64.p0(<3 x i64> %x, ptr align 8 %p, <3 x i1> <i1 true, i1 false, i1 true>)
  ret void
}

define void @dwords_variable_haswell(ptr %p, ptr %m, ptr %out) #1 {
  %lanes = load <3 x i32>, ptr %m, align 4
  %mask = icmp ne <3 x i32> %lanes, zeroinitializer
  %v = call <3 x i32> @llvm.masked.load.v3i32.p0(ptr align 4 %p, <3 x i1> %mask, <3 x i32> zeroinitializer)
  store <3 x i32> %v, ptr %out, align 4
  ret void
}

define void @dwords_constant_haswell(ptr %p, ptr %out) #1 {
  %v = call <3 x i32> @llvm.masked.load.v3i32.p0(ptr align 4 %p, <3 x i1> <i1 true, i1 false, i1 true>, <3 x i32> zeroinitializer)
  store <3 x i32> %v, ptr %out, align 4
  ret void
}

declare <13 x i16> @llvm.masked.load.v13i16.p0(ptr, <13 x i1>, <13 x i16>)
declare void @llvm.masked.store.v13i16.p0(<13 x i16>, ptr, <13 x i1>)
declare <5 x float> @llvm.masked.load.v5f32.p0(ptr, <5 x i1>, <5 x float>)
declare <7 x i8> @llvm.masked.load.v7i8.p0(ptr, <7 x i1>, <7 x i8>)
declare void @llvm.masked.store.v3i64.p0(<3 x i64>, ptr, <3 x i1>)
declare <3 x i32> @llvm.masked.load.v3i32.p0(ptr, <3 x i1>, <3 x i32>)

attributes #0 = { nounwind "target-cpu"="znver4" }
attributes #1 = { nounwind "target-cpu"="haswell" "tune-cpu"="znver4" }
