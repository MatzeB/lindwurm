target triple = "x86_64-unknown-linux-gnu"

declare i32 @threshold(i64)
declare i32 @threshold_unaligned(i64)
declare i32 @puts(ptr)

define i32 @check(i1 %ok, ptr %name) {
  br i1 %ok, label %pass, label %fail
fail:
  call i32 @puts(ptr %name)
  ret i32 1
pass:
  ret i32 0
}

@name0 = private constant [12 x i8] c"below first\00"
@name1 = private constant [6 x i8] c"first\00"
@name2 = private constant [12 x i8] c"above first\00"
@name3 = private constant [13 x i8] c"below second\00"
@name4 = private constant [7 x i8] c"second\00"
@name5 = private constant [9 x i8] c"high bit\00"
@name6 = private constant [16 x i8] c"unaligned below\00"
@name7 = private constant [16 x i8] c"unaligned equal\00"

define i32 @main() {
  %result0 = call i32 @threshold(i64 99999999999)
  %ok0 = icmp eq i32 %result0, 11
  %failed0 = call i32 @check(i1 %ok0, ptr @name0)
  %sum0 = add i32 0, %failed0
  %result1 = call i32 @threshold(i64 100000000000)
  %ok1 = icmp eq i32 %result1, 12
  %failed1 = call i32 @check(i1 %ok1, ptr @name1)
  %sum1 = add i32 %sum0, %failed1
  %result2 = call i32 @threshold(i64 100000000001)
  %ok2 = icmp eq i32 %result2, 12
  %failed2 = call i32 @check(i1 %ok2, ptr @name2)
  %sum2 = add i32 %sum1, %failed2
  %result3 = call i32 @threshold(i64 999999999999)
  %ok3 = icmp eq i32 %result3, 12
  %failed3 = call i32 @check(i1 %ok3, ptr @name3)
  %sum3 = add i32 %sum2, %failed3
  %result4 = call i32 @threshold(i64 1000000000000)
  %ok4 = icmp eq i32 %result4, 13
  %failed4 = call i32 @check(i1 %ok4, ptr @name4)
  %sum4 = add i32 %sum3, %failed4
  %result5 = call i32 @threshold(i64 -9223372036854775808)
  %ok5 = icmp eq i32 %result5, 13
  %failed5 = call i32 @check(i1 %ok5, ptr @name5)
  %sum5 = add i32 %sum4, %failed5
  %result6 = call i32 @threshold_unaligned(i64 100000000000)
  %ok6 = icmp eq i32 %result6, 11
  %failed6 = call i32 @check(i1 %ok6, ptr @name6)
  %sum6 = add i32 %sum5, %failed6
  %result7 = call i32 @threshold_unaligned(i64 100000000001)
  %ok7 = icmp eq i32 %result7, 12
  %failed7 = call i32 @check(i1 %ok7, ptr @name7)
  %sum7 = add i32 %sum6, %failed7
  ret i32 %sum7
}
