define i64 @sum(i64 %x) {
entry:
  %y = add nsw i64 %x, 7
  %z = mul nuw nsw i64 %y, 3
  ret i64 %z
}
define i32 @choose(i1 %c) {
entry:
  br i1 %c, label %yes, label %no
yes:
  ret i32 1
no:
  ret i32 0
}
define i128 @wide() {
entry:
  ret i128 170141183460469231731687303715884105727
}
define i1 @always() {
entry:
  ret i1 true
}
define ptr @null_pointer() {
entry:
  ret ptr null
}
