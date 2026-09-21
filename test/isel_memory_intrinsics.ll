declare void @llvm.memcpy.p0.p0.i64(ptr, ptr, i64, i1)
declare void @llvm.memmove.p0.p0.i64(ptr, ptr, i64, i1)
declare void @llvm.memset.p0.i64(ptr, i8, i64, i1)

define void @_memcpy(ptr %destination, ptr %source, i64 %length) {
  call void @llvm.memcpy.p0.p0.i64(ptr %destination, ptr %source, i64 %length, i1 false)
  ret void
}

define void @_memset(ptr %destination, i8 %value, i64 %length) {
  call void @llvm.memset.p0.i64(ptr %destination, i8 %value, i64 %length, i1 false)
  ret void
}

define void @_memmove(ptr %destination, ptr %source, i64 %length) {
  call void @llvm.memmove.p0.p0.i64(ptr %destination, ptr %source, i64 %length, i1 false)
  ret void
}
