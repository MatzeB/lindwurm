target triple = "x86_64-unknown-linux-gnu"

@k = global [64 x i8] zeroinitializer
@k2 = global [64 x i8] zeroinitializer
@other = internal global i8 0
@g_key = internal global i32 -1
@seen = internal global ptr null
@count = internal global i32 0

@bad_value = private constant [17 x i8] c"wrong case value\00"
@bad_call = private constant [18 x i8] c"wrong case effect\00"
@ok = private constant [16 x i8] c"switch merge ok\00"

declare void @dispatch(i32, ptr, ptr)
declare i32 @puts(ptr)

define ptr @g(i32 %key) {
  store i32 %key, ptr @g_key
  ret ptr @other
}

define void @use(ptr %slot, ptr %value) {
  %stored = load ptr, ptr %slot
  %same = icmp eq ptr %stored, %value
  %seen = select i1 %same, ptr %stored, ptr @seen
  store ptr %seen, ptr @seen
  %old = load i32, ptr @count
  %next = add i32 %old, 1
  store i32 %next, ptr @count
  ret void
}

define internal i32 @check(i1 %condition, ptr %message) {
  br i1 %condition, label %good, label %bad
good:
  ret i32 0
bad:
  call i32 @puts(ptr %message)
  ret i32 1
}

define i32 @main() {
entry:
  %slot = alloca ptr, align 8
  br label %loop
loop:
  %key = phi i32 [ -1, %entry ], [ %next, %loop ]
  %sum = phi i32 [ 0, %entry ], [ %errors, %loop ]
  store ptr @other, ptr %slot
  store ptr @other, ptr @seen
  store i32 -1, ptr @g_key
  store i32 0, ptr @count
  call void @dispatch(i32 %key, ptr %slot, ptr null)
  %residue = urem i32 %key, 7
  %reachable = icmp ult i32 %key, 14
  %first = icmp ult i32 %residue, 4
  %last = icmp eq i32 %residue, 6
  %regular = select i1 %first, ptr @k, ptr @k2
  %in_range = select i1 %last, ptr @other, ptr %regular
  %expected = select i1 %reachable, ptr %in_range, ptr null
  %actual = load ptr, ptr %slot
  %seen = load ptr, ptr @seen
  %result_ok = icmp eq ptr %actual, %expected
  %seen_ok = icmp eq ptr %seen, %expected
  %values_ok = and i1 %result_ok, %seen_ok
  %results_bad = call i32 @check(i1 %values_ok, ptr @bad_value)
  %called = load i32, ptr @g_key
  %expected_call = and i1 %reachable, %last
  %expected_key = select i1 %expected_call, i32 %key, i32 -1
  %key_ok = icmp eq i32 %called, %expected_key
  %count = load i32, ptr @count
  %count_ok = icmp eq i32 %count, 1
  %effects_ok = and i1 %key_ok, %count_ok
  %effects_bad = call i32 @check(i1 %effects_ok, ptr @bad_call)
  %bad = add i32 %effects_bad, %results_bad
  %errors = add i32 %sum, %bad
  %next = add i32 %key, 1
  %again = icmp sle i32 %next, 14
  br i1 %again, label %loop, label %done
done:
  %all_ok = icmp eq i32 %errors, 0
  br i1 %all_ok, label %print, label %exit
print:
  call i32 @puts(ptr @ok)
  br label %exit
exit:
  ret i32 %errors
}
