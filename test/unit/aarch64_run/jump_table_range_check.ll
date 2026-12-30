target datalayout = "e-m:e-p270:32:32-p271:32:32-p272:64:64-i8:8:32-i16:16:32-i64:64-i128:128-n32:64-S128-Fn32"
target triple = "aarch64-unknown-linux-gnu"

; Calls f of jump_table_range.ll and its llc copy with values in and far
; beyond the table, and reports a difference.

declare i32 @puts(ptr)
declare i32 @f(i32, i32)
declare i32 @ref_f(i32, i32)

@name = private constant [2 x i8] c"f\00"
@values = private constant [8 x i32] [i32 0, i32 5, i32 13, i32 14, i32 255, i32 65536, i32 -294967296, i32 -1]

define i32 @main() {
entry:
  br label %loop
loop:
  %k = phi i64 [ 0, %entry ], [ %k.next, %next ]
  %bad = phi i32 [ 0, %entry ], [ %bad.next, %next ]
  %p = getelementptr [8 x i32], ptr @values, i64 0, i64 %k
  %y = load i32, ptr %p
  %got = call i32 @f(i32 %y, i32 3)
  %want = call i32 @ref_f(i32 %y, i32 3)
  %same = icmp eq i32 %got, %want
  br i1 %same, label %next, label %fail
fail:
  call i32 @puts(ptr @name)
  br label %next
next:
  %failed = phi i32 [ 0, %loop ], [ 1, %fail ]
  %bad.next = add i32 %bad, %failed
  %k.next = add i64 %k, 1
  %more = icmp ult i64 %k.next, 8
  br i1 %more, label %loop, label %exit
exit:
  ret i32 %bad.next
}
