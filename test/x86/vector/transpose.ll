; Strided shuffles that take lane k of every row of a matrix, the columns of
; a transpose, and packed integer abs. Checked by transpose_check.ll.
target triple = "x86_64-unknown-linux-gnu"
target datalayout = "e-m:e-i64:64-f80:128-n8:16:32:64-S128"

declare <64 x i32> @llvm.abs.v64i32(<64 x i32>, i1)
declare <4 x i32> @llvm.abs.v4i32(<4 x i32>, i1)
declare <8 x i16> @llvm.abs.v8i16(<8 x i16>, i1)
declare <16 x i8> @llvm.abs.v16i8(<16 x i8>, i1)
declare <2 x i64> @llvm.abs.v2i64(<2 x i64>, i1)
declare i32 @llvm.vector.reduce.add.v8i32(<8 x i32>)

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
