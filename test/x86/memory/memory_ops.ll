; Constant-size memcpy, memmove and memset as lower_memory_intrinsics()
; expands them with the x86 policy (x86/isel/memops.py): 32-byte vectors
; with AVX, a byte splat (pshufb, vpbroadcastb) with SSSE3, a last vector
; that overlaps the one before where no integer covers the rest, LLVM's
; store budgets with no byte limit, and the .inline variants at any size.
target datalayout = "e-m:e-p270:32:32-p271:32:32-p272:64:64-i64:64-i128:128-f80:128-n8:16:32:64-S128"
target triple = "x86_64-unknown-linux-gnu"

; 32, 32 and the last 32 bytes from offset 48, one splat.
define void @memset_80(ptr %d, i8 %v) #0 {
  call void @llvm.memset.p0.i64(ptr %d, i8 %v, i64 80, i1 false)
  ret void
}

; 445.gobmk clears 400-byte boards: 13 stores, within LLVM's 16.
define void @memset_zero_400(ptr %d) #0 {
  call void @llvm.memset.p0.i64(ptr %d, i8 0, i64 400, i1 false)
  ret void
}

; 136: four vectors and an i64.
define void @memset_136(ptr %d, i8 %v) #0 {
  call void @llvm.memset.p0.i64(ptr %d, i8 %v, i64 136, i1 false)
  ret void
}

define void @memset_31_ssse3(ptr %d, i8 %v) #1 {
  call void @llvm.memset.p0.i64(ptr %d, i8 %v, i64 31, i1 false)
  ret void
}

define void @memset_31_sse2(ptr %d, i8 %v) #2 {
  call void @llvm.memset.p0.i64(ptr %d, i8 %v, i64 31, i1 false)
  ret void
}

define void @memcpy_100(ptr %d, ptr %s) #0 {
  call void @llvm.memcpy.p0.p0.i64(ptr %d, ptr %s, i64 100, i1 false)
  ret void
}

define void @memcpy_48(ptr %d, ptr %s) #0 {
  call void @llvm.memcpy.p0.p0.i64(ptr %d, ptr %s, i64 48, i1 false)
  ret void
}

define void @memmove_200(ptr %d, ptr %s) #0 {
  call void @llvm.memmove.p0.p0.i64(ptr %d, ptr %s, i64 200, i1 false)
  ret void
}

; Nine 32-byte stores are more than the copy budget of eight.
define void @memcpy_288(ptr %d, ptr %s) #0 {
  call void @llvm.memcpy.p0.p0.i64(ptr %d, ptr %s, i64 288, i1 false)
  ret void
}

define void @memcpy_inline_288(ptr %d, ptr %s) #0 {
  call void @llvm.memcpy.inline.p0.p0.i64(ptr %d, ptr %s, i64 288, i1 false)
  ret void
}

define void @memset_inline_minsize(ptr %d, i8 %v) #3 {
  call void @llvm.memset.inline.p0.i64(ptr %d, i8 %v, i64 100, i1 false)
  ret void
}

attributes #0 = { nounwind "target-cpu"="x86-64-v3" }
attributes #1 = { nounwind "target-cpu"="x86-64-v2" }
attributes #2 = { nounwind "target-cpu"="x86-64" }
attributes #3 = { minsize nounwind optsize "target-cpu"="x86-64-v3" }
