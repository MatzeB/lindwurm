; Runs dead_lanes.ll, whose split loads read only the lanes that are used:
; a failed check prints its name, and the exit status counts the failures.
; toffoli_v3 needs AVX2 and runs only when main has an argument.

target datalayout = "e-m:e-p270:32:32-p271:32:32-p272:64:64-i64:64-i128:128-f80:128-n8:16:32:64-S128"
target triple = "x86_64-unknown-linux-gnu"

declare i32 @puts(ptr)
declare void @toffoli_v3(ptr, i64, i64)
declare void @toffoli_two(ptr, i64, i64)
declare void @unread(ptr)
declare i1 @before_store(ptr, i64)

@failures = internal global i32 0
@records = private constant [8 x i64] [i64 19, i64 273, i64 31, i64 546, i64 16, i64 819, i64 23, i64 1092]
; Masked by 19 and flipped by 256 where all of the mask is set: lanes 0, 2, 6.
@toffoli_all = private constant [8 x i64] [i64 275, i64 273, i64 287, i64 546, i64 16, i64 819, i64 279, i64 1092]
; Only the first two records: lanes 0 and 2.
@toffoli_first = private constant [8 x i64] [i64 275, i64 273, i64 287, i64 546, i64 16, i64 819, i64 23, i64 1092]
@name_v3 = private constant [11 x i8] c"toffoli_v3\00"
@name_two = private constant [12 x i8] c"toffoli_two\00"
@name_unread = private constant [7 x i8] c"unread\00"
@name_before = private constant [13 x i8] c"before_store\00"
@name_stored = private constant [20 x i8] c"before_store stored\00"

define internal void @check(i1 %ok, ptr %name) {
entry:
  br i1 %ok, label %done, label %failed

failed:
  %puts = call i32 @puts(ptr %name)
  %count = load i32, ptr @failures
  %more = add i32 %count, 1
  store i32 %more, ptr @failures
  br label %done

done:
  ret void
}

; Whether the `n` bytes at %got and %want are equal.
define internal i1 @same(ptr %got, ptr %want, i64 %n) {
entry:
  br label %loop

loop:
  %i = phi i64 [ 0, %entry ], [ %next, %next_byte ]
  %at_end = icmp eq i64 %i, %n
  br i1 %at_end, label %equal, label %compare

compare:
  %g = getelementptr i8, ptr %got, i64 %i
  %w = getelementptr i8, ptr %want, i64 %i
  %gv = load i8, ptr %g
  %wv = load i8, ptr %w
  %eq = icmp eq i8 %gv, %wv
  br i1 %eq, label %next_byte, label %differ

next_byte:
  %next = add i64 %i, 1
  br label %loop

equal:
  ret i1 true

differ:
  ret i1 false
}

define i32 @main(i32 %argc, ptr %argv) {
entry:
  %buffer = alloca [8 x i64], align 16
  %has_avx2 = icmp sgt i32 %argc, 1
  br i1 %has_avx2, label %v3, label %rest

v3:
  call void @llvm.memcpy.p0.p0.i64(ptr %buffer, ptr @records, i64 64, i1 false)
  call void @toffoli_v3(ptr %buffer, i64 19, i64 256)
  %ok_v3 = call i1 @same(ptr %buffer, ptr @toffoli_all, i64 64)
  call void @check(i1 %ok_v3, ptr @name_v3)
  br label %rest

rest:
  call void @llvm.memcpy.p0.p0.i64(ptr %buffer, ptr @records, i64 64, i1 false)
  call void @toffoli_two(ptr %buffer, i64 19, i64 256)
  %ok_two = call i1 @same(ptr %buffer, ptr @toffoli_first, i64 64)
  call void @check(i1 %ok_two, ptr @name_two)
  call void @unread(ptr @records)
  call void @check(i1 true, ptr @name_unread)
  call void @llvm.memcpy.p0.p0.i64(ptr %buffer, ptr @records, i64 64, i1 false)
  ; The first record, 19, has all of mask 3 set; zero, stored over it, not.
  %ok_before = call i1 @before_store(ptr %buffer, i64 3)
  call void @check(i1 %ok_before, ptr @name_before)
  %stored = load i64, ptr %buffer
  %ok_stored = icmp eq i64 %stored, 0
  call void @check(i1 %ok_stored, ptr @name_stored)
  %failed = load i32, ptr @failures
  ret i32 %failed
}

declare void @llvm.memcpy.p0.p0.i64(ptr, ptr, i64, i1)
