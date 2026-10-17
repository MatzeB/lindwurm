declare token @llvm.call.preallocated.setup(i32)
declare void @take(ptr preallocated(i32), ptr)
define void @f(ptr %p, ptr %fn) {
entry:
  %setup = call token @llvm.call.preallocated.setup(i32 1)
  call void @take(ptr %p, ptr %p) [ "preallocated"(token %setup) ]
  ret void
  uselistorder ptr %p, { 1, 0 }
}
