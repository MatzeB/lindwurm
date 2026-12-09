target triple = "x86_64-unknown-linux-gnu"

@double_fail = private unnamed_addr constant [14 x i8] c"AVX CVTTPD2DQ\00"
@float_fail = private unnamed_addr constant [14 x i8] c"AVX CVTTPS2DQ\00"

declare i32 @puts(ptr)

define internal i32 @check(i1 %ok, ptr %message) {
  br i1 %ok, label %pass, label %fail
fail:
  call i32 @puts(ptr %message)
  ret i32 1
pass:
  ret i32 0
}

@doubles = private constant <4 x double> <double -4.9, double 6.8, double 0x7FF8000000000000, double 2147483648.0>, align 32
@floats = private constant <8 x float> <float -3.5, float 1.25, float 0.0, float -0.0, float 0x7FF0000000000000, float 0xFFF0000000000000, float 15.5, float -23.25>, align 32
@out = private global <8 x i32> zeroinitializer, align 32

declare <4 x i32> @llvm.x86.avx.cvtt.pd2dq.256(<4 x double>)
declare <8 x i32> @llvm.x86.avx.cvtt.ps2dq.256(<8 x float>)
declare i1 @llvm.vector.reduce.and.v4i1(<4 x i1>)
declare i1 @llvm.vector.reduce.and.v8i1(<8 x i1>)

define void @pd(ptr %p, ptr %dst) #0 {
  %a = load <4 x double>, ptr %p, align 1
  %r = call <4 x i32> @llvm.x86.avx.cvtt.pd2dq.256(<4 x double> %a)
  store <4 x i32> %r, ptr %dst, align 16
  ret void
}

define <8 x i32> @ps_reg(<8 x float> %a) #0 {
  %r = call <8 x i32> @llvm.x86.avx.cvtt.ps2dq.256(<8 x float> %a)
  ret <8 x i32> %r
}

define void @ps(ptr %p, ptr %dst) #0 {
  %a = load <8 x float>, ptr %p, align 1
  %r = call <8 x i32> @llvm.x86.avx.cvtt.ps2dq.256(<8 x float> %a)
  store <8 x i32> %r, ptr %dst, align 32
  ret void
}

define i32 @main() {
  call void @pd(ptr @doubles, ptr @out)
  %d = load <4 x i32>, ptr @out, align 32
  %dc = icmp eq <4 x i32> %d, <i32 -4, i32 6, i32 -2147483648, i32 -2147483648>
  %dok = call i1 @llvm.vector.reduce.and.v4i1(<4 x i1> %dc)
  %de = call i32 @check(i1 %dok, ptr @double_fail)
  call void @ps(ptr @floats, ptr @out)
  %s = load <8 x i32>, ptr @out, align 32
  %sc = icmp eq <8 x i32> %s, <i32 -3, i32 1, i32 0, i32 0, i32 -2147483648, i32 -2147483648, i32 15, i32 -23>
  %sok = call i1 @llvm.vector.reduce.and.v8i1(<8 x i1> %sc)
  %se = call i32 @check(i1 %sok, ptr @float_fail)
  %status = add i32 %de, %se
  ret i32 %status
}

attributes #0 = { "target-cpu"="sandybridge" }
