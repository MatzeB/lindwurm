target triple = "x86_64-unknown-linux-gnu"
target datalayout = "e-m:e-p270:32:32-p271:32:32-p272:64:64-i64:64-i128:128-f80:128-n8:16:32:64-S128"

; Literal oracle: the expected remainders are constants.
@x32 = private constant [19 x i32] [i32 0, i32 1, i32 254, i32 255, i32 256, i32 300, i32 509, i32 510, i32 511, i32 65534, i32 65535, i32 65536, i32 131071, i32 2147483647, i32 -2147483648, i32 -2, i32 -1, i32 1000000007, i32 123456789]
@byte32 = private constant [19 x i8] [i8 0, i8 1, i8 254, i8 0, i8 1, i8 45, i8 254, i8 0, i8 1, i8 254, i8 0, i8 1, i8 1, i8 127, i8 128, i8 254, i8 0, i8 167, i8 69]
@half32 = private constant [19 x i16] [i16 0, i16 1, i16 254, i16 255, i16 256, i16 300, i16 509, i16 510, i16 511, i16 65534, i16 0, i16 1, i16 1, i16 32767, i16 32768, i16 65534, i16 0, i16 1442, i16 54384]
@x64 = private constant [24 x i64] [i64 0, i64 1, i64 254, i64 255, i64 256, i64 300, i64 509, i64 510, i64 511, i64 65534, i64 65535, i64 65536, i64 131071, i64 2147483647, i64 2147483648, i64 4294967294, i64 4294967295, i64 1000000007, i64 123456789, i64 1099511627779, i64 9223372036854775807, i64 -9223372036854775808, i64 -1, i64 1311768467463790320]
@byte64 = private constant [24 x i8] [i8 0, i8 1, i8 254, i8 0, i8 1, i8 45, i8 254, i8 0, i8 1, i8 254, i8 0, i8 1, i8 1, i8 127, i8 128, i8 254, i8 0, i8 167, i8 69, i8 4, i8 127, i8 128, i8 0, i8 60]
@stored = global [600 x i8] zeroinitializer, align 16
@name.remainder_byte = private constant [15 x i8] c"remainder_byte\00"
@name.remainder_byte_extended = private constant [24 x i8] c"remainder_byte_extended\00"
@name.remainder_half = private constant [15 x i8] c"remainder_half\00"
@name.remainder_byte64 = private constant [17 x i8] c"remainder_byte64\00"
@name.store_remainders = private constant [17 x i8] c"store_remainders\00"

declare void @store_remainders(ptr, i64)
declare i8 @remainder_byte(i32)
declare i32 @remainder_byte_extended(i32)
declare i16 @remainder_half(i32)
declare i8 @remainder_byte64(i64)
declare i32 @puts(ptr)

define i32 @check(i1 %ok, ptr %name) {
entry:
  br i1 %ok, label %pass, label %fail
fail:
  call i32 @puts(ptr %name)
  ret i32 1
pass:
  ret i32 0
}

define i32 @main() {
entry:
  br label %loop32

loop32:
  %i = phi i64 [ 0, %entry ], [ %inext, %loop32 ]
  %f32 = phi i32 [ 0, %entry ], [ %f32next, %loop32 ]
  %xp = getelementptr [19 x i32], ptr @x32, i64 0, i64 %i
  %x = load i32, ptr %xp
  %bp = getelementptr [19 x i8], ptr @byte32, i64 0, i64 %i
  %bexp = load i8, ptr %bp
  %hp = getelementptr [19 x i16], ptr @half32, i64 0, i64 %i
  %hexp = load i16, ptr %hp
  %b = call i8 @remainder_byte(i32 %x)
  %bok = icmp eq i8 %b, %bexp
  %c1 = call i32 @check(i1 %bok, ptr @name.remainder_byte)
  %e = call i32 @remainder_byte_extended(i32 %x)
  %eexp = zext i8 %bexp to i32
  %eok = icmp eq i32 %e, %eexp
  %c2 = call i32 @check(i1 %eok, ptr @name.remainder_byte_extended)
  %h = call i16 @remainder_half(i32 %x)
  %hok = icmp eq i16 %h, %hexp
  %c3 = call i32 @check(i1 %hok, ptr @name.remainder_half)
  %s1 = add i32 %f32, %c1
  %s2 = add i32 %s1, %c2
  %f32next = add i32 %s2, %c3
  %inext = add i64 %i, 1
  %more32 = icmp ult i64 %inext, 19
  br i1 %more32, label %loop32, label %start64

start64:
  br label %loop64

loop64:
  %j = phi i64 [ 0, %start64 ], [ %jnext, %loop64 ]
  %f64 = phi i32 [ %f32next, %start64 ], [ %f64next, %loop64 ]
  %yp = getelementptr [24 x i64], ptr @x64, i64 0, i64 %j
  %y = load i64, ptr %yp
  %cp = getelementptr [24 x i8], ptr @byte64, i64 0, i64 %j
  %cexp = load i8, ptr %cp
  %c = call i8 @remainder_byte64(i64 %y)
  %cok = icmp eq i8 %c, %cexp
  %c4 = call i32 @check(i1 %cok, ptr @name.remainder_byte64)
  %f64next = add i32 %f64, %c4
  %jnext = add i64 %j, 1
  %more64 = icmp ult i64 %jnext, 24
  br i1 %more64, label %loop64, label %stores

stores:
  call void @store_remainders(ptr @stored, i64 600)
  br label %loopst

loopst:
  %k = phi i64 [ 0, %stores ], [ %knext, %loopst ]
  %bad = phi i32 [ 0, %stores ], [ %badnext, %loopst ]
  %sp = getelementptr [600 x i8], ptr @stored, i64 0, i64 %k
  %sv = load i8, ptr %sp
  ; k % 255 for k < 600, without a remainder: subtract 255 while possible.
  %ge1 = icmp uge i64 %k, 255
  %k1 = sub i64 %k, 255
  %m1 = select i1 %ge1, i64 %k1, i64 %k
  %ge2 = icmp uge i64 %m1, 255
  %k2 = sub i64 %m1, 255
  %m2 = select i1 %ge2, i64 %k2, i64 %m1
  %sexp = trunc i64 %m2 to i8
  %sok = icmp eq i8 %sv, %sexp
  %sbad = zext i1 %sok to i32
  %snot = xor i32 %sbad, 1
  %badnext = or i32 %bad, %snot
  %knext = add i64 %k, 1
  %morest = icmp ult i64 %knext, 600
  br i1 %morest, label %loopst, label %finish

finish:
  %stok = icmp eq i32 %badnext, 0
  %c5 = call i32 @check(i1 %stok, ptr @name.store_remainders)
  %total = add i32 %f64next, %c5
  ret i32 %total
}
