target datalayout = "e-m:e-p270:32:32-p271:32:32-p272:64:64-i8:8:32-i16:16:32-i64:64-i128:128-n32:64-S128-Fn32"
target triple = "aarch64-unknown-linux-gnu"

; Calls each function of zero_compares.ll and its llc copy (`ref_`) on
; every pair of edge values and on pseudo-random pairs, and reports each
; function whose results differ.

declare i32 @puts(ptr)
declare i64 @ieq(i64, i64)
declare i64 @ref_ieq(i64, i64)
declare i64 @ieql(i64, i64)
declare i64 @ref_ieql(i64, i64)
declare i64 @ine(i64, i64)
declare i64 @ref_ine(i64, i64)
declare i64 @inel(i64, i64)
declare i64 @ref_inel(i64, i64)
declare i64 @iugt(i64, i64)
declare i64 @ref_iugt(i64, i64)
declare i64 @iugtl(i64, i64)
declare i64 @ref_iugtl(i64, i64)
declare i64 @iuge(i64, i64)
declare i64 @ref_iuge(i64, i64)
declare i64 @iugel(i64, i64)
declare i64 @ref_iugel(i64, i64)
declare i64 @iult(i64, i64)
declare i64 @ref_iult(i64, i64)
declare i64 @iultl(i64, i64)
declare i64 @ref_iultl(i64, i64)
declare i64 @iule(i64, i64)
declare i64 @ref_iule(i64, i64)
declare i64 @iulel(i64, i64)
declare i64 @ref_iulel(i64, i64)
declare i64 @isgt(i64, i64)
declare i64 @ref_isgt(i64, i64)
declare i64 @isgtl(i64, i64)
declare i64 @ref_isgtl(i64, i64)
declare i64 @isge(i64, i64)
declare i64 @ref_isge(i64, i64)
declare i64 @isgel(i64, i64)
declare i64 @ref_isgel(i64, i64)
declare i64 @islt(i64, i64)
declare i64 @ref_islt(i64, i64)
declare i64 @isltl(i64, i64)
declare i64 @ref_isltl(i64, i64)
declare i64 @isle(i64, i64)
declare i64 @ref_isle(i64, i64)
declare i64 @islel(i64, i64)
declare i64 @ref_islel(i64, i64)
declare i64 @foeq(i64, i64)
declare i64 @ref_foeq(i64, i64)
declare i64 @foeql(i64, i64)
declare i64 @ref_foeql(i64, i64)
declare i64 @fogt(i64, i64)
declare i64 @ref_fogt(i64, i64)
declare i64 @fogtl(i64, i64)
declare i64 @ref_fogtl(i64, i64)
declare i64 @foge(i64, i64)
declare i64 @ref_foge(i64, i64)
declare i64 @fogel(i64, i64)
declare i64 @ref_fogel(i64, i64)
declare i64 @folt(i64, i64)
declare i64 @ref_folt(i64, i64)
declare i64 @foltl(i64, i64)
declare i64 @ref_foltl(i64, i64)
declare i64 @fole(i64, i64)
declare i64 @ref_fole(i64, i64)
declare i64 @folel(i64, i64)
declare i64 @ref_folel(i64, i64)
declare i64 @fone(i64, i64)
declare i64 @ref_fone(i64, i64)
declare i64 @fonel(i64, i64)
declare i64 @ref_fonel(i64, i64)
declare i64 @ford(i64, i64)
declare i64 @ref_ford(i64, i64)
declare i64 @fordl(i64, i64)
declare i64 @ref_fordl(i64, i64)
declare i64 @fueq(i64, i64)
declare i64 @ref_fueq(i64, i64)
declare i64 @fueql(i64, i64)
declare i64 @ref_fueql(i64, i64)
declare i64 @fugt(i64, i64)
declare i64 @ref_fugt(i64, i64)
declare i64 @fugtl(i64, i64)
declare i64 @ref_fugtl(i64, i64)
declare i64 @fuge(i64, i64)
declare i64 @ref_fuge(i64, i64)
declare i64 @fugel(i64, i64)
declare i64 @ref_fugel(i64, i64)
declare i64 @fult(i64, i64)
declare i64 @ref_fult(i64, i64)
declare i64 @fultl(i64, i64)
declare i64 @ref_fultl(i64, i64)
declare i64 @fule(i64, i64)
declare i64 @ref_fule(i64, i64)
declare i64 @fulel(i64, i64)
declare i64 @ref_fulel(i64, i64)
declare i64 @fune(i64, i64)
declare i64 @ref_fune(i64, i64)
declare i64 @funel(i64, i64)
declare i64 @ref_funel(i64, i64)
declare i64 @funo(i64, i64)
declare i64 @ref_funo(i64, i64)
declare i64 @funol(i64, i64)
declare i64 @ref_funol(i64, i64)

@n0 = private constant [4 x i8] c"ieq\00"
@n1 = private constant [5 x i8] c"ieql\00"
@n2 = private constant [4 x i8] c"ine\00"
@n3 = private constant [5 x i8] c"inel\00"
@n4 = private constant [5 x i8] c"iugt\00"
@n5 = private constant [6 x i8] c"iugtl\00"
@n6 = private constant [5 x i8] c"iuge\00"
@n7 = private constant [6 x i8] c"iugel\00"
@n8 = private constant [5 x i8] c"iult\00"
@n9 = private constant [6 x i8] c"iultl\00"
@n10 = private constant [5 x i8] c"iule\00"
@n11 = private constant [6 x i8] c"iulel\00"
@n12 = private constant [5 x i8] c"isgt\00"
@n13 = private constant [6 x i8] c"isgtl\00"
@n14 = private constant [5 x i8] c"isge\00"
@n15 = private constant [6 x i8] c"isgel\00"
@n16 = private constant [5 x i8] c"islt\00"
@n17 = private constant [6 x i8] c"isltl\00"
@n18 = private constant [5 x i8] c"isle\00"
@n19 = private constant [6 x i8] c"islel\00"
@n20 = private constant [5 x i8] c"foeq\00"
@n21 = private constant [6 x i8] c"foeql\00"
@n22 = private constant [5 x i8] c"fogt\00"
@n23 = private constant [6 x i8] c"fogtl\00"
@n24 = private constant [5 x i8] c"foge\00"
@n25 = private constant [6 x i8] c"fogel\00"
@n26 = private constant [5 x i8] c"folt\00"
@n27 = private constant [6 x i8] c"foltl\00"
@n28 = private constant [5 x i8] c"fole\00"
@n29 = private constant [6 x i8] c"folel\00"
@n30 = private constant [5 x i8] c"fone\00"
@n31 = private constant [6 x i8] c"fonel\00"
@n32 = private constant [5 x i8] c"ford\00"
@n33 = private constant [6 x i8] c"fordl\00"
@n34 = private constant [5 x i8] c"fueq\00"
@n35 = private constant [6 x i8] c"fueql\00"
@n36 = private constant [5 x i8] c"fugt\00"
@n37 = private constant [6 x i8] c"fugtl\00"
@n38 = private constant [5 x i8] c"fuge\00"
@n39 = private constant [6 x i8] c"fugel\00"
@n40 = private constant [5 x i8] c"fult\00"
@n41 = private constant [6 x i8] c"fultl\00"
@n42 = private constant [5 x i8] c"fule\00"
@n43 = private constant [6 x i8] c"fulel\00"
@n44 = private constant [5 x i8] c"fune\00"
@n45 = private constant [6 x i8] c"funel\00"
@n46 = private constant [5 x i8] c"funo\00"
@n47 = private constant [6 x i8] c"funol\00"

@ours = private constant [48 x ptr] [ptr @ieq, ptr @ieql, ptr @ine, ptr @inel, ptr @iugt, ptr @iugtl, ptr @iuge, ptr @iugel, ptr @iult, ptr @iultl, ptr @iule, ptr @iulel, ptr @isgt, ptr @isgtl, ptr @isge, ptr @isgel, ptr @islt, ptr @isltl, ptr @isle, ptr @islel, ptr @foeq, ptr @foeql, ptr @fogt, ptr @fogtl, ptr @foge, ptr @fogel, ptr @folt, ptr @foltl, ptr @fole, ptr @folel, ptr @fone, ptr @fonel, ptr @ford, ptr @fordl, ptr @fueq, ptr @fueql, ptr @fugt, ptr @fugtl, ptr @fuge, ptr @fugel, ptr @fult, ptr @fultl, ptr @fule, ptr @fulel, ptr @fune, ptr @funel, ptr @funo, ptr @funol]
@refs = private constant [48 x ptr] [ptr @ref_ieq, ptr @ref_ieql, ptr @ref_ine, ptr @ref_inel, ptr @ref_iugt, ptr @ref_iugtl, ptr @ref_iuge, ptr @ref_iugel, ptr @ref_iult, ptr @ref_iultl, ptr @ref_iule, ptr @ref_iulel, ptr @ref_isgt, ptr @ref_isgtl, ptr @ref_isge, ptr @ref_isgel, ptr @ref_islt, ptr @ref_isltl, ptr @ref_isle, ptr @ref_islel, ptr @ref_foeq, ptr @ref_foeql, ptr @ref_fogt, ptr @ref_fogtl, ptr @ref_foge, ptr @ref_fogel, ptr @ref_folt, ptr @ref_foltl, ptr @ref_fole, ptr @ref_folel, ptr @ref_fone, ptr @ref_fonel, ptr @ref_ford, ptr @ref_fordl, ptr @ref_fueq, ptr @ref_fueql, ptr @ref_fugt, ptr @ref_fugtl, ptr @ref_fuge, ptr @ref_fugel, ptr @ref_fult, ptr @ref_fultl, ptr @ref_fule, ptr @ref_fulel, ptr @ref_fune, ptr @ref_funel, ptr @ref_funo, ptr @ref_funol]
@names = private constant [48 x ptr] [ptr @n0, ptr @n1, ptr @n2, ptr @n3, ptr @n4, ptr @n5, ptr @n6, ptr @n7, ptr @n8, ptr @n9, ptr @n10, ptr @n11, ptr @n12, ptr @n13, ptr @n14, ptr @n15, ptr @n16, ptr @n17, ptr @n18, ptr @n19, ptr @n20, ptr @n21, ptr @n22, ptr @n23, ptr @n24, ptr @n25, ptr @n26, ptr @n27, ptr @n28, ptr @n29, ptr @n30, ptr @n31, ptr @n32, ptr @n33, ptr @n34, ptr @n35, ptr @n36, ptr @n37, ptr @n38, ptr @n39, ptr @n40, ptr @n41, ptr @n42, ptr @n43, ptr @n44, ptr @n45, ptr @n46, ptr @n47]
@values = private constant [32 x i64] [i64 0, i64 1, i64 -1, i64 2, i64 -2, i64 126, i64 127, i64 128, i64 -127, i64 -128, i64 -129, i64 255, i64 32766, i64 32767, i64 32768, i64 -32767, i64 -32768, i64 -32769, i64 65535, i64 2147483646, i64 2147483647, i64 -2147483647, i64 -2147483648, i64 4294967295, i64 9223372036854775807, i64 -9223372036854775808, i64 -9223372036854775807, i64 6000, i64 -6000, i64 9187343241983295488, i64 4575657224621260800, i64 -36028794875674624]

; Edge pairs first, then 65536 pairs from a linear congruential generator.
define i64 @operand(i64 %k, i1 %second) {
  %edge = icmp ult i64 %k, 1024
  br i1 %edge, label %table, label %random
table:
  %i = udiv i64 %k, 32
  %j = urem i64 %k, 32
  %index = select i1 %second, i64 %j, i64 %i
  %p = getelementptr [32 x i64], ptr @values, i64 0, i64 %index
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
  %pours = getelementptr [48 x ptr], ptr @ours, i64 0, i64 %f
  %our = load ptr, ptr %pours
  %prefs = getelementptr [48 x ptr], ptr @refs, i64 0, i64 %f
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
  %more = icmp ult i64 %k.next, 66560
  br i1 %more, label %pair, label %function.next
fail:
  %pname = getelementptr [48 x ptr], ptr @names, i64 0, i64 %f
  %name = load ptr, ptr %pname
  call i32 @puts(ptr %name)
  br label %function.next
function.next:
  %failed = phi i32 [ 0, %pair.next ], [ 1, %fail ]
  %bad.next = add i32 %bad, %failed
  %f.next = add i64 %f, 1
  %done = icmp eq i64 %f.next, 48
  br i1 %done, label %exit, label %function
exit:
  ret i32 %bad.next
}
