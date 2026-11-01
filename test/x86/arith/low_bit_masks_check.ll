; The masks of low_bit_masks.ll against a reference that keeps the n low
; bits with i128 arithmetic, for every count up to the width and beyond for
; the guard and the masked count, with pseudo-random values.
target datalayout = "e-m:e-p270:32:32-p271:32:32-p272:64:64-i64:64-i128:128-f80:128-n8:16:32:64-S128"
target triple = "x86_64-unknown-linux-gnu"

@fmt = private constant [34 x i8] c"%s failed: n=%llu x=%llx -> %llx\0A\00"
declare i32 @printf(ptr, ...)

declare i32 @a32(i32, i32)
declare i32 @b32(i32, i32)
declare i32 @c32(i32, i32)
declare i32 @d32(i32, i32)
declare i32 @e32(i32)
declare i64 @a64(i64, i64)
declare i64 @b64(i64, i64)
declare i64 @c64(i64, i64)
declare i64 @d64(i64, i64)
declare i64 @e64(i64)
declare i32 @shared_mask(i32, i32, i32)
declare i64 @kept_mask(i64, i64, ptr)
declare i64 @count_i8(i64, i8)
declare i64 @count_i32(i64, i32)
declare i32 @count_i4(i32, i4)
declare i32 @count_masked(i32, i32)
declare i64 @a64_load(ptr, i64)
declare i32 @c32_load(ptr, i32)
declare i32 @d32_load(ptr, i32)
declare i64 @b64_store_between(ptr, i64)
declare i32 @a32_volatile(ptr, i32)
declare i32 @a32_of_halfword(ptr, i32)
declare i1 @a32_is_zero(i32, i32)
declare i32 @a32_guarded(i32, i32)
declare i32 @c32_other_amount(i32, i32)
declare i64 @d64_other_amount(i64, i64)
declare i32 @a32_without_bmi2(i32, i32)

@name_a32 = private constant [4 x i8] c"a32\00"
@name_b32 = private constant [4 x i8] c"b32\00"
@name_c32 = private constant [4 x i8] c"c32\00"
@name_d32 = private constant [4 x i8] c"d32\00"
@name_e32 = private constant [4 x i8] c"e32\00"
@name_a64 = private constant [4 x i8] c"a64\00"
@name_b64 = private constant [4 x i8] c"b64\00"
@name_c64 = private constant [4 x i8] c"c64\00"
@name_d64 = private constant [4 x i8] c"d64\00"
@name_e64 = private constant [4 x i8] c"e64\00"
@name_shared_mask = private constant [12 x i8] c"shared_mask\00"
@name_kept_mask = private constant [10 x i8] c"kept_mask\00"
@name_count_i8 = private constant [9 x i8] c"count_i8\00"
@name_count_i32 = private constant [10 x i8] c"count_i32\00"
@name_count_i4 = private constant [9 x i8] c"count_i4\00"
@name_count_masked = private constant [13 x i8] c"count_masked\00"
@name_a64_load = private constant [9 x i8] c"a64_load\00"
@name_c32_load = private constant [9 x i8] c"c32_load\00"
@name_d32_load = private constant [9 x i8] c"d32_load\00"
@name_b64_store_between = private constant [18 x i8] c"b64_store_between\00"
@name_a32_volatile = private constant [13 x i8] c"a32_volatile\00"
@name_a32_of_halfword = private constant [16 x i8] c"a32_of_halfword\00"
@name_a32_is_zero = private constant [12 x i8] c"a32_is_zero\00"
@name_a32_guarded = private constant [12 x i8] c"a32_guarded\00"
@name_c32_other_amount = private constant [17 x i8] c"c32_other_amount\00"
@name_d64_other_amount = private constant [17 x i8] c"d64_other_amount\00"
@name_a32_without_bmi2 = private constant [17 x i8] c"a32_without_bmi2\00"

; The n low bits of x, n at most 64.
define i64 @low(i64 %x, i64 %n) {
  %w = zext i64 %x to i128
  %n128 = zext i64 %n to i128
  %s = shl i128 1, %n128
  %m = sub i128 %s, 1
  %k = and i128 %w, %m
  %r = trunc i128 %k to i64
  ret i64 %r
}

define i32 @expect(ptr %name, i64 %n, i64 %x, i64 %got, i64 %want) {
  %same = icmp eq i64 %got, %want
  br i1 %same, label %ok, label %bad
ok:
  ret i32 0
bad:
  call i32 (ptr, ...) @printf(ptr @fmt, ptr %name, i64 %n, i64 %x, i64 %got)
  ret i32 1
}

; The 32-bit forms for one count n (0 to 64) and values x and y.
define i32 @check32(i32 %x, i32 %y, i64 %n) {
entry:
  %slot = alloca i64
  %n32 = trunc i64 %n to i32
  %xz = zext i32 %x to i64
  %yz = zext i32 %y to i64
  %want = call i64 @low(i64 %xz, i64 %n)
  %ones = call i64 @low(i64 4294967295, i64 %n)
  %below = icmp ult i64 %n, 32
  br i1 %below, label %below_width, label %at_width
below_width:
  %ra = call i32 @a32(i32 %x, i32 %n32)
  %rb = call i32 @b32(i32 %x, i32 %n32)
  %re = call i32 @e32(i32 %n32)
  %rw = call i32 @a32_without_bmi2(i32 %x, i32 %n32)
  %rs = call i32 @shared_mask(i32 %x, i32 %y, i32 %n32)
  %rz = call i1 @a32_is_zero(i32 %x, i32 %n32)
  %ri4 = and i32 %n32, 15
  %n4 = trunc i32 %ri4 to i4
  %r4 = call i32 @count_i4(i32 %x, i4 %n4)
  store i32 %x, ptr %slot
  %rv = call i32 @a32_volatile(ptr %slot, i32 %n32)
  %rh = call i32 @a32_of_halfword(ptr %slot, i32 %n32)
  %ro = call i32 @c32_other_amount(i32 %x, i32 %n32)
  %raz = zext i32 %ra to i64
  %rbz = zext i32 %rb to i64
  %rez = zext i32 %re to i64
  %rwz = zext i32 %rw to i64
  %rsz = zext i32 %rs to i64
  %r4z = zext i32 %r4 to i64
  %rvz = zext i32 %rv to i64
  %rhz = zext i32 %rh to i64
  %roz = zext i32 %ro to i64
  %f0 = call i32 @expect(ptr @name_a32, i64 %n, i64 %xz, i64 %raz, i64 %want)
  %f1 = call i32 @expect(ptr @name_b32, i64 %n, i64 %xz, i64 %rbz, i64 %want)
  %f2 = call i32 @expect(ptr @name_e32, i64 %n, i64 %xz, i64 %rez, i64 %ones)
  %f3 = call i32 @expect(ptr @name_a32_without_bmi2, i64 %n, i64 %xz, i64 %rwz, i64 %want)
  %xy = xor i64 %xz, %yz
  %want_s = call i64 @low(i64 %xy, i64 %n)
  %f4 = call i32 @expect(ptr @name_shared_mask, i64 %n, i64 %xz, i64 %rsz, i64 %want_s)
  %want_z = icmp eq i64 %want, 0
  %bad_z = xor i1 %rz, %want_z
  %bad_zz = zext i1 %bad_z to i64
  %f5 = call i32 @expect(ptr @name_a32_is_zero, i64 %n, i64 %xz, i64 %bad_zz, i64 0)
  %n4z = zext i32 %ri4 to i64
  %want_4 = call i64 @low(i64 %xz, i64 %n4z)
  %f6 = call i32 @expect(ptr @name_count_i4, i64 %n, i64 %xz, i64 %r4z, i64 %want_4)
  %f7 = call i32 @expect(ptr @name_a32_volatile, i64 %n, i64 %xz, i64 %rvz, i64 %want)
  %xh = and i64 %xz, 65535
  %want_h = call i64 @low(i64 %xh, i64 %n)
  %f8 = call i32 @expect(ptr @name_a32_of_halfword, i64 %n, i64 %xz, i64 %rhz, i64 %want_h)
  %keep = sub i64 32, %n
  %ones_o = call i64 @low(i64 4294967295, i64 %keep)
  %want_o = and i64 %xz, %ones_o
  %f9 = call i32 @expect(ptr @name_c32_other_amount, i64 %n, i64 %xz, i64 %roz, i64 %want_o)
  %s0 = add i32 %f0, %f1
  %s1 = add i32 %s0, %f2
  %s2 = add i32 %s1, %f3
  %s3 = add i32 %s2, %f4
  %s4 = add i32 %s3, %f5
  %s5 = add i32 %s4, %f6
  %s6 = add i32 %s5, %f7
  %s7 = add i32 %s6, %f8
  %s8 = add i32 %s7, %f9
  br label %at_width
at_width:
  %sb = phi i32 [0, %entry], [%s8, %below_width]
  %positive = icmp ne i64 %n, 0
  %upto = icmp ule i64 %n, 32
  %valid = and i1 %positive, %upto
  br i1 %valid, label %to_width, label %any
to_width:
  %rc = call i32 @c32(i32 %x, i32 %n32)
  %rd = call i32 @d32(i32 %x, i32 %n32)
  store i32 %x, ptr %slot
  %rcl = call i32 @c32_load(ptr %slot, i32 %n32)
  %rdl = call i32 @d32_load(ptr %slot, i32 %n32)
  %rcz = zext i32 %rc to i64
  %rdz = zext i32 %rd to i64
  %rclz = zext i32 %rcl to i64
  %rdlz = zext i32 %rdl to i64
  %g0 = call i32 @expect(ptr @name_c32, i64 %n, i64 %xz, i64 %rcz, i64 %want)
  %g1 = call i32 @expect(ptr @name_d32, i64 %n, i64 %xz, i64 %rdz, i64 %want)
  %g2 = call i32 @expect(ptr @name_c32_load, i64 %n, i64 %xz, i64 %rclz, i64 %want)
  %g3 = call i32 @expect(ptr @name_d32_load, i64 %n, i64 %xz, i64 %rdlz, i64 %want)
  %t0 = add i32 %sb, %g0
  %t1 = add i32 %t0, %g1
  %t2 = add i32 %t1, %g2
  %t3 = add i32 %t2, %g3
  br label %any
any:
  %sc = phi i32 [%sb, %at_width], [%t3, %to_width]
  ; Any count: the guard keeps x from the width up, the masked count wraps.
  %rg = call i32 @a32_guarded(i32 %x, i32 %n32)
  %rgz = zext i32 %rg to i64
  %big = icmp uge i64 %n, 32
  %want_g = select i1 %big, i64 %xz, i64 %want
  %h0 = call i32 @expect(ptr @name_a32_guarded, i64 %n, i64 %xz, i64 %rgz, i64 %want_g)
  %wide = add i32 %n32, 4294967040
  %rm = call i32 @count_masked(i32 %x, i32 %wide)
  %rmz = zext i32 %rm to i64
  %nm = and i64 %n, 31
  %want_m = call i64 @low(i64 %xz, i64 %nm)
  %h1 = call i32 @expect(ptr @name_count_masked, i64 %n, i64 %xz, i64 %rmz, i64 %want_m)
  %u0 = add i32 %sc, %h0
  %u1 = add i32 %u0, %h1
  ret i32 %u1
}

; The 64-bit forms for one count n (0 to 64) and value x.
define i32 @check64(i64 %x, i64 %n) {
entry:
  %slot = alloca i64
  %want = call i64 @low(i64 %x, i64 %n)
  %ones = call i64 @low(i64 -1, i64 %n)
  %below = icmp ult i64 %n, 64
  br i1 %below, label %below_width, label %at_width
below_width:
  %ra = call i64 @a64(i64 %x, i64 %n)
  %rb = call i64 @b64(i64 %x, i64 %n)
  %re = call i64 @e64(i64 %n)
  %rk = call i64 @kept_mask(i64 %x, i64 %n, ptr %slot)
  %mk = load i64, ptr %slot
  %n8 = trunc i64 %n to i8
  %r8 = call i64 @count_i8(i64 %x, i8 %n8)
  %n32 = trunc i64 %n to i32
  %r32 = call i64 @count_i32(i64 %x, i32 %n32)
  store i64 %x, ptr %slot
  %rl = call i64 @a64_load(ptr %slot, i64 %n)
  %rsb = call i64 @b64_store_between(ptr %slot, i64 %n)
  %left = load i64, ptr %slot
  %ro = call i64 @d64_other_amount(i64 %x, i64 %n)
  %f0 = call i32 @expect(ptr @name_a64, i64 %n, i64 %x, i64 %ra, i64 %want)
  %f1 = call i32 @expect(ptr @name_b64, i64 %n, i64 %x, i64 %rb, i64 %want)
  %f2 = call i32 @expect(ptr @name_e64, i64 %n, i64 %x, i64 %re, i64 %ones)
  %f3 = call i32 @expect(ptr @name_kept_mask, i64 %n, i64 %x, i64 %rk, i64 %want)
  %f4 = call i32 @expect(ptr @name_kept_mask, i64 %n, i64 %x, i64 %mk, i64 %ones)
  %f5 = call i32 @expect(ptr @name_count_i8, i64 %n, i64 %x, i64 %r8, i64 %want)
  %f6 = call i32 @expect(ptr @name_count_i32, i64 %n, i64 %x, i64 %r32, i64 %want)
  %f7 = call i32 @expect(ptr @name_a64_load, i64 %n, i64 %x, i64 %rl, i64 %want)
  %f8 = call i32 @expect(ptr @name_b64_store_between, i64 %n, i64 %x, i64 %rsb, i64 %want)
  %f9 = call i32 @expect(ptr @name_b64_store_between, i64 %n, i64 %x, i64 %left, i64 0)
  %keep = sub i64 64, %n
  %want_o = call i64 @low(i64 %x, i64 %keep)
  %f10 = call i32 @expect(ptr @name_d64_other_amount, i64 %n, i64 %x, i64 %ro, i64 %want_o)
  %s0 = add i32 %f0, %f1
  %s1 = add i32 %s0, %f2
  %s2 = add i32 %s1, %f3
  %s3 = add i32 %s2, %f4
  %s4 = add i32 %s3, %f5
  %s5 = add i32 %s4, %f6
  %s6 = add i32 %s5, %f7
  %s7 = add i32 %s6, %f8
  %s8 = add i32 %s7, %f9
  %s9 = add i32 %s8, %f10
  br label %at_width
at_width:
  %sb = phi i32 [0, %entry], [%s9, %below_width]
  %positive = icmp ne i64 %n, 0
  br i1 %positive, label %to_width, label %done
to_width:
  %rc = call i64 @c64(i64 %x, i64 %n)
  %rd = call i64 @d64(i64 %x, i64 %n)
  %g0 = call i32 @expect(ptr @name_c64, i64 %n, i64 %x, i64 %rc, i64 %want)
  %g1 = call i32 @expect(ptr @name_d64, i64 %n, i64 %x, i64 %rd, i64 %want)
  %t0 = add i32 %sb, %g0
  %t1 = add i32 %t0, %g1
  br label %done
done:
  %r = phi i32 [%sb, %at_width], [%t1, %to_width]
  ret i32 %r
}

define i32 @main() {
entry:
  br label %counts
counts:
  %n = phi i64 [0, %entry], [%n1, %values_done]
  %seed0 = phi i64 [42, %entry], [%seed3, %values_done]
  %fails0 = phi i32 [0, %entry], [%fails3, %values_done]
  br label %values
values:
  %k = phi i32 [0, %counts], [%k1, %values]
  %seed = phi i64 [%seed0, %counts], [%seed2, %values]
  %fails = phi i32 [%fails0, %counts], [%fails2, %values]
  %seed1 = mul i64 %seed, 6364136223846793005
  %seed1b = add i64 %seed1, 1442695040888963407
  %seed2a = mul i64 %seed1b, 6364136223846793005
  %seed2 = add i64 %seed2a, 1442695040888963407
  %x32 = trunc i64 %seed1b to i32
  %yh = lshr i64 %seed2, 32
  %y32 = trunc i64 %yh to i32
  %f32 = call i32 @check32(i32 %x32, i32 %y32, i64 %n)
  %f64 = call i32 @check64(i64 %seed2, i64 %n)
  %f = add i32 %f32, %f64
  %fails2 = add i32 %fails, %f
  %k1 = add i32 %k, 1
  %kdone = icmp eq i32 %k1, 8
  br i1 %kdone, label %values_done, label %values
values_done:
  %seed3 = phi i64 [%seed2, %values]
  %fails3 = phi i32 [%fails2, %values]
  %n1 = add i64 %n, 1
  %ndone = icmp eq i64 %n1, 65
  br i1 %ndone, label %exit, label %counts
exit:
  %many = icmp ugt i32 %fails3, 255
  %status = select i1 %many, i32 255, i32 %fails3
  ret i32 %status
}
