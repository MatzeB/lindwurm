; Execution checker for indirectbr_multi.ll, compiled by cg_test.py
; independently of it. A failed check prints its name; main returns the
; number of failures.
target triple = "x86_64-unknown-linux-gnu"
target datalayout = "e-m:e-p270:32:32-p271:32:32-p272:64:64-i64:64-i128:128-f80:128-n8:16:32:64-S128"

@failures = internal global i32 0
declare i32 @puts(ptr)
declare i64 @run(ptr, i64, i64)
declare i32 @groups(i32, i32)
declare i32 @overwrite(i1)

define internal void @check(i1 %ok, ptr %name) {
entry:
  br i1 %ok, label %done, label %failed
failed:
  %ignored = call i32 @puts(ptr %name)
  %n = load i32, ptr @failures
  %next = add i32 %n, 1
  store i32 %next, ptr @failures
  br label %done
done:
  ret void
}

; add 5, mul 3, neg, repeat, halt.
@program = internal constant [7 x i32] [i32 1, i32 5, i32 2, i32 3, i32 3, i32 4, i32 0]
; mul 4, add -3, halt.
@straight = internal constant [5 x i32] [i32 2, i32 4, i32 1, i32 -3, i32 0]
; neg, repeat, halt.
@negate = internal constant [3 x i32] [i32 3, i32 4, i32 0]
; repeat, halt.
@spin = internal constant [2 x i32] [i32 4, i32 0]

@name.program = private constant [12 x i8] c"run program\00"
@name.empty = private constant [10 x i8] c"run empty\00"
@name.straight = private constant [13 x i8] c"run straight\00"
@name.negate = private constant [11 x i8] c"run negate\00"
@name.spin = private constant [9 x i8] c"run spin\00"
@name.left = private constant [12 x i8] c"groups left\00"
@name.out = private constant [11 x i8] c"groups out\00"
@name.right = private constant [13 x i8] c"groups right\00"
@name.both = private constant [12 x i8] c"groups both\00"
@name.large = private constant [13 x i8] c"groups large\00"
@name.old = private constant [14 x i8] c"overwrite old\00"
@name.new = private constant [14 x i8] c"overwrite new\00"

define i32 @main() {
entry:
  ; Three rounds of -((acc + 5) * 3) from 1: -18, 39, -132.
  %program = call i64 @run(ptr @program, i64 1, i64 3)
  %program.ok = icmp eq i64 %program, -132
  call void @check(i1 %program.ok, ptr @name.program)
  ; No rounds: the direct branch to halt.
  %empty = call i64 @run(ptr @program, i64 7, i64 0)
  %empty.ok = icmp eq i64 %empty, 7
  call void @check(i1 %empty.ok, ptr @name.empty)
  %straight = call i64 @run(ptr @straight, i64 2, i64 1)
  %straight.ok = icmp eq i64 %straight, 5
  call void @check(i1 %straight.ok, ptr @name.straight)
  %negate = call i64 @run(ptr @negate, i64 1, i64 2)
  %negate.ok = icmp eq i64 %negate, 1
  call void @check(i1 %negate.ok, ptr @name.negate)
  %spin = call i64 @run(ptr @spin, i64 5, i64 4)
  %spin.ok = icmp eq i64 %spin, 5
  call void @check(i1 %spin.ok, ptr @name.spin)
  ; entry, left, far, small: (1 + 100) ^ 85.
  %left = call i32 @groups(i32 0, i32 1)
  %left.ok = icmp eq i32 %left, 48
  call void @check(i1 %left.ok, ptr @name.left)
  ; entry, both, pick, out: 1 * 3.
  %out = call i32 @groups(i32 1, i32 1)
  %out.ok = icmp eq i32 %out, 3
  call void @check(i1 %out.ok, ptr @name.out)
  ; entry, both, pick, right, far, small: (10 * 3 + 7) ^ 85.
  %right = call i32 @groups(i32 2, i32 10)
  %right.ok = icmp eq i32 %right, 112
  call void @check(i1 %right.ok, ptr @name.right)
  ; entry, both, pick, out: 300 * 3.
  %both = call i32 @groups(i32 3, i32 300)
  %both.ok = icmp eq i32 %both, 900
  call void @check(i1 %both.ok, ptr @name.both)
  ; entry, left, far, large: -((200 + 100) ^ 85).
  %large = call i32 @groups(i32 0, i32 200)
  %large.ok = icmp eq i32 %large, -377
  call void @check(i1 %large.ok, ptr @name.large)
  ; The first call finds the slot as initialized, the second as the first
  ; call left it.
  %old = call i32 @overwrite(i1 true)
  %old.ok = icmp eq i32 %old, 1
  call void @check(i1 %old.ok, ptr @name.old)
  %new = call i32 @overwrite(i1 false)
  %new.ok = icmp eq i32 %new, 20
  call void @check(i1 %new.ok, ptr @name.new)
  %failures = load i32, ptr @failures
  ret i32 %failures
}
