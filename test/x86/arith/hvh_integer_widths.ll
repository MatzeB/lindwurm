target triple = "x86_64-unknown-linux-gnu"

declare { i8, i1 } @llvm.umul.with.overflow.i8(i8, i8)

define i8 @mul8(i8 %a, i8 %b, ptr %overflow) {
  %pair = call { i8, i1 } @llvm.umul.with.overflow.i8(i8 %a, i8 %b)
  %low = extractvalue { i8, i1 } %pair, 0
  %flag = extractvalue { i8, i1 } %pair, 1
  store i1 %flag, ptr %overflow, align 1
  ret i8 %low
}

declare { i16, i1 } @llvm.umul.with.overflow.i16(i16, i16)

define i16 @mul16(i16 %a, i16 %b, ptr %overflow) {
  %pair = call { i16, i1 } @llvm.umul.with.overflow.i16(i16 %a, i16 %b)
  %low = extractvalue { i16, i1 } %pair, 0
  %flag = extractvalue { i16, i1 } %pair, 1
  store i1 %flag, ptr %overflow, align 1
  ret i16 %low
}

declare { i128, i1 } @llvm.umul.with.overflow.i128(i128, i128)

define i128 @mul128(i128 %a, i128 %b, ptr %overflow) {
  %pair = call { i128, i1 } @llvm.umul.with.overflow.i128(i128 %a, i128 %b)
  %low = extractvalue { i128, i1 } %pair, 0
  %flag = extractvalue { i128, i1 } %pair, 1
  store i1 %flag, ptr %overflow, align 1
  ret i128 %low
}

declare i128 @llvm.fshl.i128(i128, i128, i128)

define i128 @funnel128(i128 %a, i128 %b, i128 %c) {
  %r = call i128 @llvm.fshl.i128(i128 %a, i128 %b, i128 %c)
  ret i128 %r
}

declare i24 @llvm.fshr.i24(i24, i24, i24)

define i24 @funnel24(i24 %a, i24 %b, i24 %c) {
  %r = call i24 @llvm.fshr.i24(i24 %a, i24 %b, i24 %c)
  ret i24 %r
}

@message = private constant [27 x i8] c"incorrect intrinsic result\00"
declare i32 @puts(ptr)

define internal i32 @check(i1 %bad) {
  br i1 %bad, label %fail, label %pass
fail:
  call i32 @puts(ptr @message)
  ret i32 1
pass:
  ret i32 0
}

define i32 @main() {
  %flag = alloca i1, align 1
  %product0 = call i8 @mul8(i8 15, i8 17, ptr %flag)
  %overflow0 = load i1, ptr %flag, align 1
  %bad_product0 = icmp ne i8 %product0, 255
  %bad_overflow0 = icmp ne i1 %overflow0, false
  %bad_mul0 = or i1 %bad_product0, %bad_overflow0
  %m0 = call i32 @check(i1 %bad_mul0)
  %product1 = call i8 @mul8(i8 16, i8 16, ptr %flag)
  %overflow1 = load i1, ptr %flag, align 1
  %bad_product1 = icmp ne i8 %product1, 0
  %bad_overflow1 = icmp ne i1 %overflow1, true
  %bad_mul1 = or i1 %bad_product1, %bad_overflow1
  %m1 = call i32 @check(i1 %bad_mul1)
  %product2 = call i16 @mul16(i16 255, i16 257, ptr %flag)
  %overflow2 = load i1, ptr %flag, align 1
  %bad_product2 = icmp ne i16 %product2, 65535
  %bad_overflow2 = icmp ne i1 %overflow2, false
  %bad_mul2 = or i1 %bad_product2, %bad_overflow2
  %m2 = call i32 @check(i1 %bad_mul2)
  %product3 = call i16 @mul16(i16 256, i16 256, ptr %flag)
  %overflow3 = load i1, ptr %flag, align 1
  %bad_product3 = icmp ne i16 %product3, 0
  %bad_overflow3 = icmp ne i1 %overflow3, true
  %bad_mul3 = or i1 %bad_product3, %bad_overflow3
  %m3 = call i32 @check(i1 %bad_mul3)
  %product4 = call i128 @mul128(i128 18446744073709551615, i128 18446744073709551615, ptr %flag)
  %overflow4 = load i1, ptr %flag, align 1
  %bad_product4 = icmp ne i128 %product4, 340282366920938463426481119284349108225
  %bad_overflow4 = icmp ne i1 %overflow4, false
  %bad_mul4 = or i1 %bad_product4, %bad_overflow4
  %m4 = call i32 @check(i1 %bad_mul4)
  %product5 = call i128 @mul128(i128 0, i128 18446744073709551625, ptr %flag)
  %overflow5 = load i1, ptr %flag, align 1
  %bad_product5 = icmp ne i128 %product5, 0
  %bad_overflow5 = icmp ne i1 %overflow5, false
  %bad_mul5 = or i1 %bad_product5, %bad_overflow5
  %m5 = call i32 @check(i1 %bad_mul5)
  %product6 = call i128 @mul128(i128 18446744073709551616, i128 18446744073709551616, ptr %flag)
  %overflow6 = load i1, ptr %flag, align 1
  %bad_product6 = icmp ne i128 %product6, 0
  %bad_overflow6 = icmp ne i1 %overflow6, true
  %bad_mul6 = or i1 %bad_product6, %bad_overflow6
  %m6 = call i32 @check(i1 %bad_mul6)
  %product7 = call i128 @mul128(i128 340282366920938463444927863358058659840, i128 2, ptr %flag)
  %overflow7 = load i1, ptr %flag, align 1
  %bad_product7 = icmp ne i128 %product7, 340282366920938463426481119284349108224
  %bad_overflow7 = icmp ne i1 %overflow7, true
  %bad_mul7 = or i1 %bad_product7, %bad_overflow7
  %m7 = call i32 @check(i1 %bad_mul7)
  %product8 = call i128 @mul128(i128 340282366920938463444927863358058659841, i128 18446744073709551618, ptr %flag)
  %overflow8 = load i1, ptr %flag, align 1
  %bad_product8 = icmp ne i128 %product8, 340282366920938463444927863358058659842
  %bad_overflow8 = icmp ne i1 %overflow8, true
  %bad_mul8 = or i1 %bad_product8, %bad_overflow8
  %m8 = call i32 @check(i1 %bad_mul8)
  %product9 = call i128 @mul128(i128 18446744073709551615, i128 18446744073709551618, ptr %flag)
  %overflow9 = load i1, ptr %flag, align 1
  %bad_product9 = icmp ne i128 %product9, 18446744073709551614
  %bad_overflow9 = icmp ne i1 %overflow9, true
  %bad_mul9 = or i1 %bad_product9, %bad_overflow9
  %m9 = call i32 @check(i1 %bad_mul9)
  %product10 = call i128 @mul128(i128 18446744073709551618, i128 18446744073709551615, ptr %flag)
  %overflow10 = load i1, ptr %flag, align 1
  %bad_product10 = icmp ne i128 %product10, 18446744073709551614
  %bad_overflow10 = icmp ne i1 %overflow10, true
  %bad_mul10 = or i1 %bad_product10, %bad_overflow10
  %m10 = call i32 @check(i1 %bad_mul10)
  %funnel0 = call i128 @funnel128(i128 51967991547202822903866840690062830511, i128 338416624638852193510086818656779629384, i128 0)
  %bad_funnel0 = icmp ne i128 %funnel0, 51967991547202822903866840690062830511
  %f0 = call i32 @check(i1 %bad_funnel0)
  %funnel1 = call i128 @funnel128(i128 51967991547202822903866840690062830511, i128 338416624638852193510086818656779629384, i128 1)
  %bad_funnel1 = icmp ne i128 %funnel1, 103935983094405645807733681380125661023
  %f1 = call i32 @check(i1 %bad_funnel1)
  %funnel2 = call i128 @funnel128(i128 51967991547202822903866840690062830511, i128 338416624638852193510086818656779629384, i128 63)
  %bad_funnel2 = icmp ne i128 %funnel2, 336305944448361708970272617924571620817
  %f2 = call i32 @check(i1 %bad_funnel2)
  %funnel3 = call i128 @funnel128(i128 51967991547202822903866840690062830511, i128 338416624638852193510086818656779629384, i128 64)
  %bad_funnel3 = icmp ne i128 %funnel3, 332329521975784954477170628417375030179
  %f3 = call i32 @check(i1 %bad_funnel3)
  %funnel4 = call i128 @funnel128(i128 51967991547202822903866840690062830511, i128 338416624638852193510086818656779629384, i128 127)
  %bad_funnel4 = icmp ne i128 %funnel4, 339349495779895328486730713044273920420
  %f4 = call i32 @check(i1 %bad_funnel4)
  %funnel5 = call i128 @funnel128(i128 51967991547202822903866840690062830511, i128 338416624638852193510086818656779629384, i128 128)
  %bad_funnel5 = icmp ne i128 %funnel5, 51967991547202822903866840690062830511
  %f5 = call i32 @check(i1 %bad_funnel5)
  %funnel6 = call i128 @funnel128(i128 51967991547202822903866840690062830511, i128 338416624638852193510086818656779629384, i128 170141183460469231731687303715884105731)
  %bad_funnel6 = icmp ne i128 %funnel6, 75461565456684119767560118088734432639
  %f6 = call i32 @check(i1 %bad_funnel6)
  %funnel7 = call i24 @funnel24(i24 12792650, i24 16315478, i24 0)
  %bad_funnel7 = icmp ne i24 %funnel7, 16315478
  %f7 = call i32 @check(i1 %bad_funnel7)
  %funnel8 = call i24 @funnel24(i24 12792650, i24 16315478, i24 1)
  %bad_funnel8 = icmp ne i24 %funnel8, 8157739
  %f8 = call i32 @check(i1 %bad_funnel8)
  %funnel9 = call i24 @funnel24(i24 12792650, i24 16315478, i24 23)
  %bad_funnel9 = icmp ne i24 %funnel9, 8808085
  %f9 = call i32 @check(i1 %bad_funnel9)
  %funnel10 = call i24 @funnel24(i24 12792650, i24 16315478, i24 24)
  %bad_funnel10 = icmp ne i24 %funnel10, 16315478
  %f10 = call i32 @check(i1 %bad_funnel10)
  %funnel11 = call i24 @funnel24(i24 12792650, i24 16315478, i24 49)
  %bad_funnel11 = icmp ne i24 %funnel11, 8157739
  %f11 = call i32 @check(i1 %bad_funnel11)
  %funnel12 = call i24 @funnel24(i24 12792650, i24 16315478, i24 16777215)
  %bad_funnel12 = icmp ne i24 %funnel12, 6723057
  %f12 = call i32 @check(i1 %bad_funnel12)
  %total0 = add i32 0, %m0
  %total1 = add i32 %total0, %m1
  %total2 = add i32 %total1, %m2
  %total3 = add i32 %total2, %m3
  %total4 = add i32 %total3, %m4
  %total5 = add i32 %total4, %m5
  %total6 = add i32 %total5, %m6
  %total7 = add i32 %total6, %m7
  %total8 = add i32 %total7, %m8
  %total9 = add i32 %total8, %m9
  %total10 = add i32 %total9, %m10
  %total11 = add i32 %total10, %f0
  %total12 = add i32 %total11, %f1
  %total13 = add i32 %total12, %f2
  %total14 = add i32 %total13, %f3
  %total15 = add i32 %total14, %f4
  %total16 = add i32 %total15, %f5
  %total17 = add i32 %total16, %f6
  %total18 = add i32 %total17, %f7
  %total19 = add i32 %total18, %f8
  %total20 = add i32 %total19, %f9
  %total21 = add i32 %total20, %f10
  %total22 = add i32 %total21, %f11
  %total23 = add i32 %total22, %f12
  ret i32 %total23
}
