target triple = "x86_64-unknown-linux-gnu"

declare i64 @count_one(i64, i64)
declare i64 @subtract_one(i64, i64)
declare i64 @subtract_below_unsigned_max(i64, i64)
declare i32 @puts(ptr)

@add_message = private constant [17 x i8] c"division counter\00"
@sub_message = private constant [18 x i8] c"division subtract\00"
@max_message = private constant [17 x i8] c"unsigned maximum\00"

define internal i32 @check(i1 %ok, ptr %message) {
  br i1 %ok, label %pass, label %fail
pass:
  ret i32 0
fail:
  call i32 @puts(ptr %message)
  ret i32 1
}

define i32 @main() {
  %zero = call i64 @count_one(i64 0, i64 -1)
  %below = call i64 @count_one(i64 2, i64 12)
  %multiple = call i64 @count_one(i64 3, i64 12)
  %a = icmp eq i64 %zero, 0
  %b = icmp eq i64 %below, 12
  %c = icmp eq i64 %multiple, 13
  %ab = and i1 %a, %b
  %abc = and i1 %ab, %c
  %add_errors = call i32 @check(i1 %abc, ptr @add_message)

  %subtract_max = call i64 @subtract_one(i64 -1, i64 0)
  %subtract_other = call i64 @subtract_one(i64 -2, i64 0)
  %d = icmp eq i64 %subtract_max, -1
  %e = icmp eq i64 %subtract_other, 0
  %de = and i1 %d, %e
  %sub_errors = call i32 @check(i1 %de, ptr @sub_message)

  %on_bound = call i64 @subtract_below_unsigned_max(i64 -2, i64 12)
  %over_bound = call i64 @subtract_below_unsigned_max(i64 -1, i64 12)
  %f = icmp eq i64 %on_bound, 11
  %g = icmp eq i64 %over_bound, 12
  %fg = and i1 %f, %g
  %max_errors = call i32 @check(i1 %fg, ptr @max_message)

  %sum = add i32 %add_errors, %sub_errors
  %result = add i32 %sum, %max_errors
  ret i32 %result
}
