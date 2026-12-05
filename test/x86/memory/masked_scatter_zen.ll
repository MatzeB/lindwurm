target triple = "x86_64-unknown-linux-gnu"
target datalayout = "e-m:e-p270:32:32-p271:32:32-p272:64:64-i64:64-i128:128-f80:128-n8:16:32:64-S128"

declare void @llvm.masked.scatter.v4i64.v4p0(<4 x i64>, <4 x ptr>, <4 x i1>)

; The ISA admits a native scatter. The tuning CPU prefers lane stores.
define void @scatter_zen5(ptr %base, ptr %offsets, ptr %data) #0 {
  %index = load <4 x i64>, ptr %offsets, align 8
  %values = load <4 x i64>, ptr %data, align 8
  %pointers = getelementptr i8, ptr %base, <4 x i64> %index
  call void @llvm.masked.scatter.v4i64.v4p0(<4 x i64> %values, <4 x ptr> align 8 %pointers, <4 x i1> <i1 true, i1 false, i1 true, i1 true>)
  ret void
}

define void @scatter_zen4(ptr %base, ptr %offsets, ptr %data) #1 {
  %index = load <4 x i64>, ptr %offsets, align 8
  %values = load <4 x i64>, ptr %data, align 8
  %pointers = getelementptr i8, ptr %base, <4 x i64> %index
  call void @llvm.masked.scatter.v4i64.v4p0(<4 x i64> %values, <4 x ptr> align 8 %pointers, <4 x i1> <i1 true, i1 false, i1 true, i1 true>)
  ret void
}

attributes #0 = { "target-cpu"="x86-64-v4" "tune-cpu"="znver5" }
attributes #1 = { "target-cpu"="x86-64-v4" "tune-cpu"="znver4" }
