target triple = "x86_64-unknown-linux-gnu"

@normal_failure = private constant [13 x i8] c"frexp normal\00"
@subnormal_failure = private constant [16 x i8] c"frexp subnormal\00"
@zero_failure = private constant [11 x i8] c"frexp zero\00"
@fp80_failure = private constant [11 x i8] c"frexp fp80\00"
declare float @decompose_float(float, ptr)
declare double @decompose_double(double, ptr)
declare x86_fp80 @decompose_fp80(x86_fp80, ptr)
declare i32 @puts(ptr)

define i32 @check(i1 %ok, ptr %name) {
  br i1 %ok, label %pass, label %fail
pass:
  ret i32 0
fail:
  call i32 @puts(ptr %name)
  ret i32 1
}

define i32 @main() {
  %exp = alloca i32, align 4
  %f = call float @decompose_float(float -1.200000e+01, ptr %exp)
  %e = load i32, ptr %exp, align 4
  %a = fcmp oeq float %f, -7.500000e-01
  %b = icmp eq i32 %e, 4
  %ab = and i1 %a, %b
  %r0 = call i32 @check(i1 %ab, ptr @normal_failure)
  %d = call double @decompose_double(double 0x0000000000000001, ptr %exp)
  %de = load i32, ptr %exp, align 4
  %c = fcmp oeq double %d, 5.000000e-01
  %n = icmp eq i32 %de, -1073
  %cn = and i1 %c, %n
  %r1 = call i32 @check(i1 %cn, ptr @subnormal_failure)
  %z = call double @decompose_double(double -0.0, ptr %exp)
  %ze = load i32, ptr %exp, align 4
  %bits = bitcast double %z to i64
  %dz = icmp eq i64 %bits, -9223372036854775808
  %ez = icmp eq i32 %ze, 0
  %both = and i1 %dz, %ez
  %r2 = call i32 @check(i1 %both, ptr @zero_failure)
  %wide = call x86_fp80 @decompose_fp80(x86_fp80 0xK4001C000000000000000, ptr %exp)
  %we = load i32, ptr %exp, align 4
  %wf = fcmp oeq x86_fp80 %wide, 0xK3FFEC000000000000000
  %wp = icmp eq i32 %we, 3
  %wb = and i1 %wf, %wp
  %r3 = call i32 @check(i1 %wb, ptr @fp80_failure)
  %r = add i32 %r0, %r1
  %last = add i32 %r2, %r3
  %result = add i32 %r, %last
  ret i32 %result
}
