; Execution checker compiled by cg_test.py, independently of the tested module.
; A failed check prints its name; main returns the number of failures.
target triple = "x86_64-unknown-linux-gnu"
target datalayout = "e-m:e-i64:64-f80:128-n8:16:32:64-S128"

@failures = internal global i32 0
declare i32 @puts(ptr)

declare void @abs_v2i64(ptr, ptr)
declare void @abs_v4i64(ptr, ptr)
declare void @abs_v4i32(ptr, ptr)
declare i64 @abs_difference_sum(ptr, ptr)

@name_v2i64 = private constant [10 x i8] c"abs_v2i64\00"
@name_v4i64 = private constant [10 x i8] c"abs_v4i64\00"
@name_v4i32 = private constant [10 x i8] c"abs_v4i32\00"
@name_sum = private constant [19 x i8] c"abs_difference_sum\00"

; The tested functions load and store whole vectors without an alignment,
; so at their ABI alignment: 16 bytes for <2 x i64>, 32 for <4 x i64>.
@input = internal global [4 x i64] zeroinitializer, align 32
@other = internal global [4 x i64] zeroinitializer, align 32
@output = internal global [4 x i64] zeroinitializer, align 32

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

define internal i64 @random(i64 %seed) {
entry:
  %a = shl i64 %seed, 13
  %b = xor i64 %seed, %a
  %c = lshr i64 %b, 7
  %d = xor i64 %b, %c
  %e = shl i64 %d, 17
  %next = xor i64 %d, %e
  ret i64 %next
}

define internal i64 @abs64(i64 %x) {
entry:
  %negative = icmp slt i64 %x, 0
  %negated = sub i64 0, %x
  %r = select i1 %negative, i64 %negated, i64 %x
  ret i64 %r
}

define internal i32 @abs32(i32 %x) {
entry:
  %negative = icmp slt i32 %x, 0
  %negated = sub i32 0, %x
  %r = select i1 %negative, i32 %negated, i32 %x
  ret i32 %r
}

; Whether lane %i of @output holds the absolute value of that of @input.
define internal i1 @qword_ok(i64 %i) {
entry:
  %in = getelementptr i64, ptr @input, i64 %i
  %out = getelementptr i64, ptr @output, i64 %i
  %x = load i64, ptr %in
  %r = load i64, ptr %out
  %expected = call i64 @abs64(i64 %x)
  %ok = icmp eq i64 %r, %expected
  ret i1 %ok
}

define internal i1 @dword_ok(i64 %i) {
entry:
  %in = getelementptr i32, ptr @input, i64 %i
  %out = getelementptr i32, ptr @output, i64 %i
  %x = load i32, ptr %in
  %r = load i32, ptr %out
  %expected = call i32 @abs32(i32 %x)
  %ok = icmp eq i32 %r, %expected
  ret i1 %ok
}

; Fills @input and @other with round %round's values: the extremes first,
; then pseudo-random ones, some of them negated.
define internal i64 @fill(i64 %round, i64 %seed) {
entry:
  br label %loop
loop:
  %i = phi i64 [0, %entry], [%next, %pick]
  %s = phi i64 [%seed, %entry], [%s3, %pick]
  %s2 = call i64 @random(i64 %s)
  %s3 = call i64 @random(i64 %s2)
  %special = icmp ult i64 %round, 2
  br i1 %special, label %extreme, label %pick
extreme:
  %k = add i64 %i, %round
  %low = and i64 %k, 3
  %e = getelementptr [4 x i64], ptr @extremes, i64 0, i64 %low
  %ev = load i64, ptr %e
  br label %pick
pick:
  %x = phi i64 [%s2, %loop], [%ev, %extreme]
  %y = phi i64 [%s3, %loop], [%s2, %extreme]
  %in = getelementptr i64, ptr @input, i64 %i
  store i64 %x, ptr %in
  %ot = getelementptr i64, ptr @other, i64 %i
  store i64 %y, ptr %ot
  %next = add i64 %i, 1
  %done = icmp eq i64 %next, 4
  br i1 %done, label %exit, label %loop
exit:
  ret i64 %s3
}

@extremes = internal constant [4 x i64] [i64 -9223372036854775808, i64 -1, i64 0, i64 9223372036854775807]

define internal i1 @all_qwords(i64 %n) {
entry:
  br label %loop
loop:
  %i = phi i64 [0, %entry], [%next, %loop]
  %all = phi i1 [true, %entry], [%both, %loop]
  %ok = call i1 @qword_ok(i64 %i)
  %both = and i1 %all, %ok
  %next = add i64 %i, 1
  %done = icmp eq i64 %next, %n
  br i1 %done, label %exit, label %loop
exit:
  ret i1 %both
}

define internal i1 @all_dwords() {
entry:
  br label %loop
loop:
  %i = phi i64 [0, %entry], [%next, %loop]
  %all = phi i1 [true, %entry], [%both, %loop]
  %ok = call i1 @dword_ok(i64 %i)
  %both = and i1 %all, %ok
  %next = add i64 %i, 1
  %done = icmp eq i64 %next, 4
  br i1 %done, label %exit, label %loop
exit:
  ret i1 %both
}

define internal i64 @expected_sum() {
entry:
  br label %loop
loop:
  %i = phi i64 [0, %entry], [%next, %loop]
  %sum = phi i64 [0, %entry], [%total, %loop]
  %pa = getelementptr i64, ptr @input, i64 %i
  %pb = getelementptr i64, ptr @other, i64 %i
  %a = load i64, ptr %pa
  %b = load i64, ptr %pb
  %d = sub i64 %a, %b
  %r = call i64 @abs64(i64 %d)
  %total = add i64 %sum, %r
  %next = add i64 %i, 1
  %done = icmp eq i64 %next, 4
  br i1 %done, label %exit, label %loop
exit:
  ret i64 %total
}

define i32 @main() {
entry:
  br label %loop
loop:
  %round = phi i64 [0, %entry], [%next, %loop]
  %seed = phi i64 [88172645463325252, %entry], [%seed2, %loop]
  %seed2 = call i64 @fill(i64 %round, i64 %seed)
  call void @abs_v2i64(ptr @input, ptr @output)
  %ok2 = call i1 @all_qwords(i64 2)
  call void @check(i1 %ok2, ptr @name_v2i64)
  call void @abs_v4i64(ptr @input, ptr @output)
  %ok4 = call i1 @all_qwords(i64 4)
  call void @check(i1 %ok4, ptr @name_v4i64)
  call void @abs_v4i32(ptr @input, ptr @output)
  %okd = call i1 @all_dwords()
  call void @check(i1 %okd, ptr @name_v4i32)
  %sum = call i64 @abs_difference_sum(ptr @input, ptr @other)
  %expected = call i64 @expected_sum()
  %oks = icmp eq i64 %sum, %expected
  call void @check(i1 %oks, ptr @name_sum)
  %next = add i64 %round, 1
  %done = icmp eq i64 %next, 64
  br i1 %done, label %exit, label %loop
exit:
  %failures = load i32, ptr @failures
  ret i32 %failures
}
