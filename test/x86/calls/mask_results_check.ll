; Runs the functions of mask_results.ll and compares the lanes.

target datalayout = "e-m:e-p270:32:32-p271:32:32-p272:64:64-i64:64-i128:128-f80:128-n8:16:32:64-S128"
target triple = "x86_64-unknown-linux-gnu"

declare i32 @puts(ptr)
declare <8 x i1> @from_dwords(<8 x i32>) #0
declare <4 x i1> @from_words(<4 x i16>) #0
declare <8 x i1> @zero() #0
declare <8 x i1> @constant() #0
declare <4 x i1> @either(i1, <4 x i1>) #0
declare i8 @invoked(<8 x i32>) #0
declare i8 @invoked_join(i1, <8 x i32>) #0

@failures = internal global i32 0
@name_from_dwords = private constant [12 x i8] c"from_dwords\00"
@name_from_words = private constant [11 x i8] c"from_words\00"
@name_zero = private constant [5 x i8] c"zero\00"
@name_constant = private constant [9 x i8] c"constant\00"
@name_either = private constant [7 x i8] c"either\00"
@name_invoked = private constant [8 x i8] c"invoked\00"
@name_invoked_join = private constant [13 x i8] c"invoked_join\00"

define internal void @check(i1 %ok, ptr %name) {
  br i1 %ok, label %done, label %failed

failed:
  %printed = call i32 @puts(ptr %name)
  %count = load i32, ptr @failures
  %more = add i32 %count, 1
  store i32 %more, ptr @failures
  br label %done

done:
  ret void
}

define i32 @main() #0 {
  %r0 = call <8 x i1> @from_dwords(<8 x i32> <i32 0, i32 5, i32 0, i32 0, i32 5, i32 5, i32 5, i32 0>)
  %b0 = bitcast <8 x i1> %r0 to i8
  %ok0 = icmp eq i8 %b0, -115
  call void @check(i1 %ok0, ptr @name_from_dwords)
  %r1 = call <4 x i1> @from_words(<4 x i16> <i16 5, i16 0, i16 5, i16 0>)
  %b1 = bitcast <4 x i1> %r1 to i4
  %ok1 = icmp eq i4 %b1, -6
  call void @check(i1 %ok1, ptr @name_from_words)
  %r2 = call <8 x i1> @zero()
  %b2 = bitcast <8 x i1> %r2 to i8
  %ok2 = icmp eq i8 %b2, 0
  call void @check(i1 %ok2, ptr @name_zero)
  %r3 = call <8 x i1> @constant()
  %b3 = bitcast <8 x i1> %r3 to i8
  %ok3 = icmp eq i8 %b3, -59
  call void @check(i1 %ok3, ptr @name_constant)
  %r4 = call <4 x i1> @either(i1 true, <4 x i1> <i1 1, i1 0, i1 0, i1 0>)
  %b4 = bitcast <4 x i1> %r4 to i4
  %ok4 = icmp eq i4 %b4, 1
  call void @check(i1 %ok4, ptr @name_either)
  %r5 = call <4 x i1> @either(i1 false, <4 x i1> <i1 1, i1 0, i1 0, i1 0>)
  %b5 = bitcast <4 x i1> %r5 to i4
  %ok5 = icmp eq i4 %b5, 6
  call void @check(i1 %ok5, ptr @name_either)
  %r6 = call i8 @invoked(<8 x i32> <i32 0, i32 5, i32 0, i32 0, i32 5, i32 5, i32 5, i32 0>)
  %ok6 = icmp eq i8 %r6, -115
  call void @check(i1 %ok6, ptr @name_invoked)
  %r7 = call i8 @invoked_join(i1 true, <8 x i32> <i32 0, i32 5, i32 0, i32 0, i32 5, i32 5, i32 5, i32 0>)
  %ok7 = icmp eq i8 %r7, -115
  call void @check(i1 %ok7, ptr @name_invoked_join)
  %r8 = call i8 @invoked_join(i1 false, <8 x i32> <i32 0, i32 5, i32 0, i32 0, i32 5, i32 5, i32 5, i32 0>)
  %ok8 = icmp eq i8 %r8, 0
  call void @check(i1 %ok8, ptr @name_invoked_join)
  %failed = load i32, ptr @failures
  ret i32 %failed
}

attributes #0 = { "target-cpu"="haswell" }
