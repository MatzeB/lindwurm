target datalayout = "e-f80:128:128:n8:16:32:64-p3:64:64:128:32:ignored-a:0:0:ignored"
%S = type { i8, x86_fp80 }
@g = global %S zeroinitializer
define ptr @f(ptr %p) {
entry:
  %q = getelementptr %S, ptr %p, i64 1, i32 1
  ret ptr %q
}
