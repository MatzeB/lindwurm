target datalayout = "e-m:e-i8:8:32-i16:16:32-i64:64-i128:128-n32:64-S128-Fn32"
target triple = "aarch64-unknown-linux-gnu"

; Minimum and maximum reductions of 64-bit lanes, which no NEON instruction
; reduces, against their llc copies.

define i64 @smin_2(ptr %p) {
  %v = load <2 x i64>, ptr %p, align 8
  %r = call i64 @llvm.vector.reduce.smin.v2i64(<2 x i64> %v)
  ret i64 %r
}

define i64 @smin_3(ptr %p) {
  %v = load <3 x i64>, ptr %p, align 8
  %r = call i64 @llvm.vector.reduce.smin.v3i64(<3 x i64> %v)
  ret i64 %r
}

define i64 @smin_4(ptr %p) {
  %v = load <4 x i64>, ptr %p, align 8
  %r = call i64 @llvm.vector.reduce.smin.v4i64(<4 x i64> %v)
  ret i64 %r
}

define i64 @smax_2(ptr %p) {
  %v = load <2 x i64>, ptr %p, align 8
  %r = call i64 @llvm.vector.reduce.smax.v2i64(<2 x i64> %v)
  ret i64 %r
}

define i64 @smax_3(ptr %p) {
  %v = load <3 x i64>, ptr %p, align 8
  %r = call i64 @llvm.vector.reduce.smax.v3i64(<3 x i64> %v)
  ret i64 %r
}

define i64 @smax_4(ptr %p) {
  %v = load <4 x i64>, ptr %p, align 8
  %r = call i64 @llvm.vector.reduce.smax.v4i64(<4 x i64> %v)
  ret i64 %r
}

define i64 @umin_2(ptr %p) {
  %v = load <2 x i64>, ptr %p, align 8
  %r = call i64 @llvm.vector.reduce.umin.v2i64(<2 x i64> %v)
  ret i64 %r
}

define i64 @umin_3(ptr %p) {
  %v = load <3 x i64>, ptr %p, align 8
  %r = call i64 @llvm.vector.reduce.umin.v3i64(<3 x i64> %v)
  ret i64 %r
}

define i64 @umin_4(ptr %p) {
  %v = load <4 x i64>, ptr %p, align 8
  %r = call i64 @llvm.vector.reduce.umin.v4i64(<4 x i64> %v)
  ret i64 %r
}

define i64 @umax_2(ptr %p) {
  %v = load <2 x i64>, ptr %p, align 8
  %r = call i64 @llvm.vector.reduce.umax.v2i64(<2 x i64> %v)
  ret i64 %r
}

define i64 @umax_3(ptr %p) {
  %v = load <3 x i64>, ptr %p, align 8
  %r = call i64 @llvm.vector.reduce.umax.v3i64(<3 x i64> %v)
  ret i64 %r
}

define i64 @umax_4(ptr %p) {
  %v = load <4 x i64>, ptr %p, align 8
  %r = call i64 @llvm.vector.reduce.umax.v4i64(<4 x i64> %v)
  ret i64 %r
}
declare i64 @llvm.vector.reduce.smin.v2i64(<2 x i64>)
declare i64 @llvm.vector.reduce.smin.v3i64(<3 x i64>)
declare i64 @llvm.vector.reduce.smin.v4i64(<4 x i64>)
declare i64 @llvm.vector.reduce.smax.v2i64(<2 x i64>)
declare i64 @llvm.vector.reduce.smax.v3i64(<3 x i64>)
declare i64 @llvm.vector.reduce.smax.v4i64(<4 x i64>)
declare i64 @llvm.vector.reduce.umin.v2i64(<2 x i64>)
declare i64 @llvm.vector.reduce.umin.v3i64(<3 x i64>)
declare i64 @llvm.vector.reduce.umin.v4i64(<4 x i64>)
declare i64 @llvm.vector.reduce.umax.v2i64(<2 x i64>)
declare i64 @llvm.vector.reduce.umax.v3i64(<3 x i64>)
declare i64 @llvm.vector.reduce.umax.v4i64(<4 x i64>)
