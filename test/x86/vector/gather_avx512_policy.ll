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

; Constant row addresses under a dynamic group offset, as in lencod block.c.
@row_table = external global [256 x i32]
declare <4 x i32> @llvm.masked.gather.v4i32.v4p0(<4 x ptr>, i32, <4 x i1>, <4 x i32>)
define void @gather_rows(i64 %group, ptr %out) "target-cpu"="znver4" "target-features"="+fast-gather" {
entry:
  %pointers = getelementptr [256 x i8], <4 x ptr> getelementptr ([64 x i8], ptr @row_table, <4 x i64> <i64 0, i64 1, i64 2, i64 3>), i64 %group
  %values = call <4 x i32> @llvm.masked.gather.v4i32.v4p0(<4 x ptr> %pointers, i32 4, <4 x i1> <i1 true, i1 true, i1 true, i1 true>, <4 x i32> poison)
  store <4 x i32> %values, ptr %out, align 1
  ret void
}

; A full XMM of data keeps vector indices and results in registers, even
; without fast-gather tuning. Sub-XMM data and explicit avoidance expand.
define void @gather_short(ptr %base, ptr %index_ptr, ptr %out) "target-cpu"="znver4" {
entry:
  %indices = load <4 x i32>, ptr %index_ptr, align 1
  %pointers = getelementptr i32, ptr %base, <4 x i32> %indices
  %values = call <4 x i32> @llvm.masked.gather.v4i32.v4p0(<4 x ptr> %pointers, i32 4, <4 x i1> splat (i1 true), <4 x i32> poison)
  store <4 x i32> %values, ptr %out, align 1
  ret void
}

; Explicit avoidance also applies to a full XMM of data.
define void @gather_short_avoid(ptr %base, ptr %index_ptr, ptr %out) "target-cpu"="znver4" "target-features"="+prefer-no-gather" {
entry:
  %indices = load <4 x i32>, ptr %index_ptr, align 1
  %pointers = getelementptr i32, ptr %base, <4 x i32> %indices
  %values = call <4 x i32> @llvm.masked.gather.v4i32.v4p0(<4 x ptr> %pointers, i32 4, <4 x i1> splat (i1 true), <4 x i32> poison)
  store <4 x i32> %values, ptr %out, align 1
  ret void
}

declare <2 x i32> @llvm.masked.gather.v2i32.v2p0(<2 x ptr>, i32, <2 x i1>, <2 x i32>)
define void @gather_half(ptr %base, ptr %index_ptr, ptr %out) "target-cpu"="znver4" {
entry:
  %indices = load <2 x i32>, ptr %index_ptr, align 1
  %pointers = getelementptr i32, ptr %base, <2 x i32> %indices
  %values = call <2 x i32> @llvm.masked.gather.v2i32.v2p0(<2 x ptr> %pointers, i32 4, <2 x i1> splat (i1 true), <2 x i32> poison)
  store <2 x i32> %values, ptr %out, align 1
  ret void
}

; Inactive lanes use null pointers: neither may be accessed.
define void @gather_short_masked(ptr %base, ptr %index_ptr, ptr %out) "target-cpu"="znver4" {
entry:
  %indices = load <4 x i32>, ptr %index_ptr, align 1
  %pointers = getelementptr i32, ptr %base, <4 x i32> %indices
  %safe = select <4 x i1> <i1 true, i1 false, i1 true, i1 false>, <4 x ptr> %pointers, <4 x ptr> zeroinitializer
  %values = call <4 x i32> @llvm.masked.gather.v4i32.v4p0(<4 x ptr> %safe, i32 4, <4 x i1> <i1 true, i1 false, i1 true, i1 false>, <4 x i32> <i32 71, i32 72, i32 73, i32 74>)
  store <4 x i32> %values, ptr %out, align 1
  ret void
}
