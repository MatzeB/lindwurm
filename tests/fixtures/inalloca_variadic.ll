; LLVM-007: affected LLVM verifiers check %prefix instead of the marked %frame.
; The prefix is an ordinary alloca; the actual inalloca frame is correctly marked.
declare void @take(ptr, ...)
define void @f() {
  %prefix = alloca i8
  %frame = alloca inalloca i8
  call void (ptr, ...) @take(ptr %prefix, ptr inalloca(i8) %frame)
  ret void
}
