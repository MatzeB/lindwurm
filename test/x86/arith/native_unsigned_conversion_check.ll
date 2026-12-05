target triple = "x86_64-unknown-linux-gnu"


declare float @u32_f32_reg(i32)
declare float @u32_f32_mem(ptr)
declare double @u32_f64_reg(i32)
declare double @u32_f64_mem(ptr)
declare float @u64_f32_reg(i64)
declare float @u64_f32_mem(ptr)
declare double @u64_f64_reg(i64)
declare double @u64_f64_mem(ptr)
declare void @preserve_unsigned_conversions(ptr, i32, ptr, ptr)
declare i32 @puts(ptr)

define void @clobber_scalar_args(float %f, double %d) {
  call void asm sideeffect "xorps %xmm0, %xmm0\0A\09xorps %xmm1, %xmm1", "~{xmm0},~{xmm1}"()
  ret void
}

define i32 @check(i1 %ok, ptr %name) {
  br i1 %ok, label %pass, label %fail
fail:
  call i32 @puts(ptr %name)
  ret i32 1
pass:
  ret i32 0
}

@input0 = private constant i32 4294967295
@input1 = private constant i32 16777217
@input2 = private constant i64 18446744073709551615
@input3 = private constant i64 9007199254740995
@case0 = private constant [19 x i8] c"u32_f32_reg case 0\00"
@case1 = private constant [19 x i8] c"u32_f32_reg case 1\00"
@case2 = private constant [19 x i8] c"u32_f32_mem case 2\00"
@case3 = private constant [19 x i8] c"u32_f32_mem case 3\00"
@case4 = private constant [19 x i8] c"u32_f64_reg case 4\00"
@case5 = private constant [19 x i8] c"u32_f64_reg case 5\00"
@case6 = private constant [19 x i8] c"u32_f64_mem case 6\00"
@case7 = private constant [19 x i8] c"u32_f64_mem case 7\00"
@case8 = private constant [19 x i8] c"u64_f32_reg case 8\00"
@case9 = private constant [19 x i8] c"u64_f32_reg case 9\00"
@case10 = private constant [20 x i8] c"u64_f32_mem case 10\00"
@case11 = private constant [20 x i8] c"u64_f32_mem case 11\00"
@case12 = private constant [20 x i8] c"u64_f64_reg case 12\00"
@case13 = private constant [20 x i8] c"u64_f64_reg case 13\00"
@case14 = private constant [20 x i8] c"u64_f64_mem case 14\00"
@case15 = private constant [20 x i8] c"u64_f64_mem case 15\00"
@case16 = private constant [18 x i8] c"float across call\00"
@case17 = private constant [19 x i8] c"double across call\00"

define i32 @main() {
  %result0 = call float @u32_f32_reg(i32 4294967295)
  %bits0 = bitcast float %result0 to i32
  %ok0 = icmp eq i32 %bits0, 1333788672
  %failed0 = call i32 @check(i1 %ok0, ptr @case0)
  %sum0 = add i32 0, %failed0
  %result1 = call float @u32_f32_reg(i32 16777217)
  %bits1 = bitcast float %result1 to i32
  %ok1 = icmp eq i32 %bits1, 1266679808
  %failed1 = call i32 @check(i1 %ok1, ptr @case1)
  %sum1 = add i32 %sum0, %failed1
  %result2 = call float @u32_f32_mem(ptr @input0)
  %bits2 = bitcast float %result2 to i32
  %ok2 = icmp eq i32 %bits2, 1333788672
  %failed2 = call i32 @check(i1 %ok2, ptr @case2)
  %sum2 = add i32 %sum1, %failed2
  %result3 = call float @u32_f32_mem(ptr @input1)
  %bits3 = bitcast float %result3 to i32
  %ok3 = icmp eq i32 %bits3, 1266679808
  %failed3 = call i32 @check(i1 %ok3, ptr @case3)
  %sum3 = add i32 %sum2, %failed3
  %result4 = call double @u32_f64_reg(i32 4294967295)
  %bits4 = bitcast double %result4 to i64
  %ok4 = icmp eq i64 %bits4, 4751297606873776128
  %failed4 = call i32 @check(i1 %ok4, ptr @case4)
  %sum4 = add i32 %sum3, %failed4
  %result5 = call double @u32_f64_reg(i32 16777217)
  %bits5 = bitcast double %result5 to i64
  %ok5 = icmp eq i64 %bits5, 4715268810125344768
  %failed5 = call i32 @check(i1 %ok5, ptr @case5)
  %sum5 = add i32 %sum4, %failed5
  %result6 = call double @u32_f64_mem(ptr @input0)
  %bits6 = bitcast double %result6 to i64
  %ok6 = icmp eq i64 %bits6, 4751297606873776128
  %failed6 = call i32 @check(i1 %ok6, ptr @case6)
  %sum6 = add i32 %sum5, %failed6
  %result7 = call double @u32_f64_mem(ptr @input1)
  %bits7 = bitcast double %result7 to i64
  %ok7 = icmp eq i64 %bits7, 4715268810125344768
  %failed7 = call i32 @check(i1 %ok7, ptr @case7)
  %sum7 = add i32 %sum6, %failed7
  %result8 = call float @u64_f32_reg(i64 18446744073709551615)
  %bits8 = bitcast float %result8 to i32
  %ok8 = icmp eq i32 %bits8, 1602224128
  %failed8 = call i32 @check(i1 %ok8, ptr @case8)
  %sum8 = add i32 %sum7, %failed8
  %result9 = call float @u64_f32_reg(i64 9007199254740995)
  %bits9 = bitcast float %result9 to i32
  %ok9 = icmp eq i32 %bits9, 1509949440
  %failed9 = call i32 @check(i1 %ok9, ptr @case9)
  %sum9 = add i32 %sum8, %failed9
  %result10 = call float @u64_f32_mem(ptr @input2)
  %bits10 = bitcast float %result10 to i32
  %ok10 = icmp eq i32 %bits10, 1602224128
  %failed10 = call i32 @check(i1 %ok10, ptr @case10)
  %sum10 = add i32 %sum9, %failed10
  %result11 = call float @u64_f32_mem(ptr @input3)
  %bits11 = bitcast float %result11 to i32
  %ok11 = icmp eq i32 %bits11, 1509949440
  %failed11 = call i32 @check(i1 %ok11, ptr @case11)
  %sum11 = add i32 %sum10, %failed11
  %result12 = call double @u64_f64_reg(i64 18446744073709551615)
  %bits12 = bitcast double %result12 to i64
  %ok12 = icmp eq i64 %bits12, 4895412794951729152
  %failed12 = call i32 @check(i1 %ok12, ptr @case12)
  %sum12 = add i32 %sum11, %failed12
  %result13 = call double @u64_f64_reg(i64 9007199254740995)
  %bits13 = bitcast double %result13 to i64
  %ok13 = icmp eq i64 %bits13, 4845873199050653698
  %failed13 = call i32 @check(i1 %ok13, ptr @case13)
  %sum13 = add i32 %sum12, %failed13
  %result14 = call double @u64_f64_mem(ptr @input2)
  %bits14 = bitcast double %result14 to i64
  %ok14 = icmp eq i64 %bits14, 4895412794951729152
  %failed14 = call i32 @check(i1 %ok14, ptr @case14)
  %sum14 = add i32 %sum13, %failed14
  %result15 = call double @u64_f64_mem(ptr @input3)
  %bits15 = bitcast double %result15 to i64
  %ok15 = icmp eq i64 %bits15, 4845873199050653698
  %failed15 = call i32 @check(i1 %ok15, ptr @case15)
  %sum15 = add i32 %sum14, %failed15
  %outf = alloca float, align 4
  %outd = alloca double, align 8
  call void @preserve_unsigned_conversions(ptr @input2, i32 4294967295, ptr %outf, ptr %outd)
  %bits16 = load i32, ptr %outf, align 4
  %ok16 = icmp eq i32 %bits16, 1602224128
  %failed16 = call i32 @check(i1 %ok16, ptr @case16)
  %sum16 = add i32 %sum15, %failed16
  %bits17 = load i64, ptr %outd, align 8
  %ok17 = icmp eq i64 %bits17, 4751297606873776128
  %failed17 = call i32 @check(i1 %ok17, ptr @case17)
  %sum17 = add i32 %sum16, %failed17
  ret i32 %sum17
}
