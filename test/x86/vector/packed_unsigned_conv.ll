; Independently written unsigned conversion boundary cases.
target triple = "x86_64-unknown-linux-gnu"
target datalayout = "e-p:64:64-i64:64-n8:16:32:64-S128"
define void @tofp_float2_0(ptr %in, ptr %out) #0 {
  %a = load <2 x i32>, ptr %in, align 1
  %b = uitofp <2 x i32> %a to <2 x float>
  store <2 x float> %b, ptr %out, align 1
  ret void
}
define void @tou32_float2_0(ptr %in, ptr %out) #0 {
  %a = load <2 x float>, ptr %in, align 1
  %b = fptoui <2 x float> %a to <2 x i32>
  store <2 x i32> %b, ptr %out, align 1
  ret void
}
define void @tofp_float4_0(ptr %in, ptr %out) #0 {
  %a = load <4 x i32>, ptr %in, align 1
  %b = uitofp <4 x i32> %a to <4 x float>
  store <4 x float> %b, ptr %out, align 1
  ret void
}
define void @tou32_float4_0(ptr %in, ptr %out) #0 {
  %a = load <4 x float>, ptr %in, align 1
  %b = fptoui <4 x float> %a to <4 x i32>
  store <4 x i32> %b, ptr %out, align 1
  ret void
}
define void @tofp_float8_0(ptr %in, ptr %out) #0 {
  %a = load <8 x i32>, ptr %in, align 1
  %b = uitofp <8 x i32> %a to <8 x float>
  store <8 x float> %b, ptr %out, align 1
  ret void
}
define void @tou32_float8_0(ptr %in, ptr %out) #0 {
  %a = load <8 x float>, ptr %in, align 1
  %b = fptoui <8 x float> %a to <8 x i32>
  store <8 x i32> %b, ptr %out, align 1
  ret void
}
define void @tofp_double2_0(ptr %in, ptr %out) #0 {
  %a = load <2 x i32>, ptr %in, align 1
  %b = uitofp <2 x i32> %a to <2 x double>
  store <2 x double> %b, ptr %out, align 1
  ret void
}
define void @tou32_double2_0(ptr %in, ptr %out) #0 {
  %a = load <2 x double>, ptr %in, align 1
  %b = fptoui <2 x double> %a to <2 x i32>
  store <2 x i32> %b, ptr %out, align 1
  ret void
}
define void @tofp_double4_0(ptr %in, ptr %out) #0 {
  %a = load <4 x i32>, ptr %in, align 1
  %b = uitofp <4 x i32> %a to <4 x double>
  store <4 x double> %b, ptr %out, align 1
  ret void
}
define void @tou32_double4_0(ptr %in, ptr %out) #0 {
  %a = load <4 x double>, ptr %in, align 1
  %b = fptoui <4 x double> %a to <4 x i32>
  store <4 x i32> %b, ptr %out, align 1
  ret void
}
define void @tofp_double8_0(ptr %in, ptr %out) #0 {
  %a = load <8 x i32>, ptr %in, align 1
  %b = uitofp <8 x i32> %a to <8 x double>
  store <8 x double> %b, ptr %out, align 1
  ret void
}
define void @tou32_double8_0(ptr %in, ptr %out) #0 {
  %a = load <8 x double>, ptr %in, align 1
  %b = fptoui <8 x double> %a to <8 x i32>
  store <8 x i32> %b, ptr %out, align 1
  ret void
}
define void @tofp_float2_1(ptr %in, ptr %out) #1 {
  %a = load <2 x i32>, ptr %in, align 1
  %b = uitofp <2 x i32> %a to <2 x float>
  store <2 x float> %b, ptr %out, align 1
  ret void
}
define void @tou32_float2_1(ptr %in, ptr %out) #1 {
  %a = load <2 x float>, ptr %in, align 1
  %b = fptoui <2 x float> %a to <2 x i32>
  store <2 x i32> %b, ptr %out, align 1
  ret void
}
define void @tofp_float4_1(ptr %in, ptr %out) #1 {
  %a = load <4 x i32>, ptr %in, align 1
  %b = uitofp <4 x i32> %a to <4 x float>
  store <4 x float> %b, ptr %out, align 1
  ret void
}
define void @tou32_float4_1(ptr %in, ptr %out) #1 {
  %a = load <4 x float>, ptr %in, align 1
  %b = fptoui <4 x float> %a to <4 x i32>
  store <4 x i32> %b, ptr %out, align 1
  ret void
}
define void @tofp_float8_1(ptr %in, ptr %out) #1 {
  %a = load <8 x i32>, ptr %in, align 1
  %b = uitofp <8 x i32> %a to <8 x float>
  store <8 x float> %b, ptr %out, align 1
  ret void
}
define void @tou32_float8_1(ptr %in, ptr %out) #1 {
  %a = load <8 x float>, ptr %in, align 1
  %b = fptoui <8 x float> %a to <8 x i32>
  store <8 x i32> %b, ptr %out, align 1
  ret void
}
define void @tofp_double2_1(ptr %in, ptr %out) #1 {
  %a = load <2 x i32>, ptr %in, align 1
  %b = uitofp <2 x i32> %a to <2 x double>
  store <2 x double> %b, ptr %out, align 1
  ret void
}
define void @tou32_double2_1(ptr %in, ptr %out) #1 {
  %a = load <2 x double>, ptr %in, align 1
  %b = fptoui <2 x double> %a to <2 x i32>
  store <2 x i32> %b, ptr %out, align 1
  ret void
}
define void @tofp_double4_1(ptr %in, ptr %out) #1 {
  %a = load <4 x i32>, ptr %in, align 1
  %b = uitofp <4 x i32> %a to <4 x double>
  store <4 x double> %b, ptr %out, align 1
  ret void
}
define void @tou32_double4_1(ptr %in, ptr %out) #1 {
  %a = load <4 x double>, ptr %in, align 1
  %b = fptoui <4 x double> %a to <4 x i32>
  store <4 x i32> %b, ptr %out, align 1
  ret void
}
define void @tofp_double8_1(ptr %in, ptr %out) #1 {
  %a = load <8 x i32>, ptr %in, align 1
  %b = uitofp <8 x i32> %a to <8 x double>
  store <8 x double> %b, ptr %out, align 1
  ret void
}
define void @tou32_double8_1(ptr %in, ptr %out) #1 {
  %a = load <8 x double>, ptr %in, align 1
  %b = fptoui <8 x double> %a to <8 x i32>
  store <8 x i32> %b, ptr %out, align 1
  ret void
}
define void @tofp_float2_2(ptr %in, ptr %out) #2 {
  %a = load <2 x i32>, ptr %in, align 1
  %b = uitofp <2 x i32> %a to <2 x float>
  store <2 x float> %b, ptr %out, align 1
  ret void
}
define void @tou32_float2_2(ptr %in, ptr %out) #2 {
  %a = load <2 x float>, ptr %in, align 1
  %b = fptoui <2 x float> %a to <2 x i32>
  store <2 x i32> %b, ptr %out, align 1
  ret void
}
define void @tofp_float4_2(ptr %in, ptr %out) #2 {
  %a = load <4 x i32>, ptr %in, align 1
  %b = uitofp <4 x i32> %a to <4 x float>
  store <4 x float> %b, ptr %out, align 1
  ret void
}
define void @tou32_float4_2(ptr %in, ptr %out) #2 {
  %a = load <4 x float>, ptr %in, align 1
  %b = fptoui <4 x float> %a to <4 x i32>
  store <4 x i32> %b, ptr %out, align 1
  ret void
}
define void @tofp_float8_2(ptr %in, ptr %out) #2 {
  %a = load <8 x i32>, ptr %in, align 1
  %b = uitofp <8 x i32> %a to <8 x float>
  store <8 x float> %b, ptr %out, align 1
  ret void
}
define void @tou32_float8_2(ptr %in, ptr %out) #2 {
  %a = load <8 x float>, ptr %in, align 1
  %b = fptoui <8 x float> %a to <8 x i32>
  store <8 x i32> %b, ptr %out, align 1
  ret void
}
define void @tofp_double2_2(ptr %in, ptr %out) #2 {
  %a = load <2 x i32>, ptr %in, align 1
  %b = uitofp <2 x i32> %a to <2 x double>
  store <2 x double> %b, ptr %out, align 1
  ret void
}
define void @tou32_double2_2(ptr %in, ptr %out) #2 {
  %a = load <2 x double>, ptr %in, align 1
  %b = fptoui <2 x double> %a to <2 x i32>
  store <2 x i32> %b, ptr %out, align 1
  ret void
}
define void @tofp_double4_2(ptr %in, ptr %out) #2 {
  %a = load <4 x i32>, ptr %in, align 1
  %b = uitofp <4 x i32> %a to <4 x double>
  store <4 x double> %b, ptr %out, align 1
  ret void
}
define void @tou32_double4_2(ptr %in, ptr %out) #2 {
  %a = load <4 x double>, ptr %in, align 1
  %b = fptoui <4 x double> %a to <4 x i32>
  store <4 x i32> %b, ptr %out, align 1
  ret void
}
define void @tofp_double8_2(ptr %in, ptr %out) #2 {
  %a = load <8 x i32>, ptr %in, align 1
  %b = uitofp <8 x i32> %a to <8 x double>
  store <8 x double> %b, ptr %out, align 1
  ret void
}
define void @tou32_double8_2(ptr %in, ptr %out) #2 {
  %a = load <8 x double>, ptr %in, align 1
  %b = fptoui <8 x double> %a to <8 x i32>
  store <8 x i32> %b, ptr %out, align 1
  ret void
}
define void @nonnegative_float4(ptr %in, ptr %out) #0 {
  %a = load <4 x i32>, ptr %in, align 1
  %b = uitofp nneg <4 x i32> %a to <4 x float>
  store <4 x float> %b, ptr %out, align 1
  ret void
}
attributes #0 = { "target-cpu"="x86-64" "target-features"="+avx,+avx2,+avx512f,+avx512vl" }
attributes #1 = { "target-cpu"="x86-64" "target-features"="+avx,+avx2,-avx512f,-avx512vl" }
attributes #2 = { "target-cpu"="x86-64" "target-features"="+avx,+avx2,+avx512f,-avx512vl" }
