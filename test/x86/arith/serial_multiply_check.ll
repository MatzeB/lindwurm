target triple = "x86_64-unknown-linux-gnu"

declare i32 @serial_mix(i32, i32)
declare i32 @serial_mix_small(i32, i32)
declare i32 @puts(ptr)

define i32 @check(i1 %ok, ptr %name) {
  br i1 %ok, label %pass, label %fail
fail:
  call i32 @puts(ptr %name)
  ret i32 1
pass:
  ret i32 0
}

@name0 = private constant [5 x i8] c"zero\00"
@name1 = private constant [9 x i8] c"one step\00"
@name2 = private constant [10 x i8] c"two steps\00"
@name3 = private constant [11 x i8] c"long chain\00"
@name4 = private constant [9 x i8] c"wrapping\00"

define i32 @main() {
  %result0 = call i32 @serial_mix(i32 0, i32 1)
  %small0 = call i32 @serial_mix_small(i32 0, i32 1)
  %ok0 = icmp eq i32 %result0, 0
  %small_ok0 = icmp eq i32 %small0, 0
  %both0 = and i1 %ok0, %small_ok0
  %failed0 = call i32 @check(i1 %both0, ptr @name0)
  %sum0 = add i32 0, %failed0
  %result1 = call i32 @serial_mix(i32 1, i32 1)
  %small1 = call i32 @serial_mix_small(i32 1, i32 1)
  %ok1 = icmp eq i32 %result1, 25189375
  %small_ok1 = icmp eq i32 %small1, 25189375
  %both1 = and i1 %ok1, %small_ok1
  %failed1 = call i32 @check(i1 %both1, ptr @name1)
  %sum1 = add i32 %sum0, %failed1
  %result2 = call i32 @serial_mix(i32 17, i32 2)
  %small2 = call i32 @serial_mix_small(i32 17, i32 2)
  %ok2 = icmp eq i32 %result2, 2049587111
  %small_ok2 = icmp eq i32 %small2, 2049587111
  %both2 = and i1 %ok2, %small_ok2
  %failed2 = call i32 @check(i1 %both2, ptr @name2)
  %sum2 = add i32 %sum1, %failed2
  %result3 = call i32 @serial_mix(i32 1361260282, i32 41)
  %small3 = call i32 @serial_mix_small(i32 1361260282, i32 41)
  %ok3 = icmp eq i32 %result3, 50309216
  %small_ok3 = icmp eq i32 %small3, 50309216
  %both3 = and i1 %ok3, %small_ok3
  %failed3 = call i32 @check(i1 %both3, ptr @name3)
  %sum3 = add i32 %sum2, %failed3
  %result4 = call i32 @serial_mix(i32 4294967295, i32 13)
  %small4 = call i32 @serial_mix_small(i32 4294967295, i32 13)
  %ok4 = icmp eq i32 %result4, 3311661529
  %small_ok4 = icmp eq i32 %small4, 3311661529
  %both4 = and i1 %ok4, %small_ok4
  %failed4 = call i32 @check(i1 %both4, ptr @name4)
  %sum4 = add i32 %sum3, %failed4
  ret i32 %sum4
}
