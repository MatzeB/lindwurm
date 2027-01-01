; Checks integer_load_splats.ll: every lane holds the value read, the
; read comes before a store to the same place, and the scalar is kept.
target triple = "x86_64-unknown-linux-gnu"
target datalayout = "e-m:e-p270:32:32-p271:32:32-p272:64:64-i64:64-i128:128-f80:128-n8:16:32:64-S128"

declare i32 @puts(ptr)
@source = private global [8 x i8] c"\81\92\A3\B4\C5\D6\E7\F8"
@out = private global [64 x i8] zeroinitializer
@wide = private global [64 x i8] zeroinitializer

define void @check(ptr %failures, ptr %name, i1 %ok) {
  br i1 %ok, label %done, label %fail
fail:
  call i32 @puts(ptr %name)
  %f = load i32, ptr %failures
  %g = add i32 %f, 1
  store i32 %g, ptr %failures
  br label %done
done:
  ret void
}

declare void @xmm_i8(ptr, ptr)
@name_xmm_i8 = private constant [7 x i8] c"xmm_i8\00"
declare void @ymm_i8(ptr, ptr)
@name_ymm_i8 = private constant [7 x i8] c"ymm_i8\00"
declare void @xmm_i16(ptr, ptr)
@name_xmm_i16 = private constant [8 x i8] c"xmm_i16\00"
declare void @ymm_i16(ptr, ptr)
@name_ymm_i16 = private constant [8 x i8] c"ymm_i16\00"
declare void @xmm_i32(ptr, ptr)
@name_xmm_i32 = private constant [8 x i8] c"xmm_i32\00"
declare void @ymm_i32(ptr, ptr)
@name_ymm_i32 = private constant [8 x i8] c"ymm_i32\00"
declare void @xmm_i64(ptr, ptr)
@name_xmm_i64 = private constant [8 x i8] c"xmm_i64\00"
declare void @ymm_i64(ptr, ptr)
@name_ymm_i64 = private constant [8 x i8] c"ymm_i64\00"
declare void @avx_xmm_i32(ptr, ptr)
@name_avx_xmm_i32 = private constant [12 x i8] c"avx_xmm_i32\00"
declare void @avx_ymm_i32(ptr, ptr)
@name_avx_ymm_i32 = private constant [12 x i8] c"avx_ymm_i32\00"
declare void @avx_xmm_i64(ptr, ptr)
@name_avx_xmm_i64 = private constant [12 x i8] c"avx_xmm_i64\00"
declare void @avx_ymm_i64(ptr, ptr)
@name_avx_ymm_i64 = private constant [12 x i8] c"avx_ymm_i64\00"
declare void @avx_xmm_i8(ptr, ptr)
@name_avx_xmm_i8 = private constant [11 x i8] c"avx_xmm_i8\00"
declare void @avx_xmm_i16(ptr, ptr)
@name_avx_xmm_i16 = private constant [12 x i8] c"avx_xmm_i16\00"
declare void @short_i32(ptr, ptr)
@name_short_i32 = private constant [10 x i8] c"short_i32\00"
declare void @sse_i64(ptr, ptr)
@name_sse_i64 = private constant [8 x i8] c"sse_i64\00"
declare void @sse_i32(ptr, ptr)
@name_sse_i32 = private constant [8 x i8] c"sse_i32\00"
declare void @evex_i64(ptr, ptr)
@name_evex_i64 = private constant [9 x i8] c"evex_i64\00"
declare void @evex_ymm_i32(ptr, ptr)
@name_evex_ymm_i32 = private constant [13 x i8] c"evex_ymm_i32\00"
@name_scalar_too = private constant [11 x i8] c"scalar_too\00"
@name_volatile_i64 = private constant [13 x i8] c"volatile_i64\00"
@name_alias_i64 = private constant [10 x i8] c"alias_i64\00"
@name_both_widths = private constant [12 x i8] c"both_widths\00"
declare i32 @scalar_too(ptr, ptr)
declare void @volatile_i64(ptr, ptr)
declare void @alias_i64(ptr, ptr, ptr)
declare void @both_widths(ptr, ptr, ptr)

define i32 @main() {
  %failures = alloca i32
  store i32 0, ptr %failures
  call void @xmm_i8(ptr @source, ptr @out)
  %want0 = load i8, ptr @source, align 1
  %c0_p0 = getelementptr i8, ptr @out, i64 0
  %c0_l0 = load i8, ptr %c0_p0, align 1
  %c0_e0 = icmp eq i8 %c0_l0, %want0
  %c0_a0 = and i1 true, %c0_e0
  %c0_p1 = getelementptr i8, ptr @out, i64 1
  %c0_l1 = load i8, ptr %c0_p1, align 1
  %c0_e1 = icmp eq i8 %c0_l1, %want0
  %c0_a1 = and i1 %c0_a0, %c0_e1
  %c0_p2 = getelementptr i8, ptr @out, i64 2
  %c0_l2 = load i8, ptr %c0_p2, align 1
  %c0_e2 = icmp eq i8 %c0_l2, %want0
  %c0_a2 = and i1 %c0_a1, %c0_e2
  %c0_p3 = getelementptr i8, ptr @out, i64 3
  %c0_l3 = load i8, ptr %c0_p3, align 1
  %c0_e3 = icmp eq i8 %c0_l3, %want0
  %c0_a3 = and i1 %c0_a2, %c0_e3
  %c0_p4 = getelementptr i8, ptr @out, i64 4
  %c0_l4 = load i8, ptr %c0_p4, align 1
  %c0_e4 = icmp eq i8 %c0_l4, %want0
  %c0_a4 = and i1 %c0_a3, %c0_e4
  %c0_p5 = getelementptr i8, ptr @out, i64 5
  %c0_l5 = load i8, ptr %c0_p5, align 1
  %c0_e5 = icmp eq i8 %c0_l5, %want0
  %c0_a5 = and i1 %c0_a4, %c0_e5
  %c0_p6 = getelementptr i8, ptr @out, i64 6
  %c0_l6 = load i8, ptr %c0_p6, align 1
  %c0_e6 = icmp eq i8 %c0_l6, %want0
  %c0_a6 = and i1 %c0_a5, %c0_e6
  %c0_p7 = getelementptr i8, ptr @out, i64 7
  %c0_l7 = load i8, ptr %c0_p7, align 1
  %c0_e7 = icmp eq i8 %c0_l7, %want0
  %c0_a7 = and i1 %c0_a6, %c0_e7
  %c0_p8 = getelementptr i8, ptr @out, i64 8
  %c0_l8 = load i8, ptr %c0_p8, align 1
  %c0_e8 = icmp eq i8 %c0_l8, %want0
  %c0_a8 = and i1 %c0_a7, %c0_e8
  %c0_p9 = getelementptr i8, ptr @out, i64 9
  %c0_l9 = load i8, ptr %c0_p9, align 1
  %c0_e9 = icmp eq i8 %c0_l9, %want0
  %c0_a9 = and i1 %c0_a8, %c0_e9
  %c0_p10 = getelementptr i8, ptr @out, i64 10
  %c0_l10 = load i8, ptr %c0_p10, align 1
  %c0_e10 = icmp eq i8 %c0_l10, %want0
  %c0_a10 = and i1 %c0_a9, %c0_e10
  %c0_p11 = getelementptr i8, ptr @out, i64 11
  %c0_l11 = load i8, ptr %c0_p11, align 1
  %c0_e11 = icmp eq i8 %c0_l11, %want0
  %c0_a11 = and i1 %c0_a10, %c0_e11
  %c0_p12 = getelementptr i8, ptr @out, i64 12
  %c0_l12 = load i8, ptr %c0_p12, align 1
  %c0_e12 = icmp eq i8 %c0_l12, %want0
  %c0_a12 = and i1 %c0_a11, %c0_e12
  %c0_p13 = getelementptr i8, ptr @out, i64 13
  %c0_l13 = load i8, ptr %c0_p13, align 1
  %c0_e13 = icmp eq i8 %c0_l13, %want0
  %c0_a13 = and i1 %c0_a12, %c0_e13
  %c0_p14 = getelementptr i8, ptr @out, i64 14
  %c0_l14 = load i8, ptr %c0_p14, align 1
  %c0_e14 = icmp eq i8 %c0_l14, %want0
  %c0_a14 = and i1 %c0_a13, %c0_e14
  %c0_p15 = getelementptr i8, ptr @out, i64 15
  %c0_l15 = load i8, ptr %c0_p15, align 1
  %c0_e15 = icmp eq i8 %c0_l15, %want0
  %c0_a15 = and i1 %c0_a14, %c0_e15
  call void @check(ptr %failures, ptr @name_xmm_i8, i1 %c0_a15)
  call void @ymm_i8(ptr @source, ptr @out)
  %want1 = load i8, ptr @source, align 1
  %c1_p0 = getelementptr i8, ptr @out, i64 0
  %c1_l0 = load i8, ptr %c1_p0, align 1
  %c1_e0 = icmp eq i8 %c1_l0, %want1
  %c1_a0 = and i1 true, %c1_e0
  %c1_p1 = getelementptr i8, ptr @out, i64 1
  %c1_l1 = load i8, ptr %c1_p1, align 1
  %c1_e1 = icmp eq i8 %c1_l1, %want1
  %c1_a1 = and i1 %c1_a0, %c1_e1
  %c1_p2 = getelementptr i8, ptr @out, i64 2
  %c1_l2 = load i8, ptr %c1_p2, align 1
  %c1_e2 = icmp eq i8 %c1_l2, %want1
  %c1_a2 = and i1 %c1_a1, %c1_e2
  %c1_p3 = getelementptr i8, ptr @out, i64 3
  %c1_l3 = load i8, ptr %c1_p3, align 1
  %c1_e3 = icmp eq i8 %c1_l3, %want1
  %c1_a3 = and i1 %c1_a2, %c1_e3
  %c1_p4 = getelementptr i8, ptr @out, i64 4
  %c1_l4 = load i8, ptr %c1_p4, align 1
  %c1_e4 = icmp eq i8 %c1_l4, %want1
  %c1_a4 = and i1 %c1_a3, %c1_e4
  %c1_p5 = getelementptr i8, ptr @out, i64 5
  %c1_l5 = load i8, ptr %c1_p5, align 1
  %c1_e5 = icmp eq i8 %c1_l5, %want1
  %c1_a5 = and i1 %c1_a4, %c1_e5
  %c1_p6 = getelementptr i8, ptr @out, i64 6
  %c1_l6 = load i8, ptr %c1_p6, align 1
  %c1_e6 = icmp eq i8 %c1_l6, %want1
  %c1_a6 = and i1 %c1_a5, %c1_e6
  %c1_p7 = getelementptr i8, ptr @out, i64 7
  %c1_l7 = load i8, ptr %c1_p7, align 1
  %c1_e7 = icmp eq i8 %c1_l7, %want1
  %c1_a7 = and i1 %c1_a6, %c1_e7
  %c1_p8 = getelementptr i8, ptr @out, i64 8
  %c1_l8 = load i8, ptr %c1_p8, align 1
  %c1_e8 = icmp eq i8 %c1_l8, %want1
  %c1_a8 = and i1 %c1_a7, %c1_e8
  %c1_p9 = getelementptr i8, ptr @out, i64 9
  %c1_l9 = load i8, ptr %c1_p9, align 1
  %c1_e9 = icmp eq i8 %c1_l9, %want1
  %c1_a9 = and i1 %c1_a8, %c1_e9
  %c1_p10 = getelementptr i8, ptr @out, i64 10
  %c1_l10 = load i8, ptr %c1_p10, align 1
  %c1_e10 = icmp eq i8 %c1_l10, %want1
  %c1_a10 = and i1 %c1_a9, %c1_e10
  %c1_p11 = getelementptr i8, ptr @out, i64 11
  %c1_l11 = load i8, ptr %c1_p11, align 1
  %c1_e11 = icmp eq i8 %c1_l11, %want1
  %c1_a11 = and i1 %c1_a10, %c1_e11
  %c1_p12 = getelementptr i8, ptr @out, i64 12
  %c1_l12 = load i8, ptr %c1_p12, align 1
  %c1_e12 = icmp eq i8 %c1_l12, %want1
  %c1_a12 = and i1 %c1_a11, %c1_e12
  %c1_p13 = getelementptr i8, ptr @out, i64 13
  %c1_l13 = load i8, ptr %c1_p13, align 1
  %c1_e13 = icmp eq i8 %c1_l13, %want1
  %c1_a13 = and i1 %c1_a12, %c1_e13
  %c1_p14 = getelementptr i8, ptr @out, i64 14
  %c1_l14 = load i8, ptr %c1_p14, align 1
  %c1_e14 = icmp eq i8 %c1_l14, %want1
  %c1_a14 = and i1 %c1_a13, %c1_e14
  %c1_p15 = getelementptr i8, ptr @out, i64 15
  %c1_l15 = load i8, ptr %c1_p15, align 1
  %c1_e15 = icmp eq i8 %c1_l15, %want1
  %c1_a15 = and i1 %c1_a14, %c1_e15
  %c1_p16 = getelementptr i8, ptr @out, i64 16
  %c1_l16 = load i8, ptr %c1_p16, align 1
  %c1_e16 = icmp eq i8 %c1_l16, %want1
  %c1_a16 = and i1 %c1_a15, %c1_e16
  %c1_p17 = getelementptr i8, ptr @out, i64 17
  %c1_l17 = load i8, ptr %c1_p17, align 1
  %c1_e17 = icmp eq i8 %c1_l17, %want1
  %c1_a17 = and i1 %c1_a16, %c1_e17
  %c1_p18 = getelementptr i8, ptr @out, i64 18
  %c1_l18 = load i8, ptr %c1_p18, align 1
  %c1_e18 = icmp eq i8 %c1_l18, %want1
  %c1_a18 = and i1 %c1_a17, %c1_e18
  %c1_p19 = getelementptr i8, ptr @out, i64 19
  %c1_l19 = load i8, ptr %c1_p19, align 1
  %c1_e19 = icmp eq i8 %c1_l19, %want1
  %c1_a19 = and i1 %c1_a18, %c1_e19
  %c1_p20 = getelementptr i8, ptr @out, i64 20
  %c1_l20 = load i8, ptr %c1_p20, align 1
  %c1_e20 = icmp eq i8 %c1_l20, %want1
  %c1_a20 = and i1 %c1_a19, %c1_e20
  %c1_p21 = getelementptr i8, ptr @out, i64 21
  %c1_l21 = load i8, ptr %c1_p21, align 1
  %c1_e21 = icmp eq i8 %c1_l21, %want1
  %c1_a21 = and i1 %c1_a20, %c1_e21
  %c1_p22 = getelementptr i8, ptr @out, i64 22
  %c1_l22 = load i8, ptr %c1_p22, align 1
  %c1_e22 = icmp eq i8 %c1_l22, %want1
  %c1_a22 = and i1 %c1_a21, %c1_e22
  %c1_p23 = getelementptr i8, ptr @out, i64 23
  %c1_l23 = load i8, ptr %c1_p23, align 1
  %c1_e23 = icmp eq i8 %c1_l23, %want1
  %c1_a23 = and i1 %c1_a22, %c1_e23
  %c1_p24 = getelementptr i8, ptr @out, i64 24
  %c1_l24 = load i8, ptr %c1_p24, align 1
  %c1_e24 = icmp eq i8 %c1_l24, %want1
  %c1_a24 = and i1 %c1_a23, %c1_e24
  %c1_p25 = getelementptr i8, ptr @out, i64 25
  %c1_l25 = load i8, ptr %c1_p25, align 1
  %c1_e25 = icmp eq i8 %c1_l25, %want1
  %c1_a25 = and i1 %c1_a24, %c1_e25
  %c1_p26 = getelementptr i8, ptr @out, i64 26
  %c1_l26 = load i8, ptr %c1_p26, align 1
  %c1_e26 = icmp eq i8 %c1_l26, %want1
  %c1_a26 = and i1 %c1_a25, %c1_e26
  %c1_p27 = getelementptr i8, ptr @out, i64 27
  %c1_l27 = load i8, ptr %c1_p27, align 1
  %c1_e27 = icmp eq i8 %c1_l27, %want1
  %c1_a27 = and i1 %c1_a26, %c1_e27
  %c1_p28 = getelementptr i8, ptr @out, i64 28
  %c1_l28 = load i8, ptr %c1_p28, align 1
  %c1_e28 = icmp eq i8 %c1_l28, %want1
  %c1_a28 = and i1 %c1_a27, %c1_e28
  %c1_p29 = getelementptr i8, ptr @out, i64 29
  %c1_l29 = load i8, ptr %c1_p29, align 1
  %c1_e29 = icmp eq i8 %c1_l29, %want1
  %c1_a29 = and i1 %c1_a28, %c1_e29
  %c1_p30 = getelementptr i8, ptr @out, i64 30
  %c1_l30 = load i8, ptr %c1_p30, align 1
  %c1_e30 = icmp eq i8 %c1_l30, %want1
  %c1_a30 = and i1 %c1_a29, %c1_e30
  %c1_p31 = getelementptr i8, ptr @out, i64 31
  %c1_l31 = load i8, ptr %c1_p31, align 1
  %c1_e31 = icmp eq i8 %c1_l31, %want1
  %c1_a31 = and i1 %c1_a30, %c1_e31
  call void @check(ptr %failures, ptr @name_ymm_i8, i1 %c1_a31)
  call void @xmm_i16(ptr @source, ptr @out)
  %want2 = load i16, ptr @source, align 1
  %c2_p0 = getelementptr i16, ptr @out, i64 0
  %c2_l0 = load i16, ptr %c2_p0, align 1
  %c2_e0 = icmp eq i16 %c2_l0, %want2
  %c2_a0 = and i1 true, %c2_e0
  %c2_p1 = getelementptr i16, ptr @out, i64 1
  %c2_l1 = load i16, ptr %c2_p1, align 1
  %c2_e1 = icmp eq i16 %c2_l1, %want2
  %c2_a1 = and i1 %c2_a0, %c2_e1
  %c2_p2 = getelementptr i16, ptr @out, i64 2
  %c2_l2 = load i16, ptr %c2_p2, align 1
  %c2_e2 = icmp eq i16 %c2_l2, %want2
  %c2_a2 = and i1 %c2_a1, %c2_e2
  %c2_p3 = getelementptr i16, ptr @out, i64 3
  %c2_l3 = load i16, ptr %c2_p3, align 1
  %c2_e3 = icmp eq i16 %c2_l3, %want2
  %c2_a3 = and i1 %c2_a2, %c2_e3
  %c2_p4 = getelementptr i16, ptr @out, i64 4
  %c2_l4 = load i16, ptr %c2_p4, align 1
  %c2_e4 = icmp eq i16 %c2_l4, %want2
  %c2_a4 = and i1 %c2_a3, %c2_e4
  %c2_p5 = getelementptr i16, ptr @out, i64 5
  %c2_l5 = load i16, ptr %c2_p5, align 1
  %c2_e5 = icmp eq i16 %c2_l5, %want2
  %c2_a5 = and i1 %c2_a4, %c2_e5
  %c2_p6 = getelementptr i16, ptr @out, i64 6
  %c2_l6 = load i16, ptr %c2_p6, align 1
  %c2_e6 = icmp eq i16 %c2_l6, %want2
  %c2_a6 = and i1 %c2_a5, %c2_e6
  %c2_p7 = getelementptr i16, ptr @out, i64 7
  %c2_l7 = load i16, ptr %c2_p7, align 1
  %c2_e7 = icmp eq i16 %c2_l7, %want2
  %c2_a7 = and i1 %c2_a6, %c2_e7
  call void @check(ptr %failures, ptr @name_xmm_i16, i1 %c2_a7)
  call void @ymm_i16(ptr @source, ptr @out)
  %want3 = load i16, ptr @source, align 1
  %c3_p0 = getelementptr i16, ptr @out, i64 0
  %c3_l0 = load i16, ptr %c3_p0, align 1
  %c3_e0 = icmp eq i16 %c3_l0, %want3
  %c3_a0 = and i1 true, %c3_e0
  %c3_p1 = getelementptr i16, ptr @out, i64 1
  %c3_l1 = load i16, ptr %c3_p1, align 1
  %c3_e1 = icmp eq i16 %c3_l1, %want3
  %c3_a1 = and i1 %c3_a0, %c3_e1
  %c3_p2 = getelementptr i16, ptr @out, i64 2
  %c3_l2 = load i16, ptr %c3_p2, align 1
  %c3_e2 = icmp eq i16 %c3_l2, %want3
  %c3_a2 = and i1 %c3_a1, %c3_e2
  %c3_p3 = getelementptr i16, ptr @out, i64 3
  %c3_l3 = load i16, ptr %c3_p3, align 1
  %c3_e3 = icmp eq i16 %c3_l3, %want3
  %c3_a3 = and i1 %c3_a2, %c3_e3
  %c3_p4 = getelementptr i16, ptr @out, i64 4
  %c3_l4 = load i16, ptr %c3_p4, align 1
  %c3_e4 = icmp eq i16 %c3_l4, %want3
  %c3_a4 = and i1 %c3_a3, %c3_e4
  %c3_p5 = getelementptr i16, ptr @out, i64 5
  %c3_l5 = load i16, ptr %c3_p5, align 1
  %c3_e5 = icmp eq i16 %c3_l5, %want3
  %c3_a5 = and i1 %c3_a4, %c3_e5
  %c3_p6 = getelementptr i16, ptr @out, i64 6
  %c3_l6 = load i16, ptr %c3_p6, align 1
  %c3_e6 = icmp eq i16 %c3_l6, %want3
  %c3_a6 = and i1 %c3_a5, %c3_e6
  %c3_p7 = getelementptr i16, ptr @out, i64 7
  %c3_l7 = load i16, ptr %c3_p7, align 1
  %c3_e7 = icmp eq i16 %c3_l7, %want3
  %c3_a7 = and i1 %c3_a6, %c3_e7
  %c3_p8 = getelementptr i16, ptr @out, i64 8
  %c3_l8 = load i16, ptr %c3_p8, align 1
  %c3_e8 = icmp eq i16 %c3_l8, %want3
  %c3_a8 = and i1 %c3_a7, %c3_e8
  %c3_p9 = getelementptr i16, ptr @out, i64 9
  %c3_l9 = load i16, ptr %c3_p9, align 1
  %c3_e9 = icmp eq i16 %c3_l9, %want3
  %c3_a9 = and i1 %c3_a8, %c3_e9
  %c3_p10 = getelementptr i16, ptr @out, i64 10
  %c3_l10 = load i16, ptr %c3_p10, align 1
  %c3_e10 = icmp eq i16 %c3_l10, %want3
  %c3_a10 = and i1 %c3_a9, %c3_e10
  %c3_p11 = getelementptr i16, ptr @out, i64 11
  %c3_l11 = load i16, ptr %c3_p11, align 1
  %c3_e11 = icmp eq i16 %c3_l11, %want3
  %c3_a11 = and i1 %c3_a10, %c3_e11
  %c3_p12 = getelementptr i16, ptr @out, i64 12
  %c3_l12 = load i16, ptr %c3_p12, align 1
  %c3_e12 = icmp eq i16 %c3_l12, %want3
  %c3_a12 = and i1 %c3_a11, %c3_e12
  %c3_p13 = getelementptr i16, ptr @out, i64 13
  %c3_l13 = load i16, ptr %c3_p13, align 1
  %c3_e13 = icmp eq i16 %c3_l13, %want3
  %c3_a13 = and i1 %c3_a12, %c3_e13
  %c3_p14 = getelementptr i16, ptr @out, i64 14
  %c3_l14 = load i16, ptr %c3_p14, align 1
  %c3_e14 = icmp eq i16 %c3_l14, %want3
  %c3_a14 = and i1 %c3_a13, %c3_e14
  %c3_p15 = getelementptr i16, ptr @out, i64 15
  %c3_l15 = load i16, ptr %c3_p15, align 1
  %c3_e15 = icmp eq i16 %c3_l15, %want3
  %c3_a15 = and i1 %c3_a14, %c3_e15
  call void @check(ptr %failures, ptr @name_ymm_i16, i1 %c3_a15)
  call void @xmm_i32(ptr @source, ptr @out)
  %want4 = load i32, ptr @source, align 1
  %c4_p0 = getelementptr i32, ptr @out, i64 0
  %c4_l0 = load i32, ptr %c4_p0, align 1
  %c4_e0 = icmp eq i32 %c4_l0, %want4
  %c4_a0 = and i1 true, %c4_e0
  %c4_p1 = getelementptr i32, ptr @out, i64 1
  %c4_l1 = load i32, ptr %c4_p1, align 1
  %c4_e1 = icmp eq i32 %c4_l1, %want4
  %c4_a1 = and i1 %c4_a0, %c4_e1
  %c4_p2 = getelementptr i32, ptr @out, i64 2
  %c4_l2 = load i32, ptr %c4_p2, align 1
  %c4_e2 = icmp eq i32 %c4_l2, %want4
  %c4_a2 = and i1 %c4_a1, %c4_e2
  %c4_p3 = getelementptr i32, ptr @out, i64 3
  %c4_l3 = load i32, ptr %c4_p3, align 1
  %c4_e3 = icmp eq i32 %c4_l3, %want4
  %c4_a3 = and i1 %c4_a2, %c4_e3
  call void @check(ptr %failures, ptr @name_xmm_i32, i1 %c4_a3)
  call void @ymm_i32(ptr @source, ptr @out)
  %want5 = load i32, ptr @source, align 1
  %c5_p0 = getelementptr i32, ptr @out, i64 0
  %c5_l0 = load i32, ptr %c5_p0, align 1
  %c5_e0 = icmp eq i32 %c5_l0, %want5
  %c5_a0 = and i1 true, %c5_e0
  %c5_p1 = getelementptr i32, ptr @out, i64 1
  %c5_l1 = load i32, ptr %c5_p1, align 1
  %c5_e1 = icmp eq i32 %c5_l1, %want5
  %c5_a1 = and i1 %c5_a0, %c5_e1
  %c5_p2 = getelementptr i32, ptr @out, i64 2
  %c5_l2 = load i32, ptr %c5_p2, align 1
  %c5_e2 = icmp eq i32 %c5_l2, %want5
  %c5_a2 = and i1 %c5_a1, %c5_e2
  %c5_p3 = getelementptr i32, ptr @out, i64 3
  %c5_l3 = load i32, ptr %c5_p3, align 1
  %c5_e3 = icmp eq i32 %c5_l3, %want5
  %c5_a3 = and i1 %c5_a2, %c5_e3
  %c5_p4 = getelementptr i32, ptr @out, i64 4
  %c5_l4 = load i32, ptr %c5_p4, align 1
  %c5_e4 = icmp eq i32 %c5_l4, %want5
  %c5_a4 = and i1 %c5_a3, %c5_e4
  %c5_p5 = getelementptr i32, ptr @out, i64 5
  %c5_l5 = load i32, ptr %c5_p5, align 1
  %c5_e5 = icmp eq i32 %c5_l5, %want5
  %c5_a5 = and i1 %c5_a4, %c5_e5
  %c5_p6 = getelementptr i32, ptr @out, i64 6
  %c5_l6 = load i32, ptr %c5_p6, align 1
  %c5_e6 = icmp eq i32 %c5_l6, %want5
  %c5_a6 = and i1 %c5_a5, %c5_e6
  %c5_p7 = getelementptr i32, ptr @out, i64 7
  %c5_l7 = load i32, ptr %c5_p7, align 1
  %c5_e7 = icmp eq i32 %c5_l7, %want5
  %c5_a7 = and i1 %c5_a6, %c5_e7
  call void @check(ptr %failures, ptr @name_ymm_i32, i1 %c5_a7)
  call void @xmm_i64(ptr @source, ptr @out)
  %want6 = load i64, ptr @source, align 1
  %c6_p0 = getelementptr i64, ptr @out, i64 0
  %c6_l0 = load i64, ptr %c6_p0, align 1
  %c6_e0 = icmp eq i64 %c6_l0, %want6
  %c6_a0 = and i1 true, %c6_e0
  %c6_p1 = getelementptr i64, ptr @out, i64 1
  %c6_l1 = load i64, ptr %c6_p1, align 1
  %c6_e1 = icmp eq i64 %c6_l1, %want6
  %c6_a1 = and i1 %c6_a0, %c6_e1
  call void @check(ptr %failures, ptr @name_xmm_i64, i1 %c6_a1)
  call void @ymm_i64(ptr @source, ptr @out)
  %want7 = load i64, ptr @source, align 1
  %c7_p0 = getelementptr i64, ptr @out, i64 0
  %c7_l0 = load i64, ptr %c7_p0, align 1
  %c7_e0 = icmp eq i64 %c7_l0, %want7
  %c7_a0 = and i1 true, %c7_e0
  %c7_p1 = getelementptr i64, ptr @out, i64 1
  %c7_l1 = load i64, ptr %c7_p1, align 1
  %c7_e1 = icmp eq i64 %c7_l1, %want7
  %c7_a1 = and i1 %c7_a0, %c7_e1
  %c7_p2 = getelementptr i64, ptr @out, i64 2
  %c7_l2 = load i64, ptr %c7_p2, align 1
  %c7_e2 = icmp eq i64 %c7_l2, %want7
  %c7_a2 = and i1 %c7_a1, %c7_e2
  %c7_p3 = getelementptr i64, ptr @out, i64 3
  %c7_l3 = load i64, ptr %c7_p3, align 1
  %c7_e3 = icmp eq i64 %c7_l3, %want7
  %c7_a3 = and i1 %c7_a2, %c7_e3
  call void @check(ptr %failures, ptr @name_ymm_i64, i1 %c7_a3)
  call void @avx_xmm_i32(ptr @source, ptr @out)
  %want8 = load i32, ptr @source, align 1
  %c8_p0 = getelementptr i32, ptr @out, i64 0
  %c8_l0 = load i32, ptr %c8_p0, align 1
  %c8_e0 = icmp eq i32 %c8_l0, %want8
  %c8_a0 = and i1 true, %c8_e0
  %c8_p1 = getelementptr i32, ptr @out, i64 1
  %c8_l1 = load i32, ptr %c8_p1, align 1
  %c8_e1 = icmp eq i32 %c8_l1, %want8
  %c8_a1 = and i1 %c8_a0, %c8_e1
  %c8_p2 = getelementptr i32, ptr @out, i64 2
  %c8_l2 = load i32, ptr %c8_p2, align 1
  %c8_e2 = icmp eq i32 %c8_l2, %want8
  %c8_a2 = and i1 %c8_a1, %c8_e2
  %c8_p3 = getelementptr i32, ptr @out, i64 3
  %c8_l3 = load i32, ptr %c8_p3, align 1
  %c8_e3 = icmp eq i32 %c8_l3, %want8
  %c8_a3 = and i1 %c8_a2, %c8_e3
  call void @check(ptr %failures, ptr @name_avx_xmm_i32, i1 %c8_a3)
  call void @avx_ymm_i32(ptr @source, ptr @out)
  %want9 = load i32, ptr @source, align 1
  %c9_p0 = getelementptr i32, ptr @out, i64 0
  %c9_l0 = load i32, ptr %c9_p0, align 1
  %c9_e0 = icmp eq i32 %c9_l0, %want9
  %c9_a0 = and i1 true, %c9_e0
  %c9_p1 = getelementptr i32, ptr @out, i64 1
  %c9_l1 = load i32, ptr %c9_p1, align 1
  %c9_e1 = icmp eq i32 %c9_l1, %want9
  %c9_a1 = and i1 %c9_a0, %c9_e1
  %c9_p2 = getelementptr i32, ptr @out, i64 2
  %c9_l2 = load i32, ptr %c9_p2, align 1
  %c9_e2 = icmp eq i32 %c9_l2, %want9
  %c9_a2 = and i1 %c9_a1, %c9_e2
  %c9_p3 = getelementptr i32, ptr @out, i64 3
  %c9_l3 = load i32, ptr %c9_p3, align 1
  %c9_e3 = icmp eq i32 %c9_l3, %want9
  %c9_a3 = and i1 %c9_a2, %c9_e3
  %c9_p4 = getelementptr i32, ptr @out, i64 4
  %c9_l4 = load i32, ptr %c9_p4, align 1
  %c9_e4 = icmp eq i32 %c9_l4, %want9
  %c9_a4 = and i1 %c9_a3, %c9_e4
  %c9_p5 = getelementptr i32, ptr @out, i64 5
  %c9_l5 = load i32, ptr %c9_p5, align 1
  %c9_e5 = icmp eq i32 %c9_l5, %want9
  %c9_a5 = and i1 %c9_a4, %c9_e5
  %c9_p6 = getelementptr i32, ptr @out, i64 6
  %c9_l6 = load i32, ptr %c9_p6, align 1
  %c9_e6 = icmp eq i32 %c9_l6, %want9
  %c9_a6 = and i1 %c9_a5, %c9_e6
  %c9_p7 = getelementptr i32, ptr @out, i64 7
  %c9_l7 = load i32, ptr %c9_p7, align 1
  %c9_e7 = icmp eq i32 %c9_l7, %want9
  %c9_a7 = and i1 %c9_a6, %c9_e7
  call void @check(ptr %failures, ptr @name_avx_ymm_i32, i1 %c9_a7)
  call void @avx_xmm_i64(ptr @source, ptr @out)
  %want10 = load i64, ptr @source, align 1
  %c10_p0 = getelementptr i64, ptr @out, i64 0
  %c10_l0 = load i64, ptr %c10_p0, align 1
  %c10_e0 = icmp eq i64 %c10_l0, %want10
  %c10_a0 = and i1 true, %c10_e0
  %c10_p1 = getelementptr i64, ptr @out, i64 1
  %c10_l1 = load i64, ptr %c10_p1, align 1
  %c10_e1 = icmp eq i64 %c10_l1, %want10
  %c10_a1 = and i1 %c10_a0, %c10_e1
  call void @check(ptr %failures, ptr @name_avx_xmm_i64, i1 %c10_a1)
  call void @avx_ymm_i64(ptr @source, ptr @out)
  %want11 = load i64, ptr @source, align 1
  %c11_p0 = getelementptr i64, ptr @out, i64 0
  %c11_l0 = load i64, ptr %c11_p0, align 1
  %c11_e0 = icmp eq i64 %c11_l0, %want11
  %c11_a0 = and i1 true, %c11_e0
  %c11_p1 = getelementptr i64, ptr @out, i64 1
  %c11_l1 = load i64, ptr %c11_p1, align 1
  %c11_e1 = icmp eq i64 %c11_l1, %want11
  %c11_a1 = and i1 %c11_a0, %c11_e1
  %c11_p2 = getelementptr i64, ptr @out, i64 2
  %c11_l2 = load i64, ptr %c11_p2, align 1
  %c11_e2 = icmp eq i64 %c11_l2, %want11
  %c11_a2 = and i1 %c11_a1, %c11_e2
  %c11_p3 = getelementptr i64, ptr @out, i64 3
  %c11_l3 = load i64, ptr %c11_p3, align 1
  %c11_e3 = icmp eq i64 %c11_l3, %want11
  %c11_a3 = and i1 %c11_a2, %c11_e3
  call void @check(ptr %failures, ptr @name_avx_ymm_i64, i1 %c11_a3)
  call void @avx_xmm_i8(ptr @source, ptr @out)
  %want12 = load i8, ptr @source, align 1
  %c12_p0 = getelementptr i8, ptr @out, i64 0
  %c12_l0 = load i8, ptr %c12_p0, align 1
  %c12_e0 = icmp eq i8 %c12_l0, %want12
  %c12_a0 = and i1 true, %c12_e0
  %c12_p1 = getelementptr i8, ptr @out, i64 1
  %c12_l1 = load i8, ptr %c12_p1, align 1
  %c12_e1 = icmp eq i8 %c12_l1, %want12
  %c12_a1 = and i1 %c12_a0, %c12_e1
  %c12_p2 = getelementptr i8, ptr @out, i64 2
  %c12_l2 = load i8, ptr %c12_p2, align 1
  %c12_e2 = icmp eq i8 %c12_l2, %want12
  %c12_a2 = and i1 %c12_a1, %c12_e2
  %c12_p3 = getelementptr i8, ptr @out, i64 3
  %c12_l3 = load i8, ptr %c12_p3, align 1
  %c12_e3 = icmp eq i8 %c12_l3, %want12
  %c12_a3 = and i1 %c12_a2, %c12_e3
  %c12_p4 = getelementptr i8, ptr @out, i64 4
  %c12_l4 = load i8, ptr %c12_p4, align 1
  %c12_e4 = icmp eq i8 %c12_l4, %want12
  %c12_a4 = and i1 %c12_a3, %c12_e4
  %c12_p5 = getelementptr i8, ptr @out, i64 5
  %c12_l5 = load i8, ptr %c12_p5, align 1
  %c12_e5 = icmp eq i8 %c12_l5, %want12
  %c12_a5 = and i1 %c12_a4, %c12_e5
  %c12_p6 = getelementptr i8, ptr @out, i64 6
  %c12_l6 = load i8, ptr %c12_p6, align 1
  %c12_e6 = icmp eq i8 %c12_l6, %want12
  %c12_a6 = and i1 %c12_a5, %c12_e6
  %c12_p7 = getelementptr i8, ptr @out, i64 7
  %c12_l7 = load i8, ptr %c12_p7, align 1
  %c12_e7 = icmp eq i8 %c12_l7, %want12
  %c12_a7 = and i1 %c12_a6, %c12_e7
  %c12_p8 = getelementptr i8, ptr @out, i64 8
  %c12_l8 = load i8, ptr %c12_p8, align 1
  %c12_e8 = icmp eq i8 %c12_l8, %want12
  %c12_a8 = and i1 %c12_a7, %c12_e8
  %c12_p9 = getelementptr i8, ptr @out, i64 9
  %c12_l9 = load i8, ptr %c12_p9, align 1
  %c12_e9 = icmp eq i8 %c12_l9, %want12
  %c12_a9 = and i1 %c12_a8, %c12_e9
  %c12_p10 = getelementptr i8, ptr @out, i64 10
  %c12_l10 = load i8, ptr %c12_p10, align 1
  %c12_e10 = icmp eq i8 %c12_l10, %want12
  %c12_a10 = and i1 %c12_a9, %c12_e10
  %c12_p11 = getelementptr i8, ptr @out, i64 11
  %c12_l11 = load i8, ptr %c12_p11, align 1
  %c12_e11 = icmp eq i8 %c12_l11, %want12
  %c12_a11 = and i1 %c12_a10, %c12_e11
  %c12_p12 = getelementptr i8, ptr @out, i64 12
  %c12_l12 = load i8, ptr %c12_p12, align 1
  %c12_e12 = icmp eq i8 %c12_l12, %want12
  %c12_a12 = and i1 %c12_a11, %c12_e12
  %c12_p13 = getelementptr i8, ptr @out, i64 13
  %c12_l13 = load i8, ptr %c12_p13, align 1
  %c12_e13 = icmp eq i8 %c12_l13, %want12
  %c12_a13 = and i1 %c12_a12, %c12_e13
  %c12_p14 = getelementptr i8, ptr @out, i64 14
  %c12_l14 = load i8, ptr %c12_p14, align 1
  %c12_e14 = icmp eq i8 %c12_l14, %want12
  %c12_a14 = and i1 %c12_a13, %c12_e14
  %c12_p15 = getelementptr i8, ptr @out, i64 15
  %c12_l15 = load i8, ptr %c12_p15, align 1
  %c12_e15 = icmp eq i8 %c12_l15, %want12
  %c12_a15 = and i1 %c12_a14, %c12_e15
  call void @check(ptr %failures, ptr @name_avx_xmm_i8, i1 %c12_a15)
  call void @avx_xmm_i16(ptr @source, ptr @out)
  %want13 = load i16, ptr @source, align 1
  %c13_p0 = getelementptr i16, ptr @out, i64 0
  %c13_l0 = load i16, ptr %c13_p0, align 1
  %c13_e0 = icmp eq i16 %c13_l0, %want13
  %c13_a0 = and i1 true, %c13_e0
  %c13_p1 = getelementptr i16, ptr @out, i64 1
  %c13_l1 = load i16, ptr %c13_p1, align 1
  %c13_e1 = icmp eq i16 %c13_l1, %want13
  %c13_a1 = and i1 %c13_a0, %c13_e1
  %c13_p2 = getelementptr i16, ptr @out, i64 2
  %c13_l2 = load i16, ptr %c13_p2, align 1
  %c13_e2 = icmp eq i16 %c13_l2, %want13
  %c13_a2 = and i1 %c13_a1, %c13_e2
  %c13_p3 = getelementptr i16, ptr @out, i64 3
  %c13_l3 = load i16, ptr %c13_p3, align 1
  %c13_e3 = icmp eq i16 %c13_l3, %want13
  %c13_a3 = and i1 %c13_a2, %c13_e3
  %c13_p4 = getelementptr i16, ptr @out, i64 4
  %c13_l4 = load i16, ptr %c13_p4, align 1
  %c13_e4 = icmp eq i16 %c13_l4, %want13
  %c13_a4 = and i1 %c13_a3, %c13_e4
  %c13_p5 = getelementptr i16, ptr @out, i64 5
  %c13_l5 = load i16, ptr %c13_p5, align 1
  %c13_e5 = icmp eq i16 %c13_l5, %want13
  %c13_a5 = and i1 %c13_a4, %c13_e5
  %c13_p6 = getelementptr i16, ptr @out, i64 6
  %c13_l6 = load i16, ptr %c13_p6, align 1
  %c13_e6 = icmp eq i16 %c13_l6, %want13
  %c13_a6 = and i1 %c13_a5, %c13_e6
  %c13_p7 = getelementptr i16, ptr @out, i64 7
  %c13_l7 = load i16, ptr %c13_p7, align 1
  %c13_e7 = icmp eq i16 %c13_l7, %want13
  %c13_a7 = and i1 %c13_a6, %c13_e7
  call void @check(ptr %failures, ptr @name_avx_xmm_i16, i1 %c13_a7)
  call void @short_i32(ptr @source, ptr @out)
  %want14 = load i32, ptr @source, align 1
  %c14_p0 = getelementptr i32, ptr @out, i64 0
  %c14_l0 = load i32, ptr %c14_p0, align 1
  %c14_e0 = icmp eq i32 %c14_l0, %want14
  %c14_a0 = and i1 true, %c14_e0
  %c14_p1 = getelementptr i32, ptr @out, i64 1
  %c14_l1 = load i32, ptr %c14_p1, align 1
  %c14_e1 = icmp eq i32 %c14_l1, %want14
  %c14_a1 = and i1 %c14_a0, %c14_e1
  call void @check(ptr %failures, ptr @name_short_i32, i1 %c14_a1)
  call void @sse_i64(ptr @source, ptr @out)
  %want15 = load i64, ptr @source, align 1
  %c15_p0 = getelementptr i64, ptr @out, i64 0
  %c15_l0 = load i64, ptr %c15_p0, align 1
  %c15_e0 = icmp eq i64 %c15_l0, %want15
  %c15_a0 = and i1 true, %c15_e0
  %c15_p1 = getelementptr i64, ptr @out, i64 1
  %c15_l1 = load i64, ptr %c15_p1, align 1
  %c15_e1 = icmp eq i64 %c15_l1, %want15
  %c15_a1 = and i1 %c15_a0, %c15_e1
  call void @check(ptr %failures, ptr @name_sse_i64, i1 %c15_a1)
  call void @sse_i32(ptr @source, ptr @out)
  %want16 = load i32, ptr @source, align 1
  %c16_p0 = getelementptr i32, ptr @out, i64 0
  %c16_l0 = load i32, ptr %c16_p0, align 1
  %c16_e0 = icmp eq i32 %c16_l0, %want16
  %c16_a0 = and i1 true, %c16_e0
  %c16_p1 = getelementptr i32, ptr @out, i64 1
  %c16_l1 = load i32, ptr %c16_p1, align 1
  %c16_e1 = icmp eq i32 %c16_l1, %want16
  %c16_a1 = and i1 %c16_a0, %c16_e1
  %c16_p2 = getelementptr i32, ptr @out, i64 2
  %c16_l2 = load i32, ptr %c16_p2, align 1
  %c16_e2 = icmp eq i32 %c16_l2, %want16
  %c16_a2 = and i1 %c16_a1, %c16_e2
  %c16_p3 = getelementptr i32, ptr @out, i64 3
  %c16_l3 = load i32, ptr %c16_p3, align 1
  %c16_e3 = icmp eq i32 %c16_l3, %want16
  %c16_a3 = and i1 %c16_a2, %c16_e3
  call void @check(ptr %failures, ptr @name_sse_i32, i1 %c16_a3)
  call void @evex_i64(ptr @source, ptr @out)
  %want17 = load i64, ptr @source, align 1
  %c17_p0 = getelementptr i64, ptr @out, i64 0
  %c17_l0 = load i64, ptr %c17_p0, align 1
  %c17_e0 = icmp eq i64 %c17_l0, %want17
  %c17_a0 = and i1 true, %c17_e0
  %c17_p1 = getelementptr i64, ptr @out, i64 1
  %c17_l1 = load i64, ptr %c17_p1, align 1
  %c17_e1 = icmp eq i64 %c17_l1, %want17
  %c17_a1 = and i1 %c17_a0, %c17_e1
  call void @check(ptr %failures, ptr @name_evex_i64, i1 %c17_a1)
  call void @evex_ymm_i32(ptr @source, ptr @out)
  %want18 = load i32, ptr @source, align 1
  %c18_p0 = getelementptr i32, ptr @out, i64 0
  %c18_l0 = load i32, ptr %c18_p0, align 1
  %c18_e0 = icmp eq i32 %c18_l0, %want18
  %c18_a0 = and i1 true, %c18_e0
  %c18_p1 = getelementptr i32, ptr @out, i64 1
  %c18_l1 = load i32, ptr %c18_p1, align 1
  %c18_e1 = icmp eq i32 %c18_l1, %want18
  %c18_a1 = and i1 %c18_a0, %c18_e1
  %c18_p2 = getelementptr i32, ptr @out, i64 2
  %c18_l2 = load i32, ptr %c18_p2, align 1
  %c18_e2 = icmp eq i32 %c18_l2, %want18
  %c18_a2 = and i1 %c18_a1, %c18_e2
  %c18_p3 = getelementptr i32, ptr @out, i64 3
  %c18_l3 = load i32, ptr %c18_p3, align 1
  %c18_e3 = icmp eq i32 %c18_l3, %want18
  %c18_a3 = and i1 %c18_a2, %c18_e3
  %c18_p4 = getelementptr i32, ptr @out, i64 4
  %c18_l4 = load i32, ptr %c18_p4, align 1
  %c18_e4 = icmp eq i32 %c18_l4, %want18
  %c18_a4 = and i1 %c18_a3, %c18_e4
  %c18_p5 = getelementptr i32, ptr @out, i64 5
  %c18_l5 = load i32, ptr %c18_p5, align 1
  %c18_e5 = icmp eq i32 %c18_l5, %want18
  %c18_a5 = and i1 %c18_a4, %c18_e5
  %c18_p6 = getelementptr i32, ptr @out, i64 6
  %c18_l6 = load i32, ptr %c18_p6, align 1
  %c18_e6 = icmp eq i32 %c18_l6, %want18
  %c18_a6 = and i1 %c18_a5, %c18_e6
  %c18_p7 = getelementptr i32, ptr @out, i64 7
  %c18_l7 = load i32, ptr %c18_p7, align 1
  %c18_e7 = icmp eq i32 %c18_l7, %want18
  %c18_a7 = and i1 %c18_a6, %c18_e7
  call void @check(ptr %failures, ptr @name_evex_ymm_i32, i1 %c18_a7)
  %st = call i32 @scalar_too(ptr @source, ptr @out)
  %st_want = load i32, ptr @source, align 1
  %st_ok = icmp eq i32 %st, %st_want
  call void @check(ptr %failures, ptr @name_scalar_too, i1 %st_ok)
  %st_p0 = getelementptr i32, ptr @out, i64 0
  %st_l0 = load i32, ptr %st_p0, align 1
  %st_e0 = icmp eq i32 %st_l0, %st_want
  %st_a0 = and i1 true, %st_e0
  %st_p1 = getelementptr i32, ptr @out, i64 1
  %st_l1 = load i32, ptr %st_p1, align 1
  %st_e1 = icmp eq i32 %st_l1, %st_want
  %st_a1 = and i1 %st_a0, %st_e1
  %st_p2 = getelementptr i32, ptr @out, i64 2
  %st_l2 = load i32, ptr %st_p2, align 1
  %st_e2 = icmp eq i32 %st_l2, %st_want
  %st_a2 = and i1 %st_a1, %st_e2
  %st_p3 = getelementptr i32, ptr @out, i64 3
  %st_l3 = load i32, ptr %st_p3, align 1
  %st_e3 = icmp eq i32 %st_l3, %st_want
  %st_a3 = and i1 %st_a2, %st_e3
  call void @check(ptr %failures, ptr @name_scalar_too, i1 %st_a3)
  call void @volatile_i64(ptr @source, ptr @out)
  %vw = load i64, ptr @source, align 1
  %vo_p0 = getelementptr i64, ptr @out, i64 0
  %vo_l0 = load i64, ptr %vo_p0, align 1
  %vo_e0 = icmp eq i64 %vo_l0, %vw
  %vo_a0 = and i1 true, %vo_e0
  %vo_p1 = getelementptr i64, ptr @out, i64 1
  %vo_l1 = load i64, ptr %vo_p1, align 1
  %vo_e1 = icmp eq i64 %vo_l1, %vw
  %vo_a1 = and i1 %vo_a0, %vo_e1
  call void @check(ptr %failures, ptr @name_volatile_i64, i1 %vo_a1)
  %local = alloca i64
  store i64 %vw, ptr %local
  call void @alias_i64(ptr %local, ptr @out, ptr %local)
  %al_p0 = getelementptr i64, ptr @out, i64 0
  %al_l0 = load i64, ptr %al_p0, align 1
  %al_e0 = icmp eq i64 %al_l0, %vw
  %al_a0 = and i1 true, %al_e0
  %al_p1 = getelementptr i64, ptr @out, i64 1
  %al_l1 = load i64, ptr %al_p1, align 1
  %al_e1 = icmp eq i64 %al_l1, %vw
  %al_a1 = and i1 %al_a0, %al_e1
  call void @check(ptr %failures, ptr @name_alias_i64, i1 %al_a1)
  %al_z = load i64, ptr %local
  %al_zero = icmp eq i64 %al_z, 0
  call void @check(ptr %failures, ptr @name_alias_i64, i1 %al_zero)
  call void @both_widths(ptr @source, ptr @out, ptr @wide)
  %bw = load i16, ptr @source, align 1
  %bn_p0 = getelementptr i16, ptr @out, i64 0
  %bn_l0 = load i16, ptr %bn_p0, align 1
  %bn_e0 = icmp eq i16 %bn_l0, %bw
  %bn_a0 = and i1 true, %bn_e0
  %bn_p1 = getelementptr i16, ptr @out, i64 1
  %bn_l1 = load i16, ptr %bn_p1, align 1
  %bn_e1 = icmp eq i16 %bn_l1, %bw
  %bn_a1 = and i1 %bn_a0, %bn_e1
  %bn_p2 = getelementptr i16, ptr @out, i64 2
  %bn_l2 = load i16, ptr %bn_p2, align 1
  %bn_e2 = icmp eq i16 %bn_l2, %bw
  %bn_a2 = and i1 %bn_a1, %bn_e2
  %bn_p3 = getelementptr i16, ptr @out, i64 3
  %bn_l3 = load i16, ptr %bn_p3, align 1
  %bn_e3 = icmp eq i16 %bn_l3, %bw
  %bn_a3 = and i1 %bn_a2, %bn_e3
  %bn_p4 = getelementptr i16, ptr @out, i64 4
  %bn_l4 = load i16, ptr %bn_p4, align 1
  %bn_e4 = icmp eq i16 %bn_l4, %bw
  %bn_a4 = and i1 %bn_a3, %bn_e4
  %bn_p5 = getelementptr i16, ptr @out, i64 5
  %bn_l5 = load i16, ptr %bn_p5, align 1
  %bn_e5 = icmp eq i16 %bn_l5, %bw
  %bn_a5 = and i1 %bn_a4, %bn_e5
  %bn_p6 = getelementptr i16, ptr @out, i64 6
  %bn_l6 = load i16, ptr %bn_p6, align 1
  %bn_e6 = icmp eq i16 %bn_l6, %bw
  %bn_a6 = and i1 %bn_a5, %bn_e6
  %bn_p7 = getelementptr i16, ptr @out, i64 7
  %bn_l7 = load i16, ptr %bn_p7, align 1
  %bn_e7 = icmp eq i16 %bn_l7, %bw
  %bn_a7 = and i1 %bn_a6, %bn_e7
  call void @check(ptr %failures, ptr @name_both_widths, i1 %bn_a7)
  %bw_p0 = getelementptr i16, ptr @wide, i64 0
  %bw_l0 = load i16, ptr %bw_p0, align 1
  %bw_e0 = icmp eq i16 %bw_l0, %bw
  %bw_a0 = and i1 true, %bw_e0
  %bw_p1 = getelementptr i16, ptr @wide, i64 1
  %bw_l1 = load i16, ptr %bw_p1, align 1
  %bw_e1 = icmp eq i16 %bw_l1, %bw
  %bw_a1 = and i1 %bw_a0, %bw_e1
  %bw_p2 = getelementptr i16, ptr @wide, i64 2
  %bw_l2 = load i16, ptr %bw_p2, align 1
  %bw_e2 = icmp eq i16 %bw_l2, %bw
  %bw_a2 = and i1 %bw_a1, %bw_e2
  %bw_p3 = getelementptr i16, ptr @wide, i64 3
  %bw_l3 = load i16, ptr %bw_p3, align 1
  %bw_e3 = icmp eq i16 %bw_l3, %bw
  %bw_a3 = and i1 %bw_a2, %bw_e3
  %bw_p4 = getelementptr i16, ptr @wide, i64 4
  %bw_l4 = load i16, ptr %bw_p4, align 1
  %bw_e4 = icmp eq i16 %bw_l4, %bw
  %bw_a4 = and i1 %bw_a3, %bw_e4
  %bw_p5 = getelementptr i16, ptr @wide, i64 5
  %bw_l5 = load i16, ptr %bw_p5, align 1
  %bw_e5 = icmp eq i16 %bw_l5, %bw
  %bw_a5 = and i1 %bw_a4, %bw_e5
  %bw_p6 = getelementptr i16, ptr @wide, i64 6
  %bw_l6 = load i16, ptr %bw_p6, align 1
  %bw_e6 = icmp eq i16 %bw_l6, %bw
  %bw_a6 = and i1 %bw_a5, %bw_e6
  %bw_p7 = getelementptr i16, ptr @wide, i64 7
  %bw_l7 = load i16, ptr %bw_p7, align 1
  %bw_e7 = icmp eq i16 %bw_l7, %bw
  %bw_a7 = and i1 %bw_a6, %bw_e7
  %bw_p8 = getelementptr i16, ptr @wide, i64 8
  %bw_l8 = load i16, ptr %bw_p8, align 1
  %bw_e8 = icmp eq i16 %bw_l8, %bw
  %bw_a8 = and i1 %bw_a7, %bw_e8
  %bw_p9 = getelementptr i16, ptr @wide, i64 9
  %bw_l9 = load i16, ptr %bw_p9, align 1
  %bw_e9 = icmp eq i16 %bw_l9, %bw
  %bw_a9 = and i1 %bw_a8, %bw_e9
  %bw_p10 = getelementptr i16, ptr @wide, i64 10
  %bw_l10 = load i16, ptr %bw_p10, align 1
  %bw_e10 = icmp eq i16 %bw_l10, %bw
  %bw_a10 = and i1 %bw_a9, %bw_e10
  %bw_p11 = getelementptr i16, ptr @wide, i64 11
  %bw_l11 = load i16, ptr %bw_p11, align 1
  %bw_e11 = icmp eq i16 %bw_l11, %bw
  %bw_a11 = and i1 %bw_a10, %bw_e11
  %bw_p12 = getelementptr i16, ptr @wide, i64 12
  %bw_l12 = load i16, ptr %bw_p12, align 1
  %bw_e12 = icmp eq i16 %bw_l12, %bw
  %bw_a12 = and i1 %bw_a11, %bw_e12
  %bw_p13 = getelementptr i16, ptr @wide, i64 13
  %bw_l13 = load i16, ptr %bw_p13, align 1
  %bw_e13 = icmp eq i16 %bw_l13, %bw
  %bw_a13 = and i1 %bw_a12, %bw_e13
  %bw_p14 = getelementptr i16, ptr @wide, i64 14
  %bw_l14 = load i16, ptr %bw_p14, align 1
  %bw_e14 = icmp eq i16 %bw_l14, %bw
  %bw_a14 = and i1 %bw_a13, %bw_e14
  %bw_p15 = getelementptr i16, ptr @wide, i64 15
  %bw_l15 = load i16, ptr %bw_p15, align 1
  %bw_e15 = icmp eq i16 %bw_l15, %bw
  %bw_a15 = and i1 %bw_a14, %bw_e15
  call void @check(ptr %failures, ptr @name_both_widths, i1 %bw_a15)
  %r = load i32, ptr %failures
  ret i32 %r
}
