target triple = "x86_64-unknown-linux-gnu"
target datalayout = "e-m:e-i64:64-i128:128-n8:16:32:64-S128"

@source = private constant [8 x i64] [i64 81985529216486895, i64 1234605616436508552, i64 3, i64 4, i64 5, i64 6, i64 7, i64 8], align 8
@destination = private global [4 x i64] zeroinitializer, align 8
@failures = internal global i32 0
@shift = private constant [15 x i8] c"wide bit shift\00"
@store = private constant [13 x i8] c"packed store\00"
@high = private constant [11 x i8] c"upper lane\00"

declare i32 @puts(ptr)
declare i64 @wide_shift_no_avx(ptr)
declare i64 @wide_shift_avx(ptr)
declare void @wide_to_vector(ptr, i64)
declare i64 @upper_lane_i512(ptr)

define internal void @check(i1 %ok, ptr %label) {
  br i1 %ok, label %done, label %bad
bad:
  %unused = call i32 @puts(ptr %label)
  %old = load i32, ptr @failures
  %next = add i32 %old, 1
  store i32 %next, ptr @failures
  br label %done
done:
  ret void
}

define i32 @main(i32 %argc, ptr %argv) {
  %n = call i64 @wide_shift_no_avx(ptr @source)
  %n_ok = icmp eq i64 %n, 6153737366866707815
  call void @check(i1 %n_ok, ptr @shift)
  %test_avx = icmp ugt i32 %argc, 1
  br i1 %test_avx, label %avx, label %rest
avx:
  %v = call i64 @wide_shift_avx(ptr @source)
  %v_ok = icmp eq i64 %v, %n
  call void @check(i1 %v_ok, ptr @shift)
  br label %rest
rest:
  call void @wide_to_vector(ptr @destination, i64 -7)
  %all = load <4 x i64>, ptr @destination, align 8
  %predicate = icmp eq <4 x i64> %all, <i64 0, i64 0, i64 0, i64 -7>
  %mask = bitcast <4 x i1> %predicate to i4
  %mask_ok = icmp eq i4 %mask, -1
  call void @check(i1 %mask_ok, ptr @store)
  %upper = call i64 @upper_lane_i512(ptr @source)
  %upper_ok = icmp eq i64 %upper, 8
  call void @check(i1 %upper_ok, ptr @high)
  %result = load i32, ptr @failures
  ret i32 %result
}
