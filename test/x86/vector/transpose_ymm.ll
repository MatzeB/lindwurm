; Transposes of YMM registers with AVX2: interleaves within the 128-bit
; halves, then vperm2i128 across them. Runtime checked as part of
; transpose.ll by cg.transpose.t.
target triple = "x86_64-unknown-linux-gnu"
target datalayout = "e-m:e-i64:64-f80:128-n8:16:32:64-S128"

; The columns of an 8x8 matrix of dwords, which with AVX2 are YMM registers:
; interleaves within the 128-bit halves, then vperm2i128 across them.
define void @columns8(ptr %in, ptr %out) #0 {
  %m = load <64 x i32>, ptr %in, align 4
  %c0 = shufflevector <64 x i32> %m, <64 x i32> poison, <8 x i32> <i32 0, i32 8, i32 16, i32 24, i32 32, i32 40, i32 48, i32 56>
  %c1 = shufflevector <64 x i32> %m, <64 x i32> poison, <8 x i32> <i32 1, i32 9, i32 17, i32 25, i32 33, i32 41, i32 49, i32 57>
  %c2 = shufflevector <64 x i32> %m, <64 x i32> poison, <8 x i32> <i32 2, i32 10, i32 18, i32 26, i32 34, i32 42, i32 50, i32 58>
  %c3 = shufflevector <64 x i32> %m, <64 x i32> poison, <8 x i32> <i32 3, i32 11, i32 19, i32 27, i32 35, i32 43, i32 51, i32 59>
  %c4 = shufflevector <64 x i32> %m, <64 x i32> poison, <8 x i32> <i32 4, i32 12, i32 20, i32 28, i32 36, i32 44, i32 52, i32 60>
  %c5 = shufflevector <64 x i32> %m, <64 x i32> poison, <8 x i32> <i32 5, i32 13, i32 21, i32 29, i32 37, i32 45, i32 53, i32 61>
  %c6 = shufflevector <64 x i32> %m, <64 x i32> poison, <8 x i32> <i32 6, i32 14, i32 22, i32 30, i32 38, i32 46, i32 54, i32 62>
  %c7 = shufflevector <64 x i32> %m, <64 x i32> poison, <8 x i32> <i32 7, i32 15, i32 23, i32 31, i32 39, i32 47, i32 55, i32 63>
  %p0 = getelementptr inbounds i8, ptr %out, i64 0
  store <8 x i32> %c0, ptr %p0, align 4
  %p1 = getelementptr inbounds i8, ptr %out, i64 32
  store <8 x i32> %c1, ptr %p1, align 4
  %p2 = getelementptr inbounds i8, ptr %out, i64 64
  store <8 x i32> %c2, ptr %p2, align 4
  %p3 = getelementptr inbounds i8, ptr %out, i64 96
  store <8 x i32> %c3, ptr %p3, align 4
  %p4 = getelementptr inbounds i8, ptr %out, i64 128
  store <8 x i32> %c4, ptr %p4, align 4
  %p5 = getelementptr inbounds i8, ptr %out, i64 160
  store <8 x i32> %c5, ptr %p5, align 4
  %p6 = getelementptr inbounds i8, ptr %out, i64 192
  store <8 x i32> %c6, ptr %p6, align 4
  %p7 = getelementptr inbounds i8, ptr %out, i64 224
  store <8 x i32> %c7, ptr %p7, align 4
  ret void
}

; The columns of a 4x4 matrix of doubles: two lanes in each 128-bit half.
define void @columns4d(ptr %in, ptr %out) #0 {
  %m = load <16 x double>, ptr %in, align 8
  %c0 = shufflevector <16 x double> %m, <16 x double> poison, <4 x i32> <i32 0, i32 4, i32 8, i32 12>
  %c1 = shufflevector <16 x double> %m, <16 x double> poison, <4 x i32> <i32 1, i32 5, i32 9, i32 13>
  %c2 = shufflevector <16 x double> %m, <16 x double> poison, <4 x i32> <i32 2, i32 6, i32 10, i32 14>
  %c3 = shufflevector <16 x double> %m, <16 x double> poison, <4 x i32> <i32 3, i32 7, i32 11, i32 15>
  %p0 = getelementptr inbounds i8, ptr %out, i64 0
  %f0 = fadd <4 x double> %c0, <double 1.0, double 2.0, double 3.0, double 4.0>
  store <4 x double> %f0, ptr %p0, align 8
  %p1 = getelementptr inbounds i8, ptr %out, i64 32
  %f1 = fadd <4 x double> %c1, <double 1.0, double 2.0, double 3.0, double 4.0>
  store <4 x double> %f1, ptr %p1, align 8
  %p2 = getelementptr inbounds i8, ptr %out, i64 64
  %f2 = fadd <4 x double> %c2, <double 1.0, double 2.0, double 3.0, double 4.0>
  store <4 x double> %f2, ptr %p2, align 8
  %p3 = getelementptr inbounds i8, ptr %out, i64 96
  %f3 = fadd <4 x double> %c3, <double 1.0, double 2.0, double 3.0, double 4.0>
  store <4 x double> %f3, ptr %p3, align 8
  ret void
}

attributes #0 = { nounwind "target-cpu"="haswell" }
