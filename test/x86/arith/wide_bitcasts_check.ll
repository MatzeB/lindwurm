target datalayout = "e-m:e-p270:32:32-p271:32:32-p272:64:64-i64:64-i128:128-f80:128-n8:16:32:64-S128"
target triple = "x86_64-unknown-linux-gnu"

declare <16 x i8> @to_bytes(i128)
declare i128 @from_bytes(<16 x i8>)
declare <8 x i16> @to_shorts(i128)
declare i128 @from_shorts(<8 x i16>)
declare <4 x i32> @to_ints(i128)
declare i128 @from_ints(<4 x i32>)
declare <2 x i64> @to_words(i128)
declare i128 @from_words(<2 x i64>)
declare <4 x float> @to_floats(i128)
declare i128 @from_floats(<4 x float>)
declare <2 x double> @to_doubles(i128)
declare i128 @from_doubles(<2 x double>)
declare i128 @sum_bytes(i128, i128)
declare i128 @reverse_ints(i128)
declare i128 @single_lane(i128)
declare i128 @clear_mask_bit(i128)
declare i32 @puts(ptr)
@failures = internal global i32 0
@buffer = internal global [2 x i64] zeroinitializer, align 16

define internal void @check(i1 %ok, ptr %name) {
  br i1 %ok, label %done, label %failed
failed:
  %ignored = call i32 @puts(ptr %name)
  %old = load i32, ptr @failures
  %new = add i32 %old, 1
  store i32 %new, ptr @failures
  br label %done
done:
  ret void
}

@name0 = private constant [11 x i8] c"to.bytes.0\00"

define internal void @case0() {
  %r = call <16 x i8> @to_bytes(i128 0)
  store <16 x i8> %r, ptr @buffer, align 16
  %lo = load i64, ptr @buffer, align 16
  %hip = getelementptr i64, ptr @buffer, i64 1
  %hi = load i64, ptr %hip, align 8
  %lok = icmp eq i64 %lo, 0
  %hik = icmp eq i64 %hi, 0
  %ok = and i1 %lok, %hik
  call void @check(i1 %ok, ptr @name0)
  ret void
}

@name1 = private constant [13 x i8] c"from.bytes.1\00"

define internal void @case1() {
  store i64 0, ptr @buffer, align 16
  %hip = getelementptr i64, ptr @buffer, i64 1
  store i64 0, ptr %hip, align 8
  %v = load <16 x i8>, ptr @buffer, align 16
  %r = call i128 @from_bytes(<16 x i8> %v)
  %ok = icmp eq i128 %r, 0
  call void @check(i1 %ok, ptr @name1)
  ret void
}

@name2 = private constant [11 x i8] c"to.bytes.2\00"

define internal void @case2() {
  %r = call <16 x i8> @to_bytes(i128 1)
  store <16 x i8> %r, ptr @buffer, align 16
  %lo = load i64, ptr @buffer, align 16
  %hip = getelementptr i64, ptr @buffer, i64 1
  %hi = load i64, ptr %hip, align 8
  %lok = icmp eq i64 %lo, 1
  %hik = icmp eq i64 %hi, 0
  %ok = and i1 %lok, %hik
  call void @check(i1 %ok, ptr @name2)
  ret void
}

@name3 = private constant [13 x i8] c"from.bytes.3\00"

define internal void @case3() {
  store i64 1, ptr @buffer, align 16
  %hip = getelementptr i64, ptr @buffer, i64 1
  store i64 0, ptr %hip, align 8
  %v = load <16 x i8>, ptr @buffer, align 16
  %r = call i128 @from_bytes(<16 x i8> %v)
  %ok = icmp eq i128 %r, 1
  call void @check(i1 %ok, ptr @name3)
  ret void
}

@name4 = private constant [11 x i8] c"to.bytes.4\00"

define internal void @case4() {
  %r = call <16 x i8> @to_bytes(i128 9223372036854775808)
  store <16 x i8> %r, ptr @buffer, align 16
  %lo = load i64, ptr @buffer, align 16
  %hip = getelementptr i64, ptr @buffer, i64 1
  %hi = load i64, ptr %hip, align 8
  %lok = icmp eq i64 %lo, 9223372036854775808
  %hik = icmp eq i64 %hi, 0
  %ok = and i1 %lok, %hik
  call void @check(i1 %ok, ptr @name4)
  ret void
}

@name5 = private constant [13 x i8] c"from.bytes.5\00"

define internal void @case5() {
  store i64 9223372036854775808, ptr @buffer, align 16
  %hip = getelementptr i64, ptr @buffer, i64 1
  store i64 0, ptr %hip, align 8
  %v = load <16 x i8>, ptr @buffer, align 16
  %r = call i128 @from_bytes(<16 x i8> %v)
  %ok = icmp eq i128 %r, 9223372036854775808
  call void @check(i1 %ok, ptr @name5)
  ret void
}

@name6 = private constant [11 x i8] c"to.bytes.6\00"

define internal void @case6() {
  %r = call <16 x i8> @to_bytes(i128 18446744073709551616)
  store <16 x i8> %r, ptr @buffer, align 16
  %lo = load i64, ptr @buffer, align 16
  %hip = getelementptr i64, ptr @buffer, i64 1
  %hi = load i64, ptr %hip, align 8
  %lok = icmp eq i64 %lo, 0
  %hik = icmp eq i64 %hi, 1
  %ok = and i1 %lok, %hik
  call void @check(i1 %ok, ptr @name6)
  ret void
}

@name7 = private constant [13 x i8] c"from.bytes.7\00"

define internal void @case7() {
  store i64 0, ptr @buffer, align 16
  %hip = getelementptr i64, ptr @buffer, i64 1
  store i64 1, ptr %hip, align 8
  %v = load <16 x i8>, ptr @buffer, align 16
  %r = call i128 @from_bytes(<16 x i8> %v)
  %ok = icmp eq i128 %r, 18446744073709551616
  call void @check(i1 %ok, ptr @name7)
  ret void
}

@name8 = private constant [11 x i8] c"to.bytes.8\00"

define internal void @case8() {
  %r = call <16 x i8> @to_bytes(i128 170141183460469231731687303715884105728)
  store <16 x i8> %r, ptr @buffer, align 16
  %lo = load i64, ptr @buffer, align 16
  %hip = getelementptr i64, ptr @buffer, i64 1
  %hi = load i64, ptr %hip, align 8
  %lok = icmp eq i64 %lo, 0
  %hik = icmp eq i64 %hi, 9223372036854775808
  %ok = and i1 %lok, %hik
  call void @check(i1 %ok, ptr @name8)
  ret void
}

@name9 = private constant [13 x i8] c"from.bytes.9\00"

define internal void @case9() {
  store i64 0, ptr @buffer, align 16
  %hip = getelementptr i64, ptr @buffer, i64 1
  store i64 9223372036854775808, ptr %hip, align 8
  %v = load <16 x i8>, ptr @buffer, align 16
  %r = call i128 @from_bytes(<16 x i8> %v)
  %ok = icmp eq i128 %r, 170141183460469231731687303715884105728
  call void @check(i1 %ok, ptr @name9)
  ret void
}

@name10 = private constant [12 x i8] c"to.bytes.10\00"

define internal void @case10() {
  %r = call <16 x i8> @to_bytes(i128 340282366920938463463374607431768211455)
  store <16 x i8> %r, ptr @buffer, align 16
  %lo = load i64, ptr @buffer, align 16
  %hip = getelementptr i64, ptr @buffer, i64 1
  %hi = load i64, ptr %hip, align 8
  %lok = icmp eq i64 %lo, 18446744073709551615
  %hik = icmp eq i64 %hi, 18446744073709551615
  %ok = and i1 %lok, %hik
  call void @check(i1 %ok, ptr @name10)
  ret void
}

@name11 = private constant [14 x i8] c"from.bytes.11\00"

define internal void @case11() {
  store i64 18446744073709551615, ptr @buffer, align 16
  %hip = getelementptr i64, ptr @buffer, i64 1
  store i64 18446744073709551615, ptr %hip, align 8
  %v = load <16 x i8>, ptr @buffer, align 16
  %r = call i128 @from_bytes(<16 x i8> %v)
  %ok = icmp eq i128 %r, 340282366920938463463374607431768211455
  call void @check(i1 %ok, ptr @name11)
  ret void
}

@name12 = private constant [12 x i8] c"to.bytes.12\00"

define internal void @case12() {
  %r = call <16 x i8> @to_bytes(i128 1512366075204170947332355369683137040)
  store <16 x i8> %r, ptr @buffer, align 16
  %lo = load i64, ptr @buffer, align 16
  %hip = getelementptr i64, ptr @buffer, i64 1
  %hi = load i64, ptr %hip, align 8
  %lok = icmp eq i64 %lo, 18364758544493064720
  %hik = icmp eq i64 %hi, 81985529216486895
  %ok = and i1 %lok, %hik
  call void @check(i1 %ok, ptr @name12)
  ret void
}

@name13 = private constant [14 x i8] c"from.bytes.13\00"

define internal void @case13() {
  store i64 18364758544493064720, ptr @buffer, align 16
  %hip = getelementptr i64, ptr @buffer, i64 1
  store i64 81985529216486895, ptr %hip, align 8
  %v = load <16 x i8>, ptr @buffer, align 16
  %r = call i128 @from_bytes(<16 x i8> %v)
  %ok = icmp eq i128 %r, 1512366075204170947332355369683137040
  call void @check(i1 %ok, ptr @name13)
  ret void
}

@name14 = private constant [12 x i8] c"to.bytes.14\00"

define internal void @case14() {
  %r = call <16 x i8> @to_bytes(i128 170058106710732674517298680085367226434)
  store <16 x i8> %r, ptr @buffer, align 16
  %lo = load i64, ptr @buffer, align 16
  %hip = getelementptr i64, ptr @buffer, i64 1
  %hi = load i64, ptr %hip, align 8
  %lok = icmp eq i64 %lo, 9221120237041090626
  %hik = icmp eq i64 %hi, 9218868437227405313
  %ok = and i1 %lok, %hik
  call void @check(i1 %ok, ptr @name14)
  ret void
}

@name15 = private constant [14 x i8] c"from.bytes.15\00"

define internal void @case15() {
  store i64 9221120237041090626, ptr @buffer, align 16
  %hip = getelementptr i64, ptr @buffer, i64 1
  store i64 9218868437227405313, ptr %hip, align 8
  %v = load <16 x i8>, ptr @buffer, align 16
  %r = call i128 @from_bytes(<16 x i8> %v)
  %ok = icmp eq i128 %r, 170058106710732674517298680085367226434
  call void @check(i1 %ok, ptr @name15)
  ret void
}

@name16 = private constant [12 x i8] c"to.bytes.16\00"

define internal void @case16() {
  %r = call <16 x i8> @to_bytes(i128 170141183460469231740910675752738881536)
  store <16 x i8> %r, ptr @buffer, align 16
  %lo = load i64, ptr @buffer, align 16
  %hip = getelementptr i64, ptr @buffer, i64 1
  %hi = load i64, ptr %hip, align 8
  %lok = icmp eq i64 %lo, 9223372036854775808
  %hik = icmp eq i64 %hi, 9223372036854775808
  %ok = and i1 %lok, %hik
  call void @check(i1 %ok, ptr @name16)
  ret void
}

@name17 = private constant [14 x i8] c"from.bytes.17\00"

define internal void @case17() {
  store i64 9223372036854775808, ptr @buffer, align 16
  %hip = getelementptr i64, ptr @buffer, i64 1
  store i64 9223372036854775808, ptr %hip, align 8
  %v = load <16 x i8>, ptr @buffer, align 16
  %r = call i128 @from_bytes(<16 x i8> %v)
  %ok = icmp eq i128 %r, 170141183460469231740910675752738881536
  call void @check(i1 %ok, ptr @name17)
  ret void
}

@name18 = private constant [13 x i8] c"to.shorts.18\00"

define internal void @case18() {
  %r = call <8 x i16> @to_shorts(i128 0)
  store <8 x i16> %r, ptr @buffer, align 16
  %lo = load i64, ptr @buffer, align 16
  %hip = getelementptr i64, ptr @buffer, i64 1
  %hi = load i64, ptr %hip, align 8
  %lok = icmp eq i64 %lo, 0
  %hik = icmp eq i64 %hi, 0
  %ok = and i1 %lok, %hik
  call void @check(i1 %ok, ptr @name18)
  ret void
}

@name19 = private constant [15 x i8] c"from.shorts.19\00"

define internal void @case19() {
  store i64 0, ptr @buffer, align 16
  %hip = getelementptr i64, ptr @buffer, i64 1
  store i64 0, ptr %hip, align 8
  %v = load <8 x i16>, ptr @buffer, align 16
  %r = call i128 @from_shorts(<8 x i16> %v)
  %ok = icmp eq i128 %r, 0
  call void @check(i1 %ok, ptr @name19)
  ret void
}

@name20 = private constant [13 x i8] c"to.shorts.20\00"

define internal void @case20() {
  %r = call <8 x i16> @to_shorts(i128 1)
  store <8 x i16> %r, ptr @buffer, align 16
  %lo = load i64, ptr @buffer, align 16
  %hip = getelementptr i64, ptr @buffer, i64 1
  %hi = load i64, ptr %hip, align 8
  %lok = icmp eq i64 %lo, 1
  %hik = icmp eq i64 %hi, 0
  %ok = and i1 %lok, %hik
  call void @check(i1 %ok, ptr @name20)
  ret void
}

@name21 = private constant [15 x i8] c"from.shorts.21\00"

define internal void @case21() {
  store i64 1, ptr @buffer, align 16
  %hip = getelementptr i64, ptr @buffer, i64 1
  store i64 0, ptr %hip, align 8
  %v = load <8 x i16>, ptr @buffer, align 16
  %r = call i128 @from_shorts(<8 x i16> %v)
  %ok = icmp eq i128 %r, 1
  call void @check(i1 %ok, ptr @name21)
  ret void
}

@name22 = private constant [13 x i8] c"to.shorts.22\00"

define internal void @case22() {
  %r = call <8 x i16> @to_shorts(i128 9223372036854775808)
  store <8 x i16> %r, ptr @buffer, align 16
  %lo = load i64, ptr @buffer, align 16
  %hip = getelementptr i64, ptr @buffer, i64 1
  %hi = load i64, ptr %hip, align 8
  %lok = icmp eq i64 %lo, 9223372036854775808
  %hik = icmp eq i64 %hi, 0
  %ok = and i1 %lok, %hik
  call void @check(i1 %ok, ptr @name22)
  ret void
}

@name23 = private constant [15 x i8] c"from.shorts.23\00"

define internal void @case23() {
  store i64 9223372036854775808, ptr @buffer, align 16
  %hip = getelementptr i64, ptr @buffer, i64 1
  store i64 0, ptr %hip, align 8
  %v = load <8 x i16>, ptr @buffer, align 16
  %r = call i128 @from_shorts(<8 x i16> %v)
  %ok = icmp eq i128 %r, 9223372036854775808
  call void @check(i1 %ok, ptr @name23)
  ret void
}

@name24 = private constant [13 x i8] c"to.shorts.24\00"

define internal void @case24() {
  %r = call <8 x i16> @to_shorts(i128 18446744073709551616)
  store <8 x i16> %r, ptr @buffer, align 16
  %lo = load i64, ptr @buffer, align 16
  %hip = getelementptr i64, ptr @buffer, i64 1
  %hi = load i64, ptr %hip, align 8
  %lok = icmp eq i64 %lo, 0
  %hik = icmp eq i64 %hi, 1
  %ok = and i1 %lok, %hik
  call void @check(i1 %ok, ptr @name24)
  ret void
}

@name25 = private constant [15 x i8] c"from.shorts.25\00"

define internal void @case25() {
  store i64 0, ptr @buffer, align 16
  %hip = getelementptr i64, ptr @buffer, i64 1
  store i64 1, ptr %hip, align 8
  %v = load <8 x i16>, ptr @buffer, align 16
  %r = call i128 @from_shorts(<8 x i16> %v)
  %ok = icmp eq i128 %r, 18446744073709551616
  call void @check(i1 %ok, ptr @name25)
  ret void
}

@name26 = private constant [13 x i8] c"to.shorts.26\00"

define internal void @case26() {
  %r = call <8 x i16> @to_shorts(i128 170141183460469231731687303715884105728)
  store <8 x i16> %r, ptr @buffer, align 16
  %lo = load i64, ptr @buffer, align 16
  %hip = getelementptr i64, ptr @buffer, i64 1
  %hi = load i64, ptr %hip, align 8
  %lok = icmp eq i64 %lo, 0
  %hik = icmp eq i64 %hi, 9223372036854775808
  %ok = and i1 %lok, %hik
  call void @check(i1 %ok, ptr @name26)
  ret void
}

@name27 = private constant [15 x i8] c"from.shorts.27\00"

define internal void @case27() {
  store i64 0, ptr @buffer, align 16
  %hip = getelementptr i64, ptr @buffer, i64 1
  store i64 9223372036854775808, ptr %hip, align 8
  %v = load <8 x i16>, ptr @buffer, align 16
  %r = call i128 @from_shorts(<8 x i16> %v)
  %ok = icmp eq i128 %r, 170141183460469231731687303715884105728
  call void @check(i1 %ok, ptr @name27)
  ret void
}

@name28 = private constant [13 x i8] c"to.shorts.28\00"

define internal void @case28() {
  %r = call <8 x i16> @to_shorts(i128 340282366920938463463374607431768211455)
  store <8 x i16> %r, ptr @buffer, align 16
  %lo = load i64, ptr @buffer, align 16
  %hip = getelementptr i64, ptr @buffer, i64 1
  %hi = load i64, ptr %hip, align 8
  %lok = icmp eq i64 %lo, 18446744073709551615
  %hik = icmp eq i64 %hi, 18446744073709551615
  %ok = and i1 %lok, %hik
  call void @check(i1 %ok, ptr @name28)
  ret void
}

@name29 = private constant [15 x i8] c"from.shorts.29\00"

define internal void @case29() {
  store i64 18446744073709551615, ptr @buffer, align 16
  %hip = getelementptr i64, ptr @buffer, i64 1
  store i64 18446744073709551615, ptr %hip, align 8
  %v = load <8 x i16>, ptr @buffer, align 16
  %r = call i128 @from_shorts(<8 x i16> %v)
  %ok = icmp eq i128 %r, 340282366920938463463374607431768211455
  call void @check(i1 %ok, ptr @name29)
  ret void
}

@name30 = private constant [13 x i8] c"to.shorts.30\00"

define internal void @case30() {
  %r = call <8 x i16> @to_shorts(i128 1512366075204170947332355369683137040)
  store <8 x i16> %r, ptr @buffer, align 16
  %lo = load i64, ptr @buffer, align 16
  %hip = getelementptr i64, ptr @buffer, i64 1
  %hi = load i64, ptr %hip, align 8
  %lok = icmp eq i64 %lo, 18364758544493064720
  %hik = icmp eq i64 %hi, 81985529216486895
  %ok = and i1 %lok, %hik
  call void @check(i1 %ok, ptr @name30)
  ret void
}

@name31 = private constant [15 x i8] c"from.shorts.31\00"

define internal void @case31() {
  store i64 18364758544493064720, ptr @buffer, align 16
  %hip = getelementptr i64, ptr @buffer, i64 1
  store i64 81985529216486895, ptr %hip, align 8
  %v = load <8 x i16>, ptr @buffer, align 16
  %r = call i128 @from_shorts(<8 x i16> %v)
  %ok = icmp eq i128 %r, 1512366075204170947332355369683137040
  call void @check(i1 %ok, ptr @name31)
  ret void
}

@name32 = private constant [13 x i8] c"to.shorts.32\00"

define internal void @case32() {
  %r = call <8 x i16> @to_shorts(i128 170058106710732674517298680085367226434)
  store <8 x i16> %r, ptr @buffer, align 16
  %lo = load i64, ptr @buffer, align 16
  %hip = getelementptr i64, ptr @buffer, i64 1
  %hi = load i64, ptr %hip, align 8
  %lok = icmp eq i64 %lo, 9221120237041090626
  %hik = icmp eq i64 %hi, 9218868437227405313
  %ok = and i1 %lok, %hik
  call void @check(i1 %ok, ptr @name32)
  ret void
}

@name33 = private constant [15 x i8] c"from.shorts.33\00"

define internal void @case33() {
  store i64 9221120237041090626, ptr @buffer, align 16
  %hip = getelementptr i64, ptr @buffer, i64 1
  store i64 9218868437227405313, ptr %hip, align 8
  %v = load <8 x i16>, ptr @buffer, align 16
  %r = call i128 @from_shorts(<8 x i16> %v)
  %ok = icmp eq i128 %r, 170058106710732674517298680085367226434
  call void @check(i1 %ok, ptr @name33)
  ret void
}

@name34 = private constant [13 x i8] c"to.shorts.34\00"

define internal void @case34() {
  %r = call <8 x i16> @to_shorts(i128 170141183460469231740910675752738881536)
  store <8 x i16> %r, ptr @buffer, align 16
  %lo = load i64, ptr @buffer, align 16
  %hip = getelementptr i64, ptr @buffer, i64 1
  %hi = load i64, ptr %hip, align 8
  %lok = icmp eq i64 %lo, 9223372036854775808
  %hik = icmp eq i64 %hi, 9223372036854775808
  %ok = and i1 %lok, %hik
  call void @check(i1 %ok, ptr @name34)
  ret void
}

@name35 = private constant [15 x i8] c"from.shorts.35\00"

define internal void @case35() {
  store i64 9223372036854775808, ptr @buffer, align 16
  %hip = getelementptr i64, ptr @buffer, i64 1
  store i64 9223372036854775808, ptr %hip, align 8
  %v = load <8 x i16>, ptr @buffer, align 16
  %r = call i128 @from_shorts(<8 x i16> %v)
  %ok = icmp eq i128 %r, 170141183460469231740910675752738881536
  call void @check(i1 %ok, ptr @name35)
  ret void
}

@name36 = private constant [11 x i8] c"to.ints.36\00"

define internal void @case36() {
  %r = call <4 x i32> @to_ints(i128 0)
  store <4 x i32> %r, ptr @buffer, align 16
  %lo = load i64, ptr @buffer, align 16
  %hip = getelementptr i64, ptr @buffer, i64 1
  %hi = load i64, ptr %hip, align 8
  %lok = icmp eq i64 %lo, 0
  %hik = icmp eq i64 %hi, 0
  %ok = and i1 %lok, %hik
  call void @check(i1 %ok, ptr @name36)
  ret void
}

@name37 = private constant [13 x i8] c"from.ints.37\00"

define internal void @case37() {
  store i64 0, ptr @buffer, align 16
  %hip = getelementptr i64, ptr @buffer, i64 1
  store i64 0, ptr %hip, align 8
  %v = load <4 x i32>, ptr @buffer, align 16
  %r = call i128 @from_ints(<4 x i32> %v)
  %ok = icmp eq i128 %r, 0
  call void @check(i1 %ok, ptr @name37)
  ret void
}

@name38 = private constant [11 x i8] c"to.ints.38\00"

define internal void @case38() {
  %r = call <4 x i32> @to_ints(i128 1)
  store <4 x i32> %r, ptr @buffer, align 16
  %lo = load i64, ptr @buffer, align 16
  %hip = getelementptr i64, ptr @buffer, i64 1
  %hi = load i64, ptr %hip, align 8
  %lok = icmp eq i64 %lo, 1
  %hik = icmp eq i64 %hi, 0
  %ok = and i1 %lok, %hik
  call void @check(i1 %ok, ptr @name38)
  ret void
}

@name39 = private constant [13 x i8] c"from.ints.39\00"

define internal void @case39() {
  store i64 1, ptr @buffer, align 16
  %hip = getelementptr i64, ptr @buffer, i64 1
  store i64 0, ptr %hip, align 8
  %v = load <4 x i32>, ptr @buffer, align 16
  %r = call i128 @from_ints(<4 x i32> %v)
  %ok = icmp eq i128 %r, 1
  call void @check(i1 %ok, ptr @name39)
  ret void
}

@name40 = private constant [11 x i8] c"to.ints.40\00"

define internal void @case40() {
  %r = call <4 x i32> @to_ints(i128 9223372036854775808)
  store <4 x i32> %r, ptr @buffer, align 16
  %lo = load i64, ptr @buffer, align 16
  %hip = getelementptr i64, ptr @buffer, i64 1
  %hi = load i64, ptr %hip, align 8
  %lok = icmp eq i64 %lo, 9223372036854775808
  %hik = icmp eq i64 %hi, 0
  %ok = and i1 %lok, %hik
  call void @check(i1 %ok, ptr @name40)
  ret void
}

@name41 = private constant [13 x i8] c"from.ints.41\00"

define internal void @case41() {
  store i64 9223372036854775808, ptr @buffer, align 16
  %hip = getelementptr i64, ptr @buffer, i64 1
  store i64 0, ptr %hip, align 8
  %v = load <4 x i32>, ptr @buffer, align 16
  %r = call i128 @from_ints(<4 x i32> %v)
  %ok = icmp eq i128 %r, 9223372036854775808
  call void @check(i1 %ok, ptr @name41)
  ret void
}

@name42 = private constant [11 x i8] c"to.ints.42\00"

define internal void @case42() {
  %r = call <4 x i32> @to_ints(i128 18446744073709551616)
  store <4 x i32> %r, ptr @buffer, align 16
  %lo = load i64, ptr @buffer, align 16
  %hip = getelementptr i64, ptr @buffer, i64 1
  %hi = load i64, ptr %hip, align 8
  %lok = icmp eq i64 %lo, 0
  %hik = icmp eq i64 %hi, 1
  %ok = and i1 %lok, %hik
  call void @check(i1 %ok, ptr @name42)
  ret void
}

@name43 = private constant [13 x i8] c"from.ints.43\00"

define internal void @case43() {
  store i64 0, ptr @buffer, align 16
  %hip = getelementptr i64, ptr @buffer, i64 1
  store i64 1, ptr %hip, align 8
  %v = load <4 x i32>, ptr @buffer, align 16
  %r = call i128 @from_ints(<4 x i32> %v)
  %ok = icmp eq i128 %r, 18446744073709551616
  call void @check(i1 %ok, ptr @name43)
  ret void
}

@name44 = private constant [11 x i8] c"to.ints.44\00"

define internal void @case44() {
  %r = call <4 x i32> @to_ints(i128 170141183460469231731687303715884105728)
  store <4 x i32> %r, ptr @buffer, align 16
  %lo = load i64, ptr @buffer, align 16
  %hip = getelementptr i64, ptr @buffer, i64 1
  %hi = load i64, ptr %hip, align 8
  %lok = icmp eq i64 %lo, 0
  %hik = icmp eq i64 %hi, 9223372036854775808
  %ok = and i1 %lok, %hik
  call void @check(i1 %ok, ptr @name44)
  ret void
}

@name45 = private constant [13 x i8] c"from.ints.45\00"

define internal void @case45() {
  store i64 0, ptr @buffer, align 16
  %hip = getelementptr i64, ptr @buffer, i64 1
  store i64 9223372036854775808, ptr %hip, align 8
  %v = load <4 x i32>, ptr @buffer, align 16
  %r = call i128 @from_ints(<4 x i32> %v)
  %ok = icmp eq i128 %r, 170141183460469231731687303715884105728
  call void @check(i1 %ok, ptr @name45)
  ret void
}

@name46 = private constant [11 x i8] c"to.ints.46\00"

define internal void @case46() {
  %r = call <4 x i32> @to_ints(i128 340282366920938463463374607431768211455)
  store <4 x i32> %r, ptr @buffer, align 16
  %lo = load i64, ptr @buffer, align 16
  %hip = getelementptr i64, ptr @buffer, i64 1
  %hi = load i64, ptr %hip, align 8
  %lok = icmp eq i64 %lo, 18446744073709551615
  %hik = icmp eq i64 %hi, 18446744073709551615
  %ok = and i1 %lok, %hik
  call void @check(i1 %ok, ptr @name46)
  ret void
}

@name47 = private constant [13 x i8] c"from.ints.47\00"

define internal void @case47() {
  store i64 18446744073709551615, ptr @buffer, align 16
  %hip = getelementptr i64, ptr @buffer, i64 1
  store i64 18446744073709551615, ptr %hip, align 8
  %v = load <4 x i32>, ptr @buffer, align 16
  %r = call i128 @from_ints(<4 x i32> %v)
  %ok = icmp eq i128 %r, 340282366920938463463374607431768211455
  call void @check(i1 %ok, ptr @name47)
  ret void
}

@name48 = private constant [11 x i8] c"to.ints.48\00"

define internal void @case48() {
  %r = call <4 x i32> @to_ints(i128 1512366075204170947332355369683137040)
  store <4 x i32> %r, ptr @buffer, align 16
  %lo = load i64, ptr @buffer, align 16
  %hip = getelementptr i64, ptr @buffer, i64 1
  %hi = load i64, ptr %hip, align 8
  %lok = icmp eq i64 %lo, 18364758544493064720
  %hik = icmp eq i64 %hi, 81985529216486895
  %ok = and i1 %lok, %hik
  call void @check(i1 %ok, ptr @name48)
  ret void
}

@name49 = private constant [13 x i8] c"from.ints.49\00"

define internal void @case49() {
  store i64 18364758544493064720, ptr @buffer, align 16
  %hip = getelementptr i64, ptr @buffer, i64 1
  store i64 81985529216486895, ptr %hip, align 8
  %v = load <4 x i32>, ptr @buffer, align 16
  %r = call i128 @from_ints(<4 x i32> %v)
  %ok = icmp eq i128 %r, 1512366075204170947332355369683137040
  call void @check(i1 %ok, ptr @name49)
  ret void
}

@name50 = private constant [11 x i8] c"to.ints.50\00"

define internal void @case50() {
  %r = call <4 x i32> @to_ints(i128 170058106710732674517298680085367226434)
  store <4 x i32> %r, ptr @buffer, align 16
  %lo = load i64, ptr @buffer, align 16
  %hip = getelementptr i64, ptr @buffer, i64 1
  %hi = load i64, ptr %hip, align 8
  %lok = icmp eq i64 %lo, 9221120237041090626
  %hik = icmp eq i64 %hi, 9218868437227405313
  %ok = and i1 %lok, %hik
  call void @check(i1 %ok, ptr @name50)
  ret void
}

@name51 = private constant [13 x i8] c"from.ints.51\00"

define internal void @case51() {
  store i64 9221120237041090626, ptr @buffer, align 16
  %hip = getelementptr i64, ptr @buffer, i64 1
  store i64 9218868437227405313, ptr %hip, align 8
  %v = load <4 x i32>, ptr @buffer, align 16
  %r = call i128 @from_ints(<4 x i32> %v)
  %ok = icmp eq i128 %r, 170058106710732674517298680085367226434
  call void @check(i1 %ok, ptr @name51)
  ret void
}

@name52 = private constant [11 x i8] c"to.ints.52\00"

define internal void @case52() {
  %r = call <4 x i32> @to_ints(i128 170141183460469231740910675752738881536)
  store <4 x i32> %r, ptr @buffer, align 16
  %lo = load i64, ptr @buffer, align 16
  %hip = getelementptr i64, ptr @buffer, i64 1
  %hi = load i64, ptr %hip, align 8
  %lok = icmp eq i64 %lo, 9223372036854775808
  %hik = icmp eq i64 %hi, 9223372036854775808
  %ok = and i1 %lok, %hik
  call void @check(i1 %ok, ptr @name52)
  ret void
}

@name53 = private constant [13 x i8] c"from.ints.53\00"

define internal void @case53() {
  store i64 9223372036854775808, ptr @buffer, align 16
  %hip = getelementptr i64, ptr @buffer, i64 1
  store i64 9223372036854775808, ptr %hip, align 8
  %v = load <4 x i32>, ptr @buffer, align 16
  %r = call i128 @from_ints(<4 x i32> %v)
  %ok = icmp eq i128 %r, 170141183460469231740910675752738881536
  call void @check(i1 %ok, ptr @name53)
  ret void
}

@name54 = private constant [12 x i8] c"to.words.54\00"

define internal void @case54() {
  %r = call <2 x i64> @to_words(i128 0)
  store <2 x i64> %r, ptr @buffer, align 16
  %lo = load i64, ptr @buffer, align 16
  %hip = getelementptr i64, ptr @buffer, i64 1
  %hi = load i64, ptr %hip, align 8
  %lok = icmp eq i64 %lo, 0
  %hik = icmp eq i64 %hi, 0
  %ok = and i1 %lok, %hik
  call void @check(i1 %ok, ptr @name54)
  ret void
}

@name55 = private constant [14 x i8] c"from.words.55\00"

define internal void @case55() {
  store i64 0, ptr @buffer, align 16
  %hip = getelementptr i64, ptr @buffer, i64 1
  store i64 0, ptr %hip, align 8
  %v = load <2 x i64>, ptr @buffer, align 16
  %r = call i128 @from_words(<2 x i64> %v)
  %ok = icmp eq i128 %r, 0
  call void @check(i1 %ok, ptr @name55)
  ret void
}

@name56 = private constant [12 x i8] c"to.words.56\00"

define internal void @case56() {
  %r = call <2 x i64> @to_words(i128 1)
  store <2 x i64> %r, ptr @buffer, align 16
  %lo = load i64, ptr @buffer, align 16
  %hip = getelementptr i64, ptr @buffer, i64 1
  %hi = load i64, ptr %hip, align 8
  %lok = icmp eq i64 %lo, 1
  %hik = icmp eq i64 %hi, 0
  %ok = and i1 %lok, %hik
  call void @check(i1 %ok, ptr @name56)
  ret void
}

@name57 = private constant [14 x i8] c"from.words.57\00"

define internal void @case57() {
  store i64 1, ptr @buffer, align 16
  %hip = getelementptr i64, ptr @buffer, i64 1
  store i64 0, ptr %hip, align 8
  %v = load <2 x i64>, ptr @buffer, align 16
  %r = call i128 @from_words(<2 x i64> %v)
  %ok = icmp eq i128 %r, 1
  call void @check(i1 %ok, ptr @name57)
  ret void
}

@name58 = private constant [12 x i8] c"to.words.58\00"

define internal void @case58() {
  %r = call <2 x i64> @to_words(i128 9223372036854775808)
  store <2 x i64> %r, ptr @buffer, align 16
  %lo = load i64, ptr @buffer, align 16
  %hip = getelementptr i64, ptr @buffer, i64 1
  %hi = load i64, ptr %hip, align 8
  %lok = icmp eq i64 %lo, 9223372036854775808
  %hik = icmp eq i64 %hi, 0
  %ok = and i1 %lok, %hik
  call void @check(i1 %ok, ptr @name58)
  ret void
}

@name59 = private constant [14 x i8] c"from.words.59\00"

define internal void @case59() {
  store i64 9223372036854775808, ptr @buffer, align 16
  %hip = getelementptr i64, ptr @buffer, i64 1
  store i64 0, ptr %hip, align 8
  %v = load <2 x i64>, ptr @buffer, align 16
  %r = call i128 @from_words(<2 x i64> %v)
  %ok = icmp eq i128 %r, 9223372036854775808
  call void @check(i1 %ok, ptr @name59)
  ret void
}

@name60 = private constant [12 x i8] c"to.words.60\00"

define internal void @case60() {
  %r = call <2 x i64> @to_words(i128 18446744073709551616)
  store <2 x i64> %r, ptr @buffer, align 16
  %lo = load i64, ptr @buffer, align 16
  %hip = getelementptr i64, ptr @buffer, i64 1
  %hi = load i64, ptr %hip, align 8
  %lok = icmp eq i64 %lo, 0
  %hik = icmp eq i64 %hi, 1
  %ok = and i1 %lok, %hik
  call void @check(i1 %ok, ptr @name60)
  ret void
}

@name61 = private constant [14 x i8] c"from.words.61\00"

define internal void @case61() {
  store i64 0, ptr @buffer, align 16
  %hip = getelementptr i64, ptr @buffer, i64 1
  store i64 1, ptr %hip, align 8
  %v = load <2 x i64>, ptr @buffer, align 16
  %r = call i128 @from_words(<2 x i64> %v)
  %ok = icmp eq i128 %r, 18446744073709551616
  call void @check(i1 %ok, ptr @name61)
  ret void
}

@name62 = private constant [12 x i8] c"to.words.62\00"

define internal void @case62() {
  %r = call <2 x i64> @to_words(i128 170141183460469231731687303715884105728)
  store <2 x i64> %r, ptr @buffer, align 16
  %lo = load i64, ptr @buffer, align 16
  %hip = getelementptr i64, ptr @buffer, i64 1
  %hi = load i64, ptr %hip, align 8
  %lok = icmp eq i64 %lo, 0
  %hik = icmp eq i64 %hi, 9223372036854775808
  %ok = and i1 %lok, %hik
  call void @check(i1 %ok, ptr @name62)
  ret void
}

@name63 = private constant [14 x i8] c"from.words.63\00"

define internal void @case63() {
  store i64 0, ptr @buffer, align 16
  %hip = getelementptr i64, ptr @buffer, i64 1
  store i64 9223372036854775808, ptr %hip, align 8
  %v = load <2 x i64>, ptr @buffer, align 16
  %r = call i128 @from_words(<2 x i64> %v)
  %ok = icmp eq i128 %r, 170141183460469231731687303715884105728
  call void @check(i1 %ok, ptr @name63)
  ret void
}

@name64 = private constant [12 x i8] c"to.words.64\00"

define internal void @case64() {
  %r = call <2 x i64> @to_words(i128 340282366920938463463374607431768211455)
  store <2 x i64> %r, ptr @buffer, align 16
  %lo = load i64, ptr @buffer, align 16
  %hip = getelementptr i64, ptr @buffer, i64 1
  %hi = load i64, ptr %hip, align 8
  %lok = icmp eq i64 %lo, 18446744073709551615
  %hik = icmp eq i64 %hi, 18446744073709551615
  %ok = and i1 %lok, %hik
  call void @check(i1 %ok, ptr @name64)
  ret void
}

@name65 = private constant [14 x i8] c"from.words.65\00"

define internal void @case65() {
  store i64 18446744073709551615, ptr @buffer, align 16
  %hip = getelementptr i64, ptr @buffer, i64 1
  store i64 18446744073709551615, ptr %hip, align 8
  %v = load <2 x i64>, ptr @buffer, align 16
  %r = call i128 @from_words(<2 x i64> %v)
  %ok = icmp eq i128 %r, 340282366920938463463374607431768211455
  call void @check(i1 %ok, ptr @name65)
  ret void
}

@name66 = private constant [12 x i8] c"to.words.66\00"

define internal void @case66() {
  %r = call <2 x i64> @to_words(i128 1512366075204170947332355369683137040)
  store <2 x i64> %r, ptr @buffer, align 16
  %lo = load i64, ptr @buffer, align 16
  %hip = getelementptr i64, ptr @buffer, i64 1
  %hi = load i64, ptr %hip, align 8
  %lok = icmp eq i64 %lo, 18364758544493064720
  %hik = icmp eq i64 %hi, 81985529216486895
  %ok = and i1 %lok, %hik
  call void @check(i1 %ok, ptr @name66)
  ret void
}

@name67 = private constant [14 x i8] c"from.words.67\00"

define internal void @case67() {
  store i64 18364758544493064720, ptr @buffer, align 16
  %hip = getelementptr i64, ptr @buffer, i64 1
  store i64 81985529216486895, ptr %hip, align 8
  %v = load <2 x i64>, ptr @buffer, align 16
  %r = call i128 @from_words(<2 x i64> %v)
  %ok = icmp eq i128 %r, 1512366075204170947332355369683137040
  call void @check(i1 %ok, ptr @name67)
  ret void
}

@name68 = private constant [12 x i8] c"to.words.68\00"

define internal void @case68() {
  %r = call <2 x i64> @to_words(i128 170058106710732674517298680085367226434)
  store <2 x i64> %r, ptr @buffer, align 16
  %lo = load i64, ptr @buffer, align 16
  %hip = getelementptr i64, ptr @buffer, i64 1
  %hi = load i64, ptr %hip, align 8
  %lok = icmp eq i64 %lo, 9221120237041090626
  %hik = icmp eq i64 %hi, 9218868437227405313
  %ok = and i1 %lok, %hik
  call void @check(i1 %ok, ptr @name68)
  ret void
}

@name69 = private constant [14 x i8] c"from.words.69\00"

define internal void @case69() {
  store i64 9221120237041090626, ptr @buffer, align 16
  %hip = getelementptr i64, ptr @buffer, i64 1
  store i64 9218868437227405313, ptr %hip, align 8
  %v = load <2 x i64>, ptr @buffer, align 16
  %r = call i128 @from_words(<2 x i64> %v)
  %ok = icmp eq i128 %r, 170058106710732674517298680085367226434
  call void @check(i1 %ok, ptr @name69)
  ret void
}

@name70 = private constant [12 x i8] c"to.words.70\00"

define internal void @case70() {
  %r = call <2 x i64> @to_words(i128 170141183460469231740910675752738881536)
  store <2 x i64> %r, ptr @buffer, align 16
  %lo = load i64, ptr @buffer, align 16
  %hip = getelementptr i64, ptr @buffer, i64 1
  %hi = load i64, ptr %hip, align 8
  %lok = icmp eq i64 %lo, 9223372036854775808
  %hik = icmp eq i64 %hi, 9223372036854775808
  %ok = and i1 %lok, %hik
  call void @check(i1 %ok, ptr @name70)
  ret void
}

@name71 = private constant [14 x i8] c"from.words.71\00"

define internal void @case71() {
  store i64 9223372036854775808, ptr @buffer, align 16
  %hip = getelementptr i64, ptr @buffer, i64 1
  store i64 9223372036854775808, ptr %hip, align 8
  %v = load <2 x i64>, ptr @buffer, align 16
  %r = call i128 @from_words(<2 x i64> %v)
  %ok = icmp eq i128 %r, 170141183460469231740910675752738881536
  call void @check(i1 %ok, ptr @name71)
  ret void
}

@name72 = private constant [13 x i8] c"to.floats.72\00"

define internal void @case72() {
  %r = call <4 x float> @to_floats(i128 0)
  store <4 x float> %r, ptr @buffer, align 16
  %lo = load i64, ptr @buffer, align 16
  %hip = getelementptr i64, ptr @buffer, i64 1
  %hi = load i64, ptr %hip, align 8
  %lok = icmp eq i64 %lo, 0
  %hik = icmp eq i64 %hi, 0
  %ok = and i1 %lok, %hik
  call void @check(i1 %ok, ptr @name72)
  ret void
}

@name73 = private constant [15 x i8] c"from.floats.73\00"

define internal void @case73() {
  store i64 0, ptr @buffer, align 16
  %hip = getelementptr i64, ptr @buffer, i64 1
  store i64 0, ptr %hip, align 8
  %v = load <4 x float>, ptr @buffer, align 16
  %r = call i128 @from_floats(<4 x float> %v)
  %ok = icmp eq i128 %r, 0
  call void @check(i1 %ok, ptr @name73)
  ret void
}

@name74 = private constant [13 x i8] c"to.floats.74\00"

define internal void @case74() {
  %r = call <4 x float> @to_floats(i128 1)
  store <4 x float> %r, ptr @buffer, align 16
  %lo = load i64, ptr @buffer, align 16
  %hip = getelementptr i64, ptr @buffer, i64 1
  %hi = load i64, ptr %hip, align 8
  %lok = icmp eq i64 %lo, 1
  %hik = icmp eq i64 %hi, 0
  %ok = and i1 %lok, %hik
  call void @check(i1 %ok, ptr @name74)
  ret void
}

@name75 = private constant [15 x i8] c"from.floats.75\00"

define internal void @case75() {
  store i64 1, ptr @buffer, align 16
  %hip = getelementptr i64, ptr @buffer, i64 1
  store i64 0, ptr %hip, align 8
  %v = load <4 x float>, ptr @buffer, align 16
  %r = call i128 @from_floats(<4 x float> %v)
  %ok = icmp eq i128 %r, 1
  call void @check(i1 %ok, ptr @name75)
  ret void
}

@name76 = private constant [13 x i8] c"to.floats.76\00"

define internal void @case76() {
  %r = call <4 x float> @to_floats(i128 9223372036854775808)
  store <4 x float> %r, ptr @buffer, align 16
  %lo = load i64, ptr @buffer, align 16
  %hip = getelementptr i64, ptr @buffer, i64 1
  %hi = load i64, ptr %hip, align 8
  %lok = icmp eq i64 %lo, 9223372036854775808
  %hik = icmp eq i64 %hi, 0
  %ok = and i1 %lok, %hik
  call void @check(i1 %ok, ptr @name76)
  ret void
}

@name77 = private constant [15 x i8] c"from.floats.77\00"

define internal void @case77() {
  store i64 9223372036854775808, ptr @buffer, align 16
  %hip = getelementptr i64, ptr @buffer, i64 1
  store i64 0, ptr %hip, align 8
  %v = load <4 x float>, ptr @buffer, align 16
  %r = call i128 @from_floats(<4 x float> %v)
  %ok = icmp eq i128 %r, 9223372036854775808
  call void @check(i1 %ok, ptr @name77)
  ret void
}

@name78 = private constant [13 x i8] c"to.floats.78\00"

define internal void @case78() {
  %r = call <4 x float> @to_floats(i128 18446744073709551616)
  store <4 x float> %r, ptr @buffer, align 16
  %lo = load i64, ptr @buffer, align 16
  %hip = getelementptr i64, ptr @buffer, i64 1
  %hi = load i64, ptr %hip, align 8
  %lok = icmp eq i64 %lo, 0
  %hik = icmp eq i64 %hi, 1
  %ok = and i1 %lok, %hik
  call void @check(i1 %ok, ptr @name78)
  ret void
}

@name79 = private constant [15 x i8] c"from.floats.79\00"

define internal void @case79() {
  store i64 0, ptr @buffer, align 16
  %hip = getelementptr i64, ptr @buffer, i64 1
  store i64 1, ptr %hip, align 8
  %v = load <4 x float>, ptr @buffer, align 16
  %r = call i128 @from_floats(<4 x float> %v)
  %ok = icmp eq i128 %r, 18446744073709551616
  call void @check(i1 %ok, ptr @name79)
  ret void
}

@name80 = private constant [13 x i8] c"to.floats.80\00"

define internal void @case80() {
  %r = call <4 x float> @to_floats(i128 170141183460469231731687303715884105728)
  store <4 x float> %r, ptr @buffer, align 16
  %lo = load i64, ptr @buffer, align 16
  %hip = getelementptr i64, ptr @buffer, i64 1
  %hi = load i64, ptr %hip, align 8
  %lok = icmp eq i64 %lo, 0
  %hik = icmp eq i64 %hi, 9223372036854775808
  %ok = and i1 %lok, %hik
  call void @check(i1 %ok, ptr @name80)
  ret void
}

@name81 = private constant [15 x i8] c"from.floats.81\00"

define internal void @case81() {
  store i64 0, ptr @buffer, align 16
  %hip = getelementptr i64, ptr @buffer, i64 1
  store i64 9223372036854775808, ptr %hip, align 8
  %v = load <4 x float>, ptr @buffer, align 16
  %r = call i128 @from_floats(<4 x float> %v)
  %ok = icmp eq i128 %r, 170141183460469231731687303715884105728
  call void @check(i1 %ok, ptr @name81)
  ret void
}

@name82 = private constant [13 x i8] c"to.floats.82\00"

define internal void @case82() {
  %r = call <4 x float> @to_floats(i128 340282366920938463463374607431768211455)
  store <4 x float> %r, ptr @buffer, align 16
  %lo = load i64, ptr @buffer, align 16
  %hip = getelementptr i64, ptr @buffer, i64 1
  %hi = load i64, ptr %hip, align 8
  %lok = icmp eq i64 %lo, 18446744073709551615
  %hik = icmp eq i64 %hi, 18446744073709551615
  %ok = and i1 %lok, %hik
  call void @check(i1 %ok, ptr @name82)
  ret void
}

@name83 = private constant [15 x i8] c"from.floats.83\00"

define internal void @case83() {
  store i64 18446744073709551615, ptr @buffer, align 16
  %hip = getelementptr i64, ptr @buffer, i64 1
  store i64 18446744073709551615, ptr %hip, align 8
  %v = load <4 x float>, ptr @buffer, align 16
  %r = call i128 @from_floats(<4 x float> %v)
  %ok = icmp eq i128 %r, 340282366920938463463374607431768211455
  call void @check(i1 %ok, ptr @name83)
  ret void
}

@name84 = private constant [13 x i8] c"to.floats.84\00"

define internal void @case84() {
  %r = call <4 x float> @to_floats(i128 1512366075204170947332355369683137040)
  store <4 x float> %r, ptr @buffer, align 16
  %lo = load i64, ptr @buffer, align 16
  %hip = getelementptr i64, ptr @buffer, i64 1
  %hi = load i64, ptr %hip, align 8
  %lok = icmp eq i64 %lo, 18364758544493064720
  %hik = icmp eq i64 %hi, 81985529216486895
  %ok = and i1 %lok, %hik
  call void @check(i1 %ok, ptr @name84)
  ret void
}

@name85 = private constant [15 x i8] c"from.floats.85\00"

define internal void @case85() {
  store i64 18364758544493064720, ptr @buffer, align 16
  %hip = getelementptr i64, ptr @buffer, i64 1
  store i64 81985529216486895, ptr %hip, align 8
  %v = load <4 x float>, ptr @buffer, align 16
  %r = call i128 @from_floats(<4 x float> %v)
  %ok = icmp eq i128 %r, 1512366075204170947332355369683137040
  call void @check(i1 %ok, ptr @name85)
  ret void
}

@name86 = private constant [13 x i8] c"to.floats.86\00"

define internal void @case86() {
  %r = call <4 x float> @to_floats(i128 170058106710732674517298680085367226434)
  store <4 x float> %r, ptr @buffer, align 16
  %lo = load i64, ptr @buffer, align 16
  %hip = getelementptr i64, ptr @buffer, i64 1
  %hi = load i64, ptr %hip, align 8
  %lok = icmp eq i64 %lo, 9221120237041090626
  %hik = icmp eq i64 %hi, 9218868437227405313
  %ok = and i1 %lok, %hik
  call void @check(i1 %ok, ptr @name86)
  ret void
}

@name87 = private constant [15 x i8] c"from.floats.87\00"

define internal void @case87() {
  store i64 9221120237041090626, ptr @buffer, align 16
  %hip = getelementptr i64, ptr @buffer, i64 1
  store i64 9218868437227405313, ptr %hip, align 8
  %v = load <4 x float>, ptr @buffer, align 16
  %r = call i128 @from_floats(<4 x float> %v)
  %ok = icmp eq i128 %r, 170058106710732674517298680085367226434
  call void @check(i1 %ok, ptr @name87)
  ret void
}

@name88 = private constant [13 x i8] c"to.floats.88\00"

define internal void @case88() {
  %r = call <4 x float> @to_floats(i128 170141183460469231740910675752738881536)
  store <4 x float> %r, ptr @buffer, align 16
  %lo = load i64, ptr @buffer, align 16
  %hip = getelementptr i64, ptr @buffer, i64 1
  %hi = load i64, ptr %hip, align 8
  %lok = icmp eq i64 %lo, 9223372036854775808
  %hik = icmp eq i64 %hi, 9223372036854775808
  %ok = and i1 %lok, %hik
  call void @check(i1 %ok, ptr @name88)
  ret void
}

@name89 = private constant [15 x i8] c"from.floats.89\00"

define internal void @case89() {
  store i64 9223372036854775808, ptr @buffer, align 16
  %hip = getelementptr i64, ptr @buffer, i64 1
  store i64 9223372036854775808, ptr %hip, align 8
  %v = load <4 x float>, ptr @buffer, align 16
  %r = call i128 @from_floats(<4 x float> %v)
  %ok = icmp eq i128 %r, 170141183460469231740910675752738881536
  call void @check(i1 %ok, ptr @name89)
  ret void
}

@name90 = private constant [14 x i8] c"to.doubles.90\00"

define internal void @case90() {
  %r = call <2 x double> @to_doubles(i128 0)
  store <2 x double> %r, ptr @buffer, align 16
  %lo = load i64, ptr @buffer, align 16
  %hip = getelementptr i64, ptr @buffer, i64 1
  %hi = load i64, ptr %hip, align 8
  %lok = icmp eq i64 %lo, 0
  %hik = icmp eq i64 %hi, 0
  %ok = and i1 %lok, %hik
  call void @check(i1 %ok, ptr @name90)
  ret void
}

@name91 = private constant [16 x i8] c"from.doubles.91\00"

define internal void @case91() {
  store i64 0, ptr @buffer, align 16
  %hip = getelementptr i64, ptr @buffer, i64 1
  store i64 0, ptr %hip, align 8
  %v = load <2 x double>, ptr @buffer, align 16
  %r = call i128 @from_doubles(<2 x double> %v)
  %ok = icmp eq i128 %r, 0
  call void @check(i1 %ok, ptr @name91)
  ret void
}

@name92 = private constant [14 x i8] c"to.doubles.92\00"

define internal void @case92() {
  %r = call <2 x double> @to_doubles(i128 1)
  store <2 x double> %r, ptr @buffer, align 16
  %lo = load i64, ptr @buffer, align 16
  %hip = getelementptr i64, ptr @buffer, i64 1
  %hi = load i64, ptr %hip, align 8
  %lok = icmp eq i64 %lo, 1
  %hik = icmp eq i64 %hi, 0
  %ok = and i1 %lok, %hik
  call void @check(i1 %ok, ptr @name92)
  ret void
}

@name93 = private constant [16 x i8] c"from.doubles.93\00"

define internal void @case93() {
  store i64 1, ptr @buffer, align 16
  %hip = getelementptr i64, ptr @buffer, i64 1
  store i64 0, ptr %hip, align 8
  %v = load <2 x double>, ptr @buffer, align 16
  %r = call i128 @from_doubles(<2 x double> %v)
  %ok = icmp eq i128 %r, 1
  call void @check(i1 %ok, ptr @name93)
  ret void
}

@name94 = private constant [14 x i8] c"to.doubles.94\00"

define internal void @case94() {
  %r = call <2 x double> @to_doubles(i128 9223372036854775808)
  store <2 x double> %r, ptr @buffer, align 16
  %lo = load i64, ptr @buffer, align 16
  %hip = getelementptr i64, ptr @buffer, i64 1
  %hi = load i64, ptr %hip, align 8
  %lok = icmp eq i64 %lo, 9223372036854775808
  %hik = icmp eq i64 %hi, 0
  %ok = and i1 %lok, %hik
  call void @check(i1 %ok, ptr @name94)
  ret void
}

@name95 = private constant [16 x i8] c"from.doubles.95\00"

define internal void @case95() {
  store i64 9223372036854775808, ptr @buffer, align 16
  %hip = getelementptr i64, ptr @buffer, i64 1
  store i64 0, ptr %hip, align 8
  %v = load <2 x double>, ptr @buffer, align 16
  %r = call i128 @from_doubles(<2 x double> %v)
  %ok = icmp eq i128 %r, 9223372036854775808
  call void @check(i1 %ok, ptr @name95)
  ret void
}

@name96 = private constant [14 x i8] c"to.doubles.96\00"

define internal void @case96() {
  %r = call <2 x double> @to_doubles(i128 18446744073709551616)
  store <2 x double> %r, ptr @buffer, align 16
  %lo = load i64, ptr @buffer, align 16
  %hip = getelementptr i64, ptr @buffer, i64 1
  %hi = load i64, ptr %hip, align 8
  %lok = icmp eq i64 %lo, 0
  %hik = icmp eq i64 %hi, 1
  %ok = and i1 %lok, %hik
  call void @check(i1 %ok, ptr @name96)
  ret void
}

@name97 = private constant [16 x i8] c"from.doubles.97\00"

define internal void @case97() {
  store i64 0, ptr @buffer, align 16
  %hip = getelementptr i64, ptr @buffer, i64 1
  store i64 1, ptr %hip, align 8
  %v = load <2 x double>, ptr @buffer, align 16
  %r = call i128 @from_doubles(<2 x double> %v)
  %ok = icmp eq i128 %r, 18446744073709551616
  call void @check(i1 %ok, ptr @name97)
  ret void
}

@name98 = private constant [14 x i8] c"to.doubles.98\00"

define internal void @case98() {
  %r = call <2 x double> @to_doubles(i128 170141183460469231731687303715884105728)
  store <2 x double> %r, ptr @buffer, align 16
  %lo = load i64, ptr @buffer, align 16
  %hip = getelementptr i64, ptr @buffer, i64 1
  %hi = load i64, ptr %hip, align 8
  %lok = icmp eq i64 %lo, 0
  %hik = icmp eq i64 %hi, 9223372036854775808
  %ok = and i1 %lok, %hik
  call void @check(i1 %ok, ptr @name98)
  ret void
}

@name99 = private constant [16 x i8] c"from.doubles.99\00"

define internal void @case99() {
  store i64 0, ptr @buffer, align 16
  %hip = getelementptr i64, ptr @buffer, i64 1
  store i64 9223372036854775808, ptr %hip, align 8
  %v = load <2 x double>, ptr @buffer, align 16
  %r = call i128 @from_doubles(<2 x double> %v)
  %ok = icmp eq i128 %r, 170141183460469231731687303715884105728
  call void @check(i1 %ok, ptr @name99)
  ret void
}

@name100 = private constant [15 x i8] c"to.doubles.100\00"

define internal void @case100() {
  %r = call <2 x double> @to_doubles(i128 340282366920938463463374607431768211455)
  store <2 x double> %r, ptr @buffer, align 16
  %lo = load i64, ptr @buffer, align 16
  %hip = getelementptr i64, ptr @buffer, i64 1
  %hi = load i64, ptr %hip, align 8
  %lok = icmp eq i64 %lo, 18446744073709551615
  %hik = icmp eq i64 %hi, 18446744073709551615
  %ok = and i1 %lok, %hik
  call void @check(i1 %ok, ptr @name100)
  ret void
}

@name101 = private constant [17 x i8] c"from.doubles.101\00"

define internal void @case101() {
  store i64 18446744073709551615, ptr @buffer, align 16
  %hip = getelementptr i64, ptr @buffer, i64 1
  store i64 18446744073709551615, ptr %hip, align 8
  %v = load <2 x double>, ptr @buffer, align 16
  %r = call i128 @from_doubles(<2 x double> %v)
  %ok = icmp eq i128 %r, 340282366920938463463374607431768211455
  call void @check(i1 %ok, ptr @name101)
  ret void
}

@name102 = private constant [15 x i8] c"to.doubles.102\00"

define internal void @case102() {
  %r = call <2 x double> @to_doubles(i128 1512366075204170947332355369683137040)
  store <2 x double> %r, ptr @buffer, align 16
  %lo = load i64, ptr @buffer, align 16
  %hip = getelementptr i64, ptr @buffer, i64 1
  %hi = load i64, ptr %hip, align 8
  %lok = icmp eq i64 %lo, 18364758544493064720
  %hik = icmp eq i64 %hi, 81985529216486895
  %ok = and i1 %lok, %hik
  call void @check(i1 %ok, ptr @name102)
  ret void
}

@name103 = private constant [17 x i8] c"from.doubles.103\00"

define internal void @case103() {
  store i64 18364758544493064720, ptr @buffer, align 16
  %hip = getelementptr i64, ptr @buffer, i64 1
  store i64 81985529216486895, ptr %hip, align 8
  %v = load <2 x double>, ptr @buffer, align 16
  %r = call i128 @from_doubles(<2 x double> %v)
  %ok = icmp eq i128 %r, 1512366075204170947332355369683137040
  call void @check(i1 %ok, ptr @name103)
  ret void
}

@name104 = private constant [15 x i8] c"to.doubles.104\00"

define internal void @case104() {
  %r = call <2 x double> @to_doubles(i128 170058106710732674517298680085367226434)
  store <2 x double> %r, ptr @buffer, align 16
  %lo = load i64, ptr @buffer, align 16
  %hip = getelementptr i64, ptr @buffer, i64 1
  %hi = load i64, ptr %hip, align 8
  %lok = icmp eq i64 %lo, 9221120237041090626
  %hik = icmp eq i64 %hi, 9218868437227405313
  %ok = and i1 %lok, %hik
  call void @check(i1 %ok, ptr @name104)
  ret void
}

@name105 = private constant [17 x i8] c"from.doubles.105\00"

define internal void @case105() {
  store i64 9221120237041090626, ptr @buffer, align 16
  %hip = getelementptr i64, ptr @buffer, i64 1
  store i64 9218868437227405313, ptr %hip, align 8
  %v = load <2 x double>, ptr @buffer, align 16
  %r = call i128 @from_doubles(<2 x double> %v)
  %ok = icmp eq i128 %r, 170058106710732674517298680085367226434
  call void @check(i1 %ok, ptr @name105)
  ret void
}

@name106 = private constant [15 x i8] c"to.doubles.106\00"

define internal void @case106() {
  %r = call <2 x double> @to_doubles(i128 170141183460469231740910675752738881536)
  store <2 x double> %r, ptr @buffer, align 16
  %lo = load i64, ptr @buffer, align 16
  %hip = getelementptr i64, ptr @buffer, i64 1
  %hi = load i64, ptr %hip, align 8
  %lok = icmp eq i64 %lo, 9223372036854775808
  %hik = icmp eq i64 %hi, 9223372036854775808
  %ok = and i1 %lok, %hik
  call void @check(i1 %ok, ptr @name106)
  ret void
}

@name107 = private constant [17 x i8] c"from.doubles.107\00"

define internal void @case107() {
  store i64 9223372036854775808, ptr @buffer, align 16
  %hip = getelementptr i64, ptr @buffer, i64 1
  store i64 9223372036854775808, ptr %hip, align 8
  %v = load <2 x double>, ptr @buffer, align 16
  %r = call i128 @from_doubles(<2 x double> %v)
  %ok = icmp eq i128 %r, 170141183460469231740910675752738881536
  call void @check(i1 %ok, ptr @name107)
  ret void
}

@name108 = private constant [14 x i8] c"sum.bytes.108\00"

define internal void @case108() {
  %r = call i128 @sum_bytes(i128 0, i128 172148077542963347852228697978861162384)
  %ok = icmp eq i128 %r, 172148077542963347852228697978861162384
  call void @check(i1 %ok, ptr @name108)
  ret void
}

@name109 = private constant [17 x i8] c"reverse.ints.109\00"

define internal void @case109() {
  %r = call i128 @reverse_ints(i128 0)
  %ok = icmp eq i128 %r, 0
  call void @check(i1 %ok, ptr @name109)
  ret void
}

@name110 = private constant [16 x i8] c"single.lane.110\00"

define internal void @case110() {
  %r = call i128 @single_lane(i128 0)
  %ok = icmp eq i128 %r, 0
  call void @check(i1 %ok, ptr @name110)
  ret void
}

@name111 = private constant [19 x i8] c"clear.mask.bit.111\00"

define internal void @case111() {
  %r = call i128 @clear_mask_bit(i128 0)
  %ok = icmp eq i128 %r, 0
  call void @check(i1 %ok, ptr @name111)
  ret void
}

@name112 = private constant [14 x i8] c"sum.bytes.112\00"

define internal void @case112() {
  %r = call i128 @sum_bytes(i128 1, i128 172148077542963347852228697978861162384)
  %ok = icmp eq i128 %r, 172148077542963347852228697978861162385
  call void @check(i1 %ok, ptr @name112)
  ret void
}

@name113 = private constant [17 x i8] c"reverse.ints.113\00"

define internal void @case113() {
  %r = call i128 @reverse_ints(i128 1)
  %ok = icmp eq i128 %r, 79228162514264337593543950336
  call void @check(i1 %ok, ptr @name113)
  ret void
}

@name114 = private constant [16 x i8] c"single.lane.114\00"

define internal void @case114() {
  %r = call i128 @single_lane(i128 1)
  %ok = icmp eq i128 %r, 2
  call void @check(i1 %ok, ptr @name114)
  ret void
}

@name115 = private constant [19 x i8] c"clear.mask.bit.115\00"

define internal void @case115() {
  %r = call i128 @clear_mask_bit(i128 1)
  %ok = icmp eq i128 %r, 1
  call void @check(i1 %ok, ptr @name115)
  ret void
}

@name116 = private constant [14 x i8] c"sum.bytes.116\00"

define internal void @case116() {
  %r = call i128 @sum_bytes(i128 9223372036854775808, i128 172148077542963347852228697978861162384)
  %ok = icmp eq i128 %r, 172148077542963347843005325942006386576
  call void @check(i1 %ok, ptr @name116)
  ret void
}

@name117 = private constant [17 x i8] c"reverse.ints.117\00"

define internal void @case117() {
  %r = call i128 @reverse_ints(i128 9223372036854775808)
  %ok = icmp eq i128 %r, 39614081257132168796771975168
  call void @check(i1 %ok, ptr @name117)
  ret void
}

@name118 = private constant [16 x i8] c"single.lane.118\00"

define internal void @case118() {
  %r = call i128 @single_lane(i128 9223372036854775808)
  %ok = icmp eq i128 %r, 18446744073709551616
  call void @check(i1 %ok, ptr @name118)
  ret void
}

@name119 = private constant [19 x i8] c"clear.mask.bit.119\00"

define internal void @case119() {
  %r = call i128 @clear_mask_bit(i128 9223372036854775808)
  %ok = icmp eq i128 %r, 0
  call void @check(i1 %ok, ptr @name119)
  ret void
}

@name120 = private constant [14 x i8] c"sum.bytes.120\00"

define internal void @case120() {
  %r = call i128 @sum_bytes(i128 18446744073709551616, i128 172148077542963347852228697978861162384)
  %ok = icmp eq i128 %r, 172148077542963347870675442052570714000
  call void @check(i1 %ok, ptr @name120)
  ret void
}

@name121 = private constant [17 x i8] c"reverse.ints.121\00"

define internal void @case121() {
  %r = call i128 @reverse_ints(i128 18446744073709551616)
  %ok = icmp eq i128 %r, 4294967296
  call void @check(i1 %ok, ptr @name121)
  ret void
}

@name122 = private constant [16 x i8] c"single.lane.122\00"

define internal void @case122() {
  %r = call i128 @single_lane(i128 18446744073709551616)
  %ok = icmp eq i128 %r, 36893488147419103232
  call void @check(i1 %ok, ptr @name122)
  ret void
}

@name123 = private constant [19 x i8] c"clear.mask.bit.123\00"

define internal void @case123() {
  %r = call i128 @clear_mask_bit(i128 18446744073709551616)
  %ok = icmp eq i128 %r, 18446744073709551616
  call void @check(i1 %ok, ptr @name123)
  ret void
}

@name124 = private constant [14 x i8] c"sum.bytes.124\00"

define internal void @case124() {
  %r = call i128 @sum_bytes(i128 170141183460469231731687303715884105728, i128 172148077542963347852228697978861162384)
  %ok = icmp eq i128 %r, 2006894082494116120541394262977056656
  call void @check(i1 %ok, ptr @name124)
  ret void
}

@name125 = private constant [17 x i8] c"reverse.ints.125\00"

define internal void @case125() {
  %r = call i128 @reverse_ints(i128 170141183460469231731687303715884105728)
  %ok = icmp eq i128 %r, 2147483648
  call void @check(i1 %ok, ptr @name125)
  ret void
}

@name126 = private constant [16 x i8] c"single.lane.126\00"

define internal void @case126() {
  %r = call i128 @single_lane(i128 170141183460469231731687303715884105728)
  %ok = icmp eq i128 %r, 0
  call void @check(i1 %ok, ptr @name126)
  ret void
}

@name127 = private constant [19 x i8] c"clear.mask.bit.127\00"

define internal void @case127() {
  %r = call i128 @clear_mask_bit(i128 170141183460469231731687303715884105728)
  %ok = icmp eq i128 %r, 170141183460469231731687303715884105728
  call void @check(i1 %ok, ptr @name127)
  ret void
}

@name128 = private constant [14 x i8] c"sum.bytes.128\00"

define internal void @case128() {
  %r = call i128 @sum_bytes(i128 340282366920938463463374607431768211455, i128 172148077542963347852228697978861162384)
  %ok = icmp eq i128 %r, 170813636888371432309235072067364032143
  call void @check(i1 %ok, ptr @name128)
  ret void
}

@name129 = private constant [17 x i8] c"reverse.ints.129\00"

define internal void @case129() {
  %r = call i128 @reverse_ints(i128 340282366920938463463374607431768211455)
  %ok = icmp eq i128 %r, 340282366920938463463374607431768211455
  call void @check(i1 %ok, ptr @name129)
  ret void
}

@name130 = private constant [16 x i8] c"single.lane.130\00"

define internal void @case130() {
  %r = call i128 @single_lane(i128 340282366920938463463374607431768211455)
  %ok = icmp eq i128 %r, 340282366920938463463374607431768211454
  call void @check(i1 %ok, ptr @name130)
  ret void
}

@name131 = private constant [19 x i8] c"clear.mask.bit.131\00"

define internal void @case131() {
  %r = call i128 @clear_mask_bit(i128 340282366920938463463374607431768211455)
  %ok = icmp eq i128 %r, 340282366920938463454151235394913435647
  call void @check(i1 %ok, ptr @name131)
  ret void
}

@name132 = private constant [14 x i8] c"sum.bytes.132\00"

define internal void @case132() {
  %r = call i128 @sum_bytes(i128 1512366075204170947332355369683137040, i128 172148077542963347852228697978861162384)
  %ok = icmp eq i128 %r, 173660443538628657608770188940924862880
  call void @check(i1 %ok, ptr @name132)
  ret void
}

@name133 = private constant [17 x i8] c"reverse.ints.133\00"

define internal void @case133() {
  %r = call i128 @reverse_ints(i128 1512366075204170947332355369683137040)
  %ok = icmp eq i128 %r, 157286071905743818684124421527007610215
  call void @check(i1 %ok, ptr @name133)
  ret void
}

@name134 = private constant [16 x i8] c"single.lane.134\00"

define internal void @case134() {
  %r = call i128 @single_lane(i128 1512366075204170947332355369683137040)
  %ok = icmp eq i128 %r, 3024732150408341894664710739366274080
  call void @check(i1 %ok, ptr @name134)
  ret void
}

@name135 = private constant [19 x i8] c"clear.mask.bit.135\00"

define internal void @case135() {
  %r = call i128 @clear_mask_bit(i128 1512366075204170947332355369683137040)
  %ok = icmp eq i128 %r, 1512366075204170938108983332828361232
  call void @check(i1 %ok, ptr @name135)
  ret void
}

@name136 = private constant [14 x i8] c"sum.bytes.136\00"

define internal void @case136() {
  %r = call i128 @sum_bytes(i128 170058106710732674517298680085367226434, i128 172148077542963347852228697978861162384)
  %ok = icmp eq i128 %r, 594589336972643014730161904432353234
  call void @check(i1 %ok, ptr @name136)
  ret void
}

@name137 = private constant [17 x i8] c"reverse.ints.137\00"

define internal void @case137() {
  %r = call i128 @reverse_ints(i128 170058106710732674517298680085367226434)
  %ok = icmp eq i128 %r, 5268663135792021532943716450304
  call void @check(i1 %ok, ptr @name137)
  ret void
}

@name138 = private constant [16 x i8] c"single.lane.138\00"

define internal void @case138() {
  %r = call i128 @single_lane(i128 170058106710732674517298680085367226434)
  %ok = icmp eq i128 %r, 340116213421465349034597360170734452868
  call void @check(i1 %ok, ptr @name138)
  ret void
}

@name139 = private constant [19 x i8] c"clear.mask.bit.139\00"

define internal void @case139() {
  %r = call i128 @clear_mask_bit(i128 170058106710732674517298680085367226434)
  %ok = icmp eq i128 %r, 170058106710732674517298680085367226434
  call void @check(i1 %ok, ptr @name139)
  ret void
}

@name140 = private constant [14 x i8] c"sum.bytes.140\00"

define internal void @case140() {
  %r = call i128 @sum_bytes(i128 170141183460469231740910675752738881536, i128 172148077542963347852228697978861162384)
  %ok = icmp eq i128 %r, 2006894082494116111318022226122280848
  call void @check(i1 %ok, ptr @name140)
  ret void
}

@name141 = private constant [17 x i8] c"reverse.ints.141\00"

define internal void @case141() {
  %r = call i128 @reverse_ints(i128 170141183460469231740910675752738881536)
  %ok = icmp eq i128 %r, 39614081257132168798919458816
  call void @check(i1 %ok, ptr @name141)
  ret void
}

@name142 = private constant [16 x i8] c"single.lane.142\00"

define internal void @case142() {
  %r = call i128 @single_lane(i128 170141183460469231740910675752738881536)
  %ok = icmp eq i128 %r, 18446744073709551616
  call void @check(i1 %ok, ptr @name142)
  ret void
}

@name143 = private constant [19 x i8] c"clear.mask.bit.143\00"

define internal void @case143() {
  %r = call i128 @clear_mask_bit(i128 170141183460469231740910675752738881536)
  %ok = icmp eq i128 %r, 170141183460469231731687303715884105728
  call void @check(i1 %ok, ptr @name143)
  ret void
}

declare <2 x i64> @constant_vector()
declare i128 @constant_integer()
declare <2 x double> @nested_constant()
@constant_name = private constant [10 x i8] c"constants\00"

define internal void @check_constants() {
  %v = call <2 x i64> @constant_vector()
  %lo = extractelement <2 x i64> %v, i32 0
  %hi = extractelement <2 x i64> %v, i32 1
  %lok = icmp eq i64 %lo, -81985529216486896
  %hik = icmp eq i64 %hi, 81985529216486895
  %vok = and i1 %lok, %hik
  %i = call i128 @constant_integer()
  %iok = icmp eq i128 %i, 1512366075204170947332355369683137040
  %d = call <2 x double> @nested_constant()
  store <2 x double> %d, ptr @buffer, align 16
  %dl = load i64, ptr @buffer, align 16
  %dhp = getelementptr i64, ptr @buffer, i64 1
  %dh = load i64, ptr %dhp, align 8
  %dlok = icmp eq i64 %dl, -81985529216486896
  %dhok = icmp eq i64 %dh, 81985529216486895
  %dok = and i1 %dlok, %dhok
  %ok1 = and i1 %vok, %iok
  %ok = and i1 %ok1, %dok
  call void @check(i1 %ok, ptr @constant_name)
  ret void
}

define i32 @main() {
  call void @check_constants()
  call void @case0()
  call void @case1()
  call void @case2()
  call void @case3()
  call void @case4()
  call void @case5()
  call void @case6()
  call void @case7()
  call void @case8()
  call void @case9()
  call void @case10()
  call void @case11()
  call void @case12()
  call void @case13()
  call void @case14()
  call void @case15()
  call void @case16()
  call void @case17()
  call void @case18()
  call void @case19()
  call void @case20()
  call void @case21()
  call void @case22()
  call void @case23()
  call void @case24()
  call void @case25()
  call void @case26()
  call void @case27()
  call void @case28()
  call void @case29()
  call void @case30()
  call void @case31()
  call void @case32()
  call void @case33()
  call void @case34()
  call void @case35()
  call void @case36()
  call void @case37()
  call void @case38()
  call void @case39()
  call void @case40()
  call void @case41()
  call void @case42()
  call void @case43()
  call void @case44()
  call void @case45()
  call void @case46()
  call void @case47()
  call void @case48()
  call void @case49()
  call void @case50()
  call void @case51()
  call void @case52()
  call void @case53()
  call void @case54()
  call void @case55()
  call void @case56()
  call void @case57()
  call void @case58()
  call void @case59()
  call void @case60()
  call void @case61()
  call void @case62()
  call void @case63()
  call void @case64()
  call void @case65()
  call void @case66()
  call void @case67()
  call void @case68()
  call void @case69()
  call void @case70()
  call void @case71()
  call void @case72()
  call void @case73()
  call void @case74()
  call void @case75()
  call void @case76()
  call void @case77()
  call void @case78()
  call void @case79()
  call void @case80()
  call void @case81()
  call void @case82()
  call void @case83()
  call void @case84()
  call void @case85()
  call void @case86()
  call void @case87()
  call void @case88()
  call void @case89()
  call void @case90()
  call void @case91()
  call void @case92()
  call void @case93()
  call void @case94()
  call void @case95()
  call void @case96()
  call void @case97()
  call void @case98()
  call void @case99()
  call void @case100()
  call void @case101()
  call void @case102()
  call void @case103()
  call void @case104()
  call void @case105()
  call void @case106()
  call void @case107()
  call void @case108()
  call void @case109()
  call void @case110()
  call void @case111()
  call void @case112()
  call void @case113()
  call void @case114()
  call void @case115()
  call void @case116()
  call void @case117()
  call void @case118()
  call void @case119()
  call void @case120()
  call void @case121()
  call void @case122()
  call void @case123()
  call void @case124()
  call void @case125()
  call void @case126()
  call void @case127()
  call void @case128()
  call void @case129()
  call void @case130()
  call void @case131()
  call void @case132()
  call void @case133()
  call void @case134()
  call void @case135()
  call void @case136()
  call void @case137()
  call void @case138()
  call void @case139()
  call void @case140()
  call void @case141()
  call void @case142()
  call void @case143()
  %failures = load i32, ptr @failures
  ret i32 %failures
}
