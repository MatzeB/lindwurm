target datalayout = "e-m:e-i8:8:32-i16:16:32-i64:64-i128:128-n32:64-S128-Fn32"
target triple = "aarch64-unknown-linux-gnu"

; Calls each function of quad.ll and its llc copy (`ref_`) on pairs of
; edge values, infinities, NaN, signed zeros and a subnormal included, and
; reports each function whose result bits differ.

declare i32 @puts(ptr)
declare fp128 @arith(fp128, fp128)
declare fp128 @ref_arith(fp128, fp128)
declare fp128 @remainder(fp128, fp128)
declare fp128 @ref_remainder(fp128, fp128)
declare i32 @compares(fp128, fp128)
declare i32 @ref_compares(fp128, fp128)
declare double @to_double(fp128)
declare double @ref_to_double(fp128)
declare float @to_float(fp128)
declare float @ref_to_float(fp128)
declare i64 @to_integers(fp128)
declare i64 @ref_to_integers(fp128)
declare i64 @to_i64(fp128)
declare i64 @ref_to_i64(fp128)
declare i128 @to_i128(fp128)
declare i128 @ref_to_i128(fp128)
declare fp128 @magnitudes(fp128, fp128)
declare fp128 @ref_magnitudes(fp128, fp128)
declare fp128 @math(fp128, fp128)
declare fp128 @ref_math(fp128, fp128)
declare fp128 @join(i32, fp128)
declare fp128 @ref_join(i32, fp128)
declare fp128 @constants(i1)
declare fp128 @ref_constants(i1)
declare fp128 @calls_many(fp128)
declare fp128 @ref_calls_many(fp128)
declare fp128 @takes_pair(fp128, fp128)
declare fp128 @ref_takes_pair(fp128, fp128)
declare fp128 @from_double(double)
declare fp128 @ref_from_double(double)
declare fp128 @from_float(float)
declare fp128 @ref_from_float(float)
declare fp128 @from_integers(i32, i64, i128)
declare fp128 @ref_from_integers(i32, i64, i128)
declare fp128 @split_modf(fp128, ptr)
declare fp128 @ref_split_modf(fp128, ptr)
declare void @copy(ptr, ptr)
declare void @ref_copy(ptr, ptr)
declare fp128 @unaligned(ptr)
declare fp128 @ref_unaligned(ptr)
@values = private constant [9 x fp128] [fp128 0xL00000000000000003FFF800000000000, fp128 0xL0000000000000000C000200000000000, fp128 0xL00000000000000000000000000000000, fp128 0xL00000000000000008000000000000000, fp128 0xL00000000000000007FFF000000000000, fp128 0xL00000000000000007FFF800000000000, fp128 0xL0000000000000000403E000000000001, fp128 0xL00000000000000010000000000000000, fp128 0xL0000000000000000401C2A0000000000]
@n_arith = private constant [6 x i8] c"arith\00"
@n_remainder = private constant [10 x i8] c"remainder\00"
@n_compares = private constant [9 x i8] c"compares\00"
@n_to_double = private constant [10 x i8] c"to_double\00"
@n_to_float = private constant [9 x i8] c"to_float\00"
@n_to_integers = private constant [12 x i8] c"to_integers\00"
@n_to_i64 = private constant [7 x i8] c"to_i64\00"
@n_to_i128 = private constant [8 x i8] c"to_i128\00"
@n_magnitudes = private constant [11 x i8] c"magnitudes\00"
@n_math = private constant [5 x i8] c"math\00"
@n_join = private constant [5 x i8] c"join\00"
@n_constants = private constant [10 x i8] c"constants\00"
@n_calls_many = private constant [11 x i8] c"calls_many\00"
@n_takes_pair = private constant [11 x i8] c"takes_pair\00"
@n_from_double = private constant [12 x i8] c"from_double\00"
@n_from_float = private constant [11 x i8] c"from_float\00"
@n_from_integers = private constant [14 x i8] c"from_integers\00"
@n_split_modf = private constant [11 x i8] c"split_modf\00"
@n_copy = private constant [5 x i8] c"copy\00"
@n_unaligned = private constant [10 x i8] c"unaligned\00"

define internal i32 @check(i1 %same, ptr %name) {
  br i1 %same, label %ok, label %bad
ok:
  ret i32 0
bad:
  %p = call i32 @puts(ptr %name)
  ret i32 1
}

define i32 @main() {
entry:
  %sa = alloca [48 x i8], align 16
  %sb = alloca [48 x i8], align 16
  br label %outer
outer:
  %i = phi i64 [ 0, %entry ], [ %i.next, %outer.next ]
  %fails = phi i32 [ 0, %entry ], [ %fails.inner, %outer.next ]
  %pa = getelementptr [9 x fp128], ptr @values, i64 0, i64 %i
  %a = load fp128, ptr %pa
  br label %inner
inner:
  %j = phi i64 [ 0, %outer ], [ %j.next, %inner ]
  %f0 = phi i32 [ %fails, %outer ], [ %f20, %inner ]
  %pb = getelementptr [9 x fp128], ptr @values, i64 0, i64 %j
  %b = load fp128, ptr %pb
  %bd = fptrunc fp128 %b to double
  %bf = fptrunc fp128 %b to float
  %ji = trunc i64 %j to i32
  %jc = trunc i64 %j to i1
  %bi = bitcast fp128 %b to i128
  %bl = trunc i128 %bi to i64
  %bh = lshr i128 %bi, 64
  %bw = trunc i128 %bh to i32
  %r1 = call fp128 @arith(fp128 %a, fp128 %b)
  %e1 = call fp128 @ref_arith(fp128 %a, fp128 %b)
  %rb1 = bitcast fp128 %r1 to i128
  %eb1 = bitcast fp128 %e1 to i128
  %s1 = icmp eq i128 %rb1, %eb1
  %c1 = call i32 @check(i1 %s1, ptr @n_arith)
  %f1 = add i32 %f0, %c1
  %r2 = call fp128 @remainder(fp128 %a, fp128 %b)
  %e2 = call fp128 @ref_remainder(fp128 %a, fp128 %b)
  %rb2 = bitcast fp128 %r2 to i128
  %eb2 = bitcast fp128 %e2 to i128
  %s2 = icmp eq i128 %rb2, %eb2
  %c2 = call i32 @check(i1 %s2, ptr @n_remainder)
  %f2 = add i32 %f1, %c2
  %r3 = call i32 @compares(fp128 %a, fp128 %b)
  %e3 = call i32 @ref_compares(fp128 %a, fp128 %b)
  %s3 = icmp eq i32 %r3, %e3
  %c3 = call i32 @check(i1 %s3, ptr @n_compares)
  %f3 = add i32 %f2, %c3
  %r4 = call double @to_double(fp128 %b)
  %e4 = call double @ref_to_double(fp128 %b)
  %rb4 = bitcast double %r4 to i64
  %eb4 = bitcast double %e4 to i64
  %s4 = icmp eq i64 %rb4, %eb4
  %c4 = call i32 @check(i1 %s4, ptr @n_to_double)
  %f4 = add i32 %f3, %c4
  %r5 = call float @to_float(fp128 %b)
  %e5 = call float @ref_to_float(fp128 %b)
  %rb5 = bitcast float %r5 to i32
  %eb5 = bitcast float %e5 to i32
  %s5 = icmp eq i32 %rb5, %eb5
  %c5 = call i32 @check(i1 %s5, ptr @n_to_float)
  %f5 = add i32 %f4, %c5
  %r6 = call i64 @to_integers(fp128 %b)
  %e6 = call i64 @ref_to_integers(fp128 %b)
  %s6 = icmp eq i64 %r6, %e6
  %c6 = call i32 @check(i1 %s6, ptr @n_to_integers)
  %f6 = add i32 %f5, %c6
  %r7 = call i64 @to_i64(fp128 %b)
  %e7 = call i64 @ref_to_i64(fp128 %b)
  %s7 = icmp eq i64 %r7, %e7
  %c7 = call i32 @check(i1 %s7, ptr @n_to_i64)
  %f7 = add i32 %f6, %c7
  %r8 = call i128 @to_i128(fp128 %b)
  %e8 = call i128 @ref_to_i128(fp128 %b)
  %s8 = icmp eq i128 %r8, %e8
  %c8 = call i32 @check(i1 %s8, ptr @n_to_i128)
  %f8 = add i32 %f7, %c8
  %r9 = call fp128 @magnitudes(fp128 %a, fp128 %b)
  %e9 = call fp128 @ref_magnitudes(fp128 %a, fp128 %b)
  %rb9 = bitcast fp128 %r9 to i128
  %eb9 = bitcast fp128 %e9 to i128
  %s9 = icmp eq i128 %rb9, %eb9
  %c9 = call i32 @check(i1 %s9, ptr @n_magnitudes)
  %f9 = add i32 %f8, %c9
  %r10 = call fp128 @math(fp128 %a, fp128 %b)
  %e10 = call fp128 @ref_math(fp128 %a, fp128 %b)
  %rb10 = bitcast fp128 %r10 to i128
  %eb10 = bitcast fp128 %e10 to i128
  %s10 = icmp eq i128 %rb10, %eb10
  %c10 = call i32 @check(i1 %s10, ptr @n_math)
  %f10 = add i32 %f9, %c10
  %r11 = call fp128 @join(i32 %ji, fp128 %a)
  %e11 = call fp128 @ref_join(i32 %ji, fp128 %a)
  %rb11 = bitcast fp128 %r11 to i128
  %eb11 = bitcast fp128 %e11 to i128
  %s11 = icmp eq i128 %rb11, %eb11
  %c11 = call i32 @check(i1 %s11, ptr @n_join)
  %f11 = add i32 %f10, %c11
  %r12 = call fp128 @constants(i1 %jc)
  %e12 = call fp128 @ref_constants(i1 %jc)
  %rb12 = bitcast fp128 %r12 to i128
  %eb12 = bitcast fp128 %e12 to i128
  %s12 = icmp eq i128 %rb12, %eb12
  %c12 = call i32 @check(i1 %s12, ptr @n_constants)
  %f12 = add i32 %f11, %c12
  %r13 = call fp128 @calls_many(fp128 %b)
  %e13 = call fp128 @ref_calls_many(fp128 %b)
  %rb13 = bitcast fp128 %r13 to i128
  %eb13 = bitcast fp128 %e13 to i128
  %s13 = icmp eq i128 %rb13, %eb13
  %c13 = call i32 @check(i1 %s13, ptr @n_calls_many)
  %f13 = add i32 %f12, %c13
  %r14 = call fp128 @takes_pair(fp128 %a, fp128 %b)
  %e14 = call fp128 @ref_takes_pair(fp128 %a, fp128 %b)
  %rb14 = bitcast fp128 %r14 to i128
  %eb14 = bitcast fp128 %e14 to i128
  %s14 = icmp eq i128 %rb14, %eb14
  %c14 = call i32 @check(i1 %s14, ptr @n_takes_pair)
  %f14 = add i32 %f13, %c14
  %r15 = call fp128 @from_double(double %bd)
  %e15 = call fp128 @ref_from_double(double %bd)
  %rb15 = bitcast fp128 %r15 to i128
  %eb15 = bitcast fp128 %e15 to i128
  %s15 = icmp eq i128 %rb15, %eb15
  %c15 = call i32 @check(i1 %s15, ptr @n_from_double)
  %f15 = add i32 %f14, %c15
  %r16 = call fp128 @from_float(float %bf)
  %e16 = call fp128 @ref_from_float(float %bf)
  %rb16 = bitcast fp128 %r16 to i128
  %eb16 = bitcast fp128 %e16 to i128
  %s16 = icmp eq i128 %rb16, %eb16
  %c16 = call i32 @check(i1 %s16, ptr @n_from_float)
  %f16 = add i32 %f15, %c16
  %r17 = call fp128 @from_integers(i32 %bw, i64 %bl, i128 %bi)
  %e17 = call fp128 @ref_from_integers(i32 %bw, i64 %bl, i128 %bi)
  %rb17 = bitcast fp128 %r17 to i128
  %eb17 = bitcast fp128 %e17 to i128
  %s17 = icmp eq i128 %rb17, %eb17
  %c17 = call i32 @check(i1 %s17, ptr @n_from_integers)
  %f17 = add i32 %f16, %c17
  call void @llvm.memset.p0.i64(ptr %sa, i8 0, i64 48, i1 false)
  call void @llvm.memset.p0.i64(ptr %sb, i8 0, i64 48, i1 false)
  %r18 = call fp128 @split_modf(fp128 %b, ptr %sa)
  %e18 = call fp128 @ref_split_modf(fp128 %b, ptr %sb)
  %ma18 = load i128, ptr %sa
  %mb18 = load i128, ptr %sb
  %sm18 = icmp eq i128 %ma18, %mb18
  %rb18 = bitcast fp128 %r18 to i128
  %eb18 = bitcast fp128 %e18 to i128
  %sr18 = icmp eq i128 %rb18, %eb18
  %s18 = and i1 %sm18, %sr18
  %c18 = call i32 @check(i1 %s18, ptr @n_split_modf)
  %f18 = add i32 %f17, %c18
  call void @llvm.memset.p0.i64(ptr %sa, i8 0, i64 48, i1 false)
  call void @llvm.memset.p0.i64(ptr %sb, i8 0, i64 48, i1 false)
  %sa16_19 = getelementptr i8, ptr %sa, i64 16
  %sb16_19 = getelementptr i8, ptr %sb, i64 16
  store fp128 %b, ptr %sa16_19
  store fp128 %b, ptr %sb16_19
  call void @copy(ptr %sa, ptr %sa16_19)
  call void @ref_copy(ptr %sb, ptr %sb16_19)
  %ma19 = load i128, ptr %sa
  %mb19 = load i128, ptr %sb
  %s19 = icmp eq i128 %ma19, %mb19
  %c19 = call i32 @check(i1 %s19, ptr @n_copy)
  %f19 = add i32 %f18, %c19
  %sa1_20 = getelementptr i8, ptr %sa, i64 1
  store fp128 %b, ptr %sa1_20, align 1
  %r20 = call fp128 @unaligned(ptr %sa)
  %e20 = call fp128 @ref_unaligned(ptr %sa)
  %rb20 = bitcast fp128 %r20 to i128
  %eb20 = bitcast fp128 %e20 to i128
  %s20 = icmp eq i128 %rb20, %eb20
  %c20 = call i32 @check(i1 %s20, ptr @n_unaligned)
  %f20 = add i32 %f19, %c20
  %j.next = add i64 %j, 1
  %j.done = icmp eq i64 %j.next, 9
  br i1 %j.done, label %outer.next, label %inner
outer.next:
  %fails.inner = phi i32 [ %f20, %inner ]
  %i.next = add i64 %i, 1
  %i.done = icmp eq i64 %i.next, 9
  br i1 %i.done, label %exit, label %outer
exit:
  ret i32 %fails.inner
}
