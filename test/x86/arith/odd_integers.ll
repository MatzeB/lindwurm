; Operations on integers without a machine type. The arguments are truncated from
; i64, so that the bits above the width are anything, and every result is stored,
; as memory holds the integer zero-extended to whole bytes.
target datalayout = "e-m:e-p270:32:32-p271:32:32-p272:64:64-i64:64-i128:128-f80:128-n8:16:32:64-S128"
target triple = "x86_64-unknown-linux-gnu"

define void @t_i1(i64 %a, i64 %b, ptr %out) #0 {
entry:
  %x = trunc i64 %a to i1
  %y = trunc i64 %b to i1
  %p0 = getelementptr i8, ptr %out, i64 0
  store i1 %x, ptr %p0
  %and = and i1 %x, %y
  %p1 = getelementptr i8, ptr %out, i64 8
  store i1 %and, ptr %p1
  %sign = and i1 %x, true
  %p2 = getelementptr i8, ptr %out, i64 16
  store i1 %sign, ptr %p2
  %or = or i1 %x, true
  %p3 = getelementptr i8, ptr %out, i64 24
  store i1 %or, ptr %p3
  %xor = xor i1 %y, true
  %p4 = getelementptr i8, ptr %out, i64 32
  store i1 %xor, ptr %p4
  %slt = icmp slt i1 %x, %y
  %min = select i1 %slt, i1 %x, i1 %y
  %p5 = getelementptr i8, ptr %out, i64 40
  store i1 %min, ptr %p5
  %bit = select i1 %slt, i1 true, i1 false
  %p6 = getelementptr i8, ptr %out, i64 48
  store i1 %bit, ptr %p6
  %ult = icmp ult i1 %x, %y
  br i1 %ult, label %then, label %join
then:
  %flipped = xor i1 %y, true
  br label %join
join:
  %phi = phi i1 [ %flipped, %then ], [ true, %entry ]
  %phi2 = phi i1 [ %x, %then ], [ %y, %entry ]
  %p7 = getelementptr i8, ptr %out, i64 56
  store i1 %phi, ptr %p7
  %p8 = getelementptr i8, ptr %out, i64 64
  store i1 %phi2, ptr %p8
  %phiand = and i1 %phi2, true
  %p9 = getelementptr i8, ptr %out, i64 72
  store i1 %phiand, ptr %p9
  ret void
}

define void @t_i2(i64 %a, i64 %b, ptr %out) #0 {
entry:
  %x = trunc i64 %a to i2
  %y = trunc i64 %b to i2
  %p0 = getelementptr i8, ptr %out, i64 0
  store i2 %x, ptr %p0
  %and = and i2 %x, %y
  %p1 = getelementptr i8, ptr %out, i64 8
  store i2 %and, ptr %p1
  %sign = and i2 %x, -2
  %p2 = getelementptr i8, ptr %out, i64 16
  store i2 %sign, ptr %p2
  %or = or i2 %x, -2
  %p3 = getelementptr i8, ptr %out, i64 24
  store i2 %or, ptr %p3
  %xor = xor i2 %y, -2
  %p4 = getelementptr i8, ptr %out, i64 32
  store i2 %xor, ptr %p4
  %not = xor i2 %x, -1
  %p5 = getelementptr i8, ptr %out, i64 40
  store i2 %not, ptr %p5
  %shl = shl i2 %x, 1
  %p6 = getelementptr i8, ptr %out, i64 48
  store i2 %shl, ptr %p6
  %lshr = lshr i2 %x, 1
  %p7 = getelementptr i8, ptr %out, i64 56
  store i2 %lshr, ptr %p7
  %ashr = ashr i2 %x, 1
  %p8 = getelementptr i8, ptr %out, i64 64
  store i2 %ashr, ptr %p8
  %shlshr = lshr i2 %shl, 1
  %p9 = getelementptr i8, ptr %out, i64 72
  store i2 %shlshr, ptr %p9
  %add = add i2 %x, %y
  %p10 = getelementptr i8, ptr %out, i64 80
  store i2 %add, ptr %p10
  %addsign = add i2 %add, -2
  %p11 = getelementptr i8, ptr %out, i64 88
  store i2 %addsign, ptr %p11
  %mul = mul i2 %x, %y
  %p12 = getelementptr i8, ptr %out, i64 96
  store i2 %mul, ptr %p12
  %slt = icmp slt i2 %x, %y
  %min = select i1 %slt, i2 %x, i2 %y
  %p13 = getelementptr i8, ptr %out, i64 104
  store i2 %min, ptr %p13
  %bit = select i1 %slt, i2 -2, i2 0
  %p14 = getelementptr i8, ptr %out, i64 112
  store i2 %bit, ptr %p14
  %ult = icmp ult i2 %x, %y
  br i1 %ult, label %then, label %join
then:
  %flipped = xor i2 %y, -2
  br label %join
join:
  %phi = phi i2 [ %flipped, %then ], [ -2, %entry ]
  %phi2 = phi i2 [ %x, %then ], [ %y, %entry ]
  %p15 = getelementptr i8, ptr %out, i64 120
  store i2 %phi, ptr %p15
  %p16 = getelementptr i8, ptr %out, i64 128
  store i2 %phi2, ptr %p16
  %phiand = and i2 %phi2, -2
  %p17 = getelementptr i8, ptr %out, i64 136
  store i2 %phiand, ptr %p17
  ret void
}

define void @t_i3(i64 %a, i64 %b, ptr %out) #0 {
entry:
  %x = trunc i64 %a to i3
  %y = trunc i64 %b to i3
  %p0 = getelementptr i8, ptr %out, i64 0
  store i3 %x, ptr %p0
  %and = and i3 %x, %y
  %p1 = getelementptr i8, ptr %out, i64 8
  store i3 %and, ptr %p1
  %sign = and i3 %x, -4
  %p2 = getelementptr i8, ptr %out, i64 16
  store i3 %sign, ptr %p2
  %or = or i3 %x, -4
  %p3 = getelementptr i8, ptr %out, i64 24
  store i3 %or, ptr %p3
  %xor = xor i3 %y, -4
  %p4 = getelementptr i8, ptr %out, i64 32
  store i3 %xor, ptr %p4
  %not = xor i3 %x, -1
  %p5 = getelementptr i8, ptr %out, i64 40
  store i3 %not, ptr %p5
  %shl = shl i3 %x, 1
  %p6 = getelementptr i8, ptr %out, i64 48
  store i3 %shl, ptr %p6
  %lshr = lshr i3 %x, 1
  %p7 = getelementptr i8, ptr %out, i64 56
  store i3 %lshr, ptr %p7
  %ashr = ashr i3 %x, 1
  %p8 = getelementptr i8, ptr %out, i64 64
  store i3 %ashr, ptr %p8
  %shlshr = lshr i3 %shl, 1
  %p9 = getelementptr i8, ptr %out, i64 72
  store i3 %shlshr, ptr %p9
  %add = add i3 %x, %y
  %p10 = getelementptr i8, ptr %out, i64 80
  store i3 %add, ptr %p10
  %addsign = add i3 %add, -4
  %p11 = getelementptr i8, ptr %out, i64 88
  store i3 %addsign, ptr %p11
  %mul = mul i3 %x, %y
  %p12 = getelementptr i8, ptr %out, i64 96
  store i3 %mul, ptr %p12
  %n = and i3 %y, 1
  %shlv = shl i3 %x, %n
  %p13 = getelementptr i8, ptr %out, i64 104
  store i3 %shlv, ptr %p13
  %lshrv = lshr i3 %x, %n
  %p14 = getelementptr i8, ptr %out, i64 112
  store i3 %lshrv, ptr %p14
  %ashrv = ashr i3 %x, %n
  %p15 = getelementptr i8, ptr %out, i64 120
  store i3 %ashrv, ptr %p15
  %slt = icmp slt i3 %x, %y
  %min = select i1 %slt, i3 %x, i3 %y
  %p16 = getelementptr i8, ptr %out, i64 128
  store i3 %min, ptr %p16
  %bit = select i1 %slt, i3 -4, i3 0
  %p17 = getelementptr i8, ptr %out, i64 136
  store i3 %bit, ptr %p17
  %ult = icmp ult i3 %x, %y
  br i1 %ult, label %then, label %join
then:
  %flipped = xor i3 %y, -4
  br label %join
join:
  %phi = phi i3 [ %flipped, %then ], [ -4, %entry ]
  %phi2 = phi i3 [ %x, %then ], [ %y, %entry ]
  %p18 = getelementptr i8, ptr %out, i64 144
  store i3 %phi, ptr %p18
  %p19 = getelementptr i8, ptr %out, i64 152
  store i3 %phi2, ptr %p19
  %phiand = and i3 %phi2, -4
  %p20 = getelementptr i8, ptr %out, i64 160
  store i3 %phiand, ptr %p20
  ret void
}

define void @t_i4(i64 %a, i64 %b, ptr %out) #0 {
entry:
  %x = trunc i64 %a to i4
  %y = trunc i64 %b to i4
  %p0 = getelementptr i8, ptr %out, i64 0
  store i4 %x, ptr %p0
  %and = and i4 %x, %y
  %p1 = getelementptr i8, ptr %out, i64 8
  store i4 %and, ptr %p1
  %sign = and i4 %x, -8
  %p2 = getelementptr i8, ptr %out, i64 16
  store i4 %sign, ptr %p2
  %or = or i4 %x, -8
  %p3 = getelementptr i8, ptr %out, i64 24
  store i4 %or, ptr %p3
  %xor = xor i4 %y, -8
  %p4 = getelementptr i8, ptr %out, i64 32
  store i4 %xor, ptr %p4
  %not = xor i4 %x, -1
  %p5 = getelementptr i8, ptr %out, i64 40
  store i4 %not, ptr %p5
  %shl = shl i4 %x, 2
  %p6 = getelementptr i8, ptr %out, i64 48
  store i4 %shl, ptr %p6
  %lshr = lshr i4 %x, 2
  %p7 = getelementptr i8, ptr %out, i64 56
  store i4 %lshr, ptr %p7
  %ashr = ashr i4 %x, 2
  %p8 = getelementptr i8, ptr %out, i64 64
  store i4 %ashr, ptr %p8
  %shlshr = lshr i4 %shl, 2
  %p9 = getelementptr i8, ptr %out, i64 72
  store i4 %shlshr, ptr %p9
  %add = add i4 %x, %y
  %p10 = getelementptr i8, ptr %out, i64 80
  store i4 %add, ptr %p10
  %addsign = add i4 %add, -8
  %p11 = getelementptr i8, ptr %out, i64 88
  store i4 %addsign, ptr %p11
  %mul = mul i4 %x, %y
  %p12 = getelementptr i8, ptr %out, i64 96
  store i4 %mul, ptr %p12
  %n = and i4 %y, 3
  %shlv = shl i4 %x, %n
  %p13 = getelementptr i8, ptr %out, i64 104
  store i4 %shlv, ptr %p13
  %lshrv = lshr i4 %x, %n
  %p14 = getelementptr i8, ptr %out, i64 112
  store i4 %lshrv, ptr %p14
  %ashrv = ashr i4 %x, %n
  %p15 = getelementptr i8, ptr %out, i64 120
  store i4 %ashrv, ptr %p15
  %slt = icmp slt i4 %x, %y
  %min = select i1 %slt, i4 %x, i4 %y
  %p16 = getelementptr i8, ptr %out, i64 128
  store i4 %min, ptr %p16
  %bit = select i1 %slt, i4 -8, i4 0
  %p17 = getelementptr i8, ptr %out, i64 136
  store i4 %bit, ptr %p17
  %ult = icmp ult i4 %x, %y
  br i1 %ult, label %then, label %join
then:
  %flipped = xor i4 %y, -8
  br label %join
join:
  %phi = phi i4 [ %flipped, %then ], [ -8, %entry ]
  %phi2 = phi i4 [ %x, %then ], [ %y, %entry ]
  %p18 = getelementptr i8, ptr %out, i64 144
  store i4 %phi, ptr %p18
  %p19 = getelementptr i8, ptr %out, i64 152
  store i4 %phi2, ptr %p19
  %phiand = and i4 %phi2, -8
  %p20 = getelementptr i8, ptr %out, i64 160
  store i4 %phiand, ptr %p20
  ret void
}

define void @t_i5(i64 %a, i64 %b, ptr %out) #0 {
entry:
  %x = trunc i64 %a to i5
  %y = trunc i64 %b to i5
  %p0 = getelementptr i8, ptr %out, i64 0
  store i5 %x, ptr %p0
  %and = and i5 %x, %y
  %p1 = getelementptr i8, ptr %out, i64 8
  store i5 %and, ptr %p1
  %sign = and i5 %x, -16
  %p2 = getelementptr i8, ptr %out, i64 16
  store i5 %sign, ptr %p2
  %or = or i5 %x, -16
  %p3 = getelementptr i8, ptr %out, i64 24
  store i5 %or, ptr %p3
  %xor = xor i5 %y, -16
  %p4 = getelementptr i8, ptr %out, i64 32
  store i5 %xor, ptr %p4
  %not = xor i5 %x, -1
  %p5 = getelementptr i8, ptr %out, i64 40
  store i5 %not, ptr %p5
  %shl = shl i5 %x, 2
  %p6 = getelementptr i8, ptr %out, i64 48
  store i5 %shl, ptr %p6
  %lshr = lshr i5 %x, 2
  %p7 = getelementptr i8, ptr %out, i64 56
  store i5 %lshr, ptr %p7
  %ashr = ashr i5 %x, 2
  %p8 = getelementptr i8, ptr %out, i64 64
  store i5 %ashr, ptr %p8
  %shlshr = lshr i5 %shl, 2
  %p9 = getelementptr i8, ptr %out, i64 72
  store i5 %shlshr, ptr %p9
  %add = add i5 %x, %y
  %p10 = getelementptr i8, ptr %out, i64 80
  store i5 %add, ptr %p10
  %addsign = add i5 %add, -16
  %p11 = getelementptr i8, ptr %out, i64 88
  store i5 %addsign, ptr %p11
  %mul = mul i5 %x, %y
  %p12 = getelementptr i8, ptr %out, i64 96
  store i5 %mul, ptr %p12
  %n = and i5 %y, 3
  %shlv = shl i5 %x, %n
  %p13 = getelementptr i8, ptr %out, i64 104
  store i5 %shlv, ptr %p13
  %lshrv = lshr i5 %x, %n
  %p14 = getelementptr i8, ptr %out, i64 112
  store i5 %lshrv, ptr %p14
  %ashrv = ashr i5 %x, %n
  %p15 = getelementptr i8, ptr %out, i64 120
  store i5 %ashrv, ptr %p15
  %slt = icmp slt i5 %x, %y
  %min = select i1 %slt, i5 %x, i5 %y
  %p16 = getelementptr i8, ptr %out, i64 128
  store i5 %min, ptr %p16
  %bit = select i1 %slt, i5 -16, i5 0
  %p17 = getelementptr i8, ptr %out, i64 136
  store i5 %bit, ptr %p17
  %ult = icmp ult i5 %x, %y
  br i1 %ult, label %then, label %join
then:
  %flipped = xor i5 %y, -16
  br label %join
join:
  %phi = phi i5 [ %flipped, %then ], [ -16, %entry ]
  %phi2 = phi i5 [ %x, %then ], [ %y, %entry ]
  %p18 = getelementptr i8, ptr %out, i64 144
  store i5 %phi, ptr %p18
  %p19 = getelementptr i8, ptr %out, i64 152
  store i5 %phi2, ptr %p19
  %phiand = and i5 %phi2, -16
  %p20 = getelementptr i8, ptr %out, i64 160
  store i5 %phiand, ptr %p20
  ret void
}

define void @t_i6(i64 %a, i64 %b, ptr %out) #0 {
entry:
  %x = trunc i64 %a to i6
  %y = trunc i64 %b to i6
  %p0 = getelementptr i8, ptr %out, i64 0
  store i6 %x, ptr %p0
  %and = and i6 %x, %y
  %p1 = getelementptr i8, ptr %out, i64 8
  store i6 %and, ptr %p1
  %sign = and i6 %x, -32
  %p2 = getelementptr i8, ptr %out, i64 16
  store i6 %sign, ptr %p2
  %or = or i6 %x, -32
  %p3 = getelementptr i8, ptr %out, i64 24
  store i6 %or, ptr %p3
  %xor = xor i6 %y, -32
  %p4 = getelementptr i8, ptr %out, i64 32
  store i6 %xor, ptr %p4
  %not = xor i6 %x, -1
  %p5 = getelementptr i8, ptr %out, i64 40
  store i6 %not, ptr %p5
  %shl = shl i6 %x, 3
  %p6 = getelementptr i8, ptr %out, i64 48
  store i6 %shl, ptr %p6
  %lshr = lshr i6 %x, 3
  %p7 = getelementptr i8, ptr %out, i64 56
  store i6 %lshr, ptr %p7
  %ashr = ashr i6 %x, 3
  %p8 = getelementptr i8, ptr %out, i64 64
  store i6 %ashr, ptr %p8
  %shlshr = lshr i6 %shl, 3
  %p9 = getelementptr i8, ptr %out, i64 72
  store i6 %shlshr, ptr %p9
  %add = add i6 %x, %y
  %p10 = getelementptr i8, ptr %out, i64 80
  store i6 %add, ptr %p10
  %addsign = add i6 %add, -32
  %p11 = getelementptr i8, ptr %out, i64 88
  store i6 %addsign, ptr %p11
  %mul = mul i6 %x, %y
  %p12 = getelementptr i8, ptr %out, i64 96
  store i6 %mul, ptr %p12
  %n = and i6 %y, 3
  %shlv = shl i6 %x, %n
  %p13 = getelementptr i8, ptr %out, i64 104
  store i6 %shlv, ptr %p13
  %lshrv = lshr i6 %x, %n
  %p14 = getelementptr i8, ptr %out, i64 112
  store i6 %lshrv, ptr %p14
  %ashrv = ashr i6 %x, %n
  %p15 = getelementptr i8, ptr %out, i64 120
  store i6 %ashrv, ptr %p15
  %slt = icmp slt i6 %x, %y
  %min = select i1 %slt, i6 %x, i6 %y
  %p16 = getelementptr i8, ptr %out, i64 128
  store i6 %min, ptr %p16
  %bit = select i1 %slt, i6 -32, i6 0
  %p17 = getelementptr i8, ptr %out, i64 136
  store i6 %bit, ptr %p17
  %ult = icmp ult i6 %x, %y
  br i1 %ult, label %then, label %join
then:
  %flipped = xor i6 %y, -32
  br label %join
join:
  %phi = phi i6 [ %flipped, %then ], [ -32, %entry ]
  %phi2 = phi i6 [ %x, %then ], [ %y, %entry ]
  %p18 = getelementptr i8, ptr %out, i64 144
  store i6 %phi, ptr %p18
  %p19 = getelementptr i8, ptr %out, i64 152
  store i6 %phi2, ptr %p19
  %phiand = and i6 %phi2, -32
  %p20 = getelementptr i8, ptr %out, i64 160
  store i6 %phiand, ptr %p20
  ret void
}

define void @t_i7(i64 %a, i64 %b, ptr %out) #0 {
entry:
  %x = trunc i64 %a to i7
  %y = trunc i64 %b to i7
  %p0 = getelementptr i8, ptr %out, i64 0
  store i7 %x, ptr %p0
  %and = and i7 %x, %y
  %p1 = getelementptr i8, ptr %out, i64 8
  store i7 %and, ptr %p1
  %sign = and i7 %x, -64
  %p2 = getelementptr i8, ptr %out, i64 16
  store i7 %sign, ptr %p2
  %or = or i7 %x, -64
  %p3 = getelementptr i8, ptr %out, i64 24
  store i7 %or, ptr %p3
  %xor = xor i7 %y, -64
  %p4 = getelementptr i8, ptr %out, i64 32
  store i7 %xor, ptr %p4
  %not = xor i7 %x, -1
  %p5 = getelementptr i8, ptr %out, i64 40
  store i7 %not, ptr %p5
  %shl = shl i7 %x, 3
  %p6 = getelementptr i8, ptr %out, i64 48
  store i7 %shl, ptr %p6
  %lshr = lshr i7 %x, 3
  %p7 = getelementptr i8, ptr %out, i64 56
  store i7 %lshr, ptr %p7
  %ashr = ashr i7 %x, 3
  %p8 = getelementptr i8, ptr %out, i64 64
  store i7 %ashr, ptr %p8
  %shlshr = lshr i7 %shl, 3
  %p9 = getelementptr i8, ptr %out, i64 72
  store i7 %shlshr, ptr %p9
  %add = add i7 %x, %y
  %p10 = getelementptr i8, ptr %out, i64 80
  store i7 %add, ptr %p10
  %addsign = add i7 %add, -64
  %p11 = getelementptr i8, ptr %out, i64 88
  store i7 %addsign, ptr %p11
  %mul = mul i7 %x, %y
  %p12 = getelementptr i8, ptr %out, i64 96
  store i7 %mul, ptr %p12
  %n = and i7 %y, 3
  %shlv = shl i7 %x, %n
  %p13 = getelementptr i8, ptr %out, i64 104
  store i7 %shlv, ptr %p13
  %lshrv = lshr i7 %x, %n
  %p14 = getelementptr i8, ptr %out, i64 112
  store i7 %lshrv, ptr %p14
  %ashrv = ashr i7 %x, %n
  %p15 = getelementptr i8, ptr %out, i64 120
  store i7 %ashrv, ptr %p15
  %slt = icmp slt i7 %x, %y
  %min = select i1 %slt, i7 %x, i7 %y
  %p16 = getelementptr i8, ptr %out, i64 128
  store i7 %min, ptr %p16
  %bit = select i1 %slt, i7 -64, i7 0
  %p17 = getelementptr i8, ptr %out, i64 136
  store i7 %bit, ptr %p17
  %ult = icmp ult i7 %x, %y
  br i1 %ult, label %then, label %join
then:
  %flipped = xor i7 %y, -64
  br label %join
join:
  %phi = phi i7 [ %flipped, %then ], [ -64, %entry ]
  %phi2 = phi i7 [ %x, %then ], [ %y, %entry ]
  %p18 = getelementptr i8, ptr %out, i64 144
  store i7 %phi, ptr %p18
  %p19 = getelementptr i8, ptr %out, i64 152
  store i7 %phi2, ptr %p19
  %phiand = and i7 %phi2, -64
  %p20 = getelementptr i8, ptr %out, i64 160
  store i7 %phiand, ptr %p20
  ret void
}

define void @t_i9(i64 %a, i64 %b, ptr %out) #0 {
entry:
  %x = trunc i64 %a to i9
  %y = trunc i64 %b to i9
  %p0 = getelementptr i8, ptr %out, i64 0
  store i9 %x, ptr %p0
  %and = and i9 %x, %y
  %p1 = getelementptr i8, ptr %out, i64 8
  store i9 %and, ptr %p1
  %sign = and i9 %x, -256
  %p2 = getelementptr i8, ptr %out, i64 16
  store i9 %sign, ptr %p2
  %or = or i9 %x, -256
  %p3 = getelementptr i8, ptr %out, i64 24
  store i9 %or, ptr %p3
  %xor = xor i9 %y, -256
  %p4 = getelementptr i8, ptr %out, i64 32
  store i9 %xor, ptr %p4
  %not = xor i9 %x, -1
  %p5 = getelementptr i8, ptr %out, i64 40
  store i9 %not, ptr %p5
  %shl = shl i9 %x, 4
  %p6 = getelementptr i8, ptr %out, i64 48
  store i9 %shl, ptr %p6
  %lshr = lshr i9 %x, 4
  %p7 = getelementptr i8, ptr %out, i64 56
  store i9 %lshr, ptr %p7
  %ashr = ashr i9 %x, 4
  %p8 = getelementptr i8, ptr %out, i64 64
  store i9 %ashr, ptr %p8
  %shlshr = lshr i9 %shl, 4
  %p9 = getelementptr i8, ptr %out, i64 72
  store i9 %shlshr, ptr %p9
  %add = add i9 %x, %y
  %p10 = getelementptr i8, ptr %out, i64 80
  store i9 %add, ptr %p10
  %addsign = add i9 %add, -256
  %p11 = getelementptr i8, ptr %out, i64 88
  store i9 %addsign, ptr %p11
  %mul = mul i9 %x, %y
  %p12 = getelementptr i8, ptr %out, i64 96
  store i9 %mul, ptr %p12
  %n = and i9 %y, 7
  %shlv = shl i9 %x, %n
  %p13 = getelementptr i8, ptr %out, i64 104
  store i9 %shlv, ptr %p13
  %lshrv = lshr i9 %x, %n
  %p14 = getelementptr i8, ptr %out, i64 112
  store i9 %lshrv, ptr %p14
  %ashrv = ashr i9 %x, %n
  %p15 = getelementptr i8, ptr %out, i64 120
  store i9 %ashrv, ptr %p15
  %slt = icmp slt i9 %x, %y
  %min = select i1 %slt, i9 %x, i9 %y
  %p16 = getelementptr i8, ptr %out, i64 128
  store i9 %min, ptr %p16
  %bit = select i1 %slt, i9 -256, i9 0
  %p17 = getelementptr i8, ptr %out, i64 136
  store i9 %bit, ptr %p17
  %ult = icmp ult i9 %x, %y
  br i1 %ult, label %then, label %join
then:
  %flipped = xor i9 %y, -256
  br label %join
join:
  %phi = phi i9 [ %flipped, %then ], [ -256, %entry ]
  %phi2 = phi i9 [ %x, %then ], [ %y, %entry ]
  %p18 = getelementptr i8, ptr %out, i64 144
  store i9 %phi, ptr %p18
  %p19 = getelementptr i8, ptr %out, i64 152
  store i9 %phi2, ptr %p19
  %phiand = and i9 %phi2, -256
  %p20 = getelementptr i8, ptr %out, i64 160
  store i9 %phiand, ptr %p20
  ret void
}

define void @t_i12(i64 %a, i64 %b, ptr %out) #0 {
entry:
  %x = trunc i64 %a to i12
  %y = trunc i64 %b to i12
  %p0 = getelementptr i8, ptr %out, i64 0
  store i12 %x, ptr %p0
  %and = and i12 %x, %y
  %p1 = getelementptr i8, ptr %out, i64 8
  store i12 %and, ptr %p1
  %sign = and i12 %x, -2048
  %p2 = getelementptr i8, ptr %out, i64 16
  store i12 %sign, ptr %p2
  %or = or i12 %x, -2048
  %p3 = getelementptr i8, ptr %out, i64 24
  store i12 %or, ptr %p3
  %xor = xor i12 %y, -2048
  %p4 = getelementptr i8, ptr %out, i64 32
  store i12 %xor, ptr %p4
  %not = xor i12 %x, -1
  %p5 = getelementptr i8, ptr %out, i64 40
  store i12 %not, ptr %p5
  %shl = shl i12 %x, 6
  %p6 = getelementptr i8, ptr %out, i64 48
  store i12 %shl, ptr %p6
  %lshr = lshr i12 %x, 6
  %p7 = getelementptr i8, ptr %out, i64 56
  store i12 %lshr, ptr %p7
  %ashr = ashr i12 %x, 6
  %p8 = getelementptr i8, ptr %out, i64 64
  store i12 %ashr, ptr %p8
  %shlshr = lshr i12 %shl, 6
  %p9 = getelementptr i8, ptr %out, i64 72
  store i12 %shlshr, ptr %p9
  %add = add i12 %x, %y
  %p10 = getelementptr i8, ptr %out, i64 80
  store i12 %add, ptr %p10
  %addsign = add i12 %add, -2048
  %p11 = getelementptr i8, ptr %out, i64 88
  store i12 %addsign, ptr %p11
  %mul = mul i12 %x, %y
  %p12 = getelementptr i8, ptr %out, i64 96
  store i12 %mul, ptr %p12
  %n = and i12 %y, 7
  %shlv = shl i12 %x, %n
  %p13 = getelementptr i8, ptr %out, i64 104
  store i12 %shlv, ptr %p13
  %lshrv = lshr i12 %x, %n
  %p14 = getelementptr i8, ptr %out, i64 112
  store i12 %lshrv, ptr %p14
  %ashrv = ashr i12 %x, %n
  %p15 = getelementptr i8, ptr %out, i64 120
  store i12 %ashrv, ptr %p15
  %slt = icmp slt i12 %x, %y
  %min = select i1 %slt, i12 %x, i12 %y
  %p16 = getelementptr i8, ptr %out, i64 128
  store i12 %min, ptr %p16
  %bit = select i1 %slt, i12 -2048, i12 0
  %p17 = getelementptr i8, ptr %out, i64 136
  store i12 %bit, ptr %p17
  %ult = icmp ult i12 %x, %y
  br i1 %ult, label %then, label %join
then:
  %flipped = xor i12 %y, -2048
  br label %join
join:
  %phi = phi i12 [ %flipped, %then ], [ -2048, %entry ]
  %phi2 = phi i12 [ %x, %then ], [ %y, %entry ]
  %p18 = getelementptr i8, ptr %out, i64 144
  store i12 %phi, ptr %p18
  %p19 = getelementptr i8, ptr %out, i64 152
  store i12 %phi2, ptr %p19
  %phiand = and i12 %phi2, -2048
  %p20 = getelementptr i8, ptr %out, i64 160
  store i12 %phiand, ptr %p20
  ret void
}

define void @t_i15(i64 %a, i64 %b, ptr %out) #0 {
entry:
  %x = trunc i64 %a to i15
  %y = trunc i64 %b to i15
  %p0 = getelementptr i8, ptr %out, i64 0
  store i15 %x, ptr %p0
  %and = and i15 %x, %y
  %p1 = getelementptr i8, ptr %out, i64 8
  store i15 %and, ptr %p1
  %sign = and i15 %x, -16384
  %p2 = getelementptr i8, ptr %out, i64 16
  store i15 %sign, ptr %p2
  %or = or i15 %x, -16384
  %p3 = getelementptr i8, ptr %out, i64 24
  store i15 %or, ptr %p3
  %xor = xor i15 %y, -16384
  %p4 = getelementptr i8, ptr %out, i64 32
  store i15 %xor, ptr %p4
  %not = xor i15 %x, -1
  %p5 = getelementptr i8, ptr %out, i64 40
  store i15 %not, ptr %p5
  %shl = shl i15 %x, 7
  %p6 = getelementptr i8, ptr %out, i64 48
  store i15 %shl, ptr %p6
  %lshr = lshr i15 %x, 7
  %p7 = getelementptr i8, ptr %out, i64 56
  store i15 %lshr, ptr %p7
  %ashr = ashr i15 %x, 7
  %p8 = getelementptr i8, ptr %out, i64 64
  store i15 %ashr, ptr %p8
  %shlshr = lshr i15 %shl, 7
  %p9 = getelementptr i8, ptr %out, i64 72
  store i15 %shlshr, ptr %p9
  %add = add i15 %x, %y
  %p10 = getelementptr i8, ptr %out, i64 80
  store i15 %add, ptr %p10
  %addsign = add i15 %add, -16384
  %p11 = getelementptr i8, ptr %out, i64 88
  store i15 %addsign, ptr %p11
  %mul = mul i15 %x, %y
  %p12 = getelementptr i8, ptr %out, i64 96
  store i15 %mul, ptr %p12
  %n = and i15 %y, 7
  %shlv = shl i15 %x, %n
  %p13 = getelementptr i8, ptr %out, i64 104
  store i15 %shlv, ptr %p13
  %lshrv = lshr i15 %x, %n
  %p14 = getelementptr i8, ptr %out, i64 112
  store i15 %lshrv, ptr %p14
  %ashrv = ashr i15 %x, %n
  %p15 = getelementptr i8, ptr %out, i64 120
  store i15 %ashrv, ptr %p15
  %slt = icmp slt i15 %x, %y
  %min = select i1 %slt, i15 %x, i15 %y
  %p16 = getelementptr i8, ptr %out, i64 128
  store i15 %min, ptr %p16
  %bit = select i1 %slt, i15 -16384, i15 0
  %p17 = getelementptr i8, ptr %out, i64 136
  store i15 %bit, ptr %p17
  %ult = icmp ult i15 %x, %y
  br i1 %ult, label %then, label %join
then:
  %flipped = xor i15 %y, -16384
  br label %join
join:
  %phi = phi i15 [ %flipped, %then ], [ -16384, %entry ]
  %phi2 = phi i15 [ %x, %then ], [ %y, %entry ]
  %p18 = getelementptr i8, ptr %out, i64 144
  store i15 %phi, ptr %p18
  %p19 = getelementptr i8, ptr %out, i64 152
  store i15 %phi2, ptr %p19
  %phiand = and i15 %phi2, -16384
  %p20 = getelementptr i8, ptr %out, i64 160
  store i15 %phiand, ptr %p20
  ret void
}

define void @t_i17(i64 %a, i64 %b, ptr %out) #0 {
entry:
  %x = trunc i64 %a to i17
  %y = trunc i64 %b to i17
  %p0 = getelementptr i8, ptr %out, i64 0
  store i17 %x, ptr %p0
  %and = and i17 %x, %y
  %p1 = getelementptr i8, ptr %out, i64 8
  store i17 %and, ptr %p1
  %sign = and i17 %x, -65536
  %p2 = getelementptr i8, ptr %out, i64 16
  store i17 %sign, ptr %p2
  %or = or i17 %x, -65536
  %p3 = getelementptr i8, ptr %out, i64 24
  store i17 %or, ptr %p3
  %xor = xor i17 %y, -65536
  %p4 = getelementptr i8, ptr %out, i64 32
  store i17 %xor, ptr %p4
  %not = xor i17 %x, -1
  %p5 = getelementptr i8, ptr %out, i64 40
  store i17 %not, ptr %p5
  %shl = shl i17 %x, 8
  %p6 = getelementptr i8, ptr %out, i64 48
  store i17 %shl, ptr %p6
  %lshr = lshr i17 %x, 8
  %p7 = getelementptr i8, ptr %out, i64 56
  store i17 %lshr, ptr %p7
  %ashr = ashr i17 %x, 8
  %p8 = getelementptr i8, ptr %out, i64 64
  store i17 %ashr, ptr %p8
  %shlshr = lshr i17 %shl, 8
  %p9 = getelementptr i8, ptr %out, i64 72
  store i17 %shlshr, ptr %p9
  %add = add i17 %x, %y
  %p10 = getelementptr i8, ptr %out, i64 80
  store i17 %add, ptr %p10
  %addsign = add i17 %add, -65536
  %p11 = getelementptr i8, ptr %out, i64 88
  store i17 %addsign, ptr %p11
  %mul = mul i17 %x, %y
  %p12 = getelementptr i8, ptr %out, i64 96
  store i17 %mul, ptr %p12
  %n = and i17 %y, 15
  %shlv = shl i17 %x, %n
  %p13 = getelementptr i8, ptr %out, i64 104
  store i17 %shlv, ptr %p13
  %lshrv = lshr i17 %x, %n
  %p14 = getelementptr i8, ptr %out, i64 112
  store i17 %lshrv, ptr %p14
  %ashrv = ashr i17 %x, %n
  %p15 = getelementptr i8, ptr %out, i64 120
  store i17 %ashrv, ptr %p15
  %slt = icmp slt i17 %x, %y
  %min = select i1 %slt, i17 %x, i17 %y
  %p16 = getelementptr i8, ptr %out, i64 128
  store i17 %min, ptr %p16
  %bit = select i1 %slt, i17 -65536, i17 0
  %p17 = getelementptr i8, ptr %out, i64 136
  store i17 %bit, ptr %p17
  %ult = icmp ult i17 %x, %y
  br i1 %ult, label %then, label %join
then:
  %flipped = xor i17 %y, -65536
  br label %join
join:
  %phi = phi i17 [ %flipped, %then ], [ -65536, %entry ]
  %phi2 = phi i17 [ %x, %then ], [ %y, %entry ]
  %p18 = getelementptr i8, ptr %out, i64 144
  store i17 %phi, ptr %p18
  %p19 = getelementptr i8, ptr %out, i64 152
  store i17 %phi2, ptr %p19
  %phiand = and i17 %phi2, -65536
  %p20 = getelementptr i8, ptr %out, i64 160
  store i17 %phiand, ptr %p20
  ret void
}

define void @t_i20(i64 %a, i64 %b, ptr %out) #0 {
entry:
  %x = trunc i64 %a to i20
  %y = trunc i64 %b to i20
  %p0 = getelementptr i8, ptr %out, i64 0
  store i20 %x, ptr %p0
  %and = and i20 %x, %y
  %p1 = getelementptr i8, ptr %out, i64 8
  store i20 %and, ptr %p1
  %sign = and i20 %x, -524288
  %p2 = getelementptr i8, ptr %out, i64 16
  store i20 %sign, ptr %p2
  %or = or i20 %x, -524288
  %p3 = getelementptr i8, ptr %out, i64 24
  store i20 %or, ptr %p3
  %xor = xor i20 %y, -524288
  %p4 = getelementptr i8, ptr %out, i64 32
  store i20 %xor, ptr %p4
  %not = xor i20 %x, -1
  %p5 = getelementptr i8, ptr %out, i64 40
  store i20 %not, ptr %p5
  %shl = shl i20 %x, 10
  %p6 = getelementptr i8, ptr %out, i64 48
  store i20 %shl, ptr %p6
  %lshr = lshr i20 %x, 10
  %p7 = getelementptr i8, ptr %out, i64 56
  store i20 %lshr, ptr %p7
  %ashr = ashr i20 %x, 10
  %p8 = getelementptr i8, ptr %out, i64 64
  store i20 %ashr, ptr %p8
  %shlshr = lshr i20 %shl, 10
  %p9 = getelementptr i8, ptr %out, i64 72
  store i20 %shlshr, ptr %p9
  %add = add i20 %x, %y
  %p10 = getelementptr i8, ptr %out, i64 80
  store i20 %add, ptr %p10
  %addsign = add i20 %add, -524288
  %p11 = getelementptr i8, ptr %out, i64 88
  store i20 %addsign, ptr %p11
  %mul = mul i20 %x, %y
  %p12 = getelementptr i8, ptr %out, i64 96
  store i20 %mul, ptr %p12
  %n = and i20 %y, 15
  %shlv = shl i20 %x, %n
  %p13 = getelementptr i8, ptr %out, i64 104
  store i20 %shlv, ptr %p13
  %lshrv = lshr i20 %x, %n
  %p14 = getelementptr i8, ptr %out, i64 112
  store i20 %lshrv, ptr %p14
  %ashrv = ashr i20 %x, %n
  %p15 = getelementptr i8, ptr %out, i64 120
  store i20 %ashrv, ptr %p15
  %slt = icmp slt i20 %x, %y
  %min = select i1 %slt, i20 %x, i20 %y
  %p16 = getelementptr i8, ptr %out, i64 128
  store i20 %min, ptr %p16
  %bit = select i1 %slt, i20 -524288, i20 0
  %p17 = getelementptr i8, ptr %out, i64 136
  store i20 %bit, ptr %p17
  %ult = icmp ult i20 %x, %y
  br i1 %ult, label %then, label %join
then:
  %flipped = xor i20 %y, -524288
  br label %join
join:
  %phi = phi i20 [ %flipped, %then ], [ -524288, %entry ]
  %phi2 = phi i20 [ %x, %then ], [ %y, %entry ]
  %p18 = getelementptr i8, ptr %out, i64 144
  store i20 %phi, ptr %p18
  %p19 = getelementptr i8, ptr %out, i64 152
  store i20 %phi2, ptr %p19
  %phiand = and i20 %phi2, -524288
  %p20 = getelementptr i8, ptr %out, i64 160
  store i20 %phiand, ptr %p20
  ret void
}

define void @t_i24(i64 %a, i64 %b, ptr %out) #0 {
entry:
  %x = trunc i64 %a to i24
  %y = trunc i64 %b to i24
  %p0 = getelementptr i8, ptr %out, i64 0
  store i24 %x, ptr %p0
  %and = and i24 %x, %y
  %p1 = getelementptr i8, ptr %out, i64 8
  store i24 %and, ptr %p1
  %sign = and i24 %x, -8388608
  %p2 = getelementptr i8, ptr %out, i64 16
  store i24 %sign, ptr %p2
  %or = or i24 %x, -8388608
  %p3 = getelementptr i8, ptr %out, i64 24
  store i24 %or, ptr %p3
  %xor = xor i24 %y, -8388608
  %p4 = getelementptr i8, ptr %out, i64 32
  store i24 %xor, ptr %p4
  %not = xor i24 %x, -1
  %p5 = getelementptr i8, ptr %out, i64 40
  store i24 %not, ptr %p5
  %shl = shl i24 %x, 12
  %p6 = getelementptr i8, ptr %out, i64 48
  store i24 %shl, ptr %p6
  %lshr = lshr i24 %x, 12
  %p7 = getelementptr i8, ptr %out, i64 56
  store i24 %lshr, ptr %p7
  %ashr = ashr i24 %x, 12
  %p8 = getelementptr i8, ptr %out, i64 64
  store i24 %ashr, ptr %p8
  %shlshr = lshr i24 %shl, 12
  %p9 = getelementptr i8, ptr %out, i64 72
  store i24 %shlshr, ptr %p9
  %add = add i24 %x, %y
  %p10 = getelementptr i8, ptr %out, i64 80
  store i24 %add, ptr %p10
  %addsign = add i24 %add, -8388608
  %p11 = getelementptr i8, ptr %out, i64 88
  store i24 %addsign, ptr %p11
  %mul = mul i24 %x, %y
  %p12 = getelementptr i8, ptr %out, i64 96
  store i24 %mul, ptr %p12
  %n = and i24 %y, 15
  %shlv = shl i24 %x, %n
  %p13 = getelementptr i8, ptr %out, i64 104
  store i24 %shlv, ptr %p13
  %lshrv = lshr i24 %x, %n
  %p14 = getelementptr i8, ptr %out, i64 112
  store i24 %lshrv, ptr %p14
  %ashrv = ashr i24 %x, %n
  %p15 = getelementptr i8, ptr %out, i64 120
  store i24 %ashrv, ptr %p15
  %slt = icmp slt i24 %x, %y
  %min = select i1 %slt, i24 %x, i24 %y
  %p16 = getelementptr i8, ptr %out, i64 128
  store i24 %min, ptr %p16
  %bit = select i1 %slt, i24 -8388608, i24 0
  %p17 = getelementptr i8, ptr %out, i64 136
  store i24 %bit, ptr %p17
  %ult = icmp ult i24 %x, %y
  br i1 %ult, label %then, label %join
then:
  %flipped = xor i24 %y, -8388608
  br label %join
join:
  %phi = phi i24 [ %flipped, %then ], [ -8388608, %entry ]
  %phi2 = phi i24 [ %x, %then ], [ %y, %entry ]
  %p18 = getelementptr i8, ptr %out, i64 144
  store i24 %phi, ptr %p18
  %p19 = getelementptr i8, ptr %out, i64 152
  store i24 %phi2, ptr %p19
  %phiand = and i24 %phi2, -8388608
  %p20 = getelementptr i8, ptr %out, i64 160
  store i24 %phiand, ptr %p20
  ret void
}

define void @t_i31(i64 %a, i64 %b, ptr %out) #0 {
entry:
  %x = trunc i64 %a to i31
  %y = trunc i64 %b to i31
  %p0 = getelementptr i8, ptr %out, i64 0
  store i31 %x, ptr %p0
  %and = and i31 %x, %y
  %p1 = getelementptr i8, ptr %out, i64 8
  store i31 %and, ptr %p1
  %sign = and i31 %x, -1073741824
  %p2 = getelementptr i8, ptr %out, i64 16
  store i31 %sign, ptr %p2
  %or = or i31 %x, -1073741824
  %p3 = getelementptr i8, ptr %out, i64 24
  store i31 %or, ptr %p3
  %xor = xor i31 %y, -1073741824
  %p4 = getelementptr i8, ptr %out, i64 32
  store i31 %xor, ptr %p4
  %not = xor i31 %x, -1
  %p5 = getelementptr i8, ptr %out, i64 40
  store i31 %not, ptr %p5
  %shl = shl i31 %x, 15
  %p6 = getelementptr i8, ptr %out, i64 48
  store i31 %shl, ptr %p6
  %lshr = lshr i31 %x, 15
  %p7 = getelementptr i8, ptr %out, i64 56
  store i31 %lshr, ptr %p7
  %ashr = ashr i31 %x, 15
  %p8 = getelementptr i8, ptr %out, i64 64
  store i31 %ashr, ptr %p8
  %shlshr = lshr i31 %shl, 15
  %p9 = getelementptr i8, ptr %out, i64 72
  store i31 %shlshr, ptr %p9
  %add = add i31 %x, %y
  %p10 = getelementptr i8, ptr %out, i64 80
  store i31 %add, ptr %p10
  %addsign = add i31 %add, -1073741824
  %p11 = getelementptr i8, ptr %out, i64 88
  store i31 %addsign, ptr %p11
  %mul = mul i31 %x, %y
  %p12 = getelementptr i8, ptr %out, i64 96
  store i31 %mul, ptr %p12
  %n = and i31 %y, 15
  %shlv = shl i31 %x, %n
  %p13 = getelementptr i8, ptr %out, i64 104
  store i31 %shlv, ptr %p13
  %lshrv = lshr i31 %x, %n
  %p14 = getelementptr i8, ptr %out, i64 112
  store i31 %lshrv, ptr %p14
  %ashrv = ashr i31 %x, %n
  %p15 = getelementptr i8, ptr %out, i64 120
  store i31 %ashrv, ptr %p15
  %slt = icmp slt i31 %x, %y
  %min = select i1 %slt, i31 %x, i31 %y
  %p16 = getelementptr i8, ptr %out, i64 128
  store i31 %min, ptr %p16
  %bit = select i1 %slt, i31 -1073741824, i31 0
  %p17 = getelementptr i8, ptr %out, i64 136
  store i31 %bit, ptr %p17
  %ult = icmp ult i31 %x, %y
  br i1 %ult, label %then, label %join
then:
  %flipped = xor i31 %y, -1073741824
  br label %join
join:
  %phi = phi i31 [ %flipped, %then ], [ -1073741824, %entry ]
  %phi2 = phi i31 [ %x, %then ], [ %y, %entry ]
  %p18 = getelementptr i8, ptr %out, i64 144
  store i31 %phi, ptr %p18
  %p19 = getelementptr i8, ptr %out, i64 152
  store i31 %phi2, ptr %p19
  %phiand = and i31 %phi2, -1073741824
  %p20 = getelementptr i8, ptr %out, i64 160
  store i31 %phiand, ptr %p20
  ret void
}

define void @t_i33(i64 %a, i64 %b, ptr %out) #0 {
entry:
  %x = trunc i64 %a to i33
  %y = trunc i64 %b to i33
  %p0 = getelementptr i8, ptr %out, i64 0
  store i33 %x, ptr %p0
  %and = and i33 %x, %y
  %p1 = getelementptr i8, ptr %out, i64 8
  store i33 %and, ptr %p1
  %sign = and i33 %x, -4294967296
  %p2 = getelementptr i8, ptr %out, i64 16
  store i33 %sign, ptr %p2
  %or = or i33 %x, -4294967296
  %p3 = getelementptr i8, ptr %out, i64 24
  store i33 %or, ptr %p3
  %xor = xor i33 %y, -4294967296
  %p4 = getelementptr i8, ptr %out, i64 32
  store i33 %xor, ptr %p4
  %not = xor i33 %x, -1
  %p5 = getelementptr i8, ptr %out, i64 40
  store i33 %not, ptr %p5
  %shl = shl i33 %x, 16
  %p6 = getelementptr i8, ptr %out, i64 48
  store i33 %shl, ptr %p6
  %lshr = lshr i33 %x, 16
  %p7 = getelementptr i8, ptr %out, i64 56
  store i33 %lshr, ptr %p7
  %ashr = ashr i33 %x, 16
  %p8 = getelementptr i8, ptr %out, i64 64
  store i33 %ashr, ptr %p8
  %shlshr = lshr i33 %shl, 16
  %p9 = getelementptr i8, ptr %out, i64 72
  store i33 %shlshr, ptr %p9
  %add = add i33 %x, %y
  %p10 = getelementptr i8, ptr %out, i64 80
  store i33 %add, ptr %p10
  %addsign = add i33 %add, -4294967296
  %p11 = getelementptr i8, ptr %out, i64 88
  store i33 %addsign, ptr %p11
  %mul = mul i33 %x, %y
  %p12 = getelementptr i8, ptr %out, i64 96
  store i33 %mul, ptr %p12
  %n = and i33 %y, 31
  %shlv = shl i33 %x, %n
  %p13 = getelementptr i8, ptr %out, i64 104
  store i33 %shlv, ptr %p13
  %lshrv = lshr i33 %x, %n
  %p14 = getelementptr i8, ptr %out, i64 112
  store i33 %lshrv, ptr %p14
  %ashrv = ashr i33 %x, %n
  %p15 = getelementptr i8, ptr %out, i64 120
  store i33 %ashrv, ptr %p15
  %slt = icmp slt i33 %x, %y
  %min = select i1 %slt, i33 %x, i33 %y
  %p16 = getelementptr i8, ptr %out, i64 128
  store i33 %min, ptr %p16
  %bit = select i1 %slt, i33 -4294967296, i33 0
  %p17 = getelementptr i8, ptr %out, i64 136
  store i33 %bit, ptr %p17
  %ult = icmp ult i33 %x, %y
  br i1 %ult, label %then, label %join
then:
  %flipped = xor i33 %y, -4294967296
  br label %join
join:
  %phi = phi i33 [ %flipped, %then ], [ -4294967296, %entry ]
  %phi2 = phi i33 [ %x, %then ], [ %y, %entry ]
  %p18 = getelementptr i8, ptr %out, i64 144
  store i33 %phi, ptr %p18
  %p19 = getelementptr i8, ptr %out, i64 152
  store i33 %phi2, ptr %p19
  %phiand = and i33 %phi2, -4294967296
  %p20 = getelementptr i8, ptr %out, i64 160
  store i33 %phiand, ptr %p20
  ret void
}

define void @t_i40(i64 %a, i64 %b, ptr %out) #0 {
entry:
  %x = trunc i64 %a to i40
  %y = trunc i64 %b to i40
  %p0 = getelementptr i8, ptr %out, i64 0
  store i40 %x, ptr %p0
  %and = and i40 %x, %y
  %p1 = getelementptr i8, ptr %out, i64 8
  store i40 %and, ptr %p1
  %sign = and i40 %x, -549755813888
  %p2 = getelementptr i8, ptr %out, i64 16
  store i40 %sign, ptr %p2
  %or = or i40 %x, -549755813888
  %p3 = getelementptr i8, ptr %out, i64 24
  store i40 %or, ptr %p3
  %xor = xor i40 %y, -549755813888
  %p4 = getelementptr i8, ptr %out, i64 32
  store i40 %xor, ptr %p4
  %not = xor i40 %x, -1
  %p5 = getelementptr i8, ptr %out, i64 40
  store i40 %not, ptr %p5
  %shl = shl i40 %x, 20
  %p6 = getelementptr i8, ptr %out, i64 48
  store i40 %shl, ptr %p6
  %lshr = lshr i40 %x, 20
  %p7 = getelementptr i8, ptr %out, i64 56
  store i40 %lshr, ptr %p7
  %ashr = ashr i40 %x, 20
  %p8 = getelementptr i8, ptr %out, i64 64
  store i40 %ashr, ptr %p8
  %shlshr = lshr i40 %shl, 20
  %p9 = getelementptr i8, ptr %out, i64 72
  store i40 %shlshr, ptr %p9
  %add = add i40 %x, %y
  %p10 = getelementptr i8, ptr %out, i64 80
  store i40 %add, ptr %p10
  %addsign = add i40 %add, -549755813888
  %p11 = getelementptr i8, ptr %out, i64 88
  store i40 %addsign, ptr %p11
  %mul = mul i40 %x, %y
  %p12 = getelementptr i8, ptr %out, i64 96
  store i40 %mul, ptr %p12
  %n = and i40 %y, 31
  %shlv = shl i40 %x, %n
  %p13 = getelementptr i8, ptr %out, i64 104
  store i40 %shlv, ptr %p13
  %lshrv = lshr i40 %x, %n
  %p14 = getelementptr i8, ptr %out, i64 112
  store i40 %lshrv, ptr %p14
  %ashrv = ashr i40 %x, %n
  %p15 = getelementptr i8, ptr %out, i64 120
  store i40 %ashrv, ptr %p15
  %slt = icmp slt i40 %x, %y
  %min = select i1 %slt, i40 %x, i40 %y
  %p16 = getelementptr i8, ptr %out, i64 128
  store i40 %min, ptr %p16
  %bit = select i1 %slt, i40 -549755813888, i40 0
  %p17 = getelementptr i8, ptr %out, i64 136
  store i40 %bit, ptr %p17
  %ult = icmp ult i40 %x, %y
  br i1 %ult, label %then, label %join
then:
  %flipped = xor i40 %y, -549755813888
  br label %join
join:
  %phi = phi i40 [ %flipped, %then ], [ -549755813888, %entry ]
  %phi2 = phi i40 [ %x, %then ], [ %y, %entry ]
  %p18 = getelementptr i8, ptr %out, i64 144
  store i40 %phi, ptr %p18
  %p19 = getelementptr i8, ptr %out, i64 152
  store i40 %phi2, ptr %p19
  %phiand = and i40 %phi2, -549755813888
  %p20 = getelementptr i8, ptr %out, i64 160
  store i40 %phiand, ptr %p20
  ret void
}

define void @t_i47(i64 %a, i64 %b, ptr %out) #0 {
entry:
  %x = trunc i64 %a to i47
  %y = trunc i64 %b to i47
  %p0 = getelementptr i8, ptr %out, i64 0
  store i47 %x, ptr %p0
  %and = and i47 %x, %y
  %p1 = getelementptr i8, ptr %out, i64 8
  store i47 %and, ptr %p1
  %sign = and i47 %x, -70368744177664
  %p2 = getelementptr i8, ptr %out, i64 16
  store i47 %sign, ptr %p2
  %or = or i47 %x, -70368744177664
  %p3 = getelementptr i8, ptr %out, i64 24
  store i47 %or, ptr %p3
  %xor = xor i47 %y, -70368744177664
  %p4 = getelementptr i8, ptr %out, i64 32
  store i47 %xor, ptr %p4
  %not = xor i47 %x, -1
  %p5 = getelementptr i8, ptr %out, i64 40
  store i47 %not, ptr %p5
  %shl = shl i47 %x, 23
  %p6 = getelementptr i8, ptr %out, i64 48
  store i47 %shl, ptr %p6
  %lshr = lshr i47 %x, 23
  %p7 = getelementptr i8, ptr %out, i64 56
  store i47 %lshr, ptr %p7
  %ashr = ashr i47 %x, 23
  %p8 = getelementptr i8, ptr %out, i64 64
  store i47 %ashr, ptr %p8
  %shlshr = lshr i47 %shl, 23
  %p9 = getelementptr i8, ptr %out, i64 72
  store i47 %shlshr, ptr %p9
  %add = add i47 %x, %y
  %p10 = getelementptr i8, ptr %out, i64 80
  store i47 %add, ptr %p10
  %addsign = add i47 %add, -70368744177664
  %p11 = getelementptr i8, ptr %out, i64 88
  store i47 %addsign, ptr %p11
  %mul = mul i47 %x, %y
  %p12 = getelementptr i8, ptr %out, i64 96
  store i47 %mul, ptr %p12
  %n = and i47 %y, 31
  %shlv = shl i47 %x, %n
  %p13 = getelementptr i8, ptr %out, i64 104
  store i47 %shlv, ptr %p13
  %lshrv = lshr i47 %x, %n
  %p14 = getelementptr i8, ptr %out, i64 112
  store i47 %lshrv, ptr %p14
  %ashrv = ashr i47 %x, %n
  %p15 = getelementptr i8, ptr %out, i64 120
  store i47 %ashrv, ptr %p15
  %slt = icmp slt i47 %x, %y
  %min = select i1 %slt, i47 %x, i47 %y
  %p16 = getelementptr i8, ptr %out, i64 128
  store i47 %min, ptr %p16
  %bit = select i1 %slt, i47 -70368744177664, i47 0
  %p17 = getelementptr i8, ptr %out, i64 136
  store i47 %bit, ptr %p17
  %ult = icmp ult i47 %x, %y
  br i1 %ult, label %then, label %join
then:
  %flipped = xor i47 %y, -70368744177664
  br label %join
join:
  %phi = phi i47 [ %flipped, %then ], [ -70368744177664, %entry ]
  %phi2 = phi i47 [ %x, %then ], [ %y, %entry ]
  %p18 = getelementptr i8, ptr %out, i64 144
  store i47 %phi, ptr %p18
  %p19 = getelementptr i8, ptr %out, i64 152
  store i47 %phi2, ptr %p19
  %phiand = and i47 %phi2, -70368744177664
  %p20 = getelementptr i8, ptr %out, i64 160
  store i47 %phiand, ptr %p20
  ret void
}

define void @t_i48(i64 %a, i64 %b, ptr %out) #0 {
entry:
  %x = trunc i64 %a to i48
  %y = trunc i64 %b to i48
  %p0 = getelementptr i8, ptr %out, i64 0
  store i48 %x, ptr %p0
  %and = and i48 %x, %y
  %p1 = getelementptr i8, ptr %out, i64 8
  store i48 %and, ptr %p1
  %sign = and i48 %x, -140737488355328
  %p2 = getelementptr i8, ptr %out, i64 16
  store i48 %sign, ptr %p2
  %or = or i48 %x, -140737488355328
  %p3 = getelementptr i8, ptr %out, i64 24
  store i48 %or, ptr %p3
  %xor = xor i48 %y, -140737488355328
  %p4 = getelementptr i8, ptr %out, i64 32
  store i48 %xor, ptr %p4
  %not = xor i48 %x, -1
  %p5 = getelementptr i8, ptr %out, i64 40
  store i48 %not, ptr %p5
  %shl = shl i48 %x, 24
  %p6 = getelementptr i8, ptr %out, i64 48
  store i48 %shl, ptr %p6
  %lshr = lshr i48 %x, 24
  %p7 = getelementptr i8, ptr %out, i64 56
  store i48 %lshr, ptr %p7
  %ashr = ashr i48 %x, 24
  %p8 = getelementptr i8, ptr %out, i64 64
  store i48 %ashr, ptr %p8
  %shlshr = lshr i48 %shl, 24
  %p9 = getelementptr i8, ptr %out, i64 72
  store i48 %shlshr, ptr %p9
  %add = add i48 %x, %y
  %p10 = getelementptr i8, ptr %out, i64 80
  store i48 %add, ptr %p10
  %addsign = add i48 %add, -140737488355328
  %p11 = getelementptr i8, ptr %out, i64 88
  store i48 %addsign, ptr %p11
  %mul = mul i48 %x, %y
  %p12 = getelementptr i8, ptr %out, i64 96
  store i48 %mul, ptr %p12
  %n = and i48 %y, 31
  %shlv = shl i48 %x, %n
  %p13 = getelementptr i8, ptr %out, i64 104
  store i48 %shlv, ptr %p13
  %lshrv = lshr i48 %x, %n
  %p14 = getelementptr i8, ptr %out, i64 112
  store i48 %lshrv, ptr %p14
  %ashrv = ashr i48 %x, %n
  %p15 = getelementptr i8, ptr %out, i64 120
  store i48 %ashrv, ptr %p15
  %slt = icmp slt i48 %x, %y
  %min = select i1 %slt, i48 %x, i48 %y
  %p16 = getelementptr i8, ptr %out, i64 128
  store i48 %min, ptr %p16
  %bit = select i1 %slt, i48 -140737488355328, i48 0
  %p17 = getelementptr i8, ptr %out, i64 136
  store i48 %bit, ptr %p17
  %ult = icmp ult i48 %x, %y
  br i1 %ult, label %then, label %join
then:
  %flipped = xor i48 %y, -140737488355328
  br label %join
join:
  %phi = phi i48 [ %flipped, %then ], [ -140737488355328, %entry ]
  %phi2 = phi i48 [ %x, %then ], [ %y, %entry ]
  %p18 = getelementptr i8, ptr %out, i64 144
  store i48 %phi, ptr %p18
  %p19 = getelementptr i8, ptr %out, i64 152
  store i48 %phi2, ptr %p19
  %phiand = and i48 %phi2, -140737488355328
  %p20 = getelementptr i8, ptr %out, i64 160
  store i48 %phiand, ptr %p20
  ret void
}

define void @t_i63(i64 %a, i64 %b, ptr %out) #0 {
entry:
  %x = trunc i64 %a to i63
  %y = trunc i64 %b to i63
  %p0 = getelementptr i8, ptr %out, i64 0
  store i63 %x, ptr %p0
  %and = and i63 %x, %y
  %p1 = getelementptr i8, ptr %out, i64 8
  store i63 %and, ptr %p1
  %sign = and i63 %x, -4611686018427387904
  %p2 = getelementptr i8, ptr %out, i64 16
  store i63 %sign, ptr %p2
  %or = or i63 %x, -4611686018427387904
  %p3 = getelementptr i8, ptr %out, i64 24
  store i63 %or, ptr %p3
  %xor = xor i63 %y, -4611686018427387904
  %p4 = getelementptr i8, ptr %out, i64 32
  store i63 %xor, ptr %p4
  %not = xor i63 %x, -1
  %p5 = getelementptr i8, ptr %out, i64 40
  store i63 %not, ptr %p5
  %shl = shl i63 %x, 31
  %p6 = getelementptr i8, ptr %out, i64 48
  store i63 %shl, ptr %p6
  %lshr = lshr i63 %x, 31
  %p7 = getelementptr i8, ptr %out, i64 56
  store i63 %lshr, ptr %p7
  %ashr = ashr i63 %x, 31
  %p8 = getelementptr i8, ptr %out, i64 64
  store i63 %ashr, ptr %p8
  %shlshr = lshr i63 %shl, 31
  %p9 = getelementptr i8, ptr %out, i64 72
  store i63 %shlshr, ptr %p9
  %add = add i63 %x, %y
  %p10 = getelementptr i8, ptr %out, i64 80
  store i63 %add, ptr %p10
  %addsign = add i63 %add, -4611686018427387904
  %p11 = getelementptr i8, ptr %out, i64 88
  store i63 %addsign, ptr %p11
  %mul = mul i63 %x, %y
  %p12 = getelementptr i8, ptr %out, i64 96
  store i63 %mul, ptr %p12
  %n = and i63 %y, 31
  %shlv = shl i63 %x, %n
  %p13 = getelementptr i8, ptr %out, i64 104
  store i63 %shlv, ptr %p13
  %lshrv = lshr i63 %x, %n
  %p14 = getelementptr i8, ptr %out, i64 112
  store i63 %lshrv, ptr %p14
  %ashrv = ashr i63 %x, %n
  %p15 = getelementptr i8, ptr %out, i64 120
  store i63 %ashrv, ptr %p15
  %slt = icmp slt i63 %x, %y
  %min = select i1 %slt, i63 %x, i63 %y
  %p16 = getelementptr i8, ptr %out, i64 128
  store i63 %min, ptr %p16
  %bit = select i1 %slt, i63 -4611686018427387904, i63 0
  %p17 = getelementptr i8, ptr %out, i64 136
  store i63 %bit, ptr %p17
  %ult = icmp ult i63 %x, %y
  br i1 %ult, label %then, label %join
then:
  %flipped = xor i63 %y, -4611686018427387904
  br label %join
join:
  %phi = phi i63 [ %flipped, %then ], [ -4611686018427387904, %entry ]
  %phi2 = phi i63 [ %x, %then ], [ %y, %entry ]
  %p18 = getelementptr i8, ptr %out, i64 144
  store i63 %phi, ptr %p18
  %p19 = getelementptr i8, ptr %out, i64 152
  store i63 %phi2, ptr %p19
  %phiand = and i63 %phi2, -4611686018427387904
  %p20 = getelementptr i8, ptr %out, i64 160
  store i63 %phiand, ptr %p20
  ret void
}

; The comparison's operand is a constant only once the load is replaced by the
; stored value, after legalization has extended it.
define void @t_late_sgt_i7(i64 %a, i64 %b, ptr %out) #0 {
  %m = alloca i64
  store i8 0, ptr %m
  %v = load i8, ptr %m
  %z = zext i8 %v to i10
  %s = shl i10 %z, 1
  %t = trunc i10 %s to i7
  %c = icmp sgt i7 %t, -64
  %r = select i1 %c, i54 1, i54 0
  %e = zext i54 %r to i64
  store i64 %e, ptr %out
  ret void
}

define void @t_late_sge_i7(i64 %a, i64 %b, ptr %out) #0 {
  %m = alloca i64
  store i8 0, ptr %m
  %v = load i8, ptr %m
  %z = zext i8 %v to i10
  %s = shl i10 %z, 1
  %t = trunc i10 %s to i7
  %c = icmp sge i7 %t, -64
  %r = select i1 %c, i54 1, i54 0
  %e = zext i54 %r to i64
  store i64 %e, ptr %out
  ret void
}

define void @t_late_slt_i7(i64 %a, i64 %b, ptr %out) #0 {
  %m = alloca i64
  store i8 0, ptr %m
  %v = load i8, ptr %m
  %z = zext i8 %v to i10
  %s = shl i10 %z, 1
  %t = trunc i10 %s to i7
  %c = icmp slt i7 %t, -64
  %r = select i1 %c, i54 1, i54 0
  %e = zext i54 %r to i64
  store i64 %e, ptr %out
  ret void
}

define void @t_late_ult_i7(i64 %a, i64 %b, ptr %out) #0 {
  %m = alloca i64
  store i8 0, ptr %m
  %v = load i8, ptr %m
  %z = zext i8 %v to i10
  %s = shl i10 %z, 1
  %t = trunc i10 %s to i7
  %c = icmp ult i7 %t, -64
  %r = select i1 %c, i54 1, i54 0
  %e = zext i54 %r to i64
  store i64 %e, ptr %out
  ret void
}

define void @t_late_sgt_i24(i64 %a, i64 %b, ptr %out) #0 {
  %m = alloca i64
  store i39 0, ptr %m
  %v = load i39, ptr %m
  %t = trunc i39 %v to i24
  %c = icmp sgt i24 %t, -1
  %r = select i1 %c, i54 1, i54 0
  %e = zext i54 %r to i64
  store i64 %e, ptr %out
  ret void
}

define void @t_late_sge_i24(i64 %a, i64 %b, ptr %out) #0 {
  %m = alloca i64
  store i39 0, ptr %m
  %v = load i39, ptr %m
  %t = trunc i39 %v to i24
  %c = icmp sge i24 %t, -1
  %r = select i1 %c, i54 1, i54 0
  %e = zext i54 %r to i64
  store i64 %e, ptr %out
  ret void
}

define void @t_late_slt_i24(i64 %a, i64 %b, ptr %out) #0 {
  %m = alloca i64
  store i39 0, ptr %m
  %v = load i39, ptr %m
  %t = trunc i39 %v to i24
  %c = icmp slt i24 %t, -1
  %r = select i1 %c, i54 1, i54 0
  %e = zext i54 %r to i64
  store i64 %e, ptr %out
  ret void
}

define void @t_late_ult_i24(i64 %a, i64 %b, ptr %out) #0 {
  %m = alloca i64
  store i39 0, ptr %m
  %v = load i39, ptr %m
  %t = trunc i39 %v to i24
  %c = icmp ult i24 %t, -1
  %r = select i1 %c, i54 1, i54 0
  %e = zext i54 %r to i64
  store i64 %e, ptr %out
  ret void
}

define void @t_late_sgt_i31(i64 %a, i64 %b, ptr %out) #0 {
  %m = alloca i64
  store i39 0, ptr %m
  %v = load i39, ptr %m
  %t = trunc i39 %v to i31
  %c = icmp sgt i31 %t, -5
  %r = select i1 %c, i54 1, i54 0
  %e = zext i54 %r to i64
  store i64 %e, ptr %out
  ret void
}

define void @t_late_sge_i31(i64 %a, i64 %b, ptr %out) #0 {
  %m = alloca i64
  store i39 0, ptr %m
  %v = load i39, ptr %m
  %t = trunc i39 %v to i31
  %c = icmp sge i31 %t, -5
  %r = select i1 %c, i54 1, i54 0
  %e = zext i54 %r to i64
  store i64 %e, ptr %out
  ret void
}

define void @t_late_slt_i31(i64 %a, i64 %b, ptr %out) #0 {
  %m = alloca i64
  store i39 0, ptr %m
  %v = load i39, ptr %m
  %t = trunc i39 %v to i31
  %c = icmp slt i31 %t, -5
  %r = select i1 %c, i54 1, i54 0
  %e = zext i54 %r to i64
  store i64 %e, ptr %out
  ret void
}

define void @t_late_ult_i31(i64 %a, i64 %b, ptr %out) #0 {
  %m = alloca i64
  store i39 0, ptr %m
  %v = load i39, ptr %m
  %t = trunc i39 %v to i31
  %c = icmp ult i31 %t, -5
  %r = select i1 %c, i54 1, i54 0
  %e = zext i54 %r to i64
  store i64 %e, ptr %out
  ret void
}

; The remainder's divisor is a constant only after the transfer, so the division
; that replaces it takes the place of one with a state.
define void @t_late_divisor(i64 %a, i64 %b, ptr %out) #0 {
  %s = icmp slt i64 %a, %b
  %d = select i1 %s, i64 259, i64 259
  %r = srem i64 %a, %d
  %t = trunc i64 %r to i8
  store i8 %t, ptr %out
  ret void
}

attributes #0 = { nounwind }
