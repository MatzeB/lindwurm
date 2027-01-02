target datalayout = "e-m:e-i8:8:32-i16:16:32-i64:64-i128:128-n32:64-S128-Fn32"
target triple = "aarch64-unknown-linux-gnu"

; Functions of each "zero-call-used-regs" kind whose results leave in X0,
; X0 and X1, D0, D0 and D1, Q0, memory through X8, or through a sibling
; call, which the registers zeroed before the exit must leave intact.

define i64 @gpr_result(i64 %a, i64 %b, double %d) #0 {
  %m = mul i64 %a, %b
  %c = fptosi double %d to i64
  %s = add i64 %m, %c
  ret i64 %s
}

define i128 @pair_result(i64 %a, i64 %b) #1 {
  %x = zext i64 %a to i128
  %y = zext i64 %b to i128
  %m = mul i128 %x, %y
  %s = add i128 %m, 12345678901234567890
  ret i128 %s
}

define double @double_result(double %a, i64 %b) #2 {
  %c = sitofp i64 %b to double
  %s = fmul double %a, %c
  ret double %s
}

define { double, double } @double_pair_result(double %a, double %b) #3 {
  %s = fadd double %a, %b
  %d = fsub double %a, %b
  %r0 = insertvalue { double, double } poison, double %s, 0
  %r1 = insertvalue { double, double } %r0, double %d, 1
  ret { double, double } %r1
}

define <4 x i32> @vector_result(<4 x i32> %a, i32 %b) #4 {
  %i = insertelement <4 x i32> poison, i32 %b, i64 0
  %s = shufflevector <4 x i32> %i, <4 x i32> poison, <4 x i32> zeroinitializer
  %m = mul <4 x i32> %a, %s
  ret <4 x i32> %m
}

define void @memory_result(ptr sret([4 x i64]) %out, i64 %a) #7 {
  store i64 %a, ptr %out
  %p1 = getelementptr i64, ptr %out, i64 1
  %b = mul i64 %a, 3
  store i64 %b, ptr %p1
  %p2 = getelementptr i64, ptr %out, i64 2
  %c = xor i64 %a, -1
  store i64 %c, ptr %p2
  %p3 = getelementptr i64, ptr %out, i64 3
  store i64 7, ptr %p3
  ret void
}

define i64 @weighted(i64 %a, i64 %b, i64 %c, i64 %d, i64 %e, i64 %f, i64 %g, i64 %h) noinline {
  %s1 = mul i64 %b, 3
  %s2 = mul i64 %c, 5
  %s3 = mul i64 %d, 7
  %s4 = mul i64 %e, 11
  %s5 = mul i64 %f, 13
  %s6 = mul i64 %g, 17
  %s7 = mul i64 %h, 19
  %t1 = add i64 %a, %s1
  %t2 = add i64 %t1, %s2
  %t3 = add i64 %t2, %s3
  %t4 = add i64 %t3, %s4
  %t5 = add i64 %t4, %s5
  %t6 = add i64 %t5, %s6
  %t7 = add i64 %t6, %s7
  ret i64 %t7
}

define i64 @sibling_call(i64 %a, i64 %b) #5 {
  %x = add i64 %a, 1
  %y = sub i64 %b, 2
  %r = tail call i64 @weighted(i64 %x, i64 %y, i64 %a, i64 %b, i64 5, i64 6, i64 %x, i64 %y)
  ret i64 %r
}

define i64 @indirect_sibling_call(ptr %f, i64 %a, i64 %b) #6 {
  %r = tail call i64 %f(i64 %b, i64 %a, i64 1, i64 2, i64 3, i64 4, i64 %a, i64 %b)
  ret i64 %r
}

define i64 @two_returns(i64 %a, i64 %b) #7 {
  %c = icmp ugt i64 %a, %b
  br i1 %c, label %t, label %f
t:
  %m = mul i64 %a, %b
  ret i64 %m
f:
  %d = udiv i64 %b, %a
  ret i64 %d
}

define i64 @across_call(i64 %a, i64 %b) #3 {
  %r = call i64 @weighted(i64 %a, i64 %b, i64 1, i64 2, i64 3, i64 4, i64 5, i64 6)
  %s = add i64 %r, %a
  %t = mul i64 %s, %b
  ret i64 %t
}

attributes #0 = { "target-cpu"="neoverse-n1" "zero-call-used-regs"="used-gpr-arg" }
attributes #1 = { "target-cpu"="neoverse-n1" "zero-call-used-regs"="used-gpr" }
attributes #2 = { "target-cpu"="neoverse-n1" "zero-call-used-regs"="used-arg" }
attributes #3 = { "target-cpu"="neoverse-n1" "zero-call-used-regs"="used" }
attributes #4 = { "target-cpu"="neoverse-n1" "zero-call-used-regs"="all-gpr-arg" }
attributes #5 = { "target-cpu"="neoverse-n1" "zero-call-used-regs"="all-gpr" }
attributes #6 = { "target-cpu"="neoverse-n1" "zero-call-used-regs"="all-arg" }
attributes #7 = { "target-cpu"="neoverse-n1" "zero-call-used-regs"="all" }
