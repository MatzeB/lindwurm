; Explicit SysV overflow-area oracle for LLVM 23's generic va_arg f80 gap.
; The tested module's weak definition uses va_arg and is overridden only
; when the reference callee is linked. llpc's definition is tested directly
; against both LLVM and llpc callers.
target triple = "x86_64-unknown-linux-gnu"
target datalayout = "e-m:e-i64:64-f80:128-n8:16:32:64-S128"
declare void @llvm.va_start(ptr)
declare void @llvm.va_end(ptr)
define x86_fp80 @variadic80(i32 %marker, ...) {
  %va = alloca [24 x i8], align 8
  call void @llvm.va_start(ptr %va)
  %cursor = getelementptr i8, ptr %va, i64 8
  %overflow = load ptr, ptr %cursor, align 8
  %bits = ptrtoint ptr %overflow to i64
  %round = add i64 %bits, 15
  %aligned = and i64 %round, -16
  %first = inttoptr i64 %aligned to ptr
  %second = getelementptr i8, ptr %first, i64 16
  %x = load x86_fp80, ptr %first, align 16
  %y = load x86_fp80, ptr %second, align 16
  call void @llvm.va_end(ptr %va)
  %sum = fadd x86_fp80 %x, %y
  ret x86_fp80 %sum
}
