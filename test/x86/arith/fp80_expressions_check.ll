; Standalone runtime checker; no host-language floating-point oracle.
target triple = "x86_64-unknown-linux-gnu"
target datalayout = "e-m:e-i64:64-f80:128-n8:16:32:64-S128"
@failures = internal global i32 0
declare i32 @puts(ptr)
declare double @chain(double, double)
declare double @precision(double, double)
declare double @range(double, double)
declare double @negate(double)
declare double @shared(double, double)
declare double @across_call(double, double)
declare double @branch_phi(double, double, i1)
declare i1 @compare_sum(double, double)
declare double @deep(double)
declare i64 @integer_chain(i64)

define void @clobber() {
 call void asm sideeffect "fninit; pxor %xmm0, %xmm0", "~{xmm0}"()
 ret void
}
@name0 = private constant [6 x i8] c"chain\00"
@name1 = private constant [24 x i8] c"precision beyond double\00"
@name2 = private constant [28 x i8] c"precision at extended limit\00"
@name3 = private constant [18 x i8] c"extended exponent\00"
@name4 = private constant [18 x i8] c"shared expression\00"
@name5 = private constant [22 x i8] c"preserved across call\00"
@name6 = private constant [11 x i8] c"branch yes\00"
@name7 = private constant [10 x i8] c"branch no\00"
@name8 = private constant [16 x i8] c"integer maximum\00"
@name9 = private constant [17 x i8] c"integer negative\00"
@name10 = private constant [17 x i8] c"deep stack bound\00"
@name11 = private constant [17 x i8] c"comparison equal\00"
@name12 = private constant [21 x i8] c"comparison unordered\00"
@name13 = private constant [22 x i8] c"comparison infinities\00"
@negative_zero = private constant [14 x i8] c"negative zero\00"
@positive_zero = private constant [14 x i8] c"positive zero\00"
@nan = private constant [14 x i8] c"NaN preserved\00"

define internal void @check(i1 %ok, ptr %name) {
entry:
 br i1 %ok, label %done, label %failed
failed:
 %unused = call i32 @puts(ptr %name)
 %n = load i32, ptr @failures
 %next = add i32 %n, 1
 store i32 %next, ptr @failures
 br label %done
done:
 ret void
}
define internal void @run() {
 %r0 = call double @chain(double 3.0, double 2.0)
 %ok0 = fcmp oeq double %r0, 7.0
 call void @check(i1 %ok0, ptr @name0)
 %r1 = call double @precision(double 0x4340000000000000, double 1.0)
 %ok1 = fcmp oeq double %r1, 1.0
 call void @check(i1 %ok1, ptr @name1)
 %r2 = call double @precision(double 0x43E0000000000000, double 1.0)
 %ok2 = fcmp oeq double %r2, 1.0
 call void @check(i1 %ok2, ptr @name2)
 %r3 = call double @range(double 1.0e+308, double 4.0)
 %ok3 = fcmp oeq double %r3, 4.0
 call void @check(i1 %ok3, ptr @name3)
 %r4 = call double @shared(double 2.0, double 3.0)
 %ok4 = fcmp oeq double %r4, 6.0
 call void @check(i1 %ok4, ptr @name4)
 %r5 = call double @across_call(double 0x4340000000000000, double 1.0)
 %ok5 = fcmp oeq double %r5, 1.0
 call void @check(i1 %ok5, ptr @name5)
 %r6 = call double @branch_phi(double 3.0, double 2.0, i1 true)
 %ok6 = fcmp oeq double %r6, 5.0
 call void @check(i1 %ok6, ptr @name6)
 %r7 = call double @branch_phi(double 3.0, double 2.0, i1 false)
 %ok7 = fcmp oeq double %r7, 1.0
 call void @check(i1 %ok7, ptr @name7)
 %r8 = call i64 @integer_chain(i64 9223372036854775806)
 %ok8 = icmp eq i64 %r8, 9223372036854775807
 call void @check(i1 %ok8, ptr @name8)
 %r9 = call i64 @integer_chain(i64 -2)
 %ok9 = icmp eq i64 %r9, -1
 call void @check(i1 %ok9, ptr @name9)
 %r10 = call double @deep(double 11.25)
 %ok10 = fcmp oeq double %r10, 31.25
 call void @check(i1 %ok10, ptr @name10)
 %r11 = call i1 @compare_sum(double 1.0, double -1.0)
 %ok11 = icmp eq i1 %r11, true
 call void @check(i1 %ok11, ptr @name11)
 %r12 = call i1 @compare_sum(double 0x7FF8000000000000, double 0.0)
 %ok12 = icmp eq i1 %r12, false
 call void @check(i1 %ok12, ptr @name12)
 %r13 = call i1 @compare_sum(double 0x7FF0000000000000, double 0xFFF0000000000000)
 %ok13 = icmp eq i1 %r13, false
 call void @check(i1 %ok13, ptr @name13)
 %negative = call double @negate(double 0.0)
 %negative_bits = bitcast double %negative to i64
 %negative_ok = icmp eq i64 %negative_bits, -9223372036854775808
 call void @check(i1 %negative_ok, ptr @negative_zero)
 %positive = call double @negate(double -0.0)
 %positive_bits = bitcast double %positive to i64
 %positive_ok = icmp eq i64 %positive_bits, 0
 call void @check(i1 %positive_ok, ptr @positive_zero)
 %nan = call double @chain(double 0x7FF8000000000000, double 2.0)
 %nan_ok = fcmp uno double %nan, %nan
 call void @check(i1 %nan_ok, ptr @nan)
 ret void
}
define i32 @main() {
entry:
 br label %loop
loop:
 %i = phi i32 [0, %entry], [%next, %loop]
 call void @run()
 %next = add i32 %i, 1
 %again = icmp ult i32 %next, 100
 br i1 %again, label %loop, label %done
done:
 %failures = load i32, ptr @failures
 ret i32 %failures
}
