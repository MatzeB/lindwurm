@data = global [4 x i8] zeroinitializer
@zero = global ptr getelementptr ([4 x i8], ptr @data, i64 0, i32 0)
@range = global ptr getelementptr inrange(0, 1) (i8, ptr @data, i64 0)
@offset = global ptr getelementptr (i8, ptr @data, i64 1)
declare ptr @identity(ptr returned)
declare token @llvm.call.preallocated.setup(i32)
declare ptr @llvm.call.preallocated.arg(token, i32)
declare void @llvm.call.preallocated.teardown(token)
declare void @take(ptr preallocated(i32))
define ptr @f(ptr %p) {
entry:
  %r = call ptr getelementptr (i8, ptr @identity, i64 undef)(ptr %p)
  %setup = call token getelementptr (i8, ptr @llvm.call.preallocated.setup, i64 0)(i32 1)
  %arg = call ptr addrspacecast (ptr addrspace(1) addrspacecast (ptr @llvm.call.preallocated.arg to ptr addrspace(1)) to ptr)(token %setup, i32 0) preallocated(i32)
  call void @take(ptr %arg) [ "preallocated"(token %setup) ]
  %unused = call token @llvm.call.preallocated.setup(i32 0)
  call void getelementptr (i8, ptr @llvm.call.preallocated.teardown, i64 poison)(token %unused)
  ret ptr %r
}
