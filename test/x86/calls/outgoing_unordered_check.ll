target triple = "x86_64-unknown-linux-gnu"

@.x87 = private unnamed_addr constant [15 x i8] c"x87 stack args\00"
@.integer = private unnamed_addr constant [19 x i8] c"integer stack args\00"
@.dependency = private unnamed_addr constant [21 x i8] c"dependent stack args\00"
@bias = internal global i64 11

declare double @two_logs()
declare i64 @two_integers(i64, i64)
declare i64 @read_then_call(i64, i64, ptr)
declare i32 @puts(ptr)

define i64 @last(i64 %a, i64 %b, i64 %c, i64 %d, i64 %e, i64 %f, i64 %x) {
  ret i64 %x
}

define i64 @read_last(i64 %a, i64 %b, i64 %c, i64 %d, i64 %e, i64 %f, i64 %x, ptr %bias) {
  %addend = load i64, ptr %bias, align 8
  %result = add i64 %x, %addend
  ret i64 %result
}

define internal i32 @check(i1 %equal, ptr %name) {
  br i1 %equal, label %pass, label %fail

fail:
  call i32 @puts(ptr %name)
  ret i32 1

pass:
  ret i32 0
}

define i32 @main() {
  %log = call double @two_logs()
  %low = fcmp ogt double %log, 3.199999e+01
  %high = fcmp olt double %log, 3.200001e+01
  %log_correct = and i1 %low, %high
  %a = call i32 @check(i1 %log_correct, ptr @.x87)
  %integer = call i64 @two_integers(i64 82, i64 40)
  %integer_correct = icmp eq i64 %integer, 42
  %b = call i32 @check(i1 %integer_correct, ptr @.integer)
  %dependent = call i64 @read_then_call(i64 71, i64 40, ptr @bias)
  %dependent_correct = icmp eq i64 %dependent, 42
  %c = call i32 @check(i1 %dependent_correct, ptr @.dependency)
  %ab = add i32 %a, %b
  %failures = add i32 %ab, %c
  ret i32 %failures
}
