; Shuffles of vectors with an odd number of lanes, which fill a YMM register
; only with their padding, to narrower results and to their own width.
target datalayout = "e-m:e-p270:32:32-p271:32:32-p272:64:64-i64:64-i128:128-f80:128-n8:16:32:64-S128"
target triple = "x86_64-unknown-linux-gnu"
define void @half_v14_v8(ptr %out, ptr %p) #0 {
  %a = load <14 x half>, ptr %p, align 1
  %s = shufflevector <14 x half> %a, <14 x half> poison, <8 x i32> <i32 13, i32 12, i32 9, i32 8, i32 5, i32 4, i32 1, i32 0>
  store <8 x half> %s, ptr %out, align 1
  ret void
}
define void @mask_v5_v2(ptr %out, ptr %p) #0 {
  %a = load <5 x half>, ptr %p, align 1
  %x = fcmp ogt <5 x half> %a, zeroinitializer
  %s = shufflevector <5 x i1> %x, <5 x i1> poison, <2 x i32> <i32 0, i32 4>
  %e = sext <2 x i1> %s to <2 x i64>
  store <2 x i64> %e, ptr %out, align 1
  ret void
}
define void @word_v13_v5(ptr %out, ptr %p) #0 {
  %a = load <13 x i16>, ptr %p, align 1
  %s = shufflevector <13 x i16> %a, <13 x i16> poison, <5 x i32> <i32 12, i32 0, i32 7, i32 9, i32 3>
  store <5 x i16> %s, ptr %out, align 1
  ret void
}
define void @word_v14_v14(ptr %out, ptr %p) #0 {
  %a = load <14 x i16>, ptr %p, align 1
  %q = getelementptr i8, ptr %p, i64 64
  %y = load <14 x i16>, ptr %q, align 1
  %s = shufflevector <14 x i16> %a, <14 x i16> %y, <14 x i32> <i32 13, i32 1, i32 27, i32 3, i32 15, i32 5, i32 6, i32 20, i32 8, i32 9, i32 0, i32 11, i32 12, i32 26>
  store <14 x i16> %s, ptr %out, align 1
  ret void
}
define void @byte_v27_v9(ptr %out, ptr %p) #0 {
  %a = load <27 x i8>, ptr %p, align 1
  %s = shufflevector <27 x i8> %a, <27 x i8> poison, <9 x i32> <i32 26, i32 0, i32 17, i32 3, i32 16, i32 15, i32 9, i32 1, i32 25>
  store <9 x i8> %s, ptr %out, align 1
  ret void
}
define void @dword_v7_v3(ptr %out, ptr %p) #0 {
  %a = load <7 x i32>, ptr %p, align 1
  %s = shufflevector <7 x i32> %a, <7 x i32> poison, <3 x i32> <i32 6, i32 0, i32 5>
  store <3 x i32> %s, ptr %out, align 1
  ret void
}
define void @float_v6_v4(ptr %out, ptr %p) #0 {
  %a = load <6 x float>, ptr %p, align 1
  %q = getelementptr i8, ptr %p, i64 64
  %y = load <6 x float>, ptr %q, align 1
  %s = shufflevector <6 x float> %a, <6 x float> %y, <4 x i32> <i32 5, i32 7, i32 0, i32 10>
  store <4 x float> %s, ptr %out, align 1
  ret void
}
define void @qword_v3_v2(ptr %out, ptr %p) #0 {
  %a = load <3 x i64>, ptr %p, align 1
  %s = shufflevector <3 x i64> %a, <3 x i64> poison, <2 x i32> <i32 2, i32 0>
  store <2 x i64> %s, ptr %out, align 1
  ret void
}
attributes #0 = { "target-cpu"="haswell" "tune-cpu"="znver4" }
