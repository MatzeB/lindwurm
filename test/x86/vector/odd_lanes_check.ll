; Runs the functions of odd_lanes.ll or odd_lanes_avx.ll (cg.odd_lanes.t)
; on fixed inputs and compares the results with the ones computed
; beforehand. A failed check prints its name; the exit status counts the
; failures.
target datalayout = "e-m:e-p270:32:32-p271:32:32-p272:64:64-i64:64-i128:128-f80:128-n8:16:32:64-S128"
target triple = "x86_64-unknown-linux-gnu"

declare i32 @puts(ptr)

declare i32 @low_pair(ptr, i32)
declare i32 @high_pair(<4 x i32>, <4 x i32>)
declare i32 @nibbles(<8 x i16>)
declare <4 x i32> @pairs_to_mask(i8, <4 x i32>, <4 x i32>)
declare i32 @add_i3(<4 x i32>, <4 x i32>)
declare <4 x i32> @sext_i5(<4 x i32>)
declare <4 x i32> @mul_i24(<4 x i32>, <4 x i32>)
declare i32 @insert_i12(ptr, i32)
declare <2 x i64> @lshr_i48(<2 x i64>)
declare void @add_i128(ptr, ptr, ptr)
declare i32 @load_i2(ptr)
declare void @store_i2(ptr, <4 x i32>)

@low_pair.none = private constant [4 x float] [float 0.0, float -0.0, float 5.0, float 5.0]
@low_pair.second = private constant [4 x float] [float 0.0, float 2.5, float 0.0, float 0.0]
@low_pair.nan = private constant [4 x float] [float 0x7FF8000000000000, float 0.0, float 0.0, float 0.0]
@insert_i12.lanes = private constant [3 x i32] [i32 291, i32 1110, i32 1929]
@add_i128.a = private constant [2 x i128] [i128 18446744073709551615, i128 -1]
@add_i128.b = private constant [2 x i128] [i128 1, i128 3]

@name.low_pair_none = private constant [14 x i8] c"low_pair none\00"
@name.low_pair_second = private constant [16 x i8] c"low_pair second\00"
@name.low_pair_nan = private constant [13 x i8] c"low_pair nan\00"
@name.high_pair_one = private constant [14 x i8] c"high_pair one\00"
@name.high_pair_three = private constant [16 x i8] c"high_pair three\00"
@name.nibbles = private constant [8 x i8] c"nibbles\00"
@name.pairs_to_mask_middle = private constant [21 x i8] c"pairs_to_mask middle\00"
@name.pairs_to_mask_outer = private constant [20 x i8] c"pairs_to_mask outer\00"
@name.add_i3 = private constant [7 x i8] c"add_i3\00"
@name.sext_i5 = private constant [8 x i8] c"sext_i5\00"
@name.mul_i24 = private constant [8 x i8] c"mul_i24\00"
@name.insert_i12 = private constant [11 x i8] c"insert_i12\00"
@name.lshr_i48 = private constant [9 x i8] c"lshr_i48\00"
@name.add_i128 = private constant [9 x i8] c"add_i128\00"
@name.load_i2_up = private constant [11 x i8] c"load_i2 up\00"
@name.load_i2_down = private constant [13 x i8] c"load_i2 down\00"
@name.store_i2_small = private constant [15 x i8] c"store_i2 small\00"
@name.store_i2_wide = private constant [14 x i8] c"store_i2 wide\00"
@name.store_i2_next = private constant [14 x i8] c"store_i2 next\00"

define internal i32 @check(ptr %name, i64 %actual, i64 %expected) {
  %same = icmp eq i64 %actual, %expected
  br i1 %same, label %ok, label %failed
ok:
  ret i32 0
failed:
  call i32 @puts(ptr %name)
  ret i32 1
}

define internal i32 @check32(ptr %name, i32 %actual, i32 %expected) {
  %a = sext i32 %actual to i64
  %e = sext i32 %expected to i64
  %r = call i32 @check(ptr %name, i64 %a, i64 %e)
  ret i32 %r
}

define internal i32 @check4(ptr %name, <4 x i32> %actual, <4 x i32> %expected) {
  %ne = icmp ne <4 x i32> %actual, %expected
  %bits = bitcast <4 x i1> %ne to i4
  %wide = zext i4 %bits to i64
  %r = call i32 @check(ptr %name, i64 %wide, i64 0)
  ret i32 %r
}

define i32 @main() {
  %f0 = call i32 @low_pair(ptr @low_pair.none, i32 7)
  %c0 = call i32 @check32(ptr @name.low_pair_none, i32 %f0, i32 0)
  %f1 = call i32 @low_pair(ptr @low_pair.second, i32 7)
  %c1 = call i32 @check32(ptr @name.low_pair_second, i32 %f1, i32 7)
  %f2 = call i32 @low_pair(ptr @low_pair.nan, i32 7)
  %c2 = call i32 @check32(ptr @name.low_pair_nan, i32 %f2, i32 7)

  %f3 = call i32 @high_pair(<4 x i32> <i32 1, i32 2, i32 3, i32 4>, <4 x i32> <i32 0, i32 5, i32 2, i32 9>)
  %c3 = call i32 @check32(ptr @name.high_pair_one, i32 %f3, i32 1)
  %f4 = call i32 @high_pair(<4 x i32> <i32 0, i32 0, i32 9, i32 9>, <4 x i32> <i32 1, i32 1, i32 0, i32 0>)
  %c4 = call i32 @check32(ptr @name.high_pair_three, i32 %f4, i32 3)

  %f5 = call i32 @nibbles(<8 x i16> <i16 -1, i16 1, i16 -1, i16 1, i16 1, i16 1, i16 1, i16 -1>)
  %c5 = call i32 @check32(ptr @name.nibbles, i32 %f5, i32 13)

  %f6 = call <4 x i32> @pairs_to_mask(i8 6, <4 x i32> <i32 10, i32 11, i32 12, i32 13>, <4 x i32> <i32 20, i32 21, i32 22, i32 23>)
  %c6 = call i32 @check4(ptr @name.pairs_to_mask_middle, <4 x i32> %f6, <4 x i32> <i32 20, i32 11, i32 12, i32 23>)
  %f7 = call <4 x i32> @pairs_to_mask(i8 -7, <4 x i32> <i32 10, i32 11, i32 12, i32 13>, <4 x i32> <i32 20, i32 21, i32 22, i32 23>)
  %c7 = call i32 @check4(ptr @name.pairs_to_mask_outer, <4 x i32> %f7, <4 x i32> <i32 10, i32 21, i32 22, i32 13>)

  %f8 = call i32 @add_i3(<4 x i32> <i32 7, i32 5, i32 3, i32 12>, <4 x i32> <i32 1, i32 4, i32 6, i32 13>)
  %c8 = call i32 @check32(ptr @name.add_i3, i32 %f8, i32 16843008)

  %f9 = call <4 x i32> @sext_i5(<4 x i32> <i32 1, i32 31, i32 16, i32 15>)
  %c9 = call i32 @check4(ptr @name.sext_i5, <4 x i32> %f9, <4 x i32> <i32 15, i32 0, i32 0, i32 1>)

  %f10 = call <4 x i32> @mul_i24(<4 x i32> <i32 4096, i32 3, i32 -1, i32 8388607>, <4 x i32> <i32 4096, i32 5, i32 2, i32 2>)
  %c10 = call i32 @check4(ptr @name.mul_i24, <4 x i32> %f10, <4 x i32> <i32 0, i32 15, i32 -2, i32 -2>)

  %f11 = call i32 @insert_i12(ptr @insert_i12.lanes, i32 2748)
  %c11 = call i32 @check32(ptr @name.insert_i12, i32 %f11, i32 505851652)

  %f12 = call <2 x i64> @lshr_i48(<2 x i64> <i64 1311768467463790320, i64 -1>)
  %f12.0 = extractelement <2 x i64> %f12, i64 0
  %f12.1 = extractelement <2 x i64> %f12, i64 1
  %c12.0 = call i32 @check(ptr @name.lshr_i48, i64 %f12.0, i64 5942249508335)
  %c12.1 = call i32 @check(ptr @name.lshr_i48, i64 %f12.1, i64 1099511627775)
  %c12 = add i32 %c12.0, %c12.1

  %sum = alloca [4 x i64], align 16
  call void @add_i128(ptr %sum, ptr @add_i128.a, ptr @add_i128.b)
  %words = load <4 x i64>, ptr %sum, align 16
  %words.ne = icmp ne <4 x i64> %words, <i64 0, i64 1, i64 2, i64 0>
  %words.bits = bitcast <4 x i1> %words.ne to i4
  %words.wide = zext i4 %words.bits to i64
  %c13 = call i32 @check(ptr @name.add_i128, i64 %words.wide, i64 0)

  %bytes = alloca [2 x i8], align 1
  store i8 -28, ptr %bytes, align 1
  %f14 = call i32 @load_i2(ptr %bytes)
  %c14 = call i32 @check32(ptr @name.load_i2_up, i32 %f14, i32 48)
  store i8 27, ptr %bytes, align 1
  %f15 = call i32 @load_i2(ptr %bytes)
  %c15 = call i32 @check32(ptr @name.load_i2_down, i32 %f15, i32 3)

  store i16 -21846, ptr %bytes, align 1
  call void @store_i2(ptr %bytes, <4 x i32> <i32 1, i32 2, i32 3, i32 0>)
  %s16 = load i8, ptr %bytes, align 1
  %w16 = zext i8 %s16 to i32
  %c16 = call i32 @check32(ptr @name.store_i2_small, i32 %w16, i32 57)
  call void @store_i2(ptr %bytes, <4 x i32> <i32 7, i32 4, i32 5, i32 2>)
  %s17 = load i8, ptr %bytes, align 1
  %w17 = zext i8 %s17 to i32
  %c17 = call i32 @check32(ptr @name.store_i2_wide, i32 %w17, i32 147)
  %next = getelementptr inbounds i8, ptr %bytes, i64 1
  %s18 = load i8, ptr %next, align 1
  %w18 = zext i8 %s18 to i32
  %c18 = call i32 @check32(ptr @name.store_i2_next, i32 %w18, i32 170)

  %t0 = add i32 %c0, %c1
  %t1 = add i32 %t0, %c2
  %t2 = add i32 %t1, %c3
  %t3 = add i32 %t2, %c4
  %t4 = add i32 %t3, %c5
  %t5 = add i32 %t4, %c6
  %t6 = add i32 %t5, %c7
  %t7 = add i32 %t6, %c8
  %t8 = add i32 %t7, %c9
  %t9 = add i32 %t8, %c10
  %t10 = add i32 %t9, %c11
  %t11 = add i32 %t10, %c12
  %t12 = add i32 %t11, %c13
  %t13 = add i32 %t12, %c14
  %t14 = add i32 %t13, %c15
  %t15 = add i32 %t14, %c16
  %t16 = add i32 %t15, %c17
  %t17 = add i32 %t16, %c18
  ret i32 %t17
}
