target triple = "x86_64-unknown-linux-gnu"
target datalayout = "e-m:e-p270:32:32-p271:32:32-p272:64:64-i64:64-i128:128-f80:128-n8:16:32:64-S128"

; Distinct high halves must not leak into the truncated lane or its neighbour.
@input = constant [8 x i64] [i64 0, i64 -1, i64 -1, i64 0, i64 -9223372036854775808, i64 123, i64 1311768467463790320, i64 -456], align 8
@output = global [4 x i64] [i64 42, i64 42, i64 42, i64 42], align 8
@expected = constant [4 x i64] [i64 0, i64 -1, i64 -9223372036854775808, i64 1311768467463790320], align 8
@wide_zext = global [8 x i64] [i64 42, i64 42, i64 42, i64 42, i64 42, i64 42, i64 42, i64 42], align 8
@wide_sext = global [8 x i64] [i64 42, i64 42, i64 42, i64 42, i64 42, i64 42, i64 42, i64 42], align 8
@expected_zext = constant [8 x i64] [i64 0, i64 0, i64 -1, i64 0, i64 -9223372036854775808, i64 0, i64 1311768467463790320, i64 0], align 8
@expected_sext = constant [8 x i64] [i64 0, i64 0, i64 -1, i64 -1, i64 -9223372036854775808, i64 -1, i64 1311768467463790320, i64 0], align 8
@bad_trunc = constant [20 x i8] c"wide lane truncated\00"
@bad_zext = constant [18 x i8] c"wide lane zeroext\00"
@bad_sext = constant [18 x i8] c"wide lane signext\00"
declare void @trunc_i128_lanes(ptr, ptr)
declare void @zext_i64_lanes(ptr, ptr)
declare void @sext_i64_lanes(ptr, ptr)
declare i32 @puts(ptr)

define i32 @check(i1 %ok, ptr %name) {
  br i1 %ok, label %good, label %bad
good:
  ret i32 0
bad:
  %ignored = call i32 @puts(ptr %name)
  ret i32 1
}

define i32 @lanes(ptr %result, ptr %expected, i64 %n, ptr %name) {
entry:
  br label %loop
loop:
  %i = phi i64 [ 0, %entry ], [ %next, %loop ]
  %errors = phi i32 [ 0, %entry ], [ %sum, %loop ]
  %p = getelementptr i64, ptr %result, i64 %i
  %q = getelementptr i64, ptr %expected, i64 %i
  %actual = load i64, ptr %p, align 8
  %wanted = load i64, ptr %q, align 8
  %ok = icmp eq i64 %actual, %wanted
  %error = call i32 @check(i1 %ok, ptr %name)
  %sum = add i32 %errors, %error
  %next = add i64 %i, 1
  %more = icmp ult i64 %next, %n
  br i1 %more, label %loop, label %done
done:
  ret i32 %sum
}

define i32 @main() {
  call void @trunc_i128_lanes(ptr @output, ptr @input)
  %a = call i32 @lanes(ptr @output, ptr @expected, i64 4, ptr @bad_trunc)
  call void @zext_i64_lanes(ptr @wide_zext, ptr @expected)
  %b = call i32 @lanes(ptr @wide_zext, ptr @expected_zext, i64 8, ptr @bad_zext)
  call void @sext_i64_lanes(ptr @wide_sext, ptr @expected)
  %c = call i32 @lanes(ptr @wide_sext, ptr @expected_sext, i64 8, ptr @bad_sext)
  %ab = add i32 %a, %b
  %abc = add i32 %ab, %c
  ret i32 %abc
}
