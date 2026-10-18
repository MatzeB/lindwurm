target triple = "x86_64-unknown-linux-gnu"
target datalayout = "e-m:e-i64:64-f80:128-n8:16:32:64-S128"
declare <8 x i32> @llvm.masked.gather.v8i32.v8p0(<8 x ptr>, i32, <8 x i1>, <8 x i32>)
define void @gather_zen4(ptr %base, ptr %index_ptr, ptr %out) "target-cpu"="znver4" "target-features"="" {
entry:
  %indices = load <8 x i32>, ptr %index_ptr, align 1
  %pointers = getelementptr i32, ptr %base, <8 x i32> %indices
  %values = call <8 x i32> @llvm.masked.gather.v8i32.v8p0(<8 x ptr> %pointers, i32 4, <8 x i1> <i1 true, i1 true, i1 true, i1 true, i1 true, i1 true, i1 true, i1 true>, <8 x i32> poison)
  store <8 x i32> %values, ptr %out, align 1
  ret void
}
define void @gather_avoid(ptr %base, ptr %index_ptr, ptr %out) "target-cpu"="znver4" "target-features"="+prefer-no-gather" {
entry:
  %indices = load <8 x i32>, ptr %index_ptr, align 1
  %pointers = getelementptr i32, ptr %base, <8 x i32> %indices
  %values = call <8 x i32> @llvm.masked.gather.v8i32.v8p0(<8 x ptr> %pointers, i32 4, <8 x i1> <i1 true, i1 true, i1 true, i1 true, i1 true, i1 true, i1 true, i1 true>, <8 x i32> poison)
  store <8 x i32> %values, ptr %out, align 1
  ret void
}
define void @gather_slow(ptr %base, ptr %index_ptr, ptr %out) "target-cpu"="znver2" "target-features"="" {
entry:
  %indices = load <8 x i32>, ptr %index_ptr, align 1
  %pointers = getelementptr i32, ptr %base, <8 x i32> %indices
  %values = call <8 x i32> @llvm.masked.gather.v8i32.v8p0(<8 x ptr> %pointers, i32 4, <8 x i1> <i1 true, i1 true, i1 true, i1 true, i1 true, i1 true, i1 true, i1 true>, <8 x i32> poison)
  store <8 x i32> %values, ptr %out, align 1
  ret void
}
