; Calls both ways through conditional_tails.ll and compares the results.
target datalayout = "e-m:e-p270:32:32-p271:32:32-p272:64:64-i64:64-i128:128-f80:128-n8:16:32:64-S128"
target triple = "x86_64-unknown-linux-gnu"

@seven = internal global [4 x i64] [i64 7, i64 8, i64 9, i64 10]
@zero = internal global [4 x i64] zeroinitializer
declare i32 @puts(ptr)
declare i64 @dispatch(i64, ptr)
declare i64 @both(i64, ptr)
declare i64 @shared(i64, ptr)
declare i64 @shared_size(i64, ptr)
declare i64 @unequal(i64, ptr, double, double)
declare i64 @equal(i64, ptr, double, double)
declare i64 @framed(i64, ptr)
declare i64 @table(i64, ptr, i32)
declare i64 @zeroed(i64, ptr)
declare i64 @leave_loop(i64, ptr)

define i64 @one(i64 %a, ptr %f) noinline {
  %r = add i64 %a, 1000
  ret i64 %r
}

define i64 @two(i64 %a, ptr %f) noinline {
  %r = add i64 %a, 2000
  ret i64 %r
}

define i64 @three(i64 %a, ptr %f) noinline {
  %r = add i64 %a, 3000
  ret i64 %r
}

define internal i64 @other(i64 %a, ptr %f) noinline {
  %r = add i64 %a, 9000
  ret i64 %r
}

define void @touch(i64 %a, ptr %f) noinline {
  ret void
}

define internal i32 @check(i64 %got, i64 %want, ptr %name) {
  %ok = icmp eq i64 %got, %want
  br i1 %ok, label %good, label %bad
bad:
  %r = call i32 @puts(ptr %name)
  ret i32 1
good:
  ret i32 0
}

@n0 = private constant [11 x i8] c"dispatch 0\00"
@n1 = private constant [11 x i8] c"dispatch 1\00"
@n2 = private constant [11 x i8] c"dispatch 2\00"
@n3 = private constant [7 x i8] c"both 3\00"
@n4 = private constant [7 x i8] c"both 4\00"
@n5 = private constant [9 x i8] c"shared 5\00"
@n6 = private constant [9 x i8] c"shared 6\00"
@n7 = private constant [9 x i8] c"shared 7\00"
@n8 = private constant [14 x i8] c"shared_size 8\00"
@n9 = private constant [14 x i8] c"shared_size 9\00"
@n10 = private constant [15 x i8] c"shared_size 10\00"
@n11 = private constant [11 x i8] c"unequal 11\00"
@n12 = private constant [11 x i8] c"unequal 12\00"
@n13 = private constant [11 x i8] c"unequal 13\00"
@n14 = private constant [9 x i8] c"equal 14\00"
@n15 = private constant [9 x i8] c"equal 15\00"
@n16 = private constant [9 x i8] c"equal 16\00"
@n17 = private constant [10 x i8] c"framed 17\00"
@n18 = private constant [10 x i8] c"framed 18\00"
@n19 = private constant [10 x i8] c"framed 19\00"
@n20 = private constant [9 x i8] c"table 20\00"
@n21 = private constant [9 x i8] c"table 21\00"
@n22 = private constant [9 x i8] c"table 22\00"
@n23 = private constant [9 x i8] c"table 23\00"
@n24 = private constant [9 x i8] c"table 24\00"
@n25 = private constant [10 x i8] c"zeroed 25\00"
@n26 = private constant [10 x i8] c"zeroed 26\00"
@n27 = private constant [14 x i8] c"leave_loop 27\00"
@n28 = private constant [14 x i8] c"leave_loop 28\00"

define i32 @main() {
  %g0 = call i64 @dispatch(i64 5, ptr @one)
  %f0 = call i32 @check(i64 %g0, i64 1005, ptr @n0)
  %s0 = add i32 0, %f0
  %g1 = call i64 @dispatch(i64 5, ptr @two)
  %f1 = call i32 @check(i64 %g1, i64 2005, ptr @n1)
  %s1 = add i32 %s0, %f1
  %g2 = call i64 @dispatch(i64 5, ptr @other)
  %f2 = call i32 @check(i64 %g2, i64 9005, ptr @n2)
  %s2 = add i32 %s1, %f2
  %g3 = call i64 @both(i64 -5, ptr null)
  %f3 = call i32 @check(i64 %g3, i64 995, ptr @n3)
  %s3 = add i32 %s2, %f3
  %g4 = call i64 @both(i64 5, ptr null)
  %f4 = call i32 @check(i64 %g4, i64 3005, ptr @n4)
  %s4 = add i32 %s3, %f4
  %g5 = call i64 @shared(i64 10, ptr @zero)
  %f5 = call i32 @check(i64 %g5, i64 3010, ptr @n5)
  %s5 = add i32 %s4, %f5
  %g6 = call i64 @shared(i64 5, ptr @seven)
  %f6 = call i32 @check(i64 %g6, i64 3005, ptr @n6)
  %s6 = add i32 %s5, %f6
  %g7 = call i64 @shared(i64 5, ptr @zero)
  %f7 = call i32 @check(i64 %g7, i64 -1, ptr @n7)
  %s7 = add i32 %s6, %f7
  %g8 = call i64 @shared_size(i64 10, ptr @zero)
  %f8 = call i32 @check(i64 %g8, i64 3010, ptr @n8)
  %s8 = add i32 %s7, %f8
  %g9 = call i64 @shared_size(i64 5, ptr @seven)
  %f9 = call i32 @check(i64 %g9, i64 3005, ptr @n9)
  %s9 = add i32 %s8, %f9
  %g10 = call i64 @shared_size(i64 5, ptr @zero)
  %f10 = call i32 @check(i64 %g10, i64 -1, ptr @n10)
  %s10 = add i32 %s9, %f10
  %g11 = call i64 @unequal(i64 5, ptr null, double 1.0, double 2.0)
  %f11 = call i32 @check(i64 %g11, i64 3005, ptr @n11)
  %s11 = add i32 %s10, %f11
  %g12 = call i64 @unequal(i64 5, ptr null, double 1.0, double 0x7FF8000000000000)
  %f12 = call i32 @check(i64 %g12, i64 3005, ptr @n12)
  %s12 = add i32 %s11, %f12
  %g13 = call i64 @unequal(i64 5, ptr null, double 1.0, double 1.0)
  %f13 = call i32 @check(i64 %g13, i64 -1, ptr @n13)
  %s13 = add i32 %s12, %f13
  %g14 = call i64 @equal(i64 5, ptr null, double 1.0, double 2.0)
  %f14 = call i32 @check(i64 %g14, i64 -1, ptr @n14)
  %s14 = add i32 %s13, %f14
  %g15 = call i64 @equal(i64 5, ptr null, double 1.0, double 0x7FF8000000000000)
  %f15 = call i32 @check(i64 %g15, i64 -1, ptr @n15)
  %s15 = add i32 %s14, %f15
  %g16 = call i64 @equal(i64 5, ptr null, double 1.0, double 1.0)
  %f16 = call i32 @check(i64 %g16, i64 3005, ptr @n16)
  %s16 = add i32 %s15, %f16
  %g17 = call i64 @framed(i64 5, ptr null)
  %f17 = call i32 @check(i64 %g17, i64 1005, ptr @n17)
  %s17 = add i32 %s16, %f17
  %g18 = call i64 @framed(i64 5, ptr @seven)
  %f18 = call i32 @check(i64 %g18, i64 2005, ptr @n18)
  %s18 = add i32 %s17, %f18
  %g19 = call i64 @framed(i64 5, ptr @zero)
  %f19 = call i32 @check(i64 %g19, i64 0, ptr @n19)
  %s19 = add i32 %s18, %f19
  %g20 = call i64 @table(i64 5, ptr null, i32 1)
  %f20 = call i32 @check(i64 %g20, i64 3005, ptr @n20)
  %s20 = add i32 %s19, %f20
  %g21 = call i64 @table(i64 5, ptr @seven, i32 0)
  %f21 = call i32 @check(i64 %g21, i64 3005, ptr @n21)
  %s21 = add i32 %s20, %f21
  %g22 = call i64 @table(i64 5, ptr @seven, i32 1)
  %f22 = call i32 @check(i64 %g22, i64 15, ptr @n22)
  %s22 = add i32 %s21, %f22
  %g23 = call i64 @table(i64 5, ptr @seven, i32 3)
  %f23 = call i32 @check(i64 %g23, i64 7, ptr @n23)
  %s23 = add i32 %s22, %f23
  %g24 = call i64 @table(i64 5, ptr @seven, i32 6)
  %f24 = call i32 @check(i64 %g24, i64 -1, ptr @n24)
  %s24 = add i32 %s23, %f24
  %g25 = call i64 @zeroed(i64 5, ptr @seven)
  %f25 = call i32 @check(i64 %g25, i64 3005, ptr @n25)
  %s25 = add i32 %s24, %f25
  %g26 = call i64 @zeroed(i64 5, ptr @zero)
  %f26 = call i32 @check(i64 %g26, i64 5, ptr @n26)
  %s26 = add i32 %s25, %f26
  %g27 = call i64 @leave_loop(i64 9, ptr @seven)
  %f27 = call i32 @check(i64 %g27, i64 3009, ptr @n27)
  %s27 = add i32 %s26, %f27
  %g28 = call i64 @leave_loop(i64 11, ptr @seven)
  %f28 = call i32 @check(i64 %g28, i64 -1, ptr @n28)
  %s28 = add i32 %s27, %f28
  ret i32 %s28
}
