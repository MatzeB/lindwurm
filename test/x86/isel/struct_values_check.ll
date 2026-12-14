; Runs the functions of struct_values.ll on a pattern and checks the bytes
; they write: those of the value's scalars, no padding. Defines the functions
; they call, whose first arguments leave one integer register, so that the
; i128 of @id_pair straddles it and the stack. A failed check puts its name; returns the number of failures.

target datalayout = "e-m:e-p270:32:32-p271:32:32-p272:64:64-i64:64-i128:128-f80:128-n8:16:32:64-S128"
target triple = "x86_64-unknown-linux-gnu"

@seen = internal global i32 0
@failures = internal global i32 0
@from = internal global [64 x i8] zeroinitializer, align 16
@to = internal global [64 x i8] zeroinitializer, align 16
@bytes_flat = private constant [64 x i8] c"1111111111110000000000000000000000000000000000000000000000000000"
@bytes_fp = private constant [64 x i8] c"1111000011111111100000000000000000000000000000000000000000000000"
@bytes_array = private constant [64 x i8] c"1111111111110000000000000000000000000000000000000000000000000000"
@bytes_nested = private constant [64 x i8] c"1000111111110000111111110000000000000000000000000000000000000000"
@bytes_packed = private constant [64 x i8] c"1111111000000000000000000000000000000000000000000000000000000000"
@bytes_wide = private constant [64 x i8] c"1111000000000000111111111111111111000000000000000000000000000000"
@bytes_pair = private constant [64 x i8] c"1111111111111111111100000000000000000000000000000000000000000000"
@bytes_large = private constant [64 x i8] c"1111111111111111111111111111111111111111111111111000000000000000"
@bytes_vector = private constant [64 x i8] c"1000000000000000111111111111111111111111111111110000000000000000"
@bytes_quad = private constant [64 x i8] c"1000000000000000111111111111111100000000000000000000000000000000"
@name_copy_flat = private constant [10 x i8] c"copy_flat\00"
@name_call_flat = private constant [10 x i8] c"call_flat\00"
@name_volatile_flat = private constant [14 x i8] c"volatile_flat\00"
@name_copy_fp = private constant [8 x i8] c"copy_fp\00"
@name_call_fp = private constant [8 x i8] c"call_fp\00"
@name_copy_array = private constant [11 x i8] c"copy_array\00"
@name_call_array = private constant [11 x i8] c"call_array\00"
@name_chain_nested = private constant [13 x i8] c"chain_nested\00"
@name_copy_nested = private constant [12 x i8] c"copy_nested\00"
@name_call_nested = private constant [12 x i8] c"call_nested\00"
@name_loop_nested = private constant [12 x i8] c"loop_nested\00"
@name_volatile_nested = private constant [16 x i8] c"volatile_nested\00"
@name_copy_packed = private constant [12 x i8] c"copy_packed\00"
@name_call_packed = private constant [12 x i8] c"call_packed\00"
@name_copy_wide = private constant [10 x i8] c"copy_wide\00"
@name_call_wide = private constant [10 x i8] c"call_wide\00"
@name_loop_wide = private constant [10 x i8] c"loop_wide\00"
@name_volatile_wide = private constant [14 x i8] c"volatile_wide\00"
@name_copy_pair = private constant [10 x i8] c"copy_pair\00"
@name_call_pair = private constant [10 x i8] c"call_pair\00"
@name_copy_large = private constant [11 x i8] c"copy_large\00"
@name_call_large = private constant [11 x i8] c"call_large\00"
@name_copy_vector = private constant [12 x i8] c"copy_vector\00"
@name_call_vector = private constant [12 x i8] c"call_vector\00"
@name_loop_vector = private constant [12 x i8] c"loop_vector\00"
@name_copy_quad = private constant [10 x i8] c"copy_quad\00"
@name_call_quad = private constant [10 x i8] c"call_quad\00"
@name_loop_quad = private constant [10 x i8] c"loop_quad\00"

declare i32 @puts(ptr)
declare void @copy_flat(ptr, ptr)
declare void @call_flat(ptr, ptr)
declare void @volatile_flat(ptr, ptr)
declare void @copy_fp(ptr, ptr)
declare void @call_fp(ptr, ptr)
declare void @copy_array(ptr, ptr)
declare void @call_array(ptr, ptr)
declare void @chain_nested(ptr, ptr)
declare void @copy_nested(ptr, ptr)
declare void @call_nested(ptr, ptr)
declare void @loop_nested(ptr, ptr)
declare void @volatile_nested(ptr, ptr)
declare void @copy_packed(ptr, ptr)
declare void @call_packed(ptr, ptr)
declare void @copy_wide(ptr, ptr)
declare void @call_wide(ptr, ptr)
declare void @loop_wide(ptr, ptr)
declare void @volatile_wide(ptr, ptr)
declare void @copy_pair(ptr, ptr)
declare void @call_pair(ptr, ptr)
declare void @copy_large(ptr, ptr)
declare void @call_large(ptr, ptr)
declare void @copy_vector(ptr, ptr)
declare void @call_vector(ptr, ptr)
declare void @loop_vector(ptr, ptr)
declare void @copy_quad(ptr, ptr)
declare void @call_quad(ptr, ptr)
declare void @loop_quad(ptr, ptr)

define { i64, i32 } @id_flat(i32 %before, i64 %a, i64 %b, i64 %c, i64 %d, { i64, i32 } %v, i64 %after) noinline {
  %x = load i32, ptr @seen
  %y = add i32 %x, %before
  %z = trunc i64 %after to i32
  %w = add i32 %y, %z
  store i32 %w, ptr @seen
  ret { i64, i32 } %v
}

define { float, double, i8 } @id_fp(i32 %before, i64 %a, i64 %b, i64 %c, i64 %d, { float, double, i8 } %v, i64 %after) noinline {
  %x = load i32, ptr @seen
  %y = add i32 %x, %before
  %z = trunc i64 %after to i32
  %w = add i32 %y, %z
  store i32 %w, ptr @seen
  ret { float, double, i8 } %v
}

define [3 x i32] @id_array(i32 %before, i64 %a, i64 %b, i64 %c, i64 %d, [3 x i32] %v, i64 %after) noinline {
  %x = load i32, ptr @seen
  %y = add i32 %x, %before
  %z = trunc i64 %after to i32
  %w = add i32 %y, %z
  store i32 %w, ptr @seen
  ret [3 x i32] %v
}

define { i8, { i32, [2 x i16] }, ptr } @id_nested(i32 %before, i64 %a, i64 %b, i64 %c, i64 %d, { i8, { i32, [2 x i16] }, ptr } %v, i64 %after) noinline {
  %x = load i32, ptr @seen
  %y = add i32 %x, %before
  %z = trunc i64 %after to i32
  %w = add i32 %y, %z
  store i32 %w, ptr @seen
  ret { i8, { i32, [2 x i16] }, ptr } %v
}

define <{ i8, i32, i16 }> @id_packed(i32 %before, i64 %a, i64 %b, i64 %c, i64 %d, <{ i8, i32, i16 }> %v, i64 %after) noinline {
  %x = load i32, ptr @seen
  %y = add i32 %x, %before
  %z = trunc i64 %after to i32
  %w = add i32 %y, %z
  store i32 %w, ptr @seen
  ret <{ i8, i32, i16 }> %v
}

define { i32, i128, i16 } @id_wide(i32 %before, i64 %a, i64 %b, i64 %c, i64 %d, { i32, i128, i16 } %v, i64 %after) noinline {
  %x = load i32, ptr @seen
  %y = add i32 %x, %before
  %z = trunc i64 %after to i32
  %w = add i32 %y, %z
  store i32 %w, ptr @seen
  ret { i32, i128, i16 } %v
}

define { i128, i32 } @id_pair(i32 %before, i64 %a, i64 %b, i64 %c, i64 %d, { i128, i32 } %v, i64 %after) noinline {
  %x = load i32, ptr @seen
  %y = add i32 %x, %before
  %z = trunc i64 %after to i32
  %w = add i32 %y, %z
  store i32 %w, ptr @seen
  ret { i128, i32 } %v
}

define { [2 x i128], { i128, i8 } } @id_large(i32 %before, i64 %a, i64 %b, i64 %c, i64 %d, { [2 x i128], { i128, i8 } } %v, i64 %after) noinline {
  %x = load i32, ptr @seen
  %y = add i32 %x, %before
  %z = trunc i64 %after to i32
  %w = add i32 %y, %z
  store i32 %w, ptr @seen
  ret { [2 x i128], { i128, i8 } } %v
}

define { i8, <4 x i32>, [1 x <2 x double>] } @id_vector(i32 %before, i64 %a, i64 %b, i64 %c, i64 %d, { i8, <4 x i32>, [1 x <2 x double>] } %v, i64 %after) noinline {
  %x = load i32, ptr @seen
  %y = add i32 %x, %before
  %z = trunc i64 %after to i32
  %w = add i32 %y, %z
  store i32 %w, ptr @seen
  ret { i8, <4 x i32>, [1 x <2 x double>] } %v
}

define { i8, fp128 } @id_quad(i32 %before, i64 %a, i64 %b, i64 %c, i64 %d, { i8, fp128 } %v, i64 %after) noinline {
  %x = load i32, ptr @seen
  %y = add i32 %x, %before
  %z = trunc i64 %after to i32
  %w = add i32 %y, %z
  store i32 %w, ptr @seen
  ret { i8, fp128 } %v
}

define internal void @check(ptr %function, ptr %bytes, ptr %name) noinline {
entry:
  br label %fill
fill:
  %i = phi i64 [ 0, %entry ], [ %i2, %fill ]
  %t = trunc i64 %i to i8
  %m = mul i8 %t, 7
  %v = add i8 %m, 1
  %a = getelementptr i8, ptr @from, i64 %i
  store i8 %v, ptr %a
  %b = getelementptr i8, ptr @to, i64 %i
  store i8 -18, ptr %b
  %i2 = add i64 %i, 1
  %e = icmp eq i64 %i2, 64
  br i1 %e, label %run, label %fill
run:
  call void %function(ptr @from, ptr @to)
  br label %compare
compare:
  %j = phi i64 [ 0, %run ], [ %j2, %compare ]
  %wrong = phi i1 [ false, %run ], [ %wrong2, %compare ]
  %c = getelementptr i8, ptr %bytes, i64 %j
  %d = load i8, ptr %c
  %written = icmp eq i8 %d, 49
  %f = getelementptr i8, ptr @from, i64 %j
  %g = load i8, ptr %f
  %want = select i1 %written, i8 %g, i8 -18
  %h = getelementptr i8, ptr @to, i64 %j
  %got = load i8, ptr %h
  %differs = icmp ne i8 %got, %want
  %wrong2 = or i1 %wrong, %differs
  %j2 = add i64 %j, 1
  %e2 = icmp eq i64 %j2, 64
  br i1 %e2, label %end, label %compare
end:
  br i1 %wrong2, label %bad, label %done
bad:
  call i32 @puts(ptr %name)
  %n = load i32, ptr @failures
  %n2 = add i32 %n, 1
  store i32 %n2, ptr @failures
  br label %done
done:
  ret void
}

define i32 @main() {
  call void @check(ptr @copy_flat, ptr @bytes_flat, ptr @name_copy_flat)
  call void @check(ptr @call_flat, ptr @bytes_flat, ptr @name_call_flat)
  call void @check(ptr @volatile_flat, ptr @bytes_flat, ptr @name_volatile_flat)
  call void @check(ptr @copy_fp, ptr @bytes_fp, ptr @name_copy_fp)
  call void @check(ptr @call_fp, ptr @bytes_fp, ptr @name_call_fp)
  call void @check(ptr @copy_array, ptr @bytes_array, ptr @name_copy_array)
  call void @check(ptr @call_array, ptr @bytes_array, ptr @name_call_array)
  call void @check(ptr @chain_nested, ptr @bytes_nested, ptr @name_chain_nested)
  call void @check(ptr @copy_nested, ptr @bytes_nested, ptr @name_copy_nested)
  call void @check(ptr @call_nested, ptr @bytes_nested, ptr @name_call_nested)
  call void @check(ptr @loop_nested, ptr @bytes_nested, ptr @name_loop_nested)
  call void @check(ptr @volatile_nested, ptr @bytes_nested, ptr @name_volatile_nested)
  call void @check(ptr @copy_packed, ptr @bytes_packed, ptr @name_copy_packed)
  call void @check(ptr @call_packed, ptr @bytes_packed, ptr @name_call_packed)
  call void @check(ptr @copy_wide, ptr @bytes_wide, ptr @name_copy_wide)
  call void @check(ptr @call_wide, ptr @bytes_wide, ptr @name_call_wide)
  call void @check(ptr @loop_wide, ptr @bytes_wide, ptr @name_loop_wide)
  call void @check(ptr @volatile_wide, ptr @bytes_wide, ptr @name_volatile_wide)
  call void @check(ptr @copy_pair, ptr @bytes_pair, ptr @name_copy_pair)
  call void @check(ptr @call_pair, ptr @bytes_pair, ptr @name_call_pair)
  call void @check(ptr @copy_large, ptr @bytes_large, ptr @name_copy_large)
  call void @check(ptr @call_large, ptr @bytes_large, ptr @name_call_large)
  call void @check(ptr @copy_vector, ptr @bytes_vector, ptr @name_copy_vector)
  call void @check(ptr @call_vector, ptr @bytes_vector, ptr @name_call_vector)
  call void @check(ptr @loop_vector, ptr @bytes_vector, ptr @name_loop_vector)
  call void @check(ptr @copy_quad, ptr @bytes_quad, ptr @name_copy_quad)
  call void @check(ptr @call_quad, ptr @bytes_quad, ptr @name_call_quad)
  call void @check(ptr @loop_quad, ptr @bytes_quad, ptr @name_loop_quad)
  %s = load i32, ptr @seen
  %bad = icmp ne i32 %s, 30
  %one = zext i1 %bad to i32
  %n = load i32, ptr @failures
  %r = add i32 %n, %one
  ret i32 %r
}
