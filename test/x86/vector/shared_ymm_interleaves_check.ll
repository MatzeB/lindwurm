target datalayout = "e-m:e-p270:32:32-p271:32:32-p272:64:64-i64:64-i128:128-f80:128-n8:16:32:64-S128"
target triple = "x86_64-unknown-linux-gnu"
@a = private constant [32 x i8] [i8 0, i8 1, i8 2, i8 3, i8 4, i8 5, i8 6, i8 7, i8 8, i8 9, i8 10, i8 11, i8 12, i8 13, i8 14, i8 15, i8 16, i8 17, i8 18, i8 19, i8 20, i8 21, i8 22, i8 23, i8 24, i8 25, i8 26, i8 27, i8 28, i8 29, i8 30, i8 31]
@b = private constant [32 x i8] [i8 64, i8 65, i8 66, i8 67, i8 68, i8 69, i8 70, i8 71, i8 72, i8 73, i8 74, i8 75, i8 76, i8 77, i8 78, i8 79, i8 80, i8 81, i8 82, i8 83, i8 84, i8 85, i8 86, i8 87, i8 88, i8 89, i8 90, i8 91, i8 92, i8 93, i8 94, i8 95]
@expected_f64 = private constant [64 x i8] [i8 0, i8 1, i8 2, i8 3, i8 4, i8 5, i8 6, i8 7, i8 64, i8 65, i8 66, i8 67, i8 68, i8 69, i8 70, i8 71, i8 8, i8 9, i8 10, i8 11, i8 12, i8 13, i8 14, i8 15, i8 72, i8 73, i8 74, i8 75, i8 76, i8 77, i8 78, i8 79, i8 16, i8 17, i8 18, i8 19, i8 20, i8 21, i8 22, i8 23, i8 80, i8 81, i8 82, i8 83, i8 84, i8 85, i8 86, i8 87, i8 24, i8 25, i8 26, i8 27, i8 28, i8 29, i8 30, i8 31, i8 88, i8 89, i8 90, i8 91, i8 92, i8 93, i8 94, i8 95]
@name_f64 = private constant [4 x i8] c"f64\00"
declare void @interleave_f64(ptr, ptr, ptr)
@expected_i32 = private constant [64 x i8] [i8 0, i8 1, i8 2, i8 3, i8 64, i8 65, i8 66, i8 67, i8 4, i8 5, i8 6, i8 7, i8 68, i8 69, i8 70, i8 71, i8 8, i8 9, i8 10, i8 11, i8 72, i8 73, i8 74, i8 75, i8 12, i8 13, i8 14, i8 15, i8 76, i8 77, i8 78, i8 79, i8 16, i8 17, i8 18, i8 19, i8 80, i8 81, i8 82, i8 83, i8 20, i8 21, i8 22, i8 23, i8 84, i8 85, i8 86, i8 87, i8 24, i8 25, i8 26, i8 27, i8 88, i8 89, i8 90, i8 91, i8 28, i8 29, i8 30, i8 31, i8 92, i8 93, i8 94, i8 95]
@name_i32 = private constant [4 x i8] c"i32\00"
declare void @interleave_i32(ptr, ptr, ptr)
@expected_i16 = private constant [64 x i8] [i8 0, i8 1, i8 64, i8 65, i8 2, i8 3, i8 66, i8 67, i8 4, i8 5, i8 68, i8 69, i8 6, i8 7, i8 70, i8 71, i8 8, i8 9, i8 72, i8 73, i8 10, i8 11, i8 74, i8 75, i8 12, i8 13, i8 76, i8 77, i8 14, i8 15, i8 78, i8 79, i8 16, i8 17, i8 80, i8 81, i8 18, i8 19, i8 82, i8 83, i8 20, i8 21, i8 84, i8 85, i8 22, i8 23, i8 86, i8 87, i8 24, i8 25, i8 88, i8 89, i8 26, i8 27, i8 90, i8 91, i8 28, i8 29, i8 92, i8 93, i8 30, i8 31, i8 94, i8 95]
@name_i16 = private constant [4 x i8] c"i16\00"
declare void @interleave_i16(ptr, ptr, ptr)
@expected_i8 = private constant [64 x i8] [i8 0, i8 64, i8 1, i8 65, i8 2, i8 66, i8 3, i8 67, i8 4, i8 68, i8 5, i8 69, i8 6, i8 70, i8 7, i8 71, i8 8, i8 72, i8 9, i8 73, i8 10, i8 74, i8 11, i8 75, i8 12, i8 76, i8 13, i8 77, i8 14, i8 78, i8 15, i8 79, i8 16, i8 80, i8 17, i8 81, i8 18, i8 82, i8 19, i8 83, i8 20, i8 84, i8 21, i8 85, i8 22, i8 86, i8 23, i8 87, i8 24, i8 88, i8 25, i8 89, i8 26, i8 90, i8 27, i8 91, i8 28, i8 92, i8 29, i8 93, i8 30, i8 94, i8 31, i8 95]
@name_i8 = private constant [3 x i8] c"i8\00"
declare void @interleave_i8(ptr, ptr, ptr)
declare i32 @puts(ptr)
define i32 @verify(ptr %fn, ptr %expected, ptr %name) {
entry:
  %out = alloca [64 x i8], align 32
  call void %fn(ptr @a, ptr @b, ptr %out)
  br label %loop
loop:
  %i = phi i64 [0, %entry], [%next, %loop]
  %good = phi i1 [true, %entry], [%ok, %loop]
  %p = getelementptr i8, ptr %out, i64 %i
  %q = getelementptr i8, ptr %expected, i64 %i
  %a = load i8, ptr %p
  %b = load i8, ptr %q
  %equal = icmp eq i8 %a, %b
  %ok = and i1 %good, %equal
  %next = add i64 %i, 1
  %done = icmp eq i64 %next, 64
  br i1 %done, label %exit, label %loop
exit:
  br i1 %ok, label %success, label %failure
failure:
  %print = call i32 @puts(ptr %name)
  ret i32 1
success:
  ret i32 0
}
define i32 @main() {
  %f64 = call i32 @verify(ptr @interleave_f64, ptr @expected_f64, ptr @name_f64)
  %i32 = call i32 @verify(ptr @interleave_i32, ptr @expected_i32, ptr @name_i32)
  %i16 = call i32 @verify(ptr @interleave_i16, ptr @expected_i16, ptr @name_i16)
  %i8 = call i32 @verify(ptr @interleave_i8, ptr @expected_i8, ptr @name_i8)
  %x = add i32 %f64, %i32
  %y = add i32 %i16, %i8
  %z = add i32 %x, %y
  ret i32 %z
}
