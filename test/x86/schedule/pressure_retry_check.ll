target triple = "x86_64-unknown-linux-gnu"
@data = global [32 x double] [double 1.0, double 2.0, double 3.0, double 4.0, double 5.0, double 6.0, double 7.0, double 8.0, double 101.0, double 102.0, double 103.0, double 104.0, double 105.0, double 106.0, double 107.0, double 108.0, double 201.0, double 202.0, double 203.0, double 204.0, double 205.0, double 206.0, double 207.0, double 208.0, double 301.0, double 302.0, double 303.0, double 304.0, double 305.0, double 306.0, double 307.0, double 308.0], align 32
@expected = constant [32 x double] [double 16.0, double 20.0, double 4.0, double -12.0, double -24.0, double -32.0, double 48.0, double -40.0, double 416.0, double 420.0, double 4.0, double -12.0, double -24.0, double -32.0, double 48.0, double -40.0, double 816.0, double 820.0, double 4.0, double -12.0, double -24.0, double -32.0, double 48.0, double -40.0, double 1216.0, double 1220.0, double 4.0, double -12.0, double -24.0, double -32.0, double 48.0, double -40.0]
@coeff = constant [6 x double] [double 1.0, double 2.0, double 3.0, double 4.0, double 5.0, double 6.0]
@lane = private constant [22 x i8] c"butterfly lane result\00"
@zero = private constant [25 x i8] c"zero count changes input\00"
declare void @pressure_butterfly(ptr, ptr, i64)
declare i32 @puts(ptr)

define i32 @check(i1 %ok, ptr %message) {
entry:
  br i1 %ok, label %pass, label %fail
fail:
  call i32 @puts(ptr %message)
  ret i32 1
pass:
  ret i32 0
}

define i32 @main() {
entry:
  call void @pressure_butterfly(ptr @data, ptr @coeff, i64 0)
  %first = load double, ptr @data
  %unchanged = fcmp oeq double %first, 1.0
  %initial = call i32 @check(i1 %unchanged, ptr @zero)
  call void @pressure_butterfly(ptr @data, ptr @coeff, i64 4)
  br label %loop
loop:
  %i = phi i64 [0, %entry], [%next, %loop]
  %errors = phi i32 [%initial, %entry], [%sum, %loop]
  %actual.ptr = getelementptr [32 x double], ptr @data, i64 0, i64 %i
  %expected.ptr = getelementptr [32 x double], ptr @expected, i64 0, i64 %i
  %actual = load double, ptr %actual.ptr
  %want = load double, ptr %expected.ptr
  %ok = fcmp oeq double %actual, %want
  %error = call i32 @check(i1 %ok, ptr @lane)
  %sum = add i32 %errors, %error
  %next = add nuw i64 %i, 1
  %more = icmp ult i64 %next, 32
  br i1 %more, label %loop, label %done
done:
  ret i32 %sum
}
