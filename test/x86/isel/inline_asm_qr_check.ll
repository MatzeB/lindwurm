; Runs the Q and R functions of inline_asm_qr.ll; returns the failures.
target triple = "x86_64-unknown-linux-gnu"
target datalayout = "e-m:e-p:64:64-i64:64-n8:16:32:64-S128"

@failures = internal global i32 0
@high_name = private constant [10 x i8] c"high_byte\00"
@set_name = private constant [14 x i8] c"set_high_byte\00"
@legacy_name = private constant [7 x i8] c"legacy\00"
@tied_name = private constant [9 x i8] c"tied_sum\00"

@tie_q_8_64_name = private constant [11 x i8] c"tie_q_8_64\00"
@tie_q_16_64_name = private constant [12 x i8] c"tie_q_16_64\00"
@tie_q_32_64_name = private constant [12 x i8] c"tie_q_32_64\00"
@tie_q_8_32_name = private constant [11 x i8] c"tie_q_8_32\00"
@tie_r_8_64_name = private constant [11 x i8] c"tie_r_8_64\00"
@tie_r_16_64_name = private constant [12 x i8] c"tie_r_16_64\00"
@tie_r_32_64_name = private constant [12 x i8] c"tie_r_32_64\00"
@tie_r_8_32_name = private constant [11 x i8] c"tie_r_8_32\00"
@first_name = private constant [11 x i8] c"first_code\00"

declare i32 @puts(ptr)
declare i8 @high_byte(i64)
declare i64 @set_high_byte(i64, i8)
declare i64 @legacy(i64)
declare i16 @tied_sum(i16, i16)
declare i8 @first_code(i64, i64)
declare i64 @tie_q_8_64(i64, i8)
declare i64 @tie_q_16_64(i64, i16)
declare i64 @tie_q_32_64(i64, i32)
declare i32 @tie_q_8_32(i64, i8)
declare i64 @tie_r_8_64(i64, i8)
declare i64 @tie_r_16_64(i64, i16)
declare i64 @tie_r_32_64(i64, i32)
declare i32 @tie_r_8_32(i64, i8)

define internal void @check(i1 %ok, ptr %name) {
entry:
  br i1 %ok, label %done, label %fail
fail:
  %old = load i32, ptr @failures
  %next = add i32 %old, 1
  store i32 %next, ptr @failures
  call i32 @puts(ptr %name)
  br label %done
done:
  ret void
}

define i32 @main() {
  %h = call i8 @high_byte(i64 u0x1122334455667788)
  %h_ok = icmp eq i8 %h, u0x77
  call void @check(i1 %h_ok, ptr @high_name)
  %s = call i64 @set_high_byte(i64 u0x1122334455667788, i8 u0xab)
  %s_ok = icmp eq i64 %s, u0x112233445566ab88
  call void @check(i1 %s_ok, ptr @set_name)
  %l = call i64 @legacy(i64 41)
  %l_ok = icmp eq i64 %l, 42
  call void @check(i1 %l_ok, ptr @legacy_name)
  %t = call i16 @tied_sum(i16 1000, i16 234)
  %t_ok = icmp eq i16 %t, 1234
  call void @check(i1 %t_ok, ptr @tied_name)
  %tie_q_8_64 = call i64 @tie_q_8_64(i64 -1, i8 -16)
  %tie_q_8_64_ok = icmp eq i64 %tie_q_8_64, 240
  call void @check(i1 %tie_q_8_64_ok, ptr @tie_q_8_64_name)
  %tie_q_16_64 = call i64 @tie_q_16_64(i64 -1, i16 -4660)
  %tie_q_16_64_ok = icmp eq i64 %tie_q_16_64, 60876
  call void @check(i1 %tie_q_16_64_ok, ptr @tie_q_16_64_name)
  %tie_q_32_64 = call i64 @tie_q_32_64(i64 -1, i32 -19088744)
  %tie_q_32_64_ok = icmp eq i64 %tie_q_32_64, 4275878552
  call void @check(i1 %tie_q_32_64_ok, ptr @tie_q_32_64_name)
  %tie_q_8_32 = call i32 @tie_q_8_32(i64 -1, i8 -16)
  %tie_q_8_32_ok = icmp eq i32 %tie_q_8_32, 240
  call void @check(i1 %tie_q_8_32_ok, ptr @tie_q_8_32_name)
  %tie_r_8_64 = call i64 @tie_r_8_64(i64 -1, i8 -16)
  %tie_r_8_64_ok = icmp eq i64 %tie_r_8_64, 240
  call void @check(i1 %tie_r_8_64_ok, ptr @tie_r_8_64_name)
  %tie_r_16_64 = call i64 @tie_r_16_64(i64 -1, i16 -4660)
  %tie_r_16_64_ok = icmp eq i64 %tie_r_16_64, 60876
  call void @check(i1 %tie_r_16_64_ok, ptr @tie_r_16_64_name)
  %tie_r_32_64 = call i64 @tie_r_32_64(i64 -1, i32 -19088744)
  %tie_r_32_64_ok = icmp eq i64 %tie_r_32_64, 4275878552
  call void @check(i1 %tie_r_32_64_ok, ptr @tie_r_32_64_name)
  %tie_r_8_32 = call i32 @tie_r_8_32(i64 -1, i8 -16)
  %tie_r_8_32_ok = icmp eq i32 %tie_r_8_32, 240
  call void @check(i1 %tie_r_8_32_ok, ptr @tie_r_8_32_name)
  %first = call i8 @first_code(i64 -1, i64 u0x1122334455667788)
  %first_ok = icmp eq i8 %first, u0x77
  call void @check(i1 %first_ok, ptr @first_name)
  %n = load i32, ptr @failures
  ret i32 %n
}
