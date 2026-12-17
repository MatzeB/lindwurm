target datalayout = "e-m:e-p270:32:32-p271:32:32-p272:64:64-i64:64-i128:128-f80:128-n8:16:32:64-S128"
target triple = "x86_64-unknown-linux-gnu"

@fa = global [16 x float] [float 0x3FF19999A0000000, float 0x3FF19999A0000000, float 0x3FF19999A0000000, float 0x3FF19999A0000000, float 0x3FF19999A0000000, float 0x3FF19999A0000000, float 0x3FF19999A0000000, float 0x3FF19999A0000000, float 0x3FF19999A0000000, float 0x3FF19999A0000000, float 0x3FF19999A0000000, float 0x3FF19999A0000000, float 0x3FF19999A0000000, float 0x3FF19999A0000000, float 0x3FF19999A0000000, float 0x3FF19999A0000000], align 64
@fb = global [16 x float] [float 0xBFD3333340000000, float 0xBFD3333340000000, float 0xBFD3333340000000, float 0xBFD3333340000000, float 0xBFD3333340000000, float 0xBFD3333340000000, float 0xBFD3333340000000, float 0xBFD3333340000000, float 0xBFD3333340000000, float 0xBFD3333340000000, float 0xBFD3333340000000, float 0xBFD3333340000000, float 0xBFD3333340000000, float 0xBFD3333340000000, float 0xBFD3333340000000, float 0xBFD3333340000000], align 64
@fc = global [16 x float] [float 0x3E112E0BE0000000, float 0x3E112E0BE0000000, float 0x3E112E0BE0000000, float 0x3E112E0BE0000000, float 0x3E112E0BE0000000, float 0x3E112E0BE0000000, float 0x3E112E0BE0000000, float 0x3E112E0BE0000000, float 0x3E112E0BE0000000, float 0x3E112E0BE0000000, float 0x3E112E0BE0000000, float 0x3E112E0BE0000000, float 0x3E112E0BE0000000, float 0x3E112E0BE0000000, float 0x3E112E0BE0000000, float 0x3E112E0BE0000000], align 64
@da = global [8 x double] [double 0x3FF199999999999A, double 0x3FF199999999999A, double 0x3FF199999999999A, double 0x3FF199999999999A, double 0x3FF199999999999A, double 0x3FF199999999999A, double 0x3FF199999999999A, double 0x3FF199999999999A], align 64
@db = global [8 x double] [double 0xBFD3333333333333, double 0xBFD3333333333333, double 0xBFD3333333333333, double 0xBFD3333333333333, double 0xBFD3333333333333, double 0xBFD3333333333333, double 0xBFD3333333333333, double 0xBFD3333333333333], align 64
@dc = global [8 x double] [double 0x3BC79CA10C924223, double 0x3BC79CA10C924223, double 0x3BC79CA10C924223, double 0x3BC79CA10C924223, double 0x3BC79CA10C924223, double 0x3BC79CA10C924223, double 0x3BC79CA10C924223, double 0x3BC79CA10C924223], align 64
@i32s = global [16 x i32] [i32 -123456789, i32 -123456789, i32 -123456789, i32 -123456789, i32 -123456789, i32 -123456789, i32 -123456789, i32 -123456789, i32 -123456789, i32 -123456789, i32 -123456789, i32 -123456789, i32 -123456789, i32 -123456789, i32 -123456789, i32 -123456789], align 64
@i64s = global [8 x i64] [i64 -4611686018427400249, i64 -4611686018427400249, i64 -4611686018427400249, i64 -4611686018427400249, i64 -4611686018427400249, i64 -4611686018427400249, i64 -4611686018427400249, i64 -4611686018427400249], align 64
@x = global [8 x i64] [i64 1147797409030816545, i64 1147797409030816545, i64 1147797409030816545, i64 1147797409030816545, i64 1147797409030816545, i64 1147797409030816545, i64 1147797409030816545, i64 1147797409030816545], align 64
@y = global [8 x i64] [i64 5124095576030430, i64 5124095576030430, i64 5124095576030430, i64 5124095576030430, i64 5124095576030430, i64 5124095576030430, i64 5124095576030430, i64 5124095576030430], align 64
@z = global [8 x i64] [i64 5, i64 5, i64 5, i64 5, i64 5, i64 5, i64 5, i64 5], align 64
@ctl = global [8 x i64] [i64 4036386420062167056, i64 4036386420062167056, i64 4036386420062167056, i64 4036386420062167056, i64 4036386420062167056, i64 4036386420062167056, i64 4036386420062167056, i64 4036386420062167056], align 64
declare void @add_ps(ptr, ptr, ptr)
declare void @add_pd(ptr, ptr, ptr)
declare void @sub_ps(ptr, ptr, ptr)
declare void @sub_pd(ptr, ptr, ptr)
declare void @mul_ps(ptr, ptr, ptr)
declare void @mul_pd(ptr, ptr, ptr)
declare void @div_ps(ptr, ptr, ptr)
declare void @div_pd(ptr, ptr, ptr)
declare void @mul_current(ptr, ptr, ptr)
declare void @sqrt_ps(ptr, ptr)
declare void @sqrt_pd(ptr, ptr)
declare void @fma_ps(ptr, ptr, ptr, ptr)
declare void @fma_pd(ptr, ptr, ptr, ptr)
declare void @sitofp_v16i32_v16f32(ptr, ptr)
declare void @sitofp_v8i64_v8f32(ptr, ptr)
declare void @sitofp_v8i64_v8f64(ptr, ptr)
declare void @uitofp_v16i32_v16f32(ptr, ptr)
declare void @uitofp_v8i64_v8f32(ptr, ptr)
declare void @uitofp_v8i64_v8f64(ptr, ptr)
declare void @multishift_128(ptr, ptr, ptr)
declare void @madd52l_128(ptr, ptr, ptr, ptr)
declare void @madd52h_128(ptr, ptr, ptr, ptr)
declare void @conflict_d_128(ptr, ptr)
declare void @conflict_q_128(ptr, ptr)
declare void @multishift_256(ptr, ptr, ptr)
declare void @madd52l_256(ptr, ptr, ptr, ptr)
declare void @madd52h_256(ptr, ptr, ptr, ptr)
declare void @conflict_d_256(ptr, ptr)
declare void @conflict_q_256(ptr, ptr)
declare void @multishift_512(ptr, ptr, ptr)
declare void @madd52l_512(ptr, ptr, ptr, ptr)
declare void @madd52h_512(ptr, ptr, ptr, ptr)
declare void @conflict_d_512(ptr, ptr)
declare void @conflict_q_512(ptr, ptr)
declare void @mul_masked(ptr, ptr, ptr)
declare i32 @puts(ptr)
@failures = internal global i32 0

define internal void @check(i1 %ok, ptr %name) {
  br i1 %ok, label %done, label %failed
failed:
  %ignored = call i32 @puts(ptr %name)
  %old = load i32, ptr @failures
  %new = add i32 %old, 1
  store i32 %new, ptr @failures
  br label %done
done:
  ret void
}

@m0 = private constant [7 x i8] c"add_ps\00"
@m1 = private constant [7 x i8] c"add_pd\00"
@m2 = private constant [7 x i8] c"sub_ps\00"
@m3 = private constant [7 x i8] c"sub_pd\00"
@m4 = private constant [7 x i8] c"mul_ps\00"
@m5 = private constant [7 x i8] c"mul_pd\00"
@m6 = private constant [7 x i8] c"div_ps\00"
@m7 = private constant [7 x i8] c"div_pd\00"
@m8 = private constant [12 x i8] c"mul_current\00"
@m9 = private constant [7 x i8] c"fma_ps\00"
@m10 = private constant [7 x i8] c"fma_pd\00"
@m11 = private constant [8 x i8] c"sqrt_ps\00"
@m12 = private constant [8 x i8] c"sqrt_pd\00"
@m13 = private constant [21 x i8] c"sitofp_v16i32_v16f32\00"
@m14 = private constant [19 x i8] c"sitofp_v8i64_v8f32\00"
@m15 = private constant [19 x i8] c"sitofp_v8i64_v8f64\00"
@m16 = private constant [21 x i8] c"uitofp_v16i32_v16f32\00"
@m17 = private constant [19 x i8] c"uitofp_v8i64_v8f32\00"
@m18 = private constant [19 x i8] c"uitofp_v8i64_v8f64\00"
@m19 = private constant [15 x i8] c"multishift_128\00"
@m20 = private constant [12 x i8] c"madd52l_128\00"
@m21 = private constant [12 x i8] c"madd52h_128\00"
@m22 = private constant [15 x i8] c"conflict_q_128\00"
@m23 = private constant [15 x i8] c"conflict_d_128\00"
@m24 = private constant [15 x i8] c"multishift_256\00"
@m25 = private constant [12 x i8] c"madd52l_256\00"
@m26 = private constant [12 x i8] c"madd52h_256\00"
@m27 = private constant [15 x i8] c"conflict_q_256\00"
@m28 = private constant [15 x i8] c"conflict_d_256\00"
@m29 = private constant [15 x i8] c"multishift_512\00"
@m30 = private constant [12 x i8] c"madd52l_512\00"
@m31 = private constant [12 x i8] c"madd52h_512\00"
@m32 = private constant [15 x i8] c"conflict_q_512\00"
@m33 = private constant [15 x i8] c"conflict_d_512\00"
@m34 = private constant [11 x i8] c"mul_masked\00"

define i32 @main() {
  %out = alloca [64 x i8], align 64
  call void @add_ps(ptr %out, ptr @fa, ptr @fb)
  %p0 = getelementptr i32, ptr %out, i64 0
  %v0 = load i32, ptr %p0
  %c0 = icmp eq i32 %v0, 1061997773
  call void @check(i1 %c0, ptr @m0)
  %p1 = getelementptr i32, ptr %out, i64 15
  %v1 = load i32, ptr %p1
  %c1 = icmp eq i32 %v1, 1061997773
  call void @check(i1 %c1, ptr @m0)
  call void @add_pd(ptr %out, ptr @da, ptr @db)
  %p2 = getelementptr i64, ptr %out, i64 0
  %v2 = load i64, ptr %p2
  %c2 = icmp eq i64 %v2, 4605380978949069210
  call void @check(i1 %c2, ptr @m1)
  %p3 = getelementptr i64, ptr %out, i64 7
  %v3 = load i64, ptr %p3
  %c3 = icmp eq i64 %v3, 4605380978949069210
  call void @check(i1 %c3, ptr @m1)
  call void @sub_ps(ptr %out, ptr @fa, ptr @fb)
  %p4 = getelementptr i32, ptr %out, i64 0
  %v4 = load i32, ptr %p4
  %c4 = icmp eq i32 %v4, 1068708660
  call void @check(i1 %c4, ptr @m2)
  %p5 = getelementptr i32, ptr %out, i64 15
  %v5 = load i32, ptr %p5
  %c5 = icmp eq i32 %v5, 1068708660
  call void @check(i1 %c5, ptr @m2)
  call void @sub_pd(ptr %out, ptr @da, ptr @db)
  %p6 = getelementptr i64, ptr %out, i64 0
  %v6 = load i64, ptr %p6
  %c6 = icmp eq i64 %v6, 4608983858650965607
  call void @check(i1 %c6, ptr @m3)
  %p7 = getelementptr i64, ptr %out, i64 7
  %v7 = load i64, ptr %p7
  %c7 = icmp eq i64 %v7, 4608983858650965607
  call void @check(i1 %c7, ptr @m3)
  call void @mul_ps(ptr %out, ptr @fa, ptr @fb)
  %p8 = getelementptr i32, ptr %out, i64 0
  %v8 = load i32, ptr %p8
  %c8 = icmp eq i32 %v8, -1096223293
  call void @check(i1 %c8, ptr @m4)
  %p9 = getelementptr i32, ptr %out, i64 15
  %v9 = load i32, ptr %p9
  %c9 = icmp eq i32 %v9, -1096223293
  call void @check(i1 %c9, ptr @m4)
  call void @mul_pd(ptr %out, ptr @da, ptr @db)
  %p10 = getelementptr i64, ptr %out, i64 0
  %v10 = load i64, ptr %p10
  %c10 = icmp eq i64 %v10, -4623755665428740834
  call void @check(i1 %c10, ptr @m5)
  %p11 = getelementptr i64, ptr %out, i64 7
  %v11 = load i64, ptr %p11
  %c11 = icmp eq i64 %v11, -4623755665428740834
  call void @check(i1 %c11, ptr @m5)
  call void @div_ps(ptr %out, ptr @fa, ptr @fb)
  %p12 = getelementptr i32, ptr %out, i64 0
  %v12 = load i32, ptr %p12
  %c12 = icmp eq i32 %v12, -1066751318
  call void @check(i1 %c12, ptr @m6)
  %p13 = getelementptr i32, ptr %out, i64 15
  %v13 = load i32, ptr %p13
  %c13 = icmp eq i32 %v13, -1066751318
  call void @check(i1 %c13, ptr @m6)
  call void @div_pd(ptr %out, ptr @da, ptr @db)
  %p14 = getelementptr i64, ptr %out, i64 0
  %v14 = load i64, ptr %p14
  %c14 = icmp eq i64 %v14, -4607933018737912490
  call void @check(i1 %c14, ptr @m7)
  %p15 = getelementptr i64, ptr %out, i64 7
  %v15 = load i64, ptr %p15
  %c15 = icmp eq i64 %v15, -4607933018737912490
  call void @check(i1 %c15, ptr @m7)
  call void @mul_current(ptr %out, ptr @fa, ptr @fb)
  %p16 = getelementptr i32, ptr %out, i64 0
  %v16 = load i32, ptr %p16
  %c16 = icmp eq i32 %v16, -1096223293
  call void @check(i1 %c16, ptr @m8)
  %p17 = getelementptr i32, ptr %out, i64 15
  %v17 = load i32, ptr %p17
  %c17 = icmp eq i32 %v17, -1096223293
  call void @check(i1 %c17, ptr @m8)
  call void @fma_ps(ptr %out, ptr @fa, ptr @fb, ptr @fc)
  %p18 = getelementptr i32, ptr %out, i64 0
  %v18 = load i32, ptr %p18
  %c18 = icmp eq i32 %v18, -1096223292
  call void @check(i1 %c18, ptr @m9)
  %p19 = getelementptr i32, ptr %out, i64 15
  %v19 = load i32, ptr %p19
  %c19 = icmp eq i32 %v19, -1096223292
  call void @check(i1 %c19, ptr @m9)
  call void @fma_pd(ptr %out, ptr @da, ptr @db, ptr @dc)
  %p20 = getelementptr i64, ptr %out, i64 0
  %v20 = load i64, ptr %p20
  %c20 = icmp eq i64 %v20, -4623755665428740834
  call void @check(i1 %c20, ptr @m10)
  %p21 = getelementptr i64, ptr %out, i64 7
  %v21 = load i64, ptr %p21
  %c21 = icmp eq i64 %v21, -4623755665428740834
  call void @check(i1 %c21, ptr @m10)
  call void @sqrt_ps(ptr %out, ptr @fa)
  %p22 = getelementptr i32, ptr %out, i64 0
  %v22 = load i32, ptr %p22
  %c22 = icmp eq i32 %v22, 1065762655
  call void @check(i1 %c22, ptr @m11)
  %p23 = getelementptr i32, ptr %out, i64 15
  %v23 = load i32, ptr %p23
  %c23 = icmp eq i32 %v23, 1065762655
  call void @check(i1 %c23, ptr @m11)
  call void @sqrt_pd(ptr %out, ptr @da)
  %p24 = getelementptr i64, ptr %out, i64 0
  %v24 = load i64, ptr %p24
  %c24 = icmp eq i64 %v24, 4607402234310448885
  call void @check(i1 %c24, ptr @m12)
  %p25 = getelementptr i64, ptr %out, i64 7
  %v25 = load i64, ptr %p25
  %c25 = icmp eq i64 %v25, 4607402234310448885
  call void @check(i1 %c25, ptr @m12)
  call void @sitofp_v16i32_v16f32(ptr %out, ptr @i32s)
  %p26 = getelementptr i32, ptr %out, i64 0
  %v26 = load i32, ptr %p26
  %c26 = icmp eq i32 %v26, -856983134
  call void @check(i1 %c26, ptr @m13)
  %p27 = getelementptr i32, ptr %out, i64 15
  %v27 = load i32, ptr %p27
  %c27 = icmp eq i32 %v27, -856983134
  call void @check(i1 %c27, ptr @m13)
  call void @sitofp_v8i64_v8f32(ptr %out, ptr @i64s)
  %p28 = getelementptr i32, ptr %out, i64 0
  %v28 = load i32, ptr %p28
  %c28 = icmp eq i32 %v28, -562036736
  call void @check(i1 %c28, ptr @m14)
  %p29 = getelementptr i32, ptr %out, i64 7
  %v29 = load i32, ptr %p29
  %c29 = icmp eq i32 %v29, -562036736
  call void @check(i1 %c29, ptr @m14)
  call void @sitofp_v8i64_v8f64(ptr %out, ptr @i64s)
  %p30 = getelementptr i64, ptr %out, i64 0
  %v30 = load i64, ptr %p30
  %c30 = icmp eq i64 %v30, -4336966441157787636
  call void @check(i1 %c30, ptr @m15)
  %p31 = getelementptr i64, ptr %out, i64 7
  %v31 = load i64, ptr %p31
  %c31 = icmp eq i64 %v31, -4336966441157787636
  call void @check(i1 %c31, ptr @m15)
  call void @uitofp_v16i32_v16f32(ptr %out, ptr @i32s)
  %p32 = getelementptr i32, ptr %out, i64 0
  %v32 = load i32, ptr %p32
  %c32 = icmp eq i32 %v32, 1333306419
  call void @check(i1 %c32, ptr @m16)
  %p33 = getelementptr i32, ptr %out, i64 15
  %v33 = load i32, ptr %p33
  %c33 = icmp eq i32 %v33, 1333306419
  call void @check(i1 %c33, ptr @m16)
  call void @uitofp_v8i64_v8f32(ptr %out, ptr @i64s)
  %p34 = getelementptr i32, ptr %out, i64 0
  %v34 = load i32, ptr %p34
  %c34 = icmp eq i32 %v34, 1598029824
  call void @check(i1 %c34, ptr @m17)
  %p35 = getelementptr i32, ptr %out, i64 7
  %v35 = load i32, ptr %p35
  %c35 = icmp eq i32 %v35, 1598029824
  call void @check(i1 %c35, ptr @m17)
  call void @uitofp_v8i64_v8f64(ptr %out, ptr @i64s)
  %p36 = getelementptr i64, ptr %out, i64 0
  %v36 = load i64, ptr %p36
  %c36 = icmp eq i64 %v36, 4893160995138043898
  call void @check(i1 %c36, ptr @m18)
  %p37 = getelementptr i64, ptr %out, i64 7
  %v37 = load i64, ptr %p37
  %c37 = icmp eq i64 %v37, 4893160995138043898
  call void @check(i1 %c37, ptr @m18)
  call void @multishift_128(ptr %out, ptr @ctl, ptr @x)
  %p38 = getelementptr i64, ptr %out, i64 0
  %v38 = load i64, ptr %p38
  %c38 = icmp eq i64 %v38, 1095123910916221285
  call void @check(i1 %c38, ptr @m19)
  %p39 = getelementptr i64, ptr %out, i64 1
  %v39 = load i64, ptr %p39
  %c39 = icmp eq i64 %v39, 1095123910916221285
  call void @check(i1 %c39, ptr @m19)
  call void @madd52l_128(ptr %out, ptr @z, ptr @x, ptr @y)
  %p40 = getelementptr i64, ptr %out, i64 0
  %v40 = load i64, ptr %p40
  %c40 = icmp eq i64 %v40, 923493683589795
  call void @check(i1 %c40, ptr @m20)
  %p41 = getelementptr i64, ptr %out, i64 1
  %v41 = load i64, ptr %p41
  %c41 = icmp eq i64 %v41, 923493683589795
  call void @check(i1 %c41, ptr @m20)
  call void @madd52h_128(ptr %out, ptr @z, ptr @x, ptr @y)
  %p42 = getelementptr i64, ptr %out, i64 0
  %v42 = load i64, ptr %p42
  %c42 = icmp eq i64 %v42, 535005395733459
  call void @check(i1 %c42, ptr @m21)
  %p43 = getelementptr i64, ptr %out, i64 1
  %v43 = load i64, ptr %p43
  %c43 = icmp eq i64 %v43, 535005395733459
  call void @check(i1 %c43, ptr @m21)
  call void @conflict_q_128(ptr %out, ptr @x)
  %p44 = getelementptr i64, ptr %out, i64 0
  %v44 = load i64, ptr %p44
  %c44 = icmp eq i64 %v44, 0
  call void @check(i1 %c44, ptr @m22)
  %p45 = getelementptr i64, ptr %out, i64 1
  %v45 = load i64, ptr %p45
  %c45 = icmp eq i64 %v45, 1
  call void @check(i1 %c45, ptr @m22)
  call void @conflict_d_128(ptr %out, ptr @fa)
  %p46 = getelementptr i64, ptr %out, i64 0
  %v46 = load i64, ptr %p46
  %c46 = icmp eq i64 %v46, 4294967296
  call void @check(i1 %c46, ptr @m23)
  %p47 = getelementptr i64, ptr %out, i64 1
  %v47 = load i64, ptr %p47
  %c47 = icmp eq i64 %v47, 30064771075
  call void @check(i1 %c47, ptr @m23)
  call void @multishift_256(ptr %out, ptr @ctl, ptr @x)
  %p48 = getelementptr i64, ptr %out, i64 0
  %v48 = load i64, ptr %p48
  %c48 = icmp eq i64 %v48, 1095123910916221285
  call void @check(i1 %c48, ptr @m24)
  %p49 = getelementptr i64, ptr %out, i64 3
  %v49 = load i64, ptr %p49
  %c49 = icmp eq i64 %v49, 1095123910916221285
  call void @check(i1 %c49, ptr @m24)
  call void @madd52l_256(ptr %out, ptr @z, ptr @x, ptr @y)
  %p50 = getelementptr i64, ptr %out, i64 0
  %v50 = load i64, ptr %p50
  %c50 = icmp eq i64 %v50, 923493683589795
  call void @check(i1 %c50, ptr @m25)
  %p51 = getelementptr i64, ptr %out, i64 3
  %v51 = load i64, ptr %p51
  %c51 = icmp eq i64 %v51, 923493683589795
  call void @check(i1 %c51, ptr @m25)
  call void @madd52h_256(ptr %out, ptr @z, ptr @x, ptr @y)
  %p52 = getelementptr i64, ptr %out, i64 0
  %v52 = load i64, ptr %p52
  %c52 = icmp eq i64 %v52, 535005395733459
  call void @check(i1 %c52, ptr @m26)
  %p53 = getelementptr i64, ptr %out, i64 3
  %v53 = load i64, ptr %p53
  %c53 = icmp eq i64 %v53, 535005395733459
  call void @check(i1 %c53, ptr @m26)
  call void @conflict_q_256(ptr %out, ptr @x)
  %p54 = getelementptr i64, ptr %out, i64 0
  %v54 = load i64, ptr %p54
  %c54 = icmp eq i64 %v54, 0
  call void @check(i1 %c54, ptr @m27)
  %p55 = getelementptr i64, ptr %out, i64 3
  %v55 = load i64, ptr %p55
  %c55 = icmp eq i64 %v55, 7
  call void @check(i1 %c55, ptr @m27)
  call void @conflict_d_256(ptr %out, ptr @fa)
  %p56 = getelementptr i64, ptr %out, i64 0
  %v56 = load i64, ptr %p56
  %c56 = icmp eq i64 %v56, 4294967296
  call void @check(i1 %c56, ptr @m28)
  %p57 = getelementptr i64, ptr %out, i64 3
  %v57 = load i64, ptr %p57
  %c57 = icmp eq i64 %v57, 545460846655
  call void @check(i1 %c57, ptr @m28)
  call void @multishift_512(ptr %out, ptr @ctl, ptr @x)
  %p58 = getelementptr i64, ptr %out, i64 0
  %v58 = load i64, ptr %p58
  %c58 = icmp eq i64 %v58, 1095123910916221285
  call void @check(i1 %c58, ptr @m29)
  %p59 = getelementptr i64, ptr %out, i64 7
  %v59 = load i64, ptr %p59
  %c59 = icmp eq i64 %v59, 1095123910916221285
  call void @check(i1 %c59, ptr @m29)
  call void @madd52l_512(ptr %out, ptr @z, ptr @x, ptr @y)
  %p60 = getelementptr i64, ptr %out, i64 0
  %v60 = load i64, ptr %p60
  %c60 = icmp eq i64 %v60, 923493683589795
  call void @check(i1 %c60, ptr @m30)
  %p61 = getelementptr i64, ptr %out, i64 7
  %v61 = load i64, ptr %p61
  %c61 = icmp eq i64 %v61, 923493683589795
  call void @check(i1 %c61, ptr @m30)
  call void @madd52h_512(ptr %out, ptr @z, ptr @x, ptr @y)
  %p62 = getelementptr i64, ptr %out, i64 0
  %v62 = load i64, ptr %p62
  %c62 = icmp eq i64 %v62, 535005395733459
  call void @check(i1 %c62, ptr @m31)
  %p63 = getelementptr i64, ptr %out, i64 7
  %v63 = load i64, ptr %p63
  %c63 = icmp eq i64 %v63, 535005395733459
  call void @check(i1 %c63, ptr @m31)
  call void @conflict_q_512(ptr %out, ptr @x)
  %p64 = getelementptr i64, ptr %out, i64 0
  %v64 = load i64, ptr %p64
  %c64 = icmp eq i64 %v64, 0
  call void @check(i1 %c64, ptr @m32)
  %p65 = getelementptr i64, ptr %out, i64 7
  %v65 = load i64, ptr %p65
  %c65 = icmp eq i64 %v65, 127
  call void @check(i1 %c65, ptr @m32)
  call void @conflict_d_512(ptr %out, ptr @fa)
  %p66 = getelementptr i64, ptr %out, i64 0
  %v66 = load i64, ptr %p66
  %c66 = icmp eq i64 %v66, 4294967296
  call void @check(i1 %c66, ptr @m33)
  %p67 = getelementptr i64, ptr %out, i64 7
  %v67 = load i64, ptr %p67
  %c67 = icmp eq i64 %v67, 140733193404415
  call void @check(i1 %c67, ptr @m33)
  call void @mul_masked(ptr %out, ptr @fa, ptr @fb)
  %p68 = getelementptr i32, ptr %out, i64 0
  %v68 = load i32, ptr %p68
  %c68 = icmp eq i32 %v68, -1096223292
  call void @check(i1 %c68, ptr @m34)
  %p69 = getelementptr i32, ptr %out, i64 1
  %v69 = load i32, ptr %p69
  %c69 = icmp eq i32 %v69, 1066192077
  call void @check(i1 %c69, ptr @m34)
  %count = load i32, ptr @failures
  ret i32 %count
}
