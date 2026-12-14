target datalayout = "e-m:e-p270:32:32-p271:32:32-p272:64:64-i64:64-i128:128-f80:128-n8:16:32:64-S128"
target triple = "x86_64-unknown-linux-gnu"


@n0 = private unnamed_addr constant [13 x i8] c"class mask 0\00"
@n1 = private unnamed_addr constant [13 x i8] c"class mask 1\00"
@n2 = private unnamed_addr constant [13 x i8] c"class mask 2\00"
@n4 = private unnamed_addr constant [13 x i8] c"class mask 4\00"
@n8 = private unnamed_addr constant [13 x i8] c"class mask 8\00"
@n16 = private unnamed_addr constant [14 x i8] c"class mask 16\00"
@n32 = private unnamed_addr constant [14 x i8] c"class mask 32\00"
@n64 = private unnamed_addr constant [14 x i8] c"class mask 64\00"
@n128 = private unnamed_addr constant [15 x i8] c"class mask 128\00"
@n256 = private unnamed_addr constant [15 x i8] c"class mask 256\00"
@n512 = private unnamed_addr constant [15 x i8] c"class mask 512\00"
@n3 = private unnamed_addr constant [13 x i8] c"class mask 3\00"
@n516 = private unnamed_addr constant [15 x i8] c"class mask 516\00"
@n264 = private unnamed_addr constant [15 x i8] c"class mask 264\00"
@n144 = private unnamed_addr constant [15 x i8] c"class mask 144\00"
@n96 = private unnamed_addr constant [14 x i8] c"class mask 96\00"
@n504 = private unnamed_addr constant [15 x i8] c"class mask 504\00"
@n60 = private unnamed_addr constant [14 x i8] c"class mask 60\00"
@n960 = private unnamed_addr constant [15 x i8] c"class mask 960\00"
@n1023 = private unnamed_addr constant [16 x i8] c"class mask 1023\00"
@n1020 = private unnamed_addr constant [16 x i8] c"class mask 1020\00"
@n515 = private unnamed_addr constant [15 x i8] c"class mask 515\00"
@n771 = private unnamed_addr constant [15 x i8] c"class mask 771\00"
@n240 = private unnamed_addr constant [15 x i8] c"class mask 240\00"
@n336 = private unnamed_addr constant [15 x i8] c"class mask 336\00"
@n911 = private unnamed_addr constant [15 x i8] c"class mask 911\00"
@t_table = private constant [26 x ptr] [ptr @t_f80_0, ptr @t_f80_1, ptr @t_f80_2, ptr @t_f80_4, ptr @t_f80_8, ptr @t_f80_16, ptr @t_f80_32, ptr @t_f80_64, ptr @t_f80_128, ptr @t_f80_256, ptr @t_f80_512, ptr @t_f80_3, ptr @t_f80_516, ptr @t_f80_264, ptr @t_f80_144, ptr @t_f80_96, ptr @t_f80_504, ptr @t_f80_60, ptr @t_f80_960, ptr @t_f80_1023, ptr @t_f80_1020, ptr @t_f80_515, ptr @t_f80_771, ptr @t_f80_240, ptr @t_f80_336, ptr @t_f80_911]
@o_table = private constant [26 x ptr] [ptr @o_f80_0, ptr @o_f80_1, ptr @o_f80_2, ptr @o_f80_4, ptr @o_f80_8, ptr @o_f80_16, ptr @o_f80_32, ptr @o_f80_64, ptr @o_f80_128, ptr @o_f80_256, ptr @o_f80_512, ptr @o_f80_3, ptr @o_f80_516, ptr @o_f80_264, ptr @o_f80_144, ptr @o_f80_96, ptr @o_f80_504, ptr @o_f80_60, ptr @o_f80_960, ptr @o_f80_1023, ptr @o_f80_1020, ptr @o_f80_515, ptr @o_f80_771, ptr @o_f80_240, ptr @o_f80_336, ptr @o_f80_911]
@names = private constant [26 x ptr] [ptr @n0, ptr @n1, ptr @n2, ptr @n4, ptr @n8, ptr @n16, ptr @n32, ptr @n64, ptr @n128, ptr @n256, ptr @n512, ptr @n3, ptr @n516, ptr @n264, ptr @n144, ptr @n96, ptr @n504, ptr @n60, ptr @n960, ptr @n1023, ptr @n1020, ptr @n515, ptr @n771, ptr @n240, ptr @n336, ptr @n911]
@exponents = private constant [80 x i16] [i16 0, i16 0, i16 0, i16 0, i16 1, i16 1, i16 1, i16 1, i16 1, i16 1, i16 1, i16 1, i16 1, i16 16383, i16 16383, i16 16383, i16 16383, i16 16383, i16 16383, i16 16383, i16 16383, i16 16383, i16 32766, i16 32766, i16 32766, i16 32766, i16 32766, i16 32766, i16 32766, i16 32766, i16 32766, i16 32767, i16 32767, i16 32767, i16 32767, i16 32767, i16 32767, i16 32767, i16 32767, i16 32767, i16 -32768, i16 -32768, i16 -32768, i16 -32768, i16 -32767, i16 -32767, i16 -32767, i16 -32767, i16 -32767, i16 -32767, i16 -32767, i16 -32767, i16 -32767, i16 -16385, i16 -16385, i16 -16385, i16 -16385, i16 -16385, i16 -16385, i16 -16385, i16 -16385, i16 -16385, i16 -2, i16 -2, i16 -2, i16 -2, i16 -2, i16 -2, i16 -2, i16 -2, i16 -2, i16 -1, i16 -1, i16 -1, i16 -1, i16 -1, i16 -1, i16 -1, i16 -1, i16 -1]
@significands = private constant [80 x i64] [i64 0, i64 1, i64 4611686018427387904, i64 9223372036854775807, i64 0, i64 1, i64 4611686018427387904, i64 9223372036854775807, i64 -9223372036854775808, i64 -9223372036854775807, i64 -4611686018427387905, i64 -4611686018427387904, i64 -1, i64 0, i64 1, i64 4611686018427387904, i64 9223372036854775807, i64 -9223372036854775808, i64 -9223372036854775807, i64 -4611686018427387905, i64 -4611686018427387904, i64 -1, i64 0, i64 1, i64 4611686018427387904, i64 9223372036854775807, i64 -9223372036854775808, i64 -9223372036854775807, i64 -4611686018427387905, i64 -4611686018427387904, i64 -1, i64 0, i64 1, i64 4611686018427387904, i64 9223372036854775807, i64 -9223372036854775808, i64 -9223372036854775807, i64 -4611686018427387905, i64 -4611686018427387904, i64 -1, i64 0, i64 1, i64 4611686018427387904, i64 9223372036854775807, i64 0, i64 1, i64 4611686018427387904, i64 9223372036854775807, i64 -9223372036854775808, i64 -9223372036854775807, i64 -4611686018427387905, i64 -4611686018427387904, i64 -1, i64 0, i64 1, i64 4611686018427387904, i64 9223372036854775807, i64 -9223372036854775808, i64 -9223372036854775807, i64 -4611686018427387905, i64 -4611686018427387904, i64 -1, i64 0, i64 1, i64 4611686018427387904, i64 9223372036854775807, i64 -9223372036854775808, i64 -9223372036854775807, i64 -4611686018427387905, i64 -4611686018427387904, i64 -1, i64 0, i64 1, i64 4611686018427387904, i64 9223372036854775807, i64 -9223372036854775808, i64 -9223372036854775807, i64 -4611686018427387905, i64 -4611686018427387904, i64 -1]
@pseudo = private unnamed_addr constant [16 x i8] c"pseudo-denormal\00"

declare i32 @puts(ptr)
declare zeroext i1 @t_f80_0(x86_fp80)
declare zeroext i1 @t_f80_1(x86_fp80)
declare zeroext i1 @t_f80_2(x86_fp80)
declare zeroext i1 @t_f80_4(x86_fp80)
declare zeroext i1 @t_f80_8(x86_fp80)
declare zeroext i1 @t_f80_16(x86_fp80)
declare zeroext i1 @t_f80_32(x86_fp80)
declare zeroext i1 @t_f80_64(x86_fp80)
declare zeroext i1 @t_f80_128(x86_fp80)
declare zeroext i1 @t_f80_256(x86_fp80)
declare zeroext i1 @t_f80_512(x86_fp80)
declare zeroext i1 @t_f80_3(x86_fp80)
declare zeroext i1 @t_f80_516(x86_fp80)
declare zeroext i1 @t_f80_264(x86_fp80)
declare zeroext i1 @t_f80_144(x86_fp80)
declare zeroext i1 @t_f80_96(x86_fp80)
declare zeroext i1 @t_f80_504(x86_fp80)
declare zeroext i1 @t_f80_60(x86_fp80)
declare zeroext i1 @t_f80_960(x86_fp80)
declare zeroext i1 @t_f80_1023(x86_fp80)
declare zeroext i1 @t_f80_1020(x86_fp80)
declare zeroext i1 @t_f80_515(x86_fp80)
declare zeroext i1 @t_f80_771(x86_fp80)
declare zeroext i1 @t_f80_240(x86_fp80)
declare zeroext i1 @t_f80_336(x86_fp80)
declare zeroext i1 @t_f80_911(x86_fp80)
declare zeroext i1 @o_f80_0(x86_fp80)
declare zeroext i1 @o_f80_1(x86_fp80)
declare zeroext i1 @o_f80_2(x86_fp80)
declare zeroext i1 @o_f80_4(x86_fp80)
declare zeroext i1 @o_f80_8(x86_fp80)
declare zeroext i1 @o_f80_16(x86_fp80)
declare zeroext i1 @o_f80_32(x86_fp80)
declare zeroext i1 @o_f80_64(x86_fp80)
declare zeroext i1 @o_f80_128(x86_fp80)
declare zeroext i1 @o_f80_256(x86_fp80)
declare zeroext i1 @o_f80_512(x86_fp80)
declare zeroext i1 @o_f80_3(x86_fp80)
declare zeroext i1 @o_f80_516(x86_fp80)
declare zeroext i1 @o_f80_264(x86_fp80)
declare zeroext i1 @o_f80_144(x86_fp80)
declare zeroext i1 @o_f80_96(x86_fp80)
declare zeroext i1 @o_f80_504(x86_fp80)
declare zeroext i1 @o_f80_60(x86_fp80)
declare zeroext i1 @o_f80_960(x86_fp80)
declare zeroext i1 @o_f80_1023(x86_fp80)
declare zeroext i1 @o_f80_1020(x86_fp80)
declare zeroext i1 @o_f80_515(x86_fp80)
declare zeroext i1 @o_f80_771(x86_fp80)
declare zeroext i1 @o_f80_240(x86_fp80)
declare zeroext i1 @o_f80_336(x86_fp80)
declare zeroext i1 @o_f80_911(x86_fp80)

define internal i32 @check(i1 %bad, ptr %message) {
  br i1 %bad, label %fail, label %pass
fail:
  call i32 @puts(ptr %message)
  ret i32 1
pass:
  ret i32 0
}

; A subnormal with the integer bit set, on which llc's answer depends on the
; classes asked for together: a subnormal and nothing else.
define internal i32 @pseudo_denormal() {
  %slot = alloca [16 x i8], align 16
  %slot.e = getelementptr i8, ptr %slot, i64 8
  store i64 -9223372036854775807, ptr %slot
  store i16 0, ptr %slot.e
  %x = load volatile x86_fp80, ptr %slot
  %subnormal = call zeroext i1 @t_f80_144(x86_fp80 %x)
  %nan = call zeroext i1 @t_f80_3(x86_fp80 %x)
  %normal = call zeroext i1 @t_f80_264(x86_fp80 %x)
  %zero = call zeroext i1 @t_f80_96(x86_fp80 %x)
  %finite = call zeroext i1 @t_f80_504(x86_fp80 %x)
  %all = and i1 %subnormal, %finite
  %missing = xor i1 %all, true
  %other = or i1 %nan, %normal
  %others = or i1 %other, %zero
  %bad = or i1 %missing, %others
  %r = call i32 @check(i1 %bad, ptr @pseudo)
  ret i32 %r
}

; Every exponent with every other significand, those without the integer bit
; that the exponent asks for included.
define i32 @main() {
entry:
  %slot = alloca [16 x i8], align 16
  %slot.e = getelementptr i8, ptr %slot, i64 8
  br label %function
function:
  %k = phi i64 [ 0, %entry ], [ %k.next, %reported ]
  %failures = phi i32 [ 0, %entry ], [ %failures.next, %reported ]
  %t.p = getelementptr ptr, ptr @t_table, i64 %k
  %t = load ptr, ptr %t.p
  %o.p = getelementptr ptr, ptr @o_table, i64 %k
  %o = load ptr, ptr %o.p
  %n.p = getelementptr ptr, ptr @names, i64 %k
  %n = load ptr, ptr %n.p
  br label %value
value:
  %i = phi i64 [ 0, %function ], [ %i.next, %value ]
  %wrong = phi i1 [ false, %function ], [ %wrong.next, %value ]
  %e.p = getelementptr i16, ptr @exponents, i64 %i
  %e = load i16, ptr %e.p
  %s.p = getelementptr i64, ptr @significands, i64 %i
  %s = load i64, ptr %s.p
  store i64 %s, ptr %slot
  store i16 %e, ptr %slot.e
  %x = load x86_fp80, ptr %slot
  %a = call zeroext i1 %t(x86_fp80 %x)
  %b = call zeroext i1 %o(x86_fp80 %x)
  %differ = xor i1 %a, %b
  %wrong.next = or i1 %wrong, %differ
  %i.next = add i64 %i, 1
  %more = icmp ult i64 %i.next, 80
  br i1 %more, label %value, label %reported
reported:
  %one = call i32 @check(i1 %wrong.next, ptr %n)
  %failures.next = add i32 %failures, %one
  %k.next = add i64 %k, 1
  %last = icmp eq i64 %k.next, 26
  br i1 %last, label %done, label %function
done:
  %pseudo = call i32 @pseudo_denormal()
  %sum = add i32 %failures.next, %pseudo
  ret i32 %sum
}
