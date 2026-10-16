target datalayout = "e-p:64:64-i32:32"
%S = type { i32, [4 x i8] }
@g = global %S zeroinitializer
@address = global ptr getelementptr (%S, ptr @g, i64 add (i64 1, i64 -1), i32 add (i32 0, i32 1), i64 add (i64 1, i64 1))
define ptr @f(ptr %base, i64 %index) {
entry:
  %byte = load i8, ptr getelementptr (%S, ptr @g, i64 add (i64 1, i64 -1), i32 add (i32 0, i32 1), i64 add (i64 1, i64 1))
  %q = getelementptr %S, ptr %base, i64 %index, i32 add (i32 0, i32 1), i8 add (i8 127, i8 1)
  ret ptr %q
}
