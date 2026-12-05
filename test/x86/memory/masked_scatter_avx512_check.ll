target triple = "x86_64-unknown-linux-gnu"
target datalayout = "e-m:e-p270:32:32-p271:32:32-p272:64:64-i64:64-i128:128-f80:128-n8:16:32:64-S128"

@buf = private global [32 x i32] zeroinitializer, align 8
@out = private global [3 x i64] zeroinitializer, align 8
@indices = private constant <16 x i64> <i64 -16, i64 -14, i64 -12, i64 -10, i64 -8, i64 -6, i64 -4, i64 -2, i64 0, i64 2, i64 4, i64 6, i64 8, i64 10, i64 12, i64 14>, align 8
@values = private constant <16 x i32> <i32 1, i32 2, i32 3, i32 4, i32 5, i32 6, i32 7, i32 8, i32 9, i32 10, i32 11, i32 12, i32 13, i32 14, i32 15, i32 16>, align 8
@expected = private constant [32 x i32] [i32 1, i32 0, i32 2, i32 0, i32 3, i32 0, i32 4, i32 0, i32 5, i32 0, i32 6, i32 0, i32 7, i32 0, i32 8, i32 0, i32 9, i32 0, i32 10, i32 0, i32 11, i32 0, i32 12, i32 0, i32 13, i32 0, i32 14, i32 0, i32 15, i32 0, i32 16, i32 0], align 8
; Lane 1 is inactive with an invalid address. Lanes 0 and 3 collide.
@q_indices = private constant <4 x i64> <i64 0, i64 140737488355328, i64 16, i64 0>, align 8
@q_expected = private constant [3 x i64] [i64 42, i64 0, i64 13], align 8
@dword_msg = private constant [14 x i8] c"dword scatter\00"
@qword_msg = private constant [14 x i8] c"qword scatter\00"

declare void @scatter_dwords(ptr, ptr, ptr)
declare void @scatter_qwords(ptr, ptr)
declare i32 @memcmp(ptr, ptr, i64)
declare i32 @puts(ptr)

define i32 @main() {
  %base = getelementptr i32, ptr @buf, i64 16
  call void @scatter_dwords(ptr %base, ptr @indices, ptr @values)
  %dwords = call i32 @memcmp(ptr @buf, ptr @expected, i64 128)
  %dword_ok = icmp eq i32 %dwords, 0
  %dword_bad = call i32 @check(i1 %dword_ok, ptr @dword_msg)
  call void @scatter_qwords(ptr @out, ptr @q_indices)
  %qwords = call i32 @memcmp(ptr @out, ptr @q_expected, i64 24)
  %qword_ok = icmp eq i32 %qwords, 0
  %qword_bad = call i32 @check(i1 %qword_ok, ptr @qword_msg)
  %result = add i32 %dword_bad, %qword_bad
  ret i32 %result
}

define internal i32 @check(i1 %ok, ptr %message) {
  br i1 %ok, label %pass, label %fail
pass:
  ret i32 0
fail:
  %ignored = call i32 @puts(ptr %message)
  ret i32 1
}
