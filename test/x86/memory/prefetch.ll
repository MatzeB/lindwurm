; llvm.prefetch as llc selects it: PREFETCHT0, T1, T2 or NTA by locality,
; PREFETCHW for a write where the CPU has it, PREFETCHIT0 or T1 for an
; instruction prefetch where it has those, else nothing. The address folds into the memory operand. prefetch_asm.mi
; holds the assembly.
target datalayout = "e-m:e-p270:32:32-p271:32:32-p272:64:64-i64:64-i128:128-f80:128-n8:16:32:64-S128"
target triple = "x86_64-unknown-linux-gnu"
define void @prefetches(ptr %p, i64 %i) {
  %q = getelementptr inbounds i8, ptr %p, i64 %i
  call void @llvm.prefetch.p0(ptr %q, i32 0, i32 3, i32 1)
  %r = getelementptr inbounds i8, ptr %p, i64 64
  call void @llvm.prefetch.p0(ptr %r, i32 0, i32 2, i32 1)
  call void @llvm.prefetch.p0(ptr %p, i32 0, i32 1, i32 1)
  call void @llvm.prefetch.p0(ptr %p, i32 0, i32 0, i32 1)
  call void @llvm.prefetch.p0(ptr %p, i32 1, i32 3, i32 1)
  call void @llvm.prefetch.p0(ptr %p, i32 0, i32 3, i32 0)
  ret void
}

define void @prefetch_write(ptr %p) #0 {
  call void @llvm.prefetch.p0(ptr %p, i32 1, i32 3, i32 1)
  ret void
}

; PREFETCHI has the two highest localities only.
define void @prefetch_code(ptr %p) "target-features"="+prefetchi" {
  call void @llvm.prefetch.p0(ptr @prefetch_code, i32 0, i32 3, i32 0)
  %q = getelementptr i8, ptr %p, i64 64
  call void @llvm.prefetch.p0(ptr %q, i32 0, i32 2, i32 0)
  call void @llvm.prefetch.p0(ptr %p, i32 0, i32 1, i32 0)
  ret void
}

declare void @llvm.prefetch.p0(ptr, i32, i32, i32)

attributes #0 = { "target-features"="+prfchw" }
