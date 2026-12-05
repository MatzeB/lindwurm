target triple = "x86_64-unknown-linux-gnu"

define float @u32_f32_reg(i32 %x) #0 {
  %f = uitofp i32 %x to float
  ret float %f
}

define float @u32_f32_mem(ptr %p) #0 {
  %x = load i32, ptr %p, align 4
  %f = uitofp i32 %x to float
  ret float %f
}

define double @u32_f64_reg(i32 %x) #0 {
  %f = uitofp i32 %x to double
  ret double %f
}

define double @u32_f64_mem(ptr %p) #0 {
  %x = load i32, ptr %p, align 4
  %f = uitofp i32 %x to double
  ret double %f
}

define float @u64_f32_reg(i64 %x) #0 {
  %f = uitofp i64 %x to float
  ret float %f
}

define float @u64_f32_mem(ptr %p) #0 {
  %x = load i64, ptr %p, align 8
  %f = uitofp i64 %x to float
  ret float %f
}

define double @u64_f64_reg(i64 %x) #0 {
  %f = uitofp i64 %x to double
  ret double %f
}

define double @u64_f64_mem(ptr %p) #0 {
  %x = load i64, ptr %p, align 8
  %f = uitofp i64 %x to double
  ret double %f
}

define double @u64_f64_fallback(i64 %x) #1 {
  %f = uitofp i64 %x to double
  ret double %f
}

define double @u64_f64_nneg(i64 %x) #0 {
  %f = uitofp nneg i64 %x to double
  ret double %f
}

attributes #0 = { "target-cpu"="x86-64" "target-features"="+avx512f" }
attributes #1 = { "target-cpu"="x86-64" }
