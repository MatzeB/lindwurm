target triple = "x86_64-unknown-linux-gnu"
target datalayout = "e-m:e-i64:64-f80:128-n8:16:32:64-S128"

declare <8 x i64> @llvm.masked.gather.v8i64.v8p0(<8 x ptr>, <8 x i1>, <8 x i64>)
declare i32 @llvm.experimental.vector.extract.last.active.v8i32(<8 x i32>, <8 x i1>, i32)

define i32 @last_matching_lane(ptr %addresses) #0 {
  %pointers = load <8 x ptr>, ptr %addresses, align 8
  %values = call <8 x i64> @llvm.masked.gather.v8i64.v8p0(<8 x ptr> align 8 %pointers, <8 x i1> splat (i1 true), <8 x i64> poison)
  %mask = icmp ne <8 x i64> %values, splat (i64 1)
  %last = call i32 @llvm.experimental.vector.extract.last.active.v8i32(<8 x i32> <i32 0, i32 1, i32 2, i32 3, i32 4, i32 5, i32 6, i32 7>, <8 x i1> %mask, i32 -1)
  ret i32 %last
}

attributes #0 = { "target-cpu"="znver5" }
