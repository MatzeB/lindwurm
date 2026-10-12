; Selects between two integer constants, which the generic rewrite turns
; into arithmetic on the condition (isel/constant_selects.py): signed and
; equality comparisons, the unsigned ones adc and sbb take, a condition that
; is no comparison, and a comparison with another user.
define i64 @one_zero(i64 %x, i64 %y) {
  %c = icmp slt i64 %x, %y
  %r = select i1 %c, i64 1, i64 0
  ret i64 %r
}
define i32 @one_zero_eq(i32 %x) {
  %c = icmp eq i32 %x, 0
  %r = select i1 %c, i32 1, i32 0
  ret i32 %r
}
define i64 @zero_one(i64 %x, i64 %y) {
  %c = icmp slt i64 %x, %y
  %r = select i1 %c, i64 0, i64 1
  ret i64 %r
}
define i32 @zero_one_eq(i32 %x) {
  %c = icmp eq i32 %x, 0
  %r = select i1 %c, i32 0, i32 1
  ret i32 %r
}
define i64 @minus_one_zero(i64 %x, i64 %y) {
  %c = icmp slt i64 %x, %y
  %r = select i1 %c, i64 -1, i64 0
  ret i64 %r
}
define i32 @minus_one_zero_eq(i32 %x) {
  %c = icmp eq i32 %x, 0
  %r = select i1 %c, i32 -1, i32 0
  ret i32 %r
}
define i64 @zero_minus_one(i64 %x, i64 %y) {
  %c = icmp slt i64 %x, %y
  %r = select i1 %c, i64 0, i64 -1
  ret i64 %r
}
define i32 @zero_minus_one_eq(i32 %x) {
  %c = icmp eq i32 %x, 0
  %r = select i1 %c, i32 0, i32 -1
  ret i32 %r
}
define i64 @plus_one(i64 %x, i64 %y) {
  %c = icmp slt i64 %x, %y
  %r = select i1 %c, i64 43, i64 42
  ret i64 %r
}
define i32 @plus_one_eq(i32 %x) {
  %c = icmp eq i32 %x, 0
  %r = select i1 %c, i32 43, i32 42
  ret i32 %r
}
define i64 @minus_one(i64 %x, i64 %y) {
  %c = icmp slt i64 %x, %y
  %r = select i1 %c, i64 41, i64 42
  ret i64 %r
}
define i32 @minus_one_eq(i32 %x) {
  %c = icmp eq i32 %x, 0
  %r = select i1 %c, i32 41, i32 42
  ret i32 %r
}
define i64 @pow2_zero(i64 %x, i64 %y) {
  %c = icmp slt i64 %x, %y
  %r = select i1 %c, i64 16, i64 0
  ret i64 %r
}
define i32 @pow2_zero_eq(i32 %x) {
  %c = icmp eq i32 %x, 0
  %r = select i1 %c, i32 16, i32 0
  ret i32 %r
}
define i64 @zero_pow2(i64 %x, i64 %y) {
  %c = icmp slt i64 %x, %y
  %r = select i1 %c, i64 0, i64 16
  ret i64 %r
}
define i32 @zero_pow2_eq(i32 %x) {
  %c = icmp eq i32 %x, 0
  %r = select i1 %c, i32 0, i32 16
  ret i32 %r
}
define i64 @diff_pow2(i64 %x, i64 %y) {
  %c = icmp slt i64 %x, %y
  %r = select i1 %c, i64 8388608, i64 9437184
  ret i64 %r
}
define i32 @diff_pow2_eq(i32 %x) {
  %c = icmp eq i32 %x, 0
  %r = select i1 %c, i32 8388608, i32 9437184
  ret i32 %r
}
define i64 @diff_8(i64 %x, i64 %y) {
  %c = icmp slt i64 %x, %y
  %r = select i1 %c, i64 50, i64 42
  ret i64 %r
}
define i32 @diff_8_eq(i32 %x) {
  %c = icmp eq i32 %x, 0
  %r = select i1 %c, i32 50, i32 42
  ret i32 %r
}
define i64 @diff_3(i64 %x, i64 %y) {
  %c = icmp slt i64 %x, %y
  %r = select i1 %c, i64 45, i64 42
  ret i64 %r
}
define i32 @diff_3_eq(i32 %x) {
  %c = icmp eq i32 %x, 0
  %r = select i1 %c, i32 45, i32 42
  ret i32 %r
}
define i64 @diff_5_neg(i64 %x, i64 %y) {
  %c = icmp slt i64 %x, %y
  %r = select i1 %c, i64 37, i64 42
  ret i64 %r
}
define i32 @diff_5_neg_eq(i32 %x) {
  %c = icmp eq i32 %x, 0
  %r = select i1 %c, i32 37, i32 42
  ret i32 %r
}
define i64 @diff_45(i64 %x, i64 %y) {
  %c = icmp slt i64 %x, %y
  %r = select i1 %c, i64 87, i64 42
  ret i64 %r
}
define i32 @diff_45_eq(i32 %x) {
  %c = icmp eq i32 %x, 0
  %r = select i1 %c, i32 87, i32 42
  ret i32 %r
}
define i64 @other(i64 %x, i64 %y) {
  %c = icmp slt i64 %x, %y
  %r = select i1 %c, i64 131, i64 3
  ret i64 %r
}
define i32 @other_eq(i32 %x) {
  %c = icmp eq i32 %x, 0
  %r = select i1 %c, i32 131, i32 3
  ret i32 %r
}
define i64 @big(i64 %x, i64 %y) {
  %c = icmp slt i64 %x, %y
  %r = select i1 %c, i64 4, i64 -9223372036854775808
  ret i64 %r
}
define i32 @big_eq(i32 %x) {
  %c = icmp eq i32 %x, 0
  %r = select i1 %c, i32 4, i32 9
  ret i32 %r
}
define i64 @no_form(i64 %x, i64 %y) {
  %c = icmp slt i64 %x, %y
  %r = select i1 %c, i64 7, i64 100
  ret i64 %r
}
define i32 @no_form_eq(i32 %x) {
  %c = icmp eq i32 %x, 0
  %r = select i1 %c, i32 7, i32 100
  ret i32 %r
}
define i64 @below(i64 %x, i64 %y) {
  %c = icmp ult i64 %x, %y
  %r = select i1 %c, i64 -1, i64 0
  ret i64 %r
}
define i64 @above_plus(i64 %x, i64 %y) {
  %c = icmp ugt i64 %x, %y
  %r = select i1 %c, i64 9, i64 10
  ret i64 %r
}
define i64 @nonzero(i64 %x) {
  %c = icmp ne i64 %x, 0
  %r = select i1 %c, i64 -1, i64 0
  ret i64 %r
}
define i64 @float_less(double %x, double %y) {
  %c = fcmp olt double %x, %y
  %r = select i1 %c, i64 2, i64 10
  ret i64 %r
}
define i64 @loaded(ptr %p) {
  %b = load i1, ptr %p
  %r = select i1 %b, i64 -1, i64 0
  ret i64 %r
}
define i64 @loaded_kept(ptr %p) {
  %b = load i1, ptr %p
  %r = select i1 %b, i64 32, i64 48
  ret i64 %r
}
define i64 @shared(i64 %x, i64 %y, ptr %q) {
  %c = icmp slt i64 %x, %y
  %r = select i1 %c, i64 32, i64 48
  %z = zext i1 %c to i8
  store i8 %z, ptr %q
  ret i64 %r
}
define i8 @narrow(i8 %x) {
  %c = icmp sgt i8 %x, 3
  %r = select i1 %c, i8 -128, i8 127
  ret i8 %r
}
; Bounds by 0 or 1, as min/max expand to selects.
define i64 @at_least_one(i64 %x) {
  %m = call i64 @llvm.umax.i64(i64 %x, i64 1)
  %r = add i64 %m, %x
  ret i64 %r
}
define i32 @not_negative(i32 %x) {
  %r = call i32 @llvm.smax.i32(i32 %x, i32 0)
  ret i32 %r
}
define i32 @not_positive(i32 %x) {
  %r = call i32 @llvm.smin.i32(i32 %x, i32 0)
  ret i32 %r
}
declare i64 @llvm.umax.i64(i64, i64)
declare i32 @llvm.smax.i32(i32, i32)
declare i32 @llvm.smin.i32(i32, i32)
