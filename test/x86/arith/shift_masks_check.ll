; Independent reference masks are committed data, not a shifted all-ones
; expression recognized by the selector. Exercise wrapping counts, negative
; i32 counts, zero and maximum defined widths, and multiple input bit patterns.
target triple = "x86_64-unknown-linux-gnu"
@masks = private constant [64 x i64] [
  i64 0,
  i64 1,
  i64 3,
  i64 7,
  i64 15,
  i64 31,
  i64 63,
  i64 127,
  i64 255,
  i64 511,
  i64 1023,
  i64 2047,
  i64 4095,
  i64 8191,
  i64 16383,
  i64 32767,
  i64 65535,
  i64 131071,
  i64 262143,
  i64 524287,
  i64 1048575,
  i64 2097151,
  i64 4194303,
  i64 8388607,
  i64 16777215,
  i64 33554431,
  i64 67108863,
  i64 134217727,
  i64 268435455,
  i64 536870911,
  i64 1073741823,
  i64 2147483647,
  i64 4294967295,
  i64 8589934591,
  i64 17179869183,
  i64 34359738367,
  i64 68719476735,
  i64 137438953471,
  i64 274877906943,
  i64 549755813887,
  i64 1099511627775,
  i64 2199023255551,
  i64 4398046511103,
  i64 8796093022207,
  i64 17592186044415,
  i64 35184372088831,
  i64 70368744177663,
  i64 140737488355327,
  i64 281474976710655,
  i64 562949953421311,
  i64 1125899906842623,
  i64 2251799813685247,
  i64 4503599627370495,
  i64 9007199254740991,
  i64 18014398509481983,
  i64 36028797018963967,
  i64 72057594037927935,
  i64 144115188075855871,
  i64 288230376151711743,
  i64 576460752303423487,
  i64 1152921504606846975,
  i64 2305843009213693951,
  i64 4611686018427387903,
  i64 9223372036854775807
]
@inputs = private constant [4 x i64] [i64 0, i64 -1, i64 -9223372036854775808, i64 -81985529216486896]
@name_masked_zext64 = private constant [14 x i8] c"masked_zext64\00"
declare i64 @masked_zext64(i64, i32)
@name_masked_zext32 = private constant [14 x i8] c"masked_zext32\00"
declare i32 @masked_zext32(i32, i8)
@name_masked_arith64 = private constant [15 x i8] c"masked_arith64\00"
declare i64 @masked_arith64(i64, i32)
@name_shared_count64 = private constant [15 x i8] c"shared_count64\00"
declare i64 @shared_count64(i64, i32)
@name_insufficient_mask64 = private constant [20 x i8] c"insufficient_mask64\00"
declare i64 @insufficient_mask64(i64, i32)
@name_narrow_shift16 = private constant [15 x i8] c"narrow_shift16\00"
declare i16 @narrow_shift16(i16, i16)
@name_tiny_count64 = private constant [13 x i8] c"tiny_count64\00"
declare i64 @tiny_count64(i64, i5)
@name_low_mask64 = private constant [11 x i8] c"low_mask64\00"
declare i64 @low_mask64(i64, i64)
@name_low_mask32 = private constant [11 x i8] c"low_mask32\00"
declare i32 @low_mask32(i32, i32)
@name_masked_extract64 = private constant [17 x i8] c"masked_extract64\00"
declare i64 @masked_extract64(i64, i32)
@name_masked_extract32 = private constant [17 x i8] c"masked_extract32\00"
declare i32 @masked_extract32(i32, i32)
@name_not_all_ones = private constant [13 x i8] c"not_all_ones\00"
declare i64 @not_all_ones(i64, i64)
@name_shared_low_mask = private constant [16 x i8] c"shared_low_mask\00"
declare i64 @shared_low_mask(i64, i64)
@name_shared_shift = private constant [13 x i8] c"shared_shift\00"
declare i64 @shared_shift(i64, i64)
@name_narrow_low_mask = private constant [16 x i8] c"narrow_low_mask\00"
declare i16 @narrow_low_mask(i16, i16)
@name_baseline_shift64 = private constant [17 x i8] c"baseline_shift64\00"
declare i64 @baseline_shift64(i64, i32)
@name_baseline_low_mask = private constant [18 x i8] c"baseline_low_mask\00"
declare i64 @baseline_low_mask(i64, i64)
@name_masked_bit_test = private constant [16 x i8] c"masked_bit_test\00"
declare i1 @masked_bit_test(i64, i32)
@name_low_mask_zero = private constant [14 x i8] c"low_mask_zero\00"
declare i1 @low_mask_zero(i64, i64)
declare i32 @puts(ptr)

define i32 @check(i1 %ok, ptr %name) {
  br i1 %ok, label %pass, label %fail
fail:
  call i32 @puts(ptr %name)
  ret i32 1
pass:
  ret i32 0
}
define i32 @main() {
entry:
  br label %loop
loop:
  %i = phi i64 [0, %entry], [%next, %loop]
  %failures = phi i32 [0, %entry], [%total, %loop]
  %xi = lshr i64 %i, 10
  %xp = getelementptr [4 x i64], ptr @inputs, i64 0, i64 %xi
  %x = load i64, ptr %xp
  %x32 = trunc i64 %x to i32
  %x16 = trunc i64 %x to i16
  %raw = trunc i64 %i to i32
  %high = or i32 %raw, -2147483648
  %small = and i32 %raw, 512
  %takehigh = icmp ne i32 %small, 0
  %n = select i1 %takehigh, i32 %high, i32 %raw
  %n8 = trunc i32 %n to i8
  %n16 = trunc i32 %n to i16
  %n5 = trunc i32 %n to i5
  %n64 = zext i32 %n to i64
  %c64 = and i64 %n64, 63
  %c32 = and i32 %n, 31
  %c31 = and i64 %n64, 31
  %c15 = and i64 %n64, 15
  %c16 = trunc i64 %c15 to i16
  %mp = getelementptr [64 x i64], ptr @masks, i64 0, i64 %c64
  %m64 = load i64, ptr %mp
  %mp32 = getelementptr [64 x i64], ptr @masks, i64 0, i64 %c31
  %m32wide = load i64, ptr %mp32
  %m32 = trunc i64 %m32wide to i32
  %mp16 = getelementptr [64 x i64], ptr @masks, i64 0, i64 %c15
  %m16wide = load i64, ptr %mp16
  %m16 = trunc i64 %m16wide to i16
  %shr64 = lshr i64 %x, %c64
  %ashr64 = ashr i64 %x, %c64
  %shl32 = shl i32 %x32, %c32
  %shr31 = lshr i64 %x, %c31
  %shr16 = lshr i16 %x16, %c16
  %sharedcount = add i64 %shr64, %c64
  %low64 = and i64 %x, %m64
  %low32 = and i32 %x32, %m32
  %low16 = and i16 %x16, %m16
  %neg64 = sub i64 0, %c64
  %negc64 = and i64 %neg64, 63
  %extractshift64 = lshr i64 %x, %negc64
  %extract64 = and i64 %extractshift64, %m64
  %neg32 = sub i32 0, %c32
  %negc32 = and i32 %neg32, 31
  %extractshift32 = lshr i32 %x32, %negc32
  %extract32 = and i32 %extractshift32, %m32
  %topbit = shl i64 1, %c64
  %widemask = or i64 %m64, %topbit
  %notones = and i64 %x, %widemask
  %sharedmask = add i64 %low64, %m64
  %uppermask = xor i64 %m64, -1
  %sharedshift = add i64 %low64, %uppermask
  %bit = and i64 %shr64, 1
  %bitset = icmp ne i64 %bit, 0
  %iszero = icmp eq i64 %low64, 0
  %r0 = call i64 @masked_zext64(i64 %x, i32 %n)
  %ok0 = icmp eq i64 %r0, %shr64
  %e0 = call i32 @check(i1 %ok0, ptr @name_masked_zext64)
  %sum0 = add i32 %failures, %e0
  %r1 = call i32 @masked_zext32(i32 %x32, i8 %n8)
  %ok1 = icmp eq i32 %r1, %shl32
  %e1 = call i32 @check(i1 %ok1, ptr @name_masked_zext32)
  %sum1 = add i32 %sum0, %e1
  %r2 = call i64 @masked_arith64(i64 %x, i32 %n)
  %ok2 = icmp eq i64 %r2, %ashr64
  %e2 = call i32 @check(i1 %ok2, ptr @name_masked_arith64)
  %sum2 = add i32 %sum1, %e2
  %r3 = call i64 @shared_count64(i64 %x, i32 %n)
  %ok3 = icmp eq i64 %r3, %sharedcount
  %e3 = call i32 @check(i1 %ok3, ptr @name_shared_count64)
  %sum3 = add i32 %sum2, %e3
  %r4 = call i64 @insufficient_mask64(i64 %x, i32 %n)
  %ok4 = icmp eq i64 %r4, %shr31
  %e4 = call i32 @check(i1 %ok4, ptr @name_insufficient_mask64)
  %sum4 = add i32 %sum3, %e4
  %r5 = call i16 @narrow_shift16(i16 %x16, i16 %n16)
  %ok5 = icmp eq i16 %r5, %shr16
  %e5 = call i32 @check(i1 %ok5, ptr @name_narrow_shift16)
  %sum5 = add i32 %sum4, %e5
  %r6 = call i64 @tiny_count64(i64 %x, i5 %n5)
  %ok6 = icmp eq i64 %r6, %shr31
  %e6 = call i32 @check(i1 %ok6, ptr @name_tiny_count64)
  %sum6 = add i32 %sum5, %e6
  %r7 = call i64 @low_mask64(i64 %x, i64 %c64)
  %ok7 = icmp eq i64 %r7, %low64
  %e7 = call i32 @check(i1 %ok7, ptr @name_low_mask64)
  %sum7 = add i32 %sum6, %e7
  %r8 = call i32 @low_mask32(i32 %x32, i32 %c32)
  %ok8 = icmp eq i32 %r8, %low32
  %e8 = call i32 @check(i1 %ok8, ptr @name_low_mask32)
  %sum8 = add i32 %sum7, %e8
  %r9 = call i64 @masked_extract64(i64 %x, i32 %n)
  %ok9 = icmp eq i64 %r9, %extract64
  %e9 = call i32 @check(i1 %ok9, ptr @name_masked_extract64)
  %sum9 = add i32 %sum8, %e9
  %r10 = call i32 @masked_extract32(i32 %x32, i32 %n)
  %ok10 = icmp eq i32 %r10, %extract32
  %e10 = call i32 @check(i1 %ok10, ptr @name_masked_extract32)
  %sum10 = add i32 %sum9, %e10
  %r11 = call i64 @not_all_ones(i64 %x, i64 %c64)
  %ok11 = icmp eq i64 %r11, %notones
  %e11 = call i32 @check(i1 %ok11, ptr @name_not_all_ones)
  %sum11 = add i32 %sum10, %e11
  %r12 = call i64 @shared_low_mask(i64 %x, i64 %c64)
  %ok12 = icmp eq i64 %r12, %sharedmask
  %e12 = call i32 @check(i1 %ok12, ptr @name_shared_low_mask)
  %sum12 = add i32 %sum11, %e12
  %r13 = call i64 @shared_shift(i64 %x, i64 %c64)
  %ok13 = icmp eq i64 %r13, %sharedshift
  %e13 = call i32 @check(i1 %ok13, ptr @name_shared_shift)
  %sum13 = add i32 %sum12, %e13
  %r14 = call i16 @narrow_low_mask(i16 %x16, i16 %c16)
  %ok14 = icmp eq i16 %r14, %low16
  %e14 = call i32 @check(i1 %ok14, ptr @name_narrow_low_mask)
  %sum14 = add i32 %sum13, %e14
  %r15 = call i64 @baseline_shift64(i64 %x, i32 %n)
  %ok15 = icmp eq i64 %r15, %shr64
  %e15 = call i32 @check(i1 %ok15, ptr @name_baseline_shift64)
  %sum15 = add i32 %sum14, %e15
  %r16 = call i64 @baseline_low_mask(i64 %x, i64 %c64)
  %ok16 = icmp eq i64 %r16, %low64
  %e16 = call i32 @check(i1 %ok16, ptr @name_baseline_low_mask)
  %sum16 = add i32 %sum15, %e16
  %r17 = call i1 @masked_bit_test(i64 %x, i32 %n)
  %ok17 = icmp eq i1 %r17, %bitset
  %e17 = call i32 @check(i1 %ok17, ptr @name_masked_bit_test)
  %sum17 = add i32 %sum16, %e17
  %r18 = call i1 @low_mask_zero(i64 %x, i64 %c64)
  %ok18 = icmp eq i1 %r18, %iszero
  %e18 = call i32 @check(i1 %ok18, ptr @name_low_mask_zero)
  %sum18 = add i32 %sum17, %e18
  %total = add i32 %sum18, 0
  %next = add i64 %i, 1
  %more = icmp ult i64 %next, 4096
  br i1 %more, label %loop, label %exit
exit:
  ret i32 %total
}
