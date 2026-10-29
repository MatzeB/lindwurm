; Named checks of load_narrowing_shifted.ll on 0x8877665544332211, whose
; bytes each tell their position.
target triple = "x86_64-unknown-linux-gnu"
target datalayout = "e-m:e-p:64:64-i64:64-n8:16:32:64-S128"

declare i32 @puts(ptr)
declare void @high_byte(ptr, ptr)
declare i32 @upper_word(ptr)
declare i32 @masked_byte(ptr)
declare i32 @middle_word(ptr)
declare i32 @other_reader(ptr, ptr)
declare i32 @part_of_a_byte(ptr)
declare i32 @three_bytes(ptr)
declare i32 @volatile_byte(ptr)
declare i32 @before_store(ptr)

@high_byte_name = private constant [10 x i8] c"high_byte\00"
@upper_word_name = private constant [11 x i8] c"upper_word\00"
@masked_byte_name = private constant [12 x i8] c"masked_byte\00"
@middle_word_name = private constant [12 x i8] c"middle_word\00"
@other_reader_name = private constant [13 x i8] c"other_reader\00"
@other_reader_copy_name = private constant [18 x i8] c"other_reader_copy\00"
@part_of_a_byte_name = private constant [15 x i8] c"part_of_a_byte\00"
@three_bytes_name = private constant [12 x i8] c"three_bytes\00"
@volatile_byte_name = private constant [14 x i8] c"volatile_byte\00"
@before_store_name = private constant [13 x i8] c"before_store\00"
@before_store_zero_name = private constant [18 x i8] c"before_store_zero\00"

define i32 @check(ptr %name, i1 %ok, i32 %failures) {
  br i1 %ok, label %pass, label %fail
fail:
  %unused = call i32 @puts(ptr %name)
  %next = add i32 %failures, 1
  ret i32 %next
pass:
  ret i32 %failures
}

define i32 @main() {
  %p = alloca i64, align 8
  %out = alloca i64, align 8
  store i64 -8613303245920329199, ptr %p, align 8
  store i64 0, ptr %out, align 8
  call void @high_byte(ptr %p, ptr %out)
  %b0 = load i64, ptr %out, align 8
  %c0 = icmp eq i64 %b0, 34
  %f0 = call i32 @check(ptr @high_byte_name, i1 %c0, i32 0)
  %r1 = call i32 @upper_word(ptr %p)
  %c1 = icmp eq i32 %r1, 17459
  %f1 = call i32 @check(ptr @upper_word_name, i1 %c1, i32 %f0)
  %r2 = call i32 @masked_byte(ptr %p)
  %c2 = icmp eq i32 %r2, 68
  %f2 = call i32 @check(ptr @masked_byte_name, i1 %c2, i32 %f1)
  %r3 = call i32 @middle_word(ptr %p)
  %c3 = icmp eq i32 %r3, 13090
  %f3 = call i32 @check(ptr @middle_word_name, i1 %c3, i32 %f2)
  %r4 = call i32 @other_reader(ptr %p, ptr %out)
  %c4 = icmp eq i32 %r4, 34
  %f4 = call i32 @check(ptr @other_reader_name, i1 %c4, i32 %f3)
  %copy = load i32, ptr %out, align 8
  %c5 = icmp eq i32 %copy, 1144201745
  %f5 = call i32 @check(ptr @other_reader_copy_name, i1 %c5, i32 %f4)
  %r6 = call i32 @part_of_a_byte(ptr %p)
  %c6 = icmp eq i32 %r6, 33
  %f6 = call i32 @check(ptr @part_of_a_byte_name, i1 %c6, i32 %f5)
  %r7 = call i32 @three_bytes(ptr %p)
  %c7 = icmp eq i32 %r7, 4469538
  %f7 = call i32 @check(ptr @three_bytes_name, i1 %c7, i32 %f6)
  %r8 = call i32 @volatile_byte(ptr %p)
  %c8 = icmp eq i32 %r8, 34
  %f8 = call i32 @check(ptr @volatile_byte_name, i1 %c8, i32 %f7)
  %r9 = call i32 @before_store(ptr %p)
  %c9 = icmp eq i32 %r9, 68
  %f9 = call i32 @check(ptr @before_store_name, i1 %c9, i32 %f8)
  %zero = load i32, ptr %p, align 8
  %c10 = icmp eq i32 %zero, 0
  %f10 = call i32 @check(ptr @before_store_zero_name, i1 %c10, i32 %f9)
  ret i32 %f10
}
