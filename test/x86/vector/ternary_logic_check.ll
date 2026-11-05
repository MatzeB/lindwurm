target triple = "x86_64-unknown-linux-gnu"

declare i32 @puts(ptr)
define i1 @check(i32 %actual, i32 %expected, ptr %name) {
  %ok = icmp eq i32 %actual, %expected
  br i1 %ok, label %done, label %failed
failed:
  call i32 @puts(ptr %name)
  br label %done
done:
  ret i1 %ok
}
declare void @logic_4_and_and(ptr, ptr, ptr, ptr)
declare void @logic_4_and_or(ptr, ptr, ptr, ptr)
declare void @logic_4_and_xor(ptr, ptr, ptr, ptr)
declare void @logic_4_or_and(ptr, ptr, ptr, ptr)
declare void @logic_4_or_or(ptr, ptr, ptr, ptr)
declare void @logic_4_or_xor(ptr, ptr, ptr, ptr)
declare void @logic_4_xor_and(ptr, ptr, ptr, ptr)
declare void @logic_4_xor_or(ptr, ptr, ptr, ptr)
declare void @logic_4_xor_xor(ptr, ptr, ptr, ptr)
declare void @logic_8_and_and(ptr, ptr, ptr, ptr)
declare void @logic_8_and_or(ptr, ptr, ptr, ptr)
declare void @logic_8_and_xor(ptr, ptr, ptr, ptr)
declare void @logic_8_or_and(ptr, ptr, ptr, ptr)
declare void @logic_8_or_or(ptr, ptr, ptr, ptr)
declare void @logic_8_or_xor(ptr, ptr, ptr, ptr)
declare void @logic_8_xor_and(ptr, ptr, ptr, ptr)
declare void @logic_8_xor_or(ptr, ptr, ptr, ptr)
declare void @logic_8_xor_xor(ptr, ptr, ptr, ptr)
declare void @logic_16_and_and(ptr, ptr, ptr, ptr)
declare void @logic_16_and_or(ptr, ptr, ptr, ptr)
declare void @logic_16_and_xor(ptr, ptr, ptr, ptr)
declare void @logic_16_or_and(ptr, ptr, ptr, ptr)
declare void @logic_16_or_or(ptr, ptr, ptr, ptr)
declare void @logic_16_or_xor(ptr, ptr, ptr, ptr)
declare void @logic_16_xor_and(ptr, ptr, ptr, ptr)
declare void @logic_16_xor_or(ptr, ptr, ptr, ptr)
declare void @logic_16_xor_xor(ptr, ptr, ptr, ptr)
define i32 @main() {
entry:
  %ap = alloca [16 x i32], align 32
  %bp = alloca [16 x i32], align 32
  %cp = alloca [16 x i32], align 32
  %out = alloca [16 x i32], align 32
  br label %fill
fill:
  %i = phi i32 [0, %entry], [%next, %fill]
  %a = mul i32 %i, 1431655765
  %b = mul i32 %i, 858993459
  %c = mul i32 %i, 252645135
  %pa = getelementptr i32, ptr %ap, i32 %i
  %pb = getelementptr i32, ptr %bp, i32 %i
  %pc = getelementptr i32, ptr %cp, i32 %i
  store i32 %a, ptr %pa
  store i32 %b, ptr %pb
  store i32 %c, ptr %pc
  %next = add i32 %i, 1
  %more = icmp ult i32 %next, 16
  br i1 %more, label %fill, label %call0

call0:
  call void @logic_4_and_and(ptr %ap, ptr %bp, ptr %cp, ptr %out)
  br label %check0
check0:
  %j0 = phi i32 [0, %call0], [%n0, %advance0]
  %pa0 = getelementptr i32, ptr %ap, i32 %j0
  %pb0 = getelementptr i32, ptr %bp, i32 %j0
  %pc0 = getelementptr i32, ptr %cp, i32 %j0
  %po0 = getelementptr i32, ptr %out, i32 %j0
  %a0 = load i32, ptr %pa0
  %b0 = load i32, ptr %pb0
  %c0 = load i32, ptr %pc0
  %ab0 = and i32 %a0, %b0
  %expected0 = and i32 %ab0, %c0
  %actual0 = load i32, ptr %po0
  %ok0 = call i1 @check(i32 %actual0, i32 %expected0, ptr @name0)
  br i1 %ok0, label %advance0, label %fail
advance0:
  %n0 = add i32 %j0, 1
  %more0 = icmp ult i32 %n0, 4
  br i1 %more0, label %check0, label %call1

call1:
  call void @logic_4_and_or(ptr %ap, ptr %bp, ptr %cp, ptr %out)
  br label %check1
check1:
  %j1 = phi i32 [0, %call1], [%n1, %advance1]
  %pa1 = getelementptr i32, ptr %ap, i32 %j1
  %pb1 = getelementptr i32, ptr %bp, i32 %j1
  %pc1 = getelementptr i32, ptr %cp, i32 %j1
  %po1 = getelementptr i32, ptr %out, i32 %j1
  %a1 = load i32, ptr %pa1
  %b1 = load i32, ptr %pb1
  %c1 = load i32, ptr %pc1
  %ab1 = and i32 %a1, %b1
  %expected1 = or i32 %ab1, %c1
  %actual1 = load i32, ptr %po1
  %ok1 = call i1 @check(i32 %actual1, i32 %expected1, ptr @name1)
  br i1 %ok1, label %advance1, label %fail
advance1:
  %n1 = add i32 %j1, 1
  %more1 = icmp ult i32 %n1, 4
  br i1 %more1, label %check1, label %call2

call2:
  call void @logic_4_and_xor(ptr %ap, ptr %bp, ptr %cp, ptr %out)
  br label %check2
check2:
  %j2 = phi i32 [0, %call2], [%n2, %advance2]
  %pa2 = getelementptr i32, ptr %ap, i32 %j2
  %pb2 = getelementptr i32, ptr %bp, i32 %j2
  %pc2 = getelementptr i32, ptr %cp, i32 %j2
  %po2 = getelementptr i32, ptr %out, i32 %j2
  %a2 = load i32, ptr %pa2
  %b2 = load i32, ptr %pb2
  %c2 = load i32, ptr %pc2
  %ab2 = and i32 %a2, %b2
  %expected2 = xor i32 %ab2, %c2
  %actual2 = load i32, ptr %po2
  %ok2 = call i1 @check(i32 %actual2, i32 %expected2, ptr @name2)
  br i1 %ok2, label %advance2, label %fail
advance2:
  %n2 = add i32 %j2, 1
  %more2 = icmp ult i32 %n2, 4
  br i1 %more2, label %check2, label %call3

call3:
  call void @logic_4_or_and(ptr %ap, ptr %bp, ptr %cp, ptr %out)
  br label %check3
check3:
  %j3 = phi i32 [0, %call3], [%n3, %advance3]
  %pa3 = getelementptr i32, ptr %ap, i32 %j3
  %pb3 = getelementptr i32, ptr %bp, i32 %j3
  %pc3 = getelementptr i32, ptr %cp, i32 %j3
  %po3 = getelementptr i32, ptr %out, i32 %j3
  %a3 = load i32, ptr %pa3
  %b3 = load i32, ptr %pb3
  %c3 = load i32, ptr %pc3
  %ab3 = or i32 %a3, %b3
  %expected3 = and i32 %ab3, %c3
  %actual3 = load i32, ptr %po3
  %ok3 = call i1 @check(i32 %actual3, i32 %expected3, ptr @name3)
  br i1 %ok3, label %advance3, label %fail
advance3:
  %n3 = add i32 %j3, 1
  %more3 = icmp ult i32 %n3, 4
  br i1 %more3, label %check3, label %call4

call4:
  call void @logic_4_or_or(ptr %ap, ptr %bp, ptr %cp, ptr %out)
  br label %check4
check4:
  %j4 = phi i32 [0, %call4], [%n4, %advance4]
  %pa4 = getelementptr i32, ptr %ap, i32 %j4
  %pb4 = getelementptr i32, ptr %bp, i32 %j4
  %pc4 = getelementptr i32, ptr %cp, i32 %j4
  %po4 = getelementptr i32, ptr %out, i32 %j4
  %a4 = load i32, ptr %pa4
  %b4 = load i32, ptr %pb4
  %c4 = load i32, ptr %pc4
  %ab4 = or i32 %a4, %b4
  %expected4 = or i32 %ab4, %c4
  %actual4 = load i32, ptr %po4
  %ok4 = call i1 @check(i32 %actual4, i32 %expected4, ptr @name4)
  br i1 %ok4, label %advance4, label %fail
advance4:
  %n4 = add i32 %j4, 1
  %more4 = icmp ult i32 %n4, 4
  br i1 %more4, label %check4, label %call5

call5:
  call void @logic_4_or_xor(ptr %ap, ptr %bp, ptr %cp, ptr %out)
  br label %check5
check5:
  %j5 = phi i32 [0, %call5], [%n5, %advance5]
  %pa5 = getelementptr i32, ptr %ap, i32 %j5
  %pb5 = getelementptr i32, ptr %bp, i32 %j5
  %pc5 = getelementptr i32, ptr %cp, i32 %j5
  %po5 = getelementptr i32, ptr %out, i32 %j5
  %a5 = load i32, ptr %pa5
  %b5 = load i32, ptr %pb5
  %c5 = load i32, ptr %pc5
  %ab5 = or i32 %a5, %b5
  %expected5 = xor i32 %ab5, %c5
  %actual5 = load i32, ptr %po5
  %ok5 = call i1 @check(i32 %actual5, i32 %expected5, ptr @name5)
  br i1 %ok5, label %advance5, label %fail
advance5:
  %n5 = add i32 %j5, 1
  %more5 = icmp ult i32 %n5, 4
  br i1 %more5, label %check5, label %call6

call6:
  call void @logic_4_xor_and(ptr %ap, ptr %bp, ptr %cp, ptr %out)
  br label %check6
check6:
  %j6 = phi i32 [0, %call6], [%n6, %advance6]
  %pa6 = getelementptr i32, ptr %ap, i32 %j6
  %pb6 = getelementptr i32, ptr %bp, i32 %j6
  %pc6 = getelementptr i32, ptr %cp, i32 %j6
  %po6 = getelementptr i32, ptr %out, i32 %j6
  %a6 = load i32, ptr %pa6
  %b6 = load i32, ptr %pb6
  %c6 = load i32, ptr %pc6
  %ab6 = xor i32 %a6, %b6
  %expected6 = and i32 %ab6, %c6
  %actual6 = load i32, ptr %po6
  %ok6 = call i1 @check(i32 %actual6, i32 %expected6, ptr @name6)
  br i1 %ok6, label %advance6, label %fail
advance6:
  %n6 = add i32 %j6, 1
  %more6 = icmp ult i32 %n6, 4
  br i1 %more6, label %check6, label %call7

call7:
  call void @logic_4_xor_or(ptr %ap, ptr %bp, ptr %cp, ptr %out)
  br label %check7
check7:
  %j7 = phi i32 [0, %call7], [%n7, %advance7]
  %pa7 = getelementptr i32, ptr %ap, i32 %j7
  %pb7 = getelementptr i32, ptr %bp, i32 %j7
  %pc7 = getelementptr i32, ptr %cp, i32 %j7
  %po7 = getelementptr i32, ptr %out, i32 %j7
  %a7 = load i32, ptr %pa7
  %b7 = load i32, ptr %pb7
  %c7 = load i32, ptr %pc7
  %ab7 = xor i32 %a7, %b7
  %expected7 = or i32 %ab7, %c7
  %actual7 = load i32, ptr %po7
  %ok7 = call i1 @check(i32 %actual7, i32 %expected7, ptr @name7)
  br i1 %ok7, label %advance7, label %fail
advance7:
  %n7 = add i32 %j7, 1
  %more7 = icmp ult i32 %n7, 4
  br i1 %more7, label %check7, label %call8

call8:
  call void @logic_4_xor_xor(ptr %ap, ptr %bp, ptr %cp, ptr %out)
  br label %check8
check8:
  %j8 = phi i32 [0, %call8], [%n8, %advance8]
  %pa8 = getelementptr i32, ptr %ap, i32 %j8
  %pb8 = getelementptr i32, ptr %bp, i32 %j8
  %pc8 = getelementptr i32, ptr %cp, i32 %j8
  %po8 = getelementptr i32, ptr %out, i32 %j8
  %a8 = load i32, ptr %pa8
  %b8 = load i32, ptr %pb8
  %c8 = load i32, ptr %pc8
  %ab8 = xor i32 %a8, %b8
  %expected8 = xor i32 %ab8, %c8
  %actual8 = load i32, ptr %po8
  %ok8 = call i1 @check(i32 %actual8, i32 %expected8, ptr @name8)
  br i1 %ok8, label %advance8, label %fail
advance8:
  %n8 = add i32 %j8, 1
  %more8 = icmp ult i32 %n8, 4
  br i1 %more8, label %check8, label %call9

call9:
  call void @logic_8_and_and(ptr %ap, ptr %bp, ptr %cp, ptr %out)
  br label %check9
check9:
  %j9 = phi i32 [0, %call9], [%n9, %advance9]
  %pa9 = getelementptr i32, ptr %ap, i32 %j9
  %pb9 = getelementptr i32, ptr %bp, i32 %j9
  %pc9 = getelementptr i32, ptr %cp, i32 %j9
  %po9 = getelementptr i32, ptr %out, i32 %j9
  %a9 = load i32, ptr %pa9
  %b9 = load i32, ptr %pb9
  %c9 = load i32, ptr %pc9
  %ab9 = and i32 %a9, %b9
  %expected9 = and i32 %ab9, %c9
  %actual9 = load i32, ptr %po9
  %ok9 = call i1 @check(i32 %actual9, i32 %expected9, ptr @name9)
  br i1 %ok9, label %advance9, label %fail
advance9:
  %n9 = add i32 %j9, 1
  %more9 = icmp ult i32 %n9, 8
  br i1 %more9, label %check9, label %call10

call10:
  call void @logic_8_and_or(ptr %ap, ptr %bp, ptr %cp, ptr %out)
  br label %check10
check10:
  %j10 = phi i32 [0, %call10], [%n10, %advance10]
  %pa10 = getelementptr i32, ptr %ap, i32 %j10
  %pb10 = getelementptr i32, ptr %bp, i32 %j10
  %pc10 = getelementptr i32, ptr %cp, i32 %j10
  %po10 = getelementptr i32, ptr %out, i32 %j10
  %a10 = load i32, ptr %pa10
  %b10 = load i32, ptr %pb10
  %c10 = load i32, ptr %pc10
  %ab10 = and i32 %a10, %b10
  %expected10 = or i32 %ab10, %c10
  %actual10 = load i32, ptr %po10
  %ok10 = call i1 @check(i32 %actual10, i32 %expected10, ptr @name10)
  br i1 %ok10, label %advance10, label %fail
advance10:
  %n10 = add i32 %j10, 1
  %more10 = icmp ult i32 %n10, 8
  br i1 %more10, label %check10, label %call11

call11:
  call void @logic_8_and_xor(ptr %ap, ptr %bp, ptr %cp, ptr %out)
  br label %check11
check11:
  %j11 = phi i32 [0, %call11], [%n11, %advance11]
  %pa11 = getelementptr i32, ptr %ap, i32 %j11
  %pb11 = getelementptr i32, ptr %bp, i32 %j11
  %pc11 = getelementptr i32, ptr %cp, i32 %j11
  %po11 = getelementptr i32, ptr %out, i32 %j11
  %a11 = load i32, ptr %pa11
  %b11 = load i32, ptr %pb11
  %c11 = load i32, ptr %pc11
  %ab11 = and i32 %a11, %b11
  %expected11 = xor i32 %ab11, %c11
  %actual11 = load i32, ptr %po11
  %ok11 = call i1 @check(i32 %actual11, i32 %expected11, ptr @name11)
  br i1 %ok11, label %advance11, label %fail
advance11:
  %n11 = add i32 %j11, 1
  %more11 = icmp ult i32 %n11, 8
  br i1 %more11, label %check11, label %call12

call12:
  call void @logic_8_or_and(ptr %ap, ptr %bp, ptr %cp, ptr %out)
  br label %check12
check12:
  %j12 = phi i32 [0, %call12], [%n12, %advance12]
  %pa12 = getelementptr i32, ptr %ap, i32 %j12
  %pb12 = getelementptr i32, ptr %bp, i32 %j12
  %pc12 = getelementptr i32, ptr %cp, i32 %j12
  %po12 = getelementptr i32, ptr %out, i32 %j12
  %a12 = load i32, ptr %pa12
  %b12 = load i32, ptr %pb12
  %c12 = load i32, ptr %pc12
  %ab12 = or i32 %a12, %b12
  %expected12 = and i32 %ab12, %c12
  %actual12 = load i32, ptr %po12
  %ok12 = call i1 @check(i32 %actual12, i32 %expected12, ptr @name12)
  br i1 %ok12, label %advance12, label %fail
advance12:
  %n12 = add i32 %j12, 1
  %more12 = icmp ult i32 %n12, 8
  br i1 %more12, label %check12, label %call13

call13:
  call void @logic_8_or_or(ptr %ap, ptr %bp, ptr %cp, ptr %out)
  br label %check13
check13:
  %j13 = phi i32 [0, %call13], [%n13, %advance13]
  %pa13 = getelementptr i32, ptr %ap, i32 %j13
  %pb13 = getelementptr i32, ptr %bp, i32 %j13
  %pc13 = getelementptr i32, ptr %cp, i32 %j13
  %po13 = getelementptr i32, ptr %out, i32 %j13
  %a13 = load i32, ptr %pa13
  %b13 = load i32, ptr %pb13
  %c13 = load i32, ptr %pc13
  %ab13 = or i32 %a13, %b13
  %expected13 = or i32 %ab13, %c13
  %actual13 = load i32, ptr %po13
  %ok13 = call i1 @check(i32 %actual13, i32 %expected13, ptr @name13)
  br i1 %ok13, label %advance13, label %fail
advance13:
  %n13 = add i32 %j13, 1
  %more13 = icmp ult i32 %n13, 8
  br i1 %more13, label %check13, label %call14

call14:
  call void @logic_8_or_xor(ptr %ap, ptr %bp, ptr %cp, ptr %out)
  br label %check14
check14:
  %j14 = phi i32 [0, %call14], [%n14, %advance14]
  %pa14 = getelementptr i32, ptr %ap, i32 %j14
  %pb14 = getelementptr i32, ptr %bp, i32 %j14
  %pc14 = getelementptr i32, ptr %cp, i32 %j14
  %po14 = getelementptr i32, ptr %out, i32 %j14
  %a14 = load i32, ptr %pa14
  %b14 = load i32, ptr %pb14
  %c14 = load i32, ptr %pc14
  %ab14 = or i32 %a14, %b14
  %expected14 = xor i32 %ab14, %c14
  %actual14 = load i32, ptr %po14
  %ok14 = call i1 @check(i32 %actual14, i32 %expected14, ptr @name14)
  br i1 %ok14, label %advance14, label %fail
advance14:
  %n14 = add i32 %j14, 1
  %more14 = icmp ult i32 %n14, 8
  br i1 %more14, label %check14, label %call15

call15:
  call void @logic_8_xor_and(ptr %ap, ptr %bp, ptr %cp, ptr %out)
  br label %check15
check15:
  %j15 = phi i32 [0, %call15], [%n15, %advance15]
  %pa15 = getelementptr i32, ptr %ap, i32 %j15
  %pb15 = getelementptr i32, ptr %bp, i32 %j15
  %pc15 = getelementptr i32, ptr %cp, i32 %j15
  %po15 = getelementptr i32, ptr %out, i32 %j15
  %a15 = load i32, ptr %pa15
  %b15 = load i32, ptr %pb15
  %c15 = load i32, ptr %pc15
  %ab15 = xor i32 %a15, %b15
  %expected15 = and i32 %ab15, %c15
  %actual15 = load i32, ptr %po15
  %ok15 = call i1 @check(i32 %actual15, i32 %expected15, ptr @name15)
  br i1 %ok15, label %advance15, label %fail
advance15:
  %n15 = add i32 %j15, 1
  %more15 = icmp ult i32 %n15, 8
  br i1 %more15, label %check15, label %call16

call16:
  call void @logic_8_xor_or(ptr %ap, ptr %bp, ptr %cp, ptr %out)
  br label %check16
check16:
  %j16 = phi i32 [0, %call16], [%n16, %advance16]
  %pa16 = getelementptr i32, ptr %ap, i32 %j16
  %pb16 = getelementptr i32, ptr %bp, i32 %j16
  %pc16 = getelementptr i32, ptr %cp, i32 %j16
  %po16 = getelementptr i32, ptr %out, i32 %j16
  %a16 = load i32, ptr %pa16
  %b16 = load i32, ptr %pb16
  %c16 = load i32, ptr %pc16
  %ab16 = xor i32 %a16, %b16
  %expected16 = or i32 %ab16, %c16
  %actual16 = load i32, ptr %po16
  %ok16 = call i1 @check(i32 %actual16, i32 %expected16, ptr @name16)
  br i1 %ok16, label %advance16, label %fail
advance16:
  %n16 = add i32 %j16, 1
  %more16 = icmp ult i32 %n16, 8
  br i1 %more16, label %check16, label %call17

call17:
  call void @logic_8_xor_xor(ptr %ap, ptr %bp, ptr %cp, ptr %out)
  br label %check17
check17:
  %j17 = phi i32 [0, %call17], [%n17, %advance17]
  %pa17 = getelementptr i32, ptr %ap, i32 %j17
  %pb17 = getelementptr i32, ptr %bp, i32 %j17
  %pc17 = getelementptr i32, ptr %cp, i32 %j17
  %po17 = getelementptr i32, ptr %out, i32 %j17
  %a17 = load i32, ptr %pa17
  %b17 = load i32, ptr %pb17
  %c17 = load i32, ptr %pc17
  %ab17 = xor i32 %a17, %b17
  %expected17 = xor i32 %ab17, %c17
  %actual17 = load i32, ptr %po17
  %ok17 = call i1 @check(i32 %actual17, i32 %expected17, ptr @name17)
  br i1 %ok17, label %advance17, label %fail
advance17:
  %n17 = add i32 %j17, 1
  %more17 = icmp ult i32 %n17, 8
  br i1 %more17, label %check17, label %call18

call18:
  call void @logic_16_and_and(ptr %ap, ptr %bp, ptr %cp, ptr %out)
  br label %check18
check18:
  %j18 = phi i32 [0, %call18], [%n18, %advance18]
  %pa18 = getelementptr i32, ptr %ap, i32 %j18
  %pb18 = getelementptr i32, ptr %bp, i32 %j18
  %pc18 = getelementptr i32, ptr %cp, i32 %j18
  %po18 = getelementptr i32, ptr %out, i32 %j18
  %a18 = load i32, ptr %pa18
  %b18 = load i32, ptr %pb18
  %c18 = load i32, ptr %pc18
  %ab18 = and i32 %a18, %b18
  %expected18 = and i32 %ab18, %c18
  %actual18 = load i32, ptr %po18
  %ok18 = call i1 @check(i32 %actual18, i32 %expected18, ptr @name18)
  br i1 %ok18, label %advance18, label %fail
advance18:
  %n18 = add i32 %j18, 1
  %more18 = icmp ult i32 %n18, 16
  br i1 %more18, label %check18, label %call19

call19:
  call void @logic_16_and_or(ptr %ap, ptr %bp, ptr %cp, ptr %out)
  br label %check19
check19:
  %j19 = phi i32 [0, %call19], [%n19, %advance19]
  %pa19 = getelementptr i32, ptr %ap, i32 %j19
  %pb19 = getelementptr i32, ptr %bp, i32 %j19
  %pc19 = getelementptr i32, ptr %cp, i32 %j19
  %po19 = getelementptr i32, ptr %out, i32 %j19
  %a19 = load i32, ptr %pa19
  %b19 = load i32, ptr %pb19
  %c19 = load i32, ptr %pc19
  %ab19 = and i32 %a19, %b19
  %expected19 = or i32 %ab19, %c19
  %actual19 = load i32, ptr %po19
  %ok19 = call i1 @check(i32 %actual19, i32 %expected19, ptr @name19)
  br i1 %ok19, label %advance19, label %fail
advance19:
  %n19 = add i32 %j19, 1
  %more19 = icmp ult i32 %n19, 16
  br i1 %more19, label %check19, label %call20

call20:
  call void @logic_16_and_xor(ptr %ap, ptr %bp, ptr %cp, ptr %out)
  br label %check20
check20:
  %j20 = phi i32 [0, %call20], [%n20, %advance20]
  %pa20 = getelementptr i32, ptr %ap, i32 %j20
  %pb20 = getelementptr i32, ptr %bp, i32 %j20
  %pc20 = getelementptr i32, ptr %cp, i32 %j20
  %po20 = getelementptr i32, ptr %out, i32 %j20
  %a20 = load i32, ptr %pa20
  %b20 = load i32, ptr %pb20
  %c20 = load i32, ptr %pc20
  %ab20 = and i32 %a20, %b20
  %expected20 = xor i32 %ab20, %c20
  %actual20 = load i32, ptr %po20
  %ok20 = call i1 @check(i32 %actual20, i32 %expected20, ptr @name20)
  br i1 %ok20, label %advance20, label %fail
advance20:
  %n20 = add i32 %j20, 1
  %more20 = icmp ult i32 %n20, 16
  br i1 %more20, label %check20, label %call21

call21:
  call void @logic_16_or_and(ptr %ap, ptr %bp, ptr %cp, ptr %out)
  br label %check21
check21:
  %j21 = phi i32 [0, %call21], [%n21, %advance21]
  %pa21 = getelementptr i32, ptr %ap, i32 %j21
  %pb21 = getelementptr i32, ptr %bp, i32 %j21
  %pc21 = getelementptr i32, ptr %cp, i32 %j21
  %po21 = getelementptr i32, ptr %out, i32 %j21
  %a21 = load i32, ptr %pa21
  %b21 = load i32, ptr %pb21
  %c21 = load i32, ptr %pc21
  %ab21 = or i32 %a21, %b21
  %expected21 = and i32 %ab21, %c21
  %actual21 = load i32, ptr %po21
  %ok21 = call i1 @check(i32 %actual21, i32 %expected21, ptr @name21)
  br i1 %ok21, label %advance21, label %fail
advance21:
  %n21 = add i32 %j21, 1
  %more21 = icmp ult i32 %n21, 16
  br i1 %more21, label %check21, label %call22

call22:
  call void @logic_16_or_or(ptr %ap, ptr %bp, ptr %cp, ptr %out)
  br label %check22
check22:
  %j22 = phi i32 [0, %call22], [%n22, %advance22]
  %pa22 = getelementptr i32, ptr %ap, i32 %j22
  %pb22 = getelementptr i32, ptr %bp, i32 %j22
  %pc22 = getelementptr i32, ptr %cp, i32 %j22
  %po22 = getelementptr i32, ptr %out, i32 %j22
  %a22 = load i32, ptr %pa22
  %b22 = load i32, ptr %pb22
  %c22 = load i32, ptr %pc22
  %ab22 = or i32 %a22, %b22
  %expected22 = or i32 %ab22, %c22
  %actual22 = load i32, ptr %po22
  %ok22 = call i1 @check(i32 %actual22, i32 %expected22, ptr @name22)
  br i1 %ok22, label %advance22, label %fail
advance22:
  %n22 = add i32 %j22, 1
  %more22 = icmp ult i32 %n22, 16
  br i1 %more22, label %check22, label %call23

call23:
  call void @logic_16_or_xor(ptr %ap, ptr %bp, ptr %cp, ptr %out)
  br label %check23
check23:
  %j23 = phi i32 [0, %call23], [%n23, %advance23]
  %pa23 = getelementptr i32, ptr %ap, i32 %j23
  %pb23 = getelementptr i32, ptr %bp, i32 %j23
  %pc23 = getelementptr i32, ptr %cp, i32 %j23
  %po23 = getelementptr i32, ptr %out, i32 %j23
  %a23 = load i32, ptr %pa23
  %b23 = load i32, ptr %pb23
  %c23 = load i32, ptr %pc23
  %ab23 = or i32 %a23, %b23
  %expected23 = xor i32 %ab23, %c23
  %actual23 = load i32, ptr %po23
  %ok23 = call i1 @check(i32 %actual23, i32 %expected23, ptr @name23)
  br i1 %ok23, label %advance23, label %fail
advance23:
  %n23 = add i32 %j23, 1
  %more23 = icmp ult i32 %n23, 16
  br i1 %more23, label %check23, label %call24

call24:
  call void @logic_16_xor_and(ptr %ap, ptr %bp, ptr %cp, ptr %out)
  br label %check24
check24:
  %j24 = phi i32 [0, %call24], [%n24, %advance24]
  %pa24 = getelementptr i32, ptr %ap, i32 %j24
  %pb24 = getelementptr i32, ptr %bp, i32 %j24
  %pc24 = getelementptr i32, ptr %cp, i32 %j24
  %po24 = getelementptr i32, ptr %out, i32 %j24
  %a24 = load i32, ptr %pa24
  %b24 = load i32, ptr %pb24
  %c24 = load i32, ptr %pc24
  %ab24 = xor i32 %a24, %b24
  %expected24 = and i32 %ab24, %c24
  %actual24 = load i32, ptr %po24
  %ok24 = call i1 @check(i32 %actual24, i32 %expected24, ptr @name24)
  br i1 %ok24, label %advance24, label %fail
advance24:
  %n24 = add i32 %j24, 1
  %more24 = icmp ult i32 %n24, 16
  br i1 %more24, label %check24, label %call25

call25:
  call void @logic_16_xor_or(ptr %ap, ptr %bp, ptr %cp, ptr %out)
  br label %check25
check25:
  %j25 = phi i32 [0, %call25], [%n25, %advance25]
  %pa25 = getelementptr i32, ptr %ap, i32 %j25
  %pb25 = getelementptr i32, ptr %bp, i32 %j25
  %pc25 = getelementptr i32, ptr %cp, i32 %j25
  %po25 = getelementptr i32, ptr %out, i32 %j25
  %a25 = load i32, ptr %pa25
  %b25 = load i32, ptr %pb25
  %c25 = load i32, ptr %pc25
  %ab25 = xor i32 %a25, %b25
  %expected25 = or i32 %ab25, %c25
  %actual25 = load i32, ptr %po25
  %ok25 = call i1 @check(i32 %actual25, i32 %expected25, ptr @name25)
  br i1 %ok25, label %advance25, label %fail
advance25:
  %n25 = add i32 %j25, 1
  %more25 = icmp ult i32 %n25, 16
  br i1 %more25, label %check25, label %call26

call26:
  call void @logic_16_xor_xor(ptr %ap, ptr %bp, ptr %cp, ptr %out)
  br label %check26
check26:
  %j26 = phi i32 [0, %call26], [%n26, %advance26]
  %pa26 = getelementptr i32, ptr %ap, i32 %j26
  %pb26 = getelementptr i32, ptr %bp, i32 %j26
  %pc26 = getelementptr i32, ptr %cp, i32 %j26
  %po26 = getelementptr i32, ptr %out, i32 %j26
  %a26 = load i32, ptr %pa26
  %b26 = load i32, ptr %pb26
  %c26 = load i32, ptr %pc26
  %ab26 = xor i32 %a26, %b26
  %expected26 = xor i32 %ab26, %c26
  %actual26 = load i32, ptr %po26
  %ok26 = call i1 @check(i32 %actual26, i32 %expected26, ptr @name26)
  br i1 %ok26, label %advance26, label %fail
advance26:
  %n26 = add i32 %j26, 1
  %more26 = icmp ult i32 %n26, 16
  br i1 %more26, label %check26, label %done

fail:
  ret i32 1
done:
  ret i32 0
}
@name0 = private constant [16 x i8] c"logic_4_and_and\00"
@name1 = private constant [15 x i8] c"logic_4_and_or\00"
@name2 = private constant [16 x i8] c"logic_4_and_xor\00"
@name3 = private constant [15 x i8] c"logic_4_or_and\00"
@name4 = private constant [14 x i8] c"logic_4_or_or\00"
@name5 = private constant [15 x i8] c"logic_4_or_xor\00"
@name6 = private constant [16 x i8] c"logic_4_xor_and\00"
@name7 = private constant [15 x i8] c"logic_4_xor_or\00"
@name8 = private constant [16 x i8] c"logic_4_xor_xor\00"
@name9 = private constant [16 x i8] c"logic_8_and_and\00"
@name10 = private constant [15 x i8] c"logic_8_and_or\00"
@name11 = private constant [16 x i8] c"logic_8_and_xor\00"
@name12 = private constant [15 x i8] c"logic_8_or_and\00"
@name13 = private constant [14 x i8] c"logic_8_or_or\00"
@name14 = private constant [15 x i8] c"logic_8_or_xor\00"
@name15 = private constant [16 x i8] c"logic_8_xor_and\00"
@name16 = private constant [15 x i8] c"logic_8_xor_or\00"
@name17 = private constant [16 x i8] c"logic_8_xor_xor\00"
@name18 = private constant [17 x i8] c"logic_16_and_and\00"
@name19 = private constant [16 x i8] c"logic_16_and_or\00"
@name20 = private constant [17 x i8] c"logic_16_and_xor\00"
@name21 = private constant [16 x i8] c"logic_16_or_and\00"
@name22 = private constant [15 x i8] c"logic_16_or_or\00"
@name23 = private constant [16 x i8] c"logic_16_or_xor\00"
@name24 = private constant [17 x i8] c"logic_16_xor_and\00"
@name25 = private constant [16 x i8] c"logic_16_xor_or\00"
@name26 = private constant [17 x i8] c"logic_16_xor_xor\00"
