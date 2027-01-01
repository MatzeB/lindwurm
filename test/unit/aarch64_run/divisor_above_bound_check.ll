target datalayout = "e-m:e-p270:32:32-p271:32:32-p272:64:64-i8:8:32-i16:16:32-i64:64-i128:128-n32:64-S128-Fn32"
target triple = "aarch64-unknown-linux-gnu"

; Calls each function of divisor_above_bound.ll on 2^17 inputs and
; compares it with the same arithmetic by divisors loaded from memory;
; prints each function that differs once, returns the failures (at most
; 255).

declare i32 @puts(ptr)
declare i64 @udiv8_100(i64)
@seen_udiv8_100 = private global i1 false
@name_udiv8_100 = private constant [10 x i8] c"udiv8_100\00"
@div_udiv8_100_D = private global i8 100
define i64 @want_udiv8_100(i64 %a) {
  %dD = load volatile i8, ptr @div_udiv8_100_D
  %x = trunc i64 %a to i8
  %s = lshr i8 %x, 2
  %y = add i8 %s, 20
  %q = udiv i8 %y, %dD
  %ret = zext i8 %q to i64
  ret i64 %ret
}
declare i64 @urem8_127(i64)
@seen_urem8_127 = private global i1 false
@name_urem8_127 = private constant [10 x i8] c"urem8_127\00"
@div_urem8_127_D = private global i8 127
define i64 @want_urem8_127(i64 %a) {
  %dD = load volatile i8, ptr @div_urem8_127_D
  %x = trunc i64 %a to i8
  %s = lshr i8 %x, 2
  %y = add i8 %s, 30
  %q = urem i8 %y, %dD
  %ret = zext i8 %q to i64
  ret i64 %ret
}
declare i64 @udiv16_127_urem_33(i64)
@seen_udiv16_127_urem_33 = private global i1 false
@name_udiv16_127_urem_33 = private constant [19 x i8] c"udiv16_127_urem_33\00"
@div_udiv16_127_urem_33_D = private global i16 127
@div_udiv16_127_urem_33_E = private global i16 33
define i64 @want_udiv16_127_urem_33(i64 %a) {
  %dD = load volatile i16, ptr @div_udiv16_127_urem_33_D
  %dE = load volatile i16, ptr @div_udiv16_127_urem_33_E
  %x = trunc i64 %a to i16
  %y = and i16 %x, 255
  %t = udiv i16 %y, 3
  %q = udiv i16 %t, %dD
  %r = urem i16 %q, %dE
  %q64 = zext i16 %q to i64
  %r64 = zext i16 %r to i64
  %h = shl i64 %q64, 16
  %ret = or i64 %h, %r64
  ret i64 %ret
}
declare i64 @udiv16_30000(i64)
@seen_udiv16_30000 = private global i1 false
@name_udiv16_30000 = private constant [13 x i8] c"udiv16_30000\00"
@div_udiv16_30000_D = private global i16 30000
define i64 @want_udiv16_30000(i64 %a) {
  %dD = load volatile i16, ptr @div_udiv16_30000_D
  %x = trunc i64 %a to i16
  %s = lshr i16 %x, 2
  %y = add i16 %s, 10000
  %q = udiv i16 %y, %dD
  %ret = zext i16 %q to i64
  ret i64 %ret
}
declare i64 @udiv16_65535(i64)
@seen_udiv16_65535 = private global i1 false
@name_udiv16_65535 = private constant [13 x i8] c"udiv16_65535\00"
@div_udiv16_65535_D = private global i16 -1
define i64 @want_udiv16_65535(i64 %a) {
  %dD = load volatile i16, ptr @div_udiv16_65535_D
  %x = trunc i64 %a to i16
  %s = lshr i16 %x, 1
  %y = add i16 %s, 20000
  %q = udiv i16 %y, %dD
  %ret = zext i16 %q to i64
  ret i64 %ret
}
declare i64 @urem16_65535(i64)
@seen_urem16_65535 = private global i1 false
@name_urem16_65535 = private constant [13 x i8] c"urem16_65535\00"
@div_urem16_65535_D = private global i16 -1
define i64 @want_urem16_65535(i64 %a) {
  %dD = load volatile i16, ptr @div_urem16_65535_D
  %x = trunc i64 %a to i16
  %s = lshr i16 %x, 1
  %y = add i16 %s, 20000
  %q = urem i16 %y, %dD
  %ret = zext i16 %q to i64
  ret i64 %ret
}
declare i64 @udiv16_59479(i64)
@seen_udiv16_59479 = private global i1 false
@name_udiv16_59479 = private constant [13 x i8] c"udiv16_59479\00"
@div_udiv16_59479_D = private global i16 -6057
define i64 @want_udiv16_59479(i64 %a) {
  %dD = load volatile i16, ptr @div_udiv16_59479_D
  %x = trunc i64 %a to i16
  %s = lshr i16 %x, 1
  %y = add i16 %s, 20000
  %q = udiv i16 %y, %dD
  %ret = zext i16 %q to i64
  ret i64 %ret
}
declare i64 @urem16_32769(i64)
@seen_urem16_32769 = private global i1 false
@name_urem16_32769 = private constant [13 x i8] c"urem16_32769\00"
@div_urem16_32769_D = private global i16 -32767
define i64 @want_urem16_32769(i64 %a) {
  %dD = load volatile i16, ptr @div_urem16_32769_D
  %x = trunc i64 %a to i16
  %s = lshr i16 %x, 1
  %y = add i16 %s, 1
  %q = urem i16 %y, %dD
  %ret = zext i16 %q to i64
  ret i64 %ret
}
declare i64 @udiv16_46410(i64)
@seen_udiv16_46410 = private global i1 false
@name_udiv16_46410 = private constant [13 x i8] c"udiv16_46410\00"
@div_udiv16_46410_D = private global i16 -19126
define i64 @want_udiv16_46410(i64 %a) {
  %dD = load volatile i16, ptr @div_udiv16_46410_D
  %x = trunc i64 %a to i16
  %s = lshr i16 %x, 1
  %y = add i16 %s, 13000
  %q = udiv i16 %y, %dD
  %ret = zext i16 %q to i64
  ret i64 %ret
}
declare i64 @urem16_46410(i64)
@seen_urem16_46410 = private global i1 false
@name_urem16_46410 = private constant [13 x i8] c"urem16_46410\00"
@div_urem16_46410_D = private global i16 -19126
define i64 @want_urem16_46410(i64 %a) {
  %dD = load volatile i16, ptr @div_urem16_46410_D
  %x = trunc i64 %a to i16
  %s = lshr i16 %x, 1
  %y = add i16 %s, 13000
  %q = urem i16 %y, %dD
  %ret = zext i16 %q to i64
  ret i64 %ret
}
declare i64 @udiv32_max(i64)
@seen_udiv32_max = private global i1 false
@name_udiv32_max = private constant [11 x i8] c"udiv32_max\00"
@div_udiv32_max_D = private global i32 -1
define i64 @want_udiv32_max(i64 %a) {
  %dD = load volatile i32, ptr @div_udiv32_max_D
  %x = trunc i64 %a to i32
  %s = lshr i32 %x, 1
  %y = add i32 %s, 2000000000
  %q = udiv i32 %y, %dD
  %ret = zext i32 %q to i64
  ret i64 %ret
}
declare i64 @urem32_max(i64)
@seen_urem32_max = private global i1 false
@name_urem32_max = private constant [11 x i8] c"urem32_max\00"
@div_urem32_max_D = private global i32 -1
define i64 @want_urem32_max(i64 %a) {
  %dD = load volatile i32, ptr @div_urem32_max_D
  %x = trunc i64 %a to i32
  %s = lshr i32 %x, 1
  %y = add i32 %s, 2000000000
  %q = urem i32 %y, %dD
  %ret = zext i32 %q to i64
  ret i64 %ret
}
declare i64 @udiv64(i64)
@seen_udiv64 = private global i1 false
@name_udiv64 = private constant [7 x i8] c"udiv64\00"
@div_udiv64_D = private global i64 67280421310721
define i64 @want_udiv64(i64 %a) {
  %dD = load volatile i64, ptr @div_udiv64_D
  %s = lshr i64 %a, 19
  %y = add i64 %s, 20000000000000
  %ret = udiv i64 %y, %dD
  ret i64 %ret
}
declare i64 @urem64(i64)
@seen_urem64 = private global i1 false
@name_urem64 = private constant [7 x i8] c"urem64\00"
@div_urem64_D = private global i64 67280421310721
define i64 @want_urem64(i64 %a) {
  %dD = load volatile i64, ptr @div_urem64_D
  %s = lshr i64 %a, 19
  %y = add i64 %s, 20000000000000
  %ret = urem i64 %y, %dD
  ret i64 %ret
}

define void @compare(ptr %failures, ptr %flag, ptr %name, i64 %ours, i64 %want) {
  %same = icmp eq i64 %ours, %want
  br i1 %same, label %done, label %fail
fail:
  %f = load i32, ptr %failures
  %g = add i32 %f, 1
  store i32 %g, ptr %failures
  %seen = load i1, ptr %flag
  br i1 %seen, label %done, label %print
print:
  store i1 true, ptr %flag
  call i32 @puts(ptr %name)
  br label %done
done:
  ret void
}

define i32 @main() {
entry:
  %failures = alloca i32
  store i32 0, ptr %failures
  br label %loop
loop:
  %i = phi i64 [ 0, %entry ], [ %next, %loop ]
  %mixed = mul i64 %i, -7046029254386353131
  %high = shl i64 %i, 48
  %a = xor i64 %mixed, %high
  %o0i = call i64 @udiv8_100(i64 %i)
  %w0i = call i64 @want_udiv8_100(i64 %i)
  call void @compare(ptr %failures, ptr @seen_udiv8_100, ptr @name_udiv8_100, i64 %o0i, i64 %w0i)
  %o0a = call i64 @udiv8_100(i64 %a)
  %w0a = call i64 @want_udiv8_100(i64 %a)
  call void @compare(ptr %failures, ptr @seen_udiv8_100, ptr @name_udiv8_100, i64 %o0a, i64 %w0a)
  %o1i = call i64 @urem8_127(i64 %i)
  %w1i = call i64 @want_urem8_127(i64 %i)
  call void @compare(ptr %failures, ptr @seen_urem8_127, ptr @name_urem8_127, i64 %o1i, i64 %w1i)
  %o1a = call i64 @urem8_127(i64 %a)
  %w1a = call i64 @want_urem8_127(i64 %a)
  call void @compare(ptr %failures, ptr @seen_urem8_127, ptr @name_urem8_127, i64 %o1a, i64 %w1a)
  %o2i = call i64 @udiv16_127_urem_33(i64 %i)
  %w2i = call i64 @want_udiv16_127_urem_33(i64 %i)
  call void @compare(ptr %failures, ptr @seen_udiv16_127_urem_33, ptr @name_udiv16_127_urem_33, i64 %o2i, i64 %w2i)
  %o2a = call i64 @udiv16_127_urem_33(i64 %a)
  %w2a = call i64 @want_udiv16_127_urem_33(i64 %a)
  call void @compare(ptr %failures, ptr @seen_udiv16_127_urem_33, ptr @name_udiv16_127_urem_33, i64 %o2a, i64 %w2a)
  %o3i = call i64 @udiv16_30000(i64 %i)
  %w3i = call i64 @want_udiv16_30000(i64 %i)
  call void @compare(ptr %failures, ptr @seen_udiv16_30000, ptr @name_udiv16_30000, i64 %o3i, i64 %w3i)
  %o3a = call i64 @udiv16_30000(i64 %a)
  %w3a = call i64 @want_udiv16_30000(i64 %a)
  call void @compare(ptr %failures, ptr @seen_udiv16_30000, ptr @name_udiv16_30000, i64 %o3a, i64 %w3a)
  %o4i = call i64 @udiv16_65535(i64 %i)
  %w4i = call i64 @want_udiv16_65535(i64 %i)
  call void @compare(ptr %failures, ptr @seen_udiv16_65535, ptr @name_udiv16_65535, i64 %o4i, i64 %w4i)
  %o4a = call i64 @udiv16_65535(i64 %a)
  %w4a = call i64 @want_udiv16_65535(i64 %a)
  call void @compare(ptr %failures, ptr @seen_udiv16_65535, ptr @name_udiv16_65535, i64 %o4a, i64 %w4a)
  %o5i = call i64 @urem16_65535(i64 %i)
  %w5i = call i64 @want_urem16_65535(i64 %i)
  call void @compare(ptr %failures, ptr @seen_urem16_65535, ptr @name_urem16_65535, i64 %o5i, i64 %w5i)
  %o5a = call i64 @urem16_65535(i64 %a)
  %w5a = call i64 @want_urem16_65535(i64 %a)
  call void @compare(ptr %failures, ptr @seen_urem16_65535, ptr @name_urem16_65535, i64 %o5a, i64 %w5a)
  %o6i = call i64 @udiv16_59479(i64 %i)
  %w6i = call i64 @want_udiv16_59479(i64 %i)
  call void @compare(ptr %failures, ptr @seen_udiv16_59479, ptr @name_udiv16_59479, i64 %o6i, i64 %w6i)
  %o6a = call i64 @udiv16_59479(i64 %a)
  %w6a = call i64 @want_udiv16_59479(i64 %a)
  call void @compare(ptr %failures, ptr @seen_udiv16_59479, ptr @name_udiv16_59479, i64 %o6a, i64 %w6a)
  %o7i = call i64 @urem16_32769(i64 %i)
  %w7i = call i64 @want_urem16_32769(i64 %i)
  call void @compare(ptr %failures, ptr @seen_urem16_32769, ptr @name_urem16_32769, i64 %o7i, i64 %w7i)
  %o7a = call i64 @urem16_32769(i64 %a)
  %w7a = call i64 @want_urem16_32769(i64 %a)
  call void @compare(ptr %failures, ptr @seen_urem16_32769, ptr @name_urem16_32769, i64 %o7a, i64 %w7a)
  %o8i = call i64 @udiv16_46410(i64 %i)
  %w8i = call i64 @want_udiv16_46410(i64 %i)
  call void @compare(ptr %failures, ptr @seen_udiv16_46410, ptr @name_udiv16_46410, i64 %o8i, i64 %w8i)
  %o8a = call i64 @udiv16_46410(i64 %a)
  %w8a = call i64 @want_udiv16_46410(i64 %a)
  call void @compare(ptr %failures, ptr @seen_udiv16_46410, ptr @name_udiv16_46410, i64 %o8a, i64 %w8a)
  %o9i = call i64 @urem16_46410(i64 %i)
  %w9i = call i64 @want_urem16_46410(i64 %i)
  call void @compare(ptr %failures, ptr @seen_urem16_46410, ptr @name_urem16_46410, i64 %o9i, i64 %w9i)
  %o9a = call i64 @urem16_46410(i64 %a)
  %w9a = call i64 @want_urem16_46410(i64 %a)
  call void @compare(ptr %failures, ptr @seen_urem16_46410, ptr @name_urem16_46410, i64 %o9a, i64 %w9a)
  %o10i = call i64 @udiv32_max(i64 %i)
  %w10i = call i64 @want_udiv32_max(i64 %i)
  call void @compare(ptr %failures, ptr @seen_udiv32_max, ptr @name_udiv32_max, i64 %o10i, i64 %w10i)
  %o10a = call i64 @udiv32_max(i64 %a)
  %w10a = call i64 @want_udiv32_max(i64 %a)
  call void @compare(ptr %failures, ptr @seen_udiv32_max, ptr @name_udiv32_max, i64 %o10a, i64 %w10a)
  %o11i = call i64 @urem32_max(i64 %i)
  %w11i = call i64 @want_urem32_max(i64 %i)
  call void @compare(ptr %failures, ptr @seen_urem32_max, ptr @name_urem32_max, i64 %o11i, i64 %w11i)
  %o11a = call i64 @urem32_max(i64 %a)
  %w11a = call i64 @want_urem32_max(i64 %a)
  call void @compare(ptr %failures, ptr @seen_urem32_max, ptr @name_urem32_max, i64 %o11a, i64 %w11a)
  %o12i = call i64 @udiv64(i64 %i)
  %w12i = call i64 @want_udiv64(i64 %i)
  call void @compare(ptr %failures, ptr @seen_udiv64, ptr @name_udiv64, i64 %o12i, i64 %w12i)
  %o12a = call i64 @udiv64(i64 %a)
  %w12a = call i64 @want_udiv64(i64 %a)
  call void @compare(ptr %failures, ptr @seen_udiv64, ptr @name_udiv64, i64 %o12a, i64 %w12a)
  %o13i = call i64 @urem64(i64 %i)
  %w13i = call i64 @want_urem64(i64 %i)
  call void @compare(ptr %failures, ptr @seen_urem64, ptr @name_urem64, i64 %o13i, i64 %w13i)
  %o13a = call i64 @urem64(i64 %a)
  %w13a = call i64 @want_urem64(i64 %a)
  call void @compare(ptr %failures, ptr @seen_urem64, ptr @name_urem64, i64 %o13a, i64 %w13a)
  %next = add i64 %i, 1
  %end = icmp eq i64 %next, 65536
  br i1 %end, label %out, label %loop
out:
  %n = load i32, ptr %failures
  %many = icmp ugt i32 %n, 255
  %rc = select i1 %many, i32 255, i32 %n
  ret i32 %rc
}
