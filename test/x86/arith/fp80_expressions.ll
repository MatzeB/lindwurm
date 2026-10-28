; Expressions keep extended precision and balance the x87 stack at boundaries.
target triple = "x86_64-unknown-linux-gnu"
target datalayout = "e-m:e-i64:64-f80:128-n8:16:32:64-S128"

define double @chain(double %x, double %y) {
  %a = fpext double %x to x86_fp80
  %b = fpext double %y to x86_fp80
  %sum = fadd x86_fp80 %a, %b
  %product = fmul x86_fp80 %sum, %b
  %difference = fsub x86_fp80 %product, %a
  %result = fptrunc x86_fp80 %difference to double
  ret double %result
}

define double @precision(double %x, double %y) {
  %a = fpext double %x to x86_fp80
  %b = fpext double %y to x86_fp80
  %sum = fadd x86_fp80 %a, %b
  %difference = fsub x86_fp80 %sum, %a
  %result = fptrunc x86_fp80 %difference to double
  ret double %result
}

define double @range(double %x, double %y) {
  %a = fpext double %x to x86_fp80
  %b = fpext double %y to x86_fp80
  %product = fmul x86_fp80 %a, %b
  %quotient = fdiv x86_fp80 %product, %a
  %result = fptrunc x86_fp80 %quotient to double
  ret double %result
}

define double @negate(double %x) {
  %a = fpext double %x to x86_fp80
  %negative = fneg x86_fp80 %a
  %result = fptrunc x86_fp80 %negative to double
  ret double %result
}

define i1 @compare_sum(double %x, double %y) {
  %a = fpext double %x to x86_fp80
  %b = fpext double %y to x86_fp80
  %sum = fadd x86_fp80 %a, %b
  %result = fcmp oeq x86_fp80 %sum, 0xK00000000000000000000
  ret i1 %result
}

define double @shared(double %x, double %y) {
  %a = fpext double %x to x86_fp80
  %b = fpext double %y to x86_fp80
  %sum = fadd x86_fp80 %a, %b
  %one = fsub x86_fp80 %sum, %a
  %two = fsub x86_fp80 %sum, %b
  %product = fmul x86_fp80 %one, %two
  %result = fptrunc x86_fp80 %product to double
  ret double %result
}

declare void @clobber()
define double @across_call(double %x, double %y) {
  %a = fpext double %x to x86_fp80
  %b = fpext double %y to x86_fp80
  %sum = fadd x86_fp80 %a, %b
  call void @clobber()
  %difference = fsub x86_fp80 %sum, %a
  %result = fptrunc x86_fp80 %difference to double
  ret double %result
}

define double @branch_phi(double %x, double %y, i1 %condition) {
entry:
  %a = fpext double %x to x86_fp80
  %b = fpext double %y to x86_fp80
  br i1 %condition, label %yes, label %no
yes:
  %sum = fadd x86_fp80 %a, %b
  br label %join
no:
  %difference = fsub x86_fp80 %a, %b
  br label %join
join:
  %value = phi x86_fp80 [%sum, %yes], [%difference, %no]
  %result = fptrunc x86_fp80 %value to double
  ret double %result
}

define i64 @integer_chain(i64 %x) "target-features"="+sse3" {
  %a = sitofp i64 %x to x86_fp80
  %sum = fadd x86_fp80 %a, 0xK3FFF8000000000000000
  %result = fptosi x86_fp80 %sum to i64
  ret i64 %result
}

; A deep expression must split before overflowing the physical register stack.
define double @deep(double %x) {
  %a = fpext double %x to x86_fp80
  %s0 = fadd x86_fp80 %a, 0xK3FFF8000000000000000
  %s1 = fadd x86_fp80 %s0, 0xK3FFF8000000000000000
  %s2 = fadd x86_fp80 %s1, 0xK3FFF8000000000000000
  %s3 = fadd x86_fp80 %s2, 0xK3FFF8000000000000000
  %s4 = fadd x86_fp80 %s3, 0xK3FFF8000000000000000
  %s5 = fadd x86_fp80 %s4, 0xK3FFF8000000000000000
  %s6 = fadd x86_fp80 %s5, 0xK3FFF8000000000000000
  %s7 = fadd x86_fp80 %s6, 0xK3FFF8000000000000000
  %s8 = fadd x86_fp80 %s7, 0xK3FFF8000000000000000
  %s9 = fadd x86_fp80 %s8, 0xK3FFF8000000000000000
  %s10 = fadd x86_fp80 %s9, 0xK3FFF8000000000000000
  %s11 = fadd x86_fp80 %s10, 0xK3FFF8000000000000000
  %s12 = fadd x86_fp80 %s11, 0xK3FFF8000000000000000
  %s13 = fadd x86_fp80 %s12, 0xK3FFF8000000000000000
  %s14 = fadd x86_fp80 %s13, 0xK3FFF8000000000000000
  %s15 = fadd x86_fp80 %s14, 0xK3FFF8000000000000000
  %s16 = fadd x86_fp80 %s15, 0xK3FFF8000000000000000
  %s17 = fadd x86_fp80 %s16, 0xK3FFF8000000000000000
  %s18 = fadd x86_fp80 %s17, 0xK3FFF8000000000000000
  %s19 = fadd x86_fp80 %s18, 0xK3FFF8000000000000000
  %r = fptrunc x86_fp80 %s19 to double
  ret double %r
}
