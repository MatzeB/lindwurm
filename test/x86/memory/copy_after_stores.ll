; A copy whose source a store before it in its block wrote only in part
; reads in pieces that end where the stores do (split_at_stores() of
; isel/lower_memops.py): a 16-byte read of two 8-byte stores waits for them
; to retire. Pieces that a store wrote whole take its value.
target datalayout = "e-m:e-p270:32:32-p271:32:32-p272:64:64-i64:64-i128:128-f80:128-n8:16:32:64-S128"
target triple = "x86_64-unknown-linux-gnu"

declare void @use(ptr)
declare void @llvm.memcpy.p0.p0.i64(ptr, ptr, i64, i1)
declare void @llvm.memmove.p0.p0.i64(ptr, ptr, i64, i1)

; std::function's move: the reference and a null manager, copied out.
define void @two_words(ptr %object) #0 {
  %src = alloca [32 x i8], align 8
  %dst = alloca [32 x i8], align 8
  %src.8 = getelementptr inbounds nuw i8, ptr %src, i64 8
  %bits = ptrtoint ptr %object to i64
  store i64 0, ptr %src.8, align 8
  store i64 %bits, ptr %src, align 8
  call void @llvm.memcpy.p0.p0.i64(ptr align 8 %dst, ptr align 8 %src, i64 16, i1 false)
  call void @use(ptr %src)
  call void @use(ptr %dst)
  ret void
}

; folly::Function's: one word stored, the other never written.
define void @one_word(ptr %object) #0 {
  %src = alloca [64 x i8], align 16
  %dst = alloca [64 x i8], align 16
  store ptr %object, ptr %src, align 16
  call void @llvm.memcpy.p0.p0.i64(ptr align 16 %dst, ptr align 16 %src, i64 16, i1 false)
  call void @use(ptr %src)
  call void @use(ptr %dst)
  ret void
}

; A dword in the middle of a 32-byte copy.
define void @inner_dword(ptr %src, ptr %dst, i32 %x) #0 {
  %at = getelementptr inbounds nuw i8, ptr %src, i64 4
  store i32 %x, ptr %at, align 4
  call void @llvm.memcpy.p0.p0.i64(ptr align 8 %dst, ptr align 8 %src, i64 32, i1 false)
  ret void
}

; The younger 16-byte store covers the older word: one read.
define void @covered(ptr %src, ptr %dst, i64 %x, <2 x i64> %v) #0 {
  store i64 %x, ptr %src, align 8
  store <2 x i64> %v, ptr %src, align 8
  call void @llvm.memcpy.p0.p0.i64(ptr align 8 %dst, ptr align 8 %src, i64 16, i1 false)
  ret void
}

; A store at an unknown distance ends the search: the copy stays whole.
define void @unknown_distance(ptr %src, ptr %dst, i64 %i, i64 %x) #0 {
  %at = getelementptr inbounds i64, ptr %src, i64 %i
  store i64 %x, ptr %at, align 8
  call void @llvm.memcpy.p0.p0.i64(ptr align 8 %dst, ptr align 8 %src, i64 16, i1 false)
  ret void
}

; A memmove reads its source the same way.
define void @move_words(ptr %p, i64 %x) #0 {
  %src = getelementptr inbounds nuw i8, ptr %p, i64 8
  store i64 %x, ptr %src, align 8
  call void @llvm.memmove.p0.p0.i64(ptr align 8 %p, ptr align 8 %src, i64 16, i1 false)
  ret void
}

attributes #0 = { nounwind "target-cpu"="x86-64-v3" }
