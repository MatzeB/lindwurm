target datalayout = "e-m:e-p270:32:32-p271:32:32-p272:64:64-i8:8:32-i16:16:32-i64:64-i128:128-n32:64-S128-Fn32"
target triple = "aarch64-unknown-linux-gnu"

; Results for which X0 through X7 do not suffice return in memory: the
; caller passes the address of a slot in X8, the callee stores there.

define [9 x i64] @nine(i64 %a) noinline {
  %r0 = insertvalue [9 x i64] poison, i64 %a, 0
  %b = add i64 %a, 1
  %r1 = insertvalue [9 x i64] %r0, i64 %b, 1
  %c = mul i64 %a, 3
  %r2 = insertvalue [9 x i64] %r1, i64 %c, 2
  %r3 = insertvalue [9 x i64] %r2, i64 4, 3
  %r4 = insertvalue [9 x i64] %r3, i64 5, 4
  %r5 = insertvalue [9 x i64] %r4, i64 6, 5
  %r6 = insertvalue [9 x i64] %r5, i64 7, 6
  %r7 = insertvalue [9 x i64] %r6, i64 8, 7
  %d = xor i64 %a, -1
  %r8 = insertvalue [9 x i64] %r7, i64 %d, 8
  ret [9 x i64] %r8
}

define { i128, i128, i128, i128, i128 } @wide(i128 %x) noinline {
  %y = shl i128 %x, 64
  %r0 = insertvalue { i128, i128, i128, i128, i128 } poison, i128 %x, 0
  %r1 = insertvalue { i128, i128, i128, i128, i128 } %r0, i128 %y, 1
  %z = add i128 %x, %y
  %r2 = insertvalue { i128, i128, i128, i128, i128 } %r1, i128 %z, 2
  %r3 = insertvalue { i128, i128, i128, i128, i128 } %r2, i128 -1, 3
  %r4 = insertvalue { i128, i128, i128, i128, i128 } %r3, i128 12345, 4
  ret { i128, i128, i128, i128, i128 } %r4
}

; Narrow members at their offsets, and all eight argument registers used.
define { i8, i16, i32, i64, i8, i64, i32, i16, i8, ptr } @mixed(i64 %a, i64 %b, i64 %c, i64 %d, i64 %e, i64 %f, i64 %g, i64 %h, ptr %p) noinline {
  %a8 = trunc i64 %a to i8
  %b16 = trunc i64 %b to i16
  %c32 = trunc i64 %c to i32
  %e8 = trunc i64 %e to i8
  %g32 = trunc i64 %g to i32
  %h16 = trunc i64 %h to i16
  %s = add i64 %d, %f
  %s8 = trunc i64 %s to i8
  %r0 = insertvalue { i8, i16, i32, i64, i8, i64, i32, i16, i8, ptr } poison, i8 %a8, 0
  %r1 = insertvalue { i8, i16, i32, i64, i8, i64, i32, i16, i8, ptr } %r0, i16 %b16, 1
  %r2 = insertvalue { i8, i16, i32, i64, i8, i64, i32, i16, i8, ptr } %r1, i32 %c32, 2
  %r3 = insertvalue { i8, i16, i32, i64, i8, i64, i32, i16, i8, ptr } %r2, i64 %d, 3
  %r4 = insertvalue { i8, i16, i32, i64, i8, i64, i32, i16, i8, ptr } %r3, i8 %e8, 4
  %r5 = insertvalue { i8, i16, i32, i64, i8, i64, i32, i16, i8, ptr } %r4, i64 %f, 5
  %r6 = insertvalue { i8, i16, i32, i64, i8, i64, i32, i16, i8, ptr } %r5, i32 %g32, 6
  %r7 = insertvalue { i8, i16, i32, i64, i8, i64, i32, i16, i8, ptr } %r6, i16 %h16, 7
  %r8 = insertvalue { i8, i16, i32, i64, i8, i64, i32, i16, i8, ptr } %r7, i8 %s8, 8
  %r9 = insertvalue { i8, i16, i32, i64, i8, i64, i32, i16, i8, ptr } %r8, ptr %p, 9
  ret { i8, i16, i32, i64, i8, i64, i32, i16, i8, ptr } %r9
}

; Two returns, so two stores to the same pointer.
define [9 x i64] @choose(i1 %c, i64 %a) noinline {
  br i1 %c, label %yes, label %no
yes:
  %n = call [9 x i64] @nine(i64 %a)
  ret [9 x i64] %n
no:
  %m = insertvalue [9 x i64] zeroinitializer, i64 %a, 8
  ret [9 x i64] %m
}

define i64 @sum_nine(ptr %f, i64 %a) noinline {
  %r = call [9 x i64] %f(i64 %a)
  %x0 = extractvalue [9 x i64] %r, 0
  %x1 = extractvalue [9 x i64] %r, 1
  %x2 = extractvalue [9 x i64] %r, 2
  %x8 = extractvalue [9 x i64] %r, 8
  %s1 = add i64 %x0, %x1
  %s2 = add i64 %s1, %x2
  %s3 = add i64 %s2, %x8
  ret i64 %s3
}

define i128 @sum_wide(i128 %x) noinline {
  %r = call { i128, i128, i128, i128, i128 } @wide(i128 %x)
  %a = extractvalue { i128, i128, i128, i128, i128 } %r, 1
  %b = extractvalue { i128, i128, i128, i128, i128 } %r, 2
  %c = extractvalue { i128, i128, i128, i128, i128 } %r, 4
  %s = add i128 %a, %b
  %t = xor i128 %s, %c
  ret i128 %t
}

define i64 @sum_mixed(ptr %p) noinline {
  %r = call { i8, i16, i32, i64, i8, i64, i32, i16, i8, ptr } @mixed(i64 -1, i64 -2, i64 -3, i64 40, i64 -5, i64 60, i64 -7, i64 -8, ptr %p)
  %a = extractvalue { i8, i16, i32, i64, i8, i64, i32, i16, i8, ptr } %r, 0
  %b = extractvalue { i8, i16, i32, i64, i8, i64, i32, i16, i8, ptr } %r, 1
  %c = extractvalue { i8, i16, i32, i64, i8, i64, i32, i16, i8, ptr } %r, 2
  %e = extractvalue { i8, i16, i32, i64, i8, i64, i32, i16, i8, ptr } %r, 4
  %g = extractvalue { i8, i16, i32, i64, i8, i64, i32, i16, i8, ptr } %r, 6
  %h = extractvalue { i8, i16, i32, i64, i8, i64, i32, i16, i8, ptr } %r, 7
  %s = extractvalue { i8, i16, i32, i64, i8, i64, i32, i16, i8, ptr } %r, 8
  %q = extractvalue { i8, i16, i32, i64, i8, i64, i32, i16, i8, ptr } %r, 9
  %a64 = sext i8 %a to i64
  %b64 = sext i16 %b to i64
  %c64 = sext i32 %c to i64
  %e64 = zext i8 %e to i64
  %g64 = sext i32 %g to i64
  %h64 = zext i16 %h to i64
  %s64 = zext i8 %s to i64
  %t1 = add i64 %a64, %b64
  %t2 = add i64 %t1, %c64
  %t3 = add i64 %t2, %e64
  %t4 = add i64 %t3, %g64
  %t5 = add i64 %t4, %h64
  %t6 = add i64 %t5, %s64
  %same = icmp eq ptr %q, %p
  %bonus = select i1 %same, i64 1000, i64 0
  %t7 = add i64 %t6, %bonus
  ret i64 %t7
}
