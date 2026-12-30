target datalayout = "e-m:e-p270:32:32-p271:32:32-p272:64:64-i8:8:32-i16:16:32-i64:64-i128:128-n32:64-S128-Fn32"
target triple = "aarch64-unknown-linux-gnu"

; Calls switch_in_loop of jump_table_loop.ll and its llc copy for every case
; and a few trip counts, and reports a difference.

declare i32 @puts(ptr)
declare i32 @switch_in_loop(i32, i32)
declare i32 @ref_switch_in_loop(i32, i32)

@name = private constant [15 x i8] c"switch_in_loop\00"
@trips = private constant [5 x i32] [i32 -1, i32 0, i32 1, i32 2, i32 7]

define i32 @g(i32 %x) {
  %r = add i32 %x, 1
  ret i32 %r
}

define i32 @main() {
entry:
  br label %loop
loop:
  %k = phi i32 [ 0, %entry ], [ %k.next, %next ]
  %bad = phi i32 [ 0, %entry ], [ %bad.next, %next ]
  %x = udiv i32 %k, 5
  %t = urem i32 %k, 5
  %index = zext i32 %t to i64
  %p = getelementptr [5 x i32], ptr @trips, i64 0, i64 %index
  %y = load i32, ptr %p
  %got = call i32 @switch_in_loop(i32 %x, i32 %y)
  %want = call i32 @ref_switch_in_loop(i32 %x, i32 %y)
  %same = icmp eq i32 %got, %want
  br i1 %same, label %next, label %fail
fail:
  call i32 @puts(ptr @name)
  br label %next
next:
  %failed = phi i32 [ 0, %loop ], [ 1, %fail ]
  %bad.next = add i32 %bad, %failed
  %k.next = add i32 %k, 1
  %more = icmp ult i32 %k.next, 60
  br i1 %more, label %loop, label %exit
exit:
  ret i32 %bad.next
}
