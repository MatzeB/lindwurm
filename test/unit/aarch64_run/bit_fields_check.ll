target datalayout = "e-m:e-i8:8:32-i16:16:32-i64:64-i128:128-n32:64-S128-Fn32"
target triple = "aarch64-unknown-linux-gnu"

; Calls each function of bit_fields.ll and its llc copy (`ref_`) on
; pairs of edge values and reports each whose result differs.

declare i32 @puts(ptr)

@values = private constant [8 x i64] [i64 0, i64 -1, i64 81985529216486895, i64 -6510615555426900571, i64 -9223372036854775807, i64 9223372036854775806, i64 4294967295, i64 9223090566172999681]
declare i32 @low32_1(i32, i32)
declare i32 @ref_low32_1(i32, i32)
@low32_1.name = private constant [8 x i8] c"low32_1\00"
declare i32 @low32_2(i32, i32)
declare i32 @ref_low32_2(i32, i32)
@low32_2.name = private constant [8 x i8] c"low32_2\00"
declare i32 @low32_15(i32, i32)
declare i32 @ref_low32_15(i32, i32)
@low32_15.name = private constant [9 x i8] c"low32_15\00"
declare i32 @low32_16(i32, i32)
declare i32 @ref_low32_16(i32, i32)
@low32_16.name = private constant [9 x i8] c"low32_16\00"
declare i32 @low32_17(i32, i32)
declare i32 @ref_low32_17(i32, i32)
@low32_17.name = private constant [9 x i8] c"low32_17\00"
declare i32 @low32_31(i32, i32)
declare i32 @ref_low32_31(i32, i32)
@low32_31.name = private constant [9 x i8] c"low32_31\00"
declare i32 @high32_1(i32, i32)
declare i32 @ref_high32_1(i32, i32)
@high32_1.name = private constant [9 x i8] c"high32_1\00"
declare i32 @high32_15(i32, i32)
declare i32 @ref_high32_15(i32, i32)
@high32_15.name = private constant [10 x i8] c"high32_15\00"
declare i32 @high32_16(i32, i32)
declare i32 @ref_high32_16(i32, i32)
@high32_16.name = private constant [10 x i8] c"high32_16\00"
declare i32 @high32_31(i32, i32)
declare i32 @ref_high32_31(i32, i32)
@high32_31.name = private constant [10 x i8] c"high32_31\00"
declare i32 @bfi32_1_1(i32, i32)
declare i32 @ref_bfi32_1_1(i32, i32)
@bfi32_1_1.name = private constant [10 x i8] c"bfi32_1_1\00"
declare i32 @bfi32_1_30(i32, i32)
declare i32 @ref_bfi32_1_30(i32, i32)
@bfi32_1_30.name = private constant [11 x i8] c"bfi32_1_30\00"
declare i32 @bfi32_15_1(i32, i32)
declare i32 @ref_bfi32_15_1(i32, i32)
@bfi32_15_1.name = private constant [11 x i8] c"bfi32_15_1\00"
declare i32 @bfi32_15_2(i32, i32)
declare i32 @ref_bfi32_15_2(i32, i32)
@bfi32_15_2.name = private constant [11 x i8] c"bfi32_15_2\00"
declare i32 @bfi32_15_16(i32, i32)
declare i32 @ref_bfi32_15_16(i32, i32)
@bfi32_15_16.name = private constant [12 x i8] c"bfi32_15_16\00"
declare i32 @bfi32_16_1(i32, i32)
declare i32 @ref_bfi32_16_1(i32, i32)
@bfi32_16_1.name = private constant [11 x i8] c"bfi32_16_1\00"
declare i32 @bfi32_16_15(i32, i32)
declare i32 @ref_bfi32_16_15(i32, i32)
@bfi32_16_15.name = private constant [12 x i8] c"bfi32_16_15\00"
declare i32 @bfi32_31_1(i32, i32)
declare i32 @ref_bfi32_31_1(i32, i32)
@bfi32_31_1.name = private constant [11 x i8] c"bfi32_31_1\00"
declare i32 @ubfiz32_1_3(i32, i32)
declare i32 @ref_ubfiz32_1_3(i32, i32)
@ubfiz32_1_3.name = private constant [12 x i8] c"ubfiz32_1_3\00"
declare i32 @ubfiz32_16_15(i32, i32)
declare i32 @ref_ubfiz32_16_15(i32, i32)
@ubfiz32_16_15.name = private constant [14 x i8] c"ubfiz32_16_15\00"
declare i32 @ubfiz32_30_1(i32, i32)
declare i32 @ref_ubfiz32_30_1(i32, i32)
@ubfiz32_30_1.name = private constant [13 x i8] c"ubfiz32_30_1\00"
declare i32 @top32_1(i32, i32)
declare i32 @ref_top32_1(i32, i32)
@top32_1.name = private constant [8 x i8] c"top32_1\00"
declare i32 @top32_15(i32, i32)
declare i32 @ref_top32_15(i32, i32)
@top32_15.name = private constant [9 x i8] c"top32_15\00"
declare i32 @top32_16(i32, i32)
declare i32 @ref_top32_16(i32, i32)
@top32_16.name = private constant [9 x i8] c"top32_16\00"
declare i32 @top32_31(i32, i32)
declare i32 @ref_top32_31(i32, i32)
@top32_31.name = private constant [9 x i8] c"top32_31\00"
declare i32 @extract32_1_1(i32, i32)
declare i32 @ref_extract32_1_1(i32, i32)
@extract32_1_1.name = private constant [14 x i8] c"extract32_1_1\00"
declare i32 @extract32_1_31(i32, i32)
declare i32 @ref_extract32_1_31(i32, i32)
@extract32_1_31.name = private constant [15 x i8] c"extract32_1_31\00"
declare i32 @extract32_15_2(i32, i32)
declare i32 @ref_extract32_15_2(i32, i32)
@extract32_15_2.name = private constant [15 x i8] c"extract32_15_2\00"
declare i32 @extract32_15_17(i32, i32)
declare i32 @ref_extract32_15_17(i32, i32)
@extract32_15_17.name = private constant [16 x i8] c"extract32_15_17\00"
declare i32 @extract32_16_16(i32, i32)
declare i32 @ref_extract32_16_16(i32, i32)
@extract32_16_16.name = private constant [16 x i8] c"extract32_16_16\00"
declare i32 @extract32_31_1(i32, i32)
declare i32 @ref_extract32_31_1(i32, i32)
@extract32_31_1.name = private constant [15 x i8] c"extract32_31_1\00"
declare i32 @down32_1(i32, i32)
declare i32 @ref_down32_1(i32, i32)
@down32_1.name = private constant [9 x i8] c"down32_1\00"
declare i32 @down32_15(i32, i32)
declare i32 @ref_down32_15(i32, i32)
@down32_15.name = private constant [10 x i8] c"down32_15\00"
declare i32 @down32_16(i32, i32)
declare i32 @ref_down32_16(i32, i32)
@down32_16.name = private constant [10 x i8] c"down32_16\00"
declare i32 @down32_31(i32, i32)
declare i32 @ref_down32_31(i32, i32)
@down32_31.name = private constant [10 x i8] c"down32_31\00"
declare i32 @middle32_1_1(i32, i32)
declare i32 @ref_middle32_1_1(i32, i32)
@middle32_1_1.name = private constant [13 x i8] c"middle32_1_1\00"
declare i32 @middle32_1_30(i32, i32)
declare i32 @ref_middle32_1_30(i32, i32)
@middle32_1_30.name = private constant [14 x i8] c"middle32_1_30\00"
declare i32 @middle32_15_2(i32, i32)
declare i32 @ref_middle32_15_2(i32, i32)
@middle32_15_2.name = private constant [14 x i8] c"middle32_15_2\00"
declare i32 @middle32_16_15(i32, i32)
declare i32 @ref_middle32_16_15(i32, i32)
@middle32_16_15.name = private constant [15 x i8] c"middle32_16_15\00"
declare i32 @alive32(i32, i32)
declare i32 @ref_alive32(i32, i32)
@alive32.name = private constant [8 x i8] c"alive32\00"
declare i32 @overlap32(i32, i32)
declare i32 @ref_overlap32(i32, i32)
@overlap32.name = private constant [10 x i8] c"overlap32\00"
declare i32 @gap32(i32, i32)
declare i32 @ref_gap32(i32, i32)
@gap32.name = private constant [6 x i8] c"gap32\00"
declare i64 @low64_1(i64, i64)
declare i64 @ref_low64_1(i64, i64)
@low64_1.name = private constant [8 x i8] c"low64_1\00"
declare i64 @low64_2(i64, i64)
declare i64 @ref_low64_2(i64, i64)
@low64_2.name = private constant [8 x i8] c"low64_2\00"
declare i64 @low64_31(i64, i64)
declare i64 @ref_low64_31(i64, i64)
@low64_31.name = private constant [9 x i8] c"low64_31\00"
declare i64 @low64_32(i64, i64)
declare i64 @ref_low64_32(i64, i64)
@low64_32.name = private constant [9 x i8] c"low64_32\00"
declare i64 @low64_33(i64, i64)
declare i64 @ref_low64_33(i64, i64)
@low64_33.name = private constant [9 x i8] c"low64_33\00"
declare i64 @low64_63(i64, i64)
declare i64 @ref_low64_63(i64, i64)
@low64_63.name = private constant [9 x i8] c"low64_63\00"
declare i64 @high64_1(i64, i64)
declare i64 @ref_high64_1(i64, i64)
@high64_1.name = private constant [9 x i8] c"high64_1\00"
declare i64 @high64_31(i64, i64)
declare i64 @ref_high64_31(i64, i64)
@high64_31.name = private constant [10 x i8] c"high64_31\00"
declare i64 @high64_32(i64, i64)
declare i64 @ref_high64_32(i64, i64)
@high64_32.name = private constant [10 x i8] c"high64_32\00"
declare i64 @high64_63(i64, i64)
declare i64 @ref_high64_63(i64, i64)
@high64_63.name = private constant [10 x i8] c"high64_63\00"
declare i64 @bfi64_1_1(i64, i64)
declare i64 @ref_bfi64_1_1(i64, i64)
@bfi64_1_1.name = private constant [10 x i8] c"bfi64_1_1\00"
declare i64 @bfi64_1_62(i64, i64)
declare i64 @ref_bfi64_1_62(i64, i64)
@bfi64_1_62.name = private constant [11 x i8] c"bfi64_1_62\00"
declare i64 @bfi64_31_1(i64, i64)
declare i64 @ref_bfi64_31_1(i64, i64)
@bfi64_31_1.name = private constant [11 x i8] c"bfi64_31_1\00"
declare i64 @bfi64_31_2(i64, i64)
declare i64 @ref_bfi64_31_2(i64, i64)
@bfi64_31_2.name = private constant [11 x i8] c"bfi64_31_2\00"
declare i64 @bfi64_31_32(i64, i64)
declare i64 @ref_bfi64_31_32(i64, i64)
@bfi64_31_32.name = private constant [12 x i8] c"bfi64_31_32\00"
declare i64 @bfi64_32_1(i64, i64)
declare i64 @ref_bfi64_32_1(i64, i64)
@bfi64_32_1.name = private constant [11 x i8] c"bfi64_32_1\00"
declare i64 @bfi64_32_31(i64, i64)
declare i64 @ref_bfi64_32_31(i64, i64)
@bfi64_32_31.name = private constant [12 x i8] c"bfi64_32_31\00"
declare i64 @bfi64_63_1(i64, i64)
declare i64 @ref_bfi64_63_1(i64, i64)
@bfi64_63_1.name = private constant [11 x i8] c"bfi64_63_1\00"
declare i64 @ubfiz64_1_3(i64, i64)
declare i64 @ref_ubfiz64_1_3(i64, i64)
@ubfiz64_1_3.name = private constant [12 x i8] c"ubfiz64_1_3\00"
declare i64 @ubfiz64_32_31(i64, i64)
declare i64 @ref_ubfiz64_32_31(i64, i64)
@ubfiz64_32_31.name = private constant [14 x i8] c"ubfiz64_32_31\00"
declare i64 @ubfiz64_62_1(i64, i64)
declare i64 @ref_ubfiz64_62_1(i64, i64)
@ubfiz64_62_1.name = private constant [13 x i8] c"ubfiz64_62_1\00"
declare i64 @top64_1(i64, i64)
declare i64 @ref_top64_1(i64, i64)
@top64_1.name = private constant [8 x i8] c"top64_1\00"
declare i64 @top64_31(i64, i64)
declare i64 @ref_top64_31(i64, i64)
@top64_31.name = private constant [9 x i8] c"top64_31\00"
declare i64 @top64_32(i64, i64)
declare i64 @ref_top64_32(i64, i64)
@top64_32.name = private constant [9 x i8] c"top64_32\00"
declare i64 @top64_63(i64, i64)
declare i64 @ref_top64_63(i64, i64)
@top64_63.name = private constant [9 x i8] c"top64_63\00"
declare i64 @extract64_1_1(i64, i64)
declare i64 @ref_extract64_1_1(i64, i64)
@extract64_1_1.name = private constant [14 x i8] c"extract64_1_1\00"
declare i64 @extract64_1_63(i64, i64)
declare i64 @ref_extract64_1_63(i64, i64)
@extract64_1_63.name = private constant [15 x i8] c"extract64_1_63\00"
declare i64 @extract64_31_2(i64, i64)
declare i64 @ref_extract64_31_2(i64, i64)
@extract64_31_2.name = private constant [15 x i8] c"extract64_31_2\00"
declare i64 @extract64_31_33(i64, i64)
declare i64 @ref_extract64_31_33(i64, i64)
@extract64_31_33.name = private constant [16 x i8] c"extract64_31_33\00"
declare i64 @extract64_32_32(i64, i64)
declare i64 @ref_extract64_32_32(i64, i64)
@extract64_32_32.name = private constant [16 x i8] c"extract64_32_32\00"
declare i64 @extract64_63_1(i64, i64)
declare i64 @ref_extract64_63_1(i64, i64)
@extract64_63_1.name = private constant [15 x i8] c"extract64_63_1\00"
declare i64 @down64_1(i64, i64)
declare i64 @ref_down64_1(i64, i64)
@down64_1.name = private constant [9 x i8] c"down64_1\00"
declare i64 @down64_31(i64, i64)
declare i64 @ref_down64_31(i64, i64)
@down64_31.name = private constant [10 x i8] c"down64_31\00"
declare i64 @down64_32(i64, i64)
declare i64 @ref_down64_32(i64, i64)
@down64_32.name = private constant [10 x i8] c"down64_32\00"
declare i64 @down64_63(i64, i64)
declare i64 @ref_down64_63(i64, i64)
@down64_63.name = private constant [10 x i8] c"down64_63\00"
declare i64 @middle64_1_1(i64, i64)
declare i64 @ref_middle64_1_1(i64, i64)
@middle64_1_1.name = private constant [13 x i8] c"middle64_1_1\00"
declare i64 @middle64_1_62(i64, i64)
declare i64 @ref_middle64_1_62(i64, i64)
@middle64_1_62.name = private constant [14 x i8] c"middle64_1_62\00"
declare i64 @middle64_31_2(i64, i64)
declare i64 @ref_middle64_31_2(i64, i64)
@middle64_31_2.name = private constant [14 x i8] c"middle64_31_2\00"
declare i64 @middle64_32_31(i64, i64)
declare i64 @ref_middle64_32_31(i64, i64)
@middle64_32_31.name = private constant [15 x i8] c"middle64_32_31\00"
declare i64 @alive64(i64, i64)
declare i64 @ref_alive64(i64, i64)
@alive64.name = private constant [8 x i8] c"alive64\00"
declare i64 @overlap64(i64, i64)
declare i64 @ref_overlap64(i64, i64)
@overlap64.name = private constant [10 x i8] c"overlap64\00"
declare i64 @gap64(i64, i64)
declare i64 @ref_gap64(i64, i64)
@gap64.name = private constant [6 x i8] c"gap64\00"

; Whether `f` and `g` agree on every pair of values; if not, puts `name`.
define i32 @check32(ptr %f, ptr %g, ptr %name) {
entry:
  br label %outer
outer:
  %i = phi i64 [ 0, %entry ], [ %i.next, %inner.done ]
  br label %inner
inner:
  %j = phi i64 [ 0, %outer ], [ %j.next, %same ]
  %pa = getelementptr inbounds [8 x i64], ptr @values, i64 0, i64 %i
  %pb = getelementptr inbounds [8 x i64], ptr @values, i64 0, i64 %j
  %va = load i64, ptr %pa, align 8
  %vb = load i64, ptr %pb, align 8
  %a = trunc i64 %va to i32
  %b0 = trunc i64 %vb to i32
  %b = xor i32 %b0, 1431655765
  %x = call i32 %f(i32 %a, i32 %b)
  %y = call i32 %g(i32 %a, i32 %b)
  %eq = icmp eq i32 %x, %y
  br i1 %eq, label %same, label %bad
same:
  %j.next = add i64 %j, 1
  %j.done = icmp eq i64 %j.next, 8
  br i1 %j.done, label %inner.done, label %inner
inner.done:
  %i.next = add i64 %i, 1
  %i.done = icmp eq i64 %i.next, 8
  br i1 %i.done, label %good, label %outer
good:
  ret i32 0
bad:
  call i32 @puts(ptr %name)
  ret i32 1
}

; Whether `f` and `g` agree on every pair of values; if not, puts `name`.
define i32 @check64(ptr %f, ptr %g, ptr %name) {
entry:
  br label %outer
outer:
  %i = phi i64 [ 0, %entry ], [ %i.next, %inner.done ]
  br label %inner
inner:
  %j = phi i64 [ 0, %outer ], [ %j.next, %same ]
  %pa = getelementptr inbounds [8 x i64], ptr @values, i64 0, i64 %i
  %pb = getelementptr inbounds [8 x i64], ptr @values, i64 0, i64 %j
  %va = load i64, ptr %pa, align 8
  %vb = load i64, ptr %pb, align 8
  %a = add i64 %va, 0
  %b = xor i64 %vb, 6148914691236517205
  %x = call i64 %f(i64 %a, i64 %b)
  %y = call i64 %g(i64 %a, i64 %b)
  %eq = icmp eq i64 %x, %y
  br i1 %eq, label %same, label %bad
same:
  %j.next = add i64 %j, 1
  %j.done = icmp eq i64 %j.next, 8
  br i1 %j.done, label %inner.done, label %inner
inner.done:
  %i.next = add i64 %i, 1
  %i.done = icmp eq i64 %i.next, 8
  br i1 %i.done, label %good, label %outer
good:
  ret i32 0
bad:
  call i32 @puts(ptr %name)
  ret i32 1
}

define i32 @main() {
  %c0 = call i32 @check32(ptr @low32_1, ptr @ref_low32_1, ptr @low32_1.name)
  %s0 = add i32 0, %c0
  %c1 = call i32 @check32(ptr @low32_2, ptr @ref_low32_2, ptr @low32_2.name)
  %s1 = add i32 %s0, %c1
  %c2 = call i32 @check32(ptr @low32_15, ptr @ref_low32_15, ptr @low32_15.name)
  %s2 = add i32 %s1, %c2
  %c3 = call i32 @check32(ptr @low32_16, ptr @ref_low32_16, ptr @low32_16.name)
  %s3 = add i32 %s2, %c3
  %c4 = call i32 @check32(ptr @low32_17, ptr @ref_low32_17, ptr @low32_17.name)
  %s4 = add i32 %s3, %c4
  %c5 = call i32 @check32(ptr @low32_31, ptr @ref_low32_31, ptr @low32_31.name)
  %s5 = add i32 %s4, %c5
  %c6 = call i32 @check32(ptr @high32_1, ptr @ref_high32_1, ptr @high32_1.name)
  %s6 = add i32 %s5, %c6
  %c7 = call i32 @check32(ptr @high32_15, ptr @ref_high32_15, ptr @high32_15.name)
  %s7 = add i32 %s6, %c7
  %c8 = call i32 @check32(ptr @high32_16, ptr @ref_high32_16, ptr @high32_16.name)
  %s8 = add i32 %s7, %c8
  %c9 = call i32 @check32(ptr @high32_31, ptr @ref_high32_31, ptr @high32_31.name)
  %s9 = add i32 %s8, %c9
  %c10 = call i32 @check32(ptr @bfi32_1_1, ptr @ref_bfi32_1_1, ptr @bfi32_1_1.name)
  %s10 = add i32 %s9, %c10
  %c11 = call i32 @check32(ptr @bfi32_1_30, ptr @ref_bfi32_1_30, ptr @bfi32_1_30.name)
  %s11 = add i32 %s10, %c11
  %c12 = call i32 @check32(ptr @bfi32_15_1, ptr @ref_bfi32_15_1, ptr @bfi32_15_1.name)
  %s12 = add i32 %s11, %c12
  %c13 = call i32 @check32(ptr @bfi32_15_2, ptr @ref_bfi32_15_2, ptr @bfi32_15_2.name)
  %s13 = add i32 %s12, %c13
  %c14 = call i32 @check32(ptr @bfi32_15_16, ptr @ref_bfi32_15_16, ptr @bfi32_15_16.name)
  %s14 = add i32 %s13, %c14
  %c15 = call i32 @check32(ptr @bfi32_16_1, ptr @ref_bfi32_16_1, ptr @bfi32_16_1.name)
  %s15 = add i32 %s14, %c15
  %c16 = call i32 @check32(ptr @bfi32_16_15, ptr @ref_bfi32_16_15, ptr @bfi32_16_15.name)
  %s16 = add i32 %s15, %c16
  %c17 = call i32 @check32(ptr @bfi32_31_1, ptr @ref_bfi32_31_1, ptr @bfi32_31_1.name)
  %s17 = add i32 %s16, %c17
  %c18 = call i32 @check32(ptr @ubfiz32_1_3, ptr @ref_ubfiz32_1_3, ptr @ubfiz32_1_3.name)
  %s18 = add i32 %s17, %c18
  %c19 = call i32 @check32(ptr @ubfiz32_16_15, ptr @ref_ubfiz32_16_15, ptr @ubfiz32_16_15.name)
  %s19 = add i32 %s18, %c19
  %c20 = call i32 @check32(ptr @ubfiz32_30_1, ptr @ref_ubfiz32_30_1, ptr @ubfiz32_30_1.name)
  %s20 = add i32 %s19, %c20
  %c21 = call i32 @check32(ptr @top32_1, ptr @ref_top32_1, ptr @top32_1.name)
  %s21 = add i32 %s20, %c21
  %c22 = call i32 @check32(ptr @top32_15, ptr @ref_top32_15, ptr @top32_15.name)
  %s22 = add i32 %s21, %c22
  %c23 = call i32 @check32(ptr @top32_16, ptr @ref_top32_16, ptr @top32_16.name)
  %s23 = add i32 %s22, %c23
  %c24 = call i32 @check32(ptr @top32_31, ptr @ref_top32_31, ptr @top32_31.name)
  %s24 = add i32 %s23, %c24
  %c25 = call i32 @check32(ptr @extract32_1_1, ptr @ref_extract32_1_1, ptr @extract32_1_1.name)
  %s25 = add i32 %s24, %c25
  %c26 = call i32 @check32(ptr @extract32_1_31, ptr @ref_extract32_1_31, ptr @extract32_1_31.name)
  %s26 = add i32 %s25, %c26
  %c27 = call i32 @check32(ptr @extract32_15_2, ptr @ref_extract32_15_2, ptr @extract32_15_2.name)
  %s27 = add i32 %s26, %c27
  %c28 = call i32 @check32(ptr @extract32_15_17, ptr @ref_extract32_15_17, ptr @extract32_15_17.name)
  %s28 = add i32 %s27, %c28
  %c29 = call i32 @check32(ptr @extract32_16_16, ptr @ref_extract32_16_16, ptr @extract32_16_16.name)
  %s29 = add i32 %s28, %c29
  %c30 = call i32 @check32(ptr @extract32_31_1, ptr @ref_extract32_31_1, ptr @extract32_31_1.name)
  %s30 = add i32 %s29, %c30
  %c31 = call i32 @check32(ptr @down32_1, ptr @ref_down32_1, ptr @down32_1.name)
  %s31 = add i32 %s30, %c31
  %c32 = call i32 @check32(ptr @down32_15, ptr @ref_down32_15, ptr @down32_15.name)
  %s32 = add i32 %s31, %c32
  %c33 = call i32 @check32(ptr @down32_16, ptr @ref_down32_16, ptr @down32_16.name)
  %s33 = add i32 %s32, %c33
  %c34 = call i32 @check32(ptr @down32_31, ptr @ref_down32_31, ptr @down32_31.name)
  %s34 = add i32 %s33, %c34
  %c35 = call i32 @check32(ptr @middle32_1_1, ptr @ref_middle32_1_1, ptr @middle32_1_1.name)
  %s35 = add i32 %s34, %c35
  %c36 = call i32 @check32(ptr @middle32_1_30, ptr @ref_middle32_1_30, ptr @middle32_1_30.name)
  %s36 = add i32 %s35, %c36
  %c37 = call i32 @check32(ptr @middle32_15_2, ptr @ref_middle32_15_2, ptr @middle32_15_2.name)
  %s37 = add i32 %s36, %c37
  %c38 = call i32 @check32(ptr @middle32_16_15, ptr @ref_middle32_16_15, ptr @middle32_16_15.name)
  %s38 = add i32 %s37, %c38
  %c39 = call i32 @check32(ptr @alive32, ptr @ref_alive32, ptr @alive32.name)
  %s39 = add i32 %s38, %c39
  %c40 = call i32 @check32(ptr @overlap32, ptr @ref_overlap32, ptr @overlap32.name)
  %s40 = add i32 %s39, %c40
  %c41 = call i32 @check32(ptr @gap32, ptr @ref_gap32, ptr @gap32.name)
  %s41 = add i32 %s40, %c41
  %c42 = call i32 @check64(ptr @low64_1, ptr @ref_low64_1, ptr @low64_1.name)
  %s42 = add i32 %s41, %c42
  %c43 = call i32 @check64(ptr @low64_2, ptr @ref_low64_2, ptr @low64_2.name)
  %s43 = add i32 %s42, %c43
  %c44 = call i32 @check64(ptr @low64_31, ptr @ref_low64_31, ptr @low64_31.name)
  %s44 = add i32 %s43, %c44
  %c45 = call i32 @check64(ptr @low64_32, ptr @ref_low64_32, ptr @low64_32.name)
  %s45 = add i32 %s44, %c45
  %c46 = call i32 @check64(ptr @low64_33, ptr @ref_low64_33, ptr @low64_33.name)
  %s46 = add i32 %s45, %c46
  %c47 = call i32 @check64(ptr @low64_63, ptr @ref_low64_63, ptr @low64_63.name)
  %s47 = add i32 %s46, %c47
  %c48 = call i32 @check64(ptr @high64_1, ptr @ref_high64_1, ptr @high64_1.name)
  %s48 = add i32 %s47, %c48
  %c49 = call i32 @check64(ptr @high64_31, ptr @ref_high64_31, ptr @high64_31.name)
  %s49 = add i32 %s48, %c49
  %c50 = call i32 @check64(ptr @high64_32, ptr @ref_high64_32, ptr @high64_32.name)
  %s50 = add i32 %s49, %c50
  %c51 = call i32 @check64(ptr @high64_63, ptr @ref_high64_63, ptr @high64_63.name)
  %s51 = add i32 %s50, %c51
  %c52 = call i32 @check64(ptr @bfi64_1_1, ptr @ref_bfi64_1_1, ptr @bfi64_1_1.name)
  %s52 = add i32 %s51, %c52
  %c53 = call i32 @check64(ptr @bfi64_1_62, ptr @ref_bfi64_1_62, ptr @bfi64_1_62.name)
  %s53 = add i32 %s52, %c53
  %c54 = call i32 @check64(ptr @bfi64_31_1, ptr @ref_bfi64_31_1, ptr @bfi64_31_1.name)
  %s54 = add i32 %s53, %c54
  %c55 = call i32 @check64(ptr @bfi64_31_2, ptr @ref_bfi64_31_2, ptr @bfi64_31_2.name)
  %s55 = add i32 %s54, %c55
  %c56 = call i32 @check64(ptr @bfi64_31_32, ptr @ref_bfi64_31_32, ptr @bfi64_31_32.name)
  %s56 = add i32 %s55, %c56
  %c57 = call i32 @check64(ptr @bfi64_32_1, ptr @ref_bfi64_32_1, ptr @bfi64_32_1.name)
  %s57 = add i32 %s56, %c57
  %c58 = call i32 @check64(ptr @bfi64_32_31, ptr @ref_bfi64_32_31, ptr @bfi64_32_31.name)
  %s58 = add i32 %s57, %c58
  %c59 = call i32 @check64(ptr @bfi64_63_1, ptr @ref_bfi64_63_1, ptr @bfi64_63_1.name)
  %s59 = add i32 %s58, %c59
  %c60 = call i32 @check64(ptr @ubfiz64_1_3, ptr @ref_ubfiz64_1_3, ptr @ubfiz64_1_3.name)
  %s60 = add i32 %s59, %c60
  %c61 = call i32 @check64(ptr @ubfiz64_32_31, ptr @ref_ubfiz64_32_31, ptr @ubfiz64_32_31.name)
  %s61 = add i32 %s60, %c61
  %c62 = call i32 @check64(ptr @ubfiz64_62_1, ptr @ref_ubfiz64_62_1, ptr @ubfiz64_62_1.name)
  %s62 = add i32 %s61, %c62
  %c63 = call i32 @check64(ptr @top64_1, ptr @ref_top64_1, ptr @top64_1.name)
  %s63 = add i32 %s62, %c63
  %c64 = call i32 @check64(ptr @top64_31, ptr @ref_top64_31, ptr @top64_31.name)
  %s64 = add i32 %s63, %c64
  %c65 = call i32 @check64(ptr @top64_32, ptr @ref_top64_32, ptr @top64_32.name)
  %s65 = add i32 %s64, %c65
  %c66 = call i32 @check64(ptr @top64_63, ptr @ref_top64_63, ptr @top64_63.name)
  %s66 = add i32 %s65, %c66
  %c67 = call i32 @check64(ptr @extract64_1_1, ptr @ref_extract64_1_1, ptr @extract64_1_1.name)
  %s67 = add i32 %s66, %c67
  %c68 = call i32 @check64(ptr @extract64_1_63, ptr @ref_extract64_1_63, ptr @extract64_1_63.name)
  %s68 = add i32 %s67, %c68
  %c69 = call i32 @check64(ptr @extract64_31_2, ptr @ref_extract64_31_2, ptr @extract64_31_2.name)
  %s69 = add i32 %s68, %c69
  %c70 = call i32 @check64(ptr @extract64_31_33, ptr @ref_extract64_31_33, ptr @extract64_31_33.name)
  %s70 = add i32 %s69, %c70
  %c71 = call i32 @check64(ptr @extract64_32_32, ptr @ref_extract64_32_32, ptr @extract64_32_32.name)
  %s71 = add i32 %s70, %c71
  %c72 = call i32 @check64(ptr @extract64_63_1, ptr @ref_extract64_63_1, ptr @extract64_63_1.name)
  %s72 = add i32 %s71, %c72
  %c73 = call i32 @check64(ptr @down64_1, ptr @ref_down64_1, ptr @down64_1.name)
  %s73 = add i32 %s72, %c73
  %c74 = call i32 @check64(ptr @down64_31, ptr @ref_down64_31, ptr @down64_31.name)
  %s74 = add i32 %s73, %c74
  %c75 = call i32 @check64(ptr @down64_32, ptr @ref_down64_32, ptr @down64_32.name)
  %s75 = add i32 %s74, %c75
  %c76 = call i32 @check64(ptr @down64_63, ptr @ref_down64_63, ptr @down64_63.name)
  %s76 = add i32 %s75, %c76
  %c77 = call i32 @check64(ptr @middle64_1_1, ptr @ref_middle64_1_1, ptr @middle64_1_1.name)
  %s77 = add i32 %s76, %c77
  %c78 = call i32 @check64(ptr @middle64_1_62, ptr @ref_middle64_1_62, ptr @middle64_1_62.name)
  %s78 = add i32 %s77, %c78
  %c79 = call i32 @check64(ptr @middle64_31_2, ptr @ref_middle64_31_2, ptr @middle64_31_2.name)
  %s79 = add i32 %s78, %c79
  %c80 = call i32 @check64(ptr @middle64_32_31, ptr @ref_middle64_32_31, ptr @middle64_32_31.name)
  %s80 = add i32 %s79, %c80
  %c81 = call i32 @check64(ptr @alive64, ptr @ref_alive64, ptr @alive64.name)
  %s81 = add i32 %s80, %c81
  %c82 = call i32 @check64(ptr @overlap64, ptr @ref_overlap64, ptr @overlap64.name)
  %s82 = add i32 %s81, %c82
  %c83 = call i32 @check64(ptr @gap64, ptr @ref_gap64, ptr @gap64.name)
  %s83 = add i32 %s82, %c83
  ret i32 %s83
}
