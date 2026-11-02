; Tail-return duplication runs while memory and masked calls are intact.
; The zero/store arms must return directly, without sharing the call arm's
; frame restoration. The variable mask also splits the duplicated return's
; block during memory rewriting.
target triple = "x86_64-unknown-linux-gnu"
target datalayout = "e-m:e-p270:32:32-p271:32:32-p272:64:64-i64:64-i128:128-f80:128-n8:16:32:64-S128"

declare void @slow(ptr)
declare i32 @memcmp(ptr, ptr, i64)
declare i32 @other_compare(ptr, ptr)
declare void @llvm.memset.p0.i64(ptr, i8, i64, i1)
declare void @llvm.masked.store.v2i32.p0(<2 x i32>, ptr, i32, <2 x i1>)

define void @tail_memset(ptr %out, i1 %fast) #0 {
entry:
  br i1 %fast, label %clear, label %call
clear:
  tail call void @llvm.memset.p0.i64(ptr align 8 %out, i8 0, i64 24, i1 false)
  br label %done
call:
  call void @slow(ptr %out)
  br label %done
done:
  ret void
}

define void @tail_masked_store(ptr %out, i1 %fast, i32 %bits) #0 {
entry:
  %first = trunc i32 %bits to i1
  %shift = lshr i32 %bits, 1
  %second = trunc i32 %shift to i1
  %partial = insertelement <2 x i1> poison, i1 %first, i64 0
  %mask = insertelement <2 x i1> %partial, i1 %second, i64 1
  br i1 %fast, label %store, label %call
store:
  tail call void @llvm.masked.store.v2i32.p0(<2 x i32> <i32 11, i32 22>, ptr %out, i32 4, <2 x i1> %mask)
  br label %done
call:
  call void @slow(ptr %out)
  br label %done
done:
  ret void
}

; Memcmp is expanded before return duplication, so the expanded arm keeps
; its shared return instead of being treated as a surviving tail call.
define i32 @tail_memcmp(ptr %left, ptr %right, i1 %fast) #0 {
entry:
  br i1 %fast, label %compare, label %call
compare:
  %result = tail call i32 @memcmp(ptr %left, ptr %right, i64 1)
  br label %done
call:
  %other = call i32 @other_compare(ptr %left, ptr %right)
  br label %done
done:
  %value = phi i32 [ %result, %compare ], [ %other, %call ]
  ret i32 %value
}

attributes #0 = { nounwind "target-cpu"="x86-64" }
