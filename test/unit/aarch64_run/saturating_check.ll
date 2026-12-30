target datalayout = "e-m:e-p270:32:32-p271:32:32-p272:64:64-i8:8:32-i16:16:32-i64:64-i128:128-n32:64-S128-Fn32"
target triple = "aarch64-unknown-linux-gnu"

; Calls each function of saturating.ll and its llc copy (`ref_`) on every
; pair of edge values and on pseudo-random pairs, and reports each function
; whose results differ.

declare i32 @puts(ptr)
declare i64 @sadd8(i64, i64)
declare i64 @ref_sadd8(i64, i64)
declare i64 @sadd16(i64, i64)
declare i64 @ref_sadd16(i64, i64)
declare i64 @sadd32(i64, i64)
declare i64 @ref_sadd32(i64, i64)
declare i64 @sadd64(i64, i64)
declare i64 @ref_sadd64(i64, i64)
declare i64 @ssub8(i64, i64)
declare i64 @ref_ssub8(i64, i64)
declare i64 @ssub16(i64, i64)
declare i64 @ref_ssub16(i64, i64)
declare i64 @ssub32(i64, i64)
declare i64 @ref_ssub32(i64, i64)
declare i64 @ssub64(i64, i64)
declare i64 @ref_ssub64(i64, i64)
declare i64 @negate16(i64, i64)
declare i64 @ref_negate16(i64, i64)
declare i64 @loaded16(i64, i64)
declare i64 @ref_loaded16(i64, i64)

@n0 = private constant [6 x i8] c"sadd8\00"
@n1 = private constant [7 x i8] c"sadd16\00"
@n2 = private constant [7 x i8] c"sadd32\00"
@n3 = private constant [7 x i8] c"sadd64\00"
@n4 = private constant [6 x i8] c"ssub8\00"
@n5 = private constant [7 x i8] c"ssub16\00"
@n6 = private constant [7 x i8] c"ssub32\00"
@n7 = private constant [7 x i8] c"ssub64\00"
@n8 = private constant [9 x i8] c"negate16\00"
@n9 = private constant [9 x i8] c"loaded16\00"

@ours = private constant [10 x ptr] [ptr @sadd8, ptr @sadd16, ptr @sadd32, ptr @sadd64, ptr @ssub8, ptr @ssub16, ptr @ssub32, ptr @ssub64, ptr @negate16, ptr @loaded16]
@refs = private constant [10 x ptr] [ptr @ref_sadd8, ptr @ref_sadd16, ptr @ref_sadd32, ptr @ref_sadd64, ptr @ref_ssub8, ptr @ref_ssub16, ptr @ref_ssub32, ptr @ref_ssub64, ptr @ref_negate16, ptr @ref_loaded16]
@names = private constant [10 x ptr] [ptr @n0, ptr @n1, ptr @n2, ptr @n3, ptr @n4, ptr @n5, ptr @n6, ptr @n7, ptr @n8, ptr @n9]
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
  %pours = getelementptr [10 x ptr], ptr @ours, i64 0, i64 %f
  %our = load ptr, ptr %pours
  %prefs = getelementptr [10 x ptr], ptr @refs, i64 0, i64 %f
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
  %pname = getelementptr [10 x ptr], ptr @names, i64 0, i64 %f
  %name = load ptr, ptr %pname
  call i32 @puts(ptr %name)
  br label %function.next
function.next:
  %failed = phi i32 [ 0, %pair.next ], [ 1, %fail ]
  %bad.next = add i32 %bad, %failed
  %f.next = add i64 %f, 1
  %done = icmp eq i64 %f.next, 10
  br i1 %done, label %exit, label %function
exit:
  ret i32 %bad.next
}
