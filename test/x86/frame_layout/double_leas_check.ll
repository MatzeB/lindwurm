target triple = "x86_64-unknown-linux-gnu"
target datalayout = "e-m:e-i64:64-f80:128-n8:16:32:64-S128"
@values = constant [8 x i64] [i64 0, i64 1, i64 -1, i64 9223372036854775807, i64 -9223372036854775808, i64 4294967295, i64 -4294967296, i64 4611686018427387904]
@name = private constant [21 x i8] c"shared doubling LEAs\00"
declare i32 @puts(ptr)
declare i64 @double_candidates(i64, i64)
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
  %p = getelementptr [8 x i64], ptr @values, i64 0, i64 %i
  %v = load i64, ptr %p
  %zero = call i64 @double_candidates(i64 %v, i64 0)
  %nonzero = call i64 @double_candidates(i64 %v, i64 -9223372036854775808)
  %twice = mul i64 %v, 2
  %one = add i64 %twice, 1
  %two = add i64 %twice, 2
  %ok0 = icmp eq i64 %zero, %one
  %ok1 = icmp eq i64 %nonzero, %two
  %both = and i1 %ok0, %ok1
  %f = call i32 @check(i1 %both, ptr @name)
  %sum = add i32 %fails, %f
  %next = add i64 %i, 1
  %more = icmp ult i64 %next, 8
  br i1 %more, label %loop, label %done
done:
  ret i32 %sum
}
