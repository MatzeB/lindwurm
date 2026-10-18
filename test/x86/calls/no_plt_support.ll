; Shared-library callees, compiled by cg_test.py along with the checker.
target triple = "x86_64-unknown-linux-gnu"
target datalayout = "e-m:e-i64:64-f80:128-n8:16:32:64-S128"

declare void @llvm.va_start.p0(ptr)
declare void @llvm.va_end.p0(ptr)

define i64 @sink(i64 %x) {
entry:
  %r = add i64 %x, 7
  ret i64 %r
}
define i64 @group_sink(i64 %x) {
entry:
  %r = add i64 %x, 7
  ret i64 %r
}
define i64 @plain(i64 %x) {
entry:
  %r = add i64 %x, 11
  ret i64 %r
}
define i64 @string_sink(i64 %x) {
entry:
  %r = add i64 %x, 17
  ret i64 %r
}
define double @variadic_sink(i32 %n, ...) {
entry:
  %ap = alloca { i32, i32, ptr, ptr }, align 16
  call void @llvm.va_start.p0(ptr %ap)
  %x = va_arg ptr %ap, double
  call void @llvm.va_end.p0(ptr %ap)
  %nf = sitofp i32 %n to double
  %r = fadd double %x, %nf
  ret double %r
}
