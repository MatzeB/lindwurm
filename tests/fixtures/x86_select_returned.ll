define ptr @pass(ptr returned %p, i32 %n) {
  store i32 %n, ptr %p
  ret ptr %p
}

define ptr @second(i64 %n, ptr returned %p) {
  %q = getelementptr i8, ptr %p, i64 %n
  store i8 1, ptr %q
  ret ptr %p
}

declare ptr @external(ptr returned, i32)

define ptr @caller(ptr %p) {
  %r = call ptr @external(ptr %p, i32 5)
  ret ptr %r
}
