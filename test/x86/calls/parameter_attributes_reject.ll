; ABI attributes refused before LLVM calls are lowered.
target triple = "x86_64-unknown-linux-gnu"
target datalayout = "e-m:e-p270:32:32-p271:32:32-p272:64:64-i64:64-i128:128-f80:128-n8:16:32:64-S128"

declare void @ordinary(ptr)
declare i32 @personality(...)
declare token @llvm.call.preallocated.setup(i32)
declare ptr @llvm.call.preallocated.arg(token, i32)

declare void @callee_swiftself(ptr swiftself)

define void @define_swiftself(ptr swiftself %p) {
  ret void
}

define void @decl_swiftself(ptr %p) {
  call void @callee_swiftself(ptr %p)
  ret void
}

define void @call_swiftself(ptr %f, ptr %p) {
  call void %f(ptr swiftself %p)
  ret void
}

declare void @callee_swiftasync(ptr swiftasync)

define void @define_swiftasync(ptr swiftasync %p) {
  ret void
}

define void @decl_swiftasync(ptr %p) {
  call void @callee_swiftasync(ptr %p)
  ret void
}

define void @call_swiftasync(ptr %p) personality ptr @personality {
  invoke void @ordinary(ptr swiftasync %p) to label %done unwind label %unwind
done:
  ret void
unwind:
  %lp = landingpad { ptr, i32 } cleanup
  resume { ptr, i32 } %lp
}

define void @define_swifterror(ptr swifterror %p) {
  ret void
}

define void @call_swifterror() {
  %p = alloca swifterror ptr
  call void @ordinary(ptr swifterror %p)
  ret void
}

declare void @callee_inalloca(ptr inalloca(i8))

define void @define_inalloca(ptr inalloca(i8) %p) {
  ret void
}

define void @decl_inalloca(ptr %p) {
  call void @callee_inalloca(ptr %p)
  ret void
}

define void @call_inalloca(ptr %p) {
  call void @ordinary(ptr inalloca(i8) %p)
  ret void
}

declare void @callee_preallocated(ptr preallocated(i8))

define void @define_preallocated(ptr preallocated(i8) %p) {
  ret void
}

define void @decl_preallocated(ptr %p) {
  musttail call void @callee_preallocated(ptr %p)
  ret void
}

define void @call_preallocated() {
  %token = call token @llvm.call.preallocated.setup(i32 1)
  %p = call ptr @llvm.call.preallocated.arg(token %token, i32 0) preallocated(i8)
  call void @ordinary(ptr preallocated(i8) %p) [ "preallocated"(token %token) ]
  ret void
}

declare preserve_nonecc void @callee_inreg(i64 inreg)
declare preserve_nonecc i64 @ordinary_preserve_none()

define preserve_nonecc void @define_inreg(i64 inreg %x) {
  ret void
}

define void @decl_inreg(i64 %x) {
  call preserve_nonecc void @callee_inreg(i64 %x)
  ret void
}

define i64 @call_result_inreg() {
  %x = call preserve_nonecc inreg i64 @ordinary_preserve_none()
  ret i64 %x
}

define inreg { i64, i64 } @aggregate_inreg({ i64, i64 } %x) {
  ret { i64, i64 } %x
}
