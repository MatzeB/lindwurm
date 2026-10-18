; Execution checker compiled by cg_test.py, independently of the tested module.
; A failed check prints its name; main returns the number of failures.
target triple = "x86_64-unknown-linux-gnu"
target datalayout = "e-m:e-i64:64-f80:128-n8:16:32:64-S128"

@failures = internal global i32 0
declare i32 @puts(ptr)

define internal void @check(i1 %ok, ptr %name) {
entry:
  br i1 %ok, label %done, label %failed
failed:
  %ignored = call i32 @puts(ptr %name)
  %n = load i32, ptr @failures
  %next = add i32 %n, 1
  store i32 %next, ptr @failures
  br label %done
done:
  ret void
}

@name_sum = private constant [25 x i8] c"normal and tail call sum\00"
@name_group = private constant [20 x i8] c"grouped nonlazybind\00"
@name_local = private constant [18 x i8] c"local direct call\00"
@name_ordinary = private constant [18 x i8] c"ordinary PLT call\00"
@name_string = private constant [27 x i8] c"string attribute stays PLT\00"
@name_frame = private constant [25 x i8] c"tail call frame teardown\00"
@name_varargs = private constant [18 x i8] c"variadic argument\00"
@name_copy_name = private constant [11 x i8] c"copy bytes\00"
@name_move_name = private constant [23 x i8] c"overlapping move bytes\00"
@name_fill_name = private constant [11 x i8] c"fill bytes\00"
@name_sine_name = private constant [13 x i8] c"lowered sine\00"
@name_explicit_name = private constant [14 x i8] c"explicit sine\00"
@values = private constant [6 x i64] [i64 0, i64 1, i64 42, i64 -1, i64 9223372036854775807, i64 -9223372036854775808]
@a = internal global [1024 x i8] zeroinitializer
@b = internal global [1024 x i8] zeroinitializer
@expected = internal global [1024 x i8] zeroinitializer
declare i64 @normal(i64)
declare i64 @tail(i64)
declare i64 @group_tail(i64)
declare i64 @local(i64)
declare i64 @ordinary(i64)
declare i64 @string_attribute(i64)
declare i64 @tail_frame(i64)
declare double @variadic(i32, double)
declare void @copy(ptr, ptr, i64)
declare void @move(ptr, ptr, i64)
declare void @fill(ptr, i8, i64)
declare double @sine(double)
declare double @explicit_sine(double)
declare double @sin(double)

define i64 @local_sink(i64 %x) {
entry:
  %r = add i64 %x, 19
  ret i64 %r
}

define internal void @check_bytes(ptr %name) {
entry:
  br label %loop
loop:
  %i = phi i64 [0, %entry], [%next, %loop]
  %bp = getelementptr i8, ptr @b, i64 %i
  %ep = getelementptr i8, ptr @expected, i64 %i
  %bv = load i8, ptr %bp
  %ev = load i8, ptr %ep
  %ok = icmp eq i8 %bv, %ev
  call void @check(i1 %ok, ptr %name)
  %next = add i64 %i, 1
  %done = icmp eq i64 %next, 1024
  br i1 %done, label %exit, label %loop
exit:
  ret void
}

define i32 @main() {
entry:
  br label %sum_loop
sum_loop:
  %i = phi i64 [0, %entry], [%next_i, %sum_loop]
  %sum = phi i64 [0, %entry], [%next_sum, %sum_loop]
  %normal = call i64 @normal(i64 %i)
  %tail = call i64 @tail(i64 %i)
  %both = add i64 %normal, %tail
  %next_sum = add i64 %sum, %both
  %next_i = add i64 %i, 1
  %summed = icmp eq i64 %next_i, 1000000
  br i1 %summed, label %sum_done, label %sum_loop
sum_done:
  %sum_ok = icmp eq i64 %next_sum, 1000014000000
  call void @check(i1 %sum_ok, ptr @name_sum)
  br label %edge_loop
edge_loop:
  %j = phi i64 [0, %sum_done], [%next_j, %edge_loop]
  %p = getelementptr i64, ptr @values, i64 %j
  %x = load i64, ptr %p
  %group_actual = call i64 @group_tail(i64 %x)
  %group_want = add i64 %x, 7
  %group_ok = icmp eq i64 %group_actual, %group_want
  call void @check(i1 %group_ok, ptr @name_group)
  %local_actual = call i64 @local(i64 %x)
  %local_want = add i64 %x, 19
  %local_ok = icmp eq i64 %local_actual, %local_want
  call void @check(i1 %local_ok, ptr @name_local)
  %ordinary_actual = call i64 @ordinary(i64 %x)
  %ordinary_want = add i64 %x, 11
  %ordinary_ok = icmp eq i64 %ordinary_actual, %ordinary_want
  call void @check(i1 %ordinary_ok, ptr @name_ordinary)
  %string_actual = call i64 @string_attribute(i64 %x)
  %string_want = add i64 %x, 17
  %string_ok = icmp eq i64 %string_actual, %string_want
  call void @check(i1 %string_ok, ptr @name_string)
  %frame_actual = call i64 @tail_frame(i64 %x)
  %twice = add i64 %x, %x
  %frame_want = add i64 %twice, 18
  %frame_ok = icmp eq i64 %frame_actual, %frame_want
  call void @check(i1 %frame_ok, ptr @name_frame)
  %next_j = add i64 %j, 1
  %edges_done = icmp eq i64 %next_j, 6
  br i1 %edges_done, label %varargs_check, label %edge_loop
varargs_check:
  %v = call double @variadic(i32 4, double 1.250000e+00)
  %v_ok = fcmp oeq double %v, 5.250000e+00
  call void @check(i1 %v_ok, ptr @name_varargs)
  br label %init
init:
  %k = phi i64 [0, %varargs_check], [%next_k, %init]
  %product = mul i64 %k, 37
  %byte = trunc i64 %product to i8
  %ap = getelementptr i8, ptr @a, i64 %k
  %ep = getelementptr i8, ptr @expected, i64 %k
  store i8 %byte, ptr %ap
  store i8 %byte, ptr %ep
  %next_k = add i64 %k, 1
  %initialized = icmp eq i64 %next_k, 1024
  br i1 %initialized, label %copy_check, label %init
copy_check:
  call void @copy(ptr @b, ptr @a, i64 1024)
  call void @check_bytes(ptr @name_copy_name)
  br label %move_reference
move_reference:
  %m = phi i64 [0, %copy_check], [%next_m, %move_reference]
  %src = getelementptr i8, ptr @a, i64 %m
  %dst_offset = add i64 %m, 3
  %dst = getelementptr i8, ptr @expected, i64 %dst_offset
  %mb = load i8, ptr %src
  store i8 %mb, ptr %dst
  %next_m = add i64 %m, 1
  %moved = icmp eq i64 %next_m, 1021
  br i1 %moved, label %move_check, label %move_reference
move_check:
  %move_dst = getelementptr i8, ptr @b, i64 3
  call void @move(ptr %move_dst, ptr @b, i64 1021)
  call void @check_bytes(ptr @name_move_name)
  br label %fill_reference
fill_reference:
  %f = phi i64 [1, %move_check], [%next_f, %fill_reference]
  %fp = getelementptr i8, ptr @expected, i64 %f
  store i8 -105, ptr %fp
  %next_f = add i64 %f, 1
  %filled = icmp eq i64 %next_f, 1023
  br i1 %filled, label %fill_check, label %fill_reference
fill_check:
  %fill_dst = getelementptr i8, ptr @b, i64 1
  call void @fill(ptr %fill_dst, i8 -105, i64 1022)
  call void @check_bytes(ptr @name_fill_name)
  br label %sine_loop
sine_loop:
  %n = phi i32 [-100, %fill_check], [%next_n, %sine_loop]
  %nf = sitofp i32 %n to double
  %arg = fmul double %nf, 1.250000e-01
  %ref = call double @sin(double %arg)
  %actual = call double @sine(double %arg)
  %sine_ok = fcmp oeq double %actual, %ref
  call void @check(i1 %sine_ok, ptr @name_sine_name)
  %explicit = call double @explicit_sine(double %arg)
  %explicit_ok = fcmp oeq double %explicit, %ref
  call void @check(i1 %explicit_ok, ptr @name_explicit_name)
  %next_n = add i32 %n, 1
  %done = icmp eq i32 %next_n, 101
  br i1 %done, label %exit, label %sine_loop
exit:
  %failures = load i32, ptr @failures
  ret i32 %failures
}
