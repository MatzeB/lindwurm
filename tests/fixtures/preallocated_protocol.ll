declare token @llvm.call.preallocated.setup(i32)
declare ptr @llvm.call.preallocated.arg(token, i32)
declare void @llvm.call.preallocated.teardown(token)
declare void @take(ptr preallocated(i32), ptr preallocated(i64))
declare token @llvm.coro.save(ptr)
define void @f(i32 %n, ptr %fn) {
entry:
  %setup = call token @llvm.call.preallocated.setup(i32 2)
  %p = call ptr @llvm.call.preallocated.arg(token %setup, i32 0) preallocated(i32)
  %q = call ptr @llvm.call.preallocated.arg(token %setup, i32 1) #0
  call void @take(ptr %p, ptr %q) [ "preallocated"(token %setup) ]
  %unused = call token @llvm.call.preallocated.setup(i32 0)
  call void @llvm.call.preallocated.teardown(token %unused)
  %negative = call token @llvm.call.preallocated.setup(i32 -1)
  %other = call token @llvm.coro.save(ptr null)
  ret void
  uselistorder token %setup, { 2, 1, 0 }
}
attributes #0 = { preallocated(i64) }
