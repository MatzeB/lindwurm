; Runs the functions of gep_constant_offset.ll on arrays whose elements say
; where they are: a failed check prints its number, and the exit status
; counts the failures.

target datalayout = "e-m:e-p270:32:32-p271:32:32-p272:64:64-i64:64-i128:128-f80:128-n8:16:32:64-S128"
target triple = "x86_64-unknown-linux-gnu"

@format = private constant [11 x i8] c"failed %d\0A\00"
@grid = global [3 x [40 x ptr]] zeroinitializer, align 8
@cell = global { i64, i32, i32 } { i64 0, i32 2, i32 7 }, align 8
@ints = global [16 x i32] [i32 0, i32 10, i32 20, i32 30, i32 40, i32 50, i32 60, i32 70, i32 80, i32 90, i32 100, i32 110, i32 120, i32 130, i32 140, i32 150], align 4
@longs = global [8 x i64] [i64 0, i64 1, i64 2, i64 3, i64 4, i64 5, i64 6, i64 7], align 8

declare i32 @printf(ptr, ...)
declare ptr @upper_left(ptr, ptr)
declare i32 @narrow_index(ptr, i32)
declare i64 @wide_index(ptr, i64)
declare i32 @wrapping_index(ptr, i32)

define i32 @check(i32 %number, i1 %ok, i32 %failures) {
  br i1 %ok, label %pass, label %fail
fail:
  %p = call i32 (ptr, ...) @printf(ptr @format, i32 %number)
  %f = add i32 %failures, 1
  ret i32 %f
pass:
  ret i32 %failures
}

define i32 @main() {
  ; grid[1][6] holds the address of ints[6]; cell is at row 2, column 7.
  %slot = getelementptr inbounds [3 x [40 x ptr]], ptr @grid, i64 0, i64 1, i64 6
  %target = getelementptr inbounds [16 x i32], ptr @ints, i64 0, i64 6
  store ptr %target, ptr %slot, align 8
  %u = call ptr @upper_left(ptr @cell, ptr @grid)
  %c1 = icmp eq ptr %u, %target
  %f1 = call i32 @check(i32 1, i1 %c1, i32 0)
  ; ints[5 + 3], ints[-2 + 3]
  %n1 = call i32 @narrow_index(ptr @ints, i32 5)
  %c2 = icmp eq i32 %n1, 80
  %f2 = call i32 @check(i32 2, i1 %c2, i32 %f1)
  %n2 = call i32 @narrow_index(ptr @ints, i32 -2)
  %c3 = icmp eq i32 %n2, 10
  %f3 = call i32 @check(i32 3, i1 %c3, i32 %f2)
  ; longs[-4 + 5], longs[2 + 5]
  %w1 = call i64 @wide_index(ptr @longs, i64 -4)
  %c4 = icmp eq i64 %w1, 1
  %f4 = call i32 @check(i32 4, i1 %c4, i32 %f3)
  %w2 = call i64 @wide_index(ptr @longs, i64 2)
  %c5 = icmp eq i64 %w2, 7
  %f5 = call i32 @check(i32 5, i1 %c5, i32 %f4)
  ; ints[9 - 1], from the middle of the array: ints[-1 + 1]
  %x1 = call i32 @wrapping_index(ptr @ints, i32 9)
  %c6 = icmp eq i32 %x1, 80
  %f6 = call i32 @check(i32 6, i1 %c6, i32 %f5)
  %mid = getelementptr inbounds [16 x i32], ptr @ints, i64 0, i64 1
  %x2 = call i32 @wrapping_index(ptr %mid, i32 0)
  %c7 = icmp eq i32 %x2, 0
  %f7 = call i32 @check(i32 7, i1 %c7, i32 %f6)
  ret i32 %f7
}
