target datalayout = "e-i32:32:128-i64:32:256-f80:128:256-v24:32:128-a:0:64-p:64:64:128-p3:128:64:256:32"
%S = type { i8, i32 }
%Opaque = type opaque
@g = global %S zeroinitializer
@a = global [3 x i32] zeroinitializer
define ptr @f(ptr %p) {
entry:
  %q = getelementptr %S, ptr %p, i64 1, i32 1
  ret ptr %q
}
