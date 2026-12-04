target triple = "x86_64-unknown-linux-gnu"

@fp32_failure = private constant [13 x i8] c"float atomic\00"
@fp64_failure = private constant [14 x i8] c"double atomic\00"

declare double @read_double(ptr)
declare void @write_double(ptr, double)
declare float @read_float(ptr)
declare void @write_float(ptr, float)
declare i32 @puts(ptr)

define i32 @check(i64 %actual, i64 %expected, ptr %name) {
  %ok = icmp eq i64 %actual, %expected
  br i1 %ok, label %pass, label %fail
pass:
  ret i32 0
fail:
  call i32 @puts(ptr %name)
  ret i32 1
}

define i32 @main() {
  %p = alloca i64, align 8
  %q = alloca i32, align 4
  ; Carry signed zero and a NaN with its payload across the integer moves.
  call void @write_double(ptr %p, double 0x7FF8000000000042)
  %wide = call double @read_double(ptr %p)
  %wide_bits = bitcast double %wide to i64
  %w = call i32 @check(i64 %wide_bits, i64 9221120237041090626, ptr @fp64_failure)
  call void @write_float(ptr %q, float -0.0)
  %narrow = call float @read_float(ptr %q)
  %narrow_bits = bitcast float %narrow to i32
  %extended = zext i32 %narrow_bits to i64
  %n = call i32 @check(i64 %extended, i64 2147483648, ptr @fp32_failure)
  %result = add i32 %w, %n
  ret i32 %result
}
