target datalayout = "e-m:e-p270:32:32-p271:32:32-p272:64:64-i64:64-i128:128-f80:128-n8:16:32:64-S128"
target triple = "x86_64-unknown-linux-gnu"

; Fixed expectations exercise both results and the non-sharing barriers.
declare i64 @unsigned_pair(i64 %a, i64 %b)
declare i64 @signed_pair(i64 %a, i64 %b)
declare i32 @unsigned_pair32(i32 %a, i32 %b)
declare i5 @signed_pair5(i5 %a, i5 %b)
declare i24 @unsigned_pair24(i24 %a, i24 %b)
declare i64 @safe_pair(i64 %a, i64 %b)
declare i64 @load_pair(i64 %a, ptr %p)
declare i64 @store_barrier(i64 %a, i64 %b, ptr %p)
declare i64 @mixed_signs(i64 %a, i64 %b)
declare i64 @different_operands(i64 %a, i64 %b, i64 %c)
declare i64 @different_blocks(i64 %a, i64 %b, i1 %condition)
declare i32 @puts(ptr)
@failures = internal global i32 0
@divisor = internal global i64 13
@output = internal global i64 0
@name0 = private constant [11 x i8] c"unsigned.0\00"
@name1 = private constant [11 x i8] c"unsigned.1\00"
@name2 = private constant [11 x i8] c"unsigned.2\00"
@name3 = private constant [11 x i8] c"unsigned.3\00"
@name4 = private constant [11 x i8] c"unsigned.4\00"
@name5 = private constant [9 x i8] c"signed.0\00"
@name6 = private constant [9 x i8] c"signed.1\00"
@name7 = private constant [9 x i8] c"signed.2\00"
@name8 = private constant [9 x i8] c"signed.3\00"
@name9 = private constant [9 x i8] c"signed.4\00"
@name10 = private constant [12 x i8] c"unsigned.32\00"
@name11 = private constant [9 x i8] c"signed.5\00"
@name12 = private constant [12 x i8] c"unsigned.24\00"
@name13 = private constant [5 x i8] c"safe\00"
@name14 = private constant [5 x i8] c"load\00"
@name15 = private constant [14 x i8] c"store.barrier\00"
@name16 = private constant [19 x i8] c"different.operands\00"
@name17 = private constant [12 x i8] c"mixed.signs\00"
@name18 = private constant [17 x i8] c"different.blocks\00"

define internal void @check(i1 %ok, ptr %name) {
  br i1 %ok, label %done, label %failed
failed:
  %ignored = call i32 @puts(ptr %name)
  %old = load i32, ptr @failures
  %new = add i32 %old, 1
  store i32 %new, ptr @failures
  br label %done
done:
  ret void
}

define internal void @case0() {
  %value = call i64 @unsigned_pair(i64 0, i64 13)
  %ok = icmp eq i64 %value, 0
  call void @check(i1 %ok, ptr @name0)
  ret void
}

define internal void @case1() {
  %value = call i64 @unsigned_pair(i64 1, i64 7)
  %ok = icmp eq i64 %value, 1
  call void @check(i1 %ok, ptr @name1)
  ret void
}

define internal void @case2() {
  %value = call i64 @unsigned_pair(i64 -1, i64 13)
  %ok = icmp eq i64 %value, 1418980313362273203
  call void @check(i1 %ok, ptr @name2)
  ret void
}

define internal void @case3() {
  %value = call i64 @unsigned_pair(i64 -9141386507638288913, i64 4886718345)
  %ok = icmp eq i64 %value, 1034669551
  call void @check(i1 %ok, ptr @name3)
  ret void
}

define internal void @case4() {
  %value = call i64 @unsigned_pair(i64 -1, i64 9223372036854775809)
  %ok = icmp eq i64 %value, 9223372036854775807
  call void @check(i1 %ok, ptr @name4)
  ret void
}

define internal void @case5() {
  %value = call i64 @signed_pair(i64 -8152436061464415727, i64 13)
  %ok = icmp eq i64 %value, 627110466266493513
  call void @check(i1 %ok, ptr @name5)
  ret void
}

define internal void @case6() {
  %value = call i64 @signed_pair(i64 8152436061464415727, i64 -13)
  %ok = icmp eq i64 %value, -627110466266493515
  call void @check(i1 %ok, ptr @name6)
  ret void
}

define internal void @case7() {
  %value = call i64 @signed_pair(i64 -123456, i64 -17)
  %ok = icmp eq i64 %value, -7264
  call void @check(i1 %ok, ptr @name7)
  ret void
}

define internal void @case8() {
  %value = call i64 @signed_pair(i64 -1, i64 17)
  %ok = icmp eq i64 %value, -1
  call void @check(i1 %ok, ptr @name8)
  ret void
}

define internal void @case9() {
  %value = call i64 @signed_pair(i64 -9223372036854775808, i64 2)
  %ok = icmp eq i64 %value, -4611686018427387904
  call void @check(i1 %ok, ptr @name9)
  ret void
}

define internal void @case10() {
  %value = call i32 @unsigned_pair32(i32 -1, i32 17)
  %extended = zext i32 %value to i64
  %ok = icmp eq i64 %extended, 252645135
  call void @check(i1 %ok, ptr @name10)
  ret void
}

define internal void @case11() {
  %value = call i5 @signed_pair5(i5 -15, i5 4)
  %extended = zext i5 %value to i64
  %ok = icmp eq i64 %extended, 0
  call void @check(i1 %ok, ptr @name11)
  ret void
}

define internal void @case12() {
  %value = call i24 @unsigned_pair24(i24 -1, i24 13)
  %extended = zext i24 %value to i64
  %ok = icmp eq i64 %extended, 1290555
  call void @check(i1 %ok, ptr @name12)
  ret void
}

define internal void @case13() {
  %value = call i64 @safe_pair(i64 123456789, i64 0)
  %ok = icmp eq i64 %value, 123456789
  call void @check(i1 %ok, ptr @name13)
  ret void
}

define internal void @case14() {
  %value = call i64 @load_pair(i64 123456789, ptr @divisor)
  %ok = icmp eq i64 %value, 9496677
  call void @check(i1 %ok, ptr @name14)
  ret void
}

define internal void @case15() {
  %value = call i64 @store_barrier(i64 123456789, i64 13, ptr @output)
  %ok = icmp eq i64 %value, 9496677
  call void @check(i1 %ok, ptr @name15)
  ret void
}

define internal void @case16() {
  %value = call i64 @different_operands(i64 123456789, i64 13, i64 17)
  %ok = icmp eq i64 %value, 9496677
  call void @check(i1 %ok, ptr @name16)
  ret void
}

define internal void @case17() {
  %value = call i64 @mixed_signs(i64 -123456789, i64 13)
  %ok = icmp eq i64 %value, -1418980313352776526
  call void @check(i1 %ok, ptr @name17)
  ret void
}

define internal void @case18() {
  %value = call i64 @different_blocks(i64 123456789, i64 13, i1 true)
  %ok = icmp eq i64 %value, 9496677
  call void @check(i1 %ok, ptr @name18)
  ret void
}

define i32 @main() {
  call void @case0()
  call void @case1()
  call void @case2()
  call void @case3()
  call void @case4()
  call void @case5()
  call void @case6()
  call void @case7()
  call void @case8()
  call void @case9()
  call void @case10()
  call void @case11()
  call void @case12()
  call void @case13()
  call void @case14()
  call void @case15()
  call void @case16()
  call void @case17()
  call void @case18()
  %failures = load i32, ptr @failures
  ret i32 %failures
}
