%S = type { i64, i64, i64 }
declare ptr @identity(ptr returned)
declare void @abi(ptr sret(%S), ptr nest, ptr inalloca(i32))
declare void @swift(ptr swiftself, ptr swifterror, ptr swiftasync)
declare void @wrapped(ptr sret(%S))
declare void @ordinary(i64, i32, ptr, i32, i32, ...)
declare token @llvm.experimental.gc.statepoint.p0(i64, i32, ptr, i32, i32, ...)
define void @statepoint() gc "statepoint-example" {
entry:
  %x = alloca %S
  %t = call token (i64, i32, ptr, i32, i32, ...) @llvm.experimental.gc.statepoint.p0(i64 0, i32 0, ptr elementtype(void (ptr)) @wrapped, i32 1, i32 0, ptr sret(%S) %x, i32 0, i32 0)
  ret void
}
