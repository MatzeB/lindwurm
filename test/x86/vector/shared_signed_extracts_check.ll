target datalayout = "e-m:e-p270:32:32-p271:32:32-p272:64:64-i64:64-i128:128-f80:128-n8:16:32:64-S128"
target triple = "x86_64-unknown-linux-gnu"
@input = private constant [8 x i32] [i32 -2147483648, i32 2147483647, i32 -1, i32 -1, i32 0, i32 1, i32 123456789, i32 -987654321]
@expected = private constant [8 x i64] [i64 -2147483648, i64 2147483647, i64 -1, i64 -1, i64 0, i64 1, i64 123456789, i64 -987654321]

@name = private constant [23 x i8] c"signed lane extraction\00"
declare i32 @puts(ptr)
declare void @signed_pair(ptr, ptr, ptr)
define i32 @check(i1 %ok, ptr %name) {
  br i1 %ok, label %good, label %bad
bad:
  %printed = call i32 @puts(ptr %name)
  ret i32 1
good:
  ret i32 0
}
define i32 @main() {
entry:
  %out = alloca [2 x i64], align 8
  %whole = alloca i64, align 8
  br label %loop
loop:
  %i = phi i64 [0, %entry], [%next, %loop]
  %fails = phi i32 [0, %entry], [%total, %loop]
  %p = getelementptr [8 x i32], ptr @input, i64 0, i64 %i
  call void @signed_pair(ptr %p, ptr %out, ptr %whole)
  %a = load i64, ptr %out
  %q = getelementptr i64, ptr %out, i64 1
  %b = load i64, ptr %q
  %ep = getelementptr [8 x i64], ptr @expected, i64 0, i64 %i
  %ea = load i64, ptr %ep
  %epb = getelementptr i64, ptr %ep, i64 1
  %eb = load i64, ptr %epb
  %ca = icmp eq i64 %a, %ea
  %cb = icmp eq i64 %b, %eb
  %v = load i64, ptr %p, align 1
  %copy = load i64, ptr %whole
  %cc = icmp eq i64 %v, %copy
  %cab = and i1 %ca, %cb
  %ok = and i1 %cab, %cc
  %f = call i32 @check(i1 %ok, ptr @name)
  %total = add i32 %fails, %f
  %next = add i64 %i, 2
  %done = icmp eq i64 %next, 8
  br i1 %done, label %exit, label %loop
exit:
  ret i32 %total
}
