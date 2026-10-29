; Execution checker compiled by cg_test.py, independently of the tested module.
; Compares each stored lane with the scalar GEP of its lane's operands. A
; failed check prints its name; main returns the number of failures.
target triple = "x86_64-unknown-linux-gnu"
target datalayout = "e-m:e-p270:32:32-p271:32:32-p272:64:64-i64:64-i128:128-f80:128-n8:16:32:64-S128"

@table = external global [16 x i64]
@out = internal global [4 x ptr] zeroinitializer, align 32
@failures = internal global i32 0
@name.indices = private constant [8 x i8] c"indices\00"
@name.splat = private constant [11 x i8] c"splat_base\00"
@name.field = private constant [13 x i8] c"struct_field\00"
@name.phi0 = private constant [5 x i8] c"phi0\00"
@name.phi1 = private constant [5 x i8] c"phi1\00"
@name.compare = private constant [8 x i8] c"compare\00"

declare i32 @puts(ptr)
declare void @indices(ptr)
declare void @splat_base(ptr)
declare void @struct_field(ptr)
declare void @phi(i1, ptr)
declare void @compare(ptr)

define internal void @check(ptr %name, i1 %ok) {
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

; Whether lane `lane` of @out holds `expected`.
define internal i1 @lane(i64 %lane, ptr %expected) {
  %address = getelementptr ptr, ptr @out, i64 %lane
  %value = load ptr, ptr %address
  %same = icmp eq ptr %value, %expected
  ret i1 %same
}

; Whether lanes 0 to 3 of @out are @table plus 8 * (first + lane).
define internal i1 @four(i64 %first) {
entry:
  br label %loop
loop:
  %i = phi i64 [ 0, %entry ], [ %i.next, %next ]
  %index = add i64 %first, %i
  %expected = getelementptr [8 x i8], ptr @table, i64 %index
  %ok = call i1 @lane(i64 %i, ptr %expected)
  br i1 %ok, label %next, label %wrong
next:
  %i.next = add i64 %i, 1
  %more = icmp ult i64 %i.next, 4
  br i1 %more, label %loop, label %right
right:
  ret i1 true
wrong:
  ret i1 false
}

define i32 @main() {
  call void @indices(ptr @out)
  %indices = call i1 @four(i64 0)
  call void @check(ptr @name.indices, i1 %indices)

  call void @splat_base(ptr @out)
  %s0.expected = getelementptr i64, ptr @table, i64 5
  %s0 = call i1 @lane(i64 0, ptr %s0.expected)
  %s1.expected = getelementptr i64, ptr @table, i64 -1
  %s1 = call i1 @lane(i64 1, ptr %s1.expected)
  %splat = and i1 %s0, %s1
  call void @check(ptr @name.splat, i1 %splat)

  call void @struct_field(ptr @out)
  %f0.expected = getelementptr { i32, [4 x i16] }, ptr @table, i64 1, i32 1, i64 3
  %f0 = call i1 @lane(i64 0, ptr %f0.expected)
  %f1.expected = getelementptr { i32, [4 x i16] }, ptr @table, i64 0, i32 1, i64 2
  %f1 = call i1 @lane(i64 1, ptr %f1.expected)
  %field = and i1 %f0, %f1
  call void @check(ptr @name.field, i1 %field)

  call void @phi(i1 false, ptr @out)
  %phi0 = call i1 @four(i64 0)
  call void @check(ptr @name.phi0, i1 %phi0)
  call void @phi(i1 true, ptr @out)
  %phi1 = call i1 @four(i64 4)
  call void @check(ptr @name.phi1, i1 %phi1)

  ; Lanes 0 and 2 hold their own addresses, lanes 1 and 3 another one.
  call void @indices(ptr @out)
  %other = getelementptr [8 x i8], ptr @table, i64 9
  %l1 = getelementptr ptr, ptr @out, i64 1
  store ptr %other, ptr %l1
  %l3 = getelementptr ptr, ptr @out, i64 3
  store ptr %other, ptr %l3
  call void @compare(ptr @out)
  %c0 = call i1 @lane(i64 0, ptr null)
  %c1 = call i1 @lane(i64 1, ptr %other)
  %c2 = call i1 @lane(i64 2, ptr null)
  %c3 = call i1 @lane(i64 3, ptr %other)
  %c01 = and i1 %c0, %c1
  %c23 = and i1 %c2, %c3
  %compared = and i1 %c01, %c23
  call void @check(ptr @name.compare, i1 %compared)

  %result = load i32, ptr @failures
  ret i32 %result
}
