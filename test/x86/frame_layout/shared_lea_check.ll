; Execution checker compiled by cg_test.py, independently of the tested module.
; A failed check prints its name; main returns the number of failures.
target triple = "x86_64-unknown-linux-gnu"
target datalayout = "e-m:e-i64:64-f80:128-n8:16:32:64-S128"

@failures = internal global i32 0
declare i32 @puts(ptr)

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

@result = private constant [22 x i8] c"shared address return\00"
@buffer = private constant [27 x i8] c"shared address buffer byte\00"
@actual = internal global [512 x i8] zeroinitializer
@expected = internal global [512 x i8] zeroinitializer
declare i64 @shared_address(ptr, i64)
define internal i64 @read64(ptr %p) {
entry:
  br label %loop
loop:
  %i = phi i64 [0, %entry], [%next, %loop]
  %r = phi i64 [0, %entry], [%combined, %loop]
  %bp = getelementptr i8, ptr %p, i64 %i
  %b = load i8, ptr %bp
  %wide = zext i8 %b to i64
  %shift = shl i64 %i, 3
  %bits = shl i64 %wide, %shift
  %combined = or i64 %r, %bits
  %next = add i64 %i, 1
  %done = icmp eq i64 %next, 8
  br i1 %done, label %exit, label %loop
exit:
  ret i64 %combined
}
define internal void @write64(ptr %p, i64 %v) {
entry:
  br label %loop
loop:
  %i = phi i64 [0, %entry], [%next, %loop]
  %shift = shl i64 %i, 3
  %shifted = lshr i64 %v, %shift
  %b = trunc i64 %shifted to i8
  %bp = getelementptr i8, ptr %p, i64 %i
  store i8 %b, ptr %bp
  %next = add i64 %i, 1
  %done = icmp eq i64 %next, 8
  br i1 %done, label %exit, label %loop
exit:
  ret void
}
define i32 @main() {
entry:
  br label %trial_loop
trial_loop:
  %trial = phi i64 [0, %entry], [%next_trial, %tested]
  %seed = phi i64 [8258226458514952110, %entry], [%new_seed, %tested]
  br label %fill
fill:
  %i = phi i64 [0, %trial_loop], [%next_i, %fill]
  %old_seed = phi i64 [%seed, %trial_loop], [%new_seed, %fill]
  %new_seed = call i64 @random(i64 %old_seed)
  %byte = trunc i64 %new_seed to i8
  %ap = getelementptr i8, ptr @actual, i64 %i
  %ep = getelementptr i8, ptr @expected, i64 %i
  store i8 %byte, ptr %ap
  store i8 %byte, ptr %ep
  %next_i = add i64 %i, 1
  %filled = icmp eq i64 %next_i, 512
  br i1 %filled, label %compute, label %fill
compute:
  %rem = urem i64 %trial, 17
  %index = sub i64 %rem, 8
  %unaligned = urem i64 %trial, 8
  %base = add i64 %unaligned, 192
  %offset = mul i64 %index, 8
  %address = add i64 %base, %offset
  %want = getelementptr i8, ptr @expected, i64 %address
  %first = getelementptr i8, ptr %want, i64 8
  %second = getelementptr i8, ptr %want, i64 24
  %last = getelementptr i8, ptr %want, i64 40
  %a = call i64 @read64(ptr %first)
  %b = call i64 @read64(ptr %second)
  %sum = add i64 %a, %b
  %mixed = xor i64 %sum, -81985529216486896
  call void @write64(ptr %want, i64 %sum)
  call void @write64(ptr %last, i64 %mixed)
  %actual_base = getelementptr i8, ptr @actual, i64 %base
  %r = call i64 @shared_address(ptr %actual_base, i64 %index)
  %result_ok = icmp eq i64 %r, %mixed
  call void @check(i1 %result_ok, ptr @result)
  br label %compare
compare:
  %j = phi i64 [0, %compute], [%next_j, %compare]
  %actual_p = getelementptr i8, ptr @actual, i64 %j
  %expected_p = getelementptr i8, ptr @expected, i64 %j
  %actual_byte = load i8, ptr %actual_p
  %expected_byte = load i8, ptr %expected_p
  %byte_ok = icmp eq i8 %actual_byte, %expected_byte
  call void @check(i1 %byte_ok, ptr @buffer)
  %next_j = add i64 %j, 1
  %compared = icmp eq i64 %next_j, 512
  br i1 %compared, label %tested, label %compare
tested:
  %next_trial = add i64 %trial, 1
  %done = icmp eq i64 %next_trial, 128
  br i1 %done, label %exit, label %trial_loop
exit:
  %nfail = load i32, ptr @failures
  ret i32 %nfail
}
