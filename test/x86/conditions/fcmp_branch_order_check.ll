; Explicit truth tables cover ordered comparisons, infinities, signed zero,
; quiet/signaling NaNs, and both unordered operand positions.
; Mask bits, low to high: olt, ole, oeq, uge, ugt, une. The expected masks
; are 35 for less, 14 for equal, and 56 for greater or unordered operands.
target triple = "x86_64-unknown-linux-gnu"
declare i32 @puts(ptr)
declare i32 @float_below_false(double, double)
@name_float_below_false = private constant [18 x i8] c"float_below_false\00"
declare i32 @float_below_equal_false(double, double)
@name_float_below_equal_false = private constant [24 x i8] c"float_below_equal_false\00"
declare i32 @float_equal_false(double, double)
@name_float_equal_false = private constant [18 x i8] c"float_equal_false\00"
declare i32 @float_unordered_above_equal_false(double, double)
@name_float_unordered_above_equal_false = private constant [34 x i8] c"float_unordered_above_equal_false\00"
declare i32 @float_unordered_above_false(double, double)
@name_float_unordered_above_false = private constant [28 x i8] c"float_unordered_above_false\00"
declare i32 @float_not_equal_false(double, double)
@name_float_not_equal_false = private constant [22 x i8] c"float_not_equal_false\00"
declare i32 @float_equal_true(double, double)
@name_float_equal_true = private constant [17 x i8] c"float_equal_true\00"
declare i32 @float_not_equal_true(double, double)
@name_float_not_equal_true = private constant [21 x i8] c"float_not_equal_true\00"
declare i32 @float_equal_neither(double, double)
@name_float_equal_neither = private constant [20 x i8] c"float_equal_neither\00"
declare i32 @float_not_equal_neither_hot_false(double, double)
@name_float_not_equal_neither_hot_false = private constant [34 x i8] c"float_not_equal_neither_hot_false\00"
@case_less = private constant [5 x i8] c"less\00"
@case_greater = private constant [8 x i8] c"greater\00"
@case_equal = private constant [6 x i8] c"equal\00"
@case_signed_zero = private constant [12 x i8] c"signed_zero\00"
@case_infinity = private constant [9 x i8] c"infinity\00"
@case_same_infinity = private constant [14 x i8] c"same_infinity\00"
@case_left_qnan = private constant [10 x i8] c"left_qnan\00"
@case_right_qnan = private constant [11 x i8] c"right_qnan\00"
@case_snan = private constant [5 x i8] c"snan\00"
@case_both_nan = private constant [9 x i8] c"both_nan\00"
define i32 @check(i32 %actual, i32 %expected, ptr %name, i32 %failures) {
  %ok = icmp eq i32 %actual, %expected
  br i1 %ok, label %done, label %fail
fail:
  call i32 @puts(ptr %name)
  %next = add i32 %failures, 1
  ret i32 %next
done:
  ret i32 %failures
}

define i32 @run(double %a, double %b, i32 %mask, ptr %case) {
  %r0 = call i32 @float_below_false(double %a, double %b)
  %shift0 = lshr i32 %mask, 0
  %expected0 = and i32 %shift0, 1
  %f0 = call i32 @check(i32 %r0, i32 %expected0, ptr @name_float_below_false, i32 0)
  %r1 = call i32 @float_below_equal_false(double %a, double %b)
  %shift1 = lshr i32 %mask, 1
  %expected1 = and i32 %shift1, 1
  %f1 = call i32 @check(i32 %r1, i32 %expected1, ptr @name_float_below_equal_false, i32 %f0)
  %r2 = call i32 @float_equal_false(double %a, double %b)
  %shift2 = lshr i32 %mask, 2
  %expected2 = and i32 %shift2, 1
  %f2 = call i32 @check(i32 %r2, i32 %expected2, ptr @name_float_equal_false, i32 %f1)
  %r3 = call i32 @float_unordered_above_equal_false(double %a, double %b)
  %shift3 = lshr i32 %mask, 3
  %expected3 = and i32 %shift3, 1
  %f3 = call i32 @check(i32 %r3, i32 %expected3, ptr @name_float_unordered_above_equal_false, i32 %f2)
  %r4 = call i32 @float_unordered_above_false(double %a, double %b)
  %shift4 = lshr i32 %mask, 4
  %expected4 = and i32 %shift4, 1
  %f4 = call i32 @check(i32 %r4, i32 %expected4, ptr @name_float_unordered_above_false, i32 %f3)
  %r5 = call i32 @float_not_equal_false(double %a, double %b)
  %shift5 = lshr i32 %mask, 5
  %expected5 = and i32 %shift5, 1
  %f5 = call i32 @check(i32 %r5, i32 %expected5, ptr @name_float_not_equal_false, i32 %f4)
  %r6 = call i32 @float_equal_true(double %a, double %b)
  %shift6 = lshr i32 %mask, 2
  %expected6 = and i32 %shift6, 1
  %f6 = call i32 @check(i32 %r6, i32 %expected6, ptr @name_float_equal_true, i32 %f5)
  %r7 = call i32 @float_not_equal_true(double %a, double %b)
  %shift7 = lshr i32 %mask, 5
  %expected7 = and i32 %shift7, 1
  %f7 = call i32 @check(i32 %r7, i32 %expected7, ptr @name_float_not_equal_true, i32 %f6)
  %r8 = call i32 @float_equal_neither(double %a, double %b)
  %shift8 = lshr i32 %mask, 2
  %expected8 = and i32 %shift8, 1
  %f8 = call i32 @check(i32 %r8, i32 %expected8, ptr @name_float_equal_neither, i32 %f7)
  %r9 = call i32 @float_not_equal_neither_hot_false(double %a, double %b)
  %shift9 = lshr i32 %mask, 5
  %expected9 = and i32 %shift9, 1
  %f9 = call i32 @check(i32 %r9, i32 %expected9, ptr @name_float_not_equal_neither_hot_false, i32 %f8)
  %ok = icmp eq i32 %f9, 0
  br i1 %ok, label %done, label %fail
fail:
  call i32 @puts(ptr %case)
  br label %done
done:
  ret i32 %f9
}

define i32 @main() {
  %r0 = call i32 @run(double 0xBFF0000000000000, double 0x0000000000000000, i32 35, ptr @case_less)
  %f0 = add i32 %r0, 0
  %r1 = call i32 @run(double 0x3FF0000000000000, double 0x0000000000000000, i32 56, ptr @case_greater)
  %f1 = add i32 %r1, %f0
  %r2 = call i32 @run(double 0x3FF0000000000000, double 0x3FF0000000000000, i32 14, ptr @case_equal)
  %f2 = add i32 %r2, %f1
  %r3 = call i32 @run(double 0x8000000000000000, double 0x0000000000000000, i32 14, ptr @case_signed_zero)
  %f3 = add i32 %r3, %f2
  %r4 = call i32 @run(double 0xFFF0000000000000, double 0x7FF0000000000000, i32 35, ptr @case_infinity)
  %f4 = add i32 %r4, %f3
  %r5 = call i32 @run(double 0x7FF0000000000000, double 0x7FF0000000000000, i32 14, ptr @case_same_infinity)
  %f5 = add i32 %r5, %f4
  %r6 = call i32 @run(double 0x7FF8000000000001, double 0x3FF0000000000000, i32 56, ptr @case_left_qnan)
  %f6 = add i32 %r6, %f5
  %r7 = call i32 @run(double 0x0000000000000000, double 0xFFF8000000000001, i32 56, ptr @case_right_qnan)
  %f7 = add i32 %r7, %f6
  %r8 = call i32 @run(double 0x7FF0000000000001, double 0x0000000000000000, i32 56, ptr @case_snan)
  %f8 = add i32 %r8, %f7
  %r9 = call i32 @run(double 0x7FF8000000000001, double 0x7FF8000000000001, i32 56, ptr @case_both_nan)
  %f9 = add i32 %r9, %f8
  ret i32 %f9
}
