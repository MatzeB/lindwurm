target triple = "x86_64-unknown-linux-gnu"
target datalayout = "e-m:e-i64:64-f80:128-n8:16:32:64-S128"

declare <16 x i32> @llvm.masked.gather.v16i32.v16p0(<16 x ptr>, <16 x i1>, <16 x i32>)
declare void @llvm.masked.store.v16i32.p0(<16 x i32>, ptr, <16 x i1>)

define void @gather_split_mask(ptr %base, ptr %indices, ptr %bounds, ptr %output) #0 {
  %i = load <16 x i64>, ptr %indices, align 8
  %bound = load <16 x i64>, ptr %bounds, align 8
  %active = icmp ult <16 x i64> %i, %bound
  %sum = add <16 x i64> %i, splat (i64 -3)
  %index = and <16 x i64> %sum, splat (i64 31)
  %ptrs = getelementptr i32, ptr %base, <16 x i64> %index
  %values = call <16 x i32> @llvm.masked.gather.v16i32.v16p0(<16 x ptr> align 4 %ptrs, <16 x i1> %active, <16 x i32> splat (i32 -1))
  store <16 x i32> %values, ptr %output, align 4
  ret void
}

define void @gather_shared_split_mask(ptr %base, ptr %indices, ptr %bounds, ptr %output) #0 {
  %i = load <16 x i64>, ptr %indices, align 8
  %bound = load <16 x i64>, ptr %bounds, align 8
  %active = icmp ult <16 x i64> %i, %bound
  %sum = add <16 x i64> %i, splat (i64 -3)
  %index = and <16 x i64> %sum, splat (i64 31)
  %ptrs = getelementptr i32, ptr %base, <16 x i64> %index
  %values = call <16 x i32> @llvm.masked.gather.v16i32.v16p0(<16 x ptr> align 4 %ptrs, <16 x i1> %active, <16 x i32> poison)
  call void @llvm.masked.store.v16i32.p0(<16 x i32> %values, ptr align 4 %output, <16 x i1> %active)
  ret void
}

attributes #0 = { "target-cpu"="znver5" }
