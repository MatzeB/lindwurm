target triple = "x86_64-unknown-linux-gnu"
target datalayout = "e-m:e-i64:64-f80:128-n8:16:32:64-S128"
define void @convert_sse2_i32_f32(ptr %input, ptr %output, i64 %n, float %bias) "target-features"="+sse2,-avx" {
entry:
 %empty = icmp eq i64 %n, 0
 br i1 %empty, label %exit, label %loop
loop:
 %i = phi i64 [0, %entry], [%next, %loop]
 %p = getelementptr i32, ptr %input, i64 %i
 %x = load i32, ptr %p, align 1
 %f = sitofp i32 %x to float
 %r = fadd float %f, %bias
 %out = getelementptr float, ptr %output, i64 %i
 store float %r, ptr %out, align 1
 %next = add i64 %i, 1
 %done = icmp eq i64 %next, %n
 br i1 %done, label %exit, label %loop
exit:
 ret void
}
define void @convert_sse2_i32_f64(ptr %input, ptr %output, i64 %n, double %bias) "target-features"="+sse2,-avx" {
entry:
 %empty = icmp eq i64 %n, 0
 br i1 %empty, label %exit, label %loop
loop:
 %i = phi i64 [0, %entry], [%next, %loop]
 %p = getelementptr i32, ptr %input, i64 %i
 %x = load i32, ptr %p, align 1
 %f = sitofp i32 %x to double
 %r = fadd double %f, %bias
 %out = getelementptr double, ptr %output, i64 %i
 store double %r, ptr %out, align 1
 %next = add i64 %i, 1
 %done = icmp eq i64 %next, %n
 br i1 %done, label %exit, label %loop
exit:
 ret void
}
define void @convert_sse2_i64_f32(ptr %input, ptr %output, i64 %n, float %bias) "target-features"="+sse2,-avx" {
entry:
 %empty = icmp eq i64 %n, 0
 br i1 %empty, label %exit, label %loop
loop:
 %i = phi i64 [0, %entry], [%next, %loop]
 %p = getelementptr i64, ptr %input, i64 %i
 %x = load i64, ptr %p, align 1
 %f = sitofp i64 %x to float
 %r = fadd float %f, %bias
 %out = getelementptr float, ptr %output, i64 %i
 store float %r, ptr %out, align 1
 %next = add i64 %i, 1
 %done = icmp eq i64 %next, %n
 br i1 %done, label %exit, label %loop
exit:
 ret void
}
define void @convert_sse2_i64_f64(ptr %input, ptr %output, i64 %n, double %bias) "target-features"="+sse2,-avx" {
entry:
 %empty = icmp eq i64 %n, 0
 br i1 %empty, label %exit, label %loop
loop:
 %i = phi i64 [0, %entry], [%next, %loop]
 %p = getelementptr i64, ptr %input, i64 %i
 %x = load i64, ptr %p, align 1
 %f = sitofp i64 %x to double
 %r = fadd double %f, %bias
 %out = getelementptr double, ptr %output, i64 %i
 store double %r, ptr %out, align 1
 %next = add i64 %i, 1
 %done = icmp eq i64 %next, %n
 br i1 %done, label %exit, label %loop
exit:
 ret void
}
define void @convert_avx_i32_f32(ptr %input, ptr %output, i64 %n, float %bias) "target-features"="+avx" {
entry:
 %empty = icmp eq i64 %n, 0
 br i1 %empty, label %exit, label %loop
loop:
 %i = phi i64 [0, %entry], [%next, %loop]
 %p = getelementptr i32, ptr %input, i64 %i
 %x = load i32, ptr %p, align 1
 %f = sitofp i32 %x to float
 %r = fadd float %f, %bias
 %out = getelementptr float, ptr %output, i64 %i
 store float %r, ptr %out, align 1
 %next = add i64 %i, 1
 %done = icmp eq i64 %next, %n
 br i1 %done, label %exit, label %loop
exit:
 ret void
}
define void @convert_avx_i32_f64(ptr %input, ptr %output, i64 %n, double %bias) "target-features"="+avx" {
entry:
 %empty = icmp eq i64 %n, 0
 br i1 %empty, label %exit, label %loop
loop:
 %i = phi i64 [0, %entry], [%next, %loop]
 %p = getelementptr i32, ptr %input, i64 %i
 %x = load i32, ptr %p, align 1
 %f = sitofp i32 %x to double
 %r = fadd double %f, %bias
 %out = getelementptr double, ptr %output, i64 %i
 store double %r, ptr %out, align 1
 %next = add i64 %i, 1
 %done = icmp eq i64 %next, %n
 br i1 %done, label %exit, label %loop
exit:
 ret void
}
define void @convert_avx_i64_f32(ptr %input, ptr %output, i64 %n, float %bias) "target-features"="+avx" {
entry:
 %empty = icmp eq i64 %n, 0
 br i1 %empty, label %exit, label %loop
loop:
 %i = phi i64 [0, %entry], [%next, %loop]
 %p = getelementptr i64, ptr %input, i64 %i
 %x = load i64, ptr %p, align 1
 %f = sitofp i64 %x to float
 %r = fadd float %f, %bias
 %out = getelementptr float, ptr %output, i64 %i
 store float %r, ptr %out, align 1
 %next = add i64 %i, 1
 %done = icmp eq i64 %next, %n
 br i1 %done, label %exit, label %loop
exit:
 ret void
}
define void @convert_avx_i64_f64(ptr %input, ptr %output, i64 %n, double %bias) "target-features"="+avx" {
entry:
 %empty = icmp eq i64 %n, 0
 br i1 %empty, label %exit, label %loop
loop:
 %i = phi i64 [0, %entry], [%next, %loop]
 %p = getelementptr i64, ptr %input, i64 %i
 %x = load i64, ptr %p, align 1
 %f = sitofp i64 %x to double
 %r = fadd double %f, %bias
 %out = getelementptr double, ptr %output, i64 %i
 store double %r, ptr %out, align 1
 %next = add i64 %i, 1
 %done = icmp eq i64 %next, %n
 br i1 %done, label %exit, label %loop
exit:
 ret void
}

; Volatile, shared and narrow loads cannot become full-width CVTSI memory inputs.
define float @convert_volatile(ptr %p) "target-features"="+avx" {
 %x = load volatile i32, ptr %p
 %f = sitofp i32 %x to float
 ret float %f
}
define double @convert_shared(ptr %p, ptr %out) "target-features"="+avx" {
 %x = load i64, ptr %p
 store i64 %x, ptr %out
 %f = sitofp i64 %x to double
 ret double %f
}
define float @convert_narrow(ptr %p) "target-features"="+avx" {
 %x = load i16, ptr %p, align 1
 %f = sitofp i16 %x to float
 ret float %f
}
define float @convert_unsigned(ptr %p) "target-features"="+avx" {
 %x = load i32, ptr %p
 %f = uitofp i32 %x to float
 ret float %f
}
define float @convert_nneg(ptr %p) "target-features"="+avx" {
 %x = load i32, ptr %p
 %f = uitofp nneg i32 %x to float
 ret float %f
}

; Folding must keep the load before a later store, even when the pointers alias.
define float @convert_before_store(ptr %p, ptr %q, i32 %replacement) "target-features"="+avx" {
 %x = load i32, ptr %p
 store i32 %replacement, ptr %q
 %f = sitofp i32 %x to float
 ret float %f
}
