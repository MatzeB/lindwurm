; Runs the lane loads of extracted_lanes.ll: the right lane at the right
; offset, and the bytes from before a store that follows the vector load.

target triple = "x86_64-unknown-linux-gnu"
target datalayout = "e-m:e-p270:32:32-p271:32:32-p272:64:64-i64:64-i128:128-f80:128-n8:16:32:64-S128"

declare i32 @puts(ptr)
declare i32 @guard_pair(ptr, ptr, i32, i32)
declare i32 @stored_between(ptr, i32)
declare i32 @other_block(ptr, i1)

@pair = private constant [2 x i32] [i32 7, i32 9], align 4
@other = private constant [2 x i32] [i32 10, i32 4], align 4
@four = private constant [4 x i32] [i32 1, i32 2, i32 3, i32 4], align 4

@name.accept = private constant [20 x i8] c"guard_pair accepted\00"
@name.reject = private constant [20 x i8] c"guard_pair rejected\00"
@name.lanes = private constant [23 x i8] c"guard_pair lane order \00"
@name.stored = private constant [15 x i8] c"stored_between\00"
@name.memory = private constant [22 x i8] c"stored_between memory\00"
@name.taken = private constant [18 x i8] c"other_block taken\00"
@name.done = private constant [17 x i8] c"other_block done\00"

define i32 @check(i32 %got, i32 %want, ptr %name) {
  %ok = icmp eq i32 %got, %want
  br i1 %ok, label %pass, label %fail
pass:
  ret i32 0
fail:
  call i32 @puts(ptr %name)
  ret i32 1
}

define i32 @main() {
  %memory = alloca [4 x i32], align 4
  ; Both lanes pass: |7 - 10| + |9 - 4|.
  %r1 = call i32 @guard_pair(ptr @pair, ptr @other, i32 5, i32 8)
  %f1 = call i32 @check(i32 %r1, i32 8, ptr @name.accept)
  ; Lane 0 is not above 7.
  %r2 = call i32 @guard_pair(ptr @pair, ptr @other, i32 7, i32 8)
  %f2 = call i32 @check(i32 %r2, i32 -1, ptr @name.reject)
  ; Passes only with the lanes exchanged.
  %r3 = call i32 @guard_pair(ptr @pair, ptr @other, i32 8, i32 6)
  %f3 = call i32 @check(i32 %r3, i32 -1, ptr @name.lanes)
  store <4 x i32> <i32 1, i32 2, i32 3, i32 4>, ptr %memory, align 4
  ; 1 + 2 + 3 + 4 and the lane's old 2, not the 100 stored behind the load.
  %r4 = call i32 @stored_between(ptr %memory, i32 100)
  %f4 = call i32 @check(i32 %r4, i32 12, ptr @name.stored)
  %second = getelementptr i32, ptr %memory, i64 1
  %now = load i32, ptr %second, align 4
  %f5 = call i32 @check(i32 %now, i32 100, ptr @name.memory)
  %r6 = call i32 @other_block(ptr @four, i1 true)
  %f6 = call i32 @check(i32 %r6, i32 6, ptr @name.taken)
  %r7 = call i32 @other_block(ptr @four, i1 false)
  %f7 = call i32 @check(i32 %r7, i32 10, ptr @name.done)
  %s1 = add i32 %f1, %f2
  %s2 = add i32 %s1, %f3
  %s3 = add i32 %s2, %f4
  %s4 = add i32 %s3, %f5
  %s5 = add i32 %s4, %f6
  %s6 = add i32 %s5, %f7
  ret i32 %s6
}
