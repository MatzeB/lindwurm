target triple = "x86_64-unknown-linux-gnu"

@all = private constant i256 -1
@two = private constant i256 2
@a = private constant i256 340282366920938463463374607431768211455
@multiplication = private constant [20 x i8] c"wide multiply carry\00"
@dispatching = private constant [14 x i8] c"wide dispatch\00"

declare void @multiply_into(ptr, ptr, ptr)
declare i32 @dispatch(i64, i64)
declare i32 @puts(ptr)

define internal i32 @check(i1 %ok, ptr %name) {
  br i1 %ok, label %pass, label %fail
pass:
  ret i32 0
fail:
  call i32 @puts(ptr %name)
  ret i32 1
}

define i32 @main() {
  %slot = alloca i256
  call void @multiply_into(ptr %slot, ptr @all, ptr @two)
  %times_two = load i256, ptr %slot
  %times_ok = icmp eq i256 %times_two, -2
  call void @multiply_into(ptr %slot, ptr @a, ptr @a)
  %square = load i256, ptr %slot
  ; (2^128 - 1)^2 modulo 2^256 equals -2^129 + 1.
  %square_ok = icmp eq i256 %square, -680564733841876926926749214863536422911
  %prod_ok = and i1 %times_ok, %square_ok
  %err.mul = call i32 @check(i1 %prod_ok, ptr @multiplication)

  %low = call i32 @dispatch(i64 0, i64 1)
  %high = call i32 @dispatch(i64 1, i64 0)
  %signed = call i32 @dispatch(i64 -9223372036854775808, i64 1)
  %other = call i32 @dispatch(i64 -1, i64 0)
  %miss1 = call i32 @dispatch(i64 1, i64 1)
  %miss2 = call i32 @dispatch(i64 -9223372036854775807, i64 1)
  %c0 = icmp eq i32 %low, 1
  %c1 = icmp eq i32 %high, 2
  %c2 = icmp eq i32 %signed, 3
  %c3 = icmp eq i32 %other, 4
  %c4 = icmp eq i32 %miss1, 0
  %c5 = icmp eq i32 %miss2, 0
  %p0 = and i1 %c0, %c1
  %p1 = and i1 %c2, %c3
  %p2 = and i1 %c4, %c5
  %p3 = and i1 %p0, %p1
  %ok = and i1 %p3, %p2
  %err.sw = call i32 @check(i1 %ok, ptr @dispatching)
  %err = add i32 %err.mul, %err.sw
  ret i32 %err
}
