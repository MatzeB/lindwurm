; A negative load has defined low bits along the path without zext nneg.
target triple = "x86_64-unknown-linux-gnu"

@observed = internal global i64 0
@byte = internal global i8 -128
@negative_name = private constant [18 x i8] c"negative low bits\00"
@positive_name = private constant [19 x i8] c"positive extension\00"

declare i32 @puts(ptr)

define i8 @nneg_narrow(ptr %p, i1 %want_wide) noinline {
entry:
  %raw = load i8, ptr %p
  br i1 %want_wide, label %wide, label %narrow
wide:
  %extended = zext nneg i8 %raw to i64
  store i64 %extended, ptr @observed
  ret i8 0
narrow:
  ret i8 %raw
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
  %negative = call i8 @nneg_narrow(ptr @byte, i1 false)
  %negative_ok = icmp eq i8 %negative, -128
  %a = call i32 @check(i1 %negative_ok, ptr @negative_name)
  store i8 73, ptr @byte
  call i8 @nneg_narrow(ptr @byte, i1 true)
  %positive = load i64, ptr @observed
  %positive_ok = icmp eq i64 %positive, 73
  %b = call i32 @check(i1 %positive_ok, ptr @positive_name)
  %failures = add i32 %a, %b
  ret i32 %failures
}
