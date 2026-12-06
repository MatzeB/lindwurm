target triple = "x86_64-unknown-linux-gnu"
target datalayout = "e-m:e-i64:64-f80:128-n8:16:32:64-S128"

@values = private constant [8 x i64] [i64 0, i64 123, i64 1000003, i64 -1, i64 2000006, i64 23, i64 18446744073709200929, i64 1000004], align 8
@indices = private constant [8 x i64] [i64 0, i64 9223372036854775807, i64 2, i64 9223372036854775807, i64 4, i64 9223372036854775807, i64 6, i64 9223372036854775807], align 8
@limits = private constant [8 x i64] [i64 8, i64 8, i64 8, i64 8, i64 8, i64 8, i64 8, i64 8], align 8
@prior = private constant [8 x i64] [i64 1, i64 2, i64 3, i64 4, i64 5, i64 6, i64 7, i64 8], align 8
@dwords = private constant [8 x i32] [i32 5, i32 0, i32 16, i32 27, i32 17, i32 4, i32 1000004, i32 -1], align 4
@words = private constant [8 x i16] [i16 -14, i16 7, i16 8, i16 0, i16 -32768, i16 32767, i16 -35, i16 -4], align 2
@failures = internal global i32 0
@label = private constant [20 x i8] c"vector divisibility\00"

declare i64 @gather_divisible(ptr, ptr, ptr, ptr)
declare i64 @gather_constant_mask(ptr, ptr, ptr)
declare i32 @divisible_dwords(ptr)
declare i16 @divisible_words(ptr)
declare i32 @puts(ptr)

define internal void @check(i1 %ok) {
  br i1 %ok, label %done, label %bad
bad:
  %unused = call i32 @puts(ptr @label)
  %old = load i32, ptr @failures
  %next = add i32 %old, 1
  store i32 %next, ptr @failures
  br label %done
done:
  ret void
}

define i32 @main() {
  %q = call i64 @gather_divisible(ptr @values, ptr @indices, ptr @limits, ptr @prior)
  %qok = icmp eq i64 %q, 40
  call void @check(i1 %qok)
  %constant = call i64 @gather_constant_mask(ptr @values, ptr @indices, ptr @prior)
  %cok = icmp eq i64 %constant, 2649342
  call void @check(i1 %cok)
  %d = call i32 @divisible_dwords(ptr @dwords)
  %dok = icmp eq i32 %d, 4
  call void @check(i1 %dok)
  %w = call i16 @divisible_words(ptr @words)
  %wok = icmp eq i16 %w, 5
  call void @check(i1 %wok)
  %ret = load i32, ptr @failures
  ret i32 %ret
}
