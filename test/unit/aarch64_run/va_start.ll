target triple = "aarch64-unknown-linux-gnu"

declare void @llvm.va_start.p0(ptr)
declare void @llvm.va_copy.p0(ptr, ptr)
declare void @llvm.va_end.p0(ptr)
declare i32 @vsnprintf(ptr, i64, ptr, ptr)
declare void @clobber()
@capacity = thread_local global i64 128

; The copy and the restarted list must both see every unnamed argument.
define void @format(ptr %a, ptr %b, ptr %fmt, ...) {
  %args = alloca [32 x i8], align 8
  %len = load i8, ptr %fmt
  %extra = zext i8 %len to i64
  %size = add i64 %extra, 32
  %copy = alloca i8, i64 %size, align 32
  %cap = load volatile i64, ptr @capacity
  call void @clobber()
  call void @llvm.va_start.p0(ptr %args)
  call void @llvm.va_copy.p0(ptr %copy, ptr %args)
  call void @llvm.va_end.p0(ptr %args)
  call i32 @vsnprintf(ptr %a, i64 %cap, ptr %fmt, ptr %copy)
  call void @llvm.va_end.p0(ptr %copy)
  call void @llvm.va_start.p0(ptr %args)
  call i32 @vsnprintf(ptr %b, i64 %cap, ptr %fmt, ptr %args)
  call void @llvm.va_end.p0(ptr %args)
  ret void
}
