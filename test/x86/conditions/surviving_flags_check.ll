target triple = "x86_64-unknown-linux-gnu"
target datalayout = "e-m:e-i64:64-f80:128-n8:16:32:64-S128"
@unsigned = constant [6 x i64] [i64 0, i64 7, i64 4294967296, i64 9223372036854775807, i64 -9223372036854775808, i64 -1]
@signed = constant [6 x i64] [i64 -9223372036854775808, i64 -4294967296, i64 -1, i64 0, i64 7, i64 9223372036854775807]
@name = private constant [23 x i8] c"exit comparison search\00"
declare i32 @puts(ptr)
declare i64 @search_unsigned(ptr, i64)
declare i64 @search_signed(ptr, i64)
define i32 @check(i1 %ok, ptr %name) {
entry:
  br i1 %ok, label %pass, label %fail
fail:
  call i32 @puts(ptr %name)
  ret i32 1
pass:
  ret i32 0
}
define i32 @main() {
entry:
  br label %loop
loop:
  %i = phi i64 [0, %entry], [%next, %loop]
  %fails = phi i32 [0, %entry], [%sum, %loop]
  %up = getelementptr [6 x i64], ptr @unsigned, i64 0, i64 %i
  %uv = load i64, ptr %up
  %ur = call i64 @search_unsigned(ptr @unsigned, i64 %uv)
  %uok = icmp eq i64 %ur, %i
  %sp = getelementptr [6 x i64], ptr @signed, i64 0, i64 %i
  %sv = load i64, ptr %sp
  %sr = call i64 @search_signed(ptr @signed, i64 %sv)
  %sok = icmp eq i64 %sr, %i
  %both = and i1 %uok, %sok
  %f = call i32 @check(i1 %both, ptr @name)
  %sum = add i32 %fails, %f
  %next = add i64 %i, 1
  %more = icmp ult i64 %next, 6
  br i1 %more, label %loop, label %done
done:
  %umiss = call i64 @search_unsigned(ptr @unsigned, i64 8)
  %smiss = call i64 @search_signed(ptr @signed, i64 -2)
  %umok = icmp eq i64 %umiss, -1
  %smok = icmp eq i64 %smiss, -1
  %ok = and i1 %umok, %smok
  %last = call i32 @check(i1 %ok, ptr @name)
  %total = add i32 %sum, %last
  ret i32 %total
}
