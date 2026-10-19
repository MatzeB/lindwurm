target datalayout = "e-m:e-p270:32:32-p271:32:32-p272:64:64-i64:64-i128:128-f80:128-n8:16:32:64-S128"
target triple = "x86_64-unknown-linux-gnu"

declare i128 @wide_udiv(i128, i128)
declare i128 @wide_urem(i128, i128)
declare i128 @wide_sdiv(i128, i128)
declare i128 @wide_srem(i128, i128)
declare float @wide_sitofp32(i128)
declare double @wide_sitofp64(i128)
declare float @wide_uitofp32(i128)
declare double @wide_uitofp64(i128)
declare i128 @wide_fptosi32(float)
declare i128 @wide_fptosi64(double)
declare i128 @wide_fptoui32(float)
declare i128 @wide_fptoui64(double)
declare i128 @wide_div_effects(i128, ptr)
declare i32 @puts(ptr)
@failures = internal global i32 0
@divisor = internal global i128 3, align 16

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

@name0 = private constant [7 x i8] c"udiv.0\00"

define internal void @case0() {
  %r = call i128 @wide_udiv(i128 0, i128 3)
  %ok = icmp eq i128 %r, 0
  call void @check(i1 %ok, ptr @name0)
  ret void
}

@name1 = private constant [7 x i8] c"udiv.1\00"

define internal void @case1() {
  %r = call i128 @wide_udiv(i128 1, i128 1)
  %ok = icmp eq i128 %r, 1
  call void @check(i1 %ok, ptr @name1)
  ret void
}

@name2 = private constant [7 x i8] c"udiv.2\00"

define internal void @case2() {
  %r = call i128 @wide_udiv(i128 18446744073709551615, i128 7)
  %ok = icmp eq i128 %r, 2635249153387078802
  call void @check(i1 %ok, ptr @name2)
  ret void
}

@name3 = private constant [7 x i8] c"udiv.3\00"

define internal void @case3() {
  %r = call i128 @wide_udiv(i128 18446744073709551619, i128 17)
  %ok = icmp eq i128 %r, 1085102592571150095
  call void @check(i1 %ok, ptr @name3)
  ret void
}

@name4 = private constant [7 x i8] c"udiv.4\00"

define internal void @case4() {
  %r = call i128 @wide_udiv(i128 85070591730234615865843651857942065209, i128 36893488147419103239)
  %ok = icmp eq i128 %r, 2305843009213693951
  call void @check(i1 %ok, ptr @name4)
  ret void
}

@name5 = private constant [7 x i8] c"udiv.5\00"

define internal void @case5() {
  %r = call i128 @wide_udiv(i128 85070591730234615865843651857942052881, i128 85070591730234615865843651857942052883)
  %ok = icmp eq i128 %r, 0
  call void @check(i1 %ok, ptr @name5)
  ret void
}

@name6 = private constant [7 x i8] c"udiv.6\00"

define internal void @case6() {
  %r = call i128 @wide_udiv(i128 170141183460469231731687303715884105727, i128 1)
  %ok = icmp eq i128 %r, 170141183460469231731687303715884105727
  call void @check(i1 %ok, ptr @name6)
  ret void
}

@name7 = private constant [7 x i8] c"udiv.7\00"

define internal void @case7() {
  %r = call i128 @wide_udiv(i128 170141183460469231731687303715884105727, i128 18446744073709551615)
  %ok = icmp eq i128 %r, 9223372036854775808
  call void @check(i1 %ok, ptr @name7)
  ret void
}

@name8 = private constant [7 x i8] c"udiv.8\00"

define internal void @case8() {
  %r = call i128 @wide_udiv(i128 340282366920938463463374607431768211455, i128 3)
  %ok = icmp eq i128 %r, 113427455640312821154458202477256070485
  call void @check(i1 %ok, ptr @name8)
  ret void
}

@name9 = private constant [7 x i8] c"udiv.9\00"

define internal void @case9() {
  %r = call i128 @wide_udiv(i128 340282366920938463463374607431768211455, i128 170141183460469231731687303715884105729)
  %ok = icmp eq i128 %r, 1
  call void @check(i1 %ok, ptr @name9)
  ret void
}

@name10 = private constant [8 x i8] c"udiv.10\00"

define internal void @case10() {
  %r = call i128 @wide_udiv(i128 170141183460469231731687303715884105728, i128 340282366920938463463374607431768211455)
  %ok = icmp eq i128 %r, 0
  call void @check(i1 %ok, ptr @name10)
  ret void
}

@name11 = private constant [8 x i8] c"urem.11\00"

define internal void @case11() {
  %r = call i128 @wide_urem(i128 0, i128 3)
  %ok = icmp eq i128 %r, 0
  call void @check(i1 %ok, ptr @name11)
  ret void
}

@name12 = private constant [8 x i8] c"urem.12\00"

define internal void @case12() {
  %r = call i128 @wide_urem(i128 1, i128 1)
  %ok = icmp eq i128 %r, 0
  call void @check(i1 %ok, ptr @name12)
  ret void
}

@name13 = private constant [8 x i8] c"urem.13\00"

define internal void @case13() {
  %r = call i128 @wide_urem(i128 18446744073709551615, i128 7)
  %ok = icmp eq i128 %r, 1
  call void @check(i1 %ok, ptr @name13)
  ret void
}

@name14 = private constant [8 x i8] c"urem.14\00"

define internal void @case14() {
  %r = call i128 @wide_urem(i128 18446744073709551619, i128 17)
  %ok = icmp eq i128 %r, 4
  call void @check(i1 %ok, ptr @name14)
  ret void
}

@name15 = private constant [8 x i8] c"urem.15\00"

define internal void @case15() {
  %r = call i128 @wide_urem(i128 85070591730234615865843651857942065209, i128 36893488147419103239)
  %ok = icmp eq i128 %r, 20752587082923257920
  call void @check(i1 %ok, ptr @name15)
  ret void
}

@name16 = private constant [8 x i8] c"urem.16\00"

define internal void @case16() {
  %r = call i128 @wide_urem(i128 85070591730234615865843651857942052881, i128 85070591730234615865843651857942052883)
  %ok = icmp eq i128 %r, 85070591730234615865843651857942052881
  call void @check(i1 %ok, ptr @name16)
  ret void
}

@name17 = private constant [8 x i8] c"urem.17\00"

define internal void @case17() {
  %r = call i128 @wide_urem(i128 170141183460469231731687303715884105727, i128 1)
  %ok = icmp eq i128 %r, 0
  call void @check(i1 %ok, ptr @name17)
  ret void
}

@name18 = private constant [8 x i8] c"urem.18\00"

define internal void @case18() {
  %r = call i128 @wide_urem(i128 170141183460469231731687303715884105727, i128 18446744073709551615)
  %ok = icmp eq i128 %r, 9223372036854775807
  call void @check(i1 %ok, ptr @name18)
  ret void
}

@name19 = private constant [8 x i8] c"urem.19\00"

define internal void @case19() {
  %r = call i128 @wide_urem(i128 340282366920938463463374607431768211455, i128 3)
  %ok = icmp eq i128 %r, 0
  call void @check(i1 %ok, ptr @name19)
  ret void
}

@name20 = private constant [8 x i8] c"urem.20\00"

define internal void @case20() {
  %r = call i128 @wide_urem(i128 340282366920938463463374607431768211455, i128 170141183460469231731687303715884105729)
  %ok = icmp eq i128 %r, 170141183460469231731687303715884105726
  call void @check(i1 %ok, ptr @name20)
  ret void
}

@name21 = private constant [8 x i8] c"urem.21\00"

define internal void @case21() {
  %r = call i128 @wide_urem(i128 170141183460469231731687303715884105728, i128 340282366920938463463374607431768211455)
  %ok = icmp eq i128 %r, 170141183460469231731687303715884105728
  call void @check(i1 %ok, ptr @name21)
  ret void
}

@name22 = private constant [8 x i8] c"sdiv.22\00"

define internal void @case22() {
  %r = call i128 @wide_sdiv(i128 0, i128 3)
  %ok = icmp eq i128 %r, 0
  call void @check(i1 %ok, ptr @name22)
  ret void
}

@name23 = private constant [8 x i8] c"sdiv.23\00"

define internal void @case23() {
  %r = call i128 @wide_sdiv(i128 1, i128 1)
  %ok = icmp eq i128 %r, 1
  call void @check(i1 %ok, ptr @name23)
  ret void
}

@name24 = private constant [8 x i8] c"sdiv.24\00"

define internal void @case24() {
  %r = call i128 @wide_sdiv(i128 18446744073709551615, i128 7)
  %ok = icmp eq i128 %r, 2635249153387078802
  call void @check(i1 %ok, ptr @name24)
  ret void
}

@name25 = private constant [8 x i8] c"sdiv.25\00"

define internal void @case25() {
  %r = call i128 @wide_sdiv(i128 18446744073709551619, i128 17)
  %ok = icmp eq i128 %r, 1085102592571150095
  call void @check(i1 %ok, ptr @name25)
  ret void
}

@name26 = private constant [8 x i8] c"sdiv.26\00"

define internal void @case26() {
  %r = call i128 @wide_sdiv(i128 85070591730234615865843651857942065209, i128 36893488147419103239)
  %ok = icmp eq i128 %r, 2305843009213693951
  call void @check(i1 %ok, ptr @name26)
  ret void
}

@name27 = private constant [8 x i8] c"sdiv.27\00"

define internal void @case27() {
  %r = call i128 @wide_sdiv(i128 85070591730234615865843651857942052881, i128 85070591730234615865843651857942052883)
  %ok = icmp eq i128 %r, 0
  call void @check(i1 %ok, ptr @name27)
  ret void
}

@name28 = private constant [8 x i8] c"sdiv.28\00"

define internal void @case28() {
  %r = call i128 @wide_sdiv(i128 170141183460469231731687303715884105727, i128 1)
  %ok = icmp eq i128 %r, 170141183460469231731687303715884105727
  call void @check(i1 %ok, ptr @name28)
  ret void
}

@name29 = private constant [8 x i8] c"sdiv.29\00"

define internal void @case29() {
  %r = call i128 @wide_sdiv(i128 170141183460469231731687303715884105727, i128 18446744073709551615)
  %ok = icmp eq i128 %r, 9223372036854775808
  call void @check(i1 %ok, ptr @name29)
  ret void
}

@name30 = private constant [8 x i8] c"sdiv.30\00"

define internal void @case30() {
  %r = call i128 @wide_sdiv(i128 -18446744073709551615, i128 7)
  %ok = icmp eq i128 %r, -2635249153387078802
  call void @check(i1 %ok, ptr @name30)
  ret void
}

@name31 = private constant [8 x i8] c"sdiv.31\00"

define internal void @case31() {
  %r = call i128 @wide_sdiv(i128 -18446744073709551619, i128 17)
  %ok = icmp eq i128 %r, -1085102592571150095
  call void @check(i1 %ok, ptr @name31)
  ret void
}

@name32 = private constant [8 x i8] c"sdiv.32\00"

define internal void @case32() {
  %r = call i128 @wide_sdiv(i128 -85070591730234615865843651857942065209, i128 36893488147419103239)
  %ok = icmp eq i128 %r, -2305843009213693951
  call void @check(i1 %ok, ptr @name32)
  ret void
}

@name33 = private constant [8 x i8] c"sdiv.33\00"

define internal void @case33() {
  %r = call i128 @wide_sdiv(i128 -85070591730234615865843651857942052881, i128 85070591730234615865843651857942052883)
  %ok = icmp eq i128 %r, 0
  call void @check(i1 %ok, ptr @name33)
  ret void
}

@name34 = private constant [8 x i8] c"sdiv.34\00"

define internal void @case34() {
  %r = call i128 @wide_sdiv(i128 18446744073709551615, i128 -7)
  %ok = icmp eq i128 %r, -2635249153387078802
  call void @check(i1 %ok, ptr @name34)
  ret void
}

@name35 = private constant [8 x i8] c"sdiv.35\00"

define internal void @case35() {
  %r = call i128 @wide_sdiv(i128 18446744073709551619, i128 -17)
  %ok = icmp eq i128 %r, -1085102592571150095
  call void @check(i1 %ok, ptr @name35)
  ret void
}

@name36 = private constant [8 x i8] c"sdiv.36\00"

define internal void @case36() {
  %r = call i128 @wide_sdiv(i128 85070591730234615865843651857942065209, i128 -36893488147419103239)
  %ok = icmp eq i128 %r, -2305843009213693951
  call void @check(i1 %ok, ptr @name36)
  ret void
}

@name37 = private constant [8 x i8] c"sdiv.37\00"

define internal void @case37() {
  %r = call i128 @wide_sdiv(i128 85070591730234615865843651857942052881, i128 -85070591730234615865843651857942052883)
  %ok = icmp eq i128 %r, 0
  call void @check(i1 %ok, ptr @name37)
  ret void
}

@name38 = private constant [8 x i8] c"sdiv.38\00"

define internal void @case38() {
  %r = call i128 @wide_sdiv(i128 -18446744073709551615, i128 -7)
  %ok = icmp eq i128 %r, 2635249153387078802
  call void @check(i1 %ok, ptr @name38)
  ret void
}

@name39 = private constant [8 x i8] c"sdiv.39\00"

define internal void @case39() {
  %r = call i128 @wide_sdiv(i128 -18446744073709551619, i128 -17)
  %ok = icmp eq i128 %r, 1085102592571150095
  call void @check(i1 %ok, ptr @name39)
  ret void
}

@name40 = private constant [8 x i8] c"sdiv.40\00"

define internal void @case40() {
  %r = call i128 @wide_sdiv(i128 -85070591730234615865843651857942065209, i128 -36893488147419103239)
  %ok = icmp eq i128 %r, 2305843009213693951
  call void @check(i1 %ok, ptr @name40)
  ret void
}

@name41 = private constant [8 x i8] c"sdiv.41\00"

define internal void @case41() {
  %r = call i128 @wide_sdiv(i128 -85070591730234615865843651857942052881, i128 -85070591730234615865843651857942052883)
  %ok = icmp eq i128 %r, 0
  call void @check(i1 %ok, ptr @name41)
  ret void
}

@name42 = private constant [8 x i8] c"sdiv.42\00"

define internal void @case42() {
  %r = call i128 @wide_sdiv(i128 -170141183460469231731687303715884105728, i128 1)
  %ok = icmp eq i128 %r, -170141183460469231731687303715884105728
  call void @check(i1 %ok, ptr @name42)
  ret void
}

@name43 = private constant [8 x i8] c"sdiv.43\00"

define internal void @case43() {
  %r = call i128 @wide_sdiv(i128 -170141183460469231731687303715884105728, i128 3)
  %ok = icmp eq i128 %r, -56713727820156410577229101238628035242
  call void @check(i1 %ok, ptr @name43)
  ret void
}

@name44 = private constant [8 x i8] c"sdiv.44\00"

define internal void @case44() {
  %r = call i128 @wide_sdiv(i128 -170141183460469231731687303715884105728, i128 -7)
  %ok = icmp eq i128 %r, 24305883351495604533098186245126300818
  call void @check(i1 %ok, ptr @name44)
  ret void
}

@name45 = private constant [8 x i8] c"srem.45\00"

define internal void @case45() {
  %r = call i128 @wide_srem(i128 0, i128 3)
  %ok = icmp eq i128 %r, 0
  call void @check(i1 %ok, ptr @name45)
  ret void
}

@name46 = private constant [8 x i8] c"srem.46\00"

define internal void @case46() {
  %r = call i128 @wide_srem(i128 1, i128 1)
  %ok = icmp eq i128 %r, 0
  call void @check(i1 %ok, ptr @name46)
  ret void
}

@name47 = private constant [8 x i8] c"srem.47\00"

define internal void @case47() {
  %r = call i128 @wide_srem(i128 18446744073709551615, i128 7)
  %ok = icmp eq i128 %r, 1
  call void @check(i1 %ok, ptr @name47)
  ret void
}

@name48 = private constant [8 x i8] c"srem.48\00"

define internal void @case48() {
  %r = call i128 @wide_srem(i128 18446744073709551619, i128 17)
  %ok = icmp eq i128 %r, 4
  call void @check(i1 %ok, ptr @name48)
  ret void
}

@name49 = private constant [8 x i8] c"srem.49\00"

define internal void @case49() {
  %r = call i128 @wide_srem(i128 85070591730234615865843651857942065209, i128 36893488147419103239)
  %ok = icmp eq i128 %r, 20752587082923257920
  call void @check(i1 %ok, ptr @name49)
  ret void
}

@name50 = private constant [8 x i8] c"srem.50\00"

define internal void @case50() {
  %r = call i128 @wide_srem(i128 85070591730234615865843651857942052881, i128 85070591730234615865843651857942052883)
  %ok = icmp eq i128 %r, 85070591730234615865843651857942052881
  call void @check(i1 %ok, ptr @name50)
  ret void
}

@name51 = private constant [8 x i8] c"srem.51\00"

define internal void @case51() {
  %r = call i128 @wide_srem(i128 170141183460469231731687303715884105727, i128 1)
  %ok = icmp eq i128 %r, 0
  call void @check(i1 %ok, ptr @name51)
  ret void
}

@name52 = private constant [8 x i8] c"srem.52\00"

define internal void @case52() {
  %r = call i128 @wide_srem(i128 170141183460469231731687303715884105727, i128 18446744073709551615)
  %ok = icmp eq i128 %r, 9223372036854775807
  call void @check(i1 %ok, ptr @name52)
  ret void
}

@name53 = private constant [8 x i8] c"srem.53\00"

define internal void @case53() {
  %r = call i128 @wide_srem(i128 -18446744073709551615, i128 7)
  %ok = icmp eq i128 %r, -1
  call void @check(i1 %ok, ptr @name53)
  ret void
}

@name54 = private constant [8 x i8] c"srem.54\00"

define internal void @case54() {
  %r = call i128 @wide_srem(i128 -18446744073709551619, i128 17)
  %ok = icmp eq i128 %r, -4
  call void @check(i1 %ok, ptr @name54)
  ret void
}

@name55 = private constant [8 x i8] c"srem.55\00"

define internal void @case55() {
  %r = call i128 @wide_srem(i128 -85070591730234615865843651857942065209, i128 36893488147419103239)
  %ok = icmp eq i128 %r, -20752587082923257920
  call void @check(i1 %ok, ptr @name55)
  ret void
}

@name56 = private constant [8 x i8] c"srem.56\00"

define internal void @case56() {
  %r = call i128 @wide_srem(i128 -85070591730234615865843651857942052881, i128 85070591730234615865843651857942052883)
  %ok = icmp eq i128 %r, -85070591730234615865843651857942052881
  call void @check(i1 %ok, ptr @name56)
  ret void
}

@name57 = private constant [8 x i8] c"srem.57\00"

define internal void @case57() {
  %r = call i128 @wide_srem(i128 18446744073709551615, i128 -7)
  %ok = icmp eq i128 %r, 1
  call void @check(i1 %ok, ptr @name57)
  ret void
}

@name58 = private constant [8 x i8] c"srem.58\00"

define internal void @case58() {
  %r = call i128 @wide_srem(i128 18446744073709551619, i128 -17)
  %ok = icmp eq i128 %r, 4
  call void @check(i1 %ok, ptr @name58)
  ret void
}

@name59 = private constant [8 x i8] c"srem.59\00"

define internal void @case59() {
  %r = call i128 @wide_srem(i128 85070591730234615865843651857942065209, i128 -36893488147419103239)
  %ok = icmp eq i128 %r, 20752587082923257920
  call void @check(i1 %ok, ptr @name59)
  ret void
}

@name60 = private constant [8 x i8] c"srem.60\00"

define internal void @case60() {
  %r = call i128 @wide_srem(i128 85070591730234615865843651857942052881, i128 -85070591730234615865843651857942052883)
  %ok = icmp eq i128 %r, 85070591730234615865843651857942052881
  call void @check(i1 %ok, ptr @name60)
  ret void
}

@name61 = private constant [8 x i8] c"srem.61\00"

define internal void @case61() {
  %r = call i128 @wide_srem(i128 -18446744073709551615, i128 -7)
  %ok = icmp eq i128 %r, -1
  call void @check(i1 %ok, ptr @name61)
  ret void
}

@name62 = private constant [8 x i8] c"srem.62\00"

define internal void @case62() {
  %r = call i128 @wide_srem(i128 -18446744073709551619, i128 -17)
  %ok = icmp eq i128 %r, -4
  call void @check(i1 %ok, ptr @name62)
  ret void
}

@name63 = private constant [8 x i8] c"srem.63\00"

define internal void @case63() {
  %r = call i128 @wide_srem(i128 -85070591730234615865843651857942065209, i128 -36893488147419103239)
  %ok = icmp eq i128 %r, -20752587082923257920
  call void @check(i1 %ok, ptr @name63)
  ret void
}

@name64 = private constant [8 x i8] c"srem.64\00"

define internal void @case64() {
  %r = call i128 @wide_srem(i128 -85070591730234615865843651857942052881, i128 -85070591730234615865843651857942052883)
  %ok = icmp eq i128 %r, -85070591730234615865843651857942052881
  call void @check(i1 %ok, ptr @name64)
  ret void
}

@name65 = private constant [8 x i8] c"srem.65\00"

define internal void @case65() {
  %r = call i128 @wide_srem(i128 -170141183460469231731687303715884105728, i128 1)
  %ok = icmp eq i128 %r, 0
  call void @check(i1 %ok, ptr @name65)
  ret void
}

@name66 = private constant [8 x i8] c"srem.66\00"

define internal void @case66() {
  %r = call i128 @wide_srem(i128 -170141183460469231731687303715884105728, i128 3)
  %ok = icmp eq i128 %r, -2
  call void @check(i1 %ok, ptr @name66)
  ret void
}

@name67 = private constant [8 x i8] c"srem.67\00"

define internal void @case67() {
  %r = call i128 @wide_srem(i128 -170141183460469231731687303715884105728, i128 -7)
  %ok = icmp eq i128 %r, -2
  call void @check(i1 %ok, ptr @name67)
  ret void
}

@name68 = private constant [17 x i8] c"wide_sitofp32.68\00"

define internal void @case68() {
  %r = call float @wide_sitofp32(i128 0)
  %bits = bitcast float %r to i32
  %ok = icmp eq i32 %bits, 0
  call void @check(i1 %ok, ptr @name68)
  ret void
}

@name69 = private constant [17 x i8] c"wide_sitofp32.69\00"

define internal void @case69() {
  %r = call float @wide_sitofp32(i128 1)
  %bits = bitcast float %r to i32
  %ok = icmp eq i32 %bits, 1065353216
  call void @check(i1 %ok, ptr @name69)
  ret void
}

@name70 = private constant [17 x i8] c"wide_sitofp32.70\00"

define internal void @case70() {
  %r = call float @wide_sitofp32(i128 18446744073709551615)
  %bits = bitcast float %r to i32
  %ok = icmp eq i32 %bits, 1602224128
  call void @check(i1 %ok, ptr @name70)
  ret void
}

@name71 = private constant [17 x i8] c"wide_sitofp32.71\00"

define internal void @case71() {
  %r = call float @wide_sitofp32(i128 18446744073709551617)
  %bits = bitcast float %r to i32
  %ok = icmp eq i32 %bits, 1602224128
  call void @check(i1 %ok, ptr @name71)
  ret void
}

@name72 = private constant [17 x i8] c"wide_sitofp32.72\00"

define internal void @case72() {
  %r = call float @wide_sitofp32(i128 1267650600228229401496703205377)
  %bits = bitcast float %r to i32
  %ok = icmp eq i32 %bits, 1904214016
  call void @check(i1 %ok, ptr @name72)
  ret void
}

@name73 = private constant [17 x i8] c"wide_sitofp32.73\00"

define internal void @case73() {
  %r = call float @wide_sitofp32(i128 170141183460469231731687303715884105727)
  %bits = bitcast float %r to i32
  %ok = icmp eq i32 %bits, 2130706432
  call void @check(i1 %ok, ptr @name73)
  ret void
}

@name74 = private constant [17 x i8] c"wide_sitofp32.74\00"

define internal void @case74() {
  %r = call float @wide_sitofp32(i128 1267650675786093127411026624511)
  %bits = bitcast float %r to i32
  %ok = icmp eq i32 %bits, 1904214016
  call void @check(i1 %ok, ptr @name74)
  ret void
}

@name75 = private constant [17 x i8] c"wide_sitofp32.75\00"

define internal void @case75() {
  %r = call float @wide_sitofp32(i128 1267650675786093127411026624512)
  %bits = bitcast float %r to i32
  %ok = icmp eq i32 %bits, 1904214016
  call void @check(i1 %ok, ptr @name75)
  ret void
}

@name76 = private constant [17 x i8] c"wide_sitofp32.76\00"

define internal void @case76() {
  %r = call float @wide_sitofp32(i128 1267650675786093127411026624513)
  %bits = bitcast float %r to i32
  %ok = icmp eq i32 %bits, 1904214017
  call void @check(i1 %ok, ptr @name76)
  ret void
}

@name77 = private constant [17 x i8] c"wide_sitofp32.77\00"

define internal void @case77() {
  %r = call float @wide_sitofp32(i128 1267650826901820579239673462783)
  %bits = bitcast float %r to i32
  %ok = icmp eq i32 %bits, 1904214017
  call void @check(i1 %ok, ptr @name77)
  ret void
}

@name78 = private constant [17 x i8] c"wide_sitofp32.78\00"

define internal void @case78() {
  %r = call float @wide_sitofp32(i128 1267650826901820579239673462784)
  %bits = bitcast float %r to i32
  %ok = icmp eq i32 %bits, 1904214018
  call void @check(i1 %ok, ptr @name78)
  ret void
}

@name79 = private constant [17 x i8] c"wide_sitofp32.79\00"

define internal void @case79() {
  %r = call float @wide_sitofp32(i128 1267650826901820579239673462785)
  %bits = bitcast float %r to i32
  %ok = icmp eq i32 %bits, 1904214018
  call void @check(i1 %ok, ptr @name79)
  ret void
}

@name80 = private constant [17 x i8] c"wide_sitofp32.80\00"

define internal void @case80() {
  %r = call float @wide_sitofp32(i128 -1)
  %bits = bitcast float %r to i32
  %ok = icmp eq i32 %bits, 3212836864
  call void @check(i1 %ok, ptr @name80)
  ret void
}

@name81 = private constant [17 x i8] c"wide_sitofp32.81\00"

define internal void @case81() {
  %r = call float @wide_sitofp32(i128 -18446744073709551615)
  %bits = bitcast float %r to i32
  %ok = icmp eq i32 %bits, 3749707776
  call void @check(i1 %ok, ptr @name81)
  ret void
}

@name82 = private constant [17 x i8] c"wide_sitofp32.82\00"

define internal void @case82() {
  %r = call float @wide_sitofp32(i128 -18446744073709551617)
  %bits = bitcast float %r to i32
  %ok = icmp eq i32 %bits, 3749707776
  call void @check(i1 %ok, ptr @name82)
  ret void
}

@name83 = private constant [17 x i8] c"wide_sitofp32.83\00"

define internal void @case83() {
  %r = call float @wide_sitofp32(i128 -1267650600228229401496703205377)
  %bits = bitcast float %r to i32
  %ok = icmp eq i32 %bits, 4051697664
  call void @check(i1 %ok, ptr @name83)
  ret void
}

@name84 = private constant [17 x i8] c"wide_sitofp32.84\00"

define internal void @case84() {
  %r = call float @wide_sitofp32(i128 -170141183460469231731687303715884105727)
  %bits = bitcast float %r to i32
  %ok = icmp eq i32 %bits, 4278190080
  call void @check(i1 %ok, ptr @name84)
  ret void
}

@name85 = private constant [17 x i8] c"wide_sitofp32.85\00"

define internal void @case85() {
  %r = call float @wide_sitofp32(i128 -1267650675786093127411026624511)
  %bits = bitcast float %r to i32
  %ok = icmp eq i32 %bits, 4051697664
  call void @check(i1 %ok, ptr @name85)
  ret void
}

@name86 = private constant [17 x i8] c"wide_sitofp32.86\00"

define internal void @case86() {
  %r = call float @wide_sitofp32(i128 -1267650675786093127411026624512)
  %bits = bitcast float %r to i32
  %ok = icmp eq i32 %bits, 4051697664
  call void @check(i1 %ok, ptr @name86)
  ret void
}

@name87 = private constant [17 x i8] c"wide_sitofp32.87\00"

define internal void @case87() {
  %r = call float @wide_sitofp32(i128 -1267650675786093127411026624513)
  %bits = bitcast float %r to i32
  %ok = icmp eq i32 %bits, 4051697665
  call void @check(i1 %ok, ptr @name87)
  ret void
}

@name88 = private constant [17 x i8] c"wide_sitofp32.88\00"

define internal void @case88() {
  %r = call float @wide_sitofp32(i128 -1267650826901820579239673462783)
  %bits = bitcast float %r to i32
  %ok = icmp eq i32 %bits, 4051697665
  call void @check(i1 %ok, ptr @name88)
  ret void
}

@name89 = private constant [17 x i8] c"wide_sitofp32.89\00"

define internal void @case89() {
  %r = call float @wide_sitofp32(i128 -1267650826901820579239673462784)
  %bits = bitcast float %r to i32
  %ok = icmp eq i32 %bits, 4051697666
  call void @check(i1 %ok, ptr @name89)
  ret void
}

@name90 = private constant [17 x i8] c"wide_sitofp32.90\00"

define internal void @case90() {
  %r = call float @wide_sitofp32(i128 -1267650826901820579239673462785)
  %bits = bitcast float %r to i32
  %ok = icmp eq i32 %bits, 4051697666
  call void @check(i1 %ok, ptr @name90)
  ret void
}

@name91 = private constant [17 x i8] c"wide_sitofp32.91\00"

define internal void @case91() {
  %r = call float @wide_sitofp32(i128 -170141183460469231731687303715884105728)
  %bits = bitcast float %r to i32
  %ok = icmp eq i32 %bits, 4278190080
  call void @check(i1 %ok, ptr @name91)
  ret void
}

@name92 = private constant [17 x i8] c"wide_sitofp64.92\00"

define internal void @case92() {
  %r = call double @wide_sitofp64(i128 0)
  %bits = bitcast double %r to i64
  %ok = icmp eq i64 %bits, 0
  call void @check(i1 %ok, ptr @name92)
  ret void
}

@name93 = private constant [17 x i8] c"wide_sitofp64.93\00"

define internal void @case93() {
  %r = call double @wide_sitofp64(i128 1)
  %bits = bitcast double %r to i64
  %ok = icmp eq i64 %bits, 4607182418800017408
  call void @check(i1 %ok, ptr @name93)
  ret void
}

@name94 = private constant [17 x i8] c"wide_sitofp64.94\00"

define internal void @case94() {
  %r = call double @wide_sitofp64(i128 18446744073709551615)
  %bits = bitcast double %r to i64
  %ok = icmp eq i64 %bits, 4895412794951729152
  call void @check(i1 %ok, ptr @name94)
  ret void
}

@name95 = private constant [17 x i8] c"wide_sitofp64.95\00"

define internal void @case95() {
  %r = call double @wide_sitofp64(i128 18446744073709551617)
  %bits = bitcast double %r to i64
  %ok = icmp eq i64 %bits, 4895412794951729152
  call void @check(i1 %ok, ptr @name95)
  ret void
}

@name96 = private constant [17 x i8] c"wide_sitofp64.96\00"

define internal void @case96() {
  %r = call double @wide_sitofp64(i128 1267650600228229401496703205377)
  %bits = bitcast double %r to i64
  %ok = icmp eq i64 %bits, 5057542381537067008
  call void @check(i1 %ok, ptr @name96)
  ret void
}

@name97 = private constant [17 x i8] c"wide_sitofp64.97\00"

define internal void @case97() {
  %r = call double @wide_sitofp64(i128 170141183460469231731687303715884105727)
  %bits = bitcast double %r to i64
  %ok = icmp eq i64 %bits, 5179139571476070400
  call void @check(i1 %ok, ptr @name97)
  ret void
}

@name98 = private constant [17 x i8] c"wide_sitofp64.98\00"

define internal void @case98() {
  %r = call double @wide_sitofp64(i128 1267650600228229542234191560703)
  %bits = bitcast double %r to i64
  %ok = icmp eq i64 %bits, 5057542381537067008
  call void @check(i1 %ok, ptr @name98)
  ret void
}

@name99 = private constant [17 x i8] c"wide_sitofp64.99\00"

define internal void @case99() {
  %r = call double @wide_sitofp64(i128 1267650600228229542234191560704)
  %bits = bitcast double %r to i64
  %ok = icmp eq i64 %bits, 5057542381537067008
  call void @check(i1 %ok, ptr @name99)
  ret void
}

@name100 = private constant [18 x i8] c"wide_sitofp64.100\00"

define internal void @case100() {
  %r = call double @wide_sitofp64(i128 1267650600228229542234191560705)
  %bits = bitcast double %r to i64
  %ok = icmp eq i64 %bits, 5057542381537067009
  call void @check(i1 %ok, ptr @name100)
  ret void
}

@name101 = private constant [18 x i8] c"wide_sitofp64.101\00"

define internal void @case101() {
  %r = call double @wide_sitofp64(i128 1267650600228229823709168271359)
  %bits = bitcast double %r to i64
  %ok = icmp eq i64 %bits, 5057542381537067009
  call void @check(i1 %ok, ptr @name101)
  ret void
}

@name102 = private constant [18 x i8] c"wide_sitofp64.102\00"

define internal void @case102() {
  %r = call double @wide_sitofp64(i128 1267650600228229823709168271360)
  %bits = bitcast double %r to i64
  %ok = icmp eq i64 %bits, 5057542381537067010
  call void @check(i1 %ok, ptr @name102)
  ret void
}

@name103 = private constant [18 x i8] c"wide_sitofp64.103\00"

define internal void @case103() {
  %r = call double @wide_sitofp64(i128 1267650600228229823709168271361)
  %bits = bitcast double %r to i64
  %ok = icmp eq i64 %bits, 5057542381537067010
  call void @check(i1 %ok, ptr @name103)
  ret void
}

@name104 = private constant [18 x i8] c"wide_sitofp64.104\00"

define internal void @case104() {
  %r = call double @wide_sitofp64(i128 -1)
  %bits = bitcast double %r to i64
  %ok = icmp eq i64 %bits, 13830554455654793216
  call void @check(i1 %ok, ptr @name104)
  ret void
}

@name105 = private constant [18 x i8] c"wide_sitofp64.105\00"

define internal void @case105() {
  %r = call double @wide_sitofp64(i128 -18446744073709551615)
  %bits = bitcast double %r to i64
  %ok = icmp eq i64 %bits, 14118784831806504960
  call void @check(i1 %ok, ptr @name105)
  ret void
}

@name106 = private constant [18 x i8] c"wide_sitofp64.106\00"

define internal void @case106() {
  %r = call double @wide_sitofp64(i128 -18446744073709551617)
  %bits = bitcast double %r to i64
  %ok = icmp eq i64 %bits, 14118784831806504960
  call void @check(i1 %ok, ptr @name106)
  ret void
}

@name107 = private constant [18 x i8] c"wide_sitofp64.107\00"

define internal void @case107() {
  %r = call double @wide_sitofp64(i128 -1267650600228229401496703205377)
  %bits = bitcast double %r to i64
  %ok = icmp eq i64 %bits, 14280914418391842816
  call void @check(i1 %ok, ptr @name107)
  ret void
}

@name108 = private constant [18 x i8] c"wide_sitofp64.108\00"

define internal void @case108() {
  %r = call double @wide_sitofp64(i128 -170141183460469231731687303715884105727)
  %bits = bitcast double %r to i64
  %ok = icmp eq i64 %bits, 14402511608330846208
  call void @check(i1 %ok, ptr @name108)
  ret void
}

@name109 = private constant [18 x i8] c"wide_sitofp64.109\00"

define internal void @case109() {
  %r = call double @wide_sitofp64(i128 -1267650600228229542234191560703)
  %bits = bitcast double %r to i64
  %ok = icmp eq i64 %bits, 14280914418391842816
  call void @check(i1 %ok, ptr @name109)
  ret void
}

@name110 = private constant [18 x i8] c"wide_sitofp64.110\00"

define internal void @case110() {
  %r = call double @wide_sitofp64(i128 -1267650600228229542234191560704)
  %bits = bitcast double %r to i64
  %ok = icmp eq i64 %bits, 14280914418391842816
  call void @check(i1 %ok, ptr @name110)
  ret void
}

@name111 = private constant [18 x i8] c"wide_sitofp64.111\00"

define internal void @case111() {
  %r = call double @wide_sitofp64(i128 -1267650600228229542234191560705)
  %bits = bitcast double %r to i64
  %ok = icmp eq i64 %bits, 14280914418391842817
  call void @check(i1 %ok, ptr @name111)
  ret void
}

@name112 = private constant [18 x i8] c"wide_sitofp64.112\00"

define internal void @case112() {
  %r = call double @wide_sitofp64(i128 -1267650600228229823709168271359)
  %bits = bitcast double %r to i64
  %ok = icmp eq i64 %bits, 14280914418391842817
  call void @check(i1 %ok, ptr @name112)
  ret void
}

@name113 = private constant [18 x i8] c"wide_sitofp64.113\00"

define internal void @case113() {
  %r = call double @wide_sitofp64(i128 -1267650600228229823709168271360)
  %bits = bitcast double %r to i64
  %ok = icmp eq i64 %bits, 14280914418391842818
  call void @check(i1 %ok, ptr @name113)
  ret void
}

@name114 = private constant [18 x i8] c"wide_sitofp64.114\00"

define internal void @case114() {
  %r = call double @wide_sitofp64(i128 -1267650600228229823709168271361)
  %bits = bitcast double %r to i64
  %ok = icmp eq i64 %bits, 14280914418391842818
  call void @check(i1 %ok, ptr @name114)
  ret void
}

@name115 = private constant [18 x i8] c"wide_sitofp64.115\00"

define internal void @case115() {
  %r = call double @wide_sitofp64(i128 -170141183460469231731687303715884105728)
  %bits = bitcast double %r to i64
  %ok = icmp eq i64 %bits, 14402511608330846208
  call void @check(i1 %ok, ptr @name115)
  ret void
}

@name116 = private constant [18 x i8] c"wide_uitofp32.116\00"

define internal void @case116() {
  %r = call float @wide_uitofp32(i128 0)
  %bits = bitcast float %r to i32
  %ok = icmp eq i32 %bits, 0
  call void @check(i1 %ok, ptr @name116)
  ret void
}

@name117 = private constant [18 x i8] c"wide_uitofp32.117\00"

define internal void @case117() {
  %r = call float @wide_uitofp32(i128 1)
  %bits = bitcast float %r to i32
  %ok = icmp eq i32 %bits, 1065353216
  call void @check(i1 %ok, ptr @name117)
  ret void
}

@name118 = private constant [18 x i8] c"wide_uitofp32.118\00"

define internal void @case118() {
  %r = call float @wide_uitofp32(i128 18446744073709551615)
  %bits = bitcast float %r to i32
  %ok = icmp eq i32 %bits, 1602224128
  call void @check(i1 %ok, ptr @name118)
  ret void
}

@name119 = private constant [18 x i8] c"wide_uitofp32.119\00"

define internal void @case119() {
  %r = call float @wide_uitofp32(i128 18446744073709551617)
  %bits = bitcast float %r to i32
  %ok = icmp eq i32 %bits, 1602224128
  call void @check(i1 %ok, ptr @name119)
  ret void
}

@name120 = private constant [18 x i8] c"wide_uitofp32.120\00"

define internal void @case120() {
  %r = call float @wide_uitofp32(i128 1267650600228229401496703205377)
  %bits = bitcast float %r to i32
  %ok = icmp eq i32 %bits, 1904214016
  call void @check(i1 %ok, ptr @name120)
  ret void
}

@name121 = private constant [18 x i8] c"wide_uitofp32.121\00"

define internal void @case121() {
  %r = call float @wide_uitofp32(i128 170141183460469231731687303715884105727)
  %bits = bitcast float %r to i32
  %ok = icmp eq i32 %bits, 2130706432
  call void @check(i1 %ok, ptr @name121)
  ret void
}

@name122 = private constant [18 x i8] c"wide_uitofp32.122\00"

define internal void @case122() {
  %r = call float @wide_uitofp32(i128 1267650675786093127411026624511)
  %bits = bitcast float %r to i32
  %ok = icmp eq i32 %bits, 1904214016
  call void @check(i1 %ok, ptr @name122)
  ret void
}

@name123 = private constant [18 x i8] c"wide_uitofp32.123\00"

define internal void @case123() {
  %r = call float @wide_uitofp32(i128 1267650675786093127411026624512)
  %bits = bitcast float %r to i32
  %ok = icmp eq i32 %bits, 1904214016
  call void @check(i1 %ok, ptr @name123)
  ret void
}

@name124 = private constant [18 x i8] c"wide_uitofp32.124\00"

define internal void @case124() {
  %r = call float @wide_uitofp32(i128 1267650675786093127411026624513)
  %bits = bitcast float %r to i32
  %ok = icmp eq i32 %bits, 1904214017
  call void @check(i1 %ok, ptr @name124)
  ret void
}

@name125 = private constant [18 x i8] c"wide_uitofp32.125\00"

define internal void @case125() {
  %r = call float @wide_uitofp32(i128 1267650826901820579239673462783)
  %bits = bitcast float %r to i32
  %ok = icmp eq i32 %bits, 1904214017
  call void @check(i1 %ok, ptr @name125)
  ret void
}

@name126 = private constant [18 x i8] c"wide_uitofp32.126\00"

define internal void @case126() {
  %r = call float @wide_uitofp32(i128 1267650826901820579239673462784)
  %bits = bitcast float %r to i32
  %ok = icmp eq i32 %bits, 1904214018
  call void @check(i1 %ok, ptr @name126)
  ret void
}

@name127 = private constant [18 x i8] c"wide_uitofp32.127\00"

define internal void @case127() {
  %r = call float @wide_uitofp32(i128 1267650826901820579239673462785)
  %bits = bitcast float %r to i32
  %ok = icmp eq i32 %bits, 1904214018
  call void @check(i1 %ok, ptr @name127)
  ret void
}

@name128 = private constant [18 x i8] c"wide_uitofp32.128\00"

define internal void @case128() {
  %r = call float @wide_uitofp32(i128 170141183460469231731687303715884105728)
  %bits = bitcast float %r to i32
  %ok = icmp eq i32 %bits, 2130706432
  call void @check(i1 %ok, ptr @name128)
  ret void
}

@name129 = private constant [18 x i8] c"wide_uitofp32.129\00"

define internal void @case129() {
  %r = call float @wide_uitofp32(i128 340282366920938463463374607431768211455)
  %bits = bitcast float %r to i32
  %ok = icmp eq i32 %bits, 2139095040
  call void @check(i1 %ok, ptr @name129)
  ret void
}

@name130 = private constant [18 x i8] c"wide_uitofp64.130\00"

define internal void @case130() {
  %r = call double @wide_uitofp64(i128 0)
  %bits = bitcast double %r to i64
  %ok = icmp eq i64 %bits, 0
  call void @check(i1 %ok, ptr @name130)
  ret void
}

@name131 = private constant [18 x i8] c"wide_uitofp64.131\00"

define internal void @case131() {
  %r = call double @wide_uitofp64(i128 1)
  %bits = bitcast double %r to i64
  %ok = icmp eq i64 %bits, 4607182418800017408
  call void @check(i1 %ok, ptr @name131)
  ret void
}

@name132 = private constant [18 x i8] c"wide_uitofp64.132\00"

define internal void @case132() {
  %r = call double @wide_uitofp64(i128 18446744073709551615)
  %bits = bitcast double %r to i64
  %ok = icmp eq i64 %bits, 4895412794951729152
  call void @check(i1 %ok, ptr @name132)
  ret void
}

@name133 = private constant [18 x i8] c"wide_uitofp64.133\00"

define internal void @case133() {
  %r = call double @wide_uitofp64(i128 18446744073709551617)
  %bits = bitcast double %r to i64
  %ok = icmp eq i64 %bits, 4895412794951729152
  call void @check(i1 %ok, ptr @name133)
  ret void
}

@name134 = private constant [18 x i8] c"wide_uitofp64.134\00"

define internal void @case134() {
  %r = call double @wide_uitofp64(i128 1267650600228229401496703205377)
  %bits = bitcast double %r to i64
  %ok = icmp eq i64 %bits, 5057542381537067008
  call void @check(i1 %ok, ptr @name134)
  ret void
}

@name135 = private constant [18 x i8] c"wide_uitofp64.135\00"

define internal void @case135() {
  %r = call double @wide_uitofp64(i128 170141183460469231731687303715884105727)
  %bits = bitcast double %r to i64
  %ok = icmp eq i64 %bits, 5179139571476070400
  call void @check(i1 %ok, ptr @name135)
  ret void
}

@name136 = private constant [18 x i8] c"wide_uitofp64.136\00"

define internal void @case136() {
  %r = call double @wide_uitofp64(i128 1267650600228229542234191560703)
  %bits = bitcast double %r to i64
  %ok = icmp eq i64 %bits, 5057542381537067008
  call void @check(i1 %ok, ptr @name136)
  ret void
}

@name137 = private constant [18 x i8] c"wide_uitofp64.137\00"

define internal void @case137() {
  %r = call double @wide_uitofp64(i128 1267650600228229542234191560704)
  %bits = bitcast double %r to i64
  %ok = icmp eq i64 %bits, 5057542381537067008
  call void @check(i1 %ok, ptr @name137)
  ret void
}

@name138 = private constant [18 x i8] c"wide_uitofp64.138\00"

define internal void @case138() {
  %r = call double @wide_uitofp64(i128 1267650600228229542234191560705)
  %bits = bitcast double %r to i64
  %ok = icmp eq i64 %bits, 5057542381537067009
  call void @check(i1 %ok, ptr @name138)
  ret void
}

@name139 = private constant [18 x i8] c"wide_uitofp64.139\00"

define internal void @case139() {
  %r = call double @wide_uitofp64(i128 1267650600228229823709168271359)
  %bits = bitcast double %r to i64
  %ok = icmp eq i64 %bits, 5057542381537067009
  call void @check(i1 %ok, ptr @name139)
  ret void
}

@name140 = private constant [18 x i8] c"wide_uitofp64.140\00"

define internal void @case140() {
  %r = call double @wide_uitofp64(i128 1267650600228229823709168271360)
  %bits = bitcast double %r to i64
  %ok = icmp eq i64 %bits, 5057542381537067010
  call void @check(i1 %ok, ptr @name140)
  ret void
}

@name141 = private constant [18 x i8] c"wide_uitofp64.141\00"

define internal void @case141() {
  %r = call double @wide_uitofp64(i128 1267650600228229823709168271361)
  %bits = bitcast double %r to i64
  %ok = icmp eq i64 %bits, 5057542381537067010
  call void @check(i1 %ok, ptr @name141)
  ret void
}

@name142 = private constant [18 x i8] c"wide_uitofp64.142\00"

define internal void @case142() {
  %r = call double @wide_uitofp64(i128 170141183460469231731687303715884105728)
  %bits = bitcast double %r to i64
  %ok = icmp eq i64 %bits, 5179139571476070400
  call void @check(i1 %ok, ptr @name142)
  ret void
}

@name143 = private constant [18 x i8] c"wide_uitofp64.143\00"

define internal void @case143() {
  %r = call double @wide_uitofp64(i128 340282366920938463463374607431768211455)
  %bits = bitcast double %r to i64
  %ok = icmp eq i64 %bits, 5183643171103440896
  call void @check(i1 %ok, ptr @name143)
  ret void
}

@name144 = private constant [18 x i8] c"wide_fptosi32.144\00"

define internal void @case144() {
  %a = bitcast i32 0 to float
  %r = call i128 @wide_fptosi32(float %a)
  %ok = icmp eq i128 %r, 0
  call void @check(i1 %ok, ptr @name144)
  ret void
}

@name145 = private constant [18 x i8] c"wide_fptosi32.145\00"

define internal void @case145() {
  %a = bitcast i32 2147483648 to float
  %r = call i128 @wide_fptosi32(float %a)
  %ok = icmp eq i128 %r, 0
  call void @check(i1 %ok, ptr @name145)
  ret void
}

@name146 = private constant [18 x i8] c"wide_fptosi32.146\00"

define internal void @case146() {
  %a = bitcast i32 1061158912 to float
  %r = call i128 @wide_fptosi32(float %a)
  %ok = icmp eq i128 %r, 0
  call void @check(i1 %ok, ptr @name146)
  ret void
}

@name147 = private constant [18 x i8] c"wide_fptosi32.147\00"

define internal void @case147() {
  %a = bitcast i32 1071644672 to float
  %r = call i128 @wide_fptosi32(float %a)
  %ok = icmp eq i128 %r, 1
  call void @check(i1 %ok, ptr @name147)
  ret void
}

@name148 = private constant [18 x i8] c"wide_fptosi32.148\00"

define internal void @case148() {
  %a = bitcast i32 1593835520 to float
  %r = call i128 @wide_fptosi32(float %a)
  %ok = icmp eq i128 %r, 9223372036854775808
  call void @check(i1 %ok, ptr @name148)
  ret void
}

@name149 = private constant [18 x i8] c"wide_fptosi32.149\00"

define internal void @case149() {
  %a = bitcast i32 1602224128 to float
  %r = call i128 @wide_fptosi32(float %a)
  %ok = icmp eq i128 %r, 18446744073709551616
  call void @check(i1 %ok, ptr @name149)
  ret void
}

@name150 = private constant [18 x i8] c"wide_fptosi32.150\00"

define internal void @case150() {
  %a = bitcast i32 1904214016 to float
  %r = call i128 @wide_fptosi32(float %a)
  %ok = icmp eq i128 %r, 1267650600228229401496703205376
  call void @check(i1 %ok, ptr @name150)
  ret void
}

@name151 = private constant [18 x i8] c"wide_fptosi32.151\00"

define internal void @case151() {
  %a = bitcast i32 2130706431 to float
  %r = call i128 @wide_fptosi32(float %a)
  %ok = icmp eq i128 %r, 170141173319264429905852091742258462720
  call void @check(i1 %ok, ptr @name151)
  ret void
}

@name152 = private constant [18 x i8] c"wide_fptosi32.152\00"

define internal void @case152() {
  %a = bitcast i32 3219128320 to float
  %r = call i128 @wide_fptosi32(float %a)
  %ok = icmp eq i128 %r, -1
  call void @check(i1 %ok, ptr @name152)
  ret void
}

@name153 = private constant [18 x i8] c"wide_fptosi32.153\00"

define internal void @case153() {
  %a = bitcast i32 3749707776 to float
  %r = call i128 @wide_fptosi32(float %a)
  %ok = icmp eq i128 %r, -18446744073709551616
  call void @check(i1 %ok, ptr @name153)
  ret void
}

@name154 = private constant [18 x i8] c"wide_fptosi32.154\00"

define internal void @case154() {
  %a = bitcast i32 4051697664 to float
  %r = call i128 @wide_fptosi32(float %a)
  %ok = icmp eq i128 %r, -1267650600228229401496703205376
  call void @check(i1 %ok, ptr @name154)
  ret void
}

@name155 = private constant [18 x i8] c"wide_fptosi32.155\00"

define internal void @case155() {
  %a = bitcast i32 4278190080 to float
  %r = call i128 @wide_fptosi32(float %a)
  %ok = icmp eq i128 %r, -170141183460469231731687303715884105728
  call void @check(i1 %ok, ptr @name155)
  ret void
}

@name156 = private constant [18 x i8] c"wide_fptosi64.156\00"

define internal void @case156() {
  %a = bitcast i64 0 to double
  %r = call i128 @wide_fptosi64(double %a)
  %ok = icmp eq i128 %r, 0
  call void @check(i1 %ok, ptr @name156)
  ret void
}

@name157 = private constant [18 x i8] c"wide_fptosi64.157\00"

define internal void @case157() {
  %a = bitcast i64 9223372036854775808 to double
  %r = call i128 @wide_fptosi64(double %a)
  %ok = icmp eq i128 %r, 0
  call void @check(i1 %ok, ptr @name157)
  ret void
}

@name158 = private constant [18 x i8] c"wide_fptosi64.158\00"

define internal void @case158() {
  %a = bitcast i64 4604930618986332160 to double
  %r = call i128 @wide_fptosi64(double %a)
  %ok = icmp eq i128 %r, 0
  call void @check(i1 %ok, ptr @name158)
  ret void
}

@name159 = private constant [18 x i8] c"wide_fptosi64.159\00"

define internal void @case159() {
  %a = bitcast i64 4610560118520545280 to double
  %r = call i128 @wide_fptosi64(double %a)
  %ok = icmp eq i128 %r, 1
  call void @check(i1 %ok, ptr @name159)
  ret void
}

@name160 = private constant [18 x i8] c"wide_fptosi64.160\00"

define internal void @case160() {
  %a = bitcast i64 4890909195324358656 to double
  %r = call i128 @wide_fptosi64(double %a)
  %ok = icmp eq i128 %r, 9223372036854775808
  call void @check(i1 %ok, ptr @name160)
  ret void
}

@name161 = private constant [18 x i8] c"wide_fptosi64.161\00"

define internal void @case161() {
  %a = bitcast i64 4895412794951729152 to double
  %r = call i128 @wide_fptosi64(double %a)
  %ok = icmp eq i128 %r, 18446744073709551616
  call void @check(i1 %ok, ptr @name161)
  ret void
}

@name162 = private constant [18 x i8] c"wide_fptosi64.162\00"

define internal void @case162() {
  %a = bitcast i64 5057542381537067008 to double
  %r = call i128 @wide_fptosi64(double %a)
  %ok = icmp eq i128 %r, 1267650600228229401496703205376
  call void @check(i1 %ok, ptr @name162)
  ret void
}

@name163 = private constant [18 x i8] c"wide_fptosi64.163\00"

define internal void @case163() {
  %a = bitcast i64 5179139571476070399 to double
  %r = call i128 @wide_fptosi64(double %a)
  %ok = icmp eq i128 %r, 170141183460469212842221372237303250944
  call void @check(i1 %ok, ptr @name163)
  ret void
}

@name164 = private constant [18 x i8] c"wide_fptosi64.164\00"

define internal void @case164() {
  %a = bitcast i64 13833932155375321088 to double
  %r = call i128 @wide_fptosi64(double %a)
  %ok = icmp eq i128 %r, -1
  call void @check(i1 %ok, ptr @name164)
  ret void
}

@name165 = private constant [18 x i8] c"wide_fptosi64.165\00"

define internal void @case165() {
  %a = bitcast i64 14118784831806504960 to double
  %r = call i128 @wide_fptosi64(double %a)
  %ok = icmp eq i128 %r, -18446744073709551616
  call void @check(i1 %ok, ptr @name165)
  ret void
}

@name166 = private constant [18 x i8] c"wide_fptosi64.166\00"

define internal void @case166() {
  %a = bitcast i64 14280914418391842816 to double
  %r = call i128 @wide_fptosi64(double %a)
  %ok = icmp eq i128 %r, -1267650600228229401496703205376
  call void @check(i1 %ok, ptr @name166)
  ret void
}

@name167 = private constant [18 x i8] c"wide_fptosi64.167\00"

define internal void @case167() {
  %a = bitcast i64 14402511608330846208 to double
  %r = call i128 @wide_fptosi64(double %a)
  %ok = icmp eq i128 %r, -170141183460469231731687303715884105728
  call void @check(i1 %ok, ptr @name167)
  ret void
}

@name168 = private constant [18 x i8] c"wide_fptoui32.168\00"

define internal void @case168() {
  %a = bitcast i32 0 to float
  %r = call i128 @wide_fptoui32(float %a)
  %ok = icmp eq i128 %r, 0
  call void @check(i1 %ok, ptr @name168)
  ret void
}

@name169 = private constant [18 x i8] c"wide_fptoui32.169\00"

define internal void @case169() {
  %a = bitcast i32 2147483648 to float
  %r = call i128 @wide_fptoui32(float %a)
  %ok = icmp eq i128 %r, 0
  call void @check(i1 %ok, ptr @name169)
  ret void
}

@name170 = private constant [18 x i8] c"wide_fptoui32.170\00"

define internal void @case170() {
  %a = bitcast i32 1061158912 to float
  %r = call i128 @wide_fptoui32(float %a)
  %ok = icmp eq i128 %r, 0
  call void @check(i1 %ok, ptr @name170)
  ret void
}

@name171 = private constant [18 x i8] c"wide_fptoui32.171\00"

define internal void @case171() {
  %a = bitcast i32 1071644672 to float
  %r = call i128 @wide_fptoui32(float %a)
  %ok = icmp eq i128 %r, 1
  call void @check(i1 %ok, ptr @name171)
  ret void
}

@name172 = private constant [18 x i8] c"wide_fptoui32.172\00"

define internal void @case172() {
  %a = bitcast i32 1593835520 to float
  %r = call i128 @wide_fptoui32(float %a)
  %ok = icmp eq i128 %r, 9223372036854775808
  call void @check(i1 %ok, ptr @name172)
  ret void
}

@name173 = private constant [18 x i8] c"wide_fptoui32.173\00"

define internal void @case173() {
  %a = bitcast i32 1602224128 to float
  %r = call i128 @wide_fptoui32(float %a)
  %ok = icmp eq i128 %r, 18446744073709551616
  call void @check(i1 %ok, ptr @name173)
  ret void
}

@name174 = private constant [18 x i8] c"wide_fptoui32.174\00"

define internal void @case174() {
  %a = bitcast i32 1904214016 to float
  %r = call i128 @wide_fptoui32(float %a)
  %ok = icmp eq i128 %r, 1267650600228229401496703205376
  call void @check(i1 %ok, ptr @name174)
  ret void
}

@name175 = private constant [18 x i8] c"wide_fptoui32.175\00"

define internal void @case175() {
  %a = bitcast i32 2130706431 to float
  %r = call i128 @wide_fptoui32(float %a)
  %ok = icmp eq i128 %r, 170141173319264429905852091742258462720
  call void @check(i1 %ok, ptr @name175)
  ret void
}

@name176 = private constant [18 x i8] c"wide_fptoui32.176\00"

define internal void @case176() {
  %a = bitcast i32 2130706432 to float
  %r = call i128 @wide_fptoui32(float %a)
  %ok = icmp eq i128 %r, 170141183460469231731687303715884105728
  call void @check(i1 %ok, ptr @name176)
  ret void
}

@name177 = private constant [18 x i8] c"wide_fptoui32.177\00"

define internal void @case177() {
  %a = bitcast i32 2139095039 to float
  %r = call i128 @wide_fptoui32(float %a)
  %ok = icmp eq i128 %r, 340282346638528859811704183484516925440
  call void @check(i1 %ok, ptr @name177)
  ret void
}

@name178 = private constant [18 x i8] c"wide_fptoui64.178\00"

define internal void @case178() {
  %a = bitcast i64 0 to double
  %r = call i128 @wide_fptoui64(double %a)
  %ok = icmp eq i128 %r, 0
  call void @check(i1 %ok, ptr @name178)
  ret void
}

@name179 = private constant [18 x i8] c"wide_fptoui64.179\00"

define internal void @case179() {
  %a = bitcast i64 9223372036854775808 to double
  %r = call i128 @wide_fptoui64(double %a)
  %ok = icmp eq i128 %r, 0
  call void @check(i1 %ok, ptr @name179)
  ret void
}

@name180 = private constant [18 x i8] c"wide_fptoui64.180\00"

define internal void @case180() {
  %a = bitcast i64 4604930618986332160 to double
  %r = call i128 @wide_fptoui64(double %a)
  %ok = icmp eq i128 %r, 0
  call void @check(i1 %ok, ptr @name180)
  ret void
}

@name181 = private constant [18 x i8] c"wide_fptoui64.181\00"

define internal void @case181() {
  %a = bitcast i64 4610560118520545280 to double
  %r = call i128 @wide_fptoui64(double %a)
  %ok = icmp eq i128 %r, 1
  call void @check(i1 %ok, ptr @name181)
  ret void
}

@name182 = private constant [18 x i8] c"wide_fptoui64.182\00"

define internal void @case182() {
  %a = bitcast i64 4890909195324358656 to double
  %r = call i128 @wide_fptoui64(double %a)
  %ok = icmp eq i128 %r, 9223372036854775808
  call void @check(i1 %ok, ptr @name182)
  ret void
}

@name183 = private constant [18 x i8] c"wide_fptoui64.183\00"

define internal void @case183() {
  %a = bitcast i64 4895412794951729152 to double
  %r = call i128 @wide_fptoui64(double %a)
  %ok = icmp eq i128 %r, 18446744073709551616
  call void @check(i1 %ok, ptr @name183)
  ret void
}

@name184 = private constant [18 x i8] c"wide_fptoui64.184\00"

define internal void @case184() {
  %a = bitcast i64 5057542381537067008 to double
  %r = call i128 @wide_fptoui64(double %a)
  %ok = icmp eq i128 %r, 1267650600228229401496703205376
  call void @check(i1 %ok, ptr @name184)
  ret void
}

@name185 = private constant [18 x i8] c"wide_fptoui64.185\00"

define internal void @case185() {
  %a = bitcast i64 5179139571476070399 to double
  %r = call i128 @wide_fptoui64(double %a)
  %ok = icmp eq i128 %r, 170141183460469212842221372237303250944
  call void @check(i1 %ok, ptr @name185)
  ret void
}

@name186 = private constant [18 x i8] c"wide_fptoui64.186\00"

define internal void @case186() {
  %a = bitcast i64 5179139571476070400 to double
  %r = call i128 @wide_fptoui64(double %a)
  %ok = icmp eq i128 %r, 170141183460469231731687303715884105728
  call void @check(i1 %ok, ptr @name186)
  ret void
}

@name187 = private constant [18 x i8] c"wide_fptoui64.187\00"

define internal void @case187() {
  %a = bitcast i64 5183643171103440895 to double
  %r = call i128 @wide_fptoui64(double %a)
  %ok = icmp eq i128 %r, 340282366920938425684442744474606501888
  call void @check(i1 %ok, ptr @name187)
  ret void
}

@name188 = private constant [12 x i8] c"effects.188\00"

define internal void @case188() {
  %r = call i128 @wide_div_effects(i128 -18446744073709551623, ptr @divisor)
  %saved = load i128, ptr @divisor, align 16
  %qok = icmp eq i128 %saved, -6148914691236517207
  %rok = icmp eq i128 %r, -6148914691236517209
  %ok = and i1 %qok, %rok
  call void @check(i1 %ok, ptr @name188)
  ret void
}

define i32 @main() {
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
  call void @case144()
  call void @case145()
  call void @case146()
  call void @case147()
  call void @case148()
  call void @case149()
  call void @case150()
  call void @case151()
  call void @case152()
  call void @case153()
  call void @case154()
  call void @case155()
  call void @case156()
  call void @case157()
  call void @case158()
  call void @case159()
  call void @case160()
  call void @case161()
  call void @case162()
  call void @case163()
  call void @case164()
  call void @case165()
  call void @case166()
  call void @case167()
  call void @case168()
  call void @case169()
  call void @case170()
  call void @case171()
  call void @case172()
  call void @case173()
  call void @case174()
  call void @case175()
  call void @case176()
  call void @case177()
  call void @case178()
  call void @case179()
  call void @case180()
  call void @case181()
  call void @case182()
  call void @case183()
  call void @case184()
  call void @case185()
  call void @case186()
  call void @case187()
  call void @case188()
  %failures = load i32, ptr @failures
  ret i32 %failures
}
