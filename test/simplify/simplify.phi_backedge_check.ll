@binary_msg = private constant [12 x i8] c"FAIL binary\00"
@compare_msg = private constant [13 x i8] c"FAIL compare\00"
@common_msg = private constant [12 x i8] c"FAIL common\00"

declare i64 @binary()
declare i1 @compare()
declare i64 @common()
declare i32 @puts(ptr)

define internal i32 @check(i1 %ok, ptr %message) {
  br i1 %ok, label %pass, label %fail
fail:
  call i32 @puts(ptr %message)
  ret i32 1
pass:
  ret i32 0
}

define i32 @main() {
  %a = call i64 @binary()
  %a_ok = icmp eq i64 %a, 1
  %x = call i32 @check(i1 %a_ok, ptr @binary_msg)
  %b = call i1 @compare()
  %b_ok = xor i1 %b, true
  %y = call i32 @check(i1 %b_ok, ptr @compare_msg)
  %c = call i64 @common()
  %c_ok = icmp eq i64 %c, 1
  %z = call i32 @check(i1 %c_ok, ptr @common_msg)
  %xy = add i32 %x, %y
  %failures = add i32 %xy, %z
  ret i32 %failures
}
