target triple = "x86_64-unknown-linux-gnu"

@input_failure = private constant [13 x i8] c"asm fp input\00"
@output_failure = private constant [14 x i8] c"asm fp output\00"
@tied_failure = private constant [12 x i8] c"asm fp tied\00"
declare i64 @asm_fp_input(double)
declare double @asm_fp_output(i64)
declare float @asm_fp_tied(float)
declare i32 @puts(ptr)

define i32 @check(i64 %bits, i64 %expected, ptr %name) {
  %ok = icmp eq i64 %bits, %expected
  br i1 %ok, label %pass, label %fail
pass:
  ret i32 0
fail:
  call i32 @puts(ptr %name)
  ret i32 1
}

define i32 @main() {
  %input = call i64 @asm_fp_input(double 0x7FF8000000000042)
  %a = call i32 @check(i64 %input, i64 9221120237041090626, ptr @input_failure)
  %output = call double @asm_fp_output(i64 -9223372036854775808)
  %bits = bitcast double %output to i64
  %b = call i32 @check(i64 %bits, i64 -9223372036854775808, ptr @output_failure)
  %tied = call float @asm_fp_tied(float -0.0)
  %f = bitcast float %tied to i32
  %w = zext i32 %f to i64
  %c = call i32 @check(i64 %w, i64 2147483649, ptr @tied_failure)
  %ab = add i32 %a, %b
  %abc = add i32 %ab, %c
  ret i32 %abc
}
