; Execution checker compiled by cg_test.py, independently of the tested module.
; A failed check prints its name; main returns the number of failures.
target triple = "x86_64-unknown-linux-gnu"
target datalayout = "e-m:e-i64:64-f80:128-n8:16:32:64-S128"

@failures = internal global i32 0
declare i32 @puts(ptr)

declare void @masks(ptr, ptr, ptr)
declare void @wide_mask(ptr, ptr, ptr)
declare void @sum_constant(ptr, ptr, ptr)
declare void @shifts(ptr, ptr, ptr)
declare void @mask_constant(ptr, ptr, ptr)

@name_masks = private constant [6 x i8] c"masks\00"
@name_wide_mask = private constant [10 x i8] c"wide_mask\00"
@name_sum_constant = private constant [13 x i8] c"sum_constant\00"
@name_shifts = private constant [7 x i8] c"shifts\00"
@name_mask_constant = private constant [14 x i8] c"mask_constant\00"

@first = internal global [4 x i64] zeroinitializer
@second = internal global [4 x i64] zeroinitializer
@output = internal global [4 x i64] zeroinitializer
@extremes = internal constant [4 x i64] [i64 -9223372036854775808, i64 -1, i64 0, i64 9223372036854775807]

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

; The scalar product of lane %i for function %kind (0 to 4, in the order of
; the declarations above).
define internal i64 @expected(i32 %kind, i64 %x, i64 %y) {
entry:
  switch i32 %kind, label %masks [
    i32 1, label %wide_mask
    i32 2, label %sum_constant
    i32 3, label %shifts
    i32 4, label %mask_constant
  ]
masks:
  %m0 = and i64 %x, 255
  %m1 = and i64 %y, 4294967295
  %m = mul i64 %m0, %m1
  ret i64 %m
wide_mask:
  %w0 = and i64 %x, 8589934591
  %w1 = and i64 %y, 255
  %w = mul i64 %w0, %w1
  ret i64 %w
sum_constant:
  %s0 = trunc i64 %x to i16
  %s1 = trunc i64 %y to i16
  %s2 = sext i16 %s0 to i64
  %s3 = sext i16 %s1 to i64
  %s4 = add i64 %s2, %s3
  %s = mul i64 %s4, -374
  ret i64 %s
shifts:
  %h0 = shl i64 %x, 40
  %h1 = ashr i64 %h0, 40
  %h2 = lshr i64 %y, 33
  %h = mul i64 %h1, %h2
  ret i64 %h
mask_constant:
  %c0 = and i64 %x, 65535
  %c = mul i64 %c0, 70000
  ret i64 %c
}

define internal i1 @lanes_ok(i32 %kind) {
entry:
  br label %loop
loop:
  %i = phi i64 [0, %entry], [%next, %loop]
  %all = phi i1 [true, %entry], [%both, %loop]
  %pa = getelementptr i64, ptr @first, i64 %i
  %pb = getelementptr i64, ptr @second, i64 %i
  %po = getelementptr i64, ptr @output, i64 %i
  %x = load i64, ptr %pa
  %y = load i64, ptr %pb
  %r = load i64, ptr %po
  %e = call i64 @expected(i32 %kind, i64 %x, i64 %y)
  %ok = icmp eq i64 %r, %e
  %both = and i1 %all, %ok
  %next = add i64 %i, 1
  %done = icmp eq i64 %next, 4
  br i1 %done, label %exit, label %loop
exit:
  ret i1 %both
}

; Fills the inputs: extremes in the first rounds, then pseudo-random values.
define internal i64 @fill(i64 %round, i64 %seed) {
entry:
  br label %loop
loop:
  %i = phi i64 [0, %entry], [%next, %pick]
  %s = phi i64 [%seed, %entry], [%s3, %pick]
  %s2 = call i64 @random(i64 %s)
  %s3 = call i64 @random(i64 %s2)
  %special = icmp ult i64 %round, 4
  br i1 %special, label %extreme, label %pick
extreme:
  %k = add i64 %i, %round
  %low = and i64 %k, 3
  %e = getelementptr [4 x i64], ptr @extremes, i64 0, i64 %low
  %ev = load i64, ptr %e
  %k2 = mul i64 %round, 3
  %k3 = add i64 %k2, %i
  %low2 = and i64 %k3, 3
  %e2 = getelementptr [4 x i64], ptr @extremes, i64 0, i64 %low2
  %ev2 = load i64, ptr %e2
  br label %pick
pick:
  %x = phi i64 [%s2, %loop], [%ev, %extreme]
  %y = phi i64 [%s3, %loop], [%ev2, %extreme]
  %pa = getelementptr i64, ptr @first, i64 %i
  store i64 %x, ptr %pa
  %pb = getelementptr i64, ptr @second, i64 %i
  store i64 %y, ptr %pb
  %next = add i64 %i, 1
  %done = icmp eq i64 %next, 4
  br i1 %done, label %exit, label %loop
exit:
  ret i64 %s3
}

define i32 @main() {
entry:
  br label %loop
loop:
  %round = phi i64 [0, %entry], [%next, %loop]
  %seed = phi i64 [88172645463325252, %entry], [%seed2, %loop]
  %seed2 = call i64 @fill(i64 %round, i64 %seed)
  call void @masks(ptr @first, ptr @second, ptr @output)
  %ok0 = call i1 @lanes_ok(i32 0)
  call void @check(i1 %ok0, ptr @name_masks)
  call void @wide_mask(ptr @first, ptr @second, ptr @output)
  %ok1 = call i1 @lanes_ok(i32 1)
  call void @check(i1 %ok1, ptr @name_wide_mask)
  call void @sum_constant(ptr @first, ptr @second, ptr @output)
  %ok2 = call i1 @lanes_ok(i32 2)
  call void @check(i1 %ok2, ptr @name_sum_constant)
  call void @shifts(ptr @first, ptr @second, ptr @output)
  %ok3 = call i1 @lanes_ok(i32 3)
  call void @check(i1 %ok3, ptr @name_shifts)
  call void @mask_constant(ptr @first, ptr @second, ptr @output)
  %ok4 = call i1 @lanes_ok(i32 4)
  call void @check(i1 %ok4, ptr @name_mask_constant)
  %next = add i64 %round, 1
  %done = icmp eq i64 %next, 64
  br i1 %done, label %exit, label %loop
exit:
  %failures = load i32, ptr @failures
  ret i32 %failures
}
