; Sign extensions of sums of two values, and a load that a sign extension
; and a `zext nneg` both read (isel/generic_rewrite.py).
target datalayout = "e-m:e-p270:32:32-p271:32:32-p272:64:64-i64:64-i128:128-f80:128-n8:16:32:64-S128"
target triple = "x86_64-unknown-linux-gnu"

; gobmk's accumulate_influence: a square from the queue plus an offset loaded
; before the loop indexes the board and goes back into the queue. The square
; is loaded extended for its own index and the offset extended once before
; the loop, so the sum is one 64-bit `lea`, not a 32-bit one and a `movslq`.
define void @square_plus_offset(ptr %queue, ptr %board, ptr %delta, ptr %out, i64 %n) {
entry:
  %offset = load i32, ptr %delta, align 4
  br label %loop

loop:
  %k = phi i64 [ 0, %entry ], [ %k.next, %latch ]
  %square.address = getelementptr i32, ptr %queue, i64 %k
  %square = load i32, ptr %square.address, align 4
  %square.index = sext i32 %square to i64
  %own = getelementptr i8, ptr %board, i64 %square.index
  %own.color = load i8, ptr %own, align 1
  %own.empty = icmp eq i8 %own.color, 0
  br i1 %own.empty, label %latch, label %neighbour

neighbour:
  %next = add nsw i32 %offset, %square
  %next.index = sext i32 %next to i64
  %field = getelementptr i8, ptr %board, i64 %next.index
  %color = load i8, ptr %field, align 1
  %empty = icmp eq i8 %color, 0
  br i1 %empty, label %push, label %latch

push:
  %slot = getelementptr i32, ptr %out, i64 %k
  store i32 %next, ptr %slot, align 4
  br label %latch

latch:
  %k.next = add nuw i64 %k, 1
  %done = icmp eq i64 %k.next, %n
  br i1 %done, label %exit, label %loop

exit:
  ret void
}

; Outside a loop, extending both arguments would cost an instruction more:
; the extension stays behind the `add`.
define i8 @two_arguments(ptr %board, i32 %pos, i32 %offset) {
  %sum = add nsw i32 %pos, %offset
  %index = sext i32 %sum to i64
  %field = getelementptr i8, ptr %board, i64 %index
  %color = load i8, ptr %field, align 1
  ret i8 %color
}

; A count both sign extended and, where it is known to be positive, zero
; extended `nneg`: one `movslq (mem)` serves both.
define i64 @count_signed_and_nonnegative(ptr %p, ptr %table) {
entry:
  %count = load i32, ptr %p, align 4
  %index = sext i32 %count to i64
  %slot = getelementptr i64, ptr %table, i64 %index
  %v = load i64, ptr %slot, align 8
  %positive = icmp sgt i32 %count, 0
  br i1 %positive, label %scaled, label %exit

scaled:
  %wide = zext nneg i32 %count to i64
  %r = mul i64 %v, %wide
  ret i64 %r

exit:
  ret i64 %v
}

; Each signed table offset can be loaded wide; the shared byte needs one
; zero extension for both sums.
define i64 @byte_plus_offsets(ptr %byte, ptr %offsets) {
  %b = load i8, ptr %byte, align 1
  %unsigned = zext i8 %b to i32
  %left = load i32, ptr %offsets, align 4
  %right.ptr = getelementptr i32, ptr %offsets, i64 1
  %right = load i32, ptr %right.ptr, align 4
  %a = add nsw i32 %unsigned, %left
  %c = add nsw i32 %right, %unsigned
  %a.wide = sext i32 %a to i64
  %c.wide = sext i32 %c to i64
  %result = add i64 %a.wide, %c.wide
  ret i64 %result
}

; A wrapping sum must still wrap before sign extension.
define i64 @byte_plus_wrapping_offset(ptr %byte, ptr %offset) {
  %b = load i8, ptr %byte, align 1
  %unsigned = zext i8 %b to i32
  %delta = load i32, ptr %offset, align 4
  %sum = add i32 %unsigned, %delta
  %wide = sext i32 %sum to i64
  ret i64 %wide
}
