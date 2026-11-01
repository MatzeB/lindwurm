target triple = "x86_64-unknown-linux-gnu"
target datalayout = "e-m:e-i64:64-f80:128-n8:16:32:64-S128"

declare i32 @memory_dispatch(i64, i32)
declare i32 @frozen_dispatch(i64)
declare i32 @shared_dispatch(i64)
declare i32 @volatile_dispatch(i64)
declare i32 @ordered_dispatch()
declare i32 @joined_dispatch(i64, ptr)
declare i32 @puts(ptr)

@table_failure = private constant [23 x i8] c"immutable table target\00"
@freeze_failure = private constant [20 x i8] c"frozen table target\00"
@shared_failure = private constant [20 x i8] c"shared table target\00"
@volatile_failure = private constant [22 x i8] c"volatile table target\00"
@ordered_failure = private constant [19 x i8] c"ordered old target\00"
@joined_failure = private constant [19 x i8] c"joined read states\00"
@payload = global i32 7

define internal i32 @check(i1 %ok, ptr %name) {
entry:
  br i1 %ok, label %pass, label %fail
pass:
  ret i32 0
fail:
  %unused = call i32 @puts(ptr %name)
  ret i32 1
}

define i32 @main() {
entry:
  br label %loop
loop:
  %i = phi i64 [ 0, %entry ], [ %next, %loop ]
  %errors = phi i32 [ 0, %entry ], [ %all, %loop ]
  %index = and i64 %i, 1
  %second = icmp eq i64 %index, 1
  %bias = trunc i64 %i to i32
  %expected.addend = select i1 %second, i32 29, i32 11
  %expected = add i32 %bias, %expected.addend
  %value = call i32 @memory_dispatch(i64 %index, i32 %bias)
  %ok = icmp eq i32 %value, %expected
  %e0 = call i32 @check(i1 %ok, ptr @table_failure)
  %frozen = call i32 @frozen_dispatch(i64 %index)
  %frozen.expected = select i1 %second, i32 31, i32 13
  %frozen.ok = icmp eq i32 %frozen, %frozen.expected
  %e1 = call i32 @check(i1 %frozen.ok, ptr @freeze_failure)
  %shared = call i32 @shared_dispatch(i64 %index)
  %shared.expected = select i1 %second, i32 37, i32 17
  %shared.ok = icmp eq i32 %shared, %shared.expected
  %e2 = call i32 @check(i1 %shared.ok, ptr @shared_failure)
  %volatile = call i32 @volatile_dispatch(i64 %index)
  %volatile.expected = select i1 %second, i32 41, i32 19
  %volatile.ok = icmp eq i32 %volatile, %volatile.expected
  %e3 = call i32 @check(i1 %volatile.ok, ptr @volatile_failure)
  %joined = call i32 @joined_dispatch(i64 %index, ptr @payload)
  %joined.expected = select i1 %second, i32 60, i32 54
  %joined.ok = icmp eq i32 %joined, %joined.expected
  %ej = call i32 @check(i1 %joined.ok, ptr @joined_failure)
  %a = add i32 %errors, %e0
  %b = add i32 %a, %e1
  %c = add i32 %b, %e2
  %d = add i32 %c, %e3
  %all = add i32 %d, %ej
  %next = add i64 %i, 1
  %done = icmp eq i64 %next, 20000
  br i1 %done, label %ordered, label %loop
ordered:
  %old = call i32 @ordered_dispatch()
  %old.ok = icmp eq i32 %old, 23
  %e4 = call i32 @check(i1 %old.ok, ptr @ordered_failure)
  %new = call i32 @ordered_dispatch()
  %new.ok = icmp eq i32 %new, 43
  %e5 = call i32 @check(i1 %new.ok, ptr @ordered_failure)
  %subtotal = add i32 %all, %e4
  %total = add i32 %subtotal, %e5
  ret i32 %total
}
