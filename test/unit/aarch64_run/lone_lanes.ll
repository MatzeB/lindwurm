target datalayout = "e-m:e-i8:8:32-i16:16:32-i64:64-i128:128-n32:64-S128-Fn32"
target triple = "aarch64-unknown-linux-gnu"

; Integer reductions of one, three and five 64-bit lanes, where a lone
; lane is left, in the input or after splitting, against their llc copies.

define i64 @add_1(ptr %p) {
  %v = load <1 x i64>, ptr %p, align 8
  %r = call i64 @llvm.vector.reduce.add.v1i64(<1 x i64> %v)
  ret i64 %r
}

define i64 @add_3(ptr %p) {
  %v = load <3 x i64>, ptr %p, align 8
  %r = call i64 @llvm.vector.reduce.add.v3i64(<3 x i64> %v)
  ret i64 %r
}

define i64 @add_5(ptr %p) {
  %v = load <5 x i64>, ptr %p, align 8
  %r = call i64 @llvm.vector.reduce.add.v5i64(<5 x i64> %v)
  ret i64 %r
}

define i64 @mul_1(ptr %p) {
  %v = load <1 x i64>, ptr %p, align 8
  %r = call i64 @llvm.vector.reduce.mul.v1i64(<1 x i64> %v)
  ret i64 %r
}

define i64 @mul_3(ptr %p) {
  %v = load <3 x i64>, ptr %p, align 8
  %r = call i64 @llvm.vector.reduce.mul.v3i64(<3 x i64> %v)
  ret i64 %r
}

define i64 @mul_5(ptr %p) {
  %v = load <5 x i64>, ptr %p, align 8
  %r = call i64 @llvm.vector.reduce.mul.v5i64(<5 x i64> %v)
  ret i64 %r
}

define i64 @and_1(ptr %p) {
  %v = load <1 x i64>, ptr %p, align 8
  %r = call i64 @llvm.vector.reduce.and.v1i64(<1 x i64> %v)
  ret i64 %r
}

define i64 @and_3(ptr %p) {
  %v = load <3 x i64>, ptr %p, align 8
  %r = call i64 @llvm.vector.reduce.and.v3i64(<3 x i64> %v)
  ret i64 %r
}

define i64 @and_5(ptr %p) {
  %v = load <5 x i64>, ptr %p, align 8
  %r = call i64 @llvm.vector.reduce.and.v5i64(<5 x i64> %v)
  ret i64 %r
}

define i64 @or_1(ptr %p) {
  %v = load <1 x i64>, ptr %p, align 8
  %r = call i64 @llvm.vector.reduce.or.v1i64(<1 x i64> %v)
  ret i64 %r
}

define i64 @or_3(ptr %p) {
  %v = load <3 x i64>, ptr %p, align 8
  %r = call i64 @llvm.vector.reduce.or.v3i64(<3 x i64> %v)
  ret i64 %r
}

define i64 @or_5(ptr %p) {
  %v = load <5 x i64>, ptr %p, align 8
  %r = call i64 @llvm.vector.reduce.or.v5i64(<5 x i64> %v)
  ret i64 %r
}

define i64 @xor_1(ptr %p) {
  %v = load <1 x i64>, ptr %p, align 8
  %r = call i64 @llvm.vector.reduce.xor.v1i64(<1 x i64> %v)
  ret i64 %r
}

define i64 @xor_3(ptr %p) {
  %v = load <3 x i64>, ptr %p, align 8
  %r = call i64 @llvm.vector.reduce.xor.v3i64(<3 x i64> %v)
  ret i64 %r
}

define i64 @xor_5(ptr %p) {
  %v = load <5 x i64>, ptr %p, align 8
  %r = call i64 @llvm.vector.reduce.xor.v5i64(<5 x i64> %v)
  ret i64 %r
}

define i64 @smin_1(ptr %p) {
  %v = load <1 x i64>, ptr %p, align 8
  %r = call i64 @llvm.vector.reduce.smin.v1i64(<1 x i64> %v)
  ret i64 %r
}

define i64 @smin_3(ptr %p) {
  %v = load <3 x i64>, ptr %p, align 8
  %r = call i64 @llvm.vector.reduce.smin.v3i64(<3 x i64> %v)
  ret i64 %r
}

define i64 @smin_5(ptr %p) {
  %v = load <5 x i64>, ptr %p, align 8
  %r = call i64 @llvm.vector.reduce.smin.v5i64(<5 x i64> %v)
  ret i64 %r
}

define i64 @smax_1(ptr %p) {
  %v = load <1 x i64>, ptr %p, align 8
  %r = call i64 @llvm.vector.reduce.smax.v1i64(<1 x i64> %v)
  ret i64 %r
}

define i64 @smax_3(ptr %p) {
  %v = load <3 x i64>, ptr %p, align 8
  %r = call i64 @llvm.vector.reduce.smax.v3i64(<3 x i64> %v)
  ret i64 %r
}

define i64 @smax_5(ptr %p) {
  %v = load <5 x i64>, ptr %p, align 8
  %r = call i64 @llvm.vector.reduce.smax.v5i64(<5 x i64> %v)
  ret i64 %r
}

define i64 @umin_1(ptr %p) {
  %v = load <1 x i64>, ptr %p, align 8
  %r = call i64 @llvm.vector.reduce.umin.v1i64(<1 x i64> %v)
  ret i64 %r
}

define i64 @umin_3(ptr %p) {
  %v = load <3 x i64>, ptr %p, align 8
  %r = call i64 @llvm.vector.reduce.umin.v3i64(<3 x i64> %v)
  ret i64 %r
}

define i64 @umin_5(ptr %p) {
  %v = load <5 x i64>, ptr %p, align 8
  %r = call i64 @llvm.vector.reduce.umin.v5i64(<5 x i64> %v)
  ret i64 %r
}

define i64 @umax_1(ptr %p) {
  %v = load <1 x i64>, ptr %p, align 8
  %r = call i64 @llvm.vector.reduce.umax.v1i64(<1 x i64> %v)
  ret i64 %r
}

define i64 @umax_3(ptr %p) {
  %v = load <3 x i64>, ptr %p, align 8
  %r = call i64 @llvm.vector.reduce.umax.v3i64(<3 x i64> %v)
  ret i64 %r
}

define i64 @umax_5(ptr %p) {
  %v = load <5 x i64>, ptr %p, align 8
  %r = call i64 @llvm.vector.reduce.umax.v5i64(<5 x i64> %v)
  ret i64 %r
}

declare i64 @llvm.vector.reduce.add.v1i64(<1 x i64>)
declare i64 @llvm.vector.reduce.add.v3i64(<3 x i64>)
declare i64 @llvm.vector.reduce.add.v5i64(<5 x i64>)
declare i64 @llvm.vector.reduce.mul.v1i64(<1 x i64>)
declare i64 @llvm.vector.reduce.mul.v3i64(<3 x i64>)
declare i64 @llvm.vector.reduce.mul.v5i64(<5 x i64>)
declare i64 @llvm.vector.reduce.and.v1i64(<1 x i64>)
declare i64 @llvm.vector.reduce.and.v3i64(<3 x i64>)
declare i64 @llvm.vector.reduce.and.v5i64(<5 x i64>)
declare i64 @llvm.vector.reduce.or.v1i64(<1 x i64>)
declare i64 @llvm.vector.reduce.or.v3i64(<3 x i64>)
declare i64 @llvm.vector.reduce.or.v5i64(<5 x i64>)
declare i64 @llvm.vector.reduce.xor.v1i64(<1 x i64>)
declare i64 @llvm.vector.reduce.xor.v3i64(<3 x i64>)
declare i64 @llvm.vector.reduce.xor.v5i64(<5 x i64>)
declare i64 @llvm.vector.reduce.smin.v1i64(<1 x i64>)
declare i64 @llvm.vector.reduce.smin.v3i64(<3 x i64>)
declare i64 @llvm.vector.reduce.smin.v5i64(<5 x i64>)
declare i64 @llvm.vector.reduce.smax.v1i64(<1 x i64>)
declare i64 @llvm.vector.reduce.smax.v3i64(<3 x i64>)
declare i64 @llvm.vector.reduce.smax.v5i64(<5 x i64>)
declare i64 @llvm.vector.reduce.umin.v1i64(<1 x i64>)
declare i64 @llvm.vector.reduce.umin.v3i64(<3 x i64>)
declare i64 @llvm.vector.reduce.umin.v5i64(<5 x i64>)
declare i64 @llvm.vector.reduce.umax.v1i64(<1 x i64>)
declare i64 @llvm.vector.reduce.umax.v3i64(<3 x i64>)
declare i64 @llvm.vector.reduce.umax.v5i64(<5 x i64>)
