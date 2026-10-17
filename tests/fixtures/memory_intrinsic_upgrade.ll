declare void @llvm.memset.p0.i64(ptr nocapture writeonly, i8, i64, i32, i1)
declare void @llvm.memcpy.p0.p0.i64(ptr nocapture writeonly, ptr nocapture readonly, i64, i32, i1)
declare void @llvm.memmove.p0.p0.i64(ptr nocapture writeonly, ptr nocapture readonly, i64, i32, i1)
define void @nonzero(ptr %p, ptr %q) {
entry:
  call void @llvm.memset.p0.i64(ptr %p, i8 55, i64 100, i32 4, i1 false)
  call void @llvm.memcpy.p0.p0.i64(ptr %p, ptr %q, i64 50, i32 4, i1 false)
  call void @llvm.memmove.p0.p0.i64(ptr %p, ptr %q, i64 1000, i32 4, i1 false)
  ret void
}
define void @zero(ptr %p, ptr %q) {
entry:
  call void @llvm.memset.p0.i64(ptr %p, i8 55, i64 100, i32 0, i1 false)
  call void @llvm.memcpy.p0.p0.i64(ptr %p, ptr %q, i64 50, i32 0, i1 false)
  call void @llvm.memmove.p0.p0.i64(ptr %p, ptr %q, i64 1000, i32 0, i1 false)
  ret void
}
