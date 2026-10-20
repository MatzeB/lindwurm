target triple = "x86_64-unknown-linux-gnu"

@key = global i64 0
@p3 = global ptr @key
@p2 = global ptr @p3
@p1 = global ptr @p2
@p = global ptr @p1
@out = global i64 0
@small = private constant [23 x i8] c"interleaved small loop\00"
@large = private constant [23 x i8] c"interleaved large loop\00"
@false = private constant [28 x i8] c"interleaved false condition\00"

declare i64 @interleaved(ptr, ptr, i64, i64)
declare i32 @puts(ptr)

define i32 @check(ptr %name, i64 %n, i64 %expected) {
  %result = call i64 @interleaved(ptr @p, ptr @out, i64 %n, i64 2)
  %stored = load i64, ptr @out
  %ok.result = icmp eq i64 %result, %expected
  %ok.stored = icmp eq i64 %stored, %expected
  %ok = and i1 %ok.result, %ok.stored
  br i1 %ok, label %pass, label %fail
pass:
  ret i32 0
fail:
  call i32 @puts(ptr %name)
  ret i32 1
}

define i32 @main() {
  %a = call i32 @check(ptr @small, i64 4, i64 4)
  %b = call i32 @check(ptr @large, i64 8, i64 20)
  store i64 10, ptr @key
  %c = call i32 @check(ptr @false, i64 8, i64 7)
  %ab = add i32 %a, %b
  %abc = add i32 %ab, %c
  ret i32 %abc
}
