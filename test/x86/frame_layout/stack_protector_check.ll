; Runs @fill, protected by sspstrong: within its buffer it returns, past it
; __stack_chk_fail aborts the program (cg.stack_protector.t).

target triple = "x86_64-unknown-linux-gnu"
target datalayout = "e-m:e-i64:64-f80:128-n8:16:32:64-S128"

declare void @llvm.memset.p0.i64(ptr, i8, i64, i1)
declare i32 @puts(ptr)

@done = private constant [9 x i8] c"returned\00"

define void @sink(ptr %p) noinline {
entry:
  ret void
}

define void @fill(i64 %n) noinline sspstrong {
entry:
  %buf = alloca [16 x i8], align 16
  call void @llvm.memset.p0.i64(ptr %buf, i8 65, i64 %n, i1 false)
  call void @sink(ptr %buf)
  ret void
}

; With no arguments fill 16 bytes, with one 64.
define i32 @main(i32 %argc, ptr %argv) {
entry:
  %over = icmp sgt i32 %argc, 1
  %n = select i1 %over, i64 64, i64 16
  call void @fill(i64 %n)
  %r = call i32 @puts(ptr @done)
  ret i32 0
}
