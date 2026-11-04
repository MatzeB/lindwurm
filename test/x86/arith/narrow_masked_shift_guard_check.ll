; Defined-input oracle: zero masks are checked against literal zero.
target triple = "x86_64-unknown-linux-gnu"
target datalayout = "e-m:e-i64:64-n8:16:32:64-S128"
@failures = internal global i32 0
declare i32 @puts(ptr)
declare i64 @zero_mask_boundary(i64)
@name_zero_mask_boundary = private constant [19 x i8] c"zero_mask_boundary\00"
declare i64 @zero_mask_reversed(i64)
@name_zero_mask_reversed = private constant [19 x i8] c"zero_mask_reversed\00"
declare i64 @zero_mask_below(i64)
@name_zero_mask_below = private constant [16 x i8] c"zero_mask_below\00"
declare i64 @zero_mask_above(i64)
@name_zero_mask_above = private constant [16 x i8] c"zero_mask_above\00"
declare i64 @zero_mask_last(i64)
@name_zero_mask_last = private constant [15 x i8] c"zero_mask_last\00"
declare i64 @zero_mask_no_shift(i64)
@name_zero_mask_no_shift = private constant [19 x i8] c"zero_mask_no_shift\00"
declare i64 @last_narrow_bit(i64)
@name_last_narrow_bit = private constant [16 x i8] c"last_narrow_bit\00"
declare i64 @last_narrow_field(i64)
@name_last_narrow_field = private constant [18 x i8] c"last_narrow_field\00"
declare i64 @wide_boundary_bit(i64)
@name_wide_boundary_bit = private constant [18 x i8] c"wide_boundary_bit\00"
declare i64 @wide_above_bit(i64)
@name_wide_above_bit = private constant [15 x i8] c"wide_above_bit\00"
declare i64 @last_wide_bit(i64)
@name_last_wide_bit = private constant [14 x i8] c"last_wide_bit\00"
declare i64 @ordinary_narrow_field(i64)
@name_ordinary_narrow_field = private constant [22 x i8] c"ordinary_narrow_field\00"
define void @check(i1 %ok, ptr %name) {
  br i1 %ok, label %done, label %fail
fail:
  call i32 @puts(ptr %name)
  %n = load i32, ptr @failures
  %next = add i32 %n, 1
  store i32 %next, ptr @failures
  br label %done
done:
  ret void
}
define i32 @main() {
  br label %loop
loop:
  %i = phi i64 [ 0, %0 ], [ %next, %loop ]
  %product = mul i64 %i, 6364136223846793005
  %x = add i64 %product, 1234605616436508552
  %r_zero_mask_boundary = call i64 @zero_mask_boundary(i64 %x)
  %ok_zero_mask_boundary = icmp eq i64 %r_zero_mask_boundary, 0
  call void @check(i1 %ok_zero_mask_boundary, ptr @name_zero_mask_boundary)
  %r_zero_mask_reversed = call i64 @zero_mask_reversed(i64 %x)
  %ok_zero_mask_reversed = icmp eq i64 %r_zero_mask_reversed, 0
  call void @check(i1 %ok_zero_mask_reversed, ptr @name_zero_mask_reversed)
  %r_zero_mask_below = call i64 @zero_mask_below(i64 %x)
  %ok_zero_mask_below = icmp eq i64 %r_zero_mask_below, 0
  call void @check(i1 %ok_zero_mask_below, ptr @name_zero_mask_below)
  %r_zero_mask_above = call i64 @zero_mask_above(i64 %x)
  %ok_zero_mask_above = icmp eq i64 %r_zero_mask_above, 0
  call void @check(i1 %ok_zero_mask_above, ptr @name_zero_mask_above)
  %r_zero_mask_last = call i64 @zero_mask_last(i64 %x)
  %ok_zero_mask_last = icmp eq i64 %r_zero_mask_last, 0
  call void @check(i1 %ok_zero_mask_last, ptr @name_zero_mask_last)
  %r_zero_mask_no_shift = call i64 @zero_mask_no_shift(i64 %x)
  %ok_zero_mask_no_shift = icmp eq i64 %r_zero_mask_no_shift, 0
  call void @check(i1 %ok_zero_mask_no_shift, ptr @name_zero_mask_no_shift)
  %quotient_last_narrow_bit = udiv i64 %x, 2147483648
  %expected_last_narrow_bit = and i64 %quotient_last_narrow_bit, 1
  %r_last_narrow_bit = call i64 @last_narrow_bit(i64 %x)
  %ok_last_narrow_bit = icmp eq i64 %r_last_narrow_bit, %expected_last_narrow_bit
  call void @check(i1 %ok_last_narrow_bit, ptr @name_last_narrow_bit)
  %quotient_last_narrow_field = udiv i64 %x, 1073741824
  %expected_last_narrow_field = and i64 %quotient_last_narrow_field, 3
  %r_last_narrow_field = call i64 @last_narrow_field(i64 %x)
  %ok_last_narrow_field = icmp eq i64 %r_last_narrow_field, %expected_last_narrow_field
  call void @check(i1 %ok_last_narrow_field, ptr @name_last_narrow_field)
  %quotient_wide_boundary_bit = udiv i64 %x, 4294967296
  %expected_wide_boundary_bit = and i64 %quotient_wide_boundary_bit, 1
  %r_wide_boundary_bit = call i64 @wide_boundary_bit(i64 %x)
  %ok_wide_boundary_bit = icmp eq i64 %r_wide_boundary_bit, %expected_wide_boundary_bit
  call void @check(i1 %ok_wide_boundary_bit, ptr @name_wide_boundary_bit)
  %quotient_wide_above_bit = udiv i64 %x, 8589934592
  %expected_wide_above_bit = and i64 %quotient_wide_above_bit, 1
  %r_wide_above_bit = call i64 @wide_above_bit(i64 %x)
  %ok_wide_above_bit = icmp eq i64 %r_wide_above_bit, %expected_wide_above_bit
  call void @check(i1 %ok_wide_above_bit, ptr @name_wide_above_bit)
  %quotient_last_wide_bit = udiv i64 %x, 9223372036854775808
  %expected_last_wide_bit = and i64 %quotient_last_wide_bit, 1
  %r_last_wide_bit = call i64 @last_wide_bit(i64 %x)
  %ok_last_wide_bit = icmp eq i64 %r_last_wide_bit, %expected_last_wide_bit
  call void @check(i1 %ok_last_wide_bit, ptr @name_last_wide_bit)
  %quotient_ordinary_narrow_field = udiv i64 %x, 67108864
  %expected_ordinary_narrow_field = and i64 %quotient_ordinary_narrow_field, 63
  %r_ordinary_narrow_field = call i64 @ordinary_narrow_field(i64 %x)
  %ok_ordinary_narrow_field = icmp eq i64 %r_ordinary_narrow_field, %expected_ordinary_narrow_field
  call void @check(i1 %ok_ordinary_narrow_field, ptr @name_ordinary_narrow_field)
  %next = add i64 %i, 1
  %more = icmp ult i64 %next, 256
  br i1 %more, label %loop, label %done
done:
  %fail = load i32, ptr @failures
  ret i32 %fail
}
