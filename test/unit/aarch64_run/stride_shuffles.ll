target datalayout = "e-m:e-p270:32:32-p271:32:32-p272:64:64-i8:8:32-i16:16:32-i64:64-i128:128-n32:64-S128-Fn32"
target triple = "aarch64-unknown-linux-gnu"

; Stride shuffles as the loop vectorizer makes them: fields taken out of a
; load (deinterleave) and fields interleaved for a store, strides 2 to 4,
; lanes of 8 to 64 bits, integer and float, D and Q results; one field,
; partial groups, a missing field and poison lanes (selected to zero).
define void @de2_i8_d(ptr %in, ptr %out) {
  %w = load <16 x i8>, ptr %in, align 1
  %f0 = shufflevector <16 x i8> %w, <16 x i8> poison, <8 x i32> <i32 0, i32 2, i32 4, i32 6, i32 8, i32 10, i32 12, i32 14>
  %o0 = getelementptr i8, ptr %out, i64 0
  store <8 x i8> %f0, ptr %o0, align 1
  %f1 = shufflevector <16 x i8> %w, <16 x i8> poison, <8 x i32> <i32 1, i32 3, i32 5, i32 7, i32 9, i32 11, i32 13, i32 15>
  %o1 = getelementptr i8, ptr %out, i64 8
  store <8 x i8> %f1, ptr %o1, align 1
  ret void
}
define void @in2_i8_d(ptr %in, ptr %out) {
  %p0 = getelementptr i8, ptr %in, i64 0
  %s0 = load <8 x i8>, ptr %p0, align 1
  %p1 = getelementptr i8, ptr %in, i64 8
  %s1 = load <8 x i8>, ptr %p1, align 1
  %r = shufflevector <8 x i8> %s0, <8 x i8> %s1, <16 x i32> <i32 0, i32 8, i32 1, i32 9, i32 2, i32 10, i32 3, i32 11, i32 4, i32 12, i32 5, i32 13, i32 6, i32 14, i32 7, i32 15>
  store <16 x i8> %r, ptr %out, align 1
  ret void
}
define void @de2_i8_q(ptr %in, ptr %out) {
  %w = load <32 x i8>, ptr %in, align 1
  %f0 = shufflevector <32 x i8> %w, <32 x i8> poison, <16 x i32> <i32 0, i32 2, i32 4, i32 6, i32 8, i32 10, i32 12, i32 14, i32 16, i32 18, i32 20, i32 22, i32 24, i32 26, i32 28, i32 30>
  %o0 = getelementptr i8, ptr %out, i64 0
  store <16 x i8> %f0, ptr %o0, align 1
  %f1 = shufflevector <32 x i8> %w, <32 x i8> poison, <16 x i32> <i32 1, i32 3, i32 5, i32 7, i32 9, i32 11, i32 13, i32 15, i32 17, i32 19, i32 21, i32 23, i32 25, i32 27, i32 29, i32 31>
  %o1 = getelementptr i8, ptr %out, i64 16
  store <16 x i8> %f1, ptr %o1, align 1
  ret void
}
define void @in2_i8_q(ptr %in, ptr %out) {
  %p0 = getelementptr i8, ptr %in, i64 0
  %s0 = load <16 x i8>, ptr %p0, align 1
  %p1 = getelementptr i8, ptr %in, i64 16
  %s1 = load <16 x i8>, ptr %p1, align 1
  %r = shufflevector <16 x i8> %s0, <16 x i8> %s1, <32 x i32> <i32 0, i32 16, i32 1, i32 17, i32 2, i32 18, i32 3, i32 19, i32 4, i32 20, i32 5, i32 21, i32 6, i32 22, i32 7, i32 23, i32 8, i32 24, i32 9, i32 25, i32 10, i32 26, i32 11, i32 27, i32 12, i32 28, i32 13, i32 29, i32 14, i32 30, i32 15, i32 31>
  store <32 x i8> %r, ptr %out, align 1
  ret void
}
define void @de3_i8_d(ptr %in, ptr %out) {
  %w = load <24 x i8>, ptr %in, align 1
  %f0 = shufflevector <24 x i8> %w, <24 x i8> poison, <8 x i32> <i32 0, i32 3, i32 6, i32 9, i32 12, i32 15, i32 18, i32 21>
  %o0 = getelementptr i8, ptr %out, i64 0
  store <8 x i8> %f0, ptr %o0, align 1
  %f1 = shufflevector <24 x i8> %w, <24 x i8> poison, <8 x i32> <i32 1, i32 4, i32 7, i32 10, i32 13, i32 16, i32 19, i32 22>
  %o1 = getelementptr i8, ptr %out, i64 8
  store <8 x i8> %f1, ptr %o1, align 1
  %f2 = shufflevector <24 x i8> %w, <24 x i8> poison, <8 x i32> <i32 2, i32 5, i32 8, i32 11, i32 14, i32 17, i32 20, i32 23>
  %o2 = getelementptr i8, ptr %out, i64 16
  store <8 x i8> %f2, ptr %o2, align 1
  ret void
}
define void @in3_i8_d(ptr %in, ptr %out) {
  %p0 = getelementptr i8, ptr %in, i64 0
  %s0 = load <8 x i8>, ptr %p0, align 1
  %p1 = getelementptr i8, ptr %in, i64 8
  %s1 = load <8 x i8>, ptr %p1, align 1
  %p2 = getelementptr i8, ptr %in, i64 16
  %s2 = load <8 x i8>, ptr %p2, align 1
  %ab = shufflevector <8 x i8> %s0, <8 x i8> %s1, <16 x i32> <i32 0, i32 1, i32 2, i32 3, i32 4, i32 5, i32 6, i32 7, i32 8, i32 9, i32 10, i32 11, i32 12, i32 13, i32 14, i32 15>
  %cd = shufflevector <8 x i8> %s2, <8 x i8> poison, <16 x i32> <i32 0, i32 1, i32 2, i32 3, i32 4, i32 5, i32 6, i32 7, i32 poison, i32 poison, i32 poison, i32 poison, i32 poison, i32 poison, i32 poison, i32 poison>
  %r = shufflevector <16 x i8> %ab, <16 x i8> %cd, <24 x i32> <i32 0, i32 8, i32 16, i32 1, i32 9, i32 17, i32 2, i32 10, i32 18, i32 3, i32 11, i32 19, i32 4, i32 12, i32 20, i32 5, i32 13, i32 21, i32 6, i32 14, i32 22, i32 7, i32 15, i32 23>
  store <24 x i8> %r, ptr %out, align 1
  ret void
}
define void @de3_i8_q(ptr %in, ptr %out) {
  %w = load <48 x i8>, ptr %in, align 1
  %f0 = shufflevector <48 x i8> %w, <48 x i8> poison, <16 x i32> <i32 0, i32 3, i32 6, i32 9, i32 12, i32 15, i32 18, i32 21, i32 24, i32 27, i32 30, i32 33, i32 36, i32 39, i32 42, i32 45>
  %o0 = getelementptr i8, ptr %out, i64 0
  store <16 x i8> %f0, ptr %o0, align 1
  %f1 = shufflevector <48 x i8> %w, <48 x i8> poison, <16 x i32> <i32 1, i32 4, i32 7, i32 10, i32 13, i32 16, i32 19, i32 22, i32 25, i32 28, i32 31, i32 34, i32 37, i32 40, i32 43, i32 46>
  %o1 = getelementptr i8, ptr %out, i64 16
  store <16 x i8> %f1, ptr %o1, align 1
  %f2 = shufflevector <48 x i8> %w, <48 x i8> poison, <16 x i32> <i32 2, i32 5, i32 8, i32 11, i32 14, i32 17, i32 20, i32 23, i32 26, i32 29, i32 32, i32 35, i32 38, i32 41, i32 44, i32 47>
  %o2 = getelementptr i8, ptr %out, i64 32
  store <16 x i8> %f2, ptr %o2, align 1
  ret void
}
define void @in3_i8_q(ptr %in, ptr %out) {
  %p0 = getelementptr i8, ptr %in, i64 0
  %s0 = load <16 x i8>, ptr %p0, align 1
  %p1 = getelementptr i8, ptr %in, i64 16
  %s1 = load <16 x i8>, ptr %p1, align 1
  %p2 = getelementptr i8, ptr %in, i64 32
  %s2 = load <16 x i8>, ptr %p2, align 1
  %ab = shufflevector <16 x i8> %s0, <16 x i8> %s1, <32 x i32> <i32 0, i32 1, i32 2, i32 3, i32 4, i32 5, i32 6, i32 7, i32 8, i32 9, i32 10, i32 11, i32 12, i32 13, i32 14, i32 15, i32 16, i32 17, i32 18, i32 19, i32 20, i32 21, i32 22, i32 23, i32 24, i32 25, i32 26, i32 27, i32 28, i32 29, i32 30, i32 31>
  %cd = shufflevector <16 x i8> %s2, <16 x i8> poison, <32 x i32> <i32 0, i32 1, i32 2, i32 3, i32 4, i32 5, i32 6, i32 7, i32 8, i32 9, i32 10, i32 11, i32 12, i32 13, i32 14, i32 15, i32 poison, i32 poison, i32 poison, i32 poison, i32 poison, i32 poison, i32 poison, i32 poison, i32 poison, i32 poison, i32 poison, i32 poison, i32 poison, i32 poison, i32 poison, i32 poison>
  %r = shufflevector <32 x i8> %ab, <32 x i8> %cd, <48 x i32> <i32 0, i32 16, i32 32, i32 1, i32 17, i32 33, i32 2, i32 18, i32 34, i32 3, i32 19, i32 35, i32 4, i32 20, i32 36, i32 5, i32 21, i32 37, i32 6, i32 22, i32 38, i32 7, i32 23, i32 39, i32 8, i32 24, i32 40, i32 9, i32 25, i32 41, i32 10, i32 26, i32 42, i32 11, i32 27, i32 43, i32 12, i32 28, i32 44, i32 13, i32 29, i32 45, i32 14, i32 30, i32 46, i32 15, i32 31, i32 47>
  store <48 x i8> %r, ptr %out, align 1
  ret void
}
define void @de4_i8_d(ptr %in, ptr %out) {
  %w = load <32 x i8>, ptr %in, align 1
  %f0 = shufflevector <32 x i8> %w, <32 x i8> poison, <8 x i32> <i32 0, i32 4, i32 8, i32 12, i32 16, i32 20, i32 24, i32 28>
  %o0 = getelementptr i8, ptr %out, i64 0
  store <8 x i8> %f0, ptr %o0, align 1
  %f1 = shufflevector <32 x i8> %w, <32 x i8> poison, <8 x i32> <i32 1, i32 5, i32 9, i32 13, i32 17, i32 21, i32 25, i32 29>
  %o1 = getelementptr i8, ptr %out, i64 8
  store <8 x i8> %f1, ptr %o1, align 1
  %f2 = shufflevector <32 x i8> %w, <32 x i8> poison, <8 x i32> <i32 2, i32 6, i32 10, i32 14, i32 18, i32 22, i32 26, i32 30>
  %o2 = getelementptr i8, ptr %out, i64 16
  store <8 x i8> %f2, ptr %o2, align 1
  %f3 = shufflevector <32 x i8> %w, <32 x i8> poison, <8 x i32> <i32 3, i32 7, i32 11, i32 15, i32 19, i32 23, i32 27, i32 31>
  %o3 = getelementptr i8, ptr %out, i64 24
  store <8 x i8> %f3, ptr %o3, align 1
  ret void
}
define void @in4_i8_d(ptr %in, ptr %out) {
  %p0 = getelementptr i8, ptr %in, i64 0
  %s0 = load <8 x i8>, ptr %p0, align 1
  %p1 = getelementptr i8, ptr %in, i64 8
  %s1 = load <8 x i8>, ptr %p1, align 1
  %p2 = getelementptr i8, ptr %in, i64 16
  %s2 = load <8 x i8>, ptr %p2, align 1
  %p3 = getelementptr i8, ptr %in, i64 24
  %s3 = load <8 x i8>, ptr %p3, align 1
  %ab = shufflevector <8 x i8> %s0, <8 x i8> %s1, <16 x i32> <i32 0, i32 1, i32 2, i32 3, i32 4, i32 5, i32 6, i32 7, i32 8, i32 9, i32 10, i32 11, i32 12, i32 13, i32 14, i32 15>
  %cd = shufflevector <8 x i8> %s2, <8 x i8> %s3, <16 x i32> <i32 0, i32 1, i32 2, i32 3, i32 4, i32 5, i32 6, i32 7, i32 8, i32 9, i32 10, i32 11, i32 12, i32 13, i32 14, i32 15>
  %r = shufflevector <16 x i8> %ab, <16 x i8> %cd, <32 x i32> <i32 0, i32 8, i32 16, i32 24, i32 1, i32 9, i32 17, i32 25, i32 2, i32 10, i32 18, i32 26, i32 3, i32 11, i32 19, i32 27, i32 4, i32 12, i32 20, i32 28, i32 5, i32 13, i32 21, i32 29, i32 6, i32 14, i32 22, i32 30, i32 7, i32 15, i32 23, i32 31>
  store <32 x i8> %r, ptr %out, align 1
  ret void
}
define void @de4_i8_q(ptr %in, ptr %out) {
  %w = load <64 x i8>, ptr %in, align 1
  %f0 = shufflevector <64 x i8> %w, <64 x i8> poison, <16 x i32> <i32 0, i32 4, i32 8, i32 12, i32 16, i32 20, i32 24, i32 28, i32 32, i32 36, i32 40, i32 44, i32 48, i32 52, i32 56, i32 60>
  %o0 = getelementptr i8, ptr %out, i64 0
  store <16 x i8> %f0, ptr %o0, align 1
  %f1 = shufflevector <64 x i8> %w, <64 x i8> poison, <16 x i32> <i32 1, i32 5, i32 9, i32 13, i32 17, i32 21, i32 25, i32 29, i32 33, i32 37, i32 41, i32 45, i32 49, i32 53, i32 57, i32 61>
  %o1 = getelementptr i8, ptr %out, i64 16
  store <16 x i8> %f1, ptr %o1, align 1
  %f2 = shufflevector <64 x i8> %w, <64 x i8> poison, <16 x i32> <i32 2, i32 6, i32 10, i32 14, i32 18, i32 22, i32 26, i32 30, i32 34, i32 38, i32 42, i32 46, i32 50, i32 54, i32 58, i32 62>
  %o2 = getelementptr i8, ptr %out, i64 32
  store <16 x i8> %f2, ptr %o2, align 1
  %f3 = shufflevector <64 x i8> %w, <64 x i8> poison, <16 x i32> <i32 3, i32 7, i32 11, i32 15, i32 19, i32 23, i32 27, i32 31, i32 35, i32 39, i32 43, i32 47, i32 51, i32 55, i32 59, i32 63>
  %o3 = getelementptr i8, ptr %out, i64 48
  store <16 x i8> %f3, ptr %o3, align 1
  ret void
}
define void @in4_i8_q(ptr %in, ptr %out) {
  %p0 = getelementptr i8, ptr %in, i64 0
  %s0 = load <16 x i8>, ptr %p0, align 1
  %p1 = getelementptr i8, ptr %in, i64 16
  %s1 = load <16 x i8>, ptr %p1, align 1
  %p2 = getelementptr i8, ptr %in, i64 32
  %s2 = load <16 x i8>, ptr %p2, align 1
  %p3 = getelementptr i8, ptr %in, i64 48
  %s3 = load <16 x i8>, ptr %p3, align 1
  %ab = shufflevector <16 x i8> %s0, <16 x i8> %s1, <32 x i32> <i32 0, i32 1, i32 2, i32 3, i32 4, i32 5, i32 6, i32 7, i32 8, i32 9, i32 10, i32 11, i32 12, i32 13, i32 14, i32 15, i32 16, i32 17, i32 18, i32 19, i32 20, i32 21, i32 22, i32 23, i32 24, i32 25, i32 26, i32 27, i32 28, i32 29, i32 30, i32 31>
  %cd = shufflevector <16 x i8> %s2, <16 x i8> %s3, <32 x i32> <i32 0, i32 1, i32 2, i32 3, i32 4, i32 5, i32 6, i32 7, i32 8, i32 9, i32 10, i32 11, i32 12, i32 13, i32 14, i32 15, i32 16, i32 17, i32 18, i32 19, i32 20, i32 21, i32 22, i32 23, i32 24, i32 25, i32 26, i32 27, i32 28, i32 29, i32 30, i32 31>
  %r = shufflevector <32 x i8> %ab, <32 x i8> %cd, <64 x i32> <i32 0, i32 16, i32 32, i32 48, i32 1, i32 17, i32 33, i32 49, i32 2, i32 18, i32 34, i32 50, i32 3, i32 19, i32 35, i32 51, i32 4, i32 20, i32 36, i32 52, i32 5, i32 21, i32 37, i32 53, i32 6, i32 22, i32 38, i32 54, i32 7, i32 23, i32 39, i32 55, i32 8, i32 24, i32 40, i32 56, i32 9, i32 25, i32 41, i32 57, i32 10, i32 26, i32 42, i32 58, i32 11, i32 27, i32 43, i32 59, i32 12, i32 28, i32 44, i32 60, i32 13, i32 29, i32 45, i32 61, i32 14, i32 30, i32 46, i32 62, i32 15, i32 31, i32 47, i32 63>
  store <64 x i8> %r, ptr %out, align 1
  ret void
}
define void @de2_i16_d(ptr %in, ptr %out) {
  %w = load <8 x i16>, ptr %in, align 1
  %f0 = shufflevector <8 x i16> %w, <8 x i16> poison, <4 x i32> <i32 0, i32 2, i32 4, i32 6>
  %o0 = getelementptr i8, ptr %out, i64 0
  store <4 x i16> %f0, ptr %o0, align 1
  %f1 = shufflevector <8 x i16> %w, <8 x i16> poison, <4 x i32> <i32 1, i32 3, i32 5, i32 7>
  %o1 = getelementptr i8, ptr %out, i64 8
  store <4 x i16> %f1, ptr %o1, align 1
  ret void
}
define void @in2_i16_d(ptr %in, ptr %out) {
  %p0 = getelementptr i8, ptr %in, i64 0
  %s0 = load <4 x i16>, ptr %p0, align 1
  %p1 = getelementptr i8, ptr %in, i64 8
  %s1 = load <4 x i16>, ptr %p1, align 1
  %r = shufflevector <4 x i16> %s0, <4 x i16> %s1, <8 x i32> <i32 0, i32 4, i32 1, i32 5, i32 2, i32 6, i32 3, i32 7>
  store <8 x i16> %r, ptr %out, align 1
  ret void
}
define void @de2_i16_q(ptr %in, ptr %out) {
  %w = load <16 x i16>, ptr %in, align 1
  %f0 = shufflevector <16 x i16> %w, <16 x i16> poison, <8 x i32> <i32 0, i32 2, i32 4, i32 6, i32 8, i32 10, i32 12, i32 14>
  %o0 = getelementptr i8, ptr %out, i64 0
  store <8 x i16> %f0, ptr %o0, align 1
  %f1 = shufflevector <16 x i16> %w, <16 x i16> poison, <8 x i32> <i32 1, i32 3, i32 5, i32 7, i32 9, i32 11, i32 13, i32 15>
  %o1 = getelementptr i8, ptr %out, i64 16
  store <8 x i16> %f1, ptr %o1, align 1
  ret void
}
define void @in2_i16_q(ptr %in, ptr %out) {
  %p0 = getelementptr i8, ptr %in, i64 0
  %s0 = load <8 x i16>, ptr %p0, align 1
  %p1 = getelementptr i8, ptr %in, i64 16
  %s1 = load <8 x i16>, ptr %p1, align 1
  %r = shufflevector <8 x i16> %s0, <8 x i16> %s1, <16 x i32> <i32 0, i32 8, i32 1, i32 9, i32 2, i32 10, i32 3, i32 11, i32 4, i32 12, i32 5, i32 13, i32 6, i32 14, i32 7, i32 15>
  store <16 x i16> %r, ptr %out, align 1
  ret void
}
define void @de3_i16_d(ptr %in, ptr %out) {
  %w = load <12 x i16>, ptr %in, align 1
  %f0 = shufflevector <12 x i16> %w, <12 x i16> poison, <4 x i32> <i32 0, i32 3, i32 6, i32 9>
  %o0 = getelementptr i8, ptr %out, i64 0
  store <4 x i16> %f0, ptr %o0, align 1
  %f1 = shufflevector <12 x i16> %w, <12 x i16> poison, <4 x i32> <i32 1, i32 4, i32 7, i32 10>
  %o1 = getelementptr i8, ptr %out, i64 8
  store <4 x i16> %f1, ptr %o1, align 1
  %f2 = shufflevector <12 x i16> %w, <12 x i16> poison, <4 x i32> <i32 2, i32 5, i32 8, i32 11>
  %o2 = getelementptr i8, ptr %out, i64 16
  store <4 x i16> %f2, ptr %o2, align 1
  ret void
}
define void @in3_i16_d(ptr %in, ptr %out) {
  %p0 = getelementptr i8, ptr %in, i64 0
  %s0 = load <4 x i16>, ptr %p0, align 1
  %p1 = getelementptr i8, ptr %in, i64 8
  %s1 = load <4 x i16>, ptr %p1, align 1
  %p2 = getelementptr i8, ptr %in, i64 16
  %s2 = load <4 x i16>, ptr %p2, align 1
  %ab = shufflevector <4 x i16> %s0, <4 x i16> %s1, <8 x i32> <i32 0, i32 1, i32 2, i32 3, i32 4, i32 5, i32 6, i32 7>
  %cd = shufflevector <4 x i16> %s2, <4 x i16> poison, <8 x i32> <i32 0, i32 1, i32 2, i32 3, i32 poison, i32 poison, i32 poison, i32 poison>
  %r = shufflevector <8 x i16> %ab, <8 x i16> %cd, <12 x i32> <i32 0, i32 4, i32 8, i32 1, i32 5, i32 9, i32 2, i32 6, i32 10, i32 3, i32 7, i32 11>
  store <12 x i16> %r, ptr %out, align 1
  ret void
}
define void @de3_i16_q(ptr %in, ptr %out) {
  %w = load <24 x i16>, ptr %in, align 1
  %f0 = shufflevector <24 x i16> %w, <24 x i16> poison, <8 x i32> <i32 0, i32 3, i32 6, i32 9, i32 12, i32 15, i32 18, i32 21>
  %o0 = getelementptr i8, ptr %out, i64 0
  store <8 x i16> %f0, ptr %o0, align 1
  %f1 = shufflevector <24 x i16> %w, <24 x i16> poison, <8 x i32> <i32 1, i32 4, i32 7, i32 10, i32 13, i32 16, i32 19, i32 22>
  %o1 = getelementptr i8, ptr %out, i64 16
  store <8 x i16> %f1, ptr %o1, align 1
  %f2 = shufflevector <24 x i16> %w, <24 x i16> poison, <8 x i32> <i32 2, i32 5, i32 8, i32 11, i32 14, i32 17, i32 20, i32 23>
  %o2 = getelementptr i8, ptr %out, i64 32
  store <8 x i16> %f2, ptr %o2, align 1
  ret void
}
define void @in3_i16_q(ptr %in, ptr %out) {
  %p0 = getelementptr i8, ptr %in, i64 0
  %s0 = load <8 x i16>, ptr %p0, align 1
  %p1 = getelementptr i8, ptr %in, i64 16
  %s1 = load <8 x i16>, ptr %p1, align 1
  %p2 = getelementptr i8, ptr %in, i64 32
  %s2 = load <8 x i16>, ptr %p2, align 1
  %ab = shufflevector <8 x i16> %s0, <8 x i16> %s1, <16 x i32> <i32 0, i32 1, i32 2, i32 3, i32 4, i32 5, i32 6, i32 7, i32 8, i32 9, i32 10, i32 11, i32 12, i32 13, i32 14, i32 15>
  %cd = shufflevector <8 x i16> %s2, <8 x i16> poison, <16 x i32> <i32 0, i32 1, i32 2, i32 3, i32 4, i32 5, i32 6, i32 7, i32 poison, i32 poison, i32 poison, i32 poison, i32 poison, i32 poison, i32 poison, i32 poison>
  %r = shufflevector <16 x i16> %ab, <16 x i16> %cd, <24 x i32> <i32 0, i32 8, i32 16, i32 1, i32 9, i32 17, i32 2, i32 10, i32 18, i32 3, i32 11, i32 19, i32 4, i32 12, i32 20, i32 5, i32 13, i32 21, i32 6, i32 14, i32 22, i32 7, i32 15, i32 23>
  store <24 x i16> %r, ptr %out, align 1
  ret void
}
define void @de4_i16_d(ptr %in, ptr %out) {
  %w = load <16 x i16>, ptr %in, align 1
  %f0 = shufflevector <16 x i16> %w, <16 x i16> poison, <4 x i32> <i32 0, i32 4, i32 8, i32 12>
  %o0 = getelementptr i8, ptr %out, i64 0
  store <4 x i16> %f0, ptr %o0, align 1
  %f1 = shufflevector <16 x i16> %w, <16 x i16> poison, <4 x i32> <i32 1, i32 5, i32 9, i32 13>
  %o1 = getelementptr i8, ptr %out, i64 8
  store <4 x i16> %f1, ptr %o1, align 1
  %f2 = shufflevector <16 x i16> %w, <16 x i16> poison, <4 x i32> <i32 2, i32 6, i32 10, i32 14>
  %o2 = getelementptr i8, ptr %out, i64 16
  store <4 x i16> %f2, ptr %o2, align 1
  %f3 = shufflevector <16 x i16> %w, <16 x i16> poison, <4 x i32> <i32 3, i32 7, i32 11, i32 15>
  %o3 = getelementptr i8, ptr %out, i64 24
  store <4 x i16> %f3, ptr %o3, align 1
  ret void
}
define void @in4_i16_d(ptr %in, ptr %out) {
  %p0 = getelementptr i8, ptr %in, i64 0
  %s0 = load <4 x i16>, ptr %p0, align 1
  %p1 = getelementptr i8, ptr %in, i64 8
  %s1 = load <4 x i16>, ptr %p1, align 1
  %p2 = getelementptr i8, ptr %in, i64 16
  %s2 = load <4 x i16>, ptr %p2, align 1
  %p3 = getelementptr i8, ptr %in, i64 24
  %s3 = load <4 x i16>, ptr %p3, align 1
  %ab = shufflevector <4 x i16> %s0, <4 x i16> %s1, <8 x i32> <i32 0, i32 1, i32 2, i32 3, i32 4, i32 5, i32 6, i32 7>
  %cd = shufflevector <4 x i16> %s2, <4 x i16> %s3, <8 x i32> <i32 0, i32 1, i32 2, i32 3, i32 4, i32 5, i32 6, i32 7>
  %r = shufflevector <8 x i16> %ab, <8 x i16> %cd, <16 x i32> <i32 0, i32 4, i32 8, i32 12, i32 1, i32 5, i32 9, i32 13, i32 2, i32 6, i32 10, i32 14, i32 3, i32 7, i32 11, i32 15>
  store <16 x i16> %r, ptr %out, align 1
  ret void
}
define void @de4_i16_q(ptr %in, ptr %out) {
  %w = load <32 x i16>, ptr %in, align 1
  %f0 = shufflevector <32 x i16> %w, <32 x i16> poison, <8 x i32> <i32 0, i32 4, i32 8, i32 12, i32 16, i32 20, i32 24, i32 28>
  %o0 = getelementptr i8, ptr %out, i64 0
  store <8 x i16> %f0, ptr %o0, align 1
  %f1 = shufflevector <32 x i16> %w, <32 x i16> poison, <8 x i32> <i32 1, i32 5, i32 9, i32 13, i32 17, i32 21, i32 25, i32 29>
  %o1 = getelementptr i8, ptr %out, i64 16
  store <8 x i16> %f1, ptr %o1, align 1
  %f2 = shufflevector <32 x i16> %w, <32 x i16> poison, <8 x i32> <i32 2, i32 6, i32 10, i32 14, i32 18, i32 22, i32 26, i32 30>
  %o2 = getelementptr i8, ptr %out, i64 32
  store <8 x i16> %f2, ptr %o2, align 1
  %f3 = shufflevector <32 x i16> %w, <32 x i16> poison, <8 x i32> <i32 3, i32 7, i32 11, i32 15, i32 19, i32 23, i32 27, i32 31>
  %o3 = getelementptr i8, ptr %out, i64 48
  store <8 x i16> %f3, ptr %o3, align 1
  ret void
}
define void @in4_i16_q(ptr %in, ptr %out) {
  %p0 = getelementptr i8, ptr %in, i64 0
  %s0 = load <8 x i16>, ptr %p0, align 1
  %p1 = getelementptr i8, ptr %in, i64 16
  %s1 = load <8 x i16>, ptr %p1, align 1
  %p2 = getelementptr i8, ptr %in, i64 32
  %s2 = load <8 x i16>, ptr %p2, align 1
  %p3 = getelementptr i8, ptr %in, i64 48
  %s3 = load <8 x i16>, ptr %p3, align 1
  %ab = shufflevector <8 x i16> %s0, <8 x i16> %s1, <16 x i32> <i32 0, i32 1, i32 2, i32 3, i32 4, i32 5, i32 6, i32 7, i32 8, i32 9, i32 10, i32 11, i32 12, i32 13, i32 14, i32 15>
  %cd = shufflevector <8 x i16> %s2, <8 x i16> %s3, <16 x i32> <i32 0, i32 1, i32 2, i32 3, i32 4, i32 5, i32 6, i32 7, i32 8, i32 9, i32 10, i32 11, i32 12, i32 13, i32 14, i32 15>
  %r = shufflevector <16 x i16> %ab, <16 x i16> %cd, <32 x i32> <i32 0, i32 8, i32 16, i32 24, i32 1, i32 9, i32 17, i32 25, i32 2, i32 10, i32 18, i32 26, i32 3, i32 11, i32 19, i32 27, i32 4, i32 12, i32 20, i32 28, i32 5, i32 13, i32 21, i32 29, i32 6, i32 14, i32 22, i32 30, i32 7, i32 15, i32 23, i32 31>
  store <32 x i16> %r, ptr %out, align 1
  ret void
}
define void @de2_i32_d(ptr %in, ptr %out) {
  %w = load <4 x i32>, ptr %in, align 1
  %f0 = shufflevector <4 x i32> %w, <4 x i32> poison, <2 x i32> <i32 0, i32 2>
  %o0 = getelementptr i8, ptr %out, i64 0
  store <2 x i32> %f0, ptr %o0, align 1
  %f1 = shufflevector <4 x i32> %w, <4 x i32> poison, <2 x i32> <i32 1, i32 3>
  %o1 = getelementptr i8, ptr %out, i64 8
  store <2 x i32> %f1, ptr %o1, align 1
  ret void
}
define void @in2_i32_d(ptr %in, ptr %out) {
  %p0 = getelementptr i8, ptr %in, i64 0
  %s0 = load <2 x i32>, ptr %p0, align 1
  %p1 = getelementptr i8, ptr %in, i64 8
  %s1 = load <2 x i32>, ptr %p1, align 1
  %r = shufflevector <2 x i32> %s0, <2 x i32> %s1, <4 x i32> <i32 0, i32 2, i32 1, i32 3>
  store <4 x i32> %r, ptr %out, align 1
  ret void
}
define void @de2_i32_q(ptr %in, ptr %out) {
  %w = load <8 x i32>, ptr %in, align 1
  %f0 = shufflevector <8 x i32> %w, <8 x i32> poison, <4 x i32> <i32 0, i32 2, i32 4, i32 6>
  %o0 = getelementptr i8, ptr %out, i64 0
  store <4 x i32> %f0, ptr %o0, align 1
  %f1 = shufflevector <8 x i32> %w, <8 x i32> poison, <4 x i32> <i32 1, i32 3, i32 5, i32 7>
  %o1 = getelementptr i8, ptr %out, i64 16
  store <4 x i32> %f1, ptr %o1, align 1
  ret void
}
define void @in2_i32_q(ptr %in, ptr %out) {
  %p0 = getelementptr i8, ptr %in, i64 0
  %s0 = load <4 x i32>, ptr %p0, align 1
  %p1 = getelementptr i8, ptr %in, i64 16
  %s1 = load <4 x i32>, ptr %p1, align 1
  %r = shufflevector <4 x i32> %s0, <4 x i32> %s1, <8 x i32> <i32 0, i32 4, i32 1, i32 5, i32 2, i32 6, i32 3, i32 7>
  store <8 x i32> %r, ptr %out, align 1
  ret void
}
define void @de3_i32_d(ptr %in, ptr %out) {
  %w = load <6 x i32>, ptr %in, align 1
  %f0 = shufflevector <6 x i32> %w, <6 x i32> poison, <2 x i32> <i32 0, i32 3>
  %o0 = getelementptr i8, ptr %out, i64 0
  store <2 x i32> %f0, ptr %o0, align 1
  %f1 = shufflevector <6 x i32> %w, <6 x i32> poison, <2 x i32> <i32 1, i32 4>
  %o1 = getelementptr i8, ptr %out, i64 8
  store <2 x i32> %f1, ptr %o1, align 1
  %f2 = shufflevector <6 x i32> %w, <6 x i32> poison, <2 x i32> <i32 2, i32 5>
  %o2 = getelementptr i8, ptr %out, i64 16
  store <2 x i32> %f2, ptr %o2, align 1
  ret void
}
define void @in3_i32_d(ptr %in, ptr %out) {
  %p0 = getelementptr i8, ptr %in, i64 0
  %s0 = load <2 x i32>, ptr %p0, align 1
  %p1 = getelementptr i8, ptr %in, i64 8
  %s1 = load <2 x i32>, ptr %p1, align 1
  %p2 = getelementptr i8, ptr %in, i64 16
  %s2 = load <2 x i32>, ptr %p2, align 1
  %ab = shufflevector <2 x i32> %s0, <2 x i32> %s1, <4 x i32> <i32 0, i32 1, i32 2, i32 3>
  %cd = shufflevector <2 x i32> %s2, <2 x i32> poison, <4 x i32> <i32 0, i32 1, i32 poison, i32 poison>
  %r = shufflevector <4 x i32> %ab, <4 x i32> %cd, <6 x i32> <i32 0, i32 2, i32 4, i32 1, i32 3, i32 5>
  store <6 x i32> %r, ptr %out, align 1
  ret void
}
define void @de3_i32_q(ptr %in, ptr %out) {
  %w = load <12 x i32>, ptr %in, align 1
  %f0 = shufflevector <12 x i32> %w, <12 x i32> poison, <4 x i32> <i32 0, i32 3, i32 6, i32 9>
  %o0 = getelementptr i8, ptr %out, i64 0
  store <4 x i32> %f0, ptr %o0, align 1
  %f1 = shufflevector <12 x i32> %w, <12 x i32> poison, <4 x i32> <i32 1, i32 4, i32 7, i32 10>
  %o1 = getelementptr i8, ptr %out, i64 16
  store <4 x i32> %f1, ptr %o1, align 1
  %f2 = shufflevector <12 x i32> %w, <12 x i32> poison, <4 x i32> <i32 2, i32 5, i32 8, i32 11>
  %o2 = getelementptr i8, ptr %out, i64 32
  store <4 x i32> %f2, ptr %o2, align 1
  ret void
}
define void @in3_i32_q(ptr %in, ptr %out) {
  %p0 = getelementptr i8, ptr %in, i64 0
  %s0 = load <4 x i32>, ptr %p0, align 1
  %p1 = getelementptr i8, ptr %in, i64 16
  %s1 = load <4 x i32>, ptr %p1, align 1
  %p2 = getelementptr i8, ptr %in, i64 32
  %s2 = load <4 x i32>, ptr %p2, align 1
  %ab = shufflevector <4 x i32> %s0, <4 x i32> %s1, <8 x i32> <i32 0, i32 1, i32 2, i32 3, i32 4, i32 5, i32 6, i32 7>
  %cd = shufflevector <4 x i32> %s2, <4 x i32> poison, <8 x i32> <i32 0, i32 1, i32 2, i32 3, i32 poison, i32 poison, i32 poison, i32 poison>
  %r = shufflevector <8 x i32> %ab, <8 x i32> %cd, <12 x i32> <i32 0, i32 4, i32 8, i32 1, i32 5, i32 9, i32 2, i32 6, i32 10, i32 3, i32 7, i32 11>
  store <12 x i32> %r, ptr %out, align 1
  ret void
}
define void @de4_i32_d(ptr %in, ptr %out) {
  %w = load <8 x i32>, ptr %in, align 1
  %f0 = shufflevector <8 x i32> %w, <8 x i32> poison, <2 x i32> <i32 0, i32 4>
  %o0 = getelementptr i8, ptr %out, i64 0
  store <2 x i32> %f0, ptr %o0, align 1
  %f1 = shufflevector <8 x i32> %w, <8 x i32> poison, <2 x i32> <i32 1, i32 5>
  %o1 = getelementptr i8, ptr %out, i64 8
  store <2 x i32> %f1, ptr %o1, align 1
  %f2 = shufflevector <8 x i32> %w, <8 x i32> poison, <2 x i32> <i32 2, i32 6>
  %o2 = getelementptr i8, ptr %out, i64 16
  store <2 x i32> %f2, ptr %o2, align 1
  %f3 = shufflevector <8 x i32> %w, <8 x i32> poison, <2 x i32> <i32 3, i32 7>
  %o3 = getelementptr i8, ptr %out, i64 24
  store <2 x i32> %f3, ptr %o3, align 1
  ret void
}
define void @in4_i32_d(ptr %in, ptr %out) {
  %p0 = getelementptr i8, ptr %in, i64 0
  %s0 = load <2 x i32>, ptr %p0, align 1
  %p1 = getelementptr i8, ptr %in, i64 8
  %s1 = load <2 x i32>, ptr %p1, align 1
  %p2 = getelementptr i8, ptr %in, i64 16
  %s2 = load <2 x i32>, ptr %p2, align 1
  %p3 = getelementptr i8, ptr %in, i64 24
  %s3 = load <2 x i32>, ptr %p3, align 1
  %ab = shufflevector <2 x i32> %s0, <2 x i32> %s1, <4 x i32> <i32 0, i32 1, i32 2, i32 3>
  %cd = shufflevector <2 x i32> %s2, <2 x i32> %s3, <4 x i32> <i32 0, i32 1, i32 2, i32 3>
  %r = shufflevector <4 x i32> %ab, <4 x i32> %cd, <8 x i32> <i32 0, i32 2, i32 4, i32 6, i32 1, i32 3, i32 5, i32 7>
  store <8 x i32> %r, ptr %out, align 1
  ret void
}
define void @de4_i32_q(ptr %in, ptr %out) {
  %w = load <16 x i32>, ptr %in, align 1
  %f0 = shufflevector <16 x i32> %w, <16 x i32> poison, <4 x i32> <i32 0, i32 4, i32 8, i32 12>
  %o0 = getelementptr i8, ptr %out, i64 0
  store <4 x i32> %f0, ptr %o0, align 1
  %f1 = shufflevector <16 x i32> %w, <16 x i32> poison, <4 x i32> <i32 1, i32 5, i32 9, i32 13>
  %o1 = getelementptr i8, ptr %out, i64 16
  store <4 x i32> %f1, ptr %o1, align 1
  %f2 = shufflevector <16 x i32> %w, <16 x i32> poison, <4 x i32> <i32 2, i32 6, i32 10, i32 14>
  %o2 = getelementptr i8, ptr %out, i64 32
  store <4 x i32> %f2, ptr %o2, align 1
  %f3 = shufflevector <16 x i32> %w, <16 x i32> poison, <4 x i32> <i32 3, i32 7, i32 11, i32 15>
  %o3 = getelementptr i8, ptr %out, i64 48
  store <4 x i32> %f3, ptr %o3, align 1
  ret void
}
define void @in4_i32_q(ptr %in, ptr %out) {
  %p0 = getelementptr i8, ptr %in, i64 0
  %s0 = load <4 x i32>, ptr %p0, align 1
  %p1 = getelementptr i8, ptr %in, i64 16
  %s1 = load <4 x i32>, ptr %p1, align 1
  %p2 = getelementptr i8, ptr %in, i64 32
  %s2 = load <4 x i32>, ptr %p2, align 1
  %p3 = getelementptr i8, ptr %in, i64 48
  %s3 = load <4 x i32>, ptr %p3, align 1
  %ab = shufflevector <4 x i32> %s0, <4 x i32> %s1, <8 x i32> <i32 0, i32 1, i32 2, i32 3, i32 4, i32 5, i32 6, i32 7>
  %cd = shufflevector <4 x i32> %s2, <4 x i32> %s3, <8 x i32> <i32 0, i32 1, i32 2, i32 3, i32 4, i32 5, i32 6, i32 7>
  %r = shufflevector <8 x i32> %ab, <8 x i32> %cd, <16 x i32> <i32 0, i32 4, i32 8, i32 12, i32 1, i32 5, i32 9, i32 13, i32 2, i32 6, i32 10, i32 14, i32 3, i32 7, i32 11, i32 15>
  store <16 x i32> %r, ptr %out, align 1
  ret void
}
define void @de2_i64_q(ptr %in, ptr %out) {
  %w = load <4 x i64>, ptr %in, align 1
  %f0 = shufflevector <4 x i64> %w, <4 x i64> poison, <2 x i32> <i32 0, i32 2>
  %o0 = getelementptr i8, ptr %out, i64 0
  store <2 x i64> %f0, ptr %o0, align 1
  %f1 = shufflevector <4 x i64> %w, <4 x i64> poison, <2 x i32> <i32 1, i32 3>
  %o1 = getelementptr i8, ptr %out, i64 16
  store <2 x i64> %f1, ptr %o1, align 1
  ret void
}
define void @in2_i64_q(ptr %in, ptr %out) {
  %p0 = getelementptr i8, ptr %in, i64 0
  %s0 = load <2 x i64>, ptr %p0, align 1
  %p1 = getelementptr i8, ptr %in, i64 16
  %s1 = load <2 x i64>, ptr %p1, align 1
  %r = shufflevector <2 x i64> %s0, <2 x i64> %s1, <4 x i32> <i32 0, i32 2, i32 1, i32 3>
  store <4 x i64> %r, ptr %out, align 1
  ret void
}
define void @de3_i64_q(ptr %in, ptr %out) {
  %w = load <6 x i64>, ptr %in, align 1
  %f0 = shufflevector <6 x i64> %w, <6 x i64> poison, <2 x i32> <i32 0, i32 3>
  %o0 = getelementptr i8, ptr %out, i64 0
  store <2 x i64> %f0, ptr %o0, align 1
  %f1 = shufflevector <6 x i64> %w, <6 x i64> poison, <2 x i32> <i32 1, i32 4>
  %o1 = getelementptr i8, ptr %out, i64 16
  store <2 x i64> %f1, ptr %o1, align 1
  %f2 = shufflevector <6 x i64> %w, <6 x i64> poison, <2 x i32> <i32 2, i32 5>
  %o2 = getelementptr i8, ptr %out, i64 32
  store <2 x i64> %f2, ptr %o2, align 1
  ret void
}
define void @in3_i64_q(ptr %in, ptr %out) {
  %p0 = getelementptr i8, ptr %in, i64 0
  %s0 = load <2 x i64>, ptr %p0, align 1
  %p1 = getelementptr i8, ptr %in, i64 16
  %s1 = load <2 x i64>, ptr %p1, align 1
  %p2 = getelementptr i8, ptr %in, i64 32
  %s2 = load <2 x i64>, ptr %p2, align 1
  %ab = shufflevector <2 x i64> %s0, <2 x i64> %s1, <4 x i32> <i32 0, i32 1, i32 2, i32 3>
  %cd = shufflevector <2 x i64> %s2, <2 x i64> poison, <4 x i32> <i32 0, i32 1, i32 poison, i32 poison>
  %r = shufflevector <4 x i64> %ab, <4 x i64> %cd, <6 x i32> <i32 0, i32 2, i32 4, i32 1, i32 3, i32 5>
  store <6 x i64> %r, ptr %out, align 1
  ret void
}
define void @de4_i64_q(ptr %in, ptr %out) {
  %w = load <8 x i64>, ptr %in, align 1
  %f0 = shufflevector <8 x i64> %w, <8 x i64> poison, <2 x i32> <i32 0, i32 4>
  %o0 = getelementptr i8, ptr %out, i64 0
  store <2 x i64> %f0, ptr %o0, align 1
  %f1 = shufflevector <8 x i64> %w, <8 x i64> poison, <2 x i32> <i32 1, i32 5>
  %o1 = getelementptr i8, ptr %out, i64 16
  store <2 x i64> %f1, ptr %o1, align 1
  %f2 = shufflevector <8 x i64> %w, <8 x i64> poison, <2 x i32> <i32 2, i32 6>
  %o2 = getelementptr i8, ptr %out, i64 32
  store <2 x i64> %f2, ptr %o2, align 1
  %f3 = shufflevector <8 x i64> %w, <8 x i64> poison, <2 x i32> <i32 3, i32 7>
  %o3 = getelementptr i8, ptr %out, i64 48
  store <2 x i64> %f3, ptr %o3, align 1
  ret void
}
define void @in4_i64_q(ptr %in, ptr %out) {
  %p0 = getelementptr i8, ptr %in, i64 0
  %s0 = load <2 x i64>, ptr %p0, align 1
  %p1 = getelementptr i8, ptr %in, i64 16
  %s1 = load <2 x i64>, ptr %p1, align 1
  %p2 = getelementptr i8, ptr %in, i64 32
  %s2 = load <2 x i64>, ptr %p2, align 1
  %p3 = getelementptr i8, ptr %in, i64 48
  %s3 = load <2 x i64>, ptr %p3, align 1
  %ab = shufflevector <2 x i64> %s0, <2 x i64> %s1, <4 x i32> <i32 0, i32 1, i32 2, i32 3>
  %cd = shufflevector <2 x i64> %s2, <2 x i64> %s3, <4 x i32> <i32 0, i32 1, i32 2, i32 3>
  %r = shufflevector <4 x i64> %ab, <4 x i64> %cd, <8 x i32> <i32 0, i32 2, i32 4, i32 6, i32 1, i32 3, i32 5, i32 7>
  store <8 x i64> %r, ptr %out, align 1
  ret void
}
define void @de2_float_d(ptr %in, ptr %out) {
  %w = load <4 x float>, ptr %in, align 1
  %f0 = shufflevector <4 x float> %w, <4 x float> poison, <2 x i32> <i32 0, i32 2>
  %o0 = getelementptr i8, ptr %out, i64 0
  store <2 x float> %f0, ptr %o0, align 1
  %f1 = shufflevector <4 x float> %w, <4 x float> poison, <2 x i32> <i32 1, i32 3>
  %o1 = getelementptr i8, ptr %out, i64 8
  store <2 x float> %f1, ptr %o1, align 1
  ret void
}
define void @in2_float_d(ptr %in, ptr %out) {
  %p0 = getelementptr i8, ptr %in, i64 0
  %s0 = load <2 x float>, ptr %p0, align 1
  %p1 = getelementptr i8, ptr %in, i64 8
  %s1 = load <2 x float>, ptr %p1, align 1
  %r = shufflevector <2 x float> %s0, <2 x float> %s1, <4 x i32> <i32 0, i32 2, i32 1, i32 3>
  store <4 x float> %r, ptr %out, align 1
  ret void
}
define void @de2_float_q(ptr %in, ptr %out) {
  %w = load <8 x float>, ptr %in, align 1
  %f0 = shufflevector <8 x float> %w, <8 x float> poison, <4 x i32> <i32 0, i32 2, i32 4, i32 6>
  %o0 = getelementptr i8, ptr %out, i64 0
  store <4 x float> %f0, ptr %o0, align 1
  %f1 = shufflevector <8 x float> %w, <8 x float> poison, <4 x i32> <i32 1, i32 3, i32 5, i32 7>
  %o1 = getelementptr i8, ptr %out, i64 16
  store <4 x float> %f1, ptr %o1, align 1
  ret void
}
define void @in2_float_q(ptr %in, ptr %out) {
  %p0 = getelementptr i8, ptr %in, i64 0
  %s0 = load <4 x float>, ptr %p0, align 1
  %p1 = getelementptr i8, ptr %in, i64 16
  %s1 = load <4 x float>, ptr %p1, align 1
  %r = shufflevector <4 x float> %s0, <4 x float> %s1, <8 x i32> <i32 0, i32 4, i32 1, i32 5, i32 2, i32 6, i32 3, i32 7>
  store <8 x float> %r, ptr %out, align 1
  ret void
}
define void @de3_float_d(ptr %in, ptr %out) {
  %w = load <6 x float>, ptr %in, align 1
  %f0 = shufflevector <6 x float> %w, <6 x float> poison, <2 x i32> <i32 0, i32 3>
  %o0 = getelementptr i8, ptr %out, i64 0
  store <2 x float> %f0, ptr %o0, align 1
  %f1 = shufflevector <6 x float> %w, <6 x float> poison, <2 x i32> <i32 1, i32 4>
  %o1 = getelementptr i8, ptr %out, i64 8
  store <2 x float> %f1, ptr %o1, align 1
  %f2 = shufflevector <6 x float> %w, <6 x float> poison, <2 x i32> <i32 2, i32 5>
  %o2 = getelementptr i8, ptr %out, i64 16
  store <2 x float> %f2, ptr %o2, align 1
  ret void
}
define void @in3_float_d(ptr %in, ptr %out) {
  %p0 = getelementptr i8, ptr %in, i64 0
  %s0 = load <2 x float>, ptr %p0, align 1
  %p1 = getelementptr i8, ptr %in, i64 8
  %s1 = load <2 x float>, ptr %p1, align 1
  %p2 = getelementptr i8, ptr %in, i64 16
  %s2 = load <2 x float>, ptr %p2, align 1
  %ab = shufflevector <2 x float> %s0, <2 x float> %s1, <4 x i32> <i32 0, i32 1, i32 2, i32 3>
  %cd = shufflevector <2 x float> %s2, <2 x float> poison, <4 x i32> <i32 0, i32 1, i32 poison, i32 poison>
  %r = shufflevector <4 x float> %ab, <4 x float> %cd, <6 x i32> <i32 0, i32 2, i32 4, i32 1, i32 3, i32 5>
  store <6 x float> %r, ptr %out, align 1
  ret void
}
define void @de3_float_q(ptr %in, ptr %out) {
  %w = load <12 x float>, ptr %in, align 1
  %f0 = shufflevector <12 x float> %w, <12 x float> poison, <4 x i32> <i32 0, i32 3, i32 6, i32 9>
  %o0 = getelementptr i8, ptr %out, i64 0
  store <4 x float> %f0, ptr %o0, align 1
  %f1 = shufflevector <12 x float> %w, <12 x float> poison, <4 x i32> <i32 1, i32 4, i32 7, i32 10>
  %o1 = getelementptr i8, ptr %out, i64 16
  store <4 x float> %f1, ptr %o1, align 1
  %f2 = shufflevector <12 x float> %w, <12 x float> poison, <4 x i32> <i32 2, i32 5, i32 8, i32 11>
  %o2 = getelementptr i8, ptr %out, i64 32
  store <4 x float> %f2, ptr %o2, align 1
  ret void
}
define void @in3_float_q(ptr %in, ptr %out) {
  %p0 = getelementptr i8, ptr %in, i64 0
  %s0 = load <4 x float>, ptr %p0, align 1
  %p1 = getelementptr i8, ptr %in, i64 16
  %s1 = load <4 x float>, ptr %p1, align 1
  %p2 = getelementptr i8, ptr %in, i64 32
  %s2 = load <4 x float>, ptr %p2, align 1
  %ab = shufflevector <4 x float> %s0, <4 x float> %s1, <8 x i32> <i32 0, i32 1, i32 2, i32 3, i32 4, i32 5, i32 6, i32 7>
  %cd = shufflevector <4 x float> %s2, <4 x float> poison, <8 x i32> <i32 0, i32 1, i32 2, i32 3, i32 poison, i32 poison, i32 poison, i32 poison>
  %r = shufflevector <8 x float> %ab, <8 x float> %cd, <12 x i32> <i32 0, i32 4, i32 8, i32 1, i32 5, i32 9, i32 2, i32 6, i32 10, i32 3, i32 7, i32 11>
  store <12 x float> %r, ptr %out, align 1
  ret void
}
define void @de4_float_d(ptr %in, ptr %out) {
  %w = load <8 x float>, ptr %in, align 1
  %f0 = shufflevector <8 x float> %w, <8 x float> poison, <2 x i32> <i32 0, i32 4>
  %o0 = getelementptr i8, ptr %out, i64 0
  store <2 x float> %f0, ptr %o0, align 1
  %f1 = shufflevector <8 x float> %w, <8 x float> poison, <2 x i32> <i32 1, i32 5>
  %o1 = getelementptr i8, ptr %out, i64 8
  store <2 x float> %f1, ptr %o1, align 1
  %f2 = shufflevector <8 x float> %w, <8 x float> poison, <2 x i32> <i32 2, i32 6>
  %o2 = getelementptr i8, ptr %out, i64 16
  store <2 x float> %f2, ptr %o2, align 1
  %f3 = shufflevector <8 x float> %w, <8 x float> poison, <2 x i32> <i32 3, i32 7>
  %o3 = getelementptr i8, ptr %out, i64 24
  store <2 x float> %f3, ptr %o3, align 1
  ret void
}
define void @in4_float_d(ptr %in, ptr %out) {
  %p0 = getelementptr i8, ptr %in, i64 0
  %s0 = load <2 x float>, ptr %p0, align 1
  %p1 = getelementptr i8, ptr %in, i64 8
  %s1 = load <2 x float>, ptr %p1, align 1
  %p2 = getelementptr i8, ptr %in, i64 16
  %s2 = load <2 x float>, ptr %p2, align 1
  %p3 = getelementptr i8, ptr %in, i64 24
  %s3 = load <2 x float>, ptr %p3, align 1
  %ab = shufflevector <2 x float> %s0, <2 x float> %s1, <4 x i32> <i32 0, i32 1, i32 2, i32 3>
  %cd = shufflevector <2 x float> %s2, <2 x float> %s3, <4 x i32> <i32 0, i32 1, i32 2, i32 3>
  %r = shufflevector <4 x float> %ab, <4 x float> %cd, <8 x i32> <i32 0, i32 2, i32 4, i32 6, i32 1, i32 3, i32 5, i32 7>
  store <8 x float> %r, ptr %out, align 1
  ret void
}
define void @de4_float_q(ptr %in, ptr %out) {
  %w = load <16 x float>, ptr %in, align 1
  %f0 = shufflevector <16 x float> %w, <16 x float> poison, <4 x i32> <i32 0, i32 4, i32 8, i32 12>
  %o0 = getelementptr i8, ptr %out, i64 0
  store <4 x float> %f0, ptr %o0, align 1
  %f1 = shufflevector <16 x float> %w, <16 x float> poison, <4 x i32> <i32 1, i32 5, i32 9, i32 13>
  %o1 = getelementptr i8, ptr %out, i64 16
  store <4 x float> %f1, ptr %o1, align 1
  %f2 = shufflevector <16 x float> %w, <16 x float> poison, <4 x i32> <i32 2, i32 6, i32 10, i32 14>
  %o2 = getelementptr i8, ptr %out, i64 32
  store <4 x float> %f2, ptr %o2, align 1
  %f3 = shufflevector <16 x float> %w, <16 x float> poison, <4 x i32> <i32 3, i32 7, i32 11, i32 15>
  %o3 = getelementptr i8, ptr %out, i64 48
  store <4 x float> %f3, ptr %o3, align 1
  ret void
}
define void @in4_float_q(ptr %in, ptr %out) {
  %p0 = getelementptr i8, ptr %in, i64 0
  %s0 = load <4 x float>, ptr %p0, align 1
  %p1 = getelementptr i8, ptr %in, i64 16
  %s1 = load <4 x float>, ptr %p1, align 1
  %p2 = getelementptr i8, ptr %in, i64 32
  %s2 = load <4 x float>, ptr %p2, align 1
  %p3 = getelementptr i8, ptr %in, i64 48
  %s3 = load <4 x float>, ptr %p3, align 1
  %ab = shufflevector <4 x float> %s0, <4 x float> %s1, <8 x i32> <i32 0, i32 1, i32 2, i32 3, i32 4, i32 5, i32 6, i32 7>
  %cd = shufflevector <4 x float> %s2, <4 x float> %s3, <8 x i32> <i32 0, i32 1, i32 2, i32 3, i32 4, i32 5, i32 6, i32 7>
  %r = shufflevector <8 x float> %ab, <8 x float> %cd, <16 x i32> <i32 0, i32 4, i32 8, i32 12, i32 1, i32 5, i32 9, i32 13, i32 2, i32 6, i32 10, i32 14, i32 3, i32 7, i32 11, i32 15>
  store <16 x float> %r, ptr %out, align 1
  ret void
}
define void @de2_double_q(ptr %in, ptr %out) {
  %w = load <4 x double>, ptr %in, align 1
  %f0 = shufflevector <4 x double> %w, <4 x double> poison, <2 x i32> <i32 0, i32 2>
  %o0 = getelementptr i8, ptr %out, i64 0
  store <2 x double> %f0, ptr %o0, align 1
  %f1 = shufflevector <4 x double> %w, <4 x double> poison, <2 x i32> <i32 1, i32 3>
  %o1 = getelementptr i8, ptr %out, i64 16
  store <2 x double> %f1, ptr %o1, align 1
  ret void
}
define void @in2_double_q(ptr %in, ptr %out) {
  %p0 = getelementptr i8, ptr %in, i64 0
  %s0 = load <2 x double>, ptr %p0, align 1
  %p1 = getelementptr i8, ptr %in, i64 16
  %s1 = load <2 x double>, ptr %p1, align 1
  %r = shufflevector <2 x double> %s0, <2 x double> %s1, <4 x i32> <i32 0, i32 2, i32 1, i32 3>
  store <4 x double> %r, ptr %out, align 1
  ret void
}
define void @de3_double_q(ptr %in, ptr %out) {
  %w = load <6 x double>, ptr %in, align 1
  %f0 = shufflevector <6 x double> %w, <6 x double> poison, <2 x i32> <i32 0, i32 3>
  %o0 = getelementptr i8, ptr %out, i64 0
  store <2 x double> %f0, ptr %o0, align 1
  %f1 = shufflevector <6 x double> %w, <6 x double> poison, <2 x i32> <i32 1, i32 4>
  %o1 = getelementptr i8, ptr %out, i64 16
  store <2 x double> %f1, ptr %o1, align 1
  %f2 = shufflevector <6 x double> %w, <6 x double> poison, <2 x i32> <i32 2, i32 5>
  %o2 = getelementptr i8, ptr %out, i64 32
  store <2 x double> %f2, ptr %o2, align 1
  ret void
}
define void @in3_double_q(ptr %in, ptr %out) {
  %p0 = getelementptr i8, ptr %in, i64 0
  %s0 = load <2 x double>, ptr %p0, align 1
  %p1 = getelementptr i8, ptr %in, i64 16
  %s1 = load <2 x double>, ptr %p1, align 1
  %p2 = getelementptr i8, ptr %in, i64 32
  %s2 = load <2 x double>, ptr %p2, align 1
  %ab = shufflevector <2 x double> %s0, <2 x double> %s1, <4 x i32> <i32 0, i32 1, i32 2, i32 3>
  %cd = shufflevector <2 x double> %s2, <2 x double> poison, <4 x i32> <i32 0, i32 1, i32 poison, i32 poison>
  %r = shufflevector <4 x double> %ab, <4 x double> %cd, <6 x i32> <i32 0, i32 2, i32 4, i32 1, i32 3, i32 5>
  store <6 x double> %r, ptr %out, align 1
  ret void
}
define void @de4_double_q(ptr %in, ptr %out) {
  %w = load <8 x double>, ptr %in, align 1
  %f0 = shufflevector <8 x double> %w, <8 x double> poison, <2 x i32> <i32 0, i32 4>
  %o0 = getelementptr i8, ptr %out, i64 0
  store <2 x double> %f0, ptr %o0, align 1
  %f1 = shufflevector <8 x double> %w, <8 x double> poison, <2 x i32> <i32 1, i32 5>
  %o1 = getelementptr i8, ptr %out, i64 16
  store <2 x double> %f1, ptr %o1, align 1
  %f2 = shufflevector <8 x double> %w, <8 x double> poison, <2 x i32> <i32 2, i32 6>
  %o2 = getelementptr i8, ptr %out, i64 32
  store <2 x double> %f2, ptr %o2, align 1
  %f3 = shufflevector <8 x double> %w, <8 x double> poison, <2 x i32> <i32 3, i32 7>
  %o3 = getelementptr i8, ptr %out, i64 48
  store <2 x double> %f3, ptr %o3, align 1
  ret void
}
define void @in4_double_q(ptr %in, ptr %out) {
  %p0 = getelementptr i8, ptr %in, i64 0
  %s0 = load <2 x double>, ptr %p0, align 1
  %p1 = getelementptr i8, ptr %in, i64 16
  %s1 = load <2 x double>, ptr %p1, align 1
  %p2 = getelementptr i8, ptr %in, i64 32
  %s2 = load <2 x double>, ptr %p2, align 1
  %p3 = getelementptr i8, ptr %in, i64 48
  %s3 = load <2 x double>, ptr %p3, align 1
  %ab = shufflevector <2 x double> %s0, <2 x double> %s1, <4 x i32> <i32 0, i32 1, i32 2, i32 3>
  %cd = shufflevector <2 x double> %s2, <2 x double> %s3, <4 x i32> <i32 0, i32 1, i32 2, i32 3>
  %r = shufflevector <4 x double> %ab, <4 x double> %cd, <8 x i32> <i32 0, i32 2, i32 4, i32 6, i32 1, i32 3, i32 5, i32 7>
  store <8 x double> %r, ptr %out, align 1
  ret void
}
define void @de4_i16_q_field2(ptr %in, ptr %out) {
  %w = load <32 x i16>, ptr %in, align 1
  %f2 = shufflevector <32 x i16> %w, <32 x i16> poison, <8 x i32> <i32 2, i32 6, i32 10, i32 14, i32 18, i32 22, i32 26, i32 30>
  %o2 = getelementptr i8, ptr %out, i64 0
  store <8 x i16> %f2, ptr %o2, align 1
  ret void
}
define void @de3_i8_q_field1(ptr %in, ptr %out) {
  %w = load <48 x i8>, ptr %in, align 1
  %f1 = shufflevector <48 x i8> %w, <48 x i8> poison, <16 x i32> <i32 1, i32 4, i32 7, i32 10, i32 13, i32 16, i32 19, i32 22, i32 25, i32 28, i32 31, i32 34, i32 37, i32 40, i32 43, i32 46>
  %o1 = getelementptr i8, ptr %out, i64 0
  store <16 x i8> %f1, ptr %o1, align 1
  ret void
}
define void @de3_i8_q_fields02(ptr %in, ptr %out) {
  %w = load <48 x i8>, ptr %in, align 1
  %f0 = shufflevector <48 x i8> %w, <48 x i8> poison, <16 x i32> <i32 0, i32 3, i32 6, i32 9, i32 12, i32 15, i32 18, i32 21, i32 24, i32 27, i32 30, i32 33, i32 36, i32 39, i32 42, i32 45>
  %o0 = getelementptr i8, ptr %out, i64 0
  store <16 x i8> %f0, ptr %o0, align 1
  %f2 = shufflevector <48 x i8> %w, <48 x i8> poison, <16 x i32> <i32 2, i32 5, i32 8, i32 11, i32 14, i32 17, i32 20, i32 23, i32 26, i32 29, i32 32, i32 35, i32 38, i32 41, i32 44, i32 47>
  %o2 = getelementptr i8, ptr %out, i64 16
  store <16 x i8> %f2, ptr %o2, align 1
  ret void
}
define void @de4_float_q_fields13(ptr %in, ptr %out) {
  %w = load <16 x float>, ptr %in, align 1
  %f1 = shufflevector <16 x float> %w, <16 x float> poison, <4 x i32> <i32 1, i32 5, i32 9, i32 13>
  %o1 = getelementptr i8, ptr %out, i64 0
  store <4 x float> %f1, ptr %o1, align 1
  %f3 = shufflevector <16 x float> %w, <16 x float> poison, <4 x i32> <i32 3, i32 7, i32 11, i32 15>
  %o3 = getelementptr i8, ptr %out, i64 16
  store <4 x float> %f3, ptr %o3, align 1
  ret void
}
define void @step3_i16_q_two_fields(ptr %in, ptr %out) {
  %w = load <24 x i16>, ptr %in, align 1
  %f0 = shufflevector <24 x i16> %w, <24 x i16> poison, <8 x i32> <i32 0, i32 3, i32 6, i32 9, i32 12, i32 15, i32 18, i32 21>
  %o0 = getelementptr i8, ptr %out, i64 0
  store <8 x i16> %f0, ptr %o0, align 1
  %f1 = shufflevector <24 x i16> %w, <24 x i16> poison, <8 x i32> <i32 1, i32 4, i32 7, i32 10, i32 13, i32 16, i32 19, i32 22>
  %o1 = getelementptr i8, ptr %out, i64 16
  store <8 x i16> %f1, ptr %o1, align 1
  ret void
}
define void @step5_i8_q_fields03(ptr %in, ptr %out) {
  %w = load <80 x i8>, ptr %in, align 1
  %f0 = shufflevector <80 x i8> %w, <80 x i8> poison, <16 x i32> <i32 0, i32 5, i32 10, i32 15, i32 20, i32 25, i32 30, i32 35, i32 40, i32 45, i32 50, i32 55, i32 60, i32 65, i32 70, i32 75>
  %o0 = getelementptr i8, ptr %out, i64 0
  store <16 x i8> %f0, ptr %o0, align 1
  %f3 = shufflevector <80 x i8> %w, <80 x i8> poison, <16 x i32> <i32 3, i32 8, i32 13, i32 18, i32 23, i32 28, i32 33, i32 38, i32 43, i32 48, i32 53, i32 58, i32 63, i32 68, i32 73, i32 78>
  %o3 = getelementptr i8, ptr %out, i64 16
  store <16 x i8> %f3, ptr %o3, align 1
  ret void
}
define void @in3_i8_q_missing1(ptr %in, ptr %out) {
  %p0 = getelementptr i8, ptr %in, i64 0
  %s0 = load <16 x i8>, ptr %p0, align 1
  %p2 = getelementptr i8, ptr %in, i64 32
  %s2 = load <16 x i8>, ptr %p2, align 1
  %ab = shufflevector <16 x i8> %s0, <16 x i8> poison, <32 x i32> <i32 0, i32 1, i32 2, i32 3, i32 4, i32 5, i32 6, i32 7, i32 8, i32 9, i32 10, i32 11, i32 12, i32 13, i32 14, i32 15, i32 16, i32 17, i32 18, i32 19, i32 20, i32 21, i32 22, i32 23, i32 24, i32 25, i32 26, i32 27, i32 28, i32 29, i32 30, i32 31>
  %cd = shufflevector <16 x i8> %s2, <16 x i8> poison, <32 x i32> <i32 0, i32 1, i32 2, i32 3, i32 4, i32 5, i32 6, i32 7, i32 8, i32 9, i32 10, i32 11, i32 12, i32 13, i32 14, i32 15, i32 poison, i32 poison, i32 poison, i32 poison, i32 poison, i32 poison, i32 poison, i32 poison, i32 poison, i32 poison, i32 poison, i32 poison, i32 poison, i32 poison, i32 poison, i32 poison>
  %r = shufflevector <32 x i8> %ab, <32 x i8> %cd, <48 x i32> <i32 0, i32 poison, i32 32, i32 1, i32 poison, i32 33, i32 2, i32 poison, i32 34, i32 3, i32 poison, i32 35, i32 4, i32 poison, i32 36, i32 5, i32 poison, i32 37, i32 6, i32 poison, i32 38, i32 7, i32 poison, i32 39, i32 8, i32 poison, i32 40, i32 9, i32 poison, i32 41, i32 10, i32 poison, i32 42, i32 11, i32 poison, i32 43, i32 12, i32 poison, i32 44, i32 13, i32 poison, i32 45, i32 14, i32 poison, i32 46, i32 15, i32 poison, i32 47>
  %z = select <48 x i1> <i1 true, i1 false, i1 true, i1 true, i1 false, i1 true, i1 true, i1 false, i1 true, i1 true, i1 false, i1 true, i1 true, i1 false, i1 true, i1 true, i1 false, i1 true, i1 true, i1 false, i1 true, i1 true, i1 false, i1 true, i1 true, i1 false, i1 true, i1 true, i1 false, i1 true, i1 true, i1 false, i1 true, i1 true, i1 false, i1 true, i1 true, i1 false, i1 true, i1 true, i1 false, i1 true, i1 true, i1 false, i1 true, i1 true, i1 false, i1 true>, <48 x i8> %r, <48 x i8> zeroinitializer
  store <48 x i8> %z, ptr %out, align 1
  ret void
}
define void @in4_i16_q_missing3(ptr %in, ptr %out) {
  %p0 = getelementptr i8, ptr %in, i64 0
  %s0 = load <8 x i16>, ptr %p0, align 1
  %p1 = getelementptr i8, ptr %in, i64 16
  %s1 = load <8 x i16>, ptr %p1, align 1
  %p2 = getelementptr i8, ptr %in, i64 32
  %s2 = load <8 x i16>, ptr %p2, align 1
  %ab = shufflevector <8 x i16> %s0, <8 x i16> %s1, <16 x i32> <i32 0, i32 1, i32 2, i32 3, i32 4, i32 5, i32 6, i32 7, i32 8, i32 9, i32 10, i32 11, i32 12, i32 13, i32 14, i32 15>
  %cd = shufflevector <8 x i16> %s2, <8 x i16> poison, <16 x i32> <i32 0, i32 1, i32 2, i32 3, i32 4, i32 5, i32 6, i32 7, i32 8, i32 9, i32 10, i32 11, i32 12, i32 13, i32 14, i32 15>
  %r = shufflevector <16 x i16> %ab, <16 x i16> %cd, <32 x i32> <i32 0, i32 8, i32 16, i32 poison, i32 1, i32 9, i32 17, i32 poison, i32 2, i32 10, i32 18, i32 poison, i32 3, i32 11, i32 19, i32 poison, i32 4, i32 12, i32 20, i32 poison, i32 5, i32 13, i32 21, i32 poison, i32 6, i32 14, i32 22, i32 poison, i32 7, i32 15, i32 23, i32 poison>
  %z = select <32 x i1> <i1 true, i1 true, i1 true, i1 false, i1 true, i1 true, i1 true, i1 false, i1 true, i1 true, i1 true, i1 false, i1 true, i1 true, i1 true, i1 false, i1 true, i1 true, i1 true, i1 false, i1 true, i1 true, i1 true, i1 false, i1 true, i1 true, i1 true, i1 false, i1 true, i1 true, i1 true, i1 false>, <32 x i16> %r, <32 x i16> zeroinitializer
  store <32 x i16> %z, ptr %out, align 1
  ret void
}
define void @de4_i8_q_poison(ptr %in, ptr %out) {
  %w = load <64 x i8>, ptr %in, align 1
  %f0 = shufflevector <64 x i8> %w, <64 x i8> poison, <16 x i32> <i32 0, i32 poison, i32 8, i32 12, i32 16, i32 20, i32 poison, i32 poison, i32 32, i32 36, i32 40, i32 44, i32 48, i32 52, i32 56, i32 60>
  %z0 = select <16 x i1> <i1 true, i1 false, i1 true, i1 true, i1 true, i1 true, i1 false, i1 false, i1 true, i1 true, i1 true, i1 true, i1 true, i1 true, i1 true, i1 true>, <16 x i8> %f0, <16 x i8> zeroinitializer
  %o0 = getelementptr i8, ptr %out, i64 0
  store <16 x i8> %z0, ptr %o0, align 1
  %f1 = shufflevector <64 x i8> %w, <64 x i8> poison, <16 x i32> <i32 1, i32 poison, i32 9, i32 13, i32 17, i32 21, i32 poison, i32 poison, i32 33, i32 37, i32 41, i32 45, i32 49, i32 53, i32 57, i32 61>
  %z1 = select <16 x i1> <i1 true, i1 false, i1 true, i1 true, i1 true, i1 true, i1 false, i1 false, i1 true, i1 true, i1 true, i1 true, i1 true, i1 true, i1 true, i1 true>, <16 x i8> %f1, <16 x i8> zeroinitializer
  %o1 = getelementptr i8, ptr %out, i64 16
  store <16 x i8> %z1, ptr %o1, align 1
  %f2 = shufflevector <64 x i8> %w, <64 x i8> poison, <16 x i32> <i32 2, i32 poison, i32 10, i32 14, i32 18, i32 22, i32 poison, i32 poison, i32 34, i32 38, i32 42, i32 46, i32 50, i32 54, i32 58, i32 62>
  %z2 = select <16 x i1> <i1 true, i1 false, i1 true, i1 true, i1 true, i1 true, i1 false, i1 false, i1 true, i1 true, i1 true, i1 true, i1 true, i1 true, i1 true, i1 true>, <16 x i8> %f2, <16 x i8> zeroinitializer
  %o2 = getelementptr i8, ptr %out, i64 32
  store <16 x i8> %z2, ptr %o2, align 1
  %f3 = shufflevector <64 x i8> %w, <64 x i8> poison, <16 x i32> <i32 3, i32 poison, i32 11, i32 15, i32 19, i32 23, i32 poison, i32 poison, i32 35, i32 39, i32 43, i32 47, i32 51, i32 55, i32 59, i32 63>
  %z3 = select <16 x i1> <i1 true, i1 false, i1 true, i1 true, i1 true, i1 true, i1 false, i1 false, i1 true, i1 true, i1 true, i1 true, i1 true, i1 true, i1 true, i1 true>, <16 x i8> %f3, <16 x i8> zeroinitializer
  %o3 = getelementptr i8, ptr %out, i64 48
  store <16 x i8> %z3, ptr %o3, align 1
  ret void
}
define void @in4_i8_q_poison(ptr %in, ptr %out) {
  %p0 = getelementptr i8, ptr %in, i64 0
  %s0 = load <16 x i8>, ptr %p0, align 1
  %p1 = getelementptr i8, ptr %in, i64 16
  %s1 = load <16 x i8>, ptr %p1, align 1
  %p2 = getelementptr i8, ptr %in, i64 32
  %s2 = load <16 x i8>, ptr %p2, align 1
  %p3 = getelementptr i8, ptr %in, i64 48
  %s3 = load <16 x i8>, ptr %p3, align 1
  %ab = shufflevector <16 x i8> %s0, <16 x i8> %s1, <32 x i32> <i32 0, i32 1, i32 2, i32 3, i32 4, i32 5, i32 6, i32 7, i32 8, i32 9, i32 10, i32 11, i32 12, i32 13, i32 14, i32 15, i32 16, i32 17, i32 18, i32 19, i32 20, i32 21, i32 22, i32 23, i32 24, i32 25, i32 26, i32 27, i32 28, i32 29, i32 30, i32 31>
  %cd = shufflevector <16 x i8> %s2, <16 x i8> %s3, <32 x i32> <i32 0, i32 1, i32 2, i32 3, i32 4, i32 5, i32 6, i32 7, i32 8, i32 9, i32 10, i32 11, i32 12, i32 13, i32 14, i32 15, i32 16, i32 17, i32 18, i32 19, i32 20, i32 21, i32 22, i32 23, i32 24, i32 25, i32 26, i32 27, i32 28, i32 29, i32 30, i32 31>
  %r = shufflevector <32 x i8> %ab, <32 x i8> %cd, <64 x i32> <i32 0, i32 16, i32 poison, i32 48, i32 1, i32 17, i32 33, i32 49, i32 2, i32 poison, i32 34, i32 50, i32 3, i32 19, i32 35, i32 51, i32 4, i32 20, i32 36, i32 52, i32 5, i32 21, i32 37, i32 53, i32 6, i32 22, i32 38, i32 54, i32 7, i32 23, i32 39, i32 55, i32 8, i32 poison, i32 40, i32 56, i32 9, i32 25, i32 41, i32 57, i32 10, i32 26, i32 42, i32 58, i32 11, i32 27, i32 43, i32 59, i32 12, i32 28, i32 44, i32 60, i32 13, i32 29, i32 45, i32 61, i32 14, i32 30, i32 46, i32 62, i32 15, i32 31, i32 47, i32 63>
  %z = select <64 x i1> <i1 true, i1 true, i1 false, i1 true, i1 true, i1 true, i1 true, i1 true, i1 true, i1 false, i1 true, i1 true, i1 true, i1 true, i1 true, i1 true, i1 true, i1 true, i1 true, i1 true, i1 true, i1 true, i1 true, i1 true, i1 true, i1 true, i1 true, i1 true, i1 true, i1 true, i1 true, i1 true, i1 true, i1 false, i1 true, i1 true, i1 true, i1 true, i1 true, i1 true, i1 true, i1 true, i1 true, i1 true, i1 true, i1 true, i1 true, i1 true, i1 true, i1 true, i1 true, i1 true, i1 true, i1 true, i1 true, i1 true, i1 true, i1 true, i1 true, i1 true, i1 true, i1 true, i1 true, i1 true>, <64 x i8> %r, <64 x i8> zeroinitializer
  store <64 x i8> %z, ptr %out, align 1
  ret void
}
define void @de3_i32_q_poison(ptr %in, ptr %out) {
  %w = load <12 x i32>, ptr %in, align 1
  %f0 = shufflevector <12 x i32> %w, <12 x i32> poison, <4 x i32> <i32 0, i32 3, i32 poison, i32 9>
  %z0 = select <4 x i1> <i1 true, i1 true, i1 false, i1 true>, <4 x i32> %f0, <4 x i32> zeroinitializer
  %o0 = getelementptr i8, ptr %out, i64 0
  store <4 x i32> %z0, ptr %o0, align 1
  %f1 = shufflevector <12 x i32> %w, <12 x i32> poison, <4 x i32> <i32 1, i32 4, i32 poison, i32 10>
  %z1 = select <4 x i1> <i1 true, i1 true, i1 false, i1 true>, <4 x i32> %f1, <4 x i32> zeroinitializer
  %o1 = getelementptr i8, ptr %out, i64 16
  store <4 x i32> %z1, ptr %o1, align 1
  %f2 = shufflevector <12 x i32> %w, <12 x i32> poison, <4 x i32> <i32 2, i32 5, i32 poison, i32 11>
  %z2 = select <4 x i1> <i1 true, i1 true, i1 false, i1 true>, <4 x i32> %f2, <4 x i32> zeroinitializer
  %o2 = getelementptr i8, ptr %out, i64 32
  store <4 x i32> %z2, ptr %o2, align 1
  ret void
}
define void @in4_i16_q_splat_field(ptr %in, ptr %out) {
  %a = load <8 x i16>, ptr %in, align 1
  %x = shufflevector <8 x i16> %a, <8 x i16> %a, <16 x i32> <i32 0, i32 1, i32 2, i32 3, i32 4, i32 5, i32 6, i32 7, i32 8, i32 9, i32 10, i32 11, i32 12, i32 13, i32 14, i32 15>
  %y = shufflevector <8 x i16> %a, <8 x i16> splat (i16 4095), <16 x i32> <i32 0, i32 1, i32 2, i32 3, i32 4, i32 5, i32 6, i32 7, i32 8, i32 9, i32 10, i32 11, i32 12, i32 13, i32 14, i32 15>
  %r = shufflevector <16 x i16> %x, <16 x i16> %y, <32 x i32> <i32 0, i32 8, i32 16, i32 24, i32 1, i32 9, i32 17, i32 25, i32 2, i32 10, i32 18, i32 26, i32 3, i32 11, i32 19, i32 27, i32 4, i32 12, i32 20, i32 28, i32 5, i32 13, i32 21, i32 29, i32 6, i32 14, i32 22, i32 30, i32 7, i32 15, i32 23, i32 31>
  store <32 x i16> %r, ptr %out, align 1
  ret void
}
define void @d_lanes_i8(ptr %in, ptr %out) {
  %p1 = getelementptr i8, ptr %in, i64 8
  %a = load <8 x i8>, ptr %in, align 1
  %b = load <8 x i8>, ptr %p1, align 1
  %r = shufflevector <8 x i8> %a, <8 x i8> %b, <8 x i32> <i32 3, i32 9, i32 14, i32 0, i32 7, i32 12, i32 5, i32 10>
  store <8 x i8> %r, ptr %out, align 1
  ret void
}
