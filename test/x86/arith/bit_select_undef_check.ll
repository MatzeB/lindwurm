target triple = "x86_64-unknown-linux-gnu"
target datalayout = "e-m:e-i64:64-i128:128-n8:16:32:64-S128"

declare i32 @puts(ptr)
@undef_name = private constant [18 x i8] c"undef mask choice\00"
@frozen_name = private constant [19 x i8] c"shared frozen mask\00"
declare i32 @direct_undef32(i32, i32)
declare i32 @shared_freeze32(i32, i32, ptr)
declare i64 @direct_undef64(i64, i64)
declare i64 @shared_freeze64(i64, i64, ptr)
define i32 @check(i1 %ok, ptr %name) {
  br i1 %ok, label %pass, label %fail
fail:
  call i32 @puts(ptr %name)
  ret i32 1
pass:
  ret i32 0
}
define i32 @main() "target-features"="-bmi" {
  %slot = alloca i64, align 8

  %u32 = call i32 @direct_undef32(i32 2, i32 2)
  %ok0 = icmp eq i32 %u32, 2
  %e0 = call i32 @check(i1 %ok0, ptr @undef_name)
  %sum0 = add i32 0, %e0
  %r1 = call i32 @shared_freeze32(i32 2, i32 2, ptr %slot)
  %m1 = load i32, ptr %slot, align 1
  %d1 = xor i32 2, 2
  %masked1 = and i32 %d1, %m1
  %want1 = xor i32 %masked1, 2
  %ok1 = icmp eq i32 %r1, %want1
  %e1 = call i32 @check(i1 %ok1, ptr @frozen_name)
  %sum1 = add i32 %sum0, %e1
  %r2 = call i32 @shared_freeze32(i32 0, i32 4294967295, ptr %slot)
  %m2 = load i32, ptr %slot, align 1
  %d2 = xor i32 0, 4294967295
  %masked2 = and i32 %d2, %m2
  %want2 = xor i32 %masked2, 4294967295
  %ok2 = icmp eq i32 %r2, %want2
  %e2 = call i32 @check(i1 %ok2, ptr @frozen_name)
  %sum2 = add i32 %sum1, %e2
  %r3 = call i32 @shared_freeze32(i32 1431655765, i32 2863311530, ptr %slot)
  %m3 = load i32, ptr %slot, align 1
  %d3 = xor i32 1431655765, 2863311530
  %masked3 = and i32 %d3, %m3
  %want3 = xor i32 %masked3, 2863311530
  %ok3 = icmp eq i32 %r3, %want3
  %e3 = call i32 @check(i1 %ok3, ptr @frozen_name)
  %sum3 = add i32 %sum2, %e3
  %u64 = call i64 @direct_undef64(i64 2, i64 2)
  %ok4 = icmp eq i64 %u64, 2
  %e4 = call i32 @check(i1 %ok4, ptr @undef_name)
  %sum4 = add i32 %sum3, %e4
  %r5 = call i64 @shared_freeze64(i64 2, i64 2, ptr %slot)
  %m5 = load i64, ptr %slot, align 1
  %d5 = xor i64 2, 2
  %masked5 = and i64 %d5, %m5
  %want5 = xor i64 %masked5, 2
  %ok5 = icmp eq i64 %r5, %want5
  %e5 = call i32 @check(i1 %ok5, ptr @frozen_name)
  %sum5 = add i32 %sum4, %e5
  %r6 = call i64 @shared_freeze64(i64 0, i64 18446744073709551615, ptr %slot)
  %m6 = load i64, ptr %slot, align 1
  %d6 = xor i64 0, 18446744073709551615
  %masked6 = and i64 %d6, %m6
  %want6 = xor i64 %masked6, 18446744073709551615
  %ok6 = icmp eq i64 %r6, %want6
  %e6 = call i32 @check(i1 %ok6, ptr @frozen_name)
  %sum6 = add i32 %sum5, %e6
  %r7 = call i64 @shared_freeze64(i64 1431655765, i64 2863311530, ptr %slot)
  %m7 = load i64, ptr %slot, align 1
  %d7 = xor i64 1431655765, 2863311530
  %masked7 = and i64 %d7, %m7
  %want7 = xor i64 %masked7, 2863311530
  %ok7 = icmp eq i64 %r7, %want7
  %e7 = call i32 @check(i1 %ok7, ptr @frozen_name)
  %sum7 = add i32 %sum6, %e7
  ret i32 %sum7
}
