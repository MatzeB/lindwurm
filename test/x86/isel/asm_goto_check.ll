target triple = "x86_64-unknown-linux-gnu"

@validate_bool_failure = private constant [14 x i8] c"validate_bool\00"
@output_both_failure = private constant [12 x i8] c"output_both\00"
@join_failure = private constant [5 x i8] c"join\00"
@three_way_failure = private constant [10 x i8] c"three_way\00"
@shared_target_failure = private constant [14 x i8] c"shared_target\00"
@countdown_failure = private constant [10 x i8] c"countdown\00"
@two_outputs_failure = private constant [12 x i8] c"two_outputs\00"

declare i32 @validate_bool(i8)
declare i32 @output_both(i32)
declare i32 @join(i32, i32)
declare i32 @three_way(i32)
declare i32 @shared_target(i32, i1)
declare i32 @countdown(i32)
declare i64 @two_outputs(i64)
declare i32 @puts(ptr)

define i32 @check(i64 %value, i64 %expected, ptr %name) {
  %ok = icmp eq i64 %value, %expected
  br i1 %ok, label %pass, label %fail
pass:
  ret i32 0
fail:
  call i32 @puts(ptr %name)
  ret i32 1
}

define i32 @check32(i32 %value, i32 %expected, ptr %name) {
  %v = sext i32 %value to i64
  %e = sext i32 %expected to i64
  %r = call i32 @check(i64 %v, i64 %e, ptr %name)
  ret i32 %r
}

define i32 @main() {
  %v0 = call i32 @validate_bool(i8 0)
  %v1 = call i32 @validate_bool(i8 1)
  %v2 = call i32 @validate_bool(i8 2)
  %v01 = shl i32 %v1, 1
  %v02 = shl i32 %v2, 2
  %va = or i32 %v0, %v01
  %vb = or i32 %va, %v02
  %c1 = call i32 @check32(i32 %vb, i32 4, ptr @validate_bool_failure)

  %o1 = call i32 @output_both(i32 5)
  %o2 = call i32 @output_both(i32 0)
  %o3 = mul i32 %o1, 1000
  %o4 = add i32 %o3, %o2
  %c2 = call i32 @check32(i32 %o4, i32 6100, ptr @output_both_failure)

  ; x=2: r=3 < 5 -> small: (3-1)+3+3*7 = 26; x=10: r=11 -> big: 22+11+21 = 54
  %j1 = call i32 @join(i32 2, i32 7)
  %j2 = call i32 @join(i32 10, i32 7)
  %j3 = mul i32 %j1, 1000
  %j4 = add i32 %j3, %j2
  %c3 = call i32 @check32(i32 %j4, i32 26054, ptr @join_failure)

  %t1 = call i32 @three_way(i32 3)
  %t2 = call i32 @three_way(i32 15)
  %t3 = call i32 @three_way(i32 25)
  %t4 = mul i32 %t1, 100
  %t5 = mul i32 %t2, 10
  %t6 = add i32 %t4, %t5
  %t7 = add i32 %t6, %t3
  %c4 = call i32 @check32(i32 %t7, i32 12, ptr @three_way_failure)

  %s1 = call i32 @shared_target(i32 5, i1 false)
  %s2 = call i32 @shared_target(i32 5, i1 true)
  %s3 = mul i32 %s1, 10000
  %s4 = add i32 %s3, %s2
  %c5 = call i32 @check32(i32 %s4, i32 121000, ptr @shared_target_failure)

  ; 4+3+2+1 = 10, then the output 0
  %d1 = call i32 @countdown(i32 4)
  %c6 = call i32 @check32(i32 %d1, i32 10, ptr @countdown_failure)

  %p1 = call i64 @two_outputs(i64 9)
  %p2 = call i64 @two_outputs(i64 -4)
  %p3 = mul i64 %p1, 1000
  %p4 = add i64 %p3, %p2
  %c7 = call i32 @check(i64 %p4, i64 8996, ptr @two_outputs_failure)

  %a = add i32 %c1, %c2
  %b = add i32 %a, %c3
  %c = add i32 %b, %c4
  %d = add i32 %c, %c5
  %e = add i32 %d, %c6
  %f = add i32 %e, %c7
  ret i32 %f
}
