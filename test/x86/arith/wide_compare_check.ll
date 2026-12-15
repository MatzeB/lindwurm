; Checks every function of wide_compare.ll on pairs around limb borders and
; sign bits, against results computed outside: a failed check prints the
; width, predicate and form, and main returns the number of failures.

target triple = "x86_64-unknown-linux-gnu"
target datalayout = "e-m:e-p270:32:32-p271:32:32-p272:64:64-i64:64-i128:128-f80:128-n8:16:32:64-S128"

declare i32 @puts(ptr)

@failures = internal global i32 0
@A = private constant [77 x i256] [i256 0, i256 0, i256 0, i256 0, i256 0, i256 0, i256 0, i256 1, i256 1, i256 1, i256 1, i256 1, i256 1, i256 1, i256 115792089237316195423570985008687907853269984665640564039457584007913129639935, i256 115792089237316195423570985008687907853269984665640564039457584007913129639935, i256 115792089237316195423570985008687907853269984665640564039457584007913129639935, i256 115792089237316195423570985008687907853269984665640564039457584007913129639935, i256 115792089237316195423570985008687907853269984665640564039457584007913129639935, i256 115792089237316195423570985008687907853269984665640564039457584007913129639935, i256 115792089237316195423570985008687907853269984665640564039457584007913129639935, i256 9223372036854775808, i256 9223372036854775808, i256 9223372036854775808, i256 9223372036854775808, i256 9223372036854775808, i256 9223372036854775808, i256 9223372036854775808, i256 18446744073709551616, i256 18446744073709551616, i256 18446744073709551616, i256 18446744073709551616, i256 18446744073709551616, i256 18446744073709551616, i256 18446744073709551616, i256 18446744073709551615, i256 18446744073709551615, i256 18446744073709551615, i256 18446744073709551615, i256 18446744073709551615, i256 18446744073709551615, i256 18446744073709551615, i256 170141183460469231731687303715884105728, i256 170141183460469231731687303715884105728, i256 170141183460469231731687303715884105728, i256 170141183460469231731687303715884105728, i256 170141183460469231731687303715884105728, i256 170141183460469231731687303715884105728, i256 170141183460469231731687303715884105728, i256 340282366920938463463374607431768211455, i256 340282366920938463463374607431768211455, i256 340282366920938463463374607431768211455, i256 340282366920938463463374607431768211455, i256 340282366920938463463374607431768211455, i256 340282366920938463463374607431768211455, i256 340282366920938463463374607431768211455, i256 340282366920938463463374607431768211456, i256 340282366920938463463374607431768211456, i256 340282366920938463463374607431768211456, i256 340282366920938463463374607431768211456, i256 340282366920938463463374607431768211456, i256 340282366920938463463374607431768211456, i256 340282366920938463463374607431768211456, i256 57896044618658097711785492504343953926634992332820282019728792003956564819968, i256 57896044618658097711785492504343953926634992332820282019728792003956564819968, i256 57896044618658097711785492504343953926634992332820282019728792003956564819968, i256 57896044618658097711785492504343953926634992332820282019728792003956564819968, i256 57896044618658097711785492504343953926634992332820282019728792003956564819968, i256 57896044618658097711785492504343953926634992332820282019728792003956564819968, i256 57896044618658097711785492504343953926634992332820282019728792003956564819968, i256 514631507721405312519378913364952599457899916736173488040697764812573303280, i256 514631507721405312519378913364952599457899916736173488040697764812573303280, i256 514631507721405312519378913364952599457899916736173488040697764812573303280, i256 514631507721405312519378913364952599457899916736173488040697764812573303280, i256 514631507721405312519378913364952599457899916736173488040697764812573303280, i256 514631507721405312519378913364952599457899916736173488040697764812573303280, i256 514631507721405312519378913364952599457899916736173488040697764812573303280]
@B = private constant [77 x i256] [i256 0, i256 1, i256 115792089237316195423570985008687907853269984665640564039457584007913129639935, i256 18446744073709551616, i256 115792089237316195423570985008687907853269984665640564039439137263839420088320, i256 340282366920938463463374607431768211456, i256 57896044618658097711785492504343953926634992332820282019728792003956564819968, i256 1, i256 2, i256 0, i256 18446744073709551617, i256 115792089237316195423570985008687907853269984665640564039439137263839420088321, i256 340282366920938463463374607431768211457, i256 57896044618658097711785492504343953926634992332820282019728792003956564819969, i256 115792089237316195423570985008687907853269984665640564039457584007913129639935, i256 0, i256 115792089237316195423570985008687907853269984665640564039457584007913129639934, i256 18446744073709551615, i256 115792089237316195423570985008687907853269984665640564039439137263839420088319, i256 340282366920938463463374607431768211455, i256 57896044618658097711785492504343953926634992332820282019728792003956564819967, i256 9223372036854775808, i256 9223372036854775809, i256 9223372036854775807, i256 27670116110564327424, i256 115792089237316195423570985008687907853269984665640564039448360635876274864128, i256 340282366920938463472597979468622987264, i256 57896044618658097711785492504343953926634992332820282019738015375993419595776, i256 18446744073709551616, i256 18446744073709551617, i256 18446744073709551615, i256 36893488147419103232, i256 0, i256 340282366920938463481821351505477763072, i256 57896044618658097711785492504343953926634992332820282019747238748030274371584, i256 18446744073709551615, i256 18446744073709551616, i256 18446744073709551614, i256 36893488147419103231, i256 115792089237316195423570985008687907853269984665640564039457584007913129639935, i256 340282366920938463481821351505477763071, i256 57896044618658097711785492504343953926634992332820282019747238748030274371583, i256 170141183460469231731687303715884105728, i256 170141183460469231731687303715884105729, i256 170141183460469231731687303715884105727, i256 170141183460469231750134047789593657344, i256 170141183460469231713240559642174554112, i256 510423550381407695195061911147652317184, i256 57896044618658097711785492504343953926805133516280751251460479307672448925696, i256 340282366920938463463374607431768211455, i256 340282366920938463463374607431768211456, i256 340282366920938463463374607431768211454, i256 340282366920938463481821351505477763071, i256 340282366920938463444927863358058659839, i256 680564733841876926926749214863536422911, i256 57896044618658097711785492504343953926975274699741220483192166611388333031423, i256 340282366920938463463374607431768211456, i256 340282366920938463463374607431768211457, i256 340282366920938463463374607431768211455, i256 340282366920938463481821351505477763072, i256 340282366920938463444927863358058659840, i256 680564733841876926926749214863536422912, i256 57896044618658097711785492504343953926975274699741220483192166611388333031424, i256 57896044618658097711785492504343953926634992332820282019728792003956564819968, i256 57896044618658097711785492504343953926634992332820282019728792003956564819969, i256 57896044618658097711785492504343953926634992332820282019728792003956564819967, i256 57896044618658097711785492504343953926634992332820282019747238748030274371584, i256 57896044618658097711785492504343953926634992332820282019710345259882855268352, i256 57896044618658097711785492504343953926975274699741220483192166611388333031424, i256 0, i256 514631507721405312519378913364952599457899916736173488040697764812573303280, i256 514631507721405312519378913364952599457899916736173488040697764812573303281, i256 514631507721405312519378913364952599457899916736173488040697764812573303279, i256 514631507721405312519378913364952599457899916736173488059144508886282854896, i256 514631507721405312519378913364952599457899916736173488022251020738863751664, i256 514631507721405312519378913364952599798182283657111951504072372244341514736, i256 58410676126379503024304871417708906526092892249556455507769489768769138123248]
@n.v_eq_65 = private constant [8 x i8] c"v_eq_65\00"
declare i32 @v_eq_65(i65, i65)
@n.b_eq_65 = private constant [8 x i8] c"b_eq_65\00"
declare i32 @b_eq_65(ptr, ptr)
@n.s_eq_65 = private constant [8 x i8] c"s_eq_65\00"
declare i32 @s_eq_65(ptr, i65, i32, i32)
@n.m_eq_65 = private constant [8 x i8] c"m_eq_65\00"
declare i32 @m_eq_65(i65, i65, ptr)
@n.x_eq_65 = private constant [8 x i8] c"x_eq_65\00"
declare i32 @x_eq_65(ptr, ptr, i32)
@n.v_ne_65 = private constant [8 x i8] c"v_ne_65\00"
declare i32 @v_ne_65(i65, i65)
@n.b_ne_65 = private constant [8 x i8] c"b_ne_65\00"
declare i32 @b_ne_65(ptr, ptr)
@n.s_ne_65 = private constant [8 x i8] c"s_ne_65\00"
declare i32 @s_ne_65(ptr, i65, i32, i32)
@n.m_ne_65 = private constant [8 x i8] c"m_ne_65\00"
declare i32 @m_ne_65(i65, i65, ptr)
@n.x_ne_65 = private constant [8 x i8] c"x_ne_65\00"
declare i32 @x_ne_65(ptr, ptr, i32)
@n.v_ult_65 = private constant [9 x i8] c"v_ult_65\00"
declare i32 @v_ult_65(i65, i65)
@n.b_ult_65 = private constant [9 x i8] c"b_ult_65\00"
declare i32 @b_ult_65(ptr, ptr)
@n.s_ult_65 = private constant [9 x i8] c"s_ult_65\00"
declare i32 @s_ult_65(ptr, i65, i32, i32)
@n.m_ult_65 = private constant [9 x i8] c"m_ult_65\00"
declare i32 @m_ult_65(i65, i65, ptr)
@n.x_ult_65 = private constant [9 x i8] c"x_ult_65\00"
declare i32 @x_ult_65(ptr, ptr, i32)
@n.v_ule_65 = private constant [9 x i8] c"v_ule_65\00"
declare i32 @v_ule_65(i65, i65)
@n.b_ule_65 = private constant [9 x i8] c"b_ule_65\00"
declare i32 @b_ule_65(ptr, ptr)
@n.s_ule_65 = private constant [9 x i8] c"s_ule_65\00"
declare i32 @s_ule_65(ptr, i65, i32, i32)
@n.m_ule_65 = private constant [9 x i8] c"m_ule_65\00"
declare i32 @m_ule_65(i65, i65, ptr)
@n.x_ule_65 = private constant [9 x i8] c"x_ule_65\00"
declare i32 @x_ule_65(ptr, ptr, i32)
@n.v_ugt_65 = private constant [9 x i8] c"v_ugt_65\00"
declare i32 @v_ugt_65(i65, i65)
@n.b_ugt_65 = private constant [9 x i8] c"b_ugt_65\00"
declare i32 @b_ugt_65(ptr, ptr)
@n.s_ugt_65 = private constant [9 x i8] c"s_ugt_65\00"
declare i32 @s_ugt_65(ptr, i65, i32, i32)
@n.m_ugt_65 = private constant [9 x i8] c"m_ugt_65\00"
declare i32 @m_ugt_65(i65, i65, ptr)
@n.x_ugt_65 = private constant [9 x i8] c"x_ugt_65\00"
declare i32 @x_ugt_65(ptr, ptr, i32)
@n.v_uge_65 = private constant [9 x i8] c"v_uge_65\00"
declare i32 @v_uge_65(i65, i65)
@n.b_uge_65 = private constant [9 x i8] c"b_uge_65\00"
declare i32 @b_uge_65(ptr, ptr)
@n.s_uge_65 = private constant [9 x i8] c"s_uge_65\00"
declare i32 @s_uge_65(ptr, i65, i32, i32)
@n.m_uge_65 = private constant [9 x i8] c"m_uge_65\00"
declare i32 @m_uge_65(i65, i65, ptr)
@n.x_uge_65 = private constant [9 x i8] c"x_uge_65\00"
declare i32 @x_uge_65(ptr, ptr, i32)
@n.v_slt_65 = private constant [9 x i8] c"v_slt_65\00"
declare i32 @v_slt_65(i65, i65)
@n.b_slt_65 = private constant [9 x i8] c"b_slt_65\00"
declare i32 @b_slt_65(ptr, ptr)
@n.s_slt_65 = private constant [9 x i8] c"s_slt_65\00"
declare i32 @s_slt_65(ptr, i65, i32, i32)
@n.m_slt_65 = private constant [9 x i8] c"m_slt_65\00"
declare i32 @m_slt_65(i65, i65, ptr)
@n.x_slt_65 = private constant [9 x i8] c"x_slt_65\00"
declare i32 @x_slt_65(ptr, ptr, i32)
@n.v_sle_65 = private constant [9 x i8] c"v_sle_65\00"
declare i32 @v_sle_65(i65, i65)
@n.b_sle_65 = private constant [9 x i8] c"b_sle_65\00"
declare i32 @b_sle_65(ptr, ptr)
@n.s_sle_65 = private constant [9 x i8] c"s_sle_65\00"
declare i32 @s_sle_65(ptr, i65, i32, i32)
@n.m_sle_65 = private constant [9 x i8] c"m_sle_65\00"
declare i32 @m_sle_65(i65, i65, ptr)
@n.x_sle_65 = private constant [9 x i8] c"x_sle_65\00"
declare i32 @x_sle_65(ptr, ptr, i32)
@n.v_sgt_65 = private constant [9 x i8] c"v_sgt_65\00"
declare i32 @v_sgt_65(i65, i65)
@n.b_sgt_65 = private constant [9 x i8] c"b_sgt_65\00"
declare i32 @b_sgt_65(ptr, ptr)
@n.s_sgt_65 = private constant [9 x i8] c"s_sgt_65\00"
declare i32 @s_sgt_65(ptr, i65, i32, i32)
@n.m_sgt_65 = private constant [9 x i8] c"m_sgt_65\00"
declare i32 @m_sgt_65(i65, i65, ptr)
@n.x_sgt_65 = private constant [9 x i8] c"x_sgt_65\00"
declare i32 @x_sgt_65(ptr, ptr, i32)
@n.v_sge_65 = private constant [9 x i8] c"v_sge_65\00"
declare i32 @v_sge_65(i65, i65)
@n.b_sge_65 = private constant [9 x i8] c"b_sge_65\00"
declare i32 @b_sge_65(ptr, ptr)
@n.s_sge_65 = private constant [9 x i8] c"s_sge_65\00"
declare i32 @s_sge_65(ptr, i65, i32, i32)
@n.m_sge_65 = private constant [9 x i8] c"m_sge_65\00"
declare i32 @m_sge_65(i65, i65, ptr)
@n.x_sge_65 = private constant [9 x i8] c"x_sge_65\00"
declare i32 @x_sge_65(ptr, ptr, i32)
@e.eq.65 = private constant [77 x i32] [i32 1, i32 0, i32 0, i32 0, i32 0, i32 1, i32 1, i32 1, i32 0, i32 0, i32 0, i32 0, i32 1, i32 1, i32 1, i32 0, i32 0, i32 0, i32 0, i32 1, i32 1, i32 1, i32 0, i32 0, i32 0, i32 0, i32 1, i32 1, i32 1, i32 0, i32 0, i32 0, i32 0, i32 1, i32 1, i32 1, i32 0, i32 0, i32 0, i32 0, i32 1, i32 1, i32 1, i32 0, i32 0, i32 0, i32 0, i32 1, i32 1, i32 1, i32 0, i32 0, i32 0, i32 0, i32 1, i32 1, i32 1, i32 0, i32 0, i32 0, i32 0, i32 1, i32 1, i32 1, i32 0, i32 0, i32 0, i32 0, i32 1, i32 1, i32 1, i32 0, i32 0, i32 0, i32 0, i32 1, i32 1]
@e.ne.65 = private constant [77 x i32] [i32 0, i32 1, i32 1, i32 1, i32 1, i32 0, i32 0, i32 0, i32 1, i32 1, i32 1, i32 1, i32 0, i32 0, i32 0, i32 1, i32 1, i32 1, i32 1, i32 0, i32 0, i32 0, i32 1, i32 1, i32 1, i32 1, i32 0, i32 0, i32 0, i32 1, i32 1, i32 1, i32 1, i32 0, i32 0, i32 0, i32 1, i32 1, i32 1, i32 1, i32 0, i32 0, i32 0, i32 1, i32 1, i32 1, i32 1, i32 0, i32 0, i32 0, i32 1, i32 1, i32 1, i32 1, i32 0, i32 0, i32 0, i32 1, i32 1, i32 1, i32 1, i32 0, i32 0, i32 0, i32 1, i32 1, i32 1, i32 1, i32 0, i32 0, i32 0, i32 1, i32 1, i32 1, i32 1, i32 0, i32 0]
@e.ult.65 = private constant [77 x i32] [i32 0, i32 1, i32 1, i32 1, i32 1, i32 0, i32 0, i32 0, i32 1, i32 0, i32 1, i32 1, i32 0, i32 0, i32 0, i32 0, i32 0, i32 0, i32 0, i32 0, i32 0, i32 0, i32 1, i32 0, i32 1, i32 1, i32 0, i32 0, i32 0, i32 1, i32 0, i32 0, i32 0, i32 0, i32 0, i32 0, i32 1, i32 0, i32 1, i32 1, i32 0, i32 0, i32 0, i32 1, i32 1, i32 1, i32 1, i32 0, i32 0, i32 0, i32 0, i32 0, i32 0, i32 0, i32 0, i32 0, i32 0, i32 1, i32 1, i32 1, i32 1, i32 0, i32 0, i32 0, i32 1, i32 1, i32 1, i32 1, i32 0, i32 0, i32 0, i32 1, i32 0, i32 1, i32 1, i32 0, i32 0]
@e.ule.65 = private constant [77 x i32] [i32 1, i32 1, i32 1, i32 1, i32 1, i32 1, i32 1, i32 1, i32 1, i32 0, i32 1, i32 1, i32 1, i32 1, i32 1, i32 0, i32 0, i32 0, i32 0, i32 1, i32 1, i32 1, i32 1, i32 0, i32 1, i32 1, i32 1, i32 1, i32 1, i32 1, i32 0, i32 0, i32 0, i32 1, i32 1, i32 1, i32 1, i32 0, i32 1, i32 1, i32 1, i32 1, i32 1, i32 1, i32 1, i32 1, i32 1, i32 1, i32 1, i32 1, i32 0, i32 0, i32 0, i32 0, i32 1, i32 1, i32 1, i32 1, i32 1, i32 1, i32 1, i32 1, i32 1, i32 1, i32 1, i32 1, i32 1, i32 1, i32 1, i32 1, i32 1, i32 1, i32 0, i32 1, i32 1, i32 1, i32 1]
@e.ugt.65 = private constant [77 x i32] [i32 0, i32 0, i32 0, i32 0, i32 0, i32 0, i32 0, i32 0, i32 0, i32 1, i32 0, i32 0, i32 0, i32 0, i32 0, i32 1, i32 1, i32 1, i32 1, i32 0, i32 0, i32 0, i32 0, i32 1, i32 0, i32 0, i32 0, i32 0, i32 0, i32 0, i32 1, i32 1, i32 1, i32 0, i32 0, i32 0, i32 0, i32 1, i32 0, i32 0, i32 0, i32 0, i32 0, i32 0, i32 0, i32 0, i32 0, i32 0, i32 0, i32 0, i32 1, i32 1, i32 1, i32 1, i32 0, i32 0, i32 0, i32 0, i32 0, i32 0, i32 0, i32 0, i32 0, i32 0, i32 0, i32 0, i32 0, i32 0, i32 0, i32 0, i32 0, i32 0, i32 1, i32 0, i32 0, i32 0, i32 0]
@e.uge.65 = private constant [77 x i32] [i32 1, i32 0, i32 0, i32 0, i32 0, i32 1, i32 1, i32 1, i32 0, i32 1, i32 0, i32 0, i32 1, i32 1, i32 1, i32 1, i32 1, i32 1, i32 1, i32 1, i32 1, i32 1, i32 0, i32 1, i32 0, i32 0, i32 1, i32 1, i32 1, i32 0, i32 1, i32 1, i32 1, i32 1, i32 1, i32 1, i32 0, i32 1, i32 0, i32 0, i32 1, i32 1, i32 1, i32 0, i32 0, i32 0, i32 0, i32 1, i32 1, i32 1, i32 1, i32 1, i32 1, i32 1, i32 1, i32 1, i32 1, i32 0, i32 0, i32 0, i32 0, i32 1, i32 1, i32 1, i32 0, i32 0, i32 0, i32 0, i32 1, i32 1, i32 1, i32 0, i32 1, i32 0, i32 0, i32 1, i32 1]
@e.slt.65 = private constant [77 x i32] [i32 0, i32 1, i32 0, i32 0, i32 0, i32 0, i32 0, i32 0, i32 1, i32 0, i32 0, i32 0, i32 0, i32 0, i32 0, i32 1, i32 0, i32 1, i32 1, i32 0, i32 0, i32 0, i32 1, i32 0, i32 0, i32 0, i32 0, i32 0, i32 0, i32 1, i32 1, i32 1, i32 1, i32 0, i32 0, i32 0, i32 0, i32 0, i32 0, i32 0, i32 0, i32 0, i32 0, i32 1, i32 0, i32 0, i32 0, i32 0, i32 0, i32 0, i32 1, i32 0, i32 1, i32 1, i32 0, i32 0, i32 0, i32 1, i32 0, i32 0, i32 0, i32 0, i32 0, i32 0, i32 1, i32 0, i32 0, i32 0, i32 0, i32 0, i32 0, i32 1, i32 0, i32 0, i32 0, i32 0, i32 0]
@e.sle.65 = private constant [77 x i32] [i32 1, i32 1, i32 0, i32 0, i32 0, i32 1, i32 1, i32 1, i32 1, i32 0, i32 0, i32 0, i32 1, i32 1, i32 1, i32 1, i32 0, i32 1, i32 1, i32 1, i32 1, i32 1, i32 1, i32 0, i32 0, i32 0, i32 1, i32 1, i32 1, i32 1, i32 1, i32 1, i32 1, i32 1, i32 1, i32 1, i32 0, i32 0, i32 0, i32 0, i32 1, i32 1, i32 1, i32 1, i32 0, i32 0, i32 0, i32 1, i32 1, i32 1, i32 1, i32 0, i32 1, i32 1, i32 1, i32 1, i32 1, i32 1, i32 0, i32 0, i32 0, i32 1, i32 1, i32 1, i32 1, i32 0, i32 0, i32 0, i32 1, i32 1, i32 1, i32 1, i32 0, i32 0, i32 0, i32 1, i32 1]
@e.sgt.65 = private constant [77 x i32] [i32 0, i32 0, i32 1, i32 1, i32 1, i32 0, i32 0, i32 0, i32 0, i32 1, i32 1, i32 1, i32 0, i32 0, i32 0, i32 0, i32 1, i32 0, i32 0, i32 0, i32 0, i32 0, i32 0, i32 1, i32 1, i32 1, i32 0, i32 0, i32 0, i32 0, i32 0, i32 0, i32 0, i32 0, i32 0, i32 0, i32 1, i32 1, i32 1, i32 1, i32 0, i32 0, i32 0, i32 0, i32 1, i32 1, i32 1, i32 0, i32 0, i32 0, i32 0, i32 1, i32 0, i32 0, i32 0, i32 0, i32 0, i32 0, i32 1, i32 1, i32 1, i32 0, i32 0, i32 0, i32 0, i32 1, i32 1, i32 1, i32 0, i32 0, i32 0, i32 0, i32 1, i32 1, i32 1, i32 0, i32 0]
@e.sge.65 = private constant [77 x i32] [i32 1, i32 0, i32 1, i32 1, i32 1, i32 1, i32 1, i32 1, i32 0, i32 1, i32 1, i32 1, i32 1, i32 1, i32 1, i32 0, i32 1, i32 0, i32 0, i32 1, i32 1, i32 1, i32 0, i32 1, i32 1, i32 1, i32 1, i32 1, i32 1, i32 0, i32 0, i32 0, i32 0, i32 1, i32 1, i32 1, i32 1, i32 1, i32 1, i32 1, i32 1, i32 1, i32 1, i32 0, i32 1, i32 1, i32 1, i32 1, i32 1, i32 1, i32 0, i32 1, i32 0, i32 0, i32 1, i32 1, i32 1, i32 0, i32 1, i32 1, i32 1, i32 1, i32 1, i32 1, i32 0, i32 1, i32 1, i32 1, i32 1, i32 1, i32 1, i32 0, i32 1, i32 1, i32 1, i32 1, i32 1]
@n.v_eq_127 = private constant [9 x i8] c"v_eq_127\00"
declare i32 @v_eq_127(i127, i127)
@n.b_eq_127 = private constant [9 x i8] c"b_eq_127\00"
declare i32 @b_eq_127(ptr, ptr)
@n.s_eq_127 = private constant [9 x i8] c"s_eq_127\00"
declare i32 @s_eq_127(ptr, i127, i32, i32)
@n.m_eq_127 = private constant [9 x i8] c"m_eq_127\00"
declare i32 @m_eq_127(i127, i127, ptr)
@n.x_eq_127 = private constant [9 x i8] c"x_eq_127\00"
declare i32 @x_eq_127(ptr, ptr, i32)
@n.v_ne_127 = private constant [9 x i8] c"v_ne_127\00"
declare i32 @v_ne_127(i127, i127)
@n.b_ne_127 = private constant [9 x i8] c"b_ne_127\00"
declare i32 @b_ne_127(ptr, ptr)
@n.s_ne_127 = private constant [9 x i8] c"s_ne_127\00"
declare i32 @s_ne_127(ptr, i127, i32, i32)
@n.m_ne_127 = private constant [9 x i8] c"m_ne_127\00"
declare i32 @m_ne_127(i127, i127, ptr)
@n.x_ne_127 = private constant [9 x i8] c"x_ne_127\00"
declare i32 @x_ne_127(ptr, ptr, i32)
@n.v_ult_127 = private constant [10 x i8] c"v_ult_127\00"
declare i32 @v_ult_127(i127, i127)
@n.b_ult_127 = private constant [10 x i8] c"b_ult_127\00"
declare i32 @b_ult_127(ptr, ptr)
@n.s_ult_127 = private constant [10 x i8] c"s_ult_127\00"
declare i32 @s_ult_127(ptr, i127, i32, i32)
@n.m_ult_127 = private constant [10 x i8] c"m_ult_127\00"
declare i32 @m_ult_127(i127, i127, ptr)
@n.x_ult_127 = private constant [10 x i8] c"x_ult_127\00"
declare i32 @x_ult_127(ptr, ptr, i32)
@n.v_ule_127 = private constant [10 x i8] c"v_ule_127\00"
declare i32 @v_ule_127(i127, i127)
@n.b_ule_127 = private constant [10 x i8] c"b_ule_127\00"
declare i32 @b_ule_127(ptr, ptr)
@n.s_ule_127 = private constant [10 x i8] c"s_ule_127\00"
declare i32 @s_ule_127(ptr, i127, i32, i32)
@n.m_ule_127 = private constant [10 x i8] c"m_ule_127\00"
declare i32 @m_ule_127(i127, i127, ptr)
@n.x_ule_127 = private constant [10 x i8] c"x_ule_127\00"
declare i32 @x_ule_127(ptr, ptr, i32)
@n.v_ugt_127 = private constant [10 x i8] c"v_ugt_127\00"
declare i32 @v_ugt_127(i127, i127)
@n.b_ugt_127 = private constant [10 x i8] c"b_ugt_127\00"
declare i32 @b_ugt_127(ptr, ptr)
@n.s_ugt_127 = private constant [10 x i8] c"s_ugt_127\00"
declare i32 @s_ugt_127(ptr, i127, i32, i32)
@n.m_ugt_127 = private constant [10 x i8] c"m_ugt_127\00"
declare i32 @m_ugt_127(i127, i127, ptr)
@n.x_ugt_127 = private constant [10 x i8] c"x_ugt_127\00"
declare i32 @x_ugt_127(ptr, ptr, i32)
@n.v_uge_127 = private constant [10 x i8] c"v_uge_127\00"
declare i32 @v_uge_127(i127, i127)
@n.b_uge_127 = private constant [10 x i8] c"b_uge_127\00"
declare i32 @b_uge_127(ptr, ptr)
@n.s_uge_127 = private constant [10 x i8] c"s_uge_127\00"
declare i32 @s_uge_127(ptr, i127, i32, i32)
@n.m_uge_127 = private constant [10 x i8] c"m_uge_127\00"
declare i32 @m_uge_127(i127, i127, ptr)
@n.x_uge_127 = private constant [10 x i8] c"x_uge_127\00"
declare i32 @x_uge_127(ptr, ptr, i32)
@n.v_slt_127 = private constant [10 x i8] c"v_slt_127\00"
declare i32 @v_slt_127(i127, i127)
@n.b_slt_127 = private constant [10 x i8] c"b_slt_127\00"
declare i32 @b_slt_127(ptr, ptr)
@n.s_slt_127 = private constant [10 x i8] c"s_slt_127\00"
declare i32 @s_slt_127(ptr, i127, i32, i32)
@n.m_slt_127 = private constant [10 x i8] c"m_slt_127\00"
declare i32 @m_slt_127(i127, i127, ptr)
@n.x_slt_127 = private constant [10 x i8] c"x_slt_127\00"
declare i32 @x_slt_127(ptr, ptr, i32)
@n.v_sle_127 = private constant [10 x i8] c"v_sle_127\00"
declare i32 @v_sle_127(i127, i127)
@n.b_sle_127 = private constant [10 x i8] c"b_sle_127\00"
declare i32 @b_sle_127(ptr, ptr)
@n.s_sle_127 = private constant [10 x i8] c"s_sle_127\00"
declare i32 @s_sle_127(ptr, i127, i32, i32)
@n.m_sle_127 = private constant [10 x i8] c"m_sle_127\00"
declare i32 @m_sle_127(i127, i127, ptr)
@n.x_sle_127 = private constant [10 x i8] c"x_sle_127\00"
declare i32 @x_sle_127(ptr, ptr, i32)
@n.v_sgt_127 = private constant [10 x i8] c"v_sgt_127\00"
declare i32 @v_sgt_127(i127, i127)
@n.b_sgt_127 = private constant [10 x i8] c"b_sgt_127\00"
declare i32 @b_sgt_127(ptr, ptr)
@n.s_sgt_127 = private constant [10 x i8] c"s_sgt_127\00"
declare i32 @s_sgt_127(ptr, i127, i32, i32)
@n.m_sgt_127 = private constant [10 x i8] c"m_sgt_127\00"
declare i32 @m_sgt_127(i127, i127, ptr)
@n.x_sgt_127 = private constant [10 x i8] c"x_sgt_127\00"
declare i32 @x_sgt_127(ptr, ptr, i32)
@n.v_sge_127 = private constant [10 x i8] c"v_sge_127\00"
declare i32 @v_sge_127(i127, i127)
@n.b_sge_127 = private constant [10 x i8] c"b_sge_127\00"
declare i32 @b_sge_127(ptr, ptr)
@n.s_sge_127 = private constant [10 x i8] c"s_sge_127\00"
declare i32 @s_sge_127(ptr, i127, i32, i32)
@n.m_sge_127 = private constant [10 x i8] c"m_sge_127\00"
declare i32 @m_sge_127(i127, i127, ptr)
@n.x_sge_127 = private constant [10 x i8] c"x_sge_127\00"
declare i32 @x_sge_127(ptr, ptr, i32)
@e.eq.127 = private constant [77 x i32] [i32 1, i32 0, i32 0, i32 0, i32 0, i32 1, i32 1, i32 1, i32 0, i32 0, i32 0, i32 0, i32 1, i32 1, i32 1, i32 0, i32 0, i32 0, i32 0, i32 1, i32 1, i32 1, i32 0, i32 0, i32 0, i32 0, i32 1, i32 1, i32 1, i32 0, i32 0, i32 0, i32 0, i32 1, i32 1, i32 1, i32 0, i32 0, i32 0, i32 0, i32 1, i32 1, i32 1, i32 0, i32 0, i32 0, i32 0, i32 1, i32 1, i32 1, i32 0, i32 0, i32 0, i32 0, i32 1, i32 1, i32 1, i32 0, i32 0, i32 0, i32 0, i32 1, i32 1, i32 1, i32 0, i32 0, i32 0, i32 0, i32 1, i32 1, i32 1, i32 0, i32 0, i32 0, i32 0, i32 1, i32 1]
@e.ne.127 = private constant [77 x i32] [i32 0, i32 1, i32 1, i32 1, i32 1, i32 0, i32 0, i32 0, i32 1, i32 1, i32 1, i32 1, i32 0, i32 0, i32 0, i32 1, i32 1, i32 1, i32 1, i32 0, i32 0, i32 0, i32 1, i32 1, i32 1, i32 1, i32 0, i32 0, i32 0, i32 1, i32 1, i32 1, i32 1, i32 0, i32 0, i32 0, i32 1, i32 1, i32 1, i32 1, i32 0, i32 0, i32 0, i32 1, i32 1, i32 1, i32 1, i32 0, i32 0, i32 0, i32 1, i32 1, i32 1, i32 1, i32 0, i32 0, i32 0, i32 1, i32 1, i32 1, i32 1, i32 0, i32 0, i32 0, i32 1, i32 1, i32 1, i32 1, i32 0, i32 0, i32 0, i32 1, i32 1, i32 1, i32 1, i32 0, i32 0]
@e.ult.127 = private constant [77 x i32] [i32 0, i32 1, i32 1, i32 1, i32 1, i32 0, i32 0, i32 0, i32 1, i32 0, i32 1, i32 1, i32 0, i32 0, i32 0, i32 0, i32 0, i32 0, i32 0, i32 0, i32 0, i32 0, i32 1, i32 0, i32 1, i32 1, i32 0, i32 0, i32 0, i32 1, i32 0, i32 1, i32 0, i32 0, i32 0, i32 0, i32 1, i32 0, i32 1, i32 1, i32 0, i32 0, i32 0, i32 1, i32 1, i32 1, i32 1, i32 0, i32 0, i32 0, i32 0, i32 0, i32 0, i32 0, i32 0, i32 0, i32 0, i32 1, i32 1, i32 1, i32 1, i32 0, i32 0, i32 0, i32 1, i32 1, i32 1, i32 1, i32 0, i32 0, i32 0, i32 1, i32 0, i32 1, i32 0, i32 0, i32 0]
@e.ule.127 = private constant [77 x i32] [i32 1, i32 1, i32 1, i32 1, i32 1, i32 1, i32 1, i32 1, i32 1, i32 0, i32 1, i32 1, i32 1, i32 1, i32 1, i32 0, i32 0, i32 0, i32 0, i32 1, i32 1, i32 1, i32 1, i32 0, i32 1, i32 1, i32 1, i32 1, i32 1, i32 1, i32 0, i32 1, i32 0, i32 1, i32 1, i32 1, i32 1, i32 0, i32 1, i32 1, i32 1, i32 1, i32 1, i32 1, i32 1, i32 1, i32 1, i32 1, i32 1, i32 1, i32 0, i32 0, i32 0, i32 0, i32 1, i32 1, i32 1, i32 1, i32 1, i32 1, i32 1, i32 1, i32 1, i32 1, i32 1, i32 1, i32 1, i32 1, i32 1, i32 1, i32 1, i32 1, i32 0, i32 1, i32 0, i32 1, i32 1]
@e.ugt.127 = private constant [77 x i32] [i32 0, i32 0, i32 0, i32 0, i32 0, i32 0, i32 0, i32 0, i32 0, i32 1, i32 0, i32 0, i32 0, i32 0, i32 0, i32 1, i32 1, i32 1, i32 1, i32 0, i32 0, i32 0, i32 0, i32 1, i32 0, i32 0, i32 0, i32 0, i32 0, i32 0, i32 1, i32 0, i32 1, i32 0, i32 0, i32 0, i32 0, i32 1, i32 0, i32 0, i32 0, i32 0, i32 0, i32 0, i32 0, i32 0, i32 0, i32 0, i32 0, i32 0, i32 1, i32 1, i32 1, i32 1, i32 0, i32 0, i32 0, i32 0, i32 0, i32 0, i32 0, i32 0, i32 0, i32 0, i32 0, i32 0, i32 0, i32 0, i32 0, i32 0, i32 0, i32 0, i32 1, i32 0, i32 1, i32 0, i32 0]
@e.uge.127 = private constant [77 x i32] [i32 1, i32 0, i32 0, i32 0, i32 0, i32 1, i32 1, i32 1, i32 0, i32 1, i32 0, i32 0, i32 1, i32 1, i32 1, i32 1, i32 1, i32 1, i32 1, i32 1, i32 1, i32 1, i32 0, i32 1, i32 0, i32 0, i32 1, i32 1, i32 1, i32 0, i32 1, i32 0, i32 1, i32 1, i32 1, i32 1, i32 0, i32 1, i32 0, i32 0, i32 1, i32 1, i32 1, i32 0, i32 0, i32 0, i32 0, i32 1, i32 1, i32 1, i32 1, i32 1, i32 1, i32 1, i32 1, i32 1, i32 1, i32 0, i32 0, i32 0, i32 0, i32 1, i32 1, i32 1, i32 0, i32 0, i32 0, i32 0, i32 1, i32 1, i32 1, i32 0, i32 1, i32 0, i32 1, i32 1, i32 1]
@e.slt.127 = private constant [77 x i32] [i32 0, i32 1, i32 0, i32 1, i32 0, i32 0, i32 0, i32 0, i32 1, i32 0, i32 1, i32 0, i32 0, i32 0, i32 0, i32 1, i32 0, i32 1, i32 0, i32 0, i32 0, i32 0, i32 1, i32 0, i32 1, i32 0, i32 0, i32 0, i32 0, i32 1, i32 0, i32 1, i32 0, i32 0, i32 0, i32 0, i32 1, i32 0, i32 1, i32 0, i32 0, i32 0, i32 0, i32 1, i32 0, i32 1, i32 0, i32 0, i32 0, i32 0, i32 1, i32 0, i32 1, i32 0, i32 0, i32 0, i32 0, i32 1, i32 0, i32 1, i32 0, i32 0, i32 0, i32 0, i32 1, i32 0, i32 1, i32 0, i32 0, i32 0, i32 0, i32 1, i32 0, i32 1, i32 0, i32 0, i32 0]
@e.sle.127 = private constant [77 x i32] [i32 1, i32 1, i32 0, i32 1, i32 0, i32 1, i32 1, i32 1, i32 1, i32 0, i32 1, i32 0, i32 1, i32 1, i32 1, i32 1, i32 0, i32 1, i32 0, i32 1, i32 1, i32 1, i32 1, i32 0, i32 1, i32 0, i32 1, i32 1, i32 1, i32 1, i32 0, i32 1, i32 0, i32 1, i32 1, i32 1, i32 1, i32 0, i32 1, i32 0, i32 1, i32 1, i32 1, i32 1, i32 0, i32 1, i32 0, i32 1, i32 1, i32 1, i32 1, i32 0, i32 1, i32 0, i32 1, i32 1, i32 1, i32 1, i32 0, i32 1, i32 0, i32 1, i32 1, i32 1, i32 1, i32 0, i32 1, i32 0, i32 1, i32 1, i32 1, i32 1, i32 0, i32 1, i32 0, i32 1, i32 1]
@e.sgt.127 = private constant [77 x i32] [i32 0, i32 0, i32 1, i32 0, i32 1, i32 0, i32 0, i32 0, i32 0, i32 1, i32 0, i32 1, i32 0, i32 0, i32 0, i32 0, i32 1, i32 0, i32 1, i32 0, i32 0, i32 0, i32 0, i32 1, i32 0, i32 1, i32 0, i32 0, i32 0, i32 0, i32 1, i32 0, i32 1, i32 0, i32 0, i32 0, i32 0, i32 1, i32 0, i32 1, i32 0, i32 0, i32 0, i32 0, i32 1, i32 0, i32 1, i32 0, i32 0, i32 0, i32 0, i32 1, i32 0, i32 1, i32 0, i32 0, i32 0, i32 0, i32 1, i32 0, i32 1, i32 0, i32 0, i32 0, i32 0, i32 1, i32 0, i32 1, i32 0, i32 0, i32 0, i32 0, i32 1, i32 0, i32 1, i32 0, i32 0]
@e.sge.127 = private constant [77 x i32] [i32 1, i32 0, i32 1, i32 0, i32 1, i32 1, i32 1, i32 1, i32 0, i32 1, i32 0, i32 1, i32 1, i32 1, i32 1, i32 0, i32 1, i32 0, i32 1, i32 1, i32 1, i32 1, i32 0, i32 1, i32 0, i32 1, i32 1, i32 1, i32 1, i32 0, i32 1, i32 0, i32 1, i32 1, i32 1, i32 1, i32 0, i32 1, i32 0, i32 1, i32 1, i32 1, i32 1, i32 0, i32 1, i32 0, i32 1, i32 1, i32 1, i32 1, i32 0, i32 1, i32 0, i32 1, i32 1, i32 1, i32 1, i32 0, i32 1, i32 0, i32 1, i32 1, i32 1, i32 1, i32 0, i32 1, i32 0, i32 1, i32 1, i32 1, i32 1, i32 0, i32 1, i32 0, i32 1, i32 1, i32 1]
@n.v_eq_128 = private constant [9 x i8] c"v_eq_128\00"
declare i32 @v_eq_128(i128, i128)
@n.b_eq_128 = private constant [9 x i8] c"b_eq_128\00"
declare i32 @b_eq_128(ptr, ptr)
@n.s_eq_128 = private constant [9 x i8] c"s_eq_128\00"
declare i32 @s_eq_128(ptr, i128, i32, i32)
@n.m_eq_128 = private constant [9 x i8] c"m_eq_128\00"
declare i32 @m_eq_128(i128, i128, ptr)
@n.x_eq_128 = private constant [9 x i8] c"x_eq_128\00"
declare i32 @x_eq_128(ptr, ptr, i32)
@n.v_ne_128 = private constant [9 x i8] c"v_ne_128\00"
declare i32 @v_ne_128(i128, i128)
@n.b_ne_128 = private constant [9 x i8] c"b_ne_128\00"
declare i32 @b_ne_128(ptr, ptr)
@n.s_ne_128 = private constant [9 x i8] c"s_ne_128\00"
declare i32 @s_ne_128(ptr, i128, i32, i32)
@n.m_ne_128 = private constant [9 x i8] c"m_ne_128\00"
declare i32 @m_ne_128(i128, i128, ptr)
@n.x_ne_128 = private constant [9 x i8] c"x_ne_128\00"
declare i32 @x_ne_128(ptr, ptr, i32)
@n.v_ult_128 = private constant [10 x i8] c"v_ult_128\00"
declare i32 @v_ult_128(i128, i128)
@n.b_ult_128 = private constant [10 x i8] c"b_ult_128\00"
declare i32 @b_ult_128(ptr, ptr)
@n.s_ult_128 = private constant [10 x i8] c"s_ult_128\00"
declare i32 @s_ult_128(ptr, i128, i32, i32)
@n.m_ult_128 = private constant [10 x i8] c"m_ult_128\00"
declare i32 @m_ult_128(i128, i128, ptr)
@n.x_ult_128 = private constant [10 x i8] c"x_ult_128\00"
declare i32 @x_ult_128(ptr, ptr, i32)
@n.v_ule_128 = private constant [10 x i8] c"v_ule_128\00"
declare i32 @v_ule_128(i128, i128)
@n.b_ule_128 = private constant [10 x i8] c"b_ule_128\00"
declare i32 @b_ule_128(ptr, ptr)
@n.s_ule_128 = private constant [10 x i8] c"s_ule_128\00"
declare i32 @s_ule_128(ptr, i128, i32, i32)
@n.m_ule_128 = private constant [10 x i8] c"m_ule_128\00"
declare i32 @m_ule_128(i128, i128, ptr)
@n.x_ule_128 = private constant [10 x i8] c"x_ule_128\00"
declare i32 @x_ule_128(ptr, ptr, i32)
@n.v_ugt_128 = private constant [10 x i8] c"v_ugt_128\00"
declare i32 @v_ugt_128(i128, i128)
@n.b_ugt_128 = private constant [10 x i8] c"b_ugt_128\00"
declare i32 @b_ugt_128(ptr, ptr)
@n.s_ugt_128 = private constant [10 x i8] c"s_ugt_128\00"
declare i32 @s_ugt_128(ptr, i128, i32, i32)
@n.m_ugt_128 = private constant [10 x i8] c"m_ugt_128\00"
declare i32 @m_ugt_128(i128, i128, ptr)
@n.x_ugt_128 = private constant [10 x i8] c"x_ugt_128\00"
declare i32 @x_ugt_128(ptr, ptr, i32)
@n.v_uge_128 = private constant [10 x i8] c"v_uge_128\00"
declare i32 @v_uge_128(i128, i128)
@n.b_uge_128 = private constant [10 x i8] c"b_uge_128\00"
declare i32 @b_uge_128(ptr, ptr)
@n.s_uge_128 = private constant [10 x i8] c"s_uge_128\00"
declare i32 @s_uge_128(ptr, i128, i32, i32)
@n.m_uge_128 = private constant [10 x i8] c"m_uge_128\00"
declare i32 @m_uge_128(i128, i128, ptr)
@n.x_uge_128 = private constant [10 x i8] c"x_uge_128\00"
declare i32 @x_uge_128(ptr, ptr, i32)
@n.v_slt_128 = private constant [10 x i8] c"v_slt_128\00"
declare i32 @v_slt_128(i128, i128)
@n.b_slt_128 = private constant [10 x i8] c"b_slt_128\00"
declare i32 @b_slt_128(ptr, ptr)
@n.s_slt_128 = private constant [10 x i8] c"s_slt_128\00"
declare i32 @s_slt_128(ptr, i128, i32, i32)
@n.m_slt_128 = private constant [10 x i8] c"m_slt_128\00"
declare i32 @m_slt_128(i128, i128, ptr)
@n.x_slt_128 = private constant [10 x i8] c"x_slt_128\00"
declare i32 @x_slt_128(ptr, ptr, i32)
@n.v_sle_128 = private constant [10 x i8] c"v_sle_128\00"
declare i32 @v_sle_128(i128, i128)
@n.b_sle_128 = private constant [10 x i8] c"b_sle_128\00"
declare i32 @b_sle_128(ptr, ptr)
@n.s_sle_128 = private constant [10 x i8] c"s_sle_128\00"
declare i32 @s_sle_128(ptr, i128, i32, i32)
@n.m_sle_128 = private constant [10 x i8] c"m_sle_128\00"
declare i32 @m_sle_128(i128, i128, ptr)
@n.x_sle_128 = private constant [10 x i8] c"x_sle_128\00"
declare i32 @x_sle_128(ptr, ptr, i32)
@n.v_sgt_128 = private constant [10 x i8] c"v_sgt_128\00"
declare i32 @v_sgt_128(i128, i128)
@n.b_sgt_128 = private constant [10 x i8] c"b_sgt_128\00"
declare i32 @b_sgt_128(ptr, ptr)
@n.s_sgt_128 = private constant [10 x i8] c"s_sgt_128\00"
declare i32 @s_sgt_128(ptr, i128, i32, i32)
@n.m_sgt_128 = private constant [10 x i8] c"m_sgt_128\00"
declare i32 @m_sgt_128(i128, i128, ptr)
@n.x_sgt_128 = private constant [10 x i8] c"x_sgt_128\00"
declare i32 @x_sgt_128(ptr, ptr, i32)
@n.v_sge_128 = private constant [10 x i8] c"v_sge_128\00"
declare i32 @v_sge_128(i128, i128)
@n.b_sge_128 = private constant [10 x i8] c"b_sge_128\00"
declare i32 @b_sge_128(ptr, ptr)
@n.s_sge_128 = private constant [10 x i8] c"s_sge_128\00"
declare i32 @s_sge_128(ptr, i128, i32, i32)
@n.m_sge_128 = private constant [10 x i8] c"m_sge_128\00"
declare i32 @m_sge_128(i128, i128, ptr)
@n.x_sge_128 = private constant [10 x i8] c"x_sge_128\00"
declare i32 @x_sge_128(ptr, ptr, i32)
@e.eq.128 = private constant [77 x i32] [i32 1, i32 0, i32 0, i32 0, i32 0, i32 1, i32 1, i32 1, i32 0, i32 0, i32 0, i32 0, i32 1, i32 1, i32 1, i32 0, i32 0, i32 0, i32 0, i32 1, i32 1, i32 1, i32 0, i32 0, i32 0, i32 0, i32 1, i32 1, i32 1, i32 0, i32 0, i32 0, i32 0, i32 1, i32 1, i32 1, i32 0, i32 0, i32 0, i32 0, i32 1, i32 1, i32 1, i32 0, i32 0, i32 0, i32 0, i32 1, i32 1, i32 1, i32 0, i32 0, i32 0, i32 0, i32 1, i32 1, i32 1, i32 0, i32 0, i32 0, i32 0, i32 1, i32 1, i32 1, i32 0, i32 0, i32 0, i32 0, i32 1, i32 1, i32 1, i32 0, i32 0, i32 0, i32 0, i32 1, i32 1]
@e.ne.128 = private constant [77 x i32] [i32 0, i32 1, i32 1, i32 1, i32 1, i32 0, i32 0, i32 0, i32 1, i32 1, i32 1, i32 1, i32 0, i32 0, i32 0, i32 1, i32 1, i32 1, i32 1, i32 0, i32 0, i32 0, i32 1, i32 1, i32 1, i32 1, i32 0, i32 0, i32 0, i32 1, i32 1, i32 1, i32 1, i32 0, i32 0, i32 0, i32 1, i32 1, i32 1, i32 1, i32 0, i32 0, i32 0, i32 1, i32 1, i32 1, i32 1, i32 0, i32 0, i32 0, i32 1, i32 1, i32 1, i32 1, i32 0, i32 0, i32 0, i32 1, i32 1, i32 1, i32 1, i32 0, i32 0, i32 0, i32 1, i32 1, i32 1, i32 1, i32 0, i32 0, i32 0, i32 1, i32 1, i32 1, i32 1, i32 0, i32 0]
@e.ult.128 = private constant [77 x i32] [i32 0, i32 1, i32 1, i32 1, i32 1, i32 0, i32 0, i32 0, i32 1, i32 0, i32 1, i32 1, i32 0, i32 0, i32 0, i32 0, i32 0, i32 0, i32 0, i32 0, i32 0, i32 0, i32 1, i32 0, i32 1, i32 1, i32 0, i32 0, i32 0, i32 1, i32 0, i32 1, i32 0, i32 0, i32 0, i32 0, i32 1, i32 0, i32 1, i32 1, i32 0, i32 0, i32 0, i32 1, i32 0, i32 1, i32 0, i32 0, i32 0, i32 0, i32 0, i32 0, i32 0, i32 0, i32 0, i32 0, i32 0, i32 1, i32 1, i32 1, i32 1, i32 0, i32 0, i32 0, i32 1, i32 1, i32 1, i32 1, i32 0, i32 0, i32 0, i32 1, i32 0, i32 1, i32 0, i32 0, i32 0]
@e.ule.128 = private constant [77 x i32] [i32 1, i32 1, i32 1, i32 1, i32 1, i32 1, i32 1, i32 1, i32 1, i32 0, i32 1, i32 1, i32 1, i32 1, i32 1, i32 0, i32 0, i32 0, i32 0, i32 1, i32 1, i32 1, i32 1, i32 0, i32 1, i32 1, i32 1, i32 1, i32 1, i32 1, i32 0, i32 1, i32 0, i32 1, i32 1, i32 1, i32 1, i32 0, i32 1, i32 1, i32 1, i32 1, i32 1, i32 1, i32 0, i32 1, i32 0, i32 1, i32 1, i32 1, i32 0, i32 0, i32 0, i32 0, i32 1, i32 1, i32 1, i32 1, i32 1, i32 1, i32 1, i32 1, i32 1, i32 1, i32 1, i32 1, i32 1, i32 1, i32 1, i32 1, i32 1, i32 1, i32 0, i32 1, i32 0, i32 1, i32 1]
@e.ugt.128 = private constant [77 x i32] [i32 0, i32 0, i32 0, i32 0, i32 0, i32 0, i32 0, i32 0, i32 0, i32 1, i32 0, i32 0, i32 0, i32 0, i32 0, i32 1, i32 1, i32 1, i32 1, i32 0, i32 0, i32 0, i32 0, i32 1, i32 0, i32 0, i32 0, i32 0, i32 0, i32 0, i32 1, i32 0, i32 1, i32 0, i32 0, i32 0, i32 0, i32 1, i32 0, i32 0, i32 0, i32 0, i32 0, i32 0, i32 1, i32 0, i32 1, i32 0, i32 0, i32 0, i32 1, i32 1, i32 1, i32 1, i32 0, i32 0, i32 0, i32 0, i32 0, i32 0, i32 0, i32 0, i32 0, i32 0, i32 0, i32 0, i32 0, i32 0, i32 0, i32 0, i32 0, i32 0, i32 1, i32 0, i32 1, i32 0, i32 0]
@e.uge.128 = private constant [77 x i32] [i32 1, i32 0, i32 0, i32 0, i32 0, i32 1, i32 1, i32 1, i32 0, i32 1, i32 0, i32 0, i32 1, i32 1, i32 1, i32 1, i32 1, i32 1, i32 1, i32 1, i32 1, i32 1, i32 0, i32 1, i32 0, i32 0, i32 1, i32 1, i32 1, i32 0, i32 1, i32 0, i32 1, i32 1, i32 1, i32 1, i32 0, i32 1, i32 0, i32 0, i32 1, i32 1, i32 1, i32 0, i32 1, i32 0, i32 1, i32 1, i32 1, i32 1, i32 1, i32 1, i32 1, i32 1, i32 1, i32 1, i32 1, i32 0, i32 0, i32 0, i32 0, i32 1, i32 1, i32 1, i32 0, i32 0, i32 0, i32 0, i32 1, i32 1, i32 1, i32 0, i32 1, i32 0, i32 1, i32 1, i32 1]
@e.slt.128 = private constant [77 x i32] [i32 0, i32 1, i32 0, i32 1, i32 0, i32 0, i32 0, i32 0, i32 1, i32 0, i32 1, i32 0, i32 0, i32 0, i32 0, i32 1, i32 0, i32 1, i32 0, i32 0, i32 0, i32 0, i32 1, i32 0, i32 1, i32 0, i32 0, i32 0, i32 0, i32 1, i32 0, i32 1, i32 0, i32 0, i32 0, i32 0, i32 1, i32 0, i32 1, i32 0, i32 0, i32 0, i32 0, i32 1, i32 1, i32 1, i32 1, i32 0, i32 0, i32 0, i32 1, i32 0, i32 1, i32 0, i32 0, i32 0, i32 0, i32 1, i32 0, i32 1, i32 0, i32 0, i32 0, i32 0, i32 1, i32 0, i32 1, i32 0, i32 0, i32 0, i32 0, i32 1, i32 0, i32 1, i32 0, i32 0, i32 0]
@e.sle.128 = private constant [77 x i32] [i32 1, i32 1, i32 0, i32 1, i32 0, i32 1, i32 1, i32 1, i32 1, i32 0, i32 1, i32 0, i32 1, i32 1, i32 1, i32 1, i32 0, i32 1, i32 0, i32 1, i32 1, i32 1, i32 1, i32 0, i32 1, i32 0, i32 1, i32 1, i32 1, i32 1, i32 0, i32 1, i32 0, i32 1, i32 1, i32 1, i32 1, i32 0, i32 1, i32 0, i32 1, i32 1, i32 1, i32 1, i32 1, i32 1, i32 1, i32 1, i32 1, i32 1, i32 1, i32 0, i32 1, i32 0, i32 1, i32 1, i32 1, i32 1, i32 0, i32 1, i32 0, i32 1, i32 1, i32 1, i32 1, i32 0, i32 1, i32 0, i32 1, i32 1, i32 1, i32 1, i32 0, i32 1, i32 0, i32 1, i32 1]
@e.sgt.128 = private constant [77 x i32] [i32 0, i32 0, i32 1, i32 0, i32 1, i32 0, i32 0, i32 0, i32 0, i32 1, i32 0, i32 1, i32 0, i32 0, i32 0, i32 0, i32 1, i32 0, i32 1, i32 0, i32 0, i32 0, i32 0, i32 1, i32 0, i32 1, i32 0, i32 0, i32 0, i32 0, i32 1, i32 0, i32 1, i32 0, i32 0, i32 0, i32 0, i32 1, i32 0, i32 1, i32 0, i32 0, i32 0, i32 0, i32 0, i32 0, i32 0, i32 0, i32 0, i32 0, i32 0, i32 1, i32 0, i32 1, i32 0, i32 0, i32 0, i32 0, i32 1, i32 0, i32 1, i32 0, i32 0, i32 0, i32 0, i32 1, i32 0, i32 1, i32 0, i32 0, i32 0, i32 0, i32 1, i32 0, i32 1, i32 0, i32 0]
@e.sge.128 = private constant [77 x i32] [i32 1, i32 0, i32 1, i32 0, i32 1, i32 1, i32 1, i32 1, i32 0, i32 1, i32 0, i32 1, i32 1, i32 1, i32 1, i32 0, i32 1, i32 0, i32 1, i32 1, i32 1, i32 1, i32 0, i32 1, i32 0, i32 1, i32 1, i32 1, i32 1, i32 0, i32 1, i32 0, i32 1, i32 1, i32 1, i32 1, i32 0, i32 1, i32 0, i32 1, i32 1, i32 1, i32 1, i32 0, i32 0, i32 0, i32 0, i32 1, i32 1, i32 1, i32 0, i32 1, i32 0, i32 1, i32 1, i32 1, i32 1, i32 0, i32 1, i32 0, i32 1, i32 1, i32 1, i32 1, i32 0, i32 1, i32 0, i32 1, i32 1, i32 1, i32 1, i32 0, i32 1, i32 0, i32 1, i32 1, i32 1]
@n.v_eq_129 = private constant [9 x i8] c"v_eq_129\00"
declare i32 @v_eq_129(i129, i129)
@n.b_eq_129 = private constant [9 x i8] c"b_eq_129\00"
declare i32 @b_eq_129(ptr, ptr)
@n.s_eq_129 = private constant [9 x i8] c"s_eq_129\00"
declare i32 @s_eq_129(ptr, i129, i32, i32)
@n.m_eq_129 = private constant [9 x i8] c"m_eq_129\00"
declare i32 @m_eq_129(i129, i129, ptr)
@n.x_eq_129 = private constant [9 x i8] c"x_eq_129\00"
declare i32 @x_eq_129(ptr, ptr, i32)
@n.v_ne_129 = private constant [9 x i8] c"v_ne_129\00"
declare i32 @v_ne_129(i129, i129)
@n.b_ne_129 = private constant [9 x i8] c"b_ne_129\00"
declare i32 @b_ne_129(ptr, ptr)
@n.s_ne_129 = private constant [9 x i8] c"s_ne_129\00"
declare i32 @s_ne_129(ptr, i129, i32, i32)
@n.m_ne_129 = private constant [9 x i8] c"m_ne_129\00"
declare i32 @m_ne_129(i129, i129, ptr)
@n.x_ne_129 = private constant [9 x i8] c"x_ne_129\00"
declare i32 @x_ne_129(ptr, ptr, i32)
@n.v_ult_129 = private constant [10 x i8] c"v_ult_129\00"
declare i32 @v_ult_129(i129, i129)
@n.b_ult_129 = private constant [10 x i8] c"b_ult_129\00"
declare i32 @b_ult_129(ptr, ptr)
@n.s_ult_129 = private constant [10 x i8] c"s_ult_129\00"
declare i32 @s_ult_129(ptr, i129, i32, i32)
@n.m_ult_129 = private constant [10 x i8] c"m_ult_129\00"
declare i32 @m_ult_129(i129, i129, ptr)
@n.x_ult_129 = private constant [10 x i8] c"x_ult_129\00"
declare i32 @x_ult_129(ptr, ptr, i32)
@n.v_ule_129 = private constant [10 x i8] c"v_ule_129\00"
declare i32 @v_ule_129(i129, i129)
@n.b_ule_129 = private constant [10 x i8] c"b_ule_129\00"
declare i32 @b_ule_129(ptr, ptr)
@n.s_ule_129 = private constant [10 x i8] c"s_ule_129\00"
declare i32 @s_ule_129(ptr, i129, i32, i32)
@n.m_ule_129 = private constant [10 x i8] c"m_ule_129\00"
declare i32 @m_ule_129(i129, i129, ptr)
@n.x_ule_129 = private constant [10 x i8] c"x_ule_129\00"
declare i32 @x_ule_129(ptr, ptr, i32)
@n.v_ugt_129 = private constant [10 x i8] c"v_ugt_129\00"
declare i32 @v_ugt_129(i129, i129)
@n.b_ugt_129 = private constant [10 x i8] c"b_ugt_129\00"
declare i32 @b_ugt_129(ptr, ptr)
@n.s_ugt_129 = private constant [10 x i8] c"s_ugt_129\00"
declare i32 @s_ugt_129(ptr, i129, i32, i32)
@n.m_ugt_129 = private constant [10 x i8] c"m_ugt_129\00"
declare i32 @m_ugt_129(i129, i129, ptr)
@n.x_ugt_129 = private constant [10 x i8] c"x_ugt_129\00"
declare i32 @x_ugt_129(ptr, ptr, i32)
@n.v_uge_129 = private constant [10 x i8] c"v_uge_129\00"
declare i32 @v_uge_129(i129, i129)
@n.b_uge_129 = private constant [10 x i8] c"b_uge_129\00"
declare i32 @b_uge_129(ptr, ptr)
@n.s_uge_129 = private constant [10 x i8] c"s_uge_129\00"
declare i32 @s_uge_129(ptr, i129, i32, i32)
@n.m_uge_129 = private constant [10 x i8] c"m_uge_129\00"
declare i32 @m_uge_129(i129, i129, ptr)
@n.x_uge_129 = private constant [10 x i8] c"x_uge_129\00"
declare i32 @x_uge_129(ptr, ptr, i32)
@n.v_slt_129 = private constant [10 x i8] c"v_slt_129\00"
declare i32 @v_slt_129(i129, i129)
@n.b_slt_129 = private constant [10 x i8] c"b_slt_129\00"
declare i32 @b_slt_129(ptr, ptr)
@n.s_slt_129 = private constant [10 x i8] c"s_slt_129\00"
declare i32 @s_slt_129(ptr, i129, i32, i32)
@n.m_slt_129 = private constant [10 x i8] c"m_slt_129\00"
declare i32 @m_slt_129(i129, i129, ptr)
@n.x_slt_129 = private constant [10 x i8] c"x_slt_129\00"
declare i32 @x_slt_129(ptr, ptr, i32)
@n.v_sle_129 = private constant [10 x i8] c"v_sle_129\00"
declare i32 @v_sle_129(i129, i129)
@n.b_sle_129 = private constant [10 x i8] c"b_sle_129\00"
declare i32 @b_sle_129(ptr, ptr)
@n.s_sle_129 = private constant [10 x i8] c"s_sle_129\00"
declare i32 @s_sle_129(ptr, i129, i32, i32)
@n.m_sle_129 = private constant [10 x i8] c"m_sle_129\00"
declare i32 @m_sle_129(i129, i129, ptr)
@n.x_sle_129 = private constant [10 x i8] c"x_sle_129\00"
declare i32 @x_sle_129(ptr, ptr, i32)
@n.v_sgt_129 = private constant [10 x i8] c"v_sgt_129\00"
declare i32 @v_sgt_129(i129, i129)
@n.b_sgt_129 = private constant [10 x i8] c"b_sgt_129\00"
declare i32 @b_sgt_129(ptr, ptr)
@n.s_sgt_129 = private constant [10 x i8] c"s_sgt_129\00"
declare i32 @s_sgt_129(ptr, i129, i32, i32)
@n.m_sgt_129 = private constant [10 x i8] c"m_sgt_129\00"
declare i32 @m_sgt_129(i129, i129, ptr)
@n.x_sgt_129 = private constant [10 x i8] c"x_sgt_129\00"
declare i32 @x_sgt_129(ptr, ptr, i32)
@n.v_sge_129 = private constant [10 x i8] c"v_sge_129\00"
declare i32 @v_sge_129(i129, i129)
@n.b_sge_129 = private constant [10 x i8] c"b_sge_129\00"
declare i32 @b_sge_129(ptr, ptr)
@n.s_sge_129 = private constant [10 x i8] c"s_sge_129\00"
declare i32 @s_sge_129(ptr, i129, i32, i32)
@n.m_sge_129 = private constant [10 x i8] c"m_sge_129\00"
declare i32 @m_sge_129(i129, i129, ptr)
@n.x_sge_129 = private constant [10 x i8] c"x_sge_129\00"
declare i32 @x_sge_129(ptr, ptr, i32)
@e.eq.129 = private constant [77 x i32] [i32 1, i32 0, i32 0, i32 0, i32 0, i32 0, i32 1, i32 1, i32 0, i32 0, i32 0, i32 0, i32 0, i32 1, i32 1, i32 0, i32 0, i32 0, i32 0, i32 0, i32 1, i32 1, i32 0, i32 0, i32 0, i32 0, i32 0, i32 1, i32 1, i32 0, i32 0, i32 0, i32 0, i32 0, i32 1, i32 1, i32 0, i32 0, i32 0, i32 0, i32 0, i32 1, i32 1, i32 0, i32 0, i32 0, i32 0, i32 0, i32 1, i32 1, i32 0, i32 0, i32 0, i32 0, i32 0, i32 1, i32 1, i32 0, i32 0, i32 0, i32 0, i32 0, i32 1, i32 1, i32 0, i32 0, i32 0, i32 0, i32 0, i32 1, i32 1, i32 0, i32 0, i32 0, i32 0, i32 0, i32 1]
@e.ne.129 = private constant [77 x i32] [i32 0, i32 1, i32 1, i32 1, i32 1, i32 1, i32 0, i32 0, i32 1, i32 1, i32 1, i32 1, i32 1, i32 0, i32 0, i32 1, i32 1, i32 1, i32 1, i32 1, i32 0, i32 0, i32 1, i32 1, i32 1, i32 1, i32 1, i32 0, i32 0, i32 1, i32 1, i32 1, i32 1, i32 1, i32 0, i32 0, i32 1, i32 1, i32 1, i32 1, i32 1, i32 0, i32 0, i32 1, i32 1, i32 1, i32 1, i32 1, i32 0, i32 0, i32 1, i32 1, i32 1, i32 1, i32 1, i32 0, i32 0, i32 1, i32 1, i32 1, i32 1, i32 1, i32 0, i32 0, i32 1, i32 1, i32 1, i32 1, i32 1, i32 0, i32 0, i32 1, i32 1, i32 1, i32 1, i32 1, i32 0]
@e.ult.129 = private constant [77 x i32] [i32 0, i32 1, i32 1, i32 1, i32 1, i32 1, i32 0, i32 0, i32 1, i32 0, i32 1, i32 1, i32 1, i32 0, i32 0, i32 0, i32 0, i32 0, i32 0, i32 0, i32 0, i32 0, i32 1, i32 0, i32 1, i32 1, i32 1, i32 0, i32 0, i32 1, i32 0, i32 1, i32 0, i32 1, i32 0, i32 0, i32 1, i32 0, i32 1, i32 1, i32 1, i32 0, i32 0, i32 1, i32 0, i32 1, i32 0, i32 1, i32 0, i32 0, i32 1, i32 0, i32 1, i32 0, i32 1, i32 0, i32 0, i32 1, i32 0, i32 1, i32 0, i32 0, i32 0, i32 0, i32 1, i32 1, i32 1, i32 1, i32 1, i32 0, i32 0, i32 1, i32 0, i32 1, i32 0, i32 1, i32 0]
@e.ule.129 = private constant [77 x i32] [i32 1, i32 1, i32 1, i32 1, i32 1, i32 1, i32 1, i32 1, i32 1, i32 0, i32 1, i32 1, i32 1, i32 1, i32 1, i32 0, i32 0, i32 0, i32 0, i32 0, i32 1, i32 1, i32 1, i32 0, i32 1, i32 1, i32 1, i32 1, i32 1, i32 1, i32 0, i32 1, i32 0, i32 1, i32 1, i32 1, i32 1, i32 0, i32 1, i32 1, i32 1, i32 1, i32 1, i32 1, i32 0, i32 1, i32 0, i32 1, i32 1, i32 1, i32 1, i32 0, i32 1, i32 0, i32 1, i32 1, i32 1, i32 1, i32 0, i32 1, i32 0, i32 0, i32 1, i32 1, i32 1, i32 1, i32 1, i32 1, i32 1, i32 1, i32 1, i32 1, i32 0, i32 1, i32 0, i32 1, i32 1]
@e.ugt.129 = private constant [77 x i32] [i32 0, i32 0, i32 0, i32 0, i32 0, i32 0, i32 0, i32 0, i32 0, i32 1, i32 0, i32 0, i32 0, i32 0, i32 0, i32 1, i32 1, i32 1, i32 1, i32 1, i32 0, i32 0, i32 0, i32 1, i32 0, i32 0, i32 0, i32 0, i32 0, i32 0, i32 1, i32 0, i32 1, i32 0, i32 0, i32 0, i32 0, i32 1, i32 0, i32 0, i32 0, i32 0, i32 0, i32 0, i32 1, i32 0, i32 1, i32 0, i32 0, i32 0, i32 0, i32 1, i32 0, i32 1, i32 0, i32 0, i32 0, i32 0, i32 1, i32 0, i32 1, i32 1, i32 0, i32 0, i32 0, i32 0, i32 0, i32 0, i32 0, i32 0, i32 0, i32 0, i32 1, i32 0, i32 1, i32 0, i32 0]
@e.uge.129 = private constant [77 x i32] [i32 1, i32 0, i32 0, i32 0, i32 0, i32 0, i32 1, i32 1, i32 0, i32 1, i32 0, i32 0, i32 0, i32 1, i32 1, i32 1, i32 1, i32 1, i32 1, i32 1, i32 1, i32 1, i32 0, i32 1, i32 0, i32 0, i32 0, i32 1, i32 1, i32 0, i32 1, i32 0, i32 1, i32 0, i32 1, i32 1, i32 0, i32 1, i32 0, i32 0, i32 0, i32 1, i32 1, i32 0, i32 1, i32 0, i32 1, i32 0, i32 1, i32 1, i32 0, i32 1, i32 0, i32 1, i32 0, i32 1, i32 1, i32 0, i32 1, i32 0, i32 1, i32 1, i32 1, i32 1, i32 0, i32 0, i32 0, i32 0, i32 0, i32 1, i32 1, i32 0, i32 1, i32 0, i32 1, i32 0, i32 1]
@e.slt.129 = private constant [77 x i32] [i32 0, i32 1, i32 0, i32 1, i32 0, i32 0, i32 0, i32 0, i32 1, i32 0, i32 1, i32 0, i32 0, i32 0, i32 0, i32 1, i32 0, i32 1, i32 0, i32 1, i32 0, i32 0, i32 1, i32 0, i32 1, i32 0, i32 0, i32 0, i32 0, i32 1, i32 0, i32 1, i32 0, i32 0, i32 0, i32 0, i32 1, i32 0, i32 1, i32 0, i32 0, i32 0, i32 0, i32 1, i32 0, i32 1, i32 0, i32 0, i32 0, i32 0, i32 0, i32 0, i32 0, i32 0, i32 0, i32 0, i32 0, i32 1, i32 1, i32 1, i32 1, i32 1, i32 0, i32 0, i32 1, i32 0, i32 1, i32 0, i32 0, i32 0, i32 0, i32 1, i32 0, i32 1, i32 0, i32 0, i32 0]
@e.sle.129 = private constant [77 x i32] [i32 1, i32 1, i32 0, i32 1, i32 0, i32 0, i32 1, i32 1, i32 1, i32 0, i32 1, i32 0, i32 0, i32 1, i32 1, i32 1, i32 0, i32 1, i32 0, i32 1, i32 1, i32 1, i32 1, i32 0, i32 1, i32 0, i32 0, i32 1, i32 1, i32 1, i32 0, i32 1, i32 0, i32 0, i32 1, i32 1, i32 1, i32 0, i32 1, i32 0, i32 0, i32 1, i32 1, i32 1, i32 0, i32 1, i32 0, i32 0, i32 1, i32 1, i32 0, i32 0, i32 0, i32 0, i32 0, i32 1, i32 1, i32 1, i32 1, i32 1, i32 1, i32 1, i32 1, i32 1, i32 1, i32 0, i32 1, i32 0, i32 0, i32 1, i32 1, i32 1, i32 0, i32 1, i32 0, i32 0, i32 1]
@e.sgt.129 = private constant [77 x i32] [i32 0, i32 0, i32 1, i32 0, i32 1, i32 1, i32 0, i32 0, i32 0, i32 1, i32 0, i32 1, i32 1, i32 0, i32 0, i32 0, i32 1, i32 0, i32 1, i32 0, i32 0, i32 0, i32 0, i32 1, i32 0, i32 1, i32 1, i32 0, i32 0, i32 0, i32 1, i32 0, i32 1, i32 1, i32 0, i32 0, i32 0, i32 1, i32 0, i32 1, i32 1, i32 0, i32 0, i32 0, i32 1, i32 0, i32 1, i32 1, i32 0, i32 0, i32 1, i32 1, i32 1, i32 1, i32 1, i32 0, i32 0, i32 0, i32 0, i32 0, i32 0, i32 0, i32 0, i32 0, i32 0, i32 1, i32 0, i32 1, i32 1, i32 0, i32 0, i32 0, i32 1, i32 0, i32 1, i32 1, i32 0]
@e.sge.129 = private constant [77 x i32] [i32 1, i32 0, i32 1, i32 0, i32 1, i32 1, i32 1, i32 1, i32 0, i32 1, i32 0, i32 1, i32 1, i32 1, i32 1, i32 0, i32 1, i32 0, i32 1, i32 0, i32 1, i32 1, i32 0, i32 1, i32 0, i32 1, i32 1, i32 1, i32 1, i32 0, i32 1, i32 0, i32 1, i32 1, i32 1, i32 1, i32 0, i32 1, i32 0, i32 1, i32 1, i32 1, i32 1, i32 0, i32 1, i32 0, i32 1, i32 1, i32 1, i32 1, i32 1, i32 1, i32 1, i32 1, i32 1, i32 1, i32 1, i32 0, i32 0, i32 0, i32 0, i32 0, i32 1, i32 1, i32 0, i32 1, i32 0, i32 1, i32 1, i32 1, i32 1, i32 0, i32 1, i32 0, i32 1, i32 1, i32 1]
@n.v_eq_192 = private constant [9 x i8] c"v_eq_192\00"
declare i32 @v_eq_192(i192, i192)
@n.b_eq_192 = private constant [9 x i8] c"b_eq_192\00"
declare i32 @b_eq_192(ptr, ptr)
@n.s_eq_192 = private constant [9 x i8] c"s_eq_192\00"
declare i32 @s_eq_192(ptr, i192, i32, i32)
@n.m_eq_192 = private constant [9 x i8] c"m_eq_192\00"
declare i32 @m_eq_192(i192, i192, ptr)
@n.x_eq_192 = private constant [9 x i8] c"x_eq_192\00"
declare i32 @x_eq_192(ptr, ptr, i32)
@n.v_ne_192 = private constant [9 x i8] c"v_ne_192\00"
declare i32 @v_ne_192(i192, i192)
@n.b_ne_192 = private constant [9 x i8] c"b_ne_192\00"
declare i32 @b_ne_192(ptr, ptr)
@n.s_ne_192 = private constant [9 x i8] c"s_ne_192\00"
declare i32 @s_ne_192(ptr, i192, i32, i32)
@n.m_ne_192 = private constant [9 x i8] c"m_ne_192\00"
declare i32 @m_ne_192(i192, i192, ptr)
@n.x_ne_192 = private constant [9 x i8] c"x_ne_192\00"
declare i32 @x_ne_192(ptr, ptr, i32)
@n.v_ult_192 = private constant [10 x i8] c"v_ult_192\00"
declare i32 @v_ult_192(i192, i192)
@n.b_ult_192 = private constant [10 x i8] c"b_ult_192\00"
declare i32 @b_ult_192(ptr, ptr)
@n.s_ult_192 = private constant [10 x i8] c"s_ult_192\00"
declare i32 @s_ult_192(ptr, i192, i32, i32)
@n.m_ult_192 = private constant [10 x i8] c"m_ult_192\00"
declare i32 @m_ult_192(i192, i192, ptr)
@n.x_ult_192 = private constant [10 x i8] c"x_ult_192\00"
declare i32 @x_ult_192(ptr, ptr, i32)
@n.v_ule_192 = private constant [10 x i8] c"v_ule_192\00"
declare i32 @v_ule_192(i192, i192)
@n.b_ule_192 = private constant [10 x i8] c"b_ule_192\00"
declare i32 @b_ule_192(ptr, ptr)
@n.s_ule_192 = private constant [10 x i8] c"s_ule_192\00"
declare i32 @s_ule_192(ptr, i192, i32, i32)
@n.m_ule_192 = private constant [10 x i8] c"m_ule_192\00"
declare i32 @m_ule_192(i192, i192, ptr)
@n.x_ule_192 = private constant [10 x i8] c"x_ule_192\00"
declare i32 @x_ule_192(ptr, ptr, i32)
@n.v_ugt_192 = private constant [10 x i8] c"v_ugt_192\00"
declare i32 @v_ugt_192(i192, i192)
@n.b_ugt_192 = private constant [10 x i8] c"b_ugt_192\00"
declare i32 @b_ugt_192(ptr, ptr)
@n.s_ugt_192 = private constant [10 x i8] c"s_ugt_192\00"
declare i32 @s_ugt_192(ptr, i192, i32, i32)
@n.m_ugt_192 = private constant [10 x i8] c"m_ugt_192\00"
declare i32 @m_ugt_192(i192, i192, ptr)
@n.x_ugt_192 = private constant [10 x i8] c"x_ugt_192\00"
declare i32 @x_ugt_192(ptr, ptr, i32)
@n.v_uge_192 = private constant [10 x i8] c"v_uge_192\00"
declare i32 @v_uge_192(i192, i192)
@n.b_uge_192 = private constant [10 x i8] c"b_uge_192\00"
declare i32 @b_uge_192(ptr, ptr)
@n.s_uge_192 = private constant [10 x i8] c"s_uge_192\00"
declare i32 @s_uge_192(ptr, i192, i32, i32)
@n.m_uge_192 = private constant [10 x i8] c"m_uge_192\00"
declare i32 @m_uge_192(i192, i192, ptr)
@n.x_uge_192 = private constant [10 x i8] c"x_uge_192\00"
declare i32 @x_uge_192(ptr, ptr, i32)
@n.v_slt_192 = private constant [10 x i8] c"v_slt_192\00"
declare i32 @v_slt_192(i192, i192)
@n.b_slt_192 = private constant [10 x i8] c"b_slt_192\00"
declare i32 @b_slt_192(ptr, ptr)
@n.s_slt_192 = private constant [10 x i8] c"s_slt_192\00"
declare i32 @s_slt_192(ptr, i192, i32, i32)
@n.m_slt_192 = private constant [10 x i8] c"m_slt_192\00"
declare i32 @m_slt_192(i192, i192, ptr)
@n.x_slt_192 = private constant [10 x i8] c"x_slt_192\00"
declare i32 @x_slt_192(ptr, ptr, i32)
@n.v_sle_192 = private constant [10 x i8] c"v_sle_192\00"
declare i32 @v_sle_192(i192, i192)
@n.b_sle_192 = private constant [10 x i8] c"b_sle_192\00"
declare i32 @b_sle_192(ptr, ptr)
@n.s_sle_192 = private constant [10 x i8] c"s_sle_192\00"
declare i32 @s_sle_192(ptr, i192, i32, i32)
@n.m_sle_192 = private constant [10 x i8] c"m_sle_192\00"
declare i32 @m_sle_192(i192, i192, ptr)
@n.x_sle_192 = private constant [10 x i8] c"x_sle_192\00"
declare i32 @x_sle_192(ptr, ptr, i32)
@n.v_sgt_192 = private constant [10 x i8] c"v_sgt_192\00"
declare i32 @v_sgt_192(i192, i192)
@n.b_sgt_192 = private constant [10 x i8] c"b_sgt_192\00"
declare i32 @b_sgt_192(ptr, ptr)
@n.s_sgt_192 = private constant [10 x i8] c"s_sgt_192\00"
declare i32 @s_sgt_192(ptr, i192, i32, i32)
@n.m_sgt_192 = private constant [10 x i8] c"m_sgt_192\00"
declare i32 @m_sgt_192(i192, i192, ptr)
@n.x_sgt_192 = private constant [10 x i8] c"x_sgt_192\00"
declare i32 @x_sgt_192(ptr, ptr, i32)
@n.v_sge_192 = private constant [10 x i8] c"v_sge_192\00"
declare i32 @v_sge_192(i192, i192)
@n.b_sge_192 = private constant [10 x i8] c"b_sge_192\00"
declare i32 @b_sge_192(ptr, ptr)
@n.s_sge_192 = private constant [10 x i8] c"s_sge_192\00"
declare i32 @s_sge_192(ptr, i192, i32, i32)
@n.m_sge_192 = private constant [10 x i8] c"m_sge_192\00"
declare i32 @m_sge_192(i192, i192, ptr)
@n.x_sge_192 = private constant [10 x i8] c"x_sge_192\00"
declare i32 @x_sge_192(ptr, ptr, i32)
@e.eq.192 = private constant [77 x i32] [i32 1, i32 0, i32 0, i32 0, i32 0, i32 0, i32 1, i32 1, i32 0, i32 0, i32 0, i32 0, i32 0, i32 1, i32 1, i32 0, i32 0, i32 0, i32 0, i32 0, i32 1, i32 1, i32 0, i32 0, i32 0, i32 0, i32 0, i32 1, i32 1, i32 0, i32 0, i32 0, i32 0, i32 0, i32 1, i32 1, i32 0, i32 0, i32 0, i32 0, i32 0, i32 1, i32 1, i32 0, i32 0, i32 0, i32 0, i32 0, i32 1, i32 1, i32 0, i32 0, i32 0, i32 0, i32 0, i32 1, i32 1, i32 0, i32 0, i32 0, i32 0, i32 0, i32 1, i32 1, i32 0, i32 0, i32 0, i32 0, i32 0, i32 1, i32 1, i32 0, i32 0, i32 0, i32 0, i32 0, i32 1]
@e.ne.192 = private constant [77 x i32] [i32 0, i32 1, i32 1, i32 1, i32 1, i32 1, i32 0, i32 0, i32 1, i32 1, i32 1, i32 1, i32 1, i32 0, i32 0, i32 1, i32 1, i32 1, i32 1, i32 1, i32 0, i32 0, i32 1, i32 1, i32 1, i32 1, i32 1, i32 0, i32 0, i32 1, i32 1, i32 1, i32 1, i32 1, i32 0, i32 0, i32 1, i32 1, i32 1, i32 1, i32 1, i32 0, i32 0, i32 1, i32 1, i32 1, i32 1, i32 1, i32 0, i32 0, i32 1, i32 1, i32 1, i32 1, i32 1, i32 0, i32 0, i32 1, i32 1, i32 1, i32 1, i32 1, i32 0, i32 0, i32 1, i32 1, i32 1, i32 1, i32 1, i32 0, i32 0, i32 1, i32 1, i32 1, i32 1, i32 1, i32 0]
@e.ult.192 = private constant [77 x i32] [i32 0, i32 1, i32 1, i32 1, i32 1, i32 1, i32 0, i32 0, i32 1, i32 0, i32 1, i32 1, i32 1, i32 0, i32 0, i32 0, i32 0, i32 0, i32 0, i32 0, i32 0, i32 0, i32 1, i32 0, i32 1, i32 1, i32 1, i32 0, i32 0, i32 1, i32 0, i32 1, i32 0, i32 1, i32 0, i32 0, i32 1, i32 0, i32 1, i32 1, i32 1, i32 0, i32 0, i32 1, i32 0, i32 1, i32 0, i32 1, i32 0, i32 0, i32 1, i32 0, i32 1, i32 0, i32 1, i32 0, i32 0, i32 1, i32 0, i32 1, i32 0, i32 1, i32 0, i32 0, i32 1, i32 1, i32 1, i32 1, i32 1, i32 0, i32 0, i32 1, i32 0, i32 1, i32 0, i32 1, i32 0]
@e.ule.192 = private constant [77 x i32] [i32 1, i32 1, i32 1, i32 1, i32 1, i32 1, i32 1, i32 1, i32 1, i32 0, i32 1, i32 1, i32 1, i32 1, i32 1, i32 0, i32 0, i32 0, i32 0, i32 0, i32 1, i32 1, i32 1, i32 0, i32 1, i32 1, i32 1, i32 1, i32 1, i32 1, i32 0, i32 1, i32 0, i32 1, i32 1, i32 1, i32 1, i32 0, i32 1, i32 1, i32 1, i32 1, i32 1, i32 1, i32 0, i32 1, i32 0, i32 1, i32 1, i32 1, i32 1, i32 0, i32 1, i32 0, i32 1, i32 1, i32 1, i32 1, i32 0, i32 1, i32 0, i32 1, i32 1, i32 1, i32 1, i32 1, i32 1, i32 1, i32 1, i32 1, i32 1, i32 1, i32 0, i32 1, i32 0, i32 1, i32 1]
@e.ugt.192 = private constant [77 x i32] [i32 0, i32 0, i32 0, i32 0, i32 0, i32 0, i32 0, i32 0, i32 0, i32 1, i32 0, i32 0, i32 0, i32 0, i32 0, i32 1, i32 1, i32 1, i32 1, i32 1, i32 0, i32 0, i32 0, i32 1, i32 0, i32 0, i32 0, i32 0, i32 0, i32 0, i32 1, i32 0, i32 1, i32 0, i32 0, i32 0, i32 0, i32 1, i32 0, i32 0, i32 0, i32 0, i32 0, i32 0, i32 1, i32 0, i32 1, i32 0, i32 0, i32 0, i32 0, i32 1, i32 0, i32 1, i32 0, i32 0, i32 0, i32 0, i32 1, i32 0, i32 1, i32 0, i32 0, i32 0, i32 0, i32 0, i32 0, i32 0, i32 0, i32 0, i32 0, i32 0, i32 1, i32 0, i32 1, i32 0, i32 0]
@e.uge.192 = private constant [77 x i32] [i32 1, i32 0, i32 0, i32 0, i32 0, i32 0, i32 1, i32 1, i32 0, i32 1, i32 0, i32 0, i32 0, i32 1, i32 1, i32 1, i32 1, i32 1, i32 1, i32 1, i32 1, i32 1, i32 0, i32 1, i32 0, i32 0, i32 0, i32 1, i32 1, i32 0, i32 1, i32 0, i32 1, i32 0, i32 1, i32 1, i32 0, i32 1, i32 0, i32 0, i32 0, i32 1, i32 1, i32 0, i32 1, i32 0, i32 1, i32 0, i32 1, i32 1, i32 0, i32 1, i32 0, i32 1, i32 0, i32 1, i32 1, i32 0, i32 1, i32 0, i32 1, i32 0, i32 1, i32 1, i32 0, i32 0, i32 0, i32 0, i32 0, i32 1, i32 1, i32 0, i32 1, i32 0, i32 1, i32 0, i32 1]
@e.slt.192 = private constant [77 x i32] [i32 0, i32 1, i32 0, i32 1, i32 0, i32 1, i32 0, i32 0, i32 1, i32 0, i32 1, i32 0, i32 1, i32 0, i32 0, i32 1, i32 0, i32 1, i32 0, i32 1, i32 0, i32 0, i32 1, i32 0, i32 1, i32 0, i32 1, i32 0, i32 0, i32 1, i32 0, i32 1, i32 0, i32 1, i32 0, i32 0, i32 1, i32 0, i32 1, i32 0, i32 1, i32 0, i32 0, i32 1, i32 0, i32 1, i32 0, i32 1, i32 0, i32 0, i32 1, i32 0, i32 1, i32 0, i32 1, i32 0, i32 0, i32 1, i32 0, i32 1, i32 0, i32 1, i32 0, i32 0, i32 1, i32 0, i32 1, i32 0, i32 1, i32 0, i32 0, i32 1, i32 0, i32 1, i32 0, i32 1, i32 0]
@e.sle.192 = private constant [77 x i32] [i32 1, i32 1, i32 0, i32 1, i32 0, i32 1, i32 1, i32 1, i32 1, i32 0, i32 1, i32 0, i32 1, i32 1, i32 1, i32 1, i32 0, i32 1, i32 0, i32 1, i32 1, i32 1, i32 1, i32 0, i32 1, i32 0, i32 1, i32 1, i32 1, i32 1, i32 0, i32 1, i32 0, i32 1, i32 1, i32 1, i32 1, i32 0, i32 1, i32 0, i32 1, i32 1, i32 1, i32 1, i32 0, i32 1, i32 0, i32 1, i32 1, i32 1, i32 1, i32 0, i32 1, i32 0, i32 1, i32 1, i32 1, i32 1, i32 0, i32 1, i32 0, i32 1, i32 1, i32 1, i32 1, i32 0, i32 1, i32 0, i32 1, i32 1, i32 1, i32 1, i32 0, i32 1, i32 0, i32 1, i32 1]
@e.sgt.192 = private constant [77 x i32] [i32 0, i32 0, i32 1, i32 0, i32 1, i32 0, i32 0, i32 0, i32 0, i32 1, i32 0, i32 1, i32 0, i32 0, i32 0, i32 0, i32 1, i32 0, i32 1, i32 0, i32 0, i32 0, i32 0, i32 1, i32 0, i32 1, i32 0, i32 0, i32 0, i32 0, i32 1, i32 0, i32 1, i32 0, i32 0, i32 0, i32 0, i32 1, i32 0, i32 1, i32 0, i32 0, i32 0, i32 0, i32 1, i32 0, i32 1, i32 0, i32 0, i32 0, i32 0, i32 1, i32 0, i32 1, i32 0, i32 0, i32 0, i32 0, i32 1, i32 0, i32 1, i32 0, i32 0, i32 0, i32 0, i32 1, i32 0, i32 1, i32 0, i32 0, i32 0, i32 0, i32 1, i32 0, i32 1, i32 0, i32 0]
@e.sge.192 = private constant [77 x i32] [i32 1, i32 0, i32 1, i32 0, i32 1, i32 0, i32 1, i32 1, i32 0, i32 1, i32 0, i32 1, i32 0, i32 1, i32 1, i32 0, i32 1, i32 0, i32 1, i32 0, i32 1, i32 1, i32 0, i32 1, i32 0, i32 1, i32 0, i32 1, i32 1, i32 0, i32 1, i32 0, i32 1, i32 0, i32 1, i32 1, i32 0, i32 1, i32 0, i32 1, i32 0, i32 1, i32 1, i32 0, i32 1, i32 0, i32 1, i32 0, i32 1, i32 1, i32 0, i32 1, i32 0, i32 1, i32 0, i32 1, i32 1, i32 0, i32 1, i32 0, i32 1, i32 0, i32 1, i32 1, i32 0, i32 1, i32 0, i32 1, i32 0, i32 1, i32 1, i32 0, i32 1, i32 0, i32 1, i32 0, i32 1]
@n.v_eq_256 = private constant [9 x i8] c"v_eq_256\00"
declare i32 @v_eq_256(i256, i256)
@n.b_eq_256 = private constant [9 x i8] c"b_eq_256\00"
declare i32 @b_eq_256(ptr, ptr)
@n.s_eq_256 = private constant [9 x i8] c"s_eq_256\00"
declare i32 @s_eq_256(ptr, i256, i32, i32)
@n.m_eq_256 = private constant [9 x i8] c"m_eq_256\00"
declare i32 @m_eq_256(i256, i256, ptr)
@n.x_eq_256 = private constant [9 x i8] c"x_eq_256\00"
declare i32 @x_eq_256(ptr, ptr, i32)
@n.v_ne_256 = private constant [9 x i8] c"v_ne_256\00"
declare i32 @v_ne_256(i256, i256)
@n.b_ne_256 = private constant [9 x i8] c"b_ne_256\00"
declare i32 @b_ne_256(ptr, ptr)
@n.s_ne_256 = private constant [9 x i8] c"s_ne_256\00"
declare i32 @s_ne_256(ptr, i256, i32, i32)
@n.m_ne_256 = private constant [9 x i8] c"m_ne_256\00"
declare i32 @m_ne_256(i256, i256, ptr)
@n.x_ne_256 = private constant [9 x i8] c"x_ne_256\00"
declare i32 @x_ne_256(ptr, ptr, i32)
@n.v_ult_256 = private constant [10 x i8] c"v_ult_256\00"
declare i32 @v_ult_256(i256, i256)
@n.b_ult_256 = private constant [10 x i8] c"b_ult_256\00"
declare i32 @b_ult_256(ptr, ptr)
@n.s_ult_256 = private constant [10 x i8] c"s_ult_256\00"
declare i32 @s_ult_256(ptr, i256, i32, i32)
@n.m_ult_256 = private constant [10 x i8] c"m_ult_256\00"
declare i32 @m_ult_256(i256, i256, ptr)
@n.x_ult_256 = private constant [10 x i8] c"x_ult_256\00"
declare i32 @x_ult_256(ptr, ptr, i32)
@n.v_ule_256 = private constant [10 x i8] c"v_ule_256\00"
declare i32 @v_ule_256(i256, i256)
@n.b_ule_256 = private constant [10 x i8] c"b_ule_256\00"
declare i32 @b_ule_256(ptr, ptr)
@n.s_ule_256 = private constant [10 x i8] c"s_ule_256\00"
declare i32 @s_ule_256(ptr, i256, i32, i32)
@n.m_ule_256 = private constant [10 x i8] c"m_ule_256\00"
declare i32 @m_ule_256(i256, i256, ptr)
@n.x_ule_256 = private constant [10 x i8] c"x_ule_256\00"
declare i32 @x_ule_256(ptr, ptr, i32)
@n.v_ugt_256 = private constant [10 x i8] c"v_ugt_256\00"
declare i32 @v_ugt_256(i256, i256)
@n.b_ugt_256 = private constant [10 x i8] c"b_ugt_256\00"
declare i32 @b_ugt_256(ptr, ptr)
@n.s_ugt_256 = private constant [10 x i8] c"s_ugt_256\00"
declare i32 @s_ugt_256(ptr, i256, i32, i32)
@n.m_ugt_256 = private constant [10 x i8] c"m_ugt_256\00"
declare i32 @m_ugt_256(i256, i256, ptr)
@n.x_ugt_256 = private constant [10 x i8] c"x_ugt_256\00"
declare i32 @x_ugt_256(ptr, ptr, i32)
@n.v_uge_256 = private constant [10 x i8] c"v_uge_256\00"
declare i32 @v_uge_256(i256, i256)
@n.b_uge_256 = private constant [10 x i8] c"b_uge_256\00"
declare i32 @b_uge_256(ptr, ptr)
@n.s_uge_256 = private constant [10 x i8] c"s_uge_256\00"
declare i32 @s_uge_256(ptr, i256, i32, i32)
@n.m_uge_256 = private constant [10 x i8] c"m_uge_256\00"
declare i32 @m_uge_256(i256, i256, ptr)
@n.x_uge_256 = private constant [10 x i8] c"x_uge_256\00"
declare i32 @x_uge_256(ptr, ptr, i32)
@n.v_slt_256 = private constant [10 x i8] c"v_slt_256\00"
declare i32 @v_slt_256(i256, i256)
@n.b_slt_256 = private constant [10 x i8] c"b_slt_256\00"
declare i32 @b_slt_256(ptr, ptr)
@n.s_slt_256 = private constant [10 x i8] c"s_slt_256\00"
declare i32 @s_slt_256(ptr, i256, i32, i32)
@n.m_slt_256 = private constant [10 x i8] c"m_slt_256\00"
declare i32 @m_slt_256(i256, i256, ptr)
@n.x_slt_256 = private constant [10 x i8] c"x_slt_256\00"
declare i32 @x_slt_256(ptr, ptr, i32)
@n.v_sle_256 = private constant [10 x i8] c"v_sle_256\00"
declare i32 @v_sle_256(i256, i256)
@n.b_sle_256 = private constant [10 x i8] c"b_sle_256\00"
declare i32 @b_sle_256(ptr, ptr)
@n.s_sle_256 = private constant [10 x i8] c"s_sle_256\00"
declare i32 @s_sle_256(ptr, i256, i32, i32)
@n.m_sle_256 = private constant [10 x i8] c"m_sle_256\00"
declare i32 @m_sle_256(i256, i256, ptr)
@n.x_sle_256 = private constant [10 x i8] c"x_sle_256\00"
declare i32 @x_sle_256(ptr, ptr, i32)
@n.v_sgt_256 = private constant [10 x i8] c"v_sgt_256\00"
declare i32 @v_sgt_256(i256, i256)
@n.b_sgt_256 = private constant [10 x i8] c"b_sgt_256\00"
declare i32 @b_sgt_256(ptr, ptr)
@n.s_sgt_256 = private constant [10 x i8] c"s_sgt_256\00"
declare i32 @s_sgt_256(ptr, i256, i32, i32)
@n.m_sgt_256 = private constant [10 x i8] c"m_sgt_256\00"
declare i32 @m_sgt_256(i256, i256, ptr)
@n.x_sgt_256 = private constant [10 x i8] c"x_sgt_256\00"
declare i32 @x_sgt_256(ptr, ptr, i32)
@n.v_sge_256 = private constant [10 x i8] c"v_sge_256\00"
declare i32 @v_sge_256(i256, i256)
@n.b_sge_256 = private constant [10 x i8] c"b_sge_256\00"
declare i32 @b_sge_256(ptr, ptr)
@n.s_sge_256 = private constant [10 x i8] c"s_sge_256\00"
declare i32 @s_sge_256(ptr, i256, i32, i32)
@n.m_sge_256 = private constant [10 x i8] c"m_sge_256\00"
declare i32 @m_sge_256(i256, i256, ptr)
@n.x_sge_256 = private constant [10 x i8] c"x_sge_256\00"
declare i32 @x_sge_256(ptr, ptr, i32)
@e.eq.256 = private constant [77 x i32] [i32 1, i32 0, i32 0, i32 0, i32 0, i32 0, i32 0, i32 1, i32 0, i32 0, i32 0, i32 0, i32 0, i32 0, i32 1, i32 0, i32 0, i32 0, i32 0, i32 0, i32 0, i32 1, i32 0, i32 0, i32 0, i32 0, i32 0, i32 0, i32 1, i32 0, i32 0, i32 0, i32 0, i32 0, i32 0, i32 1, i32 0, i32 0, i32 0, i32 0, i32 0, i32 0, i32 1, i32 0, i32 0, i32 0, i32 0, i32 0, i32 0, i32 1, i32 0, i32 0, i32 0, i32 0, i32 0, i32 0, i32 1, i32 0, i32 0, i32 0, i32 0, i32 0, i32 0, i32 1, i32 0, i32 0, i32 0, i32 0, i32 0, i32 0, i32 1, i32 0, i32 0, i32 0, i32 0, i32 0, i32 0]
@e.ne.256 = private constant [77 x i32] [i32 0, i32 1, i32 1, i32 1, i32 1, i32 1, i32 1, i32 0, i32 1, i32 1, i32 1, i32 1, i32 1, i32 1, i32 0, i32 1, i32 1, i32 1, i32 1, i32 1, i32 1, i32 0, i32 1, i32 1, i32 1, i32 1, i32 1, i32 1, i32 0, i32 1, i32 1, i32 1, i32 1, i32 1, i32 1, i32 0, i32 1, i32 1, i32 1, i32 1, i32 1, i32 1, i32 0, i32 1, i32 1, i32 1, i32 1, i32 1, i32 1, i32 0, i32 1, i32 1, i32 1, i32 1, i32 1, i32 1, i32 0, i32 1, i32 1, i32 1, i32 1, i32 1, i32 1, i32 0, i32 1, i32 1, i32 1, i32 1, i32 1, i32 1, i32 0, i32 1, i32 1, i32 1, i32 1, i32 1, i32 1]
@e.ult.256 = private constant [77 x i32] [i32 0, i32 1, i32 1, i32 1, i32 1, i32 1, i32 1, i32 0, i32 1, i32 0, i32 1, i32 1, i32 1, i32 1, i32 0, i32 0, i32 0, i32 0, i32 0, i32 0, i32 0, i32 0, i32 1, i32 0, i32 1, i32 1, i32 1, i32 1, i32 0, i32 1, i32 0, i32 1, i32 0, i32 1, i32 1, i32 0, i32 1, i32 0, i32 1, i32 1, i32 1, i32 1, i32 0, i32 1, i32 0, i32 1, i32 0, i32 1, i32 1, i32 0, i32 1, i32 0, i32 1, i32 0, i32 1, i32 1, i32 0, i32 1, i32 0, i32 1, i32 0, i32 1, i32 1, i32 0, i32 1, i32 0, i32 1, i32 0, i32 1, i32 0, i32 0, i32 1, i32 0, i32 1, i32 0, i32 1, i32 1]
@e.ule.256 = private constant [77 x i32] [i32 1, i32 1, i32 1, i32 1, i32 1, i32 1, i32 1, i32 1, i32 1, i32 0, i32 1, i32 1, i32 1, i32 1, i32 1, i32 0, i32 0, i32 0, i32 0, i32 0, i32 0, i32 1, i32 1, i32 0, i32 1, i32 1, i32 1, i32 1, i32 1, i32 1, i32 0, i32 1, i32 0, i32 1, i32 1, i32 1, i32 1, i32 0, i32 1, i32 1, i32 1, i32 1, i32 1, i32 1, i32 0, i32 1, i32 0, i32 1, i32 1, i32 1, i32 1, i32 0, i32 1, i32 0, i32 1, i32 1, i32 1, i32 1, i32 0, i32 1, i32 0, i32 1, i32 1, i32 1, i32 1, i32 0, i32 1, i32 0, i32 1, i32 0, i32 1, i32 1, i32 0, i32 1, i32 0, i32 1, i32 1]
@e.ugt.256 = private constant [77 x i32] [i32 0, i32 0, i32 0, i32 0, i32 0, i32 0, i32 0, i32 0, i32 0, i32 1, i32 0, i32 0, i32 0, i32 0, i32 0, i32 1, i32 1, i32 1, i32 1, i32 1, i32 1, i32 0, i32 0, i32 1, i32 0, i32 0, i32 0, i32 0, i32 0, i32 0, i32 1, i32 0, i32 1, i32 0, i32 0, i32 0, i32 0, i32 1, i32 0, i32 0, i32 0, i32 0, i32 0, i32 0, i32 1, i32 0, i32 1, i32 0, i32 0, i32 0, i32 0, i32 1, i32 0, i32 1, i32 0, i32 0, i32 0, i32 0, i32 1, i32 0, i32 1, i32 0, i32 0, i32 0, i32 0, i32 1, i32 0, i32 1, i32 0, i32 1, i32 0, i32 0, i32 1, i32 0, i32 1, i32 0, i32 0]
@e.uge.256 = private constant [77 x i32] [i32 1, i32 0, i32 0, i32 0, i32 0, i32 0, i32 0, i32 1, i32 0, i32 1, i32 0, i32 0, i32 0, i32 0, i32 1, i32 1, i32 1, i32 1, i32 1, i32 1, i32 1, i32 1, i32 0, i32 1, i32 0, i32 0, i32 0, i32 0, i32 1, i32 0, i32 1, i32 0, i32 1, i32 0, i32 0, i32 1, i32 0, i32 1, i32 0, i32 0, i32 0, i32 0, i32 1, i32 0, i32 1, i32 0, i32 1, i32 0, i32 0, i32 1, i32 0, i32 1, i32 0, i32 1, i32 0, i32 0, i32 1, i32 0, i32 1, i32 0, i32 1, i32 0, i32 0, i32 1, i32 0, i32 1, i32 0, i32 1, i32 0, i32 1, i32 1, i32 0, i32 1, i32 0, i32 1, i32 0, i32 0]
@e.slt.256 = private constant [77 x i32] [i32 0, i32 1, i32 0, i32 1, i32 0, i32 1, i32 0, i32 0, i32 1, i32 0, i32 1, i32 0, i32 1, i32 0, i32 0, i32 1, i32 0, i32 1, i32 0, i32 1, i32 1, i32 0, i32 1, i32 0, i32 1, i32 0, i32 1, i32 0, i32 0, i32 1, i32 0, i32 1, i32 0, i32 1, i32 0, i32 0, i32 1, i32 0, i32 1, i32 0, i32 1, i32 0, i32 0, i32 1, i32 0, i32 1, i32 0, i32 1, i32 0, i32 0, i32 1, i32 0, i32 1, i32 0, i32 1, i32 0, i32 0, i32 1, i32 0, i32 1, i32 0, i32 1, i32 0, i32 0, i32 1, i32 1, i32 1, i32 1, i32 1, i32 1, i32 0, i32 1, i32 0, i32 1, i32 0, i32 1, i32 0]
@e.sle.256 = private constant [77 x i32] [i32 1, i32 1, i32 0, i32 1, i32 0, i32 1, i32 0, i32 1, i32 1, i32 0, i32 1, i32 0, i32 1, i32 0, i32 1, i32 1, i32 0, i32 1, i32 0, i32 1, i32 1, i32 1, i32 1, i32 0, i32 1, i32 0, i32 1, i32 0, i32 1, i32 1, i32 0, i32 1, i32 0, i32 1, i32 0, i32 1, i32 1, i32 0, i32 1, i32 0, i32 1, i32 0, i32 1, i32 1, i32 0, i32 1, i32 0, i32 1, i32 0, i32 1, i32 1, i32 0, i32 1, i32 0, i32 1, i32 0, i32 1, i32 1, i32 0, i32 1, i32 0, i32 1, i32 0, i32 1, i32 1, i32 1, i32 1, i32 1, i32 1, i32 1, i32 1, i32 1, i32 0, i32 1, i32 0, i32 1, i32 0]
@e.sgt.256 = private constant [77 x i32] [i32 0, i32 0, i32 1, i32 0, i32 1, i32 0, i32 1, i32 0, i32 0, i32 1, i32 0, i32 1, i32 0, i32 1, i32 0, i32 0, i32 1, i32 0, i32 1, i32 0, i32 0, i32 0, i32 0, i32 1, i32 0, i32 1, i32 0, i32 1, i32 0, i32 0, i32 1, i32 0, i32 1, i32 0, i32 1, i32 0, i32 0, i32 1, i32 0, i32 1, i32 0, i32 1, i32 0, i32 0, i32 1, i32 0, i32 1, i32 0, i32 1, i32 0, i32 0, i32 1, i32 0, i32 1, i32 0, i32 1, i32 0, i32 0, i32 1, i32 0, i32 1, i32 0, i32 1, i32 0, i32 0, i32 0, i32 0, i32 0, i32 0, i32 0, i32 0, i32 0, i32 1, i32 0, i32 1, i32 0, i32 1]
@e.sge.256 = private constant [77 x i32] [i32 1, i32 0, i32 1, i32 0, i32 1, i32 0, i32 1, i32 1, i32 0, i32 1, i32 0, i32 1, i32 0, i32 1, i32 1, i32 0, i32 1, i32 0, i32 1, i32 0, i32 0, i32 1, i32 0, i32 1, i32 0, i32 1, i32 0, i32 1, i32 1, i32 0, i32 1, i32 0, i32 1, i32 0, i32 1, i32 1, i32 0, i32 1, i32 0, i32 1, i32 0, i32 1, i32 1, i32 0, i32 1, i32 0, i32 1, i32 0, i32 1, i32 1, i32 0, i32 1, i32 0, i32 1, i32 0, i32 1, i32 1, i32 0, i32 1, i32 0, i32 1, i32 0, i32 1, i32 1, i32 0, i32 0, i32 0, i32 0, i32 0, i32 0, i32 1, i32 0, i32 1, i32 0, i32 1, i32 0, i32 1]

define internal void @check(i1 %ok, ptr %name) {
entry:
  br i1 %ok, label %done, label %failed

failed:
  %puts = call i32 @puts(ptr %name)
  %count = load i32, ptr @failures
  %more = add i32 %count, 1
  store i32 %more, ptr @failures
  br label %done

done:
  ret void
}

; Pair %k at 65 bits.
define internal void @width65(i32 %k) {
entry:
  %pa.A = getelementptr [77 x i256], ptr @A, i32 0, i32 %k
  %pb.B = getelementptr [77 x i256], ptr @B, i32 0, i32 %k
  %A = load i256, ptr %pa.A
  %B = load i256, ptr %pb.B
  %a = trunc i256 %A to i65
  %b = trunc i256 %B to i65
  %pa = alloca i65
  %pb = alloca i65
  store i65 %a, ptr %pa
  store i65 %b, ptr %pb
  %pe.eq = getelementptr [77 x i32], ptr @e.eq.65, i32 0, i32 %k
  %e.eq = load i32, ptr %pe.eq
  %v.eq = call i32 @v_eq_65(i65 %a, i65 %b)
  %okv.eq = icmp eq i32 %v.eq, %e.eq
  call void @check(i1 %okv.eq, ptr @n.v_eq_65)
  %b.eq = call i32 @b_eq_65(ptr %pa, ptr %pb)
  %bt.eq = icmp eq i32 %e.eq, 1
  %wb.eq = select i1 %bt.eq, i32 7, i32 11
  %okb.eq = icmp eq i32 %b.eq, %wb.eq
  call void @check(i1 %okb.eq, ptr @n.b_eq_65)
  %s.eq = call i32 @s_eq_65(ptr %pa, i65 %b, i32 3, i32 5)
  %ws.eq = select i1 %bt.eq, i32 3, i32 5
  %oks.eq = icmp eq i32 %s.eq, %ws.eq
  call void @check(i1 %oks.eq, ptr @n.s_eq_65)
  %po.eq = alloca i65
  %m.eq = call i32 @m_eq_65(i65 %a, i65 %b, ptr %po.eq)
  %zm.eq = add i32 %e.eq, %wb.eq
  %okm.eq = icmp eq i32 %m.eq, %zm.eq
  %o.eq = load i65, ptr %po.eq
  %wo.eq = select i1 %bt.eq, i65 %a, i65 %b
  %oko.eq = icmp eq i65 %o.eq, %wo.eq
  %okmo.eq = and i1 %okm.eq, %oko.eq
  call void @check(i1 %okmo.eq, ptr @n.m_eq_65)
  %x0.eq = call i32 @x_eq_65(ptr %pa, ptr %pb, i32 0)
  %x1.eq = call i32 @x_eq_65(ptr %pa, ptr %pb, i32 1)
  %ok0.eq = icmp eq i32 %x0.eq, 1000
  %wx.eq = select i1 %bt.eq, i32 101, i32 0
  %ok1.eq = icmp eq i32 %x1.eq, %wx.eq
  %okx.eq = and i1 %ok0.eq, %ok1.eq
  call void @check(i1 %okx.eq, ptr @n.x_eq_65)
  %pe.ne = getelementptr [77 x i32], ptr @e.ne.65, i32 0, i32 %k
  %e.ne = load i32, ptr %pe.ne
  %v.ne = call i32 @v_ne_65(i65 %a, i65 %b)
  %okv.ne = icmp eq i32 %v.ne, %e.ne
  call void @check(i1 %okv.ne, ptr @n.v_ne_65)
  %b.ne = call i32 @b_ne_65(ptr %pa, ptr %pb)
  %bt.ne = icmp eq i32 %e.ne, 1
  %wb.ne = select i1 %bt.ne, i32 7, i32 11
  %okb.ne = icmp eq i32 %b.ne, %wb.ne
  call void @check(i1 %okb.ne, ptr @n.b_ne_65)
  %s.ne = call i32 @s_ne_65(ptr %pa, i65 %b, i32 3, i32 5)
  %ws.ne = select i1 %bt.ne, i32 3, i32 5
  %oks.ne = icmp eq i32 %s.ne, %ws.ne
  call void @check(i1 %oks.ne, ptr @n.s_ne_65)
  %po.ne = alloca i65
  %m.ne = call i32 @m_ne_65(i65 %a, i65 %b, ptr %po.ne)
  %zm.ne = add i32 %e.ne, %wb.ne
  %okm.ne = icmp eq i32 %m.ne, %zm.ne
  %o.ne = load i65, ptr %po.ne
  %wo.ne = select i1 %bt.ne, i65 %a, i65 %b
  %oko.ne = icmp eq i65 %o.ne, %wo.ne
  %okmo.ne = and i1 %okm.ne, %oko.ne
  call void @check(i1 %okmo.ne, ptr @n.m_ne_65)
  %x0.ne = call i32 @x_ne_65(ptr %pa, ptr %pb, i32 0)
  %x1.ne = call i32 @x_ne_65(ptr %pa, ptr %pb, i32 1)
  %ok0.ne = icmp eq i32 %x0.ne, 1000
  %wx.ne = select i1 %bt.ne, i32 101, i32 0
  %ok1.ne = icmp eq i32 %x1.ne, %wx.ne
  %okx.ne = and i1 %ok0.ne, %ok1.ne
  call void @check(i1 %okx.ne, ptr @n.x_ne_65)
  %pe.ult = getelementptr [77 x i32], ptr @e.ult.65, i32 0, i32 %k
  %e.ult = load i32, ptr %pe.ult
  %v.ult = call i32 @v_ult_65(i65 %a, i65 %b)
  %okv.ult = icmp eq i32 %v.ult, %e.ult
  call void @check(i1 %okv.ult, ptr @n.v_ult_65)
  %b.ult = call i32 @b_ult_65(ptr %pa, ptr %pb)
  %bt.ult = icmp eq i32 %e.ult, 1
  %wb.ult = select i1 %bt.ult, i32 7, i32 11
  %okb.ult = icmp eq i32 %b.ult, %wb.ult
  call void @check(i1 %okb.ult, ptr @n.b_ult_65)
  %s.ult = call i32 @s_ult_65(ptr %pa, i65 %b, i32 3, i32 5)
  %ws.ult = select i1 %bt.ult, i32 3, i32 5
  %oks.ult = icmp eq i32 %s.ult, %ws.ult
  call void @check(i1 %oks.ult, ptr @n.s_ult_65)
  %po.ult = alloca i65
  %m.ult = call i32 @m_ult_65(i65 %a, i65 %b, ptr %po.ult)
  %zm.ult = add i32 %e.ult, %wb.ult
  %okm.ult = icmp eq i32 %m.ult, %zm.ult
  %o.ult = load i65, ptr %po.ult
  %wo.ult = select i1 %bt.ult, i65 %a, i65 %b
  %oko.ult = icmp eq i65 %o.ult, %wo.ult
  %okmo.ult = and i1 %okm.ult, %oko.ult
  call void @check(i1 %okmo.ult, ptr @n.m_ult_65)
  %x0.ult = call i32 @x_ult_65(ptr %pa, ptr %pb, i32 0)
  %x1.ult = call i32 @x_ult_65(ptr %pa, ptr %pb, i32 1)
  %ok0.ult = icmp eq i32 %x0.ult, 1000
  %wx.ult = select i1 %bt.ult, i32 101, i32 0
  %ok1.ult = icmp eq i32 %x1.ult, %wx.ult
  %okx.ult = and i1 %ok0.ult, %ok1.ult
  call void @check(i1 %okx.ult, ptr @n.x_ult_65)
  %pe.ule = getelementptr [77 x i32], ptr @e.ule.65, i32 0, i32 %k
  %e.ule = load i32, ptr %pe.ule
  %v.ule = call i32 @v_ule_65(i65 %a, i65 %b)
  %okv.ule = icmp eq i32 %v.ule, %e.ule
  call void @check(i1 %okv.ule, ptr @n.v_ule_65)
  %b.ule = call i32 @b_ule_65(ptr %pa, ptr %pb)
  %bt.ule = icmp eq i32 %e.ule, 1
  %wb.ule = select i1 %bt.ule, i32 7, i32 11
  %okb.ule = icmp eq i32 %b.ule, %wb.ule
  call void @check(i1 %okb.ule, ptr @n.b_ule_65)
  %s.ule = call i32 @s_ule_65(ptr %pa, i65 %b, i32 3, i32 5)
  %ws.ule = select i1 %bt.ule, i32 3, i32 5
  %oks.ule = icmp eq i32 %s.ule, %ws.ule
  call void @check(i1 %oks.ule, ptr @n.s_ule_65)
  %po.ule = alloca i65
  %m.ule = call i32 @m_ule_65(i65 %a, i65 %b, ptr %po.ule)
  %zm.ule = add i32 %e.ule, %wb.ule
  %okm.ule = icmp eq i32 %m.ule, %zm.ule
  %o.ule = load i65, ptr %po.ule
  %wo.ule = select i1 %bt.ule, i65 %a, i65 %b
  %oko.ule = icmp eq i65 %o.ule, %wo.ule
  %okmo.ule = and i1 %okm.ule, %oko.ule
  call void @check(i1 %okmo.ule, ptr @n.m_ule_65)
  %x0.ule = call i32 @x_ule_65(ptr %pa, ptr %pb, i32 0)
  %x1.ule = call i32 @x_ule_65(ptr %pa, ptr %pb, i32 1)
  %ok0.ule = icmp eq i32 %x0.ule, 1000
  %wx.ule = select i1 %bt.ule, i32 101, i32 0
  %ok1.ule = icmp eq i32 %x1.ule, %wx.ule
  %okx.ule = and i1 %ok0.ule, %ok1.ule
  call void @check(i1 %okx.ule, ptr @n.x_ule_65)
  %pe.ugt = getelementptr [77 x i32], ptr @e.ugt.65, i32 0, i32 %k
  %e.ugt = load i32, ptr %pe.ugt
  %v.ugt = call i32 @v_ugt_65(i65 %a, i65 %b)
  %okv.ugt = icmp eq i32 %v.ugt, %e.ugt
  call void @check(i1 %okv.ugt, ptr @n.v_ugt_65)
  %b.ugt = call i32 @b_ugt_65(ptr %pa, ptr %pb)
  %bt.ugt = icmp eq i32 %e.ugt, 1
  %wb.ugt = select i1 %bt.ugt, i32 7, i32 11
  %okb.ugt = icmp eq i32 %b.ugt, %wb.ugt
  call void @check(i1 %okb.ugt, ptr @n.b_ugt_65)
  %s.ugt = call i32 @s_ugt_65(ptr %pa, i65 %b, i32 3, i32 5)
  %ws.ugt = select i1 %bt.ugt, i32 3, i32 5
  %oks.ugt = icmp eq i32 %s.ugt, %ws.ugt
  call void @check(i1 %oks.ugt, ptr @n.s_ugt_65)
  %po.ugt = alloca i65
  %m.ugt = call i32 @m_ugt_65(i65 %a, i65 %b, ptr %po.ugt)
  %zm.ugt = add i32 %e.ugt, %wb.ugt
  %okm.ugt = icmp eq i32 %m.ugt, %zm.ugt
  %o.ugt = load i65, ptr %po.ugt
  %wo.ugt = select i1 %bt.ugt, i65 %a, i65 %b
  %oko.ugt = icmp eq i65 %o.ugt, %wo.ugt
  %okmo.ugt = and i1 %okm.ugt, %oko.ugt
  call void @check(i1 %okmo.ugt, ptr @n.m_ugt_65)
  %x0.ugt = call i32 @x_ugt_65(ptr %pa, ptr %pb, i32 0)
  %x1.ugt = call i32 @x_ugt_65(ptr %pa, ptr %pb, i32 1)
  %ok0.ugt = icmp eq i32 %x0.ugt, 1000
  %wx.ugt = select i1 %bt.ugt, i32 101, i32 0
  %ok1.ugt = icmp eq i32 %x1.ugt, %wx.ugt
  %okx.ugt = and i1 %ok0.ugt, %ok1.ugt
  call void @check(i1 %okx.ugt, ptr @n.x_ugt_65)
  %pe.uge = getelementptr [77 x i32], ptr @e.uge.65, i32 0, i32 %k
  %e.uge = load i32, ptr %pe.uge
  %v.uge = call i32 @v_uge_65(i65 %a, i65 %b)
  %okv.uge = icmp eq i32 %v.uge, %e.uge
  call void @check(i1 %okv.uge, ptr @n.v_uge_65)
  %b.uge = call i32 @b_uge_65(ptr %pa, ptr %pb)
  %bt.uge = icmp eq i32 %e.uge, 1
  %wb.uge = select i1 %bt.uge, i32 7, i32 11
  %okb.uge = icmp eq i32 %b.uge, %wb.uge
  call void @check(i1 %okb.uge, ptr @n.b_uge_65)
  %s.uge = call i32 @s_uge_65(ptr %pa, i65 %b, i32 3, i32 5)
  %ws.uge = select i1 %bt.uge, i32 3, i32 5
  %oks.uge = icmp eq i32 %s.uge, %ws.uge
  call void @check(i1 %oks.uge, ptr @n.s_uge_65)
  %po.uge = alloca i65
  %m.uge = call i32 @m_uge_65(i65 %a, i65 %b, ptr %po.uge)
  %zm.uge = add i32 %e.uge, %wb.uge
  %okm.uge = icmp eq i32 %m.uge, %zm.uge
  %o.uge = load i65, ptr %po.uge
  %wo.uge = select i1 %bt.uge, i65 %a, i65 %b
  %oko.uge = icmp eq i65 %o.uge, %wo.uge
  %okmo.uge = and i1 %okm.uge, %oko.uge
  call void @check(i1 %okmo.uge, ptr @n.m_uge_65)
  %x0.uge = call i32 @x_uge_65(ptr %pa, ptr %pb, i32 0)
  %x1.uge = call i32 @x_uge_65(ptr %pa, ptr %pb, i32 1)
  %ok0.uge = icmp eq i32 %x0.uge, 1000
  %wx.uge = select i1 %bt.uge, i32 101, i32 0
  %ok1.uge = icmp eq i32 %x1.uge, %wx.uge
  %okx.uge = and i1 %ok0.uge, %ok1.uge
  call void @check(i1 %okx.uge, ptr @n.x_uge_65)
  %pe.slt = getelementptr [77 x i32], ptr @e.slt.65, i32 0, i32 %k
  %e.slt = load i32, ptr %pe.slt
  %v.slt = call i32 @v_slt_65(i65 %a, i65 %b)
  %okv.slt = icmp eq i32 %v.slt, %e.slt
  call void @check(i1 %okv.slt, ptr @n.v_slt_65)
  %b.slt = call i32 @b_slt_65(ptr %pa, ptr %pb)
  %bt.slt = icmp eq i32 %e.slt, 1
  %wb.slt = select i1 %bt.slt, i32 7, i32 11
  %okb.slt = icmp eq i32 %b.slt, %wb.slt
  call void @check(i1 %okb.slt, ptr @n.b_slt_65)
  %s.slt = call i32 @s_slt_65(ptr %pa, i65 %b, i32 3, i32 5)
  %ws.slt = select i1 %bt.slt, i32 3, i32 5
  %oks.slt = icmp eq i32 %s.slt, %ws.slt
  call void @check(i1 %oks.slt, ptr @n.s_slt_65)
  %po.slt = alloca i65
  %m.slt = call i32 @m_slt_65(i65 %a, i65 %b, ptr %po.slt)
  %zm.slt = add i32 %e.slt, %wb.slt
  %okm.slt = icmp eq i32 %m.slt, %zm.slt
  %o.slt = load i65, ptr %po.slt
  %wo.slt = select i1 %bt.slt, i65 %a, i65 %b
  %oko.slt = icmp eq i65 %o.slt, %wo.slt
  %okmo.slt = and i1 %okm.slt, %oko.slt
  call void @check(i1 %okmo.slt, ptr @n.m_slt_65)
  %x0.slt = call i32 @x_slt_65(ptr %pa, ptr %pb, i32 0)
  %x1.slt = call i32 @x_slt_65(ptr %pa, ptr %pb, i32 1)
  %ok0.slt = icmp eq i32 %x0.slt, 1000
  %wx.slt = select i1 %bt.slt, i32 101, i32 0
  %ok1.slt = icmp eq i32 %x1.slt, %wx.slt
  %okx.slt = and i1 %ok0.slt, %ok1.slt
  call void @check(i1 %okx.slt, ptr @n.x_slt_65)
  %pe.sle = getelementptr [77 x i32], ptr @e.sle.65, i32 0, i32 %k
  %e.sle = load i32, ptr %pe.sle
  %v.sle = call i32 @v_sle_65(i65 %a, i65 %b)
  %okv.sle = icmp eq i32 %v.sle, %e.sle
  call void @check(i1 %okv.sle, ptr @n.v_sle_65)
  %b.sle = call i32 @b_sle_65(ptr %pa, ptr %pb)
  %bt.sle = icmp eq i32 %e.sle, 1
  %wb.sle = select i1 %bt.sle, i32 7, i32 11
  %okb.sle = icmp eq i32 %b.sle, %wb.sle
  call void @check(i1 %okb.sle, ptr @n.b_sle_65)
  %s.sle = call i32 @s_sle_65(ptr %pa, i65 %b, i32 3, i32 5)
  %ws.sle = select i1 %bt.sle, i32 3, i32 5
  %oks.sle = icmp eq i32 %s.sle, %ws.sle
  call void @check(i1 %oks.sle, ptr @n.s_sle_65)
  %po.sle = alloca i65
  %m.sle = call i32 @m_sle_65(i65 %a, i65 %b, ptr %po.sle)
  %zm.sle = add i32 %e.sle, %wb.sle
  %okm.sle = icmp eq i32 %m.sle, %zm.sle
  %o.sle = load i65, ptr %po.sle
  %wo.sle = select i1 %bt.sle, i65 %a, i65 %b
  %oko.sle = icmp eq i65 %o.sle, %wo.sle
  %okmo.sle = and i1 %okm.sle, %oko.sle
  call void @check(i1 %okmo.sle, ptr @n.m_sle_65)
  %x0.sle = call i32 @x_sle_65(ptr %pa, ptr %pb, i32 0)
  %x1.sle = call i32 @x_sle_65(ptr %pa, ptr %pb, i32 1)
  %ok0.sle = icmp eq i32 %x0.sle, 1000
  %wx.sle = select i1 %bt.sle, i32 101, i32 0
  %ok1.sle = icmp eq i32 %x1.sle, %wx.sle
  %okx.sle = and i1 %ok0.sle, %ok1.sle
  call void @check(i1 %okx.sle, ptr @n.x_sle_65)
  %pe.sgt = getelementptr [77 x i32], ptr @e.sgt.65, i32 0, i32 %k
  %e.sgt = load i32, ptr %pe.sgt
  %v.sgt = call i32 @v_sgt_65(i65 %a, i65 %b)
  %okv.sgt = icmp eq i32 %v.sgt, %e.sgt
  call void @check(i1 %okv.sgt, ptr @n.v_sgt_65)
  %b.sgt = call i32 @b_sgt_65(ptr %pa, ptr %pb)
  %bt.sgt = icmp eq i32 %e.sgt, 1
  %wb.sgt = select i1 %bt.sgt, i32 7, i32 11
  %okb.sgt = icmp eq i32 %b.sgt, %wb.sgt
  call void @check(i1 %okb.sgt, ptr @n.b_sgt_65)
  %s.sgt = call i32 @s_sgt_65(ptr %pa, i65 %b, i32 3, i32 5)
  %ws.sgt = select i1 %bt.sgt, i32 3, i32 5
  %oks.sgt = icmp eq i32 %s.sgt, %ws.sgt
  call void @check(i1 %oks.sgt, ptr @n.s_sgt_65)
  %po.sgt = alloca i65
  %m.sgt = call i32 @m_sgt_65(i65 %a, i65 %b, ptr %po.sgt)
  %zm.sgt = add i32 %e.sgt, %wb.sgt
  %okm.sgt = icmp eq i32 %m.sgt, %zm.sgt
  %o.sgt = load i65, ptr %po.sgt
  %wo.sgt = select i1 %bt.sgt, i65 %a, i65 %b
  %oko.sgt = icmp eq i65 %o.sgt, %wo.sgt
  %okmo.sgt = and i1 %okm.sgt, %oko.sgt
  call void @check(i1 %okmo.sgt, ptr @n.m_sgt_65)
  %x0.sgt = call i32 @x_sgt_65(ptr %pa, ptr %pb, i32 0)
  %x1.sgt = call i32 @x_sgt_65(ptr %pa, ptr %pb, i32 1)
  %ok0.sgt = icmp eq i32 %x0.sgt, 1000
  %wx.sgt = select i1 %bt.sgt, i32 101, i32 0
  %ok1.sgt = icmp eq i32 %x1.sgt, %wx.sgt
  %okx.sgt = and i1 %ok0.sgt, %ok1.sgt
  call void @check(i1 %okx.sgt, ptr @n.x_sgt_65)
  %pe.sge = getelementptr [77 x i32], ptr @e.sge.65, i32 0, i32 %k
  %e.sge = load i32, ptr %pe.sge
  %v.sge = call i32 @v_sge_65(i65 %a, i65 %b)
  %okv.sge = icmp eq i32 %v.sge, %e.sge
  call void @check(i1 %okv.sge, ptr @n.v_sge_65)
  %b.sge = call i32 @b_sge_65(ptr %pa, ptr %pb)
  %bt.sge = icmp eq i32 %e.sge, 1
  %wb.sge = select i1 %bt.sge, i32 7, i32 11
  %okb.sge = icmp eq i32 %b.sge, %wb.sge
  call void @check(i1 %okb.sge, ptr @n.b_sge_65)
  %s.sge = call i32 @s_sge_65(ptr %pa, i65 %b, i32 3, i32 5)
  %ws.sge = select i1 %bt.sge, i32 3, i32 5
  %oks.sge = icmp eq i32 %s.sge, %ws.sge
  call void @check(i1 %oks.sge, ptr @n.s_sge_65)
  %po.sge = alloca i65
  %m.sge = call i32 @m_sge_65(i65 %a, i65 %b, ptr %po.sge)
  %zm.sge = add i32 %e.sge, %wb.sge
  %okm.sge = icmp eq i32 %m.sge, %zm.sge
  %o.sge = load i65, ptr %po.sge
  %wo.sge = select i1 %bt.sge, i65 %a, i65 %b
  %oko.sge = icmp eq i65 %o.sge, %wo.sge
  %okmo.sge = and i1 %okm.sge, %oko.sge
  call void @check(i1 %okmo.sge, ptr @n.m_sge_65)
  %x0.sge = call i32 @x_sge_65(ptr %pa, ptr %pb, i32 0)
  %x1.sge = call i32 @x_sge_65(ptr %pa, ptr %pb, i32 1)
  %ok0.sge = icmp eq i32 %x0.sge, 1000
  %wx.sge = select i1 %bt.sge, i32 101, i32 0
  %ok1.sge = icmp eq i32 %x1.sge, %wx.sge
  %okx.sge = and i1 %ok0.sge, %ok1.sge
  call void @check(i1 %okx.sge, ptr @n.x_sge_65)
  ret void
}

; Pair %k at 127 bits.
define internal void @width127(i32 %k) {
entry:
  %pa.A = getelementptr [77 x i256], ptr @A, i32 0, i32 %k
  %pb.B = getelementptr [77 x i256], ptr @B, i32 0, i32 %k
  %A = load i256, ptr %pa.A
  %B = load i256, ptr %pb.B
  %a = trunc i256 %A to i127
  %b = trunc i256 %B to i127
  %pa = alloca i127
  %pb = alloca i127
  store i127 %a, ptr %pa
  store i127 %b, ptr %pb
  %pe.eq = getelementptr [77 x i32], ptr @e.eq.127, i32 0, i32 %k
  %e.eq = load i32, ptr %pe.eq
  %v.eq = call i32 @v_eq_127(i127 %a, i127 %b)
  %okv.eq = icmp eq i32 %v.eq, %e.eq
  call void @check(i1 %okv.eq, ptr @n.v_eq_127)
  %b.eq = call i32 @b_eq_127(ptr %pa, ptr %pb)
  %bt.eq = icmp eq i32 %e.eq, 1
  %wb.eq = select i1 %bt.eq, i32 7, i32 11
  %okb.eq = icmp eq i32 %b.eq, %wb.eq
  call void @check(i1 %okb.eq, ptr @n.b_eq_127)
  %s.eq = call i32 @s_eq_127(ptr %pa, i127 %b, i32 3, i32 5)
  %ws.eq = select i1 %bt.eq, i32 3, i32 5
  %oks.eq = icmp eq i32 %s.eq, %ws.eq
  call void @check(i1 %oks.eq, ptr @n.s_eq_127)
  %po.eq = alloca i127
  %m.eq = call i32 @m_eq_127(i127 %a, i127 %b, ptr %po.eq)
  %zm.eq = add i32 %e.eq, %wb.eq
  %okm.eq = icmp eq i32 %m.eq, %zm.eq
  %o.eq = load i127, ptr %po.eq
  %wo.eq = select i1 %bt.eq, i127 %a, i127 %b
  %oko.eq = icmp eq i127 %o.eq, %wo.eq
  %okmo.eq = and i1 %okm.eq, %oko.eq
  call void @check(i1 %okmo.eq, ptr @n.m_eq_127)
  %x0.eq = call i32 @x_eq_127(ptr %pa, ptr %pb, i32 0)
  %x1.eq = call i32 @x_eq_127(ptr %pa, ptr %pb, i32 1)
  %ok0.eq = icmp eq i32 %x0.eq, 1000
  %wx.eq = select i1 %bt.eq, i32 101, i32 0
  %ok1.eq = icmp eq i32 %x1.eq, %wx.eq
  %okx.eq = and i1 %ok0.eq, %ok1.eq
  call void @check(i1 %okx.eq, ptr @n.x_eq_127)
  %pe.ne = getelementptr [77 x i32], ptr @e.ne.127, i32 0, i32 %k
  %e.ne = load i32, ptr %pe.ne
  %v.ne = call i32 @v_ne_127(i127 %a, i127 %b)
  %okv.ne = icmp eq i32 %v.ne, %e.ne
  call void @check(i1 %okv.ne, ptr @n.v_ne_127)
  %b.ne = call i32 @b_ne_127(ptr %pa, ptr %pb)
  %bt.ne = icmp eq i32 %e.ne, 1
  %wb.ne = select i1 %bt.ne, i32 7, i32 11
  %okb.ne = icmp eq i32 %b.ne, %wb.ne
  call void @check(i1 %okb.ne, ptr @n.b_ne_127)
  %s.ne = call i32 @s_ne_127(ptr %pa, i127 %b, i32 3, i32 5)
  %ws.ne = select i1 %bt.ne, i32 3, i32 5
  %oks.ne = icmp eq i32 %s.ne, %ws.ne
  call void @check(i1 %oks.ne, ptr @n.s_ne_127)
  %po.ne = alloca i127
  %m.ne = call i32 @m_ne_127(i127 %a, i127 %b, ptr %po.ne)
  %zm.ne = add i32 %e.ne, %wb.ne
  %okm.ne = icmp eq i32 %m.ne, %zm.ne
  %o.ne = load i127, ptr %po.ne
  %wo.ne = select i1 %bt.ne, i127 %a, i127 %b
  %oko.ne = icmp eq i127 %o.ne, %wo.ne
  %okmo.ne = and i1 %okm.ne, %oko.ne
  call void @check(i1 %okmo.ne, ptr @n.m_ne_127)
  %x0.ne = call i32 @x_ne_127(ptr %pa, ptr %pb, i32 0)
  %x1.ne = call i32 @x_ne_127(ptr %pa, ptr %pb, i32 1)
  %ok0.ne = icmp eq i32 %x0.ne, 1000
  %wx.ne = select i1 %bt.ne, i32 101, i32 0
  %ok1.ne = icmp eq i32 %x1.ne, %wx.ne
  %okx.ne = and i1 %ok0.ne, %ok1.ne
  call void @check(i1 %okx.ne, ptr @n.x_ne_127)
  %pe.ult = getelementptr [77 x i32], ptr @e.ult.127, i32 0, i32 %k
  %e.ult = load i32, ptr %pe.ult
  %v.ult = call i32 @v_ult_127(i127 %a, i127 %b)
  %okv.ult = icmp eq i32 %v.ult, %e.ult
  call void @check(i1 %okv.ult, ptr @n.v_ult_127)
  %b.ult = call i32 @b_ult_127(ptr %pa, ptr %pb)
  %bt.ult = icmp eq i32 %e.ult, 1
  %wb.ult = select i1 %bt.ult, i32 7, i32 11
  %okb.ult = icmp eq i32 %b.ult, %wb.ult
  call void @check(i1 %okb.ult, ptr @n.b_ult_127)
  %s.ult = call i32 @s_ult_127(ptr %pa, i127 %b, i32 3, i32 5)
  %ws.ult = select i1 %bt.ult, i32 3, i32 5
  %oks.ult = icmp eq i32 %s.ult, %ws.ult
  call void @check(i1 %oks.ult, ptr @n.s_ult_127)
  %po.ult = alloca i127
  %m.ult = call i32 @m_ult_127(i127 %a, i127 %b, ptr %po.ult)
  %zm.ult = add i32 %e.ult, %wb.ult
  %okm.ult = icmp eq i32 %m.ult, %zm.ult
  %o.ult = load i127, ptr %po.ult
  %wo.ult = select i1 %bt.ult, i127 %a, i127 %b
  %oko.ult = icmp eq i127 %o.ult, %wo.ult
  %okmo.ult = and i1 %okm.ult, %oko.ult
  call void @check(i1 %okmo.ult, ptr @n.m_ult_127)
  %x0.ult = call i32 @x_ult_127(ptr %pa, ptr %pb, i32 0)
  %x1.ult = call i32 @x_ult_127(ptr %pa, ptr %pb, i32 1)
  %ok0.ult = icmp eq i32 %x0.ult, 1000
  %wx.ult = select i1 %bt.ult, i32 101, i32 0
  %ok1.ult = icmp eq i32 %x1.ult, %wx.ult
  %okx.ult = and i1 %ok0.ult, %ok1.ult
  call void @check(i1 %okx.ult, ptr @n.x_ult_127)
  %pe.ule = getelementptr [77 x i32], ptr @e.ule.127, i32 0, i32 %k
  %e.ule = load i32, ptr %pe.ule
  %v.ule = call i32 @v_ule_127(i127 %a, i127 %b)
  %okv.ule = icmp eq i32 %v.ule, %e.ule
  call void @check(i1 %okv.ule, ptr @n.v_ule_127)
  %b.ule = call i32 @b_ule_127(ptr %pa, ptr %pb)
  %bt.ule = icmp eq i32 %e.ule, 1
  %wb.ule = select i1 %bt.ule, i32 7, i32 11
  %okb.ule = icmp eq i32 %b.ule, %wb.ule
  call void @check(i1 %okb.ule, ptr @n.b_ule_127)
  %s.ule = call i32 @s_ule_127(ptr %pa, i127 %b, i32 3, i32 5)
  %ws.ule = select i1 %bt.ule, i32 3, i32 5
  %oks.ule = icmp eq i32 %s.ule, %ws.ule
  call void @check(i1 %oks.ule, ptr @n.s_ule_127)
  %po.ule = alloca i127
  %m.ule = call i32 @m_ule_127(i127 %a, i127 %b, ptr %po.ule)
  %zm.ule = add i32 %e.ule, %wb.ule
  %okm.ule = icmp eq i32 %m.ule, %zm.ule
  %o.ule = load i127, ptr %po.ule
  %wo.ule = select i1 %bt.ule, i127 %a, i127 %b
  %oko.ule = icmp eq i127 %o.ule, %wo.ule
  %okmo.ule = and i1 %okm.ule, %oko.ule
  call void @check(i1 %okmo.ule, ptr @n.m_ule_127)
  %x0.ule = call i32 @x_ule_127(ptr %pa, ptr %pb, i32 0)
  %x1.ule = call i32 @x_ule_127(ptr %pa, ptr %pb, i32 1)
  %ok0.ule = icmp eq i32 %x0.ule, 1000
  %wx.ule = select i1 %bt.ule, i32 101, i32 0
  %ok1.ule = icmp eq i32 %x1.ule, %wx.ule
  %okx.ule = and i1 %ok0.ule, %ok1.ule
  call void @check(i1 %okx.ule, ptr @n.x_ule_127)
  %pe.ugt = getelementptr [77 x i32], ptr @e.ugt.127, i32 0, i32 %k
  %e.ugt = load i32, ptr %pe.ugt
  %v.ugt = call i32 @v_ugt_127(i127 %a, i127 %b)
  %okv.ugt = icmp eq i32 %v.ugt, %e.ugt
  call void @check(i1 %okv.ugt, ptr @n.v_ugt_127)
  %b.ugt = call i32 @b_ugt_127(ptr %pa, ptr %pb)
  %bt.ugt = icmp eq i32 %e.ugt, 1
  %wb.ugt = select i1 %bt.ugt, i32 7, i32 11
  %okb.ugt = icmp eq i32 %b.ugt, %wb.ugt
  call void @check(i1 %okb.ugt, ptr @n.b_ugt_127)
  %s.ugt = call i32 @s_ugt_127(ptr %pa, i127 %b, i32 3, i32 5)
  %ws.ugt = select i1 %bt.ugt, i32 3, i32 5
  %oks.ugt = icmp eq i32 %s.ugt, %ws.ugt
  call void @check(i1 %oks.ugt, ptr @n.s_ugt_127)
  %po.ugt = alloca i127
  %m.ugt = call i32 @m_ugt_127(i127 %a, i127 %b, ptr %po.ugt)
  %zm.ugt = add i32 %e.ugt, %wb.ugt
  %okm.ugt = icmp eq i32 %m.ugt, %zm.ugt
  %o.ugt = load i127, ptr %po.ugt
  %wo.ugt = select i1 %bt.ugt, i127 %a, i127 %b
  %oko.ugt = icmp eq i127 %o.ugt, %wo.ugt
  %okmo.ugt = and i1 %okm.ugt, %oko.ugt
  call void @check(i1 %okmo.ugt, ptr @n.m_ugt_127)
  %x0.ugt = call i32 @x_ugt_127(ptr %pa, ptr %pb, i32 0)
  %x1.ugt = call i32 @x_ugt_127(ptr %pa, ptr %pb, i32 1)
  %ok0.ugt = icmp eq i32 %x0.ugt, 1000
  %wx.ugt = select i1 %bt.ugt, i32 101, i32 0
  %ok1.ugt = icmp eq i32 %x1.ugt, %wx.ugt
  %okx.ugt = and i1 %ok0.ugt, %ok1.ugt
  call void @check(i1 %okx.ugt, ptr @n.x_ugt_127)
  %pe.uge = getelementptr [77 x i32], ptr @e.uge.127, i32 0, i32 %k
  %e.uge = load i32, ptr %pe.uge
  %v.uge = call i32 @v_uge_127(i127 %a, i127 %b)
  %okv.uge = icmp eq i32 %v.uge, %e.uge
  call void @check(i1 %okv.uge, ptr @n.v_uge_127)
  %b.uge = call i32 @b_uge_127(ptr %pa, ptr %pb)
  %bt.uge = icmp eq i32 %e.uge, 1
  %wb.uge = select i1 %bt.uge, i32 7, i32 11
  %okb.uge = icmp eq i32 %b.uge, %wb.uge
  call void @check(i1 %okb.uge, ptr @n.b_uge_127)
  %s.uge = call i32 @s_uge_127(ptr %pa, i127 %b, i32 3, i32 5)
  %ws.uge = select i1 %bt.uge, i32 3, i32 5
  %oks.uge = icmp eq i32 %s.uge, %ws.uge
  call void @check(i1 %oks.uge, ptr @n.s_uge_127)
  %po.uge = alloca i127
  %m.uge = call i32 @m_uge_127(i127 %a, i127 %b, ptr %po.uge)
  %zm.uge = add i32 %e.uge, %wb.uge
  %okm.uge = icmp eq i32 %m.uge, %zm.uge
  %o.uge = load i127, ptr %po.uge
  %wo.uge = select i1 %bt.uge, i127 %a, i127 %b
  %oko.uge = icmp eq i127 %o.uge, %wo.uge
  %okmo.uge = and i1 %okm.uge, %oko.uge
  call void @check(i1 %okmo.uge, ptr @n.m_uge_127)
  %x0.uge = call i32 @x_uge_127(ptr %pa, ptr %pb, i32 0)
  %x1.uge = call i32 @x_uge_127(ptr %pa, ptr %pb, i32 1)
  %ok0.uge = icmp eq i32 %x0.uge, 1000
  %wx.uge = select i1 %bt.uge, i32 101, i32 0
  %ok1.uge = icmp eq i32 %x1.uge, %wx.uge
  %okx.uge = and i1 %ok0.uge, %ok1.uge
  call void @check(i1 %okx.uge, ptr @n.x_uge_127)
  %pe.slt = getelementptr [77 x i32], ptr @e.slt.127, i32 0, i32 %k
  %e.slt = load i32, ptr %pe.slt
  %v.slt = call i32 @v_slt_127(i127 %a, i127 %b)
  %okv.slt = icmp eq i32 %v.slt, %e.slt
  call void @check(i1 %okv.slt, ptr @n.v_slt_127)
  %b.slt = call i32 @b_slt_127(ptr %pa, ptr %pb)
  %bt.slt = icmp eq i32 %e.slt, 1
  %wb.slt = select i1 %bt.slt, i32 7, i32 11
  %okb.slt = icmp eq i32 %b.slt, %wb.slt
  call void @check(i1 %okb.slt, ptr @n.b_slt_127)
  %s.slt = call i32 @s_slt_127(ptr %pa, i127 %b, i32 3, i32 5)
  %ws.slt = select i1 %bt.slt, i32 3, i32 5
  %oks.slt = icmp eq i32 %s.slt, %ws.slt
  call void @check(i1 %oks.slt, ptr @n.s_slt_127)
  %po.slt = alloca i127
  %m.slt = call i32 @m_slt_127(i127 %a, i127 %b, ptr %po.slt)
  %zm.slt = add i32 %e.slt, %wb.slt
  %okm.slt = icmp eq i32 %m.slt, %zm.slt
  %o.slt = load i127, ptr %po.slt
  %wo.slt = select i1 %bt.slt, i127 %a, i127 %b
  %oko.slt = icmp eq i127 %o.slt, %wo.slt
  %okmo.slt = and i1 %okm.slt, %oko.slt
  call void @check(i1 %okmo.slt, ptr @n.m_slt_127)
  %x0.slt = call i32 @x_slt_127(ptr %pa, ptr %pb, i32 0)
  %x1.slt = call i32 @x_slt_127(ptr %pa, ptr %pb, i32 1)
  %ok0.slt = icmp eq i32 %x0.slt, 1000
  %wx.slt = select i1 %bt.slt, i32 101, i32 0
  %ok1.slt = icmp eq i32 %x1.slt, %wx.slt
  %okx.slt = and i1 %ok0.slt, %ok1.slt
  call void @check(i1 %okx.slt, ptr @n.x_slt_127)
  %pe.sle = getelementptr [77 x i32], ptr @e.sle.127, i32 0, i32 %k
  %e.sle = load i32, ptr %pe.sle
  %v.sle = call i32 @v_sle_127(i127 %a, i127 %b)
  %okv.sle = icmp eq i32 %v.sle, %e.sle
  call void @check(i1 %okv.sle, ptr @n.v_sle_127)
  %b.sle = call i32 @b_sle_127(ptr %pa, ptr %pb)
  %bt.sle = icmp eq i32 %e.sle, 1
  %wb.sle = select i1 %bt.sle, i32 7, i32 11
  %okb.sle = icmp eq i32 %b.sle, %wb.sle
  call void @check(i1 %okb.sle, ptr @n.b_sle_127)
  %s.sle = call i32 @s_sle_127(ptr %pa, i127 %b, i32 3, i32 5)
  %ws.sle = select i1 %bt.sle, i32 3, i32 5
  %oks.sle = icmp eq i32 %s.sle, %ws.sle
  call void @check(i1 %oks.sle, ptr @n.s_sle_127)
  %po.sle = alloca i127
  %m.sle = call i32 @m_sle_127(i127 %a, i127 %b, ptr %po.sle)
  %zm.sle = add i32 %e.sle, %wb.sle
  %okm.sle = icmp eq i32 %m.sle, %zm.sle
  %o.sle = load i127, ptr %po.sle
  %wo.sle = select i1 %bt.sle, i127 %a, i127 %b
  %oko.sle = icmp eq i127 %o.sle, %wo.sle
  %okmo.sle = and i1 %okm.sle, %oko.sle
  call void @check(i1 %okmo.sle, ptr @n.m_sle_127)
  %x0.sle = call i32 @x_sle_127(ptr %pa, ptr %pb, i32 0)
  %x1.sle = call i32 @x_sle_127(ptr %pa, ptr %pb, i32 1)
  %ok0.sle = icmp eq i32 %x0.sle, 1000
  %wx.sle = select i1 %bt.sle, i32 101, i32 0
  %ok1.sle = icmp eq i32 %x1.sle, %wx.sle
  %okx.sle = and i1 %ok0.sle, %ok1.sle
  call void @check(i1 %okx.sle, ptr @n.x_sle_127)
  %pe.sgt = getelementptr [77 x i32], ptr @e.sgt.127, i32 0, i32 %k
  %e.sgt = load i32, ptr %pe.sgt
  %v.sgt = call i32 @v_sgt_127(i127 %a, i127 %b)
  %okv.sgt = icmp eq i32 %v.sgt, %e.sgt
  call void @check(i1 %okv.sgt, ptr @n.v_sgt_127)
  %b.sgt = call i32 @b_sgt_127(ptr %pa, ptr %pb)
  %bt.sgt = icmp eq i32 %e.sgt, 1
  %wb.sgt = select i1 %bt.sgt, i32 7, i32 11
  %okb.sgt = icmp eq i32 %b.sgt, %wb.sgt
  call void @check(i1 %okb.sgt, ptr @n.b_sgt_127)
  %s.sgt = call i32 @s_sgt_127(ptr %pa, i127 %b, i32 3, i32 5)
  %ws.sgt = select i1 %bt.sgt, i32 3, i32 5
  %oks.sgt = icmp eq i32 %s.sgt, %ws.sgt
  call void @check(i1 %oks.sgt, ptr @n.s_sgt_127)
  %po.sgt = alloca i127
  %m.sgt = call i32 @m_sgt_127(i127 %a, i127 %b, ptr %po.sgt)
  %zm.sgt = add i32 %e.sgt, %wb.sgt
  %okm.sgt = icmp eq i32 %m.sgt, %zm.sgt
  %o.sgt = load i127, ptr %po.sgt
  %wo.sgt = select i1 %bt.sgt, i127 %a, i127 %b
  %oko.sgt = icmp eq i127 %o.sgt, %wo.sgt
  %okmo.sgt = and i1 %okm.sgt, %oko.sgt
  call void @check(i1 %okmo.sgt, ptr @n.m_sgt_127)
  %x0.sgt = call i32 @x_sgt_127(ptr %pa, ptr %pb, i32 0)
  %x1.sgt = call i32 @x_sgt_127(ptr %pa, ptr %pb, i32 1)
  %ok0.sgt = icmp eq i32 %x0.sgt, 1000
  %wx.sgt = select i1 %bt.sgt, i32 101, i32 0
  %ok1.sgt = icmp eq i32 %x1.sgt, %wx.sgt
  %okx.sgt = and i1 %ok0.sgt, %ok1.sgt
  call void @check(i1 %okx.sgt, ptr @n.x_sgt_127)
  %pe.sge = getelementptr [77 x i32], ptr @e.sge.127, i32 0, i32 %k
  %e.sge = load i32, ptr %pe.sge
  %v.sge = call i32 @v_sge_127(i127 %a, i127 %b)
  %okv.sge = icmp eq i32 %v.sge, %e.sge
  call void @check(i1 %okv.sge, ptr @n.v_sge_127)
  %b.sge = call i32 @b_sge_127(ptr %pa, ptr %pb)
  %bt.sge = icmp eq i32 %e.sge, 1
  %wb.sge = select i1 %bt.sge, i32 7, i32 11
  %okb.sge = icmp eq i32 %b.sge, %wb.sge
  call void @check(i1 %okb.sge, ptr @n.b_sge_127)
  %s.sge = call i32 @s_sge_127(ptr %pa, i127 %b, i32 3, i32 5)
  %ws.sge = select i1 %bt.sge, i32 3, i32 5
  %oks.sge = icmp eq i32 %s.sge, %ws.sge
  call void @check(i1 %oks.sge, ptr @n.s_sge_127)
  %po.sge = alloca i127
  %m.sge = call i32 @m_sge_127(i127 %a, i127 %b, ptr %po.sge)
  %zm.sge = add i32 %e.sge, %wb.sge
  %okm.sge = icmp eq i32 %m.sge, %zm.sge
  %o.sge = load i127, ptr %po.sge
  %wo.sge = select i1 %bt.sge, i127 %a, i127 %b
  %oko.sge = icmp eq i127 %o.sge, %wo.sge
  %okmo.sge = and i1 %okm.sge, %oko.sge
  call void @check(i1 %okmo.sge, ptr @n.m_sge_127)
  %x0.sge = call i32 @x_sge_127(ptr %pa, ptr %pb, i32 0)
  %x1.sge = call i32 @x_sge_127(ptr %pa, ptr %pb, i32 1)
  %ok0.sge = icmp eq i32 %x0.sge, 1000
  %wx.sge = select i1 %bt.sge, i32 101, i32 0
  %ok1.sge = icmp eq i32 %x1.sge, %wx.sge
  %okx.sge = and i1 %ok0.sge, %ok1.sge
  call void @check(i1 %okx.sge, ptr @n.x_sge_127)
  ret void
}

; Pair %k at 128 bits.
define internal void @width128(i32 %k) {
entry:
  %pa.A = getelementptr [77 x i256], ptr @A, i32 0, i32 %k
  %pb.B = getelementptr [77 x i256], ptr @B, i32 0, i32 %k
  %A = load i256, ptr %pa.A
  %B = load i256, ptr %pb.B
  %a = trunc i256 %A to i128
  %b = trunc i256 %B to i128
  %pa = alloca i128
  %pb = alloca i128
  store i128 %a, ptr %pa
  store i128 %b, ptr %pb
  %pe.eq = getelementptr [77 x i32], ptr @e.eq.128, i32 0, i32 %k
  %e.eq = load i32, ptr %pe.eq
  %v.eq = call i32 @v_eq_128(i128 %a, i128 %b)
  %okv.eq = icmp eq i32 %v.eq, %e.eq
  call void @check(i1 %okv.eq, ptr @n.v_eq_128)
  %b.eq = call i32 @b_eq_128(ptr %pa, ptr %pb)
  %bt.eq = icmp eq i32 %e.eq, 1
  %wb.eq = select i1 %bt.eq, i32 7, i32 11
  %okb.eq = icmp eq i32 %b.eq, %wb.eq
  call void @check(i1 %okb.eq, ptr @n.b_eq_128)
  %s.eq = call i32 @s_eq_128(ptr %pa, i128 %b, i32 3, i32 5)
  %ws.eq = select i1 %bt.eq, i32 3, i32 5
  %oks.eq = icmp eq i32 %s.eq, %ws.eq
  call void @check(i1 %oks.eq, ptr @n.s_eq_128)
  %po.eq = alloca i128
  %m.eq = call i32 @m_eq_128(i128 %a, i128 %b, ptr %po.eq)
  %zm.eq = add i32 %e.eq, %wb.eq
  %okm.eq = icmp eq i32 %m.eq, %zm.eq
  %o.eq = load i128, ptr %po.eq
  %wo.eq = select i1 %bt.eq, i128 %a, i128 %b
  %oko.eq = icmp eq i128 %o.eq, %wo.eq
  %okmo.eq = and i1 %okm.eq, %oko.eq
  call void @check(i1 %okmo.eq, ptr @n.m_eq_128)
  %x0.eq = call i32 @x_eq_128(ptr %pa, ptr %pb, i32 0)
  %x1.eq = call i32 @x_eq_128(ptr %pa, ptr %pb, i32 1)
  %ok0.eq = icmp eq i32 %x0.eq, 1000
  %wx.eq = select i1 %bt.eq, i32 101, i32 0
  %ok1.eq = icmp eq i32 %x1.eq, %wx.eq
  %okx.eq = and i1 %ok0.eq, %ok1.eq
  call void @check(i1 %okx.eq, ptr @n.x_eq_128)
  %pe.ne = getelementptr [77 x i32], ptr @e.ne.128, i32 0, i32 %k
  %e.ne = load i32, ptr %pe.ne
  %v.ne = call i32 @v_ne_128(i128 %a, i128 %b)
  %okv.ne = icmp eq i32 %v.ne, %e.ne
  call void @check(i1 %okv.ne, ptr @n.v_ne_128)
  %b.ne = call i32 @b_ne_128(ptr %pa, ptr %pb)
  %bt.ne = icmp eq i32 %e.ne, 1
  %wb.ne = select i1 %bt.ne, i32 7, i32 11
  %okb.ne = icmp eq i32 %b.ne, %wb.ne
  call void @check(i1 %okb.ne, ptr @n.b_ne_128)
  %s.ne = call i32 @s_ne_128(ptr %pa, i128 %b, i32 3, i32 5)
  %ws.ne = select i1 %bt.ne, i32 3, i32 5
  %oks.ne = icmp eq i32 %s.ne, %ws.ne
  call void @check(i1 %oks.ne, ptr @n.s_ne_128)
  %po.ne = alloca i128
  %m.ne = call i32 @m_ne_128(i128 %a, i128 %b, ptr %po.ne)
  %zm.ne = add i32 %e.ne, %wb.ne
  %okm.ne = icmp eq i32 %m.ne, %zm.ne
  %o.ne = load i128, ptr %po.ne
  %wo.ne = select i1 %bt.ne, i128 %a, i128 %b
  %oko.ne = icmp eq i128 %o.ne, %wo.ne
  %okmo.ne = and i1 %okm.ne, %oko.ne
  call void @check(i1 %okmo.ne, ptr @n.m_ne_128)
  %x0.ne = call i32 @x_ne_128(ptr %pa, ptr %pb, i32 0)
  %x1.ne = call i32 @x_ne_128(ptr %pa, ptr %pb, i32 1)
  %ok0.ne = icmp eq i32 %x0.ne, 1000
  %wx.ne = select i1 %bt.ne, i32 101, i32 0
  %ok1.ne = icmp eq i32 %x1.ne, %wx.ne
  %okx.ne = and i1 %ok0.ne, %ok1.ne
  call void @check(i1 %okx.ne, ptr @n.x_ne_128)
  %pe.ult = getelementptr [77 x i32], ptr @e.ult.128, i32 0, i32 %k
  %e.ult = load i32, ptr %pe.ult
  %v.ult = call i32 @v_ult_128(i128 %a, i128 %b)
  %okv.ult = icmp eq i32 %v.ult, %e.ult
  call void @check(i1 %okv.ult, ptr @n.v_ult_128)
  %b.ult = call i32 @b_ult_128(ptr %pa, ptr %pb)
  %bt.ult = icmp eq i32 %e.ult, 1
  %wb.ult = select i1 %bt.ult, i32 7, i32 11
  %okb.ult = icmp eq i32 %b.ult, %wb.ult
  call void @check(i1 %okb.ult, ptr @n.b_ult_128)
  %s.ult = call i32 @s_ult_128(ptr %pa, i128 %b, i32 3, i32 5)
  %ws.ult = select i1 %bt.ult, i32 3, i32 5
  %oks.ult = icmp eq i32 %s.ult, %ws.ult
  call void @check(i1 %oks.ult, ptr @n.s_ult_128)
  %po.ult = alloca i128
  %m.ult = call i32 @m_ult_128(i128 %a, i128 %b, ptr %po.ult)
  %zm.ult = add i32 %e.ult, %wb.ult
  %okm.ult = icmp eq i32 %m.ult, %zm.ult
  %o.ult = load i128, ptr %po.ult
  %wo.ult = select i1 %bt.ult, i128 %a, i128 %b
  %oko.ult = icmp eq i128 %o.ult, %wo.ult
  %okmo.ult = and i1 %okm.ult, %oko.ult
  call void @check(i1 %okmo.ult, ptr @n.m_ult_128)
  %x0.ult = call i32 @x_ult_128(ptr %pa, ptr %pb, i32 0)
  %x1.ult = call i32 @x_ult_128(ptr %pa, ptr %pb, i32 1)
  %ok0.ult = icmp eq i32 %x0.ult, 1000
  %wx.ult = select i1 %bt.ult, i32 101, i32 0
  %ok1.ult = icmp eq i32 %x1.ult, %wx.ult
  %okx.ult = and i1 %ok0.ult, %ok1.ult
  call void @check(i1 %okx.ult, ptr @n.x_ult_128)
  %pe.ule = getelementptr [77 x i32], ptr @e.ule.128, i32 0, i32 %k
  %e.ule = load i32, ptr %pe.ule
  %v.ule = call i32 @v_ule_128(i128 %a, i128 %b)
  %okv.ule = icmp eq i32 %v.ule, %e.ule
  call void @check(i1 %okv.ule, ptr @n.v_ule_128)
  %b.ule = call i32 @b_ule_128(ptr %pa, ptr %pb)
  %bt.ule = icmp eq i32 %e.ule, 1
  %wb.ule = select i1 %bt.ule, i32 7, i32 11
  %okb.ule = icmp eq i32 %b.ule, %wb.ule
  call void @check(i1 %okb.ule, ptr @n.b_ule_128)
  %s.ule = call i32 @s_ule_128(ptr %pa, i128 %b, i32 3, i32 5)
  %ws.ule = select i1 %bt.ule, i32 3, i32 5
  %oks.ule = icmp eq i32 %s.ule, %ws.ule
  call void @check(i1 %oks.ule, ptr @n.s_ule_128)
  %po.ule = alloca i128
  %m.ule = call i32 @m_ule_128(i128 %a, i128 %b, ptr %po.ule)
  %zm.ule = add i32 %e.ule, %wb.ule
  %okm.ule = icmp eq i32 %m.ule, %zm.ule
  %o.ule = load i128, ptr %po.ule
  %wo.ule = select i1 %bt.ule, i128 %a, i128 %b
  %oko.ule = icmp eq i128 %o.ule, %wo.ule
  %okmo.ule = and i1 %okm.ule, %oko.ule
  call void @check(i1 %okmo.ule, ptr @n.m_ule_128)
  %x0.ule = call i32 @x_ule_128(ptr %pa, ptr %pb, i32 0)
  %x1.ule = call i32 @x_ule_128(ptr %pa, ptr %pb, i32 1)
  %ok0.ule = icmp eq i32 %x0.ule, 1000
  %wx.ule = select i1 %bt.ule, i32 101, i32 0
  %ok1.ule = icmp eq i32 %x1.ule, %wx.ule
  %okx.ule = and i1 %ok0.ule, %ok1.ule
  call void @check(i1 %okx.ule, ptr @n.x_ule_128)
  %pe.ugt = getelementptr [77 x i32], ptr @e.ugt.128, i32 0, i32 %k
  %e.ugt = load i32, ptr %pe.ugt
  %v.ugt = call i32 @v_ugt_128(i128 %a, i128 %b)
  %okv.ugt = icmp eq i32 %v.ugt, %e.ugt
  call void @check(i1 %okv.ugt, ptr @n.v_ugt_128)
  %b.ugt = call i32 @b_ugt_128(ptr %pa, ptr %pb)
  %bt.ugt = icmp eq i32 %e.ugt, 1
  %wb.ugt = select i1 %bt.ugt, i32 7, i32 11
  %okb.ugt = icmp eq i32 %b.ugt, %wb.ugt
  call void @check(i1 %okb.ugt, ptr @n.b_ugt_128)
  %s.ugt = call i32 @s_ugt_128(ptr %pa, i128 %b, i32 3, i32 5)
  %ws.ugt = select i1 %bt.ugt, i32 3, i32 5
  %oks.ugt = icmp eq i32 %s.ugt, %ws.ugt
  call void @check(i1 %oks.ugt, ptr @n.s_ugt_128)
  %po.ugt = alloca i128
  %m.ugt = call i32 @m_ugt_128(i128 %a, i128 %b, ptr %po.ugt)
  %zm.ugt = add i32 %e.ugt, %wb.ugt
  %okm.ugt = icmp eq i32 %m.ugt, %zm.ugt
  %o.ugt = load i128, ptr %po.ugt
  %wo.ugt = select i1 %bt.ugt, i128 %a, i128 %b
  %oko.ugt = icmp eq i128 %o.ugt, %wo.ugt
  %okmo.ugt = and i1 %okm.ugt, %oko.ugt
  call void @check(i1 %okmo.ugt, ptr @n.m_ugt_128)
  %x0.ugt = call i32 @x_ugt_128(ptr %pa, ptr %pb, i32 0)
  %x1.ugt = call i32 @x_ugt_128(ptr %pa, ptr %pb, i32 1)
  %ok0.ugt = icmp eq i32 %x0.ugt, 1000
  %wx.ugt = select i1 %bt.ugt, i32 101, i32 0
  %ok1.ugt = icmp eq i32 %x1.ugt, %wx.ugt
  %okx.ugt = and i1 %ok0.ugt, %ok1.ugt
  call void @check(i1 %okx.ugt, ptr @n.x_ugt_128)
  %pe.uge = getelementptr [77 x i32], ptr @e.uge.128, i32 0, i32 %k
  %e.uge = load i32, ptr %pe.uge
  %v.uge = call i32 @v_uge_128(i128 %a, i128 %b)
  %okv.uge = icmp eq i32 %v.uge, %e.uge
  call void @check(i1 %okv.uge, ptr @n.v_uge_128)
  %b.uge = call i32 @b_uge_128(ptr %pa, ptr %pb)
  %bt.uge = icmp eq i32 %e.uge, 1
  %wb.uge = select i1 %bt.uge, i32 7, i32 11
  %okb.uge = icmp eq i32 %b.uge, %wb.uge
  call void @check(i1 %okb.uge, ptr @n.b_uge_128)
  %s.uge = call i32 @s_uge_128(ptr %pa, i128 %b, i32 3, i32 5)
  %ws.uge = select i1 %bt.uge, i32 3, i32 5
  %oks.uge = icmp eq i32 %s.uge, %ws.uge
  call void @check(i1 %oks.uge, ptr @n.s_uge_128)
  %po.uge = alloca i128
  %m.uge = call i32 @m_uge_128(i128 %a, i128 %b, ptr %po.uge)
  %zm.uge = add i32 %e.uge, %wb.uge
  %okm.uge = icmp eq i32 %m.uge, %zm.uge
  %o.uge = load i128, ptr %po.uge
  %wo.uge = select i1 %bt.uge, i128 %a, i128 %b
  %oko.uge = icmp eq i128 %o.uge, %wo.uge
  %okmo.uge = and i1 %okm.uge, %oko.uge
  call void @check(i1 %okmo.uge, ptr @n.m_uge_128)
  %x0.uge = call i32 @x_uge_128(ptr %pa, ptr %pb, i32 0)
  %x1.uge = call i32 @x_uge_128(ptr %pa, ptr %pb, i32 1)
  %ok0.uge = icmp eq i32 %x0.uge, 1000
  %wx.uge = select i1 %bt.uge, i32 101, i32 0
  %ok1.uge = icmp eq i32 %x1.uge, %wx.uge
  %okx.uge = and i1 %ok0.uge, %ok1.uge
  call void @check(i1 %okx.uge, ptr @n.x_uge_128)
  %pe.slt = getelementptr [77 x i32], ptr @e.slt.128, i32 0, i32 %k
  %e.slt = load i32, ptr %pe.slt
  %v.slt = call i32 @v_slt_128(i128 %a, i128 %b)
  %okv.slt = icmp eq i32 %v.slt, %e.slt
  call void @check(i1 %okv.slt, ptr @n.v_slt_128)
  %b.slt = call i32 @b_slt_128(ptr %pa, ptr %pb)
  %bt.slt = icmp eq i32 %e.slt, 1
  %wb.slt = select i1 %bt.slt, i32 7, i32 11
  %okb.slt = icmp eq i32 %b.slt, %wb.slt
  call void @check(i1 %okb.slt, ptr @n.b_slt_128)
  %s.slt = call i32 @s_slt_128(ptr %pa, i128 %b, i32 3, i32 5)
  %ws.slt = select i1 %bt.slt, i32 3, i32 5
  %oks.slt = icmp eq i32 %s.slt, %ws.slt
  call void @check(i1 %oks.slt, ptr @n.s_slt_128)
  %po.slt = alloca i128
  %m.slt = call i32 @m_slt_128(i128 %a, i128 %b, ptr %po.slt)
  %zm.slt = add i32 %e.slt, %wb.slt
  %okm.slt = icmp eq i32 %m.slt, %zm.slt
  %o.slt = load i128, ptr %po.slt
  %wo.slt = select i1 %bt.slt, i128 %a, i128 %b
  %oko.slt = icmp eq i128 %o.slt, %wo.slt
  %okmo.slt = and i1 %okm.slt, %oko.slt
  call void @check(i1 %okmo.slt, ptr @n.m_slt_128)
  %x0.slt = call i32 @x_slt_128(ptr %pa, ptr %pb, i32 0)
  %x1.slt = call i32 @x_slt_128(ptr %pa, ptr %pb, i32 1)
  %ok0.slt = icmp eq i32 %x0.slt, 1000
  %wx.slt = select i1 %bt.slt, i32 101, i32 0
  %ok1.slt = icmp eq i32 %x1.slt, %wx.slt
  %okx.slt = and i1 %ok0.slt, %ok1.slt
  call void @check(i1 %okx.slt, ptr @n.x_slt_128)
  %pe.sle = getelementptr [77 x i32], ptr @e.sle.128, i32 0, i32 %k
  %e.sle = load i32, ptr %pe.sle
  %v.sle = call i32 @v_sle_128(i128 %a, i128 %b)
  %okv.sle = icmp eq i32 %v.sle, %e.sle
  call void @check(i1 %okv.sle, ptr @n.v_sle_128)
  %b.sle = call i32 @b_sle_128(ptr %pa, ptr %pb)
  %bt.sle = icmp eq i32 %e.sle, 1
  %wb.sle = select i1 %bt.sle, i32 7, i32 11
  %okb.sle = icmp eq i32 %b.sle, %wb.sle
  call void @check(i1 %okb.sle, ptr @n.b_sle_128)
  %s.sle = call i32 @s_sle_128(ptr %pa, i128 %b, i32 3, i32 5)
  %ws.sle = select i1 %bt.sle, i32 3, i32 5
  %oks.sle = icmp eq i32 %s.sle, %ws.sle
  call void @check(i1 %oks.sle, ptr @n.s_sle_128)
  %po.sle = alloca i128
  %m.sle = call i32 @m_sle_128(i128 %a, i128 %b, ptr %po.sle)
  %zm.sle = add i32 %e.sle, %wb.sle
  %okm.sle = icmp eq i32 %m.sle, %zm.sle
  %o.sle = load i128, ptr %po.sle
  %wo.sle = select i1 %bt.sle, i128 %a, i128 %b
  %oko.sle = icmp eq i128 %o.sle, %wo.sle
  %okmo.sle = and i1 %okm.sle, %oko.sle
  call void @check(i1 %okmo.sle, ptr @n.m_sle_128)
  %x0.sle = call i32 @x_sle_128(ptr %pa, ptr %pb, i32 0)
  %x1.sle = call i32 @x_sle_128(ptr %pa, ptr %pb, i32 1)
  %ok0.sle = icmp eq i32 %x0.sle, 1000
  %wx.sle = select i1 %bt.sle, i32 101, i32 0
  %ok1.sle = icmp eq i32 %x1.sle, %wx.sle
  %okx.sle = and i1 %ok0.sle, %ok1.sle
  call void @check(i1 %okx.sle, ptr @n.x_sle_128)
  %pe.sgt = getelementptr [77 x i32], ptr @e.sgt.128, i32 0, i32 %k
  %e.sgt = load i32, ptr %pe.sgt
  %v.sgt = call i32 @v_sgt_128(i128 %a, i128 %b)
  %okv.sgt = icmp eq i32 %v.sgt, %e.sgt
  call void @check(i1 %okv.sgt, ptr @n.v_sgt_128)
  %b.sgt = call i32 @b_sgt_128(ptr %pa, ptr %pb)
  %bt.sgt = icmp eq i32 %e.sgt, 1
  %wb.sgt = select i1 %bt.sgt, i32 7, i32 11
  %okb.sgt = icmp eq i32 %b.sgt, %wb.sgt
  call void @check(i1 %okb.sgt, ptr @n.b_sgt_128)
  %s.sgt = call i32 @s_sgt_128(ptr %pa, i128 %b, i32 3, i32 5)
  %ws.sgt = select i1 %bt.sgt, i32 3, i32 5
  %oks.sgt = icmp eq i32 %s.sgt, %ws.sgt
  call void @check(i1 %oks.sgt, ptr @n.s_sgt_128)
  %po.sgt = alloca i128
  %m.sgt = call i32 @m_sgt_128(i128 %a, i128 %b, ptr %po.sgt)
  %zm.sgt = add i32 %e.sgt, %wb.sgt
  %okm.sgt = icmp eq i32 %m.sgt, %zm.sgt
  %o.sgt = load i128, ptr %po.sgt
  %wo.sgt = select i1 %bt.sgt, i128 %a, i128 %b
  %oko.sgt = icmp eq i128 %o.sgt, %wo.sgt
  %okmo.sgt = and i1 %okm.sgt, %oko.sgt
  call void @check(i1 %okmo.sgt, ptr @n.m_sgt_128)
  %x0.sgt = call i32 @x_sgt_128(ptr %pa, ptr %pb, i32 0)
  %x1.sgt = call i32 @x_sgt_128(ptr %pa, ptr %pb, i32 1)
  %ok0.sgt = icmp eq i32 %x0.sgt, 1000
  %wx.sgt = select i1 %bt.sgt, i32 101, i32 0
  %ok1.sgt = icmp eq i32 %x1.sgt, %wx.sgt
  %okx.sgt = and i1 %ok0.sgt, %ok1.sgt
  call void @check(i1 %okx.sgt, ptr @n.x_sgt_128)
  %pe.sge = getelementptr [77 x i32], ptr @e.sge.128, i32 0, i32 %k
  %e.sge = load i32, ptr %pe.sge
  %v.sge = call i32 @v_sge_128(i128 %a, i128 %b)
  %okv.sge = icmp eq i32 %v.sge, %e.sge
  call void @check(i1 %okv.sge, ptr @n.v_sge_128)
  %b.sge = call i32 @b_sge_128(ptr %pa, ptr %pb)
  %bt.sge = icmp eq i32 %e.sge, 1
  %wb.sge = select i1 %bt.sge, i32 7, i32 11
  %okb.sge = icmp eq i32 %b.sge, %wb.sge
  call void @check(i1 %okb.sge, ptr @n.b_sge_128)
  %s.sge = call i32 @s_sge_128(ptr %pa, i128 %b, i32 3, i32 5)
  %ws.sge = select i1 %bt.sge, i32 3, i32 5
  %oks.sge = icmp eq i32 %s.sge, %ws.sge
  call void @check(i1 %oks.sge, ptr @n.s_sge_128)
  %po.sge = alloca i128
  %m.sge = call i32 @m_sge_128(i128 %a, i128 %b, ptr %po.sge)
  %zm.sge = add i32 %e.sge, %wb.sge
  %okm.sge = icmp eq i32 %m.sge, %zm.sge
  %o.sge = load i128, ptr %po.sge
  %wo.sge = select i1 %bt.sge, i128 %a, i128 %b
  %oko.sge = icmp eq i128 %o.sge, %wo.sge
  %okmo.sge = and i1 %okm.sge, %oko.sge
  call void @check(i1 %okmo.sge, ptr @n.m_sge_128)
  %x0.sge = call i32 @x_sge_128(ptr %pa, ptr %pb, i32 0)
  %x1.sge = call i32 @x_sge_128(ptr %pa, ptr %pb, i32 1)
  %ok0.sge = icmp eq i32 %x0.sge, 1000
  %wx.sge = select i1 %bt.sge, i32 101, i32 0
  %ok1.sge = icmp eq i32 %x1.sge, %wx.sge
  %okx.sge = and i1 %ok0.sge, %ok1.sge
  call void @check(i1 %okx.sge, ptr @n.x_sge_128)
  ret void
}

; Pair %k at 129 bits.
define internal void @width129(i32 %k) {
entry:
  %pa.A = getelementptr [77 x i256], ptr @A, i32 0, i32 %k
  %pb.B = getelementptr [77 x i256], ptr @B, i32 0, i32 %k
  %A = load i256, ptr %pa.A
  %B = load i256, ptr %pb.B
  %a = trunc i256 %A to i129
  %b = trunc i256 %B to i129
  %pa = alloca i129
  %pb = alloca i129
  store i129 %a, ptr %pa
  store i129 %b, ptr %pb
  %pe.eq = getelementptr [77 x i32], ptr @e.eq.129, i32 0, i32 %k
  %e.eq = load i32, ptr %pe.eq
  %v.eq = call i32 @v_eq_129(i129 %a, i129 %b)
  %okv.eq = icmp eq i32 %v.eq, %e.eq
  call void @check(i1 %okv.eq, ptr @n.v_eq_129)
  %b.eq = call i32 @b_eq_129(ptr %pa, ptr %pb)
  %bt.eq = icmp eq i32 %e.eq, 1
  %wb.eq = select i1 %bt.eq, i32 7, i32 11
  %okb.eq = icmp eq i32 %b.eq, %wb.eq
  call void @check(i1 %okb.eq, ptr @n.b_eq_129)
  %s.eq = call i32 @s_eq_129(ptr %pa, i129 %b, i32 3, i32 5)
  %ws.eq = select i1 %bt.eq, i32 3, i32 5
  %oks.eq = icmp eq i32 %s.eq, %ws.eq
  call void @check(i1 %oks.eq, ptr @n.s_eq_129)
  %po.eq = alloca i129
  %m.eq = call i32 @m_eq_129(i129 %a, i129 %b, ptr %po.eq)
  %zm.eq = add i32 %e.eq, %wb.eq
  %okm.eq = icmp eq i32 %m.eq, %zm.eq
  %o.eq = load i129, ptr %po.eq
  %wo.eq = select i1 %bt.eq, i129 %a, i129 %b
  %oko.eq = icmp eq i129 %o.eq, %wo.eq
  %okmo.eq = and i1 %okm.eq, %oko.eq
  call void @check(i1 %okmo.eq, ptr @n.m_eq_129)
  %x0.eq = call i32 @x_eq_129(ptr %pa, ptr %pb, i32 0)
  %x1.eq = call i32 @x_eq_129(ptr %pa, ptr %pb, i32 1)
  %ok0.eq = icmp eq i32 %x0.eq, 1000
  %wx.eq = select i1 %bt.eq, i32 101, i32 0
  %ok1.eq = icmp eq i32 %x1.eq, %wx.eq
  %okx.eq = and i1 %ok0.eq, %ok1.eq
  call void @check(i1 %okx.eq, ptr @n.x_eq_129)
  %pe.ne = getelementptr [77 x i32], ptr @e.ne.129, i32 0, i32 %k
  %e.ne = load i32, ptr %pe.ne
  %v.ne = call i32 @v_ne_129(i129 %a, i129 %b)
  %okv.ne = icmp eq i32 %v.ne, %e.ne
  call void @check(i1 %okv.ne, ptr @n.v_ne_129)
  %b.ne = call i32 @b_ne_129(ptr %pa, ptr %pb)
  %bt.ne = icmp eq i32 %e.ne, 1
  %wb.ne = select i1 %bt.ne, i32 7, i32 11
  %okb.ne = icmp eq i32 %b.ne, %wb.ne
  call void @check(i1 %okb.ne, ptr @n.b_ne_129)
  %s.ne = call i32 @s_ne_129(ptr %pa, i129 %b, i32 3, i32 5)
  %ws.ne = select i1 %bt.ne, i32 3, i32 5
  %oks.ne = icmp eq i32 %s.ne, %ws.ne
  call void @check(i1 %oks.ne, ptr @n.s_ne_129)
  %po.ne = alloca i129
  %m.ne = call i32 @m_ne_129(i129 %a, i129 %b, ptr %po.ne)
  %zm.ne = add i32 %e.ne, %wb.ne
  %okm.ne = icmp eq i32 %m.ne, %zm.ne
  %o.ne = load i129, ptr %po.ne
  %wo.ne = select i1 %bt.ne, i129 %a, i129 %b
  %oko.ne = icmp eq i129 %o.ne, %wo.ne
  %okmo.ne = and i1 %okm.ne, %oko.ne
  call void @check(i1 %okmo.ne, ptr @n.m_ne_129)
  %x0.ne = call i32 @x_ne_129(ptr %pa, ptr %pb, i32 0)
  %x1.ne = call i32 @x_ne_129(ptr %pa, ptr %pb, i32 1)
  %ok0.ne = icmp eq i32 %x0.ne, 1000
  %wx.ne = select i1 %bt.ne, i32 101, i32 0
  %ok1.ne = icmp eq i32 %x1.ne, %wx.ne
  %okx.ne = and i1 %ok0.ne, %ok1.ne
  call void @check(i1 %okx.ne, ptr @n.x_ne_129)
  %pe.ult = getelementptr [77 x i32], ptr @e.ult.129, i32 0, i32 %k
  %e.ult = load i32, ptr %pe.ult
  %v.ult = call i32 @v_ult_129(i129 %a, i129 %b)
  %okv.ult = icmp eq i32 %v.ult, %e.ult
  call void @check(i1 %okv.ult, ptr @n.v_ult_129)
  %b.ult = call i32 @b_ult_129(ptr %pa, ptr %pb)
  %bt.ult = icmp eq i32 %e.ult, 1
  %wb.ult = select i1 %bt.ult, i32 7, i32 11
  %okb.ult = icmp eq i32 %b.ult, %wb.ult
  call void @check(i1 %okb.ult, ptr @n.b_ult_129)
  %s.ult = call i32 @s_ult_129(ptr %pa, i129 %b, i32 3, i32 5)
  %ws.ult = select i1 %bt.ult, i32 3, i32 5
  %oks.ult = icmp eq i32 %s.ult, %ws.ult
  call void @check(i1 %oks.ult, ptr @n.s_ult_129)
  %po.ult = alloca i129
  %m.ult = call i32 @m_ult_129(i129 %a, i129 %b, ptr %po.ult)
  %zm.ult = add i32 %e.ult, %wb.ult
  %okm.ult = icmp eq i32 %m.ult, %zm.ult
  %o.ult = load i129, ptr %po.ult
  %wo.ult = select i1 %bt.ult, i129 %a, i129 %b
  %oko.ult = icmp eq i129 %o.ult, %wo.ult
  %okmo.ult = and i1 %okm.ult, %oko.ult
  call void @check(i1 %okmo.ult, ptr @n.m_ult_129)
  %x0.ult = call i32 @x_ult_129(ptr %pa, ptr %pb, i32 0)
  %x1.ult = call i32 @x_ult_129(ptr %pa, ptr %pb, i32 1)
  %ok0.ult = icmp eq i32 %x0.ult, 1000
  %wx.ult = select i1 %bt.ult, i32 101, i32 0
  %ok1.ult = icmp eq i32 %x1.ult, %wx.ult
  %okx.ult = and i1 %ok0.ult, %ok1.ult
  call void @check(i1 %okx.ult, ptr @n.x_ult_129)
  %pe.ule = getelementptr [77 x i32], ptr @e.ule.129, i32 0, i32 %k
  %e.ule = load i32, ptr %pe.ule
  %v.ule = call i32 @v_ule_129(i129 %a, i129 %b)
  %okv.ule = icmp eq i32 %v.ule, %e.ule
  call void @check(i1 %okv.ule, ptr @n.v_ule_129)
  %b.ule = call i32 @b_ule_129(ptr %pa, ptr %pb)
  %bt.ule = icmp eq i32 %e.ule, 1
  %wb.ule = select i1 %bt.ule, i32 7, i32 11
  %okb.ule = icmp eq i32 %b.ule, %wb.ule
  call void @check(i1 %okb.ule, ptr @n.b_ule_129)
  %s.ule = call i32 @s_ule_129(ptr %pa, i129 %b, i32 3, i32 5)
  %ws.ule = select i1 %bt.ule, i32 3, i32 5
  %oks.ule = icmp eq i32 %s.ule, %ws.ule
  call void @check(i1 %oks.ule, ptr @n.s_ule_129)
  %po.ule = alloca i129
  %m.ule = call i32 @m_ule_129(i129 %a, i129 %b, ptr %po.ule)
  %zm.ule = add i32 %e.ule, %wb.ule
  %okm.ule = icmp eq i32 %m.ule, %zm.ule
  %o.ule = load i129, ptr %po.ule
  %wo.ule = select i1 %bt.ule, i129 %a, i129 %b
  %oko.ule = icmp eq i129 %o.ule, %wo.ule
  %okmo.ule = and i1 %okm.ule, %oko.ule
  call void @check(i1 %okmo.ule, ptr @n.m_ule_129)
  %x0.ule = call i32 @x_ule_129(ptr %pa, ptr %pb, i32 0)
  %x1.ule = call i32 @x_ule_129(ptr %pa, ptr %pb, i32 1)
  %ok0.ule = icmp eq i32 %x0.ule, 1000
  %wx.ule = select i1 %bt.ule, i32 101, i32 0
  %ok1.ule = icmp eq i32 %x1.ule, %wx.ule
  %okx.ule = and i1 %ok0.ule, %ok1.ule
  call void @check(i1 %okx.ule, ptr @n.x_ule_129)
  %pe.ugt = getelementptr [77 x i32], ptr @e.ugt.129, i32 0, i32 %k
  %e.ugt = load i32, ptr %pe.ugt
  %v.ugt = call i32 @v_ugt_129(i129 %a, i129 %b)
  %okv.ugt = icmp eq i32 %v.ugt, %e.ugt
  call void @check(i1 %okv.ugt, ptr @n.v_ugt_129)
  %b.ugt = call i32 @b_ugt_129(ptr %pa, ptr %pb)
  %bt.ugt = icmp eq i32 %e.ugt, 1
  %wb.ugt = select i1 %bt.ugt, i32 7, i32 11
  %okb.ugt = icmp eq i32 %b.ugt, %wb.ugt
  call void @check(i1 %okb.ugt, ptr @n.b_ugt_129)
  %s.ugt = call i32 @s_ugt_129(ptr %pa, i129 %b, i32 3, i32 5)
  %ws.ugt = select i1 %bt.ugt, i32 3, i32 5
  %oks.ugt = icmp eq i32 %s.ugt, %ws.ugt
  call void @check(i1 %oks.ugt, ptr @n.s_ugt_129)
  %po.ugt = alloca i129
  %m.ugt = call i32 @m_ugt_129(i129 %a, i129 %b, ptr %po.ugt)
  %zm.ugt = add i32 %e.ugt, %wb.ugt
  %okm.ugt = icmp eq i32 %m.ugt, %zm.ugt
  %o.ugt = load i129, ptr %po.ugt
  %wo.ugt = select i1 %bt.ugt, i129 %a, i129 %b
  %oko.ugt = icmp eq i129 %o.ugt, %wo.ugt
  %okmo.ugt = and i1 %okm.ugt, %oko.ugt
  call void @check(i1 %okmo.ugt, ptr @n.m_ugt_129)
  %x0.ugt = call i32 @x_ugt_129(ptr %pa, ptr %pb, i32 0)
  %x1.ugt = call i32 @x_ugt_129(ptr %pa, ptr %pb, i32 1)
  %ok0.ugt = icmp eq i32 %x0.ugt, 1000
  %wx.ugt = select i1 %bt.ugt, i32 101, i32 0
  %ok1.ugt = icmp eq i32 %x1.ugt, %wx.ugt
  %okx.ugt = and i1 %ok0.ugt, %ok1.ugt
  call void @check(i1 %okx.ugt, ptr @n.x_ugt_129)
  %pe.uge = getelementptr [77 x i32], ptr @e.uge.129, i32 0, i32 %k
  %e.uge = load i32, ptr %pe.uge
  %v.uge = call i32 @v_uge_129(i129 %a, i129 %b)
  %okv.uge = icmp eq i32 %v.uge, %e.uge
  call void @check(i1 %okv.uge, ptr @n.v_uge_129)
  %b.uge = call i32 @b_uge_129(ptr %pa, ptr %pb)
  %bt.uge = icmp eq i32 %e.uge, 1
  %wb.uge = select i1 %bt.uge, i32 7, i32 11
  %okb.uge = icmp eq i32 %b.uge, %wb.uge
  call void @check(i1 %okb.uge, ptr @n.b_uge_129)
  %s.uge = call i32 @s_uge_129(ptr %pa, i129 %b, i32 3, i32 5)
  %ws.uge = select i1 %bt.uge, i32 3, i32 5
  %oks.uge = icmp eq i32 %s.uge, %ws.uge
  call void @check(i1 %oks.uge, ptr @n.s_uge_129)
  %po.uge = alloca i129
  %m.uge = call i32 @m_uge_129(i129 %a, i129 %b, ptr %po.uge)
  %zm.uge = add i32 %e.uge, %wb.uge
  %okm.uge = icmp eq i32 %m.uge, %zm.uge
  %o.uge = load i129, ptr %po.uge
  %wo.uge = select i1 %bt.uge, i129 %a, i129 %b
  %oko.uge = icmp eq i129 %o.uge, %wo.uge
  %okmo.uge = and i1 %okm.uge, %oko.uge
  call void @check(i1 %okmo.uge, ptr @n.m_uge_129)
  %x0.uge = call i32 @x_uge_129(ptr %pa, ptr %pb, i32 0)
  %x1.uge = call i32 @x_uge_129(ptr %pa, ptr %pb, i32 1)
  %ok0.uge = icmp eq i32 %x0.uge, 1000
  %wx.uge = select i1 %bt.uge, i32 101, i32 0
  %ok1.uge = icmp eq i32 %x1.uge, %wx.uge
  %okx.uge = and i1 %ok0.uge, %ok1.uge
  call void @check(i1 %okx.uge, ptr @n.x_uge_129)
  %pe.slt = getelementptr [77 x i32], ptr @e.slt.129, i32 0, i32 %k
  %e.slt = load i32, ptr %pe.slt
  %v.slt = call i32 @v_slt_129(i129 %a, i129 %b)
  %okv.slt = icmp eq i32 %v.slt, %e.slt
  call void @check(i1 %okv.slt, ptr @n.v_slt_129)
  %b.slt = call i32 @b_slt_129(ptr %pa, ptr %pb)
  %bt.slt = icmp eq i32 %e.slt, 1
  %wb.slt = select i1 %bt.slt, i32 7, i32 11
  %okb.slt = icmp eq i32 %b.slt, %wb.slt
  call void @check(i1 %okb.slt, ptr @n.b_slt_129)
  %s.slt = call i32 @s_slt_129(ptr %pa, i129 %b, i32 3, i32 5)
  %ws.slt = select i1 %bt.slt, i32 3, i32 5
  %oks.slt = icmp eq i32 %s.slt, %ws.slt
  call void @check(i1 %oks.slt, ptr @n.s_slt_129)
  %po.slt = alloca i129
  %m.slt = call i32 @m_slt_129(i129 %a, i129 %b, ptr %po.slt)
  %zm.slt = add i32 %e.slt, %wb.slt
  %okm.slt = icmp eq i32 %m.slt, %zm.slt
  %o.slt = load i129, ptr %po.slt
  %wo.slt = select i1 %bt.slt, i129 %a, i129 %b
  %oko.slt = icmp eq i129 %o.slt, %wo.slt
  %okmo.slt = and i1 %okm.slt, %oko.slt
  call void @check(i1 %okmo.slt, ptr @n.m_slt_129)
  %x0.slt = call i32 @x_slt_129(ptr %pa, ptr %pb, i32 0)
  %x1.slt = call i32 @x_slt_129(ptr %pa, ptr %pb, i32 1)
  %ok0.slt = icmp eq i32 %x0.slt, 1000
  %wx.slt = select i1 %bt.slt, i32 101, i32 0
  %ok1.slt = icmp eq i32 %x1.slt, %wx.slt
  %okx.slt = and i1 %ok0.slt, %ok1.slt
  call void @check(i1 %okx.slt, ptr @n.x_slt_129)
  %pe.sle = getelementptr [77 x i32], ptr @e.sle.129, i32 0, i32 %k
  %e.sle = load i32, ptr %pe.sle
  %v.sle = call i32 @v_sle_129(i129 %a, i129 %b)
  %okv.sle = icmp eq i32 %v.sle, %e.sle
  call void @check(i1 %okv.sle, ptr @n.v_sle_129)
  %b.sle = call i32 @b_sle_129(ptr %pa, ptr %pb)
  %bt.sle = icmp eq i32 %e.sle, 1
  %wb.sle = select i1 %bt.sle, i32 7, i32 11
  %okb.sle = icmp eq i32 %b.sle, %wb.sle
  call void @check(i1 %okb.sle, ptr @n.b_sle_129)
  %s.sle = call i32 @s_sle_129(ptr %pa, i129 %b, i32 3, i32 5)
  %ws.sle = select i1 %bt.sle, i32 3, i32 5
  %oks.sle = icmp eq i32 %s.sle, %ws.sle
  call void @check(i1 %oks.sle, ptr @n.s_sle_129)
  %po.sle = alloca i129
  %m.sle = call i32 @m_sle_129(i129 %a, i129 %b, ptr %po.sle)
  %zm.sle = add i32 %e.sle, %wb.sle
  %okm.sle = icmp eq i32 %m.sle, %zm.sle
  %o.sle = load i129, ptr %po.sle
  %wo.sle = select i1 %bt.sle, i129 %a, i129 %b
  %oko.sle = icmp eq i129 %o.sle, %wo.sle
  %okmo.sle = and i1 %okm.sle, %oko.sle
  call void @check(i1 %okmo.sle, ptr @n.m_sle_129)
  %x0.sle = call i32 @x_sle_129(ptr %pa, ptr %pb, i32 0)
  %x1.sle = call i32 @x_sle_129(ptr %pa, ptr %pb, i32 1)
  %ok0.sle = icmp eq i32 %x0.sle, 1000
  %wx.sle = select i1 %bt.sle, i32 101, i32 0
  %ok1.sle = icmp eq i32 %x1.sle, %wx.sle
  %okx.sle = and i1 %ok0.sle, %ok1.sle
  call void @check(i1 %okx.sle, ptr @n.x_sle_129)
  %pe.sgt = getelementptr [77 x i32], ptr @e.sgt.129, i32 0, i32 %k
  %e.sgt = load i32, ptr %pe.sgt
  %v.sgt = call i32 @v_sgt_129(i129 %a, i129 %b)
  %okv.sgt = icmp eq i32 %v.sgt, %e.sgt
  call void @check(i1 %okv.sgt, ptr @n.v_sgt_129)
  %b.sgt = call i32 @b_sgt_129(ptr %pa, ptr %pb)
  %bt.sgt = icmp eq i32 %e.sgt, 1
  %wb.sgt = select i1 %bt.sgt, i32 7, i32 11
  %okb.sgt = icmp eq i32 %b.sgt, %wb.sgt
  call void @check(i1 %okb.sgt, ptr @n.b_sgt_129)
  %s.sgt = call i32 @s_sgt_129(ptr %pa, i129 %b, i32 3, i32 5)
  %ws.sgt = select i1 %bt.sgt, i32 3, i32 5
  %oks.sgt = icmp eq i32 %s.sgt, %ws.sgt
  call void @check(i1 %oks.sgt, ptr @n.s_sgt_129)
  %po.sgt = alloca i129
  %m.sgt = call i32 @m_sgt_129(i129 %a, i129 %b, ptr %po.sgt)
  %zm.sgt = add i32 %e.sgt, %wb.sgt
  %okm.sgt = icmp eq i32 %m.sgt, %zm.sgt
  %o.sgt = load i129, ptr %po.sgt
  %wo.sgt = select i1 %bt.sgt, i129 %a, i129 %b
  %oko.sgt = icmp eq i129 %o.sgt, %wo.sgt
  %okmo.sgt = and i1 %okm.sgt, %oko.sgt
  call void @check(i1 %okmo.sgt, ptr @n.m_sgt_129)
  %x0.sgt = call i32 @x_sgt_129(ptr %pa, ptr %pb, i32 0)
  %x1.sgt = call i32 @x_sgt_129(ptr %pa, ptr %pb, i32 1)
  %ok0.sgt = icmp eq i32 %x0.sgt, 1000
  %wx.sgt = select i1 %bt.sgt, i32 101, i32 0
  %ok1.sgt = icmp eq i32 %x1.sgt, %wx.sgt
  %okx.sgt = and i1 %ok0.sgt, %ok1.sgt
  call void @check(i1 %okx.sgt, ptr @n.x_sgt_129)
  %pe.sge = getelementptr [77 x i32], ptr @e.sge.129, i32 0, i32 %k
  %e.sge = load i32, ptr %pe.sge
  %v.sge = call i32 @v_sge_129(i129 %a, i129 %b)
  %okv.sge = icmp eq i32 %v.sge, %e.sge
  call void @check(i1 %okv.sge, ptr @n.v_sge_129)
  %b.sge = call i32 @b_sge_129(ptr %pa, ptr %pb)
  %bt.sge = icmp eq i32 %e.sge, 1
  %wb.sge = select i1 %bt.sge, i32 7, i32 11
  %okb.sge = icmp eq i32 %b.sge, %wb.sge
  call void @check(i1 %okb.sge, ptr @n.b_sge_129)
  %s.sge = call i32 @s_sge_129(ptr %pa, i129 %b, i32 3, i32 5)
  %ws.sge = select i1 %bt.sge, i32 3, i32 5
  %oks.sge = icmp eq i32 %s.sge, %ws.sge
  call void @check(i1 %oks.sge, ptr @n.s_sge_129)
  %po.sge = alloca i129
  %m.sge = call i32 @m_sge_129(i129 %a, i129 %b, ptr %po.sge)
  %zm.sge = add i32 %e.sge, %wb.sge
  %okm.sge = icmp eq i32 %m.sge, %zm.sge
  %o.sge = load i129, ptr %po.sge
  %wo.sge = select i1 %bt.sge, i129 %a, i129 %b
  %oko.sge = icmp eq i129 %o.sge, %wo.sge
  %okmo.sge = and i1 %okm.sge, %oko.sge
  call void @check(i1 %okmo.sge, ptr @n.m_sge_129)
  %x0.sge = call i32 @x_sge_129(ptr %pa, ptr %pb, i32 0)
  %x1.sge = call i32 @x_sge_129(ptr %pa, ptr %pb, i32 1)
  %ok0.sge = icmp eq i32 %x0.sge, 1000
  %wx.sge = select i1 %bt.sge, i32 101, i32 0
  %ok1.sge = icmp eq i32 %x1.sge, %wx.sge
  %okx.sge = and i1 %ok0.sge, %ok1.sge
  call void @check(i1 %okx.sge, ptr @n.x_sge_129)
  ret void
}

; Pair %k at 192 bits.
define internal void @width192(i32 %k) {
entry:
  %pa.A = getelementptr [77 x i256], ptr @A, i32 0, i32 %k
  %pb.B = getelementptr [77 x i256], ptr @B, i32 0, i32 %k
  %A = load i256, ptr %pa.A
  %B = load i256, ptr %pb.B
  %a = trunc i256 %A to i192
  %b = trunc i256 %B to i192
  %pa = alloca i192
  %pb = alloca i192
  store i192 %a, ptr %pa
  store i192 %b, ptr %pb
  %pe.eq = getelementptr [77 x i32], ptr @e.eq.192, i32 0, i32 %k
  %e.eq = load i32, ptr %pe.eq
  %v.eq = call i32 @v_eq_192(i192 %a, i192 %b)
  %okv.eq = icmp eq i32 %v.eq, %e.eq
  call void @check(i1 %okv.eq, ptr @n.v_eq_192)
  %b.eq = call i32 @b_eq_192(ptr %pa, ptr %pb)
  %bt.eq = icmp eq i32 %e.eq, 1
  %wb.eq = select i1 %bt.eq, i32 7, i32 11
  %okb.eq = icmp eq i32 %b.eq, %wb.eq
  call void @check(i1 %okb.eq, ptr @n.b_eq_192)
  %s.eq = call i32 @s_eq_192(ptr %pa, i192 %b, i32 3, i32 5)
  %ws.eq = select i1 %bt.eq, i32 3, i32 5
  %oks.eq = icmp eq i32 %s.eq, %ws.eq
  call void @check(i1 %oks.eq, ptr @n.s_eq_192)
  %po.eq = alloca i192
  %m.eq = call i32 @m_eq_192(i192 %a, i192 %b, ptr %po.eq)
  %zm.eq = add i32 %e.eq, %wb.eq
  %okm.eq = icmp eq i32 %m.eq, %zm.eq
  %o.eq = load i192, ptr %po.eq
  %wo.eq = select i1 %bt.eq, i192 %a, i192 %b
  %oko.eq = icmp eq i192 %o.eq, %wo.eq
  %okmo.eq = and i1 %okm.eq, %oko.eq
  call void @check(i1 %okmo.eq, ptr @n.m_eq_192)
  %x0.eq = call i32 @x_eq_192(ptr %pa, ptr %pb, i32 0)
  %x1.eq = call i32 @x_eq_192(ptr %pa, ptr %pb, i32 1)
  %ok0.eq = icmp eq i32 %x0.eq, 1000
  %wx.eq = select i1 %bt.eq, i32 101, i32 0
  %ok1.eq = icmp eq i32 %x1.eq, %wx.eq
  %okx.eq = and i1 %ok0.eq, %ok1.eq
  call void @check(i1 %okx.eq, ptr @n.x_eq_192)
  %pe.ne = getelementptr [77 x i32], ptr @e.ne.192, i32 0, i32 %k
  %e.ne = load i32, ptr %pe.ne
  %v.ne = call i32 @v_ne_192(i192 %a, i192 %b)
  %okv.ne = icmp eq i32 %v.ne, %e.ne
  call void @check(i1 %okv.ne, ptr @n.v_ne_192)
  %b.ne = call i32 @b_ne_192(ptr %pa, ptr %pb)
  %bt.ne = icmp eq i32 %e.ne, 1
  %wb.ne = select i1 %bt.ne, i32 7, i32 11
  %okb.ne = icmp eq i32 %b.ne, %wb.ne
  call void @check(i1 %okb.ne, ptr @n.b_ne_192)
  %s.ne = call i32 @s_ne_192(ptr %pa, i192 %b, i32 3, i32 5)
  %ws.ne = select i1 %bt.ne, i32 3, i32 5
  %oks.ne = icmp eq i32 %s.ne, %ws.ne
  call void @check(i1 %oks.ne, ptr @n.s_ne_192)
  %po.ne = alloca i192
  %m.ne = call i32 @m_ne_192(i192 %a, i192 %b, ptr %po.ne)
  %zm.ne = add i32 %e.ne, %wb.ne
  %okm.ne = icmp eq i32 %m.ne, %zm.ne
  %o.ne = load i192, ptr %po.ne
  %wo.ne = select i1 %bt.ne, i192 %a, i192 %b
  %oko.ne = icmp eq i192 %o.ne, %wo.ne
  %okmo.ne = and i1 %okm.ne, %oko.ne
  call void @check(i1 %okmo.ne, ptr @n.m_ne_192)
  %x0.ne = call i32 @x_ne_192(ptr %pa, ptr %pb, i32 0)
  %x1.ne = call i32 @x_ne_192(ptr %pa, ptr %pb, i32 1)
  %ok0.ne = icmp eq i32 %x0.ne, 1000
  %wx.ne = select i1 %bt.ne, i32 101, i32 0
  %ok1.ne = icmp eq i32 %x1.ne, %wx.ne
  %okx.ne = and i1 %ok0.ne, %ok1.ne
  call void @check(i1 %okx.ne, ptr @n.x_ne_192)
  %pe.ult = getelementptr [77 x i32], ptr @e.ult.192, i32 0, i32 %k
  %e.ult = load i32, ptr %pe.ult
  %v.ult = call i32 @v_ult_192(i192 %a, i192 %b)
  %okv.ult = icmp eq i32 %v.ult, %e.ult
  call void @check(i1 %okv.ult, ptr @n.v_ult_192)
  %b.ult = call i32 @b_ult_192(ptr %pa, ptr %pb)
  %bt.ult = icmp eq i32 %e.ult, 1
  %wb.ult = select i1 %bt.ult, i32 7, i32 11
  %okb.ult = icmp eq i32 %b.ult, %wb.ult
  call void @check(i1 %okb.ult, ptr @n.b_ult_192)
  %s.ult = call i32 @s_ult_192(ptr %pa, i192 %b, i32 3, i32 5)
  %ws.ult = select i1 %bt.ult, i32 3, i32 5
  %oks.ult = icmp eq i32 %s.ult, %ws.ult
  call void @check(i1 %oks.ult, ptr @n.s_ult_192)
  %po.ult = alloca i192
  %m.ult = call i32 @m_ult_192(i192 %a, i192 %b, ptr %po.ult)
  %zm.ult = add i32 %e.ult, %wb.ult
  %okm.ult = icmp eq i32 %m.ult, %zm.ult
  %o.ult = load i192, ptr %po.ult
  %wo.ult = select i1 %bt.ult, i192 %a, i192 %b
  %oko.ult = icmp eq i192 %o.ult, %wo.ult
  %okmo.ult = and i1 %okm.ult, %oko.ult
  call void @check(i1 %okmo.ult, ptr @n.m_ult_192)
  %x0.ult = call i32 @x_ult_192(ptr %pa, ptr %pb, i32 0)
  %x1.ult = call i32 @x_ult_192(ptr %pa, ptr %pb, i32 1)
  %ok0.ult = icmp eq i32 %x0.ult, 1000
  %wx.ult = select i1 %bt.ult, i32 101, i32 0
  %ok1.ult = icmp eq i32 %x1.ult, %wx.ult
  %okx.ult = and i1 %ok0.ult, %ok1.ult
  call void @check(i1 %okx.ult, ptr @n.x_ult_192)
  %pe.ule = getelementptr [77 x i32], ptr @e.ule.192, i32 0, i32 %k
  %e.ule = load i32, ptr %pe.ule
  %v.ule = call i32 @v_ule_192(i192 %a, i192 %b)
  %okv.ule = icmp eq i32 %v.ule, %e.ule
  call void @check(i1 %okv.ule, ptr @n.v_ule_192)
  %b.ule = call i32 @b_ule_192(ptr %pa, ptr %pb)
  %bt.ule = icmp eq i32 %e.ule, 1
  %wb.ule = select i1 %bt.ule, i32 7, i32 11
  %okb.ule = icmp eq i32 %b.ule, %wb.ule
  call void @check(i1 %okb.ule, ptr @n.b_ule_192)
  %s.ule = call i32 @s_ule_192(ptr %pa, i192 %b, i32 3, i32 5)
  %ws.ule = select i1 %bt.ule, i32 3, i32 5
  %oks.ule = icmp eq i32 %s.ule, %ws.ule
  call void @check(i1 %oks.ule, ptr @n.s_ule_192)
  %po.ule = alloca i192
  %m.ule = call i32 @m_ule_192(i192 %a, i192 %b, ptr %po.ule)
  %zm.ule = add i32 %e.ule, %wb.ule
  %okm.ule = icmp eq i32 %m.ule, %zm.ule
  %o.ule = load i192, ptr %po.ule
  %wo.ule = select i1 %bt.ule, i192 %a, i192 %b
  %oko.ule = icmp eq i192 %o.ule, %wo.ule
  %okmo.ule = and i1 %okm.ule, %oko.ule
  call void @check(i1 %okmo.ule, ptr @n.m_ule_192)
  %x0.ule = call i32 @x_ule_192(ptr %pa, ptr %pb, i32 0)
  %x1.ule = call i32 @x_ule_192(ptr %pa, ptr %pb, i32 1)
  %ok0.ule = icmp eq i32 %x0.ule, 1000
  %wx.ule = select i1 %bt.ule, i32 101, i32 0
  %ok1.ule = icmp eq i32 %x1.ule, %wx.ule
  %okx.ule = and i1 %ok0.ule, %ok1.ule
  call void @check(i1 %okx.ule, ptr @n.x_ule_192)
  %pe.ugt = getelementptr [77 x i32], ptr @e.ugt.192, i32 0, i32 %k
  %e.ugt = load i32, ptr %pe.ugt
  %v.ugt = call i32 @v_ugt_192(i192 %a, i192 %b)
  %okv.ugt = icmp eq i32 %v.ugt, %e.ugt
  call void @check(i1 %okv.ugt, ptr @n.v_ugt_192)
  %b.ugt = call i32 @b_ugt_192(ptr %pa, ptr %pb)
  %bt.ugt = icmp eq i32 %e.ugt, 1
  %wb.ugt = select i1 %bt.ugt, i32 7, i32 11
  %okb.ugt = icmp eq i32 %b.ugt, %wb.ugt
  call void @check(i1 %okb.ugt, ptr @n.b_ugt_192)
  %s.ugt = call i32 @s_ugt_192(ptr %pa, i192 %b, i32 3, i32 5)
  %ws.ugt = select i1 %bt.ugt, i32 3, i32 5
  %oks.ugt = icmp eq i32 %s.ugt, %ws.ugt
  call void @check(i1 %oks.ugt, ptr @n.s_ugt_192)
  %po.ugt = alloca i192
  %m.ugt = call i32 @m_ugt_192(i192 %a, i192 %b, ptr %po.ugt)
  %zm.ugt = add i32 %e.ugt, %wb.ugt
  %okm.ugt = icmp eq i32 %m.ugt, %zm.ugt
  %o.ugt = load i192, ptr %po.ugt
  %wo.ugt = select i1 %bt.ugt, i192 %a, i192 %b
  %oko.ugt = icmp eq i192 %o.ugt, %wo.ugt
  %okmo.ugt = and i1 %okm.ugt, %oko.ugt
  call void @check(i1 %okmo.ugt, ptr @n.m_ugt_192)
  %x0.ugt = call i32 @x_ugt_192(ptr %pa, ptr %pb, i32 0)
  %x1.ugt = call i32 @x_ugt_192(ptr %pa, ptr %pb, i32 1)
  %ok0.ugt = icmp eq i32 %x0.ugt, 1000
  %wx.ugt = select i1 %bt.ugt, i32 101, i32 0
  %ok1.ugt = icmp eq i32 %x1.ugt, %wx.ugt
  %okx.ugt = and i1 %ok0.ugt, %ok1.ugt
  call void @check(i1 %okx.ugt, ptr @n.x_ugt_192)
  %pe.uge = getelementptr [77 x i32], ptr @e.uge.192, i32 0, i32 %k
  %e.uge = load i32, ptr %pe.uge
  %v.uge = call i32 @v_uge_192(i192 %a, i192 %b)
  %okv.uge = icmp eq i32 %v.uge, %e.uge
  call void @check(i1 %okv.uge, ptr @n.v_uge_192)
  %b.uge = call i32 @b_uge_192(ptr %pa, ptr %pb)
  %bt.uge = icmp eq i32 %e.uge, 1
  %wb.uge = select i1 %bt.uge, i32 7, i32 11
  %okb.uge = icmp eq i32 %b.uge, %wb.uge
  call void @check(i1 %okb.uge, ptr @n.b_uge_192)
  %s.uge = call i32 @s_uge_192(ptr %pa, i192 %b, i32 3, i32 5)
  %ws.uge = select i1 %bt.uge, i32 3, i32 5
  %oks.uge = icmp eq i32 %s.uge, %ws.uge
  call void @check(i1 %oks.uge, ptr @n.s_uge_192)
  %po.uge = alloca i192
  %m.uge = call i32 @m_uge_192(i192 %a, i192 %b, ptr %po.uge)
  %zm.uge = add i32 %e.uge, %wb.uge
  %okm.uge = icmp eq i32 %m.uge, %zm.uge
  %o.uge = load i192, ptr %po.uge
  %wo.uge = select i1 %bt.uge, i192 %a, i192 %b
  %oko.uge = icmp eq i192 %o.uge, %wo.uge
  %okmo.uge = and i1 %okm.uge, %oko.uge
  call void @check(i1 %okmo.uge, ptr @n.m_uge_192)
  %x0.uge = call i32 @x_uge_192(ptr %pa, ptr %pb, i32 0)
  %x1.uge = call i32 @x_uge_192(ptr %pa, ptr %pb, i32 1)
  %ok0.uge = icmp eq i32 %x0.uge, 1000
  %wx.uge = select i1 %bt.uge, i32 101, i32 0
  %ok1.uge = icmp eq i32 %x1.uge, %wx.uge
  %okx.uge = and i1 %ok0.uge, %ok1.uge
  call void @check(i1 %okx.uge, ptr @n.x_uge_192)
  %pe.slt = getelementptr [77 x i32], ptr @e.slt.192, i32 0, i32 %k
  %e.slt = load i32, ptr %pe.slt
  %v.slt = call i32 @v_slt_192(i192 %a, i192 %b)
  %okv.slt = icmp eq i32 %v.slt, %e.slt
  call void @check(i1 %okv.slt, ptr @n.v_slt_192)
  %b.slt = call i32 @b_slt_192(ptr %pa, ptr %pb)
  %bt.slt = icmp eq i32 %e.slt, 1
  %wb.slt = select i1 %bt.slt, i32 7, i32 11
  %okb.slt = icmp eq i32 %b.slt, %wb.slt
  call void @check(i1 %okb.slt, ptr @n.b_slt_192)
  %s.slt = call i32 @s_slt_192(ptr %pa, i192 %b, i32 3, i32 5)
  %ws.slt = select i1 %bt.slt, i32 3, i32 5
  %oks.slt = icmp eq i32 %s.slt, %ws.slt
  call void @check(i1 %oks.slt, ptr @n.s_slt_192)
  %po.slt = alloca i192
  %m.slt = call i32 @m_slt_192(i192 %a, i192 %b, ptr %po.slt)
  %zm.slt = add i32 %e.slt, %wb.slt
  %okm.slt = icmp eq i32 %m.slt, %zm.slt
  %o.slt = load i192, ptr %po.slt
  %wo.slt = select i1 %bt.slt, i192 %a, i192 %b
  %oko.slt = icmp eq i192 %o.slt, %wo.slt
  %okmo.slt = and i1 %okm.slt, %oko.slt
  call void @check(i1 %okmo.slt, ptr @n.m_slt_192)
  %x0.slt = call i32 @x_slt_192(ptr %pa, ptr %pb, i32 0)
  %x1.slt = call i32 @x_slt_192(ptr %pa, ptr %pb, i32 1)
  %ok0.slt = icmp eq i32 %x0.slt, 1000
  %wx.slt = select i1 %bt.slt, i32 101, i32 0
  %ok1.slt = icmp eq i32 %x1.slt, %wx.slt
  %okx.slt = and i1 %ok0.slt, %ok1.slt
  call void @check(i1 %okx.slt, ptr @n.x_slt_192)
  %pe.sle = getelementptr [77 x i32], ptr @e.sle.192, i32 0, i32 %k
  %e.sle = load i32, ptr %pe.sle
  %v.sle = call i32 @v_sle_192(i192 %a, i192 %b)
  %okv.sle = icmp eq i32 %v.sle, %e.sle
  call void @check(i1 %okv.sle, ptr @n.v_sle_192)
  %b.sle = call i32 @b_sle_192(ptr %pa, ptr %pb)
  %bt.sle = icmp eq i32 %e.sle, 1
  %wb.sle = select i1 %bt.sle, i32 7, i32 11
  %okb.sle = icmp eq i32 %b.sle, %wb.sle
  call void @check(i1 %okb.sle, ptr @n.b_sle_192)
  %s.sle = call i32 @s_sle_192(ptr %pa, i192 %b, i32 3, i32 5)
  %ws.sle = select i1 %bt.sle, i32 3, i32 5
  %oks.sle = icmp eq i32 %s.sle, %ws.sle
  call void @check(i1 %oks.sle, ptr @n.s_sle_192)
  %po.sle = alloca i192
  %m.sle = call i32 @m_sle_192(i192 %a, i192 %b, ptr %po.sle)
  %zm.sle = add i32 %e.sle, %wb.sle
  %okm.sle = icmp eq i32 %m.sle, %zm.sle
  %o.sle = load i192, ptr %po.sle
  %wo.sle = select i1 %bt.sle, i192 %a, i192 %b
  %oko.sle = icmp eq i192 %o.sle, %wo.sle
  %okmo.sle = and i1 %okm.sle, %oko.sle
  call void @check(i1 %okmo.sle, ptr @n.m_sle_192)
  %x0.sle = call i32 @x_sle_192(ptr %pa, ptr %pb, i32 0)
  %x1.sle = call i32 @x_sle_192(ptr %pa, ptr %pb, i32 1)
  %ok0.sle = icmp eq i32 %x0.sle, 1000
  %wx.sle = select i1 %bt.sle, i32 101, i32 0
  %ok1.sle = icmp eq i32 %x1.sle, %wx.sle
  %okx.sle = and i1 %ok0.sle, %ok1.sle
  call void @check(i1 %okx.sle, ptr @n.x_sle_192)
  %pe.sgt = getelementptr [77 x i32], ptr @e.sgt.192, i32 0, i32 %k
  %e.sgt = load i32, ptr %pe.sgt
  %v.sgt = call i32 @v_sgt_192(i192 %a, i192 %b)
  %okv.sgt = icmp eq i32 %v.sgt, %e.sgt
  call void @check(i1 %okv.sgt, ptr @n.v_sgt_192)
  %b.sgt = call i32 @b_sgt_192(ptr %pa, ptr %pb)
  %bt.sgt = icmp eq i32 %e.sgt, 1
  %wb.sgt = select i1 %bt.sgt, i32 7, i32 11
  %okb.sgt = icmp eq i32 %b.sgt, %wb.sgt
  call void @check(i1 %okb.sgt, ptr @n.b_sgt_192)
  %s.sgt = call i32 @s_sgt_192(ptr %pa, i192 %b, i32 3, i32 5)
  %ws.sgt = select i1 %bt.sgt, i32 3, i32 5
  %oks.sgt = icmp eq i32 %s.sgt, %ws.sgt
  call void @check(i1 %oks.sgt, ptr @n.s_sgt_192)
  %po.sgt = alloca i192
  %m.sgt = call i32 @m_sgt_192(i192 %a, i192 %b, ptr %po.sgt)
  %zm.sgt = add i32 %e.sgt, %wb.sgt
  %okm.sgt = icmp eq i32 %m.sgt, %zm.sgt
  %o.sgt = load i192, ptr %po.sgt
  %wo.sgt = select i1 %bt.sgt, i192 %a, i192 %b
  %oko.sgt = icmp eq i192 %o.sgt, %wo.sgt
  %okmo.sgt = and i1 %okm.sgt, %oko.sgt
  call void @check(i1 %okmo.sgt, ptr @n.m_sgt_192)
  %x0.sgt = call i32 @x_sgt_192(ptr %pa, ptr %pb, i32 0)
  %x1.sgt = call i32 @x_sgt_192(ptr %pa, ptr %pb, i32 1)
  %ok0.sgt = icmp eq i32 %x0.sgt, 1000
  %wx.sgt = select i1 %bt.sgt, i32 101, i32 0
  %ok1.sgt = icmp eq i32 %x1.sgt, %wx.sgt
  %okx.sgt = and i1 %ok0.sgt, %ok1.sgt
  call void @check(i1 %okx.sgt, ptr @n.x_sgt_192)
  %pe.sge = getelementptr [77 x i32], ptr @e.sge.192, i32 0, i32 %k
  %e.sge = load i32, ptr %pe.sge
  %v.sge = call i32 @v_sge_192(i192 %a, i192 %b)
  %okv.sge = icmp eq i32 %v.sge, %e.sge
  call void @check(i1 %okv.sge, ptr @n.v_sge_192)
  %b.sge = call i32 @b_sge_192(ptr %pa, ptr %pb)
  %bt.sge = icmp eq i32 %e.sge, 1
  %wb.sge = select i1 %bt.sge, i32 7, i32 11
  %okb.sge = icmp eq i32 %b.sge, %wb.sge
  call void @check(i1 %okb.sge, ptr @n.b_sge_192)
  %s.sge = call i32 @s_sge_192(ptr %pa, i192 %b, i32 3, i32 5)
  %ws.sge = select i1 %bt.sge, i32 3, i32 5
  %oks.sge = icmp eq i32 %s.sge, %ws.sge
  call void @check(i1 %oks.sge, ptr @n.s_sge_192)
  %po.sge = alloca i192
  %m.sge = call i32 @m_sge_192(i192 %a, i192 %b, ptr %po.sge)
  %zm.sge = add i32 %e.sge, %wb.sge
  %okm.sge = icmp eq i32 %m.sge, %zm.sge
  %o.sge = load i192, ptr %po.sge
  %wo.sge = select i1 %bt.sge, i192 %a, i192 %b
  %oko.sge = icmp eq i192 %o.sge, %wo.sge
  %okmo.sge = and i1 %okm.sge, %oko.sge
  call void @check(i1 %okmo.sge, ptr @n.m_sge_192)
  %x0.sge = call i32 @x_sge_192(ptr %pa, ptr %pb, i32 0)
  %x1.sge = call i32 @x_sge_192(ptr %pa, ptr %pb, i32 1)
  %ok0.sge = icmp eq i32 %x0.sge, 1000
  %wx.sge = select i1 %bt.sge, i32 101, i32 0
  %ok1.sge = icmp eq i32 %x1.sge, %wx.sge
  %okx.sge = and i1 %ok0.sge, %ok1.sge
  call void @check(i1 %okx.sge, ptr @n.x_sge_192)
  ret void
}

; Pair %k at 256 bits.
define internal void @width256(i32 %k) {
entry:
  %pa.A = getelementptr [77 x i256], ptr @A, i32 0, i32 %k
  %pb.B = getelementptr [77 x i256], ptr @B, i32 0, i32 %k
  %A = load i256, ptr %pa.A
  %B = load i256, ptr %pb.B
  %a = freeze i256 %A
  %b = freeze i256 %B
  %pa = alloca i256
  %pb = alloca i256
  store i256 %a, ptr %pa
  store i256 %b, ptr %pb
  %pe.eq = getelementptr [77 x i32], ptr @e.eq.256, i32 0, i32 %k
  %e.eq = load i32, ptr %pe.eq
  %v.eq = call i32 @v_eq_256(i256 %a, i256 %b)
  %okv.eq = icmp eq i32 %v.eq, %e.eq
  call void @check(i1 %okv.eq, ptr @n.v_eq_256)
  %b.eq = call i32 @b_eq_256(ptr %pa, ptr %pb)
  %bt.eq = icmp eq i32 %e.eq, 1
  %wb.eq = select i1 %bt.eq, i32 7, i32 11
  %okb.eq = icmp eq i32 %b.eq, %wb.eq
  call void @check(i1 %okb.eq, ptr @n.b_eq_256)
  %s.eq = call i32 @s_eq_256(ptr %pa, i256 %b, i32 3, i32 5)
  %ws.eq = select i1 %bt.eq, i32 3, i32 5
  %oks.eq = icmp eq i32 %s.eq, %ws.eq
  call void @check(i1 %oks.eq, ptr @n.s_eq_256)
  %po.eq = alloca i256
  %m.eq = call i32 @m_eq_256(i256 %a, i256 %b, ptr %po.eq)
  %zm.eq = add i32 %e.eq, %wb.eq
  %okm.eq = icmp eq i32 %m.eq, %zm.eq
  %o.eq = load i256, ptr %po.eq
  %wo.eq = select i1 %bt.eq, i256 %a, i256 %b
  %oko.eq = icmp eq i256 %o.eq, %wo.eq
  %okmo.eq = and i1 %okm.eq, %oko.eq
  call void @check(i1 %okmo.eq, ptr @n.m_eq_256)
  %x0.eq = call i32 @x_eq_256(ptr %pa, ptr %pb, i32 0)
  %x1.eq = call i32 @x_eq_256(ptr %pa, ptr %pb, i32 1)
  %ok0.eq = icmp eq i32 %x0.eq, 1000
  %wx.eq = select i1 %bt.eq, i32 101, i32 0
  %ok1.eq = icmp eq i32 %x1.eq, %wx.eq
  %okx.eq = and i1 %ok0.eq, %ok1.eq
  call void @check(i1 %okx.eq, ptr @n.x_eq_256)
  %pe.ne = getelementptr [77 x i32], ptr @e.ne.256, i32 0, i32 %k
  %e.ne = load i32, ptr %pe.ne
  %v.ne = call i32 @v_ne_256(i256 %a, i256 %b)
  %okv.ne = icmp eq i32 %v.ne, %e.ne
  call void @check(i1 %okv.ne, ptr @n.v_ne_256)
  %b.ne = call i32 @b_ne_256(ptr %pa, ptr %pb)
  %bt.ne = icmp eq i32 %e.ne, 1
  %wb.ne = select i1 %bt.ne, i32 7, i32 11
  %okb.ne = icmp eq i32 %b.ne, %wb.ne
  call void @check(i1 %okb.ne, ptr @n.b_ne_256)
  %s.ne = call i32 @s_ne_256(ptr %pa, i256 %b, i32 3, i32 5)
  %ws.ne = select i1 %bt.ne, i32 3, i32 5
  %oks.ne = icmp eq i32 %s.ne, %ws.ne
  call void @check(i1 %oks.ne, ptr @n.s_ne_256)
  %po.ne = alloca i256
  %m.ne = call i32 @m_ne_256(i256 %a, i256 %b, ptr %po.ne)
  %zm.ne = add i32 %e.ne, %wb.ne
  %okm.ne = icmp eq i32 %m.ne, %zm.ne
  %o.ne = load i256, ptr %po.ne
  %wo.ne = select i1 %bt.ne, i256 %a, i256 %b
  %oko.ne = icmp eq i256 %o.ne, %wo.ne
  %okmo.ne = and i1 %okm.ne, %oko.ne
  call void @check(i1 %okmo.ne, ptr @n.m_ne_256)
  %x0.ne = call i32 @x_ne_256(ptr %pa, ptr %pb, i32 0)
  %x1.ne = call i32 @x_ne_256(ptr %pa, ptr %pb, i32 1)
  %ok0.ne = icmp eq i32 %x0.ne, 1000
  %wx.ne = select i1 %bt.ne, i32 101, i32 0
  %ok1.ne = icmp eq i32 %x1.ne, %wx.ne
  %okx.ne = and i1 %ok0.ne, %ok1.ne
  call void @check(i1 %okx.ne, ptr @n.x_ne_256)
  %pe.ult = getelementptr [77 x i32], ptr @e.ult.256, i32 0, i32 %k
  %e.ult = load i32, ptr %pe.ult
  %v.ult = call i32 @v_ult_256(i256 %a, i256 %b)
  %okv.ult = icmp eq i32 %v.ult, %e.ult
  call void @check(i1 %okv.ult, ptr @n.v_ult_256)
  %b.ult = call i32 @b_ult_256(ptr %pa, ptr %pb)
  %bt.ult = icmp eq i32 %e.ult, 1
  %wb.ult = select i1 %bt.ult, i32 7, i32 11
  %okb.ult = icmp eq i32 %b.ult, %wb.ult
  call void @check(i1 %okb.ult, ptr @n.b_ult_256)
  %s.ult = call i32 @s_ult_256(ptr %pa, i256 %b, i32 3, i32 5)
  %ws.ult = select i1 %bt.ult, i32 3, i32 5
  %oks.ult = icmp eq i32 %s.ult, %ws.ult
  call void @check(i1 %oks.ult, ptr @n.s_ult_256)
  %po.ult = alloca i256
  %m.ult = call i32 @m_ult_256(i256 %a, i256 %b, ptr %po.ult)
  %zm.ult = add i32 %e.ult, %wb.ult
  %okm.ult = icmp eq i32 %m.ult, %zm.ult
  %o.ult = load i256, ptr %po.ult
  %wo.ult = select i1 %bt.ult, i256 %a, i256 %b
  %oko.ult = icmp eq i256 %o.ult, %wo.ult
  %okmo.ult = and i1 %okm.ult, %oko.ult
  call void @check(i1 %okmo.ult, ptr @n.m_ult_256)
  %x0.ult = call i32 @x_ult_256(ptr %pa, ptr %pb, i32 0)
  %x1.ult = call i32 @x_ult_256(ptr %pa, ptr %pb, i32 1)
  %ok0.ult = icmp eq i32 %x0.ult, 1000
  %wx.ult = select i1 %bt.ult, i32 101, i32 0
  %ok1.ult = icmp eq i32 %x1.ult, %wx.ult
  %okx.ult = and i1 %ok0.ult, %ok1.ult
  call void @check(i1 %okx.ult, ptr @n.x_ult_256)
  %pe.ule = getelementptr [77 x i32], ptr @e.ule.256, i32 0, i32 %k
  %e.ule = load i32, ptr %pe.ule
  %v.ule = call i32 @v_ule_256(i256 %a, i256 %b)
  %okv.ule = icmp eq i32 %v.ule, %e.ule
  call void @check(i1 %okv.ule, ptr @n.v_ule_256)
  %b.ule = call i32 @b_ule_256(ptr %pa, ptr %pb)
  %bt.ule = icmp eq i32 %e.ule, 1
  %wb.ule = select i1 %bt.ule, i32 7, i32 11
  %okb.ule = icmp eq i32 %b.ule, %wb.ule
  call void @check(i1 %okb.ule, ptr @n.b_ule_256)
  %s.ule = call i32 @s_ule_256(ptr %pa, i256 %b, i32 3, i32 5)
  %ws.ule = select i1 %bt.ule, i32 3, i32 5
  %oks.ule = icmp eq i32 %s.ule, %ws.ule
  call void @check(i1 %oks.ule, ptr @n.s_ule_256)
  %po.ule = alloca i256
  %m.ule = call i32 @m_ule_256(i256 %a, i256 %b, ptr %po.ule)
  %zm.ule = add i32 %e.ule, %wb.ule
  %okm.ule = icmp eq i32 %m.ule, %zm.ule
  %o.ule = load i256, ptr %po.ule
  %wo.ule = select i1 %bt.ule, i256 %a, i256 %b
  %oko.ule = icmp eq i256 %o.ule, %wo.ule
  %okmo.ule = and i1 %okm.ule, %oko.ule
  call void @check(i1 %okmo.ule, ptr @n.m_ule_256)
  %x0.ule = call i32 @x_ule_256(ptr %pa, ptr %pb, i32 0)
  %x1.ule = call i32 @x_ule_256(ptr %pa, ptr %pb, i32 1)
  %ok0.ule = icmp eq i32 %x0.ule, 1000
  %wx.ule = select i1 %bt.ule, i32 101, i32 0
  %ok1.ule = icmp eq i32 %x1.ule, %wx.ule
  %okx.ule = and i1 %ok0.ule, %ok1.ule
  call void @check(i1 %okx.ule, ptr @n.x_ule_256)
  %pe.ugt = getelementptr [77 x i32], ptr @e.ugt.256, i32 0, i32 %k
  %e.ugt = load i32, ptr %pe.ugt
  %v.ugt = call i32 @v_ugt_256(i256 %a, i256 %b)
  %okv.ugt = icmp eq i32 %v.ugt, %e.ugt
  call void @check(i1 %okv.ugt, ptr @n.v_ugt_256)
  %b.ugt = call i32 @b_ugt_256(ptr %pa, ptr %pb)
  %bt.ugt = icmp eq i32 %e.ugt, 1
  %wb.ugt = select i1 %bt.ugt, i32 7, i32 11
  %okb.ugt = icmp eq i32 %b.ugt, %wb.ugt
  call void @check(i1 %okb.ugt, ptr @n.b_ugt_256)
  %s.ugt = call i32 @s_ugt_256(ptr %pa, i256 %b, i32 3, i32 5)
  %ws.ugt = select i1 %bt.ugt, i32 3, i32 5
  %oks.ugt = icmp eq i32 %s.ugt, %ws.ugt
  call void @check(i1 %oks.ugt, ptr @n.s_ugt_256)
  %po.ugt = alloca i256
  %m.ugt = call i32 @m_ugt_256(i256 %a, i256 %b, ptr %po.ugt)
  %zm.ugt = add i32 %e.ugt, %wb.ugt
  %okm.ugt = icmp eq i32 %m.ugt, %zm.ugt
  %o.ugt = load i256, ptr %po.ugt
  %wo.ugt = select i1 %bt.ugt, i256 %a, i256 %b
  %oko.ugt = icmp eq i256 %o.ugt, %wo.ugt
  %okmo.ugt = and i1 %okm.ugt, %oko.ugt
  call void @check(i1 %okmo.ugt, ptr @n.m_ugt_256)
  %x0.ugt = call i32 @x_ugt_256(ptr %pa, ptr %pb, i32 0)
  %x1.ugt = call i32 @x_ugt_256(ptr %pa, ptr %pb, i32 1)
  %ok0.ugt = icmp eq i32 %x0.ugt, 1000
  %wx.ugt = select i1 %bt.ugt, i32 101, i32 0
  %ok1.ugt = icmp eq i32 %x1.ugt, %wx.ugt
  %okx.ugt = and i1 %ok0.ugt, %ok1.ugt
  call void @check(i1 %okx.ugt, ptr @n.x_ugt_256)
  %pe.uge = getelementptr [77 x i32], ptr @e.uge.256, i32 0, i32 %k
  %e.uge = load i32, ptr %pe.uge
  %v.uge = call i32 @v_uge_256(i256 %a, i256 %b)
  %okv.uge = icmp eq i32 %v.uge, %e.uge
  call void @check(i1 %okv.uge, ptr @n.v_uge_256)
  %b.uge = call i32 @b_uge_256(ptr %pa, ptr %pb)
  %bt.uge = icmp eq i32 %e.uge, 1
  %wb.uge = select i1 %bt.uge, i32 7, i32 11
  %okb.uge = icmp eq i32 %b.uge, %wb.uge
  call void @check(i1 %okb.uge, ptr @n.b_uge_256)
  %s.uge = call i32 @s_uge_256(ptr %pa, i256 %b, i32 3, i32 5)
  %ws.uge = select i1 %bt.uge, i32 3, i32 5
  %oks.uge = icmp eq i32 %s.uge, %ws.uge
  call void @check(i1 %oks.uge, ptr @n.s_uge_256)
  %po.uge = alloca i256
  %m.uge = call i32 @m_uge_256(i256 %a, i256 %b, ptr %po.uge)
  %zm.uge = add i32 %e.uge, %wb.uge
  %okm.uge = icmp eq i32 %m.uge, %zm.uge
  %o.uge = load i256, ptr %po.uge
  %wo.uge = select i1 %bt.uge, i256 %a, i256 %b
  %oko.uge = icmp eq i256 %o.uge, %wo.uge
  %okmo.uge = and i1 %okm.uge, %oko.uge
  call void @check(i1 %okmo.uge, ptr @n.m_uge_256)
  %x0.uge = call i32 @x_uge_256(ptr %pa, ptr %pb, i32 0)
  %x1.uge = call i32 @x_uge_256(ptr %pa, ptr %pb, i32 1)
  %ok0.uge = icmp eq i32 %x0.uge, 1000
  %wx.uge = select i1 %bt.uge, i32 101, i32 0
  %ok1.uge = icmp eq i32 %x1.uge, %wx.uge
  %okx.uge = and i1 %ok0.uge, %ok1.uge
  call void @check(i1 %okx.uge, ptr @n.x_uge_256)
  %pe.slt = getelementptr [77 x i32], ptr @e.slt.256, i32 0, i32 %k
  %e.slt = load i32, ptr %pe.slt
  %v.slt = call i32 @v_slt_256(i256 %a, i256 %b)
  %okv.slt = icmp eq i32 %v.slt, %e.slt
  call void @check(i1 %okv.slt, ptr @n.v_slt_256)
  %b.slt = call i32 @b_slt_256(ptr %pa, ptr %pb)
  %bt.slt = icmp eq i32 %e.slt, 1
  %wb.slt = select i1 %bt.slt, i32 7, i32 11
  %okb.slt = icmp eq i32 %b.slt, %wb.slt
  call void @check(i1 %okb.slt, ptr @n.b_slt_256)
  %s.slt = call i32 @s_slt_256(ptr %pa, i256 %b, i32 3, i32 5)
  %ws.slt = select i1 %bt.slt, i32 3, i32 5
  %oks.slt = icmp eq i32 %s.slt, %ws.slt
  call void @check(i1 %oks.slt, ptr @n.s_slt_256)
  %po.slt = alloca i256
  %m.slt = call i32 @m_slt_256(i256 %a, i256 %b, ptr %po.slt)
  %zm.slt = add i32 %e.slt, %wb.slt
  %okm.slt = icmp eq i32 %m.slt, %zm.slt
  %o.slt = load i256, ptr %po.slt
  %wo.slt = select i1 %bt.slt, i256 %a, i256 %b
  %oko.slt = icmp eq i256 %o.slt, %wo.slt
  %okmo.slt = and i1 %okm.slt, %oko.slt
  call void @check(i1 %okmo.slt, ptr @n.m_slt_256)
  %x0.slt = call i32 @x_slt_256(ptr %pa, ptr %pb, i32 0)
  %x1.slt = call i32 @x_slt_256(ptr %pa, ptr %pb, i32 1)
  %ok0.slt = icmp eq i32 %x0.slt, 1000
  %wx.slt = select i1 %bt.slt, i32 101, i32 0
  %ok1.slt = icmp eq i32 %x1.slt, %wx.slt
  %okx.slt = and i1 %ok0.slt, %ok1.slt
  call void @check(i1 %okx.slt, ptr @n.x_slt_256)
  %pe.sle = getelementptr [77 x i32], ptr @e.sle.256, i32 0, i32 %k
  %e.sle = load i32, ptr %pe.sle
  %v.sle = call i32 @v_sle_256(i256 %a, i256 %b)
  %okv.sle = icmp eq i32 %v.sle, %e.sle
  call void @check(i1 %okv.sle, ptr @n.v_sle_256)
  %b.sle = call i32 @b_sle_256(ptr %pa, ptr %pb)
  %bt.sle = icmp eq i32 %e.sle, 1
  %wb.sle = select i1 %bt.sle, i32 7, i32 11
  %okb.sle = icmp eq i32 %b.sle, %wb.sle
  call void @check(i1 %okb.sle, ptr @n.b_sle_256)
  %s.sle = call i32 @s_sle_256(ptr %pa, i256 %b, i32 3, i32 5)
  %ws.sle = select i1 %bt.sle, i32 3, i32 5
  %oks.sle = icmp eq i32 %s.sle, %ws.sle
  call void @check(i1 %oks.sle, ptr @n.s_sle_256)
  %po.sle = alloca i256
  %m.sle = call i32 @m_sle_256(i256 %a, i256 %b, ptr %po.sle)
  %zm.sle = add i32 %e.sle, %wb.sle
  %okm.sle = icmp eq i32 %m.sle, %zm.sle
  %o.sle = load i256, ptr %po.sle
  %wo.sle = select i1 %bt.sle, i256 %a, i256 %b
  %oko.sle = icmp eq i256 %o.sle, %wo.sle
  %okmo.sle = and i1 %okm.sle, %oko.sle
  call void @check(i1 %okmo.sle, ptr @n.m_sle_256)
  %x0.sle = call i32 @x_sle_256(ptr %pa, ptr %pb, i32 0)
  %x1.sle = call i32 @x_sle_256(ptr %pa, ptr %pb, i32 1)
  %ok0.sle = icmp eq i32 %x0.sle, 1000
  %wx.sle = select i1 %bt.sle, i32 101, i32 0
  %ok1.sle = icmp eq i32 %x1.sle, %wx.sle
  %okx.sle = and i1 %ok0.sle, %ok1.sle
  call void @check(i1 %okx.sle, ptr @n.x_sle_256)
  %pe.sgt = getelementptr [77 x i32], ptr @e.sgt.256, i32 0, i32 %k
  %e.sgt = load i32, ptr %pe.sgt
  %v.sgt = call i32 @v_sgt_256(i256 %a, i256 %b)
  %okv.sgt = icmp eq i32 %v.sgt, %e.sgt
  call void @check(i1 %okv.sgt, ptr @n.v_sgt_256)
  %b.sgt = call i32 @b_sgt_256(ptr %pa, ptr %pb)
  %bt.sgt = icmp eq i32 %e.sgt, 1
  %wb.sgt = select i1 %bt.sgt, i32 7, i32 11
  %okb.sgt = icmp eq i32 %b.sgt, %wb.sgt
  call void @check(i1 %okb.sgt, ptr @n.b_sgt_256)
  %s.sgt = call i32 @s_sgt_256(ptr %pa, i256 %b, i32 3, i32 5)
  %ws.sgt = select i1 %bt.sgt, i32 3, i32 5
  %oks.sgt = icmp eq i32 %s.sgt, %ws.sgt
  call void @check(i1 %oks.sgt, ptr @n.s_sgt_256)
  %po.sgt = alloca i256
  %m.sgt = call i32 @m_sgt_256(i256 %a, i256 %b, ptr %po.sgt)
  %zm.sgt = add i32 %e.sgt, %wb.sgt
  %okm.sgt = icmp eq i32 %m.sgt, %zm.sgt
  %o.sgt = load i256, ptr %po.sgt
  %wo.sgt = select i1 %bt.sgt, i256 %a, i256 %b
  %oko.sgt = icmp eq i256 %o.sgt, %wo.sgt
  %okmo.sgt = and i1 %okm.sgt, %oko.sgt
  call void @check(i1 %okmo.sgt, ptr @n.m_sgt_256)
  %x0.sgt = call i32 @x_sgt_256(ptr %pa, ptr %pb, i32 0)
  %x1.sgt = call i32 @x_sgt_256(ptr %pa, ptr %pb, i32 1)
  %ok0.sgt = icmp eq i32 %x0.sgt, 1000
  %wx.sgt = select i1 %bt.sgt, i32 101, i32 0
  %ok1.sgt = icmp eq i32 %x1.sgt, %wx.sgt
  %okx.sgt = and i1 %ok0.sgt, %ok1.sgt
  call void @check(i1 %okx.sgt, ptr @n.x_sgt_256)
  %pe.sge = getelementptr [77 x i32], ptr @e.sge.256, i32 0, i32 %k
  %e.sge = load i32, ptr %pe.sge
  %v.sge = call i32 @v_sge_256(i256 %a, i256 %b)
  %okv.sge = icmp eq i32 %v.sge, %e.sge
  call void @check(i1 %okv.sge, ptr @n.v_sge_256)
  %b.sge = call i32 @b_sge_256(ptr %pa, ptr %pb)
  %bt.sge = icmp eq i32 %e.sge, 1
  %wb.sge = select i1 %bt.sge, i32 7, i32 11
  %okb.sge = icmp eq i32 %b.sge, %wb.sge
  call void @check(i1 %okb.sge, ptr @n.b_sge_256)
  %s.sge = call i32 @s_sge_256(ptr %pa, i256 %b, i32 3, i32 5)
  %ws.sge = select i1 %bt.sge, i32 3, i32 5
  %oks.sge = icmp eq i32 %s.sge, %ws.sge
  call void @check(i1 %oks.sge, ptr @n.s_sge_256)
  %po.sge = alloca i256
  %m.sge = call i32 @m_sge_256(i256 %a, i256 %b, ptr %po.sge)
  %zm.sge = add i32 %e.sge, %wb.sge
  %okm.sge = icmp eq i32 %m.sge, %zm.sge
  %o.sge = load i256, ptr %po.sge
  %wo.sge = select i1 %bt.sge, i256 %a, i256 %b
  %oko.sge = icmp eq i256 %o.sge, %wo.sge
  %okmo.sge = and i1 %okm.sge, %oko.sge
  call void @check(i1 %okmo.sge, ptr @n.m_sge_256)
  %x0.sge = call i32 @x_sge_256(ptr %pa, ptr %pb, i32 0)
  %x1.sge = call i32 @x_sge_256(ptr %pa, ptr %pb, i32 1)
  %ok0.sge = icmp eq i32 %x0.sge, 1000
  %wx.sge = select i1 %bt.sge, i32 101, i32 0
  %ok1.sge = icmp eq i32 %x1.sge, %wx.sge
  %okx.sge = and i1 %ok0.sge, %ok1.sge
  call void @check(i1 %okx.sge, ptr @n.x_sge_256)
  ret void
}

define i32 @main() {
entry:
  br label %loop

loop:
  %k = phi i32 [ 0, %entry ], [ %next, %loop ]
  call void @width65(i32 %k)
  call void @width127(i32 %k)
  call void @width128(i32 %k)
  call void @width129(i32 %k)
  call void @width192(i32 %k)
  call void @width256(i32 %k)
  %next = add i32 %k, 1
  %done = icmp eq i32 %next, 77
  br i1 %done, label %exit, label %loop

exit:
  %failures = load i32, ptr @failures
  ret i32 %failures
}
