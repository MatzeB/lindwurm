target triple = "x86_64-unknown-linux-gnu"

@input = private constant [8 x i64] [i64 2, i64 4, i64 8, i64 16, i64 32, i64 64, i64 128, i64 256]
@next = private global [8 x i64] [i64 1, i64 3, i64 5, i64 7, i64 9, i64 11, i64 13, i64 15]
@expected = private constant [8 x i64] [i64 7, i64 3, i64 29, i64 7, i64 105, i64 11, i64 397, i64 15]
@zero = private constant [8 x i64] zeroinitializer
@parallel_name = private constant [19 x i8] c"fold_parallel_read\00"
@preserve_name = private constant [20 x i8] c"fold_preserve_write\00"
@store_name = private constant [17 x i8] c"preserved output\00"

declare void @fold_parallel_read(ptr, ptr, ptr)
declare void @fold_preserve_write(ptr, ptr, ptr)
declare i32 @memcmp(ptr, ptr, i64)
declare i32 @puts(ptr)

define i32 @check(ptr %actual, ptr %expected_value, ptr %name) {
  %difference = call i32 @memcmp(ptr %actual, ptr %expected_value, i64 64)
  %ok = icmp eq i32 %difference, 0
  br i1 %ok, label %pass, label %fail
pass:
  ret i32 0
fail:
  call i32 @puts(ptr %name)
  ret i32 1
}

define i32 @main() {
  %out = alloca [8 x i64], align 8
  call void @fold_parallel_read(ptr %out, ptr @input, ptr @next)
  %first = call i32 @check(ptr %out, ptr @expected, ptr @parallel_name)
  call void @fold_preserve_write(ptr %out, ptr @input, ptr @next)
  %second = call i32 @check(ptr %out, ptr @expected, ptr @preserve_name)
  %third = call i32 @check(ptr @next, ptr @zero, ptr @store_name)
  %pair = add i32 %first, %second
  %status = add i32 %pair, %third
  ret i32 %status
}
