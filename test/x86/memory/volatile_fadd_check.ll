target triple = "x86_64-unknown-linux-gnu"
target datalayout = "e-m:e-i64:64-f80:128-n8:16:32:64-S128"

@failure = private constant [14 x i8] c"volatile fadd\00"
declare i32 @puts(ptr)
declare float @volatile_add_f32(ptr, float)
declare float @volatile_add_constant_f32(ptr)
declare float @volatile_add_overwrite_f32(ptr, float)
declare float @volatile_add_dependent_f32(ptr, ptr)
declare float @volatile_add_shared_f32(ptr, float, ptr)
declare float @volatile_add_branch_f32(ptr, float, i1)
declare double @volatile_add_f64(ptr, double)
declare double @volatile_add_constant_f64(ptr)
declare double @volatile_add_overwrite_f64(ptr, double)
declare double @volatile_add_dependent_f64(ptr, ptr)
declare double @volatile_add_shared_f64(ptr, double, ptr)
declare double @volatile_add_branch_f64(ptr, double, i1)

define i32 @check(i1 %ok) {
  br i1 %ok, label %pass, label %fail
fail:
  %ignored = call i32 @puts(ptr @failure)
  ret i32 1
pass:
  ret i32 0
}
@bits_f32 = private constant [11 x i32] [i32 0, i32 -2147483648, i32 1, i32 -2147483647, i32 1065353216, i32 2139095039, i32 -8388609, i32 2139095040, i32 -8388608, i32 2139095041, i32 2143289344]

define i32 @run_f32() {
entry:
  %slot = alloca float
  %out = alloca float
  br label %loop
loop:
  %i = phi i64 [0, %entry], [%next, %loop]
  %failures = phi i32 [0, %entry], [%total, %loop]
  %ptr = getelementptr [11 x i32], ptr @bits_f32, i64 0, i64 %i
  %bits = load i32, ptr %ptr
  %x = bitcast i32 %bits to float
  store volatile float %x, ptr %slot
  %r0 = call float @volatile_add_f32(ptr %slot, float 0.0)
  %ref0 = fadd float %x, 0.0
  %rb0 = bitcast float %r0 to i32
  %eb0 = bitcast float %ref0 to i32
  %equal0 = icmp eq i32 %rb0, %eb0
  %ra0 = and i32 %rb0, 2147483647
  %ea0 = and i32 %eb0, 2147483647
  %rn0 = icmp ugt i32 %ra0, 2139095040
  %en0 = icmp ugt i32 %ea0, 2139095040
  %nan0 = and i1 %rn0, %en0
  %ok0 = or i1 %equal0, %nan0
  %f0 = call i32 @check(i1 %ok0)
  %sum0 = add i32 %failures, %f0
  store volatile float %x, ptr %slot
  %r1 = call float @volatile_add_constant_f32(ptr %slot)
  %ref1 = fadd float %x, 1.5
  %rb1 = bitcast float %r1 to i32
  %eb1 = bitcast float %ref1 to i32
  %equal1 = icmp eq i32 %rb1, %eb1
  %ra1 = and i32 %rb1, 2147483647
  %ea1 = and i32 %eb1, 2147483647
  %rn1 = icmp ugt i32 %ra1, 2139095040
  %en1 = icmp ugt i32 %ea1, 2139095040
  %nan1 = and i1 %rn1, %en1
  %ok1 = or i1 %equal1, %nan1
  %f1 = call i32 @check(i1 %ok1)
  %sum1 = add i32 %sum0, %f1
  store volatile float %x, ptr %slot
  %r2 = call float @volatile_add_overwrite_f32(ptr %slot, float 0.0)
  %ref2 = fadd float %x, 0.0
  %rb2 = bitcast float %r2 to i32
  %eb2 = bitcast float %ref2 to i32
  %equal2 = icmp eq i32 %rb2, %eb2
  %ra2 = and i32 %rb2, 2147483647
  %ea2 = and i32 %eb2, 2147483647
  %rn2 = icmp ugt i32 %ra2, 2139095040
  %en2 = icmp ugt i32 %ea2, 2139095040
  %nan2 = and i1 %rn2, %en2
  %ok2 = or i1 %equal2, %nan2
  %f2 = call i32 @check(i1 %ok2)
  %sum2 = add i32 %sum1, %f2
  %after2 = load volatile i32, ptr %slot
  %aok2 = icmp eq i32 %after2, 1120272384
  %af2 = call i32 @check(i1 %aok2)
  %asum2 = add i32 %sum2, %af2
  store volatile float %x, ptr %slot
  %r3 = call float @volatile_add_dependent_f32(ptr %slot, ptr %slot)
  %ref3 = fadd float %x, 99.0
  %rb3 = bitcast float %r3 to i32
  %eb3 = bitcast float %ref3 to i32
  %equal3 = icmp eq i32 %rb3, %eb3
  %ra3 = and i32 %rb3, 2147483647
  %ea3 = and i32 %eb3, 2147483647
  %rn3 = icmp ugt i32 %ra3, 2139095040
  %en3 = icmp ugt i32 %ea3, 2139095040
  %nan3 = and i1 %rn3, %en3
  %ok3 = or i1 %equal3, %nan3
  %f3 = call i32 @check(i1 %ok3)
  %sum3 = add i32 %asum2, %f3
  %after3 = load volatile i32, ptr %slot
  %aok3 = icmp eq i32 %after3, 1120272384
  %af3 = call i32 @check(i1 %aok3)
  %asum3 = add i32 %sum3, %af3
  store volatile float %x, ptr %slot
  %r4 = call float @volatile_add_shared_f32(ptr %slot, float 0.0, ptr %out)
  %ref4 = fadd float %x, 0.0
  %rb4 = bitcast float %r4 to i32
  %eb4 = bitcast float %ref4 to i32
  %equal4 = icmp eq i32 %rb4, %eb4
  %ra4 = and i32 %rb4, 2147483647
  %ea4 = and i32 %eb4, 2147483647
  %rn4 = icmp ugt i32 %ra4, 2139095040
  %en4 = icmp ugt i32 %ea4, 2139095040
  %nan4 = and i1 %rn4, %en4
  %ok4 = or i1 %equal4, %nan4
  %f4 = call i32 @check(i1 %ok4)
  %sum4 = add i32 %asum3, %f4
  %outbits = load volatile i32, ptr %out
  %outok = icmp eq i32 %outbits, %bits
  %outf = call i32 @check(i1 %outok)
  %outsum = add i32 %sum4, %outf
  store volatile float %x, ptr %slot
  %r5 = call float @volatile_add_branch_f32(ptr %slot, float 0.0, i1 true)
  %ref5 = fadd float %x, 0.0
  %rb5 = bitcast float %r5 to i32
  %eb5 = bitcast float %ref5 to i32
  %equal5 = icmp eq i32 %rb5, %eb5
  %ra5 = and i32 %rb5, 2147483647
  %ea5 = and i32 %eb5, 2147483647
  %rn5 = icmp ugt i32 %ra5, 2139095040
  %en5 = icmp ugt i32 %ea5, 2139095040
  %nan5 = and i1 %rn5, %en5
  %ok5 = or i1 %equal5, %nan5
  %f5 = call i32 @check(i1 %ok5)
  %sum5 = add i32 %outsum, %f5
  %no = call float @volatile_add_branch_f32(ptr %slot, float -0.0, i1 false)
  %nobits = bitcast float %no to i32
  %nook = icmp eq i32 %nobits, -2147483648
  %nof = call i32 @check(i1 %nook)
  %total = add i32 %sum5, %nof
  %next = add i64 %i, 1
  %done = icmp eq i64 %next, 11
  br i1 %done, label %exit, label %loop
exit:
  ret i32 %total
}
@bits_f64 = private constant [11 x i64] [i64 0, i64 -9223372036854775808, i64 1, i64 -9223372036854775807, i64 4607182418800017408, i64 9218868437227405311, i64 -4503599627370497, i64 9218868437227405312, i64 -4503599627370496, i64 9218868437227405313, i64 9221120237041090560]

define i32 @run_f64() {
entry:
  %slot = alloca double
  %out = alloca double
  br label %loop
loop:
  %i = phi i64 [0, %entry], [%next, %loop]
  %failures = phi i32 [0, %entry], [%total, %loop]
  %ptr = getelementptr [11 x i64], ptr @bits_f64, i64 0, i64 %i
  %bits = load i64, ptr %ptr
  %x = bitcast i64 %bits to double
  store volatile double %x, ptr %slot
  %r0 = call double @volatile_add_f64(ptr %slot, double 0.0)
  %ref0 = fadd double %x, 0.0
  %rb0 = bitcast double %r0 to i64
  %eb0 = bitcast double %ref0 to i64
  %equal0 = icmp eq i64 %rb0, %eb0
  %ra0 = and i64 %rb0, 9223372036854775807
  %ea0 = and i64 %eb0, 9223372036854775807
  %rn0 = icmp ugt i64 %ra0, 9218868437227405312
  %en0 = icmp ugt i64 %ea0, 9218868437227405312
  %nan0 = and i1 %rn0, %en0
  %ok0 = or i1 %equal0, %nan0
  %f0 = call i32 @check(i1 %ok0)
  %sum0 = add i32 %failures, %f0
  store volatile double %x, ptr %slot
  %r1 = call double @volatile_add_constant_f64(ptr %slot)
  %ref1 = fadd double %x, 1.5
  %rb1 = bitcast double %r1 to i64
  %eb1 = bitcast double %ref1 to i64
  %equal1 = icmp eq i64 %rb1, %eb1
  %ra1 = and i64 %rb1, 9223372036854775807
  %ea1 = and i64 %eb1, 9223372036854775807
  %rn1 = icmp ugt i64 %ra1, 9218868437227405312
  %en1 = icmp ugt i64 %ea1, 9218868437227405312
  %nan1 = and i1 %rn1, %en1
  %ok1 = or i1 %equal1, %nan1
  %f1 = call i32 @check(i1 %ok1)
  %sum1 = add i32 %sum0, %f1
  store volatile double %x, ptr %slot
  %r2 = call double @volatile_add_overwrite_f64(ptr %slot, double 0.0)
  %ref2 = fadd double %x, 0.0
  %rb2 = bitcast double %r2 to i64
  %eb2 = bitcast double %ref2 to i64
  %equal2 = icmp eq i64 %rb2, %eb2
  %ra2 = and i64 %rb2, 9223372036854775807
  %ea2 = and i64 %eb2, 9223372036854775807
  %rn2 = icmp ugt i64 %ra2, 9218868437227405312
  %en2 = icmp ugt i64 %ea2, 9218868437227405312
  %nan2 = and i1 %rn2, %en2
  %ok2 = or i1 %equal2, %nan2
  %f2 = call i32 @check(i1 %ok2)
  %sum2 = add i32 %sum1, %f2
  %after2 = load volatile i64, ptr %slot
  %aok2 = icmp eq i64 %after2, 4636666922610458624
  %af2 = call i32 @check(i1 %aok2)
  %asum2 = add i32 %sum2, %af2
  store volatile double %x, ptr %slot
  %r3 = call double @volatile_add_dependent_f64(ptr %slot, ptr %slot)
  %ref3 = fadd double %x, 99.0
  %rb3 = bitcast double %r3 to i64
  %eb3 = bitcast double %ref3 to i64
  %equal3 = icmp eq i64 %rb3, %eb3
  %ra3 = and i64 %rb3, 9223372036854775807
  %ea3 = and i64 %eb3, 9223372036854775807
  %rn3 = icmp ugt i64 %ra3, 9218868437227405312
  %en3 = icmp ugt i64 %ea3, 9218868437227405312
  %nan3 = and i1 %rn3, %en3
  %ok3 = or i1 %equal3, %nan3
  %f3 = call i32 @check(i1 %ok3)
  %sum3 = add i32 %asum2, %f3
  %after3 = load volatile i64, ptr %slot
  %aok3 = icmp eq i64 %after3, 4636666922610458624
  %af3 = call i32 @check(i1 %aok3)
  %asum3 = add i32 %sum3, %af3
  store volatile double %x, ptr %slot
  %r4 = call double @volatile_add_shared_f64(ptr %slot, double 0.0, ptr %out)
  %ref4 = fadd double %x, 0.0
  %rb4 = bitcast double %r4 to i64
  %eb4 = bitcast double %ref4 to i64
  %equal4 = icmp eq i64 %rb4, %eb4
  %ra4 = and i64 %rb4, 9223372036854775807
  %ea4 = and i64 %eb4, 9223372036854775807
  %rn4 = icmp ugt i64 %ra4, 9218868437227405312
  %en4 = icmp ugt i64 %ea4, 9218868437227405312
  %nan4 = and i1 %rn4, %en4
  %ok4 = or i1 %equal4, %nan4
  %f4 = call i32 @check(i1 %ok4)
  %sum4 = add i32 %asum3, %f4
  %outbits = load volatile i64, ptr %out
  %outok = icmp eq i64 %outbits, %bits
  %outf = call i32 @check(i1 %outok)
  %outsum = add i32 %sum4, %outf
  store volatile double %x, ptr %slot
  %r5 = call double @volatile_add_branch_f64(ptr %slot, double 0.0, i1 true)
  %ref5 = fadd double %x, 0.0
  %rb5 = bitcast double %r5 to i64
  %eb5 = bitcast double %ref5 to i64
  %equal5 = icmp eq i64 %rb5, %eb5
  %ra5 = and i64 %rb5, 9223372036854775807
  %ea5 = and i64 %eb5, 9223372036854775807
  %rn5 = icmp ugt i64 %ra5, 9218868437227405312
  %en5 = icmp ugt i64 %ea5, 9218868437227405312
  %nan5 = and i1 %rn5, %en5
  %ok5 = or i1 %equal5, %nan5
  %f5 = call i32 @check(i1 %ok5)
  %sum5 = add i32 %outsum, %f5
  %no = call double @volatile_add_branch_f64(ptr %slot, double -0.0, i1 false)
  %nobits = bitcast double %no to i64
  %nook = icmp eq i64 %nobits, -9223372036854775808
  %nof = call i32 @check(i1 %nook)
  %total = add i32 %sum5, %nof
  %next = add i64 %i, 1
  %done = icmp eq i64 %next, 11
  br i1 %done, label %exit, label %loop
exit:
  ret i32 %total
}

define i32 @main() {
  %a = call i32 @run_f32()
  %b = call i32 @run_f64()
  %r = add i32 %a, %b
  ret i32 %r
}
