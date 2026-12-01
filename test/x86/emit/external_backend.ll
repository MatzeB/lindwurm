target datalayout = "e-m:e-p270:32:32-p271:32:32-p272:64:64-i64:64-i128:128-f80:128-n8:16:32:64-S128"
target triple = "x86_64-unknown-linux-gnu"

@counter = thread_local global i32 7, align 4

define i32 @read_counter() {
  %value = load i32, ptr @counter, align 4
  ret i32 %value
}

define i32 @answer() {
  ret i32 42
}

!llvm.module.flags = !{!0}
!0 = !{i32 8, !"PIC Level", i32 2}
