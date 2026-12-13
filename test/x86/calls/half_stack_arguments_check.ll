; Runs half_stack_arguments.ll: the ninth and tenth argument arrive.

target datalayout = "e-m:e-p270:32:32-p271:32:32-p272:64:64-i64:64-i128:128-f80:128-n8:16:32:64-S128"
target triple = "x86_64-unknown-linux-gnu"

declare half @half_ninth(half, half, half, half, half, half, half, half, half, half)
declare i16 @half_tenth_bits(half, half, half, half, half, half, half, half, half, half)
declare half @half_pass(half, half, half, half, half, half, half, half, half, half)

declare bfloat @bfloat_ninth(bfloat, bfloat, bfloat, bfloat, bfloat, bfloat, bfloat, bfloat, bfloat, bfloat)
declare i16 @bfloat_tenth_bits(bfloat, bfloat, bfloat, bfloat, bfloat, bfloat, bfloat, bfloat, bfloat, bfloat)
declare bfloat @bfloat_pass(bfloat, bfloat, bfloat, bfloat, bfloat, bfloat, bfloat, bfloat, bfloat, bfloat)

declare i32 @puts(ptr)

@failures = internal global i32 0
@name1 = private constant [11 x i8] c"half_ninth\00"
@name2 = private constant [16 x i8] c"half_tenth_bits\00"
@name3 = private constant [10 x i8] c"half_pass\00"
@name4 = private constant [13 x i8] c"bfloat_ninth\00"
@name5 = private constant [18 x i8] c"bfloat_tenth_bits\00"
@name6 = private constant [12 x i8] c"bfloat_pass\00"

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

define i32 @main() {
  %r1 = call half @half_ninth(half 0xH3C00, half 0xH4000, half 0xH4200, half 0xH4400, half 0xH4500, half 0xH4600, half 0xH4700, half 0xH4800, half 0xH1234, half 0xHABCD)
  %b1 = bitcast half %r1 to i16
  %ok1 = icmp eq i16 %b1, 4660
  call void @check(i1 %ok1, ptr @name1)
  %r2 = call i16 @half_tenth_bits(half 0xH3C00, half 0xH4000, half 0xH4200, half 0xH4400, half 0xH4500, half 0xH4600, half 0xH4700, half 0xH4800, half 0xH1234, half 0xHABCD)
  %ok2 = icmp eq i16 %r2, -21555
  call void @check(i1 %ok2, ptr @name2)
  %r3 = call half @half_pass(half 0xH3C00, half 0xH4000, half 0xH4200, half 0xH4400, half 0xH4500, half 0xH4600, half 0xH4700, half 0xH4800, half 0xH1234, half 0xHABCD)
  %b3 = bitcast half %r3 to i16
  %ok3 = icmp eq i16 %b3, -21555
  call void @check(i1 %ok3, ptr @name3)
  %r4 = call bfloat @bfloat_ninth(bfloat 0xR3F80, bfloat 0xR4000, bfloat 0xR4040, bfloat 0xR4080, bfloat 0xR40A0, bfloat 0xR40C0, bfloat 0xR40E0, bfloat 0xR4100, bfloat 0xR1234, bfloat 0xRABCD)
  %b4 = bitcast bfloat %r4 to i16
  %ok4 = icmp eq i16 %b4, 4660
  call void @check(i1 %ok4, ptr @name4)
  %r5 = call i16 @bfloat_tenth_bits(bfloat 0xR3F80, bfloat 0xR4000, bfloat 0xR4040, bfloat 0xR4080, bfloat 0xR40A0, bfloat 0xR40C0, bfloat 0xR40E0, bfloat 0xR4100, bfloat 0xR1234, bfloat 0xRABCD)
  %ok5 = icmp eq i16 %r5, -21555
  call void @check(i1 %ok5, ptr @name5)
  %r6 = call bfloat @bfloat_pass(bfloat 0xR3F80, bfloat 0xR4000, bfloat 0xR4040, bfloat 0xR4080, bfloat 0xR40A0, bfloat 0xR40C0, bfloat 0xR40E0, bfloat 0xR4100, bfloat 0xR1234, bfloat 0xRABCD)
  %b6 = bitcast bfloat %r6 to i16
  %ok6 = icmp eq i16 %b6, -21555
  call void @check(i1 %ok6, ptr @name6)
  %failed = load i32, ptr @failures
  ret i32 %failed
}
