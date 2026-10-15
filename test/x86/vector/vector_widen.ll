; Vectors of an odd lane count or a short one widen to the next legal
; width: the lanes past their own are padding, which loads and stores leave
; alone and reductions fill with their identity (doc/vector_legalization.md,
; step 7).

target datalayout = "e-m:e-p270:32:32-p271:32:32-p272:64:64-i64:64-i128:128-f80:128-n8:16:32:64-S128"
target triple = "x86_64-unknown-linux-gnu"

declare i32 @llvm.vector.reduce.add.v3i32(<3 x i32>)
declare i32 @llvm.vector.reduce.umin.v3i32(<3 x i32>)

; <3 x i32> is a <4 x i32>; its twelve bytes load and store as a <2 x i32>
; and an i32.
define void @add_v3i32(ptr %a, ptr %b, ptr %out) {
  %x = load <3 x i32>, ptr %a, align 4
  %y = load <3 x i32>, ptr %b, align 4
  %s = add <3 x i32> %x, %y
  store <3 x i32> %s, ptr %out, align 4
  ret void
}

; <2 x i8> is a <4 x i8>, its two bytes loaded one by one.
define void @add_v2i8(ptr %a, ptr %out) {
  %x = load <2 x i8>, ptr %a, align 1
  %s = add <2 x i8> %x, <i8 1, i8 2>
  store <2 x i8> %s, ptr %out, align 1
  ret void
}

; A packed sum: the padding lane holds 0.
define i32 @sum_v3i32(ptr %a) {
  %x = load <3 x i32>, ptr %a, align 4
  %s = call i32 @llvm.vector.reduce.add.v3i32(<3 x i32> %x)
  ret i32 %s
}

; The unsigned minimum goes lane by lane, and the sum with it.
define i32 @reductions(ptr %a) {
  %x = load <3 x i32>, ptr %a, align 4
  %s = call i32 @llvm.vector.reduce.add.v3i32(<3 x i32> %x)
  %m = call i32 @llvm.vector.reduce.umin.v3i32(<3 x i32> %x)
  %r = add i32 %s, %m
  ret i32 %r
}

; Seven floats: a <4 x float> and a padded one.
define void @scale_v7f32(ptr %a, ptr %out) {
  %x = load <7 x float>, ptr %a, align 4
  %s = fmul <7 x float> %x, <float 2.0, float 2.0, float 2.0, float 2.0, float 2.0, float 2.0, float 2.0>
  store <7 x float> %s, ptr %out, align 4
  ret void
}

; Division by one constant in every lane: the padding lane repeats it, so
; the packed multiply-high sequence still applies.
define void @divide_v3i32(ptr %a, ptr %out) {
  %x = load <3 x i32>, ptr %a, align 4
  %q = udiv <3 x i32> %x, <i32 7, i32 7, i32 7>
  store <3 x i32> %q, ptr %out, align 4
  ret void
}

; A shuffle of widened vectors reads only their own lanes.
define void @reverse_v3i32(ptr %a, ptr %out) {
  %x = load <3 x i32>, ptr %a, align 4
  %r = shufflevector <3 x i32> %x, <3 x i32> poison, <3 x i32> <i32 2, i32 1, i32 0>
  store <3 x i32> %r, ptr %out, align 4
  ret void
}
