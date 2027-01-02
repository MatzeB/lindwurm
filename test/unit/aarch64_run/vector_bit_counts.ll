target datalayout = "e-m:e-i8:8:32-i16:16:32-i64:64-i128:128-n32:64-S128-Fn32"
target triple = "aarch64-unknown-linux-gnu"

; Vector ctlz and cttz of every lane width, one lane and split vectors
; among them, their counts stored, against their llc copies.

define void @ctlz_v8i8(ptr %src, ptr %dst) {
  %v = load <8 x i8>, ptr %src, align 1
  %r = call <8 x i8> @llvm.ctlz.v8i8(<8 x i8> %v, i1 false)
  store <8 x i8> %r, ptr %dst, align 1
  ret void
}

define void @ctlz_v16i8(ptr %src, ptr %dst) {
  %v = load <16 x i8>, ptr %src, align 1
  %r = call <16 x i8> @llvm.ctlz.v16i8(<16 x i8> %v, i1 false)
  store <16 x i8> %r, ptr %dst, align 1
  ret void
}

define void @ctlz_v4i16(ptr %src, ptr %dst) {
  %v = load <4 x i16>, ptr %src, align 1
  %r = call <4 x i16> @llvm.ctlz.v4i16(<4 x i16> %v, i1 false)
  store <4 x i16> %r, ptr %dst, align 1
  ret void
}

define void @ctlz_v8i16(ptr %src, ptr %dst) {
  %v = load <8 x i16>, ptr %src, align 1
  %r = call <8 x i16> @llvm.ctlz.v8i16(<8 x i16> %v, i1 false)
  store <8 x i16> %r, ptr %dst, align 1
  ret void
}

define void @ctlz_v2i32(ptr %src, ptr %dst) {
  %v = load <2 x i32>, ptr %src, align 1
  %r = call <2 x i32> @llvm.ctlz.v2i32(<2 x i32> %v, i1 false)
  store <2 x i32> %r, ptr %dst, align 1
  ret void
}

define void @ctlz_v4i32(ptr %src, ptr %dst) {
  %v = load <4 x i32>, ptr %src, align 1
  %r = call <4 x i32> @llvm.ctlz.v4i32(<4 x i32> %v, i1 false)
  store <4 x i32> %r, ptr %dst, align 1
  ret void
}

define void @ctlz_v3i32(ptr %src, ptr %dst) {
  %v = load <3 x i32>, ptr %src, align 1
  %r = call <3 x i32> @llvm.ctlz.v3i32(<3 x i32> %v, i1 false)
  store <3 x i32> %r, ptr %dst, align 1
  ret void
}

define void @ctlz_v1i64(ptr %src, ptr %dst) {
  %v = load <1 x i64>, ptr %src, align 1
  %r = call <1 x i64> @llvm.ctlz.v1i64(<1 x i64> %v, i1 false)
  store <1 x i64> %r, ptr %dst, align 1
  ret void
}

define void @ctlz_v2i64(ptr %src, ptr %dst) {
  %v = load <2 x i64>, ptr %src, align 1
  %r = call <2 x i64> @llvm.ctlz.v2i64(<2 x i64> %v, i1 false)
  store <2 x i64> %r, ptr %dst, align 1
  ret void
}

define void @ctlz_v4i64(ptr %src, ptr %dst) {
  %v = load <4 x i64>, ptr %src, align 1
  %r = call <4 x i64> @llvm.ctlz.v4i64(<4 x i64> %v, i1 false)
  store <4 x i64> %r, ptr %dst, align 1
  ret void
}

define void @cttz_v8i8(ptr %src, ptr %dst) {
  %v = load <8 x i8>, ptr %src, align 1
  %r = call <8 x i8> @llvm.cttz.v8i8(<8 x i8> %v, i1 false)
  store <8 x i8> %r, ptr %dst, align 1
  ret void
}

define void @cttz_v16i8(ptr %src, ptr %dst) {
  %v = load <16 x i8>, ptr %src, align 1
  %r = call <16 x i8> @llvm.cttz.v16i8(<16 x i8> %v, i1 false)
  store <16 x i8> %r, ptr %dst, align 1
  ret void
}

define void @cttz_v4i16(ptr %src, ptr %dst) {
  %v = load <4 x i16>, ptr %src, align 1
  %r = call <4 x i16> @llvm.cttz.v4i16(<4 x i16> %v, i1 false)
  store <4 x i16> %r, ptr %dst, align 1
  ret void
}

define void @cttz_v8i16(ptr %src, ptr %dst) {
  %v = load <8 x i16>, ptr %src, align 1
  %r = call <8 x i16> @llvm.cttz.v8i16(<8 x i16> %v, i1 false)
  store <8 x i16> %r, ptr %dst, align 1
  ret void
}

define void @cttz_v2i32(ptr %src, ptr %dst) {
  %v = load <2 x i32>, ptr %src, align 1
  %r = call <2 x i32> @llvm.cttz.v2i32(<2 x i32> %v, i1 false)
  store <2 x i32> %r, ptr %dst, align 1
  ret void
}

define void @cttz_v4i32(ptr %src, ptr %dst) {
  %v = load <4 x i32>, ptr %src, align 1
  %r = call <4 x i32> @llvm.cttz.v4i32(<4 x i32> %v, i1 false)
  store <4 x i32> %r, ptr %dst, align 1
  ret void
}

define void @cttz_v3i32(ptr %src, ptr %dst) {
  %v = load <3 x i32>, ptr %src, align 1
  %r = call <3 x i32> @llvm.cttz.v3i32(<3 x i32> %v, i1 false)
  store <3 x i32> %r, ptr %dst, align 1
  ret void
}

define void @cttz_v1i64(ptr %src, ptr %dst) {
  %v = load <1 x i64>, ptr %src, align 1
  %r = call <1 x i64> @llvm.cttz.v1i64(<1 x i64> %v, i1 false)
  store <1 x i64> %r, ptr %dst, align 1
  ret void
}

define void @cttz_v2i64(ptr %src, ptr %dst) {
  %v = load <2 x i64>, ptr %src, align 1
  %r = call <2 x i64> @llvm.cttz.v2i64(<2 x i64> %v, i1 false)
  store <2 x i64> %r, ptr %dst, align 1
  ret void
}

define void @cttz_v4i64(ptr %src, ptr %dst) {
  %v = load <4 x i64>, ptr %src, align 1
  %r = call <4 x i64> @llvm.cttz.v4i64(<4 x i64> %v, i1 false)
  store <4 x i64> %r, ptr %dst, align 1
  ret void
}
