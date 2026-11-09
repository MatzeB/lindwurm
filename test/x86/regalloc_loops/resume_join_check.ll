target triple = "x86_64-unknown-linux-gnu"
target datalayout = "e-m:e-p270:32:32-p271:32:32-p272:64:64-i64:64-i128:128-f80:128-n8:16:32:64-S128"

; Runtime oracle for resume_join.ll: every function, entered at the start of
; its loop and at its resumption label, computes the values llc's code does,
; whichever values the loop keeps in memory.

declare i32 @puts(ptr)

declare i32 @resume_cold(ptr, i32, ptr, i32)
declare i32 @read_in_loop(ptr, i32, ptr, i32)
declare i32 @updated_value(ptr, i32, ptr, i32)
declare i32 @hot_exit(ptr, i32, ptr, i32)
declare i32 @header_register(ptr, i32, ptr, i32)
declare i32 @dead_end_join(ptr, ptr, i32)
declare i32 @nested_outer(ptr, ptr, i32)

@s = private global [64 x i32] [i32 3, i32 10, i32 31, i32 66, i32 115, i32 178, i32 255, i32 346, i32 451, i32 570, i32 703, i32 850, i32 1011, i32 1186, i32 1375, i32 1578, i32 1795, i32 2026, i32 2271, i32 2530, i32 2803, i32 3090, i32 3391, i32 3706, i32 4035, i32 4378, i32 4735, i32 5106, i32 5491, i32 5890, i32 6303, i32 6730, i32 7171, i32 7626, i32 8095, i32 8578, i32 9075, i32 9586, i32 10111, i32 10650, i32 11203, i32 11770, i32 12351, i32 12946, i32 13555, i32 14178, i32 14815, i32 15466, i32 16131, i32 16810, i32 17503, i32 18210, i32 18931, i32 19666, i32 20415, i32 21178, i32 21955, i32 22746, i32 23551, i32 24370, i32 25203, i32 26050, i32 26911, i32 27786], align 4
@d = private global [72 x i32] [i32 1, i32 14, i32 27, i32 40, i32 53, i32 66, i32 79, i32 92, i32 105, i32 118, i32 131, i32 144, i32 157, i32 170, i32 183, i32 196, i32 209, i32 222, i32 235, i32 248, i32 261, i32 274, i32 287, i32 300, i32 313, i32 326, i32 339, i32 352, i32 365, i32 378, i32 391, i32 404, i32 417, i32 430, i32 443, i32 456, i32 469, i32 482, i32 495, i32 508, i32 521, i32 534, i32 547, i32 560, i32 573, i32 586, i32 599, i32 612, i32 625, i32 638, i32 651, i32 664, i32 677, i32 690, i32 703, i32 716, i32 729, i32 742, i32 755, i32 768, i32 781, i32 794, i32 807, i32 820, i32 833, i32 846, i32 859, i32 872, i32 885, i32 898, i32 911, i32 924], align 4
@d2 = private global [72 x i32] [i32 2, i32 7, i32 12, i32 -1, i32 22, i32 27, i32 32, i32 37, i32 42, i32 47, i32 52, i32 57, i32 62, i32 67, i32 72, i32 77, i32 82, i32 87, i32 92, i32 97, i32 102, i32 107, i32 112, i32 117, i32 122, i32 127, i32 132, i32 137, i32 142, i32 147, i32 152, i32 157, i32 162, i32 167, i32 172, i32 177, i32 182, i32 187, i32 192, i32 197, i32 202, i32 207, i32 212, i32 217, i32 222, i32 227, i32 232, i32 237, i32 242, i32 247, i32 252, i32 257, i32 262, i32 267, i32 272, i32 277, i32 282, i32 287, i32 292, i32 297, i32 302, i32 307, i32 312, i32 317, i32 322, i32 327, i32 332, i32 337, i32 342, i32 347, i32 352, i32 357], align 4

@n0 = private constant [18 x i8] c"resume_cold 0 5 d\00"
@n1 = private constant [18 x i8] c"resume_cold 1 5 d\00"
@n2 = private constant [19 x i8] c"resume_cold 41 5 d\00"
@n3 = private constant [18 x i8] c"resume_cold 1 0 d\00"
@n4 = private constant [19 x i8] c"resume_cold 41 0 d\00"
@n5 = private constant [19 x i8] c"resume_cold 1 5 d2\00"
@n6 = private constant [20 x i8] c"resume_cold 41 5 d2\00"
@n7 = private constant [19 x i8] c"read_in_loop 0 5 d\00"
@n8 = private constant [19 x i8] c"read_in_loop 1 5 d\00"
@n9 = private constant [20 x i8] c"read_in_loop 41 5 d\00"
@n10 = private constant [19 x i8] c"read_in_loop 1 0 d\00"
@n11 = private constant [20 x i8] c"read_in_loop 41 0 d\00"
@n12 = private constant [20 x i8] c"read_in_loop 1 5 d2\00"
@n13 = private constant [21 x i8] c"read_in_loop 41 5 d2\00"
@n14 = private constant [20 x i8] c"updated_value 0 5 d\00"
@n15 = private constant [20 x i8] c"updated_value 1 5 d\00"
@n16 = private constant [21 x i8] c"updated_value 41 5 d\00"
@n17 = private constant [20 x i8] c"updated_value 1 0 d\00"
@n18 = private constant [21 x i8] c"updated_value 41 0 d\00"
@n19 = private constant [21 x i8] c"updated_value 1 5 d2\00"
@n20 = private constant [22 x i8] c"updated_value 41 5 d2\00"
@n21 = private constant [15 x i8] c"hot_exit 0 5 d\00"
@n22 = private constant [15 x i8] c"hot_exit 1 5 d\00"
@n23 = private constant [16 x i8] c"hot_exit 41 5 d\00"
@n24 = private constant [15 x i8] c"hot_exit 1 0 d\00"
@n25 = private constant [16 x i8] c"hot_exit 41 0 d\00"
@n26 = private constant [16 x i8] c"hot_exit 1 5 d2\00"
@n27 = private constant [17 x i8] c"hot_exit 41 5 d2\00"
@n28 = private constant [22 x i8] c"header_register 0 5 d\00"
@n29 = private constant [22 x i8] c"header_register 1 5 d\00"
@n30 = private constant [23 x i8] c"header_register 41 5 d\00"
@n31 = private constant [22 x i8] c"header_register 1 0 d\00"
@n32 = private constant [23 x i8] c"header_register 41 0 d\00"
@n33 = private constant [23 x i8] c"header_register 1 5 d2\00"
@n34 = private constant [24 x i8] c"header_register 41 5 d2\00"
@n35 = private constant [16 x i8] c"dead_end_join 0\00"
@n36 = private constant [16 x i8] c"dead_end_join 5\00"
@n37 = private constant [17 x i8] c"dead_end_join 45\00"
@n38 = private constant [15 x i8] c"nested_outer 0\00"
@n39 = private constant [15 x i8] c"nested_outer 5\00"
@n40 = private constant [16 x i8] c"nested_outer 45\00"

define internal i32 @check(i32 %got, i32 %want, ptr %name) {
  %bad = icmp ne i32 %got, %want
  br i1 %bad, label %fail, label %ok
fail:
  %printed = call i32 @puts(ptr %name)
  ret i32 1
ok:
  ret i32 0
}

define i32 @main() {
  %r0 = call i32 @resume_cold(ptr @s, i32 0, ptr @d, i32 5)
  %c0 = call i32 @check(i32 %r0, i32 -1348172471, ptr @n0)
  %t0 = add i32 0, %c0
  %r1 = call i32 @resume_cold(ptr @s, i32 1, ptr @d, i32 5)
  %c1 = call i32 @check(i32 %r1, i32 1107211652, ptr @n1)
  %t1 = add i32 %t0, %c1
  %r2 = call i32 @resume_cold(ptr @s, i32 41, ptr @d, i32 5)
  %c2 = call i32 @check(i32 %r2, i32 1829071389, ptr @n2)
  %t2 = add i32 %t1, %c2
  %r3 = call i32 @resume_cold(ptr @s, i32 1, ptr @d, i32 0)
  %c3 = call i32 @check(i32 %r3, i32 1593485128, ptr @n3)
  %t3 = add i32 %t2, %c3
  %r4 = call i32 @resume_cold(ptr @s, i32 41, ptr @d, i32 0)
  %c4 = call i32 @check(i32 %r4, i32 1434072629, ptr @n4)
  %t4 = add i32 %t3, %c4
  %r5 = call i32 @resume_cold(ptr @s, i32 1, ptr @d2, i32 5)
  %c5 = call i32 @check(i32 %r5, i32 -1362892617, ptr @n5)
  %t5 = add i32 %t4, %c5
  %r6 = call i32 @resume_cold(ptr @s, i32 41, ptr @d2, i32 5)
  %c6 = call i32 @check(i32 %r6, i32 447798320, ptr @n6)
  %t6 = add i32 %t5, %c6
  %r7 = call i32 @read_in_loop(ptr @s, i32 0, ptr @d, i32 5)
  %c7 = call i32 @check(i32 %r7, i32 -1348172471, ptr @n7)
  %t7 = add i32 %t6, %c7
  %r8 = call i32 @read_in_loop(ptr @s, i32 1, ptr @d, i32 5)
  %c8 = call i32 @check(i32 %r8, i32 -415888382, ptr @n8)
  %t8 = add i32 %t7, %c8
  %r9 = call i32 @read_in_loop(ptr @s, i32 41, ptr @d, i32 5)
  %c9 = call i32 @check(i32 %r9, i32 270525275, ptr @n9)
  %t9 = add i32 %t8, %c9
  %r10 = call i32 @read_in_loop(ptr @s, i32 1, ptr @d, i32 0)
  %c10 = call i32 @check(i32 %r10, i32 1593485128, ptr @n10)
  %t10 = add i32 %t9, %c10
  %r11 = call i32 @read_in_loop(ptr @s, i32 41, ptr @d, i32 0)
  %c11 = call i32 @check(i32 %r11, i32 -1948754273, ptr @n11)
  %t11 = add i32 %t10, %c11
  %r12 = call i32 @read_in_loop(ptr @s, i32 1, ptr @d2, i32 5)
  %c12 = call i32 @check(i32 %r12, i32 -438936863, ptr @n12)
  %t12 = add i32 %t11, %c12
  %r13 = call i32 @read_in_loop(ptr @s, i32 41, ptr @d2, i32 5)
  %c13 = call i32 @check(i32 %r13, i32 -1110747794, ptr @n13)
  %t13 = add i32 %t12, %c13
  %r14 = call i32 @updated_value(ptr @s, i32 0, ptr @d, i32 5)
  %c14 = call i32 @check(i32 %r14, i32 -1348172472, ptr @n14)
  %t14 = add i32 %t13, %c14
  %r15 = call i32 @updated_value(ptr @s, i32 1, ptr @d, i32 5)
  %c15 = call i32 @check(i32 %r15, i32 1107176587, ptr @n15)
  %t15 = add i32 %t14, %c15
  %r16 = call i32 @updated_value(ptr @s, i32 41, ptr @d, i32 5)
  %c16 = call i32 @check(i32 %r16, i32 1829070679, ptr @n16)
  %t16 = add i32 %t15, %c16
  %r17 = call i32 @updated_value(ptr @s, i32 1, ptr @d, i32 0)
  %c17 = call i32 @check(i32 %r17, i32 1593485135, ptr @n17)
  %t17 = add i32 %t16, %c17
  %r18 = call i32 @updated_value(ptr @s, i32 41, ptr @d, i32 0)
  %c18 = call i32 @check(i32 %r18, i32 1434072639, ptr @n18)
  %t18 = add i32 %t17, %c18
  %r19 = call i32 @updated_value(ptr @s, i32 1, ptr @d2, i32 5)
  %c19 = call i32 @check(i32 %r19, i32 -1362894615, ptr @n19)
  %t19 = add i32 %t18, %c19
  %r20 = call i32 @updated_value(ptr @s, i32 41, ptr @d2, i32 5)
  %c20 = call i32 @check(i32 %r20, i32 447795581, ptr @n20)
  %t20 = add i32 %t19, %c20
  %r21 = call i32 @hot_exit(ptr @s, i32 0, ptr @d, i32 5)
  %c21 = call i32 @check(i32 %r21, i32 -1348172471, ptr @n21)
  %t21 = add i32 %t20, %c21
  %r22 = call i32 @hot_exit(ptr @s, i32 1, ptr @d, i32 5)
  %c22 = call i32 @check(i32 %r22, i32 1107211652, ptr @n22)
  %t22 = add i32 %t21, %c22
  %r23 = call i32 @hot_exit(ptr @s, i32 41, ptr @d, i32 5)
  %c23 = call i32 @check(i32 %r23, i32 1829071389, ptr @n23)
  %t23 = add i32 %t22, %c23
  %r24 = call i32 @hot_exit(ptr @s, i32 1, ptr @d, i32 0)
  %c24 = call i32 @check(i32 %r24, i32 1593485128, ptr @n24)
  %t24 = add i32 %t23, %c24
  %r25 = call i32 @hot_exit(ptr @s, i32 41, ptr @d, i32 0)
  %c25 = call i32 @check(i32 %r25, i32 1434072629, ptr @n25)
  %t25 = add i32 %t24, %c25
  %r26 = call i32 @hot_exit(ptr @s, i32 1, ptr @d2, i32 5)
  %c26 = call i32 @check(i32 %r26, i32 -1362892617, ptr @n26)
  %t26 = add i32 %t25, %c26
  %r27 = call i32 @hot_exit(ptr @s, i32 41, ptr @d2, i32 5)
  %c27 = call i32 @check(i32 %r27, i32 447798320, ptr @n27)
  %t27 = add i32 %t26, %c27
  %r28 = call i32 @header_register(ptr @s, i32 0, ptr @d, i32 5)
  %c28 = call i32 @check(i32 %r28, i32 427357237, ptr @n28)
  %t28 = add i32 %t27, %c28
  %r29 = call i32 @header_register(ptr @s, i32 1, ptr @d, i32 5)
  %c29 = call i32 @check(i32 %r29, i32 -1449912527, ptr @n29)
  %t29 = add i32 %t28, %c29
  %r30 = call i32 @header_register(ptr @s, i32 41, ptr @d, i32 5)
  %c30 = call i32 @check(i32 %r30, i32 1309164325, ptr @n30)
  %t30 = add i32 %t29, %c30
  %r31 = call i32 @header_register(ptr @s, i32 1, ptr @d, i32 0)
  %c31 = call i32 @check(i32 %r31, i32 -1315453098, ptr @n31)
  %t31 = add i32 %t30, %c31
  %r32 = call i32 @header_register(ptr @s, i32 41, ptr @d, i32 0)
  %c32 = call i32 @check(i32 %r32, i32 -676709003, ptr @n32)
  %t32 = add i32 %t31, %c32
  %r33 = call i32 @header_register(ptr @s, i32 1, ptr @d2, i32 5)
  %c33 = call i32 @check(i32 %r33, i32 -2000682641, ptr @n33)
  %t33 = add i32 %t32, %c33
  %r34 = call i32 @header_register(ptr @s, i32 41, ptr @d2, i32 5)
  %c34 = call i32 @check(i32 %r34, i32 192110578, ptr @n34)
  %t34 = add i32 %t33, %c34
  %r35 = call i32 @dead_end_join(ptr @s, ptr @d, i32 0)
  %c35 = call i32 @check(i32 %r35, i32 1593485128, ptr @n35)
  %t35 = add i32 %t34, %c35
  %r36 = call i32 @dead_end_join(ptr @s, ptr @d, i32 5)
  %c36 = call i32 @check(i32 %r36, i32 -172619950, ptr @n36)
  %t36 = add i32 %t35, %c36
  %r37 = call i32 @dead_end_join(ptr @s, ptr @d, i32 45)
  %c37 = call i32 @check(i32 %r37, i32 2096469628, ptr @n37)
  %t37 = add i32 %t36, %c37
  %r38 = call i32 @nested_outer(ptr @s, ptr @d, i32 0)
  %c38 = call i32 @check(i32 %r38, i32 1593485128, ptr @n38)
  %t38 = add i32 %t37, %c38
  %r39 = call i32 @nested_outer(ptr @s, ptr @d, i32 5)
  %c39 = call i32 @check(i32 %r39, i32 1950206602, ptr @n39)
  %t39 = add i32 %t38, %c39
  %r40 = call i32 @nested_outer(ptr @s, ptr @d, i32 45)
  %c40 = call i32 @check(i32 %r40, i32 -1093230988, ptr @n40)
  %t40 = add i32 %t39, %c40
  ret i32 %t40
}
