target triple = "x86_64-unknown-linux-gnu"

@failure = private constant [12 x i8] c"freeze_pair\00"

declare i64 @freeze_pair(i64, i64)
declare i32 @puts(ptr)

define { i64, i64 } @make_pair(i64 %a, i64 %b) {
  %first = insertvalue { i64, i64 } poison, i64 %a, 0
  %pair = insertvalue { i64, i64 } %first, i64 %b, 1
  ret { i64, i64 } %pair
}

define i32 @check(i64 %actual, i64 %expected, ptr %name) {
  %ok = icmp eq i64 %actual, %expected
  br i1 %ok, label %pass, label %fail
pass:
  ret i32 0
fail:
  call i32 @puts(ptr %name)
  ret i32 1
}

define i32 @main() {
  %actual = call i64 @freeze_pair(i64 171, i64 321)
  %failed = call i32 @check(i64 %actual, i64 -150, ptr @failure)
  ret i32 %failed
}
