; Narrow values (i32, i16, i8) under register pressure: more of them live
; across a call than there are callee-saved registers, so the allocator
; spills them to 4-byte slots and copies them with 32-bit moves
; (x86/mutate.py). Each function folds them into an i64 through zero
; extensions that read the whole register, so a reload has to clear the
; upper half, and a 64-bit addition must not read its 4-byte slot.
; sign_phi has an i32 phi that combining reads as sign-extended to 64
; bits, trunc_phi one fed truncated i64 values; in loop_accumulators
; narrow results feed i32 phis, sharing their 8-byte slots. In phases
; the 4-byte slots of one call and the 8-byte ones of a later call can
; share offsets (stack coloring).
; narrow_spill_check.ll calls them with known results.

target datalayout = "e-m:e-p270:32:32-p271:32:32-p272:64:64-i64:64-i128:128-f80:128-n8:16:32:64-S128"
target triple = "x86_64-unknown-linux-gnu"

declare void @clobber()
@data8 = global [24 x i8] [i8 83, i8 -89, i8 -5, i8 79, i8 -93, i8 -9, i8 75, i8 -97, i8 -14, i8 70, i8 -102, i8 -18, i8 66, i8 -106, i8 -22, i8 62, i8 -111, i8 -27, i8 57, i8 -115, i8 -31, i8 53, i8 -119, i8 -35]
@data16 = global [24 x i16] [i16 -1453, i16 -2905, i16 -4357, i16 -5809, i16 -7261, i16 -8713, i16 -10165, i16 -11617, i16 -13070, i16 -14522, i16 -15974, i16 -17426, i16 -18878, i16 -20330, i16 -21782, i16 -23234, i16 -24687, i16 -26139, i16 -27591, i16 -29043, i16 -30495, i16 -31947, i16 32137, i16 30685]
@data32 = global [24 x i32] [i32 -842270125, i32 -1684540249, i32 1768156923, i32 925886799, i32 83616675, i32 -758653449, i32 -1600923573, i32 1851773599, i32 1009503474, i32 167233350, i32 -675036774, i32 -1517306898, i32 1935390274, i32 1093120150, i32 250850026, i32 -591420098, i32 -1433690223, i32 2019006949, i32 1176736825, i32 334466701, i32 -507803423, i32 -1350073547, i32 2102623625, i32 1260353501]
@data64 = global [24 x i64] [i64 1391688820718163, i64 2783377641436327, i64 4175066462154491, i64 5566755282872655, i64 6958444103590819, i64 8350132924308983, i64 9741821745027147, i64 11133510565745311, i64 12525199386463474, i64 13916888207181638, i64 15308577027899802, i64 16700265848617966, i64 18091954669336130, i64 19483643490054294, i64 20875332310772458, i64 22267021131490622, i64 23658709952208785, i64 25050398772926949, i64 26442087593645113, i64 27833776414363277, i64 29225465235081441, i64 30617154055799605, i64 32008842876517769, i64 33400531697235933]
@sink8 = global i8 0
@sink16 = global i16 0
@sink32 = global i32 0
@sink64 = global i64 0
@after = global i64 0

define i64 @across_call32(i32 %a, i32 %b) {
  %p0 = getelementptr i32, ptr @data32, i64 0
  %l0 = load volatile i32, ptr %p0
  %m0 = mul i32 %l0, %a
  %c0 = add i32 %b, 0
  %v0 = xor i32 %m0, %c0
  store volatile i32 %v0, ptr @sink32
  %p1 = getelementptr i32, ptr @data32, i64 1
  %l1 = load volatile i32, ptr %p1
  %m1 = mul i32 %l1, %a
  %c1 = add i32 %b, 16843009
  %v1 = xor i32 %m1, %c1
  store volatile i32 %v1, ptr @sink32
  %p2 = getelementptr i32, ptr @data32, i64 2
  %l2 = load volatile i32, ptr %p2
  %m2 = mul i32 %l2, %a
  %c2 = add i32 %b, 33686018
  %v2 = xor i32 %m2, %c2
  store volatile i32 %v2, ptr @sink32
  %p3 = getelementptr i32, ptr @data32, i64 3
  %l3 = load volatile i32, ptr %p3
  %m3 = mul i32 %l3, %a
  %c3 = add i32 %b, 50529027
  %v3 = xor i32 %m3, %c3
  store volatile i32 %v3, ptr @sink32
  %p4 = getelementptr i32, ptr @data32, i64 4
  %l4 = load volatile i32, ptr %p4
  %m4 = mul i32 %l4, %a
  %c4 = add i32 %b, 67372036
  %v4 = xor i32 %m4, %c4
  store volatile i32 %v4, ptr @sink32
  %p5 = getelementptr i32, ptr @data32, i64 5
  %l5 = load volatile i32, ptr %p5
  %m5 = mul i32 %l5, %a
  %c5 = add i32 %b, 84215045
  %v5 = xor i32 %m5, %c5
  store volatile i32 %v5, ptr @sink32
  %p6 = getelementptr i32, ptr @data32, i64 6
  %l6 = load volatile i32, ptr %p6
  %m6 = mul i32 %l6, %a
  %c6 = add i32 %b, 101058054
  %v6 = xor i32 %m6, %c6
  store volatile i32 %v6, ptr @sink32
  %p7 = getelementptr i32, ptr @data32, i64 7
  %l7 = load volatile i32, ptr %p7
  %m7 = mul i32 %l7, %a
  %c7 = add i32 %b, 117901063
  %v7 = xor i32 %m7, %c7
  store volatile i32 %v7, ptr @sink32
  %p8 = getelementptr i32, ptr @data32, i64 8
  %l8 = load volatile i32, ptr %p8
  %m8 = mul i32 %l8, %a
  %c8 = add i32 %b, 134744072
  %v8 = xor i32 %m8, %c8
  store volatile i32 %v8, ptr @sink32
  %p9 = getelementptr i32, ptr @data32, i64 9
  %l9 = load volatile i32, ptr %p9
  %m9 = mul i32 %l9, %a
  %c9 = add i32 %b, 151587081
  %v9 = xor i32 %m9, %c9
  store volatile i32 %v9, ptr @sink32
  %p10 = getelementptr i32, ptr @data32, i64 10
  %l10 = load volatile i32, ptr %p10
  %m10 = mul i32 %l10, %a
  %c10 = add i32 %b, 168430090
  %v10 = xor i32 %m10, %c10
  store volatile i32 %v10, ptr @sink32
  %p11 = getelementptr i32, ptr @data32, i64 11
  %l11 = load volatile i32, ptr %p11
  %m11 = mul i32 %l11, %a
  %c11 = add i32 %b, 185273099
  %v11 = xor i32 %m11, %c11
  store volatile i32 %v11, ptr @sink32
  %p12 = getelementptr i32, ptr @data32, i64 12
  %l12 = load volatile i32, ptr %p12
  %m12 = mul i32 %l12, %a
  %c12 = add i32 %b, 202116108
  %v12 = xor i32 %m12, %c12
  store volatile i32 %v12, ptr @sink32
  %p13 = getelementptr i32, ptr @data32, i64 13
  %l13 = load volatile i32, ptr %p13
  %m13 = mul i32 %l13, %a
  %c13 = add i32 %b, 218959117
  %v13 = xor i32 %m13, %c13
  store volatile i32 %v13, ptr @sink32
  %p14 = getelementptr i32, ptr @data32, i64 14
  %l14 = load volatile i32, ptr %p14
  %m14 = mul i32 %l14, %a
  %c14 = add i32 %b, 235802126
  %v14 = xor i32 %m14, %c14
  store volatile i32 %v14, ptr @sink32
  %p15 = getelementptr i32, ptr @data32, i64 15
  %l15 = load volatile i32, ptr %p15
  %m15 = mul i32 %l15, %a
  %c15 = add i32 %b, 252645135
  %v15 = xor i32 %m15, %c15
  store volatile i32 %v15, ptr @sink32
  %p16 = getelementptr i32, ptr @data32, i64 16
  %l16 = load volatile i32, ptr %p16
  %m16 = mul i32 %l16, %a
  %c16 = add i32 %b, 269488144
  %v16 = xor i32 %m16, %c16
  store volatile i32 %v16, ptr @sink32
  %p17 = getelementptr i32, ptr @data32, i64 17
  %l17 = load volatile i32, ptr %p17
  %m17 = mul i32 %l17, %a
  %c17 = add i32 %b, 286331153
  %v17 = xor i32 %m17, %c17
  store volatile i32 %v17, ptr @sink32
  %p18 = getelementptr i32, ptr @data32, i64 18
  %l18 = load volatile i32, ptr %p18
  %m18 = mul i32 %l18, %a
  %c18 = add i32 %b, 303174162
  %v18 = xor i32 %m18, %c18
  store volatile i32 %v18, ptr @sink32
  %p19 = getelementptr i32, ptr @data32, i64 19
  %l19 = load volatile i32, ptr %p19
  %m19 = mul i32 %l19, %a
  %c19 = add i32 %b, 320017171
  %v19 = xor i32 %m19, %c19
  store volatile i32 %v19, ptr @sink32
  %p20 = getelementptr i32, ptr @data32, i64 20
  %l20 = load volatile i32, ptr %p20
  %m20 = mul i32 %l20, %a
  %c20 = add i32 %b, 336860180
  %v20 = xor i32 %m20, %c20
  store volatile i32 %v20, ptr @sink32
  %p21 = getelementptr i32, ptr @data32, i64 21
  %l21 = load volatile i32, ptr %p21
  %m21 = mul i32 %l21, %a
  %c21 = add i32 %b, 353703189
  %v21 = xor i32 %m21, %c21
  store volatile i32 %v21, ptr @sink32
  %p22 = getelementptr i32, ptr @data32, i64 22
  %l22 = load volatile i32, ptr %p22
  %m22 = mul i32 %l22, %a
  %c22 = add i32 %b, 370546198
  %v22 = xor i32 %m22, %c22
  store volatile i32 %v22, ptr @sink32
  %p23 = getelementptr i32, ptr @data32, i64 23
  %l23 = load volatile i32, ptr %p23
  %m23 = mul i32 %l23, %a
  %c23 = add i32 %b, 387389207
  %v23 = xor i32 %m23, %c23
  store volatile i32 %v23, ptr @sink32
  call void @clobber()
  %after = load volatile i64, ptr @after
  %z0 = zext i32 %v0 to i64
  %d0 = shl i64 %after, 1
  %s0 = add i64 %d0, %z0
  %z1 = zext i32 %v1 to i64
  %d1 = shl i64 %s0, 1
  %s1 = add i64 %d1, %z1
  %z2 = zext i32 %v2 to i64
  %d2 = shl i64 %s1, 1
  %s2 = add i64 %d2, %z2
  %z3 = zext i32 %v3 to i64
  %d3 = shl i64 %s2, 1
  %s3 = add i64 %d3, %z3
  %z4 = zext i32 %v4 to i64
  %d4 = shl i64 %s3, 1
  %s4 = add i64 %d4, %z4
  %z5 = zext i32 %v5 to i64
  %d5 = shl i64 %s4, 1
  %s5 = add i64 %d5, %z5
  %z6 = zext i32 %v6 to i64
  %d6 = shl i64 %s5, 1
  %s6 = add i64 %d6, %z6
  %z7 = zext i32 %v7 to i64
  %d7 = shl i64 %s6, 1
  %s7 = add i64 %d7, %z7
  %z8 = zext i32 %v8 to i64
  %d8 = shl i64 %s7, 1
  %s8 = add i64 %d8, %z8
  %z9 = zext i32 %v9 to i64
  %d9 = shl i64 %s8, 1
  %s9 = add i64 %d9, %z9
  %z10 = zext i32 %v10 to i64
  %d10 = shl i64 %s9, 1
  %s10 = add i64 %d10, %z10
  %z11 = zext i32 %v11 to i64
  %d11 = shl i64 %s10, 1
  %s11 = add i64 %d11, %z11
  %z12 = zext i32 %v12 to i64
  %d12 = shl i64 %s11, 1
  %s12 = add i64 %d12, %z12
  %z13 = zext i32 %v13 to i64
  %d13 = shl i64 %s12, 1
  %s13 = add i64 %d13, %z13
  %z14 = zext i32 %v14 to i64
  %d14 = shl i64 %s13, 1
  %s14 = add i64 %d14, %z14
  %z15 = zext i32 %v15 to i64
  %d15 = shl i64 %s14, 1
  %s15 = add i64 %d15, %z15
  %z16 = zext i32 %v16 to i64
  %d16 = shl i64 %s15, 1
  %s16 = add i64 %d16, %z16
  %z17 = zext i32 %v17 to i64
  %d17 = shl i64 %s16, 1
  %s17 = add i64 %d17, %z17
  %z18 = zext i32 %v18 to i64
  %d18 = shl i64 %s17, 1
  %s18 = add i64 %d18, %z18
  %z19 = zext i32 %v19 to i64
  %d19 = shl i64 %s18, 1
  %s19 = add i64 %d19, %z19
  %z20 = zext i32 %v20 to i64
  %d20 = shl i64 %s19, 1
  %s20 = add i64 %d20, %z20
  %z21 = zext i32 %v21 to i64
  %d21 = shl i64 %s20, 1
  %s21 = add i64 %d21, %z21
  %z22 = zext i32 %v22 to i64
  %d22 = shl i64 %s21, 1
  %s22 = add i64 %d22, %z22
  %z23 = zext i32 %v23 to i64
  %d23 = shl i64 %s22, 1
  %s23 = add i64 %d23, %z23
  ret i64 %s23
}

define i64 @across_call16(i16 %a, i16 %b) {
  %p0 = getelementptr i16, ptr @data16, i64 0
  %l0 = load volatile i16, ptr %p0
  %m0 = mul i16 %l0, %a
  %c0 = add i16 %b, 0
  %v0 = xor i16 %m0, %c0
  store volatile i16 %v0, ptr @sink16
  %p1 = getelementptr i16, ptr @data16, i64 1
  %l1 = load volatile i16, ptr %p1
  %m1 = mul i16 %l1, %a
  %c1 = add i16 %b, 257
  %v1 = xor i16 %m1, %c1
  store volatile i16 %v1, ptr @sink16
  %p2 = getelementptr i16, ptr @data16, i64 2
  %l2 = load volatile i16, ptr %p2
  %m2 = mul i16 %l2, %a
  %c2 = add i16 %b, 514
  %v2 = xor i16 %m2, %c2
  store volatile i16 %v2, ptr @sink16
  %p3 = getelementptr i16, ptr @data16, i64 3
  %l3 = load volatile i16, ptr %p3
  %m3 = mul i16 %l3, %a
  %c3 = add i16 %b, 771
  %v3 = xor i16 %m3, %c3
  store volatile i16 %v3, ptr @sink16
  %p4 = getelementptr i16, ptr @data16, i64 4
  %l4 = load volatile i16, ptr %p4
  %m4 = mul i16 %l4, %a
  %c4 = add i16 %b, 1028
  %v4 = xor i16 %m4, %c4
  store volatile i16 %v4, ptr @sink16
  %p5 = getelementptr i16, ptr @data16, i64 5
  %l5 = load volatile i16, ptr %p5
  %m5 = mul i16 %l5, %a
  %c5 = add i16 %b, 1285
  %v5 = xor i16 %m5, %c5
  store volatile i16 %v5, ptr @sink16
  %p6 = getelementptr i16, ptr @data16, i64 6
  %l6 = load volatile i16, ptr %p6
  %m6 = mul i16 %l6, %a
  %c6 = add i16 %b, 1542
  %v6 = xor i16 %m6, %c6
  store volatile i16 %v6, ptr @sink16
  %p7 = getelementptr i16, ptr @data16, i64 7
  %l7 = load volatile i16, ptr %p7
  %m7 = mul i16 %l7, %a
  %c7 = add i16 %b, 1799
  %v7 = xor i16 %m7, %c7
  store volatile i16 %v7, ptr @sink16
  %p8 = getelementptr i16, ptr @data16, i64 8
  %l8 = load volatile i16, ptr %p8
  %m8 = mul i16 %l8, %a
  %c8 = add i16 %b, 2056
  %v8 = xor i16 %m8, %c8
  store volatile i16 %v8, ptr @sink16
  %p9 = getelementptr i16, ptr @data16, i64 9
  %l9 = load volatile i16, ptr %p9
  %m9 = mul i16 %l9, %a
  %c9 = add i16 %b, 2313
  %v9 = xor i16 %m9, %c9
  store volatile i16 %v9, ptr @sink16
  %p10 = getelementptr i16, ptr @data16, i64 10
  %l10 = load volatile i16, ptr %p10
  %m10 = mul i16 %l10, %a
  %c10 = add i16 %b, 2570
  %v10 = xor i16 %m10, %c10
  store volatile i16 %v10, ptr @sink16
  %p11 = getelementptr i16, ptr @data16, i64 11
  %l11 = load volatile i16, ptr %p11
  %m11 = mul i16 %l11, %a
  %c11 = add i16 %b, 2827
  %v11 = xor i16 %m11, %c11
  store volatile i16 %v11, ptr @sink16
  %p12 = getelementptr i16, ptr @data16, i64 12
  %l12 = load volatile i16, ptr %p12
  %m12 = mul i16 %l12, %a
  %c12 = add i16 %b, 3084
  %v12 = xor i16 %m12, %c12
  store volatile i16 %v12, ptr @sink16
  %p13 = getelementptr i16, ptr @data16, i64 13
  %l13 = load volatile i16, ptr %p13
  %m13 = mul i16 %l13, %a
  %c13 = add i16 %b, 3341
  %v13 = xor i16 %m13, %c13
  store volatile i16 %v13, ptr @sink16
  %p14 = getelementptr i16, ptr @data16, i64 14
  %l14 = load volatile i16, ptr %p14
  %m14 = mul i16 %l14, %a
  %c14 = add i16 %b, 3598
  %v14 = xor i16 %m14, %c14
  store volatile i16 %v14, ptr @sink16
  %p15 = getelementptr i16, ptr @data16, i64 15
  %l15 = load volatile i16, ptr %p15
  %m15 = mul i16 %l15, %a
  %c15 = add i16 %b, 3855
  %v15 = xor i16 %m15, %c15
  store volatile i16 %v15, ptr @sink16
  %p16 = getelementptr i16, ptr @data16, i64 16
  %l16 = load volatile i16, ptr %p16
  %m16 = mul i16 %l16, %a
  %c16 = add i16 %b, 4112
  %v16 = xor i16 %m16, %c16
  store volatile i16 %v16, ptr @sink16
  %p17 = getelementptr i16, ptr @data16, i64 17
  %l17 = load volatile i16, ptr %p17
  %m17 = mul i16 %l17, %a
  %c17 = add i16 %b, 4369
  %v17 = xor i16 %m17, %c17
  store volatile i16 %v17, ptr @sink16
  %p18 = getelementptr i16, ptr @data16, i64 18
  %l18 = load volatile i16, ptr %p18
  %m18 = mul i16 %l18, %a
  %c18 = add i16 %b, 4626
  %v18 = xor i16 %m18, %c18
  store volatile i16 %v18, ptr @sink16
  %p19 = getelementptr i16, ptr @data16, i64 19
  %l19 = load volatile i16, ptr %p19
  %m19 = mul i16 %l19, %a
  %c19 = add i16 %b, 4883
  %v19 = xor i16 %m19, %c19
  store volatile i16 %v19, ptr @sink16
  %p20 = getelementptr i16, ptr @data16, i64 20
  %l20 = load volatile i16, ptr %p20
  %m20 = mul i16 %l20, %a
  %c20 = add i16 %b, 5140
  %v20 = xor i16 %m20, %c20
  store volatile i16 %v20, ptr @sink16
  %p21 = getelementptr i16, ptr @data16, i64 21
  %l21 = load volatile i16, ptr %p21
  %m21 = mul i16 %l21, %a
  %c21 = add i16 %b, 5397
  %v21 = xor i16 %m21, %c21
  store volatile i16 %v21, ptr @sink16
  %p22 = getelementptr i16, ptr @data16, i64 22
  %l22 = load volatile i16, ptr %p22
  %m22 = mul i16 %l22, %a
  %c22 = add i16 %b, 5654
  %v22 = xor i16 %m22, %c22
  store volatile i16 %v22, ptr @sink16
  %p23 = getelementptr i16, ptr @data16, i64 23
  %l23 = load volatile i16, ptr %p23
  %m23 = mul i16 %l23, %a
  %c23 = add i16 %b, 5911
  %v23 = xor i16 %m23, %c23
  store volatile i16 %v23, ptr @sink16
  call void @clobber()
  %after = load volatile i64, ptr @after
  %z0 = zext i16 %v0 to i64
  %d0 = shl i64 %after, 1
  %s0 = add i64 %d0, %z0
  %z1 = zext i16 %v1 to i64
  %d1 = shl i64 %s0, 1
  %s1 = add i64 %d1, %z1
  %z2 = zext i16 %v2 to i64
  %d2 = shl i64 %s1, 1
  %s2 = add i64 %d2, %z2
  %z3 = zext i16 %v3 to i64
  %d3 = shl i64 %s2, 1
  %s3 = add i64 %d3, %z3
  %z4 = zext i16 %v4 to i64
  %d4 = shl i64 %s3, 1
  %s4 = add i64 %d4, %z4
  %z5 = zext i16 %v5 to i64
  %d5 = shl i64 %s4, 1
  %s5 = add i64 %d5, %z5
  %z6 = zext i16 %v6 to i64
  %d6 = shl i64 %s5, 1
  %s6 = add i64 %d6, %z6
  %z7 = zext i16 %v7 to i64
  %d7 = shl i64 %s6, 1
  %s7 = add i64 %d7, %z7
  %z8 = zext i16 %v8 to i64
  %d8 = shl i64 %s7, 1
  %s8 = add i64 %d8, %z8
  %z9 = zext i16 %v9 to i64
  %d9 = shl i64 %s8, 1
  %s9 = add i64 %d9, %z9
  %z10 = zext i16 %v10 to i64
  %d10 = shl i64 %s9, 1
  %s10 = add i64 %d10, %z10
  %z11 = zext i16 %v11 to i64
  %d11 = shl i64 %s10, 1
  %s11 = add i64 %d11, %z11
  %z12 = zext i16 %v12 to i64
  %d12 = shl i64 %s11, 1
  %s12 = add i64 %d12, %z12
  %z13 = zext i16 %v13 to i64
  %d13 = shl i64 %s12, 1
  %s13 = add i64 %d13, %z13
  %z14 = zext i16 %v14 to i64
  %d14 = shl i64 %s13, 1
  %s14 = add i64 %d14, %z14
  %z15 = zext i16 %v15 to i64
  %d15 = shl i64 %s14, 1
  %s15 = add i64 %d15, %z15
  %z16 = zext i16 %v16 to i64
  %d16 = shl i64 %s15, 1
  %s16 = add i64 %d16, %z16
  %z17 = zext i16 %v17 to i64
  %d17 = shl i64 %s16, 1
  %s17 = add i64 %d17, %z17
  %z18 = zext i16 %v18 to i64
  %d18 = shl i64 %s17, 1
  %s18 = add i64 %d18, %z18
  %z19 = zext i16 %v19 to i64
  %d19 = shl i64 %s18, 1
  %s19 = add i64 %d19, %z19
  %z20 = zext i16 %v20 to i64
  %d20 = shl i64 %s19, 1
  %s20 = add i64 %d20, %z20
  %z21 = zext i16 %v21 to i64
  %d21 = shl i64 %s20, 1
  %s21 = add i64 %d21, %z21
  %z22 = zext i16 %v22 to i64
  %d22 = shl i64 %s21, 1
  %s22 = add i64 %d22, %z22
  %z23 = zext i16 %v23 to i64
  %d23 = shl i64 %s22, 1
  %s23 = add i64 %d23, %z23
  ret i64 %s23
}

define i64 @across_call8(i8 %a, i8 %b) {
  %p0 = getelementptr i8, ptr @data8, i64 0
  %l0 = load volatile i8, ptr %p0
  %m0 = mul i8 %l0, %a
  %c0 = add i8 %b, 0
  %v0 = xor i8 %m0, %c0
  store volatile i8 %v0, ptr @sink8
  %p1 = getelementptr i8, ptr @data8, i64 1
  %l1 = load volatile i8, ptr %p1
  %m1 = mul i8 %l1, %a
  %c1 = add i8 %b, 1
  %v1 = xor i8 %m1, %c1
  store volatile i8 %v1, ptr @sink8
  %p2 = getelementptr i8, ptr @data8, i64 2
  %l2 = load volatile i8, ptr %p2
  %m2 = mul i8 %l2, %a
  %c2 = add i8 %b, 2
  %v2 = xor i8 %m2, %c2
  store volatile i8 %v2, ptr @sink8
  %p3 = getelementptr i8, ptr @data8, i64 3
  %l3 = load volatile i8, ptr %p3
  %m3 = mul i8 %l3, %a
  %c3 = add i8 %b, 3
  %v3 = xor i8 %m3, %c3
  store volatile i8 %v3, ptr @sink8
  %p4 = getelementptr i8, ptr @data8, i64 4
  %l4 = load volatile i8, ptr %p4
  %m4 = mul i8 %l4, %a
  %c4 = add i8 %b, 4
  %v4 = xor i8 %m4, %c4
  store volatile i8 %v4, ptr @sink8
  %p5 = getelementptr i8, ptr @data8, i64 5
  %l5 = load volatile i8, ptr %p5
  %m5 = mul i8 %l5, %a
  %c5 = add i8 %b, 5
  %v5 = xor i8 %m5, %c5
  store volatile i8 %v5, ptr @sink8
  %p6 = getelementptr i8, ptr @data8, i64 6
  %l6 = load volatile i8, ptr %p6
  %m6 = mul i8 %l6, %a
  %c6 = add i8 %b, 6
  %v6 = xor i8 %m6, %c6
  store volatile i8 %v6, ptr @sink8
  %p7 = getelementptr i8, ptr @data8, i64 7
  %l7 = load volatile i8, ptr %p7
  %m7 = mul i8 %l7, %a
  %c7 = add i8 %b, 7
  %v7 = xor i8 %m7, %c7
  store volatile i8 %v7, ptr @sink8
  %p8 = getelementptr i8, ptr @data8, i64 8
  %l8 = load volatile i8, ptr %p8
  %m8 = mul i8 %l8, %a
  %c8 = add i8 %b, 8
  %v8 = xor i8 %m8, %c8
  store volatile i8 %v8, ptr @sink8
  %p9 = getelementptr i8, ptr @data8, i64 9
  %l9 = load volatile i8, ptr %p9
  %m9 = mul i8 %l9, %a
  %c9 = add i8 %b, 9
  %v9 = xor i8 %m9, %c9
  store volatile i8 %v9, ptr @sink8
  %p10 = getelementptr i8, ptr @data8, i64 10
  %l10 = load volatile i8, ptr %p10
  %m10 = mul i8 %l10, %a
  %c10 = add i8 %b, 10
  %v10 = xor i8 %m10, %c10
  store volatile i8 %v10, ptr @sink8
  %p11 = getelementptr i8, ptr @data8, i64 11
  %l11 = load volatile i8, ptr %p11
  %m11 = mul i8 %l11, %a
  %c11 = add i8 %b, 11
  %v11 = xor i8 %m11, %c11
  store volatile i8 %v11, ptr @sink8
  %p12 = getelementptr i8, ptr @data8, i64 12
  %l12 = load volatile i8, ptr %p12
  %m12 = mul i8 %l12, %a
  %c12 = add i8 %b, 12
  %v12 = xor i8 %m12, %c12
  store volatile i8 %v12, ptr @sink8
  %p13 = getelementptr i8, ptr @data8, i64 13
  %l13 = load volatile i8, ptr %p13
  %m13 = mul i8 %l13, %a
  %c13 = add i8 %b, 13
  %v13 = xor i8 %m13, %c13
  store volatile i8 %v13, ptr @sink8
  %p14 = getelementptr i8, ptr @data8, i64 14
  %l14 = load volatile i8, ptr %p14
  %m14 = mul i8 %l14, %a
  %c14 = add i8 %b, 14
  %v14 = xor i8 %m14, %c14
  store volatile i8 %v14, ptr @sink8
  %p15 = getelementptr i8, ptr @data8, i64 15
  %l15 = load volatile i8, ptr %p15
  %m15 = mul i8 %l15, %a
  %c15 = add i8 %b, 15
  %v15 = xor i8 %m15, %c15
  store volatile i8 %v15, ptr @sink8
  %p16 = getelementptr i8, ptr @data8, i64 16
  %l16 = load volatile i8, ptr %p16
  %m16 = mul i8 %l16, %a
  %c16 = add i8 %b, 16
  %v16 = xor i8 %m16, %c16
  store volatile i8 %v16, ptr @sink8
  %p17 = getelementptr i8, ptr @data8, i64 17
  %l17 = load volatile i8, ptr %p17
  %m17 = mul i8 %l17, %a
  %c17 = add i8 %b, 17
  %v17 = xor i8 %m17, %c17
  store volatile i8 %v17, ptr @sink8
  %p18 = getelementptr i8, ptr @data8, i64 18
  %l18 = load volatile i8, ptr %p18
  %m18 = mul i8 %l18, %a
  %c18 = add i8 %b, 18
  %v18 = xor i8 %m18, %c18
  store volatile i8 %v18, ptr @sink8
  %p19 = getelementptr i8, ptr @data8, i64 19
  %l19 = load volatile i8, ptr %p19
  %m19 = mul i8 %l19, %a
  %c19 = add i8 %b, 19
  %v19 = xor i8 %m19, %c19
  store volatile i8 %v19, ptr @sink8
  %p20 = getelementptr i8, ptr @data8, i64 20
  %l20 = load volatile i8, ptr %p20
  %m20 = mul i8 %l20, %a
  %c20 = add i8 %b, 20
  %v20 = xor i8 %m20, %c20
  store volatile i8 %v20, ptr @sink8
  %p21 = getelementptr i8, ptr @data8, i64 21
  %l21 = load volatile i8, ptr %p21
  %m21 = mul i8 %l21, %a
  %c21 = add i8 %b, 21
  %v21 = xor i8 %m21, %c21
  store volatile i8 %v21, ptr @sink8
  %p22 = getelementptr i8, ptr @data8, i64 22
  %l22 = load volatile i8, ptr %p22
  %m22 = mul i8 %l22, %a
  %c22 = add i8 %b, 22
  %v22 = xor i8 %m22, %c22
  store volatile i8 %v22, ptr @sink8
  %p23 = getelementptr i8, ptr @data8, i64 23
  %l23 = load volatile i8, ptr %p23
  %m23 = mul i8 %l23, %a
  %c23 = add i8 %b, 23
  %v23 = xor i8 %m23, %c23
  store volatile i8 %v23, ptr @sink8
  call void @clobber()
  %after = load volatile i64, ptr @after
  %z0 = zext i8 %v0 to i64
  %d0 = shl i64 %after, 1
  %s0 = add i64 %d0, %z0
  %z1 = zext i8 %v1 to i64
  %d1 = shl i64 %s0, 1
  %s1 = add i64 %d1, %z1
  %z2 = zext i8 %v2 to i64
  %d2 = shl i64 %s1, 1
  %s2 = add i64 %d2, %z2
  %z3 = zext i8 %v3 to i64
  %d3 = shl i64 %s2, 1
  %s3 = add i64 %d3, %z3
  %z4 = zext i8 %v4 to i64
  %d4 = shl i64 %s3, 1
  %s4 = add i64 %d4, %z4
  %z5 = zext i8 %v5 to i64
  %d5 = shl i64 %s4, 1
  %s5 = add i64 %d5, %z5
  %z6 = zext i8 %v6 to i64
  %d6 = shl i64 %s5, 1
  %s6 = add i64 %d6, %z6
  %z7 = zext i8 %v7 to i64
  %d7 = shl i64 %s6, 1
  %s7 = add i64 %d7, %z7
  %z8 = zext i8 %v8 to i64
  %d8 = shl i64 %s7, 1
  %s8 = add i64 %d8, %z8
  %z9 = zext i8 %v9 to i64
  %d9 = shl i64 %s8, 1
  %s9 = add i64 %d9, %z9
  %z10 = zext i8 %v10 to i64
  %d10 = shl i64 %s9, 1
  %s10 = add i64 %d10, %z10
  %z11 = zext i8 %v11 to i64
  %d11 = shl i64 %s10, 1
  %s11 = add i64 %d11, %z11
  %z12 = zext i8 %v12 to i64
  %d12 = shl i64 %s11, 1
  %s12 = add i64 %d12, %z12
  %z13 = zext i8 %v13 to i64
  %d13 = shl i64 %s12, 1
  %s13 = add i64 %d13, %z13
  %z14 = zext i8 %v14 to i64
  %d14 = shl i64 %s13, 1
  %s14 = add i64 %d14, %z14
  %z15 = zext i8 %v15 to i64
  %d15 = shl i64 %s14, 1
  %s15 = add i64 %d15, %z15
  %z16 = zext i8 %v16 to i64
  %d16 = shl i64 %s15, 1
  %s16 = add i64 %d16, %z16
  %z17 = zext i8 %v17 to i64
  %d17 = shl i64 %s16, 1
  %s17 = add i64 %d17, %z17
  %z18 = zext i8 %v18 to i64
  %d18 = shl i64 %s17, 1
  %s18 = add i64 %d18, %z18
  %z19 = zext i8 %v19 to i64
  %d19 = shl i64 %s18, 1
  %s19 = add i64 %d19, %z19
  %z20 = zext i8 %v20 to i64
  %d20 = shl i64 %s19, 1
  %s20 = add i64 %d20, %z20
  %z21 = zext i8 %v21 to i64
  %d21 = shl i64 %s20, 1
  %s21 = add i64 %d21, %z21
  %z22 = zext i8 %v22 to i64
  %d22 = shl i64 %s21, 1
  %s22 = add i64 %d22, %z22
  %z23 = zext i8 %v23 to i64
  %d23 = shl i64 %s22, 1
  %s23 = add i64 %d23, %z23
  ret i64 %s23
}

define i64 @across_sub(i32 %a, i32 %b) {
  %p0 = getelementptr i32, ptr @data32, i64 0
  %l0 = load volatile i32, ptr %p0
  %m0 = mul i32 %l0, %a
  %c0 = add i32 %b, 0
  %v0 = xor i32 %m0, %c0
  store volatile i32 %v0, ptr @sink32
  %p1 = getelementptr i32, ptr @data32, i64 1
  %l1 = load volatile i32, ptr %p1
  %m1 = mul i32 %l1, %a
  %c1 = add i32 %b, 16843009
  %v1 = xor i32 %m1, %c1
  store volatile i32 %v1, ptr @sink32
  %p2 = getelementptr i32, ptr @data32, i64 2
  %l2 = load volatile i32, ptr %p2
  %m2 = mul i32 %l2, %a
  %c2 = add i32 %b, 33686018
  %v2 = xor i32 %m2, %c2
  store volatile i32 %v2, ptr @sink32
  %p3 = getelementptr i32, ptr @data32, i64 3
  %l3 = load volatile i32, ptr %p3
  %m3 = mul i32 %l3, %a
  %c3 = add i32 %b, 50529027
  %v3 = xor i32 %m3, %c3
  store volatile i32 %v3, ptr @sink32
  %p4 = getelementptr i32, ptr @data32, i64 4
  %l4 = load volatile i32, ptr %p4
  %m4 = mul i32 %l4, %a
  %c4 = add i32 %b, 67372036
  %v4 = xor i32 %m4, %c4
  store volatile i32 %v4, ptr @sink32
  %p5 = getelementptr i32, ptr @data32, i64 5
  %l5 = load volatile i32, ptr %p5
  %m5 = mul i32 %l5, %a
  %c5 = add i32 %b, 84215045
  %v5 = xor i32 %m5, %c5
  store volatile i32 %v5, ptr @sink32
  %p6 = getelementptr i32, ptr @data32, i64 6
  %l6 = load volatile i32, ptr %p6
  %m6 = mul i32 %l6, %a
  %c6 = add i32 %b, 101058054
  %v6 = xor i32 %m6, %c6
  store volatile i32 %v6, ptr @sink32
  %p7 = getelementptr i32, ptr @data32, i64 7
  %l7 = load volatile i32, ptr %p7
  %m7 = mul i32 %l7, %a
  %c7 = add i32 %b, 117901063
  %v7 = xor i32 %m7, %c7
  store volatile i32 %v7, ptr @sink32
  %p8 = getelementptr i32, ptr @data32, i64 8
  %l8 = load volatile i32, ptr %p8
  %m8 = mul i32 %l8, %a
  %c8 = add i32 %b, 134744072
  %v8 = xor i32 %m8, %c8
  store volatile i32 %v8, ptr @sink32
  %p9 = getelementptr i32, ptr @data32, i64 9
  %l9 = load volatile i32, ptr %p9
  %m9 = mul i32 %l9, %a
  %c9 = add i32 %b, 151587081
  %v9 = xor i32 %m9, %c9
  store volatile i32 %v9, ptr @sink32
  %p10 = getelementptr i32, ptr @data32, i64 10
  %l10 = load volatile i32, ptr %p10
  %m10 = mul i32 %l10, %a
  %c10 = add i32 %b, 168430090
  %v10 = xor i32 %m10, %c10
  store volatile i32 %v10, ptr @sink32
  %p11 = getelementptr i32, ptr @data32, i64 11
  %l11 = load volatile i32, ptr %p11
  %m11 = mul i32 %l11, %a
  %c11 = add i32 %b, 185273099
  %v11 = xor i32 %m11, %c11
  store volatile i32 %v11, ptr @sink32
  %p12 = getelementptr i32, ptr @data32, i64 12
  %l12 = load volatile i32, ptr %p12
  %m12 = mul i32 %l12, %a
  %c12 = add i32 %b, 202116108
  %v12 = xor i32 %m12, %c12
  store volatile i32 %v12, ptr @sink32
  %p13 = getelementptr i32, ptr @data32, i64 13
  %l13 = load volatile i32, ptr %p13
  %m13 = mul i32 %l13, %a
  %c13 = add i32 %b, 218959117
  %v13 = xor i32 %m13, %c13
  store volatile i32 %v13, ptr @sink32
  %p14 = getelementptr i32, ptr @data32, i64 14
  %l14 = load volatile i32, ptr %p14
  %m14 = mul i32 %l14, %a
  %c14 = add i32 %b, 235802126
  %v14 = xor i32 %m14, %c14
  store volatile i32 %v14, ptr @sink32
  %p15 = getelementptr i32, ptr @data32, i64 15
  %l15 = load volatile i32, ptr %p15
  %m15 = mul i32 %l15, %a
  %c15 = add i32 %b, 252645135
  %v15 = xor i32 %m15, %c15
  store volatile i32 %v15, ptr @sink32
  %p16 = getelementptr i32, ptr @data32, i64 16
  %l16 = load volatile i32, ptr %p16
  %m16 = mul i32 %l16, %a
  %c16 = add i32 %b, 269488144
  %v16 = xor i32 %m16, %c16
  store volatile i32 %v16, ptr @sink32
  %p17 = getelementptr i32, ptr @data32, i64 17
  %l17 = load volatile i32, ptr %p17
  %m17 = mul i32 %l17, %a
  %c17 = add i32 %b, 286331153
  %v17 = xor i32 %m17, %c17
  store volatile i32 %v17, ptr @sink32
  %p18 = getelementptr i32, ptr @data32, i64 18
  %l18 = load volatile i32, ptr %p18
  %m18 = mul i32 %l18, %a
  %c18 = add i32 %b, 303174162
  %v18 = xor i32 %m18, %c18
  store volatile i32 %v18, ptr @sink32
  %p19 = getelementptr i32, ptr @data32, i64 19
  %l19 = load volatile i32, ptr %p19
  %m19 = mul i32 %l19, %a
  %c19 = add i32 %b, 320017171
  %v19 = xor i32 %m19, %c19
  store volatile i32 %v19, ptr @sink32
  %p20 = getelementptr i32, ptr @data32, i64 20
  %l20 = load volatile i32, ptr %p20
  %m20 = mul i32 %l20, %a
  %c20 = add i32 %b, 336860180
  %v20 = xor i32 %m20, %c20
  store volatile i32 %v20, ptr @sink32
  %p21 = getelementptr i32, ptr @data32, i64 21
  %l21 = load volatile i32, ptr %p21
  %m21 = mul i32 %l21, %a
  %c21 = add i32 %b, 353703189
  %v21 = xor i32 %m21, %c21
  store volatile i32 %v21, ptr @sink32
  %p22 = getelementptr i32, ptr @data32, i64 22
  %l22 = load volatile i32, ptr %p22
  %m22 = mul i32 %l22, %a
  %c22 = add i32 %b, 370546198
  %v22 = xor i32 %m22, %c22
  store volatile i32 %v22, ptr @sink32
  %p23 = getelementptr i32, ptr @data32, i64 23
  %l23 = load volatile i32, ptr %p23
  %m23 = mul i32 %l23, %a
  %c23 = add i32 %b, 387389207
  %v23 = xor i32 %m23, %c23
  store volatile i32 %v23, ptr @sink32
  call void @clobber()
  %after = load volatile i64, ptr @after
  %z0 = zext i32 %v0 to i64
  %s0 = sub i64 %after, %z0
  %t0 = xor i64 %s0, 0
  %z1 = zext i32 %v1 to i64
  %s1 = sub i64 %t0, %z1
  %t1 = xor i64 %s1, 65537
  %z2 = zext i32 %v2 to i64
  %s2 = sub i64 %t1, %z2
  %t2 = xor i64 %s2, 131074
  %z3 = zext i32 %v3 to i64
  %s3 = sub i64 %t2, %z3
  %t3 = xor i64 %s3, 196611
  %z4 = zext i32 %v4 to i64
  %s4 = sub i64 %t3, %z4
  %t4 = xor i64 %s4, 262148
  %z5 = zext i32 %v5 to i64
  %s5 = sub i64 %t4, %z5
  %t5 = xor i64 %s5, 327685
  %z6 = zext i32 %v6 to i64
  %s6 = sub i64 %t5, %z6
  %t6 = xor i64 %s6, 393222
  %z7 = zext i32 %v7 to i64
  %s7 = sub i64 %t6, %z7
  %t7 = xor i64 %s7, 458759
  %z8 = zext i32 %v8 to i64
  %s8 = sub i64 %t7, %z8
  %t8 = xor i64 %s8, 524296
  %z9 = zext i32 %v9 to i64
  %s9 = sub i64 %t8, %z9
  %t9 = xor i64 %s9, 589833
  %z10 = zext i32 %v10 to i64
  %s10 = sub i64 %t9, %z10
  %t10 = xor i64 %s10, 655370
  %z11 = zext i32 %v11 to i64
  %s11 = sub i64 %t10, %z11
  %t11 = xor i64 %s11, 720907
  %z12 = zext i32 %v12 to i64
  %s12 = sub i64 %t11, %z12
  %t12 = xor i64 %s12, 786444
  %z13 = zext i32 %v13 to i64
  %s13 = sub i64 %t12, %z13
  %t13 = xor i64 %s13, 851981
  %z14 = zext i32 %v14 to i64
  %s14 = sub i64 %t13, %z14
  %t14 = xor i64 %s14, 917518
  %z15 = zext i32 %v15 to i64
  %s15 = sub i64 %t14, %z15
  %t15 = xor i64 %s15, 983055
  %z16 = zext i32 %v16 to i64
  %s16 = sub i64 %t15, %z16
  %t16 = xor i64 %s16, 1048592
  %z17 = zext i32 %v17 to i64
  %s17 = sub i64 %t16, %z17
  %t17 = xor i64 %s17, 1114129
  %z18 = zext i32 %v18 to i64
  %s18 = sub i64 %t17, %z18
  %t18 = xor i64 %s18, 1179666
  %z19 = zext i32 %v19 to i64
  %s19 = sub i64 %t18, %z19
  %t19 = xor i64 %s19, 1245203
  %z20 = zext i32 %v20 to i64
  %s20 = sub i64 %t19, %z20
  %t20 = xor i64 %s20, 1310740
  %z21 = zext i32 %v21 to i64
  %s21 = sub i64 %t20, %z21
  %t21 = xor i64 %s21, 1376277
  %z22 = zext i32 %v22 to i64
  %s22 = sub i64 %t21, %z22
  %t22 = xor i64 %s22, 1441814
  %z23 = zext i32 %v23 to i64
  %s23 = sub i64 %t22, %z23
  %t23 = xor i64 %s23, 1507351
  ret i64 %t23
}

define i64 @phases(i32 %a, i64 %b) {
  %np0 = getelementptr i32, ptr @data32, i64 0
  %nl0 = load volatile i32, ptr %np0
  %nm0 = mul i32 %nl0, %a
  %nc0 = add i32 %a, 0
  %nv0 = xor i32 %nm0, %nc0
  store volatile i32 %nv0, ptr @sink32
  %np1 = getelementptr i32, ptr @data32, i64 1
  %nl1 = load volatile i32, ptr %np1
  %nm1 = mul i32 %nl1, %a
  %nc1 = add i32 %a, 16843009
  %nv1 = xor i32 %nm1, %nc1
  store volatile i32 %nv1, ptr @sink32
  %np2 = getelementptr i32, ptr @data32, i64 2
  %nl2 = load volatile i32, ptr %np2
  %nm2 = mul i32 %nl2, %a
  %nc2 = add i32 %a, 33686018
  %nv2 = xor i32 %nm2, %nc2
  store volatile i32 %nv2, ptr @sink32
  %np3 = getelementptr i32, ptr @data32, i64 3
  %nl3 = load volatile i32, ptr %np3
  %nm3 = mul i32 %nl3, %a
  %nc3 = add i32 %a, 50529027
  %nv3 = xor i32 %nm3, %nc3
  store volatile i32 %nv3, ptr @sink32
  %np4 = getelementptr i32, ptr @data32, i64 4
  %nl4 = load volatile i32, ptr %np4
  %nm4 = mul i32 %nl4, %a
  %nc4 = add i32 %a, 67372036
  %nv4 = xor i32 %nm4, %nc4
  store volatile i32 %nv4, ptr @sink32
  %np5 = getelementptr i32, ptr @data32, i64 5
  %nl5 = load volatile i32, ptr %np5
  %nm5 = mul i32 %nl5, %a
  %nc5 = add i32 %a, 84215045
  %nv5 = xor i32 %nm5, %nc5
  store volatile i32 %nv5, ptr @sink32
  %np6 = getelementptr i32, ptr @data32, i64 6
  %nl6 = load volatile i32, ptr %np6
  %nm6 = mul i32 %nl6, %a
  %nc6 = add i32 %a, 101058054
  %nv6 = xor i32 %nm6, %nc6
  store volatile i32 %nv6, ptr @sink32
  %np7 = getelementptr i32, ptr @data32, i64 7
  %nl7 = load volatile i32, ptr %np7
  %nm7 = mul i32 %nl7, %a
  %nc7 = add i32 %a, 117901063
  %nv7 = xor i32 %nm7, %nc7
  store volatile i32 %nv7, ptr @sink32
  %np8 = getelementptr i32, ptr @data32, i64 8
  %nl8 = load volatile i32, ptr %np8
  %nm8 = mul i32 %nl8, %a
  %nc8 = add i32 %a, 134744072
  %nv8 = xor i32 %nm8, %nc8
  store volatile i32 %nv8, ptr @sink32
  %np9 = getelementptr i32, ptr @data32, i64 9
  %nl9 = load volatile i32, ptr %np9
  %nm9 = mul i32 %nl9, %a
  %nc9 = add i32 %a, 151587081
  %nv9 = xor i32 %nm9, %nc9
  store volatile i32 %nv9, ptr @sink32
  %np10 = getelementptr i32, ptr @data32, i64 10
  %nl10 = load volatile i32, ptr %np10
  %nm10 = mul i32 %nl10, %a
  %nc10 = add i32 %a, 168430090
  %nv10 = xor i32 %nm10, %nc10
  store volatile i32 %nv10, ptr @sink32
  %np11 = getelementptr i32, ptr @data32, i64 11
  %nl11 = load volatile i32, ptr %np11
  %nm11 = mul i32 %nl11, %a
  %nc11 = add i32 %a, 185273099
  %nv11 = xor i32 %nm11, %nc11
  store volatile i32 %nv11, ptr @sink32
  %np12 = getelementptr i32, ptr @data32, i64 12
  %nl12 = load volatile i32, ptr %np12
  %nm12 = mul i32 %nl12, %a
  %nc12 = add i32 %a, 202116108
  %nv12 = xor i32 %nm12, %nc12
  store volatile i32 %nv12, ptr @sink32
  %np13 = getelementptr i32, ptr @data32, i64 13
  %nl13 = load volatile i32, ptr %np13
  %nm13 = mul i32 %nl13, %a
  %nc13 = add i32 %a, 218959117
  %nv13 = xor i32 %nm13, %nc13
  store volatile i32 %nv13, ptr @sink32
  %np14 = getelementptr i32, ptr @data32, i64 14
  %nl14 = load volatile i32, ptr %np14
  %nm14 = mul i32 %nl14, %a
  %nc14 = add i32 %a, 235802126
  %nv14 = xor i32 %nm14, %nc14
  store volatile i32 %nv14, ptr @sink32
  %np15 = getelementptr i32, ptr @data32, i64 15
  %nl15 = load volatile i32, ptr %np15
  %nm15 = mul i32 %nl15, %a
  %nc15 = add i32 %a, 252645135
  %nv15 = xor i32 %nm15, %nc15
  store volatile i32 %nv15, ptr @sink32
  %np16 = getelementptr i32, ptr @data32, i64 16
  %nl16 = load volatile i32, ptr %np16
  %nm16 = mul i32 %nl16, %a
  %nc16 = add i32 %a, 269488144
  %nv16 = xor i32 %nm16, %nc16
  store volatile i32 %nv16, ptr @sink32
  %np17 = getelementptr i32, ptr @data32, i64 17
  %nl17 = load volatile i32, ptr %np17
  %nm17 = mul i32 %nl17, %a
  %nc17 = add i32 %a, 286331153
  %nv17 = xor i32 %nm17, %nc17
  store volatile i32 %nv17, ptr @sink32
  %np18 = getelementptr i32, ptr @data32, i64 18
  %nl18 = load volatile i32, ptr %np18
  %nm18 = mul i32 %nl18, %a
  %nc18 = add i32 %a, 303174162
  %nv18 = xor i32 %nm18, %nc18
  store volatile i32 %nv18, ptr @sink32
  %np19 = getelementptr i32, ptr @data32, i64 19
  %nl19 = load volatile i32, ptr %np19
  %nm19 = mul i32 %nl19, %a
  %nc19 = add i32 %a, 320017171
  %nv19 = xor i32 %nm19, %nc19
  store volatile i32 %nv19, ptr @sink32
  %np20 = getelementptr i32, ptr @data32, i64 20
  %nl20 = load volatile i32, ptr %np20
  %nm20 = mul i32 %nl20, %a
  %nc20 = add i32 %a, 336860180
  %nv20 = xor i32 %nm20, %nc20
  store volatile i32 %nv20, ptr @sink32
  %np21 = getelementptr i32, ptr @data32, i64 21
  %nl21 = load volatile i32, ptr %np21
  %nm21 = mul i32 %nl21, %a
  %nc21 = add i32 %a, 353703189
  %nv21 = xor i32 %nm21, %nc21
  store volatile i32 %nv21, ptr @sink32
  %np22 = getelementptr i32, ptr @data32, i64 22
  %nl22 = load volatile i32, ptr %np22
  %nm22 = mul i32 %nl22, %a
  %nc22 = add i32 %a, 370546198
  %nv22 = xor i32 %nm22, %nc22
  store volatile i32 %nv22, ptr @sink32
  %np23 = getelementptr i32, ptr @data32, i64 23
  %nl23 = load volatile i32, ptr %np23
  %nm23 = mul i32 %nl23, %a
  %nc23 = add i32 %a, 387389207
  %nv23 = xor i32 %nm23, %nc23
  store volatile i32 %nv23, ptr @sink32
  call void @clobber()
  %after = load volatile i64, ptr @after
  %nz0 = zext i32 %nv0 to i64
  %nd0 = shl i64 %after, 1
  %ns0 = add i64 %nd0, %nz0
  %nz1 = zext i32 %nv1 to i64
  %nd1 = shl i64 %ns0, 1
  %ns1 = add i64 %nd1, %nz1
  %nz2 = zext i32 %nv2 to i64
  %nd2 = shl i64 %ns1, 1
  %ns2 = add i64 %nd2, %nz2
  %nz3 = zext i32 %nv3 to i64
  %nd3 = shl i64 %ns2, 1
  %ns3 = add i64 %nd3, %nz3
  %nz4 = zext i32 %nv4 to i64
  %nd4 = shl i64 %ns3, 1
  %ns4 = add i64 %nd4, %nz4
  %nz5 = zext i32 %nv5 to i64
  %nd5 = shl i64 %ns4, 1
  %ns5 = add i64 %nd5, %nz5
  %nz6 = zext i32 %nv6 to i64
  %nd6 = shl i64 %ns5, 1
  %ns6 = add i64 %nd6, %nz6
  %nz7 = zext i32 %nv7 to i64
  %nd7 = shl i64 %ns6, 1
  %ns7 = add i64 %nd7, %nz7
  %nz8 = zext i32 %nv8 to i64
  %nd8 = shl i64 %ns7, 1
  %ns8 = add i64 %nd8, %nz8
  %nz9 = zext i32 %nv9 to i64
  %nd9 = shl i64 %ns8, 1
  %ns9 = add i64 %nd9, %nz9
  %nz10 = zext i32 %nv10 to i64
  %nd10 = shl i64 %ns9, 1
  %ns10 = add i64 %nd10, %nz10
  %nz11 = zext i32 %nv11 to i64
  %nd11 = shl i64 %ns10, 1
  %ns11 = add i64 %nd11, %nz11
  %nz12 = zext i32 %nv12 to i64
  %nd12 = shl i64 %ns11, 1
  %ns12 = add i64 %nd12, %nz12
  %nz13 = zext i32 %nv13 to i64
  %nd13 = shl i64 %ns12, 1
  %ns13 = add i64 %nd13, %nz13
  %nz14 = zext i32 %nv14 to i64
  %nd14 = shl i64 %ns13, 1
  %ns14 = add i64 %nd14, %nz14
  %nz15 = zext i32 %nv15 to i64
  %nd15 = shl i64 %ns14, 1
  %ns15 = add i64 %nd15, %nz15
  %nz16 = zext i32 %nv16 to i64
  %nd16 = shl i64 %ns15, 1
  %ns16 = add i64 %nd16, %nz16
  %nz17 = zext i32 %nv17 to i64
  %nd17 = shl i64 %ns16, 1
  %ns17 = add i64 %nd17, %nz17
  %nz18 = zext i32 %nv18 to i64
  %nd18 = shl i64 %ns17, 1
  %ns18 = add i64 %nd18, %nz18
  %nz19 = zext i32 %nv19 to i64
  %nd19 = shl i64 %ns18, 1
  %ns19 = add i64 %nd19, %nz19
  %nz20 = zext i32 %nv20 to i64
  %nd20 = shl i64 %ns19, 1
  %ns20 = add i64 %nd20, %nz20
  %nz21 = zext i32 %nv21 to i64
  %nd21 = shl i64 %ns20, 1
  %ns21 = add i64 %nd21, %nz21
  %nz22 = zext i32 %nv22 to i64
  %nd22 = shl i64 %ns21, 1
  %ns22 = add i64 %nd22, %nz22
  %nz23 = zext i32 %nv23 to i64
  %nd23 = shl i64 %ns22, 1
  %ns23 = add i64 %nd23, %nz23
  %wp0 = getelementptr i64, ptr @data64, i64 0
  %wl0 = load volatile i64, ptr %wp0
  %wv0 = xor i64 %wl0, %b
  store volatile i64 %wv0, ptr @sink64
  %wp1 = getelementptr i64, ptr @data64, i64 1
  %wl1 = load volatile i64, ptr %wp1
  %wv1 = xor i64 %wl1, %b
  store volatile i64 %wv1, ptr @sink64
  %wp2 = getelementptr i64, ptr @data64, i64 2
  %wl2 = load volatile i64, ptr %wp2
  %wv2 = xor i64 %wl2, %b
  store volatile i64 %wv2, ptr @sink64
  %wp3 = getelementptr i64, ptr @data64, i64 3
  %wl3 = load volatile i64, ptr %wp3
  %wv3 = xor i64 %wl3, %b
  store volatile i64 %wv3, ptr @sink64
  %wp4 = getelementptr i64, ptr @data64, i64 4
  %wl4 = load volatile i64, ptr %wp4
  %wv4 = xor i64 %wl4, %b
  store volatile i64 %wv4, ptr @sink64
  %wp5 = getelementptr i64, ptr @data64, i64 5
  %wl5 = load volatile i64, ptr %wp5
  %wv5 = xor i64 %wl5, %b
  store volatile i64 %wv5, ptr @sink64
  %wp6 = getelementptr i64, ptr @data64, i64 6
  %wl6 = load volatile i64, ptr %wp6
  %wv6 = xor i64 %wl6, %b
  store volatile i64 %wv6, ptr @sink64
  %wp7 = getelementptr i64, ptr @data64, i64 7
  %wl7 = load volatile i64, ptr %wp7
  %wv7 = xor i64 %wl7, %b
  store volatile i64 %wv7, ptr @sink64
  %wp8 = getelementptr i64, ptr @data64, i64 8
  %wl8 = load volatile i64, ptr %wp8
  %wv8 = xor i64 %wl8, %b
  store volatile i64 %wv8, ptr @sink64
  %wp9 = getelementptr i64, ptr @data64, i64 9
  %wl9 = load volatile i64, ptr %wp9
  %wv9 = xor i64 %wl9, %b
  store volatile i64 %wv9, ptr @sink64
  %wp10 = getelementptr i64, ptr @data64, i64 10
  %wl10 = load volatile i64, ptr %wp10
  %wv10 = xor i64 %wl10, %b
  store volatile i64 %wv10, ptr @sink64
  %wp11 = getelementptr i64, ptr @data64, i64 11
  %wl11 = load volatile i64, ptr %wp11
  %wv11 = xor i64 %wl11, %b
  store volatile i64 %wv11, ptr @sink64
  %wp12 = getelementptr i64, ptr @data64, i64 12
  %wl12 = load volatile i64, ptr %wp12
  %wv12 = xor i64 %wl12, %b
  store volatile i64 %wv12, ptr @sink64
  %wp13 = getelementptr i64, ptr @data64, i64 13
  %wl13 = load volatile i64, ptr %wp13
  %wv13 = xor i64 %wl13, %b
  store volatile i64 %wv13, ptr @sink64
  %wp14 = getelementptr i64, ptr @data64, i64 14
  %wl14 = load volatile i64, ptr %wp14
  %wv14 = xor i64 %wl14, %b
  store volatile i64 %wv14, ptr @sink64
  %wp15 = getelementptr i64, ptr @data64, i64 15
  %wl15 = load volatile i64, ptr %wp15
  %wv15 = xor i64 %wl15, %b
  store volatile i64 %wv15, ptr @sink64
  %wp16 = getelementptr i64, ptr @data64, i64 16
  %wl16 = load volatile i64, ptr %wp16
  %wv16 = xor i64 %wl16, %b
  store volatile i64 %wv16, ptr @sink64
  %wp17 = getelementptr i64, ptr @data64, i64 17
  %wl17 = load volatile i64, ptr %wp17
  %wv17 = xor i64 %wl17, %b
  store volatile i64 %wv17, ptr @sink64
  %wp18 = getelementptr i64, ptr @data64, i64 18
  %wl18 = load volatile i64, ptr %wp18
  %wv18 = xor i64 %wl18, %b
  store volatile i64 %wv18, ptr @sink64
  %wp19 = getelementptr i64, ptr @data64, i64 19
  %wl19 = load volatile i64, ptr %wp19
  %wv19 = xor i64 %wl19, %b
  store volatile i64 %wv19, ptr @sink64
  %wp20 = getelementptr i64, ptr @data64, i64 20
  %wl20 = load volatile i64, ptr %wp20
  %wv20 = xor i64 %wl20, %b
  store volatile i64 %wv20, ptr @sink64
  %wp21 = getelementptr i64, ptr @data64, i64 21
  %wl21 = load volatile i64, ptr %wp21
  %wv21 = xor i64 %wl21, %b
  store volatile i64 %wv21, ptr @sink64
  %wp22 = getelementptr i64, ptr @data64, i64 22
  %wl22 = load volatile i64, ptr %wp22
  %wv22 = xor i64 %wl22, %b
  store volatile i64 %wv22, ptr @sink64
  %wp23 = getelementptr i64, ptr @data64, i64 23
  %wl23 = load volatile i64, ptr %wp23
  %wv23 = xor i64 %wl23, %b
  store volatile i64 %wv23, ptr @sink64
  call void @clobber()
  %after2 = load volatile i64, ptr @after
  %wd0 = shl i64 %after2, 1
  %ws0 = add i64 %wd0, %wv0
  %wd1 = shl i64 %ws0, 1
  %ws1 = add i64 %wd1, %wv1
  %wd2 = shl i64 %ws1, 1
  %ws2 = add i64 %wd2, %wv2
  %wd3 = shl i64 %ws2, 1
  %ws3 = add i64 %wd3, %wv3
  %wd4 = shl i64 %ws3, 1
  %ws4 = add i64 %wd4, %wv4
  %wd5 = shl i64 %ws4, 1
  %ws5 = add i64 %wd5, %wv5
  %wd6 = shl i64 %ws5, 1
  %ws6 = add i64 %wd6, %wv6
  %wd7 = shl i64 %ws6, 1
  %ws7 = add i64 %wd7, %wv7
  %wd8 = shl i64 %ws7, 1
  %ws8 = add i64 %wd8, %wv8
  %wd9 = shl i64 %ws8, 1
  %ws9 = add i64 %wd9, %wv9
  %wd10 = shl i64 %ws9, 1
  %ws10 = add i64 %wd10, %wv10
  %wd11 = shl i64 %ws10, 1
  %ws11 = add i64 %wd11, %wv11
  %wd12 = shl i64 %ws11, 1
  %ws12 = add i64 %wd12, %wv12
  %wd13 = shl i64 %ws12, 1
  %ws13 = add i64 %wd13, %wv13
  %wd14 = shl i64 %ws13, 1
  %ws14 = add i64 %wd14, %wv14
  %wd15 = shl i64 %ws14, 1
  %ws15 = add i64 %wd15, %wv15
  %wd16 = shl i64 %ws15, 1
  %ws16 = add i64 %wd16, %wv16
  %wd17 = shl i64 %ws16, 1
  %ws17 = add i64 %wd17, %wv17
  %wd18 = shl i64 %ws17, 1
  %ws18 = add i64 %wd18, %wv18
  %wd19 = shl i64 %ws18, 1
  %ws19 = add i64 %wd19, %wv19
  %wd20 = shl i64 %ws19, 1
  %ws20 = add i64 %wd20, %wv20
  %wd21 = shl i64 %ws20, 1
  %ws21 = add i64 %wd21, %wv21
  %wd22 = shl i64 %ws21, 1
  %ws22 = add i64 %wd22, %wv22
  %wd23 = shl i64 %ws22, 1
  %ws23 = add i64 %wd23, %wv23
  %r = xor i64 %ns23, %ws23
  ret i64 %r
}

define i64 @sign_phi(i1 %c, i8 %x, i8 %y, i32 %k) {
entry:
  br i1 %c, label %left, label %right
left:
  %wl = sext i8 %x to i64
  %tl = trunc i64 %wl to i32
  br label %join
right:
  %wr = sext i8 %y to i64
  %tr = trunc i64 %wr to i32
  br label %join
join:
  %p = phi i32 [ %tl, %left ], [ %tr, %right ]
  %p0 = getelementptr i32, ptr @data32, i64 0
  %l0 = load volatile i32, ptr %p0
  %m0 = mul i32 %l0, %k
  %c0 = add i32 %k, 0
  %v0 = xor i32 %m0, %c0
  store volatile i32 %v0, ptr @sink32
  %p1 = getelementptr i32, ptr @data32, i64 1
  %l1 = load volatile i32, ptr %p1
  %m1 = mul i32 %l1, %k
  %c1 = add i32 %k, 16843009
  %v1 = xor i32 %m1, %c1
  store volatile i32 %v1, ptr @sink32
  %p2 = getelementptr i32, ptr @data32, i64 2
  %l2 = load volatile i32, ptr %p2
  %m2 = mul i32 %l2, %k
  %c2 = add i32 %k, 33686018
  %v2 = xor i32 %m2, %c2
  store volatile i32 %v2, ptr @sink32
  %p3 = getelementptr i32, ptr @data32, i64 3
  %l3 = load volatile i32, ptr %p3
  %m3 = mul i32 %l3, %k
  %c3 = add i32 %k, 50529027
  %v3 = xor i32 %m3, %c3
  store volatile i32 %v3, ptr @sink32
  %p4 = getelementptr i32, ptr @data32, i64 4
  %l4 = load volatile i32, ptr %p4
  %m4 = mul i32 %l4, %k
  %c4 = add i32 %k, 67372036
  %v4 = xor i32 %m4, %c4
  store volatile i32 %v4, ptr @sink32
  %p5 = getelementptr i32, ptr @data32, i64 5
  %l5 = load volatile i32, ptr %p5
  %m5 = mul i32 %l5, %k
  %c5 = add i32 %k, 84215045
  %v5 = xor i32 %m5, %c5
  store volatile i32 %v5, ptr @sink32
  %p6 = getelementptr i32, ptr @data32, i64 6
  %l6 = load volatile i32, ptr %p6
  %m6 = mul i32 %l6, %k
  %c6 = add i32 %k, 101058054
  %v6 = xor i32 %m6, %c6
  store volatile i32 %v6, ptr @sink32
  %p7 = getelementptr i32, ptr @data32, i64 7
  %l7 = load volatile i32, ptr %p7
  %m7 = mul i32 %l7, %k
  %c7 = add i32 %k, 117901063
  %v7 = xor i32 %m7, %c7
  store volatile i32 %v7, ptr @sink32
  %p8 = getelementptr i32, ptr @data32, i64 8
  %l8 = load volatile i32, ptr %p8
  %m8 = mul i32 %l8, %k
  %c8 = add i32 %k, 134744072
  %v8 = xor i32 %m8, %c8
  store volatile i32 %v8, ptr @sink32
  %p9 = getelementptr i32, ptr @data32, i64 9
  %l9 = load volatile i32, ptr %p9
  %m9 = mul i32 %l9, %k
  %c9 = add i32 %k, 151587081
  %v9 = xor i32 %m9, %c9
  store volatile i32 %v9, ptr @sink32
  %p10 = getelementptr i32, ptr @data32, i64 10
  %l10 = load volatile i32, ptr %p10
  %m10 = mul i32 %l10, %k
  %c10 = add i32 %k, 168430090
  %v10 = xor i32 %m10, %c10
  store volatile i32 %v10, ptr @sink32
  %p11 = getelementptr i32, ptr @data32, i64 11
  %l11 = load volatile i32, ptr %p11
  %m11 = mul i32 %l11, %k
  %c11 = add i32 %k, 185273099
  %v11 = xor i32 %m11, %c11
  store volatile i32 %v11, ptr @sink32
  %p12 = getelementptr i32, ptr @data32, i64 12
  %l12 = load volatile i32, ptr %p12
  %m12 = mul i32 %l12, %k
  %c12 = add i32 %k, 202116108
  %v12 = xor i32 %m12, %c12
  store volatile i32 %v12, ptr @sink32
  %p13 = getelementptr i32, ptr @data32, i64 13
  %l13 = load volatile i32, ptr %p13
  %m13 = mul i32 %l13, %k
  %c13 = add i32 %k, 218959117
  %v13 = xor i32 %m13, %c13
  store volatile i32 %v13, ptr @sink32
  %p14 = getelementptr i32, ptr @data32, i64 14
  %l14 = load volatile i32, ptr %p14
  %m14 = mul i32 %l14, %k
  %c14 = add i32 %k, 235802126
  %v14 = xor i32 %m14, %c14
  store volatile i32 %v14, ptr @sink32
  %p15 = getelementptr i32, ptr @data32, i64 15
  %l15 = load volatile i32, ptr %p15
  %m15 = mul i32 %l15, %k
  %c15 = add i32 %k, 252645135
  %v15 = xor i32 %m15, %c15
  store volatile i32 %v15, ptr @sink32
  %p16 = getelementptr i32, ptr @data32, i64 16
  %l16 = load volatile i32, ptr %p16
  %m16 = mul i32 %l16, %k
  %c16 = add i32 %k, 269488144
  %v16 = xor i32 %m16, %c16
  store volatile i32 %v16, ptr @sink32
  %p17 = getelementptr i32, ptr @data32, i64 17
  %l17 = load volatile i32, ptr %p17
  %m17 = mul i32 %l17, %k
  %c17 = add i32 %k, 286331153
  %v17 = xor i32 %m17, %c17
  store volatile i32 %v17, ptr @sink32
  %p18 = getelementptr i32, ptr @data32, i64 18
  %l18 = load volatile i32, ptr %p18
  %m18 = mul i32 %l18, %k
  %c18 = add i32 %k, 303174162
  %v18 = xor i32 %m18, %c18
  store volatile i32 %v18, ptr @sink32
  %p19 = getelementptr i32, ptr @data32, i64 19
  %l19 = load volatile i32, ptr %p19
  %m19 = mul i32 %l19, %k
  %c19 = add i32 %k, 320017171
  %v19 = xor i32 %m19, %c19
  store volatile i32 %v19, ptr @sink32
  %p20 = getelementptr i32, ptr @data32, i64 20
  %l20 = load volatile i32, ptr %p20
  %m20 = mul i32 %l20, %k
  %c20 = add i32 %k, 336860180
  %v20 = xor i32 %m20, %c20
  store volatile i32 %v20, ptr @sink32
  %p21 = getelementptr i32, ptr @data32, i64 21
  %l21 = load volatile i32, ptr %p21
  %m21 = mul i32 %l21, %k
  %c21 = add i32 %k, 353703189
  %v21 = xor i32 %m21, %c21
  store volatile i32 %v21, ptr @sink32
  %p22 = getelementptr i32, ptr @data32, i64 22
  %l22 = load volatile i32, ptr %p22
  %m22 = mul i32 %l22, %k
  %c22 = add i32 %k, 370546198
  %v22 = xor i32 %m22, %c22
  store volatile i32 %v22, ptr @sink32
  %p23 = getelementptr i32, ptr @data32, i64 23
  %l23 = load volatile i32, ptr %p23
  %m23 = mul i32 %l23, %k
  %c23 = add i32 %k, 387389207
  %v23 = xor i32 %m23, %c23
  store volatile i32 %v23, ptr @sink32
  call void @clobber()
  %after = load volatile i64, ptr @after
  %z0 = zext i32 %v0 to i64
  %d0 = shl i64 %after, 1
  %s0 = add i64 %d0, %z0
  %z1 = zext i32 %v1 to i64
  %d1 = shl i64 %s0, 1
  %s1 = add i64 %d1, %z1
  %z2 = zext i32 %v2 to i64
  %d2 = shl i64 %s1, 1
  %s2 = add i64 %d2, %z2
  %z3 = zext i32 %v3 to i64
  %d3 = shl i64 %s2, 1
  %s3 = add i64 %d3, %z3
  %z4 = zext i32 %v4 to i64
  %d4 = shl i64 %s3, 1
  %s4 = add i64 %d4, %z4
  %z5 = zext i32 %v5 to i64
  %d5 = shl i64 %s4, 1
  %s5 = add i64 %d5, %z5
  %z6 = zext i32 %v6 to i64
  %d6 = shl i64 %s5, 1
  %s6 = add i64 %d6, %z6
  %z7 = zext i32 %v7 to i64
  %d7 = shl i64 %s6, 1
  %s7 = add i64 %d7, %z7
  %z8 = zext i32 %v8 to i64
  %d8 = shl i64 %s7, 1
  %s8 = add i64 %d8, %z8
  %z9 = zext i32 %v9 to i64
  %d9 = shl i64 %s8, 1
  %s9 = add i64 %d9, %z9
  %z10 = zext i32 %v10 to i64
  %d10 = shl i64 %s9, 1
  %s10 = add i64 %d10, %z10
  %z11 = zext i32 %v11 to i64
  %d11 = shl i64 %s10, 1
  %s11 = add i64 %d11, %z11
  %z12 = zext i32 %v12 to i64
  %d12 = shl i64 %s11, 1
  %s12 = add i64 %d12, %z12
  %z13 = zext i32 %v13 to i64
  %d13 = shl i64 %s12, 1
  %s13 = add i64 %d13, %z13
  %z14 = zext i32 %v14 to i64
  %d14 = shl i64 %s13, 1
  %s14 = add i64 %d14, %z14
  %z15 = zext i32 %v15 to i64
  %d15 = shl i64 %s14, 1
  %s15 = add i64 %d15, %z15
  %z16 = zext i32 %v16 to i64
  %d16 = shl i64 %s15, 1
  %s16 = add i64 %d16, %z16
  %z17 = zext i32 %v17 to i64
  %d17 = shl i64 %s16, 1
  %s17 = add i64 %d17, %z17
  %z18 = zext i32 %v18 to i64
  %d18 = shl i64 %s17, 1
  %s18 = add i64 %d18, %z18
  %z19 = zext i32 %v19 to i64
  %d19 = shl i64 %s18, 1
  %s19 = add i64 %d19, %z19
  %z20 = zext i32 %v20 to i64
  %d20 = shl i64 %s19, 1
  %s20 = add i64 %d20, %z20
  %z21 = zext i32 %v21 to i64
  %d21 = shl i64 %s20, 1
  %s21 = add i64 %d21, %z21
  %z22 = zext i32 %v22 to i64
  %d22 = shl i64 %s21, 1
  %s22 = add i64 %d22, %z22
  %z23 = zext i32 %v23 to i64
  %d23 = shl i64 %s22, 1
  %s23 = add i64 %d23, %z23
  %ps = sext i32 %p to i64
  %shifted = shl i64 %ps, 20
  %r = add i64 %s23, %shifted
  ret i64 %r
}

define i64 @trunc_phi(i1 %c, i64 %x, i64 %y, i32 %k) {
entry:
  br i1 %c, label %left, label %right
left:
  %tl = trunc i64 %x to i32
  br label %join
right:
  %tr = trunc i64 %y to i32
  br label %join
join:
  %p = phi i32 [ %tl, %left ], [ %tr, %right ]
  %p0 = getelementptr i32, ptr @data32, i64 0
  %l0 = load volatile i32, ptr %p0
  %m0 = mul i32 %l0, %k
  %c0 = add i32 %p, 0
  %v0 = xor i32 %m0, %c0
  store volatile i32 %v0, ptr @sink32
  %p1 = getelementptr i32, ptr @data32, i64 1
  %l1 = load volatile i32, ptr %p1
  %m1 = mul i32 %l1, %k
  %c1 = add i32 %p, 16843009
  %v1 = xor i32 %m1, %c1
  store volatile i32 %v1, ptr @sink32
  %p2 = getelementptr i32, ptr @data32, i64 2
  %l2 = load volatile i32, ptr %p2
  %m2 = mul i32 %l2, %k
  %c2 = add i32 %p, 33686018
  %v2 = xor i32 %m2, %c2
  store volatile i32 %v2, ptr @sink32
  %p3 = getelementptr i32, ptr @data32, i64 3
  %l3 = load volatile i32, ptr %p3
  %m3 = mul i32 %l3, %k
  %c3 = add i32 %p, 50529027
  %v3 = xor i32 %m3, %c3
  store volatile i32 %v3, ptr @sink32
  %p4 = getelementptr i32, ptr @data32, i64 4
  %l4 = load volatile i32, ptr %p4
  %m4 = mul i32 %l4, %k
  %c4 = add i32 %p, 67372036
  %v4 = xor i32 %m4, %c4
  store volatile i32 %v4, ptr @sink32
  %p5 = getelementptr i32, ptr @data32, i64 5
  %l5 = load volatile i32, ptr %p5
  %m5 = mul i32 %l5, %k
  %c5 = add i32 %p, 84215045
  %v5 = xor i32 %m5, %c5
  store volatile i32 %v5, ptr @sink32
  %p6 = getelementptr i32, ptr @data32, i64 6
  %l6 = load volatile i32, ptr %p6
  %m6 = mul i32 %l6, %k
  %c6 = add i32 %p, 101058054
  %v6 = xor i32 %m6, %c6
  store volatile i32 %v6, ptr @sink32
  %p7 = getelementptr i32, ptr @data32, i64 7
  %l7 = load volatile i32, ptr %p7
  %m7 = mul i32 %l7, %k
  %c7 = add i32 %p, 117901063
  %v7 = xor i32 %m7, %c7
  store volatile i32 %v7, ptr @sink32
  %p8 = getelementptr i32, ptr @data32, i64 8
  %l8 = load volatile i32, ptr %p8
  %m8 = mul i32 %l8, %k
  %c8 = add i32 %p, 134744072
  %v8 = xor i32 %m8, %c8
  store volatile i32 %v8, ptr @sink32
  %p9 = getelementptr i32, ptr @data32, i64 9
  %l9 = load volatile i32, ptr %p9
  %m9 = mul i32 %l9, %k
  %c9 = add i32 %p, 151587081
  %v9 = xor i32 %m9, %c9
  store volatile i32 %v9, ptr @sink32
  %p10 = getelementptr i32, ptr @data32, i64 10
  %l10 = load volatile i32, ptr %p10
  %m10 = mul i32 %l10, %k
  %c10 = add i32 %p, 168430090
  %v10 = xor i32 %m10, %c10
  store volatile i32 %v10, ptr @sink32
  %p11 = getelementptr i32, ptr @data32, i64 11
  %l11 = load volatile i32, ptr %p11
  %m11 = mul i32 %l11, %k
  %c11 = add i32 %p, 185273099
  %v11 = xor i32 %m11, %c11
  store volatile i32 %v11, ptr @sink32
  %p12 = getelementptr i32, ptr @data32, i64 12
  %l12 = load volatile i32, ptr %p12
  %m12 = mul i32 %l12, %k
  %c12 = add i32 %p, 202116108
  %v12 = xor i32 %m12, %c12
  store volatile i32 %v12, ptr @sink32
  %p13 = getelementptr i32, ptr @data32, i64 13
  %l13 = load volatile i32, ptr %p13
  %m13 = mul i32 %l13, %k
  %c13 = add i32 %p, 218959117
  %v13 = xor i32 %m13, %c13
  store volatile i32 %v13, ptr @sink32
  %p14 = getelementptr i32, ptr @data32, i64 14
  %l14 = load volatile i32, ptr %p14
  %m14 = mul i32 %l14, %k
  %c14 = add i32 %p, 235802126
  %v14 = xor i32 %m14, %c14
  store volatile i32 %v14, ptr @sink32
  %p15 = getelementptr i32, ptr @data32, i64 15
  %l15 = load volatile i32, ptr %p15
  %m15 = mul i32 %l15, %k
  %c15 = add i32 %p, 252645135
  %v15 = xor i32 %m15, %c15
  store volatile i32 %v15, ptr @sink32
  %p16 = getelementptr i32, ptr @data32, i64 16
  %l16 = load volatile i32, ptr %p16
  %m16 = mul i32 %l16, %k
  %c16 = add i32 %p, 269488144
  %v16 = xor i32 %m16, %c16
  store volatile i32 %v16, ptr @sink32
  %p17 = getelementptr i32, ptr @data32, i64 17
  %l17 = load volatile i32, ptr %p17
  %m17 = mul i32 %l17, %k
  %c17 = add i32 %p, 286331153
  %v17 = xor i32 %m17, %c17
  store volatile i32 %v17, ptr @sink32
  %p18 = getelementptr i32, ptr @data32, i64 18
  %l18 = load volatile i32, ptr %p18
  %m18 = mul i32 %l18, %k
  %c18 = add i32 %p, 303174162
  %v18 = xor i32 %m18, %c18
  store volatile i32 %v18, ptr @sink32
  %p19 = getelementptr i32, ptr @data32, i64 19
  %l19 = load volatile i32, ptr %p19
  %m19 = mul i32 %l19, %k
  %c19 = add i32 %p, 320017171
  %v19 = xor i32 %m19, %c19
  store volatile i32 %v19, ptr @sink32
  %p20 = getelementptr i32, ptr @data32, i64 20
  %l20 = load volatile i32, ptr %p20
  %m20 = mul i32 %l20, %k
  %c20 = add i32 %p, 336860180
  %v20 = xor i32 %m20, %c20
  store volatile i32 %v20, ptr @sink32
  %p21 = getelementptr i32, ptr @data32, i64 21
  %l21 = load volatile i32, ptr %p21
  %m21 = mul i32 %l21, %k
  %c21 = add i32 %p, 353703189
  %v21 = xor i32 %m21, %c21
  store volatile i32 %v21, ptr @sink32
  %p22 = getelementptr i32, ptr @data32, i64 22
  %l22 = load volatile i32, ptr %p22
  %m22 = mul i32 %l22, %k
  %c22 = add i32 %p, 370546198
  %v22 = xor i32 %m22, %c22
  store volatile i32 %v22, ptr @sink32
  %p23 = getelementptr i32, ptr @data32, i64 23
  %l23 = load volatile i32, ptr %p23
  %m23 = mul i32 %l23, %k
  %c23 = add i32 %p, 387389207
  %v23 = xor i32 %m23, %c23
  store volatile i32 %v23, ptr @sink32
  call void @clobber()
  %after = load volatile i64, ptr @after
  %z0 = zext i32 %v0 to i64
  %d0 = shl i64 %after, 1
  %s0 = add i64 %d0, %z0
  %z1 = zext i32 %v1 to i64
  %d1 = shl i64 %s0, 1
  %s1 = add i64 %d1, %z1
  %z2 = zext i32 %v2 to i64
  %d2 = shl i64 %s1, 1
  %s2 = add i64 %d2, %z2
  %z3 = zext i32 %v3 to i64
  %d3 = shl i64 %s2, 1
  %s3 = add i64 %d3, %z3
  %z4 = zext i32 %v4 to i64
  %d4 = shl i64 %s3, 1
  %s4 = add i64 %d4, %z4
  %z5 = zext i32 %v5 to i64
  %d5 = shl i64 %s4, 1
  %s5 = add i64 %d5, %z5
  %z6 = zext i32 %v6 to i64
  %d6 = shl i64 %s5, 1
  %s6 = add i64 %d6, %z6
  %z7 = zext i32 %v7 to i64
  %d7 = shl i64 %s6, 1
  %s7 = add i64 %d7, %z7
  %z8 = zext i32 %v8 to i64
  %d8 = shl i64 %s7, 1
  %s8 = add i64 %d8, %z8
  %z9 = zext i32 %v9 to i64
  %d9 = shl i64 %s8, 1
  %s9 = add i64 %d9, %z9
  %z10 = zext i32 %v10 to i64
  %d10 = shl i64 %s9, 1
  %s10 = add i64 %d10, %z10
  %z11 = zext i32 %v11 to i64
  %d11 = shl i64 %s10, 1
  %s11 = add i64 %d11, %z11
  %z12 = zext i32 %v12 to i64
  %d12 = shl i64 %s11, 1
  %s12 = add i64 %d12, %z12
  %z13 = zext i32 %v13 to i64
  %d13 = shl i64 %s12, 1
  %s13 = add i64 %d13, %z13
  %z14 = zext i32 %v14 to i64
  %d14 = shl i64 %s13, 1
  %s14 = add i64 %d14, %z14
  %z15 = zext i32 %v15 to i64
  %d15 = shl i64 %s14, 1
  %s15 = add i64 %d15, %z15
  %z16 = zext i32 %v16 to i64
  %d16 = shl i64 %s15, 1
  %s16 = add i64 %d16, %z16
  %z17 = zext i32 %v17 to i64
  %d17 = shl i64 %s16, 1
  %s17 = add i64 %d17, %z17
  %z18 = zext i32 %v18 to i64
  %d18 = shl i64 %s17, 1
  %s18 = add i64 %d18, %z18
  %z19 = zext i32 %v19 to i64
  %d19 = shl i64 %s18, 1
  %s19 = add i64 %d19, %z19
  %z20 = zext i32 %v20 to i64
  %d20 = shl i64 %s19, 1
  %s20 = add i64 %d20, %z20
  %z21 = zext i32 %v21 to i64
  %d21 = shl i64 %s20, 1
  %s21 = add i64 %d21, %z21
  %z22 = zext i32 %v22 to i64
  %d22 = shl i64 %s21, 1
  %s22 = add i64 %d22, %z22
  %z23 = zext i32 %v23 to i64
  %d23 = shl i64 %s22, 1
  %s23 = add i64 %d23, %z23
  %pz = zext i32 %p to i64
  %shifted = shl i64 %pz, 3
  %r = xor i64 %s23, %shifted
  ret i64 %r
}

define i64 @loop_accumulators(i32 %n, i32 %seed) {
entry:
  br label %loop
loop:
  %i = phi i32 [ 0, %entry ], [ %i.next, %loop ]
  %acc0 = phi i32 [ 1, %entry ], [ %next0, %loop ]
  %acc1 = phi i32 [ 8, %entry ], [ %next1, %loop ]
  %acc2 = phi i32 [ 15, %entry ], [ %next2, %loop ]
  %acc3 = phi i32 [ 22, %entry ], [ %next3, %loop ]
  %acc4 = phi i32 [ 29, %entry ], [ %next4, %loop ]
  %acc5 = phi i32 [ 36, %entry ], [ %next5, %loop ]
  %acc6 = phi i32 [ 43, %entry ], [ %next6, %loop ]
  %acc7 = phi i32 [ 50, %entry ], [ %next7, %loop ]
  %acc8 = phi i32 [ 57, %entry ], [ %next8, %loop ]
  %acc9 = phi i32 [ 64, %entry ], [ %next9, %loop ]
  %acc10 = phi i32 [ 71, %entry ], [ %next10, %loop ]
  %acc11 = phi i32 [ 78, %entry ], [ %next11, %loop ]
  %acc12 = phi i32 [ 85, %entry ], [ %next12, %loop ]
  %acc13 = phi i32 [ 92, %entry ], [ %next13, %loop ]
  %acc14 = phi i32 [ 99, %entry ], [ %next14, %loop ]
  %acc15 = phi i32 [ 106, %entry ], [ %next15, %loop ]
  %acc16 = phi i32 [ 113, %entry ], [ %next16, %loop ]
  %acc17 = phi i32 [ 120, %entry ], [ %next17, %loop ]
  %acc18 = phi i32 [ 127, %entry ], [ %next18, %loop ]
  %acc19 = phi i32 [ 134, %entry ], [ %next19, %loop ]
  %x0 = xor i32 %i, 0
  %m0 = mul i32 %acc0, 3
  %a0 = add i32 %m0, %x0
  %next0 = add i32 %a0, %seed
  store volatile i32 %next0, ptr @sink32
  %x1 = xor i32 %i, 1
  %m1 = mul i32 %acc1, 3
  %a1 = add i32 %m1, %x1
  %next1 = add i32 %a1, %seed
  store volatile i32 %next1, ptr @sink32
  %x2 = xor i32 %i, 2
  %m2 = mul i32 %acc2, 3
  %a2 = add i32 %m2, %x2
  %next2 = add i32 %a2, %seed
  store volatile i32 %next2, ptr @sink32
  %x3 = xor i32 %i, 3
  %m3 = mul i32 %acc3, 3
  %a3 = add i32 %m3, %x3
  %next3 = add i32 %a3, %seed
  store volatile i32 %next3, ptr @sink32
  %x4 = xor i32 %i, 4
  %m4 = mul i32 %acc4, 3
  %a4 = add i32 %m4, %x4
  %next4 = add i32 %a4, %seed
  store volatile i32 %next4, ptr @sink32
  %x5 = xor i32 %i, 5
  %m5 = mul i32 %acc5, 3
  %a5 = add i32 %m5, %x5
  %next5 = add i32 %a5, %seed
  store volatile i32 %next5, ptr @sink32
  %x6 = xor i32 %i, 6
  %m6 = mul i32 %acc6, 3
  %a6 = add i32 %m6, %x6
  %next6 = add i32 %a6, %seed
  store volatile i32 %next6, ptr @sink32
  %x7 = xor i32 %i, 7
  %m7 = mul i32 %acc7, 3
  %a7 = add i32 %m7, %x7
  %next7 = add i32 %a7, %seed
  store volatile i32 %next7, ptr @sink32
  %x8 = xor i32 %i, 8
  %m8 = mul i32 %acc8, 3
  %a8 = add i32 %m8, %x8
  %next8 = add i32 %a8, %seed
  store volatile i32 %next8, ptr @sink32
  %x9 = xor i32 %i, 9
  %m9 = mul i32 %acc9, 3
  %a9 = add i32 %m9, %x9
  %next9 = add i32 %a9, %seed
  store volatile i32 %next9, ptr @sink32
  %x10 = xor i32 %i, 10
  %m10 = mul i32 %acc10, 3
  %a10 = add i32 %m10, %x10
  %next10 = add i32 %a10, %seed
  store volatile i32 %next10, ptr @sink32
  %x11 = xor i32 %i, 11
  %m11 = mul i32 %acc11, 3
  %a11 = add i32 %m11, %x11
  %next11 = add i32 %a11, %seed
  store volatile i32 %next11, ptr @sink32
  %x12 = xor i32 %i, 12
  %m12 = mul i32 %acc12, 3
  %a12 = add i32 %m12, %x12
  %next12 = add i32 %a12, %seed
  store volatile i32 %next12, ptr @sink32
  %x13 = xor i32 %i, 13
  %m13 = mul i32 %acc13, 3
  %a13 = add i32 %m13, %x13
  %next13 = add i32 %a13, %seed
  store volatile i32 %next13, ptr @sink32
  %x14 = xor i32 %i, 14
  %m14 = mul i32 %acc14, 3
  %a14 = add i32 %m14, %x14
  %next14 = add i32 %a14, %seed
  store volatile i32 %next14, ptr @sink32
  %x15 = xor i32 %i, 15
  %m15 = mul i32 %acc15, 3
  %a15 = add i32 %m15, %x15
  %next15 = add i32 %a15, %seed
  store volatile i32 %next15, ptr @sink32
  %x16 = xor i32 %i, 16
  %m16 = mul i32 %acc16, 3
  %a16 = add i32 %m16, %x16
  %next16 = add i32 %a16, %seed
  store volatile i32 %next16, ptr @sink32
  %x17 = xor i32 %i, 17
  %m17 = mul i32 %acc17, 3
  %a17 = add i32 %m17, %x17
  %next17 = add i32 %a17, %seed
  store volatile i32 %next17, ptr @sink32
  %x18 = xor i32 %i, 18
  %m18 = mul i32 %acc18, 3
  %a18 = add i32 %m18, %x18
  %next18 = add i32 %a18, %seed
  store volatile i32 %next18, ptr @sink32
  %x19 = xor i32 %i, 19
  %m19 = mul i32 %acc19, 3
  %a19 = add i32 %m19, %x19
  %next19 = add i32 %a19, %seed
  store volatile i32 %next19, ptr @sink32
  call void @clobber()
  %after = load volatile i64, ptr @after
  %i.next = add i32 %i, 1
  %done = icmp eq i32 %i.next, %n
  br i1 %done, label %exit, label %loop
exit:
  %z0 = zext i32 %next0 to i64
  %d0 = shl i64 0, 1
  %s0 = add i64 %d0, %z0
  %z1 = zext i32 %next1 to i64
  %d1 = shl i64 %s0, 1
  %s1 = add i64 %d1, %z1
  %z2 = zext i32 %next2 to i64
  %d2 = shl i64 %s1, 1
  %s2 = add i64 %d2, %z2
  %z3 = zext i32 %next3 to i64
  %d3 = shl i64 %s2, 1
  %s3 = add i64 %d3, %z3
  %z4 = zext i32 %next4 to i64
  %d4 = shl i64 %s3, 1
  %s4 = add i64 %d4, %z4
  %z5 = zext i32 %next5 to i64
  %d5 = shl i64 %s4, 1
  %s5 = add i64 %d5, %z5
  %z6 = zext i32 %next6 to i64
  %d6 = shl i64 %s5, 1
  %s6 = add i64 %d6, %z6
  %z7 = zext i32 %next7 to i64
  %d7 = shl i64 %s6, 1
  %s7 = add i64 %d7, %z7
  %z8 = zext i32 %next8 to i64
  %d8 = shl i64 %s7, 1
  %s8 = add i64 %d8, %z8
  %z9 = zext i32 %next9 to i64
  %d9 = shl i64 %s8, 1
  %s9 = add i64 %d9, %z9
  %z10 = zext i32 %next10 to i64
  %d10 = shl i64 %s9, 1
  %s10 = add i64 %d10, %z10
  %z11 = zext i32 %next11 to i64
  %d11 = shl i64 %s10, 1
  %s11 = add i64 %d11, %z11
  %z12 = zext i32 %next12 to i64
  %d12 = shl i64 %s11, 1
  %s12 = add i64 %d12, %z12
  %z13 = zext i32 %next13 to i64
  %d13 = shl i64 %s12, 1
  %s13 = add i64 %d13, %z13
  %z14 = zext i32 %next14 to i64
  %d14 = shl i64 %s13, 1
  %s14 = add i64 %d14, %z14
  %z15 = zext i32 %next15 to i64
  %d15 = shl i64 %s14, 1
  %s15 = add i64 %d15, %z15
  %z16 = zext i32 %next16 to i64
  %d16 = shl i64 %s15, 1
  %s16 = add i64 %d16, %z16
  %z17 = zext i32 %next17 to i64
  %d17 = shl i64 %s16, 1
  %s17 = add i64 %d17, %z17
  %z18 = zext i32 %next18 to i64
  %d18 = shl i64 %s17, 1
  %s18 = add i64 %d18, %z18
  %z19 = zext i32 %next19 to i64
  %d19 = shl i64 %s18, 1
  %s19 = add i64 %d19, %z19
  ret i64 %s19
}

define i64 @high_bytes(i32 %a, i32 %b) {
  %p0 = getelementptr i32, ptr @data32, i64 0
  %l0 = load volatile i32, ptr %p0
  %w0 = add i32 %l0, %a
  %h0 = lshr i32 %w0, 8
  %v0 = trunc i32 %h0 to i8
  store volatile i8 %v0, ptr @sink8
  %p1 = getelementptr i32, ptr @data32, i64 1
  %l1 = load volatile i32, ptr %p1
  %w1 = add i32 %l1, %a
  %h1 = lshr i32 %w1, 8
  %v1 = trunc i32 %h1 to i8
  store volatile i8 %v1, ptr @sink8
  %p2 = getelementptr i32, ptr @data32, i64 2
  %l2 = load volatile i32, ptr %p2
  %w2 = add i32 %l2, %a
  %h2 = lshr i32 %w2, 8
  %v2 = trunc i32 %h2 to i8
  store volatile i8 %v2, ptr @sink8
  %p3 = getelementptr i32, ptr @data32, i64 3
  %l3 = load volatile i32, ptr %p3
  %w3 = add i32 %l3, %a
  %h3 = lshr i32 %w3, 8
  %v3 = trunc i32 %h3 to i8
  store volatile i8 %v3, ptr @sink8
  %p4 = getelementptr i32, ptr @data32, i64 4
  %l4 = load volatile i32, ptr %p4
  %w4 = add i32 %l4, %a
  %h4 = lshr i32 %w4, 8
  %v4 = trunc i32 %h4 to i8
  store volatile i8 %v4, ptr @sink8
  %p5 = getelementptr i32, ptr @data32, i64 5
  %l5 = load volatile i32, ptr %p5
  %w5 = add i32 %l5, %a
  %h5 = lshr i32 %w5, 8
  %v5 = trunc i32 %h5 to i8
  store volatile i8 %v5, ptr @sink8
  %p6 = getelementptr i32, ptr @data32, i64 6
  %l6 = load volatile i32, ptr %p6
  %w6 = add i32 %l6, %a
  %h6 = lshr i32 %w6, 8
  %v6 = trunc i32 %h6 to i8
  store volatile i8 %v6, ptr @sink8
  %p7 = getelementptr i32, ptr @data32, i64 7
  %l7 = load volatile i32, ptr %p7
  %w7 = add i32 %l7, %a
  %h7 = lshr i32 %w7, 8
  %v7 = trunc i32 %h7 to i8
  store volatile i8 %v7, ptr @sink8
  %p8 = getelementptr i32, ptr @data32, i64 8
  %l8 = load volatile i32, ptr %p8
  %w8 = add i32 %l8, %a
  %h8 = lshr i32 %w8, 8
  %v8 = trunc i32 %h8 to i8
  store volatile i8 %v8, ptr @sink8
  %p9 = getelementptr i32, ptr @data32, i64 9
  %l9 = load volatile i32, ptr %p9
  %w9 = add i32 %l9, %a
  %h9 = lshr i32 %w9, 8
  %v9 = trunc i32 %h9 to i8
  store volatile i8 %v9, ptr @sink8
  %p10 = getelementptr i32, ptr @data32, i64 10
  %l10 = load volatile i32, ptr %p10
  %w10 = add i32 %l10, %a
  %h10 = lshr i32 %w10, 8
  %v10 = trunc i32 %h10 to i8
  store volatile i8 %v10, ptr @sink8
  %p11 = getelementptr i32, ptr @data32, i64 11
  %l11 = load volatile i32, ptr %p11
  %w11 = add i32 %l11, %a
  %h11 = lshr i32 %w11, 8
  %v11 = trunc i32 %h11 to i8
  store volatile i8 %v11, ptr @sink8
  %p12 = getelementptr i32, ptr @data32, i64 12
  %l12 = load volatile i32, ptr %p12
  %w12 = add i32 %l12, %a
  %h12 = lshr i32 %w12, 8
  %v12 = trunc i32 %h12 to i8
  store volatile i8 %v12, ptr @sink8
  %p13 = getelementptr i32, ptr @data32, i64 13
  %l13 = load volatile i32, ptr %p13
  %w13 = add i32 %l13, %a
  %h13 = lshr i32 %w13, 8
  %v13 = trunc i32 %h13 to i8
  store volatile i8 %v13, ptr @sink8
  %p14 = getelementptr i32, ptr @data32, i64 14
  %l14 = load volatile i32, ptr %p14
  %w14 = add i32 %l14, %a
  %h14 = lshr i32 %w14, 8
  %v14 = trunc i32 %h14 to i8
  store volatile i8 %v14, ptr @sink8
  %p15 = getelementptr i32, ptr @data32, i64 15
  %l15 = load volatile i32, ptr %p15
  %w15 = add i32 %l15, %a
  %h15 = lshr i32 %w15, 8
  %v15 = trunc i32 %h15 to i8
  store volatile i8 %v15, ptr @sink8
  %p16 = getelementptr i32, ptr @data32, i64 16
  %l16 = load volatile i32, ptr %p16
  %w16 = add i32 %l16, %a
  %h16 = lshr i32 %w16, 8
  %v16 = trunc i32 %h16 to i8
  store volatile i8 %v16, ptr @sink8
  %p17 = getelementptr i32, ptr @data32, i64 17
  %l17 = load volatile i32, ptr %p17
  %w17 = add i32 %l17, %a
  %h17 = lshr i32 %w17, 8
  %v17 = trunc i32 %h17 to i8
  store volatile i8 %v17, ptr @sink8
  %p18 = getelementptr i32, ptr @data32, i64 18
  %l18 = load volatile i32, ptr %p18
  %w18 = add i32 %l18, %a
  %h18 = lshr i32 %w18, 8
  %v18 = trunc i32 %h18 to i8
  store volatile i8 %v18, ptr @sink8
  %p19 = getelementptr i32, ptr @data32, i64 19
  %l19 = load volatile i32, ptr %p19
  %w19 = add i32 %l19, %a
  %h19 = lshr i32 %w19, 8
  %v19 = trunc i32 %h19 to i8
  store volatile i8 %v19, ptr @sink8
  %p20 = getelementptr i32, ptr @data32, i64 20
  %l20 = load volatile i32, ptr %p20
  %w20 = add i32 %l20, %a
  %h20 = lshr i32 %w20, 8
  %v20 = trunc i32 %h20 to i8
  store volatile i8 %v20, ptr @sink8
  %p21 = getelementptr i32, ptr @data32, i64 21
  %l21 = load volatile i32, ptr %p21
  %w21 = add i32 %l21, %a
  %h21 = lshr i32 %w21, 8
  %v21 = trunc i32 %h21 to i8
  store volatile i8 %v21, ptr @sink8
  %p22 = getelementptr i32, ptr @data32, i64 22
  %l22 = load volatile i32, ptr %p22
  %w22 = add i32 %l22, %a
  %h22 = lshr i32 %w22, 8
  %v22 = trunc i32 %h22 to i8
  store volatile i8 %v22, ptr @sink8
  %p23 = getelementptr i32, ptr @data32, i64 23
  %l23 = load volatile i32, ptr %p23
  %w23 = add i32 %l23, %a
  %h23 = lshr i32 %w23, 8
  %v23 = trunc i32 %h23 to i8
  store volatile i8 %v23, ptr @sink8
  call void @clobber()
  %after = load volatile i64, ptr @after
  %z0 = zext i8 %v0 to i64
  %d0 = shl i64 %after, 1
  %s0 = add i64 %d0, %z0
  %z1 = zext i8 %v1 to i64
  %d1 = shl i64 %s0, 1
  %s1 = add i64 %d1, %z1
  %z2 = zext i8 %v2 to i64
  %d2 = shl i64 %s1, 1
  %s2 = add i64 %d2, %z2
  %z3 = zext i8 %v3 to i64
  %d3 = shl i64 %s2, 1
  %s3 = add i64 %d3, %z3
  %z4 = zext i8 %v4 to i64
  %d4 = shl i64 %s3, 1
  %s4 = add i64 %d4, %z4
  %z5 = zext i8 %v5 to i64
  %d5 = shl i64 %s4, 1
  %s5 = add i64 %d5, %z5
  %z6 = zext i8 %v6 to i64
  %d6 = shl i64 %s5, 1
  %s6 = add i64 %d6, %z6
  %z7 = zext i8 %v7 to i64
  %d7 = shl i64 %s6, 1
  %s7 = add i64 %d7, %z7
  %z8 = zext i8 %v8 to i64
  %d8 = shl i64 %s7, 1
  %s8 = add i64 %d8, %z8
  %z9 = zext i8 %v9 to i64
  %d9 = shl i64 %s8, 1
  %s9 = add i64 %d9, %z9
  %z10 = zext i8 %v10 to i64
  %d10 = shl i64 %s9, 1
  %s10 = add i64 %d10, %z10
  %z11 = zext i8 %v11 to i64
  %d11 = shl i64 %s10, 1
  %s11 = add i64 %d11, %z11
  %z12 = zext i8 %v12 to i64
  %d12 = shl i64 %s11, 1
  %s12 = add i64 %d12, %z12
  %z13 = zext i8 %v13 to i64
  %d13 = shl i64 %s12, 1
  %s13 = add i64 %d13, %z13
  %z14 = zext i8 %v14 to i64
  %d14 = shl i64 %s13, 1
  %s14 = add i64 %d14, %z14
  %z15 = zext i8 %v15 to i64
  %d15 = shl i64 %s14, 1
  %s15 = add i64 %d15, %z15
  %z16 = zext i8 %v16 to i64
  %d16 = shl i64 %s15, 1
  %s16 = add i64 %d16, %z16
  %z17 = zext i8 %v17 to i64
  %d17 = shl i64 %s16, 1
  %s17 = add i64 %d17, %z17
  %z18 = zext i8 %v18 to i64
  %d18 = shl i64 %s17, 1
  %s18 = add i64 %d18, %z18
  %z19 = zext i8 %v19 to i64
  %d19 = shl i64 %s18, 1
  %s19 = add i64 %d19, %z19
  %z20 = zext i8 %v20 to i64
  %d20 = shl i64 %s19, 1
  %s20 = add i64 %d20, %z20
  %z21 = zext i8 %v21 to i64
  %d21 = shl i64 %s20, 1
  %s21 = add i64 %d21, %z21
  %z22 = zext i8 %v22 to i64
  %d22 = shl i64 %s21, 1
  %s22 = add i64 %d22, %z22
  %z23 = zext i8 %v23 to i64
  %d23 = shl i64 %s22, 1
  %s23 = add i64 %d23, %z23
  %b64 = zext i32 %b to i64
  %r = add i64 %s23, %b64
  ret i64 %r
}
