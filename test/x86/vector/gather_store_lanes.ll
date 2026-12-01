; A column gathered and stored back lane by lane, as Gram-Schmidt's
; vectorized update does: the stores read the gather's byte offsets, each
; index already multiplied by the row's 9600 bytes, and multiply nothing.
target triple = "x86_64-unknown-linux-gnu"
target datalayout = "e-m:e-p270:32:32-p271:32:32-p272:64:64-i64:64-i128:128-f80:128-n8:16:32:64-S128"

define void @column(ptr %base, <4 x i64> %rows, <4 x double> %scale) #0 {
  %ptrs = getelementptr inbounds nuw [9600 x i8], ptr %base, <4 x i64> %rows
  %v = tail call <4 x double> @llvm.masked.gather.v4f64.v4p0(<4 x ptr> align 8 %ptrs, <4 x i1> splat (i1 true), <4 x double> poison)
  %r = fmul <4 x double> %v, %scale
  %r0 = extractelement <4 x double> %r, i64 0
  %p0 = extractelement <4 x ptr> %ptrs, i64 0
  store double %r0, ptr %p0, align 8
  %r1 = extractelement <4 x double> %r, i64 1
  %p1 = extractelement <4 x ptr> %ptrs, i64 1
  store double %r1, ptr %p1, align 8
  %r2 = extractelement <4 x double> %r, i64 2
  %p2 = extractelement <4 x ptr> %ptrs, i64 2
  store double %r2, ptr %p2, align 8
  %r3 = extractelement <4 x double> %r, i64 3
  %p3 = extractelement <4 x ptr> %ptrs, i64 3
  store double %r3, ptr %p3, align 8
  ret void
}

declare <4 x double> @llvm.masked.gather.v4f64.v4p0(<4 x ptr>, <4 x i1>, <4 x double>)

attributes #0 = { "target-cpu"="raptorlake" "target-features"="+avx2,+avx" }
