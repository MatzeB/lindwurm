; Runtime checks for signed FMA addends: every lane and exact zero signs.
target triple = "x86_64-unknown-linux-gnu"
declare i32 @puts(ptr)
declare float @sub_f32(float, float, float)
declare float @negsub_f32(float, float, float)
declare float @memory_addend_f32(float, float, ptr)
declare float @memory_factor_f32(ptr, float, float)
declare double @sub_f64(double, double, double)
declare double @negsub_f64(double, double, double)
declare double @memory_addend_f64(double, double, ptr)
declare double @memory_factor_f64(ptr, double, double)
declare void @sub_v4f32(ptr, ptr, ptr, ptr)
declare void @negsub_v4f32(ptr, ptr, ptr, ptr)
declare void @memory_addend_v4f32(ptr, ptr, ptr, ptr)
declare void @memory_factor_v4f32(ptr, ptr, ptr, ptr)
declare void @sub_v2f64(ptr, ptr, ptr, ptr)
declare void @negsub_v2f64(ptr, ptr, ptr, ptr)
declare void @memory_addend_v2f64(ptr, ptr, ptr, ptr)
declare void @memory_factor_v2f64(ptr, ptr, ptr, ptr)
declare void @sub_v8f32(ptr, ptr, ptr, ptr)
declare void @negsub_v8f32(ptr, ptr, ptr, ptr)
declare void @memory_addend_v8f32(ptr, ptr, ptr, ptr)
declare void @memory_factor_v8f32(ptr, ptr, ptr, ptr)
declare void @sub_v4f64(ptr, ptr, ptr, ptr)
declare void @negsub_v4f64(ptr, ptr, ptr, ptr)
declare void @memory_addend_v4f64(ptr, ptr, ptr, ptr)
declare void @memory_factor_v4f64(ptr, ptr, ptr, ptr)
declare double @product_addend(double, double, double, double)
declare double @shared_product(double, double, double, double, ptr)
declare double @shared_negation(double, double, double, ptr)
declare double @without_fma(double, double, double, double)
declare void @splat_product_addend(ptr, ptr, double, ptr, ptr)
declare double @load_barrier(double, ptr)
declare void @vector_load_barrier(ptr, ptr, ptr)
declare double @shared_load(double, double, ptr, ptr)
@slot = global double 0.0
@slot32 = global float 0.0
@name0 = private constant [8 x i8] c"sub_f32\00"
@name1 = private constant [11 x i8] c"negsub_f32\00"
@name2 = private constant [18 x i8] c"memory_addend_f32\00"
@name3 = private constant [18 x i8] c"memory_factor_f32\00"
@name4 = private constant [8 x i8] c"sub_f64\00"
@name5 = private constant [11 x i8] c"negsub_f64\00"
@name6 = private constant [18 x i8] c"memory_addend_f64\00"
@name7 = private constant [18 x i8] c"memory_factor_f64\00"
@a_v4f32 = global <4 x float> <float 0x4000000000000000, float 0x4008000000000000, float 0x4010000000000000, float 0x4014000000000000>, align 32
@b_v4f32 = global <4 x float> <float 0xC008000000000000, float 0x4010000000000000, float 0xC008000000000000, float 0x4010000000000000>, align 32
@c_v4f32 = global <4 x float> <float 0x3FF0000000000000, float 0x4000000000000000, float 0x4008000000000000, float 0x4010000000000000>, align 32
@out_v4f32 = global <4 x float> zeroinitializer, align 32
@name8 = private constant [12 x i8] c"sub_v4f32_0\00"
@name9 = private constant [12 x i8] c"sub_v4f32_1\00"
@name10 = private constant [12 x i8] c"sub_v4f32_2\00"
@name11 = private constant [12 x i8] c"sub_v4f32_3\00"
@name12 = private constant [15 x i8] c"negsub_v4f32_0\00"
@name13 = private constant [15 x i8] c"negsub_v4f32_1\00"
@name14 = private constant [15 x i8] c"negsub_v4f32_2\00"
@name15 = private constant [15 x i8] c"negsub_v4f32_3\00"
@name16 = private constant [22 x i8] c"memory_addend_v4f32_0\00"
@name17 = private constant [22 x i8] c"memory_addend_v4f32_1\00"
@name18 = private constant [22 x i8] c"memory_addend_v4f32_2\00"
@name19 = private constant [22 x i8] c"memory_addend_v4f32_3\00"
@name20 = private constant [22 x i8] c"memory_factor_v4f32_0\00"
@name21 = private constant [22 x i8] c"memory_factor_v4f32_1\00"
@name22 = private constant [22 x i8] c"memory_factor_v4f32_2\00"
@name23 = private constant [22 x i8] c"memory_factor_v4f32_3\00"
@a_v2f64 = global <2 x double> <double 0x4000000000000000, double 0x4008000000000000>, align 32
@b_v2f64 = global <2 x double> <double 0xC008000000000000, double 0x4010000000000000>, align 32
@c_v2f64 = global <2 x double> <double 0x3FF0000000000000, double 0x4000000000000000>, align 32
@out_v2f64 = global <2 x double> zeroinitializer, align 32
@name24 = private constant [12 x i8] c"sub_v2f64_0\00"
@name25 = private constant [12 x i8] c"sub_v2f64_1\00"
@name26 = private constant [15 x i8] c"negsub_v2f64_0\00"
@name27 = private constant [15 x i8] c"negsub_v2f64_1\00"
@name28 = private constant [22 x i8] c"memory_addend_v2f64_0\00"
@name29 = private constant [22 x i8] c"memory_addend_v2f64_1\00"
@name30 = private constant [22 x i8] c"memory_factor_v2f64_0\00"
@name31 = private constant [22 x i8] c"memory_factor_v2f64_1\00"
@a_v8f32 = global <8 x float> <float 0x4000000000000000, float 0x4008000000000000, float 0x4010000000000000, float 0x4014000000000000, float 0x4018000000000000, float 0x401C000000000000, float 0x4020000000000000, float 0x4022000000000000>, align 32
@b_v8f32 = global <8 x float> <float 0xC008000000000000, float 0x4010000000000000, float 0xC008000000000000, float 0x4010000000000000, float 0xC008000000000000, float 0x4010000000000000, float 0xC008000000000000, float 0x4010000000000000>, align 32
@c_v8f32 = global <8 x float> <float 0x3FF0000000000000, float 0x4000000000000000, float 0x4008000000000000, float 0x4010000000000000, float 0x4014000000000000, float 0x4018000000000000, float 0x401C000000000000, float 0x4020000000000000>, align 32
@out_v8f32 = global <8 x float> zeroinitializer, align 32
@name32 = private constant [12 x i8] c"sub_v8f32_0\00"
@name33 = private constant [12 x i8] c"sub_v8f32_1\00"
@name34 = private constant [12 x i8] c"sub_v8f32_2\00"
@name35 = private constant [12 x i8] c"sub_v8f32_3\00"
@name36 = private constant [12 x i8] c"sub_v8f32_4\00"
@name37 = private constant [12 x i8] c"sub_v8f32_5\00"
@name38 = private constant [12 x i8] c"sub_v8f32_6\00"
@name39 = private constant [12 x i8] c"sub_v8f32_7\00"
@name40 = private constant [15 x i8] c"negsub_v8f32_0\00"
@name41 = private constant [15 x i8] c"negsub_v8f32_1\00"
@name42 = private constant [15 x i8] c"negsub_v8f32_2\00"
@name43 = private constant [15 x i8] c"negsub_v8f32_3\00"
@name44 = private constant [15 x i8] c"negsub_v8f32_4\00"
@name45 = private constant [15 x i8] c"negsub_v8f32_5\00"
@name46 = private constant [15 x i8] c"negsub_v8f32_6\00"
@name47 = private constant [15 x i8] c"negsub_v8f32_7\00"
@name48 = private constant [22 x i8] c"memory_addend_v8f32_0\00"
@name49 = private constant [22 x i8] c"memory_addend_v8f32_1\00"
@name50 = private constant [22 x i8] c"memory_addend_v8f32_2\00"
@name51 = private constant [22 x i8] c"memory_addend_v8f32_3\00"
@name52 = private constant [22 x i8] c"memory_addend_v8f32_4\00"
@name53 = private constant [22 x i8] c"memory_addend_v8f32_5\00"
@name54 = private constant [22 x i8] c"memory_addend_v8f32_6\00"
@name55 = private constant [22 x i8] c"memory_addend_v8f32_7\00"
@name56 = private constant [22 x i8] c"memory_factor_v8f32_0\00"
@name57 = private constant [22 x i8] c"memory_factor_v8f32_1\00"
@name58 = private constant [22 x i8] c"memory_factor_v8f32_2\00"
@name59 = private constant [22 x i8] c"memory_factor_v8f32_3\00"
@name60 = private constant [22 x i8] c"memory_factor_v8f32_4\00"
@name61 = private constant [22 x i8] c"memory_factor_v8f32_5\00"
@name62 = private constant [22 x i8] c"memory_factor_v8f32_6\00"
@name63 = private constant [22 x i8] c"memory_factor_v8f32_7\00"
@a_v4f64 = global <4 x double> <double 0x4000000000000000, double 0x4008000000000000, double 0x4010000000000000, double 0x4014000000000000>, align 32
@b_v4f64 = global <4 x double> <double 0xC008000000000000, double 0x4010000000000000, double 0xC008000000000000, double 0x4010000000000000>, align 32
@c_v4f64 = global <4 x double> <double 0x3FF0000000000000, double 0x4000000000000000, double 0x4008000000000000, double 0x4010000000000000>, align 32
@out_v4f64 = global <4 x double> zeroinitializer, align 32
@name64 = private constant [12 x i8] c"sub_v4f64_0\00"
@name65 = private constant [12 x i8] c"sub_v4f64_1\00"
@name66 = private constant [12 x i8] c"sub_v4f64_2\00"
@name67 = private constant [12 x i8] c"sub_v4f64_3\00"
@name68 = private constant [15 x i8] c"negsub_v4f64_0\00"
@name69 = private constant [15 x i8] c"negsub_v4f64_1\00"
@name70 = private constant [15 x i8] c"negsub_v4f64_2\00"
@name71 = private constant [15 x i8] c"negsub_v4f64_3\00"
@name72 = private constant [22 x i8] c"memory_addend_v4f64_0\00"
@name73 = private constant [22 x i8] c"memory_addend_v4f64_1\00"
@name74 = private constant [22 x i8] c"memory_addend_v4f64_2\00"
@name75 = private constant [22 x i8] c"memory_addend_v4f64_3\00"
@name76 = private constant [22 x i8] c"memory_factor_v4f64_0\00"
@name77 = private constant [22 x i8] c"memory_factor_v4f64_1\00"
@name78 = private constant [22 x i8] c"memory_factor_v4f64_2\00"
@name79 = private constant [22 x i8] c"memory_factor_v4f64_3\00"
@name80 = private constant [9 x i8] c"fusedf32\00"
@name81 = private constant [17 x i8] c"negative_zerof32\00"
@name82 = private constant [17 x i8] c"positive_zerof32\00"
@name83 = private constant [17 x i8] c"negsub_cancelf32\00"
@name84 = private constant [24 x i8] c"negsub_negative_zerof32\00"
@name85 = private constant [24 x i8] c"negsub_positive_zerof32\00"
@name86 = private constant [8 x i8] c"nan_f32\00"
@name87 = private constant [9 x i8] c"fusedf64\00"
@name88 = private constant [17 x i8] c"negative_zerof64\00"
@name89 = private constant [17 x i8] c"positive_zerof64\00"
@name90 = private constant [17 x i8] c"negsub_cancelf64\00"
@name91 = private constant [24 x i8] c"negsub_negative_zerof64\00"
@name92 = private constant [24 x i8] c"negsub_positive_zerof64\00"
@name93 = private constant [8 x i8] c"nan_f64\00"
@name94 = private constant [15 x i8] c"product_addend\00"
@name95 = private constant [12 x i8] c"without_fma\00"
@name96 = private constant [15 x i8] c"shared_product\00"
@name97 = private constant [22 x i8] c"stored_signed_product\00"
@name98 = private constant [23 x i8] c"shared_negation_result\00"
@name99 = private constant [22 x i8] c"shared_negation_store\00"
@name100 = private constant [20 x i8] c"splat_product_lane0\00"
@name101 = private constant [20 x i8] c"splat_product_lane1\00"
@name102 = private constant [20 x i8] c"splat_product_lane2\00"
@name103 = private constant [20 x i8] c"splat_product_lane3\00"
@name104 = private constant [27 x i8] c"load_before_aliasing_store\00"
@name105 = private constant [28 x i8] c"vector_aliasing_store_lane0\00"
@name106 = private constant [28 x i8] c"vector_aliasing_store_lane1\00"
@name107 = private constant [19 x i8] c"shared_load_result\00"
@name108 = private constant [32 x i8] c"shared_load_preserves_old_value\00"

define i32 @check(i1 %ok, ptr %name) {
  br i1 %ok, label %pass, label %fail
pass:
  ret i32 0
fail:
  call i32 @puts(ptr %name)
  ret i32 1
}

define i32 @main() {
  %sub_f32 = call float @sub_f32(float 0x4000000000000000, float 0xC008000000000000, float 0x3FF0000000000000)
  %ok_sub_f32 = fcmp oeq float %sub_f32, 0xC01C000000000000
  %fail0 = call i32 @check(i1 %ok_sub_f32, ptr @name0)
  %sum0 = add i32 0, %fail0
  %negsub_f32 = call float @negsub_f32(float 0x4000000000000000, float 0xC008000000000000, float 0x3FF0000000000000)
  %ok_negsub_f32 = fcmp oeq float %negsub_f32, 0x4014000000000000
  %fail1 = call i32 @check(i1 %ok_negsub_f32, ptr @name1)
  %sum1 = add i32 %sum0, %fail1
  store float 0x3FF0000000000000, ptr @slot32
  %memory_addend_f32 = call float @memory_addend_f32(float 0x4000000000000000, float 0xC008000000000000, ptr @slot32)
  %ok_memory_addend_f32 = fcmp oeq float %memory_addend_f32, 0xC01C000000000000
  %fail2 = call i32 @check(i1 %ok_memory_addend_f32, ptr @name2)
  %sum2 = add i32 %sum1, %fail2
  store float 0x4000000000000000, ptr @slot32
  %memory_factor_f32 = call float @memory_factor_f32(ptr @slot32, float 0xC008000000000000, float 0x3FF0000000000000)
  %ok_memory_factor_f32 = fcmp oeq float %memory_factor_f32, 0x4014000000000000
  %fail3 = call i32 @check(i1 %ok_memory_factor_f32, ptr @name3)
  %sum3 = add i32 %sum2, %fail3
  %sub_f64 = call double @sub_f64(double 0x4000000000000000, double 0xC008000000000000, double 0x3FF0000000000000)
  %ok_sub_f64 = fcmp oeq double %sub_f64, 0xC01C000000000000
  %fail4 = call i32 @check(i1 %ok_sub_f64, ptr @name4)
  %sum4 = add i32 %sum3, %fail4
  %negsub_f64 = call double @negsub_f64(double 0x4000000000000000, double 0xC008000000000000, double 0x3FF0000000000000)
  %ok_negsub_f64 = fcmp oeq double %negsub_f64, 0x4014000000000000
  %fail5 = call i32 @check(i1 %ok_negsub_f64, ptr @name5)
  %sum5 = add i32 %sum4, %fail5
  store double 0x3FF0000000000000, ptr @slot
  %memory_addend_f64 = call double @memory_addend_f64(double 0x4000000000000000, double 0xC008000000000000, ptr @slot)
  %ok_memory_addend_f64 = fcmp oeq double %memory_addend_f64, 0xC01C000000000000
  %fail6 = call i32 @check(i1 %ok_memory_addend_f64, ptr @name6)
  %sum6 = add i32 %sum5, %fail6
  store double 0x4000000000000000, ptr @slot
  %memory_factor_f64 = call double @memory_factor_f64(ptr @slot, double 0xC008000000000000, double 0x3FF0000000000000)
  %ok_memory_factor_f64 = fcmp oeq double %memory_factor_f64, 0x4014000000000000
  %fail7 = call i32 @check(i1 %ok_memory_factor_f64, ptr @name7)
  %sum7 = add i32 %sum6, %fail7
  call void @sub_v4f32(ptr @a_v4f32, ptr @b_v4f32, ptr @c_v4f32, ptr @out_v4f32)
  %sub_v4f32 = load <4 x float>, ptr @out_v4f32, align 32
  %sub_v4f32_0 = extractelement <4 x float> %sub_v4f32, i32 0
  %ok_sub_v4f32_0 = fcmp oeq float %sub_v4f32_0, 0xC01C000000000000
  %fail8 = call i32 @check(i1 %ok_sub_v4f32_0, ptr @name8)
  %sum8 = add i32 %sum7, %fail8
  %sub_v4f32_1 = extractelement <4 x float> %sub_v4f32, i32 1
  %ok_sub_v4f32_1 = fcmp oeq float %sub_v4f32_1, 0x4024000000000000
  %fail9 = call i32 @check(i1 %ok_sub_v4f32_1, ptr @name9)
  %sum9 = add i32 %sum8, %fail9
  %sub_v4f32_2 = extractelement <4 x float> %sub_v4f32, i32 2
  %ok_sub_v4f32_2 = fcmp oeq float %sub_v4f32_2, 0xC02E000000000000
  %fail10 = call i32 @check(i1 %ok_sub_v4f32_2, ptr @name10)
  %sum10 = add i32 %sum9, %fail10
  %sub_v4f32_3 = extractelement <4 x float> %sub_v4f32, i32 3
  %ok_sub_v4f32_3 = fcmp oeq float %sub_v4f32_3, 0x4030000000000000
  %fail11 = call i32 @check(i1 %ok_sub_v4f32_3, ptr @name11)
  %sum11 = add i32 %sum10, %fail11
  call void @negsub_v4f32(ptr @a_v4f32, ptr @b_v4f32, ptr @c_v4f32, ptr @out_v4f32)
  %negsub_v4f32 = load <4 x float>, ptr @out_v4f32, align 32
  %negsub_v4f32_0 = extractelement <4 x float> %negsub_v4f32, i32 0
  %ok_negsub_v4f32_0 = fcmp oeq float %negsub_v4f32_0, 0x4014000000000000
  %fail12 = call i32 @check(i1 %ok_negsub_v4f32_0, ptr @name12)
  %sum12 = add i32 %sum11, %fail12
  %negsub_v4f32_1 = extractelement <4 x float> %negsub_v4f32, i32 1
  %ok_negsub_v4f32_1 = fcmp oeq float %negsub_v4f32_1, 0xC02C000000000000
  %fail13 = call i32 @check(i1 %ok_negsub_v4f32_1, ptr @name13)
  %sum13 = add i32 %sum12, %fail13
  %negsub_v4f32_2 = extractelement <4 x float> %negsub_v4f32, i32 2
  %ok_negsub_v4f32_2 = fcmp oeq float %negsub_v4f32_2, 0x4022000000000000
  %fail14 = call i32 @check(i1 %ok_negsub_v4f32_2, ptr @name14)
  %sum14 = add i32 %sum13, %fail14
  %negsub_v4f32_3 = extractelement <4 x float> %negsub_v4f32, i32 3
  %ok_negsub_v4f32_3 = fcmp oeq float %negsub_v4f32_3, 0xC038000000000000
  %fail15 = call i32 @check(i1 %ok_negsub_v4f32_3, ptr @name15)
  %sum15 = add i32 %sum14, %fail15
  call void @memory_addend_v4f32(ptr @a_v4f32, ptr @b_v4f32, ptr @c_v4f32, ptr @out_v4f32)
  %memory_addend_v4f32 = load <4 x float>, ptr @out_v4f32, align 32
  %memory_addend_v4f32_0 = extractelement <4 x float> %memory_addend_v4f32, i32 0
  %ok_memory_addend_v4f32_0 = fcmp oeq float %memory_addend_v4f32_0, 0xC01C000000000000
  %fail16 = call i32 @check(i1 %ok_memory_addend_v4f32_0, ptr @name16)
  %sum16 = add i32 %sum15, %fail16
  %memory_addend_v4f32_1 = extractelement <4 x float> %memory_addend_v4f32, i32 1
  %ok_memory_addend_v4f32_1 = fcmp oeq float %memory_addend_v4f32_1, 0x4024000000000000
  %fail17 = call i32 @check(i1 %ok_memory_addend_v4f32_1, ptr @name17)
  %sum17 = add i32 %sum16, %fail17
  %memory_addend_v4f32_2 = extractelement <4 x float> %memory_addend_v4f32, i32 2
  %ok_memory_addend_v4f32_2 = fcmp oeq float %memory_addend_v4f32_2, 0xC02E000000000000
  %fail18 = call i32 @check(i1 %ok_memory_addend_v4f32_2, ptr @name18)
  %sum18 = add i32 %sum17, %fail18
  %memory_addend_v4f32_3 = extractelement <4 x float> %memory_addend_v4f32, i32 3
  %ok_memory_addend_v4f32_3 = fcmp oeq float %memory_addend_v4f32_3, 0x4030000000000000
  %fail19 = call i32 @check(i1 %ok_memory_addend_v4f32_3, ptr @name19)
  %sum19 = add i32 %sum18, %fail19
  call void @memory_factor_v4f32(ptr @a_v4f32, ptr @b_v4f32, ptr @c_v4f32, ptr @out_v4f32)
  %memory_factor_v4f32 = load <4 x float>, ptr @out_v4f32, align 32
  %memory_factor_v4f32_0 = extractelement <4 x float> %memory_factor_v4f32, i32 0
  %ok_memory_factor_v4f32_0 = fcmp oeq float %memory_factor_v4f32_0, 0x4014000000000000
  %fail20 = call i32 @check(i1 %ok_memory_factor_v4f32_0, ptr @name20)
  %sum20 = add i32 %sum19, %fail20
  %memory_factor_v4f32_1 = extractelement <4 x float> %memory_factor_v4f32, i32 1
  %ok_memory_factor_v4f32_1 = fcmp oeq float %memory_factor_v4f32_1, 0xC02C000000000000
  %fail21 = call i32 @check(i1 %ok_memory_factor_v4f32_1, ptr @name21)
  %sum21 = add i32 %sum20, %fail21
  %memory_factor_v4f32_2 = extractelement <4 x float> %memory_factor_v4f32, i32 2
  %ok_memory_factor_v4f32_2 = fcmp oeq float %memory_factor_v4f32_2, 0x4022000000000000
  %fail22 = call i32 @check(i1 %ok_memory_factor_v4f32_2, ptr @name22)
  %sum22 = add i32 %sum21, %fail22
  %memory_factor_v4f32_3 = extractelement <4 x float> %memory_factor_v4f32, i32 3
  %ok_memory_factor_v4f32_3 = fcmp oeq float %memory_factor_v4f32_3, 0xC038000000000000
  %fail23 = call i32 @check(i1 %ok_memory_factor_v4f32_3, ptr @name23)
  %sum23 = add i32 %sum22, %fail23
  call void @sub_v2f64(ptr @a_v2f64, ptr @b_v2f64, ptr @c_v2f64, ptr @out_v2f64)
  %sub_v2f64 = load <2 x double>, ptr @out_v2f64, align 32
  %sub_v2f64_0 = extractelement <2 x double> %sub_v2f64, i32 0
  %ok_sub_v2f64_0 = fcmp oeq double %sub_v2f64_0, 0xC01C000000000000
  %fail24 = call i32 @check(i1 %ok_sub_v2f64_0, ptr @name24)
  %sum24 = add i32 %sum23, %fail24
  %sub_v2f64_1 = extractelement <2 x double> %sub_v2f64, i32 1
  %ok_sub_v2f64_1 = fcmp oeq double %sub_v2f64_1, 0x4024000000000000
  %fail25 = call i32 @check(i1 %ok_sub_v2f64_1, ptr @name25)
  %sum25 = add i32 %sum24, %fail25
  call void @negsub_v2f64(ptr @a_v2f64, ptr @b_v2f64, ptr @c_v2f64, ptr @out_v2f64)
  %negsub_v2f64 = load <2 x double>, ptr @out_v2f64, align 32
  %negsub_v2f64_0 = extractelement <2 x double> %negsub_v2f64, i32 0
  %ok_negsub_v2f64_0 = fcmp oeq double %negsub_v2f64_0, 0x4014000000000000
  %fail26 = call i32 @check(i1 %ok_negsub_v2f64_0, ptr @name26)
  %sum26 = add i32 %sum25, %fail26
  %negsub_v2f64_1 = extractelement <2 x double> %negsub_v2f64, i32 1
  %ok_negsub_v2f64_1 = fcmp oeq double %negsub_v2f64_1, 0xC02C000000000000
  %fail27 = call i32 @check(i1 %ok_negsub_v2f64_1, ptr @name27)
  %sum27 = add i32 %sum26, %fail27
  call void @memory_addend_v2f64(ptr @a_v2f64, ptr @b_v2f64, ptr @c_v2f64, ptr @out_v2f64)
  %memory_addend_v2f64 = load <2 x double>, ptr @out_v2f64, align 32
  %memory_addend_v2f64_0 = extractelement <2 x double> %memory_addend_v2f64, i32 0
  %ok_memory_addend_v2f64_0 = fcmp oeq double %memory_addend_v2f64_0, 0xC01C000000000000
  %fail28 = call i32 @check(i1 %ok_memory_addend_v2f64_0, ptr @name28)
  %sum28 = add i32 %sum27, %fail28
  %memory_addend_v2f64_1 = extractelement <2 x double> %memory_addend_v2f64, i32 1
  %ok_memory_addend_v2f64_1 = fcmp oeq double %memory_addend_v2f64_1, 0x4024000000000000
  %fail29 = call i32 @check(i1 %ok_memory_addend_v2f64_1, ptr @name29)
  %sum29 = add i32 %sum28, %fail29
  call void @memory_factor_v2f64(ptr @a_v2f64, ptr @b_v2f64, ptr @c_v2f64, ptr @out_v2f64)
  %memory_factor_v2f64 = load <2 x double>, ptr @out_v2f64, align 32
  %memory_factor_v2f64_0 = extractelement <2 x double> %memory_factor_v2f64, i32 0
  %ok_memory_factor_v2f64_0 = fcmp oeq double %memory_factor_v2f64_0, 0x4014000000000000
  %fail30 = call i32 @check(i1 %ok_memory_factor_v2f64_0, ptr @name30)
  %sum30 = add i32 %sum29, %fail30
  %memory_factor_v2f64_1 = extractelement <2 x double> %memory_factor_v2f64, i32 1
  %ok_memory_factor_v2f64_1 = fcmp oeq double %memory_factor_v2f64_1, 0xC02C000000000000
  %fail31 = call i32 @check(i1 %ok_memory_factor_v2f64_1, ptr @name31)
  %sum31 = add i32 %sum30, %fail31
  call void @sub_v8f32(ptr @a_v8f32, ptr @b_v8f32, ptr @c_v8f32, ptr @out_v8f32)
  %sub_v8f32 = load <8 x float>, ptr @out_v8f32, align 32
  %sub_v8f32_0 = extractelement <8 x float> %sub_v8f32, i32 0
  %ok_sub_v8f32_0 = fcmp oeq float %sub_v8f32_0, 0xC01C000000000000
  %fail32 = call i32 @check(i1 %ok_sub_v8f32_0, ptr @name32)
  %sum32 = add i32 %sum31, %fail32
  %sub_v8f32_1 = extractelement <8 x float> %sub_v8f32, i32 1
  %ok_sub_v8f32_1 = fcmp oeq float %sub_v8f32_1, 0x4024000000000000
  %fail33 = call i32 @check(i1 %ok_sub_v8f32_1, ptr @name33)
  %sum33 = add i32 %sum32, %fail33
  %sub_v8f32_2 = extractelement <8 x float> %sub_v8f32, i32 2
  %ok_sub_v8f32_2 = fcmp oeq float %sub_v8f32_2, 0xC02E000000000000
  %fail34 = call i32 @check(i1 %ok_sub_v8f32_2, ptr @name34)
  %sum34 = add i32 %sum33, %fail34
  %sub_v8f32_3 = extractelement <8 x float> %sub_v8f32, i32 3
  %ok_sub_v8f32_3 = fcmp oeq float %sub_v8f32_3, 0x4030000000000000
  %fail35 = call i32 @check(i1 %ok_sub_v8f32_3, ptr @name35)
  %sum35 = add i32 %sum34, %fail35
  %sub_v8f32_4 = extractelement <8 x float> %sub_v8f32, i32 4
  %ok_sub_v8f32_4 = fcmp oeq float %sub_v8f32_4, 0xC037000000000000
  %fail36 = call i32 @check(i1 %ok_sub_v8f32_4, ptr @name36)
  %sum36 = add i32 %sum35, %fail36
  %sub_v8f32_5 = extractelement <8 x float> %sub_v8f32, i32 5
  %ok_sub_v8f32_5 = fcmp oeq float %sub_v8f32_5, 0x4036000000000000
  %fail37 = call i32 @check(i1 %ok_sub_v8f32_5, ptr @name37)
  %sum37 = add i32 %sum36, %fail37
  %sub_v8f32_6 = extractelement <8 x float> %sub_v8f32, i32 6
  %ok_sub_v8f32_6 = fcmp oeq float %sub_v8f32_6, 0xC03F000000000000
  %fail38 = call i32 @check(i1 %ok_sub_v8f32_6, ptr @name38)
  %sum38 = add i32 %sum37, %fail38
  %sub_v8f32_7 = extractelement <8 x float> %sub_v8f32, i32 7
  %ok_sub_v8f32_7 = fcmp oeq float %sub_v8f32_7, 0x403C000000000000
  %fail39 = call i32 @check(i1 %ok_sub_v8f32_7, ptr @name39)
  %sum39 = add i32 %sum38, %fail39
  call void @negsub_v8f32(ptr @a_v8f32, ptr @b_v8f32, ptr @c_v8f32, ptr @out_v8f32)
  %negsub_v8f32 = load <8 x float>, ptr @out_v8f32, align 32
  %negsub_v8f32_0 = extractelement <8 x float> %negsub_v8f32, i32 0
  %ok_negsub_v8f32_0 = fcmp oeq float %negsub_v8f32_0, 0x4014000000000000
  %fail40 = call i32 @check(i1 %ok_negsub_v8f32_0, ptr @name40)
  %sum40 = add i32 %sum39, %fail40
  %negsub_v8f32_1 = extractelement <8 x float> %negsub_v8f32, i32 1
  %ok_negsub_v8f32_1 = fcmp oeq float %negsub_v8f32_1, 0xC02C000000000000
  %fail41 = call i32 @check(i1 %ok_negsub_v8f32_1, ptr @name41)
  %sum41 = add i32 %sum40, %fail41
  %negsub_v8f32_2 = extractelement <8 x float> %negsub_v8f32, i32 2
  %ok_negsub_v8f32_2 = fcmp oeq float %negsub_v8f32_2, 0x4022000000000000
  %fail42 = call i32 @check(i1 %ok_negsub_v8f32_2, ptr @name42)
  %sum42 = add i32 %sum41, %fail42
  %negsub_v8f32_3 = extractelement <8 x float> %negsub_v8f32, i32 3
  %ok_negsub_v8f32_3 = fcmp oeq float %negsub_v8f32_3, 0xC038000000000000
  %fail43 = call i32 @check(i1 %ok_negsub_v8f32_3, ptr @name43)
  %sum43 = add i32 %sum42, %fail43
  %negsub_v8f32_4 = extractelement <8 x float> %negsub_v8f32, i32 4
  %ok_negsub_v8f32_4 = fcmp oeq float %negsub_v8f32_4, 0x402A000000000000
  %fail44 = call i32 @check(i1 %ok_negsub_v8f32_4, ptr @name44)
  %sum44 = add i32 %sum43, %fail44
  %negsub_v8f32_5 = extractelement <8 x float> %negsub_v8f32, i32 5
  %ok_negsub_v8f32_5 = fcmp oeq float %negsub_v8f32_5, 0xC041000000000000
  %fail45 = call i32 @check(i1 %ok_negsub_v8f32_5, ptr @name45)
  %sum45 = add i32 %sum44, %fail45
  %negsub_v8f32_6 = extractelement <8 x float> %negsub_v8f32, i32 6
  %ok_negsub_v8f32_6 = fcmp oeq float %negsub_v8f32_6, 0x4031000000000000
  %fail46 = call i32 @check(i1 %ok_negsub_v8f32_6, ptr @name46)
  %sum46 = add i32 %sum45, %fail46
  %negsub_v8f32_7 = extractelement <8 x float> %negsub_v8f32, i32 7
  %ok_negsub_v8f32_7 = fcmp oeq float %negsub_v8f32_7, 0xC046000000000000
  %fail47 = call i32 @check(i1 %ok_negsub_v8f32_7, ptr @name47)
  %sum47 = add i32 %sum46, %fail47
  call void @memory_addend_v8f32(ptr @a_v8f32, ptr @b_v8f32, ptr @c_v8f32, ptr @out_v8f32)
  %memory_addend_v8f32 = load <8 x float>, ptr @out_v8f32, align 32
  %memory_addend_v8f32_0 = extractelement <8 x float> %memory_addend_v8f32, i32 0
  %ok_memory_addend_v8f32_0 = fcmp oeq float %memory_addend_v8f32_0, 0xC01C000000000000
  %fail48 = call i32 @check(i1 %ok_memory_addend_v8f32_0, ptr @name48)
  %sum48 = add i32 %sum47, %fail48
  %memory_addend_v8f32_1 = extractelement <8 x float> %memory_addend_v8f32, i32 1
  %ok_memory_addend_v8f32_1 = fcmp oeq float %memory_addend_v8f32_1, 0x4024000000000000
  %fail49 = call i32 @check(i1 %ok_memory_addend_v8f32_1, ptr @name49)
  %sum49 = add i32 %sum48, %fail49
  %memory_addend_v8f32_2 = extractelement <8 x float> %memory_addend_v8f32, i32 2
  %ok_memory_addend_v8f32_2 = fcmp oeq float %memory_addend_v8f32_2, 0xC02E000000000000
  %fail50 = call i32 @check(i1 %ok_memory_addend_v8f32_2, ptr @name50)
  %sum50 = add i32 %sum49, %fail50
  %memory_addend_v8f32_3 = extractelement <8 x float> %memory_addend_v8f32, i32 3
  %ok_memory_addend_v8f32_3 = fcmp oeq float %memory_addend_v8f32_3, 0x4030000000000000
  %fail51 = call i32 @check(i1 %ok_memory_addend_v8f32_3, ptr @name51)
  %sum51 = add i32 %sum50, %fail51
  %memory_addend_v8f32_4 = extractelement <8 x float> %memory_addend_v8f32, i32 4
  %ok_memory_addend_v8f32_4 = fcmp oeq float %memory_addend_v8f32_4, 0xC037000000000000
  %fail52 = call i32 @check(i1 %ok_memory_addend_v8f32_4, ptr @name52)
  %sum52 = add i32 %sum51, %fail52
  %memory_addend_v8f32_5 = extractelement <8 x float> %memory_addend_v8f32, i32 5
  %ok_memory_addend_v8f32_5 = fcmp oeq float %memory_addend_v8f32_5, 0x4036000000000000
  %fail53 = call i32 @check(i1 %ok_memory_addend_v8f32_5, ptr @name53)
  %sum53 = add i32 %sum52, %fail53
  %memory_addend_v8f32_6 = extractelement <8 x float> %memory_addend_v8f32, i32 6
  %ok_memory_addend_v8f32_6 = fcmp oeq float %memory_addend_v8f32_6, 0xC03F000000000000
  %fail54 = call i32 @check(i1 %ok_memory_addend_v8f32_6, ptr @name54)
  %sum54 = add i32 %sum53, %fail54
  %memory_addend_v8f32_7 = extractelement <8 x float> %memory_addend_v8f32, i32 7
  %ok_memory_addend_v8f32_7 = fcmp oeq float %memory_addend_v8f32_7, 0x403C000000000000
  %fail55 = call i32 @check(i1 %ok_memory_addend_v8f32_7, ptr @name55)
  %sum55 = add i32 %sum54, %fail55
  call void @memory_factor_v8f32(ptr @a_v8f32, ptr @b_v8f32, ptr @c_v8f32, ptr @out_v8f32)
  %memory_factor_v8f32 = load <8 x float>, ptr @out_v8f32, align 32
  %memory_factor_v8f32_0 = extractelement <8 x float> %memory_factor_v8f32, i32 0
  %ok_memory_factor_v8f32_0 = fcmp oeq float %memory_factor_v8f32_0, 0x4014000000000000
  %fail56 = call i32 @check(i1 %ok_memory_factor_v8f32_0, ptr @name56)
  %sum56 = add i32 %sum55, %fail56
  %memory_factor_v8f32_1 = extractelement <8 x float> %memory_factor_v8f32, i32 1
  %ok_memory_factor_v8f32_1 = fcmp oeq float %memory_factor_v8f32_1, 0xC02C000000000000
  %fail57 = call i32 @check(i1 %ok_memory_factor_v8f32_1, ptr @name57)
  %sum57 = add i32 %sum56, %fail57
  %memory_factor_v8f32_2 = extractelement <8 x float> %memory_factor_v8f32, i32 2
  %ok_memory_factor_v8f32_2 = fcmp oeq float %memory_factor_v8f32_2, 0x4022000000000000
  %fail58 = call i32 @check(i1 %ok_memory_factor_v8f32_2, ptr @name58)
  %sum58 = add i32 %sum57, %fail58
  %memory_factor_v8f32_3 = extractelement <8 x float> %memory_factor_v8f32, i32 3
  %ok_memory_factor_v8f32_3 = fcmp oeq float %memory_factor_v8f32_3, 0xC038000000000000
  %fail59 = call i32 @check(i1 %ok_memory_factor_v8f32_3, ptr @name59)
  %sum59 = add i32 %sum58, %fail59
  %memory_factor_v8f32_4 = extractelement <8 x float> %memory_factor_v8f32, i32 4
  %ok_memory_factor_v8f32_4 = fcmp oeq float %memory_factor_v8f32_4, 0x402A000000000000
  %fail60 = call i32 @check(i1 %ok_memory_factor_v8f32_4, ptr @name60)
  %sum60 = add i32 %sum59, %fail60
  %memory_factor_v8f32_5 = extractelement <8 x float> %memory_factor_v8f32, i32 5
  %ok_memory_factor_v8f32_5 = fcmp oeq float %memory_factor_v8f32_5, 0xC041000000000000
  %fail61 = call i32 @check(i1 %ok_memory_factor_v8f32_5, ptr @name61)
  %sum61 = add i32 %sum60, %fail61
  %memory_factor_v8f32_6 = extractelement <8 x float> %memory_factor_v8f32, i32 6
  %ok_memory_factor_v8f32_6 = fcmp oeq float %memory_factor_v8f32_6, 0x4031000000000000
  %fail62 = call i32 @check(i1 %ok_memory_factor_v8f32_6, ptr @name62)
  %sum62 = add i32 %sum61, %fail62
  %memory_factor_v8f32_7 = extractelement <8 x float> %memory_factor_v8f32, i32 7
  %ok_memory_factor_v8f32_7 = fcmp oeq float %memory_factor_v8f32_7, 0xC046000000000000
  %fail63 = call i32 @check(i1 %ok_memory_factor_v8f32_7, ptr @name63)
  %sum63 = add i32 %sum62, %fail63
  call void @sub_v4f64(ptr @a_v4f64, ptr @b_v4f64, ptr @c_v4f64, ptr @out_v4f64)
  %sub_v4f64 = load <4 x double>, ptr @out_v4f64, align 32
  %sub_v4f64_0 = extractelement <4 x double> %sub_v4f64, i32 0
  %ok_sub_v4f64_0 = fcmp oeq double %sub_v4f64_0, 0xC01C000000000000
  %fail64 = call i32 @check(i1 %ok_sub_v4f64_0, ptr @name64)
  %sum64 = add i32 %sum63, %fail64
  %sub_v4f64_1 = extractelement <4 x double> %sub_v4f64, i32 1
  %ok_sub_v4f64_1 = fcmp oeq double %sub_v4f64_1, 0x4024000000000000
  %fail65 = call i32 @check(i1 %ok_sub_v4f64_1, ptr @name65)
  %sum65 = add i32 %sum64, %fail65
  %sub_v4f64_2 = extractelement <4 x double> %sub_v4f64, i32 2
  %ok_sub_v4f64_2 = fcmp oeq double %sub_v4f64_2, 0xC02E000000000000
  %fail66 = call i32 @check(i1 %ok_sub_v4f64_2, ptr @name66)
  %sum66 = add i32 %sum65, %fail66
  %sub_v4f64_3 = extractelement <4 x double> %sub_v4f64, i32 3
  %ok_sub_v4f64_3 = fcmp oeq double %sub_v4f64_3, 0x4030000000000000
  %fail67 = call i32 @check(i1 %ok_sub_v4f64_3, ptr @name67)
  %sum67 = add i32 %sum66, %fail67
  call void @negsub_v4f64(ptr @a_v4f64, ptr @b_v4f64, ptr @c_v4f64, ptr @out_v4f64)
  %negsub_v4f64 = load <4 x double>, ptr @out_v4f64, align 32
  %negsub_v4f64_0 = extractelement <4 x double> %negsub_v4f64, i32 0
  %ok_negsub_v4f64_0 = fcmp oeq double %negsub_v4f64_0, 0x4014000000000000
  %fail68 = call i32 @check(i1 %ok_negsub_v4f64_0, ptr @name68)
  %sum68 = add i32 %sum67, %fail68
  %negsub_v4f64_1 = extractelement <4 x double> %negsub_v4f64, i32 1
  %ok_negsub_v4f64_1 = fcmp oeq double %negsub_v4f64_1, 0xC02C000000000000
  %fail69 = call i32 @check(i1 %ok_negsub_v4f64_1, ptr @name69)
  %sum69 = add i32 %sum68, %fail69
  %negsub_v4f64_2 = extractelement <4 x double> %negsub_v4f64, i32 2
  %ok_negsub_v4f64_2 = fcmp oeq double %negsub_v4f64_2, 0x4022000000000000
  %fail70 = call i32 @check(i1 %ok_negsub_v4f64_2, ptr @name70)
  %sum70 = add i32 %sum69, %fail70
  %negsub_v4f64_3 = extractelement <4 x double> %negsub_v4f64, i32 3
  %ok_negsub_v4f64_3 = fcmp oeq double %negsub_v4f64_3, 0xC038000000000000
  %fail71 = call i32 @check(i1 %ok_negsub_v4f64_3, ptr @name71)
  %sum71 = add i32 %sum70, %fail71
  call void @memory_addend_v4f64(ptr @a_v4f64, ptr @b_v4f64, ptr @c_v4f64, ptr @out_v4f64)
  %memory_addend_v4f64 = load <4 x double>, ptr @out_v4f64, align 32
  %memory_addend_v4f64_0 = extractelement <4 x double> %memory_addend_v4f64, i32 0
  %ok_memory_addend_v4f64_0 = fcmp oeq double %memory_addend_v4f64_0, 0xC01C000000000000
  %fail72 = call i32 @check(i1 %ok_memory_addend_v4f64_0, ptr @name72)
  %sum72 = add i32 %sum71, %fail72
  %memory_addend_v4f64_1 = extractelement <4 x double> %memory_addend_v4f64, i32 1
  %ok_memory_addend_v4f64_1 = fcmp oeq double %memory_addend_v4f64_1, 0x4024000000000000
  %fail73 = call i32 @check(i1 %ok_memory_addend_v4f64_1, ptr @name73)
  %sum73 = add i32 %sum72, %fail73
  %memory_addend_v4f64_2 = extractelement <4 x double> %memory_addend_v4f64, i32 2
  %ok_memory_addend_v4f64_2 = fcmp oeq double %memory_addend_v4f64_2, 0xC02E000000000000
  %fail74 = call i32 @check(i1 %ok_memory_addend_v4f64_2, ptr @name74)
  %sum74 = add i32 %sum73, %fail74
  %memory_addend_v4f64_3 = extractelement <4 x double> %memory_addend_v4f64, i32 3
  %ok_memory_addend_v4f64_3 = fcmp oeq double %memory_addend_v4f64_3, 0x4030000000000000
  %fail75 = call i32 @check(i1 %ok_memory_addend_v4f64_3, ptr @name75)
  %sum75 = add i32 %sum74, %fail75
  call void @memory_factor_v4f64(ptr @a_v4f64, ptr @b_v4f64, ptr @c_v4f64, ptr @out_v4f64)
  %memory_factor_v4f64 = load <4 x double>, ptr @out_v4f64, align 32
  %memory_factor_v4f64_0 = extractelement <4 x double> %memory_factor_v4f64, i32 0
  %ok_memory_factor_v4f64_0 = fcmp oeq double %memory_factor_v4f64_0, 0x4014000000000000
  %fail76 = call i32 @check(i1 %ok_memory_factor_v4f64_0, ptr @name76)
  %sum76 = add i32 %sum75, %fail76
  %memory_factor_v4f64_1 = extractelement <4 x double> %memory_factor_v4f64, i32 1
  %ok_memory_factor_v4f64_1 = fcmp oeq double %memory_factor_v4f64_1, 0xC02C000000000000
  %fail77 = call i32 @check(i1 %ok_memory_factor_v4f64_1, ptr @name77)
  %sum77 = add i32 %sum76, %fail77
  %memory_factor_v4f64_2 = extractelement <4 x double> %memory_factor_v4f64, i32 2
  %ok_memory_factor_v4f64_2 = fcmp oeq double %memory_factor_v4f64_2, 0x4022000000000000
  %fail78 = call i32 @check(i1 %ok_memory_factor_v4f64_2, ptr @name78)
  %sum78 = add i32 %sum77, %fail78
  %memory_factor_v4f64_3 = extractelement <4 x double> %memory_factor_v4f64, i32 3
  %ok_memory_factor_v4f64_3 = fcmp oeq double %memory_factor_v4f64_3, 0xC038000000000000
  %fail79 = call i32 @check(i1 %ok_memory_factor_v4f64_3, ptr @name79)
  %sum79 = add i32 %sum78, %fail79
  %fusedf32 = call float @sub_f32(float 0x3FF0000020000000, float 0x3FEFFFFFC0000000, float 0x3FF0000000000000)
  %bits_fusedf32 = bitcast float %fusedf32 to i32
  %ok_fusedf32 = icmp eq i32 %bits_fusedf32, 2826960896
  %fail80 = call i32 @check(i1 %ok_fusedf32, ptr @name80)
  %sum80 = add i32 %sum79, %fail80
  %negative_zerof32 = call float @sub_f32(float 0x8000000000000000, float 0x4000000000000000, float 0x0000000000000000)
  %bits_negative_zerof32 = bitcast float %negative_zerof32 to i32
  %ok_negative_zerof32 = icmp eq i32 %bits_negative_zerof32, 2147483648
  %fail81 = call i32 @check(i1 %ok_negative_zerof32, ptr @name81)
  %sum81 = add i32 %sum80, %fail81
  %positive_zerof32 = call float @sub_f32(float 0x8000000000000000, float 0x4000000000000000, float 0x8000000000000000)
  %bits_positive_zerof32 = bitcast float %positive_zerof32 to i32
  %ok_positive_zerof32 = icmp eq i32 %bits_positive_zerof32, 0
  %fail82 = call i32 @check(i1 %ok_positive_zerof32, ptr @name82)
  %sum82 = add i32 %sum81, %fail82
  %negsub_cancelf32 = call float @negsub_f32(float 0x4000000000000000, float 0x4008000000000000, float 0xC018000000000000)
  %bits_negsub_cancelf32 = bitcast float %negsub_cancelf32 to i32
  %ok_negsub_cancelf32 = icmp eq i32 %bits_negsub_cancelf32, 0
  %fail83 = call i32 @check(i1 %ok_negsub_cancelf32, ptr @name83)
  %sum83 = add i32 %sum82, %fail83
  %negsub_negative_zerof32 = call float @negsub_f32(float 0x0000000000000000, float 0x4000000000000000, float 0x0000000000000000)
  %bits_negsub_negative_zerof32 = bitcast float %negsub_negative_zerof32 to i32
  %ok_negsub_negative_zerof32 = icmp eq i32 %bits_negsub_negative_zerof32, 2147483648
  %fail84 = call i32 @check(i1 %ok_negsub_negative_zerof32, ptr @name84)
  %sum84 = add i32 %sum83, %fail84
  %negsub_positive_zerof32 = call float @negsub_f32(float 0x8000000000000000, float 0x4000000000000000, float 0x0000000000000000)
  %bits_negsub_positive_zerof32 = bitcast float %negsub_positive_zerof32 to i32
  %ok_negsub_positive_zerof32 = icmp eq i32 %bits_negsub_positive_zerof32, 0
  %fail85 = call i32 @check(i1 %ok_negsub_positive_zerof32, ptr @name85)
  %sum85 = add i32 %sum84, %fail85
  %nanf32 = call float @sub_f32(float 0x7FF0000000000000, float 0.0, float 1.0)
  %ok_nanf32 = fcmp uno float %nanf32, %nanf32
  %fail86 = call i32 @check(i1 %ok_nanf32, ptr @name86)
  %sum86 = add i32 %sum85, %fail86
  %fusedf64 = call double @sub_f64(double 0x3FF0000000000001, double 0x3FEFFFFFFFFFFFFE, double 0x3FF0000000000000)
  %bits_fusedf64 = bitcast double %fusedf64 to i64
  %ok_fusedf64 = icmp eq i64 %bits_fusedf64, 13362180094408261632
  %fail87 = call i32 @check(i1 %ok_fusedf64, ptr @name87)
  %sum87 = add i32 %sum86, %fail87
  %negative_zerof64 = call double @sub_f64(double 0x8000000000000000, double 0x4000000000000000, double 0x0000000000000000)
  %bits_negative_zerof64 = bitcast double %negative_zerof64 to i64
  %ok_negative_zerof64 = icmp eq i64 %bits_negative_zerof64, 9223372036854775808
  %fail88 = call i32 @check(i1 %ok_negative_zerof64, ptr @name88)
  %sum88 = add i32 %sum87, %fail88
  %positive_zerof64 = call double @sub_f64(double 0x8000000000000000, double 0x4000000000000000, double 0x8000000000000000)
  %bits_positive_zerof64 = bitcast double %positive_zerof64 to i64
  %ok_positive_zerof64 = icmp eq i64 %bits_positive_zerof64, 0
  %fail89 = call i32 @check(i1 %ok_positive_zerof64, ptr @name89)
  %sum89 = add i32 %sum88, %fail89
  %negsub_cancelf64 = call double @negsub_f64(double 0x4000000000000000, double 0x4008000000000000, double 0xC018000000000000)
  %bits_negsub_cancelf64 = bitcast double %negsub_cancelf64 to i64
  %ok_negsub_cancelf64 = icmp eq i64 %bits_negsub_cancelf64, 0
  %fail90 = call i32 @check(i1 %ok_negsub_cancelf64, ptr @name90)
  %sum90 = add i32 %sum89, %fail90
  %negsub_negative_zerof64 = call double @negsub_f64(double 0x0000000000000000, double 0x4000000000000000, double 0x0000000000000000)
  %bits_negsub_negative_zerof64 = bitcast double %negsub_negative_zerof64 to i64
  %ok_negsub_negative_zerof64 = icmp eq i64 %bits_negsub_negative_zerof64, 9223372036854775808
  %fail91 = call i32 @check(i1 %ok_negsub_negative_zerof64, ptr @name91)
  %sum91 = add i32 %sum90, %fail91
  %negsub_positive_zerof64 = call double @negsub_f64(double 0x8000000000000000, double 0x4000000000000000, double 0x0000000000000000)
  %bits_negsub_positive_zerof64 = bitcast double %negsub_positive_zerof64 to i64
  %ok_negsub_positive_zerof64 = icmp eq i64 %bits_negsub_positive_zerof64, 0
  %fail92 = call i32 @check(i1 %ok_negsub_positive_zerof64, ptr @name92)
  %sum92 = add i32 %sum91, %fail92
  %nanf64 = call double @sub_f64(double 0x7FF0000000000000, double 0.0, double 1.0)
  %ok_nanf64 = fcmp uno double %nanf64, %nanf64
  %fail93 = call i32 @check(i1 %ok_nanf64, ptr @name93)
  %sum93 = add i32 %sum92, %fail93
  %product_addend = call double @product_addend(double 2.0, double 3.0, double 5.0, double 4.0)
  %ok_product_addend = fcmp oeq double %product_addend, -14.0
  %fail94 = call i32 @check(i1 %ok_product_addend, ptr @name94)
  %sum94 = add i32 %sum93, %fail94
  %without_fma = call double @without_fma(double 2.0, double 3.0, double 5.0, double 4.0)
  %ok_without_fma = fcmp oeq double %without_fma, -14.0
  %fail95 = call i32 @check(i1 %ok_without_fma, ptr @name95)
  %sum95 = add i32 %sum94, %fail95
  %shared_product = call double @shared_product(double 2.0, double 3.0, double 5.0, double 4.0, ptr @slot)
  %ok_shared_product = fcmp oeq double %shared_product, -14.0
  %fail96 = call i32 @check(i1 %ok_shared_product, ptr @name96)
  %sum96 = add i32 %sum95, %fail96
  %stored_product = load double, ptr @slot
  %ok_stored = fcmp oeq double %stored_product, -20.0
  %fail97 = call i32 @check(i1 %ok_stored, ptr @name97)
  %sum97 = add i32 %sum96, %fail97
  %shared_neg = call double @shared_negation(double 2.0, double 3.0, double 5.0, ptr @slot)
  %ok_shared_neg = fcmp oeq double %shared_neg, 1.0
  %fail98 = call i32 @check(i1 %ok_shared_neg, ptr @name98)
  %sum98 = add i32 %sum97, %fail98
  %stored_neg = load double, ptr @slot
  %ok_stored_neg = fcmp oeq double %stored_neg, -5.0
  %fail99 = call i32 @check(i1 %ok_stored_neg, ptr @name99)
  %sum99 = add i32 %sum98, %fail99
  call void @splat_product_addend(ptr @a_v4f64, ptr @b_v4f64, double 2.0, ptr @c_v4f64, ptr @out_v4f64)
  %splat_result = load <4 x double>, ptr @out_v4f64, align 32
  %splat_lane0 = extractelement <4 x double> %splat_result, i32 0
  %ok_splat0 = fcmp oeq double %splat_lane0, 0xC020000000000000
  %fail100 = call i32 @check(i1 %ok_splat0, ptr @name100)
  %sum100 = add i32 %sum99, %fail100
  %splat_lane1 = extractelement <4 x double> %splat_result, i32 1
  %ok_splat1 = fcmp oeq double %splat_lane1, 0x4020000000000000
  %fail101 = call i32 @check(i1 %ok_splat1, ptr @name101)
  %sum101 = add i32 %sum100, %fail101
  %splat_lane2 = extractelement <4 x double> %splat_result, i32 2
  %ok_splat2 = fcmp oeq double %splat_lane2, 0xC032000000000000
  %fail102 = call i32 @check(i1 %ok_splat2, ptr @name102)
  %sum102 = add i32 %sum101, %fail102
  %splat_lane3 = extractelement <4 x double> %splat_result, i32 3
  %ok_splat3 = fcmp oeq double %splat_lane3, 0x4028000000000000
  %fail103 = call i32 @check(i1 %ok_splat3, ptr @name103)
  %sum103 = add i32 %sum102, %fail103
  store double 5.0, ptr @slot
  %barrier = call double @load_barrier(double 2.0, ptr @slot)
  %barrier_ok = fcmp oeq double %barrier, 79.0
  %fail104 = call i32 @check(i1 %barrier_ok, ptr @name104)
  %sum104 = add i32 %sum103, %fail104
  call void @vector_load_barrier(ptr @a_v2f64, ptr @b_v2f64, ptr @out_v2f64)
  %barrier_vec = load <2 x double>, ptr @out_v2f64, align 32
  %barrier_lane0 = extractelement <2 x double> %barrier_vec, i32 0
  %barrier_ok0 = fcmp oeq double %barrier_lane0, 0xC060000000000000
  %fail105 = call i32 @check(i1 %barrier_ok0, ptr @name105)
  %sum105 = add i32 %sum104, %fail105
  %barrier_lane1 = extractelement <2 x double> %barrier_vec, i32 1
  %barrier_ok1 = fcmp oeq double %barrier_lane1, 0x4039000000000000
  %fail106 = call i32 @check(i1 %barrier_ok1, ptr @name106)
  %sum106 = add i32 %sum105, %fail106
  store double 5.0, ptr @slot
  %shared_load_result = call double @shared_load(double 2.0, double 3.0, ptr @slot, ptr @slot)
  %shared_load_ok = fcmp oeq double %shared_load_result, 1.0
  %fail107 = call i32 @check(i1 %shared_load_ok, ptr @name107)
  %sum107 = add i32 %sum106, %fail107
  %shared_load_stored = load double, ptr @slot
  %shared_load_stored_ok = fcmp oeq double %shared_load_stored, -5.0
  %fail108 = call i32 @check(i1 %shared_load_stored_ok, ptr @name108)
  %sum108 = add i32 %sum107, %fail108
  ret i32 %sum108
}
