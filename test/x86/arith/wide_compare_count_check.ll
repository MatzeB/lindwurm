target triple = "x86_64-unknown-linux-gnu"

declare i64 @count_ult(i128, i128, i64)
declare i64 @count_ule(i128, i128, i64)
declare i64 @count_ugt(i128, i128, i64)
declare i64 @count_uge(i128, i128, i64)
declare i32 @puts(ptr)

define i32 @check(i1 %ok, ptr %name) {
  br i1 %ok, label %pass, label %fail
fail:
  call i32 @puts(ptr %name)
  ret i32 1
pass:
  ret i32 0
}

@name0 = private constant [15 x i8] c"ult low_borrow\00"
@name1 = private constant [16 x i8] c"ult low_decides\00"
@name2 = private constant [16 x i8] c"ult low_smaller\00"
@name3 = private constant [15 x i8] c"ult equal_wrap\00"
@name4 = private constant [17 x i8] c"ult unsigned_top\00"
@name5 = private constant [15 x i8] c"ule low_borrow\00"
@name6 = private constant [16 x i8] c"ule low_decides\00"
@name7 = private constant [16 x i8] c"ule low_smaller\00"
@name8 = private constant [15 x i8] c"ule equal_wrap\00"
@name9 = private constant [17 x i8] c"ule unsigned_top\00"
@name10 = private constant [15 x i8] c"ugt low_borrow\00"
@name11 = private constant [16 x i8] c"ugt low_decides\00"
@name12 = private constant [16 x i8] c"ugt low_smaller\00"
@name13 = private constant [15 x i8] c"ugt equal_wrap\00"
@name14 = private constant [17 x i8] c"ugt unsigned_top\00"
@name15 = private constant [15 x i8] c"uge low_borrow\00"
@name16 = private constant [16 x i8] c"uge low_decides\00"
@name17 = private constant [16 x i8] c"uge low_smaller\00"
@name18 = private constant [15 x i8] c"uge equal_wrap\00"
@name19 = private constant [17 x i8] c"uge unsigned_top\00"

define i32 @main() {
  %result0 = call i64 @count_ult(i128 18446744073709551615, i128 18446744073709551616, i64 9)
  %ok0 = icmp eq i64 %result0, 10
  %failed0 = call i32 @check(i1 %ok0, ptr @name0)
  %sum0 = add i32 0, %failed0
  %result1 = call i64 @count_ult(i128 18446744073709551617, i128 18446744073709551616, i64 9)
  %ok1 = icmp eq i64 %result1, 9
  %failed1 = call i32 @check(i1 %ok1, ptr @name1)
  %sum1 = add i32 %sum0, %failed1
  %result2 = call i64 @count_ult(i128 18446744073709551616, i128 18446744073709551617, i64 9)
  %ok2 = icmp eq i64 %result2, 10
  %failed2 = call i32 @check(i1 %ok2, ptr @name2)
  %sum2 = add i32 %sum1, %failed2
  %result3 = call i64 @count_ult(i128 340282366920938463463374607431768211455, i128 340282366920938463463374607431768211455, i64 -1)
  %ok3 = icmp eq i64 %result3, 18446744073709551615
  %failed3 = call i32 @check(i1 %ok3, ptr @name3)
  %sum3 = add i32 %sum2, %failed3
  %result4 = call i64 @count_ult(i128 170141183460469231731687303715884105728, i128 0, i64 9)
  %ok4 = icmp eq i64 %result4, 9
  %failed4 = call i32 @check(i1 %ok4, ptr @name4)
  %sum4 = add i32 %sum3, %failed4
  %result5 = call i64 @count_ule(i128 18446744073709551615, i128 18446744073709551616, i64 9)
  %ok5 = icmp eq i64 %result5, 10
  %failed5 = call i32 @check(i1 %ok5, ptr @name5)
  %sum5 = add i32 %sum4, %failed5
  %result6 = call i64 @count_ule(i128 18446744073709551617, i128 18446744073709551616, i64 9)
  %ok6 = icmp eq i64 %result6, 9
  %failed6 = call i32 @check(i1 %ok6, ptr @name6)
  %sum6 = add i32 %sum5, %failed6
  %result7 = call i64 @count_ule(i128 18446744073709551616, i128 18446744073709551617, i64 9)
  %ok7 = icmp eq i64 %result7, 10
  %failed7 = call i32 @check(i1 %ok7, ptr @name7)
  %sum7 = add i32 %sum6, %failed7
  %result8 = call i64 @count_ule(i128 340282366920938463463374607431768211455, i128 340282366920938463463374607431768211455, i64 -1)
  %ok8 = icmp eq i64 %result8, 0
  %failed8 = call i32 @check(i1 %ok8, ptr @name8)
  %sum8 = add i32 %sum7, %failed8
  %result9 = call i64 @count_ule(i128 170141183460469231731687303715884105728, i128 0, i64 9)
  %ok9 = icmp eq i64 %result9, 9
  %failed9 = call i32 @check(i1 %ok9, ptr @name9)
  %sum9 = add i32 %sum8, %failed9
  %result10 = call i64 @count_ugt(i128 18446744073709551615, i128 18446744073709551616, i64 9)
  %ok10 = icmp eq i64 %result10, 9
  %failed10 = call i32 @check(i1 %ok10, ptr @name10)
  %sum10 = add i32 %sum9, %failed10
  %result11 = call i64 @count_ugt(i128 18446744073709551617, i128 18446744073709551616, i64 9)
  %ok11 = icmp eq i64 %result11, 10
  %failed11 = call i32 @check(i1 %ok11, ptr @name11)
  %sum11 = add i32 %sum10, %failed11
  %result12 = call i64 @count_ugt(i128 18446744073709551616, i128 18446744073709551617, i64 9)
  %ok12 = icmp eq i64 %result12, 9
  %failed12 = call i32 @check(i1 %ok12, ptr @name12)
  %sum12 = add i32 %sum11, %failed12
  %result13 = call i64 @count_ugt(i128 340282366920938463463374607431768211455, i128 340282366920938463463374607431768211455, i64 -1)
  %ok13 = icmp eq i64 %result13, 18446744073709551615
  %failed13 = call i32 @check(i1 %ok13, ptr @name13)
  %sum13 = add i32 %sum12, %failed13
  %result14 = call i64 @count_ugt(i128 170141183460469231731687303715884105728, i128 0, i64 9)
  %ok14 = icmp eq i64 %result14, 10
  %failed14 = call i32 @check(i1 %ok14, ptr @name14)
  %sum14 = add i32 %sum13, %failed14
  %result15 = call i64 @count_uge(i128 18446744073709551615, i128 18446744073709551616, i64 9)
  %ok15 = icmp eq i64 %result15, 9
  %failed15 = call i32 @check(i1 %ok15, ptr @name15)
  %sum15 = add i32 %sum14, %failed15
  %result16 = call i64 @count_uge(i128 18446744073709551617, i128 18446744073709551616, i64 9)
  %ok16 = icmp eq i64 %result16, 10
  %failed16 = call i32 @check(i1 %ok16, ptr @name16)
  %sum16 = add i32 %sum15, %failed16
  %result17 = call i64 @count_uge(i128 18446744073709551616, i128 18446744073709551617, i64 9)
  %ok17 = icmp eq i64 %result17, 9
  %failed17 = call i32 @check(i1 %ok17, ptr @name17)
  %sum17 = add i32 %sum16, %failed17
  %result18 = call i64 @count_uge(i128 340282366920938463463374607431768211455, i128 340282366920938463463374607431768211455, i64 -1)
  %ok18 = icmp eq i64 %result18, 0
  %failed18 = call i32 @check(i1 %ok18, ptr @name18)
  %sum18 = add i32 %sum17, %failed18
  %result19 = call i64 @count_uge(i128 170141183460469231731687303715884105728, i128 0, i64 9)
  %ok19 = icmp eq i64 %result19, 10
  %failed19 = call i32 @check(i1 %ok19, ptr @name19)
  %sum19 = add i32 %sum18, %failed19
  ret i32 %sum19
}
