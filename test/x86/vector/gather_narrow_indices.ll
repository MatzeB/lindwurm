; Narrow bounded differences, leaving arbitrary i32 inputs as qword indices.
target triple = "x86_64-unknown-linux-gnu"
target datalayout = "e-m:e-i64:64-f80:128-n8:16:32:64-S128"
declare <8 x i32> @llvm.masked.gather.v8i32.v8p0(<8 x ptr>, i32, <8 x i1>, <8 x i32>)
declare <4 x i32> @llvm.masked.gather.v4i32.v4p0(<4 x ptr>, i32, <4 x i1>, <4 x i32>)
declare <13 x i16> @llvm.masked.load.v13i16.p0(ptr, i32, <13 x i1>, <13 x i16>)
define void @gather_difference(ptr %a, ptr %b, ptr %table, ptr %out) "target-cpu"="znver4" "target-features"="+fast-gather" {
  %x = load <8 x i16>, ptr %a, align 2
  %y = load <8 x i16>, ptr %b, align 2
  %xx = zext <8 x i16> %x to <8 x i64>
  %yy = zext <8 x i16> %y to <8 x i64>
  %index = sub <8 x i64> %xx, %yy
  %p = getelementptr i32, ptr %table, <8 x i64> %index
  %values = call <8 x i32> @llvm.masked.gather.v8i32.v8p0(<8 x ptr> %p, i32 4, <8 x i1> splat (i1 true), <8 x i32> poison)
  store <8 x i32> %values, ptr %out, align 4
  ret void
}
define void @gather_sparse_difference(ptr %a, ptr %b, ptr %table, ptr %out) "target-cpu"="znver4" "target-features"="+fast-gather" {
  %x = call <13 x i16> @llvm.masked.load.v13i16.p0(ptr %a, i32 2, <13 x i1> <i1 true, i1 false, i1 false, i1 false, i1 true, i1 false, i1 false, i1 false, i1 true, i1 false, i1 false, i1 false, i1 true>, <13 x i16> poison)
  %y = call <13 x i16> @llvm.masked.load.v13i16.p0(ptr %b, i32 2, <13 x i1> <i1 true, i1 false, i1 false, i1 false, i1 true, i1 false, i1 false, i1 false, i1 true, i1 false, i1 false, i1 false, i1 true>, <13 x i16> poison)
  %xs = shufflevector <13 x i16> %x, <13 x i16> poison, <4 x i32> <i32 0, i32 4, i32 12, i32 8>
  %ys = shufflevector <13 x i16> %y, <13 x i16> poison, <4 x i32> <i32 0, i32 4, i32 12, i32 8>
  %xx = zext <4 x i16> %xs to <4 x i64>
  %yy = zext <4 x i16> %ys to <4 x i64>
  %index = sub <4 x i64> %xx, %yy
  %p = getelementptr i32, ptr %table, <4 x i64> %index
  %values = call <4 x i32> @llvm.masked.gather.v4i32.v4p0(<4 x ptr> %p, i32 4, <4 x i1> splat (i1 true), <4 x i32> poison)
  store <4 x i32> %values, ptr %out, align 4
  ret void
}
define void @gather_wide_difference(ptr %a, ptr %b, ptr %table, ptr %out) "target-cpu"="znver4" "target-features"="+fast-gather" {
  %x = load <4 x i32>, ptr %a, align 4
  %y = load <4 x i32>, ptr %b, align 4
  %xx = zext <4 x i32> %x to <4 x i64>
  %yy = zext <4 x i32> %y to <4 x i64>
  %index = sub <4 x i64> %xx, %yy
  %p = getelementptr i32, ptr %table, <4 x i64> %index
  %values = call <4 x i32> @llvm.masked.gather.v4i32.v4p0(<4 x ptr> %p, i32 4, <4 x i1> splat (i1 true), <4 x i32> poison)
  store <4 x i32> %values, ptr %out, align 4
  ret void
}
