; The products of mulx.ll against a reference that multiplies 32-bit limbs,
; for edge factors and pseudo-random ones; reports each function that
; differs.
target datalayout = "e-m:e-p270:32:32-p271:32:32-p272:64:64-i64:64-i128:128-f80:128-n8:16:32:64-S128"
target triple = "x86_64-unknown-linux-gnu"

@fmt = private constant [24 x i8] c"%s failed: %llx * %llx\0A\00"
declare i32 @printf(ptr, ...)

declare i64 @high(i64, i64)
declare i128 @wide(i64, i64)
declare void @wide_store(i64, i64, ptr, ptr)
declare i64 @mix(i64, i64)
declare i128 @mul128(i128, i128)
declare i64 @high_load_first(ptr, i64)
declare i64 @high_load_second(i64, ptr)
declare i128 @wide_load(ptr, i64)
declare i64 @high_store_between(ptr, i64)
declare i64 @high_load_shared(ptr, i64)
declare i64 @high_load_volatile(ptr, i64)
declare i128 @square_load(ptr)
declare i64 @mac_row(ptr, ptr, i64, i64)
declare i64 @umul_overflow(i64, i64, ptr)
declare i64 @high_mul(i64, i64)

@name_high = private constant [5 x i8] c"high\00"
@name_wide = private constant [5 x i8] c"wide\00"
@name_wide_store = private constant [11 x i8] c"wide_store\00"
@name_mix = private constant [4 x i8] c"mix\00"
@name_mul128 = private constant [7 x i8] c"mul128\00"
@name_loads = private constant [6 x i8] c"loads\00"
@name_store_between = private constant [19 x i8] c"high_store_between\00"
@name_square = private constant [12 x i8] c"square_load\00"
@name_mac_row = private constant [8 x i8] c"mac_row\00"
@name_overflow = private constant [14 x i8] c"umul_overflow\00"
@name_high_mul = private constant [9 x i8] c"high_mul\00"

; The high half of a * b from four 32x32 products.
define i64 @reference_high(i64 %a, i64 %b) {
  %al = and i64 %a, 4294967295
  %ah = lshr i64 %a, 32
  %bl = and i64 %b, 4294967295
  %bh = lshr i64 %b, 32
  %ll = mul i64 %al, %bl
  %lh = mul i64 %al, %bh
  %hl = mul i64 %ah, %bl
  %hh = mul i64 %ah, %bh
  %llh = lshr i64 %ll, 32
  %lhl = and i64 %lh, 4294967295
  %hll = and i64 %hl, 4294967295
  %mid0 = add i64 %llh, %lhl
  %mid = add i64 %mid0, %hll
  %midh = lshr i64 %mid, 32
  %lhh = lshr i64 %lh, 32
  %hlh = lshr i64 %hl, 32
  %h0 = add i64 %hh, %lhh
  %h1 = add i64 %h0, %hlh
  %h = add i64 %h1, %midh
  ret i64 %h
}

define i32 @check(ptr %name, i64 %a, i64 %b, i1 %bad) {
  br i1 %bad, label %report, label %ok
ok:
  ret i32 0
report:
  call i32 (ptr, ...) @printf(ptr @fmt, ptr %name, i64 %a, i64 %b)
  ret i32 1
}

define i32 @check_pair(i64 %a, i64 %b) {
entry:
  %slot = alloca i64
  %lo_slot = alloca i64
  %hi_slot = alloca i64
  %flag = alloca i8
  %want_hi = call i64 @reference_high(i64 %a, i64 %b)
  %want_lo = mul i64 %a, %b

  %h = call i64 @high(i64 %a, i64 %b)
  %bad_h = icmp ne i64 %h, %want_hi
  %f0 = call i32 @check(ptr @name_high, i64 %a, i64 %b, i1 %bad_h)

  %w = call i128 @wide(i64 %a, i64 %b)
  %wl = trunc i128 %w to i64
  %wh0 = lshr i128 %w, 64
  %wh = trunc i128 %wh0 to i64
  %bad_wl = icmp ne i64 %wl, %want_lo
  %bad_wh = icmp ne i64 %wh, %want_hi
  %bad_w = or i1 %bad_wl, %bad_wh
  %f1 = call i32 @check(ptr @name_wide, i64 %a, i64 %b, i1 %bad_w)

  call void @wide_store(i64 %a, i64 %b, ptr %lo_slot, ptr %hi_slot)
  %sl = load i64, ptr %lo_slot
  %sh = load i64, ptr %hi_slot
  %bad_sl = icmp ne i64 %sl, %want_lo
  %bad_sh = icmp ne i64 %sh, %want_hi
  %bad_s = or i1 %bad_sl, %bad_sh
  %f2 = call i32 @check(ptr @name_wide_store, i64 %a, i64 %b, i1 %bad_s)

  %m = call i64 @mix(i64 %a, i64 %b)
  %want_m = xor i64 %want_lo, %want_hi
  %bad_m = icmp ne i64 %m, %want_m
  %f3 = call i32 @check(ptr @name_mix, i64 %a, i64 %b, i1 %bad_m)

  ; (a + b * 2^64) * (b + a * 2^64) mod 2^128: low a*b, high
  ; hi(a*b) + a*a + b*b.
  %a128 = zext i64 %a to i128
  %b128 = zext i64 %b to i128
  %ash = shl i128 %b128, 64
  %bsh = shl i128 %a128, 64
  %x = or i128 %a128, %ash
  %y = or i128 %b128, %bsh
  %p = call i128 @mul128(i128 %x, i128 %y)
  %pl = trunc i128 %p to i64
  %ph0 = lshr i128 %p, 64
  %ph = trunc i128 %ph0 to i64
  %aa = mul i64 %a, %a
  %bb = mul i64 %b, %b
  %c0 = add i64 %want_hi, %aa
  %want_ph = add i64 %c0, %bb
  %bad_pl = icmp ne i64 %pl, %want_lo
  %bad_ph = icmp ne i64 %ph, %want_ph
  %bad_p = or i1 %bad_pl, %bad_ph
  %f4 = call i32 @check(ptr @name_mul128, i64 %a, i64 %b, i1 %bad_p)

  store i64 %a, ptr %slot
  %l1 = call i64 @high_load_first(ptr %slot, i64 %b)
  %l2 = call i64 @high_load_shared(ptr %slot, i64 %b)
  %l3 = call i64 @high_load_volatile(ptr %slot, i64 %b)
  %l4 = call i128 @wide_load(ptr %slot, i64 %b)
  store i64 %b, ptr %slot
  %l5 = call i64 @high_load_second(i64 %a, ptr %slot)
  %e1 = icmp ne i64 %l1, %want_hi
  %want_l2 = add i64 %want_hi, %a
  %e2 = icmp ne i64 %l2, %want_l2
  %e3 = icmp ne i64 %l3, %want_hi
  %l4l = trunc i128 %l4 to i64
  %l4h0 = lshr i128 %l4, 64
  %l4h = trunc i128 %l4h0 to i64
  %e4a = icmp ne i64 %l4l, %want_lo
  %e4b = icmp ne i64 %l4h, %want_hi
  %e5 = icmp ne i64 %l5, %want_hi
  %o1 = or i1 %e1, %e2
  %o2 = or i1 %o1, %e3
  %o3 = or i1 %o2, %e4a
  %o4 = or i1 %o3, %e4b
  %o5 = or i1 %o4, %e5
  %f5 = call i32 @check(ptr @name_loads, i64 %a, i64 %b, i1 %o5)

  store i64 %a, ptr %slot
  %sb = call i64 @high_store_between(ptr %slot, i64 %b)
  %left = load i64, ptr %slot
  %e6 = icmp ne i64 %sb, %want_hi
  %e7 = icmp ne i64 %left, 0
  %e67 = or i1 %e6, %e7
  %f6 = call i32 @check(ptr @name_store_between, i64 %a, i64 %b, i1 %e67)

  store i64 %a, ptr %slot
  %sq = call i128 @square_load(ptr %slot)
  %sql = trunc i128 %sq to i64
  %sqh0 = lshr i128 %sq, 64
  %sqh = trunc i128 %sqh0 to i64
  %want_sqh = call i64 @reference_high(i64 %a, i64 %a)
  %e8 = icmp ne i64 %sql, %aa
  %e9 = icmp ne i64 %sqh, %want_sqh
  %e89 = or i1 %e8, %e9
  %f7 = call i32 @check(ptr @name_square, i64 %a, i64 %a, i1 %e89)

  %v = call i64 @umul_overflow(i64 %a, i64 %b, ptr %flag)
  %fl = load i8, ptr %flag
  %want_fl0 = icmp ne i64 %want_hi, 0
  %want_fl = zext i1 %want_fl0 to i8
  %e10 = icmp ne i64 %v, %want_lo
  %e11 = icmp ne i8 %fl, %want_fl
  %e1011 = or i1 %e10, %e11
  %f8 = call i32 @check(ptr @name_overflow, i64 %a, i64 %b, i1 %e1011)

  %hm = call i64 @high_mul(i64 %a, i64 %b)
  %e12 = icmp ne i64 %hm, %want_hi
  %f9 = call i32 @check(ptr @name_high_mul, i64 %a, i64 %b, i1 %e12)

  %s0 = add i32 %f0, %f1
  %s1 = add i32 %s0, %f2
  %s2 = add i32 %s1, %f3
  %s3 = add i32 %s2, %f4
  %s4 = add i32 %s3, %f5
  %s5 = add i32 %s4, %f6
  %s6 = add i32 %s5, %f7
  %s7 = add i32 %s6, %f8
  %s8 = add i32 %s7, %f9
  ret i32 %s8
}

; mac_row of a three-limb row against limb-wise reference arithmetic.
define i32 @check_mac(i64 %a, i64 %b, i64 %m) {
  %row = alloca [3 x i64]
  %src = alloca [3 x i64]
  %r1 = getelementptr i64, ptr %row, i64 1
  %r2 = getelementptr i64, ptr %row, i64 2
  %s1 = getelementptr i64, ptr %src, i64 1
  %s2 = getelementptr i64, ptr %src, i64 2
  store i64 %b, ptr %row
  store i64 %a, ptr %r1
  store i64 -1, ptr %r2
  store i64 %a, ptr %src
  store i64 %b, ptr %s1
  store i64 -1, ptr %s2
  %carry = call i64 @mac_row(ptr %row, ptr %src, i64 3, i64 %m)
  ; Limb by limb: (low, high) = src[i] * m + row[i] + carry.
  %w0 = call { i64, i64 } @reference_mac(i64 %a, i64 %m, i64 %b, i64 0)
  %lo0 = extractvalue { i64, i64 } %w0, 0
  %c0 = extractvalue { i64, i64 } %w0, 1
  %w1 = call { i64, i64 } @reference_mac(i64 %b, i64 %m, i64 %a, i64 %c0)
  %lo1 = extractvalue { i64, i64 } %w1, 0
  %c1 = extractvalue { i64, i64 } %w1, 1
  %w2 = call { i64, i64 } @reference_mac(i64 -1, i64 %m, i64 -1, i64 %c1)
  %lo2 = extractvalue { i64, i64 } %w2, 0
  %c2 = extractvalue { i64, i64 } %w2, 1
  %g0 = load i64, ptr %row
  %g1 = load i64, ptr %r1
  %g2 = load i64, ptr %r2
  %e0 = icmp ne i64 %g0, %lo0
  %e1 = icmp ne i64 %g1, %lo1
  %e2 = icmp ne i64 %g2, %lo2
  %e3 = icmp ne i64 %carry, %c2
  %o0 = or i1 %e0, %e1
  %o1 = or i1 %o0, %e2
  %o2 = or i1 %o1, %e3
  %f = call i32 @check(ptr @name_mac_row, i64 %a, i64 %m, i1 %o2)
  ret i32 %f
}

; x * y + r + c in two limbs, with the reference high half and explicit
; carries.
define { i64, i64 } @reference_mac(i64 %x, i64 %y, i64 %r, i64 %c) {
  %lo = mul i64 %x, %y
  %hi = call i64 @reference_high(i64 %x, i64 %y)
  %s1 = add i64 %lo, %r
  %k1 = icmp ult i64 %s1, %lo
  %k1z = zext i1 %k1 to i64
  %s2 = add i64 %s1, %c
  %k2 = icmp ult i64 %s2, %s1
  %k2z = zext i1 %k2 to i64
  %h1 = add i64 %hi, %k1z
  %h2 = add i64 %h1, %k2z
  %v0 = insertvalue { i64, i64 } undef, i64 %s2, 0
  %v1 = insertvalue { i64, i64 } %v0, i64 %h2, 1
  ret { i64, i64 } %v1
}

@edges = private constant [6 x i64] [i64 0, i64 1, i64 -1, i64 -9223372036854775808, i64 4294967295, i64 4294967296]

define i32 @main() {
entry:
  br label %edge_a
edge_a:
  %ia = phi i64 [0, %entry], [%ia1, %edge_a_next]
  %fa = phi i32 [0, %entry], [%fb, %edge_a_next]
  %pa = getelementptr i64, ptr @edges, i64 %ia
  %va = load i64, ptr %pa
  br label %edge_b
edge_b:
  %ib = phi i64 [0, %edge_a], [%ib1, %edge_b]
  %fb0 = phi i32 [%fa, %edge_a], [%fb, %edge_b]
  %pb = getelementptr i64, ptr @edges, i64 %ib
  %vb = load i64, ptr %pb
  %f = call i32 @check_pair(i64 %va, i64 %vb)
  %g = call i32 @check_mac(i64 %va, i64 %vb, i64 %vb)
  %fg = add i32 %f, %g
  %fb = add i32 %fb0, %fg
  %ib1 = add i64 %ib, 1
  %bdone = icmp eq i64 %ib1, 6
  br i1 %bdone, label %edge_a_next, label %edge_b
edge_a_next:
  %ia1 = add i64 %ia, 1
  %adone = icmp eq i64 %ia1, 6
  br i1 %adone, label %random, label %edge_a
random:
  %n = phi i64 [0, %edge_a_next], [%n1, %random]
  %seed = phi i64 [987654321, %edge_a_next], [%s2b, %random]
  %fr0 = phi i32 [%fb, %edge_a_next], [%fr, %random]
  %s1 = mul i64 %seed, 6364136223846793005
  %s1b = add i64 %s1, 1442695040888963407
  %s2 = mul i64 %s1b, 6364136223846793005
  %s2b = add i64 %s2, 1442695040888963407
  %fp = call i32 @check_pair(i64 %s1b, i64 %s2b)
  %fm = call i32 @check_mac(i64 %s1b, i64 %s2b, i64 %s1)
  %fs = add i32 %fp, %fm
  %fr = add i32 %fr0, %fs
  %n1 = add i64 %n, 1
  %rdone = icmp eq i64 %n1, 200
  br i1 %rdone, label %exit, label %random
exit:
  %many = icmp ugt i32 %fr, 255
  %status = select i1 %many, i32 255, i32 %fr
  ret i32 %status
}
