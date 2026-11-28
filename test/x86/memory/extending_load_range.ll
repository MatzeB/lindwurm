; Mixed extensions agree only when the load range excludes the sign bit.
target triple = "x86_64-unknown-linux-gnu"

@byte = internal global i8 127
@bounded_name = private constant [14 x i8] c"bounded mixed\00"
@sign_bit_name = private constant [16 x i8] c"sign bit in set\00"

declare i32 @puts(ptr)

define i64 @mixed_nonnegative(ptr %p, i1 %signed) noinline {
entry:
  %v = load i8, ptr %p, !range !0
  br i1 %signed, label %sign, label %zero
sign:
  %s = sext i8 %v to i64
  ret i64 %s
zero:
  %z = zext i8 %v to i64
  ret i64 %z
}

define i64 @mixed_includes_sign_bit(ptr %p, i1 %signed) noinline {
entry:
  %v = load i8, ptr %p, !range !1
  br i1 %signed, label %sign, label %zero
sign:
  %s = sext i8 %v to i64
  ret i64 %s
zero:
  %z = zext i8 %v to i64
  ret i64 %z
}

define internal i32 @check(i1 %ok, ptr %name) {
entry:
  br i1 %ok, label %pass, label %fail
pass:
  ret i32 0
fail:
  call i32 @puts(ptr %name)
  ret i32 1
}

define i32 @main() {
  %a = call i64 @mixed_nonnegative(ptr @byte, i1 true)
  %b = call i64 @mixed_nonnegative(ptr @byte, i1 false)
  %a.ok = icmp eq i64 %a, 127
  %b.ok = icmp eq i64 %b, 127
  %bounded.ok = and i1 %a.ok, %b.ok
  %first = call i32 @check(i1 %bounded.ok, ptr @bounded_name)

  store i8 -128, ptr @byte
  %c = call i64 @mixed_includes_sign_bit(ptr @byte, i1 true)
  %d = call i64 @mixed_includes_sign_bit(ptr @byte, i1 false)
  %c.ok = icmp eq i64 %c, -128
  %d.ok = icmp eq i64 %d, 128
  %sign.ok = and i1 %c.ok, %d.ok
  %second = call i32 @check(i1 %sign.ok, ptr @sign_bit_name)
  %failures = add i32 %first, %second
  ret i32 %failures
}

!0 = !{i8 0, i8 -128}
!1 = !{i8 0, i8 -127}
