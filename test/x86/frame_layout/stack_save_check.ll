; Execution checker for stack_save.ll, compiled by cg_test.py independently
; of it. @use records the arrays it is given and writes the call's number into
; their first element. A failed check prints its name; main returns the
; number of failures.
target triple = "x86_64-unknown-linux-gnu"
target datalayout = "e-m:e-i64:64-f80:128-n8:16:32:64-S128"

@failures = internal global i32 0
@count = internal global i32 0
@seen = internal global [8 x i64] zeroinitializer
declare i32 @puts(ptr)
declare void @loop(i64)
declare void @no_alloca()
declare i32 @nested(i64)
declare i32 @elsewhere(i64, i1)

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

define void @use(ptr %p) {
entry:
  %k = load i32, ptr @count
  %k1 = add i32 %k, 1
  store i32 %k1, ptr @count
  store i32 %k1, ptr %p
  %small = icmp ult i32 %k, 8
  br i1 %small, label %record, label %done
record:
  %slot = getelementptr [8 x i64], ptr @seen, i64 0, i32 %k
  %address = ptrtoint ptr %p to i64
  store i64 %address, ptr %slot
  br label %done
done:
  ret void
}

; Overwrites the stack below the caller's.
define void @other() {
  %junk = alloca [256 x i64], align 16
  call void @llvm.memset.p0.i64(ptr %junk, i8 -1, i64 2048, i1 false)
  call void @sink(ptr %junk)
  ret void
}
declare void @llvm.memset.p0.i64(ptr, i8, i64, i1)
define internal void @sink(ptr %p) {
  ret void
}

define internal i64 @seen_at(i64 %i) {
  %slot = getelementptr [8 x i64], ptr @seen, i64 0, i64 %i
  %address = load i64, ptr %slot
  ret i64 %address
}

@loop_count = private constant [11 x i8] c"loop count\00"
@loop_reuse = private constant [11 x i8] c"loop reuse\00"
@loop_align = private constant [11 x i8] c"loop align\00"
@nested_reuse = private constant [13 x i8] c"nested reuse\00"
@nested_outer = private constant [13 x i8] c"nested outer\00"
@nested_value = private constant [13 x i8] c"nested value\00"
@elsewhere_value = private constant [16 x i8] c"elsewhere value\00"
@elsewhere_skip = private constant [15 x i8] c"elsewhere skip\00"

define i32 @main() {
  ; Without restoring each iteration's array, the stack would grow by
  ; about 80 GB.
  store i32 0, ptr @count
  call void @loop(i64 200000)
  %calls = load i32, ptr @count
  %all = icmp eq i32 %calls, 200000
  call void @check(i1 %all, ptr @loop_count)
  ; Iteration i takes 4 * (i + 1) bytes rounded up to 16, from the same RSP.
  %first = call i64 @seen_at(i64 0)
  %fifth = call i64 @seen_at(i64 4)
  %eighth = call i64 @seen_at(i64 7)
  %d5 = sub i64 %first, %fifth
  %d8 = sub i64 %first, %eighth
  %r5 = icmp eq i64 %d5, 16
  %r8 = icmp eq i64 %d8, 16
  %reuse = and i1 %r5, %r8
  call void @check(i1 %reuse, ptr @loop_reuse)
  %low = and i64 %first, 15
  %aligned = icmp eq i64 %low, 0
  call void @check(i1 %aligned, ptr @loop_align)

  call void @no_alloca()

  ; @nested passes b, c and a in this order; c takes b's place after the
  ; inner restore, a is 16 bytes above.
  store i32 0, ptr @count
  %x = call i32 @nested(i64 4)
  %b = call i64 @seen_at(i64 0)
  %c = call i64 @seen_at(i64 1)
  %a = call i64 @seen_at(i64 2)
  %same = icmp eq i64 %b, %c
  call void @check(i1 %same, ptr @nested_reuse)
  %above = sub i64 %a, %b
  %outer = icmp eq i64 %above, 16
  call void @check(i1 %outer, ptr @nested_outer)
  %three = icmp eq i32 %x, 3
  call void @check(i1 %three, ptr @nested_value)

  store i32 0, ptr @count
  %y = call i32 @elsewhere(i64 5, i1 true)
  %one = icmp eq i32 %y, 1
  call void @check(i1 %one, ptr @elsewhere_value)
  %z = call i32 @elsewhere(i64 5, i1 false)
  %zero = icmp eq i32 %z, 0
  call void @check(i1 %zero, ptr @elsewhere_skip)

  %failed = load i32, ptr @failures
  ret i32 %failed
}
