target triple = "x86_64-unknown-linux-gnu"
target datalayout = "e-m:e-p270:32:32-p271:32:32-p272:64:64-i64:64-i128:128-f80:128-n8:16:32:64-S128"

declare void @llvm.masked.scatter.v16i32.v16p0(<16 x i32>, <16 x ptr>, <16 x i1>)
declare void @llvm.masked.scatter.v4i64.v4p0(<4 x i64>, <4 x ptr>, <4 x i1>)

define void @scatter_dwords(ptr %base, ptr %offsets, ptr %data) #0 {
  %index = load <16 x i64>, ptr %offsets, align 8
  %value = load <16 x i32>, ptr %data, align 4
  %pointers = getelementptr i32, ptr %base, <16 x i64> %index
  call void @llvm.masked.scatter.v16i32.v16p0(<16 x i32> %value, <16 x ptr> align 4 %pointers, <16 x i1> splat (i1 true))
  ret void
}

define void @scatter_qwords(ptr %base, ptr %offsets) #0 {
  %index = load <4 x i64>, ptr %offsets, align 8
  %pointers = getelementptr i8, ptr %base, <4 x i64> %index
  call void @llvm.masked.scatter.v4i64.v4p0(<4 x i64> <i64 7, i64 999, i64 13, i64 42>, <4 x ptr> align 8 %pointers, <4 x i1> <i1 true, i1 false, i1 true, i1 true>)
  ret void
}

attributes #0 = { "min-legal-vector-width"="0" "target-cpu"="x86-64-v4" }
