target triple = "x86_64-unknown-linux-gnu"

; Deliberately unaligned loads/stores. Higher SIMD extensions are disabled.
define void @signed_pair(ptr %in, ptr %out) #0 {
  %a = load <2 x i32>, ptr %in, align 1
  %r = sitofp <2 x i32> %a to <2 x double>
  store <2 x double> %r, ptr %out, align 1
  ret void
}

define void @unsigned_pair(ptr %in, ptr %out) #0 {
  %a = load <2 x i32>, ptr %in, align 1
  %r = uitofp nneg <2 x i32> %a to <2 x double>
  store <2 x double> %r, ptr %out, align 1
  ret void
}

define void @loop_pair(ptr %out) #0 {
entry:
  br label %loop
loop:
  %i = phi i32 [0, %entry], [%next, %loop]
  %v = phi <2 x i32> [<i32 -3, i32 0>, %entry], [%add, %loop]
  %r = sitofp <2 x i32> %v to <2 x double>
  %add = add <2 x i32> %v, <i32 1, i32 1>
  %next = add i32 %i, 1
  %done = icmp eq i32 %next, 6
  br i1 %done, label %exit, label %loop
exit:
  store <2 x double> %r, ptr %out, align 1
  ret void
}

define i32 @main() {
  %inbuf = alloca [16 x i8], align 16
  %outbuf = alloca [32 x i8], align 16
  %in = getelementptr i8, ptr %inbuf, i64 1
  %out = getelementptr i8, ptr %outbuf, i64 1
  %in1 = getelementptr i8, ptr %in, i64 4
  %out1 = getelementptr i8, ptr %out, i64 8
  %after = getelementptr i8, ptr %out, i64 16
  store i8 42, ptr %after
  store i32 -2147483648, ptr %in, align 1
  store i32 2147483647, ptr %in1, align 1
  call void @signed_pair(ptr %in, ptr %out)
  %s0 = load double, ptr %out, align 1
  %s1 = load double, ptr %out1, align 1
  %ok0 = fcmp oeq double %s0, -2147483648.0
  %ok1 = fcmp oeq double %s1, 2147483647.0
  store i32 0, ptr %in, align 1
  store i32 2147483647, ptr %in1, align 1
  call void @unsigned_pair(ptr %in, ptr %out)
  %u0 = load double, ptr %out, align 1
  %u1 = load double, ptr %out1, align 1
  %ok2 = fcmp oeq double %u0, 0.0
  %ok3 = fcmp oeq double %u1, 2147483647.0
  call void @loop_pair(ptr %out)
  %l0 = load double, ptr %out, align 1
  %l1 = load double, ptr %out1, align 1
  %ok4 = fcmp oeq double %l0, 2.0
  %ok5 = fcmp oeq double %l1, 5.0
  %canary = load i8, ptr %after
  %ok6 = icmp eq i8 %canary, 42
  %a = and i1 %ok0, %ok1
  %b = and i1 %ok2, %ok3
  %c = and i1 %ok4, %ok5
  %d = and i1 %a, %b
  %e = and i1 %c, %ok6
  %ok = and i1 %d, %e
  %status = select i1 %ok, i32 0, i32 1
  ret i32 %status
}

attributes #0 = { "target-cpu"="x86-64" "target-features"="+sse2,-sse3,-ssse3,-sse4.1,-sse4.2,-avx,-avx2,-fma" }
