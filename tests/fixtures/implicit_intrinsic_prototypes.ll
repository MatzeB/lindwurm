%ID = type i64

define void @stackmaps(i64 %id, ptr %p) {
entry:
  call void (%ID, i32, ...) @llvm.experimental.stackmap(%ID 1, i32 0, i64 %id)
  call void (i64, i32, ...) @llvm.experimental.stackmap(i64 2, i32 0, ptr %p, i1 true)
  ret void
}

define i64 @patchpoint(ptr %target) {
entry:
  %v = call i64 (i64, i32, ptr, i32, ...) @llvm.experimental.patchpoint.i64(i64 3, i32 16, ptr %target, i32 0, i64 17)
  ret i64 %v
}
