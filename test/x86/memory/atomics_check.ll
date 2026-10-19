; Execution checker for atomics.ll, compiled by cg_test.py independently
; of it, on one thread: what each operation returns and leaves in memory.
; A failed check prints its name; main returns the number of failures.
target triple = "x86_64-unknown-linux-gnu"
target datalayout = "e-m:e-p270:32:32-p271:32:32-p272:64:64-i64:64-i128:128-f80:128-n8:16:32:64-S128"

@failures = internal global i32 0
@word = internal global i32 0
@byte = internal global i8 0
@half = internal global i16 0
@pointer = internal global ptr null
@quad = internal global i64 0
declare i32 @puts(ptr)
declare i32 @cas32(ptr, i32, i32)
declare i1 @cas8(ptr, i8, i8)
declare i16 @cas16(ptr, i16, i16)
declare ptr @cas_ptr(ptr, ptr, ptr)
declare i64 @exchange(ptr, i64)
declare i32 @fetch_add(ptr, i32)
declare i16 @fetch_sub(ptr, i16)
declare void @locked(ptr, i64)
declare void @locked_byte(ptr)
declare void @fences()
declare void @stores(ptr, ptr, i32)
declare i32 @local_counter(i32)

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

@cas32_ok_name = private constant [8 x i8] c"cas32 1\00"
@cas32_fail_name = private constant [8 x i8] c"cas32 2\00"
@cas32_memory_name = private constant [8 x i8] c"cas32 3\00"
@cas8_name = private constant [5 x i8] c"cas8\00"
@cas16_name = private constant [6 x i8] c"cas16\00"
@cas_ptr_name = private constant [8 x i8] c"cas_ptr\00"
@exchange_name = private constant [9 x i8] c"exchange\00"
@fetch_add_name = private constant [10 x i8] c"fetch_add\00"
@fetch_sub_name = private constant [10 x i8] c"fetch_sub\00"
@locked_name = private constant [7 x i8] c"locked\00"
@locked_byte_name = private constant [12 x i8] c"locked_byte\00"
@stores_name = private constant [7 x i8] c"stores\00"
@local_name = private constant [14 x i8] c"local_counter\00"

define i32 @main() {
  store i32 7, ptr @word
  %a = call i32 @cas32(ptr @word, i32 7, i32 9)
  %a_ok = icmp eq i32 %a, 7
  call void @check(i1 %a_ok, ptr @cas32_ok_name)
  %b = call i32 @cas32(ptr @word, i32 7, i32 11)
  %b_ok = icmp eq i32 %b, -1
  call void @check(i1 %b_ok, ptr @cas32_fail_name)
  %w = load i32, ptr @word
  %w_ok = icmp eq i32 %w, 9
  call void @check(i1 %w_ok, ptr @cas32_memory_name)

  store i8 200, ptr @byte
  %c = call i1 @cas8(ptr @byte, i8 200, i8 1)
  %c2 = call i1 @cas8(ptr @byte, i8 200, i8 2)
  %c_new = load i8, ptr @byte
  %c_bad = icmp ne i1 %c, %c2
  %c_kept = icmp eq i8 %c_new, 1
  %c_ok = and i1 %c_bad, %c_kept
  call void @check(i1 %c_ok, ptr @cas8_name)

  store i16 -3, ptr @half
  %d = call i16 @cas16(ptr @half, i16 4, i16 5)
  %d_ok = icmp eq i16 %d, -3
  call void @check(i1 %d_ok, ptr @cas16_name)

  %e = call ptr @cas_ptr(ptr @pointer, ptr null, ptr @word)
  %e_now = load ptr, ptr @pointer
  %e_old = icmp eq ptr %e, null
  %e_set = icmp eq ptr %e_now, @word
  %e_ok = and i1 %e_old, %e_set
  call void @check(i1 %e_ok, ptr @cas_ptr_name)

  store i64 100, ptr @quad
  %f = call i64 @exchange(ptr @quad, i64 200)
  %f_now = load i64, ptr @quad
  %f_old = icmp eq i64 %f, 100
  %f_set = icmp eq i64 %f_now, 200
  %f_ok = and i1 %f_old, %f_set
  call void @check(i1 %f_ok, ptr @exchange_name)

  store i32 40, ptr @word
  %g = call i32 @fetch_add(ptr @word, i32 2)
  %g_now = load i32, ptr @word
  %g_old = icmp eq i32 %g, 40
  %g_set = icmp eq i32 %g_now, 42
  %g_ok = and i1 %g_old, %g_set
  call void @check(i1 %g_ok, ptr @fetch_add_name)

  store i16 10, ptr @half
  %h = call i16 @fetch_sub(ptr @half, i16 3)
  %h_now = load i16, ptr @half
  %h_old = icmp eq i16 %h, 10
  %h_set = icmp eq i16 %h_now, 7
  %h_ok = and i1 %h_old, %h_set
  call void @check(i1 %h_ok, ptr @fetch_sub_name)

  ; ((((0 + 5) - 3) | 256) & -2) ^ 3 = 258 ^ 3 = 257
  store i64 0, ptr @quad
  call void @locked(ptr @quad, i64 3)
  %i = load i64, ptr @quad
  %i_ok = icmp eq i64 %i, 257
  call void @check(i1 %i_ok, ptr @locked_name)

  store i8 1, ptr @byte
  call void @locked_byte(ptr @byte)
  %j = load i8, ptr @byte
  %j_ok = icmp eq i8 %j, 17
  call void @check(i1 %j_ok, ptr @locked_byte_name)

  call void @fences()
  call void @stores(ptr @word, ptr @word, i32 13)
  %k = load i32, ptr @word
  %k_ok = icmp eq i32 %k, 13
  call void @check(i1 %k_ok, ptr @stores_name)

  ; 5 + 10 = 15 in the slot; the exchange of 0 fails; 5 + 15.
  %l = call i32 @local_counter(i32 5)
  %l_ok = icmp eq i32 %l, 20
  call void @check(i1 %l_ok, ptr @local_name)

  %failed = load i32, ptr @failures
  ret i32 %failed
}
