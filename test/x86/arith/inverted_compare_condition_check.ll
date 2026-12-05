target triple = "x86_64-unknown-linux-gnu"

declare i32 @ordered_le(double, double, i32)
declare i32 @unordered_ne(double, double, i32)
declare i32 @puts(ptr)

define i32 @check(i1 %ok, ptr %name) {
  br i1 %ok, label %pass, label %fail
fail:
  call i32 @puts(ptr %name)
  ret i32 1
pass:
  ret i32 0
}

@name0 = private constant [5 x i8] c"less\00"
@name1 = private constant [8 x i8] c"greater\00"
@name2 = private constant [6 x i8] c"equal\00"
@name3 = private constant [12 x i8] c"not ordered\00"
@name4 = private constant [14 x i8] c"unordered rhs\00"
@name5 = private constant [8 x i8] c"unequal\00"
@name6 = private constant [14 x i8] c"ordered equal\00"
@name7 = private constant [18 x i8] c"unordered unequal\00"

define i32 @main() {
  %result0 = call i32 @ordered_le(double 1.0, double 2.0, i32 16)
  %ok0 = icmp eq i32 %result0, 19
  %failed0 = call i32 @check(i1 %ok0, ptr @name0)
  %sum0 = add i32 0, %failed0
  %result1 = call i32 @ordered_le(double 2.0, double 1.0, i32 16)
  %ok1 = icmp eq i32 %result1, 25
  %failed1 = call i32 @check(i1 %ok1, ptr @name1)
  %sum1 = add i32 %sum0, %failed1
  %result2 = call i32 @ordered_le(double 1.0, double 1.0, i32 16)
  %ok2 = icmp eq i32 %result2, 19
  %failed2 = call i32 @check(i1 %ok2, ptr @name2)
  %sum2 = add i32 %sum1, %failed2
  %result3 = call i32 @ordered_le(double 0x7FF8000000000000, double 1.0, i32 16)
  %ok3 = icmp eq i32 %result3, 25
  %failed3 = call i32 @check(i1 %ok3, ptr @name3)
  %sum3 = add i32 %sum2, %failed3
  %result4 = call i32 @ordered_le(double 1.0, double 0x7FF8000000000000, i32 16)
  %ok4 = icmp eq i32 %result4, 25
  %failed4 = call i32 @check(i1 %ok4, ptr @name4)
  %sum4 = add i32 %sum3, %failed4
  %result5 = call i32 @unordered_ne(double 1.0, double 2.0, i32 16)
  %ok5 = icmp eq i32 %result5, 19
  %failed5 = call i32 @check(i1 %ok5, ptr @name5)
  %sum5 = add i32 %sum4, %failed5
  %result6 = call i32 @unordered_ne(double 1.0, double 1.0, i32 16)
  %ok6 = icmp eq i32 %result6, 25
  %failed6 = call i32 @check(i1 %ok6, ptr @name6)
  %sum6 = add i32 %sum5, %failed6
  %result7 = call i32 @unordered_ne(double 0x7FF8000000000000, double 1.0, i32 16)
  %ok7 = icmp eq i32 %result7, 19
  %failed7 = call i32 @check(i1 %ok7, ptr @name7)
  %sum7 = add i32 %sum6, %failed7
  ret i32 %sum7
}
