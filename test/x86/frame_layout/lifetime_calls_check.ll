target triple = "x86_64-unknown-linux-gnu"
target datalayout = "e-m:e-p:64:64-i64:64-n8:16:32:64-S128"

@failures = internal global i32 0
@escaped = internal global ptr null
@external = internal global [8 x i64] zeroinitializer, align 16
@derived_name = private constant [8 x i8] c"derived\00"
@incomplete_name = private constant [11 x i8] c"incomplete\00"
@helper_name = private constant [7 x i8] c"helper\00"
@captured_name = private constant [9 x i8] c"captured\00"
@unclosed_name = private constant [9 x i8] c"unclosed\00"
@observed_name = private constant [9 x i8] c"observed\00"
@overlap_name = private constant [8 x i8] c"overlap\00"
@left_name = private constant [5 x i8] c"left\00"
@right_name = private constant [6 x i8] c"right\00"

@forwarded_name = private constant [10 x i8] c"forwarded\00"

declare i32 @puts(ptr)
declare i64 @forwarded_regions(i1, ptr, i64, i64)
declare i64 @before_start(i64, i64)
declare i64 @interleaved_helpers(i1, i64, i64)
@early_name = private constant [6 x i8] c"early\00"
@interleaved_name = private constant [12 x i8] c"interleaved\00"
declare i64 @derived_regions(i64, i64)
declare i64 @incomplete_path(i1)
declare i64 @helper_regions(i64, i64)
declare i64 @captured_regions(i64, i64)
declare i64 @unclosed_region(i64, i64)
declare i1 @observed_addresses(i64, i64)
declare i64 @overlapping_helpers(i64, i64)
declare i64 @helper_loop(i1, i32)

define i64 @touch(ptr nocapture %p, i64 %value) {
  %last = getelementptr i64, ptr %p, i64 7
  store volatile i64 %value, ptr %p, align 8
  store volatile i64 %value, ptr %last, align 8
  %first_value = load volatile i64, ptr %p, align 8
  %last_value = load volatile i64, ptr %last, align 8
  %sum = add i64 %first_value, %last_value
  ret i64 %sum
}

define i64 @touch_site(ptr %p, i64 %value) {
  %result = call i64 @touch(ptr %p, i64 %value)
  ret i64 %result
}

define i64 @observe(ptr %p, i64 %value) {
  store volatile ptr %p, ptr @escaped
  %escaped = load volatile ptr, ptr @escaped
  %result = call i64 @touch(ptr %escaped, i64 %value)
  ret i64 %result
}

; Observing the address before START is valid without a memory access.
define i64 @note_address(ptr %p) {
  store volatile ptr %p, ptr @escaped
  ret i64 13
}

define internal void @check(i64 %actual, i64 %expected, ptr %name) {
  %ok = icmp eq i64 %actual, %expected
  br i1 %ok, label %done, label %fail
fail:
  call i32 @puts(ptr %name)
  %old = load i32, ptr @failures
  %new = add i32 %old, 1
  store i32 %new, ptr @failures
  br label %done
done:
  ret void
}

define i32 @main() {
  %a = call i64 @helper_regions(i64 37, i64 5)
  call void @check(i64 %a, i64 84, ptr @helper_name)
  %b = call i64 @captured_regions(i64 37, i64 5)
  call void @check(i64 %b, i64 84, ptr @captured_name)
  %c = call i64 @unclosed_region(i64 37, i64 5)
  call void @check(i64 %c, i64 84, ptr @unclosed_name)
  %d = call i1 @observed_addresses(i64 37, i64 5)
  %d64 = zext i1 %d to i64
  call void @check(i64 %d64, i64 0, ptr @observed_name)
  %e = call i64 @overlapping_helpers(i64 37, i64 5)
  call void @check(i64 %e, i64 47, ptr @overlap_name)
  %f = call i64 @helper_loop(i1 true, i32 17)
  call void @check(i64 %f, i64 374, ptr @left_name)
  %g = call i64 @helper_loop(i1 false, i32 19)
  call void @check(i64 %g, i64 494, ptr @right_name)
  %h = call i64 @derived_regions(i64 37, i64 5)
  call void @check(i64 %h, i64 84, ptr @derived_name)
  %i = call i64 @incomplete_path(i1 true)
  call void @check(i64 %i, i64 48, ptr @incomplete_name)
  %j = call i64 @incomplete_path(i1 false)
  call void @check(i64 %j, i64 48, ptr @incomplete_name)
  %k = call i64 @forwarded_regions(i1 true, ptr @external, i64 37, i64 5)
  call void @check(i64 %k, i64 85, ptr @forwarded_name)
  %l = call i64 @forwarded_regions(i1 false, ptr @external, i64 37, i64 5)
  call void @check(i64 %l, i64 84, ptr @forwarded_name)
  %m = call i64 @before_start(i64 37, i64 5)
  call void @check(i64 %m, i64 97, ptr @early_name)
  %n = call i64 @interleaved_helpers(i1 true, i64 37, i64 5)
  call void @check(i64 %n, i64 47, ptr @interleaved_name)
  %o = call i64 @interleaved_helpers(i1 false, i64 37, i64 5)
  call void @check(i64 %o, i64 111, ptr @interleaved_name)
  %result = load i32, ptr @failures
  ret i32 %result
}
