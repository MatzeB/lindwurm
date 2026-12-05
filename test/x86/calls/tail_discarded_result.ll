target triple = "x86_64-unknown-linux-gnu"

declare void @llvm.memset.p0.i64(ptr nocapture writeonly, i8, i64, i1 immarg)
declare ptr @identity(ptr)
declare x86_fp80 @long_double()
declare i64 @number()

define void @fill(ptr %dst, i64 %length) #0 {
  tail call void @llvm.memset.p0.i64(ptr %dst, i8 90, i64 %length, i1 false)
  ret void
}

define void @fill_notail(ptr %dst, i64 %length) {
  notail call void @llvm.memset.p0.i64(ptr %dst, i8 90, i64 %length, i1 false)
  ret void
}

define void @discard_ptr(ptr %p) {
  %unused = call ptr @identity(ptr %p)
  ret void
}

define void @discard_int() {
  %unused = call i64 @number()
  ret void
}

define void @discard_x87() {
  %unused = call x86_fp80 @long_double()
  ret void
}

define i64 @return_independent() {
  %unused = call ptr @identity(ptr null)
  ret i64 42
}

attributes #0 = { "frame-pointer"="all" }
