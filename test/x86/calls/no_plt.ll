target triple = "x86_64-unknown-linux-gnu"
target datalayout = "e-m:e-p270:32:32-p271:32:32-p272:64:64-i64:64-i128:128-f80:128-n8:16:32:64-S128"

declare i64 @sink(i64) nonlazybind
declare i64 @group_sink(i64) #0
declare dso_local i64 @local_sink(i64) nonlazybind
declare i64 @plain(i64)
declare i64 @string_sink(i64) "nonlazybind"
declare double @variadic_sink(i32, ...) nonlazybind
declare i32 @__gxx_personality_v0(...)
declare void @llvm.memcpy.p0.p0.i64(ptr, ptr, i64, i1)
declare void @llvm.memmove.p0.p0.i64(ptr, ptr, i64, i1)
declare void @llvm.memset.p0.i64(ptr, i8, i64, i1)
declare double @llvm.sin.f64(double)
declare double @sin(double)

define i64 @normal(i64 %x) {
  %r = call i64 @sink(i64 %x)
  %s = add i64 %r, 1
  ret i64 %s
}
define i64 @tail(i64 %x) {
  %r = tail call i64 @sink(i64 %x)
  ret i64 %r
}
define i64 @group_tail(i64 %x) {
  %r = tail call i64 @group_sink(i64 %x)
  ret i64 %r
}
define i64 @local(i64 %x) {
  %r = tail call i64 @local_sink(i64 %x)
  ret i64 %r
}
define i64 @ordinary(i64 %x) {
  %r = tail call i64 @plain(i64 %x)
  ret i64 %r
}
define i64 @string_attribute(i64 %x) {
  %r = tail call i64 @string_sink(i64 %x)
  ret i64 %r
}
define i64 @tail_frame(i64 %x) {
  %r = call i64 @plain(i64 %x)
  %s = add i64 %r, %x
  %t = tail call i64 @sink(i64 %s)
  ret i64 %t
}
define double @variadic(i32 %n, double %x) {
  %r = tail call double (i32, ...) @variadic_sink(i32 %n, double %x)
  ret double %r
}
define i64 @invoked(i64 %x) personality ptr @__gxx_personality_v0 {
  %r = invoke i64 @sink(i64 %x) to label %done unwind label %unwind
 done:
  ret i64 %r
 unwind:
  %exception = landingpad {ptr, i32} cleanup
  resume {ptr, i32} %exception
}
define void @copy(ptr %dst, ptr %src, i64 %n) {
  call void @llvm.memcpy.p0.p0.i64(ptr %dst, ptr %src, i64 %n, i1 false)
  ret void
}
define void @move(ptr %dst, ptr %src, i64 %n) {
  call void @llvm.memmove.p0.p0.i64(ptr %dst, ptr %src, i64 %n, i1 false)
  ret void
}
define void @fill(ptr %dst, i8 %c, i64 %n) {
  call void @llvm.memset.p0.i64(ptr %dst, i8 %c, i64 %n, i1 false)
  ret void
}
define double @sine(double %x) {
  %r = call double @llvm.sin.f64(double %x)
  ret double %r
}
define double @explicit_sine(double %x) {
  %r = tail call double @sin(double %x)
  ret double %r
}

attributes #0 = { nonlazybind }
!llvm.module.flags = !{!0}
!0 = !{i32 1, !"RtLibUseGOT", i32 1}
