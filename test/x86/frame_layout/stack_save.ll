; llvm.stacksave copies RSP and llvm.stackrestore copies the saved value back,
; threaded with the dynamic allocas. Both take state, so a restore stays
; behind the loads, stores and calls that may still use the memory it
; releases (doc/x86_isel.md, "Stack").
target triple = "x86_64-unknown-linux-gnu"
target datalayout = "e-m:e-p270:32:32-p271:32:32-p272:64:64-i64:64-i128:128-f80:128-n8:16:32:64-S128"

declare void @use(ptr)
declare void @other()
declare ptr @llvm.stacksave.p0()
declare void @llvm.stackrestore.p0(ptr)
declare ptr @llvm.stacksave()
declare void @llvm.stackrestore(ptr)

; A variable-length array per iteration, released at its end.
define void @loop(i64 %n) {
entry:
  br label %body
body:
  %i = phi i64 [ 0, %entry ], [ %next, %body ]
  %sp = call ptr @llvm.stacksave.p0()
  %size = add i64 %i, 1
  %a = alloca i32, i64 %size, align 4
  call void @use(ptr %a)
  call void @llvm.stackrestore.p0(ptr %sp)
  %next = add i64 %i, 1
  %c = icmp ult i64 %next, %n
  br i1 %c, label %body, label %done
done:
  ret void
}

; Without an alloca, the restore still writes RSP.
define void @no_alloca() {
  %sp = call ptr @llvm.stacksave.p0()
  call void @other()
  call void @llvm.stackrestore.p0(ptr %sp)
  ret void
}

; A save after an alloca of the block saves its pointer; the alloca after
; the inner restore copies RSP again.
define i32 @nested(i64 %n) {
  %outer = call ptr @llvm.stacksave.p0()
  %a = alloca i32, i64 %n, align 4
  %inner = call ptr @llvm.stacksave.p0()
  %b = alloca i32, i64 %n, align 4
  call void @use(ptr %b)
  call void @llvm.stackrestore.p0(ptr %inner)
  %c = alloca i32, i64 %n, align 4
  call void @use(ptr %c)
  call void @use(ptr %a)
  %x = load i32, ptr %a
  call void @llvm.stackrestore.p0(ptr %outer)
  call void @other()
  ret i32 %x
}

; The array is read after the call that filled it, and the restore, in
; another block than the save, follows both.
define i32 @elsewhere(i64 %n, i1 %c) {
entry:
  %sp = call ptr @llvm.stacksave()
  br i1 %c, label %array, label %done
array:
  %a = alloca i32, i64 %n, align 4
  call void @use(ptr %a)
  %x = load i32, ptr %a
  br label %done
done:
  %r = phi i32 [ %x, %array ], [ 0, %entry ]
  call void @llvm.stackrestore(ptr %sp)
  call void @other()
  ret i32 %r
}
