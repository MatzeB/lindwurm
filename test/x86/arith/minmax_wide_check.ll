; Calls the min/max functions of minmax_wide.ll with values whose order
; the high or only the low half decides: a failed check prints its name, and
; the exit status counts the failures. Expected values are signed literals.
target datalayout = "e-m:e-p270:32:32-p271:32:32-p272:64:64-i64:64-i128:128-f80:128-n8:16:32:64-S128"
target triple = "x86_64-unknown-linux-gnu"

declare i128 @smin128(i128, i128)
declare i128 @smax128(i128, i128)
declare i128 @umin128(i128, i128)
declare i128 @umax128(i128, i128)
declare i128 @umin128_limit(i128)
declare i128 @smax128_zero(i128)
declare void @umax128_memory(ptr, ptr)
declare i65 @smin65(i65, i65)
declare i256 @umax256(i256, i256)
declare i32 @puts(ptr)

@failures = internal global i32 0
@memory = private constant [7 x i8] c"memory\00"

@name0 = private constant [10 x i8] c"smin128.0\00"
@name1 = private constant [10 x i8] c"smin128.1\00"
@name2 = private constant [10 x i8] c"smin128.2\00"
@name3 = private constant [10 x i8] c"smin128.3\00"
@name4 = private constant [10 x i8] c"smin128.4\00"
@name5 = private constant [10 x i8] c"smin128.5\00"
@name6 = private constant [10 x i8] c"smin128.6\00"
@name7 = private constant [10 x i8] c"smin128.7\00"
@name8 = private constant [10 x i8] c"smin128.8\00"
@name9 = private constant [10 x i8] c"smin128.9\00"
@name10 = private constant [11 x i8] c"smin128.10\00"
@name11 = private constant [11 x i8] c"smin128.11\00"
@name12 = private constant [11 x i8] c"smax128.12\00"
@name13 = private constant [11 x i8] c"smax128.13\00"
@name14 = private constant [11 x i8] c"smax128.14\00"
@name15 = private constant [11 x i8] c"smax128.15\00"
@name16 = private constant [11 x i8] c"smax128.16\00"
@name17 = private constant [11 x i8] c"smax128.17\00"
@name18 = private constant [11 x i8] c"smax128.18\00"
@name19 = private constant [11 x i8] c"smax128.19\00"
@name20 = private constant [11 x i8] c"smax128.20\00"
@name21 = private constant [11 x i8] c"smax128.21\00"
@name22 = private constant [11 x i8] c"smax128.22\00"
@name23 = private constant [11 x i8] c"smax128.23\00"
@name24 = private constant [11 x i8] c"umin128.24\00"
@name25 = private constant [11 x i8] c"umin128.25\00"
@name26 = private constant [11 x i8] c"umin128.26\00"
@name27 = private constant [11 x i8] c"umin128.27\00"
@name28 = private constant [11 x i8] c"umin128.28\00"
@name29 = private constant [11 x i8] c"umin128.29\00"
@name30 = private constant [11 x i8] c"umin128.30\00"
@name31 = private constant [11 x i8] c"umin128.31\00"
@name32 = private constant [11 x i8] c"umin128.32\00"
@name33 = private constant [11 x i8] c"umin128.33\00"
@name34 = private constant [11 x i8] c"umin128.34\00"
@name35 = private constant [11 x i8] c"umin128.35\00"
@name36 = private constant [11 x i8] c"umax128.36\00"
@name37 = private constant [11 x i8] c"umax128.37\00"
@name38 = private constant [11 x i8] c"umax128.38\00"
@name39 = private constant [11 x i8] c"umax128.39\00"
@name40 = private constant [11 x i8] c"umax128.40\00"
@name41 = private constant [11 x i8] c"umax128.41\00"
@name42 = private constant [11 x i8] c"umax128.42\00"
@name43 = private constant [11 x i8] c"umax128.43\00"
@name44 = private constant [11 x i8] c"umax128.44\00"
@name45 = private constant [11 x i8] c"umax128.45\00"
@name46 = private constant [11 x i8] c"umax128.46\00"
@name47 = private constant [11 x i8] c"umax128.47\00"
@name48 = private constant [17 x i8] c"umin128_limit.48\00"
@name49 = private constant [17 x i8] c"umin128_limit.49\00"
@name50 = private constant [17 x i8] c"umin128_limit.50\00"
@name51 = private constant [17 x i8] c"umin128_limit.51\00"
@name52 = private constant [17 x i8] c"umin128_limit.52\00"
@name53 = private constant [17 x i8] c"umin128_limit.53\00"
@name54 = private constant [16 x i8] c"smax128_zero.54\00"
@name55 = private constant [16 x i8] c"smax128_zero.55\00"
@name56 = private constant [16 x i8] c"smax128_zero.56\00"
@name57 = private constant [16 x i8] c"smax128_zero.57\00"
@name58 = private constant [16 x i8] c"smax128_zero.58\00"
@name59 = private constant [16 x i8] c"smax128_zero.59\00"
@name60 = private constant [16 x i8] c"smax128_zero.60\00"
@name61 = private constant [10 x i8] c"smin65.61\00"
@name62 = private constant [10 x i8] c"smin65.62\00"
@name63 = private constant [10 x i8] c"smin65.63\00"
@name64 = private constant [10 x i8] c"smin65.64\00"
@name65 = private constant [10 x i8] c"smin65.65\00"
@name66 = private constant [10 x i8] c"smin65.66\00"
@name67 = private constant [10 x i8] c"smin65.67\00"
@name68 = private constant [10 x i8] c"smin65.68\00"
@name69 = private constant [10 x i8] c"smin65.69\00"
@name70 = private constant [10 x i8] c"smin65.70\00"
@name71 = private constant [10 x i8] c"smin65.71\00"
@name72 = private constant [10 x i8] c"smin65.72\00"
@name73 = private constant [10 x i8] c"smin65.73\00"
@name74 = private constant [10 x i8] c"smin65.74\00"
@name75 = private constant [11 x i8] c"umax256.75\00"
@name76 = private constant [11 x i8] c"umax256.76\00"
@name77 = private constant [11 x i8] c"umax256.77\00"
@name78 = private constant [11 x i8] c"umax256.78\00"
@name79 = private constant [11 x i8] c"umax256.79\00"
@name80 = private constant [11 x i8] c"umax256.80\00"
@name81 = private constant [11 x i8] c"umax256.81\00"
@name82 = private constant [11 x i8] c"umax256.82\00"
@name83 = private constant [11 x i8] c"umax256.83\00"
@name84 = private constant [11 x i8] c"umax256.84\00"
@name85 = private constant [11 x i8] c"umax256.85\00"
@name86 = private constant [11 x i8] c"umax256.86\00"
@name87 = private constant [11 x i8] c"umax256.87\00"
@name88 = private constant [11 x i8] c"umax256.88\00"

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

define i32 @main() {
  %p = alloca i128, align 16
  %q = alloca i128, align 16
  store i128 18446744073709551615, ptr %p, align 16
  store i128 18446744073709551616, ptr %q, align 16
  call void @umax128_memory(ptr %p, ptr %q)
  %m = load i128, ptr %p, align 16
  %mok = icmp eq i128 %m, 18446744073709551616
  call void @check(i1 %mok, ptr @memory)
  %r0 = call i128 @smin128(i128 0, i128 1)
  %ok0 = icmp eq i128 %r0, 0
  call void @check(i1 %ok0, ptr @name0)
  %r1 = call i128 @smin128(i128 0, i128 9223372036854775808)
  %ok1 = icmp eq i128 %r1, 0
  call void @check(i1 %ok1, ptr @name1)
  %r2 = call i128 @smin128(i128 0, i128 18446744073709551617)
  %ok2 = icmp eq i128 %r2, 0
  call void @check(i1 %ok2, ptr @name2)
  %r3 = call i128 @smin128(i128 1, i128 18446744073709551616)
  %ok3 = icmp eq i128 %r3, 1
  call void @check(i1 %ok3, ptr @name3)
  %r4 = call i128 @smin128(i128 1, i128 -170141183460469231731687303715884105728)
  %ok4 = icmp eq i128 %r4, -170141183460469231731687303715884105728
  call void @check(i1 %ok4, ptr @name4)
  %r5 = call i128 @smin128(i128 -1, i128 1)
  %ok5 = icmp eq i128 %r5, -1
  call void @check(i1 %ok5, ptr @name5)
  %r6 = call i128 @smin128(i128 -1, i128 -9223372036854775808)
  %ok6 = icmp eq i128 %r6, -9223372036854775808
  call void @check(i1 %ok6, ptr @name6)
  %r7 = call i128 @smin128(i128 -1, i128 -9223372036854775808)
  %ok7 = icmp eq i128 %r7, -9223372036854775808
  call void @check(i1 %ok7, ptr @name7)
  %r8 = call i128 @smin128(i128 18446744073709551615, i128 -18446744073709551616)
  %ok8 = icmp eq i128 %r8, -18446744073709551616
  call void @check(i1 %ok8, ptr @name8)
  %r9 = call i128 @smin128(i128 18446744073709551615, i128 27670116110564327424)
  %ok9 = icmp eq i128 %r9, 18446744073709551615
  call void @check(i1 %ok9, ptr @name9)
  %r10 = call i128 @smin128(i128 18446744073709551616, i128 -1)
  %ok10 = icmp eq i128 %r10, -1
  call void @check(i1 %ok10, ptr @name10)
  %r11 = call i128 @smin128(i128 18446744073709551616, i128 170141183460469231731687303715884105727)
  %ok11 = icmp eq i128 %r11, 18446744073709551616
  call void @check(i1 %ok11, ptr @name11)
  %r12 = call i128 @smax128(i128 0, i128 1)
  %ok12 = icmp eq i128 %r12, 1
  call void @check(i1 %ok12, ptr @name12)
  %r13 = call i128 @smax128(i128 0, i128 9223372036854775808)
  %ok13 = icmp eq i128 %r13, 9223372036854775808
  call void @check(i1 %ok13, ptr @name13)
  %r14 = call i128 @smax128(i128 0, i128 18446744073709551617)
  %ok14 = icmp eq i128 %r14, 18446744073709551617
  call void @check(i1 %ok14, ptr @name14)
  %r15 = call i128 @smax128(i128 1, i128 18446744073709551616)
  %ok15 = icmp eq i128 %r15, 18446744073709551616
  call void @check(i1 %ok15, ptr @name15)
  %r16 = call i128 @smax128(i128 1, i128 -170141183460469231731687303715884105728)
  %ok16 = icmp eq i128 %r16, 1
  call void @check(i1 %ok16, ptr @name16)
  %r17 = call i128 @smax128(i128 -1, i128 1)
  %ok17 = icmp eq i128 %r17, 1
  call void @check(i1 %ok17, ptr @name17)
  %r18 = call i128 @smax128(i128 -1, i128 -9223372036854775808)
  %ok18 = icmp eq i128 %r18, -1
  call void @check(i1 %ok18, ptr @name18)
  %r19 = call i128 @smax128(i128 -1, i128 -9223372036854775808)
  %ok19 = icmp eq i128 %r19, -1
  call void @check(i1 %ok19, ptr @name19)
  %r20 = call i128 @smax128(i128 18446744073709551615, i128 -18446744073709551616)
  %ok20 = icmp eq i128 %r20, 18446744073709551615
  call void @check(i1 %ok20, ptr @name20)
  %r21 = call i128 @smax128(i128 18446744073709551615, i128 27670116110564327424)
  %ok21 = icmp eq i128 %r21, 27670116110564327424
  call void @check(i1 %ok21, ptr @name21)
  %r22 = call i128 @smax128(i128 18446744073709551616, i128 -1)
  %ok22 = icmp eq i128 %r22, 18446744073709551616
  call void @check(i1 %ok22, ptr @name22)
  %r23 = call i128 @smax128(i128 18446744073709551616, i128 170141183460469231731687303715884105727)
  %ok23 = icmp eq i128 %r23, 170141183460469231731687303715884105727
  call void @check(i1 %ok23, ptr @name23)
  %r24 = call i128 @umin128(i128 0, i128 1)
  %ok24 = icmp eq i128 %r24, 0
  call void @check(i1 %ok24, ptr @name24)
  %r25 = call i128 @umin128(i128 0, i128 9223372036854775808)
  %ok25 = icmp eq i128 %r25, 0
  call void @check(i1 %ok25, ptr @name25)
  %r26 = call i128 @umin128(i128 0, i128 18446744073709551617)
  %ok26 = icmp eq i128 %r26, 0
  call void @check(i1 %ok26, ptr @name26)
  %r27 = call i128 @umin128(i128 1, i128 18446744073709551616)
  %ok27 = icmp eq i128 %r27, 1
  call void @check(i1 %ok27, ptr @name27)
  %r28 = call i128 @umin128(i128 1, i128 -170141183460469231731687303715884105728)
  %ok28 = icmp eq i128 %r28, 1
  call void @check(i1 %ok28, ptr @name28)
  %r29 = call i128 @umin128(i128 -1, i128 1)
  %ok29 = icmp eq i128 %r29, 1
  call void @check(i1 %ok29, ptr @name29)
  %r30 = call i128 @umin128(i128 -1, i128 -9223372036854775808)
  %ok30 = icmp eq i128 %r30, -9223372036854775808
  call void @check(i1 %ok30, ptr @name30)
  %r31 = call i128 @umin128(i128 -1, i128 -9223372036854775808)
  %ok31 = icmp eq i128 %r31, -9223372036854775808
  call void @check(i1 %ok31, ptr @name31)
  %r32 = call i128 @umin128(i128 18446744073709551615, i128 -18446744073709551616)
  %ok32 = icmp eq i128 %r32, 18446744073709551615
  call void @check(i1 %ok32, ptr @name32)
  %r33 = call i128 @umin128(i128 18446744073709551615, i128 27670116110564327424)
  %ok33 = icmp eq i128 %r33, 18446744073709551615
  call void @check(i1 %ok33, ptr @name33)
  %r34 = call i128 @umin128(i128 18446744073709551616, i128 -1)
  %ok34 = icmp eq i128 %r34, 18446744073709551616
  call void @check(i1 %ok34, ptr @name34)
  %r35 = call i128 @umin128(i128 18446744073709551616, i128 170141183460469231731687303715884105727)
  %ok35 = icmp eq i128 %r35, 18446744073709551616
  call void @check(i1 %ok35, ptr @name35)
  %r36 = call i128 @umax128(i128 0, i128 1)
  %ok36 = icmp eq i128 %r36, 1
  call void @check(i1 %ok36, ptr @name36)
  %r37 = call i128 @umax128(i128 0, i128 9223372036854775808)
  %ok37 = icmp eq i128 %r37, 9223372036854775808
  call void @check(i1 %ok37, ptr @name37)
  %r38 = call i128 @umax128(i128 0, i128 18446744073709551617)
  %ok38 = icmp eq i128 %r38, 18446744073709551617
  call void @check(i1 %ok38, ptr @name38)
  %r39 = call i128 @umax128(i128 1, i128 18446744073709551616)
  %ok39 = icmp eq i128 %r39, 18446744073709551616
  call void @check(i1 %ok39, ptr @name39)
  %r40 = call i128 @umax128(i128 1, i128 -170141183460469231731687303715884105728)
  %ok40 = icmp eq i128 %r40, -170141183460469231731687303715884105728
  call void @check(i1 %ok40, ptr @name40)
  %r41 = call i128 @umax128(i128 -1, i128 1)
  %ok41 = icmp eq i128 %r41, -1
  call void @check(i1 %ok41, ptr @name41)
  %r42 = call i128 @umax128(i128 -1, i128 -9223372036854775808)
  %ok42 = icmp eq i128 %r42, -1
  call void @check(i1 %ok42, ptr @name42)
  %r43 = call i128 @umax128(i128 -1, i128 -9223372036854775808)
  %ok43 = icmp eq i128 %r43, -1
  call void @check(i1 %ok43, ptr @name43)
  %r44 = call i128 @umax128(i128 18446744073709551615, i128 -18446744073709551616)
  %ok44 = icmp eq i128 %r44, -18446744073709551616
  call void @check(i1 %ok44, ptr @name44)
  %r45 = call i128 @umax128(i128 18446744073709551615, i128 27670116110564327424)
  %ok45 = icmp eq i128 %r45, 27670116110564327424
  call void @check(i1 %ok45, ptr @name45)
  %r46 = call i128 @umax128(i128 18446744073709551616, i128 -1)
  %ok46 = icmp eq i128 %r46, -1
  call void @check(i1 %ok46, ptr @name46)
  %r47 = call i128 @umax128(i128 18446744073709551616, i128 170141183460469231731687303715884105727)
  %ok47 = icmp eq i128 %r47, 170141183460469231731687303715884105727
  call void @check(i1 %ok47, ptr @name47)
  %r48 = call i128 @umin128_limit(i128 0)
  %ok48 = icmp eq i128 %r48, 0
  call void @check(i1 %ok48, ptr @name48)
  %r49 = call i128 @umin128_limit(i128 18446744073709551615)
  %ok49 = icmp eq i128 %r49, 18446744073709551615
  call void @check(i1 %ok49, ptr @name49)
  %r50 = call i128 @umin128_limit(i128 18446744073709551616)
  %ok50 = icmp eq i128 %r50, 18446744073709551616
  call void @check(i1 %ok50, ptr @name50)
  %r51 = call i128 @umin128_limit(i128 18446744073709551617)
  %ok51 = icmp eq i128 %r51, 18446744073709551616
  call void @check(i1 %ok51, ptr @name51)
  %r52 = call i128 @umin128_limit(i128 -1)
  %ok52 = icmp eq i128 %r52, 18446744073709551616
  call void @check(i1 %ok52, ptr @name52)
  %r53 = call i128 @umin128_limit(i128 -18446744073709551616)
  %ok53 = icmp eq i128 %r53, 18446744073709551616
  call void @check(i1 %ok53, ptr @name53)
  %r54 = call i128 @smax128_zero(i128 0)
  %ok54 = icmp eq i128 %r54, 0
  call void @check(i1 %ok54, ptr @name54)
  %r55 = call i128 @smax128_zero(i128 1)
  %ok55 = icmp eq i128 %r55, 1
  call void @check(i1 %ok55, ptr @name55)
  %r56 = call i128 @smax128_zero(i128 -1)
  %ok56 = icmp eq i128 %r56, 0
  call void @check(i1 %ok56, ptr @name56)
  %r57 = call i128 @smax128_zero(i128 -18446744073709551616)
  %ok57 = icmp eq i128 %r57, 0
  call void @check(i1 %ok57, ptr @name57)
  %r58 = call i128 @smax128_zero(i128 18446744073709551616)
  %ok58 = icmp eq i128 %r58, 18446744073709551616
  call void @check(i1 %ok58, ptr @name58)
  %r59 = call i128 @smax128_zero(i128 9223372036854775808)
  %ok59 = icmp eq i128 %r59, 9223372036854775808
  call void @check(i1 %ok59, ptr @name59)
  %r60 = call i128 @smax128_zero(i128 -170141183460469231731687303715884105728)
  %ok60 = icmp eq i128 %r60, 0
  call void @check(i1 %ok60, ptr @name60)
  %r61 = call i65 @smin65(i65 0, i65 1)
  %ok61 = icmp eq i65 %r61, 0
  call void @check(i1 %ok61, ptr @name61)
  %r62 = call i65 @smin65(i65 0, i65 -18446744073709551616)
  %ok62 = icmp eq i65 %r62, -18446744073709551616
  call void @check(i1 %ok62, ptr @name62)
  %r63 = call i65 @smin65(i65 1, i65 0)
  %ok63 = icmp eq i65 %r63, 0
  call void @check(i1 %ok63, ptr @name63)
  %r64 = call i65 @smin65(i65 1, i65 -18446744073709551616)
  %ok64 = icmp eq i65 %r64, -18446744073709551616
  call void @check(i1 %ok64, ptr @name64)
  %r65 = call i65 @smin65(i65 -1, i65 0)
  %ok65 = icmp eq i65 %r65, -1
  call void @check(i1 %ok65, ptr @name65)
  %r66 = call i65 @smin65(i65 -1, i65 -18446744073709551616)
  %ok66 = icmp eq i65 %r66, -18446744073709551616
  call void @check(i1 %ok66, ptr @name66)
  %r67 = call i65 @smin65(i65 -18446744073709551616, i65 1)
  %ok67 = icmp eq i65 %r67, -18446744073709551616
  call void @check(i1 %ok67, ptr @name67)
  %r68 = call i65 @smin65(i65 -18446744073709551616, i65 18446744073709551615)
  %ok68 = icmp eq i65 %r68, -18446744073709551616
  call void @check(i1 %ok68, ptr @name68)
  %r69 = call i65 @smin65(i65 -18446744073709551616, i65 1)
  %ok69 = icmp eq i65 %r69, -18446744073709551616
  call void @check(i1 %ok69, ptr @name69)
  %r70 = call i65 @smin65(i65 -18446744073709551616, i65 18446744073709551615)
  %ok70 = icmp eq i65 %r70, -18446744073709551616
  call void @check(i1 %ok70, ptr @name70)
  %r71 = call i65 @smin65(i65 18446744073709551615, i65 1)
  %ok71 = icmp eq i65 %r71, 1
  call void @check(i1 %ok71, ptr @name71)
  %r72 = call i65 @smin65(i65 18446744073709551615, i65 -18446744073709551616)
  %ok72 = icmp eq i65 %r72, -18446744073709551616
  call void @check(i1 %ok72, ptr @name72)
  %r73 = call i65 @smin65(i65 -1, i65 1)
  %ok73 = icmp eq i65 %r73, -1
  call void @check(i1 %ok73, ptr @name73)
  %r74 = call i65 @smin65(i65 -1, i65 18446744073709551615)
  %ok74 = icmp eq i65 %r74, -1
  call void @check(i1 %ok74, ptr @name74)
  %r75 = call i256 @umax256(i256 0, i256 1)
  %ok75 = icmp eq i256 %r75, 1
  call void @check(i1 %ok75, ptr @name75)
  %r76 = call i256 @umax256(i256 0, i256 -57896044618658097711785492504343953926634992332820282019728792003956564819968)
  %ok76 = icmp eq i256 %r76, -57896044618658097711785492504343953926634992332820282019728792003956564819968
  call void @check(i1 %ok76, ptr @name76)
  %r77 = call i256 @umax256(i256 1, i256 -1)
  %ok77 = icmp eq i256 %r77, -1
  call void @check(i1 %ok77, ptr @name77)
  %r78 = call i256 @umax256(i256 1, i256 18446744073709551615)
  %ok78 = icmp eq i256 %r78, 18446744073709551615
  call void @check(i1 %ok78, ptr @name78)
  %r79 = call i256 @umax256(i256 -1, i256 340282366920938463463374607431768211456)
  %ok79 = icmp eq i256 %r79, -1
  call void @check(i1 %ok79, ptr @name79)
  %r80 = call i256 @umax256(i256 -1, i256 340282366920938463463374607431768211455)
  %ok80 = icmp eq i256 %r80, -1
  call void @check(i1 %ok80, ptr @name80)
  %r81 = call i256 @umax256(i256 340282366920938463463374607431768211456, i256 6277101735386680763835789423207666416102355444464034512901)
  %ok81 = icmp eq i256 %r81, 6277101735386680763835789423207666416102355444464034512901
  call void @check(i1 %ok81, ptr @name81)
  %r82 = call i256 @umax256(i256 6277101735386680763835789423207666416102355444464034512901, i256 0)
  %ok82 = icmp eq i256 %r82, 6277101735386680763835789423207666416102355444464034512901
  call void @check(i1 %ok82, ptr @name82)
  %r83 = call i256 @umax256(i256 6277101735386680763835789423207666416102355444464034512901, i256 -57896044618658097711785492504343953926634992332820282019728792003956564819968)
  %ok83 = icmp eq i256 %r83, -57896044618658097711785492504343953926634992332820282019728792003956564819968
  call void @check(i1 %ok83, ptr @name83)
  %r84 = call i256 @umax256(i256 -57896044618658097711785492504343953926634992332820282019728792003956564819968, i256 1)
  %ok84 = icmp eq i256 %r84, -57896044618658097711785492504343953926634992332820282019728792003956564819968
  call void @check(i1 %ok84, ptr @name84)
  %r85 = call i256 @umax256(i256 -57896044618658097711785492504343953926634992332820282019728792003956564819968, i256 18446744073709551615)
  %ok85 = icmp eq i256 %r85, -57896044618658097711785492504343953926634992332820282019728792003956564819968
  call void @check(i1 %ok85, ptr @name85)
  %r86 = call i256 @umax256(i256 18446744073709551615, i256 -1)
  %ok86 = icmp eq i256 %r86, -1
  call void @check(i1 %ok86, ptr @name86)
  %r87 = call i256 @umax256(i256 18446744073709551615, i256 340282366920938463463374607431768211455)
  %ok87 = icmp eq i256 %r87, 340282366920938463463374607431768211455
  call void @check(i1 %ok87, ptr @name87)
  %r88 = call i256 @umax256(i256 340282366920938463463374607431768211455, i256 340282366920938463463374607431768211456)
  %ok88 = icmp eq i256 %r88, 340282366920938463463374607431768211456
  call void @check(i1 %ok88, ptr @name88)
  %count = load i32, ptr @failures
  ret i32 %count
}
