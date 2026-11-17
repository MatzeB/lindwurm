target triple = "x86_64-unknown-linux-gnu"
target datalayout = "e-m:e-i64:64-f80:128-n8:16:32:64-S128"

; Each multiplication of multiply_sum.ll against `mul` by a factor the
; compiler cannot see: a load from a writable global.
@values = global [8 x i64] [i64 0, i64 1, i64 -1, i64 9223372036854775807, i64 -9223372036854775808, i64 2251799813685247, i64 -4294967296, i64 1311768467463790320]
@factors = global [12 x i64] [i64 7, i64 11, i64 13, i64 19, i64 21, i64 37, i64 41, i64 73, i64 25, i64 17, i64 23, i64 19]
@name = private constant [16 x i8] c"multiply by sum\00"

declare i64 @mul7(i64)
declare i64 @mul11(i64)
declare i32 @mul13(i32)
declare i64 @mul19(i64)
declare i32 @mul21(i32)
declare i64 @mul37(i64)
declare i64 @mul41(i64)
declare i16 @mul73(i16)
declare i64 @mul25(i64)
declare i64 @mul17(i64)
declare i64 @mul23(i64)
declare i64 @carry19(i64, i64)
declare i32 @puts(ptr)

; What function `index` returns for `x`, widened to i64 (the narrow ones
; zero-extended).
define internal i64 @call(i64 %index, i64 %x) {
entry:
  %x32 = trunc i64 %x to i32
  %x16 = trunc i64 %x to i16
  switch i64 %index, label %f11 [
    i64 0, label %f0
    i64 1, label %f1
    i64 2, label %f2
    i64 3, label %f3
    i64 4, label %f4
    i64 5, label %f5
    i64 6, label %f6
    i64 7, label %f7
    i64 8, label %f8
    i64 9, label %f9
    i64 10, label %f10
  ]
f0:
  %r0 = call i64 @mul7(i64 %x)
  ret i64 %r0
f1:
  %r1 = call i64 @mul11(i64 %x)
  ret i64 %r1
f2:
  %n2 = call i32 @mul13(i32 %x32)
  %r2 = zext i32 %n2 to i64
  ret i64 %r2
f3:
  %r3 = call i64 @mul19(i64 %x)
  ret i64 %r3
f4:
  %n4 = call i32 @mul21(i32 %x32)
  %r4 = zext i32 %n4 to i64
  ret i64 %r4
f5:
  %r5 = call i64 @mul37(i64 %x)
  ret i64 %r5
f6:
  %r6 = call i64 @mul41(i64 %x)
  ret i64 %r6
f7:
  %n7 = call i16 @mul73(i16 %x16)
  %r7 = zext i16 %n7 to i64
  ret i64 %r7
f8:
  %r8 = call i64 @mul25(i64 %x)
  ret i64 %r8
f9:
  %r9 = call i64 @mul17(i64 %x)
  ret i64 %r9
f10:
  %r10 = call i64 @mul23(i64 %x)
  ret i64 %r10
f11:
  ; carry19(x, x): x + (x >> 51) * 19.
  %r11 = call i64 @carry19(i64 %x, i64 %x)
  ret i64 %r11
}

; The expected value: `mul` by the factor loaded, cut to the function's
; width.
define internal i64 @expected(i64 %index, i64 %x) {
entry:
  %slot = getelementptr [12 x i64], ptr @factors, i64 0, i64 %index
  %factor = load i64, ptr %slot
  %is_carry = icmp eq i64 %index, 11
  %carry = lshr i64 %x, 51
  %operand = select i1 %is_carry, i64 %carry, i64 %x
  %product = mul i64 %operand, %factor
  %plus = add i64 %product, %x
  %full = select i1 %is_carry, i64 %plus, i64 %product
  %narrow32 = and i64 %full, 4294967295
  %narrow16 = and i64 %full, 65535
  %is32 = icmp eq i64 %index, 2
  %is32b = icmp eq i64 %index, 4
  %either32 = or i1 %is32, %is32b
  %is16 = icmp eq i64 %index, 7
  %a = select i1 %either32, i64 %narrow32, i64 %full
  %b = select i1 %is16, i64 %narrow16, i64 %a
  ret i64 %b
}

define i32 @main() {
entry:
  br label %outer
outer:
  %index = phi i64 [0, %entry], [%next_index, %outer_next]
  %failures = phi i32 [0, %entry], [%failures_out, %outer_next]
  br label %inner
inner:
  %i = phi i64 [0, %outer], [%next_i, %inner]
  %f = phi i32 [%failures, %outer], [%f_next, %inner]
  %slot = getelementptr [8 x i64], ptr @values, i64 0, i64 %i
  %x = load i64, ptr %slot
  %got = call i64 @call(i64 %index, i64 %x)
  %want = call i64 @expected(i64 %index, i64 %x)
  %bad = icmp ne i64 %got, %want
  %bad32 = zext i1 %bad to i32
  %f_next = add i32 %f, %bad32
  %next_i = add i64 %i, 1
  %done_i = icmp eq i64 %next_i, 8
  br i1 %done_i, label %outer_next, label %inner
outer_next:
  %failures_out = phi i32 [%f_next, %inner]
  %next_index = add i64 %index, 1
  %done = icmp eq i64 %next_index, 12
  br i1 %done, label %report, label %outer
report:
  %any = icmp ne i32 %failures_out, 0
  br i1 %any, label %fail, label %pass
fail:
  call i32 @puts(ptr @name)
  ret i32 %failures_out
pass:
  ret i32 0
}
