target triple = "aarch64-unknown-linux-gnu"

declare i64 @repeat(i64, i32)
declare i64 @ref_repeat(i64, i32)
declare i32 @puts(ptr)
@failure = private constant [14 x i8] c"dynamic stack\00"

define i64 @consume(ptr %array, ptr %aligned, i64 %a, i64 %b, i64 %c, i64 %d, i64 %e, i64 %f, i64 %i) {
  %x = ptrtoint ptr %array to i64
  %y = ptrtoint ptr %aligned to i64
  %m = and i64 %x, 31
  %n = and i64 %y, 63
  %bad = or i64 %m, %n
  %value = load volatile i64, ptr %aligned
  %s = add i64 %value, %i
  %result = add i64 %s, %bad
  ret i64 %result
}

define i32 @check(i64 %value, i64 %expected) {
  %ok = icmp eq i64 %value, %expected
  br i1 %ok, label %pass, label %fail
pass:
  ret i32 0
fail:
  call i32 @puts(ptr @failure)
  ret i32 1
}

define i32 @main() {
  %a = call i64 @repeat(i64 20000, i32 -56)
  %b = call i64 @ref_repeat(i64 20000, i32 -56)
  %r = call i32 @check(i64 %a, i64 %b)
  ret i32 %r
}
