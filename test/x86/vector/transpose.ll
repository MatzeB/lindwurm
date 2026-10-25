; Strided shuffles that take lane k of every row of a matrix, the columns of
; a transpose, packed integer abs, and conversions between byte or word lanes
; and floating lanes. Checked by transpose_check.ll.
target triple = "x86_64-unknown-linux-gnu"
target datalayout = "e-m:e-i64:64-f80:128-n8:16:32:64-S128"

declare <64 x i32> @llvm.abs.v64i32(<64 x i32>, i1)
declare <4 x i32> @llvm.abs.v4i32(<4 x i32>, i1)
declare <8 x i16> @llvm.abs.v8i16(<8 x i16>, i1)
declare <16 x i8> @llvm.abs.v16i8(<16 x i8>, i1)
declare <2 x i64> @llvm.abs.v2i64(<2 x i64>, i1)
declare i32 @llvm.vector.reduce.add.v8i32(<8 x i32>)
declare i32 @llvm.vector.reduce.xor.v8i32(<8 x i32>)
declare <4 x double> @llvm.fmuladd.v4f64(<4 x double>, <4 x double>, <4 x double>)

; The columns of a 4x4 matrix of dwords, stored as rows.
define void @columns4(ptr %in, ptr %out) #0 {
  %m = load <16 x i32>, ptr %in, align 4
  %c0 = shufflevector <16 x i32> %m, <16 x i32> poison, <4 x i32> <i32 0, i32 4, i32 8, i32 12>
  %c1 = shufflevector <16 x i32> %m, <16 x i32> poison, <4 x i32> <i32 1, i32 5, i32 9, i32 13>
  %c2 = shufflevector <16 x i32> %m, <16 x i32> poison, <4 x i32> <i32 2, i32 6, i32 10, i32 14>
  %c3 = shufflevector <16 x i32> %m, <16 x i32> poison, <4 x i32> <i32 3, i32 7, i32 11, i32 15>
  store <4 x i32> %c0, ptr %out, align 4
  %p1 = getelementptr inbounds i8, ptr %out, i64 16
  store <4 x i32> %c1, ptr %p1, align 4
  %p2 = getelementptr inbounds i8, ptr %out, i64 32
  store <4 x i32> %c2, ptr %p2, align 4
  %p3 = getelementptr inbounds i8, ptr %out, i64 48
  store <4 x i32> %c3, ptr %p3, align 4
  ret void
}

; The sum of the absolute values of an 8x8 matrix of dwords, added up
; column by column as JM lencod's HadamardSAD8x8 does.
define i32 @abs_columns8(ptr %in) #0 {
  %m = load <64 x i32>, ptr %in, align 4
  %a = call <64 x i32> @llvm.abs.v64i32(<64 x i32> %m, i1 true)
  %c0 = shufflevector <64 x i32> %a, <64 x i32> poison, <8 x i32> <i32 0, i32 8, i32 16, i32 24, i32 32, i32 40, i32 48, i32 56>
  %c1 = shufflevector <64 x i32> %a, <64 x i32> poison, <8 x i32> <i32 1, i32 9, i32 17, i32 25, i32 33, i32 41, i32 49, i32 57>
  %c2 = shufflevector <64 x i32> %a, <64 x i32> poison, <8 x i32> <i32 2, i32 10, i32 18, i32 26, i32 34, i32 42, i32 50, i32 58>
  %c3 = shufflevector <64 x i32> %a, <64 x i32> poison, <8 x i32> <i32 3, i32 11, i32 19, i32 27, i32 35, i32 43, i32 51, i32 59>
  %c4 = shufflevector <64 x i32> %a, <64 x i32> poison, <8 x i32> <i32 4, i32 12, i32 20, i32 28, i32 36, i32 44, i32 52, i32 60>
  %c5 = shufflevector <64 x i32> %a, <64 x i32> poison, <8 x i32> <i32 5, i32 13, i32 21, i32 29, i32 37, i32 45, i32 53, i32 61>
  %c6 = shufflevector <64 x i32> %a, <64 x i32> poison, <8 x i32> <i32 6, i32 14, i32 22, i32 30, i32 38, i32 46, i32 54, i32 62>
  %c7 = shufflevector <64 x i32> %a, <64 x i32> poison, <8 x i32> <i32 7, i32 15, i32 23, i32 31, i32 39, i32 47, i32 55, i32 63>
  %s1 = add <8 x i32> %c0, %c1
  %s2 = add <8 x i32> %s1, %c2
  %s3 = add <8 x i32> %s2, %c3
  %s4 = add <8 x i32> %s3, %c4
  %s5 = add <8 x i32> %s4, %c5
  %s6 = add <8 x i32> %s5, %c6
  %s7 = add <8 x i32> %s6, %c7
  %r = call i32 @llvm.vector.reduce.add.v8i32(<8 x i32> %s7)
  ret i32 %r
}

; Half of the columns: not every lane, so the shuffles stay.
define i32 @abs_columns_partial(ptr %in) #0 {
  %m = load <64 x i32>, ptr %in, align 4
  %a = call <64 x i32> @llvm.abs.v64i32(<64 x i32> %m, i1 true)
  %c0 = shufflevector <64 x i32> %a, <64 x i32> poison, <8 x i32> <i32 0, i32 8, i32 16, i32 24, i32 32, i32 40, i32 48, i32 56>
  %c1 = shufflevector <64 x i32> %a, <64 x i32> poison, <8 x i32> <i32 1, i32 9, i32 17, i32 25, i32 33, i32 41, i32 49, i32 57>
  %c2 = shufflevector <64 x i32> %a, <64 x i32> poison, <8 x i32> <i32 2, i32 10, i32 18, i32 26, i32 34, i32 42, i32 50, i32 58>
  %c3 = shufflevector <64 x i32> %a, <64 x i32> poison, <8 x i32> <i32 3, i32 11, i32 19, i32 27, i32 35, i32 43, i32 51, i32 59>
  %s1 = add <8 x i32> %c0, %c1
  %s2 = add <8 x i32> %s1, %c2
  %s3 = add <8 x i32> %s2, %c3
  %r = call i32 @llvm.vector.reduce.add.v8i32(<8 x i32> %s3)
  ret i32 %r
}

; A column twice and one left out: the shuffles stay.
define i32 @abs_columns_twice(ptr %in) #0 {
  %m = load <64 x i32>, ptr %in, align 4
  %a = call <64 x i32> @llvm.abs.v64i32(<64 x i32> %m, i1 true)
  %c0 = shufflevector <64 x i32> %a, <64 x i32> poison, <8 x i32> <i32 0, i32 8, i32 16, i32 24, i32 32, i32 40, i32 48, i32 56>
  %c1 = shufflevector <64 x i32> %a, <64 x i32> poison, <8 x i32> <i32 0, i32 8, i32 16, i32 24, i32 32, i32 40, i32 48, i32 56>
  %c2 = shufflevector <64 x i32> %a, <64 x i32> poison, <8 x i32> <i32 1, i32 9, i32 17, i32 25, i32 33, i32 41, i32 49, i32 57>
  %c3 = shufflevector <64 x i32> %a, <64 x i32> poison, <8 x i32> <i32 2, i32 10, i32 18, i32 26, i32 34, i32 42, i32 50, i32 58>
  %c4 = shufflevector <64 x i32> %a, <64 x i32> poison, <8 x i32> <i32 3, i32 11, i32 19, i32 27, i32 35, i32 43, i32 51, i32 59>
  %c5 = shufflevector <64 x i32> %a, <64 x i32> poison, <8 x i32> <i32 4, i32 12, i32 20, i32 28, i32 36, i32 44, i32 52, i32 60>
  %c6 = shufflevector <64 x i32> %a, <64 x i32> poison, <8 x i32> <i32 5, i32 13, i32 21, i32 29, i32 37, i32 45, i32 53, i32 61>
  %c7 = shufflevector <64 x i32> %a, <64 x i32> poison, <8 x i32> <i32 6, i32 14, i32 22, i32 30, i32 38, i32 46, i32 54, i32 62>
  %s1 = add <8 x i32> %c0, %c1
  %s2 = add <8 x i32> %s1, %c2
  %s3 = add <8 x i32> %s2, %c3
  %s4 = add <8 x i32> %s3, %c4
  %s5 = add <8 x i32> %s4, %c5
  %s6 = add <8 x i32> %s5, %c6
  %s7 = add <8 x i32> %s6, %c7
  %r = call i32 @llvm.vector.reduce.add.v8i32(<8 x i32> %s7)
  ret i32 %r
}

; The xor of all columns is the xor of the matrix.
define i32 @xor_columns8(ptr %in) #0 {
  %m = load <64 x i32>, ptr %in, align 4
  %c0 = shufflevector <64 x i32> %m, <64 x i32> poison, <8 x i32> <i32 3, i32 11, i32 19, i32 27, i32 35, i32 43, i32 51, i32 59>
  %c1 = shufflevector <64 x i32> %m, <64 x i32> poison, <8 x i32> <i32 1, i32 9, i32 17, i32 25, i32 33, i32 41, i32 49, i32 57>
  %c2 = shufflevector <64 x i32> %m, <64 x i32> poison, <8 x i32> <i32 4, i32 12, i32 20, i32 28, i32 36, i32 44, i32 52, i32 60>
  %c3 = shufflevector <64 x i32> %m, <64 x i32> poison, <8 x i32> <i32 0, i32 8, i32 16, i32 24, i32 32, i32 40, i32 48, i32 56>
  %c4 = shufflevector <64 x i32> %m, <64 x i32> poison, <8 x i32> <i32 7, i32 15, i32 23, i32 31, i32 39, i32 47, i32 55, i32 63>
  %c5 = shufflevector <64 x i32> %m, <64 x i32> poison, <8 x i32> <i32 5, i32 13, i32 21, i32 29, i32 37, i32 45, i32 53, i32 61>
  %c6 = shufflevector <64 x i32> %m, <64 x i32> poison, <8 x i32> <i32 2, i32 10, i32 18, i32 26, i32 34, i32 42, i32 50, i32 58>
  %c7 = shufflevector <64 x i32> %m, <64 x i32> poison, <8 x i32> <i32 6, i32 14, i32 22, i32 30, i32 38, i32 46, i32 54, i32 62>
  %s1 = xor <8 x i32> %c0, %c1
  %s2 = xor <8 x i32> %s1, %c2
  %s3 = xor <8 x i32> %s2, %c3
  %s4 = xor <8 x i32> %s3, %c4
  %s5 = xor <8 x i32> %s4, %c5
  %s6 = xor <8 x i32> %s5, %c6
  %s7 = xor <8 x i32> %s6, %c7
  %r = call i32 @llvm.vector.reduce.xor.v8i32(<8 x i32> %s7)
  ret i32 %r
}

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

; The columns of a 4x8 matrix of words, as mpeg2's Reference_IDCT takes
; them: four lanes from sources of eight.
define void @columns_words(ptr %in, ptr %out) #0 {
  %m = load <32 x i16>, ptr %in, align 2
  %c0 = shufflevector <32 x i16> %m, <32 x i16> poison, <4 x i32> <i32 0, i32 8, i32 16, i32 24>
  %c1 = shufflevector <32 x i16> %m, <32 x i16> poison, <4 x i32> <i32 1, i32 9, i32 17, i32 25>
  %c2 = shufflevector <32 x i16> %m, <32 x i16> poison, <4 x i32> <i32 2, i32 10, i32 18, i32 26>
  %c3 = shufflevector <32 x i16> %m, <32 x i16> poison, <4 x i32> <i32 3, i32 11, i32 19, i32 27>
  %c4 = shufflevector <32 x i16> %m, <32 x i16> poison, <4 x i32> <i32 4, i32 12, i32 20, i32 28>
  %c5 = shufflevector <32 x i16> %m, <32 x i16> poison, <4 x i32> <i32 5, i32 13, i32 21, i32 29>
  %c6 = shufflevector <32 x i16> %m, <32 x i16> poison, <4 x i32> <i32 6, i32 14, i32 22, i32 30>
  %c7 = shufflevector <32 x i16> %m, <32 x i16> poison, <4 x i32> <i32 7, i32 15, i32 23, i32 31>
  %p0 = getelementptr inbounds i8, ptr %out, i64 0
  store <4 x i16> %c0, ptr %p0, align 2
  %p1 = getelementptr inbounds i8, ptr %out, i64 8
  store <4 x i16> %c1, ptr %p1, align 2
  %p2 = getelementptr inbounds i8, ptr %out, i64 16
  store <4 x i16> %c2, ptr %p2, align 2
  %p3 = getelementptr inbounds i8, ptr %out, i64 24
  store <4 x i16> %c3, ptr %p3, align 2
  %p4 = getelementptr inbounds i8, ptr %out, i64 32
  store <4 x i16> %c4, ptr %p4, align 2
  %p5 = getelementptr inbounds i8, ptr %out, i64 40
  store <4 x i16> %c5, ptr %p5, align 2
  %p6 = getelementptr inbounds i8, ptr %out, i64 48
  store <4 x i16> %c6, ptr %p6, align 2
  %p7 = getelementptr inbounds i8, ptr %out, i64 56
  store <4 x i16> %c7, ptr %p7, align 2
  ret void
}

; One row step of Reference_IDCT: each column converted to doubles and
; multiplied by its coefficient, summed.
define void @idct_row(ptr %in, ptr %coefficients, ptr %out) #0 {
  %m = load <32 x i16>, ptr %in, align 2
  %c0 = shufflevector <32 x i16> %m, <32 x i16> poison, <4 x i32> <i32 0, i32 8, i32 16, i32 24>
  %d0 = sitofp <4 x i16> %c0 to <4 x double>
  %q0 = getelementptr inbounds double, ptr %coefficients, i64 0
  %f0 = load double, ptr %q0, align 8
  %i0 = insertelement <4 x double> poison, double %f0, i64 0
  %s0 = shufflevector <4 x double> %i0, <4 x double> poison, <4 x i32> zeroinitializer
  %a0 = call <4 x double> @llvm.fmuladd.v4f64(<4 x double> %s0, <4 x double> %d0, <4 x double> zeroinitializer)
  %c1 = shufflevector <32 x i16> %m, <32 x i16> poison, <4 x i32> <i32 1, i32 9, i32 17, i32 25>
  %d1 = sitofp <4 x i16> %c1 to <4 x double>
  %q1 = getelementptr inbounds double, ptr %coefficients, i64 1
  %f1 = load double, ptr %q1, align 8
  %i1 = insertelement <4 x double> poison, double %f1, i64 0
  %s1 = shufflevector <4 x double> %i1, <4 x double> poison, <4 x i32> zeroinitializer
  %a1 = call <4 x double> @llvm.fmuladd.v4f64(<4 x double> %s1, <4 x double> %d1, <4 x double> %a0)
  %c2 = shufflevector <32 x i16> %m, <32 x i16> poison, <4 x i32> <i32 2, i32 10, i32 18, i32 26>
  %d2 = sitofp <4 x i16> %c2 to <4 x double>
  %q2 = getelementptr inbounds double, ptr %coefficients, i64 2
  %f2 = load double, ptr %q2, align 8
  %i2 = insertelement <4 x double> poison, double %f2, i64 0
  %s2 = shufflevector <4 x double> %i2, <4 x double> poison, <4 x i32> zeroinitializer
  %a2 = call <4 x double> @llvm.fmuladd.v4f64(<4 x double> %s2, <4 x double> %d2, <4 x double> %a1)
  %c3 = shufflevector <32 x i16> %m, <32 x i16> poison, <4 x i32> <i32 3, i32 11, i32 19, i32 27>
  %d3 = sitofp <4 x i16> %c3 to <4 x double>
  %q3 = getelementptr inbounds double, ptr %coefficients, i64 3
  %f3 = load double, ptr %q3, align 8
  %i3 = insertelement <4 x double> poison, double %f3, i64 0
  %s3 = shufflevector <4 x double> %i3, <4 x double> poison, <4 x i32> zeroinitializer
  %a3 = call <4 x double> @llvm.fmuladd.v4f64(<4 x double> %s3, <4 x double> %d3, <4 x double> %a2)
  %c4 = shufflevector <32 x i16> %m, <32 x i16> poison, <4 x i32> <i32 4, i32 12, i32 20, i32 28>
  %d4 = sitofp <4 x i16> %c4 to <4 x double>
  %q4 = getelementptr inbounds double, ptr %coefficients, i64 4
  %f4 = load double, ptr %q4, align 8
  %i4 = insertelement <4 x double> poison, double %f4, i64 0
  %s4 = shufflevector <4 x double> %i4, <4 x double> poison, <4 x i32> zeroinitializer
  %a4 = call <4 x double> @llvm.fmuladd.v4f64(<4 x double> %s4, <4 x double> %d4, <4 x double> %a3)
  %c5 = shufflevector <32 x i16> %m, <32 x i16> poison, <4 x i32> <i32 5, i32 13, i32 21, i32 29>
  %d5 = sitofp <4 x i16> %c5 to <4 x double>
  %q5 = getelementptr inbounds double, ptr %coefficients, i64 5
  %f5 = load double, ptr %q5, align 8
  %i5 = insertelement <4 x double> poison, double %f5, i64 0
  %s5 = shufflevector <4 x double> %i5, <4 x double> poison, <4 x i32> zeroinitializer
  %a5 = call <4 x double> @llvm.fmuladd.v4f64(<4 x double> %s5, <4 x double> %d5, <4 x double> %a4)
  %c6 = shufflevector <32 x i16> %m, <32 x i16> poison, <4 x i32> <i32 6, i32 14, i32 22, i32 30>
  %d6 = sitofp <4 x i16> %c6 to <4 x double>
  %q6 = getelementptr inbounds double, ptr %coefficients, i64 6
  %f6 = load double, ptr %q6, align 8
  %i6 = insertelement <4 x double> poison, double %f6, i64 0
  %s6 = shufflevector <4 x double> %i6, <4 x double> poison, <4 x i32> zeroinitializer
  %a6 = call <4 x double> @llvm.fmuladd.v4f64(<4 x double> %s6, <4 x double> %d6, <4 x double> %a5)
  %c7 = shufflevector <32 x i16> %m, <32 x i16> poison, <4 x i32> <i32 7, i32 15, i32 23, i32 31>
  %d7 = sitofp <4 x i16> %c7 to <4 x double>
  %q7 = getelementptr inbounds double, ptr %coefficients, i64 7
  %f7 = load double, ptr %q7, align 8
  %i7 = insertelement <4 x double> poison, double %f7, i64 0
  %s7 = shufflevector <4 x double> %i7, <4 x double> poison, <4 x i32> zeroinitializer
  %a7 = call <4 x double> @llvm.fmuladd.v4f64(<4 x double> %s7, <4 x double> %d7, <4 x double> %a6)
  store <4 x double> %a7, ptr %out, align 8
  ret void
}

; Conversions between byte or word lanes and floating lanes, through dwords.
define void @conversions(ptr %in, ptr %out) #0 {
  %w = load <8 x i16>, ptr %in, align 2
  %wf = sitofp <8 x i16> %w to <8 x float>
  store <8 x float> %wf, ptr %out, align 4
  %bin = getelementptr inbounds i8, ptr %in, i64 16
  %b = load <8 x i8>, ptr %bin, align 1
  %bf = uitofp <8 x i8> %b to <8 x float>
  %bout = getelementptr inbounds i8, ptr %out, i64 32
  store <8 x float> %bf, ptr %bout, align 4
  %din = getelementptr inbounds i8, ptr %in, i64 32
  %d = load <4 x double>, ptr %din, align 8
  %dw = fptosi <4 x double> %d to <4 x i16>
  %dout = getelementptr inbounds i8, ptr %out, i64 64
  store <4 x i16> %dw, ptr %dout, align 2
  %fin = getelementptr inbounds i8, ptr %in, i64 64
  %f = load <8 x float>, ptr %fin, align 4
  %fb = fptoui <8 x float> %f to <8 x i8>
  %fout = getelementptr inbounds i8, ptr %out, i64 72
  store <8 x i8> %fb, ptr %fout, align 1
  ret void
}

; abs of each lane width; qwords have no packed form before AVX-512.
define void @abs_lanes(ptr %in, ptr %out) #0 {
  %d = load <4 x i32>, ptr %in, align 16
  %ad = call <4 x i32> @llvm.abs.v4i32(<4 x i32> %d, i1 false)
  store <4 x i32> %ad, ptr %out, align 16
  %win = getelementptr inbounds i8, ptr %in, i64 16
  %wout = getelementptr inbounds i8, ptr %out, i64 16
  %w = load <8 x i16>, ptr %win, align 16
  %aw = call <8 x i16> @llvm.abs.v8i16(<8 x i16> %w, i1 false)
  store <8 x i16> %aw, ptr %wout, align 16
  %bin = getelementptr inbounds i8, ptr %in, i64 32
  %bout = getelementptr inbounds i8, ptr %out, i64 32
  %b = load <16 x i8>, ptr %bin, align 16
  %ab = call <16 x i8> @llvm.abs.v16i8(<16 x i8> %b, i1 false)
  store <16 x i8> %ab, ptr %bout, align 16
  %qin = getelementptr inbounds i8, ptr %in, i64 48
  %qout = getelementptr inbounds i8, ptr %out, i64 48
  %q = load <2 x i64>, ptr %qin, align 16
  %aq = call <2 x i64> @llvm.abs.v2i64(<2 x i64> %q, i1 false)
  store <2 x i64> %aq, ptr %qout, align 16
  ret void
}

attributes #0 = { nounwind "target-cpu"="core2" }
