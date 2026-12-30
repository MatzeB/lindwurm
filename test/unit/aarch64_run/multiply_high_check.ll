target datalayout = "e-m:e-p270:32:32-p271:32:32-p272:64:64-i8:8:32-i16:16:32-i64:64-i128:128-n32:64-S128-Fn32"
target triple = "aarch64-unknown-linux-gnu"

declare i32 @puts(ptr)
declare i128 @mul_i128(i128, i128)
declare i128 @mul_i128_constant(i128)
declare void @mul_i256(ptr, ptr, ptr)
declare i64 @umulh(i64, i64)
declare i64 @smulh(i64, i64)
declare i64 @mixed_high(i64, i64)
declare i128 @smul_wide(i64, i64)
declare i128 @umul_wide(i64, i64)
declare void @mul_i96(ptr, ptr, ptr)

declare i128 @ref_mul_i128(i128, i128)
declare i128 @ref_mul_i128_constant(i128)
declare void @ref_mul_i256(ptr, ptr, ptr)
declare i64 @ref_umulh(i64, i64)
declare i64 @ref_smulh(i64, i64)
declare i64 @ref_mixed_high(i64, i64)
declare i128 @ref_smul_wide(i64, i64)
declare i128 @ref_umul_wide(i64, i64)
declare void @ref_mul_i96(ptr, ptr, ptr)

@name = private constant [8 x i8] c"product\00"
@values = private constant [6 x i64] [i64 0, i64 1, i64 -1, i64 -9223372036854775808, i64 9223372036854775807, i64 -6148914691236517206]

define i32 @main() {
entry:
  %m1 = alloca i256
  %m2 = alloca i256
  %m3 = alloca i256
  %m4 = alloca i256
  br label %outer
outer:
  %i = phi i64 [ 0, %entry ], [ %i.next, %outer.next ]
  %bad.o = phi i32 [ 0, %entry ], [ %bad.i.end, %outer.next ]
  %pa = getelementptr [6 x i64], ptr @values, i64 0, i64 %i
  %a = load i64, ptr %pa
  br label %inner
inner:
  %j = phi i64 [ 0, %outer ], [ %j.next, %inner ]
  %bad = phi i32 [ %bad.o, %outer ], [ %bad.next, %inner ]
  %pb = getelementptr [6 x i64], ptr @values, i64 0, i64 %j
  %b = load i64, ptr %pb
  %b2 = xor i64 %b, 12345678901
  %wa0 = zext i64 %a to i128
  %wa1 = zext i64 %b2 to i128
  %wa2 = shl i128 %wa1, 64
  %wa = or i128 %wa0, %wa2
  %wb0 = zext i64 %b to i128
  %wb1 = zext i64 %a to i128
  %wb2 = shl i128 %wb1, 64
  %wb = or i128 %wb2, %wb0
  %c1 = call i128 @mul_i128(i128 %wa, i128 %wb)
  %r1 = call i128 @ref_mul_i128(i128 %wa, i128 %wb)
  %k1 = icmp eq i128 %c1, %r1
  %c2 = call i128 @mul_i128_constant(i128 %wa)
  %r2 = call i128 @ref_mul_i128_constant(i128 %wa)
  %k2 = icmp eq i128 %c2, %r2
  %xa = zext i128 %wa to i256
  %xb = zext i128 %wb to i256
  %xs = shl i256 %xb, 100
  %xa2 = or i256 %xa, %xs
  store i256 %xa2, ptr %m1
  store i256 %xs, ptr %m2
  call void @mul_i256(ptr %m3, ptr %m1, ptr %m2)
  call void @ref_mul_i256(ptr %m4, ptr %m1, ptr %m2)
  %c3 = load i256, ptr %m3
  %r3 = load i256, ptr %m4
  %k3 = icmp eq i256 %c3, %r3
  %c4 = call i64 @umulh(i64 %a, i64 %b)
  %r4 = call i64 @ref_umulh(i64 %a, i64 %b)
  %k4 = icmp eq i64 %c4, %r4
  %c5 = call i64 @smulh(i64 %a, i64 %b)
  %r5 = call i64 @ref_smulh(i64 %a, i64 %b)
  %k5 = icmp eq i64 %c5, %r5
  %c6 = call i64 @mixed_high(i64 %a, i64 %b)
  %r6 = call i64 @ref_mixed_high(i64 %a, i64 %b)
  %k6 = icmp eq i64 %c6, %r6
  %c7 = call i128 @smul_wide(i64 %a, i64 %b)
  %r7 = call i128 @ref_smul_wide(i64 %a, i64 %b)
  %k7 = icmp eq i128 %c7, %r7
  %c8 = call i128 @umul_wide(i64 %a, i64 %b)
  %r8 = call i128 @ref_umul_wide(i64 %a, i64 %b)
  %k8 = icmp eq i128 %c8, %r8
  %ya = trunc i128 %wa to i96
  %yb = trunc i128 %wb to i96
  store i96 %ya, ptr %m1
  store i96 %yb, ptr %m2
  call void @mul_i96(ptr %m3, ptr %m1, ptr %m2)
  call void @ref_mul_i96(ptr %m4, ptr %m1, ptr %m2)
  %c9 = load i96, ptr %m3
  %r9 = load i96, ptr %m4
  %k9 = icmp eq i96 %c9, %r9
  %a1 = and i1 %k1, %k2
  %a2 = and i1 %a1, %k3
  %a3 = and i1 %a2, %k4
  %a4 = and i1 %a3, %k5
  %a5 = and i1 %a4, %k6
  %a6 = and i1 %a5, %k7
  %a7 = and i1 %a6, %k8
  %ok = and i1 %a7, %k9
  %fail = zext i1 %ok to i32
  %miss = xor i32 %fail, 1
  %bad.next = add i32 %bad, %miss
  %j.next = add i64 %j, 1
  %j.done = icmp eq i64 %j.next, 6
  br i1 %j.done, label %outer.next, label %inner
outer.next:
  %bad.i.end = phi i32 [ %bad.next, %inner ]
  %i.next = add i64 %i, 1
  %i.done = icmp eq i64 %i.next, 6
  br i1 %i.done, label %end, label %outer
end:
  %some = icmp ne i32 %bad.i.end, 0
  br i1 %some, label %report, label %done
report:
  call i32 @puts(ptr @name)
  br label %done
done:
  ret i32 %bad.i.end
}
