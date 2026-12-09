target triple = "x86_64-unknown-linux-gnu"

@sadd_failure = private unnamed_addr constant [24 x i8] c"sadd.with.overflow.i128\00"

@uadd_failure = private unnamed_addr constant [24 x i8] c"uadd.with.overflow.i128\00"

@ssub_failure = private unnamed_addr constant [24 x i8] c"ssub.with.overflow.i128\00"

@usub_failure = private unnamed_addr constant [24 x i8] c"usub.with.overflow.i128\00"

@smul_failure = private unnamed_addr constant [24 x i8] c"smul.with.overflow.i128\00"

@umul_failure = private unnamed_addr constant [24 x i8] c"umul.with.overflow.i128\00"


declare i32 @puts(ptr)

define internal i32 @check(i1 %ok, ptr %message) {
  br i1 %ok, label %pass, label %fail
fail:
  call i32 @puts(ptr %message)
  ret i32 1
pass:
  ret i32 0
}


declare { i128, i1 } @llvm.sadd.with.overflow.i128(i128, i128)

define i1 @sadd(i128 %a, i128 %b, i128 %expected, i1 %overflow) {
  %r = call { i128, i1 } @llvm.sadd.with.overflow.i128(i128 %a, i128 %b)
  %value = extractvalue { i128, i1 } %r, 0
  %flag = extractvalue { i128, i1 } %r, 1
  %value_ok = icmp eq i128 %value, %expected
  %flag_ok = icmp eq i1 %flag, %overflow
  %ok = and i1 %value_ok, %flag_ok
  ret i1 %ok
}


declare { i128, i1 } @llvm.uadd.with.overflow.i128(i128, i128)

define i1 @uadd(i128 %a, i128 %b, i128 %expected, i1 %overflow) {
  %r = call { i128, i1 } @llvm.uadd.with.overflow.i128(i128 %a, i128 %b)
  %value = extractvalue { i128, i1 } %r, 0
  %flag = extractvalue { i128, i1 } %r, 1
  %value_ok = icmp eq i128 %value, %expected
  %flag_ok = icmp eq i1 %flag, %overflow
  %ok = and i1 %value_ok, %flag_ok
  ret i1 %ok
}


declare { i128, i1 } @llvm.ssub.with.overflow.i128(i128, i128)

define i1 @ssub(i128 %a, i128 %b, i128 %expected, i1 %overflow) {
  %r = call { i128, i1 } @llvm.ssub.with.overflow.i128(i128 %a, i128 %b)
  %value = extractvalue { i128, i1 } %r, 0
  %flag = extractvalue { i128, i1 } %r, 1
  %value_ok = icmp eq i128 %value, %expected
  %flag_ok = icmp eq i1 %flag, %overflow
  %ok = and i1 %value_ok, %flag_ok
  ret i1 %ok
}


declare { i128, i1 } @llvm.usub.with.overflow.i128(i128, i128)

define i1 @usub(i128 %a, i128 %b, i128 %expected, i1 %overflow) {
  %r = call { i128, i1 } @llvm.usub.with.overflow.i128(i128 %a, i128 %b)
  %value = extractvalue { i128, i1 } %r, 0
  %flag = extractvalue { i128, i1 } %r, 1
  %value_ok = icmp eq i128 %value, %expected
  %flag_ok = icmp eq i1 %flag, %overflow
  %ok = and i1 %value_ok, %flag_ok
  ret i1 %ok
}


declare { i128, i1 } @llvm.smul.with.overflow.i128(i128, i128)

define i1 @smul(i128 %a, i128 %b, i128 %expected, i1 %overflow) {
  %r = call { i128, i1 } @llvm.smul.with.overflow.i128(i128 %a, i128 %b)
  %value = extractvalue { i128, i1 } %r, 0
  %flag = extractvalue { i128, i1 } %r, 1
  %value_ok = icmp eq i128 %value, %expected
  %flag_ok = icmp eq i1 %flag, %overflow
  %ok = and i1 %value_ok, %flag_ok
  ret i1 %ok
}


declare { i128, i1 } @llvm.umul.with.overflow.i128(i128, i128)

define i1 @umul(i128 %a, i128 %b, i128 %expected, i1 %overflow) {
  %r = call { i128, i1 } @llvm.umul.with.overflow.i128(i128 %a, i128 %b)
  %value = extractvalue { i128, i1 } %r, 0
  %flag = extractvalue { i128, i1 } %r, 1
  %value_ok = icmp eq i128 %value, %expected
  %flag_ok = icmp eq i1 %flag, %overflow
  %ok = and i1 %value_ok, %flag_ok
  ret i1 %ok
}

define i32 @main() {
  %sadd0 = call i1 @sadd(i128 170141183460469231731687303715884105727, i128 1, i128 170141183460469231731687303715884105728, i1 true)
  %sadd0.failure = call i32 @check(i1 %sadd0, ptr @sadd_failure)
  %sadd0.count = add i32 %sadd0.failure, 0
  %sadd1 = call i1 @sadd(i128 -170141183460469231731687303715884105728, i128 -1, i128 170141183460469231731687303715884105727, i1 true)
  %sadd1.failure = call i32 @check(i1 %sadd1, ptr @sadd_failure)
  %sadd1.count = add i32 %sadd1.failure, %sadd0.count
  %sadd2 = call i1 @sadd(i128 170141183460469231731687303715884105727, i128 -170141183460469231731687303715884105728, i128 340282366920938463463374607431768211455, i1 false)
  %sadd2.failure = call i32 @check(i1 %sadd2, ptr @sadd_failure)
  %sadd2.count = add i32 %sadd2.failure, %sadd1.count
  %sadd3 = call i1 @sadd(i128 18446744073709551615, i128 1, i128 18446744073709551616, i1 false)
  %sadd3.failure = call i32 @check(i1 %sadd3, ptr @sadd_failure)
  %sadd3.count = add i32 %sadd3.failure, %sadd2.count
  %uadd0 = call i1 @uadd(i128 340282366920938463463374607431768211455, i128 1, i128 0, i1 true)
  %uadd0.failure = call i32 @check(i1 %uadd0, ptr @uadd_failure)
  %uadd0.count = add i32 %uadd0.failure, %sadd3.count
  %uadd1 = call i1 @uadd(i128 18446744073709551615, i128 1, i128 18446744073709551616, i1 false)
  %uadd1.failure = call i32 @check(i1 %uadd1, ptr @uadd_failure)
  %uadd1.count = add i32 %uadd1.failure, %uadd0.count
  %uadd2 = call i1 @uadd(i128 170141183460469231731687303715884105728, i128 170141183460469231731687303715884105728, i128 0, i1 true)
  %uadd2.failure = call i32 @check(i1 %uadd2, ptr @uadd_failure)
  %uadd2.count = add i32 %uadd2.failure, %uadd1.count
  %uadd3 = call i1 @uadd(i128 33, i128 44, i128 77, i1 false)
  %uadd3.failure = call i32 @check(i1 %uadd3, ptr @uadd_failure)
  %uadd3.count = add i32 %uadd3.failure, %uadd2.count
  %ssub0 = call i1 @ssub(i128 -170141183460469231731687303715884105728, i128 1, i128 170141183460469231731687303715884105727, i1 true)
  %ssub0.failure = call i32 @check(i1 %ssub0, ptr @ssub_failure)
  %ssub0.count = add i32 %ssub0.failure, %uadd3.count
  %ssub1 = call i1 @ssub(i128 170141183460469231731687303715884105727, i128 -1, i128 170141183460469231731687303715884105728, i1 true)
  %ssub1.failure = call i32 @check(i1 %ssub1, ptr @ssub_failure)
  %ssub1.count = add i32 %ssub1.failure, %ssub0.count
  %ssub2 = call i1 @ssub(i128 -170141183460469231731687303715884105728, i128 -170141183460469231731687303715884105728, i128 0, i1 false)
  %ssub2.failure = call i32 @check(i1 %ssub2, ptr @ssub_failure)
  %ssub2.count = add i32 %ssub2.failure, %ssub1.count
  %ssub3 = call i1 @ssub(i128 18446744073709551616, i128 1, i128 18446744073709551615, i1 false)
  %ssub3.failure = call i32 @check(i1 %ssub3, ptr @ssub_failure)
  %ssub3.count = add i32 %ssub3.failure, %ssub2.count
  %usub0 = call i1 @usub(i128 0, i128 1, i128 340282366920938463463374607431768211455, i1 true)
  %usub0.failure = call i32 @check(i1 %usub0, ptr @usub_failure)
  %usub0.count = add i32 %usub0.failure, %ssub3.count
  %usub1 = call i1 @usub(i128 18446744073709551616, i128 1, i128 18446744073709551615, i1 false)
  %usub1.failure = call i32 @check(i1 %usub1, ptr @usub_failure)
  %usub1.count = add i32 %usub1.failure, %usub0.count
  %usub2 = call i1 @usub(i128 1, i128 18446744073709551616, i128 340282366920938463444927863358058659841, i1 true)
  %usub2.failure = call i32 @check(i1 %usub2, ptr @usub_failure)
  %usub2.count = add i32 %usub2.failure, %usub1.count
  %usub3 = call i1 @usub(i128 340282366920938463463374607431768211455, i128 1, i128 340282366920938463463374607431768211454, i1 false)
  %usub3.failure = call i32 @check(i1 %usub3, ptr @usub_failure)
  %usub3.count = add i32 %usub3.failure, %usub2.count
  %smul0 = call i1 @smul(i128 -170141183460469231731687303715884105728, i128 1, i128 170141183460469231731687303715884105728, i1 false)
  %smul0.failure = call i32 @check(i1 %smul0, ptr @smul_failure)
  %smul0.count = add i32 %smul0.failure, %usub3.count
  %smul1 = call i1 @smul(i128 -170141183460469231731687303715884105728, i128 -1, i128 170141183460469231731687303715884105728, i1 true)
  %smul1.failure = call i32 @check(i1 %smul1, ptr @smul_failure)
  %smul1.count = add i32 %smul1.failure, %smul0.count
  %smul2 = call i1 @smul(i128 -170141183460469231731687303715884105728, i128 0, i128 0, i1 false)
  %smul2.failure = call i32 @check(i1 %smul2, ptr @smul_failure)
  %smul2.count = add i32 %smul2.failure, %smul1.count
  %smul3 = call i1 @smul(i128 170141183460469231731687303715884105727, i128 2, i128 340282366920938463463374607431768211454, i1 true)
  %smul3.failure = call i32 @check(i1 %smul3, ptr @smul_failure)
  %smul3.count = add i32 %smul3.failure, %smul2.count
  %smul4 = call i1 @smul(i128 18446744073709551616, i128 18446744073709551616, i128 0, i1 true)
  %smul4.failure = call i32 @check(i1 %smul4, ptr @smul_failure)
  %smul4.count = add i32 %smul4.failure, %smul3.count
  %smul5 = call i1 @smul(i128 73786976294838206464, i128 -2305843009213693952, i128 170141183460469231731687303715884105728, i1 false)
  %smul5.failure = call i32 @check(i1 %smul5, ptr @smul_failure)
  %smul5.count = add i32 %smul5.failure, %smul4.count
  %smul6 = call i1 @smul(i128 73786976294838206464, i128 2305843009213693952, i128 170141183460469231731687303715884105728, i1 true)
  %smul6.failure = call i32 @check(i1 %smul6, ptr @smul_failure)
  %smul6.count = add i32 %smul6.failure, %smul5.count
  %smul7 = call i1 @smul(i128 5, i128 -7, i128 340282366920938463463374607431768211421, i1 false)
  %smul7.failure = call i32 @check(i1 %smul7, ptr @smul_failure)
  %smul7.count = add i32 %smul7.failure, %smul6.count
  %smul8 = call i1 @smul(i128 18446744073709551617, i128 18446744073709551615, i128 340282366920938463463374607431768211455, i1 true)
  %smul8.failure = call i32 @check(i1 %smul8, ptr @smul_failure)
  %smul8.count = add i32 %smul8.failure, %smul7.count
  %smul9 = call i1 @smul(i128 -18446744073709551617, i128 18446744073709551617, i128 340282366920938463426481119284349108223, i1 true)
  %smul9.failure = call i32 @check(i1 %smul9, ptr @smul_failure)
  %smul9.count = add i32 %smul9.failure, %smul8.count
  %umul0 = call i1 @umul(i128 340282366920938463463374607431768211455, i128 0, i128 0, i1 false)
  %umul0.failure = call i32 @check(i1 %umul0, ptr @umul_failure)
  %umul0.count = add i32 %umul0.failure, %smul9.count
  %umul1 = call i1 @umul(i128 340282366920938463463374607431768211455, i128 1, i128 340282366920938463463374607431768211455, i1 false)
  %umul1.failure = call i32 @check(i1 %umul1, ptr @umul_failure)
  %umul1.count = add i32 %umul1.failure, %umul0.count
  %umul2 = call i1 @umul(i128 18446744073709551616, i128 18446744073709551616, i128 0, i1 true)
  %umul2.failure = call i32 @check(i1 %umul2, ptr @umul_failure)
  %umul2.count = add i32 %umul2.failure, %umul1.count
  %umul3 = call i1 @umul(i128 340282366920938463463374607431768211455, i128 2, i128 340282366920938463463374607431768211454, i1 true)
  %umul3.failure = call i32 @check(i1 %umul3, ptr @umul_failure)
  %umul3.count = add i32 %umul3.failure, %umul2.count
  ret i32 %umul3.count
}
