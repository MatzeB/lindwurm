; Runtime checks of test/x86/regalloc_loops/queens_search.ll: the first
; placement of eight queens, and the number of solutions for eight and six.
; The exit status is the number of failures; each failure prints its name.
target datalayout = "e-m:e-p270:32:32-p271:32:32-p272:64:64-i64:64-i128:128-f80:128-n8:16:32:64-S128"
target triple = "x86_64-unknown-linux-gnu"

@size = external global i32
@solutions = external global i64
@row = external global [8 x i32]
@fore = external global [16 x i32]
@back = external global [16 x i32]
@failures = internal global i32 0

; The first solution in row order, column by column.
@expected = internal constant [8 x i32] [i32 0, i32 4, i32 7, i32 5, i32 2, i32 6, i32 1, i32 3]

@l_first_done = private constant [11 x i8] c"first_done\00"
@l_first_pos = private constant [10 x i8] c"first_pos\00"
@l_all_8 = private constant [6 x i8] c"all_8\00"
@l_all_6 = private constant [6 x i8] c"all_6\00"
@l_all_freed = private constant [10 x i8] c"all_freed\00"

declare i32 @puts(ptr)
declare void @first(i32, ptr, ptr, ptr, ptr, ptr)
declare void @all(i32)

define internal void @check(i1 %ok, ptr %label) {
entry:
  br i1 %ok, label %done, label %bad

bad:
  %n = load i32, ptr @failures, align 4
  %next = add i32 %n, 1
  store i32 %next, ptr @failures, align 4
  %ignored = call i32 @puts(ptr %label)
  br label %done

done:
  ret void
}

define internal void @fill(ptr %p, i32 %n, i32 %v) {
entry:
  br label %loop

loop:
  %i = phi i32 [ 0, %entry ], [ %i.next, %loop ]
  %q = getelementptr inbounds i32, ptr %p, i32 %i
  store i32 %v, ptr %q, align 4
  %i.next = add i32 %i, 1
  %more = icmp slt i32 %i.next, %n
  br i1 %more, label %loop, label %exit

exit:
  ret void
}

; Whether the first `n` entries of `p` and `q` are equal.
define internal i1 @same(ptr %p, ptr %q, i32 %n) {
entry:
  br label %loop

loop:
  %i = phi i32 [ 0, %entry ], [ %i.next, %next ]
  %pi = getelementptr inbounds i32, ptr %p, i32 %i
  %qi = getelementptr inbounds i32, ptr %q, i32 %i
  %a = load i32, ptr %pi, align 4
  %b = load i32, ptr %qi, align 4
  %eq = icmp eq i32 %a, %b
  br i1 %eq, label %next, label %exit

next:
  %i.next = add i32 %i, 1
  %more = icmp slt i32 %i.next, %n
  br i1 %more, label %loop, label %exit

exit:
  %result = phi i1 [ false, %loop ], [ true, %next ]
  ret i1 %result
}

; Count the solutions for `n` queens; check every entry is free again.
define internal i64 @count(i32 %n) {
entry:
  store i32 %n, ptr @size, align 4
  store i64 0, ptr @solutions, align 8
  call void @fill(ptr @row, i32 8, i32 100)
  call void @fill(ptr @fore, i32 16, i32 100)
  call void @fill(ptr @back, i32 16, i32 100)
  call void @all(i32 0)
  %freed.row = call i1 @same(ptr @row, ptr @fore, i32 8)
  %freed.diagonals = call i1 @same(ptr @fore, ptr @back, i32 16)
  %freed.fore = load i32, ptr @fore, align 4
  %freed.value = icmp eq i32 %freed.fore, 100
  %freed.0 = and i1 %freed.row, %freed.diagonals
  %freed = and i1 %freed.0, %freed.value
  call void @check(i1 %freed, ptr @l_all_freed)
  %s = load i64, ptr @solutions, align 8
  ret i64 %s
}

define i32 @main() {
entry:
  %done = alloca i32, align 4
  %rows = alloca [8 x i32], align 16
  %up = alloca [16 x i32], align 16
  %down = alloca [16 x i32], align 16
  %pos = alloca [8 x i32], align 16
  call void @fill(ptr %rows, i32 8, i32 1)
  call void @fill(ptr %up, i32 16, i32 1)
  call void @fill(ptr %down, i32 16, i32 1)
  call void @fill(ptr %pos, i32 8, i32 -1)
  call void @first(i32 0, ptr %done, ptr %rows, ptr %up, ptr %down, ptr %pos)
  %d = load i32, ptr %done, align 4
  %found = icmp eq i32 %d, 1
  call void @check(i1 %found, ptr @l_first_done)
  %right = call i1 @same(ptr %pos, ptr @expected, i32 8)
  call void @check(i1 %right, ptr @l_first_pos)
  %eight = call i64 @count(i32 8)
  %ok8 = icmp eq i64 %eight, 92
  call void @check(i1 %ok8, ptr @l_all_8)
  %six = call i64 @count(i32 6)
  %ok6 = icmp eq i64 %six, 4
  call void @check(i1 %ok6, ptr @l_all_6)
  %failures = load i32, ptr @failures, align 4
  ret i32 %failures
}
