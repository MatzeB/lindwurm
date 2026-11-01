; pdep and pext of deposit_extract.ll against a bit-by-bit reference, for
; edge masks and pseudo-random operands; reports each function that differs.
target datalayout = "e-m:e-p270:32:32-p271:32:32-p272:64:64-i64:64-i128:128-f80:128-n8:16:32:64-S128"
target triple = "x86_64-unknown-linux-gnu"

@fmt = private constant [30 x i8] c"%s failed: %llx %llx -> %llx\0A\00"
@fmt_loads = private constant [11 x i8] c"%s failed\0A\00"
declare i32 @printf(ptr, ...)

declare i8 @pdep8(i8, i8)
declare i16 @pdep16(i16, i16)
declare i32 @pdep32(i32, i32)
declare i64 @pdep64(i64, i64)
declare i8 @pext8(i8, i8)
declare i16 @pext16(i16, i16)
declare i32 @pext32(i32, i32)
declare i64 @pext64(i64, i64)
declare i8 @pdep8_soft(i8, i8)
declare i16 @pdep16_soft(i16, i16)
declare i32 @pdep32_soft(i32, i32)
declare i64 @pdep64_soft(i64, i64)
declare i8 @pext8_soft(i8, i8)
declare i16 @pext16_soft(i16, i16)
declare i32 @pext32_soft(i32, i32)
declare i64 @pext64_soft(i64, i64)
declare i24 @pext24_soft(i24, i24)
declare i24 @pdep24_soft(i24, i24)
declare i32 @pdep32_mask_load(i32, ptr)
declare i64 @pext64_mask_load(i64, ptr)
declare i64 @pdep64_source_load(ptr, i64)
declare i16 @pext16_mask_load(i16, ptr)
declare i64 @pext64_store_between(i64, ptr)
declare i32 @pext32_volatile_mask(i32, ptr)
declare i32 @pext32_constant_mask(i32)

@name_pdep8 = private constant [6 x i8] c"pdep8\00"
@name_pdep16 = private constant [7 x i8] c"pdep16\00"
@name_pdep32 = private constant [7 x i8] c"pdep32\00"
@name_pdep64 = private constant [7 x i8] c"pdep64\00"
@name_pext8 = private constant [6 x i8] c"pext8\00"
@name_pext16 = private constant [7 x i8] c"pext16\00"
@name_pext32 = private constant [7 x i8] c"pext32\00"
@name_pext64 = private constant [7 x i8] c"pext64\00"
@name_pdep8_soft = private constant [11 x i8] c"pdep8_soft\00"
@name_pdep16_soft = private constant [12 x i8] c"pdep16_soft\00"
@name_pdep32_soft = private constant [12 x i8] c"pdep32_soft\00"
@name_pdep64_soft = private constant [12 x i8] c"pdep64_soft\00"
@name_pext8_soft = private constant [11 x i8] c"pext8_soft\00"
@name_pext16_soft = private constant [12 x i8] c"pext16_soft\00"
@name_pext32_soft = private constant [12 x i8] c"pext32_soft\00"
@name_pext64_soft = private constant [12 x i8] c"pext64_soft\00"
@name_pext24_soft = private constant [12 x i8] c"pext24_soft\00"
@name_pdep24_soft = private constant [12 x i8] c"pdep24_soft\00"
@name_loads = private constant [6 x i8] c"loads\00"

; Deposit the low bits of %x at the set bits of %m, in order.
define i64 @reference_pdep(i64 %x, i64 %m) {
entry:
  br label %loop
loop:
  %i = phi i64 [0, %entry], [%i1, %next]
  %k = phi i64 [0, %entry], [%k2, %next]
  %r = phi i64 [0, %entry], [%r2, %next]
  %mi = lshr i64 %m, %i
  %mb = and i64 %mi, 1
  %selected = icmp ne i64 %mb, 0
  br i1 %selected, label %take, label %next
take:
  %xk = lshr i64 %x, %k
  %xb = and i64 %xk, 1
  %bit = shl i64 %xb, %i
  %r1 = or i64 %r, %bit
  %k1 = add i64 %k, 1
  br label %next
next:
  %r2 = phi i64 [%r, %loop], [%r1, %take]
  %k2 = phi i64 [%k, %loop], [%k1, %take]
  %i1 = add i64 %i, 1
  %done = icmp eq i64 %i1, 64
  br i1 %done, label %exit, label %loop
exit:
  ret i64 %r2
}

; Pack the bits of %x at the set bits of %m into the low bits, in order.
define i64 @reference_pext(i64 %x, i64 %m) {
entry:
  br label %loop
loop:
  %i = phi i64 [0, %entry], [%i1, %next]
  %k = phi i64 [0, %entry], [%k2, %next]
  %r = phi i64 [0, %entry], [%r2, %next]
  %mi = lshr i64 %m, %i
  %mb = and i64 %mi, 1
  %selected = icmp ne i64 %mb, 0
  br i1 %selected, label %take, label %next
take:
  %xi = lshr i64 %x, %i
  %xb = and i64 %xi, 1
  %bit = shl i64 %xb, %k
  %r1 = or i64 %r, %bit
  %k1 = add i64 %k, 1
  br label %next
next:
  %r2 = phi i64 [%r, %loop], [%r1, %take]
  %k2 = phi i64 [%k, %loop], [%k1, %take]
  %i1 = add i64 %i, 1
  %done = icmp eq i64 %i1, 64
  br i1 %done, label %exit, label %loop
exit:
  ret i64 %r2
}

; 1 and a report if %got differs from %want.
define i32 @check(ptr %name, i64 %x, i64 %m, i64 %got, i64 %want) {
  %same = icmp eq i64 %got, %want
  br i1 %same, label %ok, label %bad
ok:
  ret i32 0
bad:
  call i32 (ptr, ...) @printf(ptr @fmt, ptr %name, i64 %x, i64 %m, i64 %got)
  ret i32 1
}

define i32 @check_pdep8(i64 %x, i64 %m) {
  %xn = trunc i64 %x to i8
  %mn = trunc i64 %m to i8
  %got = call i8 @pdep8(i8 %xn, i8 %mn)
  %gotz = zext i8 %got to i64
  %xw = and i64 %x, 255
  %mw = and i64 %m, 255
  %want = call i64 @reference_pdep(i64 %xw, i64 %mw)
  %r = call i32 @check(ptr @name_pdep8, i64 %x, i64 %m, i64 %gotz, i64 %want)
  ret i32 %r
}

define i32 @check_pdep16(i64 %x, i64 %m) {
  %xn = trunc i64 %x to i16
  %mn = trunc i64 %m to i16
  %got = call i16 @pdep16(i16 %xn, i16 %mn)
  %gotz = zext i16 %got to i64
  %xw = and i64 %x, 65535
  %mw = and i64 %m, 65535
  %want = call i64 @reference_pdep(i64 %xw, i64 %mw)
  %r = call i32 @check(ptr @name_pdep16, i64 %x, i64 %m, i64 %gotz, i64 %want)
  ret i32 %r
}

define i32 @check_pdep32(i64 %x, i64 %m) {
  %xn = trunc i64 %x to i32
  %mn = trunc i64 %m to i32
  %got = call i32 @pdep32(i32 %xn, i32 %mn)
  %gotz = zext i32 %got to i64
  %xw = and i64 %x, 4294967295
  %mw = and i64 %m, 4294967295
  %want = call i64 @reference_pdep(i64 %xw, i64 %mw)
  %r = call i32 @check(ptr @name_pdep32, i64 %x, i64 %m, i64 %gotz, i64 %want)
  ret i32 %r
}

define i32 @check_pdep64(i64 %x, i64 %m) {
  %got = call i64 @pdep64(i64 %x, i64 %m)
  %want = call i64 @reference_pdep(i64 %x, i64 %m)
  %r = call i32 @check(ptr @name_pdep64, i64 %x, i64 %m, i64 %got, i64 %want)
  ret i32 %r
}

define i32 @check_pext8(i64 %x, i64 %m) {
  %xn = trunc i64 %x to i8
  %mn = trunc i64 %m to i8
  %got = call i8 @pext8(i8 %xn, i8 %mn)
  %gotz = zext i8 %got to i64
  %xw = and i64 %x, 255
  %mw = and i64 %m, 255
  %want = call i64 @reference_pext(i64 %xw, i64 %mw)
  %r = call i32 @check(ptr @name_pext8, i64 %x, i64 %m, i64 %gotz, i64 %want)
  ret i32 %r
}

define i32 @check_pext16(i64 %x, i64 %m) {
  %xn = trunc i64 %x to i16
  %mn = trunc i64 %m to i16
  %got = call i16 @pext16(i16 %xn, i16 %mn)
  %gotz = zext i16 %got to i64
  %xw = and i64 %x, 65535
  %mw = and i64 %m, 65535
  %want = call i64 @reference_pext(i64 %xw, i64 %mw)
  %r = call i32 @check(ptr @name_pext16, i64 %x, i64 %m, i64 %gotz, i64 %want)
  ret i32 %r
}

define i32 @check_pext32(i64 %x, i64 %m) {
  %xn = trunc i64 %x to i32
  %mn = trunc i64 %m to i32
  %got = call i32 @pext32(i32 %xn, i32 %mn)
  %gotz = zext i32 %got to i64
  %xw = and i64 %x, 4294967295
  %mw = and i64 %m, 4294967295
  %want = call i64 @reference_pext(i64 %xw, i64 %mw)
  %r = call i32 @check(ptr @name_pext32, i64 %x, i64 %m, i64 %gotz, i64 %want)
  ret i32 %r
}

define i32 @check_pext64(i64 %x, i64 %m) {
  %got = call i64 @pext64(i64 %x, i64 %m)
  %want = call i64 @reference_pext(i64 %x, i64 %m)
  %r = call i32 @check(ptr @name_pext64, i64 %x, i64 %m, i64 %got, i64 %want)
  ret i32 %r
}

define i32 @check_pdep8_soft(i64 %x, i64 %m) {
  %xn = trunc i64 %x to i8
  %mn = trunc i64 %m to i8
  %got = call i8 @pdep8_soft(i8 %xn, i8 %mn)
  %gotz = zext i8 %got to i64
  %xw = and i64 %x, 255
  %mw = and i64 %m, 255
  %want = call i64 @reference_pdep(i64 %xw, i64 %mw)
  %r = call i32 @check(ptr @name_pdep8_soft, i64 %x, i64 %m, i64 %gotz, i64 %want)
  ret i32 %r
}

define i32 @check_pdep16_soft(i64 %x, i64 %m) {
  %xn = trunc i64 %x to i16
  %mn = trunc i64 %m to i16
  %got = call i16 @pdep16_soft(i16 %xn, i16 %mn)
  %gotz = zext i16 %got to i64
  %xw = and i64 %x, 65535
  %mw = and i64 %m, 65535
  %want = call i64 @reference_pdep(i64 %xw, i64 %mw)
  %r = call i32 @check(ptr @name_pdep16_soft, i64 %x, i64 %m, i64 %gotz, i64 %want)
  ret i32 %r
}

define i32 @check_pdep32_soft(i64 %x, i64 %m) {
  %xn = trunc i64 %x to i32
  %mn = trunc i64 %m to i32
  %got = call i32 @pdep32_soft(i32 %xn, i32 %mn)
  %gotz = zext i32 %got to i64
  %xw = and i64 %x, 4294967295
  %mw = and i64 %m, 4294967295
  %want = call i64 @reference_pdep(i64 %xw, i64 %mw)
  %r = call i32 @check(ptr @name_pdep32_soft, i64 %x, i64 %m, i64 %gotz, i64 %want)
  ret i32 %r
}

define i32 @check_pdep64_soft(i64 %x, i64 %m) {
  %got = call i64 @pdep64_soft(i64 %x, i64 %m)
  %want = call i64 @reference_pdep(i64 %x, i64 %m)
  %r = call i32 @check(ptr @name_pdep64_soft, i64 %x, i64 %m, i64 %got, i64 %want)
  ret i32 %r
}

define i32 @check_pext8_soft(i64 %x, i64 %m) {
  %xn = trunc i64 %x to i8
  %mn = trunc i64 %m to i8
  %got = call i8 @pext8_soft(i8 %xn, i8 %mn)
  %gotz = zext i8 %got to i64
  %xw = and i64 %x, 255
  %mw = and i64 %m, 255
  %want = call i64 @reference_pext(i64 %xw, i64 %mw)
  %r = call i32 @check(ptr @name_pext8_soft, i64 %x, i64 %m, i64 %gotz, i64 %want)
  ret i32 %r
}

define i32 @check_pext16_soft(i64 %x, i64 %m) {
  %xn = trunc i64 %x to i16
  %mn = trunc i64 %m to i16
  %got = call i16 @pext16_soft(i16 %xn, i16 %mn)
  %gotz = zext i16 %got to i64
  %xw = and i64 %x, 65535
  %mw = and i64 %m, 65535
  %want = call i64 @reference_pext(i64 %xw, i64 %mw)
  %r = call i32 @check(ptr @name_pext16_soft, i64 %x, i64 %m, i64 %gotz, i64 %want)
  ret i32 %r
}

define i32 @check_pext32_soft(i64 %x, i64 %m) {
  %xn = trunc i64 %x to i32
  %mn = trunc i64 %m to i32
  %got = call i32 @pext32_soft(i32 %xn, i32 %mn)
  %gotz = zext i32 %got to i64
  %xw = and i64 %x, 4294967295
  %mw = and i64 %m, 4294967295
  %want = call i64 @reference_pext(i64 %xw, i64 %mw)
  %r = call i32 @check(ptr @name_pext32_soft, i64 %x, i64 %m, i64 %gotz, i64 %want)
  ret i32 %r
}

define i32 @check_pext64_soft(i64 %x, i64 %m) {
  %got = call i64 @pext64_soft(i64 %x, i64 %m)
  %want = call i64 @reference_pext(i64 %x, i64 %m)
  %r = call i32 @check(ptr @name_pext64_soft, i64 %x, i64 %m, i64 %got, i64 %want)
  ret i32 %r
}

define i32 @check_pext24_soft(i64 %x, i64 %m) {
  %xn = trunc i64 %x to i24
  %mn = trunc i64 %m to i24
  %got = call i24 @pext24_soft(i24 %xn, i24 %mn)
  %gotz = zext i24 %got to i64
  %xw = and i64 %x, 16777215
  %mw = and i64 %m, 16777215
  %want = call i64 @reference_pext(i64 %xw, i64 %mw)
  %r = call i32 @check(ptr @name_pext24_soft, i64 %x, i64 %m, i64 %gotz, i64 %want)
  ret i32 %r
}

define i32 @check_pdep24_soft(i64 %x, i64 %m) {
  %xn = trunc i64 %x to i24
  %mn = trunc i64 %m to i24
  %got = call i24 @pdep24_soft(i24 %xn, i24 %mn)
  %gotz = zext i24 %got to i64
  %xw = and i64 %x, 16777215
  %mw = and i64 %m, 16777215
  %want = call i64 @reference_pdep(i64 %xw, i64 %mw)
  %r = call i32 @check(ptr @name_pdep24_soft, i64 %x, i64 %m, i64 %gotz, i64 %want)
  ret i32 %r
}

define i32 @check_all(i64 %x, i64 %m) {
  %f0 = call i32 @check_pdep8(i64 %x, i64 %m)
  %s0 = add i32 0, %f0
  %f1 = call i32 @check_pdep16(i64 %x, i64 %m)
  %s1 = add i32 %s0, %f1
  %f2 = call i32 @check_pdep32(i64 %x, i64 %m)
  %s2 = add i32 %s1, %f2
  %f3 = call i32 @check_pdep64(i64 %x, i64 %m)
  %s3 = add i32 %s2, %f3
  %f4 = call i32 @check_pext8(i64 %x, i64 %m)
  %s4 = add i32 %s3, %f4
  %f5 = call i32 @check_pext16(i64 %x, i64 %m)
  %s5 = add i32 %s4, %f5
  %f6 = call i32 @check_pext32(i64 %x, i64 %m)
  %s6 = add i32 %s5, %f6
  %f7 = call i32 @check_pext64(i64 %x, i64 %m)
  %s7 = add i32 %s6, %f7
  %f8 = call i32 @check_pdep8_soft(i64 %x, i64 %m)
  %s8 = add i32 %s7, %f8
  %f9 = call i32 @check_pdep16_soft(i64 %x, i64 %m)
  %s9 = add i32 %s8, %f9
  %f10 = call i32 @check_pdep32_soft(i64 %x, i64 %m)
  %s10 = add i32 %s9, %f10
  %f11 = call i32 @check_pdep64_soft(i64 %x, i64 %m)
  %s11 = add i32 %s10, %f11
  %f12 = call i32 @check_pext8_soft(i64 %x, i64 %m)
  %s12 = add i32 %s11, %f12
  %f13 = call i32 @check_pext16_soft(i64 %x, i64 %m)
  %s13 = add i32 %s12, %f13
  %f14 = call i32 @check_pext32_soft(i64 %x, i64 %m)
  %s14 = add i32 %s13, %f14
  %f15 = call i32 @check_pext64_soft(i64 %x, i64 %m)
  %s15 = add i32 %s14, %f15
  %f16 = call i32 @check_pext24_soft(i64 %x, i64 %m)
  %s16 = add i32 %s15, %f16
  %f17 = call i32 @check_pdep24_soft(i64 %x, i64 %m)
  %s17 = add i32 %s16, %f17
  ret i32 %s17
}

; The memory forms, the store between and the volatile load.
define i32 @check_loads(i64 %x, i64 %m) {
  %slot = alloca i64
  %x32 = trunc i64 %x to i32
  %m32 = trunc i64 %m to i32
  %x16 = trunc i64 %x to i16
  %m16 = trunc i64 %m to i16
  store i64 %m, ptr %slot
  %a = call i32 @pdep32_mask_load(i32 %x32, ptr %slot)
  %a1 = call i32 @pdep32(i32 %x32, i32 %m32)
  %ea = icmp ne i32 %a, %a1
  %b = call i64 @pext64_mask_load(i64 %x, ptr %slot)
  %b1 = call i64 @pext64(i64 %x, i64 %m)
  %eb = icmp ne i64 %b, %b1
  store i64 %x, ptr %slot
  %c = call i64 @pdep64_source_load(ptr %slot, i64 %m)
  %c1 = call i64 @pdep64(i64 %x, i64 %m)
  %ec = icmp ne i64 %c, %c1
  store i64 %m, ptr %slot
  %d = call i16 @pext16_mask_load(i16 %x16, ptr %slot)
  %d1 = call i16 @pext16(i16 %x16, i16 %m16)
  %ed = icmp ne i16 %d, %d1
  %e = call i32 @pext32_volatile_mask(i32 %x32, ptr %slot)
  %e1 = call i32 @pext32(i32 %x32, i32 %m32)
  %ee = icmp ne i32 %e, %e1
  %f = call i64 @pext64_store_between(i64 %x, ptr %slot)
  %ef = icmp ne i64 %f, %b1
  %left = load i64, ptr %slot
  %eg = icmp ne i64 %left, 0
  %h = call i32 @pext32_constant_mask(i32 %x32)
  %h1 = call i32 @pext32(i32 %x32, i32 61680)
  %eh = icmp ne i32 %h, %h1
  %o1 = or i1 %ea, %eb
  %o2 = or i1 %o1, %ec
  %o3 = or i1 %o2, %ed
  %o4 = or i1 %o3, %ee
  %o5 = or i1 %o4, %ef
  %o6 = or i1 %o5, %eg
  %o7 = or i1 %o6, %eh
  br i1 %o7, label %bad, label %ok
ok:
  ret i32 0
bad:
  call i32 (ptr, ...) @printf(ptr @fmt_loads, ptr @name_loads)
  ret i32 1
}

; Edge masks for a few sources, then pseudo-random pairs from an LCG.
@edges = private constant [6 x i64] [i64 0, i64 -1, i64 1, i64 -9223372036854775808, i64 6148914691236517205, i64 -1085102592571150096]

define i32 @main() {
entry:
  br label %edge_x
edge_x:
  %ix = phi i64 [0, %entry], [%ix1, %edge_x_next]
  %fx = phi i32 [0, %entry], [%fm, %edge_x_next]
  %px = getelementptr i64, ptr @edges, i64 %ix
  %vx = load i64, ptr %px
  br label %edge_m
edge_m:
  %im = phi i64 [0, %edge_x], [%im1, %edge_m]
  %fm0 = phi i32 [%fx, %edge_x], [%fm, %edge_m]
  %pm = getelementptr i64, ptr @edges, i64 %im
  %vm = load i64, ptr %pm
  %f = call i32 @check_all(i64 %vx, i64 %vm)
  %fm = add i32 %fm0, %f
  %im1 = add i64 %im, 1
  %mdone = icmp eq i64 %im1, 6
  br i1 %mdone, label %edge_x_next, label %edge_m
edge_x_next:
  %ix1 = add i64 %ix, 1
  %xdone = icmp eq i64 %ix1, 6
  br i1 %xdone, label %random, label %edge_x
random:
  %n = phi i64 [0, %edge_x_next], [%n1, %random]
  %seed = phi i64 [12345, %edge_x_next], [%s2, %random]
  %fr0 = phi i32 [%fm, %edge_x_next], [%fr, %random]
  %s1 = mul i64 %seed, 6364136223846793005
  %s1b = add i64 %s1, 1442695040888963407
  %s2 = mul i64 %s1b, 6364136223846793005
  %s2b = add i64 %s2, 1442695040888963407
  %rx = xor i64 %s1b, %s2
  ; Thin out the mask now and then: sparse and dense masks both occur.
  %sparse = and i64 %s1b, %s2b
  %pick = and i64 %n, 1
  %odd = icmp ne i64 %pick, 0
  %rm = select i1 %odd, i64 %sparse, i64 %s2b
  %fa = call i32 @check_all(i64 %rx, i64 %rm)
  %fl = call i32 @check_loads(i64 %rx, i64 %rm)
  %fs = add i32 %fa, %fl
  %fr = add i32 %fr0, %fs
  %n1 = add i64 %n, 1
  %rdone = icmp eq i64 %n1, 200
  br i1 %rdone, label %exit, label %random
exit:
  %fails = icmp ugt i32 %fr, 255
  %status = select i1 %fails, i32 255, i32 %fr
  ret i32 %status
}
