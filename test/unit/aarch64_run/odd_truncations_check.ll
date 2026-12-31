target datalayout = "e-m:e-p270:32:32-p271:32:32-p272:64:64-i8:8:32-i16:16:32-i64:64-i128:128-n32:64-S128-Fn32"
target triple = "aarch64-unknown-linux-gnu"

; Calls each function of odd_truncations.ll and its llc copy (`ref_`) on
; every pair of edge values and on pseudo-random pairs, and reports each
; function whose results differ.

declare i32 @puts(ptr)
declare i64 @store2i5(i64, i64)
declare i64 @ref_store2i5(i64, i64)
declare i64 @store2i31(i64, i64)
declare i64 @ref_store2i31(i64, i64)
declare i64 @store2i33(i64, i64)
declare i64 @ref_store2i33(i64, i64)
declare i64 @store4i19(i64, i64)
declare i64 @ref_store4i19(i64, i64)
declare i64 @zext4i19(i64, i64)
declare i64 @ref_zext4i19(i64, i64)
declare i64 @sext2i33(i64, i64)
declare i64 @ref_sext2i33(i64, i64)
declare i64 @add2i5(i64, i64)
declare i64 @ref_add2i5(i64, i64)
declare i64 @store4i1(i64, i64)
declare i64 @ref_store4i1(i64, i64)
declare i64 @bits4i1(i64, i64)
declare i64 @ref_bits4i1(i64, i64)
declare i64 @select4i1(i64, i64)
declare i64 @ref_select4i1(i64, i64)
declare i64 @store8i7(i64, i64)
declare i64 @ref_store8i7(i64, i64)
declare i64 @copy4i10(i64, i64)
declare i64 @ref_copy4i10(i64, i64)
declare i64 @store2i24(i64, i64)
declare i64 @ref_store2i24(i64, i64)
declare i64 @store2i9(i64, i64)
declare i64 @ref_store2i9(i64, i64)
declare i64 @copy16i3(i64, i64)
declare i64 @ref_copy16i3(i64, i64)

@n0 = private constant [9 x i8] c"store2i5\00"
@n1 = private constant [10 x i8] c"store2i31\00"
@n2 = private constant [10 x i8] c"store2i33\00"
@n3 = private constant [10 x i8] c"store4i19\00"
@n4 = private constant [9 x i8] c"zext4i19\00"
@n5 = private constant [9 x i8] c"sext2i33\00"
@n6 = private constant [7 x i8] c"add2i5\00"
@n7 = private constant [9 x i8] c"store4i1\00"
@n8 = private constant [8 x i8] c"bits4i1\00"
@n9 = private constant [10 x i8] c"select4i1\00"
@n10 = private constant [9 x i8] c"store8i7\00"
@n11 = private constant [9 x i8] c"copy4i10\00"
@n12 = private constant [10 x i8] c"store2i24\00"
@n13 = private constant [9 x i8] c"store2i9\00"
@n14 = private constant [9 x i8] c"copy16i3\00"

@ours = private constant [15 x ptr] [ptr @store2i5, ptr @store2i31, ptr @store2i33, ptr @store4i19, ptr @zext4i19, ptr @sext2i33, ptr @add2i5, ptr @store4i1, ptr @bits4i1, ptr @select4i1, ptr @store8i7, ptr @copy4i10, ptr @store2i24, ptr @store2i9, ptr @copy16i3]
@refs = private constant [15 x ptr] [ptr @ref_store2i5, ptr @ref_store2i31, ptr @ref_store2i33, ptr @ref_store4i19, ptr @ref_zext4i19, ptr @ref_sext2i33, ptr @ref_add2i5, ptr @ref_store4i1, ptr @ref_bits4i1, ptr @ref_select4i1, ptr @ref_store8i7, ptr @ref_copy4i10, ptr @ref_store2i24, ptr @ref_store2i9, ptr @ref_copy16i3]
@names = private constant [15 x ptr] [ptr @n0, ptr @n1, ptr @n2, ptr @n3, ptr @n4, ptr @n5, ptr @n6, ptr @n7, ptr @n8, ptr @n9, ptr @n10, ptr @n11, ptr @n12, ptr @n13, ptr @n14]
@values = private constant [29 x i64] [i64 0, i64 1, i64 -1, i64 2, i64 -2, i64 126, i64 127, i64 128, i64 -127, i64 -128, i64 -129, i64 255, i64 32766, i64 32767, i64 32768, i64 -32767, i64 -32768, i64 -32769, i64 65535, i64 2147483646, i64 2147483647, i64 -2147483647, i64 -2147483648, i64 4294967295, i64 9223372036854775807, i64 -9223372036854775808, i64 -9223372036854775807, i64 6000, i64 -6000]

; Edge pairs first, then 65536 pairs from a linear congruential generator.
define i64 @operand(i64 %k, i1 %second) {
  %edge = icmp ult i64 %k, 841
  br i1 %edge, label %table, label %random
table:
  %i = udiv i64 %k, 29
  %j = urem i64 %k, 29
  %index = select i1 %second, i64 %j, i64 %i
  %p = getelementptr [29 x i64], ptr @values, i64 0, i64 %index
  %v = load i64, ptr %p
  ret i64 %v
random:
  %salt = select i1 %second, i64 7046029254386353131, i64 0
  %s = xor i64 %k, %salt
  %m = mul i64 %s, 6364136223846793005
  %x = add i64 %m, 1442695040888963407
  %h = lshr i64 %x, 29
  %y = xor i64 %x, %h
  %z = mul i64 %y, -7723592293110705685
  ; Mostly values near the narrow bounds, sometimes any.
  %shift = and i64 %z, 3
  %bits = mul i64 %shift, 16
  %amount = add i64 %bits, 8
  %top = sub i64 64, %amount
  %up = shl i64 %z, %top
  %down = ashr i64 %up, %top
  ret i64 %down
}

define i32 @main() {
entry:
  br label %function
function:
  %f = phi i64 [ 0, %entry ], [ %f.next, %function.next ]
  %bad = phi i32 [ 0, %entry ], [ %bad.next, %function.next ]
  %pours = getelementptr [15 x ptr], ptr @ours, i64 0, i64 %f
  %our = load ptr, ptr %pours
  %prefs = getelementptr [15 x ptr], ptr @refs, i64 0, i64 %f
  %ref = load ptr, ptr %prefs
  br label %pair
pair:
  %k = phi i64 [ 0, %function ], [ %k.next, %pair.next ]
  %a = call i64 @operand(i64 %k, i1 false)
  %b = call i64 @operand(i64 %k, i1 true)
  %got = call i64 %our(i64 %a, i64 %b)
  %want = call i64 %ref(i64 %a, i64 %b)
  %same = icmp eq i64 %got, %want
  br i1 %same, label %pair.next, label %fail
pair.next:
  %k.next = add i64 %k, 1
  %more = icmp ult i64 %k.next, 66377
  br i1 %more, label %pair, label %function.next
fail:
  %pname = getelementptr [15 x ptr], ptr @names, i64 0, i64 %f
  %name = load ptr, ptr %pname
  call i32 @puts(ptr %name)
  br label %function.next
function.next:
  %failed = phi i32 [ 0, %pair.next ], [ 1, %fail ]
  %bad.next = add i32 %bad, %failed
  %f.next = add i64 %f, 1
  %done = icmp eq i64 %f.next, 15
  br i1 %done, label %exit, label %function
exit:
  ret i32 %bad.next
}
